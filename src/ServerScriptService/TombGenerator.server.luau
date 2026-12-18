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
	- Locked coffins in the catacombs hold the loot (CoffinService), recovery chutes buy it
	  (ChuteService), ore grows in the caves only (OreSystem), and every major biome ends at a
	  lift (ElevatorService).
	- Stamina Syringes are scattered randomly through the tomb. Equip one and
	  click: it refills your stamina and gives a short speed boost.
	- Walk up to an item and press E to pick it up (a prompt shows its
	  name and the key). It goes into the HUD inventory.
	- Equip the axe (1-4), then click (or press E at the planks or an ore deposit) to swing it.
	  The swing itself is animated on every player's screen (SpinetinglerAxe); the server decides
	  what it hit (ReplicatedStorage.AxeConfig.findTarget) and chops the planks / mines the ore.
	- Press Backspace to drop the item you are holding.
	- Each player has a "TombRoom" attribute = current room number.
	- Rooms come in different sizes: tight winding passages under a low ceiling,
	  long halls (2-3 cells with no walls) and 2x2 grand halls with a skull mound.
	- Every room is dressed like the Paris catacombs: walls of stacked femurs and
	  skulls, skull friezes, bone-wrapped columns, inscriptions, bone piles, ossuary
	  barrels, chains, cobwebs, dripping water and dust (see CATACOMB DETAILING).
]]

local Players = game:GetService("Players")
local Lighting = game:GetService("Lighting")
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Debris = game:GetService("Debris")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local Biomes = require(ReplicatedStorage:WaitForChild("Biomes"))
local MansionBuilder = require(game:GetService("ServerScriptService"):WaitForChild("MansionBuilder"))
local AxeConfig = require(ReplicatedStorage:WaitForChild("AxeConfig"))
local ModificationConfig = require(ReplicatedStorage:WaitForChild("ModificationConfig")) -- (Improved Strike: faster swings)
local ClassService = require(game:GetService("ServerScriptService"):WaitForChild("ClassService")) -- (the Carpenter chops harder)
local Difficulty = require(ReplicatedStorage:WaitForChild("DifficultyConfig")) -- (resources: how often stamina syringes turn up)
local QuotaConfig = require(ReplicatedStorage:WaitForChild("QuotaConfig")) -- (loot, chutes, bone walls)
local LootTools = require(game:GetService("ServerScriptService"):WaitForChild("LootTools"))
local QuotaService = require(game:GetService("ServerScriptService"):WaitForChild("QuotaService"))
local InventoryService = require(game:GetService("ServerScriptService"):WaitForChild("InventoryService")) -- (the 8 slots)
local CoffinService = require(game:GetService("ServerScriptService"):WaitForChild("CoffinService"))
local ChuteService = require(game:GetService("ServerScriptService"):WaitForChild("ChuteService"))
local ElevatorService = require(game:GetService("ServerScriptService"):WaitForChild("ElevatorService"))
local CatacombKit = require(game:GetService("ServerScriptService"):WaitForChild("CatacombKit")) -- (the Blender walls, props and caves)

if not RunService:IsServer() then
	warn("[Tomb] This must be a normal Script in ServerScriptService, not a LocalScript (and not inside another script).")
	return
end

--// CONFIG ------------------------------------------------------
local ORIGIN = Vector3.new(0, -250, 0) -- where room 1 sits (below the map)
local ROOMS_AHEAD = 5
local ROOMS_BEHIND = 5

-- Darkness: the flashlight should be the player's main light source
local AMBIENT = Color3.fromRGB(56, 52, 50)
local FOG_END = 90
local TORCHES_PER_ROOM = 1
local TORCH_CHANCE = 0.5
local TORCH_BRIGHTNESS = 1.1
local TORCH_RANGE = 26
local SCONCE_CHANCE = 0.65 -- chance a room has a burning torch on one of its walls

-- Room size (studs). CELL is the footprint, H the ceiling height.
local CELL = 90
local WALL_T = 4
local H = 26
local DW = 12 -- doorway width
local DH = 14 -- doorway height

-- Planks / axe
local PLANK_HITS = 3 -- axe hits needed to clear a doorway
local AXE_TIER_POWER = 0.5 -- each axe tier bought at the street shop adds this to every blow (tier 3: two blows a doorway)
local CHOP_COOLDOWN = 0.2
local CHOP_NOISE = 45 -- studs: how far monsters hear an axe blow on a plank or ore

-- Room variety
local PASSAGE_CHANCE = 0.2 -- chance that a stretch of tight passages begins here
local PASSAGE_MAX_LENGTH = 3 -- a run of passages is 1..this many rooms long
local PASSAGE_MIN_WIDTH = 6 -- studs; the narrowest tunnels
local PASSAGE_MAX_WIDTH = 9
local PASSAGE_CEILING = 10 -- studs; low ceiling over the passages
local CAVE_CHAMBER_CHANCE = 0.8 -- chance a cave cell opens into a small chamber halfway (where Dig can come up)
local BIG_ROOM_CHANCE = 0.2 -- chance that a huge room begins here (long halls and 2x2 grand halls)
local SYRINGE_CHANCE = 0.06 -- chance each new room (after the first) has a stamina syringe: about 1 room in 16
local LOOSE_BONES = 0.4 -- how many loose bones lie around (floors, piles, tunnels, graves); 1 = the old amount

-- The Stone Maze (room 200: which room is set in ReplicatedStorage > Biomes)
local MAZE_SIZE = 2.6 -- the maze is this many normal rooms across and deep (2.6 = 234 x 234 studs)
local MAZE_CELLS = 15 -- corridors across the whole maze (15 x 15; each corridor about 13 studs wide)
local MAZE_WALL_T = 2 -- thickness of the maze walls
local MAZE_HALLS = 2 -- big 3 x 3 halls, each one different (a pillared crypt, a cave-in under a flickering bulb)
local MAZE_CHAMBERS = 2 -- small 2 x 2 chambers, each with its own landmark (a dry well, a fallen column, an urn on a plinth)
local MAZE_OPENINGS = 4 -- plain 2 x 2 open areas at crossings: room to turn and dodge (never in the damp zone)
local MAZE_SPUR_FILL = 3 -- side passages this many corridors long (or shorter) that lead nowhere get walled off...
local MAZE_SPUR_FILL_CHANCE = 0.85 -- ...this often (the rest stay as short wrong turns)
local MAZE_BRAID = 0.3 -- chance each dead end left over is broken through into the next corridor (makes a loop)
local MAZE_LOOPS = 0.03 -- share of other walls knocked out so there's more than one way round
local MAZE_PATH_MIN = 1.8 -- the shortest way through is at least this many times the corridor distance from the way in to the way out...
local MAZE_PATH_MAX = 2.7 -- ...and at most this many (lower = quicker to escape)
local MAZE_MAX_STRAIGHT = 5 -- the shortest way through never runs straight for more than this many corridors
local MAZE_EXIT_APART = 0.35 -- the way out is at least this share of the maze's width away from the way in
local MAZE_MARKS = 7 -- groups of scratched tally marks on the walls (something to recognise a corridor by)
local MAZE_CHAINS = 4 -- rusted chains hanging from the ceiling over a corridor
local MAZE_CANDLES = 2 -- at most this many candles burn per normal-room-sized patch of maze (at dead ends)
local MAZE_CANDLE_CHANCE = 0.5 -- chance each of those candles is actually there
local MAZE_DAMAGE = 2 -- stains, fallen bricks and grime per wall (on average; each zone scales it)
local MAZE_ZONES = 6 -- patches of maze that have decayed differently (intact stone, cracked, damp, bare concrete)
local MAZE_LAMPS = 6 -- bare bulbs hanging on cables (cracked and concrete zones only)
local MAZE_LAMP_FLICKER = 0.7 -- share of those bulbs that stutter on and off
local MAZE_LAMP_RANGE = 20
local MAZE_LAMP_BRIGHTNESS = 0.8
local MAZE_PIPES = 7 -- pipes running along the tops of walls (not in the intact stone)
local MAZE_CABLES = 5 -- cables slung along walls (cracked and concrete zones)
local MAZE_BEAMS = 5 -- timber / steel frames propping up straight bits of corridor
local MAZE_PUDDLES = 10 -- puddles on the floor (mostly in the damp zone)
local MAZE_FLOOR_STAINS = 14 -- dark patches soaked into the floors
local MAZE_STONE = Color3.fromRGB(92, 92, 95) -- the wall stone (dark grey)
local MAZE_STONE_DARK = Color3.fromRGB(58, 58, 62) -- the darkest blocks
local MAZE_FLOOR = Color3.fromRGB(56, 56, 58)
local MAZE_VARIANT = "MazeStoneBrick" -- MaterialService variant on Brick (lives in the place file)

local STONE = Color3.fromRGB(215, 206, 190) -- pale catacomb limestone (a tint over the TombStone texture)
local DARK_STONE = Color3.fromRGB(88, 80, 68)
local FLOOR = Color3.fromRGB(205, 197, 184) -- (a tint over the TombFlags texture)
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

-- PBR surfaces: MaterialService variants made for the place (CatacombAshlarC on Limestone for
-- the walls, CatacombFloor on Cobblestone). They live only in the place file; without them parts
-- just keep their plain material. (The wall stone's block size is its StudsPerTile, set to 12 in
-- MaterialService: bigger = bigger blocks. The old, blockier wall stone is CatacombLimestone.)
local WALL_STONE = "TombStone"
local MaterialService = game:GetService("MaterialService")
local hasVariant = {}
local function surface(p, variant)
	if hasVariant[variant] == nil then
		hasVariant[variant] = MaterialService:FindFirstChild(variant, true) ~= nil
	end
	if hasVariant[variant] then
		p.MaterialVariant = variant
	end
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
	light.Color = Color3.fromRGB(255, 178, 106)
	light.Range = TORCH_RANGE * math.max(scale, 0.55)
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
	local wallPos = C + d * (HALF - 1.35) + up(12.4) -- (on the pier in the middle of the wall)
	mk(m, "SconcePlate", orient(s, 1.2, 1.6, 0.3), CFrame.new(wallPos), IRON, Enum.Material.Metal, { CanCollide = false })
	mk(m, "SconceArm", orient(s, 0.25, 0.25, 1.6), CFrame.new(wallPos - d * 0.8), IRON, Enum.Material.Metal, { CanCollide = false })
	mk(m, "SconceCup", Vector3.new(0.9, 0.5, 0.9), CFrame.new(wallPos - d * 1.5 + up(0.1)), IRON, Enum.Material.Metal, { CanCollide = false })
	mk(m, "SconceTorch", Vector3.new(0.45, 1.6, 0.45), CFrame.new(wallPos - d * 1.5 + up(0.8)), WOOD, Enum.Material.Wood, { CanCollide = false })
	flame(m, wallPos - d * 1.5 + up(1.9), 1)
end

--// ROOM SHELL --------------------------------------------------
-- (these flat parts are what's solid, and what keeps the void out; CatacombKit.walls covers them in stonework.
-- Their names matter: the intro, the brute and the decay below look for them)
local function buildShell(model, C, entranceSide, exitSide, open, alcove)
	surface(mk(model, "Floor", Vector3.new(CELL, 2, CELL), CFrame.new(C + up(-1)), FLOOR, Enum.Material.Cobblestone), "TombFlags")
	surface(mk(model, "Ceiling", Vector3.new(CELL, 2, CELL), CFrame.new(C + up(H + 1)), DARK_STONE, WALL_MATERIAL), WALL_STONE)

	for s = 0, 3 do
		local d = DIRS[s]
		local t = tangentOf(s)
		local base = C + d * (CELL / 2 - WALL_T / 2)
		local len = (s % 2 == 0) and CELL or (CELL - 2 * WALL_T)
		local function wall(a, b, y0, y1, depth, out)
			surface(mk(model, "Wall", orient(s, b - a, y1 - y0, depth or WALL_T), CFrame.new(base + d * (out or 0) + t * ((a + b) / 2) + up((y0 + y1) / 2)), STONE, WALL_MATERIAL), WALL_STONE)
		end

		if open and open[s] then
			-- joins the next part of a big room: no wall at all
		elseif s == entranceSide or s == exitSide then
			wall(-len / 2, -DW / 2, 0, H)
			wall(DW / 2, len / 2, 0, H)
			surface(mk(model, "Lintel", orient(s, DW, H - DH - 0.1, WALL_T), CFrame.new(base + up(DH + 0.1 + (H - DH - 0.1) / 2)), STONE, WALL_MATERIAL), WALL_STONE)
		elseif alcove and alcove.side == s then
			-- the burial alcove is let into the wall: a hole for it, closed off behind
			local a, half, top, deep = alcove.at, CatacombKit.ALCOVE_HALF, CatacombKit.ALCOVE_TOP, CatacombKit.ALCOVE_DEPTH
			wall(-len / 2, a - half, 0, H)
			wall(a + half, len / 2, 0, H)
			wall(a - half, a + half, top, H)
			wall(a - half, a + half, 0, top, WALL_T - deep, deep / 2)
		else
			wall(-len / 2, len / 2, 0, H)
		end
	end

	-- A solid post in every corner. Normally the north/south walls cover the corners, but where
	-- those sides are open (long and grand halls) there would be a 4-stud gap out into the void.
	local k = CELL / 2 - WALL_T / 2
	for _, c in ipairs(CORNERS) do
		surface(mk(model, "CornerPost", Vector3.new(WALL_T, H, WALL_T), CFrame.new(C + Vector3.new(c.X * k, H / 2, c.Z * k)), STONE, WALL_MATERIAL), WALL_STONE)
	end
end

