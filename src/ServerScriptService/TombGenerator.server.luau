--[[
	SPINETINGLER - Infinite Tomb Generator (large rooms, planks, items)
	------------------------------------------------------------
	SETUP:
	1. Put this in a normal SCRIPT inside ServerScriptService
	   (replace the old contents completely).
	2. Use the updated HUD LocalScript too (adds the Backspace drop key).
	3. Press Play.

	GAMEPLAY:
	- Every room's exit is boarded up with planks.
	- There is always exactly ONE axe per player lying near the spawn.
	  (More players joining = more axes. A player can only carry one.)
	- Stamina Syringes are scattered randomly through the tomb. Equip one and
	  click: it refills your stamina and gives a short speed boost.
	- Walk up to an item and press E to pick it up (a prompt shows its
	  name and the key). It goes into the HUD inventory.
	- Equip the axe (1-4), then click (or press E at the planks) to chop.
	- Press Backspace to drop the item you are holding.
	- Each player has a "TombRoom" attribute = current room number.
	- Rooms come in different sizes: tight winding passages under a low ceiling,
	  long halls (2-3 cells with no walls) and 2x2 grand halls with a skull mound.
	- Every room is dressed like the Paris catacombs: walls of stacked femurs and
	  skulls, skull friezes, bone-wrapped columns, inscriptions, bone piles, ossuary
	  barrels, chains, cobwebs, dripping water and dust (see CATACOMB DETAILING).
	- On top of that every room gets flagstones, masonry, stalactites, roots and rubble,
	  and often traces of earlier victims: skeletons with lanterns, tally marks,
	  bloody handprints and warnings in blood (see EXTRA DETAIL).
	- Behind the spawn room is a boarded-up cultist chamber (summoning circle, kneeling
	  cultists, altar, braziers). The monster starts the game there and breaks out.
	- Torch flicker runs on each player's screen (TorchFlicker LocalScript), not here.
]]

local Players = game:GetService("Players")
local Lighting = game:GetService("Lighting")
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Debris = game:GetService("Debris")
local RunService = game:GetService("RunService")

if not RunService:IsServer() then
	warn("[Tomb] This must be a normal Script in ServerScriptService, not a LocalScript (and not inside another script).")
	return
end

--// CONFIG ------------------------------------------------------
local ORIGIN = Vector3.new(0, -250, 0) -- where room 1 sits (below the map)
local ROOMS_AHEAD = 5
local ROOMS_BEHIND = 5

-- Darkness: the flashlight should be the player's main light source
local AMBIENT = Color3.fromRGB(1, 1, 2)
local FOG_END = 90
local TORCHES_PER_ROOM = 1
local TORCH_CHANCE = 0.5
local TORCH_BRIGHTNESS = 0.45
local TORCH_RANGE = 16
local SCONCE_CHANCE = 0.65 -- chance a room has a burning torch on one of its walls

-- Room size (studs). CELL is the footprint, H the ceiling height.
local CELL = 90
local WALL_T = 4
local H = 26
local DW = 12 -- doorway width
local DH = 14 -- doorway height

-- Planks / axe
local PLANK_HITS = 3 -- axe hits needed to clear a doorway
local CHOP_COOLDOWN = 0.2
local MAX_ITEMS = 4 -- must match the HUD slot count

-- Room variety
local PASSAGE_CHANCE = 0.2 -- chance that a stretch of tight passages begins here
local PASSAGE_MAX_LENGTH = 3 -- a run of passages is 1..this many rooms long
local PASSAGE_MIN_WIDTH = 6 -- studs; the narrowest tunnels
local PASSAGE_MAX_WIDTH = 9
local PASSAGE_CEILING = 10 -- studs; low ceiling over the passages
local BIG_ROOM_CHANCE = 0.2 -- chance that a huge room begins here (long halls and 2x2 grand halls)
local SYRINGE_CHANCE = 0.06 -- chance each new room (after the first) has a stamina syringe: about 1 room in 16

-- Extra detail (chance per room, 0 = never, 1 = every room)
local REMAINS_CHANCE = 0.4 -- the skeleton of someone who came down before you, with their lantern
local SCRAWL_CHANCE = 0.3 -- a warning written in blood on a wall
local HANDPRINT_CHANCE = 0.25 -- bloody handprints dragged down a wall
local TALLY_CHANCE = 0.3 -- tally marks scratched into a wall
local GRATE_CHANCE = 0.3 -- an iron drain grate in the floor

local STONE = Color3.fromRGB(150, 138, 114) -- pale catacomb limestone
local DARK_STONE = Color3.fromRGB(88, 80, 68)
local FLOOR = Color3.fromRGB(96, 88, 76)
local WALL_MATERIAL = Enum.Material.Limestone
local BONE = Color3.fromRGB(215, 205, 185)
local GOLD = Color3.fromRGB(235, 185, 50)
local WOOD = Color3.fromRGB(80, 52, 28)
local IRON = Color3.fromRGB(38, 38, 42)
--// END CONFIG --------------------------------------------------

local rng = Random.new()

local HALF = CELL / 2 - WALL_T -- inner half-size of a room (36)
local A = 26 -- how far "corner" props sit from the centre
local ITEM_TAG = "PickupItem"
local BARRIER_TAG = "PlankBarrier"

-- Headings: 0 = north, 1 = east, 2 = south, 3 = west
local DIRS = {
	[0] = Vector3.new(0, 0, -1),
	[1] = Vector3.new(1, 0, 0),
	[2] = Vector3.new(0, 0, 1),
	[3] = Vector3.new(-1, 0, 0),
}

local CORNERS = {
	Vector3.new(1, 0, 1),
	Vector3.new(1, 0, -1),
	Vector3.new(-1, 0, 1),
	Vector3.new(-1, 0, -1),
}

-- 8 spots around the room that stay clear of the doorway lines
local RING = {}
for _, sx in ipairs({ -1, 1 }) do
	for _, sz in ipairs({ -1, 1 }) do
		table.insert(RING, Vector3.new(sx * A, 0, sz * 12))
		table.insert(RING, Vector3.new(sx * 12, 0, sz * A))
	end
end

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

-- Size of something against the wall on side s
-- along = length along the wall, depth = thickness away from the wall
local function orient(s, along, upSize, depth)
	if s % 2 == 0 then
		return Vector3.new(along, upSize, depth)
	end
	return Vector3.new(depth, upSize, along)
end

local function flame(parent, pos, scale)
	local f = mk(parent, "Flame", Vector3.new(0.5, 0.5, 0.5), CFrame.new(pos), Color3.new(1, 0.5, 0), Enum.Material.Neon, {
		Transparency = 1,
		CanCollide = false,
	})
	local fire = Instance.new("Fire")
	fire.Size = 3 * scale
	fire.Heat = 3
	fire.Color = Color3.fromRGB(255, 140, 40)
	fire.SecondaryColor = Color3.fromRGB(255, 60, 10)
	fire.Parent = f

	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 150, 70)
	light.Range = TORCH_RANGE
	light.Brightness = TORCH_BRIGHTNESS * scale
	light.Shadows = scale >= 1 -- torches and sconces cast real shadows; small candles don't (cheaper)
	light:SetAttribute("Base", light.Brightness)
	light.Parent = f
	CollectionService:AddTag(light, "TombFlicker")
end

local function candle(m, pos, hgt, scale)
	mk(m, "Candle", Vector3.new(hgt, 0.7, 0.7), CFrame.new(pos + up(hgt / 2)) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(225, 215, 190), Enum.Material.SmoothPlastic, {
		Shape = Enum.PartType.Cylinder,
	})
	flame(m, pos + up(hgt + 0.5), scale)
end

local function addTorches(m, C)
	local picks = shuffled(CORNERS)
	for i = 1, TORCHES_PER_ROOM do
		if rng:NextNumber() < TORCH_CHANCE then
			local c = picks[i]
			local pos = C + Vector3.new(c.X * (HALF - 4.5), 0, c.Z * (HALF - 4.5)) -- clear of the corner columns
			mk(m, "TorchStand", Vector3.new(0.9, 5, 0.9), CFrame.new(pos + up(2.5)), WOOD, Enum.Material.Wood)
			flame(m, pos + up(5.6), 1)
		end
	end
end

