--[[
	SPINETINGLER - Infinite Tomb Generator (built from the Blender kit)
	------------------------------------------------------------
	SETUP:
	1. Put this in a normal SCRIPT inside ServerScriptService.
	2. The map pieces live in ServerStorage.RoomPieces.catacombs_kit (made in Blender).
	   Every MeshPart in it needs CollisionFidelity = PreciseConvexDecomposition,
	   otherwise doorways can come out solid. (It is scaled automatically, see DOOR_HEIGHT.)
	3. Press Play.

	HOW THE MAP IS BUILT:
	- Every room and corridor in the kit is a template. A piece's doorways are found
	  from where the kit's Doors and Caps touch it, so nothing has to be marked by hand.
	- Pieces are cloned, turned and snapped doorway to doorway forever, heading north,
	  east or west (never back south), so the path never runs into itself.
	- Every join gets one of the kit's Doors. Most still have their planks nailed across
	  (see BOARDED_CHANCE): chop through them with the axe. The monster tears them off.
	- Every doorway that leads nowhere is closed with one of the kit's Caps.
	- Players start in the Entrance room. The piece after it has a side door, boarded
	  up, into the Cultist room: the monster starts in there and breaks out.

	GAMEPLAY:
	- There is always exactly ONE axe per player lying near the spawn.
	- Stamina Syringes turn up at random. Equip one and click: full stamina and a
	  short speed boost.
	- Walk up to an item and press E to pick it up. Backspace drops what you hold.
	- Each player has a "TombRoom" attribute = the number of the piece they are in.
	- Torch flicker runs on each player's screen (TorchFlicker LocalScript), not here.
]]

local Players = game:GetService("Players")
local Lighting = game:GetService("Lighting")
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Debris = game:GetService("Debris")
local RunService = game:GetService("RunService")

if not RunService:IsServer() then
	warn("[Tomb] This must be a normal Script in ServerScriptService, not a LocalScript (and not inside another script).")
	return
end

--// CONFIG ------------------------------------------------------
local KIT_FOLDER = "RoomPieces" -- folder in ServerStorage
local KIT_NAME = "catacombs_kit" -- the Blender map inside it
local DOOR_HEIGHT = 16 -- studs; the kit is scaled so its doorways are this tall (the monster is about 13)

local ORIGIN = Vector3.new(0, -250, 0) -- where the Entrance room sits (below the map)
local ROOMS_AHEAD = 8 -- pieces built ahead of the furthest player
local ROOMS_BEHIND = 6 -- pieces kept behind the last player

