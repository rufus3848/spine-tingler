--[[
	SPINETINGLER - Brute (model + chase AI + flashlight blinding)
	------------------------------------------------------------
	SETUP:
	1. Insert a normal SCRIPT (NOT a LocalScript) into ServerScriptService
	   and paste this in. Replace the old contents completely.
	2. Add BruteAnimator (LocalScript in StarterPlayerScripts) so it moves.
	3. Use the updated menu script (it tells this script when Play is pressed).

	THE BRUTE:
	- Huge, starved, completely black, with a hinged jaw full of teeth,
	  glowing white eyes, trailing tendrils and claws that reach the floor.
	- The first one waits FIRST_SPAWN_DELAY seconds (60) after the game starts, then appears
	  FIRST_SPAWN_ROOMS_BEHIND rooms (5) behind the rearmost player and hunts its way up to you.
	- After that it appears out of sight behind you, stands still for the GRACE PERIOD
	  (4 seconds), then hunts the nearest player.
	- It re-appears every 2-3 rooms (random). See the config below.
	- Sometimes it waits for you in the NEXT room, behind the planks.
	- It tears planks off one at a time (1 per second) to reach you,
	  and it hunts from a very long way away.

	BLINDING:
	- Pressing F (the flashlight flash) while aiming at the brute is one "flash".
	- 3 flashes within FLASH_WINDOW seconds blinds it: it freezes for
	  BLIND_TIME seconds (2), then chases again with the counter reset.
	- It must be in range, inside the beam, and in line of sight.

	Everything is printed to the Output window while DEBUG is true, so you
	can see exactly when it spawns and why it hasn't.
]]

local Players = game:GetService("Players")
local PathfindingService = game:GetService("PathfindingService")
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Biomes = require(ReplicatedStorage:WaitForChild("Biomes"))
local RunService = game:GetService("RunService")
local Debris = game:GetService("Debris")
local PhysicsService = game:GetService("PhysicsService")

if not RunService:IsServer() then
	warn("[Brute] This must be a normal Script in ServerScriptService, not a LocalScript.")
	return
end

--// CONFIG ------------------------------------------------------
local CHASE_SPEED = 26

-- TESTING HELPER: the brute stands still for this long after appearing.
-- Set GRACE_PERIOD_ENABLED = false for the real game (it chases instantly).
local GRACE_PERIOD_ENABLED = true
local FIRST_GRACE_PERIOD = 2 -- seconds, the first brute of the game only (it starts rooms away anyway)
local GRACE_PERIOD = 4 -- seconds, every brute after that
-- While a Singing Cultist is hunting (CultistAI), the brute is slower and waits longer:
local CULTIST_CHASE_SPEED = 18
local CULTIST_GRACE_PERIOD = 5 -- seconds (instead of GRACE_PERIOD)
local firstSpawned = false

