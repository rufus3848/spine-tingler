--[[
	SPINETINGLER - The catacomb and cave kit (server)
	------------------------------------------------------------
	ModuleScript in ServerScriptService, used only by TombGenerator. It places the Blender meshes in
	ServerStorage.CatacombKit (place file only). Every mesh's pivot is its sculpt's own origin:
	- wall bays (Wall*, Pass*): foot of the wall, in the middle; the relief faces +Z (into the room)
	- props: on the floor, in the middle; fronts face -Z
	- cave sections (Cave<Straight|Corner><Kind>): a whole 90-stud cell, centre of the floor. Straight runs
	  south to north, Corner south to east; they are turned to fit the route. NO ROOTS in the caves.
	Materials: MaterialService variants TombStone, TombFlags, CaveEarth, CaveFloor, CaveStone.
	TombGenerator fills in Kit.use (its helper functions) before it builds anything.
]]

local ServerStorage = game:GetService("ServerStorage")
local CollectionService = game:GetService("CollectionService")

local Kit = {}
local folder = ServerStorage:WaitForChild("CatacombKit")
local H -- TombGenerator's helpers: mk, deco, prop, floorProp, skull, femur, flame, up, R, rng, emitter, dirtFall, drip, bones
function Kit.use(helpers)
	H = helpers
end

-- a copy of `name` standing at `cf`. scale: a number or a Vector3 along the sculpt's own axes
function Kit.place(parent, name, cf, scale, solid)
	local p = folder[name]:Clone()
	local off = p.PivotOffset:Inverse()
	local s = typeof(scale) == "number" and Vector3.one * scale or scale or Vector3.one
	p.Size *= s
	p.CFrame = cf * CFrame.new(off.Position * s) * off.Rotation
	p.CanCollide, p.CanQuery = solid == true, solid == true
	p.Parent = parent
	return p
end

--// THE TOMBS -------------------------------------------------------
Kit.BAYS = { -30.75, -10.25, 10.25, 30.75 } -- the middles of a wall's four bays (studs from its middle)
Kit.ALCOVE_HALF, Kit.ALCOVE_TOP, Kit.ALCOVE_DEPTH = 6.1, 12, 3 -- the hole TombGenerator leaves in the wall behind an alcove
local BONES = { "WallBones", "WallBones", "WallCross", "WallHeart" }

