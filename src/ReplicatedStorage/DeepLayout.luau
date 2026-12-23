--!strict
--[[
	DeepLayout: the endless plan of the Deep Catacombs, worked out from a seed.
	------------------------------------------------------------
	ModuleScript in ReplicatedStorage. Pure maths: no instances, no state, no randomness but the seed, so the server and
	every player's screen get the same world from the same number, in any order, without sending any of it.

	THE GRAPH. Junctions sit on a loose lattice (x = ...-2..2..., y = 0, 1, 2... north of the lift), pushed about and bent so
	it never looks like one. Every junction has a PARENT one step nearer the start: following parents always ends at the
	start, so every place that exists can be walked back from, however far the network is explored (no softlocks, no cut-off
	pieces, nothing to check at run time). LOOP_CHANCE adds more passages, which makes the loops.

	OWNERSHIP. Each junction owns its chamber and its half of every passage, up to the passage's middle. Both halves work out
	the middle from the same numbers, so they always meet, whichever is built first.

	THE WALLS follow the outline of what's hollow: down one side of a passage, round the chamber, up the next passage.
	Positions are relative to the start's origin: +X east, -Z north, Y up.
]]

local DeepConfig = require(script.Parent:WaitForChild("DeepConfig"))

local DeepLayout = {}
DeepLayout.__index = DeepLayout

local CELL, LIMIT = DeepConfig.CELL, DeepConfig.LIMIT
local START_Z = -34 -- the first chamber's middle, this far north of the lift's rear doorway
local INSET = 0.35 -- the drawn stone's mean surface sits this far behind the solid one
local ROOT = { radius = 15, height = 14 }

export type Arm = { dir: Vector3, len: number, stop: Vector3, stopN: Vector3, half: number, height: number, kind: string, y: number, blocked: boolean, to: { number }?, theta: number, wallL: string, wallR: string, floor: string, slopeFrom: number, entry: boolean?, first: boolean? }
export type Node = { x: number, y: number, pos: Vector3, arms: { Arm }, radius: number, height: number, poi: string, wet: boolean, damp: boolean, face: number?, exits: number, key: string }

-- a number 0..1 from the seed and up to four whole numbers (a small integer hash)
local function hash(seed: number, a: number, b: number, c: number, d: number?): number
	local h = bit32.bxor(seed, 0x9E3779B9)
	for _, v in { a, b, c, d or 0 } do
		h = bit32.bxor(h, bit32.band(v + 0x7FFF, 0xFFFFFFFF))
		-- (x * 0x01000193 without leaving 32 bits)
		h = bit32.band(h * 403 + bit32.lshift(bit32.band(h, 0xFF), 24), 0xFFFFFFFF)
		h = bit32.bxor(h, bit32.rshift(h, 15))
		h = bit32.band(bit32.band(h, 0xFFFF) * 0x5BD1 + bit32.lshift(bit32.band(bit32.rshift(h, 16) * 0x5BD1, 0xFFFF), 16), 0xFFFFFFFF)
		h = bit32.bxor(h, bit32.rshift(h, 13))
	end
	return h / 4294967296
end
DeepLayout.hash = hash

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end
local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

function DeepLayout.new(seed: number)
	local self = setmetatable({ seed = math.floor(seed), nodes = {} :: { [string]: Node }, spots = {} :: { [string]: Vector3 }, faces = nil :: any }, DeepLayout)
	return self
end

function DeepLayout.key(x: number, y: number): string
	return x .. "," .. y
end

function DeepLayout.exists(x: number, y: number): boolean
	return y >= 0 and math.abs(x) + y <= LIMIT
end