-- When it notices a player it stops and stares at them before the chase begins.
-- (The player's camera slowly zooms in on its face while this happens.)
local STARE_ENABLED = true
local STARE_TIME = 3 -- seconds

-- When it appears
-- The first one: nothing hunts you for FIRST_SPAWN_DELAY seconds after the game starts (the
-- intro has finished and everyone is in Room 1). Then it appears FIRST_SPAWN_ROOMS_BEHIND rooms
-- behind the player furthest back (so behind everyone), and hunts its way up to you.
-- If there aren't that many rooms behind yet, it uses the furthest-back room it can, never
-- closer than MIN_SPAWN_DISTANCE to anyone.
local FIRST_SPAWN_DELAY = 60 -- seconds
local FIRST_SPAWN_ROOMS_BEHIND = 5
local FIRST_SPAWN_ROOM = 1 -- (the later ones count rooms from where the first appeared)
local SPAWN_EVERY_MIN = 1 -- after that it appears again every 2-3 rooms (random)
local SPAWN_EVERY_MAX = 8
local REPLACE_EXISTING = false -- if one is still alive when the next is due, it is replaced by a fresh one behind you
local RESPAWN_DELAY = 1 -- seconds before a new one if it falls out of the tomb or is left far behind
local MIN_SPAWN_DISTANCE = 18 -- it never appears closer than this to a player
local MAX_DISTANCE = 1500 -- if it ends up this far from everyone, it is removed and respawned

-- Where it can appear
local CAN_SPAWN_AHEAD = true -- sometimes it appears in the NEXT room, behind the planks, waiting for you
local SPAWN_AHEAD_CHANCE = 0.5 -- 0 = always behind you, 1 = always ahead

-- How far and how well it hunts
local DIRECT_CHASE_RANGE = 90 -- studs: closer than this with a clear view it just sprints at you
local PATH_REFRESH = 0.5 -- seconds between route updates (doubled when you are far away)
local PATH_SPACING = 8 -- studs between route points

-- Planks: it tears them off one at a time
local BREAK_PLANKS = true -- false = planks stop it completely
local BREAK_INTERVAL = 1 -- seconds per plank
local BREAK_REACH = 5.5 -- how close it has to be to the planks

-- Stuck detection: if it stops making progress while chasing (and is not right
-- next to you), the route is recalculated.
local STUCK_CHECK_INTERVAL = 0.5 -- how often progress is checked
local STUCK_MOVE_THRESHOLD = 1.5 -- studs it must move per check to count as progress
local STUCK_TIME = 1 -- this long without progress counts as stuck
local STUCK_REROUTE_TIME = 1.5 -- after a reroute, the stuck check pauses this long

-- Timers only start once EVERY player in the server has loaded in and pressed Play.
local WAIT_FOR_PLAYER_START = true
-- Once the first player is in, the game starts after this many seconds even if someone is
-- still stuck loading (they join in Room 1 when they're ready, without the cutscene).
local READY_TIMEOUT = 60

local FLASHES_TO_BLIND = 1 -- F flashes (into its face, within FLASH_WINDOW seconds) to blind it
local FLASH_WINDOW = 10 -- seconds; the flash counter resets if you wait longer
local BLIND_TIME = 2
local FLASH_RANGE = 60 -- studs (the flashlight beam reaches 60)
local FLASH_CONE = 35 -- degrees either side of where you are looking

local ATTACK_DAMAGE = 34
local ATTACK_RANGE = 6
local ATTACK_COOLDOWN = 1.25
local ATTACK_WINDUP = 0.34 -- seconds from the start of the swing to the hit (BruteAnimation matches this)
local ATTACK_REACH = 8.5 -- the hit lands if you are still this close when the blow comes down
local STOP_DISTANCE = 4.5 -- it stops walking this close, so it never climbs onto you
local KNOCKBACK = 52 -- how hard a hit throws you (studs/s)


local SIZE = 1 -- overall scale of the model (1 = about 12.7 studs tall)

local DEBUG = true -- prints what the brute is doing to the Output window

-- Optional sounds: paste "rbxassetid://..." ids between the quotes
local SOUNDS = {
	breath = "rbxassetid://76863516153951", -- looping breathing / growling while it exists 
	spawn = "rbxassetid://107306703417453", -- plays when it appears 
	flinch = "rbxassetid://102804208988891", -- plays on every flash 
	blinded = "", -- plays when it gets blinded 
	attack = "rbxassetid://107399916760036", -- plays when it swings
}
--// END CONFIG --------------------------------------------------

local rng = Random.new()

-- Collision groups: the Brute never collides with players (so it can't end up
-- standing on your head) or with the bone walls in the passages (TombGenerator
-- puts those in "BoneWall"; players still bump into them).
for _, g in ipairs({ "Brute", "Players", "BoneWall" }) do
	if not PhysicsService:IsCollisionGroupRegistered(g) then
		PhysicsService:RegisterCollisionGroup(g)
	end
end
PhysicsService:CollisionGroupSetCollidable("Brute", "Players", false)
PhysicsService:CollisionGroupSetCollidable("Brute", "BoneWall", false)

local function intoGroup(model, group)
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("BasePart") then
			d.CollisionGroup = group
		end
	end
	model.DescendantAdded:Connect(function(d)
		if d:IsA("BasePart") then
			d.CollisionGroup = group
		end
	end)
end
local function onPlayerForGroups(plr)
	if plr.Character then
		intoGroup(plr.Character, "Players")
	end
	plr.CharacterAdded:Connect(function(char)
		intoGroup(char, "Players")
	end)
end
Players.PlayerAdded:Connect(onPlayerForGroups)
for _, plr in ipairs(Players:GetPlayers()) do
	onPlayerForGroups(plr)
end

-- tells the player who got hit, so their screen can take the blow
local hitRemote = Instance.new("RemoteEvent")
hitRemote.Name = "BruteHit"
hitRemote.Parent = ReplicatedStorage

-- (slower while a Singing Cultist is hunting)
local function cultistActive()
	return game:GetService("ServerStorage"):GetAttribute("CultistActive") == true
end
local function chaseSpeed()
	return cultistActive() and CULTIST_CHASE_SPEED or CHASE_SPEED
end

local function dprint(...)
	if DEBUG then
		print("[Brute]", ...)
	end
end

local S = SIZE
local function sz(x, y, z)
	return Vector3.new(x, y, z) * S
end
local function cfp(x, y, z)
	return CFrame.new(x * S, y * S, z * S)
end
local LEG_TOTAL = 5.8 * S -- hip to sole
local BLACK = Color3.fromRGB(8, 8, 10)
local CRAWL_HIP_HEIGHT = 1.6 * S -- how low it drops when it crawls through tight passages
local ROOT_HALF = 1 -- half the height of its HumanoidRootPart

-- THE REALISTIC MODEL: if ServerStorage has a "BruteRig" (the skinned mesh
-- creature), that is used. Otherwise the old block-built brute below is used.
local USE_MESH_RIG = true
local RIG_TEMPLATE = game:GetService("ServerStorage"):FindFirstChild("BruteRig")
local MESH_RIG = USE_MESH_RIG and RIG_TEMPLATE ~= nil
if MESH_RIG then
	RIG_TEMPLATE.PrimaryPart = RIG_TEMPLATE:FindFirstChild("HumanoidRootPart")
	ROOT_HALF = RIG_TEMPLATE.PrimaryPart.Size.Y / 2
	LEG_TOTAL = RIG_TEMPLATE:GetAttribute("RootToSole") or 9
	CRAWL_HIP_HEIGHT = RIG_TEMPLATE:GetAttribute("CrawlHipHeight") or 2.2
end

--// BUILD THE MODEL ---------------------------------------------
-- Very tall, starved, all black. Long spine with vertebrae and ribs,
-- a hinged jaw full of teeth, white slanted eyes, arms that hang down to
-- the knees and end in three long claws each with two joints.
-- (Joint names are used by BruteAnimator, so don't rename them.)
local function buildBrute()
	local model = Instance.new("Model")
	model.Name = "Brute"

	local function mkPart(name, size)
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.Color = BLACK
		p.Material = Enum.Material.SmoothPlastic
		p.CanCollide = false
		p.Massless = true
		p.Parent = model
		return p
	end

	-- makes a part render as a (possibly stretched) sphere
	local function ellipsoid(p)
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Parent = p
	end

	local function joint(name, p0, p1, c0, c1)
		local m = Instance.new("Motor6D")
		m.Name = name
		m.Part0 = p0
		m.Part1 = p1
		m.C0 = c0
		m.C1 = c1 or CFrame.new()
		m.Parent = p1
		return m
	end

	-- Root (invisible, the only part that collides)
	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Size = Vector3.new(2, 2, 1)
	root.Transparency = 1
	root.CanCollide = true
	root.Parent = model
	model.PrimaryPart = root

	-- Pelvis, abdomen, chest (two spine joints so it can twist and hunch)
	local pelvis = mkPart("BrutePelvis", sz(1.1, 0.8, 0.6))
	joint("RootJoint", root, pelvis, CFrame.new())

	local abdomen = mkPart("BruteAbdomen", sz(0.85, 1.8, 0.5))
	joint("Waist", pelvis, abdomen, cfp(0, 0.4, 0), cfp(0, -0.9, 0))

	for i, y in ipairs({ 0.6, 0, -0.6 }) do
		local v = mkPart("Vertebra" .. i, sz(0.2, 0.22, 0.22))
		joint("VertebraJoint" .. i, abdomen, v, cfp(0, y, 0.3))
	end

	local chest = mkPart("BruteChest", sz(1.5, 2.1, 0.75))
	joint("Spine", abdomen, chest, cfp(0, 0.9, 0), cfp(0, -1.05, 0))

	-- Ribs on the front, spikes down the back (leaning backwards)
	for i, y in ipairs({ 0.8, 0.46, 0.12, -0.22, -0.56, -0.9 }) do
		local width = 1.45 - math.abs(i - 2.5) * 0.06
		local rib = mkPart("Rib" .. i, sz(width, 0.09, 0.2))
		joint("RibJoint" .. i, chest, rib, cfp(0, y, -0.38))
	end
	for i, y in ipairs({ 0.8, 0.25, -0.3, -0.85 }) do
		local spike = mkPart("Spike" .. i, sz(0.14, 0.8, 0.14))
		joint("SpikeJoint" .. i, chest, spike, cfp(0, y, 0.38) * CFrame.Angles(0.6, 0, 0), cfp(0, -0.4, 0))
	end

	-- Long thin neck, leaning forward
	local neck = mkPart("BruteNeck", sz(0.38, 1.5, 0.38))
	joint("Neck", chest, neck, cfp(0, 1.05, 0) * CFrame.Angles(-0.2, 0, 0), cfp(0, -0.75, 0))

	local head = mkPart("BruteSkull", sz(1.0, 1.9, 1.1))
	joint("HeadJoint", neck, head, cfp(0, 0.75, 0), cfp(0, -0.95, 0))

	-- Hinged jaw (rotating it about X opens the mouth)
	local jaw = mkPart("BruteJaw", sz(0.8, 0.3, 1.0))
	joint("Jaw", head, jaw, cfp(0, -0.95, 0.3), cfp(0, 0.1, 0.5))

	local TOOTH = Color3.fromRGB(26, 26, 28)
	for i = 1, 9 do
		local x = (i - 5) * 0.095
		local tooth = mkPart("UpperTooth" .. i, sz(0.07, (i == 3 or i == 7) and 0.55 or 0.3, 0.07))
		tooth.Color = TOOTH
		joint("UpperToothJoint" .. i, head, tooth, cfp(x, (i == 3 or i == 7) and -1.2 or -1.08, -0.5))
	end
	for i = 1, 8 do
		local x = (i - 4.5) * 0.095
		local tooth = mkPart("LowerTooth" .. i, sz(0.07, (i == 2 or i == 7) and 0.5 or 0.28, 0.07))
		tooth.Color = TOOTH
		joint("LowerToothJoint" .. i, jaw, tooth, cfp(x, (i == 2 or i == 7) and 0.4 or 0.28, -0.44))
	end

	-- Thin tendrils trailing from the back of the skull (they sway and whip when it runs)
	for i = 1, 5 do
		local x = (i - 3) * 0.17
		local t1 = mkPart("Tendril" .. i, sz(0.06, 2.6, 0.06))
		joint("TendrilJoint" .. i, head, t1, cfp(x, 0.7, 0.5), cfp(0, 1.3, 0))
		local t2 = mkPart("TendrilTip" .. i, sz(0.045, 2.2, 0.045))
		joint("TendrilTipJoint" .. i, t1, t2, cfp(0, -1.3, 0), cfp(0, 1.1, 0))
	end

	-- Realistic eyes: sunken socket, wet pale eyeball with bloodshot veins, iris,
	-- pupil (the animator makes them track the player and dilate) and heavy lids
	-- that blink. Names carry L / R so the animator can find each part.
	for _, sign in ipairs({ -1, 1 }) do
		local side = sign < 0 and "L" or "R"
		local ex, ey, ez = 0.27 * sign, 0.25, -0.5

		local socket = mkPart("EyeSocket" .. side, sz(0.56, 0.6, 0.34))
		ellipsoid(socket)
		socket.Color = Color3.fromRGB(4, 3, 3)
		joint("EyeSocketJoint" .. side, head, socket, cfp(ex, ey, ez + 0.02))

		local ball = mkPart("Eye", sz(0.42, 0.42, 0.42))
		ellipsoid(ball)
		ball.Color = Color3.fromRGB(226, 220, 202)
		ball.Material = Enum.Material.Neon
		ball.CastShadow = false
		joint("EyeJoint" .. side, head, ball, cfp(ex, ey, ez - 0.06))

		-- bloodshot veins creeping in from the corners
		local veins = {
			{ 0.17 * -sign, 0.04, 0.09, 0.9 * -sign },
			{ 0.15 * -sign, -0.07, 0.08, -0.5 * -sign },
			{ 0.12 * -sign, 0.12, 0.1, 0.3 * -sign },
			{ 0.17 * sign, -0.02, 0.07, -0.8 * sign },
		}
		for i, v in ipairs(veins) do
			local vein = mkPart("EyeVein" .. side .. i, sz(0.012, 0.13, 0.012))
			vein.Color = Color3.fromRGB(150, 18, 18)
			vein.CastShadow = false
			joint("EyeVeinJoint" .. side .. i, ball, vein, cfp(v[1], v[2], -v[3]) * CFrame.Angles(0, 0, v[4]))
		end

		-- iris + pupil sit on the front of the ball and rotate about its centre
		local iris = mkPart("EyeIris" .. side, sz(0.21, 0.21, 0.05))
		ellipsoid(iris)
		iris.Color = Color3.fromRGB(95, 70, 35)
		iris.Material = Enum.Material.SmoothPlastic
		iris.CastShadow = false
		joint("EyeIrisJoint" .. side, ball, iris, CFrame.new(), cfp(0, 0, 0.185))

		local pupil = mkPart("EyePupil" .. side, sz(0.1, 0.1, 0.03))
		ellipsoid(pupil)
		pupil.Color = Color3.new(0, 0, 0)
		pupil.CastShadow = false
		joint("EyePupilJoint" .. side, iris, pupil, cfp(0, 0, -0.012), cfp(0, 0, 0.02))

		-- wet highlight
		local glint = mkPart("EyeGlint" .. side, sz(0.045, 0.045, 0.02))
		ellipsoid(glint)
		glint.Color = Color3.new(1, 1, 1)
		glint.Material = Enum.Material.Neon
		glint.CastShadow = false
		joint("EyeGlintJoint" .. side, iris, glint, cfp(0.05 * -sign, 0.05, -0.015))

		-- heavy lids (slide over the eye to blink, open wider when it stares)
		local top = mkPart("EyelidTop" .. side, sz(0.54, 0.28, 0.5))
		ellipsoid(top)
		joint("EyelidTopJoint" .. side, head, top, cfp(ex, ey + 0.27, ez - 0.07) * CFrame.Angles(0, 0, 0.12 * -sign))
		local bottom = mkPart("EyelidBottom" .. side, sz(0.5, 0.2, 0.46))
		ellipsoid(bottom)
		joint("EyelidBottomJoint" .. side, head, bottom, cfp(ex, ey - 0.27, ez - 0.07))
	end
	local eyeLight = Instance.new("PointLight")
	eyeLight.Name = "EyeLight"
	eyeLight.Color = Color3.new(1, 1, 1)
	eyeLight.Range = 12
	eyeLight.Brightness = 0.35
	eyeLight.Shadows = false
	eyeLight.Parent = head

	-- Arms: far too long, elbow spikes, three jointed claws per hand
	local function arm(sign, prefix)
		local upper = mkPart(prefix .. "UpperArm", sz(0.32, 2.7, 0.32))
		joint(prefix .. "Shoulder", chest, upper, cfp(0.92 * sign, 0.8, 0), cfp(0, 1.35, 0))
		local lower = mkPart(prefix .. "LowerArm", sz(0.26, 2.9, 0.26))
		joint(prefix .. "Elbow", upper, lower, cfp(0, -1.35, 0), cfp(0, 1.45, 0))

		local spike = mkPart(prefix .. "ElbowSpike", sz(0.12, 0.6, 0.12))
		joint(prefix .. "ElbowSpikeJoint", lower, spike, cfp(0, 1.3, 0.14) * CFrame.Angles(1.3, 0, 0), cfp(0, -0.3, 0))

		local hand = mkPart(prefix .. "Hand", sz(0.3, 0.45, 0.2))
		joint(prefix .. "Wrist", lower, hand, cfp(0, -1.45, 0), cfp(0, 0.22, 0))

		for i = 1, 3 do
			local x = (i - 2) * 0.1
			local f = mkPart(prefix .. "Finger" .. i, sz(0.08, 1.1, 0.08))
			joint(prefix .. "FingerJoint" .. i, hand, f, cfp(x, -0.22, 0) * CFrame.Angles(0.15, 0, -x * 0.4), cfp(0, 0.55, 0))
			local tip = mkPart(prefix .. "Tip" .. i, sz(0.06, 0.9, 0.06))
			joint(prefix .. "TipJoint" .. i, f, tip, cfp(0, -0.55, 0), cfp(0, 0.45, 0))
		end
	end
	arm(1, "R")
	arm(-1, "L")

	-- Thin legs
	local function leg(sign, prefix)
		local upper = mkPart(prefix .. "UpperLeg", sz(0.45, 2.5, 0.45))
		joint(prefix .. "Hip", root, upper, cfp(0.4 * sign, -0.5, 0), cfp(0, 1.25, 0))
		local lower = mkPart(prefix .. "LowerLeg", sz(0.34, 2.5, 0.34))
		joint(prefix .. "Knee", upper, lower, cfp(0, -1.25, 0), cfp(0, 1.25, 0))
		local foot = mkPart(prefix .. "Foot", sz(0.4, 0.3, 1.1))
		joint(prefix .. "Ankle", lower, foot, cfp(0, -1.25, 0), cfp(0, 0.15, 0.4))
	end
	leg(1, "R")
	leg(-1, "L")

	-- Humanoid (movement + pathfinding)
	local hum = Instance.new("Humanoid")
	hum.RigType = Enum.HumanoidRigType.R15
	hum.HipHeight = LEG_TOTAL - 1 -- root is 2 studs tall
	hum.WalkSpeed = chaseSpeed()
	hum.MaxHealth = 1e9
	hum.Health = 1e9
	hum.BreakJointsOnDeath = false
	hum.RequiresNeck = false
	hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	hum.Parent = model

	return model, hum, root, chest
end

-- Clones the realistic mesh creature from ServerStorage.BruteRig
local function buildMeshBrute()
	local model = RIG_TEMPLATE:Clone()
	model.Name = "Brute"
	local root = model:FindFirstChild("HumanoidRootPart")
	model.PrimaryPart = root
	root.PivotOffset = CFrame.new()
	root.Anchored = false
	root.CanCollide = true
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("BasePart") and d ~= root then
			d.CanCollide = false
			d.CanTouch = false
			d.Massless = true
			d.Anchored = false
		end
	end
	local hum = model:FindFirstChildOfClass("Humanoid")
	hum.HipHeight = LEG_TOTAL - ROOT_HALF
	hum.WalkSpeed = chaseSpeed()
	hum.MaxHealth = 1e9
	hum.Health = 1e9
	hum.BreakJointsOnDeath = false
	hum.RequiresNeck = false
	hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	local torso = model:FindFirstChild("UpperTorso") or root
	return model, hum, root, torso
end

--// PLAYERS: WHO COUNTS AS "IN THE GAME" ------------------------
local ready = {} -- players who pressed Play (or started walking)
local gameRunning = false
local gameStartedAt = nil -- os.clock() when the game started running (the first brute's timer)

-- The game starts once every player in the server has pressed Play (the menu only
-- lets them after their loading screen, so pressed Play = loaded in).
-- Clients read ReadyCount / PlayerCount / GameRunning for the waiting screen.
-- Starting the game: the players who are ready watch the intro cutscene (IntroCutscene's
-- "PlayIntro" in ServerStorage, which returns once they're standing in Room 1), then the
-- game runs. Without that script the game just starts.
local gameStarting = false
local readyTimerStarted = false

local function startGame()
	if gameStarting then
		return
	end
	local list = {}
	for plr in pairs(ready) do
		if plr.Parent == Players then
			table.insert(list, plr)
		end
	end
	if #list == 0 then
		return
	end
	gameStarting = true
	dprint(#list, "player(s) ready: the game starts")
	task.spawn(function()
		local intro = game:GetService("ServerStorage"):WaitForChild("PlayIntro", 5)
		if intro and intro:IsA("BindableFunction") then
			local ok, err = pcall(function()
				intro:Invoke(list)
			end)
			if not ok then
				warn("[Brute] the intro cutscene failed, starting the game anyway: " .. tostring(err))
			end
		end
		gameRunning = true
		gameStartedAt = os.clock() -- (the first brute's timer starts now)
		ReplicatedStorage:SetAttribute("GameRunning", true)
		-- (StarterPlayerScripts > SpinetinglerRoundWarning shows "RUN. DON'T LET IT CATCH YOU." once per round)
		ReplicatedStorage:SetAttribute("RoundStartedAt", workspace:GetServerTimeNow())
		dprint("the game is running")
	end)
end

local function checkAllReady()
	local total, count = 0, 0
	for _, plr in ipairs(Players:GetPlayers()) do
		total += 1
		if ready[plr] then
			count += 1
		end
	end
	ReplicatedStorage:SetAttribute("ReadyCount", count)
	ReplicatedStorage:SetAttribute("PlayerCount", total)
	if total > 0 and count == total then
		startGame()
	end
end

local readyRemote = Instance.new("RemoteEvent")
readyRemote.Name = "GameStarted"
readyRemote.Parent = ReplicatedStorage
readyRemote.OnServerEvent:Connect(function(plr)
	if not ready[plr] then
		ready[plr] = true
		dprint(plr.Name, "pressed Play")
		if not readyTimerStarted then
			readyTimerStarted = true
			task.delay(READY_TIMEOUT, function()
				if not gameStarting then
					dprint("not everyone loaded in", READY_TIMEOUT, "seconds: starting with the players who are ready")
					startGame()
				end
			end)
		end
	end
	checkAllReady()
end)

Players.PlayerAdded:Connect(checkAllReady)
Players.PlayerRemoving:Connect(function(plr)
	ready[plr] = nil
	task.defer(checkAllReady) -- (the leaving player is still in the list right now)
end)
checkAllReady()

-- Returns character, humanoid, root for a player who is alive and in the game
local function activeCharacter(plr)
	if WAIT_FOR_PLAYER_START and not (gameRunning and ready[plr]) then
		return nil
	end
	-- players in the Stone Maze are out of its reach (only the Wall Crawler hunts there)
	if not Biomes.allows("Brute", plr:GetAttribute("TombRoom")) then
		return nil
	end
	local char = plr.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if hum and hrp and hum.Health > 0 then
		return char, hum, hrp
	end
	return nil
end

--// ROOMS (read straight from the tomb, so no extra setup is needed) ---
local function getRooms()
	local folder = workspace:FindFirstChild("TombRooms")
	if not folder then
		return nil
	end
	local list = {}
	for _, room in ipairs(folder:GetChildren()) do
		local idx = tonumber(string.match(room.Name, "^Room_(%d+)$"))
		local floor = room:FindFirstChild("Floor")
		-- (the Stone Maze is left out: it never appears, walks or hunts in there)
		if idx and floor and floor:IsA("BasePart") and Biomes.allows("Brute", idx) then
			table.insert(list, {
				idx = idx,
				-- the floor is 2 studs thick and centred 1 below the walking surface
				center = floor.Position + Vector3.new(0, 1, 0),
				half = floor.Size.X / 2,
			})
		end
	end
	return list
end

local function roomIndexAt(rooms, pos)
	for _, r in ipairs(rooms) do
		local off = pos - r.center
		if math.abs(off.X) <= r.half and math.abs(off.Z) <= r.half and off.Y > -8 and off.Y < 40 then
			return r.idx
		end
	end
	return nil
end

local function furthestActiveRoom(rooms)
	local furthest = 0
	for _, plr in ipairs(Players:GetPlayers()) do
		local _, _, hrp = activeCharacter(plr)
		if hrp then
			local idx = roomIndexAt(rooms, hrp.Position)
			if idx and idx > furthest then
				furthest = idx
			end
		end
	end
	return furthest
end

-- the room of the player furthest BACK (nil if nobody is in a room it can go in)
local function rearmostActiveRoom(rooms)
	local rear
	for _, plr in ipairs(Players:GetPlayers()) do
		local _, _, hrp = activeCharacter(plr)
		if hrp then
			local idx = roomIndexAt(rooms, hrp.Position)
			if idx and (not rear or idx < rear) then
				rear = idx
			end
		end
	end
	return rear
end

--// BRUTE STATE -----------------------------------------------
local M = nil -- the active brute
local beginAggro -- defined further down (starts the stare, then the chase)

local function setState(m, state)
	m.state = state
	m.model:SetAttribute("State", state)
end

local function play(m, key)
	local s = m.sounds[key]
	if s then
		s:Play()
	end
end

local function addSound(parent, id, volume, looped)
	if id == "" then
		return nil
	end
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = volume
	s.Looped = looped or false
	s.RollOffMaxDistance = 90
	s.Parent = parent
	return s
end

-- a cultist starts or stops hunting mid-chase: the brute's speed changes with it
game:GetService("ServerStorage"):GetAttributeChangedSignal("CultistActive"):Connect(function()
	if M and M.hum.WalkSpeed > 0 then
		M.hum.WalkSpeed = chaseSpeed()
	end
end)

local function removeBrute()
	if M then
		M.model:Destroy()
		M = nil
	end
end

local function blind(m)
	if m.state == "Blinded" then
		return
	end
	setState(m, "Blinded")
	m.model:SetAttribute("TargetUserId", nil)
	m.hum.WalkSpeed = 0
	m.hum:MoveTo(m.root.Position)
	m.flashCount = 0
	m.model:SetAttribute("FlashCount", 0)
	play(m, "blinded")
	dprint("blinded for", BLIND_TIME, "seconds")

	task.delay(BLIND_TIME, function()
		if M == m and m.model.Parent then
			m.flashCount = 0
			m.hum.WalkSpeed = chaseSpeed()
			setState(m, "Chase")
			dprint("can see again: chasing")
		end
	end)
end

local function registerFlash(m)
	local now = os.clock()
	if now - m.lastFlash > FLASH_WINDOW then
		m.flashCount = 0
	end
	m.lastFlash = now
	m.flashCount += 1
	m.model:SetAttribute("FlashCount", m.flashCount)
	play(m, "flinch")
	dprint("flashed", m.flashCount, "/", FLASHES_TO_BLIND)
	if m.flashCount >= FLASHES_TO_BLIND then
		blind(m)
	end
end

local function spawnBrute(spot, roomIdx)
	local model, hum, root, torso
	if MESH_RIG then
		model, hum, root, torso = buildMeshBrute()
	else
		model, hum, root, torso = buildBrute()
	end
	model:PivotTo(CFrame.new(spot + Vector3.new(0, LEG_TOTAL + 0.5, 0)))
	model.Parent = workspace
	pcall(function()
		root:SetNetworkOwner(nil) -- the server simulates it, so it never lags
	end)
	model:SetAttribute("Crawl", false)
	intoGroup(model, "Brute")
	CollectionService:AddTag(model, "Brute")

	local m = {
		model = model,
		hum = hum,
		root = root,
		torso = torso,
		state = "Chase",
		graceUntil = 0,
		flashCount = 0,
		lastFlash = 0,
		nextAttack = 0,
		lastPath = 0,
		wpIndex = 2,
		waypoints = nil,
		stuckFor = 0,
		lastStuckCheck = 0,
		lastStuckPos = root.Position,
		rerouteUntil = 0,
		nextBreak = 0,
		spawnY = root.Position.Y,
		path = PathfindingService:CreatePath({
			AgentRadius = 2.5,
			AgentHeight = 9.5,
			AgentCanJump = false,
			AgentCanClimb = false,
			WaypointSpacing = PATH_SPACING,
		}),
		sounds = {
			spawn = addSound(root, SOUNDS.spawn, 1),
			flinch = addSound(root, SOUNDS.flinch, 0.9),
			blinded = addSound(root, SOUNDS.blinded, 1),
			attack = addSound(root, SOUNDS.attack, 1),
		},
	}
	model:SetAttribute("FlashCount", 0)
	model:SetAttribute("AttackCount", 0)
	model:SetAttribute("BreakCount", 0)

	local grace = not firstSpawned and FIRST_GRACE_PERIOD or cultistActive() and CULTIST_GRACE_PERIOD or GRACE_PERIOD
	firstSpawned = true
	if GRACE_PERIOD_ENABLED and grace > 0 then
		m.graceUntil = os.clock() + grace
		hum.WalkSpeed = 0
		setState(m, "Grace")
		dprint("appeared in room", roomIdx, "- it starts chasing in", grace, "seconds")
	else
		dprint("appeared in room", roomIdx)
		beginAggro(m)
	end

	local breath = addSound(root, SOUNDS.breath, 0.7, true)
	if breath then
		breath:Play()
	end
	play(m, "spawn")

	M = m
end

--// SPAWN LOCATION ----------------------------------------------
-- Four clear spots per room, on the lines running through the doorways.
-- (Room props never sit on those lines, so the brute can't spawn inside one.)
local SPOT_OFFSETS = {}
for _, d in ipairs({ 18, 28 }) do
	table.insert(SPOT_OFFSETS, Vector3.new(d, 0, 0))
	table.insert(SPOT_OFFSETS, Vector3.new(-d, 0, 0))
	table.insert(SPOT_OFFSETS, Vector3.new(0, 0, d))
	table.insert(SPOT_OFFSETS, Vector3.new(0, 0, -d))
end

-- Picks a spot in the current room or any room behind the furthest player,
-- at least MIN_SPAWN_DISTANCE from everyone, preferring spots nobody can see.
-- With behindIdx (the first brute): a room behind `rear` (the rearmost player's room),
-- as close to room behindIdx as there is.
local function pickSpawnSpot(rooms, furthest, behindIdx, rear)
	local positions, ignore = {}, {}
	for _, plr in ipairs(Players:GetPlayers()) do
		local char, _, hrp = activeCharacter(plr)
		if hrp then
			table.insert(positions, hrp.Position)
			table.insert(ignore, char)
		end
	end
	if #positions == 0 then
		return nil
	end
	if M then
		table.insert(ignore, M.model)
	end

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	params.RespectCanCollide = true

	-- a spot inside solid ground (the dirt tunnels) or inside a solid part (passage stone, props) is no good
	local overlap = OverlapParams.new()
	overlap.RespectCanCollide = true
	local function blocked(spot)
		local p = spot + Vector3.new(0, 4, 0)
		local region = Region3.new(p - Vector3.new(2, 2, 2), p + Vector3.new(2, 2, 2)):ExpandToGrid(4)
		local _, occ = workspace.Terrain:ReadVoxels(region, 4)
		for _, plane in ipairs(occ) do
			for _, row in ipairs(plane) do
				for _, o in ipairs(row) do
					if o > 0.5 then
						return true
					end
				end
			end
		end
		return #workspace:GetPartBoundsInRadius(p, 2, overlap) > 0
	end

	-- Rolls whether it appears BEHIND the planks in the next room (ahead of the
	-- player) or in a room the player has already been through.
	local function collect(wantAhead)
		local out = {}
		for _, r in ipairs(rooms) do
			local roomOk
			if behindIdx then
				roomOk = r.idx < rear or (wantAhead and r.idx <= rear) -- (wantAhead here: nothing behind yet)
			elseif wantAhead then
				roomOk = r.idx == furthest + 1
			else
				roomOk = r.idx <= furthest
			end
			if roomOk then
				for _, off in ipairs(SPOT_OFFSETS) do
					local spot = r.center + off
					local nearest, seen = math.huge, false
					for _, p in ipairs(positions) do
						nearest = math.min(nearest, (p - spot).Magnitude)
						if not seen then
							local from = spot + Vector3.new(0, 5, 0)
							if workspace:Raycast(from, p - from, params) == nil then
								seen = true
							end
						end
					end
					if nearest >= MIN_SPAWN_DISTANCE and not blocked(spot) then
						table.insert(out, { spot = spot, dist = nearest, seen = seen, room = r.idx })
					end
				end
			end
		end
		return out
	end

	if behindIdx then
		local candidates = collect(false)
		if #candidates == 0 then
			candidates = collect(true) -- not enough rooms behind everyone yet: the rearmost one
		end
		if #candidates == 0 then
			return nil
		end
		table.sort(candidates, function(a, b)
			local da, db = math.abs(a.room - behindIdx), math.abs(b.room - behindIdx)
			if da ~= db then
				return da < db -- as near the wanted room as possible
			end
			if a.seen ~= b.seen then
				return not a.seen -- then out of sight
			end
			return a.dist > b.dist -- then as far from everyone as possible
		end)
		return candidates[1].spot, candidates[1].room
	end

	local ahead = CAN_SPAWN_AHEAD and rng:NextNumber() < SPAWN_AHEAD_CHANCE
	local candidates = collect(ahead)
	if #candidates == 0 then
		candidates = collect(not ahead)
	end
	if #candidates == 0 then
		return nil
	end

	table.sort(candidates, function(a, b)
		if a.seen ~= b.seen then
			return not a.seen -- unseen spots first
		end
		return a.dist < b.dist -- then the closest
	end)
	local pick = candidates[rng:NextInteger(1, math.min(3, #candidates))]
	return pick.spot, pick.room
end

--// CHASING -----------------------------------------------------
local function nearestPlayer(m)
	local best, bestHrp, bestDist = nil, nil, math.huge
	for _, plr in ipairs(Players:GetPlayers()) do
		local _, _, hrp = activeCharacter(plr)
		if hrp then
			local d = (hrp.Position - m.root.Position).Magnitude
			if d < bestDist then
				best, bestHrp, bestDist = plr, hrp, d
			end
		end
	end
	return best, bestHrp, bestDist
end

-- The moment it notices a player: stand still and stare (if enabled), otherwise chase straight away
beginAggro = function(m)
	local target = nearestPlayer(m)
	if STARE_ENABLED and STARE_TIME > 0 then
		m.stareTarget = target
		m.stareUntil = os.clock() + STARE_TIME
		m.hum.WalkSpeed = 0
		m.hum:MoveTo(m.root.Position)
		m.model:SetAttribute("TargetUserId", target and target.UserId or nil)
		setState(m, "Stare")
		dprint("noticed a player: staring for", STARE_TIME, "seconds")
	else
		m.hum.WalkSpeed = chaseSpeed()
		setState(m, "Chase")
		dprint("chasing!")
	end
end

-- Slowly turns the brute to face the player it is staring at
local function faceTarget(m)
	local hrp
	if m.stareTarget then
		local _, _, h = activeCharacter(m.stareTarget)
		hrp = h
	end
	if not hrp then
		local plr, h = nearestPlayer(m)
		hrp = h
		m.stareTarget = plr
	end
	if not hrp then
		return
	end
	local pos = m.root.Position
	local flatTarget = Vector3.new(hrp.Position.X, pos.Y, hrp.Position.Z)
	if (flatTarget - pos).Magnitude < 0.5 then
		return
	end
	m.root.CFrame = m.root.CFrame:Lerp(CFrame.lookAt(pos, flatTarget), 0.35)
	m.root.AssemblyAngularVelocity = Vector3.zero
end

local function hasLineOfSight(m, targetChar, targetPos)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { m.model, targetChar }
	params.RespectCanCollide = true
	local from = m.root.Position + Vector3.new(0, 2, 0)
	return workspace:Raycast(from, targetPos - from, params) == nil
end

local function computePath(m, targetPos)
	local feet = Vector3.new(m.root.Position.X, m.root.Position.Y - LEG_TOTAL, m.root.Position.Z)
	local goal = targetPos - Vector3.new(0, 3, 0)
	local ok = pcall(function()
		m.path:ComputeAsync(feet, goal)
	end)
	if ok and m.path.Status == Enum.PathStatus.Success then
		return m.path:GetWaypoints()
	end
	return nil
end

--// PLANKS ------------------------------------------------------
-- The pathfinder is told it may walk straight through planks (it will break
-- them when it gets there). Planks that are already broken have CanCollide
-- off, so they never block anything anyway.
local BARRIER_TAG = "PlankBarrier"

local function allowPathThroughPlanks(hb)
	local folder = hb.Parent
	if not folder then
		return
	end
	for _, c in ipairs(folder:GetChildren()) do
		if c.Name == "Plank" and not c:FindFirstChildOfClass("PathfindingModifier") then
			local mod = Instance.new("PathfindingModifier")
			mod.PassThrough = true
			mod.Parent = c
		end
	end
end

for _, hb in ipairs(CollectionService:GetTagged(BARRIER_TAG)) do
	allowPathThroughPlanks(hb)
end
CollectionService:GetInstanceAddedSignal(BARRIER_TAG):Connect(function(hb)
	task.defer(allowPathThroughPlanks, hb)
end)

local function intactPlanks(hb)
	local list = {}
	local folder = hb.Parent
	if folder then
		for _, c in ipairs(folder:GetChildren()) do
			if c.Name == "Plank" and c:IsA("BasePart") and c.Anchored then
				table.insert(list, c)
			end
		end
	end
	return list
end

-- Rips ONE random plank off the barrier. Returns how many are left.
local function breakOnePlank(hb, fromPos)
	local list = intactPlanks(hb)
	if #list == 0 then
		hb:Destroy()
		return 0
	end
	local p = list[rng:NextInteger(1, #list)]
	p.Anchored = false
	p.CanCollide = false
	local left = #list - 1
	-- the tomb generator snaps the plank in two and throws it, with the same
	-- crack / splinters / crash as when a player chops
	local soundEvent = game:GetService("ServerStorage"):FindFirstChild("PlankBreakSound")
	if soundEvent then
		p.Anchored = true -- held in place until it is broken apart
		p.Name = "BrokenPlank" -- (no longer counted as intact)
		soundEvent:Fire(p.Position, left <= 0, p, fromPos)
	else
		Debris:AddItem(p, 3)
	end
	if left <= 0 then
		hb:Destroy()
	end
	return left
end

-- The plank barrier the brute is standing at, if it is heading through it
local function nearestBarrier(m, aimPos)
	local pos = m.root.Position
	local look = Vector3.new(aimPos.X - pos.X, 0, aimPos.Z - pos.Z)
	if look.Magnitude < 1 then
		local lv = m.root.CFrame.LookVector
		look = Vector3.new(lv.X, 0, lv.Z)
	end
	look = look.Unit

	local best, bestDist = nil, BREAK_REACH
	for _, hb in ipairs(CollectionService:GetTagged(BARRIER_TAG)) do
		if hb.Parent and hb:IsA("BasePart") then
			local rel = hb.CFrame:PointToObjectSpace(pos)
			local half = hb.Size / 2
			local dx = math.max(math.abs(rel.X) - half.X, 0)
			local dz = math.max(math.abs(rel.Z) - half.Z, 0)
			local d = math.sqrt(dx * dx + dz * dz)
			if d < bestDist and math.abs(rel.Y) < half.Y + 8 then
				local off = hb.Position - pos
				local flat = Vector3.new(off.X, 0, off.Z)
				if d < 1 or (flat.Magnitude > 0.1 and flat.Unit:Dot(look) > 0.1) then
					if #intactPlanks(hb) > 0 then
						best, bestDist = hb, d
					end
				end
			end
		end
	end
	return best
end

local function faceAt(m, pos)
	local here = m.root.Position
	local flat = Vector3.new(pos.X, here.Y, pos.Z)
	if (flat - here).Magnitude < 0.5 then
		return
	end
	m.root.CFrame = m.root.CFrame:Lerp(CFrame.lookAt(here, flat), 0.3)
	m.root.AssemblyAngularVelocity = Vector3.zero
end

local function chaseStep(m, now)
	local target, tHrp, dist = nearestPlayer(m)
	if not target then
		if m.state ~= "Idle" then
			setState(m, "Idle")
		end
		m.hum:MoveTo(m.root.Position)
		return
	end

	if m.state ~= "Chase" and m.state ~= "Break" then
		m.hum.WalkSpeed = chaseSpeed()
		setState(m, "Chase")
	end

	local targetPos = tHrp.Position
	local moveTo = targetPos

	-- Stuck check: if it stops making progress while chasing, re-plan the route.
	-- It is skipped when it is right next to you (it is attacking, not stuck)
	-- and while it is breaking planks.
	if m.state == "Chase" and now >= m.rerouteUntil and now - m.lastStuckCheck >= STUCK_CHECK_INTERVAL then
		local moved = (m.root.Position - m.lastStuckPos).Magnitude
		if moved < STUCK_MOVE_THRESHOLD and dist > ATTACK_RANGE * 2.5 then
			m.stuckFor += STUCK_CHECK_INTERVAL
			if m.stuckFor >= STUCK_TIME then
				dprint("stuck: re-planning the route")
				m.waypoints = nil
				m.lastPath = 0
				m.wpIndex = 2
				m.rerouteUntil = now + STUCK_REROUTE_TIME
				m.stuckFor = 0
			end
		else
			m.stuckFor = 0
		end
		m.lastStuckPos = m.root.Position
		m.lastStuckCheck = now
	end
	local rerouting = now < m.rerouteUntil

	-- Close with a clear view: run straight at them. Otherwise follow a path
	-- (far away it re-plans a little less often, which keeps long chases cheap).
	if not rerouting and dist < DIRECT_CHASE_RANGE and hasLineOfSight(m, target.Character, targetPos) then
		m.waypoints = nil
	else
		local refresh = dist > 120 and PATH_REFRESH * 2 or PATH_REFRESH
		if not m.waypoints or now - m.lastPath > refresh then
			m.waypoints = computePath(m, targetPos)
			m.lastPath = now
			m.wpIndex = 2
		end
		if m.waypoints and #m.waypoints > 1 then
			while m.wpIndex < #m.waypoints do
				local wp = m.waypoints[m.wpIndex].Position
				local flat = Vector3.new(wp.X - m.root.Position.X, 0, wp.Z - m.root.Position.Z).Magnitude
				if flat < 3.5 then
					m.wpIndex += 1
				else
					break
				end
			end
			moveTo = m.waypoints[math.min(m.wpIndex, #m.waypoints)].Position
		end
	end

	-- Planks in the way: stop and tear them off one at a time
	if BREAK_PLANKS then
		local hb = nearestBarrier(m, moveTo)
		if hb then
			if m.state ~= "Break" then
				setState(m, "Break")
				m.nextBreak = now + 0.5
				dprint("planks in the way: breaking through, one every", BREAK_INTERVAL, "seconds")
			end
			m.hum:MoveTo(m.root.Position)
			m.stuckFor = 0
			m.lastStuckPos = m.root.Position
			m.lastStuckCheck = now
			faceAt(m, hb.Position)
			if now >= m.nextBreak then
				m.nextBreak = now + BREAK_INTERVAL
				local left = breakOnePlank(hb, m.root.Position)
				m.model:SetAttribute("BreakCount", (m.model:GetAttribute("BreakCount") or 0) + 1)
				dprint("broke a plank,", left, "left")
			end
			return
		elseif m.state == "Break" then
			setState(m, "Chase")
			dprint("through! chasing")
		end
	end

	-- right on top of you (or mid-swing): plant its feet and face you instead of walking into you
	local flat = Vector3.new(targetPos.X - m.root.Position.X, 0, targetPos.Z - m.root.Position.Z).Magnitude
	if flat <= STOP_DISTANCE or now < (m.swingUntil or 0) then
		m.hum:MoveTo(m.root.Position)
		faceAt(m, targetPos)
	else
		m.hum:MoveTo(moveTo)
	end

	-- Attack: wind up, then the blow lands ATTACK_WINDUP later if you are still in reach
	if flat <= ATTACK_RANGE and math.abs(targetPos.Y - m.root.Position.Y) < 8 and now >= m.nextAttack then
		m.nextAttack = now + ATTACK_COOLDOWN
		m.swingUntil = now + ATTACK_WINDUP + 0.15
		-- 1 = right overhead smash, 2 = left backhand, 3 = both claws slammed down
		local kind = rng:NextInteger(1, 3)
		m.model:SetAttribute("AttackKind", kind)
		m.model:SetAttribute("AttackCount", (m.model:GetAttribute("AttackCount") or 0) + 1)
		play(m, "attack")
		local model, root = m.model, m.root
		task.delay(ATTACK_WINDUP, function()
			if not model.Parent or m.state == "Blinded" then
				return
			end
			local char = target.Character
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			if not (hum and hrp and hum.Health > 0) then
				return
			end
			local off = hrp.Position - root.Position
			if Vector3.new(off.X, 0, off.Z).Magnitude > ATTACK_REACH or math.abs(off.Y) > 9 then
				return -- dodged
			end
			-- ("DamageTaken" is lowered by perks such as Iron Will)
			hum:TakeDamage(ATTACK_DAMAGE * (kind == 3 and 1.15 or 1) * (target:GetAttribute("DamageTaken") or 1))
			local dir = Vector3.new(off.X, 0, off.Z)
			dir = dir.Magnitude > 0.1 and dir.Unit or root.CFrame.LookVector
			-- sideways for the backhand, straight back for the others
			if kind == 2 then
				dir = (dir + root.CFrame.RightVector * -0.9).Unit
			end
			hitRemote:FireClient(target, dir, kind, KNOCKBACK)
		end)
	end
end

--// FLASHLIGHT --------------------------------------------------
local flashRemote = Instance.new("RemoteEvent")
flashRemote.Name = "FlashlightFlash"
flashRemote.Parent = ReplicatedStorage

local lastFlash = {}
flashRemote.OnServerEvent:Connect(function(plr, look, chargeTime)
	if typeof(look) ~= "Vector3" or look.Magnitude ~= look.Magnitude or look.Magnitude < 0.1 then
		return
	end
	local now = os.clock()
	if now - (lastFlash[plr] or 0) < 9.5 then -- the flash recharges for 10 s (a little slack for lag)
		return
	end
	lastFlash[plr] = now

	-- everyone else nearby hears the flash
	local flasher = plr.Character and plr.Character:FindFirstChild("Head")
	local sfx = ReplicatedStorage:FindFirstChild("SpinetinglerSFX")
	if flasher and sfx then
		for _, other in ipairs(Players:GetPlayers()) do
			if other ~= plr then
				sfx:FireClient(other, "flash", flasher.Position, typeof(chargeTime) == "number" and math.clamp(chargeTime, 0, 2) or 0)
			end
		end
	end

	local m = M
	local char, _, _ = activeCharacter(plr)
	local head = char and char:FindFirstChild("Head")
	if not (m and head and m.model.Parent) or m.state == "Blinded" or m.state == "Grace" then
		return
	end

	local origin = head.Position
	local toBrute = m.torso.Position - origin
	local dist = toBrute.Magnitude
	if dist > FLASH_RANGE or dist < 0.5 then
		return
	end

	local angle = math.deg(math.acos(math.clamp(look.Unit:Dot(toBrute.Unit), -1, 1)))
	if angle > FLASH_CONE then
		return
	end

	-- walls between the player and the brute block the light
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { char, m.model }
	params.RespectCanCollide = true
	if workspace:Raycast(origin, toBrute, params) then
		return
	end

	registerFlash(m)
end)

Players.PlayerRemoving:Connect(function(plr)
	lastFlash[plr] = nil
end)

--// CRAWLING UNDER LOW CEILINGS --------------------------------
-- In the tight passages the ceiling is low, so it drops onto all fours and crawls.
-- (BruteAnimation reads the "Crawl" attribute and poses it.)
local STAND_HIP_HEIGHT = LEG_TOTAL - ROOT_HALF
task.spawn(function()
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true
	while true do
		task.wait(0.15)
		for _, model in ipairs(CollectionService:GetTagged("Brute")) do
			local root = model:FindFirstChild("HumanoidRootPart")
			local hum = model:FindFirstChildOfClass("Humanoid")
			if root and hum and model.Parent then
				local ignore = { model }
				for _, plr in ipairs(Players:GetPlayers()) do
					if plr.Character then
						table.insert(ignore, plr.Character)
					end
				end
				params.FilterDescendantsInstances = ignore
				local floorY = root.Position.Y - hum.HipHeight - root.Size.Y / 2
				local look = root.CFrame.LookVector * Vector3.new(1, 0, 1)
				local low = false
				-- check right here and a few studs ahead, so it ducks before it gets there
				for _, ahead in ipairs({ 0, 4, 8 }) do
					local origin = Vector3.new(root.Position.X, floorY + 1.5, root.Position.Z) + look * ahead
					local hit = workspace:Raycast(origin, Vector3.new(0, LEG_TOTAL + 6, 0), params)
					if hit and hit.Position.Y - floorY < LEG_TOTAL + 4.5 then -- passages (10 studs) yes, doorways (14) no
						low = true
						break
					end
				end
				if low ~= (model:GetAttribute("Crawl") == true) then
					model:SetAttribute("Crawl", low)
					hum.HipHeight = low and CRAWL_HIP_HEIGHT or STAND_HIP_HEIGHT
				end
			end
		end
	end
end)

--// MAIN LOOP ---------------------------------------------------
local function rollInterval()
	local lo = math.max(1, math.floor(SPAWN_EVERY_MIN))
	local hi = math.max(lo, math.floor(SPAWN_EVERY_MAX))
	return rng:NextInteger(lo, hi)
end

local nextSpawnRoom = FIRST_SPAWN_ROOM -- the room that triggers the next appearance
local respawnAt = nil -- set when the brute got lost and needs replacing
local nextSpawnCheck = 0
local startTime = os.clock()
local warnedRooms = false
local lastWaitMessage = 0

task.spawn(function()
	while true do
		task.wait(0.1)
		local now = os.clock()
		local rooms = getRooms()

		if not rooms then
			if not warnedRooms and now - startTime > 15 then
				warnedRooms = true
				warn("[Brute] workspace.TombRooms was not found. Is the tomb generator a normal Script in ServerScriptService?")
			end
		else
			local furthest = furthestActiveRoom(rooms)

			-- Keep an existing brute running
			if M then
				if not M.model.Parent then
					M = nil
					respawnAt = now + RESPAWN_DELAY
				else
					local _, _, nearestDist = nearestPlayer(M)
					local fell = M.root.Position.Y < M.spawnY - 40
					local tooFar = nearestDist ~= math.huge and nearestDist > MAX_DISTANCE
					-- it may never set foot in the Stone Maze, and leaves if everyone it could chase went in
					local mazeRoom = Biomes.mazeRoomAt(M.root.Position)
					local nobody = false
					if nearestDist == math.huge then
						for _, plr in ipairs(Players:GetPlayers()) do
							nobody = nobody or Biomes.playerInMaze(plr)
						end
					end
					if mazeRoom or nobody then
						dprint(mazeRoom and "it wandered into the Stone Maze, removing it" or "nobody left it can reach, removing it")
						removeBrute()
						respawnAt = now + RESPAWN_DELAY
					elseif fell or tooFar then
						dprint("it got lost, removing it. A new one will appear soon")
						removeBrute()
						respawnAt = now + RESPAWN_DELAY
					elseif M.state == "Grace" then
						if now >= M.graceUntil then
							dprint("grace period over")
							beginAggro(M)
						end
					elseif M.state == "Stare" then
						faceTarget(M)
						if now >= M.stareUntil then
							M.model:SetAttribute("TargetUserId", nil)
							M.hum.WalkSpeed = chaseSpeed()
							setState(M, "Chase")
							dprint("chasing!")
						end
					elseif M.state ~= "Blinded" then
						chaseStep(M, now)
					end
				end
			end

			-- The first brute: only once FIRST_SPAWN_DELAY has passed since the game started
			if not firstSpawned and furthest > 0 then
				local started = gameStartedAt or (not WAIT_FOR_PLAYER_START and startTime) or nil
				if started and now >= started + FIRST_SPAWN_DELAY and now >= nextSpawnCheck then
					nextSpawnCheck = now + 1
					local rear = rearmostActiveRoom(rooms) or furthest
					local want = math.max(1, rear - FIRST_SPAWN_ROOMS_BEHIND)
					local spot, roomIdx = pickSpawnSpot(rooms, furthest, want, rear)
					if spot then
						dprint(("the first brute: rearmost player is in room %d, it appears in room %d"):format(rear, roomIdx))
						spawnBrute(spot, roomIdx)
						nextSpawnRoom = furthest + rollInterval()
						respawnAt = nil
						dprint("next one is due in room", nextSpawnRoom)
					elseif now - lastWaitMessage > 5 then
						lastWaitMessage = now
						dprint("the first brute is due but found no spot behind everyone yet")
					end
				end
			-- Decide whether a brute should appear
			elseif furthest > 0 and now >= nextSpawnCheck then
				local due = furthest >= nextSpawnRoom
				local respawnDue = M == nil and respawnAt ~= nil and now >= respawnAt

				if due and M and not REPLACE_EXISTING then
					-- one is already hunting: skip this one and schedule the next
					nextSpawnRoom = furthest + rollInterval()
				elseif due or respawnDue then
					nextSpawnCheck = now + 1
					local spot, roomIdx = pickSpawnSpot(rooms, furthest)
					if spot then
						if M then
							dprint("replacing the old brute")
							removeBrute()
						end
						spawnBrute(spot, roomIdx)
						nextSpawnRoom = furthest + rollInterval()
						respawnAt = nil
						dprint("next one is due in room", nextSpawnRoom)
					elseif now - lastWaitMessage > 5 then
						lastWaitMessage = now
						dprint("wants to appear but found no spot at least", MIN_SPAWN_DISTANCE, "studs away yet")
					end
				end
			elseif furthest == 0 and WAIT_FOR_PLAYER_START and not gameRunning and now - lastWaitMessage > 10 and now - startTime > 10 then
				lastWaitMessage = now
				dprint("waiting for every player to press Play:", ReplicatedStorage:GetAttribute("ReadyCount"), "/", ReplicatedStorage:GetAttribute("PlayerCount"))
			end
		end
	end
end)