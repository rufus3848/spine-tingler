--[[
	AsperBody: where Asper is and how he moves: along the middle of the tunnels (DeepPath), on the floor, a wall or the roof.
	------------------------------------------------------------
	ModuleScript in ServerScriptService, used by AsperAI and AsperHunt. Only numbers: nothing of him exists in the workspace, so
	nobody who isn't meant to see him is ever sent anything. AsperClient draws what AsperAI tells it (`body:frame()`).

	body:put(rel, look)            there, at once (only where nobody who can see him is looking)
	body:go(rel, clip, surface)    on his way: "Floor", "Ceil", "WallL", "WallR". False if there is no way
	body:step(dt)                  true once he has arrived
	body:act(clip)                 stop and do this one
	`body.at` is always the point on the floor under him, relative to DeepOrigin.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local C = require(ReplicatedStorage:WaitForChild("AsperConfig"))
local DeepPath = require(ReplicatedStorage:WaitForChild("DeepPath"))

local Body = {}
Body.__index = Body

local solids = RaycastParams.new()
solids.FilterType = Enum.RaycastFilterType.Include

-- rock between two places? (world)
function Body.blocked(a, b)
	solids.FilterDescendantsInstances = { workspace:FindFirstChild("TombRooms") }
	return workspace:Raycast(a, b - a, solids) ~= nil
end

function Body.new(layout, origin)
	return setmetatable({
		layout = layout, origin = origin, at = Vector3.zero, look = -Vector3.zAxis, surface = "Floor", offset = Vector3.zero, up = Vector3.yAxis,
		clip = "Idle", clipAt = 0, room = nil, path = nil,
	}, Body)
end

function Body:play(clip, restart)
	if self.clip ~= clip or restart then
		self.clip, self.clipAt = clip, workspace:GetServerTimeNow()
	end
end

function Body:put(rel, look)
	self.at, self.path, self.surface, self.offset, self.up = rel, nil, "Floor", Vector3.zero, Vector3.yAxis
	self.look = look and look.Magnitude > 0.01 and look.Unit or self.look
end

function Body:act(clip, restart)
	self.path = nil
	self:play(clip, restart)
end

-- what stands in the middle of the big chambers (pillars, heaps): go round it
function Body:detour(path)
	local lift = self.origin + Vector3.new(0, 2.2, 0)
	-- (and out of the one he's in)
	local first, second = path[1], path[2]
	if first.chamber and second and Body.blocked(first.pos + lift, second.pos + lift) then
		local best, short = nil, math.huge
		for k = 0, 15 do
			local q = first.pos + Vector3.new(math.cos(k * math.pi / 8), 0, math.sin(k * math.pi / 8)) * math.min(6, first.half * 0.6)
			local d = (second.pos - q).Magnitude
			if d < short and not Body.blocked(first.pos + lift, q + lift) and not Body.blocked(q + lift, second.pos + lift) then
				best, short = q, d
			end
		end
		if best then
			table.insert(path, 2, { pos = best, half = first.half, height = first.height, chamber = true })
		end
	end
	for i = 2, #path - 1 do
		local a, p, b = path[i - 1], path[i], path[i + 1]
		if p.chamber and (Body.blocked(a.pos + lift, p.pos + lift) or Body.blocked(p.pos + lift, b.pos + lift)) then
			for k = 0, 15 do
				local r = p.half * (k < 8 and 0.4 or 0.7)
				local q = p.pos + Vector3.new(math.cos(k * math.pi / 4) * r, 0, math.sin(k * math.pi / 4) * r)
				if not Body.blocked(a.pos + lift, q + lift) and not Body.blocked(q + lift, b.pos + lift) then
					p.pos = q
					break
				end
			end
		end
	end
	return path
end

function Body:go(rel, clip, surface)
	local path, length = DeepPath.route(self.layout, self.at, rel)
	if not path then
		return false
	end
	self.path, self.leg, self.length, self.gait = self:detour(path), 1, length, clip
	surface = surface or "Floor"
	if surface ~= self.surface then
		self.surface, self.turnUntil = surface, os.clock() + 0.6
		self:play("Surface", true)
	else
		self:play(clip)
	end
	return true
end

-- how far he still has to go
function Body:left()
	if not self.path then
		return 0
	end
	local n, last = 0, self.at
	for i = self.leg + 1, #self.path do
		n += (self.path[i].pos - last).Magnitude
		last = self.path[i].pos
	end
	return n
end

function Body:step(dt, speed)
	local path = self.path
	local turning = self.turnUntil and os.clock() < self.turnUntil
	if path then
		if not turning then
			self:play(self.gait)
		end
		local move = (speed or C.SPEED[self.gait]) * dt * (turning and 0.35 or 1)
		while move > 0 and path[self.leg + 1] do
			local to = path[self.leg + 1].pos
			local d = to - self.at
			if d.Magnitude > 0.05 then
				local flat = Vector3.new(d.X, 0, d.Z)
				if flat.Magnitude > 0.05 then
					self.look = self.look:Lerp(flat.Unit, 1 - math.exp(-9 * dt))
					self.look = self.look.Magnitude > 0.05 and self.look.Unit or flat.Unit
				end
			end
			if d.Magnitude <= move then
				self.at = to
				self.leg += 1
				move -= d.Magnitude
			else
				self.at += d.Unit * move
				move = 0
			end
		end
		self.room = path[math.min(self.leg + 1, #path)]
	end
	-- the surface he's on, from the shape of the passage. (A chamber's walls are round and far off: he takes the roof through those)
	local want, up = Vector3.zero, Vector3.yAxis
	local room, on = self.room, self.surface
	if room and on ~= "Floor" then
		if on == "Ceil" or room.chamber then
			want, up = Vector3.new(0, room.height - 0.15, 0), -Vector3.yAxis
		else
			local right = self.look:Cross(Vector3.yAxis) * (on == "WallR" and 1 or -1)
			want, up = right * (room.half - 0.2) + Vector3.new(0, math.min(3.4, room.height * 0.48), 0), -right
		end
	end
	local k = 1 - math.exp(-6 * dt)
	self.offset = self.offset:Lerp(want, k)
	-- (straight from floor to roof has no way round: tip him over sideways first)
	local tip = self.up:Dot(up) < -0.95 and self.look:Cross(up) * 0.4 or Vector3.zero
	local u = self.up:Lerp(up + tip, k)
	self.up = u.Magnitude > 0.05 and u.Unit or up
	if path and self.leg >= #path then
		self.path = nil
		return true
	end
	return path == nil
end

-- where he is and which way up, in the world
function Body:frame()
	return self.origin + self.at + self.offset, self.up, self.look
end

function Body:turnTo(world)
	local d = world - (self.origin + self.at)
	d = Vector3.new(d.X, 0, d.Z)
	if d.Magnitude > 0.1 then
		self.look = d.Unit
	end
end

return Body