-- An iron sconce with a burning torch on one of the plain walls
local function addSconce(m, C, entrance, exit, open)
	if rng:NextNumber() > SCONCE_CHANCE then
		return
	end
	local sides = {}
	for s = 0, 3 do
		if s ~= entrance and s ~= exit and not (open and open[s]) then
			table.insert(sides, s)
		end
	end
	if #sides == 0 then
		return
	end
	local s = sides[rng:NextInteger(1, #sides)]
	local d, t = DIRS[s], tangentOf(s)
	local wallPos = C + d * (HALF - 0.2) + t * (rng:NextNumber(-3, 3)) + up(10.5)
	mk(m, "SconcePlate", orient(s, 1.2, 1.6, 0.3), CFrame.new(wallPos), IRON, Enum.Material.Metal, { CanCollide = false })
	mk(m, "SconceArm", orient(s, 0.25, 0.25, 1.6), CFrame.new(wallPos - d * 0.8), IRON, Enum.Material.Metal, { CanCollide = false })
	mk(m, "SconceCup", Vector3.new(0.9, 0.5, 0.9), CFrame.new(wallPos - d * 1.5 + up(0.1)), IRON, Enum.Material.Metal, { CanCollide = false })
	mk(m, "SconceTorch", Vector3.new(0.45, 1.6, 0.45), CFrame.new(wallPos - d * 1.5 + up(0.8)), WOOD, Enum.Material.Wood, { CanCollide = false })
	flame(m, wallPos - d * 1.5 + up(1.9), 1)
end

--// ROOM SHELL --------------------------------------------------
local function buildShell(model, C, entranceSide, exitSide, open)
	mk(model, "Floor", Vector3.new(CELL, 2, CELL), CFrame.new(C + up(-1)), FLOOR, Enum.Material.Cobblestone)
	mk(model, "Ceiling", Vector3.new(CELL, 2, CELL), CFrame.new(C + up(H + 1)), DARK_STONE, Enum.Material.Rock)

	for s = 0, 3 do
		local d = DIRS[s]
		local t = tangentOf(s)
		local base = C + d * (CELL / 2 - WALL_T / 2)
		local len = (s % 2 == 0) and CELL or (CELL - 2 * WALL_T)

		if open and open[s] then
			-- joins the next part of a big room: no wall at all
		elseif s == entranceSide or s == exitSide then
			local seg = (len - DW) / 2
			local off = DW / 2 + seg / 2
			for _, sign in ipairs({ -1, 1 }) do
				mk(model, "Wall", orient(s, seg, H, WALL_T), CFrame.new(base + t * (off * sign) + up(H / 2)), STONE, WALL_MATERIAL)
			end
			mk(model, "Lintel", orient(s, DW, H - DH, WALL_T), CFrame.new(base + up(DH + (H - DH) / 2)), STONE, WALL_MATERIAL)
		else
			mk(model, "Wall", orient(s, len, H, WALL_T), CFrame.new(base + up(H / 2)), STONE, WALL_MATERIAL)
		end
	end

	-- A solid post in every corner. Normally the north/south walls cover the corners, but where
	-- those sides are open (long and grand halls) there would be a 4-stud gap out into the void.
	local k = CELL / 2 - WALL_T / 2
	for _, c in ipairs(CORNERS) do
		mk(model, "CornerPost", Vector3.new(WALL_T, H, WALL_T), CFrame.new(C + Vector3.new(c.X * k, H / 2, c.Z * k)), STONE, WALL_MATERIAL)
	end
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

-- Where each axe lies, relative to the spot near the room's entrance (along, depth)
local AXE_SLOTS = {
	{ 6, 0 },
	{ -6, 0 },
	{ 3, -5 },
	{ -3, -5 },
}

local function spawnAxe(room, k)
	k = k or 1
	local slot = AXE_SLOTS[((k - 1) % #AXE_SLOTS) + 1]
	local extra = math.floor((k - 1) / #AXE_SLOTS) * 6
	local side = room.entranceSide or ((room.exitSide + 2) % 4)
	local pos = room.C + DIRS[side] * (HALF * 0.5 + slot[2] + extra) + tangentOf(side) * slot[1] + up(0.6)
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

-- Lies on the clear lines running through the doorways, so it never ends up inside a prop
local function spawnSyringe(room)
	local side = rng:NextInteger(0, 3)
	local pos = room.C + DIRS[side] * rng:NextNumber(17, 30) + tangentOf(side) * rng:NextNumber(-4, 4) + up(0.5)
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

--// PLANKS ------------------------------------------------------
local function buildPlanks(model, C, s)
	local d = DIRS[s]
	local folder = Instance.new("Model")
	folder.Name = "Planks"

	local face = C + d * (HALF - 0.4)
	local function board(y, len, angle, depthShift)
		local size = orient(s, len, 1.3, 0.6)
		local rot = (s % 2 == 0) and CFrame.Angles(0, 0, angle) or CFrame.Angles(angle, 0, 0)
		local shade = rng:NextInteger(-12, 12)
		mk(folder, "Plank", size, CFrame.new(face - d * depthShift + up(y)) * rot, Color3.fromRGB(95 + shade, 68 + shade, 40 + shade), Enum.Material.Wood)
	end

	for _, y in ipairs({ 1.7, 4.4, 7.1, 9.8, 12.5 }) do
		board(y, DW + 3, rng:NextNumber(-0.05, 0.05), 0)
	end
	local diag = math.atan2(DH, DW)
	local diagLen = math.sqrt(DW * DW + DH * DH) + 3
	board(DH / 2, diagLen, diag, 0.6)
	board(DH / 2, diagLen, -diag, 0.6)

	local hitbox = mk(folder, "PlankHitbox", orient(s, DW, DH, 3), CFrame.new(face + up(DH / 2)), Color3.new(1, 1, 1), Enum.Material.SmoothPlastic, {
		Transparency = 1,
		CanCollide = false,
	})
	hitbox:SetAttribute("HitsLeft", PLANK_HITS)
	CollectionService:AddTag(hitbox, BARRIER_TAG)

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

	folder.Parent = model
end

--// THE 10 ROOM TYPES -------------------------------------------
-- Props stay out of the central cross so doorways are never blocked

-- 1. Pillar Hall
local function pillarHall(m, C)
	local coords = { -28, -20, -12, 12, 20, 28 }
	for _, sx in ipairs(coords) do
		for _, sz in ipairs(coords) do
			local pos = C + Vector3.new(sx, 0, sz)
			mk(m, "PillarBase", Vector3.new(4.4, 1, 4.4), CFrame.new(pos + up(0.5)), DARK_STONE, Enum.Material.Slate)
			if rng:NextNumber() < 0.2 then
				local hgt = rng:NextNumber(4, 10)
				mk(m, "BrokenPillar", Vector3.new(3, hgt, 3), CFrame.new(pos + up(1 + hgt / 2)) * CFrame.Angles(0, rng:NextNumber(0, 6), 0), STONE, Enum.Material.Slate)
			else
				mk(m, "Pillar", Vector3.new(3, H - 2, 3), CFrame.new(pos + up(1 + (H - 2) / 2)), STONE, Enum.Material.Slate)
				mk(m, "PillarCap", Vector3.new(4.4, 1, 4.4), CFrame.new(pos + up(H - 0.5)), DARK_STONE, Enum.Material.Slate)
			end
		end
	end
end

-- 2. Sarcophagus Chamber
local function sarc(m, pos, quarter, scale)
	local cf = CFrame.new(pos) * CFrame.Angles(0, math.rad(quarter * 90), 0)
	mk(m, "SarcophagusBase", Vector3.new(7, 3, 14) * scale, cf * CFrame.new(0, 1.5 * scale, 0), STONE, Enum.Material.Slate)
	mk(
		m,
		"SarcophagusLid",
		Vector3.new(6.4, 1.2, 13.4) * scale,
		cf * CFrame.new(rng:NextNumber(-0.7, 0.7), 3.6 * scale, rng:NextNumber(-0.5, 0.5)) * CFrame.Angles(0, math.rad(rng:NextInteger(-6, 6)), 0),
		DARK_STONE,
		Enum.Material.Slate
	)
	return cf
end

local function sarcophagusChamber(m, C)
	local cf = sarc(m, C, rng:NextInteger(0, 1), 1.4)
	for _, off in ipairs({ Vector3.new(-8, 0, -11.5), Vector3.new(8, 0, 11.5) }) do
		candle(m, (cf * CFrame.new(off)).Position, 1.6, 0.6)
	end
	for _, c in ipairs(CORNERS) do
		sarc(m, C + Vector3.new(c.X * A, 0, c.Z * A), rng:NextInteger(0, 1), 1)
	end
end

-- 3. Catacomb Niches (coffin slots stacked along the walls)
local function catacomb(m, C)
	local offs = {}
	local o = DW / 2 + 4.5
	while o <= HALF - 2.2 do
		table.insert(offs, o)
		table.insert(offs, -o)
		o += 4.4
	end
	for s = 0, 3 do
		local d, t = DIRS[s], tangentOf(s)
		for _, off in ipairs(offs) do
			for row = 0, 2 do
				local pos = C + d * (HALF - 1) + t * off + up(1.5 + row * 3.6)
				mk(m, "Niche", orient(s, 4, 2.8, 2), CFrame.new(pos), Color3.fromRGB(28, 23, 20), Enum.Material.Wood)
				if rng:NextNumber() < 0.5 then
					mk(
						m,
						"Bone",
						orient(s, rng:NextNumber(1.5, 2.6), 0.4, 0.4),
						CFrame.new(pos - d * 1.2 + t * rng:NextNumber(-1.2, 1.2) + up(rng:NextNumber(-0.8, 0.8))) * CFrame.Angles(0, rng:NextNumber(-0.5, 0.5), 0),
						BONE,
						Enum.Material.Slate,
						{ CanCollide = false }
					)
				end
				if row == 2 and rng:NextNumber() < 0.35 then
					mk(m, "Skull", Vector3.new(1.1, 1.1, 1.1), CFrame.new(pos + up(1.95) - d * 0.2), BONE, Enum.Material.Slate, {
						Shape = Enum.PartType.Ball,
						CanCollide = false,
					})
				end
			end
		end
	end
end

-- 4. Blood Pool
local function bloodPool(m, C)
	mk(m, "PoolRim", Vector3.new(0.6, 28, 28), CFrame.new(C + up(0.3)) * CFrame.Angles(0, 0, math.rad(90)), DARK_STONE, Enum.Material.Slate, {
		Shape = Enum.PartType.Cylinder,
	})
	mk(m, "Blood", Vector3.new(0.2, 23, 23), CFrame.new(C + up(0.7)) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(110, 5, 5), Enum.Material.Glass, {
		Shape = Enum.PartType.Cylinder,
		Reflectance = 0.2,
		CanCollide = false,
	})
	for _ = 1, 10 do
		local a, r = rng:NextNumber(0, math.pi * 2), rng:NextNumber(16, 31)
		local dia = rng:NextNumber(2, 6)
		mk(m, "Splat", Vector3.new(0.05, dia, dia), CFrame.new(C + Vector3.new(math.cos(a) * r, 0.05, math.sin(a) * r)) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(80, 4, 4), Enum.Material.SmoothPlastic, {
			Shape = Enum.PartType.Cylinder,
			CanCollide = false,
		})
	end
	for _ = 1, 8 do
		local a, r = rng:NextNumber(0, math.pi * 2), rng:NextNumber(15, 30)
		mk(m, "Bone", Vector3.new(rng:NextNumber(1.2, 2.4), 0.4, 0.4), CFrame.new(C + Vector3.new(math.cos(a) * r, 0.2, math.sin(a) * r)) * CFrame.Angles(0, rng:NextNumber(0, 6), 0), BONE, Enum.Material.Slate, {
			CanCollide = false,
		})
	end
end

-- 5. Statue Hall
local function statue(m, pos, C)
	local cf = CFrame.lookAt(pos, Vector3.new(C.X, pos.Y, C.Z))
	local marble = Color3.fromRGB(150, 145, 135)
	mk(m, "StatuePedestal", Vector3.new(4, 1.6, 4), cf * CFrame.new(0, 0.8, 0), DARK_STONE, Enum.Material.Slate)
	mk(m, "StatueBody", Vector3.new(2.6, 5, 1.5), cf * CFrame.new(0, 4.1, 0), marble, Enum.Material.Marble)
	mk(m, "StatueHead", Vector3.new(1.6, 1.8, 1.6), cf * CFrame.new(0, 7.5, 0), marble, Enum.Material.Marble)
	for _, sgn in ipairs({ -1, 1 }) do
		mk(m, "StatueArm", Vector3.new(0.8, 4, 0.8), cf * CFrame.new(1.7 * sgn, 4.3, 0) * CFrame.Angles(0, 0, -math.rad(8) * sgn), marble, Enum.Material.Marble)
		mk(m, "StatueEye", Vector3.new(0.25, 0.25, 0.1), cf * CFrame.new(0.4 * sgn, 7.6, -0.83), Color3.fromRGB(255, 0, 0), Enum.Material.Neon, {
			CanCollide = false,
		})
	end
end

local function statueHall(m, C)
	for _, p in ipairs(RING) do
		statue(m, C + p, C)
	end
end

-- 6. Treasure Vault
local function goldPile(m, pos, radius)
	local layers = { { 1.0, 1.2 }, { 0.68, 1.2 }, { 0.36, 1.0 } }
	local y = 0
	for _, l in ipairs(layers) do
		mk(m, "GoldMound", Vector3.new(l[2], radius * 2 * l[1], radius * 2 * l[1]), CFrame.new(pos + up(y + l[2] / 2)) * CFrame.Angles(0, 0, math.rad(90)), GOLD, Enum.Material.Metal, {
			Shape = Enum.PartType.Cylinder,
		})
		y += l[2]
	end
	for _ = 1, 14 do
		local a, r = rng:NextNumber(0, math.pi * 2), rng:NextNumber(radius * 0.9, radius * 1.5)
		local sz = rng:NextNumber(0.5, 1.1)
		mk(m, "Gold", Vector3.new(sz * 1.5, sz * 0.4, sz * 1.5), CFrame.new(pos + Vector3.new(math.cos(a) * r, sz * 0.2, math.sin(a) * r)) * CFrame.Angles(0, rng:NextNumber(0, 6), 0), GOLD, Enum.Material.Metal, {
			CanCollide = false,
		})
	end
	local glow = mk(m, "GoldGlow", Vector3.new(0.5, 0.5, 0.5), CFrame.new(pos + up(4)), GOLD, Enum.Material.Neon, {
		Transparency = 1,
		CanCollide = false,
	})
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 200, 100)
	light.Range = 12
	light.Brightness = 0.25
	light.Shadows = false
	light.Parent = glow
end

local function chest(m, pos)
	local cf = CFrame.new(pos) * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0)
	mk(m, "ChestBody", Vector3.new(4, 2, 2.6), cf * CFrame.new(0, 1, 0), WOOD, Enum.Material.Wood)
	mk(m, "ChestLid", Vector3.new(4.1, 1, 2.7), cf * CFrame.new(0, 2.5, 0), WOOD, Enum.Material.Wood)
	for _, sgn in ipairs({ -1, 1 }) do
		mk(m, "ChestBand", Vector3.new(0.5, 3.1, 2.8), cf * CFrame.new(1.4 * sgn, 1.55, 0), IRON, Enum.Material.Metal)
	end
end

local function treasureVault(m, C)
	local spots = shuffled(RING)
	for i = 1, 6 do
		goldPile(m, C + spots[i], rng:NextNumber(3, 4.6))
	end
	for i = 7, 8 do
		chest(m, C + spots[i])
	end
end

-- 7. Altar Room (against a wall that has no doorway)
local function altar(m, C, info)
	local free = {}
	for s = 0, 3 do
		if s ~= info.entranceSide and s ~= info.exitSide then
			table.insert(free, s)
		end
	end
	local s = free[rng:NextInteger(1, #free)]
	local d, t = DIRS[s], tangentOf(s)

	mk(m, "AltarBase", orient(s, 14, 3.5, 6), CFrame.new(C + d * (HALF - 3) + up(1.75)), STONE, Enum.Material.Slate)
	mk(m, "AltarTop", orient(s, 15, 0.8, 7), CFrame.new(C + d * (HALF - 3.5) + up(3.9)), DARK_STONE, Enum.Material.Slate)
	for _, sign in ipairs({ -1, 1 }) do
		candle(m, C + d * (HALF - 3.5) + t * (6.5 * sign) + up(4.3), 2.6, 0.7)
	end

	-- benches facing the altar, with an aisle down the middle
	for _, dist in ipairs({ 14, 22 }) do
		for _, sign in ipairs({ -1, 1 }) do
			mk(m, "Bench", orient(s, 10, 1.6, 1.8), CFrame.new(C + d * (HALF - dist) + t * (10.5 * sign) + up(0.8)), WOOD, Enum.Material.Wood)
		end
	end

	-- glowing eye on the wall
	local eyeBase = C + d * (HALF - 0.2) + up(14)
	local rot = (s % 2 == 0) and CFrame.Angles(0, math.rad(90), 0) or CFrame.new()
	local function disc(name, dia, depth, color, mat)
		return mk(m, name, Vector3.new(0.3, dia, dia), CFrame.new(eyeBase - d * depth) * rot, color, mat, {
			Shape = Enum.PartType.Cylinder,
			CanCollide = false,
		})
	end
	local outer = disc("EyeOuter", 9, 0, Color3.fromRGB(200, 0, 0), Enum.Material.Neon)
	disc("EyeMid", 6.3, 0.15, Color3.new(0, 0, 0), Enum.Material.SmoothPlastic)
	disc("EyePupil", 3.3, 0.3, Color3.fromRGB(255, 20, 20), Enum.Material.Neon)
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 40, 40)
	light.Range = 14
	light.Brightness = 0.5
	light.Shadows = false
	light.Parent = outer
end

-- 8. Collapsed Rubble
local function rubble(m, C)
	local corners = shuffled(CORNERS)
	for i = 1, 3 do
		local c = corners[i]
		for _ = 1, rng:NextInteger(10, 14) do
			local sz = Vector3.new(rng:NextNumber(3, 7), rng:NextNumber(2, 5), rng:NextNumber(3, 7))
			local x = math.clamp(c.X * A + rng:NextNumber(-8, 8), -33, 33)
			local z = math.clamp(c.Z * A + rng:NextNumber(-8, 8), -33, 33)
			local g = rng:NextInteger(65, 100)
			mk(
				m,
				"Rock",
				sz,
				CFrame.new(C + Vector3.new(x, sz.Y * 0.35, z)) * CFrame.Angles(rng:NextNumber(0, 6), rng:NextNumber(0, 6), rng:NextNumber(0, 6)),
				Color3.fromRGB(g, g - 4, g - 8),
				Enum.Material.Slate
			)
		end
	end
	local c = corners[4]
	mk(m, "FallenPillar", Vector3.new(3, 18, 3), CFrame.new(C + Vector3.new(c.X * A, 1.5, c.Z * A)) * CFrame.Angles(0, 0, math.rad(90)) * CFrame.Angles(0, rng:NextNumber(-0.3, 0.3), 0), STONE, Enum.Material.Slate)
end

-- 9. Well Room
local function wellRoom(m, C)
	local n, R = 14, 6
	for i = 0, n - 1 do
		local a = i * (math.pi * 2 / n)
		local pos = C + Vector3.new(math.cos(a) * R, 1.75, math.sin(a) * R)
		mk(m, "WellStone", Vector3.new(3.2, 3.5, 1.8), CFrame.lookAt(pos, Vector3.new(C.X, pos.Y, C.Z)), STONE, Enum.Material.Slate)
	end
	mk(m, "WellWater", Vector3.new(0.3, 9, 9), CFrame.new(C + up(2.4)) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(6, 18, 28), Enum.Material.Glass, {
		Shape = Enum.PartType.Cylinder,
		Transparency = 0.3,
		CanCollide = false,
	})
	local glow = mk(m, "WellGlow", Vector3.new(0.5, 0.5, 0.5), CFrame.new(C + up(2)), Color3.new(1, 1, 1), Enum.Material.Neon, {
		Transparency = 1,
		CanCollide = false,
	})
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(80, 160, 200)
	light.Range = 18
	light.Brightness = 0.4
	light.Shadows = false
	light.Parent = glow

	for _, sx in ipairs({ -8.2, 8.2 }) do
		mk(m, "WellPost", Vector3.new(0.8, 10, 0.8), CFrame.new(C + Vector3.new(sx, 5, 0)), WOOD, Enum.Material.Wood)
	end
	mk(m, "WellBeam", Vector3.new(17.2, 0.8, 0.8), CFrame.new(C + up(10)), WOOD, Enum.Material.Wood)
	mk(m, "WellRope", Vector3.new(0.2, 5, 0.2), CFrame.new(C + up(7.4)), Color3.fromRGB(120, 100, 70), Enum.Material.Fabric, {
		CanCollide = false,
	})
	mk(m, "WellBucket", Vector3.new(1.4, 1.2, 1.4), CFrame.new(C + up(4.3)), WOOD, Enum.Material.Wood, {
		CanCollide = false,
	})
end

-- 10. Hanging Cages
local function cages(m, C)
	for _, p in ipairs(RING) do
		if rng:NextNumber() < 0.75 then
			local pos = C + p
			mk(m, "CageChain", Vector3.new(0.3, H - 9, 0.3), CFrame.new(pos + up(9 + (H - 9) / 2)), IRON, Enum.Material.Metal, {
				CanCollide = false,
			})
			mk(m, "CageTop", Vector3.new(3.2, 0.3, 3.2), CFrame.new(pos + up(9)), IRON, Enum.Material.Metal)
			mk(m, "CageBottom", Vector3.new(3.2, 0.3, 3.2), CFrame.new(pos + up(5.2)), IRON, Enum.Material.Metal)
			for ix = -1, 1 do
				for iz = -1, 1 do
					if not (ix == 0 and iz == 0) then
						mk(m, "CageBar", Vector3.new(0.2, 3.7, 0.2), CFrame.new(pos + Vector3.new(ix * 1.45, 7.1, iz * 1.45)), IRON, Enum.Material.Metal)
					end
				end
			end
			mk(m, "CageRibs", Vector3.new(1.4, 1.3, 0.8), CFrame.new(pos + up(6.1)), BONE, Enum.Material.Slate, { CanCollide = false })
			mk(m, "CageSkull", Vector3.new(1, 1, 1), CFrame.new(pos + up(7.1)), BONE, Enum.Material.Slate, {
				Shape = Enum.PartType.Ball,
				CanCollide = false,
			})
		end
	end
end

local ROOM_TYPES = {
	{ name = "Pillar Hall", build = pillarHall },
	{ name = "Sarcophagus Chamber", build = sarcophagusChamber },
	{ name = "Catacomb Niches", build = catacomb },
	{ name = "Blood Pool", build = bloodPool },
	{ name = "Statue Hall", build = statueHall },
	{ name = "Treasure Vault", build = treasureVault },
	{ name = "Altar Room", build = altar },
	{ name = "Collapsed Rubble", build = rubble },
	{ name = "Well Room", build = wellRoom },
	{ name = "Hanging Cages", build = cages },
}

--// CATACOMB DETAILING ------------------------------------------
-- Paris-catacomb dressing added to every room: walls of stacked femurs and skulls,
-- skull friezes and crosses, bone-wrapped corner columns, carved inscriptions,
-- ceiling ribs, chains, cobwebs, dripping water, floor bones, ossuary barrels...
-- Everything here is non-solid and invisible to raycasts (except the stone pilasters
-- and barrels), so it never changes how the monster or the players move.
local INSCRIPTIONS = {
	"ARRETE! C'EST ICI L'EMPIRE DE LA MORT",
	"MEMENTO MORI",
	"HODIE MIHI, CRAS TIBI",
	"OSSEMENTS DE L'ANCIEN CIMETIERE DES INNOCENTS - 1787",
	"REQUIESCAT IN PACE",
	"CIMETIERE SAINT-EUSTACHE - 1788",
	"LES MORTS SONT TOUJOURS PARMI NOUS",
	"POUSSIERE TU ES, POUSSIERE TU RETOURNERAS",
	"ICI REPOSENT SIX MILLIONS D'AMES",
	"NE LES REVEILLE PAS",
}

local PANEL_SPAN = 27.4 -- length of each bone panel along a wall
local PANEL_CENTER = 23.5 -- distance from the wall's middle to the centre of each panel

local function deco(parent, name, size, cf, color, material, extra)
	local e = { CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false }
	if extra then
		for k, v in pairs(extra) do
			e[k] = v
		end
	end
	return mk(parent, name, size, cf, color, material, e)
end

local function R(a, b)
	return rng:NextNumber(a, b)
end

local function boneColor()
	local s = rng:NextInteger(-26, 12)
	return Color3.fromRGB(205 + s, 196 + s, 168 + s)
end

local EYE_DARK = Color3.fromRGB(10, 8, 6)

-- A skull whose face points along `face`
local function skull(parent, pos, face, scale, eyes, jaw)
	scale = scale or 1
	local cf = CFrame.lookAt(pos, pos + face)
	local s = 1.1 * scale
	deco(parent, "Skull", Vector3.new(s, s, s), cf, boneColor(), Enum.Material.Slate, { Shape = Enum.PartType.Ball })
	if eyes ~= false then
		deco(parent, "SkullEyes", Vector3.new(0.8, 0.26, 0.22) * scale, cf * CFrame.new(0, 0.1 * scale, -0.48 * scale), EYE_DARK, Enum.Material.SmoothPlastic)
	end
	if jaw then
		deco(parent, "SkullJaw", Vector3.new(0.6, 0.28, 0.5) * scale, cf * CFrame.new(0, -0.5 * scale, -0.18 * scale), boneColor(), Enum.Material.Slate)
	end
end

-- A femur: shaft along the CFrame's X axis with a knob at each end
local function femur(parent, cf, len, thick)
	thick = thick or 0.38
	deco(parent, "Femur", Vector3.new(len, thick, thick), cf, boneColor(), Enum.Material.Slate, { Shape = Enum.PartType.Cylinder })
	local k = thick * 1.45
	for _, e in ipairs({ -1, 1 }) do
		deco(parent, "FemurEnd", Vector3.new(k, k, k), cf * CFrame.new(e * len / 2, 0, e * thick * 0.18), boneColor(), Enum.Material.Slate, { Shape = Enum.PartType.Ball })
	end
end

local function alongRot(s)
	return (s % 2 == 0) and CFrame.new() or CFrame.Angles(0, math.rad(90), 0)
end

-- ---------------------------------------------------------------- bone wall panels
-- Rows of stacked femurs topped by a band of skulls on a stone shelf
local function panelStack(m, C, s, tCenter)
	local d, t = DIRS[s], tangentOf(s)
	local rot = alongRot(s)
	for r = 0, 4 do
		local y = 0.7 + r * 0.9
		local x = -PANEL_SPAN / 2 + ((r % 2 == 0) and 0 or -R(2, 4))
		while x < PANEL_SPAN / 2 do
			local len = R(4.5, 7)
			local a, b = math.max(x, -PANEL_SPAN / 2), math.min(x + len, PANEL_SPAN / 2)
			if b - a > 1.5 then
				local pos = C + d * (HALF - 0.8 - R(0, 0.5)) + t * (tCenter + (a + b) / 2) + up(y + R(-0.05, 0.05))
				femur(m, CFrame.new(pos) * rot, b - a, 0.85)
			end
			x += len
		end
	end
	-- shelf + skull band
	mk(m, "BoneShelf", orient(s, PANEL_SPAN + 0.4, 0.5, 2), CFrame.new(C + d * (HALF - 1) + t * tCenter + up(5.35)), DARK_STONE, Enum.Material.Slate, { CanCollide = false, CanQuery = false })
	for i = 0, 17 do
		local x = -PANEL_SPAN / 2 + 0.9 + i * 1.52
		skull(m, C + d * (HALF - 1.1) + t * (tCenter + x) + up(6.1), -d, 1.05, true)
	end
	if rng:NextNumber() < 0.5 then
		for i = 0, 16 do
			local x = -PANEL_SPAN / 2 + 1.6 + i * 1.52
			skull(m, C + d * (HALF - 0.9) + t * (tCenter + x) + up(7.15), -d, 0.95, false)
		end
	end
end

-- A solid wall of skulls
local function panelSkulls(m, C, s, tCenter)
	local d, t = DIRS[s], tangentOf(s)
	deco(m, "BoneBacking", orient(s, PANEL_SPAN, 9.5, 1.2), CFrame.new(C + d * (HALF - 0.6) + t * tCenter + up(4.75)), Color3.fromRGB(22, 18, 14), Enum.Material.Slate)
	for r = 0, 5 do
		local y = 0.9 + r * 1.5
		for i = 0, 16 do
			local x = -PANEL_SPAN / 2 + 0.8 + i * 1.62 + (r % 2) * 0.8
			if x < PANEL_SPAN / 2 - 0.4 then
				skull(m, C + d * (HALF - 1 - R(0, 0.3)) + t * (tCenter + x) + up(y), -d + t * R(-0.25, 0.25), 1.0, rng:NextNumber() < 0.4)
			end
		end
	end
end

-- Crosses and rows of bone pressed into a dark wall
local function panelCross(m, C, s, tCenter)
	local d, t = DIRS[s], tangentOf(s)
	local rot = alongRot(s)
	deco(m, "BoneBacking", orient(s, PANEL_SPAN, 9.5, 1.2), CFrame.new(C + d * (HALF - 0.6) + t * tCenter + up(4.75)), Color3.fromRGB(18, 14, 11), Enum.Material.Slate)
	for _, y in ipairs({ 0.7, 1.6, 8.0, 8.9 }) do
		local x = -PANEL_SPAN / 2
		while x < PANEL_SPAN / 2 - 1 do
			local len = math.min(R(5, 7), PANEL_SPAN / 2 - x)
			femur(m, CFrame.new(C + d * (HALF - 1.1) + t * (tCenter + x + len / 2) + up(y)) * rot, len, 0.7)
			x += len
		end
	end
	for _, cx in ipairs({ -9, 0, 9 }) do
		for k = 0, 4 do
			skull(m, C + d * (HALF - 1.2) + t * (tCenter + cx) + up(2.6 + k * 1.25), -d, 1.0, true)
		end
		for _, off in ipairs({ -1.3, 1.3 }) do
			skull(m, C + d * (HALF - 1.2) + t * (tCenter + cx + off) + up(6.0), -d, 1.0, true)
		end
	end
end

local PANEL_BUILDERS = { panelStack, panelStack, panelSkulls, panelCross }

-- ---------------------------------------------------------------- structure
local function wallStructure(m, C, entrance, exit, noPanels, open)
	for s = 0, 3 do
		if open and open[s] then
			continue
		end
		local d, t = DIRS[s], tangentOf(s)
		local isDoor = (s == entrance or s == exit)

		-- skirting and cornice
		local function strip(y, h, depth, off, len, color)
			deco(m, "Trim", orient(s, len, h, depth), CFrame.new(C + d * (HALF - depth / 2) + t * off + up(y)), color, Enum.Material.Slate)
		end
		if isDoor then
			local len = HALF - DW / 2
			for _, sg in ipairs({ -1, 1 }) do
				strip(0.6, 1.2, 0.9, sg * (DW / 2 + len / 2), len, DARK_STONE)
			end
		else
			strip(0.6, 1.2, 0.9, 0, HALF * 2, DARK_STONE)
		end
		strip(H - 2.2, 1.2, 1.4, 0, HALF * 2, DARK_STONE)
		strip(H - 3.2, 0.5, 0.9, 0, HALF * 2, STONE)

		-- pilasters framing every doorway-width gap (and a couple more along the wall)
		for _, sg in ipairs({ -1, 1 }) do
			local pos = C + d * (HALF - 1.2) + t * (sg * 7.8)
			mk(m, "Pilaster", orient(s, 2.2, H - 3.2, 2.4), CFrame.new(pos + up((H - 3.2) / 2)), STONE, WALL_MATERIAL, { CanCollide = false, CanQuery = false })
			mk(m, "PilasterBase", orient(s, 3, 1.4, 3), CFrame.new(pos - d * 0.1 + up(0.7)), DARK_STONE, Enum.Material.Slate, { CanCollide = false, CanQuery = false })
			mk(m, "PilasterCap", orient(s, 3, 1.2, 3), CFrame.new(pos - d * 0.1 + up(H - 3.8)), DARK_STONE, Enum.Material.Slate, { CanCollide = false, CanQuery = false })
		end

		-- bone panels, either side of the middle
		for _, sg in ipairs({ -1, 1 }) do
			if not noPanels and rng:NextNumber() > 0.35 then
				PANEL_BUILDERS[rng:NextInteger(1, #PANEL_BUILDERS)](m, C, s, sg * PANEL_CENTER)
			end
		end

		-- doorway: a frieze of skulls over the arch
		if isDoor then
			for i = 0, 8 do
				skull(m, C + d * (HALF - 0.6) + t * (-5.4 + i * 1.35) + up(DH + 1.0), -d, 0.95, true)
			end
			for i = 0, 7 do
				skull(m, C + d * (HALF - 0.5) + t * (-4.7 + i * 1.35) + up(DH + 2.3), -d, 0.85, false)
			end
			skull(m, C + d * (HALF - 0.8) + t * 0 + up(DH + 4.1), -d, 2.3, true, true)
		end

		-- carved inscription: over every exit, and sometimes in the middle of a plain wall
		local text
		local at
		if s == exit then
			text = INSCRIPTIONS[rng:NextInteger(1, #INSCRIPTIONS)]
			at = C + d * (HALF - 0.3) + up(DH + 7.8)
		elseif not isDoor and rng:NextNumber() < 0.5 then
			text = INSCRIPTIONS[rng:NextInteger(1, #INSCRIPTIONS)]
			at = C + d * (HALF - 0.3) + up(10)
		end
		if text then
			local plaque = deco(m, "Plaque", Vector3.new(11, 3.4, 0.5), CFrame.lookAt(at, at - d), Color3.fromRGB(34, 31, 27), Enum.Material.Slate)
			local gui = Instance.new("SurfaceGui")
			gui.Face = Enum.NormalId.Front
			gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
			gui.PixelsPerStud = 40
			gui.LightInfluence = 1
			gui.Parent = plaque
			local label = Instance.new("TextLabel")
			label.Size = UDim2.fromScale(1, 1)
			label.BackgroundTransparency = 1
			label.Text = text
			label.TextColor3 = Color3.fromRGB(205, 195, 170)
			label.Font = Enum.Font.Antique
			label.TextScaled = true
			label.Parent = gui
			local pad = Instance.new("UIPadding")
			pad.PaddingLeft = UDim.new(0.04, 0)
			pad.PaddingRight = UDim.new(0.04, 0)
			pad.PaddingTop = UDim.new(0.12, 0)
			pad.PaddingBottom = UDim.new(0.12, 0)
			pad.Parent = label
		end
	end

	-- corner columns wrapped in skull rings
	for _, c in ipairs(CORNERS) do
		if open and (open[c.X > 0 and 1 or 3] or open[c.Z > 0 and 2 or 0]) then
			continue
		end
		local pos = C + Vector3.new(c.X * (HALF - 1.5), 0, c.Z * (HALF - 1.5))
		mk(m, "CornerColumn", Vector3.new(3, H - 3, 3), CFrame.new(pos + up((H - 3) / 2)), STONE, WALL_MATERIAL, { CanCollide = false, CanQuery = false })
		mk(m, "CornerBase", Vector3.new(3.8, 1.2, 3.8), CFrame.new(pos + up(0.6)), DARK_STONE, Enum.Material.Slate, { CanCollide = false, CanQuery = false })
		mk(m, "CornerCap", Vector3.new(3.8, 1.2, 3.8), CFrame.new(pos + up(H - 3.6)), DARK_STONE, Enum.Material.Slate, { CanCollide = false, CanQuery = false })
		for _, y in ipairs({ 5, 11, 17 }) do
			for _, off in ipairs({ -0.75, 0.75 }) do
				skull(m, pos + Vector3.new(-c.X * 1.6, 0, off) + up(y), Vector3.new(-c.X, 0, 0), 1.0, true)
				skull(m, pos + Vector3.new(off, 0, -c.Z * 1.6) + up(y), Vector3.new(0, 0, -c.Z), 1.0, true)
			end
		end
	end
end

-- ---------------------------------------------------------------- ceiling and air
local function ceilingAndAir(m, C)
	local span = CELL - 2 * WALL_T
	for _, off in ipairs({ -27, -9, 9, 27 }) do
		deco(m, "CeilingRib", Vector3.new(span, 2.2, 2.6), CFrame.new(C + Vector3.new(0, H - 1.1, off)), DARK_STONE, Enum.Material.Slate)
		deco(m, "CeilingRib", Vector3.new(2.6, 2.2, span), CFrame.new(C + Vector3.new(off, H - 1.1, 0)), DARK_STONE, Enum.Material.Slate)
	end

	-- hanging chains, some with a skull or a hook
	for _ = 1, 7 do
		local pos = C + Vector3.new(R(-33, 33), 0, R(-33, 33))
		local len = R(5, 13)
		local top = H - 2.2
		deco(m, "Chain", Vector3.new(len, 0.22, 0.22), CFrame.new(pos + up(top - len / 2)) * CFrame.Angles(0, 0, math.rad(90)), IRON, Enum.Material.Metal, { Shape = Enum.PartType.Cylinder })
		local kind = rng:NextNumber()
		if kind < 0.35 then
			skull(m, pos + up(top - len - 0.5), Vector3.new(R(-1, 1), 0, R(-1, 1)).Unit, 1.0, true, true)
		elseif kind < 0.7 then
			deco(m, "Hook", Vector3.new(0.18, 0.9, 0.18), CFrame.new(pos + up(top - len - 0.4)), IRON, Enum.Material.Metal)
		end
	end

	-- cobwebs across the top corners
	for _, c in ipairs(CORNERS) do
		local pos = C + Vector3.new(c.X * (HALF - 2), H - 3.5, c.Z * (HALF - 2))
		local cf = CFrame.lookAt(pos, C + up(H - 3.5)) * CFrame.Angles(0, 0, math.rad(45))
		deco(m, "Cobweb", Vector3.new(4.4, 4.4, 0.04), cf, Color3.fromRGB(220, 220, 215), Enum.Material.SmoothPlastic, { Transparency = 0.72 })
	end

	-- dripping water
	for _ = 1, 2 do
		local p = deco(m, "Drip", Vector3.new(0.3, 0.3, 0.3), CFrame.new(C + Vector3.new(R(-30, 30), H - 2.5, R(-30, 30))), Color3.new(1, 1, 1), Enum.Material.SmoothPlastic, { Transparency = 1 })
		local e = Instance.new("ParticleEmitter")
		e.Rate = 1.2
		e.Lifetime = NumberRange.new(1.3, 1.6)
		e.Speed = NumberRange.new(0, 0)
		e.Acceleration = Vector3.new(0, -34, 0)
		e.Size = NumberSequence.new(0.18)
		e.Transparency = NumberSequence.new(0.35)
		e.Color = ColorSequence.new(Color3.fromRGB(150, 175, 185))
		e.LightEmission = 0.2
		e.Parent = p
	end

	-- dust hanging in the air
	local dust = deco(m, "Dust", Vector3.new(60, 14, 60), CFrame.new(C + up(8)), Color3.new(1, 1, 1), Enum.Material.SmoothPlastic, { Transparency = 1 })
	local e = Instance.new("ParticleEmitter")
	e.Rate = 5
	e.Lifetime = NumberRange.new(8, 12)
	e.Speed = NumberRange.new(0.1, 0.4)
	e.Size = NumberSequence.new(0.12)
	e.Transparency = NumberSequence.new(0.85)
	e.Color = ColorSequence.new(Color3.fromRGB(190, 180, 160))
	e.Shape = Enum.ParticleEmitterShape.Box
	e.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
	e.Parent = dust
end

-- ---------------------------------------------------------------- floor and walls
local function randSpot(C)
	local x, z
	repeat
		x = R(-33, 33)
	until math.abs(x) >= 10
	repeat
		z = R(-33, 33)
	until math.abs(z) >= 10
	return C + Vector3.new(x, 0, z)
end

local function floorDressing(m, C)
	-- scattered femurs, ribs and skulls
	for _ = 1, 10 do
		femur(m, CFrame.new(randSpot(C) + up(0.2)) * CFrame.Angles(0, R(0, 6.28), 0), R(1.6, 2.7), 0.34)
	end
	for _ = 1, 10 do
		deco(m, "Rib", Vector3.new(0.12, 0.12, R(1, 1.7)), CFrame.new(randSpot(C) + up(0.15)) * CFrame.Angles(R(-0.3, 0.3), R(0, 6.28), 0), boneColor(), Enum.Material.Slate)
	end
	for _ = 1, 8 do
		local dir = Vector3.new(R(-1, 1), R(-0.3, 0.3), R(-1, 1)).Unit
		skull(m, randSpot(C) + up(0.55), dir, 1.0, true, true)
	end

	-- bone piles with skulls on top
	local candled = false
	for _ = 1, 4 do
		local p = randSpot(C)
		for j = 1, 5 do
			femur(m, CFrame.new(p + Vector3.new(R(-1.4, 1.4), 0.25 + j * 0.11, R(-1.4, 1.4))) * CFrame.Angles(R(-0.25, 0.25), R(0, 6.28), R(-0.25, 0.25)), R(1.8, 2.8), 0.38)
		end
		local topY = 1.5
		for _ = 1, 3 do
			skull(m, p + Vector3.new(R(-0.9, 0.9), topY + R(0, 0.3), R(-0.9, 0.9)), Vector3.new(R(-1, 1), R(-0.2, 0.4), R(-1, 1)).Unit, 1.05, true, true)
		end
		if not candled and rng:NextNumber() < 0.35 then
			candled = true
			candle(m, p + up(topY + 0.5), 0.9, 0.4)
		end
	end

	-- ossuary barrels, brimming with skulls
	for _ = 1, 3 do
		local p = randSpot(C)
		mk(m, "BoneBarrel", Vector3.new(3, 2.8, 2.8), CFrame.new(p + up(1.5)) * CFrame.Angles(0, 0, math.rad(90)), WOOD, Enum.Material.Wood, { Shape = Enum.PartType.Cylinder })
		for _, y in ipairs({ 0.55, 2.45 }) do
			deco(m, "BarrelBand", Vector3.new(0.25, 2.95, 2.95), CFrame.new(p + up(y)) * CFrame.Angles(0, 0, math.rad(90)), IRON, Enum.Material.Metal, { Shape = Enum.PartType.Cylinder })
		end
		for _ = 1, 5 do
			skull(m, p + Vector3.new(R(-0.8, 0.8), 3.0 + R(0, 0.5), R(-0.8, 0.8)), Vector3.new(R(-1, 1), R(0.1, 0.6), R(-1, 1)).Unit, 1.0, true, true)
		end
	end

	-- puddles, moss, cracks, pebbles
	for _ = 1, 3 do
		local dia = R(3, 7)
		deco(m, "Puddle", Vector3.new(0.05, dia, dia), CFrame.new(randSpot(C) + up(0.06)) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(12, 18, 20), Enum.Material.SmoothPlastic, { Shape = Enum.PartType.Cylinder, Reflectance = 0.35 })
	end
	for _ = 1, 4 do
		local dia = R(3, 6)
		deco(m, "Moss", Vector3.new(0.04, dia, dia), CFrame.new(randSpot(C) + up(0.04)) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(26, 40, 24), Enum.Material.Grass, { Shape = Enum.PartType.Cylinder })
	end
	for _ = 1, 6 do
		deco(m, "FloorCrack", Vector3.new(R(4, 10), 0.05, R(0.12, 0.25)), CFrame.new(randSpot(C) + up(0.05)) * CFrame.Angles(0, R(0, 6.28), 0), Color3.fromRGB(10, 9, 8), Enum.Material.SmoothPlastic)
	end
	for _ = 1, 14 do
		local sz = R(0.3, 0.9)
		deco(m, "Pebble", Vector3.new(sz, sz * 0.7, sz * 1.2), CFrame.new(randSpot(C) + up(sz * 0.3)) * CFrame.Angles(R(0, 3), R(0, 6), R(0, 3)), DARK_STONE, Enum.Material.Slate)
	end
end

local function wallDressing(m, C)
	for _ = 1, 8 do
		local s = rng:NextInteger(0, 3)
		local d, t = DIRS[s], tangentOf(s)
		local off = R(10, 37) * (rng:NextNumber() < 0.5 and -1 or 1)
		deco(m, "Crack", orient(s, 0.14, R(3, 9), 0.05), CFrame.new(C + d * (HALF - 0.03) + t * off + up(R(3, 20))) * CFrame.fromAxisAngle(d, R(-0.5, 0.5)), Color3.fromRGB(8, 7, 6), Enum.Material.SmoothPlastic)
	end
	for _ = 1, 6 do
		local s = rng:NextInteger(0, 3)
		local d, t = DIRS[s], tangentOf(s)
		local off = R(10, 36) * (rng:NextNumber() < 0.5 and -1 or 1)
		local green = rng:NextNumber() < 0.5
		deco(m, "Damp", orient(s, R(3, 7), R(2, 6), 0.04), CFrame.new(C + d * (HALF - 0.04) + t * off + up(R(10, 22))), green and Color3.fromRGB(28, 40, 26) or Color3.fromRGB(22, 20, 18), Enum.Material.Slate, { Transparency = 0.3 })
	end
end

--// EXTRA DETAIL ------------------------------------------------
-- A second layer on top of the catacomb dressing: flagstone floors, masonry courses,
-- stalactites and roots, fallen rubble, loose paper, and traces of the people who
-- came down before you (tally marks, bloody handprints, warnings written in blood,
-- their skeletons). Like the rest of the detailing it is all non-solid.
local SCRAWLS = {
	"IL VOIT DANS LE NOIR", -- it sees in the dark
	"NE COURS PAS", -- don't run
	"IL ENTEND TOUT", -- it hears everything
	"PAS DE SORTIE", -- no way out
	"ON NE REMONTE JAMAIS", -- nobody ever goes back up
	"NE T'ARRETE PAS", -- don't stop
	"IL EST DERRIERE TOI", -- it is behind you
	"COMBIEN DE JOURS ?", -- how many days?
}
local MORTAR = Color3.fromRGB(60, 54, 46)
local DRIED_BLOOD = Color3.fromRGB(70, 8, 6)
local WET_BLOOD = Color3.fromRGB(110, 10, 8)

local function solidSides(open)
	local list = {}
	for s = 0, 3 do
		if not (open and open[s]) then
			table.insert(list, s)
		end
	end
	return list
end

-- A spot on a wall face, |offset| between lo and hi along it (clear of doorways,
-- pilasters and corner columns when lo >= 11 and hi <= 31)
local function wallSpot(C, s, depth, y, lo, hi)
	local o = R(lo, hi) * (rng:NextNumber() < 0.5 and -1 or 1)
	return C + DIRS[s] * (HALF - depth / 2) + tangentOf(s) * o + up(y), o
end

-- Writing on a wall (painted on an invisible part so only the letters show)
local function wallText(m, pos, s, text, w, h, color, font)
	local p = deco(m, "Writing", Vector3.new(w, h, 0.05), CFrame.lookAt(pos, pos - DIRS[s]), Color3.new(0, 0, 0), Enum.Material.SmoothPlastic, { Transparency = 1 })
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 30
	gui.LightInfluence = 1
	gui.Parent = p
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextColor3 = color
	label.Font = font
	label.TextScaled = true
	label.Rotation = R(-4, 4)
	label.Parent = gui
end

local function flagstones(m, C)
	local tile = HALF * 2 / 14
	for k = 1, 13 do
		local o = -HALF + k * tile
		deco(m, "Grout", Vector3.new(HALF * 2, 0.04, 0.16), CFrame.new(C + Vector3.new(0, 0.02, o)), MORTAR, Enum.Material.Slate)
		deco(m, "Grout", Vector3.new(0.16, 0.04, HALF * 2), CFrame.new(C + Vector3.new(o, 0.02, 0)), MORTAR, Enum.Material.Slate)
	end
	-- some slabs a shade lighter or darker than the rest
	for _ = 1, 12 do
		local g = rng:NextInteger(-16, 10)
		local x = -HALF + (rng:NextInteger(0, 13) + 0.5) * tile
		local z = -HALF + (rng:NextInteger(0, 13) + 0.5) * tile
		deco(m, "Flagstone", Vector3.new(tile - 0.2, 0.03, tile - 0.2), CFrame.new(C + Vector3.new(x, 0.015, z)), Color3.fromRGB(96 + g, 88 + g, 76 + g), Enum.Material.Slate)
	end
end

-- Mortar lines between the courses of stone, and odd blocks of a different shade
local function masonry(m, C, entrance, exit, sides)
	for _, s in ipairs(sides) do
		local d, t = DIRS[s], tangentOf(s)
		local isDoor = (s == entrance or s == exit)
		local face = C + d * (HALF - 0.03)
		for row = 1, 9 do
			local y = row * 2.4
			if isDoor and y < DH then
				local len = HALF - DW / 2
				for _, sg in ipairs({ -1, 1 }) do
					deco(m, "Mortar", orient(s, len, 0.14, 0.06), CFrame.new(face + t * (sg * (DW / 2 + len / 2)) + up(y)), MORTAR, Enum.Material.Slate)
				end
			else
				deco(m, "Mortar", orient(s, HALF * 2, 0.14, 0.06), CFrame.new(face + up(y)), MORTAR, Enum.Material.Slate)
			end
		end
	end
	for _ = 1, 16 do
		local s = sides[rng:NextInteger(1, #sides)]
		local isDoor = (s == entrance or s == exit)
		local y = rng:NextInteger(1, 8) * 2.4 + 1.2
		local o = R(-HALF + 3, HALF - 3)
		if not (isDoor and y < DH + 1 and math.abs(o) < DW / 2 + 3) then
			local g = rng:NextInteger(-22, 14)
			deco(m, "Block", orient(s, R(2.5, 5), 2.26, 0.07), CFrame.new(C + DIRS[s] * (HALF - 0.035) + tangentOf(s) * o + up(y)), Color3.fromRGB(150 + g, 138 + g, 114 + g), WALL_MATERIAL)
		end
	end
end

local function ceilingGrowth(m, C)
	for _ = 1, 8 do
		local p = C + Vector3.new(R(-HALF + 3, HALF - 3), 0, R(-HALF + 3, HALF - 3))
		local yaw = CFrame.Angles(0, R(0, 6.28), 0)
		local s = R(0.7, 1.3)
		deco(m, "Stalactite", Vector3.new(s, 1.6 * s, s), CFrame.new(p + up(H - 0.8 * s)) * yaw, STONE, WALL_MATERIAL)
		deco(m, "Stalactite", Vector3.new(0.5 * s, 1.4 * s, 0.5 * s), CFrame.new(p + up(H - 2.2 * s)) * yaw, STONE, WALL_MATERIAL)
		deco(m, "Stalactite", Vector3.new(0.22 * s, 0.9 * s, 0.22 * s), CFrame.new(p + up(H - 3.25 * s)) * yaw, STONE, WALL_MATERIAL)
	end
	-- roots that have pushed through the ceiling
	for _ = 1, 5 do
		local p = C + Vector3.new(R(-HALF + 3, HALF - 3), 0, R(-HALF + 3, HALF - 3))
		local len = R(2, 6)
		deco(m, "Root", Vector3.new(len, 0.18, 0.18), CFrame.new(p + up(H - len / 2)) * CFrame.Angles(R(-0.2, 0.2), 0, math.rad(90) + R(-0.25, 0.25)), Color3.fromRGB(58, 42, 28), Enum.Material.Wood, { Shape = Enum.PartType.Cylinder })
	end
end

local function wallRubble(m, C, sides)
	for _ = 1, 10 do
		local s = sides[rng:NextInteger(1, #sides)]
		local o = R(10, 34) * (rng:NextNumber() < 0.5 and -1 or 1)
		local sz = R(0.5, 1.6)
		local g = rng:NextInteger(65, 100)
		deco(m, "Rubble", Vector3.new(sz * R(1, 1.6), sz * 0.7, sz), CFrame.new(C + DIRS[s] * (HALF - 2.4 - R(0, 1.2)) + tangentOf(s) * o + up(sz * 0.3)) * CFrame.Angles(R(0, 3), R(0, 6), R(0, 3)), Color3.fromRGB(g, g - 4, g - 8), Enum.Material.Slate)
	end
end

local function litter(m, C)
	for _ = 1, 4 do
		local g = rng:NextInteger(-20, 10)
		deco(m, "Paper", Vector3.new(0.8, 0.02, 1.1), CFrame.new(C + Vector3.new(R(-35, 35), 0.03, R(-35, 35))) * CFrame.Angles(0, R(0, 6.28), 0), Color3.fromRGB(200 + g, 188 + g, 150 + g), Enum.Material.SmoothPlastic)
	end
end

-- Groups of five scratched into the wall: someone counting the days
local function tally(m, C, s)
	local d, t = DIRS[s], tangentOf(s)
	local base, o = wallSpot(C, s, 0.06, R(12, 17), 18, 30)
	local step = (o > 0) and -1.6 or 1.6 -- groups run towards the middle of the wall
	local scratch = Color3.fromRGB(20, 18, 16)
	for g = 0, rng:NextInteger(1, 5) - 1 do
		local start = base + t * (g * step)
		for i = 0, 3 do
			deco(m, "Tally", orient(s, 0.08, 1.1, 0.06), CFrame.new(start + t * (i * 0.28)), scratch, Enum.Material.SmoothPlastic)
		end
		deco(m, "Tally", orient(s, 0.08, 1.35, 0.06), CFrame.new(start + t * 0.42) * CFrame.fromAxisAngle(d, 1.0), scratch, Enum.Material.SmoothPlastic)
	end
end

local function handprint(m, pos, s, ang)
	local d, t = DIRS[s], tangentOf(s)
	local rot = CFrame.fromAxisAngle(d, ang)
	local function piece(along, upSize, x, y)
		deco(m, "Handprint", orient(s, along, upSize, 0.05), CFrame.new(pos + rot:VectorToWorldSpace(t * x + up(y))) * rot, DRIED_BLOOD, Enum.Material.SmoothPlastic)
	end
	piece(0.55, 0.6, 0, 0)
	for i, x in ipairs({ -0.21, -0.07, 0.07, 0.21 }) do
		piece(0.11, (i == 1 or i == 4) and 0.36 or 0.46, x, 0.5)
	end
	piece(0.12, 0.34, 0.36, 0.05)
end

-- A hand dragged down the wall, leaving prints as it slid
local function handTrail(m, C, s)
	local start = wallSpot(C, s, 0.05, R(9, 13), 13, 28)
	local dir = tangentOf(s) * (rng:NextNumber() < 0.5 and -1 or 1)
	for i = 0, rng:NextInteger(2, 4) - 1 do
		handprint(m, start + dir * (i * 0.9) - up(i * 0.8), s, R(-0.4, 0.4))
	end
end

-- The remains of someone who came down before you
local function remains(m, spot)
	local cf = CFrame.new(spot) * CFrame.Angles(0, R(0, 6.28), 0)
	local function at(x, y, z)
		return cf * CFrame.new(x, y, z)
	end
	local side = CFrame.Angles(0, math.rad(90), 0) -- turns a femur (along X) to lie along the body
	skull(m, at(R(-0.3, 0.3), 0.55, -3.4).Position, (Vector3.new(0, 1, 0) - cf.LookVector * 0.6 + cf.RightVector * R(-0.6, 0.6)).Unit, 1.0, true, rng:NextNumber() < 0.5)
	deco(m, "Spine", Vector3.new(3.2, 0.22, 0.22), at(0, 0.2, -1.2) * side, boneColor(), Enum.Material.Slate, { Shape = Enum.PartType.Cylinder })
	for i = 0, 4 do
		local w = 0.95 - i * 0.07
		for _, sg in ipairs({ -1, 1 }) do
			deco(m, "Rib", Vector3.new(w, 0.12, 0.13), at(sg * w * 0.45, 0.32, -2.5 + i * 0.38) * CFrame.Angles(0, 0, sg * 0.55), boneColor(), Enum.Material.Slate)
		end
	end
	deco(m, "Pelvis", Vector3.new(1.4, 0.35, 0.7), at(0, 0.25, 0.7), boneColor(), Enum.Material.Slate)
	for _, sg in ipairs({ -1, 1 }) do
		femur(m, at(sg * 0.45, 0.2, 1.9) * side * CFrame.Angles(0, sg * R(0, 0.2), 0), 2.2, 0.3)
		femur(m, at(sg * R(0.5, 0.9), 0.2, 4.0) * side * CFrame.Angles(0, sg * R(0, 0.25), 0), 2.0, 0.26)
		femur(m, at(sg * 1.1, 0.2, -2.0) * side * CFrame.Angles(0, sg * R(0.1, 0.5), 0), 1.5, 0.22)
		femur(m, at(sg * R(1.3, 1.9), 0.2, -0.5) * side * CFrame.Angles(0, sg * R(-0.4, 0.4), 0), 1.3, 0.2)
	end
	-- what they carried: an old oil lantern (sometimes knocked over), a helmet, a pack
	local lantern = rng:NextNumber() < 0.5 and at(2.4, 0, -0.5) or at(2.4, 0.45, -0.5) * CFrame.Angles(0, 0, math.rad(90)) * CFrame.new(0, -0.85, 0)
	deco(m, "LanternBase", Vector3.new(0.9, 0.15, 0.9), lantern * CFrame.new(0, 0.08, 0), IRON, Enum.Material.Metal)
	deco(m, "LanternGlass", Vector3.new(0.7, 0.9, 0.7), lantern * CFrame.new(0, 0.6, 0), Color3.fromRGB(120, 100, 60), Enum.Material.Glass, { Transparency = 0.4 })
	deco(m, "LanternCap", Vector3.new(0.9, 0.2, 0.9), lantern * CFrame.new(0, 1.15, 0), IRON, Enum.Material.Metal)
	deco(m, "LanternHandle", Vector3.new(0.12, 0.5, 0.12), lantern * CFrame.new(0, 1.5, 0), IRON, Enum.Material.Metal)
	if rng:NextNumber() < 0.5 then
		local hp = at(-1.9, 0.15, -3.6).Position
		deco(m, "Helmet", Vector3.new(1.3, 1.3, 1.3), CFrame.new(hp), Color3.fromRGB(70, 62, 40), Enum.Material.Metal, { Shape = Enum.PartType.Ball })
		deco(m, "HelmetBrim", Vector3.new(0.08, 1.8, 1.8), CFrame.new(hp + up(0.05)) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(60, 54, 36), Enum.Material.Metal, { Shape = Enum.PartType.Cylinder })
	end
	if rng:NextNumber() < 0.5 then
		deco(m, "Pack", Vector3.new(1.3, 0.6, 1.6), at(-2.3, 0.3, 1.2) * CFrame.Angles(0, R(-0.6, 0.6), 0), Color3.fromRGB(62, 50, 34), Enum.Material.Fabric)
		deco(m, "PackFlap", Vector3.new(1.32, 0.15, 0.7), at(-2.3, 0.62, 0.8) * CFrame.Angles(0, R(-0.6, 0.6), 0), Color3.fromRGB(52, 42, 28), Enum.Material.Fabric)
	end
end

-- An iron drain grate over a black hole in the floor
local function grate(m, p)
	deco(m, "DrainHole", Vector3.new(3.2, 0.03, 3.2), CFrame.new(p + up(0.015)), Color3.new(0, 0, 0), Enum.Material.SmoothPlastic)
	deco(m, "RustStain", Vector3.new(0.02, 5, 5), CFrame.new(p + up(0.01)) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(70, 40, 22), Enum.Material.SmoothPlastic, { Shape = Enum.PartType.Cylinder, Transparency = 0.4 })
	for _, o in ipairs({ -1.6, 1.6 }) do
		deco(m, "GrateFrame", Vector3.new(3.45, 0.12, 0.25), CFrame.new(p + Vector3.new(0, 0.06, o)), IRON, Enum.Material.Metal)
		deco(m, "GrateFrame", Vector3.new(0.25, 0.12, 3.45), CFrame.new(p + Vector3.new(o, 0.06, 0)), IRON, Enum.Material.Metal)
	end
	for i = -2, 2 do
		deco(m, "GrateBar", Vector3.new(0.15, 0.1, 3.2), CFrame.new(p + Vector3.new(i * 0.6, 0.05, 0)), IRON, Enum.Material.Metal)
	end
end

local function extraDetail(m, C, entrance, exit, open)
	local sides = solidSides(open)
	flagstones(m, C)
	ceilingGrowth(m, C)
	litter(m, C)
	if #sides > 0 then
		masonry(m, C, entrance, exit, sides)
		wallRubble(m, C, sides)
		if rng:NextNumber() < TALLY_CHANCE then
			tally(m, C, sides[rng:NextInteger(1, #sides)])
		end
		if rng:NextNumber() < HANDPRINT_CHANCE then
			handTrail(m, C, sides[rng:NextInteger(1, #sides)])
		end
		if rng:NextNumber() < SCRAWL_CHANCE then
			local s = sides[rng:NextInteger(1, #sides)]
			wallText(m, wallSpot(C, s, 0.1, R(13, 17), 15, 26), s, SCRAWLS[rng:NextInteger(1, #SCRAWLS)], 10, 2.5, WET_BLOOD, Enum.Font.Creepster)
		end
	end
	if rng:NextNumber() < REMAINS_CHANCE then
		remains(m, randSpot(C))
	end
	if rng:NextNumber() < GRATE_CHANCE then
		grate(m, randSpot(C))
	end
end

local function detailRoom(model, C, entrance, exit, typeIdx, open)
	local det = Instance.new("Model")
	det.Name = "Detail"
	wallStructure(det, C, entrance, exit, typeIdx == 3, open) -- the catacomb-niche room already has bone walls
	ceilingAndAir(det, C)
	floorDressing(det, C)
	wallDressing(det, C)
	extraDetail(det, C, entrance, exit, open)
	det.Parent = model
end

--// TIGHT PASSAGES AND BIG ROOMS --------------------------------
-- A passage room fills most of its cell with solid stone and leaves a narrow
-- winding lane from the entrance to the exit, under a low ceiling.
local function buildPassage(m, C, entrance, exit, W)
	local de, dx = DIRS[entrance], DIRS[exit]
	local te, tx = tangentOf(entrance), tangentOf(exit)
	local xs = { -HALF, -W / 2, W / 2, HALF }

	local function inLane(px, pz)
		local p = Vector3.new(px, 0, pz)
		if p:Dot(de) >= -W / 2 and math.abs(p:Dot(te)) <= W / 2 then
			return true
		end
		if p:Dot(dx) >= -W / 2 and math.abs(p:Dot(tx)) <= W / 2 then
			return true
		end
		return false
	end

	local grid = {}
	local lanes = {} -- walkable cells {cx, cz, w, l}
	for i = 1, 3 do
		grid[i] = {}
		for j = 1, 3 do
			local x0, x1, z0, z1 = xs[i], xs[i + 1], xs[j], xs[j + 1]
			local cx, cz = (x0 + x1) / 2, (z0 + z1) / 2
			local lane = inLane(cx, cz)
			grid[i][j] = lane
			if lane then
				table.insert(lanes, { cx = cx, cz = cz, w = x1 - x0, l = z1 - z0 })
				-- low ceiling
				mk(m, "LowCeiling", Vector3.new(x1 - x0, 1.2, z1 - z0), CFrame.new(C + Vector3.new(cx, PASSAGE_CEILING + 0.6, cz)), DARK_STONE, Enum.Material.Slate)
			else
				mk(m, "PassageStone", Vector3.new(x1 - x0, H, z1 - z0), CFrame.new(C + Vector3.new(cx, H / 2, cz)), STONE, WALL_MATERIAL)
			end
		end
	end

	-- bone-lined walls along the long lane faces
	local function face(i, j, d, point, tCenter, len)
		if len < 20 or rng:NextNumber() < 0.15 then
			return
		end
		local s = (d.X > 0.5 and 1) or (d.X < -0.5 and 3) or (d.Z > 0.5 and 2) or 0
		local dist = d:Dot(point)
		PANEL_BUILDERS[rng:NextInteger(1, #PANEL_BUILDERS)](m, C + d * (dist - HALF), s, tCenter)
	end
	for i = 1, 3 do
		for j = 1, 3 do
			if not grid[i][j] then
				local x0, x1, z0, z1 = xs[i], xs[i + 1], xs[j], xs[j + 1]
				if i > 1 and grid[i - 1][j] then
					face(i, j, Vector3.new(1, 0, 0), Vector3.new(x0, 0, 0), (z0 + z1) / 2, z1 - z0)
				end
				if i < 3 and grid[i + 1][j] then
					face(i, j, Vector3.new(-1, 0, 0), Vector3.new(x1, 0, 0), (z0 + z1) / 2, z1 - z0)
				end
				if j > 1 and grid[i][j - 1] then
					face(i, j, Vector3.new(0, 0, 1), Vector3.new(0, 0, z0), (x0 + x1) / 2, x1 - x0)
				end
				if j < 3 and grid[i][j + 1] then
					face(i, j, Vector3.new(0, 0, -1), Vector3.new(0, 0, z1), (x0 + x1) / 2, x1 - x0)
				end
			end
		end
	end

	-- things on the floor of the lane
	local function laneSpot()
		local cell = lanes[rng:NextInteger(1, #lanes)]
		return C + Vector3.new(
			cell.cx + R(-cell.w / 2 + 0.9, cell.w / 2 - 0.9),
			0,
			cell.cz + R(-cell.l / 2 + 0.9, cell.l / 2 - 0.9)
		)
	end
	for _ = 1, 10 do
		femur(m, CFrame.new(laneSpot() + up(0.2)) * CFrame.Angles(0, R(0, 6.28), 0), R(1.6, 2.6), 0.34)
	end
	for _ = 1, 4 do
		skull(m, laneSpot() + up(0.55), Vector3.new(R(-1, 1), R(-0.3, 0.3), R(-1, 1)).Unit, 1.0, true, true)
	end
	for _ = 1, 3 do
		local dia = R(2, 4)
		deco(m, "Puddle", Vector3.new(0.05, dia, dia), CFrame.new(laneSpot() + up(0.06)) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(12, 18, 20), Enum.Material.SmoothPlastic, { Shape = Enum.PartType.Cylinder, Reflectance = 0.35 })
	end
	for _ = 1, 5 do
		deco(m, "FloorCrack", Vector3.new(R(3, 7), 0.05, R(0.12, 0.22)), CFrame.new(laneSpot() + up(0.05)) * CFrame.Angles(0, R(0, 6.28), 0), Color3.fromRGB(10, 9, 8), Enum.Material.SmoothPlastic)
	end
	-- two skull piles, each with a candle on top, so there is some light in the dark
	for _ = 1, 2 do
		local p = laneSpot()
		for _ = 1, 3 do
			skull(m, p + Vector3.new(R(-0.7, 0.7), 0.55 + R(0, 0.3), R(-0.7, 0.7)), Vector3.new(R(-1, 1), R(-0.2, 0.4), R(-1, 1)).Unit, 1.05, true, true)
		end
		candle(m, p + up(1.5), 0.9, 0.4)
	end
	-- chains and drips from the low ceiling
	for _ = 1, 3 do
		local p = laneSpot()
		local len = R(1.5, 4)
		deco(m, "Chain", Vector3.new(len, 0.2, 0.2), CFrame.new(p + up(PASSAGE_CEILING - len / 2)) * CFrame.Angles(0, 0, math.rad(90)), IRON, Enum.Material.Metal, { Shape = Enum.PartType.Cylinder })
	end
	local dripPart = deco(m, "Drip", Vector3.new(0.3, 0.3, 0.3), CFrame.new(laneSpot() + up(PASSAGE_CEILING - 0.3)), Color3.new(1, 1, 1), Enum.Material.SmoothPlastic, { Transparency = 1 })
	local e = Instance.new("ParticleEmitter")
	e.Rate = 1.5
	e.Lifetime = NumberRange.new(0.9, 1.1)
	e.Speed = NumberRange.new(0, 0)
	e.Acceleration = Vector3.new(0, -34, 0)
	e.Size = NumberSequence.new(0.16)
	e.Transparency = NumberSequence.new(0.35)
	e.Color = ColorSequence.new(Color3.fromRGB(150, 175, 185))
	e.Parent = dripPart
end

-- The centrepiece of a 2x2 grand hall: a stepped mound of stone covered in skulls
local function ossuaryMound(m, center)
	local tiers = { { 12, 1.6 }, { 9.6, 3.2 }, { 7.2, 4.8 }, { 4.8, 6.4 }, { 2.6, 8 } }
	for i, tier in ipairs(tiers) do
		local radius, top = tier[1], tier[2]
		mk(m, "MoundTier", Vector3.new(top, radius * 2, radius * 2), CFrame.new(center + up(top / 2)) * CFrame.Angles(0, 0, math.rad(90)), i % 2 == 0 and DARK_STONE or STONE, Enum.Material.Slate, { Shape = Enum.PartType.Cylinder })
		local count = math.floor(radius * 2 * math.pi / 1.45)
		for k = 0, count - 1 do
			local a = k / count * math.pi * 2
			local out = Vector3.new(math.cos(a), 0, math.sin(a))
			skull(m, center + out * (radius + 0.2) + up(top - 0.5), out, 1.0, i <= 3, false)
			if i <= 2 and k % 3 == 0 then
				femur(m, CFrame.lookAt(center + out * (radius * 0.6) + up(top + 0.2), center + out * (radius * 0.6 + 1) + up(top + 0.2)) * CFrame.Angles(0, math.rad(90), 0), R(3, 4.5), 0.42)
			end
		end
	end
	skull(m, center + up(9.8), Vector3.new(R(-1, 1), 0, R(-1, 1)).Unit, 3.2, true, true)
	for k = 0, 3 do
		local a = k / 4 * math.pi * 2 + 0.4
		candle(m, center + Vector3.new(math.cos(a) * 13.5, 0, math.sin(a) * 13.5), 1.4, 0.7)
	end
end

--// THE CULTIST CHAMBER -----------------------------------------
-- A boarded-up ritual room behind the spawn room. The monster starts the game in the
-- middle of its summoning circle (MonsterAI reads the "MonsterStart" attribute on
-- Room_1) and has to tear through the planks to get out. It is part of Room_1, so it
-- is deleted along with it.
local CULT_RED = Color3.fromRGB(70, 6, 8)
local ROBE = Color3.fromRGB(38, 10, 12)
local SKIN = Color3.fromRGB(170, 150, 130)

-- A hooded cultist kneeling towards `faceTo`; collapsed ones lie face-down in their blood
local function cultist(m, pos, faceTo, collapsed)
	local cf = CFrame.lookAt(pos, Vector3.new(faceTo.X, pos.Y, faceTo.Z))
	if collapsed then
		deco(m, "Blood", Vector3.new(0.04, 4, 4), CFrame.new((cf * CFrame.new(0, 0.03, -3)).Position) * CFrame.Angles(0, 0, math.rad(90)), WET_BLOOD, Enum.Material.Glass, { Shape = Enum.PartType.Cylinder, Reflectance = 0.2 })
		cf = cf * CFrame.new(0, 0.9, 0) * CFrame.Angles(math.rad(-72), 0, 0)
	end
	local function part(name, size, x, y, z, color, mat, extra)
		deco(m, name, size, cf * CFrame.new(x, y, z), color, mat or Enum.Material.Fabric, extra)
	end
	part("Robe", Vector3.new(3, 1.1, 3.4), 0, 0.55, 0.3, ROBE)
	part("Robe", Vector3.new(2.3, 2.6, 1.5), 0, 2.3, 0, ROBE)
	part("Belt", Vector3.new(2.35, 0.25, 1.55), 0, 1.6, 0, Color3.fromRGB(110, 90, 55))
	part("Hood", Vector3.new(1.9, 1.9, 1.9), 0, 4.1, 0.1, ROBE, nil, { Shape = Enum.PartType.Ball })
	deco(m, "HoodPeak", Vector3.new(0.9, 0.9, 0.9), cf * CFrame.new(0, 4.75, 0.45) * CFrame.Angles(math.rad(45), 0, 0), ROBE, Enum.Material.Fabric)
	part("HoodShadow", Vector3.new(1, 1.1, 0.3), 0, 4, -0.82, Color3.new(0, 0, 0), Enum.Material.SmoothPlastic)
	part("Chin", Vector3.new(0.6, 0.3, 0.2), 0, 3.55, -0.88, SKIN, Enum.Material.SmoothPlastic)
	part("Pendant", Vector3.new(0.4, 0.4, 0.1), 0, 2.9, -0.8, GOLD, Enum.Material.Metal)
	for _, sg in ipairs({ -1, 1 }) do
		deco(m, "Sleeve", Vector3.new(0.7, 0.7, 1.8), cf * CFrame.new(sg * 0.8, 2.7, -1) * CFrame.Angles(math.rad(-20), sg * 0.2, 0), ROBE, Enum.Material.Fabric)
	end
	part("Hands", Vector3.new(0.6, 0.5, 0.5), 0, 2.5, -1.9, SKIN, Enum.Material.SmoothPlastic)
end

local function ritualCircle(m, CC, toDoor)
	local function disc(name, dia, y, color, mat)
		deco(m, name, Vector3.new(0.04, dia, dia), CFrame.new(CC + up(y)) * CFrame.Angles(0, 0, math.rad(90)), color, mat, { Shape = Enum.PartType.Cylinder })
	end
	disc("CircleOuter", 32, 0.05, CULT_RED, Enum.Material.Neon)
	disc("CircleFill", 30.8, 0.07, FLOOR, Enum.Material.Cobblestone)
	disc("CircleInner", 22, 0.09, CULT_RED, Enum.Material.Neon)
	disc("CircleFill", 20.8, 0.11, FLOOR, Enum.Material.Cobblestone)

	-- a five-pointed star inside the inner ring, one point aimed at the door
	local base = math.atan2(toDoor.Z, toDoor.X)
	local pts = {}
	for k = 0, 4 do
		local a = base + k * math.rad(72)
		pts[k] = CC + Vector3.new(math.cos(a) * 10.4, 0.13, math.sin(a) * 10.4)
	end
	for k = 0, 4 do
		local a, b = pts[k], pts[(k + 2) % 5]
		deco(m, "StarLine", Vector3.new(0.35, 0.04, (b - a).Magnitude), CFrame.lookAt((a + b) / 2, b), CULT_RED, Enum.Material.Neon)
	end

	-- runes between the two rings
	for k = 0, 15 do
		local a = k / 16 * math.pi * 2
		local p = CC + Vector3.new(math.cos(a) * 13.2, 0.13, math.sin(a) * 13.2)
		local cf = CFrame.lookAt(p, CC + up(0.13))
		deco(m, "Rune", Vector3.new(0.25, 0.04, 1.6), cf * CFrame.Angles(0, R(-0.6, 0.6), 0), CULT_RED, Enum.Material.Neon)
		deco(m, "Rune", Vector3.new(0.9, 0.04, 0.25), cf * CFrame.new(0, 0, R(-0.5, 0.5)), CULT_RED, Enum.Material.Neon)
	end

	-- a low red glow from the circle
	local glow = deco(m, "CircleGlow", Vector3.new(0.5, 0.5, 0.5), CFrame.new(CC + up(1)), CULT_RED, Enum.Material.SmoothPlastic, { Transparency = 1 })
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 30, 20)
	light.Range = 30
	light.Brightness = 0.9
	light.Shadows = false
	light:SetAttribute("Base", light.Brightness)
	light.Parent = glow
	CollectionService:AddTag(light, "TombFlicker")
end

-- The sacrificial altar against the back wall, with braziers, chains and offerings
local function cultAltar(m, CC, back)
	local d, t = DIRS[back], tangentOf(back)
	local at = CC + d * (HALF - 4)
	mk(m, "AltarBase", orient(back, 16, 3.6, 6), CFrame.new(at + up(1.8)), DARK_STONE, Enum.Material.Slate)
	mk(m, "AltarTop", orient(back, 17, 0.8, 7), CFrame.new(at + up(4)), STONE, Enum.Material.Slate)
	deco(m, "AltarCloth", orient(back, 6, 0.05, 7.2), CFrame.new(at + up(4.43)), CULT_RED, Enum.Material.Fabric)
	deco(m, "AltarCloth", orient(back, 6, 3, 0.05), CFrame.new(at - d * 3.62 + up(2.95)), CULT_RED, Enum.Material.Fabric)
	skull(m, at + up(5.6), -d, 2.0, true, true)
	-- a stone bowl of blood and a ritual dagger
	local bowl = at - t * 4.5 + up(4.4)
	deco(m, "Bowl", Vector3.new(0.7, 2.2, 2.2), CFrame.new(bowl + up(0.35)) * CFrame.Angles(0, 0, math.rad(90)), DARK_STONE, Enum.Material.Slate, { Shape = Enum.PartType.Cylinder })
	deco(m, "BowlBlood", Vector3.new(0.05, 1.8, 1.8), CFrame.new(bowl + up(0.72)) * CFrame.Angles(0, 0, math.rad(90)), WET_BLOOD, Enum.Material.Glass, { Shape = Enum.PartType.Cylinder, Reflectance = 0.2 })
	local knife = CFrame.new(at + t * 4 + up(4.45)) * CFrame.Angles(0, R(0, 6.28), 0)
	deco(m, "DaggerBlade", Vector3.new(0.3, 0.06, 1.8), knife * CFrame.new(0, 0, -0.9), Color3.fromRGB(150, 150, 160), Enum.Material.Metal, { Reflectance = 0.2 })
	deco(m, "DaggerGuard", Vector3.new(0.9, 0.15, 0.18), knife, GOLD, Enum.Material.Metal)
	deco(m, "DaggerHilt", Vector3.new(0.25, 0.22, 0.9), knife * CFrame.new(0, 0, 0.5), Color3.fromRGB(40, 20, 14), Enum.Material.Wood)
	for _, sg in ipairs({ -1, 1 }) do
		candle(m, at + t * (sg * 7) + up(4.4), 1.8, 0.5)
		-- shackles hanging on the wall behind
		local wall = CC + d * (HALF - 0.4) + t * (sg * 4.5)
		deco(m, "Chain", Vector3.new(4, 0.22, 0.22), CFrame.new(wall + up(9.5)) * CFrame.Angles(0, 0, math.rad(90)), IRON, Enum.Material.Metal, { Shape = Enum.PartType.Cylinder })
		deco(m, "Shackle", orient(back, 1, 1, 0.25), CFrame.new(wall - d * 0.2 + up(7.3)), IRON, Enum.Material.Metal)
		-- braziers
		local b = CC + d * (HALF - 10) + t * (sg * 12)
		mk(m, "BrazierStand", Vector3.new(1, 3.5, 1), CFrame.new(b + up(1.75)), IRON, Enum.Material.Metal)
		mk(m, "BrazierBowl", Vector3.new(1, 3, 3), CFrame.new(b + up(4)) * CFrame.Angles(0, 0, math.rad(90)), IRON, Enum.Material.Metal, { Shape = Enum.PartType.Cylinder })
		deco(m, "Coals", Vector3.new(0.3, 2.6, 2.6), CFrame.new(b + up(4.4)) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(120, 30, 5), Enum.Material.Neon, { Shape = Enum.PartType.Cylinder })
		flame(m, b + up(5), 1.3)
		-- skulls heaped beside the altar
		for k = 1, 7 do
			skull(m, CC + d * (HALF - 2.6) + t * (sg * (10.5 + R(-0.9, 0.9))) + up(0.55 + math.floor((k - 1) / 3) * 0.9), -d + t * R(-0.3, 0.3), 1.05, true, rng:NextNumber() < 0.5)
		end
	end
	wallText(m, CC + d * (HALF - 0.1) + up(16), back, "IL S'EVEILLE", 12, 4, WET_BLOOD, Enum.Font.Creepster) -- "he awakens"

	-- a trail of blood dragged from the circle to the altar
	for k = 0, 9 do
		local dia = R(1, 2.4)
		local p = CC + d * (17 + k * 1.6) + t * R(-1.2, 1.2)
		deco(m, "BloodTrail", Vector3.new(0.04, dia, dia), CFrame.new(p + up(0.06)) * CFrame.Angles(0, 0, math.rad(90)), DRIED_BLOOD, Enum.Material.SmoothPlastic, { Shape = Enum.PartType.Cylinder })
	end
end

-- Banners on the side walls, each painted with an open eye
local function cultBanners(m, CC, back)
	for _, s in ipairs({ (back + 1) % 4, (back + 3) % 4 }) do
		local d, t = DIRS[s], tangentOf(s)
		for _, sg in ipairs({ -1, 1 }) do
			local p = CC + d * (HALF - 1.9) + t * (sg * 15) + up(13.5)
			deco(m, "BannerRod", orient(s, 6, 0.3, 0.3), CFrame.new(p + up(5.7)), IRON, Enum.Material.Metal)
			deco(m, "Banner", orient(s, 5, 11, 0.12), CFrame.new(p), CULT_RED, Enum.Material.Fabric)
			deco(m, "BannerFringe", orient(s, 5, 0.4, 0.14), CFrame.new(p - up(5.5)), GOLD, Enum.Material.Fabric)
			deco(m, "BannerEye", orient(s, 2.8, 1.3, 0.16), CFrame.new(p + up(1)), Color3.fromRGB(160, 120, 40), Enum.Material.SmoothPlastic)
			deco(m, "BannerPupil", orient(s, 0.8, 0.8, 0.2), CFrame.new(p + up(1)), Color3.new(0, 0, 0), Enum.Material.SmoothPlastic)
		end
	end
end

-- Builds the chamber on side `s` of the spawn room (room 1, centre C1)
local function buildCultistChamber(room1, C1, s)
	local CC = C1 + DIRS[s] * CELL
	local door = (s + 2) % 4 -- the chamber's doorway faces back into room 1
	local m = Instance.new("Model")
	m.Name = "CultistChamber"

	buildShell(m, CC, nil, door)
	wallStructure(m, CC, nil, door, false, nil)
	ceilingAndAir(m, CC)
	wallDressing(m, CC)
	local sides = solidSides(nil)
	flagstones(m, CC)
	masonry(m, CC, nil, door, sides)
	ceilingGrowth(m, CC)
	wallRubble(m, CC, sides)

	ritualCircle(m, CC, DIRS[door])
	cultAltar(m, CC, s)
	cultBanners(m, CC, s)

	-- cultists kneeling around the circle (none in the way of the door)
	for k = 0, 7 do
		local a = k / 8 * math.pi * 2
		local dir = Vector3.new(math.cos(a), 0, math.sin(a))
		if dir:Dot(DIRS[door]) < 0.9 then
			cultist(m, CC + dir * 18, CC, rng:NextNumber() < 0.35)
		end
	end
	for _ = 1, 6 do
		femur(m, CFrame.new(randSpot(CC) + up(0.2)) * CFrame.Angles(0, R(0, 6.28), 0), R(1.6, 2.7), 0.34)
	end

	buildPlanks(m, CC, door)
	m.Parent = room1
	room1:SetAttribute("MonsterStart", CC)
	return CC
end

--// GENERATION --------------------------------------------------
local container = Instance.new("Folder")
container.Name = "TombRooms"
container.Parent = workspace

local rooms = {}
local firstAlive = 1
local lastIndex = 0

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

-- Heading can only be north / east / west, so the path never overlaps itself.
local function nextHeading(h)
	local r = rng:NextNumber()
	if h == 0 then
		if r < 0.5 then
			return 0
		elseif r < 0.75 then
			return 3
		end
		return 1
	elseif h == 1 then
		return r < 0.5 and 1 or 0
	end
	return r < 0.5 and 3 or 0
end

-- Queue of planned rooms for the structure being built (a passage run or a big room)
local plan = {}

local function planStructure(prev)
	local h = prev.exitSide
	local r = rng:NextNumber()
	if r < BIG_ROOM_CHANCE then
		if rng:NextNumber() < 0.5 then
			-- long hall: 2-3 cells in a row with no walls between them
			local n = rng:NextInteger(2, 3)
			for i = 1, n do
				table.insert(plan, {
					kind = "big",
					name = "Long Hall",
					exit = i < n and h or nil,
					openEntrance = i > 1,
					openExit = i < n,
				})
			end
		else
			-- grand hall: a 2x2 block of cells
			local m1 = h
			if h == 0 then
				m1 = rng:NextNumber() < 0.5 and 1 or 3
			end
			local m3 = (m1 == 1) and 3 or 1
			table.insert(plan, { kind = "big", name = "Grand Hall", exit = m1, openExit = true, extraOpen = 0 })
			table.insert(plan, { kind = "big", name = "Grand Hall", exit = 0, openEntrance = true, openExit = true })
			table.insert(plan, { kind = "big", name = "Grand Hall", exit = m3, openEntrance = true, openExit = true })
			table.insert(plan, { kind = "big", name = "Grand Hall", openEntrance = true, extraOpen = 2, moundDir = m1 })
		end
	elseif r < BIG_ROOM_CHANCE + PASSAGE_CHANCE then
		for _ = 1, rng:NextInteger(1, PASSAGE_MAX_LENGTH) do
			table.insert(plan, { kind = "passage", straight = rng:NextNumber() < 0.65 })
		end
	end
end

local function generateNext()
	local prev = rooms[lastIndex]
	if prev and #plan == 0 then
		planStructure(prev)
	end
	local spec = table.remove(plan, 1) or { kind = "normal" }

	local C, entrance, exit
	if not prev then
		C = ORIGIN
		entrance = nil
		exit = 0
	else
		C = prev.C + DIRS[prev.exitSide] * CELL
		entrance = (prev.exitSide + 2) % 4
		if spec.exit then
			exit = spec.exit
		elseif spec.straight then
			exit = prev.exitSide
		else
			exit = nextHeading(prev.exitSide)
		end
	end

	local open = {}
	if spec.openEntrance and entrance then
		open[entrance] = true
	end
	if spec.openExit then
		open[exit] = true
	end
	if spec.extraOpen then
		open[spec.extraOpen] = true
	end

	-- Room 1 also has a doorway in its back wall, into the cultist chamber
	local doorIn = entrance or (exit + 2) % 4

	lastIndex += 1
	local typeIdx = -1
	local typeName = "Narrow Passage"
	if spec.kind ~= "passage" then
		repeat
			typeIdx = rng:NextInteger(1, #ROOM_TYPES)
		until (not prev or typeIdx ~= prev.typeIdx) and not (spec.kind == "big" and (typeIdx == 3 or typeIdx == 7))
		typeName = ROOM_TYPES[typeIdx].name
		if spec.kind == "big" then
			typeName = spec.name .. " - " .. typeName
		end
	end

	local model = Instance.new("Model")
	model.Name = "Room_" .. lastIndex
	model:SetAttribute("RoomType", typeName)
	-- Used by the monster script to find a clear spot to appear in
	local safeSide = entrance or ((exit + 2) % 4)
	model:SetAttribute("Center", C)
	model:SetAttribute("SafeSpot", C + DIRS[safeSide] * (HALF * 0.5))

	buildShell(model, C, doorIn, exit, open)
	if spec.kind == "passage" then
		buildPassage(model, C, entrance, exit, R(PASSAGE_MIN_WIDTH, PASSAGE_MAX_WIDTH))
	else
		ROOM_TYPES[typeIdx].build(model, C, { entranceSide = doorIn, exitSide = exit })
		addTorches(model, C)
		addSconce(model, C, doorIn, exit, open)
		detailRoom(model, C, doorIn, exit, typeIdx, open)
		if spec.moundDir then
			-- middle of the 2x2 block (this cell is its north-west/north-east corner)
			ossuaryMound(model, C + DIRS[2] * (CELL / 2) + DIRS[spec.moundDir] * (CELL / 2))
		end
	end
	if not spec.openExit then
		buildPlanks(model, C, exit)
	end
	local annex = not prev and buildCultistChamber(model, C, doorIn) or nil
	model.Parent = container

	rooms[lastIndex] = {
		model = model,
		C = C,
		entranceSide = entrance,
		exitSide = exit,
		typeIdx = typeIdx,
		sealed = false,
		openEntrance = spec.openEntrance and true or false,
		open = open,
		passage = spec.kind == "passage",
		annex = annex, -- centre of the cultist chamber (room 1 only); players in it count as in room 1
	}

	-- Stamina syringes turn up at random (not inside the tight passages)
	if lastIndex > 1 and spec.kind ~= "passage" and rng:NextNumber() < SYRINGE_CHANCE then
		spawnSyringe(rooms[lastIndex])
	end
end

-- Blocks the doorway leading back to a room that has been deleted
local function sealEntrance(room)
	if not room or room.sealed or room.entranceSide == nil then
		return
	end
	room.sealed = true
	local s = room.entranceSide
	if room.openEntrance then
		-- the whole side is open (part of a big room), so close all of it
		local len = (s % 2 == 0) and CELL or (CELL - 2 * WALL_T)
		mk(room.model, "Seal", orient(s, len, H, WALL_T), CFrame.new(room.C + DIRS[s] * (CELL / 2 - WALL_T / 2) + up(H / 2)), STONE, WALL_MATERIAL)
		return
	end
	mk(room.model, "Seal", orient(s, DW, DH, WALL_T), CFrame.new(room.C + DIRS[s] * (CELL / 2 - WALL_T / 2) + up(DH / 2)), STONE, WALL_MATERIAL)
end

-- Closes a whole open side of a room (used when the room it joined has been deleted,
-- so nobody can walk out into the void)
local function sealSide(room, s)
	room.sealedSides = room.sealedSides or {}
	if room.sealedSides[s] then
		return
	end
	room.sealedSides[s] = true
	local len = (s % 2 == 0) and CELL or (CELL - 2 * WALL_T)
	mk(room.model, "SealWall", orient(s, len, H, WALL_T), CFrame.new(room.C + DIRS[s] * (CELL / 2 - WALL_T / 2) + up(H / 2)), STONE, WALL_MATERIAL)
end

-- Removes loose items (dropped axes etc.) lying inside a room about to be deleted
local function clearItemsIn(room)
	for _, item in ipairs(CollectionService:GetTagged(ITEM_TAG)) do
		local handle = item:FindFirstChild("Handle")
		if handle and handle:IsDescendantOf(workspace) and not isHeld(item) then
			for _, c in ipairs({ room.C, room.annex }) do
				local off = handle.Position - c
				if math.abs(off.X) <= CELL / 2 and math.abs(off.Z) <= CELL / 2 and off.Y > -20 and off.Y < H + 20 then
					item:Destroy()
					break
				end
			end
		end
	end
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

local function safeSpot(room)
	local side = room.entranceSide or ((room.exitSide + 2) % 4)
	local spot = room.C + DIRS[side] * (HALF * 0.5) + up(4)
	return CFrame.lookAt(spot, spot + DIRS[room.exitSide])
end

local function roomIndexAt(pos)
	for i = firstAlive, lastIndex do
		local r = rooms[i]
		if r then
			for _, c in ipairs({ r.C, r.annex }) do
				local off = pos - c
				if math.abs(off.X) <= CELL / 2 and math.abs(off.Z) <= CELL / 2 and off.Y > -8 and off.Y < H + 8 then
					return i
				end
			end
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
				-- any surviving room that was open onto the deleted one gets that side walled off
				for i = firstAlive, lastIndex do
					local other = rooms[i]
					if other and other.open then
						for s = 0, 3 do
							if other.open[s] and (other.C + DIRS[s] * CELL - gone.C).Magnitude < 1 then
								sealSide(other, s)
							end
						end
					end
				end
			end
			sealEntrance(rooms[firstAlive])
		end
	end
end)
