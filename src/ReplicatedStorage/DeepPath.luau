--[[
	DeepPath: getting about in the Deep Catacombs, for whatever lives there (DeepLayout is the map; this reads it).
	------------------------------------------------------------
	ModuleScript in ReplicatedStorage. Pure maths on DeepLayout's plan, the same on the server and every screen, so nothing
	that moves by it can end up in the rock. Positions are relative to DeepOrigin.

	  locate(layout, rel)        the junction, passage and distance along it that `rel` is in
	  route(layout, from, to)    the way there: { { pos, half, height, chamber } ... } down the middle of the passages, and its length
	  samples(layout, rel, r)    places to stand within r: { pos, dir (along the passage), half, height, node, arm } every 4 studs
]]

local DeepConfig = require(script.Parent:WaitForChild("DeepConfig"))
local DeepLayout = require(script.Parent:WaitForChild("DeepLayout"))

local DeepPath = {}

local function flat(v)
	return Vector3.new(v.X, 0, v.Z)
end

local function along(node, arm, d)
	local p = node.pos + arm.dir * d
	return Vector3.new(p.X, DeepLayout.floorAlong(node, arm, d), p.Z)
end

function DeepPath.locate(layout, rel)
	local best, at = math.huge, nil
	for _, c in layout:near(rel, DeepConfig.CELL * 1.5) do
		local node = layout:node(c[1], c[2])
		local off = flat(rel - node.pos)
		if off.Magnitude < node.radius then
			return { node = node, d = off.Magnitude, out = 0 }
		end
		for _, arm in node.arms do
			local d = math.clamp(off:Dot(arm.dir), 0, arm.len)
			local out = (off - arm.dir * d).Magnitude - arm.half
			if out < best then
				best, at = out, { node = node, arm = arm, d = d, out = math.max(0, out) }
			end
		end
	end
	return at
end

-- round the middle of a chamber with something standing in it (the well)
local function through(node, a, b)
	if node.poi ~= "Root" then
		return { node.pos }
	end
	-- (past it already: nothing to go round)
	local ab = flat(b - a)
	local t = math.clamp(flat(node.pos - a):Dot(ab) / math.max(ab:Dot(ab), 1e-6), 0, 1)
	if (flat(node.pos - a) - ab * t).Magnitude > 7 then
		return {}
	end
	local da, db = flat(a - node.pos).Unit, flat(b - node.pos).Unit
	local side = da + db
	side = side.Magnitude > 0.2 and side.Unit or Vector3.new(-da.Z, 0, da.X)
	return { node.pos + side * 9.5 }
end

