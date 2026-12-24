--[[
	SPINETINGLER - The three objectives of this expedition (server)
	------------------------------------------------------------
	ModuleScript in ServerScriptService (the game). A server is one expedition: the three are drawn from
	ObjectiveConfig.POOL once, as soon as this is first required, and never again (dying, leaving and
	coming back change nothing). They belong to the whole team.

	Anything that completes one calls
	  ObjectiveService.advance(event, target, plr)   e.g. ("photo", "Brute", player)
	and it's counted if one of the three wants it. Nothing here listens to a client.

	Everyone reads ReplicatedStorage's "Objectives" attribute: "id:have:need,id:have:need,..."
	(ExpeditionHUD, StagingClient). What they paid: ObjectiveService.reward().
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local CollectionService = game:GetService("CollectionService")

local Config = require(ReplicatedStorage:WaitForChild("ObjectiveConfig"))
local Difficulty = require(ReplicatedStorage:WaitForChild("DifficultyConfig"))

local ObjectiveService = {}

local list = {} -- { { def, have, need } }

local function publish()
	local out = {}
	for _, o in ipairs(list) do
		table.insert(out, ("%s:%d:%d"):format(o.def.id, o.have, o.need))
	end
	ReplicatedStorage:SetAttribute("Objectives", table.concat(out, ","))
	ReplicatedStorage:SetAttribute("CameraLoan", ObjectiveService.needsCamera() or nil)
end

local function set(defs)
	table.clear(list)
	for _, def in ipairs(defs) do
		table.insert(list, { def = def, have = 0, need = def.need or 1 })
		if def.target == "TheHost" then
			-- (it only turns up in about 1 room in 8: make sure of the first one, in the next room that suits it)
			task.spawn(function()
				local force = ServerStorage:WaitForChild("HostForceNext", 60)
				if force then
					force:Invoke()
				end
			end)
		end
	end
	publish()
end
function ObjectiveService.list()
	return list
end

-- the objective that needs `prop` in the rooms, if it isn't done yet
function ObjectiveService.wants(prop)
	for _, o in ipairs(list) do
		if o.def.prop == prop and o.have < o.need then
			return o
		end
	end
	return nil
end

-- something happened that may count. `amount`: set the count to this (depth) instead of adding one
function ObjectiveService.advance(event, target, plr, amount)
	for _, o in ipairs(list) do
		if o.def.event == event and (o.def.target == nil or o.def.target == target) and o.have < o.need then
			local was = o.have
			o.have = math.clamp(amount or o.have + 1, o.have, o.need)
			if o.have ~= was then
				publish()
			end
			if o.have >= o.need then
				print(("[Objectives] %s done%s"):format(o.def.id, plr and (" by " .. plr.Name) or ""))
			end
		end
	end
end

-- does one of them need a camera? (then the headquarters lends one to anyone without: EquipmentService)
function ObjectiveService.needsCamera()
	for _, o in ipairs(list) do
		if o.def.event == "photo" then
			return true
		end
	end
	return false
end

-- what each player who gets out is paid for the finished ones, and how many there were
function ObjectiveService.reward()
	local total, done = 0, 0
	for _, o in ipairs(list) do
		if o.have >= o.need then
			done += 1
			total += Config.REWARD[o.def.level]
		end
	end
	return math.floor(total * Difficulty.mult("rewards") + 0.5), done
end

set(Config.draw(Random.new()))
print("[Objectives] this expedition:", ReplicatedStorage:GetAttribute("Objectives"))

--// THE TWO THAT WATCH THE PLAYERS -------------------------------------
-- up, in the run and not tucked away somewhere
local function exposed(plr)
	local char = plr.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if hum and hrp and hum.Health > 0 and plr:GetAttribute("Alive") and not plr:GetAttribute("InIntro")
		and not char:GetAttribute("Downed") and not char:GetAttribute("Hiding") then
		return hrp
	end
	return nil
end

local hunted = {} -- [player] = seconds the Brute has been after them in this chase
local lastSeen = {} -- [player] = os.clock() it was last hunting them

-- one look at the Brute: adds `dt` to whoever it is really after, and settles the chases that are over
function ObjectiveService.watchBrute(dt)
	local now = os.clock()
	local S = Config.SURVIVE
	for _, brute in ipairs(CollectionService:GetTagged("Brute")) do
		if brute:IsA("Model") and brute:IsDescendantOf(workspace) and brute:GetAttribute("State") == "Chasing" then
			local plr = Players:GetPlayerByUserId(brute:GetAttribute("TargetUserId") or 0)
			local hrp = plr and exposed(plr)
			if hrp and (hrp.Position - brute:GetPivot().Position).Magnitude <= S.range then
				hunted[plr] = (hunted[plr] or 0) + dt
				lastSeen[plr] = now
			end
		end
	end
	for plr, t in pairs(hunted) do
		if not plr.Parent or not plr:GetAttribute("Alive") or (plr.Character and plr.Character:GetAttribute("Downed")) then
			hunted[plr], lastSeen[plr] = nil, nil -- (it got them: start again)
		elseif t >= S.seconds and now - lastSeen[plr] > 3 and exposed(plr) then
			hunted[plr], lastSeen[plr] = nil, nil
			ObjectiveService.advance("survive", "Brute", plr)
		end
	end
end

task.spawn(function()
	while true do
		local dt = task.wait(0.25)
		ObjectiveService.watchBrute(dt)
		for _, plr in ipairs(Players:GetPlayers()) do
			local room = plr:GetAttribute("TombRoom")
			if type(room) == "number" and exposed(plr) then
				ObjectiveService.advance("depth", nil, plr, room)
			end
		end
	end
end)

--// STUDIO TEST HOOK ------------------------------------------------
-- ServerStorage.AdminObjectives:Invoke({ "ruby", "documents", "generator" }) swaps the three (before Room 5 is built)
if RunService:IsStudio() then
	local admin = Instance.new("BindableFunction")
	admin.Name = "AdminObjectives"
	admin.OnInvoke = function(ids)
		local defs = {}
		for _, id in ipairs(ids) do
			table.insert(defs, (assert(Config.byId[id], id))) -- (assert hands back both)
		end
		set(defs)
		return ReplicatedStorage:GetAttribute("Objectives")
	end
	admin.Parent = ServerStorage
end

return ObjectiveService
