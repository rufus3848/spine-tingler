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
	THE CYCLE (counted in ROOMS of progress, never in seconds):
	"Progress" is the furthest room any player has reached (TombGenerator's TombRoom attribute).
	1. GracePeriod: nothing hunts you for the first GRACE_ROOMS rooms (10).
	2. Chasing: it comes out in a room a living player is in and hunts them for a random
	   CHASE_ROOMS_MIN-CHASE_ROOMS_MAX rooms (6-10), rolled again every cycle.
	3. Despawning: it stops, pauses, then sinks smoothly into the floor.
	4. Underground: gone for UNDERGROUND_ROOMS rooms (4).
	5. ReappearanceCheck: a REAPPEAR_CHANCE roll (30%). Failed: another REAPPEAR_RETRY_ROOMS
	   rooms underground (4), then it rolls again, until it succeeds.
	6. GroundEmergence or WallEmergence (50/50): it rises out of the floor, or pushes out of a
	   wall and steps into the room. Then back to 2. It repeats until the round ends (RoundEnded).
	The cycle state is in the brute model's "State" attribute (and always in
	ReplicatedStorage's "BruteState", since there is no model while it is underground).
	What it is doing inside a chase (Grace / Stare / Chase / Break / Blinded / Idle) is in the
	model's "Action" attribute, which BruteAnimation and the other client scripts read.
	There is never more than one brute. It never attacks, flinches or pathfinds while it is
	sinking or emerging, and it never goes into the Stone Maze (Biomes).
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
local EntityIndex = require(game:GetService("ServerScriptService"):WaitForChild("EntityIndex"))
-- DIFFICULTY (ReplicatedStorage.DifficultyConfig, the tier voted on the street): read each time it's
-- used, never stored. Chase speed (speed), the reappear chance and rooms underground / chasing (spawn),
-- hearing and the straight-at-you range (detection), its blows (damage).
local Difficulty = require(ReplicatedStorage:WaitForChild("DifficultyConfig"))
local RunService = game:GetService("RunService")
local Debris = game:GetService("Debris")
local PhysicsService = game:GetService("PhysicsService")

if not RunService:IsServer() then
	warn("[Brute] This must be a normal Script in ServerScriptService, not a LocalScript.")
	return
end

--// CONFIG ------------------------------------------------------
local CHASE_SPEED = 27.3 -- (was 26: 5% faster)

-- THE CYCLE, counted in ROOMS (the furthest room any player has reached so far)
local GRACE_ROOMS = 10 -- rooms with no brute at the start of the round
local CHASE_ROOMS_MIN = 6 -- each chase lasts a random number of rooms between these two
local CHASE_ROOMS_MAX = 10
local UNDERGROUND_ROOMS = 4 -- rooms it stays hidden after sinking
local REAPPEAR_CHANCE = 0.25 -- chance (0-1) it comes back when those rooms are up (was 0.3)
local REAPPEAR_RETRY_ROOMS = 4 -- if it doesn't, it waits this many more rooms and rolls again
local WALL_EMERGE_CHANCE = 0.5 -- 0 = always out of the floor, 1 = always out of a wall

-- How it leaves (seconds)
local DESPAWN_PAUSE = 1.5 -- it stops dead and stands there this long
local SINK_TIME = 3 -- then sinks into the floor over this long

-- How it comes back (seconds)
local GROUND_RISE_TIME = 3 -- rising out of the floor (crouched, legs first, then it stands up)
local WALL_PUSH_TIME = 2.2 -- pushing out of the wall
local WALL_STEP_DISTANCE = 6 -- studs it then steps forward into the room
local WALL_STEP_SPEED = 8 -- walking speed for that step
local WALL_STEP_TIME = 1.5 -- gives up on the step after this long

-- Where it comes back: ONLY in a room a living player is standing in right now (picked at random
-- if players are in different rooms). If none of those rooms has space (Narrow Passages are too
-- low), it waits and tries again every second until one does.
local EMERGE_MIN_DISTANCE = 30 -- studs: it never comes out closer than this to any player
local EMERGE_MAX_DISTANCE = 140 -- studs: it prefers spots at most this far from the nearest player
local WALL_CLEARANCE = 14 -- studs of clear height it needs to stand up (and to push out of a wall)

-- Ground emergence effects (only when it rises out of the floor, never for the wall)
local GROUND_FX = true -- false = no dust, stones or rumble
local GROUND_FX_DUST_COLOR = Color3.fromRGB(64, 57, 49) -- dirty grey-brown
local GROUND_FX_DUST_DARK = Color3.fromRGB(38, 34, 30) -- what the dust darkens to as it fades
local GROUND_FX_STONES = 10 -- small stones thrown up (half at the start, half at the impact)
local GROUND_FX_RUMBLE = "rbxassetid://9112775181" -- the low rumble while it rises (a deep earth rumble)
local GROUND_FX_RUMBLE_VOLUME = 1.4
local GROUND_FX_IMPACT = "rbxassetid://9120950231" -- the heavy thud when its body is fully out
local GROUND_FX_IMPACT_VOLUME = 1.2
-- (the camera shake for nearby players is in BruteAnimation's CONFIG: EMERGE_SHAKE...)

-- TESTING HELPER: the brute stands still for this long after it has come out.
-- Set GRACE_PERIOD_ENABLED = false for the real game (it goes straight to the stare).
local GRACE_PERIOD_ENABLED = true
local GRACE_PERIOD = 2 -- seconds (was 4)
-- While a Singing Cultist is hunting (CultistAI), the brute is slower and waits longer:
local CULTIST_CHASE_SPEED = 18.9 -- (was 18: 5% faster)
local CULTIST_GRACE_PERIOD = 3 -- seconds (instead of GRACE_PERIOD; was 5)

-- When it notices a player it stops and stares at them before the chase begins.
-- (The player's camera slowly zooms in on its face while this happens.)
local STARE_ENABLED = true
local STARE_TIME = 3 -- seconds

-- If it ends up this far from everyone mid-chase (someone ran far ahead, it fell out of the
-- tomb), it sinks and comes straight back out near the players, with the same chase rooms left.
local MAX_DISTANCE = 1500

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
local EquipmentConfig = require(game:GetService("ReplicatedStorage"):WaitForChild("EquipmentConfig")) -- (FLASH: how fast each flashlight recharges)
local canFlash = require(game:GetService("ReplicatedStorage"):WaitForChild("ClassConfig")).canFlash -- (only the Priest)
local FLASH_CONE = 35 -- degrees either side of where you are looking

local ATTACK_DAMAGE = 34
local ATTACK_RANGE = 7.5 -- studs (flat, root to root): it starts a swing as soon as you are this close
local ATTACK_COOLDOWN = 1.25
local ATTACK_WINDUP = 0.34 -- seconds from the start of the swing to the hit (BruteAnimation matches this)
local ATTACK_REACH = 10 -- the hit lands if you are still this close (and not behind it) when the blow comes down
local STOP_DISTANCE = 4.5 -- it stops running this close, so it never climbs onto you
local TURN_RATE = 16 -- how fast it swings round to face you while planted (higher = snappier)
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
-- the room where the Host is holding its puzzle right now (HostAI sets it), or nil
local function hostPuzzleRoom()
	return game:GetService("ServerStorage"):GetAttribute("HostPuzzleRoom")
end

-- is the Host in room `idx` (waiting by the door or holding its game)? it never comes out there
local function hostInRoom(idx)
	if idx == hostPuzzleRoom() then
		return true
	end
	local folder = workspace:FindFirstChild("TombRooms")
	local room = folder and folder:FindFirstChild("Room_" .. tostring(idx))
	local enc = room and room:GetAttribute("HostEncounter")
	return enc ~= nil and enc ~= "Done"
end

local function cultistActive()
	return game:GetService("ServerStorage"):GetAttribute("CultistActive") == true
end
local function chaseSpeed()
	return Difficulty.speed(cultistActive() and CULTIST_CHASE_SPEED or CHASE_SPEED)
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
	-- a copy the clients can reach: HorrorDeathScreen poses its own local copy of it for the jumpscare
	local oldPuppet = ReplicatedStorage:FindFirstChild("BrutePuppet")
	if oldPuppet then
		oldPuppet:Destroy()
	end
	local puppet = RIG_TEMPLATE:Clone()
	puppet.Name = "BrutePuppet"
	puppet.Parent = ReplicatedStorage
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
		ReplicatedStorage:SetAttribute("GameRunning", true)
		-- (when the round started; the old "RUN. DON'T LET IT CATCH YOU." warning that read this is gone)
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
	-- players answering the Host's puzzle are off limits (HostAI sets InPuzzle)
	if plr:GetAttribute("InPuzzle") then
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

--// BRUTE STATE -----------------------------------------------
local M = nil -- the active brute (there is never more than one)
local beginAggro -- defined further down (starts the stare, then the chase)

-- What it is doing inside a chase: Grace / Stare / Chase / Break / Blinded / Idle (and
-- Despawn / Emerge / Step during a transition). Clients read the model's "Action".
local function setState(m, state)
	m.state = state
	m.model:SetAttribute("Action", state)
end

-- Where it is in the cycle: Inactive / GracePeriod / Chasing / Despawning / Underground /
-- ReappearanceCheck / GroundEmergence / WallEmergence / RoundEnded
local cycle = "Inactive"
local phaseEndRoom = nil -- the progress room that ends the current phase (shown for testing)
local function setCycle(state, endRoom)
	if state ~= cycle then
		dprint("cycle:", cycle, "->", state, endRoom and ("(until room " .. endRoom .. ")") or "")
	end
	cycle = state
	phaseEndRoom = endRoom
	ReplicatedStorage:SetAttribute("BruteState", state)
	ReplicatedStorage:SetAttribute("BrutePhaseEndRoom", endRoom)
	if M and M.model.Parent then
		M.model:SetAttribute("State", state)
	end
end
setCycle("Inactive")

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
	if M and cycle == "Chasing" and M.hum.WalkSpeed > 0 then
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
		if M == m and m.model.Parent and cycle == "Chasing" and m.state == "Blinded" then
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

-- Builds the brute at `cf` (the HumanoidRootPart's CFrame), held in place (anchored) for its
-- emergence. finishEmerge lets go of it. There is never more than one: any other is removed.
local function spawnBrute(cf)
	removeBrute()
	for _, other in ipairs(CollectionService:GetTagged("Brute")) do
		if other:IsA("Model") and other.Parent then
			other:Destroy()
		end
	end

	local model, hum, root, torso
	if MESH_RIG then
		model, hum, root, torso = buildMeshBrute()
	else
		model, hum, root, torso = buildBrute()
	end
	root.Anchored = true
	model:PivotTo(cf)
	hum.WalkSpeed = 0

	-- STAYING ON ITS FEET. It used to tip over now and then as it appeared: its Humanoid could
	-- drop into the FallingDown / Ragdoll / PlatformStanding states (a bump from a wall, prop or
	-- the floor as physics took over), and nothing held its body upright. Those states are
	-- switched off, and a soft upright constraint keeps it standing; it can still turn, walk,
	-- crawl, climb steps and attack as normal. (release() lets go of it cleanly after emerging.)
	for _, st in ipairs({
		Enum.HumanoidStateType.FallingDown,
		Enum.HumanoidStateType.Ragdoll,
		Enum.HumanoidStateType.PlatformStanding,
		Enum.HumanoidStateType.Seated,
		Enum.HumanoidStateType.Swimming,
		Enum.HumanoidStateType.Climbing,
		Enum.HumanoidStateType.Flying,
		Enum.HumanoidStateType.StrafingNoPhysics,
	}) do
		hum:SetStateEnabled(st, false)
	end
	hum.PlatformStand = false
	hum.AutoRotate = true
	-- (No AlignOrientation "KeepUpright" any more: it fought the Humanoid's own drive, so the
	-- brute took ~3 seconds to reach full speed and slid about. With the tipping states switched
	-- off above, the Humanoid keeps it upright on its own.)
	model:SetAttribute("Crawl", false)
	model:SetAttribute("Action", "Emerge")
	model:SetAttribute("FlashCount", 0)
	model:SetAttribute("AttackCount", 0)
	model:SetAttribute("BreakCount", 0)
	model.Parent = workspace
	intoGroup(model, "Brute")
	CollectionService:AddTag(model, "Brute")

	local m = {
		model = model,
		hum = hum,
		root = root,
		torso = torso,
		state = "Emerge",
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
			Costs = { ModFire = math.huge }, -- (fire from a Molotov / Incendiary Grenade: never through it)
		}),
		sounds = {
			spawn = addSound(root, SOUNDS.spawn, 1),
			flinch = addSound(root, SOUNDS.flinch, 0.9),
			blinded = addSound(root, SOUNDS.blinded, 1),
			attack = addSound(root, SOUNDS.attack, 1),
		},
	}

	local breath = addSound(root, SOUNDS.breath, 0.7, true)
	if breath then
		breath:Play()
	end
	play(m, "spawn")

	M = m
	model:SetAttribute("State", cycle)
	return m
end

-- After it has come out: it stands still for the grace period (seconds), then stares, then chases
local function beginGrace(m)
	local grace = cultistActive() and CULTIST_GRACE_PERIOD or GRACE_PERIOD
	if GRACE_PERIOD_ENABLED and grace > 0 then
		m.graceUntil = os.clock() + grace
		m.hum.WalkSpeed = 0
		setState(m, "Grace")
		dprint("out - it starts chasing in", grace, "seconds")
	else
		beginAggro(m)
	end
end

--// SINKING AND EMERGING ----------------------------------------
local function smoothstep(k)
	return k * k * (3 - 2 * k)
end

-- Slides the (anchored) brute from one CFrame to another. The whole body moves as one piece, so
-- nothing stretches. Returns false if the brute was removed meanwhile.
local function slide(m, from, to, duration)
	local t0 = os.clock()
	while true do
		if M ~= m or not m.model.Parent then
			return false
		end
		local k = math.min((os.clock() - t0) / math.max(duration, 0.01), 1)
		m.root.CFrame = from:Lerp(to, smoothstep(k))
		if k >= 1 then
			return true
		end
		RunService.Heartbeat:Wait()
	end
end

-- A puff of grit where it breaks out of the floor or a wall
local function dustBurst(pos, normal)
	local p = Instance.new("Part")
	p.Name = "BruteDust"
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Transparency = 1
	p.Size = Vector3.new(6, 0.2, 6)
	p.CFrame = CFrame.lookAt(pos, pos + normal) * CFrame.Angles(-math.pi / 2, 0, 0)
	local e = Instance.new("ParticleEmitter")
	e.Texture = "rbxasset://textures/particles/smoke_main.dds"
	e.Color = ColorSequence.new(Color3.fromRGB(70, 62, 52))
	e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 1) })
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 2), NumberSequenceKeypoint.new(1, 6) })
	e.Lifetime = NumberRange.new(1.5, 3)
	e.Speed = NumberRange.new(2, 7)
	e.SpreadAngle = Vector2.new(60, 60)
	e.Drag = 2
	e.Rate = 0
	e.Parent = p
	p.Parent = workspace
	e:Emit(45)
	Debris:AddItem(p, 4)
