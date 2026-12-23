--[[
	DeepDress: turns a junction of DeepLayout into stone. What to draw, what's solid, where things lie.
	------------------------------------------------------------
	ModuleScript in ReplicatedStorage. Used by the server (solid parts, fossils, faces) and by every screen (the meshes),
	from the same numbers, so what you see is what you bump into. Everything is relative to the layout's origin.

	build(layout, node) -> {
		draw   = { { kit piece, CFrame, scale } }   pieces of ReplicatedStorage.DeepKit (front = -Z, origin at the foot)
		solid  = { { size, CFrame, cylinder? } }
		drips  = { Vector3 }   where water comes through the roof
		finds  = { CFrame }    where a fossil could lie
		face   = { piece, CFrame, normal }   (one that can be woken)
	}
]]

local DeepConfig = require(script.Parent:WaitForChild("DeepConfig"))
local DeepLayout = require(script.Parent:WaitForChild("DeepLayout"))

local DeepDress = {}

-- the kit's walls come in pairs, 1 and 2, whose edges run on into each other for ever (assets/DeepCatacombs/source/tiles.py): laid in
-- order they are one wall. So never stretch, turn or shuffle them. Floors and roofs repeat the same way, every TILE studs
local PIECE, TILE = 8, 12
local FACES = { "FaceA", "FaceB", "FaceC", "FaceD", "FaceE" }
local UP = Vector3.yAxis
local ONE = Vector3.one

local function flat(v)
	return Vector3.new(v.X, 0, v.Z)
end

