--[[
	AsperStalk: who has seen what, and when it's enough. Only the rules: no instances, no time of its own (AsperAI feeds it).
	------------------------------------------------------------
	ModuleScript in ServerScriptService. One record per player; nothing is shared between two of them but the time they've
	spent together (`pairs`).

	WATCHED --(enough sightings)--> HAUNTED --(five visions)--> INSANE. Nobody goes back a step in the same run.

	ENOUGH is whichever rule that applies to you is nearest. Each keeps its own number:
	  solo        `since` (sightings since Asper last came for you) reaches SOLO        while nobody else has been in Layer 2
	  separated   `since` reaches SEPARATED                                             once anybody has, while you're alone
	  group       `groupLeft` counts down to nothing                                    set to GROUP_LEFT by GROUP_TIME together
	The group rule never touches `since`, and the other two never touch `groupLeft`. In a group for less than GROUP_TIME no
	rule applies: sightings still count, and are waiting for you the moment you walk off on your own.
	Being told "two away" stays true if you then split up; a player already nearer than that is never put back.
]]

local AsperStalk = {}
AsperStalk.__index = AsperStalk

local function pairKey(a, b)
	return a < b and a .. ":" .. b or b .. ":" .. a
end

function AsperStalk.new(cfg)
	return setmetatable({ cfg = cfg, who = {}, pairs = {}, shared = false, ever = 0 }, AsperStalk)
end

-- `id` must be a number (UserId). Coming back keeps the old record
function AsperStalk:add(id)
	local r = self.who[id]
	if not r then
		r = { seen = 0, since = 0, groupLeft = nil, state = "Watched", visions = 0, alone = true, apart = math.huge }
		self.who[id] = r
		self.ever += 1
		self.shared = self.ever > 1
	end
	return r
end

-- groups = lists of ids that are near each other right now. Anyone in none of them (down, dead, gone) is with nobody
function AsperStalk:update(dt, groups)
	local cfg, near, company = self.cfg, {}, {}
	for _, g in groups do
		for i, a in g do
			company[a] = #g > 1
			for j = i + 1, #g do
				near[pairKey(a, g[j])] = { a, g[j] }
			end
		end
	end
	for id, r in self.who do
		r.apart = company[id] and 0 or r.apart + dt
		r.alone = r.apart > cfg.GRACE
	end
	for key, ids in near do
		local p = self.pairs[key] or { time = 0 }
		self.pairs[key] = p
		p.apart = 0
		p.time += dt
		if p.time >= cfg.GROUP_TIME then
			p.time = 0 -- (another five minutes before it's said again)
			for _, id in ids do
				local r = self.who[id]
				r.groupLeft = math.min(r.groupLeft or cfg.GROUP_LEFT, cfg.GROUP_LEFT)
			end
		end
	end
	for key, p in self.pairs do
		if not near[key] then
			p.apart += dt
			if p.apart > cfg.GRACE then
				self.pairs[key] = nil
			end
		end
	end
end

-- how many more sightings bring him, and by which rule
function AsperStalk:need(id)
	local r, cfg = self.who[id], self.cfg
	local n, rule = math.huge, "none"
	if not self.shared then
		n, rule = math.max(1, cfg.SOLO - r.since), "solo"
	elseif r.alone then
		n, rule = math.max(1, cfg.SEPARATED - r.since), "separated"
	end
	if r.groupLeft and r.groupLeft < n then
		n, rule = r.groupLeft, "group"
	end
	return n, rule
end

-- a real sighting. True (and the rule) if it's the one that brings him
function AsperStalk:sighting(id)
	local r = self.who[id]
	local n, rule = self:need(id)
	r.seen += 1
	r.since += 1
	if r.groupLeft then
		r.groupLeft -= 1
	end
	if n > 1 then
		return false, rule
	end
	self:haunt(id)
	return true, rule
end

function AsperStalk:haunt(id)
	local r = self.who[id]
	r.since, r.groupLeft = 0, nil
	if r.state == "Watched" then
		r.state = "Haunted"
	end
end

-- the next vision's number, or nil: none left (or not haunted)
function AsperStalk:vision(id, max)
	local r = self.who[id]
	if r.state ~= "Haunted" or r.visions >= max then
		return nil
	end
	r.visions += 1
	return r.visions
end

-- is every one of these insane? (nobody at all: no)
function AsperStalk:allInsane(ids)
	for _, id in ids do
		if self.who[id].state ~= "Insane" then
			return false
		end
	end
	return #ids > 0
end

-- every rule, by itself and against the others. AsperAI runs it in Studio
function AsperStalk.selfTest(cfg)
	local function run(s, seconds, groups)
		for _ = 1, seconds do
			s:update(1, groups)
		end
	end
	local function sights(s, id, n)
		local hit
		for i = 1, n do
			hit = s:sighting(id) and i or hit
		end
		return hit
	end
	local s = AsperStalk.new(cfg) -- solo: the eighth, not one sooner; and again eight later
	s:add(1)
	run(s, 1000, { { 1 } })
	assert(sights(s, 1, 7) == nil and s:sighting(1) and s.who[1].state == "Haunted", "solo eight")
	assert(sights(s, 1, 8) == 8, "solo again")
	s = AsperStalk.new(cfg) -- separated: the third; the other player's count untouched
	s:add(1); s:add(2)
	run(s, 10, { { 1 }, { 2 } })
	assert(sights(s, 1, 3) == 3 and s.who[2].seen == 0 and s:need(2) == 3, "separated three")
	s = AsperStalk.new(cfg) -- together, short: nothing applies; walking off, it all counts
	s:add(1); s:add(2)
	run(s, 100, { { 1, 2 } })
	assert(sights(s, 1, 5) == nil and s:need(1) == math.huge, "a short group is safe")
	run(s, 10, { { 1 }, { 2 } })
	assert(s:need(1) == 1 and s:sighting(1), "splitting up is not")
	s = AsperStalk.new(cfg) -- five minutes: everyone two away, whatever they had, and it stays after splitting up
	s:add(1); s:add(2); s:add(3)
	run(s, 60, { { 1, 2 }, { 3 } })
	run(s, 245, { { 1, 2, 3 } })
	assert(s:need(1) == 2 and s:need(2) == 2 and s:need(3) == math.huge and s.who[1].since == 0, "group five minutes: only those who had them")
	run(s, 10, { { 1 }, { 2 }, { 3 } })
	assert(select(2, s:need(1)) == "group" and s:need(3) == 3 and sights(s, 1, 2) == 2 and s:need(2) == 2, "group stays, one at a time")
	s = AsperStalk.new(cfg) -- a break shorter than GRACE doesn't reset it; a longer one does
	s:add(1); s:add(2)
	run(s, 200, { { 1, 2 } }); run(s, 4, {}); run(s, 101, { { 1, 2 } })
	assert(s:need(1) == 2, "short break")
	s = AsperStalk.new(cfg)
	s:add(1); s:add(2)
	run(s, 200, { { 1, 2 } }); run(s, 20, {}); run(s, 200, { { 1, 2 } })
	assert(s:need(1) == math.huge, "long break")
	s.who[1].since = 2 -- already one away on their own: the group rule must not put them back
	run(s, 150, { { 1, 2 } }); run(s, 10, {})
	assert(s:need(1) == 1 and s.who[1].groupLeft == 2, "never put back")
	s:haunt(1)
	for i = 1, 5 do assert(s:vision(1, 5) == i, "visions") end
	assert(s:vision(1, 5) == nil and s:vision(2, 5) == nil and not s:allInsane({}), "never a sixth")
	return true
end

return AsperStalk
