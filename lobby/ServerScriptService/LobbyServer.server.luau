--!strict
-- Server-side lobby manager: creates lobbies, handles join/leave, enforces max 4 players per lobby.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TeleportService = game:GetService("TeleportService")
local ServerStorage = game:GetService("ServerStorage")
local MemoryStoreService = game:GetService("MemoryStoreService")

-- loads (and saves) everyone's level and FUNDS, for the player card: nothing else here needs it, so it is started here
require(game:GetService("ServerScriptService"):WaitForChild("PlayerProfile"))

-- Place ID of "The watched": https://www.roblox.com/games/133133689833350/The-watched
local TARGET_PLACE_ID = 117985618608273

local remotes = ReplicatedStorage:FindFirstChild("LobbyRemotes")
assert(remotes, "LobbyRemotes folder missing from ReplicatedStorage")

local getLobbiesRemote = remotes:WaitForChild("GetLobbies")
local createLobbyRemote = remotes:WaitForChild("CreateLobby")
local joinLobbyRemote = remotes:WaitForChild("JoinLobby")
local leaveLobbyRemote = remotes:WaitForChild("LeaveLobby")
local lobbyUpdatedRemote = remotes:WaitForChild("LobbyUpdated")
local lobbyStatusRemote = remotes:WaitForChild("LobbyStatus")
local startGameRemote = remotes:WaitForChild("StartGame")

local MAX_PLAYERS_PER_LOBBY = 5