function DeepDress.build(layout, node)
	local draw, solid, drips, finds = {}, {}, {}, {}
	local out = { draw = draw, solid = solid, drips = drips, finds = finds, face = nil }
	local c, R = node.pos, node.radius
	local seed = layout.seed
	local n = 0
	local function rnd(a, b) -- (the same numbers in the same order everywhere)
		n += 1
		local r = DeepLayout.hash(seed, node.x, node.y, 100 + n)
		return a and a + (b - a) * r or r
	end
	local function put(piece, cf, scale)
		table.insert(draw, { piece, cf, scale or ONE })
	end
	local function block(size, cf, round)
		table.insert(solid, { size, cf, round })
	end
	local root = node.poi == "Root"

	--// WALLS. They stand upright on one level base for the whole passage, however its floor slopes: the pattern runs through its middle
	-- unbroken, and what's below the floor or above the roof is in the rock. Wherever two walls turn a corner INTO the hollow a stack of
	-- dressed stone (Quoin) stands on it, as the quarrymen built them: two raw edges never meet in the open
	local walls = {}
	for _, w in layout:walls(node) do
		local last = walls[#walls]
		if last and w.arm and last.arm == w.arm and last.n:Dot(w.n) > 0.999 and (last.b - w.a).Magnitude < 0.01 then
			last.b, last.top, last.foot = w.b, math.max(last.top, w.top), math.min(last.foot, w.foot) -- (one side of a passage, cut where its floor begins to slope)
		else
			table.insert(walls, table.clone(w))
		end
		local along = flat(w.b) - flat(w.a)
		local mid, h = (flat(w.a) + flat(w.b)) / 2, w.top - w.foot
		block(Vector3.new(along.Magnitude + 0.7, h + 6, 1.6), CFrame.lookAt(mid - w.n * 0.8 + UP * (w.foot + h / 2), mid + UP * (w.foot + h / 2)))
	end
	-- the corners: where walls end (a passage's far end, its middle, isn't one)
	local corners = {}
	for _, w in walls do
		w.ends = {}
		for e = 1, 2 do
			local p, away = flat(e == 1 and w.a or w.b), (flat(w.b) - flat(w.a)).Unit * (e == 1 and 1 or -1)
			if not (w.arm and e == 1) then
				local c0
				for _, q in corners do
					if (q.p - p).Magnitude < 0.31 then
						c0 = q
					end
				end
				if not c0 then
					c0 = { p = p, walls = {} }
					table.insert(corners, c0)
				end
				table.insert(c0.walls, { w = w, away = away })
				w.ends[e] = c0
			end
		end
	end
	local function quoin(at, face, foot, top, s)
		local rows = top - foot > 13 and 2 or 1
		for row = 0, rows - 1 do -- (the one on top turned half round: not the same stones twice)
			put("Quoin", CFrame.lookAlong(at + UP * (foot + row * (top - foot) / rows), face) * CFrame.Angles(0, row * math.pi, 0), Vector3.new(s, (top - foot) / rows / 10, s))
		end
	end
	for _, q in corners do
		local w1, w2 = q.walls[1], q.walls[2]
		local arm, other = w1.w.arm and w1 or w2, w1.w.arm and w2 or w1
		-- (how far the second wall falls away behind the first: over 0 the corner stands in the hollow)
		q.out = w2 and -w2.away:Dot(w1.w.n) or 1
		if q.out > 0.12 then
			q.stone = true
			local top = (node.poi == "Fontis" and node.height + 3 or node.height) + 0.6
			if arm and not (other and other.w.arm) then
				-- a passage's mouth: square to the passage, a hand's breadth proud of both walls
				quoin(q.p - arm.w.n * 0.85 + arm.away * 0.85, arm.w.n, c.Y - 1.2, c.Y + top, 1)
			else
				-- (two passages meeting in a point, or the chamber's own wall: set back along the middle of the corner)
				local n = w2 and (w1.w.n + w2.w.n) or w1.w.n
				quoin(q.p - n.Unit * 0.75, n.Unit, c.Y - 1.2, c.Y + top, arm and 0.75 or 1)
			end
		end
	end
	local laid = 0 -- pieces laid since the pattern last started: it runs on round the chamber's corners
	for _, w in walls do
		local dir = (flat(w.b) - flat(w.a)).Unit
		local function past(e)
			-- a corner of stone covers its end; into a corner that points away from you it runs on, behind the other wall
			local q = w.ends[e]
			return q and (q.stone and -0.35 or 0.9) or (w.arm and w.arm.blocked and 0.3 or 0)
		end
		local bend = 0
		if w.arm and not w.arm.blocked and not w.arm.entry then
			-- the passage's middle, where it may turn: the wall on the outside of the turn runs on a little, the one inside gets a stone
			local a = w.arm
			local on = a.stopN * (2 * a.stopN:Dot(a.dir)) - a.dir
			bend = on:Dot(w.n)
			if bend < -0.06 and a.first then
				local n = (w.n - a.stopN * w.n:Dot(a.stopN)).Unit
				local foot, top = layout:reach(node, a)
				quoin(flat(w.a) - n * 0.8, n, math.max(foot, a.y - 1.5), a.y + a.height + 0.6, 1)
			end
		end
		local a, b = flat(w.a) - dir * (w.arm and bend > 0.06 and 0.6 or past(1)), flat(w.b) + dir * past(2)
		local long = (b - a):Dot(dir)
		if long < 0.7 then
			continue -- (the stones at its ends stand shoulder to shoulder)
		end
		local foot, top = c.Y - 1.3, c.Y + node.height + 1
		if w.arm then
			foot, top = layout:reach(node, w.arm)
			laid = 0 -- (from the middle, where the other junction's half starts too: the two meet at the same edge)
		end
		local rows = math.max(1, math.ceil((top - foot) / 12.5))
		local tall = (top - foot) / rows
		local face = CFrame.lookAt(Vector3.zero, w.n)
		local at = function(t)
			return face + a + dir * (long * t) + UP * foot
		end
		if long < 4.6 then
			-- too short for a tile of the rough wall (it would be squeezed): built up in cut stone
			for row = 0, rows - 1 do
				put("Pier", at(0.5) * CFrame.new(0, row * tall, 0.95), Vector3.new((long + 0.3) / 4, tall / 10, 1))
			end
			continue
		end
		local count = math.max(1, math.floor(long / PIECE + 0.5))
		local side = face.RightVector:Dot(dir) > 0 and 1 or -1
		for i = 1, count do
			local which = (side < 0 and laid + i - 1 or -laid - i) % 2 + 1
			for row = 0, rows - 1 do
				put("Wall" .. w.style .. which, at((i - 0.5) / count) * CFrame.new(0, row * tall, DeepLayout.INSET), Vector3.new(long / count / PIECE, tall / 10, w.arm and w.arm.half < 2.2 and 0.6 or 0.85))
			end
		end
		laid += count
	end

	--// FLOORS AND ROOFS
	-- a square patch of tiles over the chamber; `hole` leaves the middle open (the well)
	local span = R * 1.12 * 2 + 1.6
	local turn = CFrame.Angles(0, node.arms[1] and -node.arms[1].theta or 0, 0)
	local rubbly = node.poi == "Cavein" or node.poi == "Fontis" or node.poi == "Quarry"
	local floorPiece = rubbly and "Rubble" or "Floor"
	local roofPiece = (rubbly or node.poi == "PillarHall") and "RoofBroken" or "Roof"
	local tiles = math.max(1, math.ceil(span / 13.5))
	if root then
		tiles = 3
	end
	local size = span / tiles
	for i = 1, tiles do
		for j = 1, tiles do
			local x, z = (i - 0.5) * size - span / 2, (j - 0.5) * size - span / 2
			-- (corners of the square past the walls aren't worth drawing)
			if math.sqrt(x * x + z * z) < span / 2 + size * 0.35 then
				local s = size / TILE
				if root and i == 2 and j == 2 then
					local lip = (size - 7.6) / 2
					for _, e in { { 0, 3.8 + lip / 2, size, lip }, { 0, -3.8 - lip / 2, size, lip }, { 3.8 + lip / 2, 0, lip, 7.6 }, { -3.8 - lip / 2, 0, lip, 7.6 } } do
						put(floorPiece, CFrame.new(c) * turn * CFrame.new(e[1], -0.06, e[2]), Vector3.new(e[3] / 12, 1, e[4] / 12))
					end
				else
					put(floorPiece, CFrame.new(c) * turn * CFrame.new(x, -0.06, z), Vector3.new(s, 1, s))
				end
				if node.poi ~= "Fontis" then
					put(roofPiece, CFrame.new(c) * turn * CFrame.new(x, node.height, z), Vector3.new(s, 1, s))
				end
			end
		end
	end
	local r = R * 1.14
	if root then
		local w = r - 3.8
		for _, e in { { 0, 3.8 + w / 2, r * 2, w }, { 0, -3.8 - w / 2, r * 2, w }, { 3.8 + w / 2, 0, w, 7.6 }, { -3.8 - w / 2, 0, w, 7.6 } } do
			block(Vector3.new(e[3], 2, e[4]), CFrame.new(c) * turn * CFrame.new(e[1], -1, e[2]))
		end
	else
		block(Vector3.new(2, r * 2, r * 2), CFrame.new(c - UP) * CFrame.Angles(0, 0, math.pi / 2), true)
	end
	if node.poi == "Fontis" then
		local s = r / 14
		put("Dome", CFrame.new(c + UP * (node.height - 0.4)) * CFrame.Angles(0, rnd(0, 6.28), 0), Vector3.new(s, 1, s))
	end
	-- (solid under the bell too, unseen: off the top of the heap you could jump out over the walls)
	block(Vector3.new(r * 2, 1.4, r * 2), CFrame.new(c + UP * (node.height + 0.9)) * turn)

	--// PASSAGES
	for _, a in node.arms do
		local side = Vector3.new(-a.dir.Z, 0, a.dir.X)
		local base = flat(c)
		local from = a.slopeFrom
		local mouth = math.sqrt(math.max(1, R * R - a.half * a.half))
		-- (as far past the middle as the corner of a floor cut square needs, where the two halves meet at an angle)
		local square = math.clamp(a.dir:Dot(a.stopN), 0.5, 1)
		local stopAt = a.len + (a.entry and 0 or a.half * math.sqrt(1 - square * square) / square + 0.02)
		local function strip(piece, d0, d1, y0, y1, lift)
			local count = math.max(1, math.floor((d1 - d0) / TILE + 0.5))
			for i = 1, count do
				local t0, t1 = (i - 1) / count, i / count
				local p0 = base + a.dir * (d0 + (d1 - d0) * t0) + UP * (y0 + (y1 - y0) * t0 + lift)
				local p1 = base + a.dir * (d0 + (d1 - d0) * t1) + UP * (y0 + (y1 - y0) * t1 + lift)
				local cf = CFrame.lookAt((p0 + p1) / 2, p1)
				if a.first then -- (both halves lie the same way round, so the pattern crosses the middle)
					cf *= CFrame.Angles(0, math.pi, 0)
				end
				put(piece, cf, Vector3.new((a.half * 2 + 1.9) / TILE, 1, (p1 - p0).Magnitude / TILE))
			end
			local p0, p1 = base + a.dir * d0 + UP * y0, base + a.dir * d1 + UP * y1
			return CFrame.lookAt((p0 + p1) / 2, p1), (p1 - p0).Magnitude
		end
		local cf, long = strip(a.floor, from - 0.8, stopAt, c.Y, a.y, -0.03)
		block(Vector3.new(a.half * 2 + 2, 2, long + 0.6), cf * CFrame.new(0, -1, 0))
		cf, long = strip("Roof", mouth - 0.3, stopAt, c.Y + a.height, a.y + a.height, 0)
		block(Vector3.new(a.half * 2 + 2, 1.4, long + 0.6), cf * CFrame.new(0, 0.95, 0))
		-- over the mouth: a lintel from corner to corner, and what's above it up to the chamber's roof
		if not a.entry then
			local gap = node.height - a.height
			local at = base + a.dir * (mouth + 0.75) + UP * (c.Y + a.height - 0.4)
			local wide = (a.half * 2 + 2.4) / 8
			local over = CFrame.lookAt(at, at - a.dir)
			local rest = gap + 0.9 -- (still to fill, up into the roof)
			local courses = rest < 6 and math.max(1, math.floor(rest / 1.25 + 0.5)) or 1
			local tall = rest < 6 and math.max(1.2, rest / courses) or 1.2
			for i = 1, courses do
				put("Lintel", over * CFrame.new(0, (i - 1) * tall, 0.06 * (i % 2)) * CFrame.Angles(0, (i - 1) * math.pi, 0), Vector3.new(wide, tall / 1.2, 1))
			end
			if rest >= 6 then
				local rows = rest > 13 and 2 or 1
				for row = 1, rows do
					put("WallCut" .. row, over * CFrame.new(0, 1.1 + (row - 1) * (rest - 1.1) / rows, -0.1), Vector3.new(wide, (rest - 1.1) / rows / 10, 0.6))
				end
			end
			if gap > 0.55 then
				block(Vector3.new(a.half * 2 + 2, gap + 1, 1), CFrame.lookAt(at + a.dir * 0.3 + UP * (gap / 2 + 0.55), at + a.dir * 9 + UP * (gap / 2 + 0.55)))
			end
		end
		if a.blocked then
			-- the roof came down here
			local deep = 9.5
			local at = base + a.dir * (a.len - deep / 2 + 0.8) + UP * (c.Y - 0.1)
			put("Collapse", CFrame.lookAt(at, at - a.dir), Vector3.new((a.half * 2 + 1.8) / 7.5, (a.height + 1.6) / 9.6, deep / 11))
			block(Vector3.new(a.half * 2 + 2, a.height + 2, 4), CFrame.lookAt(base + a.dir * (a.len - 1.2) + UP * (c.Y + a.height / 2), base + UP * (c.Y + a.height / 2)))
			local p0, p1 = base + a.dir * (a.len - 7.6) + UP * (c.Y - 0.2), base + a.dir * (a.len - 2.4) + UP * (c.Y + a.height * 0.72)
			block(Vector3.new(a.half * 2 + 1, 1, (p1 - p0).Magnitude), CFrame.lookAt((p0 + p1) / 2, p1) * CFrame.new(0, -0.5, 0))
			table.insert(finds, CFrame.new(base + a.dir * (a.len - 8.4) + side * rnd(-1, 1) * a.half * 0.5 + UP * (c.Y + 0.35)))
			continue
		end
		if a.entry then
			-- seen from the lift: masonry over the low way in
			for i = -1, 1, 2 do
				put(i < 0 and "WallMason1" or "WallMason2", CFrame.lookAt(Vector3.new(i * 3.7, 8.4, -0.5), Vector3.new(i * 3.7, 8.4, 5)), Vector3.new(1, 0.75, 0.5))
				put(i < 0 and "WallMason2" or "WallMason1", CFrame.lookAt(Vector3.new(i * 7.6, -1, -0.5), Vector3.new(i * 7.6, -1, 5)), Vector3.new(0.6, 1.1, 0.5))
			end
			block(Vector3.new(16, 8, 1), CFrame.new(0, 13.4, -1.2))
			continue
		end
		local room = a.len - math.max(from, R)
		-- timber sets, where somebody didn't trust the roof
		if a.half > 3.4 and room > 6 and rnd() < 0.2 then
			local d = a.len - room * rnd(0.3, 0.6)
			local y = DeepLayout.floorAlong(node, a, d)
			local at = base + a.dir * d + UP * y
			put("Timber", CFrame.lookAt(at, at + a.dir), Vector3.new(a.half * 2 / 7.3, (a.height + 0.1) / 8.3, 1))
			for i = -1, 1, 2 do
				block(Vector3.new(0.7, a.height, 0.7), CFrame.new(at + side * (i * (a.half - 0.45)) + UP * a.height / 2))
			end
		elseif a.half > 3.4 and rnd() < 0.06 then
			local d = a.len - room * 0.5
			local at = base + a.dir * d + side * (a.half - 1.4) + UP * DeepLayout.floorAlong(node, a, d)
			put("TimberFallen", CFrame.lookAt(at, at + side), ONE * 0.85)
		end
		-- loose stone gathered along the foot of the wall
		if a.half > 2.4 and rnd() < 0.45 then
			local d = a.len - room * rnd(0.1, 0.9)
			local s = rnd(0.3, 0.5)
			local at = base + a.dir * d + side * ((rnd() < 0.5 and -1 or 1) * (a.half - 0.6)) + UP * (DeepLayout.floorAlong(node, a, d) - 0.05)
			put("Scatter", CFrame.new(at) * CFrame.Angles(0, rnd(0, 6.28), 0), Vector3.new(s, s * 0.9, s))
		end
		-- marks cut in the wall. An arrow always points the way back to the start
		local px, py = layout:parent(node.x, node.y)
		local home = a.to and a.to[1] == px and a.to[2] == py
		local which = rnd()
		if a.half > 2.4 and room > 5 and which < (home and 0.24 or 0.07) then
			local s = rnd() < 0.5 and -1 or 1
			local d = a.len - room * 0.5
			local inward = side * -s
			local at = base + a.dir * d + side * (s * (a.half + 0.12)) + UP * (DeepLayout.floorAlong(node, a, d) + 3.3)
			local cf2 = CFrame.lookAt(at, at + inward)
			local kind = home and which < 0.17 and "PlaqueArrow" or "PlaqueDate"
			-- (cut pointing to a reader's right: turned over if the way back is to their left)
			if kind == "PlaqueArrow" and UP:Cross(inward):Dot(a.dir) < 0 then
				cf2 *= CFrame.new(0, 2 * 0.62, 0) * CFrame.Angles(0, 0, math.pi) * CFrame.new(0, -2 * 0.62, 0)
			end
			put(kind, cf2, Vector3.new(0.62, 0.62, 0.8))
		end
		if node.damp and rnd() < 0.6 then
			local d = a.len - room * rnd(0.2, 0.9)
			table.insert(drips, base + a.dir * d + side * rnd(-0.5, 0.5) * a.half + UP * (DeepLayout.floorAlong(node, a, d) + a.height - 0.3))
		end
	end

	--// THE WELL (the first chamber): built, capped and sealed; it opens by DeepCatacombs / DeepClient
	if root then
		put("WellRing", CFrame.new(c - UP * 0.05))
		for k = 0, 9 do
			block(Vector3.new(3.1, 2.5, 1.4), CFrame.new(c + UP * 1.2) * CFrame.Angles(0, k * math.pi / 5, 0) * CFrame.new(0, 0, 4.6))
		end
		-- (a stone to step up on)
		local step = CFrame.new(c) * CFrame.Angles(0, 0.5, 0) * CFrame.new(0, 0, 6.7)
		put("RockB", step, Vector3.new(1.5, 1, 1.05))
		block(Vector3.new(2.6, 1.25, 2.2), step * CFrame.new(0, 0.6, 0))
		for i = -1, 1, 2 do
			put("PillarB", CFrame.new(c + Vector3.new(i * 9.4, -0.1, -4.4)), Vector3.new(1, (node.height + 0.5) / 10, 1))
			block(Vector3.new(3.4, node.height, 3.4), CFrame.new(c + Vector3.new(i * 9.4, node.height / 2, -4.4)))
		end
		put("Blocks", CFrame.new(c + Vector3.new(-8.6, 0, 7)) * CFrame.Angles(0, 0.6, 0), ONE * 0.9)
		block(Vector3.new(4.6, 2.6, 3.6), CFrame.new(c + Vector3.new(-9.2, 1.3, 7.9)) * CFrame.Angles(0, 0.6, 0))
		put("PropLantern", CFrame.new(c + Vector3.new(8.4, 1, 6.4)))
	end

	--// WHAT'S HERE. Things stand against the widest stretches of wall, never in a passage's way
	local gaps = {}
	for i, a in node.arms do
		local b = node.arms[i % #node.arms + 1]
		local g0, g1 = a.theta + math.asin(math.min(1, a.half / R)), b.theta - math.asin(math.min(1, b.half / R))
		if i == #node.arms then
			g1 += 2 * math.pi
		end
		if g1 - g0 > 0.5 then
			table.insert(gaps, { mid = (g0 + g1) / 2, wide = g1 - g0 })
		end
	end
	table.sort(gaps, function(p, q)
		return p.wide > q.wide
	end)
	-- a spot `dist` from the middle toward the k-th widest wall, facing the middle
	local function spot(k, dist, off)
		local g = gaps[(k - 1) % math.max(1, #gaps) + 1]
		if not g then
			return nil
		end
		local t = g.mid + (off or 0) * g.wide * 0.35
		local dir = Vector3.new(math.cos(t), 0, math.sin(t))
		return CFrame.lookAt(c + dir * dist, c)
	end
	local poi = node.poi
	local function rock(k, dist, off, s)
		local at = spot(k, dist, off)
		if at then
			local piece = ({ "RockA", "RockB", "RockC" })[math.floor(rnd() * 3) + 1]
			put(piece, at * CFrame.Angles(0, rnd(0, 6.28), 0), Vector3.new(s, s * rnd(0.8, 1.1), s))
			if piece ~= "RockC" and s > 0.8 then
				block(Vector3.new(2.2, 1.4, 2) * s, at * CFrame.new(0, 0.6 * s, 0))
			end
		end
	end
	local function find(at)
		if at then
			table.insert(finds, at * CFrame.Angles(0, rnd(0, 6.28), 0))
		end
	end

	if poi == "Quarry" then
		local at = spot(1, R - 3.6)
		if at then
			put("Blocks", at * CFrame.Angles(0, math.pi, 0))
			block(Vector3.new(5, 2.8, 3.8), at * CFrame.new(0, 1.4, 0))
		end
		if #gaps > 1 then
			at = spot(2, R - 3)
			put("PillarB", at, Vector3.new(1, (node.height + 0.4) / 10, 1))
			block(Vector3.new(3.4, node.height, 3.4), at * CFrame.new(0, node.height / 2, 0))
		end
		rock(1, R - 2.4, 0.9, 1)
		at = spot(1, R - 2.4, -0.85)
		if at then
			put("PropCaveShovel", at * CFrame.new(0, 1.7, 0) * CFrame.Angles(math.rad(-14), 0, math.rad(8)))
			find(at * CFrame.new(1.4, 0.3, -1))
		end
	elseif poi == "PillarHall" then
		for k = 1, math.min(#gaps, 4) do
			for _, off in (gaps[k].wide > 1.7 and { -0.55, 0.55 } or { 0 }) do
				local at = spot(k, R * rnd(0.5, 0.62), off) * CFrame.Angles(0, rnd(0, 6.28), 0)
				put(rnd() < 0.5 and "PillarA" or "PillarB", at, Vector3.new(1.05, (node.height + 0.4) / 10, 1.05))
				block(Vector3.new(3.4, node.height, 3.4), at * CFrame.new(0, node.height / 2, 0))
			end
		end
		rock(1, R - 2, 0, 1.2)
		find(spot(1, R - 2.2, 0.5) and spot(1, R - 2.2, 0.5) * CFrame.new(0, 0.3, 0))
	elseif poi == "Fontis" then
		put("Heap", CFrame.new(c - UP * 0.1) * CFrame.Angles(0, rnd(0, 6.28), 0), Vector3.new(1.35, 1.7, 1.35))
		block(Vector3.new(1.4, 9, 9), CFrame.new(c + UP * 0.4) * CFrame.Angles(0, 0, math.pi / 2), true)
		block(Vector3.new(1.5, 5, 5), CFrame.new(c + UP * 1.7) * CFrame.Angles(0, 0, math.pi / 2), true)
		rock(1, R - 2.6, 0.4, 1.3)
		rock(2, R - 2.4, -0.4, 1)
		find(CFrame.new(c + Vector3.new(rnd(-1.4, 1.4), 2.75, rnd(-1.4, 1.4))))
		table.insert(drips, c + Vector3.new(1.5, node.height - 0.3, 0))
	elseif poi == "Refuge" then
		local at = spot(1, R - 3)
		if at then
			put("Table", at * CFrame.Angles(0, math.pi / 2, 0), ONE * 0.82)
			block(Vector3.new(2.2, 2.1, 4.4), at * CFrame.new(0, 1.05, 0) * CFrame.Angles(0, math.pi / 2, 0))
			put(rnd() < 0.5 and "PropLantern" or "PropCandles", at * CFrame.new(rnd(-1, 1), 2.12 + 0.75, 0), ONE * 0.8)
			find(at * CFrame.new(1.3, 2.35, 0.3))
		end
		at = spot(2, R - 1.9, 0.6)
		if at then
			put("PropCrate", at * CFrame.new(0, 1.05, 0) * CFrame.Angles(0, 0.4, 0), ONE * 0.75)
			block(Vector3.new(2.3, 2.1, 2.3), at * CFrame.new(0, 1.05, 0))
		end
	elseif poi == "Pocket" then
		local at = spot(1, R - 1.5)
		if at then
			put("Heap", at * CFrame.new(0, -0.1, 0) * CFrame.Angles(0, rnd(0, 6.28), 0), Vector3.new(0.5, 0.55, 0.5))
			find(at * CFrame.new(0, 1.15, -0.4))
		end
	elseif poi == "Marked" then
		local at = spot(1, R - 0.12)
		if at then
			put(rnd() < 0.45 and "PlaqueEye" or "PlaqueTally", at * CFrame.new(0, 2.9, 0), Vector3.new(0.95, 0.95, 0.8))
		end
		rock(2, R - 1.6, 0, 0.9)
	elseif poi == "Circle" then
		local stones = 9
		for k = 1, stones do
			if k ~= stones then -- (one is missing)
				local t = k / stones * 2 * math.pi + rnd(-0.06, 0.06)
				put("RockC", CFrame.new(c + Vector3.new(math.cos(t), 0, math.sin(t)) * 3.3) * CFrame.Angles(0, -t, 0), Vector3.new(0.9, 1.5, 0.75))
			end
		end
		put("PillarA", CFrame.new(c - UP * 0.1), Vector3.new(0.5, 0.3, 0.5))
		block(Vector3.new(1.7, 3, 1.7), CFrame.new(c + UP * 1.5))
		find(CFrame.new(c + UP * 3.15))
	elseif poi == "Cavein" then
		for k = 1, math.min(2, #gaps) do
			local at = spot(k, R * 0.72, rnd(-0.5, 0.5))
			local s = rnd(0.6, 0.85)
			put("Heap", at * CFrame.new(0, -0.1, 0) * CFrame.Angles(0, rnd(0, 6.28), 0), Vector3.new(s, s * 1.15, s))
			block(Vector3.new(1.6, 5.4 * s, 5.4 * s), at * CFrame.new(0, 0.5, 0) * CFrame.Angles(0, 0, math.pi / 2), true)
			find(at * CFrame.new(0, 1.55, 0))
		end
		rock(1, R - 1.8, -0.8, 1.15)
		rock(1, R - 1.5, 0.8, 0.8)
	elseif poi == "Cistern" then
		rock(1, R - 2, 0.3, 1.2)
		rock(2, R - 1.8, -0.2, 0.9)
		for _ = 1, 3 do
			table.insert(drips, c + Vector3.new(rnd(-0.5, 0.5) * R, node.height - 0.3, rnd(-0.5, 0.5) * R))
		end
	elseif poi == "Face" then
		-- in the widest stretch of wall, its eyes at the height of yours
		local g = gaps[1]
		local t = g and g.mid or (node.arms[1].theta + math.pi)
		local dir = Vector3.new(math.cos(t), 0, math.sin(t))
		local at = c + dir * (R - 0.35) + UP * 0.05
		out.face = { FACES[(node.face - 1) % #FACES + 1], CFrame.lookAt(at, at - dir), -dir }
		block(Vector3.new(4.6, 8, 1.5), CFrame.lookAt(at - dir * 1.1 + UP * 4, c + UP * 4))
		rock(1, R - 1.6, 0.95, 0.8)
	elseif poi == "Plain" then
		if rnd() < 0.3 then
			local s = rnd(0.35, 0.55)
			put("Scatter", CFrame.new(c + Vector3.new(rnd(-1, 1), -0.05, rnd(-1, 1))) * CFrame.Angles(0, rnd(0, 6.28), 0), Vector3.new(s, s, s))
		end
		if R > 4.6 then
			rock(1, R - 1.2, rnd(-0.6, 0.6), rnd(0.5, 0.8))
		end
		if #finds == 0 then
			find(spot(1, R * 0.7) and spot(1, R * 0.7) * CFrame.new(0, 0.3, 0))
		end
	end
	if node.damp then
		table.insert(drips, c + Vector3.new(rnd(-0.4, 0.4) * R, node.height - 0.3, rnd(-0.4, 0.4) * R))
	end

	--// OTHER FACES. Smaller, worn, sunk in the wall, tipped by the ground moving: they never wake and don't count. Whoever cut the five
	-- practised. (Last, and from their own numbers, so nothing above moves)
	if poi ~= "Root" and poi ~= "Face" and math.abs(node.x) + node.y >= 1 then
		local h = function(k)
			return DeepLayout.hash(seed, node.x, node.y, 700 + k)
		end
		local walls = {}
		for _, w in layout:walls(node) do
			if (flat(w.b) - flat(w.a)).Magnitude > 3.6 and w.top - w.foot > 5 and not (w.arm and (w.arm.half < 2.3 or w.arm.blocked)) then
				table.insert(walls, w)
			end
		end
		local used = {}
		for k = 0, R > 8 and 1 or 0 do
			local i = math.floor(h(k * 10 + 1) * #walls) + 1
			local w = walls[i]
			if w and not used[i] and h(k * 10) < DeepConfig.CARVINGS then
				used[i] = true
				local s = 0.36 + 0.26 * h(k * 10 + 2)
				local at = flat(w.a):Lerp(flat(w.b), 0.3 + 0.4 * h(k * 10 + 3)) - w.n * (0.35 + 0.4 * s) -- (sunk to its rim: only the face stands out of the wall)
				local low = h(k * 10 + 4) < 0.25 -- (now and then the floor has come up over the chin)
				local up = w.foot + (low and -2.2 * s or math.max(0.3, 2.1 + 1.6 * h(k * 10 + 5) - 4.2 * s))
				local face = CFrame.lookAt(at, at + w.n) + UP * up
				put(FACES[math.floor(h(k * 10 + 6) * #FACES) + 1], face * CFrame.Angles(0, 0, (h(k * 10 + 7) - 0.5) * 0.3), Vector3.new(s, s, s * 0.85))
			end
		end
	end
	return out
end

return DeepDress
