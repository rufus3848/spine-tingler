--[[
	SPINETINGLER - Intro Cutscene (server)
	------------------------------------------------------------
	SETUP: normal Script in ServerScriptService. Works with IntroCutsceneClient
	(LocalScript, StarterPlayerScripts). Nothing has to be built by hand.

	WHAT IT DOES:
	- Builds a dark Paris street directly above Room 1, with an open sewer hole in
	  the middle of the road. The hole is a real shaft: it goes straight down and
	  comes out through Room 1's ceiling. Players really fall into the real tomb.
	- When everyone has pressed Play (BruteAI decides that, then calls this script's
	  "PlayIntro" in ServerStorage), every player who is in the game is put in a
	  ring around the hole and frozen.
	- Every player's screen runs the same shots at the same moment (they all use the
	  server's clock): a wide shot of the street, a slow circle around the group, a
	  look straight down the hole, then everyone jumps in, one after another.
	- The server watches where each player is: when they are below Room 1's ceiling
	  they have landed. Anyone who hasn't landed in time (slow connection, stuck,
	  didn't jump) is simply put down in Room 1. Players who leave or die are dropped
	  from the list. Then everyone is spread out at the bottom of the shaft, the
	  controls come back and the game starts (BruteAI sets GameRunning).
	- Players who join while it is playing are not part of it: they stay on their
	  loading screen and start in Room 1 once the game is running.

	HOW THE SCREENS KNOW WHAT TO DO (no RemoteEvents needed, nothing to trust):
	  ReplicatedStorage attributes: IntroState ("Playing" / "Done"), IntroT0 (server
	  time the first shot starts), IntroHole (centre of the hole at street level),
	  IntroCeiling (height of the top of Room 1's ceiling), IntroJumpOpen (server time
	  players may jump).
	  Player attributes: InIntro (true while in the cutscene), IntroSpot (where they
	  stand), IntroAutoJump (server time they jump on their own if they haven't).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")

if not RunService:IsServer() then
	warn("[Intro] This must be a normal Script in ServerScriptService, not a LocalScript.")
	return
end

--// CONFIG ------------------------------------------------------
local ENABLED = true -- false: no cutscene, the game starts the old way

local SHAFT_DEPTH = 90 -- studs from the street down to the top of Room 1's ceiling
local HOLE_OFFSET = Vector3.new(0, 0, 8) -- where the shaft comes down in Room 1, from the room's centre
local HOLE_HALF = 6 -- half the width of the shaft (a 12 x 12 stud opening)
local GATHER_RADIUS = 10.5 -- how far from the middle of the hole the players stand

-- Timeline (seconds). The client script uses the same numbers it reads from here.
local LEAD_TIME = 1.5 -- between the server saying "go" and the first shot, so slow screens catch up
local JUMP_OPEN = 10.5 -- seconds into the cutscene when players are told to jump
local FIRST_AUTO_JUMP = 1.8 -- after that, the first player jumps on their own if they haven't yet
local JUMP_STAGGER = 0.7 -- gap between players jumping on their own
local MAX_STAGGER_TOTAL = 4.5 -- (with lots of players the gap shrinks so it never takes longer than this)
local LAND_TIMEOUT = 7 -- seconds after a player's own jump time: not landed by then = put down in Room 1
local MAX_INTRO_TIME = 45 -- whatever happens, the game starts this long after the cutscene began
local REVEAL_DELAY = 0.8 -- black pause at the bottom after the last player has landed

local DEBUG = true
--// END CONFIG --------------------------------------------------

local function dprint(...)
	if DEBUG then
		print("[Intro]", ...)
	end
end

local function now()
	return workspace:GetServerTimeNow()
end

local function up(y)
	return Vector3.new(0, y, 0)
end

--// THE STREET, THE HOLE AND THE SHAFT ----------------------------
-- Built once, as soon as Room 1 exists, so it has long arrived on every screen
-- by the time the cutscene starts.
local scene = nil -- { hole = Vector3 (street level), ceilingTop, ceilingBottom, floorY, land = Vector3, face = Vector3, room = Model }

local STONE = Color3.fromRGB(46, 43, 40)
local COBBLE = Color3.fromRGB(44, 42, 40)
local BRICK = Color3.fromRGB(52, 40, 34)
local IRON = Color3.fromRGB(30, 30, 32)
local WARM = Color3.fromRGB(255, 176, 92)

local function part(parent, name, size, cf, color, material, props)
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.CastShadow = true
	if props then
		for k, v in pairs(props) do
			p[k] = v
		end
	end
	p.Parent = parent
	return p
end

-- A flat slab with a square hole in it: four pieces around (hx, hz)
local function slabWithHole(parent, name, centre, sizeX, sizeZ, thick, hx, hz, half, color, material)
	local minX, maxX = centre.X - sizeX / 2, centre.X + sizeX / 2
	local minZ, maxZ = centre.Z - sizeZ / 2, centre.Z + sizeZ / 2
	local y = centre.Y
	local pieces = {
		{ minX, maxX, minZ, hz - half }, -- one side of the hole, full width
		{ minX, maxX, hz + half, maxZ }, -- the other side
		{ minX, hx - half, hz - half, hz + half }, -- left of the hole
		{ hx + half, maxX, hz - half, hz + half }, -- right of the hole
	}
	local made = {}
	for _, r in ipairs(pieces) do
		local w, d = r[2] - r[1], r[4] - r[3]
		if w > 0.05 and d > 0.05 then
			table.insert(made, part(parent, name, Vector3.new(w, thick, d), CFrame.new((r[1] + r[2]) / 2, y, (r[3] + r[4]) / 2), color, material))
		end
	end
	return made
end

local function streetLamp(parent, pos, facing, broken)
	part(parent, "LampPost", Vector3.new(0.7, 15, 0.7), CFrame.new(pos + up(7.5)), IRON, Enum.Material.Metal)
	part(parent, "LampBase", Vector3.new(1.4, 1.2, 1.4), CFrame.new(pos + up(0.6)), IRON, Enum.Material.Metal)
	local armEnd = pos + facing * 2.6 + up(14.6)
	part(parent, "LampArm", Vector3.new(0.35, 0.35, 2.8), CFrame.lookAt(pos + facing * 1.3 + up(14.6), armEnd), IRON, Enum.Material.Metal)
	local head = part(parent, "LampHead", Vector3.new(1.3, 1.6, 1.3), CFrame.new(armEnd - up(0.8)), Color3.fromRGB(255, 205, 140), Enum.Material.Neon, { Transparency = 0.15, CastShadow = false })
	local light = Instance.new("SpotLight")
	light.Face = Enum.NormalId.Bottom
	light.Angle = 110
	light.Range = 34
	light.Brightness = 2.2
	light.Color = WARM
	light.Shadows = true
	light.Parent = head
	local glow = Instance.new("PointLight")
	glow.Range = 12
	glow.Brightness = 0.8
	glow.Color = WARM
	glow.Parent = head
	if broken then
		-- this one is failing: the client script makes it stutter and buzz
		CollectionService:AddTag(head, "IntroBrokenLamp")
	end
end

local function facade(parent, centre, width, height, depth, faceDir, rng)
	local cf = CFrame.lookAt(centre, centre + faceDir)
	part(parent, "Building", Vector3.new(width, height, depth), cf, Color3.fromRGB(38 + rng:NextInteger(-6, 6), 34, 31), Enum.Material.Brick)
	-- rows of tall Paris windows, most dark, a few with a dim light behind them
	local front = cf * CFrame.new(0, 0, -depth / 2 - 0.05)
	for row = 0, math.floor((height - 10) / 9) do
		for col = -2, 2 do
			local x = col * (width / 5.5)
			local y = -height / 2 + 8 + row * 9
			if y < height / 2 - 4 then
				local lit = rng:NextNumber() < 0.12
				local w = part(parent, "Window", Vector3.new(2.6, 5, 0.2), front * CFrame.new(x, y, 0), lit and Color3.fromRGB(255, 190, 110) or Color3.fromRGB(10, 10, 12), lit and Enum.Material.Neon or Enum.Material.Glass, { Transparency = lit and 0.35 or 0, CastShadow = false })
				if lit then
					local l = Instance.new("PointLight")
					l.Range = 10
					l.Brightness = 0.5
					l.Color = WARM
					l.Parent = w
				end
			end
		end
	end
end

local function barrier(parent, cf)
	local plank = part(parent, "BarrierPlank", Vector3.new(6, 0.8, 0.25), cf * CFrame.new(0, 2.8, 0), Color3.fromRGB(200, 120, 30), Enum.Material.Wood)
	for i = -2, 2 do
		part(parent, "BarrierStripe", Vector3.new(0.5, 0.82, 0.27), plank.CFrame * CFrame.new(i * 1.2, 0, 0) * CFrame.Angles(0, 0, math.rad(35)), Color3.fromRGB(235, 230, 220), Enum.Material.SmoothPlastic, { CanCollide = false })
	end
	for _, sx in ipairs({ -2.6, 2.6 }) do
		for _, sz in ipairs({ -0.5, 0.5 }) do
			part(parent, "BarrierLeg", Vector3.new(0.25, 3.2, 0.25), cf * CFrame.new(sx, 1.5, 0) * CFrame.Angles(math.rad(sz * 30), 0, 0), Color3.fromRGB(70, 60, 50), Enum.Material.Wood)
		end
	end
end

local function buildScene(room)
	-- Room 1's ceiling: one big slab called "Ceiling" (TombGenerator)
	local ceiling
	for _, d in ipairs(room:GetDescendants()) do
		if d:IsA("BasePart") and d.Name == "Ceiling" and d.Size.X >= 60 and d.Size.Z >= 60 then
			ceiling = d
			break
		end
	end
	if not ceiling then
		warn("[Intro] Room 1 has no Ceiling part: the cutscene is off for this server")
		return nil
	end
	local cc = ceiling.Position
	local ceilingTop = cc.Y + ceiling.Size.Y / 2
	local ceilingBottom = cc.Y - ceiling.Size.Y / 2
	local hx, hz = cc.X + HOLE_OFFSET.X, cc.Z + HOLE_OFFSET.Z

	-- the floor under the hole
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { room }
	local hit = workspace:Raycast(Vector3.new(hx, ceilingBottom - 1, hz), up(-80), params)
	local floorY = hit and hit.Position.Y or (ceilingBottom - 26)

	-- 1. cut the hole in Room 1's ceiling (same stone, four pieces around the opening)
	local pieces = slabWithHole(ceiling.Parent, "Ceiling", cc, ceiling.Size.X, ceiling.Size.Z, ceiling.Size.Y, hx, hz, HOLE_HALF, ceiling.Color, ceiling.Material)
	for _, p in ipairs(pieces) do
		p.MaterialVariant = ceiling.MaterialVariant
		p.Reflectance = ceiling.Reflectance
	end
	ceiling:Destroy()

	-- 2. clear anything hanging or standing in the way of the fall (lanterns, chains, roots, crates)
	local overlap = OverlapParams.new()
	overlap.FilterType = Enum.RaycastFilterType.Include
	overlap.FilterDescendantsInstances = { room }
	local colH = ceilingBottom - (floorY + 0.6)
	local keep = { Floor = true, Wall = true, Ceiling = true, CornerPost = true, Lintel = true }
	for _, p in ipairs(workspace:GetPartBoundsInBox(CFrame.new(hx, floorY + 0.6 + colH / 2, hz), Vector3.new(HOLE_HALF * 2 - 1, colH, HOLE_HALF * 2 - 1), overlap)) do
		if not keep[p.Name] and p.Size.Magnitude < 40 then
			local model = p:FindFirstAncestorWhichIsA("Model")
			if model and model ~= room and model.Parent ~= nil and model:IsDescendantOf(room) and model:GetExtentsSize().Magnitude < 25 then
				model:Destroy()
			elseif p.Parent then
				p:Destroy()
			end
		end
	end

	local streetY = ceilingTop + SHAFT_DEPTH
	local hole = Vector3.new(hx, streetY, hz)

	local m = Instance.new("Model")
	m.Name = "IntroStreet"
	-- (always sent to every player, even with streaming on: they must never stand on a street that isn't there yet)
	m.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
	local rng = Random.new(1789)

	-- 3. the shaft: old brick walls from Room 1's ceiling up to the street
	local shaftH = SHAFT_DEPTH
	local midY = ceilingTop + shaftH / 2
	local w = HOLE_HALF * 2 + 4
	for _, s in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
		local off = Vector3.new(s[1], 0, s[2]) * (HOLE_HALF + 1)
		local size = s[1] ~= 0 and Vector3.new(2, shaftH, w) or Vector3.new(w, shaftH, 2)
		part(m, "ShaftWall", size, CFrame.new(Vector3.new(hx, midY, hz) + off), BRICK, Enum.Material.Brick)
	end
	-- iron ladder rungs down one side, rusting away further down
	for i = 1, 16 do
		local y = streetY - 1.5 - i * 2.4
		if rng:NextNumber() < 1 - i * 0.03 then
			part(m, "LadderRung", Vector3.new(0.25, 0.25, 3), CFrame.new(hx + HOLE_HALF - 0.4, y, hz), Color3.fromRGB(70, 42, 26), Enum.Material.CorrodedMetal, { CanCollide = false })
		end
	end
	-- a few damp stains and drips of light so the walls rush past when you fall
	for i = 1, 3 do
		local y = streetY - i * (SHAFT_DEPTH / 4)
		local holder = part(m, "ShaftGlow", Vector3.new(0.4, 0.4, 0.4), CFrame.new(hx - HOLE_HALF + 0.6, y, hz + rng:NextNumber(-3, 3)), Color3.fromRGB(120, 150, 90), Enum.Material.Neon, { Transparency = 0.6, CanCollide = false, CastShadow = false })
		local l = Instance.new("PointLight")
		l.Range = 16
		l.Brightness = 0.7
		l.Color = Color3.fromRGB(140, 170, 110)
		l.Parent = holder
	end
	for _ = 1, 14 do
		local sx = rng:NextNumber() < 0.5 and 1 or -1
		local y = streetY - rng:NextNumber(4, SHAFT_DEPTH - 6)
		part(m, "Damp", Vector3.new(0.05, rng:NextNumber(4, 12), rng:NextNumber(2, 5)), CFrame.new(hx + sx * (HOLE_HALF - 0.02), y, hz + rng:NextNumber(-4, 4)), Color3.fromRGB(26, 30, 22), Enum.Material.SmoothPlastic, { CanCollide = false, Transparency = 0.2 })
	end

	-- 4. the street: wet cobbles with the hole in the road
	slabWithHole(m, "Street", Vector3.new(hx, streetY - 1, hz), 150, 170, 2, hx, hz, HOLE_HALF, COBBLE, Enum.Material.Cobblestone)
	-- pavements and kerbs along both sides
	for _, sx in ipairs({ -1, 1 }) do
		part(m, "Pavement", Vector3.new(14, 0.6, 170), CFrame.new(hx + sx * 30, streetY + 0.3, hz), Color3.fromRGB(58, 56, 53), Enum.Material.Slate)
		part(m, "Kerb", Vector3.new(0.8, 0.7, 170), CFrame.new(hx + sx * 23, streetY + 0.35, hz), Color3.fromRGB(70, 68, 64), Enum.Material.Granite)
	end
	-- a round stone collar around the opening
	for i = 0, 23 do
		local a = i / 24 * math.pi * 2
		local r = 7.05
		local pos = Vector3.new(hx + math.cos(a) * r, streetY + 0.2, hz + math.sin(a) * r)
		part(m, "HoleRim", Vector3.new(2.6, 0.5, 2.1), CFrame.lookAt(pos, Vector3.new(hx, pos.Y, hz)), STONE, Enum.Material.Granite)
	end
	-- corners of the square shaft under the collar, so the opening reads as round
	for _, c in ipairs({ { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }) do
		local pos = Vector3.new(hx + c[1] * (HOLE_HALF - 0.9), streetY - 0.6, hz + c[2] * (HOLE_HALF - 0.9))
		part(m, "HoleCorner", Vector3.new(2.4, 1.2, 2.4), CFrame.lookAt(pos, Vector3.new(hx, pos.Y, hz)) * CFrame.Angles(0, math.rad(45), 0), STONE, Enum.Material.Granite)
	end
	-- the iron cover, dragged off and left lying beside the hole
	part(m, "ManholeCover", Vector3.new(0.45, 11, 11), CFrame.new(hx + 11.5, streetY + 0.3, hz - 5) * CFrame.Angles(0, math.rad(20), math.rad(90)) * CFrame.Angles(math.rad(4), 0, 0), Color3.fromRGB(34, 33, 32), Enum.Material.DiamondPlate, { Shape = Enum.PartType.Cylinder })
	-- puddles
	for _ = 1, 9 do
		local x = hx + rng:NextNumber(-20, 20)
		local z = hz + rng:NextNumber(-40, 40)
		if math.abs(x - hx) > 10 or math.abs(z - hz) > 10 then
			part(m, "Puddle", Vector3.new(0.05, rng:NextNumber(3, 9), rng:NextNumber(2, 6)), CFrame.new(x, streetY + 0.03, z) * CFrame.Angles(0, rng:NextNumber(0, 6.28), math.rad(90)), Color3.fromRGB(14, 16, 20), Enum.Material.Glass, { Reflectance = 0.25, CanCollide = false, Shape = Enum.PartType.Cylinder })
		end
	end
	-- police barriers somebody put up and nobody listened to
	barrier(m, CFrame.new(hole + Vector3.new(-6, 0, -12)) * CFrame.Angles(0, math.rad(12), 0))
	barrier(m, CFrame.new(hole + Vector3.new(7, 0, 13)) * CFrame.Angles(0, math.rad(-20), math.rad(-75)) * CFrame.new(0, -1.5, 0))

	-- street lamps: one of them is failing
	streetLamp(m, hole + Vector3.new(-21, 0.6, -14), Vector3.new(1, 0, 0), false)
	streetLamp(m, hole + Vector3.new(21, 0.6, 16), Vector3.new(-1, 0, 0), true)
	streetLamp(m, hole + Vector3.new(-21, 0.6, 42), Vector3.new(1, 0, 0), false)

	-- tall old buildings on both sides of the street, fading into the fog
	for _, sx in ipairs({ -1, 1 }) do
		for k = -3, 3 do
			local width = rng:NextNumber(20, 26)
			local height = rng:NextNumber(42, 64)
			facade(m, Vector3.new(hx + sx * (37 + 10), streetY + height / 2, hz + k * 24), width, height, 20, Vector3.new(-sx, 0, 0), rng)
		end
	end

	-- 5. steam and cold air breathing out of the hole, and the sounds' home
	local mouth = part(m, "HoleMouth", Vector3.new(HOLE_HALF * 2, 0.2, HOLE_HALF * 2), CFrame.new(hole - up(1)), Color3.new(0, 0, 0), Enum.Material.SmoothPlastic, { Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false })
	local steam = Instance.new("ParticleEmitter")
	steam.Name = "Steam"
	steam.Rate = 6
	steam.Lifetime = NumberRange.new(4, 6)
	steam.Speed = NumberRange.new(2, 4)
	steam.SpreadAngle = Vector2.new(15, 15)
	steam.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 3), NumberSequenceKeypoint.new(1, 9) })
	steam.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.3, 0.82), NumberSequenceKeypoint.new(1, 1) })
	steam.Color = ColorSequence.new(Color3.fromRGB(150, 150, 150))
	steam.LightInfluence = 1
	steam.Rotation = NumberRange.new(0, 360)
	steam.RotSpeed = NumberRange.new(-10, 10)
	steam.Parent = mouth

	m.Parent = workspace

	-- the room the players land in, and which way they should face (into the room)
	local land = Vector3.new(hx, floorY + 3, hz)
	local face = Vector3.new(cc.X - hx, 0, cc.Z - hz)
	face = face.Magnitude > 0.5 and face.Unit or Vector3.new(0, 0, -1)

	-- when Room 1 is deleted (everyone has moved on), the street goes too
	room.AncestryChanged:Connect(function(_, parent)
		if not parent and m.Parent then
			m:Destroy()
		end
	end)

	dprint(("street built %d studs above Room 1, hole at %s"):format(SHAFT_DEPTH, tostring(hole)))
	return {
		hole = hole,
		ceilingTop = ceilingTop,
		ceilingBottom = ceilingBottom,
		floorY = floorY,
		land = land,
		face = face,
		room = room,
	}