end

-- How tall the body is (so it sinks / rises all the way)
local function bodyHeight(m)
	local _, size = m.model:GetBoundingBox()
	return math.max(size.Y, LEG_TOTAL + 4)
end

-- Despawning: it stops dead, pauses, then sinks into the floor and is removed. No damage and
-- no pathfinding meanwhile. `after` runs once it has gone.
local busy = false -- a sink / emergence is playing (the main loop leaves the brute alone)
local function despawn(after)
	local m = M
	if not m or not m.model.Parent then
		removeBrute()
		after()
		return
	end
	busy = true
	setCycle("Despawning")
	setState(m, "Despawn")
	m.model:SetAttribute("TargetUserId", nil)
	m.waypoints = nil
	m.hum.WalkSpeed = 0
	m.hum:MoveTo(m.root.Position)
	task.spawn(function()
		task.wait(DESPAWN_PAUSE)
		if M == m and m.model.Parent then
			local start = m.root.CFrame
			m.root.AssemblyLinearVelocity = Vector3.zero
			m.root.Anchored = true
			dustBurst(start.Position - Vector3.new(0, LEG_TOTAL - 0.2, 0), Vector3.yAxis)
			slide(m, start, start - Vector3.new(0, bodyHeight(m) + 2, 0), SINK_TIME)
		end
		if M == m then
			removeBrute()
		end
		busy = false
		dprint("it sank into the floor")
		after()
	end)
