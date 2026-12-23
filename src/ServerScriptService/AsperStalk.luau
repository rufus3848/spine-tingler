--[[
	AsperStalk: who has seen what, and when it's enough. Only the rules: no instances, no time of its own (AsperAI feeds it).
	------------------------------------------------------------
	ModuleScript in ServerScriptService. One record per player, and nothing in it depends on anybody else's.

	WATCHED --(SIGHTINGS of your own minions)--> INSANE. The same number for everybody, together or not (owner's rule, 23 Dec 2026).
	Nobody goes back a step in the same run.

	ALONE only changes how OFTEN they come (AsperConfig.OBSERVER.ALONE_GAP), never how many it takes: apart from everybody for GRACE
	seconds while there IS somebody else on their feet down here. The only one down here counts as a group.
]]

local AsperStalk = {}
AsperStalk.__index = AsperStalk

function AsperStalk.new(cfg)
	return setmetatable({ cfg = cfg, who = {}, solo = true }, AsperStalk)
end

-- `id` must be a number (UserId). Coming back keeps the old record
function AsperStalk:add(id)
	local r = self.who[id]
	if not r then
		r = { seen = 0, since = 0, state = "Watched", visions = 0, alone = false, apart = 0 }
		self.who[id] = r
	end
	return r
end

-- groups = lists of ids that are near each other right now (everybody who's on their feet is in one, if only their own)
function AsperStalk:update(dt, groups)
	local apart = {}
	self.solo = #groups == 0 or #groups == 1 and #groups[1] == 1
	for _, g in groups do
		if #g == 1 and not self.solo then
			apart[g[1]] = true
		end
	end
	for id, r in self.who do
		r.apart = apart[id] and r.apart + dt or 0
		r.alone = r.apart > self.cfg.GRACE
	end
end

-- how many more sightings it takes
function AsperStalk:need(id)
	return self.cfg.SIGHTINGS - self.who[id].since
end

-- a real sighting. True if it's the one that does it (and every SIGHTINGS after that: he turns to them again)
function AsperStalk:sighting(id)
	local r = self.who[id]
	r.seen += 1
	r.since += 1
	if self:need(id) > 0 then
		return false
	end
	self:madden(id)
	return true
end

function AsperStalk:madden(id)
	local r = self.who[id]
	r.since, r.state = 0, "Insane"
end

-- the next vision's number: each is worse than the last. Nil: they've had all of those (or aren't insane)
function AsperStalk:vision(id, max)
	local r = self.who[id]
	if r.state ~= "Insane" or r.visions >= max then
		return nil
	end
	r.visions += 1
	return r.visions
end

-- AsperAI runs it in Studio
function AsperStalk.selfTest(cfg)
	local n = cfg.SIGHTINGS
	local function sights(s, id, times)
		local hit
		for i = 1, times do
			hit = s:sighting(id) and i or hit
		end
		return hit
	end
	for name, groups in { solo = { { 1 } }, together = { { 1, 2 } }, apart = { { 1 }, { 2 } } } do
		local s = AsperStalk.new(cfg)
		s:add(1); s:add(2)
		for _ = 1, 400 do
			s:update(1, groups)
		end
		assert(sights(s, 1, n - 1) == nil and s.who[1].state == "Watched", name .. ": not one sooner")
		assert(s:vision(1, 5) == nil, name .. ": no visions before that")
		assert(s:sighting(1) and s.who[1].state == "Insane", name .. ": insane")
		assert(s.who[2].seen == 0 and s:need(2) == n and s.who[2].state == "Watched", name .. ": nobody else's count")
		assert(sights(s, 1, n) == n, name .. ": again")
		assert(s.who[1].alone == (name == "apart"), name .. ": alone")
		for i = 1, 5 do assert(s:vision(1, 5) == i, "visions") end
		assert(s:vision(1, 5) == nil and s:vision(2, 5) == nil, "never a sixth")
	end
	local s = AsperStalk.new(cfg)
	s:add(1); s:add(2)
	s:update(cfg.GRACE - 1, { { 1 }, { 2 } }); s:update(1, { { 1, 2 } }); s:update(cfg.GRACE - 1, { { 1 }, { 2 } })
	assert(not s.who[1].alone, "a short break isn't alone")
	s:update(2, { { 1 }, { 2 } })
	assert(s.who[1].alone and s.who[2].alone, "a longer one is")
	s:update(1, { { 1 } })
	assert(not s.who[1].alone and s.solo, "the last one left is a group again")
	return true
end

return AsperStalk