-- where junction x, y is
function DeepLayout:at(x: number, y: number): Vector3
	local key = x .. "," .. y
	local p = self.spots[key]
	if p then
		return p
	end
	if x == 0 and y == 0 then
		p = Vector3.new(0, 0, START_Z)
	else
		local s = self.seed
		local px, pz = x * CELL, START_Z - y * CELL
		local far = math.clamp((math.abs(x) + y) / 3, 0, 1)
		local o = (s % 9973) * 0.137
		px += (hash(s, x, y, 1) * 2 - 1) * DeepConfig.JITTER + math.noise(px / 230, pz / 230, o) * DeepConfig.WARP * 2 * far
		pz += (hash(s, x, y, 2) * 2 - 1) * DeepConfig.JITTER + math.noise(px / 230, pz / 230, o + 50) * DeepConfig.WARP * 2 * far
		if y == 0 then
			pz = math.min(pz, START_Z + 6) -- (never back over the lift)
		end
		-- up and down: long swells, deep enough here and there to reach the water
		local e = math.noise(px / 170, pz / 170, o + 9) * 14 + math.noise(px / 70, pz / 70, o + 20) * 2.5 - 1
		p = Vector3.new(px, math.clamp(e, -7, 7) * math.clamp((math.abs(x) + y - 0.4) / 2, 0, 1), pz)
	end
	self.spots[key] = p
	return p
end

-- the junction one step nearer the start
function DeepLayout:parent(x: number, y: number): (number?, number?)
	if x == 0 and y == 0 then
		return nil, nil
	end
	local sideways = y == 0 or (x ~= 0 and hash(self.seed, x, y, 3) < 0.5)
	if sideways then
		return x - math.sign(x), y
	end
	return x, y - 1
end

-- what lies between two neighbouring junctions: "open", "fallen" (a passage that caved in) or nil
function DeepLayout:link(ax: number, ay: number, bx: number, by: number): string?
	if not DeepLayout.exists(ax, ay) or not DeepLayout.exists(bx, by) then
		return nil
	end
	if (ax == 0 and ay == 0) or (bx == 0 and by == 0) then
		return "open" -- (three ways out of the first chamber)
	end
	local px, py = self:parent(ax, ay)
	if px == bx and py == by then
		return "open"
	end
	px, py = self:parent(bx, by)
	if px == ax and py == ay then
		return "open"
	end
	if bx < ax or by < ay then -- (the same answer from both ends)
		ax, ay, bx, by = bx, by, ax, ay
	end
	local across = ax ~= bx and 0 or 1
	if hash(self.seed, ax, ay, 4, across) < DeepConfig.LOOP_CHANCE then
		return "open"
	end
	return hash(self.seed, ax, ay, 5, across) < DeepConfig.COLLAPSE_CHANCE and "fallen" or nil
end

local SIDES = { { 1, 0 }, { 0, 1 }, { -1, 0 }, { 0, -1 } }

function DeepLayout:exits(x: number, y: number): number
	local n = 0
	for _, s in SIDES do
		if self:link(x, y, x + s[1], y + s[2]) == "open" then
			n += 1
		end
	end
	return n
end