-- the foot of wall `s` of the room at C, in its middle, +Z into the room (how CatacombKit's bays stand)
local function wallBase(C, s)
	local at = C + DIRS[s] * HALF
	return CFrame.lookAt(at, at + DIRS[s])
end

--// ITEMS: AXE, PICKUPS, DROPPING -------------------------------
local function isHeld(tool)
	local p = tool.Parent
	return p ~= nil and (p:IsA("Backpack") or Players:GetPlayerFromCharacter(p) ~= nil)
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
		if isHeld(tool) or InventoryService.isFull(plr) then
			return
		end
		local reserved = tool:GetAttribute("ReservedFor") -- (out of somebody's own coffin on the street)
		if reserved and reserved ~= plr.UserId and Players:GetPlayerByUserId(reserved) then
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
		tool:SetAttribute("ReservedFor", nil)
		handle.Anchored = false -- (loot lies anchored in its coffin)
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

-- `except` (optional): a player who already heard it (their own swing plays its sounds instantly
-- on their screen, so the server only sends it to everyone else)
local function playSfx(kind, pos, delay, except)
	local function send()
		if except then
			for _, p in ipairs(Players:GetPlayers()) do
				if p ~= except then
					sfxRemote:FireClient(p, kind, pos)
				end
			end
		else
			sfxRemote:FireAllClients(kind, pos)
		end
	end
	if delay and delay > 0 then
		task.delay(delay, send)
	else
		send()
	end
end

-- a puff of splinters and dust; `toward` (optional) sprays the chips back at whoever hit it
local function splinters(pos, count, big, toward)
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Transparency = 1
	p.Size = Vector3.new(0.2, 0.2, 0.2)
	if toward and toward.Magnitude < 0.1 then
		toward = nil
	end
	p.CFrame = toward and CFrame.lookAt(pos, pos + toward) or CFrame.new(pos)
	p.Parent = workspace

	local chips = Instance.new("ParticleEmitter")
	chips.Rate = 0
	chips.Lifetime = NumberRange.new(0.6, 1.3)
	chips.Speed = NumberRange.new(10, big and 32 or 22)
	chips.EmissionDirection = Enum.NormalId.Front
	chips.SpreadAngle = toward and Vector2.new(55, 55) or Vector2.new(180, 180)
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

	-- long thin fibres torn out of the grain
	local fibres = Instance.new("ParticleEmitter")
	fibres.Rate = 0
	fibres.Lifetime = NumberRange.new(0.4, 0.9)
	fibres.Speed = NumberRange.new(14, big and 30 or 22)
	fibres.EmissionDirection = Enum.NormalId.Front
	fibres.SpreadAngle = chips.SpreadAngle
	fibres.Acceleration = Vector3.new(0, -50, 0)
	fibres.Size = NumberSequence.new(0.12)
	fibres.Squash = NumberSequence.new(-2.5) -- stretched into slivers
	fibres.Orientation = Enum.ParticleOrientation.VelocityParallel
	fibres.Color = ColorSequence.new(Color3.fromRGB(196, 160, 112))
	fibres.Parent = p

	chips:Emit(count)
	fibres:Emit(math.floor(count * 0.6))
	dust:Emit(big and 14 or 5)
	Debris:AddItem(p, 4)
end

local function rnd(a, b)
	return rng:NextNumber(a, b)
end

local function swingSound(pos, except)
	playSfx("swing", pos, nil, except)
end

local function chopSound(pos, except)
	playSfx("chop", pos, nil, except)
end

local function snapSound(pos, delay)
	playSfx("snap", pos, delay)
end

local function crashSound(pos)
	playSfx("crash", pos)
end


-- debris lies on the floor for a few seconds, then fades away
local function fadeAway(part, after)
	task.delay(after, function()
		if part.Parent then
			TweenService:Create(part, TweenInfo.new(1.2), { Transparency = 1 }):Play()
			Debris:AddItem(part, 1.3)
		end
	end)
end

-- a falling piece clacks when it first hits something
local function clatterOnLanding(piece)
	local conn
	conn = piece.Touched:Connect(function(other)
		if other.Name ~= "PlankPiece" and other.Name ~= "Shard" and not (other.Parent and other.Parent:FindFirstChildOfClass("Humanoid")) then
			conn:Disconnect()
			if piece.AssemblyLinearVelocity.Magnitude > 6 then
				playSfx("land", piece.Position)
			end
		end
	end)
	piece.Destroying:Connect(function()
		conn:Disconnect()
	end)
end

-- A board doesn't just pop off: it snaps in two at a random point, both halves are
-- thrown away from the hit with a spin, a few jagged shards fly from the break,
-- and everything lands, clatters and lies there for a moment before fading.
local function breakBoard(b, push)
	push = push or Vector3.zero
	local alongX = b.Size.X >= b.Size.Z
	local L = alongX and b.Size.X or b.Size.Z
	local axis = alongX and b.CFrame.RightVector or b.CFrame.LookVector
	local cut = L * rng:NextNumber(0.3, 0.7)
	local breakAt = b.Position + axis * (-L / 2 + cut)
	for i, len in ipairs({ cut, L - cut }) do
		local piece = Instance.new("Part")
		piece.Name = "PlankPiece"
		piece.Size = alongX and Vector3.new(len, b.Size.Y, b.Size.Z) or Vector3.new(b.Size.X, b.Size.Y, len)
		piece.CFrame = b.CFrame + axis * ((i == 1) and (-L / 2 + len / 2) or (L / 2 - len / 2))
		piece.Color = b.Color
		piece.Material = b.Material
		piece.CanQuery = false
		piece.CanTouch = true
		piece.CustomPhysicalProperties = PhysicalProperties.new(0.5, 0.6, 0.2)
		piece.Parent = workspace
		local side = (i == 1) and -1 or 1
		piece.AssemblyLinearVelocity = push * rnd(14, 26) + axis * side * rnd(3, 9) + Vector3.new(0, rnd(5, 13), 0)
		piece.AssemblyAngularVelocity = Vector3.new(rnd(-12, 12), rnd(-12, 12), rnd(-12, 12))
		clatterOnLanding(piece)
		fadeAway(piece, rnd(4, 6))
	end
	for _ = 1, rng:NextInteger(3, 5) do
		local shard = Instance.new("WedgePart")
		shard.Name = "Shard"
		shard.Size = Vector3.new(rnd(0.08, 0.2), rnd(0.3, 0.9), rnd(0.15, 0.4))
		shard.CFrame = CFrame.new(breakAt) * CFrame.Angles(rnd(0, 6), rnd(0, 6), rnd(0, 6))
		shard.Color = b.Color:Lerp(Color3.fromRGB(200, 165, 115), 0.5) -- fresh wood inside
		shard.Material = Enum.Material.Wood
		shard.CanQuery = false
		shard.CanTouch = false
		shard.Parent = workspace
		shard.AssemblyLinearVelocity = push * rnd(8, 20) + Vector3.new(rnd(-10, 10), rnd(8, 18), rnd(-10, 10))
		shard.AssemblyAngularVelocity = Vector3.new(rnd(-30, 30), rnd(-30, 30), rnd(-30, 30))
		fadeAway(shard, rnd(2.5, 4))
	end
	splinters(breakAt, 8, false, -push)
	b:Destroy()
end

-- The boards still standing jolt from the impact and shudder back into place
local function jolt(boards, push)
	for _, b in ipairs(boards) do
		if b.Parent and b.Anchored then
			local home = b:GetAttribute("Home") or b.CFrame
			b:SetAttribute("Home", home)
			b.CFrame = (home + push * rnd(0.25, 0.45)) * CFrame.Angles(rnd(-0.05, 0.05), rnd(-0.05, 0.05), rnd(-0.06, 0.06))
			TweenService:Create(b, TweenInfo.new(0.35, Enum.EasingStyle.Elastic, Enum.EasingDirection.Out), { CFrame = home }):Play()
		end
	end
end

-- Other scripts (the brute) fire this to get the same sounds when they smash a plank
local plankEvent = Instance.new("BindableEvent")
plankEvent.Name = "PlankBreakSound"
plankEvent.Parent = game:GetService("ServerStorage")
plankEvent.Event:Connect(function(pos, last, plank, fromPos)
	local push = Vector3.zero
	if fromPos then
		local d = (pos - fromPos) * Vector3.new(1, 0, 1)
		push = d.Magnitude > 0.1 and d.Unit or push
	end
	chopSound(pos)
	snapSound(pos, 0.02)
	splinters(pos, last and 40 or 16, last, -push)
	if plank and plank.Parent then
		breakBoard(plank, push)
	end
	if last then
		crashSound(pos)
	end
end)

local function chopBarrier(hitbox, fromPos, swinger)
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

	-- (a Carpenter's blow counts for more: ClassService.chopPower, ClassConfig's chopPower)
	local power = swinger and ClassService.chopPower(swinger) or 1
	-- (the street shop's axe tiers: +AXE_TIER_POWER a blow for each tier above the first)
	if swinger then
		power += AXE_TIER_POWER * math.max(0, (swinger:GetAttribute("GearAxe") or 1) - 1)
	end
	local hitsLeft = (hitbox:GetAttribute("HitsLeft") or PLANK_HITS) - power
	if hitsLeft < 0.01 then
		hitsLeft = 0
	end
	hitbox:SetAttribute("HitsLeft", hitsLeft)

	local toBreak = hitsLeft <= 0 and #boards or math.ceil(#boards / (hitsLeft + 1))
	boards = shuffled(boards)
	local pos = hitbox.Position
	-- everything is knocked away from whoever swung
	local push = Vector3.zero
	if fromPos then
		local d = (pos - fromPos) * Vector3.new(1, 0, 1)
		push = d.Magnitude > 0.1 and d.Unit or push
	end
	chopSound(pos, swinger)
	for i = 1, math.min(toBreak, #boards) do
		snapSound(boards[i].Position, (i - 1) * 0.05)
		local b = boards[i]
		task.delay((i - 1) * 0.05, function()
			if b.Parent then
				breakBoard(b, push)
			end
		end)
	end
	jolt({ table.unpack(boards, toBreak + 1) }, push)
	splinters(pos - push * 0.8, hitsLeft <= 0 and 45 or 22, hitsLeft <= 0, -push)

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

-- The old axe, built from parts (used only when the Blender model isn't in the place)
local function makeAxeFromParts(handleCF)
	local tool = Instance.new("Tool")
	tool.Name = "Axe"
	tool.ToolTip = "Axe"
	tool.CanBeDropped = false
	tool.RequiresHandle = true
	tool.GripPos = Vector3.new(0, -2.3, 0) -- held low on the long handle

	-- a fire axe: red-painted head with a honed steel edge and a pick spike, on a long ash handle
	local ASH = Color3.fromRGB(182, 138, 88)
	local ASH_DIRTY = Color3.fromRGB(118, 84, 52)
	local RED = Color3.fromRGB(158, 20, 16)
	local RED_DARK = Color3.fromRGB(112, 14, 12)
	local STEEL = Color3.fromRGB(150, 154, 162)
	local EDGE = Color3.fromRGB(214, 219, 228)
	local BARE = Color3.fromRGB(104, 100, 98) -- where the paint has chipped off
	local BLOOD = Color3.fromRGB(88, 12, 10)

	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = Vector3.new(0.3, 4.2, 0.4)
	handle.Color = ASH
	handle.Material = Enum.Material.Wood
	handle.Reflectance = 0.04 -- old varnish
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

	local WEDGE = { Shape = Enum.PartType.Wedge }
	local PAINT = { Reflectance = 0.07 }

	-- handle: long, with a swelled knob at the bottom, worn dark where hands have held it
	attach("HaftLow", Vector3.new(0.3, 1.6, 0.4), CFrame.new(0, -2.9, 0), ASH, Enum.Material.Wood, { Reflectance = 0.04 })
	attach("Knob", Vector3.new(0.38, 0.32, 0.56), CFrame.new(0, -3.75, 0.02), ASH, Enum.Material.Wood)
	attach("GripWear", Vector3.new(0.31, 1.5, 0.41), CFrame.new(0, -2.75, 0), ASH_DIRTY, Enum.Material.Wood)
	attach("HaftTop", Vector3.new(0.31, 0.12, 0.41), CFrame.new(0, 2.27, 0), ASH, Enum.Material.Wood)
	attach("SteelWedge", Vector3.new(0.06, 0.13, 0.42), CFrame.new(0, 2.27, 0), STEEL, Enum.Material.Metal)

	-- head: the eye round the handle, the flat cheek, and the flared bit
	local Y = 1.75
	attach("Eye", Vector3.new(0.5, 0.95, 0.76), CFrame.new(0, Y, 0), RED, Enum.Material.SmoothPlastic, PAINT)
	attach("Cheek", Vector3.new(0.3, 1.0, 1.4), CFrame.new(0, Y, -1.05), RED, Enum.Material.SmoothPlastic, PAINT)
	-- the bit flares up and down toward the edge (wedges, sloping out from the eye)
	attach("FlareTop", Vector3.new(0.3, 0.45, 1.0), CFrame.new(0, Y + 0.725, -1.25) * CFrame.Angles(0, math.pi, 0), RED, Enum.Material.SmoothPlastic, { Shape = Enum.PartType.Wedge, Reflectance = 0.07 })
	attach("FlareLow", Vector3.new(0.3, 0.45, 1.0), CFrame.new(0, Y - 0.725, -1.25) * CFrame.Angles(math.pi, 0, 0), RED, Enum.Material.SmoothPlastic, { Shape = Enum.PartType.Wedge, Reflectance = 0.07 })
	-- the honed edge: a band of bare steel ground back from the paint, bright at the very edge
	attach("Bevel", Vector3.new(0.2, 1.9, 0.26), CFrame.new(0, Y, -1.83), STEEL, Enum.Material.Metal, { Reflectance = 0.15 })
	attach("Edge", Vector3.new(0.07, 1.9, 0.12), CFrame.new(0, Y, -2.0), EDGE, Enum.Material.Metal, { Transparency = 0.25 })

	-- the pick spike on the back, tapering to a point and dipping slightly
	attach("SpikeBase", Vector3.new(0.4, 0.56, 0.5), CFrame.new(0, Y, 0.6), RED, Enum.Material.SmoothPlastic, PAINT)
	attach("SpikeMid", Vector3.new(0.32, 0.4, 0.48), CFrame.new(0, Y - 0.03, 1.05), RED, Enum.Material.SmoothPlastic, PAINT)
	attach("SpikeEnd", Vector3.new(0.24, 0.26, 0.42), CFrame.new(0, Y - 0.06, 1.48), RED_DARK, Enum.Material.SmoothPlastic, PAINT)
	-- the point: two wedges meeting in a sharp tip (worn back to bare steel)
	attach("SpikeTipTop", Vector3.new(0.22, 0.13, 0.4), CFrame.new(0, Y - 0.0, 1.89) * CFrame.Angles(0, math.pi, 0), STEEL, Enum.Material.Metal, WEDGE)
	attach("SpikeTipLow", Vector3.new(0.22, 0.13, 0.4), CFrame.new(0, Y - 0.13, 1.89) * CFrame.Angles(math.pi, math.pi, 0), STEEL, Enum.Material.Metal, WEDGE)

	-- wear and use: chipped paint, a nicked edge, dried blood
	for _, c in ipairs({
		{ Y + 0.32, -0.75, 0.12, 0.16 },
		{ Y - 0.3, -1.15, 0.09, 0.12 },
		{ Y + 0.1, 1.0, 0.08, 0.12 },
		}) do
		attach("Chip", Vector3.new(0.32, c[3], c[4]), CFrame.new(0, c[1], c[2]), BARE, Enum.Material.Metal)
	end
	for _, y in ipairs({ Y - 0.6, Y + 0.2, Y + 0.7 }) do
		attach("Nick", Vector3.new(0.09, 0.1, 0.1), CFrame.new(0, y, -2.04), Color3.fromRGB(40, 38, 38), Enum.Material.Metal)
	end
	attach("EdgeBlood", Vector3.new(0.22, 0.7, 0.35), CFrame.new(0, Y - 0.25, -1.86), BLOOD, Enum.Material.SmoothPlastic)
	attach("CheekBlood", Vector3.new(0.31, 0.22, 0.3), CFrame.new(0, Y - 0.3, -1.6), Color3.fromRGB(96, 12, 10), Enum.Material.SmoothPlastic)
	attach("HaftBlood", Vector3.new(0.31, 0.5, 0.41), CFrame.new(0, 1.0, 0), Color3.fromRGB(66, 18, 12), Enum.Material.Wood)

	local glow = Instance.new("PointLight")
	glow.Name = "ItemGlow"
	glow.Color = Color3.fromRGB(255, 230, 180)
	glow.Range = 9
	glow.Brightness = 0.5
	glow.Shadows = false
	glow.Parent = handle

	return tool
end

-- The Blender axe: ReplicatedStorage.ToolModels.SalvagedAxe (GripRef, AxeBody, AxeGlow; see AxeConfig).
-- The Tool's Handle is an invisible rod along the shaft (it's what collides when the axe is dropped);
-- the meshes are welded onto it so the hand closes round the grip tape.
local function axeTemplate()
	local folder = ReplicatedStorage:FindFirstChild("ToolModels")
	local m = folder and folder:FindFirstChild("SalvagedAxe")
	if m and m:FindFirstChild("GripRef") and m:FindFirstChild("AxeBody") then
		return m
	end
	return nil
end

local function makeAxeFromMesh(handleCF, template)
	local tool = Instance.new("Tool")
	tool.Name = "Axe"
	tool.ToolTip = "Salvaged Axe"
	tool.CanBeDropped = false
	tool.RequiresHandle = true

	local gripRef = template.GripRef.CFrame
	local bottom = template:GetAttribute("ShaftBottom") or -1 -- studs along the shaft from the grip
	local top = template:GetAttribute("ShaftTop") or 2.5
	local mid = (bottom + top) / 2

	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = Vector3.new(0.3, top - bottom, 0.3)
	handle.Transparency = 1
	handle.CFrame = handleCF
	handle.CustomPhysicalProperties = PhysicalProperties.new(2, 0.6, 0.1)
	handle.Parent = tool
	tool.Grip = CFrame.new(0, -mid, 0) -- the hand is on the grip tape, below the rod's middle
	local gripWorld = handleCF * CFrame.new(0, -mid, 0)

	for _, name in ipairs({ "AxeBody", "AxeGlow" }) do
		local src = template:FindFirstChild(name)
		if src and src:IsA("BasePart") then
			local p = src:Clone()
			for _, d in ipairs(p:GetChildren()) do
				if not d:IsA("SurfaceAppearance") then
					d:Destroy()
				end
			end
			p.Anchored = false
			p.CanCollide = false
			p.CanQuery = false
			p.CanTouch = false
			p.Massless = true
			p.CFrame = gripWorld * gripRef:ToObjectSpace(src.CFrame)
			if name == "AxeGlow" then
				p.Material = Enum.Material.Neon
				p.Color = AxeConfig.GLOW_COLOR
				p.Transparency = AxeConfig.GLOW_IDLE
				p.CastShadow = false
			end
			p.Parent = tool
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = handle
			weld.Part1 = p
			weld.Parent = p
		end
	end

	local glow = Instance.new("PointLight")
	glow.Name = "ItemGlow"
	glow.Color = Color3.fromRGB(255, 230, 180)
	glow.Range = 9
	glow.Brightness = 0.5
	glow.Shadows = false
	glow.Parent = handle
	return tool
end

-- Builds the axe Tool with its Handle at handleCF. Swinging is handled below (AxeSwing).
local function makeAxe(handleCF)
	local template = axeTemplate()
	local tool = template and makeAxeFromMesh(handleCF, template) or makeAxeFromParts(handleCF)
	CollectionService:AddTag(tool, ITEM_TAG)
	return tool
end

--// SWINGING THE AXE ---------------------------------------------
-- The client animates its own swing at once and tells the server (AxeSwing, with an optional hint:
-- the plank hitbox or ore deposit whose E prompt was pressed). The server checks the axe is really in
-- your hands and the swing rate, marks the swing on the Tool (SwingAt/SwingN: every other screen
-- animates it), and when the blade comes down works out for itself what was hit.
local swingRemote = Instance.new("RemoteEvent")
swingRemote.Name = "AxeSwing"
swingRemote.Parent = ReplicatedStorage

local lastSwing = {}
swingRemote.OnServerEvent:Connect(function(plr, hint)
	local char = plr.Character
	local tool = char and char:FindFirstChild("Axe")
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not (tool and tool:IsA("Tool") and hum and hrp) or hum.Health <= 0 or char:GetAttribute("Downed") then
		return
	end
	local now = os.clock()
	local rate = ModificationConfig.equippedTier(plr, "armR") >= 1 and ModificationConfig.byId.armR.tiers[1].strikeSpeed or 1
	if now - (lastSwing[plr] or -math.huge) < AxeConfig.SERVER_MIN_GAP / rate then
		return
	end
	lastSwing[plr] = now
	if typeof(hint) ~= "Instance" then
		hint = nil -- (findTarget only ever takes a hint that is a real plank hitbox or deposit in reach)
	end
	tool:SetAttribute("SwingAt", workspace:GetServerTimeNow())
	tool:SetAttribute("SwingRate", rate ~= 1 and rate or nil) -- (other screens play it at this speed)
	tool:SetAttribute("SwingN", (tool:GetAttribute("SwingN") or 0) + 1)
	task.delay(AxeConfig.WINDUP * 0.7 / rate, function()
		if tool.Parent == char then
			swingSound(hrp.Position, plr)
		end
	end)
	task.delay(AxeConfig.IMPACT_AT / rate, function()
		if tool.Parent ~= char or hum.Health <= 0 or char:GetAttribute("Downed") then
			return
		end
		local kind, target = AxeConfig.findTarget(hrp.CFrame, CollectionService:GetTagged(BARRIER_TAG), CollectionService:GetTagged("OreDeposit"), hint, CollectionService:GetTagged("Coffin"))
		if kind and not plr:GetAttribute("InStaging") then
			-- chopping and mining are loud (the Brute and Le Dormeur hear it)
			local noise = game:GetService("ServerStorage"):FindFirstChild("CreatureNoise")
			if noise then
				noise:Fire(plr, hrp.Position, CHOP_NOISE)
			end
		end
		if kind == "barrier" then
			chopBarrier(target, hrp.Position, plr)
		elseif kind == "ore" then
			local oreAxe = game:GetService("ServerStorage"):FindFirstChild("OreAxe") -- (made by OreSystem)
			if oreAxe then
				oreAxe:Invoke("hit", plr, target)
			end
		elseif kind == "coffin" then
			CoffinService.hit(plr, target)
		end
	end)
end)
Players.PlayerRemoving:Connect(function(plr)
	lastSwing[plr] = nil
end)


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

	-- E swings the axe at it (SpinetinglerAxe sends the swing through AxeSwing like a click, and
	-- shows "Chop (equip the axe)" when you aren't holding one), so the server does nothing here
	local prompt = Instance.new("ProximityPrompt")
	prompt.ObjectText = "Boarded up"
	prompt.ActionText = "Chop"
	prompt:SetAttribute("AxePrompt", "Chop")
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.Parent = hitbox

	folder.Parent = model
end

--// THE 10 ROOM TYPES -------------------------------------------
-- Props stay out of the central cross so doorways are never blocked

-- 1. Pillar Hall
-- The mesh kit's helpers, filled in further down (the room builders here are older than them):
-- prop, floorProp, skull, femur, piece (a PillarKit piece), memorial, flame
local Kit = {}

-- The Grand Ossuary: a forest of heavy stone pillars, the four around the middle packed
-- with bones under a ring of skulls, a few broken off with their capitals lying in the dust
local function pillarHall(m, C)
	local coords = { -28, -20, -12, 12, 20, 28 }
	for _, sx in ipairs(coords) do
		for _, sz in ipairs(coords) do
			local pos = C + Vector3.new(sx, 0, sz)
			local broken = rng:NextNumber() < 0.2
			local clad = math.abs(sx) == 12 and math.abs(sz) == 12
			local turn = CFrame.new(pos) * CFrame.Angles(0, rng:NextInteger(0, 3) * math.pi / 2, 0)
			CatacombKit.place(m, broken and "PillarBroken" or rng:NextNumber() < 0.45 and "PillarDry" or "PillarDressed", turn)
			local hgt = broken and 5 or H
			mk(m, broken and "BrokenPillar" or "Pillar", Vector3.new(3.4, hgt, 3.4), CFrame.new(pos + up(hgt / 2)), STONE, WALL_MATERIAL, { Transparency = 1 })
			if clad and not broken then
				for k = 0, 3 do
					local dir = CFrame.Angles(0, k * math.pi / 2, 0).LookVector
					local at = pos + dir * 2.15 + up(4.6)
					Kit.prop(m, "BoneWallEnds", CFrame.lookAt(at, at - dir), Vector3.new(3.6, 6.4, 0.9)) -- (front, +Z, faces out)
					Kit.skull(m, pos + dir * 2.25 + up(8.4), dir, 1.1, true, true)
				end
			end
		end
	end
end

-- 2. Sarcophagus Chamber
local function sarc(m, pos, quarter, scale)
	local cf = CFrame.new(pos) * CFrame.Angles(0, math.rad(quarter * 90), 0)
	-- a carved tomb chest (the TombChest mesh lies along X: turned to lie along Z like the old one),
	-- with an invisible block keeping people out of it
	if Kit.prop(m, "TombChest", cf * CFrame.new(0, 2.5 * scale, 0) * CFrame.Angles(0, math.pi / 2, 0), Vector3.new(11, 5, 5.5) * scale) then
		mk(m, "SarcophagusBase", Vector3.new(5.5, 5, 11) * scale, cf * CFrame.new(0, 2.5 * scale, 0), STONE, Enum.Material.Slate, { Transparency = 1 })
		return cf
	end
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

-- (the Tomb of Gilbert: one great tomb under a stone cross, iron candle stands at its corners)
local function sarcophagusChamber(m, C)
	local cf = sarc(m, C, rng:NextInteger(0, 1), 1.4)
	for _, off in ipairs({ Vector3.new(-8, 0, -11.5), Vector3.new(8, 0, 11.5) }) do
		local pos = (cf * CFrame.new(off)).Position
		local stand = Kit.floorProp(m, "CandleStand", pos, CFrame.Angles(0, rnd(0, 6.28), 0), 6, true)
		if stand then
			flame(m, pos + up(stand.Size.Y - 0.2), 0.45)
		else
			candle(m, pos, 1.6, 0.6)
		end
	end
	Kit.floorProp(m, "StoneCross", (cf * CFrame.new(0, 0, -11)).Position, cf.Rotation, 7, true)
	for _, c in ipairs(CORNERS) do
		sarc(m, C + Vector3.new(c.X * A, 0, c.Z * A), rng:NextInteger(0, 1), 1)
	end
end

-- 3. Catacomb Niches (coffin slots stacked along the walls)
local memorialUrns -- (below)
local function catacomb(m, C)
	memorialUrns(m, C) -- (the niches themselves are the walls: CatacombKit.walls)
end

-- (the forgotten memorial room: funerary urns stand about the floor)
memorialUrns = function(m, C)
	for _, p in ipairs(shuffled(RING)) do
		if rng:NextNumber() < 0.45 then
			Kit.floorProp(m, "StoneUrn", C + p, CFrame.Angles(0, rnd(0, 6.28), 0), rnd(4, 5), true)
		end
	end
end

-- 4. Blood Pool
local function bloodPool(m, C)
	CatacombKit.place(m, "PoolRim", CFrame.new(C))
	mk(m, "PoolRim", Vector3.new(0.6, 27, 27), CFrame.new(C + up(0.3)) * CFrame.Angles(0, 0, math.rad(90)), DARK_STONE, Enum.Material.Slate, {
		Shape = Enum.PartType.Cylinder,
	})
	mk(m, "Blood", Vector3.new(0.1, 23.4, 23.4), CFrame.new(C + up(0.66)) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(58, 4, 4), Enum.Material.SmoothPlastic, {
		Shape = Enum.PartType.Cylinder,
		CanCollide = false,
	})
	for _ = 1, 10 do
		local a, r = rng:NextNumber(0, math.pi * 2), rng:NextNumber(16, 31)
		local dia = rng:NextNumber(2, 6)
		mk(m, "Splat", Vector3.new(0.05, dia, dia), CFrame.new(C + Vector3.new(math.cos(a) * r, 0.05, math.sin(a) * r)) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(44, 4, 4), Enum.Material.SmoothPlastic, {
			Shape = Enum.PartType.Cylinder,
			CanCollide = false,
		})
	end
	for _ = 1, 8 do
		local a, r = rng:NextNumber(0, math.pi * 2), rng:NextNumber(15, 30)
		Kit.femur(m, CFrame.new(C + Vector3.new(math.cos(a) * r, 0.2, math.sin(a) * r)) * CFrame.Angles(0, rng:NextNumber(0, 6), 0), rng:NextNumber(1.6, 2.6), 0.36)
	end
end

-- 5. Statue Hall
local function statue(m, pos, C)
	CatacombKit.place(m, "Statue", CFrame.lookAt(pos, Vector3.new(C.X, pos.Y, C.Z)), rng:NextNumber(0.95, 1.1), true)
end

-- (with the Barrel of Passion in the middle: a great drum of stacked bones banded with skulls)
local function statueHall(m, C)
	for _, p in ipairs(RING) do
		statue(m, C + p, C)
	end
	Kit.floorProp(m, "BoneBarrel", C, CFrame.Angles(0, rnd(0, 6.28), 0), 9, true)
end

-- 6. Treasure Vault
local function goldPile(m, pos, radius)
	CatacombKit.place(m, "GoldHeap", CFrame.new(pos) * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0), radius / 3.9, true)
	for _ = 1, 8 do
		local a, r = rng:NextNumber(0, math.pi * 2), rng:NextNumber(radius * 1.05, radius * 1.5)
		mk(m, "Gold", Vector3.new(0.08, 0.6, 0.6), CFrame.new(pos + Vector3.new(math.cos(a) * r, 0.05, math.sin(a) * r)) * CFrame.Angles(0, 0, math.rad(90)), GOLD:Lerp(Color3.new(0, 0, 0), 0.25), Enum.Material.Metal, {
			Shape = Enum.PartType.Cylinder,
			CanCollide = false,
		})
	end
end

local function chest(m, pos)
	local cf = CFrame.new(pos) * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0)
	CatacombKit.place(m, "Chest", cf, nil, true)
	CatacombKit.place(m, "ChestBands", cf)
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

	local altarAt = C + d * (HALF - 4.8)
	CatacombKit.place(m, "Altar", CFrame.lookAt(altarAt, altarAt - d))
	mk(m, "AltarBase", orient(s, 14, 7.2, 6.4), CFrame.new(altarAt + up(3.6)), STONE, WALL_MATERIAL, { Transparency = 1 })
	for _, sign in ipairs({ -1, 1 }) do
		candle(m, C + d * (HALF - 4.8) + t * (6.5 * sign) + up(4.3), 2.2, 0.6)
	end

	-- benches facing the altar, with an aisle down the middle
	for _, dist in ipairs({ 14, 22 }) do
		for _, sign in ipairs({ -1, 1 }) do
			local at = C + d * (HALF - dist) + t * (10.5 * sign)
			CatacombKit.place(m, "Pew", CFrame.lookAt(at, at + d), 0.95, true)
		end
	end

	-- the Sepulchral Lamp: a stone monument in the middle of the crypt with a fire burning in its bowl
	local lamp = Kit.floorProp(m, "SepulchralLamp", C, CFrame.Angles(0, rnd(0, 6.28), 0), 8, true)
	if lamp then
		flame(m, C + up(lamp.Size.Y + 0.3), 1) -- (just above the rim, so the bowl doesn't shade the room)
	end

end

-- 8. Collapsed Rubble
local function rubble(m, C)
	local corners = shuffled(CORNERS)
	for i = 1, 3 do
		local c = corners[i]
		local at = C + Vector3.new(c.X * A, 0, c.Z * A)
		CatacombKit.place(m, "RubbleA", CFrame.new(at) * CFrame.Angles(0, rnd(0, 6.28), 0), Vector3.new(1.35, rnd(1.2, 1.7), 1.35), true)
		CatacombKit.place(m, "RubbleB", CFrame.new(at + Vector3.new(-c.X * rnd(5, 8), 0, rnd(-3, 3))) * CFrame.Angles(0, rnd(0, 6.28), 0), rnd(0.8, 1.1), true)
	end
	local c = corners[4]
	local fallen = CFrame.new(C + Vector3.new(c.X * A, 1.5, c.Z * A)) * CFrame.Angles(0, 0, math.rad(90)) * CFrame.Angles(0, rng:NextNumber(-0.3, 0.3), 0)
	CatacombKit.place(m, "PillarDressed", fallen * CFrame.new(0, -9, 0), Vector3.new(0.9, 0.7, 0.9))
	mk(m, "FallenPillar", Vector3.new(3, 18, 3), fallen, STONE, WALL_MATERIAL, { Transparency = 1 })

	-- someone was here before: a table of papers and a map, a lantern still guttering, crates
	local spot = C + Vector3.new(-c.X * 12, 0, c.Z * 26)
	local tbl = Kit.floorProp(m, "ExpeditionTable", spot, CFrame.lookAt(spot, C).Rotation, 5, true)
	if tbl then
		flame(m, spot + up(tbl.Size.Y + 0.4), 0.25)
	end
	for i = 1, 2 do
		Kit.floorProp(m, "Crate", spot + Vector3.new(rnd(-4, 4), 0, -c.Z * (4 + i * 3.5)), CFrame.Angles(0, rnd(0, 6.28), 0), rnd(2.6, 3.2), true)
	end
end

-- 9. Well Room (and against a free wall, an old fountain basin: the Samaritan Fountain)
local function wellRoom(m, C, info)
	local free = {}
	for s = 0, 3 do
		if s ~= info.entranceSide and s ~= info.exitSide then
			table.insert(free, s)
		end
	end
	local fs = free[rng:NextInteger(1, #free)]
	local fd = DIRS[fs]
	local fpos = C + fd * (HALF - 6.5)
	local basin = Kit.floorProp(m, "FountainBasin", fpos, CFrame.lookAt(fpos, fpos - fd).Rotation, 12, true)
	if basin then
		mk(m, "FountainWater", Vector3.new(basin.Size.X * 0.7, 0.1, basin.Size.Z * 0.6), CFrame.lookAt(fpos, fpos - fd) + up(basin.Size.Y * 0.62), Color3.fromRGB(10, 22, 30), Enum.Material.SmoothPlastic, {
			Transparency = 0.25,
			Reflectance = 0,
			CanCollide = false,
		})
		Kit.memorial(m, C, fs, 0, 11, "FONTAINE DE LA SAMARITAINE")
	end

	CatacombKit.place(m, "WellHead", CFrame.new(C), nil, true)
	mk(m, "WellWater", Vector3.new(0.3, 10.6, 10.6), CFrame.new(C + up(2.2)) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(6, 18, 28), Enum.Material.SmoothPlastic, {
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
	light.Range = 14
	light.Brightness = 0.2
	light.Shadows = false
	light.Parent = glow

	CatacombKit.place(m, "WellFrame", CFrame.new(C))
	for _, sx in ipairs({ -8.2, 8.2 }) do
		mk(m, "WellPost", Vector3.new(0.9, 10, 0.9), CFrame.new(C + Vector3.new(sx, 5, 0)), WOOD, Enum.Material.Wood, { Transparency = 1 })
	end
	mk(m, "WellRope", Vector3.new(0.2, 5, 0.2), CFrame.new(C + up(7.4)), Color3.fromRGB(120, 100, 70), Enum.Material.Fabric, {
		CanCollide = false,
	})
end

-- 10. Hanging Cages
local function cages(m, C)
	for _, p in ipairs(RING) do
		if rng:NextNumber() < 0.75 then
			local pos = C + p
			local hang = CFrame.new(pos + up(rnd(4.8, 6))) * CFrame.Angles(rnd(-0.05, 0.05), rnd(0, 6.28), rnd(-0.05, 0.05))
			CatacombKit.place(m, "Cage", hang, nil, true)
			local top = hang.Position.Y - C.Y + 4.1
			mk(m, "CageChain", Vector3.new(0.22, H - top, 0.22), CFrame.new(pos + up((H + top) / 2)), IRON, Enum.Material.CorrodedMetal, { CanCollide = false })
			-- whoever was in it
			Kit.skull(m, (hang * CFrame.new(0.3, 0.75, 0.2)).Position, Vector3.new(rnd(-1, 1), 0.1, rnd(-1, 1)).Unit, 1, true, true)
			for _ = 1, 4 do
				Kit.femur(m, hang * CFrame.new(rnd(-0.5, 0.5), rnd(0.3, 0.5), rnd(-0.5, 0.5)) * CFrame.Angles(rnd(-0.3, 0.3), rnd(0, 6.28), 0), rnd(1.4, 1.9), 0.32)
			end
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
-- and barrels), so it never changes how the brute or the players move.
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

-- how many of `n` loose bones to actually place (LOOSE_BONES scales them all)
local function bones(n)
	return math.round(n * LOOSE_BONES)
end

-- ---------------------------------------------------------------- real prop models
-- ServerStorage > PropModels holds the real models (skull, femur, crate, barrel,
-- coffin, candles, lantern, ...). Each is Model > body > one MeshPart; we clone
-- that MeshPart. If a model is missing the old block versions are used instead.
local PROP_FOLDER = game:GetService("ServerStorage"):FindFirstChild("PropModels")
local propSources = {}
local function propSource(name)
	local src = propSources[name]
	if src == nil then
		local model = PROP_FOLDER and PROP_FOLDER:FindFirstChild(name)
		src = model and model:FindFirstChildWhichIsA("MeshPart", true) or false
		propSources[name] = src
	end
	return src or nil
end

-- A copy of prop `name` at `cf`. `size` is a number (its longest side, keeping
-- its shape) or a Vector3. Solid props block players; the rest are just looks.
local function prop(parent, name, cf, size, solid)
	local src = propSource(name)
	if not src then
		return nil
	end
	local p = src:Clone()
	if typeof(size) == "Vector3" then
		p.Size = size
	else
		local s = src.Size
		p.Size = s * (size / math.max(s.X, s.Y, s.Z))
	end
	p.Name = name
	p.Anchored = true
	p.CanCollide = solid == true
	p.CanQuery = solid == true
	p.CanTouch = false
	p.CastShadow = solid == true
	p.CFrame = cf
	p.Parent = parent
	return p
end

-- A prop standing on the floor at `floorPos` (its base on the floor, turned by `rot`)
local function floorProp(parent, name, floorPos, rot, size, solid)
	local p = prop(parent, name, CFrame.new(floorPos) * rot, size, solid)
	if p then
		p.CFrame += Vector3.new(0, p.Size.Y / 2, 0)
	end
	return p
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
	if prop(parent, "Skull", cf, 1.15 * scale) then
		return -- (the real skull model faces -Z, the same way as `face`)
	end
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
	-- the real femur model lies along its Z axis: stretch it to this length and thickness
	if prop(parent, "Femur", cf * CFrame.Angles(0, math.rad(90), 0), Vector3.new(thick * 1.35, thick * 1.35, len)) then
		return
	end
	deco(parent, "Femur", Vector3.new(len, thick, thick), cf, boneColor(), Enum.Material.Slate, { Shape = Enum.PartType.Cylinder })
	local k = thick * 1.45
	for _, e in ipairs({ -1, 1 }) do
		deco(parent, "FemurEnd", Vector3.new(k, k, k), cf * CFrame.new(e * len / 2, 0, e * thick * 0.18), boneColor(), Enum.Material.Slate, { Shape = Enum.PartType.Ball })
	end
end

-- A stain on a wall: a soft-edged smudge (a decal of the soft smoke puff, stretched to `size`),
-- not a hard-edged rectangle stuck on the stone.
local function stain(parent, name, size, cf, color, transparency)
	local p = deco(parent, name, size, cf, color, Enum.Material.SmoothPlastic, { Transparency = 1 })
	for _, face in ipairs({ Enum.NormalId.Front, Enum.NormalId.Back }) do
		local d = Instance.new("Decal")
		d.Texture = "rbxasset://textures/particles/smoke_main.dds"
		d.Color3 = color
		d.Transparency = transparency
		d.Face = face
		d.Parent = p
	end
	return p
end

-- ---------------------------------------------------------------- bone wall panels
-- The bones themselves don't collide (there are hundreds), so each panel gets one
-- invisible solid slab over the depth they stick out from the wall. Players bump
-- into it; the Brute (collision group "Brute") and its pathfinding pass through.
local PhysicsService = game:GetService("PhysicsService")
if not PhysicsService:IsCollisionGroupRegistered("BoneWall") then
	PhysicsService:RegisterCollisionGroup("BoneWall")
end
local function panelCollider(m, C, s, tCenter, span, depth)
	local d, t = DIRS[s], tangentOf(s)
	local slab = mk(m, "BoneWallCollider", orient(s, span, 9.5, depth), CFrame.new(C + d * (HALF - depth / 2) + t * tCenter + up(4.75)), STONE, WALL_MATERIAL, {
		Transparency = 1,
		CanQuery = false,
		CanTouch = false,
		CastShadow = false,
	})
	slab.CollisionGroup = "BoneWall"
	local mod = Instance.new("PathfindingModifier")
	mod.PassThrough = true
	mod.Parent = slab
end

-- letters cut into the front face of `part`
local function engrave(part, text, color)
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 1
	gui.Parent = part
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextColor3 = color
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

-- a carved memorial frame on wall `s` with `text` cut into it, centred at height y
local function memorial(m, C, s, along, y, text)
	local d = DIRS[s]
	local at = C + d * (HALF - 1) + tangentOf(s) * along + up(y)
	if prop(m, "MemorialFrame", CFrame.lookAt(at, at + d), Vector3.new(7.4, 5.55, 0.8)) then
		engrave(deco(m, "Plaque", Vector3.new(5.3, 3.1, 0.05), CFrame.lookAt(at - d * 0.42, at - d), Color3.new(0, 0, 0), Enum.Material.SmoothPlastic, { Transparency = 1 }), text, Color3.fromRGB(38, 32, 26))
	end
end

Kit.prop, Kit.floorProp, Kit.skull, Kit.femur, Kit.memorial = prop, floorProp, skull, femur, memorial

-- ---------------------------------------------------------------- structure
-- `first`: the very first room, whose exit carries the catacombs' famous entrance warning
local function wallStructure(m, C, entrance, exit, niches, open, first, alcove, decay)
	CatacombKit.walls(m, function(s)
		return wallBase(C, s)
	end, entrance, exit, open, alcove, niches, decay, function(s, along, span, depth)
		-- (a bay's "along" runs to its own right; tangentOf always runs the same way)
		panelCollider(m, C, s, wallBase(C, s).RightVector:Dot(tangentOf(s)) * along, span, depth)
	end)
	for s = 0, 3 do
		if open and open[s] then
			continue
		end
		local d = DIRS[s]
		-- carved inscription: cut into the lintel over every exit, and sometimes a framed memorial high on a wall
		if s == exit then
			local text = first and "ARRÊTE ! C'EST ICI L'EMPIRE DE LA MORT" or INSCRIPTIONS[rng:NextInteger(1, #INSCRIPTIONS)]
			local at = C + d * (HALF - 1.5) + up(DH + 2.25)
			engrave(deco(m, "Plaque", Vector3.new(DW + 5, 2.9, 0.05), CFrame.lookAt(at, at - d), Color3.new(0, 0, 0), Enum.Material.SmoothPlastic, { Transparency = 1 }), text, Color3.fromRGB(30, 25, 20))
		elseif s ~= entrance and rng:NextNumber() < 0.5 then
			memorial(m, C, s, 10.25 * (rng:NextNumber() < 0.5 and -1 or 1), 17, INSCRIPTIONS[rng:NextInteger(1, #INSCRIPTIONS)])
		end
	end

	-- dry-stone quarry pillars ("piliers a bras") in the corners
	for _, c in ipairs(CORNERS) do
		if not (open and (open[c.X > 0 and 1 or 3] or open[c.Z > 0 and 2 or 0])) then
			CatacombKit.place(m, "PillarDry", CFrame.new(C + Vector3.new(c.X * (HALF - 1.5), 0, c.Z * (HALF - 1.5))) * CFrame.Angles(0, rng:NextInteger(0, 3) * math.pi / 2, 0))
		end
	end
end

-- ---------------------------------------------------------------- ceiling and air
local function ceilingAndAir(m, C, first)
	CatacombKit.ceiling(m, C, H, first)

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
	for _ = 1, bones(10) do
		femur(m, CFrame.new(randSpot(C) + up(0.2)) * CFrame.Angles(0, R(0, 6.28), 0), R(1.6, 2.7), 0.34)
	end
	for _ = 1, bones(10) do
		deco(m, "Rib", Vector3.new(0.12, 0.12, R(1, 1.7)), CFrame.new(randSpot(C) + up(0.15)) * CFrame.Angles(R(-0.3, 0.3), R(0, 6.28), 0), boneColor(), Enum.Material.Slate)
	end
	for _ = 1, bones(8) do
		local dir = Vector3.new(R(-1, 1), R(-0.3, 0.3), R(-1, 1)).Unit
		skull(m, randSpot(C) + up(0.55), dir, 1.0, true, true)
	end

	-- bone piles with skulls on top
	local candled = false
	for _ = 1, bones(4) do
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
		if not prop(m, "Barrel", CFrame.new(p + up(1.5)) * CFrame.Angles(0, R(0, 6.28), 0), 3, true) then
			mk(m, "BoneBarrel", Vector3.new(3, 2.8, 2.8), CFrame.new(p + up(1.5)) * CFrame.Angles(0, 0, math.rad(90)), WOOD, Enum.Material.Wood, { Shape = Enum.PartType.Cylinder })
			for _, y in ipairs({ 0.55, 2.45 }) do
				deco(m, "BarrelBand", Vector3.new(0.25, 2.95, 2.95), CFrame.new(p + up(y)) * CFrame.Angles(0, 0, math.rad(90)), IRON, Enum.Material.Metal, { Shape = Enum.PartType.Cylinder })
			end
		end
		for _ = 1, bones(5) do
			skull(m, p + Vector3.new(R(-0.8, 0.8), 3.0 + R(0, 0.5), R(-0.8, 0.8)), Vector3.new(R(-1, 1), R(0.1, 0.6), R(-1, 1)).Unit, 1.0, true, true)
		end
	end

	-- puddles, moss, cracks, pebbles
	for _ = 1, 3 do
		local dia = R(3, 7)
		deco(m, "Puddle", Vector3.new(0.05, dia, dia), CFrame.new(randSpot(C) + up(0.06)) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(12, 18, 20), Enum.Material.SmoothPlastic, { Shape = Enum.PartType.Cylinder, Transparency = 0.25 })
	end
	-- rubble and dust gathered along the foot of the walls
	for _ = 1, 5 do
		local s = rng:NextInteger(0, 3)
		CatacombKit.place(m, "Drift", wallBase(C, s) * CFrame.new(R(13, 33) * (rng:NextNumber() < 0.5 and -1 or 1), 0, 0.9), Vector3.new(R(0.7, 1.2), R(0.7, 1.3), 1))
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


-- Real props: crates and barrels stacked against the walls, a coffin, candle
-- clusters, hanging lanterns, rubble, a broken chair, now and then a sarcophagus.
local function propDressing(m, C, open)
	local walls = {}
	for s = 0, 3 do
		if not (open and open[s]) then
			table.insert(walls, s)
		end
	end
	if #walls == 0 then
		return
	end
	-- a spot in front of a wall, clear of the doorway in its middle and the corner columns
	local function wallSpot(inset)
		local s = walls[rng:NextInteger(1, #walls)]
		local d, t = DIRS[s], tangentOf(s)
		local along = R(11, 30) * (rng:NextNumber() < 0.5 and -1 or 1)
		return C + d * (HALF - inset) + t * along, d, t
	end
	local function spin()
		return CFrame.Angles(0, R(0, 6.28), 0)
	end

	-- stacks of crates and barrels
	for _ = 1, rng:NextInteger(1, 3) do
		local p, d, t = wallSpot(4.2)
		local facing = CFrame.lookAt(p, p - d).Rotation
		local crate = floorProp(m, "Crate", p, facing * CFrame.Angles(0, R(-0.2, 0.2), 0), 3, true)
		if crate and rng:NextNumber() < 0.5 then
			floorProp(m, "Crate", p + up(crate.Size.Y), facing * CFrame.Angles(0, R(-0.4, 0.4), 0), 2.6, true)
		end
		local side = rng:NextNumber() < 0.5 and -1 or 1
		floorProp(m, "Barrel", p + t * side * 3.3, spin(), 3.4, true)
		if rng:NextNumber() < 0.4 then
			floorProp(m, "Barrel", p + t * side * 3.3 - d * 2.9, spin(), 3, true)
		end
	end

	-- an old coffin along a wall, sometimes with a skull left on the lid
	if rng:NextNumber() < 0.45 then
		local p, d = wallSpot(3.2)
		local c = floorProp(m, "Coffin", p, CFrame.lookAt(p, p - d).Rotation, 7.2, true)
		if c and rng:NextNumber() < 0.5 then
			skull(m, p + up(c.Size.Y + 0.45), Vector3.new(R(-1, 1), 0.2, R(-1, 1)).Unit, 1, true, false)
		end
	end

	-- now and then a stone sarcophagus out in the room
	if rng:NextNumber() < 0.2 then
		floorProp(m, "Sarcophagus", randSpot(C), spin(), 8, true)
	end

	-- clusters of melted candles on the floor, actually burning
	for _ = 1, rng:NextInteger(1, 3) do
		local p = wallSpot(R(2.6, 3.4))
		local c = floorProp(m, "Candles", p, spin(), 1.6)
		if c then
			flame(m, p + up(c.Size.Y + 0.15), 0.35)
		end
	end

	-- lanterns hanging from the ceiling on chains
	for _ = 1, rng:NextInteger(1, 2) do
		local p = randSpot(C)
		local chain = R(3, 6)
		if prop(m, "Lantern", CFrame.new(p + up(H - chain - 1)) * spin(), 2) then
			deco(m, "LanternChain", Vector3.new(chain, 0.15, 0.15), CFrame.new(p + up(H - chain / 2)) * CFrame.Angles(0, 0, math.rad(90)), IRON, Enum.Material.Metal, { Shape = Enum.PartType.Cylinder })
			flame(m, p + up(H - chain - 1.1), 0.45)
		end
	end

	-- fallen rubble and a broken chair
	for _ = 1, rng:NextInteger(0, 2) do
		floorProp(m, "Rubble", randSpot(C) - up(0.15), spin(), R(3.5, 5))
	end
	if rng:NextNumber() < 0.4 then
		floorProp(m, "Chair", wallSpot(5), spin(), 3.2, true)
	end
end

local function detailRoom(model, C, entrance, exit, typeIdx, open, first, alcove, decay)
	local det = Instance.new("Model")
	det.Name = "Detail"
	wallStructure(det, C, entrance, exit, typeIdx == 3, open, first, alcove, decay)
	ceilingAndAir(det, C, first)
	floorDressing(det, C)
	propDressing(det, C, open)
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
				-- low ceiling: solid stone right up to the room's real ceiling. (A thin slab left a
				-- hollow attic above the lane, open through the top of the 14-stud doorways, and
				-- players who got up there were trapped.)
				local fill = H - PASSAGE_CEILING
				surface(mk(m, "LowCeiling", Vector3.new(x1 - x0, fill, z1 - z0), CFrame.new(C + Vector3.new(cx, PASSAGE_CEILING + fill / 2, cz)), DARK_STONE, WALL_MATERIAL), WALL_STONE)
			else
				surface(mk(m, "PassageStone", Vector3.new(x1 - x0, H, z1 - z0), CFrame.new(C + Vector3.new(cx, H / 2, cz)), STONE, WALL_MATERIAL), WALL_STONE)
			end
		end
	end

	-- bone-lined walls along the long lane faces
	local function face(_, _, d, point, tCenter, len)
		local s = (d.X > 0.5 and 1) or (d.X < -0.5 and 3) or (d.Z > 0.5 and 2) or 0
		local n = math.max(1, math.round(len / 18.5))
		for k = 1, n do
			local at = C + d * d:Dot(point) + tangentOf(s) * (tCenter - len / 2 + (k - 0.5) * len / n)
			-- (half as deep as in a room: the lanes are only 6-9 studs wide)
			CatacombKit.place(m, rng:NextNumber() < 0.65 and "PassBones" or "PassStone", CFrame.lookAt(at, at + d), Vector3.new(len / n / 18.5, 1, 0.5))
		end
		panelCollider(m, C + d * (d:Dot(point) - HALF), s, tCenter, len, 0.7)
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

	-- stone arches holding the roof up, across each arm of the lane
	for _, arm in ipairs({ { de, te }, { dx, tx } }) do
		for _, dist in ipairs({ 12, 30 }) do
			local at = C + arm[1] * dist
			CatacombKit.place(m, "PassArch", CFrame.lookAt(at, at + arm[1]), Vector3.new((W + 0.4) / 8.6, 1, 1))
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
	for _ = 1, bones(10) do
		femur(m, CFrame.new(laneSpot() + up(0.2)) * CFrame.Angles(0, R(0, 6.28), 0), R(1.6, 2.6), 0.34)
	end
	for _ = 1, bones(4) do
		skull(m, laneSpot() + up(0.55), Vector3.new(R(-1, 1), R(-0.3, 0.3), R(-1, 1)).Unit, 1.0, true, true)
	end
	for _ = 1, 3 do
		local dia = R(2, 4)
		deco(m, "Puddle", Vector3.new(0.05, dia, dia), CFrame.new(laneSpot() + up(0.06)) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(12, 18, 20), Enum.Material.SmoothPlastic, { Shape = Enum.PartType.Cylinder, Reflectance = 0 })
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
	CatacombKit.place(m, "MoundTiers", CFrame.new(center))
	for i, tier in ipairs(tiers) do
		local radius, top = tier[1], tier[2]
		mk(m, "MoundTier", Vector3.new(top, radius * 2, radius * 2), CFrame.new(center + up(top / 2)) * CFrame.Angles(0, 0, math.rad(90)), STONE, WALL_MATERIAL, { Shape = Enum.PartType.Cylinder, Transparency = 1 })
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

--// GENERATION --------------------------------------------------
local container = Instance.new("Folder")
container.Name = "TombRooms"
container.Parent = workspace

local rooms = {}
local firstAlive = 1
local lastIndex = 0

-- Keeps exactly one axe per player in the world (held, dropped or lying in the spawn room).
-- Extra axes appear in the spawn room when more players join.

-- Heading can only be north / east / west, so the path never overlaps itself.
--// DEPTH: THE DEEPER YOU GO, THE WORSE IT GETS ------------------
-- One map level, described by room numbers. The catacombs and the dirt tunnels
-- take turns, tunnelFrom rooms each: rooms 1-49 catacombs (getting dirtier and more
-- broken), 50-99 tunnels, 100-149 catacombs again, and so on.
-- Later levels can be added as more entries like this one (each with its own look).
local LEVEL = {
	name = "The Ossuary",
	dirtyFrom = 12, -- (within each stretch of catacombs) grime, mud and roots start creeping in
	brokenFrom = 30, -- walls split open, ceilings cave in
	tunnelFrom = Biomes.CAVE_STRETCH, -- length of each stretch: catacombs, then this many rooms of tunnels, then back
}

local MUD = Color3.fromRGB(62, 50, 38)
local ROOT = Color3.fromRGB(56, 40, 26)

-- is room `idx` in a stretch of dirt tunnels?
local function isTunnel(idx)
	return Biomes.isCave(idx)
end

-- 0 at the start of each stretch of catacombs, rising to 1 where the tunnels begin
local function decayAt(idx)
	return math.clamp((idx % LEVEL.tunnelFrom - LEVEL.dirtyFrom) / (LEVEL.tunnelFrom - LEVEL.dirtyFrom), 0, 1)
end

local terrain = workspace.Terrain
terrain:SetMaterialColor(Enum.Material.Ground, Color3.fromRGB(58, 44, 32))
terrain:SetMaterialColor(Enum.Material.Mud, Color3.fromRGB(44, 34, 25))
terrain:SetMaterialColor(Enum.Material.Rock, Color3.fromRGB(70, 64, 56))

-- a root hanging down from `top` (or growing along `dir`), in a few crooked pieces that get thinner
local function hangingRoot(m, top, len, dir)
	dir = dir or Vector3.new(0, -1, 0)
	local p = top
	local thick = R(0.22, 0.4)
	for _ = 1, rng:NextInteger(2, 4) do
		local seg = len / 3
		local nextP = p + dir * seg + Vector3.new(R(-0.8, 0.8), 0, R(-0.8, 0.8))
		deco(m, "Root", Vector3.new(seg + 0.1, thick, thick), CFrame.lookAt((p + nextP) / 2, nextP) * CFrame.Angles(0, math.rad(90), 0), ROOT, Enum.Material.Wood, { Shape = Enum.PartType.Cylinder })
		p = nextP
		thick *= 0.7
	end
end

-- a spot at the foot of a wall, clear of the doorway in its middle
local function wallFoot(C, inset)
	local s = rng:NextInteger(0, 3)
	local d, t = DIRS[s], tangentOf(s)
	local along = R(8, 36) * (rng:NextNumber() < 0.5 and -1 or 1)
	return C + d * (HALF - inset) + t * along, s, d, t
end

-- A heap of dirt (and stone) where the ceiling or a wall gave way
local function caveIn(m, p, size)
	local turn = CFrame.new(p) * CFrame.Angles(0, R(0, 6.28), 0)
	CatacombKit.place(m, "Mound", turn, size / 11, true)
	CatacombKit.place(m, "RubbleB", turn * CFrame.new(R(-1, 1), size * 0.06, R(-1, 1)), size / 8, true)
	for _ = 1, rng:NextInteger(2, 4) do
		skull(m, p + Vector3.new(R(-size, size) * 0.35, size * 0.2, R(-size, size) * 0.35), Vector3.new(R(-1, 1), R(-0.2, 0.6), R(-1, 1)).Unit, 1, true, true)
	end
end

-- Grime, mud, roots, fallen bones; past brokenFrom, cave-ins and burst walls.
local function decayRoom(model, C, d, open, tintOnly)
	if d <= 0 then
		return
	end
	local det = Instance.new("Model")
	det.Name = "Decay"

	-- the stone darkens and gets filthier; deep down the floor turns to mud
	for _, p in ipairs(model:GetDescendants()) do
		if p:IsA("Part") then
			local n = p.Name
			if n == "Wall" or n == "Lintel" or n == "CornerPost" or n == "Ceiling" or n == "Floor" or n == "PassageStone" or n == "LowCeiling" then
				p.Color = p.Color:Lerp(MUD, 0.55 * d)
				if n == "Floor" and d > 0.55 then
					p.Material = Enum.Material.Ground -- (the caves are close: their earth has got in)
					surface(p, "CaveFloor")
				end
			end
		elseif p:IsA("SurfaceAppearance") and (p.Parent.Name:find("^Wall") or p.Parent.Name:find("^Pass") or p.Parent.Name == "CeilTile") then
			p.Color = Color3.new(1, 1, 1):Lerp(Color3.fromRGB(148, 118, 88), 0.75 * d)
		end
	end
	-- fewer flames still burning
	for _, f in ipairs(model:GetDescendants()) do
		if f.Name == "Flame" and rng:NextNumber() < 0.45 * d then
			f:Destroy()
		end
	end
	if tintOnly then
		return -- (tight passages: no room in the lanes for heaps and roots)
	end

	-- mud on the floor, grime streaks down the walls
	for _ = 1, math.round(8 * d) do
		local dia = R(4, 11)
		deco(det, "Mud", Vector3.new(0.08, dia, dia * R(0.6, 1)), CFrame.new(randSpot(C) + up(0.05)) * CFrame.Angles(0, R(0, 6.28), math.rad(90)), MUD, Enum.Material.Mud, { Shape = Enum.PartType.Cylinder })
	end
	-- roots pushing through the ceiling
	for _ = 1, math.round(10 * d) do
		hangingRoot(det, randSpot(C) + up(H), R(3, 9) * (0.5 + d))
	end
	-- bones fallen off the walls
	for _ = 1, bones(math.round(12 * d)) do
		local p = wallFoot(C, R(2, 4))
		femur(det, CFrame.new(p + up(0.2)) * CFrame.Angles(R(-0.2, 0.2), R(0, 6.28), 0), R(1.8, 3), 0.38)
	end
	for _ = 1, bones(math.round(6 * d)) do
		local p = wallFoot(C, R(2, 4))
		skull(det, p + up(0.5), Vector3.new(R(-1, 1), R(-0.3, 0.3), R(-1, 1)).Unit, 1, true, rng:NextNumber() < 0.5)
	end

	local b = math.clamp((d * (LEVEL.tunnelFrom - LEVEL.dirtyFrom) + LEVEL.dirtyFrom - LEVEL.brokenFrom) / (LEVEL.tunnelFrom - LEVEL.brokenFrom), 0, 1)
	if b > 0 then
		-- the ceiling has come down somewhere: a dark hole above a heap of dirt and stone, dust still sifting down
		if rng:NextNumber() < 0.35 + 0.5 * b then
			local p = randSpot(C)
			caveIn(det, p, R(7, 11))
			local dust = deco(det, "DirtFall", Vector3.new(5, 0.2, 5), CFrame.new(p + up(H - 0.3)), MUD, Enum.Material.SmoothPlastic, { Transparency = 1 })
			local e = Instance.new("ParticleEmitter")
			e.Rate = 14
			e.Lifetime = NumberRange.new(1.2, 1.8)
			e.Speed = NumberRange.new(0, 0)
			e.Acceleration = Vector3.new(0, -16, 0)
			e.Size = NumberSequence.new(0.12)
			e.Color = ColorSequence.new(MUD)
			e.LightInfluence = 1
			e.Parent = dust
		end
		-- walls burst open, dirt and bones spilling out of the gap
		for _ = 1, math.round(1 + 2 * b * rng:NextNumber()) do
			local p, s, dd = wallFoot(C, 0.02)
			if not (open and open[s]) then
				caveIn(det, p - dd * 3, R(4, 6))
			end
		end
		-- the floor is split
		for _ = 1, math.round(6 * b) do
			deco(det, "FloorCrack", Vector3.new(R(5, 14), 0.06, R(0.25, 0.5)), CFrame.new(randSpot(C) + up(0.05)) * CFrame.Angles(0, R(0, 6.28), 0), Color3.fromRGB(8, 6, 5), Enum.Material.SmoothPlastic)
		end
	end
	det.Parent = model
end

-- ---------------------------------------------------------------- dirt caves
-- Past tunnelFrom, each cell is solid earth with a rough, twisting tunnel dug through it,
-- doorway-sized at each end and widening in the middle. Most cells open out halfway into
-- a chamber (roots, a cave-in, mud, or abandoned diggings).
local TUNNEL_BLOCK = Vector3.new(CELL, H + 8, CELL)
local function clearTunnel(C)
	terrain:FillBlock(CFrame.new(C + up(H / 2)), TUNNEL_BLOCK, Enum.Material.Air)
end


-- an invisible holder with a particle emitter
local function emitter(m, name, cf, size, props)
	local holder = deco(m, name, size, cf, MUD, Enum.Material.SmoothPlastic, { Transparency = 1 })
	local e = Instance.new("ParticleEmitter")
	e.LightInfluence = 1
	for k, v in pairs(props) do
		e[k] = v
	end
	e.Parent = holder
	return e
end

-- dirt trickling from the roof (the whole place feels like it could come down)
local function dirtFall(m, at, rate)
	emitter(m, "DirtFall", CFrame.new(at - up(0.3)), Vector3.new(2, 0.2, 2), {
		Rate = rate,
		Lifetime = NumberRange.new(1, 1.6),
		Speed = NumberRange.new(0, 0),
		Acceleration = Vector3.new(0, -18, 0),
		Size = NumberSequence.new(0.1),
		Color = ColorSequence.new(MUD),
	})
end

-- water dripping from the roof
local function drip(m, at)
	emitter(m, "Drip", CFrame.new(at - up(0.3)), Vector3.new(0.3, 0.2, 0.3), {
		Rate = R(0.4, 1.2),
		Lifetime = NumberRange.new(0.7, 0.9),
		Speed = NumberRange.new(0, 0),
		Acceleration = Vector3.new(0, -40, 0),
		Size = NumberSequence.new(0.06),
		Color = ColorSequence.new(Color3.fromRGB(120, 125, 130)),
		Transparency = NumberSequence.new(0.3),
	})
end

-- Fills the cell with earth, minus `holes` ({ c = centre, r = radius, ry = half height } lumps), voxel by
-- voxel. (terrain:FillBall rounds small holes down to the 4-stud grid, so a burrow meant
-- to be 7 studs tall came out 4 or 9; writing how far each voxel is from the nearest hole
-- puts the dirt surface exactly where it should be.) The earth is layered: mostly
-- packed dirt, with seams of mud and stones bedded in it.
local function carveCell(C, holes)
	local lo = C - Vector3.new(CELL / 2, 4, CELL / 2)
	local hi = C + Vector3.new(CELL / 2, H + 4, CELL / 2)
	local region = Region3.new(lo, hi):ExpandToGrid(4)
	local mats, occ = terrain:ReadVoxels(region, 4)
	local n = mats.Size
	local corner = region.CFrame.Position - region.Size / 2
	-- which holes are near each column of voxels (so each voxel only checks a few)
	local near = {}
	for _, h in ipairs(holes) do
		local reach = h.r + 4
		for x = math.max(1, math.floor((h.c.X - reach - corner.X) / 4) + 1), math.min(n.X, math.floor((h.c.X + reach - corner.X) / 4) + 1) do
			for z = math.max(1, math.floor((h.c.Z - reach - corner.Z) / 4) + 1), math.min(n.Z, math.floor((h.c.Z + reach - corner.Z) / 4) + 1) do
				local k = x * 1000 + z
				near[k] = near[k] or {}
				table.insert(near[k], h)
			end
		end
	end
	for x = 1, n.X do
		local px = corner.X + (x - 0.5) * 4
		for z = 1, n.Z do
			local pz = corner.Z + (z - 0.5) * 4
			-- (only voxels whose centre is in this cell: the next cell owns the rest)
			if px >= lo.X and px < hi.X and pz >= lo.Z and pz < hi.Z then
				local list = near[x * 1000 + z]
				for y = 1, n.Y do
					local py = corner.Y + (y - 0.5) * 4
					if py >= lo.Y and py < hi.Y then
						local v = Vector3.new(px, py, pz)
						local d = 99
						if list then
							for _, h in ipairs(list) do
								local o = v - h.c
								d = math.min(d, (math.sqrt((o.X * o.X + o.Z * o.Z) / (h.r * h.r) + o.Y * o.Y / (h.ry * h.ry)) - 1) * math.min(h.r, h.ry))
							end
						end
						-- (smooth terrain draws the surface about 2.5 studs further in than half-full; measured)
						local o = math.clamp(0.5 + (d - 2.5) / 4, 0, 1)
						if o <= 0 then
							mats[x][y][z], occ[x][y][z] = Enum.Material.Air, 0
						else
							local seam = math.noise(px / 11, py / 5, pz / 11)
							mats[x][y][z] = seam > 0.3 and Enum.Material.Mud or (math.noise(px / 6 + 50, py / 6, pz / 6) > 0.42 and Enum.Material.Rock or Enum.Material.Ground)
							occ[x][y][z] = o
						end
					end
				end
			end
		end
	end
	terrain:WriteVoxels(region, 4, mats, occ)
end

-- station: the last room of the caves, with the ore machine: a chamber with an alcove dug into one side for it
local function buildTunnel(m, C, entrance, exit, station)
	return CatacombKit.cave(m, C, entrance, exit, station, CAVE_CHAMBER_CHANCE, carveCell, container)
end
CatacombKit.use({ deco = deco, prop = prop, floorProp = floorProp, skull = skull, femur = femur, flame = flame, up = up, R = R, rng = rng, emitter = emitter, dirtFall = dirtFall, drip = drip, bones = bones })

-- ---------------------------------------------------------------- rooms that only turn up as it falls apart
-- (each one keeps the lines through the doorways clear)
local function quadrantSpots(C, n, inner, outer)
	local out = {}
	for _ = 1, n do
		local x = R(inner, outer) * (rng:NextNumber() < 0.5 and -1 or 1)
		local z = R(inner, outer) * (rng:NextNumber() < 0.5 and -1 or 1)
		table.insert(out, C + Vector3.new(x, 0, z))
	end
	return out
end

-- Mass Grave: mounds of earth heaped with bones, coffins half sunk into them
local function massGrave(m, C)
	for _, p in ipairs(quadrantSpots(C, 4, 13, 26)) do
		local size = R(10, 14)
		CatacombKit.place(m, "Mound", CFrame.new(p) * CFrame.Angles(0, R(0, 6.28), 0), size / 12, true)
		for _ = 1, bones(10) do
			local q = p + Vector3.new(R(-size, size) * 0.32, 0, R(-size, size) * 0.3)
			local hgt = size * 0.2 * (1 - ((q - p).Magnitude / (size * 0.5)) ^ 2)
			if rng:NextNumber() < 0.5 then
				femur(m, CFrame.new(q + up(math.max(0.2, hgt))) * CFrame.Angles(R(-0.5, 0.5), R(0, 6.28), R(-0.4, 0.4)), R(2, 3), 0.4)
			else
				skull(m, q + up(math.max(0.4, hgt + 0.3)), Vector3.new(R(-1, 1), R(0, 0.8), R(-1, 1)).Unit, 1, true, rng:NextNumber() < 0.4)
			end
		end
		if rng:NextNumber() < 0.6 then
			prop(m, "Coffin", CFrame.new(p + up(size * 0.18)) * CFrame.Angles(R(-0.35, 0.35), R(0, 6.28), R(-0.3, 0.3)), 7, true)
		end
	end
	for _ = 1, 4 do
		local p = randSpot(C)
		mk(m, "GraveMarker", Vector3.new(0.4, R(3, 4.5), 0.4), CFrame.new(p + up(1.6)) * CFrame.Angles(R(-0.3, 0.3), R(0, 6), R(-0.3, 0.3)), WOOD, Enum.Material.Wood)
	end
end

-- Flooded Crypt: black water over the floor, coffins and crates half drowned in it
local function floodedCrypt(m, C)
	-- a thin sheet, not a slab: a thick one showed its side as a grey step in the doorway.
	-- SmoothPlastic, no Reflectance: Glass (and reflectance, which mirrors the bright sky) turned
	-- milky grey in the flashlight. At 0.6 the floor still shows faintly through the black water.
	deco(m, "FloodWater", Vector3.new(CELL - 2 * WALL_T, 0.1, CELL - 2 * WALL_T), CFrame.new(C + up(0.55)), Color3.fromRGB(10, 14, 14), Enum.Material.SmoothPlastic, { Transparency = 0.6 })
	for _, p in ipairs(quadrantSpots(C, 5, 12, 28)) do
		local kind = rng:NextInteger(1, 3)
		if kind == 1 then
			prop(m, "Coffin", CFrame.new(p + up(0.4)) * CFrame.Angles(R(-0.2, 0.2), R(0, 6.28), R(-0.15, 0.15)), 7, true)
		elseif kind == 2 then
			prop(m, "Crate", CFrame.new(p + up(0.9)) * CFrame.Angles(R(-0.3, 0.3), R(0, 6.28), R(-0.3, 0.3)), 3, true)
		else
			prop(m, "Barrel", CFrame.new(p + up(0.8)) * CFrame.Angles(math.rad(90), R(0, 6.28), 0), 3.2, true)
		end
	end
	for _ = 1, 6 do
		skull(m, randSpot(C) + up(0.75), Vector3.new(R(-1, 1), R(0.3, 1), R(-1, 1)).Unit, 1, true, false)
	end
	for _ = 1, 3 do
		local dripPart = deco(m, "Drip", Vector3.new(0.3, 0.3, 0.3), CFrame.new(randSpot(C) + up(H - 0.3)), Color3.new(1, 1, 1), Enum.Material.SmoothPlastic, { Transparency = 1 })
		local e = Instance.new("ParticleEmitter")
		e.Rate = 2
		e.Lifetime = NumberRange.new(1.2, 1.4)
		e.Speed = NumberRange.new(0, 0)
		e.Acceleration = Vector3.new(0, -30, 0)
		e.Size = NumberSequence.new(0.14)
		e.Transparency = NumberSequence.new(0.3)
		e.Color = ColorSequence.new(Color3.fromRGB(150, 170, 175))
		e.Parent = dripPart
	end
end

-- Root Cellar: huge roots have broken through the ceiling and down to the floor
local function rootCellar(m, C)
	for _, p in ipairs(quadrantSpots(C, 6, 10, 30)) do
		local top = p + up(H)
		local foot = p + Vector3.new(R(-4, 4), 0, R(-4, 4))
		CatacombKit.place(m, "GreatRoot", CFrame.new(p) * CFrame.Angles(0, R(0, 6.28), 0), nil, true)
		caveIn(m, foot, R(4, 6))
		for _ = 1, 4 do
			hangingRoot(m, top + Vector3.new(R(-4, 4), 0, R(-4, 4)), R(3, 8))
		end
	end
end

-- Bone Chapel: rows of broken pews facing a bone altar, a chandelier of skulls overhead
local function boneChapel(m, C, info)
	local side = info.exitSide
	for s = 0, 3 do
		if s ~= info.exitSide and s ~= info.entranceSide then
			side = s
			break
		end
	end
	local d, t = DIRS[side], tangentOf(side)
	-- the altar against the plain wall
	local altarPos = C + d * (HALF - 4)
	CatacombKit.place(m, "Altar", CFrame.lookAt(altarPos - d * 0.8, altarPos - d * 2))
	mk(m, "BoneAltar", orient(side, 14, 7.2, 6.4), CFrame.new(altarPos - d * 0.8 + up(3.6)), STONE, WALL_MATERIAL, { Transparency = 1 })
	for i = -3, 3 do
		skull(m, altarPos - d * 2.6 + t * (i * 1.25) + up(4.85), -d, 1.05, true, false)
	end
	floorProp(m, "Candles", altarPos - d * 2.4 + t * 5.8 + up(4.3), CFrame.new().Rotation, 1.4)
	flame(m, altarPos - d * 2.4 + t * 5.8 + up(5.8), 0.35)
	-- pews, some knocked over, in two rows either side of the aisle
	for row = 1, 4 do
		for _, sgn in ipairs({ -1, 1 }) do
			local p = altarPos - d * (6 + row * 5) + t * sgn * 12
			local tipped = rng:NextNumber() < 0.35
			CatacombKit.place(m, "Pew", CFrame.lookAt(p, p + d) * (tipped and CFrame.new(0, 0.9, 0) * CFrame.Angles(-1.45, R(-0.2, 0.2), 0) or CFrame.Angles(0, R(-0.1, 0.1), 0)), nil, true)
		end
	end
	-- the chandelier: a ring of skulls on chains
	local hang = C - d * 6 + up(H - 7)
	for k = 0, 9 do
		local a = k / 10 * math.pi * 2
		skull(m, hang + Vector3.new(math.cos(a) * 2.6, 0, math.sin(a) * 2.6), Vector3.new(math.cos(a), -0.3, math.sin(a)), 0.9, true, false)
	end
	deco(m, "ChandelierChain", Vector3.new(7, 0.2, 0.2), CFrame.new(hang + up(3.5)) * CFrame.Angles(0, 0, math.rad(90)), IRON, Enum.Material.Metal, { Shape = Enum.PartType.Cylinder })
	flame(m, hang + up(0.4), 0.5)
end

table.insert(ROOM_TYPES, { name = "Mass Grave", build = massGrave, minDecay = 0.45 })
table.insert(ROOM_TYPES, { name = "Flooded Crypt", build = floodedCrypt, minDecay = 0.25 })
table.insert(ROOM_TYPES, { name = "Root Cellar", build = rootCellar, minDecay = 0.35 })
table.insert(ROOM_TYPES, { name = "Bone Chapel", build = boneChapel, minDecay = 0.05 })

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

--// THE STONE MAZE ----------------------------------------------
-- Room 200 (Biomes.MAZE_FROM) is one huge maze, MAZE_SIZE x MAZE_SIZE normal rooms big, of tall,
-- old walls. The corridors are first carved as a "perfect" maze (every corridor can be reached),
-- then opened up in places: MAZE_HALLS big halls and MAZE_CHAMBERS small chambers (each with its
-- own landmark) spread along the way through, and MAZE_OPENINGS plain open areas at crossings
-- (room to turn and dodge). Then it's tidied: short side passages that lead nowhere are walled
-- off, some of the dead ends left are broken through into loops, and anything that somehow can't
-- be reached from the way in is joined back on. The layout is redrawn until the shortest way
-- through is neither too long nor too short and never runs straight for long
-- (MAZE_PATH_MIN/MAX, MAZE_MAX_STRAIGHT).
-- It's split into ZONES (MAZE_ZONES patches, see MAZE_ZONE_LOOKS) that have decayed differently:
-- old intact stone, cracked brick with the concrete showing, damp dark stretches with no light and
-- no open areas (the tight bit: easiest place to get lost), and bare concrete with pipes and bulbs.
-- You come in through one doorway in the near wall. The way out is a plain, unmarked gap
-- somewhere in the far wall, well away from the way in, into room 201 (the catacombs again).
-- Every maze wall is tagged MazeWall: the Wall Crawler (WallCrawlerAI) reaches out of those.
-- No planks, syringes or other monsters in here.
local MAZE_TAG = "MazeWall"
local MAZE_OUTER = MAZE_SIZE * CELL -- outside size of the maze (studs)
local MAZE_HALF = MAZE_OUTER / 2 - WALL_T -- inner half-size
local MAZE_G = MAZE_CELLS -- corridors across the whole maze
local MAZE_PITCH = (2 * MAZE_HALF) / MAZE_G -- one corridor cell, wall centre to wall centre
local MAZE_GAP = MAZE_PITCH - MAZE_WALL_T -- how wide a doorway into the maze is

-- how each zone looks:
--   wall = the wall colours (light, dark), material and MaterialService variant (nil = plain material)
--   damage = how battered its walls are (times MAZE_DAMAGE)
--   floor = colour, material and shine of what's laid over the floor (nil = the plain slate floor)
--   lamp = colour of the bare bulbs hung in it (nil = none)
--   tight = no open areas in it, only the twisting corridors
--   dark = no candles either: the darkest part of the maze
local MAZE_ZONE_LOOKS = {
	Intact = { -- old stone, still mostly whole; candles at the dead ends
		wall = { MAZE_STONE, MAZE_STONE_DARK },
		material = Enum.Material.Brick,
		variant = MAZE_VARIANT,
		damage = 0.6,
	},
	Cracked = { -- falling apart: cracked brick, bricks fallen out, soot patches
		wall = { Color3.fromRGB(90, 88, 88), Color3.fromRGB(56, 55, 57) },
		material = Enum.Material.Brick,
		variant = MAZE_VARIANT,
		damage = 2,
		floor = { Color3.fromRGB(58, 54, 50), Enum.Material.Slate, 0 },
		lamp = Color3.fromRGB(255, 160, 80), -- old sodium orange
	},
	Damp = { -- wet, green-black and lightless, with puddles on a slick floor
		wall = { Color3.fromRGB(72, 76, 74), Color3.fromRGB(46, 49, 48) },
		material = Enum.Material.Brick,
		variant = MAZE_VARIANT,
		damage = 1.2,
		floor = { Color3.fromRGB(40, 42, 41), Enum.Material.Slate, 0.04 },
		tight = true,
		dark = true,
	},
	Concrete = { -- the "service" stretch: paler, grimy brick with stains, rust, pipes, cables and bare bulbs
		wall = { Color3.fromRGB(100, 99, 98), Color3.fromRGB(64, 63, 64) },
		material = Enum.Material.Brick,
		variant = MAZE_VARIANT,
		damage = 1,
		floor = { Color3.fromRGB(62, 61, 60), Enum.Material.Slate, 0 },
		lamp = Color3.fromRGB(196, 214, 190), -- cold, slightly green
	},
}
local CABLE = Color3.fromRGB(20, 20, 20)
local RUST = Color3.fromRGB(78, 48, 30)

-- grid line k (0..MAZE_G) and the middle of corridor slot k (1..MAZE_G), from the maze centre
local function mazeLine(k)
	return -MAZE_HALF + k * MAZE_PITCH
end
local function slotCentre(k)
	return -MAZE_HALF + (k - 0.5) * MAZE_PITCH
end

local function mazeWall(m, name, size, cf, zone)
	local look = MAZE_ZONE_LOOKS[zone] or MAZE_ZONE_LOOKS.Intact
	local p = mk(m, name, size, cf, look.wall[1]:Lerp(look.wall[2], R(0, 0.55)), look.material)
	if look.variant then
		surface(p, look.variant)
	end
	CollectionService:AddTag(p, MAZE_TAG)
	return p
end

-- a thin rod (cable, pipe) from p to q
local function mazeRod(m, name, p, q, thick, color, material)
	return deco(m, name, Vector3.new((q - p).Magnitude, thick, thick), CFrame.lookAt((p + q) / 2, q) * CFrame.Angles(0, math.rad(90), 0), color, material, {
		Shape = Enum.PartType.Cylinder,
	})
end

-- a soft dark smudge on the floor
local function floorStain(m, pos, size, color, transparency)
	local p = deco(m, "FloorStain", Vector3.new(size, 0.05, size * R(0.6, 1)), CFrame.new(pos + up(0.25)) * CFrame.Angles(0, R(0, 6.28), 0), color, Enum.Material.SmoothPlastic, {
		Transparency = 1,
	})
	local d = Instance.new("Decal")
	d.Texture = "rbxasset://textures/particles/smoke_main.dds"
	d.Color3 = color
	d.Transparency = transparency
	d.Face = Enum.NormalId.Top
	d.Parent = p
	return p
end

-- a bare bulb hanging on its cable from the ceiling point `top`. Flickering ones stutter like a bad
-- connection (SpinetinglerTorchLight reads the Electric attribute).
local function mazeLamp(m, top, len, color, flicker)
	deco(m, "LampCable", Vector3.new(0.12, len, 0.12), CFrame.new(top - up(len / 2)), CABLE, Enum.Material.Plastic)
	deco(m, "LampShade", Vector3.new(0.5, 1.5, 1.5), CFrame.new(top - up(len + 0.2)) * CFrame.Angles(0, 0, math.rad(90)), IRON, Enum.Material.Metal, {
		Shape = Enum.PartType.Cylinder,
	})
	local bulb = deco(m, "LampBulb", Vector3.new(0.6, 0.75, 0.6), CFrame.new(top - up(len + 0.75)), color:Lerp(Color3.new(0, 0, 0), 0.4), Enum.Material.Neon)
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = MAZE_LAMP_RANGE
	light.Brightness = MAZE_LAMP_BRIGHTNESS
	light.Shadows = true -- (so it doesn't shine through the walls into the next corridor)
	light:SetAttribute("Base", light.Brightness)
	light.Parent = bulb
	if flicker then
		light:SetAttribute("Electric", true)
		CollectionService:AddTag(light, "TombFlicker")
	end
	return bulb
end

-- the corridor cell just inside doorway `slot` on side `s`, as grid numbers (i along X, j along Z)
local function mazeDoorIJ(s, slot)
	local G = MAZE_G
	if s == 0 then
		return { slot, 1 }
	elseif s == 2 then
		return { slot, G }
	elseif s == 1 then
		return { G, slot }
	end
	return { 1, slot }
end

-- splits the grid into zones: MAZE_ZONES seed cells spread apart, each cell belongs to the
-- nearest seed (with ragged, noisy borders). The way in is always old intact stone; the first
-- three other zones are one of each other kind. Returns zone[i][j] = kind name.
local function mazeZones(doors)
	local G = MAZE_G
	local seeds = { { doors[1][1], doors[1][2], "Intact" } }
	local kinds = shuffled({ "Cracked", "Damp", "Concrete" })
	for _, k in ipairs(shuffled({ "Cracked", "Damp", "Concrete", "Intact" })) do
		table.insert(kinds, k)
	end
	for n = 2, MAZE_ZONES do
		local best, bestD
		for _ = 1, 30 do
			local i, j = rng:NextInteger(1, G), rng:NextInteger(1, G)
			local d = math.huge
			for _, s in ipairs(seeds) do
				d = math.min(d, math.abs(s[1] - i) + math.abs(s[2] - j))
			end
			if not best or d > bestD then
				best, bestD = { i, j }, d
			end
			if d >= G / 3 then
				break
			end
		end
		table.insert(seeds, { best[1], best[2], kinds[(n - 2) % #kinds + 1] })
	end
	local ox, oz = R(0, 100), R(0, 100)
	local zone = {}
	for i = 1, G do
		zone[i] = {}
		for j = 1, G do
			local bestK, bestD
			for n, s in ipairs(seeds) do
				local d = math.sqrt((s[1] - i) ^ 2 + (s[2] - j) ^ 2) + 2.5 * math.noise(i * 0.3 + ox, j * 0.3 + oz, n * 1.7)
				if not bestD or d < bestD then
					bestK, bestD = s[3], d
				end
			end
			zone[i][j] = bestK
		end
	end
	return zone
end

-- carves the corridors. doors = the cells just inside the doorways (way in first, then way out).
-- Returns a layout: vWall[i][j] (wall between cells (i,j) and (i+1,j), running along Z),
-- hWall[i][j] (between (i,j) and (i,j+1), running along X), dead[i][j] (walled-off cells nobody
-- can reach), blocks (the open places: { i, j = corner cell, s = size in cells, kind = "hall",
-- "chamber" or "open" }), len/straight (the shortest way through).
local MAZE_STEPS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
local function carveMaze(doors, zone)
	local G = MAZE_G
	local isDoor = {}
	for _, d in ipairs(doors) do
		isDoor[d[1] * 1000 + d[2]] = true
	end

	local function attempt()
		local vWall, hWall, seen, dead, inChamber = {}, {}, {}, {}, {}
		for i = 1, G do
			vWall[i], hWall[i], seen[i], dead[i], inChamber[i] = {}, {}, {}, {}, {}
			for j = 1, G do
				vWall[i][j] = i < G
				hWall[i][j] = j < G
			end
		end
		local function inside(i, j)
			return i >= 1 and i <= G and j >= 1 and j <= G
		end
		local function getW(i, j, ni, nj)
			if ni ~= i then
				return vWall[math.min(i, ni)][j]
			end
			return hWall[i][math.min(j, nj)]
		end
		local function setW(i, j, ni, nj, v)
			if ni ~= i then
				vWall[math.min(i, ni)][j] = v
			else
				hWall[i][math.min(j, nj)] = v
			end
		end
		local function openNbrs(i, j)
			local list = {}
			for _, d in ipairs(MAZE_STEPS) do
				local ni, nj = i + d[1], j + d[2]
				if inside(ni, nj) and not dead[ni][nj] and not getW(i, j, ni, nj) then
					table.insert(list, { ni, nj })
				end
			end
			return list
		end
		local function degree(i, j)
			return #openNbrs(i, j) + (isDoor[i * 1000 + j] and 1 or 0)
		end

		-- 1. a perfect maze: depth-first "recursive backtracker" (done with a list, not recursion)
		local stack = { { rng:NextInteger(1, G), rng:NextInteger(1, G) } }
		seen[stack[1][1]][stack[1][2]] = true
		while #stack > 0 do
			local top = stack[#stack]
			local i, j = top[1], top[2]
			local options = {}
			for _, d in ipairs(MAZE_STEPS) do
				local ni, nj = i + d[1], j + d[2]
				if inside(ni, nj) and not seen[ni][nj] then
					table.insert(options, { ni, nj })
				end
			end
			if #options == 0 then
				table.remove(stack)
			else
				local n = options[rng:NextInteger(1, #options)]
				setW(i, j, n[1], n[2], false)
				seen[n[1]][n[2]] = true
				table.insert(stack, n)
			end
		end

		-- 2. the open places. Halls (3 x 3 cells) and chambers (2 x 2) with landmarks, spread out
		-- along the way through; then plain 2 x 2 open areas, never in a tight (damp) zone.
		-- Each keeps at least one corridor clear of the others and away from the doorways.
		local blocks = {}
		local function fits(ci, cj, s, avoidTight)
			if ci < 2 or cj < 2 or ci + s - 1 > G - 1 or cj + s - 1 > G - 1 then
				return false
			end
			for _, d in ipairs(doors) do
				local dx = math.max(ci - d[1], 0, d[1] - (ci + s - 1))
				local dz = math.max(cj - d[2], 0, d[2] - (cj + s - 1))
				if dx + dz < 3 then
					return false
				end
			end
			for _, b in ipairs(blocks) do
				if ci <= b.i + b.s and b.i <= ci + s and cj <= b.j + b.s and b.j <= cj + s then
					return false
				end
			end
			if avoidTight then
				for di = 0, s - 1 do
					for dj = 0, s - 1 do
						if MAZE_ZONE_LOOKS[zone[ci + di][cj + dj]].tight then
							return false
						end
					end
				end
			end
			return true
		end
		local function openBlock(ci, cj, s, kind)
			for di = 0, s - 1 do
				for dj = 0, s - 1 do
					local i, j = ci + di, cj + dj
					if di < s - 1 then
						setW(i, j, i + 1, j, false)
					end
					if dj < s - 1 then
						setW(i, j, i, j + 1, false)
					end
					inChamber[i][j] = true
				end
			end
			table.insert(blocks, { i = ci, j = cj, s = s, kind = kind })
		end
		local along = #doors >= 2 and math.abs(doors[1][2] - doors[2][2]) >= math.abs(doors[1][1] - doors[2][1])
		local sizes = {}
		for _ = 1, MAZE_HALLS do
			table.insert(sizes, 3)
		end
		for _ = 1, MAZE_CHAMBERS do
			table.insert(sizes, 2)
		end
		sizes = shuffled(sizes)
		for k, s in ipairs(sizes) do
			local lo = math.max(2, math.floor((k - 1) * (G - 1) / #sizes) + 1)
			local hi = math.min(G - s, math.floor(k * (G - 1) / #sizes))
			for _ = 1, 40 do
				local a, o = rng:NextInteger(lo, math.max(lo, hi)), rng:NextInteger(2, G - s)
				local ci, cj = o, a
				if not along then
					ci, cj = a, o
				end
				if fits(ci, cj, s, false) then
					openBlock(ci, cj, s, s >= 3 and "hall" or "chamber")
					break
				end
			end
		end
		for _ = 1, MAZE_OPENINGS do
			for _ = 1, 40 do
				local ci, cj = rng:NextInteger(2, G - 2), rng:NextInteger(2, G - 2)
				if fits(ci, cj, 2, true) then
					openBlock(ci, cj, 2, "open")
					break
				end
			end
		end

		-- 3. short side passages that lead nowhere are walled off (fewer pointless corridors and
		-- junctions); the long ones stay, they're the real wrong turns
		local function spurFrom(i, j)
			local cells = { { i, j } }
			local pi, pj, ci, cj = nil, nil, i, j
			while true do
				local nxt
				for _, n in ipairs(openNbrs(ci, cj)) do
					if not (n[1] == pi and n[2] == pj) then
						nxt = n
						break
					end
				end
				if not nxt then
					return nil
				end
				local ni, nj = nxt[1], nxt[2]
				if isDoor[ni * 1000 + nj] or inChamber[ni][nj] then
					return nil
				end
				local deg = degree(ni, nj)
				if deg >= 3 then
					return cells -- reached the junction it branches off
				elseif deg <= 1 then
					return nil
				end
				table.insert(cells, { ni, nj })
				if #cells > MAZE_SPUR_FILL then
					return nil
				end
				pi, pj, ci, cj = ci, cj, ni, nj
			end
		end
		for i = 1, G do
			for j = 1, G do
				if not dead[i][j] and not inChamber[i][j] and not isDoor[i * 1000 + j] and degree(i, j) == 1 then
					local spur = spurFrom(i, j)
					if spur and rng:NextNumber() < MAZE_SPUR_FILL_CHANCE then
						for _, c in ipairs(spur) do
							for _, d in ipairs(MAZE_STEPS) do
								if inside(c[1] + d[1], c[2] + d[2]) then
									setW(c[1], c[2], c[1] + d[1], c[2] + d[2], true)
								end
							end
							dead[c[1]][c[2]] = true
						end
					end
				end
			end
		end

		-- 4. some of the dead ends left are broken through into the corridor next door (a loop)
		for i = 1, G do
			for j = 1, G do
				if not dead[i][j] and not isDoor[i * 1000 + j] and degree(i, j) == 1 and rng:NextNumber() < MAZE_BRAID then
					local best
					for _, d in ipairs(MAZE_STEPS) do
						local ni, nj = i + d[1], j + d[2]
						if inside(ni, nj) and not dead[ni][nj] and getW(i, j, ni, nj) then
							if not best or degree(ni, nj) == 1 then
								best = { ni, nj }
							end
						end
					end
					if best then
						setW(i, j, best[1], best[2], false)
					end
				end
			end
		end

		-- 5. a few more walls knocked out, for loops
		for i = 1, G do
			for j = 1, G do
				if not dead[i][j] then
					if i < G and vWall[i][j] and not dead[i + 1][j] and rng:NextNumber() < MAZE_LOOPS then
						vWall[i][j] = false
					end
					if j < G and hWall[i][j] and not dead[i][j + 1] and rng:NextNumber() < MAZE_LOOPS then
						hWall[i][j] = false
					end
				end
			end
		end

		-- the shortest way from the way in to the way out: its length in cells and its longest straight run
		local function solve()
			if #doors < 2 then
				return 0, 0
			end
			local from, to = doors[1], doors[2]
			local prevOf = { [from[1] * 1000 + from[2]] = false }
			local queue, head = { from }, 1
			while head <= #queue do
				local c = queue[head]
				head += 1
				if c[1] == to[1] and c[2] == to[2] then
					break
				end
				for _, n in ipairs(openNbrs(c[1], c[2])) do
					local k = n[1] * 1000 + n[2]
					if prevOf[k] == nil then
						prevOf[k] = c
						table.insert(queue, n)
					end
				end
			end
			local path, c = {}, to
			while c do
				table.insert(path, c)
				c = prevOf[c[1] * 1000 + c[2]]
				if c == nil then
					return math.huge, math.huge -- (never happens: every live cell can be reached)
				end
			end
			local straight, run, lastD = 1, 1, nil
			for n = 2, #path do
				local d = (path[n][1] - path[n - 1][1]) * 10 + (path[n][2] - path[n - 1][2])
				run = (d == lastD) and run + 1 or 2
				lastD = d
				straight = math.max(straight, run)
			end
			return #path, straight
		end

		-- 6. too long a way through? knock out walls here and there, one at a time, keeping each
		-- only if it shortens the way without making it too short or too straight
		local len, straight = solve()
		if #doors >= 2 then
			local dist = math.abs(doors[1][1] - doors[2][1]) + math.abs(doors[1][2] - doors[2][2]) + 1
			local tries = 0
			while len > MAZE_PATH_MAX * dist and tries < 200 do
				tries += 1
				local i, j = rng:NextInteger(1, G), rng:NextInteger(1, G)
				local d = MAZE_STEPS[rng:NextInteger(1, 4)]
				local ni, nj = i + d[1], j + d[2]
				if not dead[i][j] and inside(ni, nj) and not dead[ni][nj] and getW(i, j, ni, nj) then
					setW(i, j, ni, nj, false)
					local l2, s2 = solve()
					if l2 < len and l2 >= MAZE_PATH_MIN * dist and s2 <= MAZE_MAX_STRAIGHT then
						len, straight = l2, s2
					else
						setW(i, j, ni, nj, true)
					end
				end
			end
		end

		-- 7. every corridor must be reachable from the way in (it always should be; this makes sure):
		-- anything cut off is joined back onto the corridor next to it, or else walled off
		local function reached()
			local got = { [doors[1][1] * 1000 + doors[1][2]] = true }
			local queue, head = { doors[1] }, 1
			while head <= #queue do
				local c = queue[head]
				head += 1
				for _, n in ipairs(openNbrs(c[1], c[2])) do
					local k = n[1] * 1000 + n[2]
					if not got[k] then
						got[k] = true
						table.insert(queue, n)
					end
				end
			end
			return got
		end
		for _ = 1, G * G do
			local got, fixed = reached(), false
			for i = 1, G do
				for j = 1, G do
					if not fixed and not dead[i][j] and not got[i * 1000 + j] then
						for _, d in ipairs(MAZE_STEPS) do
							local ni, nj = i + d[1], j + d[2]
							if not fixed and inside(ni, nj) and got[ni * 1000 + nj] then
								setW(i, j, ni, nj, false)
								fixed = true
							end
						end
					end
				end
			end
			if not fixed then
				for i = 1, G do
					for j = 1, G do
						if not got[i * 1000 + j] then
							dead[i][j] = true
						end
					end
				end
				break
			end
		end

		-- (walls between two walled-off cells aren't needed: nobody ever sees them)
		for i = 1, G do
			for j = 1, G do
				if dead[i][j] then
					if i < G and dead[i + 1][j] then
						vWall[i][j] = false
					end
					if j < G and dead[i][j + 1] then
						hWall[i][j] = false
					end
				end
			end
		end
		return { vWall = vWall, hWall = hWall, dead = dead, blocks = blocks, len = len, straight = straight }
	end

	-- redraw it until the way through is the right length and never runs straight for long
	local best, bestScore
	for n = 1, 30 do
		local lay = attempt()
		if #doors < 2 then
			return lay
		end
		local dist = math.abs(doors[1][1] - doors[2][1]) + math.abs(doors[1][2] - doors[2][2]) + 1
		local score = math.max(0, MAZE_PATH_MIN * dist - lay.len) + math.max(0, lay.len - MAZE_PATH_MAX * dist)
			+ 4 * math.max(0, lay.straight - MAZE_MAX_STRAIGHT)
		lay.tries = n
		if score == 0 then
			return lay
		end
		if not best or score < bestScore then
			best, bestScore = lay, score
		end
	end
	return best
end

-- one outer wall of the maze, with doorways at the given slots ({ [slot] = height }). It's built
-- in pieces, one per zone it runs past, so each stretch matches the corridors beside it.
local function mazeShellSide(m, C, s, gaps, zoneAt)
	local d, t = DIRS[s], tangentOf(s)
	local base = C + d * (MAZE_OUTER / 2 - WALL_T / 2)
	local half = ((s % 2 == 0) and MAZE_OUTER or (MAZE_OUTER - 2 * WALL_T)) / 2
	local function piece(a, b, y0, y1, zone)
		if b - a > 0.05 then
			mazeWall(m, "MazeShell", orient(s, b - a, y1 - y0, WALL_T), CFrame.new(base + t * ((a + b) / 2) + up((y0 + y1) / 2)), zone)
		end
	end
	local from, fromZone = -half, nil
	for k = 1, MAZE_G do
		local ij = mazeDoorIJ(s, k)
		local z = zoneAt(ij[1], ij[2])
		local h = gaps[k]
		if h then
			local a, b = mazeLine(k - 1) + MAZE_WALL_T / 2, mazeLine(k) - MAZE_WALL_T / 2
			piece(from, a, 0, H, fromZone or z)
			if h < H then
				piece(a, b, h, H, z) -- lintel over the doorway
			end
			from, fromZone = b, nil
		elseif fromZone and z ~= fromZone then
			piece(from, mazeLine(k - 1), 0, H, fromZone)
			from, fromZone = mazeLine(k - 1), z
		else
			fromZone = fromZone or z
		end
	end
	piece(from, half, 0, H, fromZone or "Intact")
end

-- age and damage on one face of a wall, in the zone's own way: soot and damp stains, rust,
-- bricks fallen at the foot, and a little grit
local CHIP = Color3.fromRGB(30, 30, 32)
local function weatherWall(m, p, C, zone)
	local look = MAZE_ZONE_LOOKS[zone] or MAZE_ZONE_LOOKS.Intact
	local brick = look.material == Enum.Material.Brick
	local alongX = p.Size.X > p.Size.Z
	local len = alongX and p.Size.X or p.Size.Z
	for _ = 1, rng:NextInteger(0, math.round(MAZE_DAMAGE * 2 * look.damage)) do
		local side = rng:NextNumber() < 0.5 and 1 or -1
		local n = alongX and Vector3.new(0, 0, side) or Vector3.new(side, 0, 0)
		local a = alongX and Vector3.new(1, 0, 0) or Vector3.new(0, 0, 1)
		local depth = (alongX and p.Size.Z or p.Size.X) / 2
		local at = Vector3.new(p.Position.X, C.Y, p.Position.Z) + a * R(-len / 2 + 1.2, len / 2 - 1.2) + n * depth
		local y = R(0.8, H - 2)
		local cf = CFrame.lookAt(at + up(y) + n * 0.03, at + up(y) + n)
		local kind = rng:NextNumber()
		if zone == "Damp" and kind < 0.55 then
			kind = 0.9 -- (the damp stretches are mostly wet stains)
		end
		-- (no flat plates stuck on the brick for holes or cracks: they never lined up with the brick
		-- texture and looked pasted on, so the damage is soft stains plus bricks fallen at the foot)
		if brick and kind < 0.35 then
			-- a fallen brick at the foot of the wall, with a smear of grime above it
			local w, h = R(1.4, 2.4), R(0.6, 0.9)
			local foot = at + n * R(0.8, 2.2) + a * R(-1.5, 1.5)
			deco(m, "FallenBrick", Vector3.new(w * 0.8, h * 0.9, 0.9), CFrame.new(foot + up(h * 0.4)) * CFrame.Angles(R(-0.3, 0.3), R(0, 6.28), R(-0.3, 0.3)), look.wall[2], Enum.Material.Brick)
			local sy = R(1, 4)
			stain(m, "DarkPatch", Vector3.new(R(2, 4), R(2, 3.5), 0.05), CFrame.lookAt(at + up(sy) + n * 0.03, at + up(sy) + n), Color3.fromRGB(12, 11, 10), 0.4)
		elseif kind < 0.78 then
			-- a soft dark patch soaked into the brick (soot, old water)
			stain(m, "DarkPatch", Vector3.new(R(3, 7), R(3, 6), 0.05), cf, Color3.fromRGB(12, 11, 10), 0.3)
		else
			-- damp (or rust, in the service stretch) running down from a seam
			local rust = zone == "Concrete" and rng:NextNumber() < 0.5
			local col = rust and Color3.fromRGB(46, 26, 14) or (zone == "Damp" and Color3.fromRGB(10, 18, 10)) or Color3.fromRGB(16, 18, 16)
			stain(m, rust and "Rust" or "Damp", Vector3.new(R(2, 4), R(4, 9), 0.05), CFrame.lookAt(at + up(y) + n * 0.04, at + up(y) + n), col, 0.35)
		end
	end
	-- loose grit along the foot of the wall
	if rng:NextNumber() < math.min(0.4 * look.damage, 0.6) then
		local side = rng:NextNumber() < 0.5 and 1 or -1
		local n = alongX and Vector3.new(0, 0, side) or Vector3.new(side, 0, 0)
		local a = alongX and Vector3.new(1, 0, 0) or Vector3.new(0, 0, 1)
		local depth = (alongX and p.Size.Z or p.Size.X) / 2
		local foot = Vector3.new(p.Position.X, C.Y, p.Position.Z) + n * (depth + 0.6) + a * R(-len / 2 + 1, len / 2 - 1)
		for _ = 1, rng:NextInteger(2, 3) do
			local s = R(0.3, 0.8)
			deco(m, "Grit", Vector3.new(s, s * 0.6, s), CFrame.new(foot + a * R(-1.5, 1.5) + n * R(-0.3, 0.8) + up(s * 0.3)) * CFrame.Angles(R(0, 3), R(0, 6), R(0, 3)), look.wall[2], Enum.Material.Slate)
		end
	end
end

-- the landmarks in the chambers: each chamber gets a different one, so players can tell where they are
local SCRATCH = Color3.fromRGB(128, 126, 122) -- pale scratches in the dark stone
local MAZE_LANDMARKS = {
	-- a dry well, with a broken winch over it
	function(m, P)
		local ring = mk(m, "WellRing", Vector3.new(3, 8, 8), CFrame.new(P + up(1.5)) * CFrame.Angles(0, 0, math.rad(90)), MAZE_STONE_DARK, Enum.Material.Brick, {
			Shape = Enum.PartType.Cylinder,
		})
		surface(ring, MAZE_VARIANT)
		deco(m, "WellDark", Vector3.new(0.1, 6.6, 6.6), CFrame.new(P + up(3.02)) * CFrame.Angles(0, 0, math.rad(90)), Color3.new(0, 0, 0), Enum.Material.SmoothPlastic, {
			Shape = Enum.PartType.Cylinder,
		})
		local yaw = CFrame.Angles(0, R(0, 6.28), 0)
		for _, x in ipairs({ -3.6, 3.6 }) do
			mk(m, "WellPost", Vector3.new(0.6, 7, 0.6), CFrame.new(P) * yaw * CFrame.new(x, 3.5, 0), WOOD, Enum.Material.Wood)
		end
		mk(m, "WellBeam", Vector3.new(7.8, 0.6, 0.6), CFrame.new(P) * yaw * CFrame.new(0, 6.8, 0) * CFrame.Angles(0, 0, math.rad(4)), WOOD, Enum.Material.Wood)
		deco(m, "WellRope", Vector3.new(0.12, 4.5, 0.12), CFrame.new(P) * yaw * CFrame.new(0.4, 4.4, 0), Color3.fromRGB(70, 58, 40), Enum.Material.Fabric)
	end,
	-- a fallen column: its stump still standing, the drums lying where they rolled
	function(m, P)
		local yaw = R(0, 6.28)
		local base = CFrame.new(P) * CFrame.Angles(0, yaw, 0)
		mk(m, "ColumnBase", Vector3.new(5.6, 1.2, 5.6), base * CFrame.new(0, 0.6, 0), MAZE_STONE_DARK, Enum.Material.Slate)
		mk(m, "ColumnStump", Vector3.new(4.2, 4, 4), base * CFrame.new(0, 3.2, 0) * CFrame.Angles(0, 0, math.rad(90)), MAZE_STONE, Enum.Material.Slate, {
			Shape = Enum.PartType.Cylinder,
		})
		for n, d in ipairs({ 4.4, 7.6 }) do
			mk(m, "ColumnDrum", Vector3.new(3.8, 3.6, 3.6), base * CFrame.new(d, 1.8, (n - 1.5) * 1.4) * CFrame.Angles(0, R(-0.4, 0.4), 0), MAZE_STONE:Lerp(MAZE_STONE_DARK, R(0, 0.5)), Enum.Material.Slate, {
				Shape = Enum.PartType.Cylinder,
			})
		end
		mk(m, "ColumnCapital", Vector3.new(4.4, 1.6, 4.4), base * CFrame.new(-4, 1.6, 3.4) * CFrame.Angles(R(-0.5, 0.5), R(0, 3), math.rad(70)), MAZE_STONE_DARK, Enum.Material.Slate)
	end,
	-- a stone urn on a plinth
	function(m, P)
		mk(m, "Plinth", Vector3.new(4.6, 3, 4.6), CFrame.new(P + up(1.5)) * CFrame.Angles(0, R(0, 6.28), 0), MAZE_STONE_DARK, Enum.Material.Slate)
		if not floorProp(m, "StoneUrn", P + up(3), CFrame.Angles(0, R(0, 6.28), 0), 3.6, true) then
			mk(m, "Urn", Vector3.new(3.2, 2.8, 2.8), CFrame.new(P + up(4.6)) * CFrame.Angles(0, 0, math.rad(90)), MAZE_STONE, Enum.Material.Slate, {
				Shape = Enum.PartType.Cylinder,
			})
			mk(m, "UrnLip", Vector3.new(0.6, 3.4, 3.4), CFrame.new(P + up(6.2)) * CFrame.Angles(0, 0, math.rad(90)), MAZE_STONE_DARK, Enum.Material.Slate, {
				Shape = Enum.PartType.Cylinder,
			})
		end
	end,
}

-- the big halls (3 x 3 corridors, P = the middle). Anything solid stands on the grid points
-- between corridor centres, so the middle of every corridor cell stays clear (the Mimic walks to those).
local MAZE_HALL_LANDMARKS = {
	-- a pillared crypt: four thick brick pillars round an old iron drain grate, candles at their feet
	function(m, P)
		local o = MAZE_PITCH / 2
		local corners = shuffled({ { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } })
		for n, c in ipairs(corners) do
			local at = P + Vector3.new(c[1] * o, 0, c[2] * o)
			surface(mk(m, "HallPillar", Vector3.new(3.2, H, 3.2), CFrame.new(at + up(H / 2)), MAZE_STONE_DARK, Enum.Material.Brick), MAZE_VARIANT)
			deco(m, "PillarFoot", Vector3.new(4.2, 1, 4.2), CFrame.new(at + up(0.5)), MAZE_STONE_DARK, Enum.Material.Slate)
			deco(m, "PillarHead", Vector3.new(4.2, 1.2, 4.2), CFrame.new(at + up(H - 0.6)), MAZE_STONE_DARK, Enum.Material.Slate)
			if n <= 2 then
				candle(m, at - Vector3.new(c[1], 0, c[2]) * 2.6, R(0.5, 1), 0.4)
			end
		end
		deco(m, "DrainDark", Vector3.new(4.4, 0.06, 4.4), CFrame.new(P + up(0.25)), Color3.new(0, 0, 0), Enum.Material.SmoothPlastic)
		for k = -2, 2 do
			deco(m, "DrainBar", Vector3.new(0.3, 0.2, 4.8), CFrame.new(P + Vector3.new(k * 0.95, 0.32, 0)), IRON, Enum.Material.Metal)
		end
	end,
	-- a cave-in: part of the roof has come down in a heap of broken stone, a steel girder snapped
	-- across it, and a bulb still (just) burning over it
	function(m, P)
		local g = P + Vector3.new(rng:NextNumber() < 0.5 and -1 or 1, 0, rng:NextNumber() < 0.5 and -1 or 1) * (MAZE_PITCH / 2)
		for _ = 1, 4 do
			local s = R(2.4, 3.8)
			mk(m, "FallenSlab", Vector3.new(s * R(1, 1.4), s * 0.55, s), CFrame.new(g + Vector3.new(R(-1.6, 1.6), s * 0.2, R(-1.6, 1.6))) * CFrame.Angles(R(-0.25, 0.25), R(0, 6.28), R(-0.25, 0.25)), MAZE_STONE:Lerp(MAZE_STONE_DARK, R(0.2, 0.8)), Enum.Material.Slate)
		end
		for _ = 1, 8 do
			local s = R(0.6, 1.5)
			deco(m, "Rubble", Vector3.new(s * R(1, 1.6), s * 0.6, s), CFrame.new(g + Vector3.new(R(-6, 6), s * 0.25, R(-6, 6))) * CFrame.Angles(R(-0.3, 0.3), R(0, 6.28), R(-0.3, 0.3)), MAZE_STONE_DARK, Enum.Material.Slate)
		end
		deco(m, "RoofHole", Vector3.new(7, 0.1, 6), CFrame.new(g + up(H - 0.06)) * CFrame.Angles(0, R(0, 6.28), 0), Color3.new(0, 0, 0), Enum.Material.SmoothPlastic)
		deco(m, "FallenGirder", Vector3.new(1, 1.4, 12), CFrame.new(g + up(3.6)) * CFrame.Angles(0, R(0, 6.28), 0) * CFrame.Angles(math.rad(20), 0, 0), IRON, Enum.Material.Metal)
		floorStain(m, g, 12, Color3.fromRGB(14, 12, 10), 0.25)
		mazeLamp(m, g + (P - g) * 0.4 + up(H), R(5, 7), MAZE_ZONE_LOOKS.Cracked.lamp, true)
	end,
}

-- builds the maze. gaps = { [side] = { [slot] = doorway height } }, doors = the cells just inside
-- them (way in first). Returns the layout (carveMaze).
-- (it yields now and then: the model isn't in the world yet, so nothing sees it half-built)
local function buildMaze(m, C, gaps, doors)
	local G = MAZE_G
	mk(m, "Floor", Vector3.new(MAZE_OUTER, 2, MAZE_OUTER), CFrame.new(C + up(-1)), MAZE_FLOOR, Enum.Material.Slate)
	mk(m, "Ceiling", Vector3.new(MAZE_OUTER, 2, MAZE_OUTER), CFrame.new(C + up(H + 1)), Color3.fromRGB(34, 34, 36), Enum.Material.Slate)

	local zone = mazeZones(doors)
	local function zoneAt(i, j)
		return zone[math.clamp(i, 1, G)][math.clamp(j, 1, G)]
	end

	-- outer walls (no corner posts: the north and south walls run the full width and close the corners)
	for s = 0, 3 do
		mazeShellSide(m, C, s, gaps[s] or {}, zoneAt)
	end

	-- inner walls. Runs along X own the grid points they pass; runs along Z stop at those (and
	-- split there), so no two walls ever overlap and every corner is closed. A run also splits
	-- where it passes into another zone; the two pieces then butt up end to end.
	local layout = carveMaze(doors, zone)
	local vWall, hWall, dead = layout.vWall, layout.hWall, layout.dead
	local owned = {}
	local function key(x, z)
		return x * 1000 + z
	end
	local walls = {}
	local MT = MAZE_WALL_T
	for j = 1, G - 1 do
		local i = 1
		while i <= G do
			if hWall[i][j] then
				local i0, z = i, zone[i][j]
				while i + 1 <= G and hWall[i + 1][j] and zone[i + 1][j] == z do
					i += 1
				end
				for v = i0 - 1, i do
					owned[key(v, j)] = true
				end
				local x0 = (i0 > 1 and hWall[i0 - 1][j]) and mazeLine(i0 - 1) or math.max(-MAZE_HALF, mazeLine(i0 - 1) - MT / 2)
				local x1 = (i < G and hWall[i + 1][j]) and mazeLine(i) or math.min(MAZE_HALF, mazeLine(i) + MT / 2)
				table.insert(walls, { p = mazeWall(m, "MazeWall", Vector3.new(x1 - x0, H, MT), CFrame.new(C + Vector3.new((x0 + x1) / 2, H / 2, mazeLine(j))), z), zone = z })
			end
			i += 1
		end
	end
	for i = 1, G - 1 do
		local j = 1
		while j <= G do
			if vWall[i][j] then
				local j0, z = j, zone[i][j]
				while j + 1 <= G and vWall[i][j + 1] and not owned[key(i, j)] and zone[i][j + 1] == z do
					j += 1
				end
				local a, b = j0 - 1, j
				local z0, z1
				if a == 0 then
					z0 = -MAZE_HALF
				elseif owned[key(i, a)] then
					z0 = mazeLine(a) + MT / 2
				elseif vWall[i][a] then
					z0 = mazeLine(a) -- (butts onto the run before it)
				else
					z0 = mazeLine(a) - MT / 2
				end
				if b == G then
					z1 = MAZE_HALF
				elseif owned[key(i, b)] then
					z1 = mazeLine(b) - MT / 2
				elseif vWall[i][b + 1] then
					z1 = mazeLine(b)
				else
					z1 = mazeLine(b) + MT / 2
				end
				table.insert(walls, { p = mazeWall(m, "MazeWall", Vector3.new(MT, H, z1 - z0), CFrame.new(C + Vector3.new(mazeLine(i), H / 2, (z0 + z1) / 2)), z), zone = z })
			end
			j += 1
		end
	end
	for n, w in ipairs(walls) do
		weatherWall(m, w.p, C, w.zone)
		if n % 60 == 0 then
			task.wait()
		end
	end

	-- each zone's own floor, laid over the old cobbles (merged into as few rectangles as it can)
	local function floorRect(r)
		local fl = MAZE_ZONE_LOOKS[r.z].floor
		if fl then
			local x0, x1, z0, z1 = mazeLine(r.i0 - 1), mazeLine(r.i1), mazeLine(r.j0 - 1), mazeLine(r.j1)
			deco(m, "ZoneFloor", Vector3.new(x1 - x0, 0.1, z1 - z0), CFrame.new(C + Vector3.new((x0 + x1) / 2, 0.05, (z0 + z1) / 2)), fl[1], fl[2], {
				Reflectance = fl[3],
			})
		end
	end
	local active = {}
	for j = 1, G do
		local now, i = {}, 1
		while i <= G do
			local z, i0 = zone[i][j], i
			while i + 1 <= G and zone[i + 1][j] == z do
				i += 1
			end
			local k = i0 .. ":" .. i .. ":" .. z
			if active[k] then
				active[k].j1 = j
				now[k], active[k] = active[k], nil
			else
				now[k] = { i0 = i0, i1 = i, j0 = j, j1 = j, z = z }
			end
			i += 1
		end
		for _, r in pairs(active) do
			floorRect(r)
		end
		active = now
	end
	for _, r in pairs(active) do
		floorRect(r)
	end

	-- is side (di, dj) of cell (i, j) walled? (the outer wall counts, unless there's a doorway in it)
	local function closed(i, j, di, dj)
		local ni, nj = i + di, j + dj
		if ni < 1 or ni > G or nj < 1 or nj > G then
			local s = (dj == -1 and 0) or (di == 1 and 1) or (dj == 1 and 2) or 3
			local slot = (s % 2 == 0) and i or j
			return not (gaps[s] and gaps[s][slot])
		end
		if di ~= 0 then
			return vWall[math.min(i, ni)][j]
		end
		return hWall[i][math.min(j, nj)]
	end

	-- every cell people can walk in (cells walled off by carveMaze are left out), and by zone
	local live, byZone = {}, {}
	for i = 1, G do
		for j = 1, G do
			if not dead[i][j] then
				table.insert(live, { i, j })
				byZone[zone[i][j]] = byZone[zone[i][j]] or {}
				table.insert(byZone[zone[i][j]], { i, j })
			end
		end
	end
	local function cellMid(c)
		return C + Vector3.new(slotCentre(c[1]), 0, slotCentre(c[2]))
	end
	-- live cells in any of the given zones, shuffled
	local function cellsIn(kinds)
		local list = {}
		for _, k in ipairs(kinds) do
			for _, c in ipairs(byZone[k] or {}) do
				table.insert(list, c)
			end
		end
		return shuffled(list)
	end

	-- dead ends (three walls round a cell): a few get a guttering candle (never in the dark zones)
	local deadEnds = {}
	for _, c in ipairs(live) do
		local i, j = c[1], c[2]
		local n, back = 0, nil
		for _, dd in ipairs(MAZE_STEPS) do
			if closed(i, j, dd[1], dd[2]) then
				n += 1
			else
				back = dd -- the open side
			end
		end
		if n == 3 and back and not MAZE_ZONE_LOOKS[zone[i][j]].dark then
			table.insert(deadEnds, { i = i, j = j, open = Vector3.new(back[1], 0, back[2]) })
		end
	end
	for c = 1, math.min(MAZE_CANDLES * MAZE_SIZE * MAZE_SIZE, #deadEnds) do
		if rng:NextNumber() < MAZE_CANDLE_CHANCE then
			local de = table.remove(deadEnds, rng:NextInteger(1, #deadEnds))
			local mid = C + Vector3.new(slotCentre(de.i), 0, slotCentre(de.j))
			local pos = mid - de.open * (MAZE_PITCH / 2 - MT / 2 - 1.2) + Vector3.new(de.open.Z, 0, de.open.X) * R(-2, 2)
			candle(m, pos, R(0.6, 1.4), 0.45)
			if c % 3 == 1 then
				candle(m, pos + Vector3.new(R(-1, 1), 0, R(-1, 1)) * 0.9, R(0.3, 0.7), 0.3)
			end
		end
	end

	-- bare bulbs on cables, in the zones that have them, spread out (most of them flicker)
	local lamps = {}
	for _, c in ipairs(cellsIn({ "Cracked", "Concrete" })) do
		if #lamps >= MAZE_LAMPS then
			break
		end
		local mid = cellMid(c)
		local ok = true
		for _, q in ipairs(lamps) do
			if (q - mid).Magnitude < MAZE_PITCH * 3 then
				ok = false
			end
		end
		if ok then
			table.insert(lamps, mid)
			mazeLamp(m, mid + Vector3.new(R(-2, 2), H, R(-2, 2)), R(4, 8), MAZE_ZONE_LOOKS[zone[c[1]][c[2]]].lamp, rng:NextNumber() < MAZE_LAMP_FLICKER)
		end
	end

	-- pipes along the top of some walls (not in the old intact stone), dripping in the damp
	local pipeWalls = {}
	for _, w in ipairs(walls) do
		if w.zone ~= "Intact" and math.max(w.p.Size.X, w.p.Size.Z) >= MAZE_PITCH * 1.5 then
			table.insert(pipeWalls, w)
		end
	end
	pipeWalls = shuffled(pipeWalls)
	for n = 1, math.min(MAZE_PIPES, #pipeWalls) do
		local w = pipeWalls[n]
		local p = w.p
		local alongX = p.Size.X > p.Size.Z
		local len = math.max(p.Size.X, p.Size.Z) - 1
		local side = rng:NextNumber() < 0.5 and 1 or -1
		local nrm = alongX and Vector3.new(0, 0, side) or Vector3.new(side, 0, 0)
		local along = alongX and Vector3.new(1, 0, 0) or Vector3.new(0, 0, 1)
		local depth = math.min(p.Size.X, p.Size.Z) / 2
		local rot = alongX and CFrame.new() or CFrame.Angles(0, math.rad(90), 0)
		local y = H - R(2.5, 5)
		local r = R(0.7, 1.2)
		local col = w.zone == "Concrete" and Color3.fromRGB(60, 62, 60) or RUST
		local base = Vector3.new(p.Position.X, C.Y, p.Position.Z) + nrm * (depth + r / 2 + 0.25)
		deco(m, "Pipe", Vector3.new(len, r, r), CFrame.new(base + up(y)) * rot, col, Enum.Material.Metal, { Shape = Enum.PartType.Cylinder })
		for _, k in ipairs({ -0.35, 0.35 }) do
			deco(m, "PipeBracket", Vector3.new(0.3, r + 0.4, r / 2 + 0.5), CFrame.new(base + along * (k * len) + up(y) - nrm * (r / 4)) * rot, IRON, Enum.Material.Metal)
		end
		if rng:NextNumber() < 0.45 then
			local r2 = r * 0.5
			deco(m, "Pipe", Vector3.new(len, r2, r2), CFrame.new(base + up(y - r / 2 - r2 / 2 - 0.4) - nrm * ((r - r2) / 2)) * rot, col:Lerp(CHIP, 0.3), Enum.Material.Metal, { Shape = Enum.PartType.Cylinder })
		end
		if w.zone == "Damp" then
			-- water has run down the wall under a leaking joint
			local at = base - nrm * (r / 2 + 0.2) + along * R(-len / 3, len / 3)
			stain(m, "Damp", Vector3.new(R(1.5, 3), y - 1, 0.05), CFrame.lookAt(at + up(y / 2), at + up(y / 2) + nrm), Color3.fromRGB(10, 16, 10), 0.3)
		end
	end

	-- cables slung along the walls between staples, sagging (bare concrete and cracked stretches)
	local cableWalls = {}
	for _, w in ipairs(walls) do
		if (w.zone == "Concrete" or w.zone == "Cracked") and math.max(w.p.Size.X, w.p.Size.Z) >= MAZE_PITCH then
			table.insert(cableWalls, w)
		end
	end
	cableWalls = shuffled(cableWalls)
	for n = 1, math.min(MAZE_CABLES, #cableWalls) do
		local p = cableWalls[n].p
		local alongX = p.Size.X > p.Size.Z
		local len = math.max(p.Size.X, p.Size.Z) - 2
		local side = rng:NextNumber() < 0.5 and 1 or -1
		local nrm = alongX and Vector3.new(0, 0, side) or Vector3.new(side, 0, 0)
		local along = alongX and Vector3.new(1, 0, 0) or Vector3.new(0, 0, 1)
		local base = Vector3.new(p.Position.X, C.Y, p.Position.Z) + nrm * (math.min(p.Size.X, p.Size.Z) / 2 + 0.15) + up(H - R(1.5, 3))
		local spans = math.max(1, math.floor(len / 9))
		for k = 0, spans - 1 do
			local a = base + along * (-len / 2 + k * len / spans)
			local b = base + along * (-len / 2 + (k + 1) * len / spans)
			local mid = (a + b) / 2 - up(R(0.6, 1.4))
			mazeRod(m, "Cable", a, mid, 0.14, CABLE, Enum.Material.Plastic)
			mazeRod(m, "Cable", mid, b, 0.14, CABLE, Enum.Material.Plastic)
		end
	end

	-- shoring: timber (or steel, in the concrete) frames propping straight stretches of corridor.
	-- The posts stand against the walls and don't block anyone (nothing to snag on).
	local placedBeams = 0
	for _, c in ipairs(cellsIn({ "Cracked", "Concrete" })) do
		if placedBeams >= MAZE_BEAMS then
			break
		end
		local i, j = c[1], c[2]
		local acrossX = closed(i, j, 1, 0) and closed(i, j, -1, 0) and not closed(i, j, 0, 1) and not closed(i, j, 0, -1)
		local acrossZ = closed(i, j, 0, 1) and closed(i, j, 0, -1) and not closed(i, j, 1, 0) and not closed(i, j, -1, 0)
		if acrossX or acrossZ then
			placedBeams += 1
			local steel = zone[i][j] == "Concrete"
			local col, mat = steel and IRON or Color3.fromRGB(58, 40, 24), steel and Enum.Material.Metal or Enum.Material.Wood
			local across = acrossX and Vector3.new(1, 0, 0) or Vector3.new(0, 0, 1)
			local half = MAZE_PITCH / 2 - MT / 2
			local mid = cellMid(c)
			for _, sgn in ipairs({ -1, 1 }) do
				deco(m, "ShoringPost", Vector3.new(0.9, H - 1.6, 0.9), CFrame.new(mid + across * sgn * (half - 0.45) + up((H - 1.6) / 2)), col, mat)
			end
			deco(m, "ShoringBeam", acrossX and Vector3.new(2 * half, 1, 1) or Vector3.new(1, 1, 2 * half), CFrame.new(mid + up(H - 1.1)), col, mat)
		end
	end

	-- puddles on the damp floors (and the odd one under the concrete's pipes)
	local wet = cellsIn({ "Damp", "Damp", "Concrete" })
	for n = 1, math.min(MAZE_PUDDLES, #wet) do
		local d = R(3, 7)
		deco(m, "Puddle", Vector3.new(0.06, d, d * R(0.5, 0.9)), CFrame.new(cellMid(wet[n]) + Vector3.new(R(-3, 3), 0.13, R(-3, 3))) * CFrame.Angles(0, R(0, 6.28), math.rad(90)), Color3.fromRGB(12, 14, 14), Enum.Material.SmoothPlastic, {
			Shape = Enum.PartType.Cylinder,
			Reflectance = 0.3,
			Transparency = 0.1,
		})
	end

	-- dark patches soaked into the floors, anywhere
	for _ = 1, MAZE_FLOOR_STAINS do
		local c = live[rng:NextInteger(1, #live)]
		floorStain(m, cellMid(c) + Vector3.new(R(-3, 3), 0, R(-3, 3)), R(4, 9), Color3.fromRGB(10, 9, 8), R(0.2, 0.45))
	end

	-- loose stones scattered down the corridors (mostly where it's falling apart)
	for _ = 1, math.floor(rng:NextInteger(4, 9) * MAZE_SIZE * MAZE_SIZE) do
		local c = live[rng:NextInteger(1, #live)]
		if zone[c[1]][c[2]] == "Cracked" or rng:NextNumber() < 0.5 then
			local mid = cellMid(c)
			local sz = R(0.6, 1.6)
			deco(m, "Rubble", Vector3.new(sz * R(1, 1.6), sz * 0.6, sz), CFrame.new(mid + Vector3.new(R(-3, 3), sz * 0.25, R(-3, 3))) * CFrame.Angles(R(-0.3, 0.3), R(0, 6.28), R(-0.3, 0.3)), MAZE_STONE_DARK, Enum.Material.Slate)
		end
	end

	-- LANDMARKS: the halls and chambers each get their own centrepiece (chambers also one low
	-- candle you can spot down the corridors); the plain open areas are left bare
	local small, big = shuffled({ 1, 2, 3 }), shuffled({ 1, 2 })
	local nSmall, nBig = 0, 0
	for _, b in ipairs(layout.blocks) do
		local x0, x1 = mazeLine(b.i - 1), mazeLine(b.i + b.s - 1)
		local z0, z1 = mazeLine(b.j - 1), mazeLine(b.j + b.s - 1)
		local P = C + Vector3.new((x0 + x1) / 2, 0, (z0 + z1) / 2)
		if b.kind == "chamber" then
			nSmall += 1
			deco(m, "ChamberFlags", Vector3.new(MAZE_PITCH * 2 - MT - 1, 0.12, MAZE_PITCH * 2 - MT - 1), CFrame.new(P + up(0.16)), Color3.fromRGB(44, 44, 46), Enum.Material.Slate)
			MAZE_LANDMARKS[small[(nSmall - 1) % #small + 1]](m, P)
			local corner = Vector3.new(rng:NextNumber() < 0.5 and -1 or 1, 0, rng:NextNumber() < 0.5 and -1 or 1)
			candle(m, P + corner * (MAZE_PITCH - MT / 2 - 1.5), R(0.5, 0.9), 0.4)
		elseif b.kind == "hall" then
			nBig += 1
			deco(m, "ChamberFlags", Vector3.new(MAZE_PITCH * 3 - MT - 1, 0.12, MAZE_PITCH * 3 - MT - 1), CFrame.new(P + up(0.16)), Color3.fromRGB(42, 42, 44), Enum.Material.Slate)
			MAZE_HALL_LANDMARKS[big[(nBig - 1) % #big + 1]](m, P)
		else
			floorStain(m, P, R(8, 12), Color3.fromRGB(10, 9, 8), 0.35)
		end
	end
	print(("[Tomb] Stone Maze: way through %d corridors (longest straight %d), %d halls, %d chambers, %d open areas, drawn in %d tries, %d parts"):format(
		layout.len, layout.straight, nBig, nSmall, #layout.blocks - nBig - nSmall, layout.tries or 1, #m:GetDescendants()))

	-- the face of the wall on side `d` of cell (i, j) (inner walls are thinner than the outer ones)
	local function wallFace(i, j, d)
		local ni, nj = i + d[1], j + d[2]
		local outer = ni < 1 or ni > G or nj < 1 or nj > G
		local n = Vector3.new(d[1], 0, d[2])
		return C + Vector3.new(slotCentre(i), 0, slotCentre(j)) + n * (MAZE_PITCH / 2 - (outer and 0 or MT / 2)), n
	end

	-- tally marks scratched into the stone by someone who was lost in here (four strokes and one across)
	local marked = 0
	for _ = 1, 60 do
		if marked >= MAZE_MARKS then
			break
		end
		local c = live[rng:NextInteger(1, #live)]
		local d = MAZE_STEPS[rng:NextInteger(1, 4)]
		if closed(c[1], c[2], d[1], d[2]) then
			marked += 1
			local face, n = wallFace(c[1], c[2], d)
			local along = Vector3.new(n.Z, 0, n.X)
			local at = face - n * 0.03 + along * R(-2.5, 2.5) + up(R(4.2, 5.4))
			local look = CFrame.lookAt(at, at - n)
			for k = 1, rng:NextInteger(3, 4) do
				deco(m, "Tally", Vector3.new(0.12, 1.5, 0.05), look * CFrame.new((k - 2.5) * 0.42, R(-0.08, 0.08), 0) * CFrame.Angles(0, 0, R(-0.08, 0.08)), SCRATCH, Enum.Material.Slate)
			end
			deco(m, "Tally", Vector3.new(0.12, 2.1, 0.05), look * CFrame.Angles(0, 0, math.rad(62)), SCRATCH, Enum.Material.Slate)
		end
	end

	-- rusted chains hanging down over a few corridors (well above head height)
	for _ = 1, MAZE_CHAINS do
		local c = live[rng:NextInteger(1, #live)]
		local top = C + Vector3.new(slotCentre(c[1]) + R(-2, 2), H, slotCentre(c[2]) + R(-2, 2))
		local links = rng:NextInteger(10, 15)
		for k = 1, links do
			deco(m, "ChainLink", Vector3.new(0.18, 0.95, 0.5), CFrame.new(top - up(k * 0.8)) * CFrame.Angles(0, (k % 2) * math.rad(90), 0), IRON, Enum.Material.Metal)
		end
		deco(m, "ChainHook", Vector3.new(0.2, 1.1, 0.8), CFrame.new(top - up(links * 0.8 + 0.9)) * CFrame.Angles(0, 0, math.rad(25)), IRON, Enum.Material.Metal)
	end

	-- where people can walk, for the monsters: G x G characters, "1" = open, "0" = walled off
	local open = table.create(G * G)
	for j = 1, G do
		for i = 1, G do
			open[(j - 1) * G + i] = dead[i][j] and "0" or "1"
		end
	end
	m:SetAttribute("MazeOpen", table.concat(open))
	m:SetAttribute("MazeCells", G)
	m:SetAttribute("MazePitch", MAZE_PITCH)
	return layout
end

-- the middle of the corridor cell just inside doorway `slot` on side `s`
local function mazeDoorCell(C, s, slot)
	return C + DIRS[s] * (MAZE_HALF - MAZE_PITCH / 2) + tangentOf(s) * slotCentre(slot)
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

--// RECOVERY CHUTES AND BONE WALLS ------------------------------
local nextChute = QuotaConfig.SELL_EVERY
local lastNest = -math.huge

-- LE DORMEUR'S BONE WALL: a wall of stacked bone ends on one side wall of the room (not a doorway),
-- grave goods lying at its foot. DormeurAI finds it by its tag and does the rest.
local NEST_W, NEST_H = 24, 15
local function buildNest(room, idx, entrance, exit, open)
	local sides = {}
	for s = 0, 3 do
		if s ~= entrance and s ~= exit and not (open and open[s]) and not (room.alcove and -room.alcove.LookVector:Dot(DIRS[s]) < -0.9) then
			table.insert(sides, s)
		end
	end
	if #sides == 0 then
		return false
	end
	local side = sides[rng:NextInteger(1, #sides)]
	local front = -DIRS[side] -- (into the room)
	local base = room.C + DIRS[side] * (HALF - 1.9) -- (just proud of the stonework, on the floor)
	local face = CFrame.lookAt(base, base + front)
	local m = Instance.new("Model")
	m.Name = "DormeurNest"
	local deco = { CanCollide = false, CanQuery = false, CanTouch = false }
	mk(m, "Backing", Vector3.new(NEST_W + 2, NEST_H + 1, 2.6), face * CFrame.new(0, NEST_H / 2, 0.4), Color3.fromRGB(34, 26, 20), Enum.Material.Slate, deco)
	local bones = Instance.new("Model")
	bones.Name = "Bones"
	bones.Parent = m
	-- rows of bone ends like stacked logs, every one a little different
	local cols, rows = 12, 8
	for r = 0, rows - 1 do
		for c = 0, cols - 1 do
			local x = -NEST_W / 2 + (c + 0.5 + (r % 2) * 0.5) * (NEST_W / (cols + 0.5))
			local y = 0.9 + r * ((NEST_H - 1.4) / rows)
			local d = rng:NextNumber(1.1, 1.5)
			local tone = rng:NextNumber(0.75, 1)
			local bone = mk(bones, "Bone", Vector3.new(rng:NextNumber(0.9, 1.6), d, d),
				face * CFrame.new(x, y, -rng:NextNumber(0, 0.5)) * CFrame.Angles(0, math.rad(90), 0) * CFrame.Angles(rng:NextNumber(-0.15, 0.15), 0, 0),
				Color3.fromRGB(196 * tone, 182 * tone, 150 * tone), Enum.Material.Limestone, deco)
			bone.Shape = Enum.PartType.Cylinder
		end
	end
	-- where it comes out of (the middle of the wall)
	mk(m, "Hole", Vector3.new(4, 4, 1), face * CFrame.new(0, 3, 0.6), Color3.new(0, 0, 0), Enum.Material.SmoothPlastic,
		{ CanCollide = false, CanQuery = false, CanTouch = false, Transparency = 1 })
	m:SetAttribute("Room", idx)
	m:SetAttribute("Front", front)
	m:SetAttribute("State", "Sleeping")
	CollectionService:AddTag(m, "DormeurNest")
	m.Parent = room.model
	-- the grave goods at its foot
	for _ = 1, rng:NextInteger(QuotaConfig.GRAVE_GOODS[1], QuotaConfig.GRAVE_GOODS[2]) do
		local id = QuotaConfig.pickLoot(rng, "Ancient Jewellery")
		local pos = base + front * rng:NextNumber(2.5, 6) + face.RightVector * rng:NextNumber(-NEST_W / 2 + 2, NEST_W / 2 - 2) + up(0.6)
		LootTools.loot(id, QuotaConfig.valueOf(id, idx), CFrame.new(pos) * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0)).Parent = room.model
	end
	return true
end

-- a recovery chute against a clear side wall of `room` (not a doorway): true if it fitted
local function buildChute(room)
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { room.model }
	for _, s in ipairs(shuffled({ 0, 1, 2, 3 })) do
		if not room.open[s] then
			local tries = (s == room.entranceSide or s == room.exitSide) and { -24, 24 } or { 0, -14, 14, -24, 24 }
			for _, along in ipairs(tries) do
				local pos = room.C + DIRS[s] * (HALF - 4.2) + tangentOf(s) * along
				local blocked = false
				for _, p in ipairs(workspace:GetPartBoundsInBox(CFrame.lookAt(pos, pos - DIRS[s]) * CFrame.new(-0.9, 5, -2), Vector3.new(9.5, 8, 10), params)) do
					if p.CanCollide and p.Transparency < 0.95 then
						blocked = true
						break
					end
				end
				if not blocked then
					ChuteService.build(room.model, CFrame.lookAt(pos, pos - DIRS[s]))
					return true
				end
			end
		end
	end
	return false
end

local function generateNext()
	local prev = rooms[lastIndex]
	local maze = Biomes.isMaze(lastIndex + 1)
	local mansion = Biomes.isMansion(lastIndex + 1)
	local extraction = Biomes.isExtraction(lastIndex + 1)
	local deep = isTunnel(lastIndex + 1)
	if prev and #plan == 0 and not deep and not maze and not mansion and not extraction then
		planStructure(prev)
		-- (a passage run or hall that wouldn't finish before the caves, the maze or the mansion
		-- begin isn't started: its last rooms would be built as brick rooms inside them)
		local last = lastIndex + #plan
		if Biomes.of(last) ~= "Tomb" or isTunnel(last) then
			table.clear(plan)
		end
	end
	local spec = (not mansion and table.remove(plan, 1))
		or (maze and { kind = "maze" })
		or (mansion and { kind = "mansion" })
		or (extraction and { kind = "extraction" })
		or (deep and { kind = "tunnel", straight = rng:NextNumber() < 0.5 })
		or { kind = "normal" }
	local decay = decayAt(lastIndex + 1)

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
		-- the room just before the maze leads north into it, and the maze carries straight on,
		-- so its big footprint lies clear of every room built so far (the path never goes south)
		-- (and a lift's room always runs south to north: in at one end, out at the other)
		if (Biomes.isMaze(lastIndex + 2) or Biomes.isExtraction(lastIndex + 2) or extraction) and not spec.openExit then
			exit = 0
		end
	end
	if prev and prev.nextC then
		C = prev.nextC -- (the room after the maze sits on its way out)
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

	lastIndex += 1
	local typeIdx = -1
	local typeName = (spec.kind == "tunnel" and "Dirt Tunnel") or (spec.kind == "maze" and "Stone Maze") or (spec.kind == "mansion" and "Abandoned Mansion") or (spec.kind == "extraction" and "Extraction Lift") or "Narrow Passage"
	local bigRoom = spec.kind == "maze" or spec.kind == "mansion" or spec.kind == "extraction" -- (built by its own code)
	if spec.kind ~= "passage" and spec.kind ~= "tunnel" and not bigRoom then
		-- (the newer room types only turn up once the place has started falling apart)
		repeat
			typeIdx = rng:NextInteger(1, #ROOM_TYPES)
		until (not prev or typeIdx ~= prev.typeIdx)
			and not (spec.kind == "big" and (typeIdx == 3 or typeIdx == 7 or typeIdx > 10))
			and decay >= (ROOM_TYPES[typeIdx].minDecay or 0)
		typeName = ROOM_TYPES[typeIdx].name
		if spec.kind == "big" then
			typeName = spec.name .. " - " .. typeName
		end
	end

	-- the burial alcove, let into a wall with no doorway: the only place a coffin ever stands (CoffinService)
	local alcove
	if typeIdx > 0 then
		local kindName = ROOM_TYPES[typeIdx].name
		alcove = CatacombKit.pickAlcove(entrance, exit, open, kindName == "Altar Room" or kindName == "Well Room" or kindName == "Bone Chapel")
		if alcove then
			alcove.foot = wallBase(C, alcove.side) * CFrame.new(alcove.along, 0, 0)
			alcove.at = (alcove.foot.Position - C):Dot(tangentOf(alcove.side))
		end
	end

	local model = Instance.new("Model")
	model.Name = "Room_" .. lastIndex
	model:SetAttribute("RoomType", typeName)
	-- Used by the brute script to find a clear spot to appear in
	local safeSide = entrance or ((exit + 2) % 4)
	model:SetAttribute("Center", C)
	model:SetAttribute("SafeSpot", C + DIRS[safeSide] * (HALF * 0.5))
	-- the doorway that leads on (the exit marker points at it)
	model:SetAttribute("ExitPos", C + DIRS[exit] * (CELL / 2 - WALL_T))
	-- in a big hall the exit is just the open seam into the next cell (the exit marker skips past these)
	model:SetAttribute("OpenExit", open[exit] or nil)
	model:SetAttribute("Biome", Biomes.of(lastIndex))

	local mazeInfo
	if spec.kind == "maze" then
		-- the way in: a doorway somewhere along the near wall, lined up with the room before
		local G = MAZE_G
		local inSlot = rng:NextInteger(math.ceil(G * 0.3), math.floor(G * 0.7))
		if prev then
			exit = prev.exitSide
			C = prev.C + DIRS[exit] * (CELL / 2 + MAZE_OUTER / 2) - tangentOf(exit) * slotCentre(inSlot)
		end
		-- the way out: a plain gap in the far wall, well away from the way in (nothing marks it)
		local outSlot
		for _ = 1, 30 do
			outSlot = rng:NextInteger(1, G)
			if math.abs(outSlot - inSlot) >= G * MAZE_EXIT_APART then
				break
			end
		end
		local gaps = { [exit] = { [outSlot] = DH } }
		if entrance then
			gaps[entrance] = { [inSlot] = DH }
		end
		buildMaze(model, C, gaps, entrance and { mazeDoorIJ(entrance, inSlot), mazeDoorIJ(exit, outSlot) } or { mazeDoorIJ(exit, outSlot) })
		model:SetAttribute("Center", C)
		model:SetAttribute("Half", MAZE_OUTER / 2)
		model:SetAttribute("ExitPos", nil) -- (no exit marker in the maze: finding the way out is the point)
		model:SetAttribute("OpenExit", nil)
		-- (where people are put down in here: the corridor just inside the way in)
		local side, slot = entrance or exit, entrance and inSlot or outSlot
		local spot = mazeDoorCell(C, side, slot)
		model:SetAttribute("SafeSpot", spot)
		mazeInfo = {
			half = MAZE_OUTER / 2,
			safe = CFrame.lookAt(spot + up(4), spot + up(4) - DIRS[side]),
			nextC = C + DIRS[exit] * (MAZE_OUTER / 2 + CELL / 2) + tangentOf(exit) * slotCentre(outSlot),
			seal = entrance and {
				size = orient(entrance, MAZE_GAP, DH, WALL_T),
				cf = CFrame.new(C + DIRS[entrance] * (MAZE_OUTER / 2 - WALL_T / 2) + tangentOf(entrance) * slotCentre(inSlot) + up(DH / 2)),
			},
		}
	elseif spec.kind == "mansion" then
		-- the abandoned mansion (MansionBuilder): its way in lines up with the maze's way out (the
		-- gap in the maze's far wall), and it carries straight on in the same direction
		local gapAt = prev and prev.nextC and (prev.nextC - DIRS[prev.exitSide] * (CELL / 2))
		if prev then
			exit = prev.exitSide
		end
		local half = MansionBuilder.SIZE / 2
		C = (gapAt or C) + DIRS[exit] * half
		local info = MansionBuilder.build(model, C, DIRS[exit], (prev and prev.maze) and MAZE_GAP or DW, rng)
		model:SetAttribute("Center", C)
		model:SetAttribute("Half", info.half)
		model:SetAttribute("ExitPos", nil) -- (MansionAI sets it once the seal is broken)
		model:SetAttribute("OpenExit", nil)
		model:SetAttribute("SealedExitPos", info.exitPos)
		model:SetAttribute("SafeSpot", info.safe.Position)
		mazeInfo = { half = info.half, safe = info.safe, nextC = info.nextC, mansionSeal = info.seal }
	elseif spec.kind == "extraction" then
		ElevatorService.build(model, C, lastIndex)
		model:SetAttribute("ExitPos", nil) -- (the way on is through the lift: ElevatorService sets it when the gates open)
		model:SetAttribute("OpenExit", nil)
	elseif spec.kind == "tunnel" then
		mazeInfo = { safe = buildTunnel(model, C, entrance, exit, Biomes.isCaveEnd(lastIndex)) }
	else
		buildShell(model, C, entrance, exit, open, alcove)
	end
	if spec.kind == "tunnel" or bigRoom then
		-- (dug out / built above)
	elseif spec.kind == "passage" then
		buildPassage(model, C, entrance, exit, R(PASSAGE_MIN_WIDTH, PASSAGE_MAX_WIDTH))
		decayRoom(model, C, decay, open, true)
	else
		ROOM_TYPES[typeIdx].build(model, C, { entranceSide = entrance, exitSide = exit })
		addTorches(model, C)
		addSconce(model, C, entrance, exit, open)
		detailRoom(model, C, entrance, exit, typeIdx, open, lastIndex == 1, alcove, decay)
		if spec.moundDir then
			-- middle of the 2x2 block (this cell is its north-west/north-east corner)
			ossuaryMound(model, C + DIRS[2] * (CELL / 2) + DIRS[spec.moundDir] * (CELL / 2))
		end
		decayRoom(model, C, decay, open)
		if alcove then
			-- nothing may stand in the alcove or in front of it
			local KEEP = { Floor = true, Wall = true, CornerPost = true, Ceiling = true, Alcove = true, BoneWallCollider = true, Dust = true }
			local inRoom = OverlapParams.new()
			inRoom.FilterType = Enum.RaycastFilterType.Include
			inRoom.FilterDescendantsInstances = { model }
			model.Parent = container
			for _, p in ipairs(workspace:GetPartBoundsInBox(alcove.foot * CFrame.new(0, 5.2, 3.2), Vector3.new(11.5, 9.5, 11), inRoom)) do
				if not KEEP[p.Name] and not p.Name:find("^Wall") and p.Size.Magnitude < 22 then
					p:Destroy()
				end
			end
		end
	end
	if not spec.openExit and spec.kind ~= "passage" and spec.kind ~= "tunnel" and not bigRoom then -- (no barricades in the tight passages, the caves, the maze or the mansion)
		buildPlanks(model, C, exit)
	end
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
		alcove = alcove and alcove.foot,
		passage = spec.kind == "passage",
		tunnel = spec.kind == "tunnel",
		maze = spec.kind == "maze",
		mansion = spec.kind == "mansion",
		half = mazeInfo and mazeInfo.half, -- (nil = a normal CELL-sized room)
		nextC = mazeInfo and mazeInfo.nextC,
		mazeSafe = mazeInfo and mazeInfo.safe,
		mazeSeal = mazeInfo and mazeInfo.seal,
		mansionSeal = mazeInfo and mazeInfo.mansionSeal,
	}

	-- Stamina syringes turn up at random (not inside the tight passages, the maze or the mansion)
	-- (x the difficulty's resources: DifficultyConfig.lootChance)
	if lastIndex > 1 and spec.kind ~= "passage" and not bigRoom and rng:NextNumber() < Difficulty.lootChance(SYRINGE_CHANCE) then
		spawnSyringe(rooms[lastIndex])
	end

	-- a recovery chute every SELL_EVERY rooms (or the next room with a clear wall), and the locked coffins
	local built = rooms[lastIndex]
	if not bigRoom and spec.kind ~= "passage" and spec.kind ~= "tunnel" then
		if lastIndex >= nextChute and buildChute(built) then
			nextChute = lastIndex + QuotaConfig.SELL_EVERY
			model:SetAttribute("Chute", true)
		end
		local coffin = CoffinService.tryRoom(built, lastIndex)
		if alcove then
			CatacombKit.dressAlcove(model, alcove.foot, coffin ~= nil)
		end
	elseif spec.kind == "extraction" then
		nextChute = lastIndex + QuotaConfig.SELL_EVERY -- (there's one by the lift)
	end
	-- Le Dormeur's bone wall (DormeurAI): only in plain catacomb rooms, never with a chute
	if spec.kind == "normal" and not bigRoom and lastIndex >= QuotaConfig.NEST_FROM and lastIndex - lastNest >= QuotaConfig.NEST_GAP
		and Biomes.allows("Dormeur", lastIndex) and not built.model:GetAttribute("Chute") and rng:NextNumber() < QuotaConfig.NEST_CHANCE then
		if buildNest(built, lastIndex, entrance, exit, open) then
			lastNest = lastIndex
		end
	end
end

-- Blocks the doorway leading back to a room that has been deleted
local function sealEntrance(room)
	if not room or room.sealed or room.entranceSide == nil then
		return
	end
	room.sealed = true
	local s = room.entranceSide
	if room.maze then
		-- the way in gets bricked up
		if room.mazeSeal then
			mazeWall(room.model, "Seal", room.mazeSeal.size, room.mazeSeal.cf)
		end
		return
	end
	if room.mansion then
		-- the smashed-in way from the maze is boarded over
		if room.mansionSeal then
			mk(room.model, "Seal", room.mansionSeal.size, room.mansionSeal.cf, Color3.fromRGB(46, 32, 24), Enum.Material.WoodPlanks)
		end
		return
	end
	if room.openEntrance then
		-- the whole side is open (part of a big room), so close all of it
		local len = (s % 2 == 0) and CELL or (CELL - 2 * WALL_T)
		surface(mk(room.model, "Seal", orient(s, len, H, WALL_T), CFrame.new(room.C + DIRS[s] * (CELL / 2 - WALL_T / 2) + up(H / 2)), STONE, WALL_MATERIAL), WALL_STONE)
		return
	end
	surface(mk(room.model, "Seal", orient(s, DW, DH, WALL_T), CFrame.new(room.C + DIRS[s] * (CELL / 2 - WALL_T / 2) + up(DH / 2)), STONE, WALL_MATERIAL), WALL_STONE)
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
	surface(mk(room.model, "SealWall", orient(s, len, H, WALL_T), CFrame.new(room.C + DIRS[s] * (CELL / 2 - WALL_T / 2) + up(H / 2)), STONE, WALL_MATERIAL), WALL_STONE)
end

-- Removes loose items (dropped axes etc.) lying inside a room about to be deleted
local function clearItemsIn(room)
	for _, item in ipairs(CollectionService:GetTagged(ITEM_TAG)) do
		local handle = item:FindFirstChild("Handle")
		if handle and handle:IsDescendantOf(workspace) and not isHeld(item) then
			local off = handle.Position - room.C
			local half = room.half or CELL / 2
			if math.abs(off.X) <= half and math.abs(off.Z) <= half and off.Y > -20 and off.Y < H + 20 then
				item:Destroy()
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
Lighting.ShadowSoftness = 0.4
Lighting.EnvironmentDiffuseScale = 0.15
Lighting.EnvironmentSpecularScale = 0.04 -- (higher reflects the sky, which makes dark things look grey)
Lighting.ExposureCompensation = 0.6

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
effect("BloomEffect", "TombBloom", { Intensity = 0.3, Size = 24, Threshold = 2 })
-- graded like old film: low saturation, crushed blacks, a sickly tint
effect("ColorCorrectionEffect", "TombGrade", {
	Brightness = -0.02,
	Contrast = 0.12,
	Saturation = -0.2,
	TintColor = Color3.fromRGB(232, 234, 238),
})
-- the far end of a hall goes soft
effect("DepthOfFieldEffect", "TombFocus", { FarIntensity = 0.22, FocusDistance = 18, InFocusRadius = 32, NearIntensity = 0 })

-- Torch flicker runs on each player's screen (SpinetinglerTorchLight), smooth and free of network lag

--// PLAYERS -----------------------------------------------------
for _ = 1, ROOMS_AHEAD + 1 do
	generateNext()
end

-- Any item that already exists gets its pickup prompt
for _, item in ipairs(CollectionService:GetTagged(ITEM_TAG)) do
	task.spawn(setupItem, item)
end

local playerRoom = {}

local lost = {}

local function safeSpot(room)
	if room.mazeSafe then
		return room.mazeSafe
	end
	local side = room.entranceSide or ((room.exitSide + 2) % 4)
	local spot = room.C + DIRS[side] * (HALF * 0.5) + up(4)
	return CFrame.lookAt(spot, spot + DIRS[room.exitSide])
end

local function roomIndexAt(pos)
	for i = firstAlive, lastIndex do
		local r = rooms[i]
		if r then
			local off = pos - r.C
			local half = r.half or CELL / 2
			if math.abs(off.X) <= half and math.abs(off.Z) <= half and off.Y > -8 and off.Y < H + 8 then
				return i
			end
		end
	end
	return nil
end

local function sendToTomb(char, room)
	if not room then
		-- (a team that has ridden a lift can't be reached from behind it: start by its open rear gates)
		for i = lastIndex, firstAlive, -1 do
			local at = rooms[i] and rooms[i].model:GetAttribute("Passed")
			if at then
				char:PivotTo(at)
				return
			end
		end
	end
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
	local reviveAt = plr:GetAttribute("ReviveAt") -- (set by SpinetinglerRevive)
	if typeof(reviveAt) == "Vector3" then
		char:PivotTo(CFrame.new(reviveAt + up(3)))
	else
		sendToTomb(char)
	end

	-- a real death (going down never kills the Humanoid): everything you carried falls where you died,
	-- for a teammate to pick up (QuotaService remembers what was lost, for the MOST GREEDY award)
	local hum = char:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.Died:Connect(function()
			local value = LootTools.carried(plr)
			local at = hrp.Position
			local function drop(container)
				for _, t in ipairs(container and container:GetChildren() or {}) do
					if t:IsA("Tool") and CollectionService:HasTag(t, ITEM_TAG) then
						t.Parent = workspace
						local handle = t:FindFirstChild("Handle")
						if handle then
							handle.CFrame = CFrame.new(at + Vector3.new(rng:NextNumber(-3, 3), 1, rng:NextNumber(-3, 3))) * CFrame.Angles(0, rng:NextNumber(0, 6.28), math.rad(90))
							handle.AssemblyLinearVelocity = Vector3.zero
						end
					end
				end
			end
			drop(char)
			drop(plr:FindFirstChildOfClass("Backpack"))
			QuotaService.note(plr, "death", char:GetAttribute("KilledBy"), playerRoom[plr], value)
		end)
	end

	-- everyone starts with an axe in their inventory (and gets a new one when revived)
	local backpack = plr:FindFirstChildOfClass("Backpack") or plr:WaitForChild("Backpack", 5)
	if backpack and plr.Character == char and not hasAxe(plr) then
		makeAxe(hrp.CFrame).Parent = backpack
	end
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

-- ADMIN: SpinetinglerAdmin (which checks who is asking) calls this to send a player straight to
-- the next stretch of caves, or to room `toRoom` if given (only one not yet deleted behind everyone).
-- The main loop below builds the rooms up to it; then you're put there.
local wantRoom = 0 -- the main loop builds at least this far
local adminTeleport = Instance.new("BindableFunction")
adminTeleport.Name = "AdminTeleportToCave"
adminTeleport.OnInvoke = function(plr, toRoom)
	local char = plr.Character
	if not char or (toRoom and toRoom < firstAlive) then
		return false
	end
	local idx = toRoom or math.max(playerRoom[plr] or firstAlive, firstAlive) + 1
	while not toRoom and not isTunnel(idx) do
		idx += 1
	end
	wantRoom = math.max(wantRoom, idx + 1)
	local t0 = os.clock()
	while not rooms[idx] and os.clock() - t0 < 60 do
		task.wait(0.25)
	end
	local room = rooms[idx]
	if not room or not plr.Character then
		return false
	end
	sendToTomb(plr.Character, room)
	playerRoom[plr] = idx -- (so the loop doesn't send you back before it sees where you are)
	print(("[Tomb] admin: sent %s to room %d"):format(plr.Name, idx))
	return true
end
adminTeleport.Parent = game:GetService("ServerStorage")

-- Main loop: track progress, generate ahead, delete behind
task.spawn(function()
	while true do
		task.wait(0.25)

		local furthest, rearmost = 0, math.huge
		for _, plr in ipairs(Players:GetPlayers()) do
			local char = plr.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			-- (players in the intro cutscene are up on the street on purpose: IntroCutscene sets InIntro)
			if hrp and not plr:GetAttribute("InIntro") then
				local idx = roomIndexAt(hrp.Position)
				if idx then
					playerRoom[plr] = idx
					lost[plr] = 0
					plr:SetAttribute("TombRoom", idx)
					plr:SetAttribute("Biome", Biomes.of(idx))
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
			while lastIndex < math.max(furthest + ROOMS_AHEAD, wantRoom) do
				generateNext()
				if lastIndex > furthest + ROOMS_AHEAD then
					task.wait() -- (an admin jump builds dozens of rooms: one a frame, so the server doesn't freeze)
				end
			end
			wantRoom = 0

			local keepFrom = math.max(1, rearmost - ROOMS_BEHIND)
			while firstAlive < keepFrom do
				local gone = rooms[firstAlive]
				clearItemsIn(gone)
				gone.model:Destroy()
				if gone.tunnel then
					clearTunnel(gone.C)
				end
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