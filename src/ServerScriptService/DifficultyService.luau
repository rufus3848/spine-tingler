--[[
	SPINETINGLER - Difficulty (server)
	------------------------------------------------------------
	ModuleScript in ServerScriptService (the game). Decides WHO picks the difficulty (the host), holds
	their pick and locks it. The numbers are in ReplicatedStorage.DifficultyConfig.

	THE HOST: whoever started the lobby. The lobby's LobbyServer writes it, before the teleport, into the
	MemoryStore hash map "SpinetinglerHosts_v1": key = each member's UserId, value { host = UserId, at }
	(15 min). Here every player's entry is read when they join; the host is the player those entries
	name (most entries; teleport data could be faked, the MemoryStore can't). If the host isn't here
	(left, Studio, joined on their own) the host is whoever has been in this server longest, so there's
	always one; when the host leaves it passes on the same way.

	THE PICK (StagingService calls these; the client never decides anything):
	  DifficultyService.pick(player, tierId)   only the host; changed freely until the lock
	  DifficultyService.lock()                 locks the pick for good (nobody picked = Normal)
	StagingService locks it the moment the team is ready (the hole opens); IntroCutscene locks it again
	(a no-op) in case the street broke, so a run always has a locked tier.

	WHAT EVERYONE READS (published, so the clients see it too):
	  ReplicatedStorage "Difficulty"          the locked tier's id (not set = Normal; DifficultyConfig.current())
	  ReplicatedStorage "DifficultyLocked"    true once locked
	  ReplicatedStorage "DifficultyPick"      the host's pick so far (Normal until they pick)
	  ReplicatedStorage "DifficultyHost"      the host's UserId; "DifficultyHostName" their display name

	For other scripts: DifficultyService.get() (the tier table), .id(), .isLocked(), .host().
	Most scripts just use the DifficultyConfig helpers, which read the published attribute.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local MemoryStoreService = game:GetService("MemoryStoreService")

local DifficultyConfig = require(ReplicatedStorage:WaitForChild("DifficultyConfig"))

--// CONFIG ------------------------------------------------------
local HOST_MAP = "SpinetinglerHosts_v1" -- (the lobby's LobbyServer writes the same map)
local READ_TIMEOUT = 4 -- seconds to wait for the MemoryStore before giving up on a player's entry
--// END CONFIG --------------------------------------------------

local DifficultyService = {}

local map
pcall(function()
	map = MemoryStoreService:GetHashMap(HOST_MAP)
end)

local picked = DifficultyConfig.DEFAULT
local locked = ReplicatedStorage:GetAttribute("DifficultyLocked") == true
local claims = {} -- [player] = the host UserId their lobby entry names
local joinedAt = {} -- [player] = order they joined in
local joinCount = 0
local hostPlayer = nil

local function publish()
	ReplicatedStorage:SetAttribute("DifficultyHost", hostPlayer and hostPlayer.UserId or nil)
	ReplicatedStorage:SetAttribute("DifficultyHostName", hostPlayer and hostPlayer.DisplayName or nil)
	if not locked then
		ReplicatedStorage:SetAttribute("DifficultyPick", picked)
	end
end

-- works out the host from who's here now
local function decideHost()
	local here = {}
	for _, p in ipairs(Players:GetPlayers()) do
		if joinedAt[p] then
			here[p.UserId] = p
		end
	end
	-- the player named by the most lobby entries (ties: the one here longest)
	local votesFor = {}
	for p, hostId in pairs(claims) do
		if p.Parent == Players and here[hostId] then
			votesFor[hostId] = (votesFor[hostId] or 0) + 1
		end
	end
	local best, bestN = nil, 0
	for hostId, n in pairs(votesFor) do
		local p = here[hostId]
		if n > bestN or (n == bestN and best and joinedAt[p] < joinedAt[best]) then
			best, bestN = p, n
		end
	end
	-- nobody's lobby host is here: whoever has been here longest
	if not best then
		for _, p in pairs(here) do
			if not best or joinedAt[p] < joinedAt[best] then
				best = p
			end
		end
	end
	if best ~= hostPlayer then
		hostPlayer = best
		print("[Difficulty] host: " .. (best and best.Name or "nobody"))
	end
	publish()
end

-- this player's lobby entry (nil if none, or the MemoryStore can't be reached)
local function readClaim(plr)
	if not map then
		return nil
	end
	local result, done = nil, false
	task.spawn(function()
		local ok, v = pcall(function()
			return map:GetAsync(tostring(plr.UserId))
		end)
		if ok and type(v) == "table" and type(v.host) == "number" then
			result = v.host
		elseif not ok then
			warn("[Difficulty] MemoryStore read failed: " .. tostring(v))
		end
		done = true
	end)
	local t0 = os.clock()
	while not done and os.clock() - t0 < READ_TIMEOUT do
		task.wait(0.05)
	end
	return result
end

local function onPlayer(plr)
	joinCount += 1
	joinedAt[plr] = joinCount
	decideHost()
	task.spawn(function()
		local hostId = readClaim(plr)
		if hostId and plr.Parent == Players then
			claims[plr] = hostId
			decideHost()
		end
	end)
end

-- true if this player picks the difficulty
function DifficultyService.isHost(plr)
	return plr ~= nil and plr == hostPlayer
end

function DifficultyService.host()
	return hostPlayer
end

-- the host's pick (false + why if refused: "locked", "bad", "host")
function DifficultyService.pick(plr, id)
	if locked then
		return false, "locked"
	end
	if type(id) ~= "string" or not DifficultyConfig.byId[id] then
		return false, "bad"
	end
	if plr ~= hostPlayer then
		return false, "host"
	end
	picked = id
	publish()
	return true
end

-- locks the pick for the rest of the run (only the first call does anything)
function DifficultyService.lock()
	if locked then
		return DifficultyService.id()
	end
	locked = true
	ReplicatedStorage:SetAttribute("Difficulty", picked)
	ReplicatedStorage:SetAttribute("DifficultyPick", picked)
	ReplicatedStorage:SetAttribute("DifficultyLocked", true)
	print(("[Difficulty] locked: %s (picked by %s)"):format(picked, hostPlayer and hostPlayer.Name or "nobody"))
	return picked
end

-- a later dive of a quota run (QuotaService): the difficulty the run started on, locked at once
function DifficultyService.force(id)
	if locked or type(id) ~= "string" or not DifficultyConfig.byId[id] then
		return
	end
	picked = id
	DifficultyService.lock()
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

Players.PlayerAdded:Connect(onPlayer)
for _, plr in ipairs(Players:GetPlayers()) do
	onPlayer(plr)
end
Players.PlayerRemoving:Connect(function(plr)
	claims[plr] = nil
	joinedAt[plr] = nil
	if plr == hostPlayer then
		hostPlayer = nil
	end
	decideHost()
end)

publish()

return DifficultyService