-- is there room for a face here: a chamber's worth of space, and a wide enough stretch of wall between two of the ways out?
function DeepLayout:fitsFace(x: number, y: number): boolean
	local t = {}
	for _, s in SIDES do
		if self:link(x, y, x + s[1], y + s[2]) == "open" then
			local d = self:passage(x, y, x + s[1], y + s[2]).mid - self:at(x, y)
			if flat(d).Magnitude < 17.7 then
				return false -- (its passage's middle is too near: the chamber would be squeezed)
			end
			table.insert(t, math.atan2(d.Z, d.X))
		end
	end
	table.sort(t)
	local best = 0
	for i, a in t do
		best = math.max(best, (t[i + 1] or t[1] + 2 * math.pi) - a)
	end
	return best > 1.95
end

-- the junctions with a stone face (FACE_SPOTS of them, one in each slice of the half circle round the start, near and far by turns), the same every time
function DeepLayout:faceCells(): { { number } }
	if self.faces then
		return self.faces
	end
	local list, used = {}, {}
	for k = 1, DeepConfig.FACE_SPOTS do
		local a = math.pi * (k - 0.5 + (hash(self.seed, k, 0, 6) - 0.5) * 0.5) / DeepConfig.FACE_SPOTS
		local r = lerp(DeepConfig.FACE_RING[1], DeepConfig.FACE_RING[2], (k % 2 + hash(self.seed, k, 0, 7)) / 2)
		local cx, cy = math.floor(math.cos(a) * r + 0.5), math.max(0, math.floor(math.sin(a) * r + 0.5))
		-- the quietest junction round there: fewest ways in, so there's wall for the face
		-- (one run in forty the faces before it have taken all of that: then one junction further out)
		local best, bestScore
		local reach = 0
		repeat
			reach += 1
			for dx = -reach, reach do
				for dy = -reach, reach do
					local x, y = cx + dx, cy + dy
					local far = math.abs(x) + y
					if y >= 0 and far >= 2 and not used[x .. "," .. y] then
						local score = self:exits(x, y) * 10 + math.abs(dx) + math.abs(dy) + hash(self.seed, x, y, 8)
						if not self:fitsFace(x, y) then
							score += 40
						end
						if self:at(x, y).Y < DeepConfig.WATER_LEVEL + 0.3 then
							score += 15 -- (not under water)
						end
						if not best or score < bestScore then
							best, bestScore = { x, y }, score
						end
					end
				end
			end
		until best
		for dx = -1, 1 do -- (never two faces side by side)
			for dy = -1, 1 do
				used[(best[1] + dx) .. "," .. (best[2] + dy)] = true
			end
		end
		table.insert(list, best)
	end
	self.faces = list
	return list
end

-- how the walls are made here. One kind for a whole district (junctions and passages alike), so a run rarely sees more than two
local function styleAt(seed: number, p: Vector3): string
	local v = math.noise(p.X / 520, p.Z / 520, (seed % 7919) * 0.31)
	return v < -0.24 and "Broken" or (v < -0.02 and "Cut" or (v < 0.34 and "Hague" or "Mason"))
end

-- everything about the passage between two junctions, the same from both ends
function DeepLayout:passage(ax: number, ay: number, bx: number, by: number)
	if bx < ax or by < ay then
		ax, ay, bx, by = bx, by, ax, ay
	end
	local s, across = self.seed, ax ~= bx and 0 or 1
	local a, b = self:at(ax, ay), self:at(bx, by)
	local d = flat(b - a)
	local n = Vector3.new(-d.Z, 0, d.X)
	local mid = (a + b) / 2 + n * ((hash(s, ax, ay, 10, across) * 2 - 1) * DeepConfig.KINK)
	-- which kind
	local total = 0
	for _, p in DeepConfig.PASSAGES do
		total += p.weight
	end
	local r, kind = hash(s, ax, ay, 11, across) * total, DeepConfig.PASSAGES[1]
	for _, p in DeepConfig.PASSAGES do
		kind = p
		r -= p.weight
		if r <= 0 then
			break
		end
	end
	local half, height = kind.half * lerp(0.95, 1.08, hash(s, ax, ay, 12, across)), lerp(kind.height[1], kind.height[2], hash(s, ax, ay, 13, across))
	-- the direction straight across the middle: shared by both halves
	local u = ((mid - flat(a) - Vector3.new(0, mid.Y, 0)).Unit + (flat(b) - flat(mid)).Unit).Unit
	local style = styleAt(s, mid)
	return { mid = mid, across = u, half = half, height = height, kind = kind.name, walls = style, roll = hash(s, ax, ay, 16, across), low = { ax, ay } }
end

-- the junction x, y: its chamber and its halves of the passages
function DeepLayout:node(x: number, y: number): Node
	local key = x .. "," .. y
	local cached = self.nodes[key]
	if cached then
		return cached
	end
	local s, pos = self.seed, self:at(x, y)
	local root = x == 0 and y == 0
	local arms: { Arm } = {}
	local exits, widest, tallest, shortest = 0, 0, 0, math.huge
	for i, side in SIDES do
		local bx, by = x + side[1], y + side[2]
		local link = self:link(x, y, bx, by)
		if link then
			local p = self:passage(x, y, bx, by)
			local to = flat(p.mid) - flat(pos)
			local dir, len = to.Unit, to.Magnitude
			local blocked = link == "fallen"
			local arm: Arm = {
				dir = dir, len = len, stop = Vector3.new(p.mid.X, p.mid.Y, p.mid.Z), stopN = p.across, half = p.half, height = p.height, kind = p.kind,
				y = p.mid.Y, blocked = blocked, to = { bx, by }, theta = math.atan2(dir.Z, dir.X),
				wallL = p.walls, wallR = p.walls, first = p.low[1] == x and p.low[2] == y,
				floor = p.roll < 0.86 and "Floor" or "Rubble", slopeFrom = 0,
			}
			if p.across:Dot(dir) < 0 then
				arm.stopN = -p.across
			end
			if not blocked then
				exits += 1
				shortest = math.min(shortest, len)
			end
			widest, tallest = math.max(widest, arm.half), math.max(tallest, arm.height)
			table.insert(arms, arm)
		end
	end
	if root then
		-- the way in from the lift
		table.insert(arms, {
			dir = Vector3.zAxis, len = -START_Z, stop = Vector3.zero, stopN = Vector3.zAxis, half = 5, height = 9, kind = "Wide", y = 0, blocked = false, theta = math.pi / 2,
			wallL = "Mason", wallR = "Mason", floor = "Floor", slopeFrom = 0, entry = true,
		})
		shortest = math.min(shortest, -START_Z)
	end

	-- what is here
	local wet = pos.Y < DeepConfig.WATER_LEVEL - 0.2
	local face
	for k, c in self:faceCells() do
		if c[1] == x and c[2] == y then
			face = k
		end
	end
	local poi, radius, height = "Plain", widest * 1.12 + 0.7, tallest + 0.35
	if root then
		poi, radius, height = "Root", ROOT.radius, ROOT.height
	elseif face then
		poi, radius, height = "Face", 8.6, 9.6
	else
		local far, total = math.abs(x) + y, DeepConfig.PLAIN_WEIGHT
		local open = {}
		for _, t in DeepConfig.POIS do
			if far >= t.from and exits >= t.exits[1] and exits <= t.exits[2] and (t.wet == nil or t.wet == wet) then
				total += t.weight
				table.insert(open, t)
			end
		end
		local r = hash(s, x, y, 20) * total
		for _, t in open do
			r -= t.weight
			if r <= 0 then
				poi = t.id
				radius, height = lerp(t.radius[1], t.radius[2], hash(s, x, y, 21)), lerp(t.height[1], t.height[2], hash(s, x, y, 22))
				break
			end
		end
	end
	-- wide enough for wall to stand between any two of its passages (or they run into each other in front of the chamber)
	if not root then
		for _, a in arms do
			for _, b in arms do
				local d = math.abs(a.theta - b.theta)
				d = math.min(d, 2 * math.pi - d)
				if a ~= b and not a.blocked and not b.blocked and d > 0.05 then
					radius = math.max(radius, (a.half + b.half + 2.6) / d * (1 + d * d / 24))
				end
			end
		end
	end
	radius = math.max(math.min(radius, shortest - 9), widest * 1.08 + 0.5)
	height = math.max(height, tallest + 0.35)

	for _, a in arms do
		a.slopeFrom = math.min(radius * 1.12, a.len - 4)
		if a.blocked then
			-- it goes a little way in, on the level, and stops at the fall
			a.len = math.min(radius + 9, a.len - 7)
			a.stop = Vector3.new(pos.X, pos.Y, pos.Z) + a.dir * a.len
			a.stopN, a.y = a.dir, pos.Y
		end
	end
	table.sort(arms, function(p, q)
		return p.theta < q.theta
	end)
	-- a fallen passage needs room of its own: none squeezed in beside another, or shorter than its own rubble
	for i = #arms, 1, -1 do
		local a = arms[i]
		if a.blocked then
			local tight = a.len < radius + 5
			for _, b in arms do
				local d = math.abs(a.theta - b.theta)
				if b ~= a and math.min(d, 2 * math.pi - d) < 0.95 then
					tight = true
				end
			end
			if tight then
				table.remove(arms, i)
			end
		end
	end
	local node: Node = {
		x = x, y = y, pos = pos, arms = arms, radius = radius, height = height, poi = poi, wet = wet, face = face, exits = exits, key = key,
		damp = wet or pos.Y < DeepConfig.WATER_LEVEL + 2.2 or math.noise(pos.X / 90, pos.Z / 90, (s % 6007) * 0.21) > 0.22,
	}
	self.nodes[key] = node
	return node
end

export type Wall = { a: Vector3, b: Vector3, n: Vector3, style: string, foot: number, top: number, arm: Arm? }

-- the outline of what's hollow at a junction: wall runs (a, b on the solid surface; n points into the hollow)
function DeepLayout:walls(node: Node): { Wall }
	local out: { Wall } = {}
	local c, R, arms = node.pos, node.radius, node.arms
	local floorY = c.Y
	local function add(a: Vector3, b: Vector3, n: Vector3, style: string, ya: number, yb: number, h: number, arm: Arm?)
		if (flat(a) - flat(b)).Magnitude > 0.3 then
			table.insert(out, { a = Vector3.new(a.X, ya, a.Z), b = Vector3.new(b.X, yb, b.Z), n = n, style = style, foot = math.min(ya, yb), top = math.max(ya, yb) + h, arm = arm })
		end
	end
	local chamberStyle = styleAt(self.seed, c)
	if node.poi == "Root" then
		chamberStyle = "Mason"
	elseif node.poi == "Fontis" or node.poi == "Cavein" then
		chamberStyle = "Broken"
	end
	local base = Vector3.new(c.X, 0, c.Z)
	for i, A in arms do
		local B = arms[i % #arms + 1]
		local nA, nB = Vector3.new(-A.dir.Z, 0, A.dir.X), Vector3.new(-B.dir.Z, 0, B.dir.X)
		-- where each side line leaves the chamber
		local alpha = A.theta + math.asin(math.min(1, A.half / R))
		local beta = B.theta - math.asin(math.min(1, B.half / R))
		if i == #arms then
			beta += 2 * math.pi
		end
		-- the ends, at the passages' middles (cut square across the shared direction)
		local function stop(arm: Arm, side: number): Vector3
			local n = Vector3.new(-arm.stopN.Z, 0, arm.stopN.X)
			return flat(arm.stop) + n * (side * arm.half / math.max(0.5, n:Dot(Vector3.new(-arm.dir.Z, 0, arm.dir.X))))
		end
		local a0, b0 = stop(A, 1), stop(B, -1)
		local styleA, styleB = A.wallL, B.wallR
		if beta - alpha > 0.1 then
			local a1 = base + Vector3.new(math.cos(alpha), 0, math.sin(alpha)) * R
			local b1 = base + Vector3.new(math.cos(beta), 0, math.sin(beta)) * R
			self:run(add, A, a0, a1, -nA, styleA, node)
			local k = math.max(1, math.floor((beta - alpha) * R / 7 + 0.5), math.ceil((beta - alpha) / 0.95)) -- (never so few that a wall cuts the corner)
			local last = a1
			for j = 1, k do
				local t = lerp(alpha, beta, j / k)
				local grow = j < k and lerp(0.97, 1.1, hash(self.seed, node.x * 31 + i, node.y * 17 + j, 31)) or 1
				local p = j == k and b1 or base + Vector3.new(math.cos(t), 0, math.sin(t)) * R * grow
				local along = p - last
				if along.Magnitude > 0.3 then
					local n = Vector3.new(-along.Z, 0, along.X).Unit
					if n:Dot(base - (p + last) / 2) < 0 then
						n = -n
					end
					add(last, p, n, chamberStyle, floorY, floorY, node.height)
				end
				last = p
			end
			self:run(add, B, b0, b1, nB, styleB, node)
		else
			-- two passages too close for a wall between them: their sides meet in a corner
			local cross = A.dir.X * B.dir.Z - A.dir.Z * B.dir.X
			local pa, pb = base + nA * A.half, base - nB * B.half
			local d = pb - pa
			local t = math.abs(cross) > 0.05 and (d.X * B.dir.Z - d.Z * B.dir.X) / cross or R
			local corner = pa + A.dir * math.clamp(t, 0, A.len - 1)
			self:run(add, A, a0, corner, -nA, styleA, node)
			self:run(add, B, b0, corner, nB, styleB, node)
		end
	end
	return out
end

-- from how low to how high the walls of a passage go, end to end: the same from both its junctions
function DeepLayout:reach(node: Node, arm: Arm): (number, number)
	local lo, hi = math.min(node.pos.Y, arm.y), math.max(node.pos.Y, arm.y)
	if arm.to and not arm.blocked then
		local y = self:at(arm.to[1], arm.to[2]).Y
		lo, hi = math.min(lo, y), math.max(hi, y)
	end
	return lo - 1.3, hi + arm.height + 1
end

-- how high the floor is along an arm, `d` studs from the junction
function DeepLayout.floorAlong(node: Node, arm: Arm, d: number): number
	local from = arm.slopeFrom
	return lerp(node.pos.Y, arm.y, math.clamp((d - from) / math.max(1, arm.len - from), 0, 1))
end

-- one side of a passage, cut where its floor starts to slope
function DeepLayout:run(add, arm: Arm, far: Vector3, near: Vector3, n: Vector3, style: string, node: Node)
	local c = flat(node.pos)
	local df, dn = (far - c):Dot(arm.dir), (near - c):Dot(arm.dir)
	local cut = arm.slopeFrom
	if df > cut + 1.5 and dn < cut - 1.5 then
		local m = far:Lerp(near, (df - cut) / (df - dn))
		add(far, m, n, style, arm.y, node.pos.Y, arm.height, arm)
		add(m, near, n, style, node.pos.Y, node.pos.Y, arm.height, arm)
	else
		add(far, near, n, style, DeepLayout.floorAlong(node, arm, df), DeepLayout.floorAlong(node, arm, dn), arm.height, arm)
	end
end

-- the junctions whose middle is within `range` of `pos` (relative to the origin)
function DeepLayout:near(pos: Vector3, range: number): { { number } }
	local out = {}
	local reach = math.ceil((range + DeepConfig.WARP * 1.3 + DeepConfig.JITTER) / CELL)
	local gx, gy = math.floor(pos.X / CELL + 0.5), math.floor((START_Z - pos.Z) / CELL + 0.5)
	for x = gx - reach, gx + reach do
		for y = math.max(0, gy - reach), gy + reach do
			if DeepLayout.exists(x, y) then
				local d = (flat(self:at(x, y)) - flat(pos)).Magnitude
				if d <= range then
					table.insert(out, { x, y, d })
				end
			end
		end
	end
	return out
end

-- what's under your feet at `pos`: "stone", "debris", "water" or "deep", and how deep the water is
function DeepLayout:surface(pos: Vector3): (string, number)
	local depth = DeepConfig.WATER_LEVEL - pos.Y
	if depth > 0.12 then
		return depth > 1.5 and "deep" or "water", depth
	end
	local best, floorKind = math.huge, "Floor"
	for _, c in self:near(pos, CELL) do
		local node = self:node(c[1], c[2])
		local off = flat(pos) - flat(node.pos)
		if off.Magnitude < node.radius then
			local p = node.poi
			return (p == "Cavein" or p == "Fontis" or p == "Quarry") and "debris" or "stone", 0
		end
		for _, arm in node.arms do
			local along = math.clamp(off:Dot(arm.dir), 0, arm.len)
			local d = (off - arm.dir * along).Magnitude
			if d < best then
				best, floorKind = d, arm.floor
			end
		end
	end
	return floorKind == "Rubble" and "debris" or "stone", 0
end

DeepLayout.START_Z, DeepLayout.INSET = START_Z, INSET

-- the layout of the run that's on (its seed and origin are attributes of ReplicatedStorage, set by DeepCatacombs), or nil
local current, currentSeed
function DeepLayout.current()
	local RS = game:GetService("ReplicatedStorage")
	local seed, origin = RS:GetAttribute("DeepSeed"), RS:GetAttribute("DeepOrigin")
	if type(seed) ~= "number" or typeof(origin) ~= "Vector3" then
		return nil, nil
	end
	if seed ~= currentSeed then
		current, currentSeed = DeepLayout.new(seed), seed
	end
	return current, origin
end
return DeepLayout