function DeepPath.route(layout, from, to)
	local A, B = DeepPath.locate(layout, from), DeepPath.locate(layout, to)
	if not A or not B then
		return nil
	end
	local function room(L)
		return L.arm and { half = L.arm.half, height = L.arm.height } or { half = L.node.radius, height = L.node.height, chamber = true }
	end
	local path, length = {}, 0
	local function add(pos, r)
		local last = path[#path]
		if last then
			length += (pos - last.pos).Magnitude
		end
		table.insert(path, { pos = pos, half = r.half, height = r.height, chamber = r.chamber })
	end
	add(from, room(A))
	if A.node.key == B.node.key and (A.arm == B.arm or not (A.arm and B.arm)) and A.node.poi ~= "Root" then
		local arm = A.arm ~= B.arm and (A.arm or B.arm)
		if arm then -- (in or out by the passage's mouth: straight across cuts through the rock beside it, into the next passage)
			add(along(A.node, arm, A.node.radius + 0.1), { half = arm.half, height = arm.height })
		end
		add(to, room(B))
		return path, length
	end
	-- (shortest way over the junctions, from A's to B's: a few dozen at most)
	local open, cost, came, goal = { A.node }, { [A.node.key] = 0 }, {}, B.node.key
	local done, n = {}, 0
	while #open > 0 and n < 260 do
		local bi, bs = 1, math.huge
		for i, q in open do
			local s = cost[q.key] + flat(q.pos - B.node.pos).Magnitude
			if s < bs then
				bi, bs = i, s
			end
		end
		local q = table.remove(open, bi)
		if q.key == goal then
			break
		end
		if not done[q.key] then
			done[q.key] = true
			n += 1
			for _, arm in q.arms do
				if arm.to and not arm.blocked then
					local m = layout:node(arm.to[1], arm.to[2])
					local c = cost[q.key] + (flat(arm.stop - q.pos)).Magnitude + (flat(m.pos - arm.stop)).Magnitude
					if c < (cost[m.key] or math.huge) then
						cost[m.key], came[m.key] = c, { q, arm }
						table.insert(open, m)
					end
				end
			end
		end
	end
	if goal ~= A.node.key and not came[goal] then
		return nil
	end
	local hops, key = {}, goal
	while came[key] do
		table.insert(hops, 1, { from = came[key][1], arm = came[key][2], to = key })
		key = came[key][1].key
	end
	-- (starting or ending past the junction, on the way itself: don't walk back to it)
	local skipFirst = A.arm and hops[1] and hops[1].arm == A.arm
	local last = hops[#hops]
	local function back(node, fromNode)
		for _, arm in node.arms do
			if arm.to and layout:node(arm.to[1], arm.to[2]).key == fromNode.key then
				return arm
			end
		end
		return nil
	end
	local nodes = { A.node }
	for _, h in hops do
		table.insert(nodes, layout:node(h.arm.to[1], h.arm.to[2]))
	end
	for i, node in nodes do
		local into = i > 1 and back(node, nodes[i - 1]) or (i == 1 and A.arm) or nil
		local out = i < #nodes and hops[i].arm or (i == #nodes and B.arm) or nil
		local pass = (i == 1 and skipFirst) or (i == #nodes and i > 1 and into and B.arm == into)
		if i > 1 and into then
			local r = { half = into.half, height = into.height }
			if not (pass and i == #nodes) then
				add(along(node, into, into.slopeFrom), r)
			end
		elseif i == 1 and into and not pass then
			add(along(node, into, math.min(A.d, into.slopeFrom)), { half = into.half, height = into.height })
		end
		if not pass then
			local a = into and along(node, into, node.radius) or from
			local b = out and along(node, out, node.radius) or to
			-- (already in it, or going no further: straight across. By way of the middle, somebody who asks again halfway is sent back)
			local across = node.poi ~= "Root" and ((i == 1 and not A.arm) or (i == #nodes and not B.arm))
			for _, p in across and {} or through(node, a, b) do
				add(p, { half = node.radius, height = node.height, chamber = true })
			end
			if out then
				add(along(node, out, i == #nodes and math.min(B.d, out.slopeFrom) or out.slopeFrom), { half = out.half, height = out.height })
			end
		end
		if i < #nodes then
			add(out.stop, { half = out.half, height = out.height })
		end
	end
	add(to, room(B))
	return path, length, last
end

-- chambers with something standing in the middle
local CLUTTERED = { Root = true, Fontis = true, Quarry = true, PillarHall = true, Cavein = true, Refuge = true, Circle = true }

function DeepPath.samples(layout, rel, range)
	local out = {}
	for _, c in layout:near(rel, range + DeepConfig.CELL * 0.6) do
		local node = layout:node(c[1], c[2])
		if (flat(node.pos - rel)).Magnitude <= range and not CLUTTERED[node.poi] then
			table.insert(out, { pos = node.pos, dir = Vector3.zAxis, half = node.radius, height = node.height, node = node })
		end
		for _, arm in node.arms do
			if not arm.entry and not arm.blocked then -- (a fallen passage is full of rock)
				for d = node.radius + 0.8, arm.len, 4 do
					local p = along(node, arm, d)
					if (p - rel).Magnitude <= range then
						table.insert(out, { pos = p, dir = arm.dir, half = arm.half, height = arm.height, node = node, arm = arm, d = d })
					end
				end
			end
		end
	end
	return out
end

return DeepPath
