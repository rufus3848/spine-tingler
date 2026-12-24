--[[
	SPINETINGLER - The Paris street above the catacombs (server, builds parts only)
	------------------------------------------------------------
	ModuleScript in ServerScriptService (the game). IntroCutscene calls
	ParisStreetBuilder.build(model, hole, holeHalf, helpers) once Room 1 exists; it builds the street
	at street level around the sewer hole and returns the staging area StagingService uses.

	THE PLACE: a narrow, empty side street far from the centre, 2-3 a.m. Wet cobbles, tall old
	Haussmann buildings (balconies, shutters, mansard roofs, closed shop shutters), a few street lamps
	(one failing, one dead), parked cars, rubbish bags and bins, low fog at both ends. One end is
	closed by building-site hoarding; the other is fenced off ("rue barree") and looks down the street
	to the Eiffel Tower, lit up on the skyline. The open sewer hole is in the middle of the road,
	fenced off with police tape until the team is ready.

	Everything is laid out in "street space": x across the street, z along it, y up, with the middle
	of the hole at (0, 0, 0) on the road surface. The tower is along -z.

	RETURNS (the staging area):
	  spawns     points on the road where players appear (looking down the street at the hole)
	  face       which way they face
	  centre/half the walkable box (anyone outside it is put back)
	  onAllReady()   the tape comes down and the hole glows (StagingService calls it)
	  openForJump()  removes the invisible guard round the hole (IntroCutscene, players are anchored then)
	  prompts    the ProximityPrompts of the expedition kit (class lockers, gear bench, field radio);
	             StagingService connects them
	The street is ModelStreamingMode Persistent (IntroCutscene sets that on the whole model).
]]

local CollectionService = game:GetService("CollectionService")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ClassConfig = require(ReplicatedStorage:WaitForChild("ClassConfig"))
local ModificationConfig = { PATHS = {}, byId = {} } -- (modifications are gone: this old street has an empty gear bench)

--// CONFIG ------------------------------------------------------
local ROAD_HALF = 12 -- half the width of the cobbled road
local FACADE_X = 16.5 -- the building fronts (pavements fill the gap)
local WALK_Z = 56 -- the street is walkable from -WALK_Z to +WALK_Z
local VISTA_Z = 230 -- how far the street carries on (unwalkable) towards the tower
local TOWER_AT = Vector3.new(30, -34, -780) -- the Eiffel Tower's foot, in street space
local TOWER_HEIGHT = 300
local GUARD_HALF = 8.8 -- the invisible fence round the hole (half its width)
local TAPE_HALF = 9.6 -- where the police barriers and tape stand
local SEED = 1789

local STONE = Color3.fromRGB(46, 43, 40)
local COBBLE = Color3.fromRGB(44, 42, 40)
local LIMESTONE = Color3.fromRGB(112, 104, 92) -- Haussmann stone (reads grey-blue at night)
local SLATE_ROOF = Color3.fromRGB(46, 50, 56)
local IRON = Color3.fromRGB(24, 26, 26)
local LAMP_GREEN = Color3.fromRGB(28, 36, 32)
local WARM = Color3.fromRGB(255, 176, 92)
local SODIUM = Color3.fromRGB(255, 150, 60)
local TOWER_GOLD = Color3.fromRGB(214, 128, 52)
--// END CONFIG --------------------------------------------------

local ParisStreetBuilder = {}

