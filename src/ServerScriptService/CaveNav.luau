--[[
	CaveNav: the way through the caves, for anything that hunts in them.
	------------------------------------------------------------
	ModuleScript in ServerScriptService. Every cave section is built round a known line down the middle of its tunnel
	(CatacombKit.tunnelRoute). This strings those lines together, room after room, into one path, so a creature can't
	lose its way, walk through rock or end up on top of the roof:

	- A place in the caves is a distance `s` along that path (studs; bigger = deeper).
	- The ONLY thing that counts as ground is the caves' own floor mesh ("CaveFloorSolid"), felt for from inside the
	  tunnel. (The old Demon asked "what is below me?" of everything. In a low tunnel that ray started above the roof,
	  hit the top of the roof's collision, called it floor, stepped up onto it, and could never get down again.)
	- A step is only taken if nothing solid is in the way, and a spot only counts as inside if there's a clear line to
	  it from the middle of the tunnel.
]]

local CatacombKit = require(game:GetService("ServerScriptService"):WaitForChild("CatacombKit"))

local CaveNav = {}
CaveNav.__index = CaveNav

local CHEST = Vector3.new(0, 2.6, 0) -- rays for walls are cast this high above the floor (under the lowest roof, over the rubble)
local rooms = workspace:WaitForChild("TombRooms")

local function flat(v)
	return Vector3.new(v.X, 0, v.Z)
end

-- the number of the cave room a position is in, or nil (cells are 90 studs square)
function CaveNav.roomAt(pos)
	for _, r in ipairs(rooms:GetChildren()) do
		local c = r:GetAttribute("Center")
		if typeof(c) == "Vector3" and r:GetAttribute("RoomType") == "Dirt Tunnel" then
			local d = pos - c
			if math.abs(d.X) <= 45 and math.abs(d.Z) <= 45 and d.Y > -15 and d.Y < 25 then
				return tonumber(r.Name:match("^Room_(%d+)$"))
			end
		end
	end
	return nil
end

-- a path starting (s = 0) at the mouth of cave room `first`; it grows either way as it's needed
function CaveNav.new(first)
	return setmetatable({ first = first, last = first - 1, rooms = {}, lo = 0, hi = 0 }, CaveNav)
end

-- one room's stretch: its points, how far along each one is, and the floor and walls round it
local function stretch(idx)
	local model = rooms:FindFirstChild("Room_" .. idx)
	local pts = model and model:GetAttribute("RoomType") == "Dirt Tunnel" and CatacombKit.tunnelRoute(model)
	if not pts then
		return nil
	end
	local floors, walls = {}, {}
	for _, p in ipairs(model.CaveSection:GetChildren()) do
		if p.Name == "CaveFloorSolid" then
			table.insert(floors, p)
		elseif p.Name == "CaveWall" then
			table.insert(walls, p)
		end
	end
	local at, len = { 0 }, 0
	for i = 2, #pts do
		len += flat(pts[i] - pts[i - 1]).Magnitude
		at[i] = len
	end
	return { model = model, pts = pts, at = at, len = len, floors = floors, walls = walls }
end

-- makes sure the path covers room `idx` and everything between. False if it can't (not a cave, or not built)
function CaveNav:cover(idx)
	while self.last < idx do
		local st = stretch(self.last + 1)
		if not st then
			return false
		end
		st.from = self.hi
		self.hi += st.len
		self.last += 1
		self.rooms[self.last] = st
		self.params = nil
	end
	while self.first > idx do
		local st = stretch(self.first - 1)
		if not st then
			return false
		end
		self.lo -= st.len
		st.from = self.lo
		self.first -= 1
		self.rooms[self.first] = st
		self.params = nil
	end
	return true
end

local function rays(self)
	if not self.params then
		local f, w = {}, {}
		for _, st in pairs(self.rooms) do
			table.move(st.floors, 1, #st.floors, #f + 1, f)
			table.move(st.walls, 1, #st.walls, #w + 1, w)
		end
		local fp, wp = RaycastParams.new(), RaycastParams.new()
		fp.FilterType, wp.FilterType = Enum.RaycastFilterType.Include, Enum.RaycastFilterType.Include
		fp.FilterDescendantsInstances, wp.FilterDescendantsInstances = f, w
		self.params = { floor = fp, wall = wp }
	end
	return self.params
end

-- the point `s` studs along, on the floor, and which way is onward there
function CaveNav:at(s)
	s = math.clamp(s, self.lo, self.hi)
	for i = self.first, self.last do
		local st = self.rooms[i]
		if s <= st.from + st.len or i == self.last then
			local d, k = s - st.from, 2
			while k < #st.at and st.at[k] < d do
				k += 1
			end
			local a, b = st.pts[k - 1], st.pts[k]
			local run = st.at[k] - st.at[k - 1]
			local way = flat(b - a)
			return a:Lerp(b, run > 0 and math.clamp((d - st.at[k - 1]) / run, 0, 1) or 0), way.Magnitude > 0 and way.Unit or Vector3.zAxis, i
		end
	end
	return nil
end

-- how far along the path a position is (the nearest point of the line, in the room it's in and those next to it),
-- and how far off the middle. nil if it isn't in the caves this path covers
function CaveNav:locate(pos, room)
	room = room or CaveNav.roomAt(pos)
	if not room or not self:cover(room) then
		return nil
	end
	local best, bestD
	for i = math.max(self.first, room - 1), math.min(self.last, room + 1) do
		local st = self.rooms[i]
		for k = 2, #st.pts do
			local a, ab = st.pts[k - 1], flat(st.pts[k] - st.pts[k - 1])
			local l2 = ab:Dot(ab)
			local t = l2 > 0 and math.clamp(flat(pos - a):Dot(ab) / l2, 0, 1) or 0
			local d = flat(pos - a - ab * t).Magnitude
			if not bestD or d < bestD then
				best, bestD = st.from + st.at[k - 1] + math.sqrt(l2) * t, d
			end
		end
	end
	return best, bestD, room
end

-- the cave floor at a spot already inside the tunnel (near height `y`), or nil
function CaveNav:floor(pos, y)
	local hit = workspace:Raycast(Vector3.new(pos.X, y + CHEST.Y, pos.Z), Vector3.new(0, -CHEST.Y - 5, 0), rays(self).floor)
	return hit and hit.Position
end

-- nothing solid between two places standing on the floor?
function CaveNav:clear(a, b)
	return workspace:Raycast(a + CHEST, b - a, rays(self).wall) == nil
end

-- One step for something at `pos` toward `goal` (a place on the floor), at most `dist` studs. If the straight way is
-- blocked it follows the tunnel instead. Returns the new place: always on the cave floor, always inside the tunnel
function CaveNav:step(pos, goal, dist)
	local s, off = self:locate(pos)
	if not s then
		return pos, nil
	end
	local mid = self:at(s)
	if off > 1 and not self:clear(mid, pos) then
		return mid, s -- (somehow on the wrong side of a wall: back to the middle of the tunnel)
	end
	local to = flat(goal - pos)
	if to.Magnitude > 34 or not self:clear(pos, goal) then
		local gs = self:locate(goal)
		if not gs then
			return pos, s
		end
		to = flat(self:at(s + math.sign(gs - s) * math.min(math.abs(gs - s), math.max(5, dist * 1.5))) - pos)
	end
	if to.Magnitude < 0.01 then
		return pos, s
	end
	local next = pos + to.Unit * math.min(dist, to.Magnitude)
	local ground = self:floor(next, mid.Y)
	if not ground or not self:clear(pos, ground) then
		-- brushed the wall: along the tunnel line instead
		local gs = self:locate(goal) or s
		ground = self:at(s + math.clamp(gs - s, -dist, dist))
		ground = self:floor(ground, ground.Y) or ground
	end
	return ground, s
end

-- is this a legal place to stand? (tests use it)
function CaveNav:valid(pos)
	local s = self:locate(pos)
	local mid = s and self:at(s)
	local ground = mid and self:floor(pos, mid.Y)
	return ground ~= nil and math.abs(ground.Y - pos.Y) < 0.6 and (flat(mid - pos).Magnitude < 0.5 or self:clear(mid, ground))
end

return CaveNav