end

task.spawn(function()
	if not ENABLED then
		return
	end
	local rooms = workspace:WaitForChild("TombRooms", 60)
	local room = rooms and rooms:WaitForChild("Room_1", 60)
	if not room then
		warn("[Intro] Room 1 never appeared: the cutscene is off for this server")
		return
	end
	task.wait(1) -- (let TombGenerator finish dressing the room)
	local ok, result = pcall(buildScene, room)
	if ok then
		scene = result
	else
		warn("[Intro] couldn't build the street: " .. tostring(result))
	end
end)

--// THE CUTSCENE ------------------------------------------------
local played = false

local function aliveCharacter(plr)
	local char = plr.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if plr.Parent == Players and hum and hrp and hum.Health > 0 then
		return char, hum, hrp
	end
	return nil
end

local function clearPlayer(plr)
	if plr.Parent then
		plr:SetAttribute("InIntro", nil)
		plr:SetAttribute("IntroSpot", nil)
		plr:SetAttribute("IntroAutoJump", nil)
	end
end

local function playIntro(list)
	-- only ever once per server, and never on top of a game that is already going
	if played or not ENABLED or ReplicatedStorage:GetAttribute("GameRunning") then
		return false
	end
	played = true

	-- wait (a little) for the street if the server is still building it
	local t = os.clock()
	while not scene and os.clock() - t < 15 do
		task.wait(0.2)
	end
	if not scene then
		warn("[Intro] no street to play the cutscene in: starting the game without it")
		return false
	end

	-- who takes part: everyone in the list who is still here and alive
	local cast = {}
	for _, plr in ipairs(list) do
		if typeof(plr) == "Instance" and plr:IsA("Player") and aliveCharacter(plr) then
			table.insert(cast, plr)
		end
	end
	if #cast == 0 then
		return false
	end
	table.sort(cast, function(a, b)
		return a.UserId < b.UserId
	end)
	dprint(#cast, "player(s) in the cutscene")

	-- make sure the street has arrived on every screen (only matters with streaming on;
	-- the street itself is Persistent, this also brings in Room 1 under it)
	if workspace.StreamingEnabled then
		local waiting = #cast
		for _, plr in ipairs(cast) do
			task.spawn(function()
				pcall(function()
					plr:RequestStreamAroundAsync(scene.hole, 3)
				end)
				waiting -= 1
			end)
		end
		local t1 = os.clock()
		while waiting > 0 and os.clock() - t1 < 3.5 do
			task.wait(0.1)
		end
	end

	-- put everyone in a ring around the hole, facing it, and freeze them
	local state = {}
	local n = #cast
	local stagger = n > 1 and math.min(JUMP_STAGGER, MAX_STAGGER_TOTAL / (n - 1)) or 0
	local t0 = now() + LEAD_TIME
	local spin = math.random() * math.pi * 2
	for i, plr in ipairs(cast) do
		local char, hum, hrp = aliveCharacter(plr)
		if char then
			local a = spin + (i - 1) / n * math.pi * 2
			local radius = GATHER_RADIUS + (n > 10 and (i % 2) * 3 or 0)
			local spot = scene.hole + Vector3.new(math.cos(a) * radius, 3, math.sin(a) * radius)
			local autoJump = t0 + JUMP_OPEN + FIRST_AUTO_JUMP + (i - 1) * stagger
			state[plr] = {
				char = char,
				hum = hum,
				done = false,
				deadline = autoJump + LAND_TIMEOUT,
				walk = hum.WalkSpeed,
				jumpPower = hum.JumpPower,
				jumpHeight = hum.JumpHeight,
			}
			plr:SetAttribute("InIntro", true) -- (first, so TombGenerator doesn't pull them back into the tomb)
			plr:SetAttribute("IntroSpot", spot)
			plr:SetAttribute("IntroAutoJump", autoJump)
			hum.WalkSpeed = 0
			hum.JumpPower = 0
			hum.JumpHeight = 0
			hrp.AssemblyLinearVelocity = Vector3.zero
			hrp.Anchored = true -- (held still on the server until the jump opens: nobody slips or gets pushed in early)
			char:PivotTo(CFrame.lookAt(spot, Vector3.new(scene.hole.X, spot.Y, scene.hole.Z)))
		end
	end
	-- let go of everyone just before they're told to jump
	task.delay(math.max(t0 + JUMP_OPEN - 0.3 - now(), 0), function()
		for plr, s in pairs(state) do
			local hrp = s.char and s.char:FindFirstChild("HumanoidRootPart")
			if hrp and not s.done then
				hrp.Anchored = false
			end
		end
	end)

	ReplicatedStorage:SetAttribute("IntroHole", scene.hole)
	ReplicatedStorage:SetAttribute("IntroCeiling", scene.ceilingTop)
	ReplicatedStorage:SetAttribute("IntroT0", t0)
	ReplicatedStorage:SetAttribute("IntroJumpOpen", t0 + JUMP_OPEN)
	ReplicatedStorage:SetAttribute("IntroState", "Playing") -- (last: screens start on this)

	-- watch everyone until they have all landed (or left, or died, or run out of time)
	local hardStop = t0 + MAX_INTRO_TIME
	local landLine = scene.ceilingBottom - 1.5
	while true do
		local pending = 0
		local tNow = now()
		for plr, s in pairs(state) do
			if not s.done then
				local char, _, hrp = aliveCharacter(plr)
				if not char or char ~= s.char then
					s.done = true
					dprint(plr.Name, "left or died during the cutscene")
				elseif hrp.Position.Y < landLine and tNow >= t0 + JUMP_OPEN - 0.5 then
					s.done = true
					dprint(plr.Name, "landed")
				elseif tNow > s.deadline or tNow > hardStop then
					s.done = true
					dprint(plr.Name, "didn't make it down in time: putting them in Room 1")
					hrp.Anchored = false
					hrp.AssemblyLinearVelocity = Vector3.zero
					char:PivotTo(CFrame.lookAt(scene.land, scene.land + scene.face))
				else
					pending += 1
				end
			end
		end
		if pending == 0 then
			break
		end
		task.wait(0.1)
	end

	-- everyone is down: spread them out at the bottom of the shaft, give their legs back
	task.wait(0.35)
	local landed = {}
	for plr, s in pairs(state) do
		local char, hum, hrp = aliveCharacter(plr)
		if char and char == s.char then
			table.insert(landed, { plr = plr, hum = hum, hrp = hrp, s = s })
		end
	end
	local right = scene.face:Cross(Vector3.yAxis)
	for i, e in ipairs(landed) do
		local k = i - (#landed + 1) / 2
		local spot = scene.land + right * k * 3.2 + scene.face * (i % 2 == 0 and 1.5 or 0)
		e.hrp.Anchored = false
		e.hrp.AssemblyLinearVelocity = Vector3.zero
		e.plr.Character:PivotTo(CFrame.lookAt(spot, spot + scene.face))
		e.hum.WalkSpeed = e.s.walk
		e.hum.JumpPower = e.s.jumpPower
		e.hum.JumpHeight = e.s.jumpHeight
		e.hum.PlatformStand = false
	end
	task.wait(REVEAL_DELAY)
	for plr, s in pairs(state) do
		-- (also gives back the legs of anyone who was put down by the timeout but is still here)
		local _, hum = aliveCharacter(plr)
		if hum and hum.WalkSpeed == 0 then
			hum.WalkSpeed = s.walk
			hum.JumpPower = s.jumpPower
			hum.JumpHeight = s.jumpHeight
		end
		clearPlayer(plr)
	end
	ReplicatedStorage:SetAttribute("IntroState", "Done")
	dprint("cutscene finished:", #landed, "player(s) in Room 1")
	return true
end

Players.PlayerRemoving:Connect(clearPlayer)

-- BruteAI calls this when the game should start. It returns when the players are
-- standing in Room 1 (or straight away if there is no cutscene). It never throws.
local playFunction = Instance.new("BindableFunction")
playFunction.Name = "PlayIntro"
playFunction.OnInvoke = function(list)
	local ok, result = pcall(playIntro, typeof(list) == "table" and list or {})
	if not ok then
		warn("[Intro] the cutscene broke, starting the game anyway: " .. tostring(result))
		-- put everybody back on their feet in Room 1, wherever they ended up
		for _, plr in ipairs(Players:GetPlayers()) do
			if plr:GetAttribute("InIntro") then
				local char, hum, hrp = aliveCharacter(plr)
				if char and hum and hrp then
					hrp.Anchored = false
					if scene then
						hrp.AssemblyLinearVelocity = Vector3.zero
						char:PivotTo(CFrame.lookAt(scene.land, scene.land + scene.face))
					end
					if hum.WalkSpeed == 0 then
						hum.WalkSpeed = game:GetService("StarterPlayer").CharacterWalkSpeed
						hum.JumpPower = game:GetService("StarterPlayer").CharacterJumpPower
						hum.JumpHeight = game:GetService("StarterPlayer").CharacterJumpHeight
					end
				end
				clearPlayer(plr)
			end
		end
		ReplicatedStorage:SetAttribute("IntroState", "Done")
		return false
	end
	return result
end
playFunction.Parent = ServerStorage
