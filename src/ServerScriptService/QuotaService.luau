--[[
	SPINETINGLER - The team quota and the end of a run (server)
	------------------------------------------------------------
	ModuleScript in ServerScriptService (the game). Every number is in ReplicatedStorage.QuotaConfig.

	A RUN is one server: the street, then stretch after stretch of rooms with a lift at the end of each
	(Biomes.isExtraction). Everything sold at a recovery chute (ChuteService) or the ore machine (OreSystem) is
	paid to the seller at once (Economy) and reported here with earned(): it counts towards the team's quota.
	ElevatorService asks evaluate() once the gates are shut, and then either nextStretch() (CONTINUE RUN),
	finish("home") (RETURN TO LOBBY) or lets the fall kill everyone. When nobody is left, SpinetinglerSession
	calls finish() and everyone goes back to the lobby.
	What you make over a quota carries on to the next one.

	WHAT THE SCREENS READ (ReplicatedStorage attributes): QuotaIndex, QuotaTarget, QuotaHaul, QuotaStreak (quotas
	met), QuotaLift (the lift's room number); DiveResult ("home", "out", "wipe", "fell") and AllDeadCountdown (the run is
	over: BruteAI stops, the spectate screen counts down). Player attributes: RunEarned, Extracted.
	Remote DiveReport (server -> clients): the results screen (SpinetinglerDiveReport).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")

local Biomes = require(ReplicatedStorage:WaitForChild("Biomes"))
local QuotaConfig = require(ReplicatedStorage:WaitForChild("QuotaConfig"))
local DifficultyService = require(ServerScriptService:WaitForChild("DifficultyService"))
local Profile = require(ServerScriptService:WaitForChild("PlayerProfile"))

local SAVE_WAIT = 8 -- seconds at most to wait for everyone's profile to save before the teleport

local QuotaService = {}

local reportRemote = ReplicatedStorage:FindFirstChild("DiveReport") or Instance.new("RemoteEvent")
reportRemote.Name = "DiveReport"
reportRemote.Parent = ReplicatedStorage

local state = {
	quota = 1,
	from = 1, -- this stretch's first room...
	lift = select(2, Biomes.stretch(1)), -- ...and the lift at its end
	haul = 0, -- sold so far towards this quota (starts with what was over the last one)
	target = nil, -- fixed when the run / stretch starts
	crew = 1, -- players it was worked out for
	last = 0, -- the last quota
	inHand = 0,
	streak = 0, -- quotas met
}
local stats = {} -- [userId] = { name, brought, diedBy, diedRoom, lost, revives, noise, wakes, out }
local ending = false

local function work(players)
	return QuotaConfig.quotaFor(state.from, state.lift, players, DifficultyService.id(), state.streak, state.last, state.inHand)
end

local function publish()
	ReplicatedStorage:SetAttribute("QuotaIndex", state.quota)
	ReplicatedStorage:SetAttribute("QuotaTarget", state.target or work(math.max(1, #Players:GetPlayers())))
	ReplicatedStorage:SetAttribute("QuotaHaul", math.floor(state.haul))
	ReplicatedStorage:SetAttribute("QuotaStreak", state.streak)
	ReplicatedStorage:SetAttribute("QuotaLift", state.lift)
end

local function statsFor(plr)
	local s = stats[plr.UserId]
	if not s then
		s = { name = plr.DisplayName, brought = 0, lost = 0, revives = 0, noise = 0, wakes = 0 }
		stats[plr.UserId] = s
	end
	return s
end

local function onPlayer(plr)
	statsFor(plr)
	plr:SetAttribute("RunEarned", stats[plr.UserId].brought)
	publish()
end
Players.PlayerAdded:Connect(onPlayer)
for _, plr in ipairs(Players:GetPlayers()) do
	onPlayer(plr)
end
-- someone left: the quota comes down to what the smaller team can be asked for (never back up)
Players.PlayerRemoving:Connect(function()
	task.defer(function()
		local n = math.max(1, #Players:GetPlayers())
		if state.target and n < state.crew and not ending then
			state.crew = n
			state.target = math.min(state.target, work(n))
		end
		publish()
	end)
end)

--// DURING THE RUN ------------------------------------------------
-- the street has closed: the quota is fixed now (players, difficulty)
function QuotaService.diveStarted()
	state.crew = math.max(1, #Players:GetPlayers())
	state.target = work(state.crew)
	publish()
	print(("[Quota] quota 1: %d FUNDS by room %d (%d player(s), %s)"):format(state.target, state.lift, state.crew, DifficultyService.id()))
end

-- `plr` sold something for `amount` FUNDS (already paid to them): it counts towards the quota
function QuotaService.earned(plr, amount)
	if type(amount) ~= "number" or amount ~= amount or amount <= 0 then
		return
	end
	local s = statsFor(plr)
	s.brought += amount
	state.haul += amount
	plr:SetAttribute("RunEarned", s.brought)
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
	elseif kind == "back" then
		s.diedBy, s.diedRoom = nil, nil -- (given a new body at a lift: ElevatorService)
	elseif kind == "paid" then
		s.paid = a -- (what they were paid for getting out: ExtractionService)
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

--// AT THE LIFT ---------------------------------------------------
function QuotaService.met(haul, target)
	return haul >= target
end

-- is the quota met? (met, haul, target)
function QuotaService.evaluate()
	state.target = state.target or work(math.max(1, #Players:GetPlayers()))
	return QuotaService.met(math.floor(state.haul), state.target), math.floor(state.haul), state.target
end

-- CONTINUE RUN from lift room `lift`: the next quota. `carried` = what everyone still alive has on them (FUNDS)
function QuotaService.nextStretch(lift, carried)
	state.streak += 1
	state.quota += 1
	state.haul = math.max(0, state.haul - (state.target or 0))
	state.last = state.target or 0
	state.inHand = state.haul + (carried or 0)
	state.from = lift + 1
	state.lift = select(2, Biomes.stretch(lift + 1))
	state.crew = math.max(1, #Players:GetPlayers())
	state.target = work(state.crew)
	publish()
	print(("[Quota] quota %d: %d FUNDS by room %d (%d already in)"):format(state.quota, state.target, state.lift, state.haul))
end

--// THE RESULTS ---------------------------------------------------
local function awards(rows)
	local list = {}
	local function best(field, min, award)
		local who, v = nil, min
		for _, r in ipairs(rows) do
			if (r[field] or 0) > v then
				who, v = r, r[field]
			end
		end
		if who then
			table.insert(list, { who = who.name, award = award })
		end
	end
	best("lost", 0, "MOST GREEDY")
	best("revives", 0, "HERO")
	best("noise", 2, "LOUDEST")
	best("wakes", 0, "ALARM CLOCK")
	return list
end

-- the results as the screens draw them. result: "lift" (quota met, a choice to make), "home", "wipe", "fell"
function QuotaService.report(result, extra)
	local met, haul, target = QuotaService.evaluate()
	local rows = {}
	for _, s in pairs(stats) do
		table.insert(rows, s)
	end
	table.sort(rows, function(a, b)
		return a.brought > b.brought
	end)
	local r = { result = result, quota = state.quota, room = state.lift, haul = haul, target = target, met = met,
		streak = state.streak + (met and result ~= "wipe" and result ~= "out" and 1 or 0), players = rows, awards = awards(rows) }
	for k, v in pairs(extra or {}) do
		r[k] = v
	end
	return r
end

function QuotaService.show(report)
	reportRemote:FireAllClients(report)
end

-- what the next quota would be if the team carried on (for the results screen): target, already in
function QuotaService.preview(lift, carried)
	local from = lift + 1
	local over = math.max(0, math.floor(state.haul) - (state.target or 0))
	local target = QuotaConfig.quotaFor(from, select(2, Biomes.stretch(from)), math.max(1, #Players:GetPlayers()),
		DifficultyService.id(), state.streak + 1, state.target or 0, over + (carried or 0))
	return target, over
end

QuotaService.toMenu = nil -- (set by SpinetinglerSession: takes the team to a new headquarters, or the lobby if that fails)

-- The run is over: the results screen, everything saved, then everyone goes back to the lobby.
-- result nil = nobody is left alive. Only ever runs once.
function QuotaService.finish(result)
	if ending then
		return
	end
	ending = true
	if not result then
		result = ReplicatedStorage:GetAttribute("LiftFell") and "fell" or "wipe"
		for _, s in pairs(stats) do
			if s.paid then
				result = "out" -- (somebody left from the headquarters after Layer 2: Entrance)
			end
		end
	end
	local report = QuotaService.report(result)
	print(("[Quota] run over: %s (%d / %d, %d quota(s) met)"):format(report.result, report.haul, report.target, report.streak))
	ReplicatedStorage:SetAttribute("DiveResult", report.result)
	QuotaService.show(report)

	local waiting = 0
	for _, plr in ipairs(Players:GetPlayers()) do
		local d = Profile.get(plr)
		if d then
			d.bestStreak = math.max(type(d.bestStreak) == "number" and d.bestStreak or 0, report.streak)
			waiting += 1
			task.spawn(function()
				pcall(Profile.save, plr)
				waiting -= 1
			end)
		end
	end
	for t = QuotaConfig.LIFT.results, 1, -1 do
		ReplicatedStorage:SetAttribute("AllDeadCountdown", t)
		task.wait(1)
	end
	ReplicatedStorage:SetAttribute("AllDeadCountdown", 0) -- (the results say "returning")
	local t0 = os.clock()
	while waiting > 0 and os.clock() - t0 < SAVE_WAIT do
		task.wait(0.1)
	end
	if QuotaService.toMenu then
		QuotaService.toMenu(Players:GetPlayers())
	end
end

publish()
return QuotaService