-- which bay of which wall gets the burial alcove, or nil. wide: something stands against the middle of a wall
function Kit.pickAlcove(entrance, exit, open, wide)
	local sides = {}
	for s = 0, 3 do
		if s ~= entrance and s ~= exit and not open[s] then
			table.insert(sides, s)
		end
	end
	if #sides == 0 then
		return nil
	end
	return { side = sides[H.rng:NextInteger(1, #sides)], along = Kit.BAYS[wide and (H.rng:NextInteger(0, 1) * 3 + 1) or H.rng:NextInteger(1, 4)] }
end

-- the four walls' stonework. base(s): the frame at the foot of wall s, its middle, +Z into the room.
-- niches: every bay is burial niches. collider(s, along, span, depth) keeps people out of the relief
function Kit.walls(m, base, entrance, exit, open, alcove, niches, decay, collider)
	for s = 0, 3 do
		if open and open[s] then
			continue
		end
		local foot, door, last = base(s), s == entrance or s == exit, nil
		if door then
			Kit.place(m, "WallDoor", foot)
		end
		for i, along in ipairs(Kit.BAYS) do
			if door and (i == 2 or i == 3) then
				continue
			end
			local name
			if alcove and alcove.side == s and alcove.along == along then
				Kit.place(m, "WallAlcove", foot * CFrame.new(along, 0, 0))
				Kit.place(m, "Alcove", foot * CFrame.new(along, 0, 0), nil, true)
				continue
			elseif niches then
				name = "WallNiche"
			else
				repeat
					local r = H.rng:NextNumber()
					name = r < 0.1 + 0.35 * decay and "WallBroken" or r < 0.6 and BONES[H.rng:NextInteger(1, #BONES)] or r < 0.7 and "WallNiche" or r < 0.86 and "WallHague" or "WallAshlar"
				until name ~= last
			end
			last = name
			Kit.place(m, name, foot * CFrame.new(along, 0, 0))
			collider(s, along, 20.5, table.find(BONES, name) and 1.8 or 1)
		end
	end
end

-- the quarry roof: four slabs of fissured limestone between two crossing stone ribs. hole: room 1, where the
-- intro cuts its shaft through the south half (those two slabs and the ribs stay out of its way)
function Kit.ceiling(m, C, height, hole)
	for _, sx in ipairs({ -1, 1 }) do
		for _, sz in ipairs({ -1, 1 }) do
			if not (hole and sz == 1) then
				local at = CFrame.new(C + Vector3.new(sx * 20.5, height, sz * 20.5)) * CFrame.Angles(0, H.rng:NextInteger(0, 3) * math.pi / 2, 0)
				Kit.place(m, "CeilTile", at * CFrame.fromMatrix(Vector3.new(0, 0, -20.5), Vector3.xAxis, Vector3.zAxis))
			end
		end
		if not hole then
			Kit.place(m, "CeilRib", CFrame.new(C + Vector3.new(sx * 20.5, height - 2.3, 0)))
			Kit.place(m, "CeilRib", CFrame.new(C + Vector3.new(0, height - 2.32, sx * 20.5)) * CFrame.Angles(0, math.pi / 2, 0))
		end
	end
end

-- an alcove with a coffin in it is lit; an empty one holds what was left behind
function Kit.dressAlcove(m, foot, taken)
	for _, sx in ipairs({ -1, 1 }) do
		local at = (foot * CFrame.new(sx * 4.6, 0.64, 1.2)).Position
		local c = H.floorProp(m, "Candles", at, CFrame.Angles(0, H.R(0, 6.28), 0), 1.2)
		if c and taken then
			H.flame(m, at + H.up(c.Size.Y - 0.06), 0.4)
		end
	end
	if not taken then
		H.floorProp(m, "BonePile", (foot * CFrame.new(H.R(-1.5, 1.5), 0.6, -0.7)).Position, CFrame.Angles(0, H.R(0, 6.28), 0), 3.6)
		for _ = 1, 3 do
			H.femur(m, foot * CFrame.new(H.R(-3.4, 3.4), 0.84, H.R(0.6, 1.5)) * CFrame.Angles(0, H.R(0, 6.28), 0), H.R(1.8, 2.4), 0.36)
		end
	end
end

--// THE CAVES -------------------------------------------------------
-- r, ry: the middle's half width and half height. p: how each half of the route wanders (amplitude and three
-- phases, twice). b: the hollows that make the middle (x, y, z, r, ry...). Same numbers the meshes were made from.
local CAVES = {
	CaveStraightKnot = { p = { 4.47,3.65,2.73,3.48,3.54,0.19,5.55,4.68 }, r = 7.2, ry = 4.6, b = { 0,3.5,0,7.2,4.6,-1.7,3,3.6,4,3.5,-3.8,3,1.1,4.3,3.6 } },
	CaveStraightHollow = { p = { -6.5,5.93,5.01,3.07,4.84,2.01,1.42,5.54 }, r = 10.8, ry = 6.9, b = { 0,5.8,0,10.8,6.9,5.9,4.8,0,6.1,5.8,3,4.8,-5.1,6.4,4.8,-1.5,4.8,5.8,5.9,5.1,-3.9,4.8,-4.5,6.1,5 } },
	CaveStraightCollapsed = { p = { 6.08,2.89,3.97,3.2,4.64,0.06,0.06,0.74 }, r = 10.4, ry = 6.1, b = { 0,5,0,10.4,6.1,3.6,4.2,-4.4,6.4,4.4,-3,4.2,-4.8,6.2,4.7,-5.4,4.2,-2,5.3,4.3,1.1,4.2,5.6,6.6,4.5 }, heap = Vector3.new(-7.5, 0, 1.1) },
	CaveStraightMud = { p = { 6.36,1.3,4.99,0.44,4.72,2.45,5.67,0.26 }, r = 11, ry = 5.2, b = { 0,4.1,0,11,5.2,5.8,3.5,-1.7,6.5,3.4,3,3.5,-5.3,5.7,4.3,0.7,3.5,-6,7,3.7,6,3.5,-0.5,6.9,3.6 } },
	CaveStraightBuried = { p = { 5.66,3.32,3.59,2.27,6.06,4.19,1.71,1.62 }, r = 11.6, ry = 5.6, b = { 0,4.5,0,11.6,5.6,-1.2,3.8,-6.3,6,4.1,-5.2,3.8,-3.7,6.6,3.4,4.1,3.8,4.9,7.9,4.5,1.1,3.8,6.3,7.7,3.7 }, burrows = { Vector3.new(19.4, 0, 7.1), Vector3.new(-20.6, 0, -0.2), Vector3.new(-19.3, 0, -7.2) } },
	CaveStraightStation = { p = { 3.63,0.93,5.94,0.93,-4.36,3.96,2.36,1.2 }, r = 10, ry = 7, b = { 0,5.9,0,10,7,5.3,4.8,1.4,5.9,4.5,5.5,4.8,-0.4,5.3,4.3,3.7,4.8,-4.1,6.1,5.3,-4.6,4.8,-3,5.7,5.8 }, station = Vector3.new(1, 0, 0) },
	CaveCornerKnot = { p = { 3.51,2.23,2.91,0.01,5.64,5.62,1.15,2.85 }, r = 7.2, ry = 4.6, b = { 0,3.5,0,7.2,4.6,4,3,0.1,4.6,3.2,-3.9,3,0.4,3.6,2.9 } },
	CaveCornerHollow = { p = { 4.21,1.85,2.79,2.4,5.48,0.54,1.64,3.48 }, r = 10.8, ry = 6.9, b = { 0,5.8,0,10.8,6.9,0.5,4.8,5.9,6.4,4.7,-5.8,4.8,1.3,6.2,4.8,-4.2,4.8,4.2,6,4.6,-5.5,4.8,-2.3,6.8,5.4 } },
	CaveCornerCollapsed = { p = { 4.72,0.06,0,3.38,-4.87,1.64,0.71,0.74 }, r = 10.4, ry = 6.1, b = { 0,5,0,10.4,6.1,-4.8,4.2,3.1,6.3,3.7,5.7,4.2,0,6.2,4.5,-5.7,4.2,-0.2,7,4.8,-3.4,4.2,4.6,6.6,4.7 }, heap = Vector3.new(-5, 0, -5.8) },
	CaveCornerMud = { p = { 4.02,2.16,1.02,2.99,-4.88,0.23,1.24,2.74 }, r = 11, ry = 5.2, b = { 0,4.1,0,11,5.2,2.8,3.5,5.4,6.7,3.6,2.9,3.5,5.3,6.5,3.8,-4,3.5,-4.5,6.1,3.4,4.3,3.5,4.2,7.4,3.4 } },
	CaveCornerBuried = { p = { 5.24,5.3,2.08,4.99,-5.88,4.84,5.75,4.12 }, r = 11.6, ry = 5.6, b = { 0,4.5,0,11.6,5.6,-5.6,3.8,-3,7.8,4.6,-3.6,3.8,5.2,7.5,3.4,-6.4,3.8,-0.5,7.8,4,2,3.8,-6.1,6.2,4.2 }, burrows = { Vector3.new(-20.6, 0, -0.2), Vector3.new(-15.6, 0, -13.4), Vector3.new(-3.3, 0, -20.3) } },
	CaveCornerStation = { p = { 4.02,1.1,4.12,0.01,-5.76,2.48,3.09,1.53 }, r = 10, ry = 7, b = { 0,5.9,0,10,7,2.5,4.8,4.9,5.1,4.5,-2.1,4.8,-5.1,5,4.4,-2.6,4.8,4.9,6.3,4.7,3.3,4.8,-4.4,5.3,5.1 }, station = Vector3.new(0, 0, -1) },
}
local CHAMBERS = { "Hollow", "Collapsed", "Mud", "Buried" }
local SHELL = "CaveShell" -- tag on everything solid in a cave: the monsters feel for the earth with it
local EARTH_BEHIND = 1.3 -- studs between the mesh and the terrain packed behind it

-- the route through a section: points { p, r, ry, perp, a } (a: 0 at the mouth, 1 in the middle), in its own frame
local function route(name)
	local P, list = CAVES[name].p, {}
	for e = 0, 1 do
		local d = e == 0 and Vector3.zAxis or name:find("Straight") and -Vector3.zAxis or Vector3.xAxis
		local perp, w, p1, p2, p3 = Vector3.new(d.Z, 0, -d.X), P[e * 4 + 1], P[e * 4 + 2], P[e * 4 + 3], P[e * 4 + 4]
		for k = 0, 30 do
			local a = k / 30
			local bend, open = math.sin(math.pi * math.clamp((a - 0.06) / 0.94, 0, 1)), math.min(a * 6, 1)
			table.insert(list, {
				p = d * 45 * (1 - a) + perp * (bend * w + bend * math.sin(a * 9 + p1) * 1.1),
				r = 4.5 + open * (-0.55 + 0.75 * math.sin(a * 11 + p2)),
				ry = math.max(4.1 + open * (-0.15 + 0.55 * math.sin(a * 8 + p3)), 3.75),
				perp = perp, a = a,
			})
		end
	end
	return list
end

-- a place for an ore deposit in cave `room`: set into the side wall at its foot, facing the tunnel, so there
-- is always ORE_PASS left to walk by. Returns pos, look (out of the wall), or nil
local ORE_HALF, ORE_SUNK, ORE_PASS = 2.9, 1.4, 4.7
local built = setmetatable({}, { __mode = "k" }) -- [room model] = { cf, points, feel }
function Kit.oreSpot(room)
	local b = built[room]
	if not b then
		return nil
	end
	local pt = b.points[H.rng:NextInteger(6, 31) + H.rng:NextInteger(0, 1) * 31]
	local side = pt.perp * (H.rng:NextNumber() < 0.5 and -1 or 1)
	local at = b.feel(pt.p + H.up(1.6), side * 14)
	local across = b.feel(pt.p + H.up(1.6), side * -14)
	if not (at and across) or (at - across).Magnitude - (ORE_HALF - ORE_SUNK) < ORE_PASS then
		return nil
	end
	local out = b.cf:VectorToWorldSpace(side)
	local floor = b.feel(b.cf:PointToObjectSpace(at - out * 1.2) + H.up(0.5), H.up(-5))
	if not floor then
		return nil
	end
	local pos = at + out * ORE_SUNK
	return Vector3.new(pos.X, floor.Y, pos.Z), -out
end

-- the line down the middle of cave `room`'s tunnel, way in to way out, on its floor (world points), or nil. CaveNav uses it
function Kit.tunnelRoute(room)
	local name, cf = room:GetAttribute("RouteName"), room:GetAttribute("RouteCF")
	local shell = room:FindFirstChild("CaveSection")
	if not (name and cf and shell) then
		return nil
	end
	local floors = {}
	for _, p in ipairs(shell:GetChildren()) do
		if p.Name == "CaveFloorSolid" then
			table.insert(floors, p)
		end
	end
	local ray = RaycastParams.new()
	ray.FilterType = Enum.RaycastFilterType.Include
	ray.FilterDescendantsInstances = floors
	local pts, list = route(name), {}
	for i = 1, 62 do -- (the first half of the list is one mouth to the middle, the second the other mouth to the middle)
		local p = cf * (i <= 31 and pts[i] or pts[94 - i]).p
		local hit = workspace:Raycast(p + Vector3.new(0, 3, 0), Vector3.new(0, -8, 0), ray)
		p = hit and hit.Position or p
		if #list == 0 or (p - list[#list]).Magnitude > 0.2 then
			table.insert(list, p)
		end
	end
	if room:GetAttribute("RouteFlip") then
		for i = 1, #list // 2 do
			list[i], list[#list + 1 - i] = list[#list + 1 - i], list[i]
		end
	end
	return list
end

-- One cave cell. Returns where to put a player down in it (on the route, part way in). carve(C, holes): TombGenerator packs the cell with terrain, minus the holes ({ c, r, ry }).
-- The terrain is never seen; it keeps the void out, and the ore and the monsters read it.
function Kit.cave(m, C, entrance, exit, station, chamberChance, carve, container)
	local from = entrance or (exit + 2) % 4
	local turn = (exit - from) % 4
	local shape = turn == 2 and "Straight" or "Corner"
	local quarter = (turn == 1 or (turn == 2 and H.rng:NextNumber() < 0.5)) and exit - 2 or from - 2
	local kind = station and "Station" or H.rng:NextNumber() < chamberChance and CHAMBERS[H.rng:NextInteger(1, #CHAMBERS)] or "Knot"
	local name = "Cave" .. shape .. kind
	local spec, cf = CAVES[name], CFrame.new(C) * CFrame.Angles(0, -quarter * math.pi / 2, 0)
	local chamber = table.find(CHAMBERS, kind) and kind or nil
	m:SetAttribute("Chamber", chamber and chamber .. " Chamber" or nil)

	local points = route(name)
	local holes = {}
	local function hole(c, r, ry)
		table.insert(holes, { c = cf * c, r = r + EARTH_BEHIND, ry = ry + EARTH_BEHIND })
	end
	for _, pt in ipairs(points) do
		hole(pt.p + H.up(pt.ry - 1.05), pt.r, pt.ry + 0.7)
	end
	for i = 1, #spec.b, 5 do
		hole(Vector3.new(spec.b[i], spec.b[i + 1], spec.b[i + 2]), spec.b[i + 3], spec.b[i + 4])
	end
	for _, b in ipairs(spec.burrows or {}) do
		for k = 0, 4 do
			hole(b * (0.46 + k * 0.17) + H.up(3), 3.7, 3.4)
		end
	end
	if spec.station then
		local t = Vector3.new(spec.station.Z, 0, spec.station.X)
		for k = -1, 1 do
			hole(spec.station * 10 + t * k * 5 + H.up(7.2), 9, 9.5)
		end
	end
	carve(C, holes)

	local shell = folder[name]:Clone()
	shell.Name = "CaveSection"
	shell:PivotTo(cf)
	for _, p in ipairs(shell:GetChildren()) do
		if p.CanCollide then
			CollectionService:AddTag(p, SHELL)
		end
	end
	shell.Parent = m
	m.Parent = container -- (rays only feel what's in the world)

	local ray = RaycastParams.new()
	ray.FilterType = Enum.RaycastFilterType.Include
	ray.FilterDescendantsInstances = { shell }
	local function feel(p, dir)
		local r = workspace:Raycast(cf * p, cf:VectorToWorldSpace(dir), ray)
		if r then
			return r.Position, r.Normal
		end
		return nil
	end
	built[m] = { cf = cf, points = points, feel = feel }
	local R, up = H.R, H.up
	local function along(a0, a1)
		local pt
		repeat
			pt = points[H.rng:NextInteger(1, #points)]
		until pt.a >= a0 and pt.a <= a1
		return pt
	end
	local function inChamber(inner)
		local a = R(0, math.pi * 2)
		return Vector3.new(math.cos(a), 0, math.sin(a)) * spec.r * R(0, inner)
	end
	local function spin()
		return CFrame.Angles(0, R(0, 6.28), 0)
	end
	local function boulder(at, normal, size)
		Kit.place(m, "Boulder" .. H.rng:NextInteger(1, 3), CFrame.new(at - normal * size * 0.45) * CFrame.Angles(R(0, 6), R(0, 6), R(0, 6)), size)
	end

	if spec.station then
		local side = cf:VectorToWorldSpace(spec.station)
		m:SetAttribute("OreStationCF", CFrame.lookAt(C + side * 12.5, C + side * 11.5))
	end

	-- stones bedded in the walls, old props holding the roof up, earth sifting down
	for _ = 1, 9 do
		local pt = along(0.08, 0.85)
		local at, n = feel(pt.p + up(R(0.8, 4.5)), (pt.perp * (H.rng:NextNumber() < 0.5 and -1 or 1) + up(R(-0.3, 0.4))) * 20)
		if at then
			boulder(at, n, R(0.35, 0.75))
		end
	end
	local function timber(pt)
		Kit.place(m, "CaveTimber", cf * CFrame.fromMatrix(pt.p, pt.perp, Vector3.yAxis) * CFrame.Angles(0, 0, R(-0.05, 0.05)), Vector3.new((pt.r * 2 - 0.2) / 8.6, (pt.ry * 2 - 0.9) / 7.7, 1))
	end
	for _ = 1, H.rng:NextInteger(1, 2) do
		timber(along(0.2, 0.65))
	end
	timber(points[quarter % 4 == (from - 2) % 4 and 33 or 2]) -- (over the join with the next cell)
	for _ = 1, H.rng:NextInteger(1, 2) do
		local top = feel(along(0, 1).p + up(2), up(30))
		if top then
			H.dirtFall(m, top, R(1.5, 4))
		end
	end
	-- bones half buried in the floor, and sticking out of the walls
	for _ = 1, H.bones(10) do
		local pt = along(0, 1)
		local f = feel(pt.p + pt.perp * R(-0.5, 0.5) * pt.r + up(2), up(-6))
		if f and H.rng:NextNumber() < 0.6 then
			H.femur(m, CFrame.new(f) * CFrame.Angles(R(-0.4, 0.4), R(0, 6.28), R(-0.3, 0.3)), R(1.8, 2.8), 0.36)
		elseif f then
			H.skull(m, f + up(0.15), Vector3.new(R(-1, 1), R(0.2, 1), R(-1, 1)).Unit, 1, true, false)
		end
	end
	for _ = 1, H.bones(10) do
		local pt = along(0.05, 1)
		local at, n = feel(pt.p + up(R(1, 4.5)), pt.perp * (H.rng:NextNumber() < 0.5 and -20 or 20))
		if at and H.rng:NextNumber() < 0.6 then
			H.femur(m, CFrame.lookAt(at, at + n) * CFrame.Angles(0, math.pi / 2, 0) * CFrame.Angles(R(-0.4, 0.4), 0, 0), R(1.6, 2.6), 0.36)
		elseif at then
			H.skull(m, at - n * 0.15, (n + Vector3.new(R(-0.4, 0.4), R(-0.3, 0.3), R(-0.4, 0.4))).Unit, 1.05, true, false)
		end
	end
	if H.rng:NextNumber() < 0.3 then -- a candle someone left: the only light down here
		local pt = along(0.15, 0.85)
		local f = feel(pt.p + pt.perp * pt.r * 0.45 + up(2), up(-6))
		local c = f and H.floorProp(m, "Candles", f, spin(), 1.3)
		if c then
			H.flame(m, f + up(c.Size.Y - 0.06), 0.3)
		end
	end
	-- (the route bends, so the spot is taken from it, not from a straight line through the cell)
	local stand = points[quarter % 4 == (from - 2) % 4 and 17 or 48] -- (the way in is the section's first half, or its second)
	local safe = CFrame.lookAt(cf * stand.p + up(3.5), Vector3.new(C.X, C.Y + 3.5, C.Z))
	m:SetAttribute("SafeSpot", cf * stand.p)
	-- (what Kit.tunnelRoute needs to find the way through again)
	m:SetAttribute("RouteName", name)
	m:SetAttribute("RouteCF", cf)
	m:SetAttribute("RouteFlip", quarter % 4 ~= (from - 2) % 4)
	if not chamber then
		return safe
	end

	H.emitter(m, "Dust", CFrame.new(C + up(spec.ry * 0.7)), Vector3.new(spec.r * 1.5, spec.ry, spec.r * 1.5), {
		Shape = Enum.ParticleEmitterShape.Box,
		ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume,
		Rate = 4,
		Lifetime = NumberRange.new(6, 9),
		Speed = NumberRange.new(0.05, 0.25),
		SpreadAngle = Vector2.new(180, 180),
		Size = NumberSequence.new(0.06),
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.3, 0.6), NumberSequenceKeypoint.new(1, 1) }),
		Color = ColorSequence.new(Color3.fromRGB(150, 128, 100)),
	})
	if chamber == "Collapsed" then
		for _ = 1, 9 do
			local f, n = feel(spec.heap + Vector3.new(R(-5, 5), 8, R(-5, 5)), up(-12))
			if f then
				boulder(f, n * -0.4, R(0.4, 1))
			end
		end
		local f = feel(spec.heap + up(8), up(-12))
		if f then -- the props that didn't hold
			Kit.place(m, "CaveTimber", CFrame.new(f - up(2.2)) * spin() * CFrame.Angles(R(0.9, 1.2), 0, R(-0.3, 0.3)), 0.75)
		end
		local top = feel(spec.heap * 0.8 + up(5), up(30))
		if top then
			H.dirtFall(m, top, 8)
		end
	elseif chamber == "Mud" then
		for _ = 1, H.rng:NextInteger(3, 5) do
			local f = feel(inChamber(0.7) + up(3), up(-8))
			if f then
				H.mark(m, "Puddle", f, R(4, 8), Color3.fromRGB(34, 25, 17), 0.45, true)
				local top = feel(cf:PointToObjectSpace(f) + up(1), up(30))
				if top then
					H.drip(m, top)
				end
			end
		end
	elseif chamber == "Hollow" then
		for _ = 1, 6 do
			local f, n = feel(inChamber(0.85) + up(3), up(-8))
			if f and (f - C).Magnitude > 6 then
				boulder(f, n, R(0.5, 1.2))
			end
		end
		local top = feel(inChamber(0.4) + up(5), up(30))
		if top then
			H.drip(m, top)
		end
	else
		-- Buried: what's left of whoever was digging down here, at the blind ends of their burrows
		for i, b in ipairs(spec.burrows) do
			local f = feel(b * 0.85 + up(2), up(-6))
			if not f then
				continue
			end
			if i == 1 then
				H.prop(m, "Lantern", CFrame.new(f + up(0.42)) * CFrame.Angles(0, R(0, 6.28), 0) * CFrame.Angles(0, 0, math.pi / 2), 1.6) -- (lying on its side)
				H.prop(m, "CaveShovel", CFrame.new(f + up(1.25) + spin().LookVector * 1.6) * spin() * CFrame.Angles(0.35, 0, 0), 3.6) -- (stuck in the earth)
			end
			for _ = 1, H.bones(8) do
				H.skull(m, f + Vector3.new(R(-1.5, 1.5), 0.3, R(-1.5, 1.5)), Vector3.new(R(-1, 1), R(-0.2, 0.6), R(-1, 1)).Unit, 1, true, H.rng:NextNumber() < 0.5)
			end
		end
		for _, what in ipairs({ "Crate", "Barrel" }) do
			local f = feel(inChamber(0.3) + spec.burrows[2] * 0.3 + up(3), up(-8))
			if f then
				H.floorProp(m, what, f - up(0.4), CFrame.Angles(R(-0.2, 0.2), R(0, 6.28), R(-0.2, 0.2)), R(2.5, 3), true)
			end
		end
	end
	return safe
end

-- self-check: every section the code can ask for is in the place, mesh and collision
for name in pairs(CAVES) do
	assert(folder:FindFirstChild(name) and folder[name]:FindFirstChild("CaveWall"), "CatacombKit: missing " .. name)
end

return Kit
