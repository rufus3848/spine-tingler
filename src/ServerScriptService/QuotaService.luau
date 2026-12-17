--[[
	SPINETINGLER - The quota across dives (server)
	------------------------------------------------------------
	ModuleScript in ServerScriptService (the game). Every number is in ReplicatedStorage.QuotaConfig.

	A DIVE is one server: the street, the descent, out by an extraction borehole or dead. When every
	player is out or dead, SpinetinglerSession calls QuotaService.endDive:
	  - nobody got out (a wipe), or the last dive of a quota missed it: DISMISSED, back to the lobby;
	  - otherwise the next dive: the whole team is sent to a fresh server (new rooms) of this place.
	    When the last dive of a quota hits it, everyone is paid what's over it (FUNDS, x the
	    difficulty's rewards) and the next, bigger quota starts.
	A report (DiveReport remote) is shown on every screen first.

	CARRYING THE STATE TO THE NEXT SERVER: MemoryStore hash map "SpinetinglerQuota_v1", key = each
	member's UserId, { party, quota, dive, haul, target, streak, diff, at }, TTL 15 min, written just
	before the teleport. The new server only accepts an entry whose `party` matches the party id in the
	player's teleport data (so a stale entry never leaks into a fresh run from the lobby), then deletes it.
	Teleport data alone proves nothing (it can be faked); the MemoryStore entry can't be.

	WHAT THE SCREENS READ (ReplicatedStorage attributes): QuotaIndex, QuotaTarget, QuotaHaul, QuotaDive,
	QuotaDives, QuotaStreak; DiveResult ("next", "passed", "dismissed", "wipe") and
	AllDeadCountdown (seconds left on the report: the round is over). Player attribute: Extracted.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")
local MemoryStoreService = game:GetService("MemoryStoreService")
local TeleportService = game:GetService("TeleportService")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")

local QuotaConfig = require(ReplicatedStorage:WaitForChild("QuotaConfig"))
local DifficultyConfig = require(ReplicatedStorage:WaitForChild("DifficultyConfig"))
local DifficultyService = require(ServerScriptService:WaitForChild("DifficultyService"))
local Profile = require(ServerScriptService:WaitForChild("PlayerProfile"))

--// CONFIG ------------------------------------------------------
local MAP_NAME = "SpinetinglerQuota_v1"
local ENTRY_TTL = 900 -- seconds an entry waits for the next server
local READ_TIMEOUT = 4
local REPORT_TIME = 12 -- seconds the dive report is shown before the team moves on
local TELEPORT_RETRIES = 3
--// END CONFIG --------------------------------------------------

local QuotaService = {}

local map
pcall(function()
	map = MemoryStoreService:GetHashMap(MAP_NAME)
end)

local reportRemote = ReplicatedStorage:FindFirstChild("DiveReport") or Instance.new("RemoteEvent")
reportRemote.Name = "DiveReport"
reportRemote.Parent = ReplicatedStorage

-- the run (fresh unless a carried-over entry is found)
local state = {
	party = HttpService:GenerateGUID(false),
	quota = 1,
	dive = 1,
	haul = 0, -- brought up so far towards this quota
	target = nil, -- set when this quota's first dive starts (players and difficulty known then)
	streak = 0, -- quotas hit in a row
	diff = nil,
}
local carried = false -- the state came from the previous server
local stats = {} -- [userId] = { name, brought, extractedAt, diedBy, diedRoom, lost, revives, noise, wakes }
local ending = false

local function playerCount()
	return math.max(1, #Players:GetPlayers())
end

local function target()
	return state.target or QuotaConfig.quotaFor(state.quota, playerCount(), DifficultyService.id())
end

local function publish()
	ReplicatedStorage:SetAttribute("QuotaIndex", state.quota)
	ReplicatedStorage:SetAttribute("QuotaTarget", target())
	ReplicatedStorage:SetAttribute("QuotaHaul", math.floor(state.haul))
	ReplicatedStorage:SetAttribute("QuotaDive", state.dive)
	ReplicatedStorage:SetAttribute("QuotaDives", QuotaConfig.DIVES_PER_QUOTA)
	ReplicatedStorage:SetAttribute("QuotaStreak", state.streak)
end

local function statsFor(plr)
	local s = stats[plr.UserId]
	if not s then
		s = { name = plr.DisplayName, brought = 0, lost = 0, revives = 0, noise = 0, wakes = 0 }
		stats[plr.UserId] = s
	end
	return s
end

--// PICKING UP THE PREVIOUS SERVER'S STATE ----------------------
local function readEntry(plr)
	local data = plr:GetJoinData().TeleportData
	local party = type(data) == "table" and data.quotaParty
	if type(party) ~= "string" or not map then
		return nil
	end
	local result, done = nil, false
	task.spawn(function()
		local ok, v = pcall(function()
			return map:GetAsync(tostring(plr.UserId))
		end)
		if ok and type(v) == "table" and v.party == party then
			result = v
			pcall(function()
				map:RemoveAsync(tostring(plr.UserId))
			end)
		elseif not ok then
			warn("[Quota] MemoryStore read failed: " .. tostring(v))
		end
		done = true
	end)
	local t0 = os.clock()
	while not done and os.clock() - t0 < READ_TIMEOUT do
		task.wait(0.05)
	end
	return result
end

local function num(v, lo, hi)
	return type(v) == "number" and v == v and math.clamp(math.floor(v), lo, hi) or nil
end

local function adopt(e)
	if carried then
		return
	end
	local quota, dive = num(e.quota, 1, 1000), num(e.dive, 1, QuotaConfig.DIVES_PER_QUOTA)
	if not (quota and dive) then
		return
	end
	carried = true
	state.party = e.party
	state.quota, state.dive = quota, dive
	state.haul = num(e.haul, 0, 1e9) or 0
	state.target = num(e.target, 1, 1e9)
	state.streak = num(e.streak, 0, 1000) or 0
	state.diff = type(e.diff) == "string" and DifficultyConfig.byId[e.diff] and e.diff or nil
	if state.diff then
		DifficultyService.force(state.diff) -- (the difficulty holds for the whole quota run)
	end
	print(("[Quota] carried over: quota %d, dive %d, haul %d / %s, streak %d"):format(state.quota, state.dive, state.haul, tostring(state.target), state.streak))
	publish()
end

local function onPlayer(plr)
	statsFor(plr)
	publish()
	task.spawn(function()
		local e = readEntry(plr)
		if e and plr.Parent == Players then
			adopt(e)
		end
	end)
end
Players.PlayerAdded:Connect(onPlayer)
for _, plr in ipairs(Players:GetPlayers()) do
	onPlayer(plr)
end
Players.PlayerRemoving:Connect(function()
	task.defer(publish)
end)

--// DURING THE DIVE ----------------------------------------------
-- the street has closed and the dive starts: this quota's target is fixed now (players, difficulty)
function QuotaService.diveStarted()
	state.diff = DifficultyService.id()
	if not state.target then
		state.target = QuotaConfig.quotaFor(state.quota, playerCount(), state.diff)
	end
	publish()
end

-- `plr` came up the borehole with `amount` FUNDS worth (already x depth and difficulty)
function QuotaService.extracted(plr, amount)
	local s = statsFor(plr)
	s.brought += amount
	s.extractedAt = s.extractedAt or os.clock()
	state.haul += amount
	plr:SetAttribute("Extracted", true)
	publish()
end

-- something worth remembering for the report: ("death", killedBy, room, lostValue), ("revive"),
-- ("noise"), ("wake")
function QuotaService.note(plr, kind, a, b, c)
	if typeof(plr) ~= "Instance" or not plr:IsA("Player") then
		return
	end
	local s = statsFor(plr)
	if kind == "death" then
		s.diedBy, s.diedRoom, s.lost = a, b, c or 0
	elseif kind == "revive" then
		s.revives += 1
	elseif kind == "noise" then
		s.noise += 1
	elseif kind == "wake" then
		s.wakes += 1
	end
end

-- loud things count for the LOUDEST award (the same event the monsters listen to)
task.spawn(function()
	local ev = ServerStorage:WaitForChild("CreatureNoise", 60)
	if ev then
		ev.Event:Connect(function(plr)
			QuotaService.note(plr, "noise")
		end)
	end
end)

function QuotaService.isExtracted(plr)
	return plr:GetAttribute("Extracted") == true
end

--// THE END OF A DIVE ---------------------------------------------
-- what happens after dive `dive` with `haul` brought up towards `goal` (anyOut: someone got out)
local function decide(dive, haul, goal, anyOut)
	if not anyOut then
		return "wipe"
	elseif dive < QuotaConfig.DIVES_PER_QUOTA then
		return "next"
	end
	return haul >= goal and "passed" or "dismissed"
end

local function awards(rows)
	local function best(field, min)
		local who, v = nil, min
		for _, r in ipairs(rows) do
			if (r[field] or 0) > v then
				who, v = r, r[field]
			end
		end
		return who
	end
	local list = {}
	local greedy = best("lost", 0)
	if greedy then
		table.insert(list, { who = greedy.name, award = "MOST GREEDY" })
	end
	local hero = best("revives", 0)
	if hero then
		table.insert(list, { who = hero.name, award = "HERO" })
	end
	local first
	for _, r in ipairs(rows) do
		if r.extractedAt and (not first or r.extractedAt < first.extractedAt) then
			first = r
		end
	end
	if first and #rows > 1 then
		table.insert(list, { who = first.name, award = "COWARD" })
	end
	local loud = best("noise", 2)
	if loud then
		table.insert(list, { who = loud.name, award = "LOUDEST" })
	end
	local alarm = best("wakes", 0)
	if alarm then
		table.insert(list, { who = alarm.name, award = "ALARM CLOCK" })
	end
	return list
end

local function writeEntries(list)
	if not map then
		return false
	end
	local entry = {
		party = state.party, quota = state.quota, dive = state.dive, haul = math.floor(state.haul),
		target = state.target, streak = state.streak, diff = state.diff, at = os.time(),
	}
	local ok = true
	for _, plr in ipairs(list) do
		local good = pcall(function()
			map:SetAsync(tostring(plr.UserId), entry, ENTRY_TTL)
		end)
		ok = ok and good
	end
	return ok
end

local function teleportNext(list)
	if RunService:IsStudio() then
		print("[Quota] (Studio) would send the team to the next dive:", state.quota, state.dive)
		return false
	end
	if not writeEntries(list) then
		warn("[Quota] couldn't save the run for the next dive")
		return false
	end
	for attempt = 1, TELEPORT_RETRIES do
		local ok, err = pcall(function()
			local code = TeleportService:ReserveServer(game.PlaceId)
			local options = Instance.new("TeleportOptions")
			options.ReservedServerAccessCode = code
			options:SetTeleportData({ quotaParty = state.party })
			TeleportService:TeleportAsync(game.PlaceId, list, options)
		end)
		if ok then
			print("[Quota] sending", #list, "player(s) to dive", state.dive, "of quota", state.quota)
			return true
		end
		warn("[Quota] next-dive teleport failed (attempt " .. attempt .. "): " .. tostring(err))
		task.wait(1.5)
	end
	return false
end

-- Called once by SpinetinglerSession when every player is out or dead. `toMenu(list)` sends players
-- back to the lobby (or ends the run in Studio).
function QuotaService.endDive(toMenu)
	if ending then
		return
	end
	ending = true
	local rows, anyOut = {}, false
	for _, s in pairs(stats) do
		table.insert(rows, s)
		anyOut = anyOut or s.extractedAt ~= nil
	end
	table.sort(rows, function(a, b)
		return a.brought > b.brought
	end)

	local goal = target()
	state.target = goal -- (in case the street never closed normally: the dive still counts)
	state.diff = state.diff or DifficultyService.id()
	local extra = 0
	local before = { quota = state.quota, dive = state.dive, haul = math.floor(state.haul), target = goal }
	local result = decide(state.dive, state.haul, goal, anyOut)
	if result == "next" then
		state.dive += 1
	elseif result == "passed" then
		extra = math.floor(state.haul - goal)
		state.streak += 1
		state.quota += 1
		state.dive = 1
		state.haul = 0
		state.target = nil
	end

	-- paid now (each player gets the team's surplus, x the difficulty's rewards)
	local pay = math.floor(extra * (DifficultyConfig.mult("rewards") or 1))
	if pay > 0 then
		local ok, Economy = pcall(function()
			return require(ServerScriptService:WaitForChild("Economy", 5))
		end)
		for _, plr in ipairs(Players:GetPlayers()) do
			if ok and Economy then
				Economy.addMoney(plr, pay, "QUOTA MET")
			end
		end
	end
	-- the best streak goes on the profile (the end of a session)
	if result == "wipe" or result == "dismissed" then
		for _, plr in ipairs(Players:GetPlayers()) do
			local d = Profile.get(plr)
			if d then
				d.bestStreak = math.max(type(d.bestStreak) == "number" and d.bestStreak or 0, state.streak)
				task.spawn(Profile.save, plr)
			end
		end
	end

	local report = {
		result = result,
		quota = before.quota, dive = before.dive, dives = QuotaConfig.DIVES_PER_QUOTA,
		haul = before.haul, target = before.target, streak = state.streak, pay = pay,
		players = rows, awards = awards(rows),
	}
	reportRemote:FireAllClients(report)
	print(("[Quota] dive over: %s (haul %d / %d)"):format(result, before.haul, before.target))
	publish()

	-- (AllDeadCountdown = "the round is over": BruteAI stops, the spectate screen counts down)
	ReplicatedStorage:SetAttribute("DiveResult", result)
	for t = REPORT_TIME, 1, -1 do
		ReplicatedStorage:SetAttribute("AllDeadCountdown", t)
		task.wait(1)
	end

	local list = Players:GetPlayers()
	if (result == "next" or result == "passed") and teleportNext(list) then
		return
	end
	toMenu(list)
end

-- self-check of the rule that decides pass / fail
do
	local n = QuotaConfig.DIVES_PER_QUOTA
	assert(decide(1, 0, 100, false) == "wipe")
	assert(decide(1, 0, 100, true) == "next")
	assert(decide(n, 100, 100, true) == "passed")
	assert(decide(n, 99, 100, true) == "dismissed")
	assert(decide(n, 500, 100, false) == "wipe")
end

publish()
return QuotaService