end

-- GROUND EMERGENCE EFFECTS: dust, grit, a few small stones, a low rumble, then a heavy impact
-- and a slow dust cloud when its body is fully out. They are made here on the server, so every
-- player nearby sees and hears them; BruteAnimation shakes the camera of players within its
-- EMERGE_SHAKE_RANGE. Everything removes itself after a few seconds. (Wall emergence keeps its
-- own small puff of grit and never plays these.)
local SMOKE_TEXTURE = "rbxasset://textures/particles/smoke_main.dds"

local function emitter(parent, props)
	local e = Instance.new("ParticleEmitter")
	e.Rate = 0
	e.LightInfluence = 1 -- lit by the tomb's own (dim) light, so it never glows
	e.LightEmission = 0
	e.EmissionDirection = Enum.NormalId.Top
	for k, v in pairs(props) do
		e[k] = v
	end
	e.Parent = parent
	return e
end

local function dustSequence()
	return ColorSequence.new(GROUND_FX_DUST_COLOR, GROUND_FX_DUST_DARK)
end

-- small stones thrown up out of the floor (they never collide with players)
local function throwStones(pos, count)
	for _ = 1, count do
		local r = Instance.new("Part")
		r.Name = "BruteDebris"
		local s = rng:NextNumber(0.25, 0.65)
		r.Size = Vector3.new(s, s * rng:NextNumber(0.6, 1), s * rng:NextNumber(0.7, 1.2))
		r.Material = Enum.Material.Slate
		r.Color = Color3.fromRGB(rng:NextInteger(46, 64), rng:NextInteger(42, 56), rng:NextInteger(36, 48))
		r.CanQuery = false
		r.CanTouch = false
		r.CastShadow = false
		r.CollisionGroup = "Brute" -- (the Brute's group never collides with players)
		local a = rng:NextNumber(0, math.pi * 2)
		local out = Vector3.new(math.cos(a), 0, math.sin(a))
		r.CFrame = CFrame.new(pos + out * rng:NextNumber(0.5, 2.5) + Vector3.new(0, 0.6, 0))
			* CFrame.Angles(rng:NextNumber(0, 6), rng:NextNumber(0, 6), 0)
		r.Parent = workspace
		r.AssemblyLinearVelocity = out * rng:NextNumber(4, 10) + Vector3.new(0, rng:NextNumber(10, 20), 0)
		r.AssemblyAngularVelocity = Vector3.new(rng:NextNumber(-8, 8), rng:NextNumber(-8, 8), rng:NextNumber(-8, 8))
		Debris:AddItem(r, rng:NextNumber(2.5, 3.5))
	end
end

-- Starts the effects at `pos` (the floor point). Returns { impact = fn, stop = fn }.
local function groundEmergeFx(pos)
	if not GROUND_FX then
		return { impact = function() end, stop = function() end }
	end
	local holder = Instance.new("Part")
	holder.Name = "BruteEmergeFx"
	holder.Anchored = true
	holder.CanCollide = false
	holder.CanQuery = false
	holder.CanTouch = false
	holder.CastShadow = false
	holder.Transparency = 1
	holder.Size = Vector3.new(7, 0.2, 7)
	holder.CFrame = CFrame.new(pos + Vector3.new(0, 0.15, 0))

	-- the first burst of dust as the floor breaks
	local burst = emitter(holder, {
		Texture = SMOKE_TEXTURE,
		Color = dustSequence(),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.5), NumberSequenceKeypoint.new(1, 5) }),
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.45), NumberSequenceKeypoint.new(1, 1) }),
		Lifetime = NumberRange.new(1.2, 2.5),
		Speed = NumberRange.new(4, 9),
		SpreadAngle = Vector2.new(70, 70),
		Drag = 3,
		Acceleration = Vector3.new(0, -2, 0),
		Rotation = NumberRange.new(0, 360),
		RotSpeed = NumberRange.new(-40, 40),
	})
	-- the steady dust while it pushes itself up
	local rising = emitter(holder, {
		Texture = SMOKE_TEXTURE,
		Color = dustSequence(),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 3.5) }),
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.55), NumberSequenceKeypoint.new(1, 1) }),
		Lifetime = NumberRange.new(1, 2),
		Speed = NumberRange.new(1, 3),
		SpreadAngle = Vector2.new(50, 50),
		Drag = 2,
		Rotation = NumberRange.new(0, 360),
		RotSpeed = NumberRange.new(-25, 25),
	})
	-- fine grit and gravel that falls straight back down
	local grit = emitter(holder, {
		Color = ColorSequence.new(Color3.fromRGB(44, 39, 34)),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.18), NumberSequenceKeypoint.new(1, 0.1) }),
		Lifetime = NumberRange.new(0.6, 1.1),
		Speed = NumberRange.new(9, 17),
		SpreadAngle = Vector2.new(35, 35),
		Acceleration = Vector3.new(0, -60, 0),
	})
	-- the ring of dust pushed out along the floor when its body lands
	local ring = emitter(holder, {
		Texture = SMOKE_TEXTURE,
		Color = dustSequence(),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 2), NumberSequenceKeypoint.new(1, 7) }),
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.4), NumberSequenceKeypoint.new(1, 1) }),
		Lifetime = NumberRange.new(1, 2),
		Speed = NumberRange.new(10, 16),
		SpreadAngle = Vector2.new(85, 85),
		Drag = 4,
		Rotation = NumberRange.new(0, 360),
	})
	-- the slow cloud that hangs there and fades
	local cloud = emitter(holder, {
		Texture = SMOKE_TEXTURE,
		Color = dustSequence(),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 6), NumberSequenceKeypoint.new(1, 12) }),
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.65), NumberSequenceKeypoint.new(1, 1) }),
		Lifetime = NumberRange.new(4, 6),
		Speed = NumberRange.new(0.3, 1.2),
		SpreadAngle = Vector2.new(80, 80),
		Acceleration = Vector3.new(0, 0.4, 0),
		Rotation = NumberRange.new(0, 360),
		RotSpeed = NumberRange.new(-10, 10),
	})

	local rumble = addSound(holder, GROUND_FX_RUMBLE, GROUND_FX_RUMBLE_VOLUME, true)
	if rumble then
		rumble.PlaybackSpeed = 0.75 -- lower and heavier
		rumble.RollOffMinDistance = 12
		rumble.RollOffMaxDistance = 140
	end
	local thud = addSound(holder, GROUND_FX_IMPACT, GROUND_FX_IMPACT_VOLUME)
	if thud then
		thud.PlaybackSpeed = 0.8
		thud.RollOffMinDistance = 12
		thud.RollOffMaxDistance = 140
	end

	holder.Parent = workspace
	Debris:AddItem(holder, GROUND_RISE_TIME + 9) -- (whatever happens, it all goes)
	burst:Emit(35)
	grit:Emit(25)
	throwStones(pos, math.ceil(GROUND_FX_STONES / 2))
	rising.Rate = 20
	if rumble then
		rumble:Play()
	end

	local function fadeRumble()
		if rumble then
			game:GetService("TweenService"):Create(rumble, TweenInfo.new(1.5), { Volume = 0 }):Play()
		end
	end
	return {
		impact = function()
			rising.Rate = 0
			ring:Emit(30)
			cloud:Emit(8)
			grit:Emit(15)
			throwStones(pos, math.floor(GROUND_FX_STONES / 2))
			if thud then
				thud:Play()
			end
			fadeRumble()
		end,
		stop = function()
			rising.Rate = 0
			fadeRumble()
		end,
	}
