--[[
	SPINETINGLER - XP for each run
	------------------------------------------------------------
	SETUP: Script in ServerScriptService (the game). Needs ServerScriptService >
	PlayerProfile and ReplicatedStorage > Progression.

	Remembers the deepest room each player reaches. When they die, they are paid
	XP for it (deeper = more), they may level up, the profile is saved, and their
	screen is sent the results (RunResults remote, shown by SpinetinglerRunResults).
	XP is paid when you die or ride the lift home (the player's Extracted), x the run's difficulty rewards (DifficultyConfig.xp:
	Story x0.75 ... Hell x2.2).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Progression = require(ReplicatedStorage:WaitForChild("Progression"))
local Profile = require(ServerScriptService:WaitForChild("PlayerProfile"))
local Difficulty = require(ReplicatedStorage:WaitForChild("DifficultyConfig"))

local resultsRemote = ReplicatedStorage:FindFirstChild("RunResults") or Instance.new("RemoteEvent")
resultsRemote.Name = "RunResults"
resultsRemote.Parent = ReplicatedStorage

local runBest = {} -- [player] = deepest room this run
local paidTo = {} -- [player] = the room XP was already paid up to this run (revived players)

local function onCharacter(plr, char)
	-- a revived player carries on the same run; anyone else starts a new one
	local revived = plr:GetAttribute("ReviveAt") ~= nil or plr:GetAttribute("Respawned") == true -- (Respawned: ElevatorService)
	if not revived then
		runBest[plr] = 0
		paidTo[plr] = 0
	end
	local hum = char:WaitForChild("Humanoid", 10)
	if not hum then
		return
	end
	local paid = false
	local function settle()
		if paid then
			return
		end
		paid = true
		local best = runBest[plr] or 0
		local data = Profile.get(plr)
		if not data then
			return
		end
		if not revived then
			data.runs += 1
		end
		data.best = math.max(data.best, best)
		-- only the rooms not already paid for on an earlier death this run
		local xp = Difficulty.xp(Progression.xpForRun(best) - Progression.xpForRun(paidTo[plr] or 0))
		paidTo[plr] = math.max(paidTo[plr] or 0, best)
		local result = Profile.addXP(plr, xp)
		task.spawn(Profile.save, plr)
		if result then
			result.room = best
			result.xpNext = Progression.xpToNext(result.level)
			result.fromXPNext = Progression.xpToNext(result.fromLevel)
			result.saved = Profile.canSave(plr)
			local tier = Difficulty.current()
			result.difficulty = tier.name
			result.rewards = tier.mult.rewards or 1
			resultsRemote:FireClient(plr, result)
		end
		print(("[Progress] %s finished in room %d: +%d XP, now level %d"):format(plr.Name, best, xp, result and result.level or 0))
	end
	hum.Died:Connect(settle)
	local conn
	conn = plr:GetAttributeChangedSignal("Extracted"):Connect(function()
		if plr.Character ~= char then
			conn:Disconnect()
		elseif plr:GetAttribute("Extracted") then
			settle()
		end
	end)
end

local function onPlayer(plr)
	plr:GetAttributeChangedSignal("TombRoom"):Connect(function()
		local room = plr:GetAttribute("TombRoom")
		if typeof(room) == "number" and room > (runBest[plr] or 0) then
			runBest[plr] = room
		end
	end)
	plr.CharacterAdded:Connect(function(char)
		onCharacter(plr, char)
	end)
	if plr.Character then
		task.spawn(onCharacter, plr, plr.Character)
	end
end

Players.PlayerAdded:Connect(onPlayer)
for _, plr in ipairs(Players:GetPlayers()) do
	onPlayer(plr)
end
Players.PlayerRemoving:Connect(function(plr)
	runBest[plr] = nil
	paidTo[plr] = nil
end)
