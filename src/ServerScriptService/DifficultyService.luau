--[[
	SPINETINGLER - Difficulty (server)
	------------------------------------------------------------
	ModuleScript in ServerScriptService (the game). Holds the street vote and the locked difficulty.
	The numbers are in ReplicatedStorage.DifficultyConfig; this only decides WHICH tier.

	THE VOTE (StagingService calls these; the client never decides anything):
	  DifficultyService.vote(player, tierId)   one vote each, changed freely until the lock
	  DifficultyService.drop(player)           a player who left: their vote no longer counts
	  DifficultyService.lock()                 counts the votes and locks the result (once, for good):
	                                           most votes wins, a tie goes to the EASIER tier, no votes = Normal
	StagingService locks it the moment the team is ready (the hole opens); IntroCutscene locks it again
	(a no-op) in case the street broke, so a run always has a locked tier.

	WHAT EVERYONE READS (published, so the clients see it too):
	  ReplicatedStorage "Difficulty"        the locked tier's id (not set = Normal; DifficultyConfig.current())
	  ReplicatedStorage "DifficultyLocked"  true once locked
	  ReplicatedStorage "DifficultyVotes"   "Story=0,Normal=2,Hard=1,..." while the vote is open
	  ReplicatedStorage "DifficultyLeading" the tier that would win if it locked now
	  Player "DifficultyVote"               that player's vote (the DIFFICULTY tab lists the names)

	For other scripts: DifficultyService.get() (the tier table), .id(), .isLocked().
	Most scripts just use the DifficultyConfig helpers, which read the published attribute.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DifficultyConfig = require(ReplicatedStorage:WaitForChild("DifficultyConfig"))

local DifficultyService = {}

local votes = {} -- [player] = tierId
local locked = ReplicatedStorage:GetAttribute("DifficultyLocked") == true

local function tally()
	local counts = {}
	for _, id in ipairs(DifficultyConfig.ORDER) do
		counts[id] = 0
	end
	for plr, id in pairs(votes) do
		if plr.Parent == Players and counts[id] then
			counts[id] += 1
		end
	end
	-- most votes; a tie goes to the easier tier (ORDER is easiest first, so only a strictly bigger count wins)
	local best, bestN = nil, 0
	for _, id in ipairs(DifficultyConfig.ORDER) do
		if counts[id] > bestN then
			best, bestN = id, counts[id]
		end
	end
	return counts, best or DifficultyConfig.DEFAULT
end

local function publish()
	if locked then
		return
	end
	local counts, leading = tally()
	local parts = {}
	for _, id in ipairs(DifficultyConfig.ORDER) do
		table.insert(parts, id .. "=" .. counts[id])
	end
	ReplicatedStorage:SetAttribute("DifficultyVotes", table.concat(parts, ","))
	ReplicatedStorage:SetAttribute("DifficultyLeading", leading)
end

-- a vote (false + why if refused)
function DifficultyService.vote(plr, id)
	if locked then
		return false, "locked"
	end
	if type(id) ~= "string" or not DifficultyConfig.byId[id] then
		return false, "bad"
	end
	votes[plr] = id
	plr:SetAttribute("DifficultyVote", id)
	publish()
	return true
end

function DifficultyService.drop(plr)
	if votes[plr] == nil then
		return
	end
	votes[plr] = nil
	if plr.Parent then
		plr:SetAttribute("DifficultyVote", nil)
	end
	publish()
end

-- counts the votes and locks the result for the rest of the run (only the first call does anything)
function DifficultyService.lock()
	if locked then
		return DifficultyService.id()
	end
	local counts, winner = tally()
	locked = true
	ReplicatedStorage:SetAttribute("Difficulty", winner)
	ReplicatedStorage:SetAttribute("DifficultyLocked", true)
	local parts = {}
	for _, id in ipairs(DifficultyConfig.ORDER) do
		table.insert(parts, id .. "=" .. counts[id])
	end
	ReplicatedStorage:SetAttribute("DifficultyVotes", table.concat(parts, ","))
	ReplicatedStorage:SetAttribute("DifficultyLeading", winner)
	print(("[Difficulty] locked: %s (votes %s)"):format(winner, table.concat(parts, ", ")))
	return winner
end

function DifficultyService.isLocked()
	return locked
end

function DifficultyService.get()
	return DifficultyConfig.current()
end

function DifficultyService.id()
	return DifficultyConfig.current().id
end

Players.PlayerRemoving:Connect(DifficultyService.drop)

-- (published from the start, so the tab shows the tally before anyone votes)
publish()

return DifficultyService