end

-- Lets go of the (anchored) brute: stood exactly upright at `cf`, nothing moving, normal walking
-- state, simulated by the server. Before this it was held in place for the whole emergence.
local function release(m, cf)
	local look = cf.LookVector * Vector3.new(1, 0, 1)
	if look.Magnitude < 0.1 then
		look = Vector3.zAxis
	end
	m.root.CFrame = CFrame.lookAt(cf.Position, cf.Position + look.Unit)
	m.root.AssemblyLinearVelocity = Vector3.zero
	m.root.AssemblyAngularVelocity = Vector3.zero
	m.hum.PlatformStand = false
	m.hum.Sit = false
	m.root.Anchored = false
	pcall(function()
		m.root:SetNetworkOwner(nil) -- the server simulates it, so it never lags
	end)
	m.hum:ChangeState(Enum.HumanoidStateType.Running)
end

-- Starts the chase once it is out and standing
local function finishEmerge(m, chaseEnd)
	release(m, m.root.CFrame)
	m.hum:MoveTo(m.root.Position)
	m.spawnY = m.root.Position.Y
	m.lastStuckPos = m.root.Position
	m.lastStuckCheck = os.clock()
	m.stuckFor = 0
	setCycle("Chasing", chaseEnd)
	beginGrace(m)
end

-- Ground: it rises out of the floor crouched over its legs, then stands up.
-- Wall: it pushes out of the wall, then steps forward into the room.
local function emerge(spot, chaseEnd)
	busy = true
	local standRoot = CFrame.lookAt(spot.stand + Vector3.new(0, LEG_TOTAL, 0), spot.stand + Vector3.new(spot.face.X, LEG_TOTAL, spot.face.Z))
	local m
	if spot.kind == "wall" then
		local n = spot.normal
		local y = Vector3.new(0, LEG_TOTAL, 0)
		local inWall = CFrame.lookAt(spot.hit - n * 3.5 + y, spot.hit + n * 10 + y)
		local out = CFrame.lookAt(spot.hit + n * 3.5 + y, spot.hit + n * 10 + y)
		setCycle("WallEmergence", chaseEnd)
		m = spawnBrute(inWall)
		dprint(("comes out of a wall in room %d"):format(spot.room))
		dustBurst(spot.hit + n * 0.5 + Vector3.new(0, 5, 0), n)
		if slide(m, inWall, out, WALL_PUSH_TIME) then
			-- the step into the room: walking, but still no attacks or pathfinding
			release(m, out)
			setState(m, "Step")
			m.hum.WalkSpeed = WALL_STEP_SPEED
			m.hum:MoveTo(spot.stand)
			local t0 = os.clock()
			while M == m and m.model.Parent and os.clock() - t0 < WALL_STEP_TIME do
				local off = spot.stand - m.root.Position
				if Vector3.new(off.X, 0, off.Z).Magnitude < 1.5 then
					break
				end
				task.wait(0.05)
			end
		end
	else
		local below = standRoot - Vector3.new(0, LEG_TOTAL + 9, 0)
		setCycle("GroundEmergence", chaseEnd)
		m = spawnBrute(below)
		below = standRoot - Vector3.new(0, bodyHeight(m) + 1, 0)
		m.root.CFrame = below
		dprint(("rises out of the floor in room %d"):format(spot.room))
		-- (BruteAnimation shakes nearby cameras from these)
		m.model:SetAttribute("EmergeFrom", spot.stand)
		m.model:SetAttribute("EmergeTime", GROUND_RISE_TIME)
		m.model:SetAttribute("EmergeAt", workspace:GetServerTimeNow())
		local fx = groundEmergeFx(spot.stand)
		if slide(m, below, standRoot, GROUND_RISE_TIME) then
			fx.impact()
		else
			fx.stop()
		end
	end
	busy = false
	if M == m and m.model.Parent then
		finishEmerge(m, chaseEnd)
		return true
	end
	return false