-- The game needs to know who the host is (the host picks the difficulty on the Paris street).
-- Before the teleport every member's UserId is written here with the host's UserId; the game's
-- DifficultyService reads the same map. (Teleport data could be faked by a client; this can't.)
local HOST_MAP = "SpinetinglerHosts_v1"
local HOST_TTL = 15 * 60 -- seconds the entry lasts
local hostMap
pcall(function()
	hostMap = MemoryStoreService:GetHashMap(HOST_MAP)
end)

-- writes { host, at } for every member (all at once, waits at most ~3 s; a failed write only means
-- the game falls back to whoever joins first)
local function writeHost(members, hostUserId)
	if not hostMap then
		return
	end
	local pending = #members
	for _, p in ipairs(members) do
		task.spawn(function()
			local ok, err = pcall(function()
				hostMap:SetAsync(tostring(p.UserId), { host = hostUserId, at = os.time() }, HOST_TTL)
			end)
			if not ok then
				warn("LobbyServer: host write failed: " .. tostring(err))
			end
			pending -= 1
		end)
	end
	local t0 = os.clock()
	while pending > 0 and os.clock() - t0 < 3 do
		task.wait(0.05)
	end
end

-- lobbyId -> { id: number, name: string, hostUserId: number, players: {userId} }
local lobbies = {}
local nextLobbyId = 1
-- userId -> lobbyId, quick lookup of which lobby a player is in
local playerToLobby = {}

local function getLobbyName(player: Player): string
	return player.DisplayName .. "'s Lobby"
end

-- Build a safe copy of the lobby list to send to clients
local function serializeLobbies(): {[string]: any}
	local list = {}
	for id, lobby in pairs(lobbies) do
		local playerNames = {}
		for _, userId in ipairs(lobby.players) do
			local p = Players:GetPlayerByUserId(userId)
			table.insert(playerNames, p and p.DisplayName or "Unknown")
		end
		table.insert(list, {
			id = lobby.id,
			name = lobby.name,
			hostName = (Players:GetPlayerByUserId(lobby.hostUserId) or {DisplayName = "Unknown"}).DisplayName,
			playerCount = #lobby.players,
			maxPlayers = MAX_PLAYERS_PER_LOBBY,
			playerNames = playerNames,
		})
		end
	table.sort(list, function(a, b)
		return a.id < b.id
	end)
	return list
end

-- Classes (ClassLobbyServer): who is in a player's lobby, and a nudge whenever lobbies change so it
-- can clear a class two members of one lobby both hold
local function classLobby()
	return ServerStorage:FindFirstChild("ClassLobby")
end

local function broadcastLobbyUpdate()
	lobbyUpdatedRemote:FireAllClients(serializeLobbies())
	local cl = classLobby()
	if cl then
		task.spawn(function()
			pcall(cl.Invoke, cl, "settle")
		end)
	end
end

local lobbyGroup = Instance.new("BindableFunction")
lobbyGroup.Name = "LobbyGroup"
lobbyGroup.OnInvoke = function(player)
	local lobbyId = typeof(player) == "Instance" and playerToLobby[player.UserId]
	local lobby = lobbyId and lobbies[lobbyId]
	if not lobby then
		return { player }, false
	end
	local list = {}
	for _, userId in ipairs(lobby.players) do
		local p = Players:GetPlayerByUserId(userId)
		if p then
			table.insert(list, p)
		end
	end
	return list, true
end
lobbyGroup.Parent = ServerStorage

-- Tell a specific client which lobby they are in (nil if none)
local function sendStatusTo(player: Player)
	local lobbyId = playerToLobby[player.UserId]
	local lobby = lobbyId and lobbies[lobbyId]
	if lobby then
		local playerNames = {}
		for _, userId in ipairs(lobby.players) do
			local p = Players:GetPlayerByUserId(userId)
			table.insert(playerNames, p and p.DisplayName or "Unknown")
		end
		lobbyStatusRemote:FireClient(player, {
			id = lobby.id,
			name = lobby.name,
			playerNames = playerNames,
			isHost = lobby.hostUserId == player.UserId,
			maxPlayers = MAX_PLAYERS_PER_LOBBY,
		})
	else
		lobbyStatusRemote:FireClient(player, nil)
	end
end

local function notifyLobbyMembers(lobby)
	for _, userId in ipairs(lobby.players) do
		local p = Players:GetPlayerByUserId(userId)
		if p then
			sendStatusTo(p)
		end
	end
end

local function removePlayerFromLobby(player: Player)
	local lobbyId = playerToLobby[player.UserId]
	if not lobbyId then
		return
	end
	local lobby = lobbies[lobbyId]
	if not lobby then
		playerToLobby[player.UserId] = nil
		return
	end

	local removed = false
		for i, userId in ipairs(lobby.players) do
		if userId == player.UserId then
				table.remove(lobby.players, i)
				removed = true
				break
			end
		end
		playerToLobby[player.UserId] = nil

	if removed then
		if #lobby.players == 0 then
			-- Lobby is empty, destroy it
			lobbies[lobbyId] = nil
		else
			if lobby.hostUserId == player.UserId then
				-- Transfer host to the next remaining player
				lobby.hostUserId = lobby.players[1]
				local newHost = Players:GetPlayerByUserId(lobby.hostUserId)
				if newHost then
					lobby.name = getLobbyName(newHost)
				end
			end
			notifyLobbyMembers(lobby)
		end
		-- Always tell the leaving player they are no longer in a lobby,
		-- so their "my lobby" panel clears and they can join again
		sendStatusTo(player)
	end

	broadcastLobbyUpdate()
end

local function createLobby(player: Player, lobbyName: string?)
	-- A player leaves their current lobby before creating a new one
	removePlayerFromLobby(player)

	local id = nextLobbyId
	nextLobbyId += 1

	lobbies[id] = {
		id = id,
		name = (lobbyName ~= nil and lobbyName ~= "" and tostring(lobbyName)) or getLobbyName(player),
		hostUserId = player.UserId,
		players = {player.UserId},
	}
	playerToLobby[player.UserId] = id

	notifyLobbyMembers(lobbies[id])
	broadcastLobbyUpdate()
end

local function joinLobby(player: Player, lobbyId: number)
	local lobby = lobbies[lobbyId]
	if not lobby then
		return -- Lobby no longer exists
	end
	if #lobby.players >= MAX_PLAYERS_PER_LOBBY then
		return -- Lobby is full
	end

	removePlayerFromLobby(player)

	lobby = lobbies[lobbyId] -- may have been destroyed if the player was alone in that same lobby
	if not lobby or #lobby.players >= MAX_PLAYERS_PER_LOBBY then
		return
	end

	table.insert(lobby.players, player.UserId)
	playerToLobby[player.UserId] = lobbyId

	notifyLobbyMembers(lobby)
	broadcastLobbyUpdate()
end

-- Remote handlers
getLobbiesRemote.OnServerInvoke = function()
	return serializeLobbies()
end

createLobbyRemote.OnServerEvent:Connect(function(player, lobbyName)
	if typeof(lobbyName) ~= "string" and lobbyName ~= nil then
		return
	end
	-- Keep lobby names a reasonable length
	if typeof(lobbyName) == "string" then
		lobbyName = string.sub(lobbyName, 1, 32)
	end
	createLobby(player, lobbyName)
end)

joinLobbyRemote.OnServerEvent:Connect(function(player, lobbyId)
	if typeof(lobbyId) ~= "number" then
		return
	end
	joinLobby(player, lobbyId)
end)

leaveLobbyRemote.OnServerEvent:Connect(function(player)
	removePlayerFromLobby(player)
end)

-- Host starts the game: teleports the whole lobby to "The watched"
startGameRemote.OnServerEvent:Connect(function(player)
	if TARGET_PLACE_ID == 0 then
		warn("LobbyServer: TARGET_PLACE_ID is not set. Paste the Place ID of 'The watched' at the top of this script.")
		return
	end

	local lobbyId = playerToLobby[player.UserId]
	local lobby = lobbyId and lobbies[lobbyId]
	-- Only the lobby host can start the game
	if not lobby or lobby.hostUserId ~= player.UserId then
		return
	end

	local members = {}
	for _, userId in ipairs(lobby.players) do
		local p = Players:GetPlayerByUserId(userId)
		if p then
			table.insert(members, p)
		end
	end
	if #members == 0 then
		return
	end

	-- (16 Dec 2026: classes are no longer picked here. Everyone picks one on the Paris street in the
	-- game, before the descent, so the lobby goes as soon as the host presses START.)
	local cl = nil

	-- the game reads who the host is from this (DifficultyService)
	writeHost(members, lobby.hostUserId)

	-- Each lobby gets its own fresh reserved server. A plain TeleportAsync lets Roblox drop the
	-- group into any public game server with room, including one where a run is already going.
	local options = Instance.new("TeleportOptions")
	options.ShouldReserveServer = true
	local ok, err = pcall(function()
		TeleportService:TeleportAsync(TARGET_PLACE_ID, members, options)
	end)
	if not ok then
		warn("Lobby teleport failed: " .. tostring(err))
		if cl then
			pcall(cl.Invoke, cl, "unlock", members)
		end
	end
end)

-- Clean up when players leave the game
Players.PlayerRemoving:Connect(function(player)
	removePlayerFromLobby(player)
end)