-- Which kit pieces are special (part of the piece's name is enough)
local START_PIECE = "Room_Entrance" -- players start here
local CULTIST_PIECE = "Room_Cultist" -- the monster starts here, off a side door of the 2nd piece
local ROOM_WEIGHT = 1 -- how often rooms come up...
local CORRIDOR_WEIGHT = 1.5 -- ...compared to corridors

-- Darkness: the flashlight should be the player's main light source
local AMBIENT = Color3.fromRGB(1, 1, 2)
local FOG_END = 90
local LIGHT_CHANCE = 0.5 -- chance a room (not a corridor) has a dim, flickering torch glow
local TORCH_BRIGHTNESS = 0.45
local TORCH_RANGE = 20

-- Planks / axe
local BOARDED_CHANCE = 0.6 -- chance a doorway still has its planks (the first one always does)
local PLANK_HITS = 3 -- axe hits needed to clear a doorway
local CHOP_COOLDOWN = 0.2
local MAX_ITEMS = 4 -- must match the HUD slot count
local SYRINGE_CHANCE = 0.06 -- chance each new piece (after the first) has a stamina syringe

local IRON = Color3.fromRGB(38, 38, 42)
--// END CONFIG --------------------------------------------------

local rng = Random.new()

local ITEM_TAG = "PickupItem"
local BARRIER_TAG = "PlankBarrier"

-- Headings: 0 = north, 1 = east, 2 = south, 3 = west
local DIRS = {
	[0] = Vector3.new(0, 0, -1),
	[1] = Vector3.new(1, 0, 0),
	[2] = Vector3.new(0, 0, 1),
	[3] = Vector3.new(-1, 0, 0),
}

--// HELPERS -----------------------------------------------------
local function up(y)
	return Vector3.new(0, y, 0)
end

local function mk(parent, name, size, cf, color, material, extra)
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material
	if extra then
		for k, v in pairs(extra) do
			p[k] = v
		end
	end
	p.Parent = parent
	return p
end

local function shuffled(list)
	local copy = table.clone(list)
	for i = #copy, 2, -1 do
		local j = rng:NextInteger(1, i)
		copy[i], copy[j] = copy[j], copy[i]
	end
	return copy
end

-- Unit vector running along a wall on the given side
local function tangentOf(s)
	local d = DIRS[s]
	return Vector3.new(math.abs(d.Z), 0, math.abs(d.X))
end

-- Turns something k quarter-turns, so heading d becomes heading (d + k) % 4
local function turn(k)
	return CFrame.Angles(0, -k * math.pi / 2, 0)
end

--// ITEMS: AXE, PICKUPS, DROPPING -------------------------------
local function isHeld(tool)
	local p = tool.Parent
	return p ~= nil and (p:IsA("Backpack") or Players:GetPlayerFromCharacter(p) ~= nil)
end

local function countTools(plr)
	local n = 0
	local backpack = plr:FindFirstChildOfClass("Backpack")
	if backpack then
		for _, c in ipairs(backpack:GetChildren()) do
			if c:IsA("Tool") then
				n += 1
			end
		end
	end
	if plr.Character then
		for _, c in ipairs(plr.Character:GetChildren()) do
			if c:IsA("Tool") then
				n += 1
			end
		end
	end
	return n
end

local function hasAxe(plr)
	local backpack = plr:FindFirstChildOfClass("Backpack")
	return (backpack ~= nil and backpack:FindFirstChild("Axe") ~= nil)
		or (plr.Character ~= nil and plr.Character:FindFirstChild("Axe") ~= nil)
end

-- Gives any tagged Tool a pickup prompt (name + E key) while it is lying in the world
local function setupItem(tool)
	local handle = tool:WaitForChild("Handle", 5)
	if not handle or handle:FindFirstChild("PickupPrompt") then
		return
	end

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "PickupPrompt"
	prompt.ObjectText = tool.Name
	prompt.ActionText = "Pick up"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Parent = handle

	local glow = handle:FindFirstChild("ItemGlow")
	local function refresh()
		local held = isHeld(tool)
		prompt.Enabled = not held
		if glow then
			glow.Enabled = not held
		end
	end
	tool.AncestryChanged:Connect(refresh)
	refresh()

	prompt.Triggered:Connect(function(plr)
		if isHeld(tool) or countTools(plr) >= MAX_ITEMS then
			return
		end
		if tool.Name == "Axe" and hasAxe(plr) then
			return -- one axe each, so there are enough for everyone
		end
		local hum = plr.Character and plr.Character:FindFirstChildOfClass("Humanoid")
		local backpack = plr:FindFirstChildOfClass("Backpack")
		if not backpack or not hum or hum.Health <= 0 then
			return
		end
		tool.Parent = backpack
	end)
end

CollectionService:GetInstanceAddedSignal(ITEM_TAG):Connect(setupItem)

-- Chopping planks
--// BARRICADE SOUNDS AND SPLINTERS -------------------------------
-- The sounds themselves (and their ids) live in the SpinetinglerSFX LocalScript, which
-- checks that each id can load and uses a fallback if not. The server just says what to play.
local sfxRemote = Instance.new("RemoteEvent")
sfxRemote.Name = "SpinetinglerSFX"
sfxRemote.Parent = ReplicatedStorage

local function playSfx(kind, pos, delay)
	if delay and delay > 0 then
		task.delay(delay, function()
			sfxRemote:FireAllClients(kind, pos)
		end)
	else
		sfxRemote:FireAllClients(kind, pos)
	end
end

-- a puff of splinters and dust
local function splinters(pos, count, big)
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Transparency = 1
	p.Size = Vector3.new(0.2, 0.2, 0.2)
	p.CFrame = CFrame.new(pos)
	p.Parent = workspace

	local chips = Instance.new("ParticleEmitter")
	chips.Rate = 0
	chips.Lifetime = NumberRange.new(0.6, 1.3)
	chips.Speed = NumberRange.new(10, big and 32 or 22)
	chips.SpreadAngle = Vector2.new(180, 180)
	chips.Acceleration = Vector3.new(0, -60, 0)
	chips.Size = NumberSequence.new(big and 0.4 or 0.28, 0.1)
	chips.Rotation = NumberRange.new(0, 360)
	chips.RotSpeed = NumberRange.new(-400, 400)
	chips.Transparency = NumberSequence.new(0, 0.7)
	chips.Color = ColorSequence.new(Color3.fromRGB(122, 84, 48), Color3.fromRGB(70, 46, 26))
	chips.Parent = p

	local dust = Instance.new("ParticleEmitter")
	dust.Rate = 0
	dust.Lifetime = NumberRange.new(1.2, 2.4)
	dust.Speed = NumberRange.new(2, 8)
	dust.SpreadAngle = Vector2.new(180, 180)
	dust.Size = NumberSequence.new(1.5, big and 7 or 4)
	dust.Transparency = NumberSequence.new(0.7, 1)
	dust.Color = ColorSequence.new(Color3.fromRGB(150, 140, 125))
	dust.Parent = p

	chips:Emit(count)
	dust:Emit(big and 14 or 5)
	Debris:AddItem(p, 4)
end

local function rnd(a, b)
	return rng:NextNumber(a, b)
end

local function swingSound(pos)
	playSfx("swing", pos)
end

local function chopSound(pos)
	playSfx("chop", pos)
end

local function snapSound(pos, delay)
	playSfx("snap", pos, delay)
end

local function crashSound(pos)
	playSfx("crash", pos)
end

-- Other scripts (the monster) fire this to get the same sounds when they smash a plank
local plankEvent = Instance.new("BindableEvent")
plankEvent.Name = "PlankBreakSound"
plankEvent.Parent = game:GetService("ServerStorage")
plankEvent.Event:Connect(function(pos, last)
	chopSound(pos)
	snapSound(pos, 0.02)
	splinters(pos, last and 40 or 16, last)
	if last then
		crashSound(pos)
	end
end)

local function breakBoard(b)
	b.Anchored = false
	b.CanCollide = false
	b.AssemblyLinearVelocity = Vector3.new(rng:NextNumber(-14, 14), rng:NextNumber(4, 12), rng:NextNumber(-14, 14))
	b.AssemblyAngularVelocity = Vector3.new(rng:NextNumber(-6, 6), rng:NextNumber(-6, 6), rng:NextNumber(-6, 6))
	Debris:AddItem(b, 3)
end

local function chopBarrier(hitbox)
	local now = os.clock()
	if now - (hitbox:GetAttribute("LastHit") or 0) < CHOP_COOLDOWN then
		return
	end
	hitbox:SetAttribute("LastHit", now)

	local boards = {}
	for _, c in ipairs(hitbox.Parent:GetChildren()) do
		if c.Name == "Plank" then
			table.insert(boards, c)
		end
	end

	local hitsLeft = (hitbox:GetAttribute("HitsLeft") or PLANK_HITS) - 1
	hitbox:SetAttribute("HitsLeft", hitsLeft)

	local toBreak = hitsLeft <= 0 and #boards or math.ceil(#boards / (hitsLeft + 1))
	boards = shuffled(boards)
	local pos = hitbox.Position
	chopSound(pos)
	for i = 1, math.min(toBreak, #boards) do
		snapSound(boards[i].Position, (i - 1) * 0.05)
		breakBoard(boards[i])
	end
	splinters(pos, hitsLeft <= 0 and 45 or 18, hitsLeft <= 0)

	if hitsLeft <= 0 then
		crashSound(pos)
		hitbox:Destroy()
	end
end

local function nearestBarrier(hrp)
	local best, bestDist = nil, 16
	for _, hb in ipairs(CollectionService:GetTagged(BARRIER_TAG)) do
		local offset = hb.Position - hrp.Position
		local flat = Vector3.new(offset.X, 0, offset.Z)
		local dist = flat.Magnitude
		if dist < bestDist and dist > 0.1 and hrp.CFrame.LookVector:Dot(flat.Unit) > 0.2 then
			best, bestDist = hb, dist
		end
	end
	return best
end

-- Builds the axe Tool with its Handle at handleCF
local function makeAxe(handleCF)
	local tool = Instance.new("Tool")
	tool.Name = "Axe"
	tool.ToolTip = "Axe"
	tool.CanBeDropped = false
	tool.RequiresHandle = true
	tool.GripPos = Vector3.new(0, -1.3, 0)

	local HAFT = Color3.fromRGB(88, 57, 31)
	local STEEL = Color3.fromRGB(122, 126, 136)
	local DARKSTEEL = Color3.fromRGB(52, 53, 58)
	local EDGE = Color3.fromRGB(214, 219, 228)
	local LEATHER = Color3.fromRGB(44, 31, 23)
	local BLOOD = Color3.fromRGB(88, 12, 10)

	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = Vector3.new(0.36, 4.2, 0.36)
	handle.Color = HAFT
	handle.Material = Enum.Material.Wood
	handle.CFrame = handleCF
	handle.Parent = tool

	local function attach(name, size, offset, color, material, extra)
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.Color = color
		p.Material = material
		p.CanCollide = false
		p.Massless = true
		p.CastShadow = false
		if extra then
			for k, v in pairs(extra) do
				p[k] = v
			end
		end
		p.CFrame = handleCF * offset
		p.Parent = tool
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = handle
		weld.Part1 = p
		weld.Parent = p
		return p
	end
	local VERT = CFrame.Angles(0, 0, math.rad(90)) -- turns a cylinder (axis X) upright
	local CYL = { Shape = Enum.PartType.Cylinder }
	local BALL = { Shape = Enum.PartType.Ball }

	-- haft: leather-wrapped grip, bindings and a heavy pommel
	attach("GripWrap", Vector3.new(1.6, 0.47, 0.47), CFrame.new(0, -1.1, 0) * VERT, LEATHER, Enum.Material.Fabric, CYL)
	for _, y in ipairs({ -0.45, -0.85, -1.25, -1.65 }) do
		attach("GripBand", Vector3.new(0.09, 0.5, 0.5), CFrame.new(0, y, 0) * VERT, Color3.fromRGB(24, 17, 13), Enum.Material.Fabric, CYL)
	end
	attach("Pommel", Vector3.new(0.64, 0.64, 0.64), CFrame.new(0, -2.15, 0), DARKSTEEL, Enum.Material.Metal, BALL)
	attach("PommelRing", Vector3.new(0.1, 0.5, 0.5), CFrame.new(0, -1.9, 0) * VERT, DARKSTEEL, Enum.Material.Metal, CYL)
	-- a bone charm tied on a cord
	attach("Cord", Vector3.new(0.9, 0.05, 0.05), CFrame.new(0.18, -2.7, 0) * VERT, LEATHER, Enum.Material.Fabric, CYL)
	attach("CharmSkull", Vector3.new(0.34, 0.34, 0.34), CFrame.new(0.18, -3.25, 0), Color3.fromRGB(205, 196, 170), Enum.Material.Slate, BALL)
	attach("CharmEyes", Vector3.new(0.24, 0.08, 0.06), CFrame.new(0.18, -3.22, -0.15), Color3.fromRGB(10, 8, 6), Enum.Material.SmoothPlastic)

	-- head: socket, collar, rivets, poll
	attach("Collar", Vector3.new(0.14, 0.64, 0.64), CFrame.new(0, 0.8, 0) * VERT, DARKSTEEL, Enum.Material.Metal, CYL)
	attach("HeadEye", Vector3.new(0.68, 1.15, 0.84), CFrame.new(0, 1.5, -0.05), DARKSTEEL, Enum.Material.Metal)
	attach("HaftCap", Vector3.new(0.46, 0.46, 0.46), CFrame.new(0, 2.12, 0), DARKSTEEL, Enum.Material.Metal, BALL)
	for _, x in ipairs({ -0.35, 0.35 }) do
		for _, y in ipairs({ 1.25, 1.75 }) do
			attach("Rivet", Vector3.new(0.14, 0.14, 0.14), CFrame.new(x, y, -0.22), STEEL, Enum.Material.Metal, BALL)
		end
	end
	attach("Poll", Vector3.new(0.5, 0.75, 0.55), CFrame.new(0, 1.5, 0.62), STEEL, Enum.Material.Metal)
	attach("PollFace", Vector3.new(0.58, 0.82, 0.1), CFrame.new(0, 1.5, 0.94), DARKSTEEL, Enum.Material.Metal)

	-- blade: a curved, bearded edge built from three flared plates
	local function plate(name, y, z, tilt, h, depth)
		local cf = CFrame.new(0, y, z) * CFrame.Angles(tilt, 0, 0)
		attach(name, Vector3.new(0.2, h, depth), cf, STEEL, Enum.Material.Metal, { Reflectance = 0.12 })
		attach(name .. "Edge", Vector3.new(0.07, h, 0.13), cf * CFrame.new(0, 0, -(depth / 2 + 0.03)), EDGE, Enum.Material.Metal, { Reflectance = 0.3 })
		return cf
	end
	local mid = plate("BladeMid", 1.5, -1.05, 0, 1.3, 1.3)
	local top = plate("BladeTop", 2.55, -0.95, 0.3, 0.95, 1.2)
	local low = plate("BladeLow", 0.45, -0.95, -0.3, 0.95, 1.2)
	-- the bevel behind the edge
	attach("Bevel", Vector3.new(0.3, 1.3, 0.3), mid * CFrame.new(0, 0, -0.42), Color3.fromRGB(150, 154, 165), Enum.Material.Metal)

	-- wear: nicks in the edge, rust, dried blood
	for _, n in ipairs({
		{ 1.15, -1.76 },
		{ 1.8, -1.76 },
		{ 2.6, -1.6 },
		{ 0.4, -1.58 },
		}) do
		attach("Nick", Vector3.new(0.1, 0.14, 0.1), CFrame.new(0, n[1], n[2]), Color3.fromRGB(35, 33, 33), Enum.Material.Metal)
	end
	attach("Rust", Vector3.new(0.21, 0.42, 0.5), low * CFrame.new(0, -0.05, 0.1), Color3.fromRGB(125, 68, 34), Enum.Material.Metal)
	attach("RustTop", Vector3.new(0.21, 0.3, 0.35), top * CFrame.new(0, 0.1, 0.25), Color3.fromRGB(110, 60, 30), Enum.Material.Metal)
	attach("BladeBlood", Vector3.new(0.215, 0.55, 0.4), mid * CFrame.new(0, -0.1, -0.2), BLOOD, Enum.Material.SmoothPlastic)
	attach("BladeBlood2", Vector3.new(0.215, 0.3, 0.28), top * CFrame.new(0, 0.05, -0.1), Color3.fromRGB(70, 10, 9), Enum.Material.SmoothPlastic)
	attach("HaftBlood", Vector3.new(0.385, 0.7, 0.385), CFrame.new(0, 0.2, 0), Color3.fromRGB(66, 18, 12), Enum.Material.Wood)

	local glow = Instance.new("PointLight")
	glow.Name = "ItemGlow"
	glow.Color = Color3.fromRGB(255, 230, 180)
	glow.Range = 9
	glow.Brightness = 0.5
	glow.Shadows = false
	glow.Parent = handle

	-- Clicking swings the axe in an overhead chop; the hit lands at the bottom of the swing
	local baseGrip = tool.Grip
	local swinging = false
	local function pose(a)
		tool.Grip = baseGrip * CFrame.Angles(a, 0, 0)
	end
	local function sweep(from, to, time)
		local t0 = os.clock()
		while true do
			local k = math.min((os.clock() - t0) / time, 1)
			pose(from + (to - from) * k)
			if k >= 1 then
				break
			end
			RunService.Heartbeat:Wait()
		end
	end

	tool.Activated:Connect(function()
		if swinging then
			return
		end
		local char = tool.Parent
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if not hrp or not hum or hum.Health <= 0 then
			return
		end
		swinging = true
		task.spawn(function()
			sweep(0, 0.85, 0.09) -- wind up, axe goes back over the shoulder
			swingSound(hrp.Position)
			sweep(0.85, -1.15, 0.07) -- the chop
			local hb = tool.Parent == char and nearestBarrier(hrp)
			if hb then
				chopBarrier(hb)
			end
			task.wait(0.03)
			sweep(-1.15, 0, 0.15) -- recover
			pose(0)
			swinging = false
		end)
	end)

	CollectionService:AddTag(tool, ITEM_TAG)
	return tool
end

-- Where each axe lies near the spawn: (across the room, towards the way out)
local AXE_SLOTS = {
	{ 3, 0 },
	{ -3, 0 },
	{ 1.5, 3 },
	{ -1.5, 3 },
}

local function spawnAxe(room, k)
	k = k or 1
	local slot = AXE_SLOTS[((k - 1) % #AXE_SLOTS) + 1]
	local extra = math.floor((k - 1) / #AXE_SLOTS) * 3
	local base = room.floor:Lerp(room.exit.S, 0.45)
	local pos = base + DIRS[room.exit.dir] * (slot[2] + extra) + tangentOf(room.exit.dir) * slot[1] + up(0.6)
	local axe = makeAxe(CFrame.new(pos) * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0) * CFrame.Angles(0, 0, math.rad(90)))
	axe.Parent = room.model
end

-- Stamina syringe: equip it and click. The player's Sprint script reacts to the
-- "SyringeUsed" attribute (full stamina + a short speed boost).
local function makeSyringe(handleCF)
	local tool = Instance.new("Tool")
	tool.Name = "Stamina Syringe"
	tool.ToolTip = "Stamina Syringe"
	tool.CanBeDropped = false
	tool.RequiresHandle = true
	tool.GripPos = Vector3.new(0, -0.5, 0)

	local glass = Color3.fromRGB(215, 230, 225)
	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = Vector3.new(0.4, 1.8, 0.4)
	handle.Color = glass
	handle.Material = Enum.Material.Glass
	handle.Transparency = 0.35
	handle.CFrame = handleCF
	handle.Parent = tool

	local function attach(name, size, offset, color, material)
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.Color = color
		p.Material = material
		p.CanCollide = false
		p.CFrame = handleCF * offset
		p.Parent = tool
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = handle
		weld.Part1 = p
		weld.Parent = p
		return p
	end
	attach("Liquid", Vector3.new(0.28, 1.3, 0.28), CFrame.new(0, -0.1, 0), Color3.fromRGB(110, 255, 140), Enum.Material.Neon)
	attach("PlungerRod", Vector3.new(0.12, 0.8, 0.12), CFrame.new(0, 1.3, 0), IRON, Enum.Material.Metal)
	attach("PlungerCap", Vector3.new(0.55, 0.12, 0.55), CFrame.new(0, 1.75, 0), IRON, Enum.Material.Metal)
	attach("Flange", Vector3.new(0.9, 0.1, 0.35), CFrame.new(0, 0.85, 0), glass, Enum.Material.Glass)
	attach("Needle", Vector3.new(0.06, 0.9, 0.06), CFrame.new(0, -1.35, 0), Color3.fromRGB(170, 170, 180), Enum.Material.Metal)

	local glow = Instance.new("PointLight")
	glow.Name = "ItemGlow"
	glow.Color = Color3.fromRGB(110, 255, 140)
	glow.Range = 8
	glow.Brightness = 0.6
	glow.Shadows = false
	glow.Parent = handle

	local used = false
	tool.Activated:Connect(function()
		if used then
			return
		end
		local char = tool.Parent
		local plr = char and Players:GetPlayerFromCharacter(char)
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if not plr or not hum or hum.Health <= 0 then
			return
		end
		used = true
		plr:SetAttribute("SyringeUsed", (plr:GetAttribute("SyringeUsed") or 0) + 1)
		tool:Destroy()
	end)

	CollectionService:AddTag(tool, ITEM_TAG)
	return tool
end

-- Lies halfway between the middle of a piece and one of its doorways, which is always open floor
local function spawnSyringe(room)
	local pos = room.spots[rng:NextInteger(1, #room.spots)] + Vector3.new(rng:NextNumber(-1.5, 1.5), 0.5, rng:NextNumber(-1.5, 1.5))
	local tool = makeSyringe(CFrame.new(pos) * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0) * CFrame.Angles(0, 0, math.rad(90)))
	tool.Parent = room.model
end


-- Dropping items with Backspace (the HUD script fires this)
local dropEvent = Instance.new("RemoteEvent")
dropEvent.Name = "DropItem"
dropEvent.Parent = ReplicatedStorage

local lastDrop = {}
dropEvent.OnServerEvent:Connect(function(plr)
	local now = os.clock()
	if now - (lastDrop[plr] or 0) < 0.4 then
		return
	end
	lastDrop[plr] = now

	local char = plr.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local tool = char and char:FindFirstChildOfClass("Tool")
	if not (hrp and hum and hum.Health > 0 and tool and CollectionService:HasTag(tool, ITEM_TAG)) then
		return
	end
	local handle = tool:FindFirstChild("Handle")
	if not handle then
		return
	end

	tool.Parent = workspace
	task.defer(function()
		if handle.Parent then
			handle.CFrame = CFrame.new(hrp.Position + hrp.CFrame.LookVector * 4)
				* CFrame.Angles(0, rng:NextNumber(0, 6.28), 0)
				* CFrame.Angles(0, 0, math.rad(90))
			handle.AssemblyLinearVelocity = Vector3.zero
			pcall(function()
				handle:SetNetworkOwner(nil)
			end)
		end
	end)
end)

Players.PlayerRemoving:Connect(function(plr)
	lastDrop[plr] = nil
end)

--// THE KIT ----------------------------------------------------
local kitFolder = ServerStorage:FindFirstChild(KIT_FOLDER)
local kitSource = kitFolder and kitFolder:FindFirstChild(KIT_NAME)
if not kitSource then
	warn("[Tomb] ServerStorage." .. KIT_FOLDER .. "." .. KIT_NAME .. " was not found, so the tomb can't be built.")
	return
end

local kit = kitSource:Clone()
local doorTemplate = kit:FindFirstChild("Door")
local capTemplate = kit:FindFirstChild("Cap")
if not (doorTemplate and capTemplate) then
	warn("[Tomb] The kit needs a model called Door and one called Cap, so the tomb can't be built.")
	return
end

-- Scale the whole kit so its doorways are DOOR_HEIGHT studs tall
do
	local _, doorSize = doorTemplate:GetBoundingBox()
	kit:ScaleTo(kit:GetScale() * DOOR_HEIGHT / doorSize.Y)
end
for _, d in ipairs(kit:GetDescendants()) do
	if d:IsA("BasePart") then
		d.Anchored = true
	end
end

-- Where a model's pivot sits relative to the centre of its bounding box, so a clone
-- can be placed by its centre
local function measure(model)
	local cf, size = model:GetBoundingBox()
	return cf.Position, size, CFrame.new(cf.Position):ToObjectSpace(model:GetPivot())
end

local doorCenter, doorSize, doorPivot = measure(doorTemplate)
local capCenter, capSize, capPivot = measure(capTemplate)
local FLOOR_Y = doorCenter.Y - doorSize.Y / 2 -- every doorway in the kit starts at floor level
local DOOR_W = math.max(doorSize.X, doorSize.Z)

-- Doors and caps: which way each one faces when it is not turned (the thin way through
-- a door frame; the long way through a cap, which plugs the hole)
local DOOR_FACES_Z = doorSize.Z < doorSize.X
local CAP_FACES_Z = capSize.Z > capSize.X

-- Every piece is a template. Its doorways are wherever a Door or Cap touches one of its walls.
local templates = {}
local connectors = {}
for _, c in ipairs(kit:GetChildren()) do
	if c:IsA("Model") then
		local center, size, pivot = measure(c)
		if string.match(c.Name, "^Door") or string.match(c.Name, "^Cap") then
			table.insert(connectors, { center = center, isCap = string.match(c.Name, "^Cap") ~= nil })
		else
			table.insert(templates, {
				model = c,
				name = c.Name,
				center = center,
				size = size,
				pivot = pivot,
				openings = {},
				isRoom = string.find(c.Name, "Room") ~= nil,
			})
		end
	end
end

local TOUCH = DOOR_HEIGHT * 0.15 -- how close (studs) a door must be to a wall to count as in it
for _, k in ipairs(connectors) do
	local touching = {}
	for _, t in ipairs(templates) do
		for dir = 0, 3 do
			local d = DIRS[dir]
			local across = tangentOf(dir)
			local halfDeep = math.abs(d:Dot(t.size)) / 2
			local rel = k.center - t.center
			local offset = rel:Dot(across)
			if math.abs(rel:Dot(d) - halfDeep) < TOUCH and math.abs(offset) < math.abs(across:Dot(t.size)) / 2 then
				table.insert(touching, { t = t, dir = dir, offset = offset })
			end
		end
	end
	if k.isCap and #touching > 1 then
		-- a cap squeezed between two pieces belongs to the one whose wall it sits nearer the middle of
		table.sort(touching, function(a, b)
			return math.abs(a.offset) < math.abs(b.offset)
		end)
		touching = { touching[1] }
	end
	for _, hit in ipairs(touching) do
		local t = hit.t
		-- the point on the floor in the middle of the doorway, relative to the piece's centre
		local point = DIRS[hit.dir] * (math.abs(DIRS[hit.dir]:Dot(t.size)) / 2) + tangentOf(hit.dir) * hit.offset + up(FLOOR_Y - t.center.Y)
		table.insert(t.openings, { dir = hit.dir, point = point })
	end
end

local startTemplate, cultistTemplate
local pool = {} -- the pieces the endless tomb is built from
for _, t in ipairs(templates) do
	if #t.openings == 0 then
		warn("[Tomb] Kit piece " .. t.name .. " has no doorways (no Door or Cap touches it), so it is not used.")
	elseif string.find(t.name, START_PIECE, 1, true) and not startTemplate then
		startTemplate = t
	elseif string.find(t.name, CULTIST_PIECE, 1, true) and not cultistTemplate then
		cultistTemplate = t
	elseif #t.openings >= 2 then
		t.weight = t.isRoom and ROOM_WEIGHT or CORRIDOR_WEIGHT
		table.insert(pool, t)
	end
end
if not startTemplate or #pool == 0 then
	warn("[Tomb] The kit needs a piece named like '" .. START_PIECE .. "' and some rooms or corridors with 2+ doorways.")
	return
end

--// DOORWAYS AND CAPS -------------------------------------------
local function addChopPrompt(hitbox)
	-- E also chops, as long as the player is holding the axe
	local prompt = Instance.new("ProximityPrompt")
	prompt.ObjectText = "Boarded up"
	prompt.ActionText = "Chop (equip the axe)"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.Parent = hitbox
	prompt.Triggered:Connect(function(plr)
		if plr.Character and plr.Character:FindFirstChild("Axe") then
			chopBarrier(hitbox)
		end
	end)
end

-- One of the kit's Door frames in the doorway at floor point S (heading `dir` out of the
-- room it belongs to). Boarded ones keep their planks and can be chopped through.
local function placeDoorway(parent, S, dir, boarded)
	local door = doorTemplate:Clone()
	local quarter = ((dir % 2 == 0) ~= DOOR_FACES_Z) and 1 or 0
	door:PivotTo(CFrame.new(S + up(doorSize.Y / 2)) * turn(quarter) * doorPivot)
	door.Name = "Doorway"
	for _, d in ipairs(door:GetDescendants()) do
		if d:IsA("BasePart") and string.find(d.Name, "Plank") then
			if boarded then
				d.Name = "Plank"
				d.Parent = door -- chopping looks for the planks right next to the hitbox
			else
				d:Destroy()
			end
		end
	end
	if boarded then
		local size = (dir % 2 == 0) and Vector3.new(DOOR_W, DOOR_HEIGHT, 3) or Vector3.new(3, DOOR_HEIGHT, DOOR_W)
		local hitbox = mk(door, "PlankHitbox", size, CFrame.new(S + up(DOOR_HEIGHT / 2)), Color3.new(1, 1, 1), Enum.Material.SmoothPlastic, {
			Transparency = 1,
			CanCollide = false,
		})
		hitbox:SetAttribute("HitsLeft", PLANK_HITS)
		CollectionService:AddTag(hitbox, BARRIER_TAG)
		addChopPrompt(hitbox)
	end
	door.Parent = parent
	return door
end

-- One of the kit's Caps, closing the doorway at floor point S
local function placeCap(parent, S, dir)
	local cap = capTemplate:Clone()
	local quarter = ((dir % 2 == 0) ~= CAP_FACES_Z) and 1 or 0
	cap:PivotTo(CFrame.new(S + up(capCenter.Y - FLOOR_Y)) * turn(quarter) * capPivot)
	cap.Name = "Cap"
	cap.Parent = parent
	return cap
end

-- A dim torch glow up near the ceiling (flickered by the TorchFlicker LocalScript)
local function addGlow(parent, pos, color, brightness, range)
	local p = mk(parent, "TorchGlow", Vector3.new(0.5, 0.5, 0.5), CFrame.new(pos), Color3.new(1, 1, 1), Enum.Material.SmoothPlastic, {
		Transparency = 1,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
	})
	local light = Instance.new("PointLight")
	light.Color = color
	light.Brightness = brightness
	light.Range = range
	light.Shadows = true
	light:SetAttribute("Base", brightness)
	light.Parent = p
	CollectionService:AddTag(light, "TombFlicker")
end

--// GENERATION --------------------------------------------------
local container = Instance.new("Folder")
container.Name = "TombRooms"
container.Parent = workspace

local rooms = {}
local firstAlive = 1
local lastIndex = 0

-- A piece placed in the world: its centre, half size and doorways, after turning k quarter-turns
local function layout(t, C, k)
	local half = t.size / 2
	if k % 2 == 1 then
		half = Vector3.new(half.Z, half.Y, half.X)
	end
	local doors = {}
	for _, o in ipairs(t.openings) do
		table.insert(doors, { dir = (o.dir + k) % 4, S = C + turn(k):VectorToWorldSpace(o.point), opening = o })
	end
	return half, doors
end

-- Would a box at centre C with half size `half` overlap any piece still standing?
local function overlaps(C, half)
	for i = firstAlive, lastIndex do
		local r = rooms[i]
		if r then
			for _, b in ipairs(r.boxes) do
				local d = C - b.C
				if math.abs(d.X) < half.X + b.half.X - 1 and math.abs(d.Z) < half.Z + b.half.Z - 1 then
					return true
				end
			end
		end
	end
	return false
end

local function pickWeighted(list, avoid)
	local total = 0
	for _, t in ipairs(list) do
		if t ~= avoid then
			total += t.weight
		end
	end
	local x = rng:NextNumber() * total
	for _, t in ipairs(list) do
		if t ~= avoid then
			x -= t.weight
			if x <= 0 then
				return t
			end
		end
	end
	return list[1]
end

-- All the ways template t can join onto doorway S (heading `dir`): which of its doorways
-- is the way in, which is the way on (never heading back south), and where it ends up
local function fits(t, S, dir, needSide)
	local out = {}
	for _, e in ipairs(t.openings) do
		local k = ((dir + 2) - e.dir) % 4
		local C = S - turn(k):VectorToWorldSpace(e.point)
		local half, doors = layout(t, C, k)
		local entrance
		for _, d in ipairs(doors) do
			if d.opening == e then
				entrance = d
			end
		end
		for _, x in ipairs(doors) do
			if x ~= entrance and x.dir ~= 2 then
				local side
				if needSide then
					for _, a in ipairs(doors) do
						if a ~= entrance and a ~= x and a.dir ~= 2 then
							side = a
						end
					end
				end
				if side or not needSide then
					table.insert(out, { t = t, C = C, k = k, half = half, doors = doors, entrance = entrance, exit = x, side = side })
				end
			end
		end
	end
	return out
end

-- The Cultist room, joined onto doorway `side` of piece `fit` (if it fits there)
local function placeCultistRoom(model, fit, boxes)
	if not cultistTemplate then
		return nil
	end
	for _, c in ipairs(fits(cultistTemplate, fit.side.S, fit.side.dir, false)) do
		if not overlaps(c.C, c.half) then
			local inner = Instance.new("Model")
			inner.Name = "CultistRoom"
			local room = cultistTemplate.model:Clone()
			room:PivotTo(CFrame.new(c.C) * turn(c.k) * cultistTemplate.pivot)
			room.Parent = inner
			for _, d in ipairs(c.doors) do
				if d ~= c.entrance then
					placeCap(inner, d.S, d.dir)
				end
			end
			placeDoorway(model, fit.side.S, fit.side.dir, true)
			local floorC = Vector3.new(c.C.X, FLOOR_Y + (c.C.Y - cultistTemplate.center.Y), c.C.Z)
			addGlow(inner, floorC + up(c.half.Y * 1.2), Color3.fromRGB(255, 30, 20), 0.9, 30)
			inner.Parent = model
			table.insert(boxes, { C = c.C, half = c.half })
			-- the monster appears halfway between the middle of the room and its boarded door
			return floorC:Lerp(c.entrance.S, 0.5)
		end
	end
	return nil
end

local function spawnSpot(model, pos)
	mk(model, "SpawnSpot", Vector3.new(1, 0.2, 1), CFrame.new(pos + up(0.1)), Color3.new(1, 1, 1), Enum.Material.SmoothPlastic, {
		Transparency = 1,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
	})
end

local function generateNext()
	local prev = rooms[lastIndex]
	local fit
	if not prev then
		-- the Entrance room: turned so its way out faces north
		local o = startTemplate.openings[1]
		for _, x in ipairs(startTemplate.openings) do
			if x.dir == 0 then
				o = x
			end
		end
		local k = (0 - o.dir) % 4
		local half, doors = layout(startTemplate, ORIGIN, k)
		local exit
		for _, d in ipairs(doors) do
			if d.opening == o then
				exit = d
			end
		end
		fit = { t = startTemplate, C = ORIGIN, k = k, half = half, doors = doors, exit = exit }
	else
		-- the piece after the Entrance has a spare side door for the Cultist room
		local wantSide = lastIndex == 1 and cultistTemplate ~= nil
		local options = {}
		for _ = 1, 12 do
			local t = pickWeighted(pool, prev.template)
			for _, f in ipairs(fits(t, prev.exit.S, prev.exit.dir, wantSide)) do
				table.insert(options, f)
			end
		end
		if #options == 0 and wantSide then
			wantSide = false
			for _, t in ipairs(pool) do
				for _, f in ipairs(fits(t, prev.exit.S, prev.exit.dir, false)) do
					table.insert(options, f)
				end
			end
		end
		for _, f in ipairs(shuffled(options)) do
			if not overlaps(f.C, f.half) then
				fit = f
				break
			end
		end
		if not fit then
			warn("[Tomb] No piece fits without overlapping, using one anyway")
			fit = options[1]
		end
	end

	lastIndex += 1
	local model = Instance.new("Model")
	model.Name = "Room_" .. lastIndex
	model:SetAttribute("RoomType", fit.t.name)

	local piece = fit.t.model:Clone()
	piece:PivotTo(CFrame.new(fit.C) * turn(fit.k) * fit.t.pivot)
	piece.Parent = model

	local floorC = Vector3.new(fit.C.X, fit.C.Y + (FLOOR_Y - fit.t.center.Y), fit.C.Z)
	local boxes = { { C = fit.C, half = fit.half } }
	-- Read by the monster script: the middle of the floor and how far the piece reaches
	model:SetAttribute("Center", floorC)
	model:SetAttribute("Half", fit.half)

	local spots = {}
	for _, d in ipairs(fit.doors) do
		local spot = floorC:Lerp(d.S, 0.5)
		table.insert(spots, spot)
		spawnSpot(model, spot)
		if d ~= fit.entrance and d ~= fit.exit and d ~= fit.side then
			placeCap(model, d.S, d.dir)
		end
	end

	if fit.side then
		local start = placeCultistRoom(model, fit, boxes)
		if start then
			model:SetAttribute("MonsterStart", start)
		else
			placeCap(model, fit.side.S, fit.side.dir)
		end
	end

	placeDoorway(model, fit.exit.S, fit.exit.dir, lastIndex == 1 or rng:NextNumber() < BOARDED_CHANCE)
	if fit.t.isRoom and rng:NextNumber() < LIGHT_CHANCE then
		addGlow(model, floorC + up(fit.half.Y * 1.3), Color3.fromRGB(255, 150, 70), TORCH_BRIGHTNESS, TORCH_RANGE)
	end
	model.Parent = container

	rooms[lastIndex] = {
		model = model,
		template = fit.t,
		floor = floorC,
		boxes = boxes,
		entrance = fit.entrance,
		exit = fit.exit,
		spots = spots,
		sealed = false,
	}

	-- Stamina syringes turn up at random
	if lastIndex > 1 and rng:NextNumber() < SYRINGE_CHANCE then
		spawnSyringe(rooms[lastIndex])
	end
end

-- Closes the doorway leading back to a piece that has been deleted
local function sealEntrance(room)
	if room and not room.sealed and room.entrance then
		room.sealed = true
		placeCap(room.model, room.entrance.S, room.entrance.dir)
	end
end

local function inside(room, pos, margin)
	for _, b in ipairs(room.boxes) do
		local off = pos - b.C
		if math.abs(off.X) <= b.half.X and math.abs(off.Z) <= b.half.Z and math.abs(off.Y) <= b.half.Y + margin then
			return true
		end
	end
	return false
end

-- Removes loose items (dropped axes etc.) lying inside a piece about to be deleted
local function clearItemsIn(room)
	for _, item in ipairs(CollectionService:GetTagged(ITEM_TAG)) do
		local handle = item:FindFirstChild("Handle")
		if handle and handle:IsDescendantOf(workspace) and not isHeld(item) and inside(room, handle.Position, 20) then
			item:Destroy()
		end
	end
end

-- Keeps exactly one axe per player in the world (held, dropped or lying in the spawn room).
-- Extra axes appear in the spawn room when more players join.
local function countAxes()
	local n = 0
	for _, item in ipairs(CollectionService:GetTagged(ITEM_TAG)) do
		if item.Name == "Axe" and item:IsDescendantOf(game) then
			n += 1
		end
	end
	return n
end

local function ensureAxes()
	local room = rooms[firstAlive]
	if not room then
		return
	end
	local need = #Players:GetPlayers() - countAxes()
	local slot = room.axeSlots or 0
	for _ = 1, need do
		slot += 1
		spawnAxe(room, slot)
	end
	room.axeSlots = slot
end

--// ATMOSPHERE --------------------------------------------------
Lighting.Ambient = AMBIENT
Lighting.OutdoorAmbient = AMBIENT
Lighting.Brightness = 0
Lighting.ClockTime = 0
Lighting.FogColor = Color3.new(0, 0, 0)
Lighting.FogStart = 5
Lighting.FogEnd = FOG_END

-- GRAPHICS -------------------------------------------------------
-- Real-time shadows from every torch and the flashlight (Roblox's most realistic lighting).
-- (These replaced the old Lighting.Technology = Future setting.)
pcall(function()
	Lighting.LightingStyle = Enum.LightingStyle.Realistic
	Lighting.PrioritizeLightingQuality = true
end)
Lighting.GlobalShadows = true
Lighting.ShadowSoftness = 0.2
Lighting.EnvironmentDiffuseScale = 0.15
Lighting.EnvironmentSpecularScale = 0.2 -- (higher reflects the sky, which makes dark things look grey)
Lighting.ExposureCompensation = 0.25

local function effect(className, name, props)
	local old = Lighting:FindFirstChild(name)
	if old then
		old:Destroy()
	end
	local e = Instance.new(className)
	e.Name = name
	for k, v in pairs(props) do
		e[k] = v
	end
	e.Parent = Lighting
	return e
end
-- thick, cold dust in the air that swallows everything in the distance
effect("Atmosphere", "TombAtmosphere", {
	Density = 0.42,
	Offset = 0,
	Color = Color3.fromRGB(30, 28, 25),
	Decay = Color3.fromRGB(12, 10, 9),
	Glare = 0,
	Haze = 2.2,
})
-- flames, eyes and the flash glow and bleed
effect("BloomEffect", "TombBloom", { Intensity = 0.7, Size = 30, Threshold = 1.4 })
-- graded like old film: low saturation, crushed blacks, a sickly tint
effect("ColorCorrectionEffect", "TombGrade", {
	Brightness = -0.02,
	Contrast = 0.18,
	Saturation = -0.3,
	TintColor = Color3.fromRGB(236, 232, 218),
})
-- the far end of a hall goes soft
effect("DepthOfFieldEffect", "TombFocus", { FarIntensity = 0.22, FocusDistance = 18, InFocusRadius = 32, NearIntensity = 0 })

-- (Torch flicker used to run here. It now runs on each player's screen in the
-- TorchFlicker LocalScript, so it no longer sends network traffic.)

--// PLAYERS -----------------------------------------------------
for _ = 1, ROOMS_AHEAD + 1 do
	generateNext()
end
ensureAxes()

-- Any item that already exists gets its pickup prompt
for _, item in ipairs(CollectionService:GetTagged(ITEM_TAG)) do
	task.spawn(setupItem, item)
end

local playerRoom = {}
local lost = {}

-- Players appear between the middle of the piece and its way out, facing the way out
local function safeSpot(room)
	local spot = room.floor:Lerp(room.exit.S, 0.2) + up(4)
	return CFrame.lookAt(spot, spot + DIRS[room.exit.dir])
end

local function roomIndexAt(pos)
	for i = firstAlive, lastIndex do
		local r = rooms[i]
		if r and inside(r, pos, 8) then
			return i
		end
	end
	return nil
end

local function sendToTomb(char, room)
	room = room or rooms[firstAlive]
	if room then
		char:PivotTo(safeSpot(room))
	end
end

local function onCharacter(plr, char)
	local hrp = char:WaitForChild("HumanoidRootPart", 10)
	if not hrp then
		return
	end
	task.wait()
	playerRoom[plr] = nil
	lost[plr] = 0
	sendToTomb(char)

	-- One axe per player: a new player (or a respawn that lost its axe) gets one in the spawn room
	ensureAxes()
end

local function onPlayer(plr)
	plr.CharacterAdded:Connect(function(char)
		onCharacter(plr, char)
	end)
	if plr.Character then
		task.spawn(onCharacter, plr, plr.Character)
	end
end

Players.PlayerAdded:Connect(onPlayer)
for _, plr in ipairs(Players:GetPlayers()) do
	onPlayer(plr)
end

Players.PlayerRemoving:Connect(function(plr)
	playerRoom[plr] = nil
	lost[plr] = nil
end)

-- Main loop: track progress, generate ahead, delete behind
task.spawn(function()
	while true do
		task.wait(0.25)

		local furthest, rearmost = 0, math.huge
		for _, plr in ipairs(Players:GetPlayers()) do
			local char = plr.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			if hrp then
				local idx = roomIndexAt(hrp.Position)
				if idx then
					playerRoom[plr] = idx
					lost[plr] = 0
					plr:SetAttribute("TombRoom", idx)
				else
					lost[plr] = (lost[plr] or 0) + 1
					if lost[plr] >= 12 then -- about 3 seconds outside the tomb
						sendToTomb(char, rooms[playerRoom[plr] or firstAlive])
						lost[plr] = 0
					end
				end

				local i = playerRoom[plr]
				if i then
					furthest = math.max(furthest, i)
					rearmost = math.min(rearmost, i)
				end
			end
		end

		if furthest > 0 then
			while lastIndex < furthest + ROOMS_AHEAD do
				generateNext()
			end

			local keepFrom = math.max(1, rearmost - ROOMS_BEHIND)
			while firstAlive < keepFrom do
				local gone = rooms[firstAlive]
				clearItemsIn(gone)
				gone.model:Destroy()
				rooms[firstAlive] = nil
				firstAlive += 1
			end
			sealEntrance(rooms[firstAlive])
		end
	end
end)