end

--// WHERE IT COMES OUT ------------------------------------------
local GRID_STEP = 6.5 -- studs between the floor spots it tries in a room
local SIDES = { Vector3.xAxis, -Vector3.xAxis, Vector3.zAxis, -Vector3.zAxis }

local function shuffle(list)
	for i = #list, 2, -1 do
		local j = rng:NextInteger(1, i)
		list[i], list[j] = list[j], list[i]
	end
end

-- the room (from getRooms) that `pos` is standing in, or nil (in a passage between rooms, say)
local function roomAt(rooms, pos)
	for _, r in ipairs(rooms) do
		local off = pos - r.center
		if math.abs(off.X) <= r.half and math.abs(off.Z) <= r.half and off.Y > -8 and off.Y < 40 then
			return r
		end
	end
	return nil
end

-- OCCUPIED ROOMS ONLY: it may only come out in a room that a living (standing, not downed)
-- player is standing in right now. Each player's room is worked out from where their body
-- actually is, against the generated rooms (the Stone Maze is never one of them). Several
-- players in one room count as one room. The rooms are tried in random order; the first one
-- with a good spot wins: enough clearance, at least EMERGE_MIN_DISTANCE from every player, and
-- a path from it to the nearest player. wantWall = a spot in front of a wall it can push out of.
-- Returns nil if no occupied room has one right now (the main loop tries again a second later).
local function pickEmergeSpot(rooms, wantWall)
	local positions, ignore, occupied, seen = {}, {}, {}, {}
	for _, plr in ipairs(Players:GetPlayers()) do
		local char, _, hrp = activeCharacter(plr)
		if hrp and not char:GetAttribute("Downed") then
			table.insert(positions, hrp.Position)
			table.insert(ignore, char)
			local r = roomAt(rooms, hrp.Position)
			-- (never in the room where the Host is holding its game)
			if r and not seen[r.idx] and not hostInRoom(r.idx) then
				seen[r.idx] = true
				table.insert(occupied, r)
			end
		end
	end
	if #occupied == 0 then
		return nil
	end
	shuffle(occupied)
	for _, d in ipairs(CollectionService:GetTagged("Brute")) do
		table.insert(ignore, d)
	end

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	params.RespectCanCollide = true
	local overlap = OverlapParams.new()
	overlap.FilterType = Enum.RaycastFilterType.Exclude
	overlap.FilterDescendantsInstances = ignore
	overlap.RespectCanCollide = true

	-- solid ground (the dirt tunnels) or a solid part (stone, props, bone walls) where it would stand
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
		return #workspace:GetPartBoundsInBox(CFrame.new(spot + Vector3.new(0, 6.5, 0)), Vector3.new(6, 11, 6), overlap) > 0
	end
	-- the floor under a point (nil if there is none close below)
	local function floorAt(p)
		local hit = workspace:Raycast(p + Vector3.new(0, 4, 0), Vector3.new(0, -10, 0), params)
		return hit and hit.Normal.Y > 0.7 and hit.Position or nil
	end
	-- room to stand up straight
	local function headroom(floor)
		return workspace:Raycast(floor + Vector3.new(0, 1, 0), Vector3.new(0, WALL_CLEARANCE, 0), params) == nil
	end
	local function nearestTo(p)
		local best = math.huge
		for _, q in ipairs(positions) do
			best = math.min(best, (q - p).Magnitude)
		end
		return best
	end
	local function seenFromPlayers(p)
		for _, q in ipairs(positions) do
			if workspace:Raycast(q, p - q, params) == nil then
				return true
			end
		end
		return false
	end
	local function insideRoom(r, p)
		local off = p - r.center
		return math.abs(off.X) <= r.half - 2 and math.abs(off.Z) <= r.half - 2
	end

	local function spotsIn(r)
		local out = {}
		if wantWall then
			for _, dir in ipairs(SIDES) do
				local side = Vector3.new(-dir.Z, 0, dir.X)
				for _, lateral in ipairs({ -24, -12, 12, 24 }) do
					local base = r.center + side * lateral
					local hit = workspace:Raycast(base + Vector3.new(0, 7, 0), dir * (r.half + 12), params)
					if hit and math.abs(hit.Normal.Y) < 0.3 then
						local n = Vector3.new(hit.Normal.X, 0, hit.Normal.Z).Unit
						local d0 = (hit.Position - (base + Vector3.new(0, 7, 0))).Magnitude
						-- the wall must be solid from the floor to WALL_CLEARANCE (not a doorway)
						local solid = true
						for _, h in ipairs({ 1.5, 4, WALL_CLEARANCE - 1 }) do
							local h2 = workspace:Raycast(base + Vector3.new(0, h, 0), dir * (r.half + 12), params)
							if not h2 or math.abs((h2.Position - (base + Vector3.new(0, h, 0))).Magnitude - d0) > 1.5 then
								solid = false
								break
							end
						end
						local wallPoint = Vector3.new(hit.Position.X, r.center.Y, hit.Position.Z)
						local stand = solid and floorAt(wallPoint + n * (3.5 + WALL_STEP_DISTANCE))
						if stand and insideRoom(r, stand) and headroom(stand) and not blocked(stand) then
							-- the strip of floor it pushes out over must be clear
							local mid = wallPoint + n * ((3.5 + WALL_STEP_DISTANCE) / 2 + 0.5) + Vector3.new(0, WALL_CLEARANCE / 2 + 1, 0)
							local box = CFrame.lookAt(mid, mid + n)
							local clear = #workspace:GetPartBoundsInBox(box, Vector3.new(7, WALL_CLEARANCE - 2, 3.5 + WALL_STEP_DISTANCE - 1), overlap) == 0
							-- and nobody may see the back of the wall it starts in
							local back = wallPoint - n * 5 + Vector3.new(0, 6, 0)
							local dist = nearestTo(stand)
							if clear and dist >= EMERGE_MIN_DISTANCE and not seenFromPlayers(back) then
								table.insert(out, {
									kind = "wall",
									stand = stand,
									hit = Vector3.new(hit.Position.X, stand.Y, hit.Position.Z),
									normal = n,
									face = n,
									room = r.idx,
									dist = dist,
								})
							end
						end
					end
				end
			end
		else
			local reach = r.half - 6
			for x = -reach, reach, GRID_STEP do
				for z = -reach, reach, GRID_STEP do
					local stand = floorAt(r.center + Vector3.new(x, 0, z))
					if stand and nearestTo(stand) >= EMERGE_MIN_DISTANCE and headroom(stand) and not blocked(stand) then
						table.insert(out, { kind = "ground", stand = stand, room = r.idx, dist = nearestTo(stand) })
					end
				end
			end
		end
		return out
	end

	local path = PathfindingService:CreatePath({
		AgentRadius = 2.5,
		AgentHeight = 9.5,
		AgentCanJump = false,
		AgentCanClimb = false,
	})
	for _, r in ipairs(occupied) do
		local out = spotsIn(r)
		-- a few spots at random, those within EMERGE_MAX_DISTANCE of a player first
		local near, far = {}, {}
		for _, s in ipairs(out) do
			table.insert(s.dist <= EMERGE_MAX_DISTANCE and near or far, s)
		end
		shuffle(near)
		shuffle(far)
		for _, s in ipairs(far) do
			table.insert(near, s)
		end
		local pool = {}
		for i = 1, math.min(4, #near) do
			table.insert(pool, near[i])
		end
		for _, spot in ipairs(pool) do
			-- face the nearest player
			local best, bestD = positions[1], math.huge
			for _, q in ipairs(positions) do
				local d = (q - spot.stand).Magnitude
				if d < bestD then
					best, bestD = q, d
				end
			end
			if spot.kind == "ground" then
				local f = Vector3.new(best.X - spot.stand.X, 0, best.Z - spot.stand.Z)
				spot.face = f.Magnitude > 0.1 and f.Unit or Vector3.zAxis
			end
			local ok = pcall(function()
				path:ComputeAsync(spot.stand + Vector3.new(0, 1, 0), best - Vector3.new(0, 3, 0))
			end)
			if ok and path.Status == Enum.PathStatus.Success then
				return spot
			end
		end
	end
	return nil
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

-- HEARING: ServerStorage.CreatureNoise (player, position, radius) is fired by loud things players do
-- (the Creature Tracker modification's pulse). If it is within earshot while chasing, it goes after
-- whoever made the noise for NOISE_FOCUS seconds instead of the nearest player.
local NOISE_FOCUS = 10
task.spawn(function()
	local ev = game:GetService("ServerStorage"):WaitForChild("CreatureNoise", 60)
	if not ev then
		return
	end
	ev.Event:Connect(function(plr, pos, radius)
		local m = M
		if not m or cycle ~= "Chasing" or typeof(pos) ~= "Vector3" or typeof(radius) ~= "number" then
			return
		end
		if (pos - m.root.Position).Magnitude <= Difficulty.range(radius) and activeCharacter(plr) then
			m.noiseTarget, m.noiseUntil = plr, os.clock() + NOISE_FOCUS
			m.waypoints, m.lastPath = nil, 0 -- (re-plan towards them right away)
			dprint("heard", plr.Name, "- going after them")
		end
	end)
end)

-- who it is after: whoever it heard (for a while), otherwise the nearest player
local function pickTarget(m)
	local p = m.noiseTarget
	if p and os.clock() < (m.noiseUntil or 0) then
		local _, _, hrp = activeCharacter(p)
		if hrp then
			return p, hrp, (hrp.Position - m.root.Position).Magnitude
		end
	end
	m.noiseTarget = nil
	return nearestPlayer(m)
end

-- FIRE (FireBlock parts: the Molotov / Incendiary Grenade). If its next few studs run into the fire
-- it stops and waits, glaring at you, until it burns out; if it is standing in it, it backs out.
-- Returns the fire zone, and the way out if it is inside one.
local function fireAhead(here, dir)
	for _, z in ipairs(CollectionService:GetTagged("FireBlock")) do
		local c = z.Position
		local r = (z:GetAttribute("Radius") or 6) + 2.5
		local fromFire = Vector3.new(here.X - c.X, 0, here.Z - c.Z)
		if fromFire.Magnitude < r then
			return z, fromFire.Magnitude > 0.1 and fromFire.Unit or -dir
		end
		local ahead = here + dir * 5
		if Vector3.new(ahead.X - c.X, 0, ahead.Z - c.Z).Magnitude < r then
			return z, nil
		end
	end
	return nil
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

-- Picks the player it is staring at (the Heartbeat driver turns it to face them)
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
	m.faceHrp = hrp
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

-- (the Heartbeat driver turns it there smoothly every frame)
local function faceAt(m, pos)
	m.faceGoal = pos
end

local function chaseStep(m, now)
	local target, tHrp, dist = pickTarget(m)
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
	if not rerouting and dist < Difficulty.range(DIRECT_CHASE_RANGE) and hasLineOfSight(m, target.Character, targetPos) then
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
			m.faceGoal = nil
			setState(m, "Chase")
			dprint("through! chasing")
		end
	end

	-- the Heartbeat driver (below) does the running, turning and swinging every frame
	m.target, m.targetHrp = target, tHrp
	m.drivePos = m.waypoints and moveTo or nil -- nil = straight at them
end

local function turnToward(m, pos, dt)
	local here = m.root.Position
	local flat = Vector3.new(pos.X - here.X, 0, pos.Z - here.Z)
	if flat.Magnitude < 0.5 then
		return
	end
	m.root.CFrame = m.root.CFrame:Lerp(CFrame.lookAt(here, here + flat), 1 - math.exp(-TURN_RATE * dt))
	m.root.AssemblyAngularVelocity = Vector3.zero
end

local function startAttack(m, target, now)

	-- Attack: wind up, then the blow lands ATTACK_WINDUP later if you are still in reach
	do
		m.nextAttack = now + ATTACK_COOLDOWN
		m.swingUntil = now + ATTACK_WINDUP + 0.2
		-- 1 = right overhead smash, 2 = left backhand, 3 = both claws slammed down
		local kind = rng:NextInteger(1, 3)
		m.model:SetAttribute("AttackKind", kind)
		m.model:SetAttribute("AttackCount", (m.model:GetAttribute("AttackCount") or 0) + 1)
		play(m, "attack")
		local model, root = m.model, m.root
		task.delay(ATTACK_WINDUP, function()
			if not model.Parent or M ~= m or m.state == "Blinded" or cycle ~= "Chasing" then
				return -- (blinded, sinking or gone: no damage)
			end
			local char = target.Character
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			if not (hum and hrp and hum.Health > 0) then
				return
			end
			if target:GetAttribute("InPuzzle") then
				return -- (they stepped into the Host's game mid-swing)
			end
			local off = hrp.Position - root.Position
			local flatOff = Vector3.new(off.X, 0, off.Z)
			if flatOff.Magnitude > ATTACK_REACH or math.abs(off.Y) > 9 then
				return -- dodged
			end
			local look = root.CFrame.LookVector * Vector3.new(1, 0, 1)
			if flatOff.Magnitude > 2.5 and look.Magnitude > 0.1 and flatOff.Unit:Dot(look.Unit) < -0.1 then
				return -- got round behind it
			end
			-- ("DamageTaken" is lowered by perks such as Iron Will)
			hum:TakeDamage(Difficulty.damage(ATTACK_DAMAGE * (kind == 3 and 1.15 or 1) * (target:GetAttribute("DamageTaken") or 1)))
			local dir = Vector3.new(off.X, 0, off.Z)
			dir = dir.Magnitude > 0.1 and dir.Unit or root.CFrame.LookVector
			-- sideways for the backhand, straight back for the others
			if kind == 2 then
				dir = (dir + root.CFrame.RightVector * -0.9).Unit
			end
			hitRemote:FireClient(target, dir, kind, KNOCKBACK)
			EntityIndex.discover(target, "Brute") -- (the Entity Index: it hit you)
		end)
	end
end

--// RUNNING, TURNING AND SWINGING (every physics frame) --------------
-- chaseStep (10 times a second) decides WHERE to go: straight at the target, or the next point
-- of the route. This drives it there every frame with Humanoid:Move, so it is at full speed at
-- once, follows you as you dodge instead of running at where you were a moment ago, plants its
-- feet next to you instead of coasting, and swings the moment you are in reach.
RunService.Heartbeat:Connect(function(dt)
	local m = M
	if not m or busy or not m.model.Parent or m.root.Anchored then
		return
	end
	local state = m.state
	local tHrp = m.targetHrp
	if cycle == "Chasing" and state == "Chase" and tHrp and tHrp.Parent and m.target and activeCharacter(m.target) then
		local now = os.clock()
		local here = m.root.Position
		local tPos = tHrp.Position
		local off = Vector3.new(tPos.X - here.X, 0, tPos.Z - here.Z)
		local dist = off.Magnitude
		if now < (m.swingUntil or 0) or dist <= STOP_DISTANCE then
			m.hum:Move(Vector3.zero)
			turnToward(m, tPos, dt)
		else
			local goal = m.drivePos or tPos
			local dir = Vector3.new(goal.X - here.X, 0, goal.Z - here.Z)
			if dir.Magnitude < 0.1 then
				dir = off
			end
			local fire, way = fireAhead(here, dir.Unit)
			if fire then
				m.hum:Move(way or Vector3.zero) -- (backs out of it, or waits at its edge)
				turnToward(m, tPos, dt)
			else
				m.hum:Move(dir.Unit)
			end
		end
		m.driving = true
		if dist <= ATTACK_RANGE and math.abs(tPos.Y - here.Y) < 9 and now >= m.nextAttack then
			startAttack(m, m.target, now)
		end
		return
	end
	if m.driving then
		m.driving = false
		m.hum:Move(Vector3.zero)
	end
	if state == "Stare" and m.faceHrp and m.faceHrp.Parent then
		turnToward(m, m.faceHrp.Position, dt)
	elseif state == "Break" and m.faceGoal then
		turnToward(m, m.faceGoal, dt)
	end
end)

--// FLASHLIGHT --------------------------------------------------
local flashRemote = Instance.new("RemoteEvent")
flashRemote.Name = "FlashlightFlash"
flashRemote.Parent = ReplicatedStorage

local lastFlash = {}
flashRemote.OnServerEvent:Connect(function(plr, look, chargeTime)
	if not canFlash(plr) then
		return
	end
	if typeof(look) ~= "Vector3" or look.Magnitude ~= look.Magnitude or look.Magnitude < 0.1 then
		return
	end
	-- the flash recharges for 10 s (a little slack for lag); a better flashlight is quicker
	-- (EquipmentConfig.FLASH), and a battery (LootTools: FlashRefillAt) recharges it at once
	local now = workspace:GetServerTimeNow()
	local gap = EquipmentConfig.flash(plr).recharge - 0.5
	local refill = plr:GetAttribute("FlashRefillAt")
	local last = lastFlash[plr] or -math.huge
	if now - last < gap and not (typeof(refill) == "number" and refill > last) then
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
	if not (m and head and m.model.Parent) or cycle ~= "Chasing" or m.state == "Blinded" or m.state == "Grace" then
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

-- FLARES AND THE CAMERA (LootTools): a burst of light at `pos` blinds it on the spot if it's within
-- `range` and nothing solid is in between (only while it's chasing, and not during its grace)
local flareFn = Instance.new("BindableFunction")
flareFn.Name = "BruteFlare"
flareFn.OnInvoke = function(plr, pos, range)
	local m = M
	if not (m and m.model.Parent) or cycle ~= "Chasing" or m.state == "Blinded" or m.state == "Grace"
		or typeof(pos) ~= "Vector3" or typeof(range) ~= "number" then
		return false
	end
	local to = m.torso.Position - pos
	if to.Magnitude > range then
		return false
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { m.model, plr and plr.Character }
	params.RespectCanCollide = true
	if workspace:Raycast(pos, to, params) then
		return false
	end
	dprint("a flare blinded it")
	blind(m)
	return true
end
flareFn.Parent = game:GetService("ServerStorage")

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
			local action = model:GetAttribute("Action")
			if root and model.Parent then
				EntityIndex.near("Brute", root.Position + Vector3.new(0, 2, 0), model) -- (the Entity Index: anyone close who can see it)
			end
			if root and hum and model.Parent and action ~= "Emerge" and action ~= "Despawn" then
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

--// MAIN LOOP: THE CYCLE ----------------------------------------
-- Progress = the furthest room any player in the game has reached (TombGenerator's TombRoom).
-- It only ever goes up, so going back, dying, a late joiner in room 1 or someone leaving never
-- winds the cycle back. Every phase ends when progress reaches its end room.
local progress = 0
local function updateProgress()
	for _, plr in ipairs(Players:GetPlayers()) do
		local r = plr:GetAttribute("TombRoom")
		if ready[plr] and typeof(r) == "number" and r > progress then
			progress = r
		end
	end
end

local function rollChaseRooms()
	local lo = math.max(1, math.floor(CHASE_ROOMS_MIN))
	local hi = math.max(lo, math.floor(CHASE_ROOMS_MAX))
	return Difficulty.stay(rng:NextInteger(lo, hi)) -- (longer chases on harder difficulties)
end

-- The round is over once everyone in it is really dead (SpinetinglerSession's countdown back to
-- the menu is running), or every player has left.
local function roundIsOver()
	if ReplicatedStorage:GetAttribute("AllDeadCountdown") ~= nil then
		return true
	end
	for _, plr in ipairs(Players:GetPlayers()) do
		if ready[plr] then
			return false
		end
	end
	return true
end

local emergePending = false -- it is due to come out and is looking for a spot
local emergeChaseEnd = nil -- the room that chase will end at
local catchUp = false -- it was lost mid-chase: come straight back out, no roll
local nextEmergeTry = 0
local startTime = os.clock()
local warnedRooms = false
local lastWaitMessage = 0

local function goUnderground(rooms)
	catchUp = false
	emergePending = false
	setCycle("Underground", progress + Difficulty.rooms(rooms)) -- (fewer rooms down on harder difficulties)
end

local function tryEmerge(rooms, now)
	if now < nextEmergeTry then
		return
	end
	if emergeChaseEnd and emergeChaseEnd <= progress then
		-- (it was coming back after getting lost, but its chase is already over)
		emergeChaseEnd = nil
		goUnderground(UNDERGROUND_ROOMS)
		return
	end
	nextEmergeTry = now + 1
	local wantWall = rng:NextNumber() < WALL_EMERGE_CHANCE
	local spot = pickEmergeSpot(rooms, wantWall) or pickEmergeSpot(rooms, not wantWall)
	if not spot then
		if now - lastWaitMessage > 5 then
			lastWaitMessage = now
			dprint("due to come out, but no room a living player is in has space for it yet (waiting)")
		end
		return
	end
	if cycle == "RoundEnded" then
		return
	end
	emergePending = false
	catchUp = false
	local chaseEnd = emergeChaseEnd or (progress + rollChaseRooms())
	emergeChaseEnd = nil
	dprint("it comes out: this chase lasts until room", chaseEnd)
	task.spawn(function()
		if not emerge(spot, chaseEnd) then
			goUnderground(UNDERGROUND_ROOMS) -- (it was removed while coming out)
		end
	end)
end

task.spawn(function()
	while true do
		task.wait(0.1)
		local now = os.clock()
		local rooms = getRooms()
		updateProgress()

		if not rooms then
			if not warnedRooms and now - startTime > 15 then
				warnedRooms = true
				warn("[Brute] workspace.TombRooms was not found. Is the tomb generator a normal Script in ServerScriptService?")
			end
		elseif not gameRunning then
			if WAIT_FOR_PLAYER_START and not gameStarting and now - lastWaitMessage > 10 and now - startTime > 10 then
				lastWaitMessage = now
				dprint("waiting for every player to press Play:", ReplicatedStorage:GetAttribute("ReadyCount"), "/", ReplicatedStorage:GetAttribute("PlayerCount"))
			end
		elseif busy then
			-- sinking or emerging: nothing else happens until it has finished
		elseif cycle == "RoundEnded" then
			-- the round is over: it stays gone
		elseif roundIsOver() then
			emergePending = false
			if M then
				despawn(function()
					setCycle("RoundEnded")
				end)
			else
				setCycle("RoundEnded")
			end
		elseif not M and cycle ~= "Inactive" and progress >= Biomes.DEEP_AT and progress < Biomes.DEEP_AT + 4 then
			-- Layer 2 has no brute, and it stays down for the first three rooms after it (the team climbs down one at a time)
		elseif cycle == "Inactive" then
			progress = math.max(progress, 1)
			setCycle("GracePeriod", progress + GRACE_ROOMS)
		elseif cycle == "GracePeriod" then
			if progress >= phaseEndRoom then
				tryEmerge(rooms, now) -- (the first appearance needs no roll)
			end
		elseif cycle == "Underground" then
			if progress >= phaseEndRoom then
				if catchUp then
					tryEmerge(rooms, now)
				else
					setCycle("ReappearanceCheck")
					if rng:NextNumber() < Difficulty.chance(REAPPEAR_CHANCE) then
						dprint("reappearance roll: it comes back")
						emergePending = true
					else
						dprint("reappearance roll: it stays down for", REAPPEAR_RETRY_ROOMS, "more rooms")
						goUnderground(REAPPEAR_RETRY_ROOMS)
					end
				end
			end
		elseif cycle == "ReappearanceCheck" then
			if emergePending then
				tryEmerge(rooms, now)
			else
				goUnderground(REAPPEAR_RETRY_ROOMS)
			end
		elseif cycle == "Chasing" then
			if not (M and M.model.Parent) then
				M = nil
				dprint("it vanished mid-chase: underground")
				goUnderground(UNDERGROUND_ROOMS)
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
				-- the Host's game: it may not set foot in that room, and if everyone it could chase
				-- is in there it sinks away and comes back out once they're done (chase rooms kept)
				local puzzleIdx = hostPuzzleRoom()
				local inPuzzleRoom = false
				local hidingInPuzzle = false
				if puzzleIdx then
					local r = roomAt(rooms, M.root.Position)
					inPuzzleRoom = r ~= nil and r.idx == puzzleIdx
					if nearestDist == math.huge then
						for _, plr in ipairs(Players:GetPlayers()) do
							hidingInPuzzle = hidingInPuzzle or plr:GetAttribute("InPuzzle") == true
						end
					end
				end
				if mazeRoom then
					dprint("it wandered into the Stone Maze, removing it")
					removeBrute()
					goUnderground(UNDERGROUND_ROOMS)
				elseif inPuzzleRoom or hidingInPuzzle then
					dprint("the Host's game is on: it sinks away until it's over")
					local chaseEnd = phaseEndRoom
					despawn(function()
						setCycle("Underground", progress)
						catchUp = true
						emergeChaseEnd = chaseEnd
					end)
				elseif progress >= phaseEndRoom or nobody then
					dprint(nobody and "nobody left it can reach: it sinks away" or "the chase is over: it sinks away")
					despawn(function()
						goUnderground(UNDERGROUND_ROOMS)
					end)
				elseif fell or tooFar then
					-- lost (fell out of the tomb, or the players are far away): straight back out near
					-- them, keeping the chase rooms it has left
					dprint("it got lost: it comes back out near the players")
					local chaseEnd = phaseEndRoom
					local function back()
						setCycle("Underground", progress)
						catchUp = true
						emergeChaseEnd = chaseEnd
					end
					if fell then
						removeBrute()
						back()
					else
						despawn(back)
					end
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
	end
end)

--// STUDIO TESTING ONLY ------------------------------------------
-- ServerStorage.BruteDebug:Invoke("spawn", studs) stands it up that far in front of the first
-- player and starts the chase straight away (no grace, no stare). Never exists in a live server.
if RunService:IsStudio() then
	local dbg = Instance.new("BindableFunction")
	dbg.Name = "BruteDebug"
	dbg.OnInvoke = function(cmd, arg)
		if cmd == "spawn" then
			for _, plr in ipairs(Players:GetPlayers()) do
				ready[plr] = true
			end
			gameStarting, gameRunning = true, true
			ReplicatedStorage:SetAttribute("GameRunning", true)
			local plr = Players:GetPlayers()[1]
			local hrp = plr and plr.Character and plr.Character:FindFirstChild("HumanoidRootPart")
			if not hrp then
				return "no player"
			end
			local look = hrp.CFrame.LookVector * Vector3.new(1, 0, 1)
			local at = hrp.Position + look.Unit * (arg or 30)
			local params = RaycastParams.new()
			params.FilterDescendantsInstances = { plr.Character }
			local hit = workspace:Raycast(at + Vector3.new(0, 4, 0), Vector3.new(0, -40, 0), params)
			local floorY = hit and hit.Position.Y or (hrp.Position.Y - 3)
			local pos = Vector3.new(at.X, floorY + LEG_TOTAL, at.Z)
			updateProgress()
			setCycle("Chasing", math.max(progress, 1) + 999)
			local m = spawnBrute(CFrame.lookAt(pos, Vector3.new(hrp.Position.X, pos.Y, hrp.Position.Z)))
			release(m, m.root.CFrame)
			m.spawnY = pos.Y
			m.hum.WalkSpeed = chaseSpeed()
			setState(m, "Chase")
			return "spawned"
		elseif cmd == "remove" then
			removeBrute()
			setCycle("Underground", progress + 999)
			return "removed"
		end
		return nil
	end
	dbg.Parent = game:GetService("ServerStorage")
end