function ParisStreetBuilder.build(m, hole, holeHalf, helpers)
	local part, slabWithHole, barrier = helpers.part, helpers.slabWithHole, helpers.barrier
	local rng = Random.new(SEED)
	local origin = CFrame.new(hole)

	-- street space -> world
	local function P(x, y, z)
		return hole + Vector3.new(x, y, z)
	end
	local function C(x, y, z, ry)
		return CFrame.new(P(x, y, z)) * CFrame.Angles(0, ry or 0, 0)
	end
	local function deco(props)
		props = props or {}
		props.CanCollide = false
		props.CanQuery = false
		props.CanTouch = false
		return props
	end

	local folders = {}
	local function folder(name)
		if not folders[name] then
			local f = Instance.new("Folder")
			f.Name = name
			f.Parent = m
			folders[name] = f
		end
		return folders[name]
	end

	--// 1. THE ROAD, THE PAVEMENTS AND THE HOLE ---------------------
	local ground = folder("Ground")
	local zMin, zMax = -VISTA_Z - 20, WALK_Z + 30
	local zMid, zLen = (zMin + zMax) / 2, zMax - zMin
	-- (the road's hole is a little wider than the shaft, so its edges hide inside the brick walls)
	for _, p in ipairs(slabWithHole(ground, "Street", P(0, -1, zMid), 2 * ROAD_HALF + 0.2, zLen, 2, hole.X, hole.Z, holeHalf + 0.3, COBBLE, Enum.Material.Cobblestone)) do
		p.Reflectance = 0.04
	end
	for _, sx in ipairs({ -1, 1 }) do
		-- (runs 4 studs under the buildings, so no gap shows at their feet)
		local pw = FACADE_X - ROAD_HALF + 4
		part(ground, "Pavement", Vector3.new(pw, 0.5, zLen), CFrame.new(P(sx * (ROAD_HALF + pw / 2), 0.25, zMid)), Color3.fromRGB(58, 56, 53), Enum.Material.Slate)
		part(ground, "Kerb", Vector3.new(0.7, 0.6, zLen - 0.1), CFrame.new(P(sx * (ROAD_HALF + 0.35), 0.3, zMid)), Color3.fromRGB(72, 70, 66), Enum.Material.Granite)
		part(ground, "Gutter", Vector3.new(1.2, 0.06, zLen - 0.2), CFrame.new(P(sx * (ROAD_HALF - 0.7), 0.03, zMid)), Color3.fromRGB(26, 26, 28), Enum.Material.Slate, deco({ Reflectance = 0.2 }))
	end
	-- the round stone collar around the opening
	for i = 0, 23 do
		local a = i / 24 * math.pi * 2
		local pos = P(math.cos(a) * 7.05, 0.2 + (i % 2) * 0.04, math.sin(a) * 7.05) -- (neighbours overlap: alternate heights)
		part(ground, "HoleRim", Vector3.new(2.6, 0.5, 2.1), CFrame.lookAt(pos, Vector3.new(hole.X, pos.Y, hole.Z)) * CFrame.Angles(0, 0, math.rad(rng:NextNumber(-3, 3))), STONE, Enum.Material.Granite)
	end
	-- corners of the square shaft under the collar, so the opening reads as round
	for _, c in ipairs({ { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }) do
		local pos = P(c[1] * (holeHalf - 0.9), -0.65, c[2] * (holeHalf - 0.9))
		part(ground, "HoleCorner", Vector3.new(2.4, 1.2, 2.4), CFrame.lookAt(pos, Vector3.new(hole.X, pos.Y, hole.Z)) * CFrame.Angles(0, math.rad(45), 0), STONE, Enum.Material.Granite)
	end
	-- the road broken up round the hole: lifted cobbles, cracks, a dark stain spreading out
	for i = 1, 22 do
		local a = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(7.6, 11.5)
		local s = rng:NextNumber(0.8, 2.2)
		part(ground, "BrokenCobble", Vector3.new(s, rng:NextNumber(0.25, 0.6), s * rng:NextNumber(0.6, 1.2)), CFrame.new(P(math.cos(a) * r, 0.1, math.sin(a) * r)) * CFrame.Angles(math.rad(rng:NextNumber(-14, 14)), rng:NextNumber(0, 6.28), math.rad(rng:NextNumber(-14, 14))), Color3.fromRGB(40 + i % 3 * 4, 38, 36), Enum.Material.Cobblestone, deco())
	end
	for i = 1, 7 do
		local a = i / 7 * math.pi * 2 + rng:NextNumber(-0.3, 0.3)
		local len = rng:NextNumber(4, 9)
		local from = Vector3.new(math.cos(a) * 7.6, 0, math.sin(a) * 7.6)
		local mid = from + Vector3.new(math.cos(a), 0, math.sin(a)) * len / 2
		part(ground, "Crack", Vector3.new(0.18, 0.04, len), CFrame.lookAt(P(mid.X, 0.02 + i * 0.002, mid.Z), P(mid.X + math.cos(a), 0.02 + i * 0.002, mid.Z + math.sin(a))) * CFrame.Angles(0, math.rad(rng:NextNumber(-12, 12)), 0), Color3.fromRGB(8, 8, 9), Enum.Material.SmoothPlastic, deco())
	end
	part(ground, "HoleStain", Vector3.new(0.04, 26, 26), CFrame.new(P(0, 0.015, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(18, 20, 18), Enum.Material.SmoothPlastic, deco({ Shape = Enum.PartType.Cylinder, Transparency = 0.45 }))
	-- the iron cover, dragged off and left lying beside the hole
	part(ground, "ManholeCover", Vector3.new(0.45, 11, 11), CFrame.new(P(10.6, 0.3, -4.5)) * CFrame.Angles(0, math.rad(20), math.rad(90)) * CFrame.Angles(math.rad(4), 0, 0), Color3.fromRGB(34, 33, 32), Enum.Material.DiamondPlate, { Shape = Enum.PartType.Cylinder, CanCollide = false })
	-- puddles
	for _ = 1, 12 do
		local x = rng:NextNumber(-ROAD_HALF + 1, ROAD_HALF - 1)
		local z = rng:NextNumber(-WALK_Z, WALK_Z)
		if math.abs(x) > 11 or math.abs(z) > 11 then
			part(ground, "Puddle", Vector3.new(0.05, rng:NextNumber(3, 9), rng:NextNumber(2, 6)), CFrame.new(P(x, 0.08, z)) * CFrame.Angles(0, rng:NextNumber(0, 6.28), math.rad(90)), Color3.fromRGB(14, 16, 20), Enum.Material.Glass, deco({ Reflectance = 0.3, Shape = Enum.PartType.Cylinder }))
		end
	end

	--// 2. THE FENCE ROUND THE HOLE ----------------------------------
	local guardParts = {}
	for _, s in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
		local size = s[1] ~= 0 and Vector3.new(1, 12, GUARD_HALF * 2 + 1) or Vector3.new(GUARD_HALF * 2 + 1, 12, 1)
		local g = part(m, "HoleGuard", size, CFrame.new(P(s[1] * GUARD_HALF, 6, s[2] * GUARD_HALF)), Color3.new(0, 0, 0), Enum.Material.SmoothPlastic, { Transparency = 1, CanQuery = false, CanTouch = false, CastShadow = false })
		table.insert(guardParts, g)
	end
	local tape = folder("PoliceTape")
	for _, s in ipairs({ { 1, 0, math.rad(90) }, { -1, 0, math.rad(-90) }, { 0, 1, 0 }, { 0, -1, math.rad(180) } }) do
		barrier(tape, C(s[1] * TAPE_HALF, 0, s[2] * TAPE_HALF, s[3] + math.rad(rng:NextNumber(-8, 8))))
	end
	-- traffic posts at the corners and the striped tape between them
	local corners = {}
	for _, c in ipairs({ { 1, 1 }, { 1, -1 }, { -1, -1 }, { -1, 1 } }) do
		local pos = P(c[1] * TAPE_HALF, 0, c[2] * TAPE_HALF)
		table.insert(corners, pos)
		part(tape, "PostFoot", Vector3.new(1.4, 0.25, 1.4), CFrame.new(pos + Vector3.new(0, 0.125, 0)), Color3.fromRGB(30, 30, 30), Enum.Material.Plastic, deco())
		part(tape, "Post", Vector3.new(0.6, 2.4, 0.6), CFrame.new(pos + Vector3.new(0, 1.45, 0)), Color3.fromRGB(190, 84, 30), Enum.Material.Plastic, deco())
		part(tape, "PostBand", Vector3.new(0.66, 0.35, 0.66), CFrame.new(pos + Vector3.new(0, 1.9, 0)), Color3.fromRGB(200, 196, 186), Enum.Material.Plastic, deco())
	end
	for i = 1, 4 do
		local a, b = corners[i] + Vector3.new(0, 2.4, 0), corners[i % 4 + 1] + Vector3.new(0, 2.25, 0)
		part(tape, "Tape", Vector3.new(0.05, 0.25, (b - a).Magnitude), CFrame.lookAt((a + b) / 2, b), Color3.fromRGB(205, 180, 60), Enum.Material.SmoothPlastic, deco())
	end

	--// 3. THE BUILDINGS ----------------------------------------------
	local buildings = folder("Buildings")

	-- a strip of railing between two points (a balcony front)
	local function railing(parent, a, b, height)
		local len = (b - a).Magnitude
		local mid = (a + b) / 2
		local cf = CFrame.lookAt(mid, b)
		part(parent, "Rail", Vector3.new(0.18, 0.18, len), cf + Vector3.new(0, height, 0), IRON, Enum.Material.Metal, deco())
		part(parent, "Rail", Vector3.new(0.12, 0.12, len), cf + Vector3.new(0, 0.35, 0), IRON, Enum.Material.Metal, deco())
		local n = math.max(2, math.floor(len / 1.6))
		for i = 0, n do
			local p = a:Lerp(b, i / n)
			part(parent, "Baluster", Vector3.new(0.1, height - 0.3, 0.1), CFrame.new(p + Vector3.new(0, (height + 0.3) / 2, 0)), IRON, Enum.Material.Metal, deco())
		end
	end

	-- One building: `front` = the middle of its street face at road level, `faceDir` points out into
	-- the street. `detail`: full windows, balconies and shopfront (false: a lit block in the distance).
	local function building(front, faceDir, width, floors, detail)
		local b = Instance.new("Model")
		b.Name = "Building"
		local storey = 6.4
		local groundH = 8
		local bodyH = groundH + floors * storey
		local depth = 22
		local cf = CFrame.lookAt(front, front + faceDir) -- (-Z of cf points out into the street... lookAt's front is -Z)
		-- (so "out of the facade" is cf.LookVector; the body sits behind the front)
		local tint = rng:NextNumber(-8, 8)
		local stone = Color3.fromRGB(LIMESTONE.R * 255 + tint, LIMESTONE.G * 255 + tint, LIMESTONE.B * 255 + tint)
		part(b, "Body", Vector3.new(width, bodyH, depth), cf * CFrame.new(0, bodyH / 2, depth / 2), stone, Enum.Material.Limestone)
		-- mansard roof: a sloped slate band and a flat top, with chimney stacks
		local roofH = 7
		-- (a wedge's slope faces its -Z: here that is the street, so it rises away from the facade)
		local mansard = Instance.new("WedgePart")
		mansard.Name = "Mansard"
		mansard.Anchored = true
		mansard.Size = Vector3.new(width - 0.2, roofH, 4)
		mansard.CFrame = cf * CFrame.new(0, bodyH + roofH / 2, 2)
		mansard.Color = SLATE_ROOF
		mansard.Material = Enum.Material.Slate
		mansard.Parent = b
		part(b, "Roof", Vector3.new(width - 0.2, roofH, depth - 4), cf * CFrame.new(0, bodyH + roofH / 2, 4 + (depth - 4) / 2), SLATE_ROOF, Enum.Material.Slate)
		part(b, "Cornice", Vector3.new(width + 0.6, 0.8, 1.2), cf * CFrame.new(0, bodyH + 0.1, -0.2), Color3.fromRGB(96, 90, 80), Enum.Material.Limestone)
		for _ = 1, rng:NextInteger(1, 3) do
			part(b, "Chimney", Vector3.new(2.2, rng:NextNumber(3, 5), 1.6), cf * CFrame.new(rng:NextNumber(-width / 2 + 2, width / 2 - 2), bodyH + roofH + 1.5, rng:NextNumber(6, depth - 3)), Color3.fromRGB(70, 52, 44), Enum.Material.Brick)
		end

		local cols = math.max(2, math.floor(width / 5.2))
		local spacing = width / cols
		local out = cf * CFrame.new(0, 0, -0.1) -- (just proud of the facade)
		for floor = 1, floors do
			local y = groundH + (floor - 1) * storey + storey * 0.55
			-- the "noble floor" (2nd) and the 5th get a continuous balcony
			local continuous = detail and (floor == 1 or floor == 4)
			for c = 1, cols do
				local x = -width / 2 + spacing * (c - 0.5)
				local lit = rng:NextNumber() < (detail and 0.07 or 0.14)
				local w = part(b, "Window", Vector3.new(2.4, 4, 0.2), out * CFrame.new(x, y, 0), lit and Color3.fromRGB(255, 180, 100) or Color3.fromRGB(8, 9, 12), lit and Enum.Material.Neon or Enum.Material.Glass, deco({ Transparency = lit and 0.45 or 0, Reflectance = lit and 0 or 0.15 }))
				if lit and detail then
					local l = Instance.new("PointLight")
					l.Range = 9
					l.Brightness = 0.35
					l.Color = WARM
					l.Parent = w
				end
				if detail then
					-- tall shutters, many closed for the night
					local shut = rng:NextNumber()
					if shut < 0.35 and not lit then
						part(b, "Shutter", Vector3.new(2.5, 4.1, 0.25), out * CFrame.new(x, y, -0.1), Color3.fromRGB(58, 64, 60), Enum.Material.Wood, deco())
					elseif shut < 0.7 then
						for _, sx in ipairs({ -1, 1 }) do
							part(b, "Shutter", Vector3.new(1.2, 4.1, 0.2), out * CFrame.new(x + sx * 1.95, y, -0.15) * CFrame.Angles(0, math.rad(sx * 18), 0), Color3.fromRGB(58, 64, 60), Enum.Material.Wood, deco())
						end
					end
					part(b, "Sill", Vector3.new(3, 0.3, 0.6), out * CFrame.new(x, y - 2.2, -0.3), Color3.fromRGB(96, 90, 80), Enum.Material.Limestone, deco())
					if not continuous and rng:NextNumber() < 0.35 then
						-- a little "Juliet" balcony on this window
						local a = (out * CFrame.new(x - 1.5, y - 2.1, -0.9)).Position
						local bb = (out * CFrame.new(x + 1.5, y - 2.1, -0.9)).Position
						part(b, "BalconyFloor", Vector3.new(3.4, 0.25, 1.1), out * CFrame.new(x, y - 2.2, -0.5), Color3.fromRGB(80, 76, 70), Enum.Material.Limestone, deco())
						railing(b, a, bb, 1.6)
					end
				end
			end
			if continuous then
				local by = groundH + (floor - 1) * storey + storey * 0.55 - 2.2
				part(b, "BalconyFloor", Vector3.new(width - 0.4, 0.35, 1.6), out * CFrame.new(0, by, -0.8), Color3.fromRGB(84, 80, 74), Enum.Material.Limestone, deco())
				local a = (out * CFrame.new(-width / 2 + 0.3, by + 0.15, -1.5)).Position
				local bb = (out * CFrame.new(width / 2 - 0.3, by + 0.15, -1.5)).Position
				railing(b, a, bb, 2)
			end
		end
		-- string course between the ground floor and the rest
		part(b, "Course", Vector3.new(width, 0.6, 0.6), out * CFrame.new(0, groundH - 0.3, -0.3), Color3.fromRGB(96, 90, 80), Enum.Material.Limestone, deco())

		if detail then
			-- the ground floor: a closed shop (steel roller shutter) or a big wooden door
			if rng:NextNumber() < 0.6 then
				local sw = math.min(width - 4, 10)
				part(b, "ShopShutter", Vector3.new(sw, 5.4, 0.2), out * CFrame.new(0, 2.7, -0.05), Color3.fromRGB(62, 62, 60), Enum.Material.CorrodedMetal, deco())
				part(b, "ShopSign", Vector3.new(sw, 1.4, 0.3), out * CFrame.new(0, 6.3, -0.15), Color3.fromRGB(28, 30, 34), Enum.Material.Wood, deco())
				for i = 1, 6 do
					part(b, "ShutterSlat", Vector3.new(sw - 0.1, 0.08, 0.26), out * CFrame.new(0, 0.4 + i * 0.8, -0.08), Color3.fromRGB(40, 40, 40), Enum.Material.Metal, deco())
				end
			else
				part(b, "Door", Vector3.new(3.6, 6.2, 0.25), out * CFrame.new(rng:NextNumber(-width / 4, width / 4), 3.1, -0.05), Color3.fromRGB(34, 28, 24), Enum.Material.Wood, deco())
			end
		end
		b.Parent = buildings
		return b
	end

	-- both sides of the street, from the closed end to far down towards the tower
	for _, sx in ipairs({ -1, 1 }) do
		local z = WALK_Z + 26
		while z > -VISTA_Z do
			local width = rng:NextNumber(16, 22)
			local zc = z - width / 2
			local near = zc > -WALK_Z - 20
			building(P(sx * FACADE_X, 0, zc), Vector3.new(-sx, 0, 0), width, rng:NextInteger(5, 6), near)
			z -= width + 0.05
		end
	end
	-- the closed end: a building right across the street
	building(P(0, 0, WALK_Z + 30), Vector3.new(0, 0, -1), 2 * FACADE_X + 8, 6, true)
	-- the far end: a cross street, then lower roofs, then the city
	building(P(-FACADE_X - 30, 0, -VISTA_Z - 26), Vector3.new(0, 0, 1), 40, 5, false)
	building(P(FACADE_X + 30, 0, -VISTA_Z - 26), Vector3.new(0, 0, 1), 40, 5, false)

	-- the distant city: dark blocks with a few lit windows, fading into the haze
	local city = folder("DistantCity")
	for i = 1, 34 do
		local x = rng:NextNumber(-420, 420)
		local z = rng:NextNumber(-VISTA_Z - 90, -VISTA_Z - 620)
		if math.abs(x - TOWER_AT.X) > 70 or z > TOWER_AT.Z + 150 then
			local h = rng:NextNumber(30, 70)
			local w, d = rng:NextNumber(30, 70), rng:NextNumber(30, 70)
			local blk = part(city, "Block", Vector3.new(w, h, d), CFrame.new(P(x, -30 + h / 2, z)), Color3.fromRGB(26, 26, 30), Enum.Material.Concrete, deco({ CastShadow = false }))
			for _ = 1, rng:NextInteger(2, 7) do
				part(city, "Lit", Vector3.new(rng:NextNumber(1.5, 4), 2, 0.3), blk.CFrame * CFrame.new(rng:NextNumber(-w / 2 + 2, w / 2 - 2), rng:NextNumber(-h / 2 + 4, h / 2 - 3), d / 2 + 0.1), Color3.fromRGB(255, 186, 110), Enum.Material.Neon, deco({ Transparency = 0.3, CastShadow = false }))
			end
		end
		if i % 10 == 0 then
			task.wait()
		end
	end

	--// 4. THE EIFFEL TOWER -------------------------------------------
	local tower = Instance.new("Model")
	tower.Name = "EiffelTower"
	local H = TOWER_HEIGHT
	local foot = P(TOWER_AT.X, TOWER_AT.Y, TOWER_AT.Z)
	local function beam(a, b, thick, name)
		local len = (b - a).Magnitude
		return part(tower, name or "Girder", Vector3.new(thick, thick, len), CFrame.lookAt((a + b) / 2, b), TOWER_GOLD, Enum.Material.Neon, deco({ Transparency = 0.3, CastShadow = false }))
	end
	-- levels: height (share of H) and half-width of the four legs there
	local levels = { { 0, 0.2 }, { 0.19, 0.115 }, { 0.38, 0.062 }, { 0.62, 0.032 }, { 0.86, 0.012 }, { 0.93, 0.007 } }
	local function corner(level, sx, sz)
		local l = levels[level]
		return foot + Vector3.new(sx * l[2] * H, l[1] * H, sz * l[2] * H)
	end
	local cornersXZ = { { 1, 1 }, { 1, -1 }, { -1, -1 }, { -1, 1 } }
	for li = 1, #levels - 1 do
		local thick = math.max(1, 0.028 * H * (1 - li / #levels) ^ 1.3)
		for ci, c in ipairs(cornersXZ) do
			-- the leg itself, and a second girder beside it so it reads as a lattice
			local a, b = corner(li, c[1], c[2]), corner(li + 1, c[1], c[2])
			beam(a, b, thick, "Leg")
			if li <= 3 then
				local inset = Vector3.new(-c[1], 0, -c[2]) * thick * 1.6
				beam(a + inset, b + inset, thick * 0.5, "Leg")
			end
			-- cross bracing on each face (an X between this leg and the next)
			local n = cornersXZ[ci % 4 + 1]
			local a2, b2 = corner(li, n[1], n[2]), corner(li + 1, n[1], n[2])
			if li >= 2 then
				beam(a, b2, thick * 0.35, "Brace")
				beam(a2, b, thick * 0.35, "Brace")
			end
			beam(b, b2, thick * 0.45, "Ring")
		end
	end
	-- the great arches between the legs at the base
	for ci, c in ipairs(cornersXZ) do
		local n = cornersXZ[ci % 4 + 1]
		local pts = {}
		for k = 0, 8 do
			local t = k / 8
			local base = corner(1, c[1], c[2]):Lerp(corner(1, n[1], n[2]), t)
			local inward = (foot - Vector3.new(base.X, foot.Y, base.Z)) * (0.25 * (1 - (2 * t - 1) ^ 2))
			local y = 0.04 * H + 0.1 * H * math.sin(t * math.pi)
			table.insert(pts, Vector3.new(base.X, foot.Y + y, base.Z) + inward)
		end
		for k = 1, #pts - 1 do
			beam(pts[k], pts[k + 1], 1.6, "Arch")
		end
	end
	-- the platforms, the top and the antenna
	for _, li in ipairs({ 2, 3 }) do
		local l = levels[li]
		part(tower, "Platform", Vector3.new(l[2] * H * 2.5, 2.4, l[2] * H * 2.5), CFrame.new(foot + Vector3.new(0, l[1] * H, 0)), TOWER_GOLD, Enum.Material.Neon, deco({ Transparency = 0.3, CastShadow = false }))
	end
	part(tower, "Top", Vector3.new(6, 7, 6), CFrame.new(foot + Vector3.new(0, 0.93 * H, 0)), TOWER_GOLD, Enum.Material.Neon, deco({ Transparency = 0.2, CastShadow = false }))
	beam(foot + Vector3.new(0, 0.93 * H, 0), foot + Vector3.new(0, 1.0 * H, 0), 1.2, "Antenna")
	-- the searchlight on top (StagingClient turns it slowly)
	local beacon = part(tower, "Beacon", Vector3.new(1, 1, 1), CFrame.new(foot + Vector3.new(0, 0.94 * H, 0)), Color3.fromRGB(255, 240, 210), Enum.Material.Neon, deco({ Transparency = 1, CastShadow = false }))
	for _, dir in ipairs({ 1, -1 }) do
		local ray = part(tower, "BeaconRay", Vector3.new(3, 3, 420), beacon.CFrame * CFrame.new(0, 0, -dir * 212), Color3.fromRGB(255, 236, 200), Enum.Material.Neon, deco({ Transparency = 0.86, CastShadow = false }))
		ray:SetAttribute("Dir", dir) -- (StagingClient swings it round the beacon)
	end
	CollectionService:AddTag(beacon, "ParisBeacon")
	tower.Parent = m

	--// 5. STREET FURNITURE --------------------------------------------
	local props = folder("Props")

	-- a Paris street lamp: dark green post, lantern on top
	local function lamp(x, z, state) -- state: "on" / "broken" / "dead"
		local base = P(x, 0.5, z)
		part(props, "LampBase", Vector3.new(1.3, 1.6, 1.3), CFrame.new(base + Vector3.new(0, 0.8, 0)), LAMP_GREEN, Enum.Material.Metal)
		part(props, "LampPost", Vector3.new(0.5, 11, 0.5), CFrame.new(base + Vector3.new(0, 6.6, 0)), LAMP_GREEN, Enum.Material.Metal)
		part(props, "LampCollar", Vector3.new(1, 0.4, 1), CFrame.new(base + Vector3.new(0, 12, 0)), LAMP_GREEN, Enum.Material.Metal, deco())
		local on = state ~= "dead"
		local head = part(props, "LampHead", Vector3.new(1.5, 2, 1.5), CFrame.new(base + Vector3.new(0, 13.2, 0)), on and Color3.fromRGB(255, 196, 120) or Color3.fromRGB(40, 40, 38), on and Enum.Material.Neon or Enum.Material.Glass, { Transparency = on and 0.2 or 0.3, CastShadow = false, CanCollide = false })
		part(props, "LampCap", Vector3.new(2, 0.6, 2), CFrame.new(base + Vector3.new(0, 14.5, 0)), LAMP_GREEN, Enum.Material.Metal, deco())
		if on then
			local light = Instance.new("SpotLight")
			light.Face = Enum.NormalId.Bottom
			light.Angle = 120
			light.Range = 30
			light.Brightness = 1.6
			light.Color = SODIUM
			light.Shadows = true
			light.Parent = head
			local glow = Instance.new("PointLight")
			glow.Range = 10
			glow.Brightness = 0.6
			glow.Color = SODIUM
			glow.Parent = head
			if state == "broken" then
				CollectionService:AddTag(head, "IntroBrokenLamp") -- (IntroCutsceneClient makes it stutter)
			end
		end
	end
	local px = FACADE_X - 2.2
	lamp(-px, -40, "on")
	lamp(px, -14, "on")
	lamp(-px, 16, "broken")
	lamp(px, 44, "dead")
	lamp(-px, -110, "on")
	lamp(px, -170, "on")

	-- a pharmacy cross over a shop, half its tubes dead
	local cross = Instance.new("Model")
	cross.Name = "PharmacyCross"
	for _, s in ipairs({ Vector3.new(0.4, 2.6, 0.9), Vector3.new(0.4, 0.9, 2.6) }) do
		part(cross, "Cross", s, CFrame.new(P(FACADE_X - 1.4, 11, 30)), Color3.fromRGB(40, 150, 80), Enum.Material.Neon, deco({ Transparency = 0.35, CastShadow = false }))
	end
	local crossLight = Instance.new("PointLight")
	crossLight.Range = 9
	crossLight.Brightness = 0.6
	crossLight.Color = Color3.fromRGB(60, 200, 110)
	crossLight.Parent = cross:FindFirstChild("Cross")
	part(cross, "Bracket", Vector3.new(1.4, 0.2, 0.2), CFrame.new(P(FACADE_X - 0.7, 11, 30)), IRON, Enum.Material.Metal, deco())
	CollectionService:AddTag(cross:FindFirstChild("Cross"), "IntroBrokenLamp")
	cross.Parent = props

	-- old parked cars, nose to tail along the kerbs
	local function car(x, z, ry, color)
		local c = Instance.new("Model")
		c.Name = "ParkedCar"
		local cf = C(x, 0, z, ry)
		part(c, "Body", Vector3.new(5.6, 2.1, 11.6), cf * CFrame.new(0, 2.05, 0), color, Enum.Material.SmoothPlastic, { Reflectance = 0.06 })
		part(c, "Bonnet", Vector3.new(5.4, 0.5, 3.6), cf * CFrame.new(0, 3.25, -3.8) * CFrame.Angles(math.rad(-4), 0, 0), color, Enum.Material.SmoothPlastic, deco({ Reflectance = 0.06 }))
		part(c, "Cabin", Vector3.new(5.2, 2, 5.6), cf * CFrame.new(0, 4.05, 0.7), color, Enum.Material.SmoothPlastic, { Reflectance = 0.06 })
		for _, w in ipairs({ { 0, 4.1, -2.12, 4.6, 1.6, 0.15 }, { 0, 4.1, 3.52, 4.6, 1.5, 0.15 }, { 2.62, 4.1, 0.7, 0.12, 1.5, 5 }, { -2.62, 4.1, 0.7, 0.12, 1.5, 5 } }) do
			part(c, "Window", Vector3.new(w[4], w[5], w[6]), cf * CFrame.new(w[1], w[2], w[3]), Color3.fromRGB(12, 14, 18), Enum.Material.Glass, deco({ Reflectance = 0.25, Transparency = 0.15 }))
		end
		for _, wz in ipairs({ -3.8, 3.8 }) do
			for _, wx in ipairs({ -2.55, 2.55 }) do
				part(c, "Wheel", Vector3.new(0.9, 2.3, 2.3), cf * CFrame.new(wx, 1.15, wz), Color3.fromRGB(18, 18, 18), Enum.Material.Rubber, deco({ Shape = Enum.PartType.Cylinder }))
			end
		end
		for _, sx in ipairs({ -1.9, 1.9 }) do
			part(c, "Headlight", Vector3.new(0.9, 0.6, 0.15), cf * CFrame.new(sx, 2.4, -5.85), Color3.fromRGB(70, 70, 64), Enum.Material.Glass, deco())
			part(c, "Taillight", Vector3.new(0.9, 0.4, 0.15), cf * CFrame.new(sx, 2.6, 5.85), Color3.fromRGB(70, 10, 10), Enum.Material.Glass, deco())
		end
		part(c, "Bumper", Vector3.new(5.8, 0.4, 0.4), cf * CFrame.new(0, 1.3, -5.9), Color3.fromRGB(60, 60, 62), Enum.Material.Metal, deco())
		part(c, "Bumper", Vector3.new(5.8, 0.4, 0.4), cf * CFrame.new(0, 1.3, 5.9), Color3.fromRGB(60, 60, 62), Enum.Material.Metal, deco())
		c.Parent = props
		return c
	end
	local carX = ROAD_HALF - 3.4
	car(-carX, -30, 0, Color3.fromRGB(70, 72, 76))
	car(carX, -44, math.rad(180), Color3.fromRGB(86, 30, 28))
	car(carX, 46, math.rad(180), Color3.fromRGB(92, 86, 72)) -- (up the street, clear of the gear bench)
	car(-carX, 40, math.rad(2), Color3.fromRGB(34, 40, 58))
	car(-carX, -78, 0, Color3.fromRGB(60, 60, 60))
	car(carX, -130, math.rad(180), Color3.fromRGB(40, 50, 44))

	-- rubbish: bin bags, green bins, boxes, loose paper, bottles
	local function bag(pos, s)
		local b = part(props, "BinBag", Vector3.new(s, s * 0.85, s), CFrame.new(pos + Vector3.new(0, s * 0.4, 0)) * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0), Color3.fromRGB(16, 16, 18), Enum.Material.Plastic, deco({ Reflectance = 0.12 }))
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Parent = b
	end
	local function bin(pos, ry, tipped)
		local cf = CFrame.new(pos) * CFrame.Angles(0, ry, 0)
		if tipped then
			cf = cf * CFrame.new(0, 1.2, 0) * CFrame.Angles(math.rad(90), 0, 0) * CFrame.new(0, -1.2, 0)
		end
		part(props, "Bin", Vector3.new(2.4, 3.6, 2.6), cf * CFrame.new(0, 1.8, 0), Color3.fromRGB(34, 62, 40), Enum.Material.Plastic)
		part(props, "BinLid", Vector3.new(2.6, 0.3, 2.8), cf * CFrame.new(0, 3.7, tipped and -0.6 or 0) * CFrame.Angles(math.rad(tipped and 30 or 0), 0, 0), Color3.fromRGB(28, 50, 32), Enum.Material.Plastic, deco())
	end
	local function box(pos, s)
		part(props, "Box", Vector3.new(s, s * 0.8, s * 1.2), CFrame.new(pos + Vector3.new(0, s * 0.4, 0)) * CFrame.Angles(0, rng:NextNumber(0, 6.28), math.rad(rng:NextNumber(-6, 6))), Color3.fromRGB(110, 86, 58), Enum.Material.Cardboard, deco())
	end
	local spots = { { -1, -20 }, { 1, 6 }, { -1, 47 }, { 1, -36 }, { -1, -50 }, { 1, 50 } } -- (clear of the lockers and the gear bench)
	for _, s in ipairs(spots) do
		local x = s[1] * (FACADE_X - 1.6)
		local z = s[2]
		bin(P(x, 0.5, z), rng:NextNumber(-0.3, 0.3), rng:NextNumber() < 0.25)
		for k = 1, rng:NextInteger(2, 4) do
			bag(P(x - s[1] * rng:NextNumber(0.5, 2.2), 0.5, z + rng:NextNumber(-3, 3) + k * 0.3), rng:NextNumber(1.6, 2.4))
		end
		if rng:NextNumber() < 0.6 then
			box(P(x - s[1] * 1.5, 0.5, z + rng:NextNumber(2.5, 4.5)), rng:NextNumber(1.4, 2.2))
		end
	end
	for _ = 1, 26 do
		local x = rng:NextNumber(-FACADE_X + 1, FACADE_X - 1)
		local z = rng:NextNumber(-WALK_Z, WALK_Z)
		if math.abs(x) > 10.5 or math.abs(z) > 10.5 then
			part(props, "Paper", Vector3.new(rng:NextNumber(0.7, 1.3), 0.03, rng:NextNumber(0.9, 1.5)), CFrame.new(P(x, (math.abs(x) > ROAD_HALF and 0.53 or 0.04), z)) * CFrame.Angles(math.rad(rng:NextNumber(-5, 5)), rng:NextNumber(0, 6.28), 0), Color3.fromRGB(150, 146, 136), Enum.Material.Fabric, deco())
		end
	end
	for _ = 1, 8 do
		local x = rng:NextNumber(-FACADE_X + 1, FACADE_X - 1)
		local z = rng:NextNumber(-WALK_Z, WALK_Z)
		part(props, "Bottle", Vector3.new(0.9, 0.3, 0.3), CFrame.new(P(x, (math.abs(x) > ROAD_HALF and 0.65 or 0.15), z)) * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0), Color3.fromRGB(30, 60, 36), Enum.Material.Glass, deco({ Shape = Enum.PartType.Cylinder, Transparency = 0.25 }))
	end

	--// 6. THE TWO ENDS ----------------------------------------------
	local ends = folder("StreetEnds")
	-- the closed end: building-site hoarding right across the street
	for i = -4, 4 do
		local x = i * 4.1
		part(ends, "Hoarding", Vector3.new(4, 8.5, 0.3), C(x, 4.25, WALK_Z + 3, math.rad(rng:NextNumber(-2, 2))), Color3.fromRGB(70 + rng:NextInteger(-8, 8), 64, 54), Enum.Material.WoodPlanks)
		part(ends, "HoardingPost", Vector3.new(0.4, 9, 0.4), C(x - 2.05, 4.5, WALK_Z + 2.7), Color3.fromRGB(48, 40, 32), Enum.Material.Wood, deco())
	end
	part(ends, "Poster", Vector3.new(3, 4, 0.05), C(-6, 4.5, WALK_Z + 2.82), Color3.fromRGB(150, 140, 120), Enum.Material.Fabric, deco())
	part(ends, "Poster", Vector3.new(2.6, 3.4, 0.05), C(5.2, 4.2, WALK_Z + 2.8, math.rad(3)), Color3.fromRGB(120, 40, 36), Enum.Material.Fabric, deco())
	part(ends, "Poster", Vector3.new(2.4, 3.2, 0.05), C(9, 5, WALK_Z + 2.83, math.rad(-4)), Color3.fromRGB(70, 80, 96), Enum.Material.Fabric, deco())
	-- the tower end: a low crowd fence and "road closed" barriers (you can see over them)
	for i = -3, 3 do
		local x = i * 4.2
		local cf = C(x, 0, -WALK_Z - 2, math.rad(rng:NextNumber(-4, 4)))
		part(ends, "FenceRail", Vector3.new(4, 0.2, 0.2), cf * CFrame.new(0, 3.4, 0), Color3.fromRGB(120, 120, 118), Enum.Material.Metal, deco())
		part(ends, "FenceRail", Vector3.new(4, 0.2, 0.2), cf * CFrame.new(0, 0.6, 0), Color3.fromRGB(120, 120, 118), Enum.Material.Metal, deco())
		for k = -1.6, 1.6, 0.8 do
			part(ends, "FenceBar", Vector3.new(0.08, 2.8, 0.08), cf * CFrame.new(k, 2, 0), Color3.fromRGB(110, 110, 108), Enum.Material.Metal, deco())
		end
		part(ends, "FenceFoot", Vector3.new(0.3, 0.2, 1.6), cf * CFrame.new(-2, 0.1, 0), Color3.fromRGB(90, 90, 88), Enum.Material.Metal, deco())
	end
	barrier(ends, C(-7, 0, -WALK_Z + 1.5, math.rad(6)))
	barrier(ends, C(6, 0, -WALK_Z + 1.2, math.rad(-10)))
	-- invisible walls: the two ends, and a lid well above head height
	for _, z in ipairs({ -WALK_Z - 1.5, WALK_Z + 2 }) do
		part(ends, "Bound", Vector3.new(2 * FACADE_X, 24, 1), CFrame.new(P(0, 12, z)), Color3.new(0, 0, 0), Enum.Material.SmoothPlastic, { Transparency = 1, CanQuery = false, CanTouch = false, CastShadow = false })
	end

	-- low fog rolling at both ends of the street
	local function fog(z, rate)
		local emitterPart = part(ends, "FogSource", Vector3.new(2 * FACADE_X, 0.5, 6), CFrame.new(P(0, 0.5, z)), Color3.new(0, 0, 0), Enum.Material.SmoothPlastic, { Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false })
		local e = Instance.new("ParticleEmitter")
		e.Name = "GroundFog"
		e.Rate = rate
		e.Lifetime = NumberRange.new(10, 16)
		e.Speed = NumberRange.new(0.6, 1.6)
		e.SpreadAngle = Vector2.new(80, 10)
		e.Acceleration = Vector3.new(0, 0.05, 0)
		e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 8), NumberSequenceKeypoint.new(1, 18) })
		e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.3, 0.86), NumberSequenceKeypoint.new(1, 1) })
		e.Color = ColorSequence.new(Color3.fromRGB(110, 116, 128))
		e.LightInfluence = 1
		e.Rotation = NumberRange.new(0, 360)
		e.RotSpeed = NumberRange.new(-6, 6)
		e.Parent = emitterPart
	end
	fog(-WALK_Z + 4, 2.2)
	fog(WALK_Z - 4, 1.6)
	fog(-WALK_Z - 40, 2)

	--// 7. THE EXPEDITION KIT: things players walk up to and use (E / tap / X on a pad) -----
	-- Every prompt here carries two attributes StagingService reads when it's pressed:
	--   StagingAction  "class" (StagingValue = the class id), "toggleGear" (StagingValue = the path id)
	--   or "toggleReady". The server checks everything; each player's screen relabels the prompts
	--   and lights for them (StagingClient), so "Take", "Put back", "Taken by ..." are per player.
	local stations = folder("Stations")
	local prompts = {}
	local function prompt(parent, action, value, objectText, actionText)
		local pp = Instance.new("ProximityPrompt")
		pp.ActionText = actionText
		pp.ObjectText = objectText
		pp.HoldDuration = 0.25
		pp.MaxActivationDistance = 7
		pp.RequiresLineOfSight = false
		pp.KeyboardKeyCode = Enum.KeyCode.E
		pp.GamepadKeyCode = Enum.KeyCode.ButtonX
		pp:SetAttribute("StagingAction", action)
		if value then
			pp:SetAttribute("StagingValue", value)
		end
		pp.Parent = parent
		table.insert(prompts, pp)
		return pp
	end
	-- a flat label on a part's face (StagingClient rewrites the text on each screen)
	local function sign(p, face, lines)
		local g = Instance.new("SurfaceGui")
		g.Name = "Sign"
		g.Face = face
		g.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		g.PixelsPerStud = 60
		g.LightInfluence = 0.4
		g.Brightness = 1.4
		g.Parent = p
		for i, l in ipairs(lines) do
			local t = Instance.new("TextLabel")
			t.Name = l.name
			t.BackgroundTransparency = 1
			t.Position = UDim2.fromScale(0.04, l.y)
			t.Size = UDim2.fromScale(0.92, l.h)
			t.FontFace = Font.fromEnum(l.font or Enum.Font.Oswald)
			t.TextScaled = true
			t.TextColor3 = l.color or Color3.fromRGB(214, 206, 192)
			t.TextXAlignment = l.align or Enum.TextXAlignment.Center
			t.Text = l.text or ""
			t.LayoutOrder = i
			t.Parent = g
		end
		return g
	end
	local STEEL = Color3.fromRGB(58, 62, 64)
	local BLOOD = Color3.fromRGB(150, 22, 18)

	-- 7a. CLASS LOCKERS: five old steel kit lockers on the left pavement, one per class, open
	-- fronted (no doors) with that class's jacket inside. Press E at one to take that class (one player per class).
	-- What each class's locker holds (locker space: x across, y up from the pavement, -z = out towards
	-- the road; the open space is about x -1.2..1.2, y 0.3..4.9, z -0.7..0.5).
	local WOOD = Color3.fromRGB(110, 78, 46)
	local STEEL_BRIGHT = Color3.fromRGB(150, 152, 150)
	local function bit(l, name, size, cf, color, material, extra)
		return part(l, name, size, cf, color, material, deco(extra))
	end
	local CYL = { Shape = Enum.PartType.Cylinder }
	local CLASS_KIT = {
		Medic = function(l, cf) -- a first-aid case hanging on the rail, bandage rolls and a bottle
			local case = cf * CFrame.new(0, 3.3, 0)
			bit(l, "Medkit", Vector3.new(1.7, 1.2, 0.6), case, Color3.fromRGB(214, 208, 194), Enum.Material.SmoothPlastic)
			bit(l, "Cross", Vector3.new(0.9, 0.26, 0.05), case * CFrame.new(0, 0, -0.32), Color3.fromRGB(170, 24, 20), Enum.Material.SmoothPlastic)
			bit(l, "Cross", Vector3.new(0.26, 0.9, 0.05), case * CFrame.new(0, 0, -0.32), Color3.fromRGB(170, 24, 20), Enum.Material.SmoothPlastic)
			bit(l, "Handle", Vector3.new(0.7, 0.12, 0.14), case * CFrame.new(0, 0.75, 0), Color3.fromRGB(40, 40, 40), Enum.Material.SmoothPlastic)
			bit(l, "Strap", Vector3.new(0.06, 0.6, 0.06), case * CFrame.new(0, 1.05, 0.1), Color3.fromRGB(40, 40, 40), Enum.Material.Fabric)
			for k, x in ipairs({ -0.6, -0.15 }) do
				bit(l, "Bandage", Vector3.new(0.45, 0.5, 0.5), cf * CFrame.new(x, 0.55, -0.1 + k * 0.15) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(226, 222, 212), Enum.Material.Fabric, CYL)
			end
			bit(l, "Bottle", Vector3.new(0.3, 0.75, 0.3), cf * CFrame.new(0.65, 0.68, 0), Color3.fromRGB(120, 60, 30), Enum.Material.Glass, { Transparency = 0.25 })
			bit(l, "Cap", Vector3.new(0.18, 0.12, 0.18), cf * CFrame.new(0.65, 1.11, 0), Color3.fromRGB(230, 230, 230), Enum.Material.SmoothPlastic)
		end,
		Scout = function(l, cf) -- night goggles hanging by their strap, binoculars below
			local g = cf * CFrame.new(0, 3.75, -0.05)
			for _, x in ipairs({ -0.36, 0.36 }) do
				bit(l, "GoggleTube", Vector3.new(0.5, 0.5, 0.5), g * CFrame.new(x, 0, -0.05) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(34, 36, 34), Enum.Material.Metal, CYL)
				bit(l, "GoggleLens", Vector3.new(0.05, 0.4, 0.4), g * CFrame.new(x, 0, -0.32) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(90, 220, 120), Enum.Material.Neon, { Shape = Enum.PartType.Cylinder, Transparency = 0.3 })
			end
			bit(l, "GoggleBridge", Vector3.new(0.3, 0.2, 0.3), g, Color3.fromRGB(30, 30, 30), Enum.Material.Metal)
			bit(l, "GoggleStrap", Vector3.new(1.5, 0.14, 0.05), g * CFrame.new(0, 0, 0.25), Color3.fromRGB(30, 30, 28), Enum.Material.Fabric)
			for _, x in ipairs({ -0.55, 0.55 }) do
				bit(l, "GoggleStrap", Vector3.new(0.12, 0.75, 0.05), g * CFrame.new(x * 0.5, 0.45, 0.25) * CFrame.Angles(0, 0, math.rad(x > 0 and -35 or 35)), Color3.fromRGB(30, 30, 28), Enum.Material.Fabric)
			end
			local bino = cf * CFrame.new(0, 2.1, 0)
			for _, x in ipairs({ -0.27, 0.27 }) do
				bit(l, "Barrel", Vector3.new(0.9, 0.42, 0.42), bino * CFrame.new(x, 0, 0) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(46, 50, 40), Enum.Material.Metal, CYL)
				bit(l, "Glass", Vector3.new(0.04, 0.32, 0.32), bino * CFrame.new(x, 0, -0.47) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(60, 90, 110), Enum.Material.Glass, { Shape = Enum.PartType.Cylinder, Reflectance = 0.3 })
			end
			bit(l, "Hinge", Vector3.new(0.2, 0.2, 0.7), bino, Color3.fromRGB(28, 28, 28), Enum.Material.Metal)
			bit(l, "NeckStrap", Vector3.new(0.06, 1.4, 0.05), bino * CFrame.new(0, 1.0, 0.15), Color3.fromRGB(30, 30, 28), Enum.Material.Fabric)
		end,
		Brawler = function(l, cf, color) -- a pair of taped boxing gloves on the rail, an iron pipe leaning in the corner
			for _, x in ipairs({ -0.45, 0.4 }) do
				local glove = cf * CFrame.new(x, 3.45, -0.05) * CFrame.Angles(0, 0, math.rad(x * 14))
				bit(l, "Glove", Vector3.new(0.85, 1.0, 0.8), glove, color:Lerp(Color3.new(0, 0, 0), 0.25), Enum.Material.Leather, { Shape = Enum.PartType.Ball })
				bit(l, "Cuff", Vector3.new(0.5, 0.55, 0.55), glove * CFrame.new(0, 0.6, 0) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(220, 214, 200), Enum.Material.Fabric, CYL)
				bit(l, "Lace", Vector3.new(0.05, 0.6, 0.05), glove * CFrame.new(0, 1.05, 0.05), Color3.fromRGB(200, 196, 186), Enum.Material.Fabric)
			end
			bit(l, "Pipe", Vector3.new(4.2, 0.26, 0.26), cf * CFrame.new(0.85, 2.15, 0.2) * CFrame.Angles(0, 0, math.rad(84)), Color3.fromRGB(70, 60, 52), Enum.Material.CorrodedMetal, CYL)
			bit(l, "Tape", Vector3.new(0.6, 0.3, 0.3), cf * CFrame.new(0.95, 1.2, 0.2) * CFrame.Angles(0, 0, math.rad(84)), Color3.fromRGB(30, 30, 30), Enum.Material.Fabric, CYL)
		end,
		Miner = function(l, cf) -- a pickaxe leaning against the back, a hard hat with its lamp on the floor
			local pick = cf * CFrame.new(-0.35, 2.4, 0.15) * CFrame.Angles(0, 0, math.rad(-8))
			bit(l, "Handle", Vector3.new(0.2, 4.0, 0.2), pick, WOOD, Enum.Material.Wood)
			local head = pick * CFrame.new(0, 1.95, 0)
			bit(l, "Collar", Vector3.new(0.34, 0.4, 0.34), head, Color3.fromRGB(60, 60, 58), Enum.Material.Metal)
			for _, sx in ipairs({ -1, 1 }) do
				local arm = head * CFrame.new(sx * 0.5, -0.05, 0) * CFrame.Angles(0, 0, math.rad(sx * -10))
				bit(l, "PickArm", Vector3.new(0.75, 0.22, 0.22), arm, STEEL_BRIGHT, Enum.Material.Metal)
				bit(l, "PickPoint", Vector3.new(0.4, 0.14, 0.14), arm * CFrame.new(sx * 0.5, -0.08, 0) * CFrame.Angles(0, 0, math.rad(sx * -18)), STEEL_BRIGHT, Enum.Material.Metal)
			end
			local hat = cf * CFrame.new(0.55, 0.3, -0.1)
			bit(l, "HardHat", Vector3.new(1.0, 1.0, 1.0), hat * CFrame.new(0, 0.3, 0), Color3.fromRGB(196, 150, 36), Enum.Material.SmoothPlastic, { Shape = Enum.PartType.Ball })
			bit(l, "Brim", Vector3.new(0.08, 1.3, 1.3), hat * CFrame.new(0, 0.32, 0) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(180, 138, 30), Enum.Material.SmoothPlastic, CYL)
			bit(l, "HatLamp", Vector3.new(0.1, 0.28, 0.28), hat * CFrame.new(0, 0.55, -0.48) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(255, 236, 180), Enum.Material.Neon, { Shape = Enum.PartType.Cylinder, CastShadow = false })
		end,
		Carpenter = function(l, cf) -- a claw hammer and a handsaw on the rail, offcut planks leaning at the back
			local hammer = cf * CFrame.new(-0.75, 3.55, -0.1)
			bit(l, "HammerHandle", Vector3.new(0.16, 1.6, 0.16), hammer, WOOD, Enum.Material.Wood)
			bit(l, "HammerHead", Vector3.new(0.75, 0.26, 0.26), hammer * CFrame.new(0.08, 0.85, 0), STEEL_BRIGHT, Enum.Material.Metal)
			bit(l, "HammerClaw", Vector3.new(0.3, 0.12, 0.2), hammer * CFrame.new(-0.42, 0.92, 0) * CFrame.Angles(0, 0, math.rad(-25)), STEEL_BRIGHT, Enum.Material.Metal)
			local saw = cf * CFrame.new(0.3, 3.3, -0.2)
			bit(l, "SawBlade", Vector3.new(1.15, 0.55, 0.04), saw * CFrame.new(-0.1, 0, 0), Color3.fromRGB(205, 206, 200), Enum.Material.Metal)
			bit(l, "SawHandle", Vector3.new(0.4, 0.6, 0.12), saw * CFrame.new(0.66, 0.08, 0), WOOD, Enum.Material.Wood)
			for k, x in ipairs({ -0.3, 0.25, 0.7 }) do
				bit(l, "Plank", Vector3.new(0.5, 3.4 - k * 0.3, 0.12), cf * CFrame.new(x, 2.0 - k * 0.15, 0.38) * CFrame.Angles(math.rad(-6), 0, math.rad(4 - k * 3)), Color3.fromRGB(190, 150, 96):Lerp(WOOD, k * 0.15), Enum.Material.WoodPlanks)
			end
			bit(l, "NailTin", Vector3.new(0.5, 0.35, 0.5), cf * CFrame.new(-0.6, 0.48, -0.2), Color3.fromRGB(90, 92, 86), Enum.Material.Metal)
		end,
	}
	local lockerX = -FACADE_X + 1.2 -- (against the building fronts, open fronts facing the road)
	for i, id in ipairs(ClassConfig.ORDER) do
		local def = ClassConfig.get(id)
		local z = 19 + (i - 1) * 3.4
		local l = Instance.new("Model")
		l.Name = "Locker_" .. id
		local cf = C(lockerX, 0.5, z, math.rad(-90)) -- (local -z = towards the road)
		-- the cabinet: back, sides, top and base (open at the front)
		local body = part(l, "Body", Vector3.new(2.8, 6, 0.3), cf * CFrame.new(0, 3, 0.65), STEEL, Enum.Material.Metal)
		for _, s in ipairs({ -1.34, 1.34 }) do
			part(l, "Side", Vector3.new(0.12, 6, 1.6), cf * CFrame.new(s, 3, 0), STEEL, Enum.Material.Metal)
		end
		part(l, "Top", Vector3.new(2.8, 0.15, 1.6), cf * CFrame.new(0, 6, 0), STEEL, Enum.Material.Metal, deco())
		part(l, "Base", Vector3.new(2.8, 0.3, 1.6), cf * CFrame.new(0, 0.15, 0), STEEL, Enum.Material.Metal, deco())
		part(l, "Inside", Vector3.new(2.5, 5.6, 0.05), cf * CFrame.new(0, 3, 0.48), Color3.fromRGB(20, 21, 22), Enum.Material.Metal, deco())
		part(l, "Shelf", Vector3.new(2.5, 0.08, 1.2), cf * CFrame.new(0, 5, 0), STEEL, Enum.Material.Metal, deco())
		part(l, "Stripe", Vector3.new(2.82, 0.3, 0.05), cf * CFrame.new(0, 5.8, -0.82), def.color, Enum.Material.SmoothPlastic, deco())
		-- the class's kit inside (CLASS_KIT above), hung off the rail or set on the floor
		part(l, "Rail", Vector3.new(2.4, 0.08, 0.08), cf * CFrame.new(0, 4.6, 0.1), IRON, Enum.Material.Metal, deco())
		local kit = CLASS_KIT[id]
		if kit then
			kit(l, cf, def.color)
		end
		-- a weak work light inside, so the colours read at night
		local inner = part(l, "Lamp", Vector3.new(0.3, 0.1, 0.3), cf * CFrame.new(0, 5.88, 0), Color3.fromRGB(240, 228, 200), Enum.Material.Neon, deco({ CastShadow = false }))
		local light = Instance.new("PointLight")
		light.Range = 7
		light.Brightness = 1.8
		light.Color = Color3.fromRGB(255, 224, 180)
		light.Shadows = false
		light.Parent = inner
		-- the name plate above the door: the class, then FREE / TAKEN BY ... (per screen)
		local plate = part(l, "Plate", Vector3.new(2.6, 0.9, 0.06), cf * CFrame.new(0, 6.6, -0.84), Color3.fromRGB(18, 18, 18), Enum.Material.SmoothPlastic, deco())
		sign(plate, Enum.NormalId.Front, {
			{ name = "Title", text = def.name, y = 0.04, h = 0.56, color = def.color:Lerp(Color3.new(1, 1, 1), 0.35) },
			{ name = "Status", text = "", y = 0.62, h = 0.32, font = Enum.Font.SpecialElite },
		})
		prompt(body, "class", id, def.name, "Take this class")
		l:SetAttribute("ClassId", id)
		l.Parent = stations
	end

	-- 7b. GEAR BENCH: a trestle table on the right pavement with the five modification rigs laid out.
	-- Press E at one to take it (two at most) or put it back. Only ones you own can be taken.
	local benchCF = C(FACADE_X - 2.4, 0.5, 17, math.rad(90)) -- (local -z = towards the road)
	local bench = Instance.new("Model")
	bench.Name = "GearBench"
	part(bench, "Top", Vector3.new(11, 0.25, 2.6), benchCF * CFrame.new(0, 3, 0), Color3.fromRGB(72, 58, 42), Enum.Material.WoodPlanks)
	for _, sx in ipairs({ -4.8, 4.8 }) do
		for _, a in ipairs({ -18, 18 }) do
			part(bench, "Trestle", Vector3.new(0.2, 3.1, 0.2), benchCF * CFrame.new(sx, 1.45, 0) * CFrame.Angles(math.rad(a), 0, 0), Color3.fromRGB(44, 40, 36), Enum.Material.Metal, deco())
		end
	end
	part(bench, "Tarp", Vector3.new(10.6, 0.05, 2.4), benchCF * CFrame.new(0, 3.15, 0), Color3.fromRGB(36, 40, 38), Enum.Material.Fabric, deco())
	-- the label hanging off the front edge
	local benchSign = part(bench, "Sign", Vector3.new(4.6, 0.7, 0.05), benchCF * CFrame.new(0, 2.5, -1.33), Color3.fromRGB(20, 20, 20), Enum.Material.SmoothPlastic, deco())
	sign(benchSign, Enum.NormalId.Front, {
		{ name = "Title", text = "MODIFICATIONS  -  TAKE TWO", y = 0.08, h = 0.84, color = Color3.fromRGB(200, 60, 50) },
	})
	-- a shaded work lamp hanging over the middle of the bench, on a pole at the back
	part(bench, "LampPole", Vector3.new(0.2, 6.4, 0.2), benchCF * CFrame.new(0, 3.2, 1.2), IRON, Enum.Material.Metal, deco())
	part(bench, "LampArm", Vector3.new(0.15, 0.15, 1.2), benchCF * CFrame.new(0, 6.35, 0.65), IRON, Enum.Material.Metal, deco())
	part(bench, "LampShade", Vector3.new(1.1, 0.45, 1.1), benchCF * CFrame.new(0, 6.15, 0), Color3.fromRGB(40, 44, 40), Enum.Material.Metal, deco())
	local bulb = part(bench, "LampBulb", Vector3.new(0.35, 0.35, 0.35), benchCF * CFrame.new(0, 5.85, 0), Color3.fromRGB(255, 226, 180), Enum.Material.Neon, deco({ CastShadow = false, Shape = Enum.PartType.Ball }))
	local workLight = Instance.new("SpotLight")
	workLight.Face = Enum.NormalId.Bottom
	workLight.Angle = 130
	workLight.Range = 12
	workLight.Brightness = 2.4
	workLight.Color = Color3.fromRGB(255, 226, 186)
	workLight.Shadows = true
	workLight.Parent = bulb
	local fill = Instance.new("PointLight")
	fill.Range = 8
	fill.Brightness = 0.5
	fill.Color = Color3.fromRGB(255, 226, 186)
	fill.Parent = bulb

	-- each rig is a small model of parts laid on a tray; `at` is the tray centre (local space)
	local GLOW = Color3.fromRGB(170, 190, 200)
	local RIGS = {
		chest = function(g, at) -- respiratory rig: twin air tanks on a harness
			for _, x in ipairs({ -0.35, 0.35 }) do
				part(g, "Tank", Vector3.new(1.6, 0.6, 0.6), at * CFrame.new(x, 0.35, 0) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(70, 78, 80), Enum.Material.Metal, deco({ Shape = Enum.PartType.Cylinder }))
			end
			part(g, "Harness", Vector3.new(1.4, 0.12, 0.5), at * CFrame.new(0, 0.12, 0.3), Color3.fromRGB(30, 30, 28), Enum.Material.Fabric, deco())
			part(g, "Valve", Vector3.new(0.3, 0.3, 0.3), at * CFrame.new(0, 0.6, -0.8), Color3.fromRGB(120, 110, 90), Enum.Material.Metal, deco())
		end,
		head = function(g, at) -- sensor array: a headset with a single lens
			part(g, "Band", Vector3.new(1.3, 0.2, 1.1), at * CFrame.new(0, 0.2, 0.1), Color3.fromRGB(34, 36, 38), Enum.Material.Metal, deco())
			part(g, "Lens", Vector3.new(0.18, 0.55, 0.55), at * CFrame.new(0.3, 0.42, -0.55) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(120, 20, 16), Enum.Material.Glass, deco({ Shape = Enum.PartType.Cylinder, Reflectance = 0.2 }))
			part(g, "Antenna", Vector3.new(0.06, 0.8, 0.06), at * CFrame.new(-0.55, 0.65, 0.3), IRON, Enum.Material.Metal, deco())
		end,
		armR = function(g, at) -- striker assembly: a heavy robotic forearm and fist
			part(g, "Forearm", Vector3.new(1.6, 0.5, 0.5), at * CFrame.new(0.1, 0.3, 0.3) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(60, 64, 66), Enum.Material.Metal, deco({ Shape = Enum.PartType.Cylinder }))
			part(g, "Fist", Vector3.new(0.7, 0.6, 0.6), at * CFrame.new(0.1, 0.35, -0.5), Color3.fromRGB(40, 42, 44), Enum.Material.DiamondPlate, deco())
			part(g, "Piston", Vector3.new(0.12, 0.12, 1.2), at * CFrame.new(0.42, 0.55, 0), Color3.fromRGB(150, 140, 120), Enum.Material.Metal, deco())
		end,
		armL = function(g, at) -- bulwark assembly: a forearm with a fold-out shield plate
			part(g, "Forearm", Vector3.new(1.6, 0.45, 0.45), at * CFrame.new(-0.1, 0.28, 0) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(60, 64, 66), Enum.Material.Metal, deco({ Shape = Enum.PartType.Cylinder }))
			part(g, "Shield", Vector3.new(1.2, 0.12, 1.3), at * CFrame.new(0.25, 0.6, 0) * CFrame.Angles(0, 0, math.rad(12)), Color3.fromRGB(78, 74, 66), Enum.Material.DiamondPlate, deco())
		end,
		legs = function(g, at) -- locomotion frame: two knee braces
			for _, x in ipairs({ -0.35, 0.35 }) do
				part(g, "Strut", Vector3.new(0.18, 0.18, 1.7), at * CFrame.new(x, 0.15, 0), Color3.fromRGB(70, 74, 76), Enum.Material.Metal, deco())
				part(g, "Knee", Vector3.new(0.4, 0.4, 0.4), at * CFrame.new(x, 0.2, 0), Color3.fromRGB(40, 42, 44), Enum.Material.Metal, deco({ Shape = Enum.PartType.Ball }))
			end
		end,
	}
	for i, path in ipairs(ModificationConfig.PATHS) do
		local g = Instance.new("Model")
		g.Name = "Rig_" .. path.id
		local x = -4.4 + (i - 1) * 2.2
		local tray = benchCF * CFrame.new(x, 3.2, 0.1)
		local trayPart = part(g, "Tray", Vector3.new(1.9, 0.08, 2), tray, Color3.fromRGB(28, 28, 28), Enum.Material.Metal, deco())
		local build = RIGS[path.id]
		if build then
			build(g, tray * CFrame.new(0, 0.05, 0))
		end
		-- the little status light at the tray's front (StagingClient: off = not owned, dim = owned, red = taken)
		part(g, "Led", Vector3.new(0.18, 0.1, 0.18), tray * CFrame.new(0, 0.06, -0.85), GLOW, Enum.Material.Neon, deco({ CastShadow = false, Transparency = 0.6 }))
		prompt(trayPart, "toggleGear", path.id, path.name, "Take")
		g:SetAttribute("PathId", path.id)
		g.Parent = stations
		bench:SetAttribute("Has_" .. path.id, true)
	end
	bench.Parent = stations

	-- 7c. THE FIELD RADIO: on a crate between the spawns and the hole. Press E to report READY (or take
	-- it back). Beside it a chalk board with everyone's name, ticked when they're ready (per screen).
	local radioCF = C(-5.2, 0, 14.5, math.rad(200))
	local radio = Instance.new("Model")
	radio.Name = "FieldRadio"
	part(radio, "Crate", Vector3.new(2.6, 2, 2), radioCF * CFrame.new(0, 1, 0), Color3.fromRGB(78, 70, 48), Enum.Material.WoodPlanks)
	local set = part(radio, "Set", Vector3.new(1.8, 1.1, 1), radioCF * CFrame.new(0, 2.55, 0), Color3.fromRGB(52, 58, 44), Enum.Material.Metal)
	part(radio, "Dial", Vector3.new(0.5, 0.5, 0.06), radioCF * CFrame.new(-0.45, 2.6, -0.52), Color3.fromRGB(190, 180, 150), Enum.Material.SmoothPlastic, deco())
	part(radio, "Knob", Vector3.new(0.2, 0.2, 0.2), radioCF * CFrame.new(0.4, 2.45, -0.55), Color3.fromRGB(20, 20, 20), Enum.Material.SmoothPlastic, deco({ Shape = Enum.PartType.Ball }))
	part(radio, "Antenna", Vector3.new(0.06, 2.6, 0.06), radioCF * CFrame.new(0.7, 4.3, 0.3) * CFrame.Angles(0, 0, math.rad(-8)), IRON, Enum.Material.Metal, deco())
	part(radio, "Handset", Vector3.new(0.35, 0.3, 0.9), radioCF * CFrame.new(1.1, 2.15, -0.2), Color3.fromRGB(24, 24, 24), Enum.Material.SmoothPlastic, deco())
	local led = part(radio, "Led", Vector3.new(0.16, 0.16, 0.06), radioCF * CFrame.new(0.2, 2.85, -0.52), BLOOD, Enum.Material.Neon, deco({ CastShadow = false, Transparency = 0.5 }))
	local ledLight = Instance.new("PointLight")
	ledLight.Name = "LedLight"
	ledLight.Range = 4
	ledLight.Brightness = 0.6
	ledLight.Color = Color3.fromRGB(255, 60, 40)
	ledLight.Parent = led
	prompt(set, "toggleReady", nil, "FIELD RADIO", "Report ready")
	-- the chalk board (A-frame)
	local boardCF = C(-9.2, 0, 15.4, math.rad(205))
	local board = part(radio, "Board", Vector3.new(3.2, 3.8, 0.15), boardCF * CFrame.new(0, 2.7, 0) * CFrame.Angles(math.rad(-10), 0, 0), Color3.fromRGB(26, 30, 28), Enum.Material.Slate)
	part(radio, "BoardLeg", Vector3.new(0.15, 4.4, 0.15), boardCF * CFrame.new(0, 2.1, 0.8) * CFrame.Angles(math.rad(18), 0, 0), Color3.fromRGB(60, 46, 32), Enum.Material.Wood, deco())
	local lines = { { name = "Title", text = "DESCENT TEAM", y = 0.03, h = 0.13, font = Enum.Font.SpecialElite, color = Color3.fromRGB(220, 216, 204) } }
	for k = 1, 6 do -- (lobbies hold 4; StagingClient fills these in per player)
		table.insert(lines, { name = "Row" .. k, text = "", y = 0.17 + (k - 1) * 0.085, h = 0.075, font = Enum.Font.SpecialElite, align = Enum.TextXAlignment.Left, color = Color3.fromRGB(200, 198, 190) })
	end
	-- the host's difficulty pick, chalked under the team (StagingClient writes and colours it)
	table.insert(lines, { name = "Difficulty", text = "", y = 0.71, h = 0.12, font = Enum.Font.SpecialElite, color = Color3.fromRGB(220, 216, 204) })
	table.insert(lines, { name = "Host", text = "", y = 0.85, h = 0.07, font = Enum.Font.SpecialElite, color = Color3.fromRGB(160, 158, 150) })
	sign(board, Enum.NormalId.Front, lines)
	radio.Parent = stations

	--// 8. THE HOLE OPENING (when the team is ready) ---------------------
	local mouth = part(m, "HoleGlow", Vector3.new(holeHalf * 2, 0.2, holeHalf * 2), CFrame.new(P(0, -3, 0)), Color3.new(0, 0, 0), Enum.Material.SmoothPlastic, { Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false })
	local glow = Instance.new("PointLight")
	glow.Color = Color3.fromRGB(190, 20, 16)
	glow.Range = 22
	glow.Brightness = 0
	glow.Shadows = false
	glow.Parent = mouth

	local area = {
		face = Vector3.new(0, 0, -1),
		centre = origin * CFrame.new(0, 0, 0),
		half = Vector3.new(FACADE_X + 1, 30, WALK_Z + 3),
		spawns = {},
		prompts = prompts,
		-- where each player's own coffin lies, hauled up and left on the pavements (StagingService, CoffinService)
		coffins = {
			C(14.1, 0.5, 27.6), C(14.1, 0.5, 36.8), C(2.6, 0, 42.5, math.rad(14)), C(-3.4, 0, 48, math.rad(-20)), C(3, 0, 53, math.rad(80)), C(-14.1, 0.5, 51),
		},
		model = m,
	}
	-- spawns: two rows across the road, a little way up the street from the hole
	for row = 0, 1 do
		for col = -2, 2 do
			table.insert(area.spawns, P(col * 3.4 + row * 1.7, 0, 30 + row * 4))
		end
	end

	function area.onAllReady()
		-- the tape comes down, the hole breathes red
		for _, c in ipairs(tape:GetChildren()) do
			if c:IsA("BasePart") then
				local t = TweenService:Create(c, TweenInfo.new(0.6), { Transparency = 1 })
				t:Play()
				task.delay(0.7, function()
					c:Destroy()
				end)
			end
		end
		TweenService:Create(glow, TweenInfo.new(2.2, Enum.EasingStyle.Sine), { Brightness = 3 }):Play()
		local steam = m:FindFirstChild("HoleMouth") and m.HoleMouth:FindFirstChild("Steam")
		if steam then
			steam.Rate = 18
			steam.Color = ColorSequence.new(Color3.fromRGB(150, 110, 110))
		end
	end

	function area.openForJump()
		for _, g in ipairs(guardParts) do
			g:Destroy()
		end
		for _, c in ipairs(tape:GetChildren()) do
			c:Destroy()
		end
	end

	return area
end

return ParisStreetBuilder
