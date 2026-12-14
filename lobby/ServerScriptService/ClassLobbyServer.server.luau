--[[
	SPINETINGLER - Class selection (the LOBBY place, server)
	------------------------------------------------------------
	SETUP: Script in ServerScriptService (the LOBBY place). Needs ReplicatedStorage > ClassConfig and
	ClassAvatar (copies of the game's), and LobbyServer (it tells this script who is in which lobby
	and calls "lock" when the host presses START).
	Reference copy: lobby/ServerScriptService/ClassLobbyServer.server.luau in the repo (Rojo does NOT
	sync lobby/: paste it into the lobby place by hand).

	WHAT IT DOES
	- Players pick a class once they're IN A LOBBY: the CLASS button in the lobby panel opens the class
	  menu (ClassMenuClient). The SERVER decides: one player per class inside a lobby. A player in no
	  lobby can't pick, and leaving a lobby clears your class.
	  Picks are checked and stored in one step with no yield in between, so two players clicking
	  the same class at the same moment can't both get it: the second is told it's taken.
	- Switching class frees the old one at once; so does leaving the server. Joining a lobby where
	  your class is already held clears yours (whoever picked it first keeps it) and tells you.
	- The player wears the class's body (ClassAvatar) as soon as they pick it, and everyone sees it.
	  Their "Class" attribute is set by this script only.
	- START (LobbyServer): ServerStorage.ClassLobby:Invoke("ready", members, host) first: the game
	  can't start until everyone in the lobby has a class (the host is told who is missing). Then
	  ClassLobby:Invoke("lock", members) (still gives anyone without one the first free class, in case
	  someone joined in between), locks every pick (no changes while the teleport is under way), and
	  writes each player's class into the MemoryStore hash map MEMORY_MAP (key = UserId), where the
	  game's ClassService reads it. If the teleport fails LobbyServer calls "unlock".

	REMOTES (ReplicatedStorage > ClassRemotes, made here):
	  ChooseClass  client -> server: (classId)     ask for a class (validated, rate-limited)
	  ClassState   server -> client: (state)       { locked, inLobby, notice, group = { { userId, name, class } } }
	  GetClassState RemoteFunction: the same state, on request (when the menu opens)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local MemoryStoreService = game:GetService("MemoryStoreService")

local ClassConfig = require(ReplicatedStorage:WaitForChild("ClassConfig"))
local ClassAvatar = require(ReplicatedStorage:WaitForChild("ClassAvatar"))

--// CONFIG ------------------------------------------------------
local MEMORY_MAP = "SpinetinglerClasses_v1" -- (the game's ClassService reads the same map)
local MEMORY_TTL = 15 * 60 -- seconds a locked class waits in the MemoryStore for the game to read it
local PICK_GAP = 0.3 -- seconds between two picks from one player (the server's rate limit)
local DEBUG = true
--// END CONFIG --------------------------------------------------

local function dprint(...)
	if DEBUG then
		print("[ClassLobby]", ...)
	end
end

local map
pcall(function()
	map = MemoryStoreService:GetHashMap(MEMORY_MAP)
end)

local remotes = Instance.new("Folder")
remotes.Name = "ClassRemotes"
local chooseRemote = Instance.new("RemoteEvent")
chooseRemote.Name = "ChooseClass"
chooseRemote.Parent = remotes
local stateRemote = Instance.new("RemoteEvent")
stateRemote.Name = "ClassState"
stateRemote.Parent = remotes
local getState = Instance.new("RemoteFunction")
getState.Name = "GetClassState"
getState.Parent = remotes
remotes.Parent = ReplicatedStorage

local choice = {} -- [player] = class id
local pickedAt = {} -- [player] = os.clock() of their pick (the earlier pick wins a clash)
local locked = {} -- [player] = true once START locked them in
local lastPick = {} -- [player] = os.clock()
local dressToken = {} -- [player] = number (only the newest dressing finishes)

-- who is in this player's lobby group, and whether they're in a lobby at all (LobbyServer knows;
-- a player in no lobby is a group of one)
local function groupOf(plr)
	local q = ServerStorage:FindFirstChild("LobbyGroup")
	if q then
		local ok, list, inLobby = pcall(q.Invoke, q, plr)
		if ok and type(list) == "table" and #list > 0 then
			return list, inLobby == true
		end
	end
	return { plr }, false
end

local function stateFor(plr, notice)
	local group = {}
	local members, inLobby = groupOf(plr)
	for _, p in ipairs(members) do
		table.insert(group, { userId = p.UserId, name = p.DisplayName, class = choice[p], you = p == plr })
	end
	return { locked = locked[plr] == true, inLobby = inLobby, notice = notice, mine = choice[plr], group = group }
end

local function sendState(plr, notice)
	if plr.Parent == Players then
		stateRemote:FireClient(plr, stateFor(plr, notice))
	end
end

-- everyone in this player's group gets fresh state
local function sendGroup(plr)
	for _, p in ipairs(groupOf(plr)) do
		sendState(p)
	end
end

local function holderIn(group, id, except)
	for _, p in ipairs(group) do
		if p ~= except and choice[p] == id then
			return p
		end
	end
	return nil
end

-- puts the player's body in their class look (or back to their own avatar with no class)
local function dress(plr)
	dressToken[plr] = (dressToken[plr] or 0) + 1
	local my = dressToken[plr]
	task.spawn(function()
		local char = plr.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if not hum then
			return
		end
		local id = choice[plr]
		local desc
		if id then
			desc = ClassAvatar.description(id, plr)
		else
			local ok, own = pcall(Players.GetHumanoidDescriptionFromUserId, Players, math.max(1, plr.UserId))
			desc = ok and own or nil
		end
		if desc then
			pcall(hum.ApplyDescription, hum, desc)
		end
		if dressToken[plr] ~= my or plr.Character ~= char then
			return -- (they picked again meanwhile: that dressing wins)
		end
		if id then
			ClassAvatar.addGear(char, id)
		else
			local gear = char:FindFirstChild("ClassGear")
			if gear then
				gear:Destroy()
			end
		end
	end)
end

local function setChoice(plr, id)
	choice[plr] = id
	pickedAt[plr] = id and os.clock() or nil
	plr:SetAttribute("Class", id)
	dress(plr)
end

chooseRemote.OnServerEvent:Connect(function(plr, id)
	if type(id) ~= "string" or not ClassConfig.pickable(id) then
		return
	end
	local now = os.clock()
	if now - (lastPick[plr] or -math.huge) < PICK_GAP then
		sendState(plr) -- (so a screen that guessed puts itself back)
		return
	end
	lastPick[plr] = now
	if locked[plr] then
		sendState(plr, "LOCKED: THE DESCENT HAS STARTED")
		return
	end
	if choice[plr] == id then
		sendState(plr)
		return
	end
	-- (check and take in one step: nothing yields between here and setChoice)
	local group, inLobby = groupOf(plr)
	if not inLobby then
		sendState(plr, "JOIN A LOBBY FIRST")
		return
	end
	local other = holderIn(group, id, plr)
	if other then
		sendState(plr, ("TAKEN BY %s"):format(string.upper(other.DisplayName)))
		return
	end
	local old = choice[plr]
	setChoice(plr, id)
	dprint(("%s: %s -> %s"):format(plr.Name, tostring(old), id))
	sendGroup(plr)
end)

getState.OnServerInvoke = function(plr)
	return stateFor(plr)
end

-- A lobby's members changed: two people in one group with the same class? The later pick loses it.
local function settle()
	local seen = {}
	for _, plr in ipairs(Players:GetPlayers()) do
		if not seen[plr] then
			local group, inLobby = groupOf(plr)
			for _, p in ipairs(group) do
				seen[p] = true
			end
			-- (out of a lobby: no class)
			if not inLobby and choice[plr] and not locked[plr] then
				setChoice(plr, nil)
			end
			for _, a in ipairs(group) do
				for _, b in ipairs(group) do
					if a ~= b and choice[a] and choice[a] == choice[b] and not locked[b] then
						local loser = (pickedAt[a] or 0) <= (pickedAt[b] or 0) and b or a
						if not locked[loser] then
							local taken = choice[loser]
							setChoice(loser, nil)
							sendState(loser, ("%s IS ALREADY TAKEN IN THIS LOBBY: PICK ANOTHER"):format(ClassConfig.get(taken).name))
						end
					end
				end
			end
			for _, p in ipairs(group) do
				sendState(p)
			end
		end
	end
end

-- START: lock everyone in, give the rest a free class, hand the picks to the game
local function lock(members)
	local group = {}
	for _, p in ipairs(members) do
		if typeof(p) == "Instance" and p:IsA("Player") and p.Parent == Players then
			table.insert(group, p)
		end
	end
	for _, p in ipairs(group) do
		locked[p] = true
	end
	-- (two members can still hold one class if they picked apart and then joined up: settle first)
	for _, p in ipairs(group) do
		local other = choice[p] and holderIn(group, choice[p], p)
		if other and (pickedAt[other] or 0) <= (pickedAt[p] or 0) then
			choice[p] = nil
		end
	end
	for _, p in ipairs(group) do
		if not choice[p] then
			local taken = {}
			for _, q in ipairs(group) do
				if choice[q] then
					taken[choice[q]] = true
				end
			end
			setChoice(p, ClassConfig.firstFree(taken))
		end
	end
	for _, p in ipairs(group) do
		sendState(p)
	end
	-- the hand-off to the game (each write in parallel; the game falls back to a free class if one fails)
	local pending = #group
	for _, p in ipairs(group) do
		task.spawn(function()
			if map then
				local ok, err = pcall(function()
					map:SetAsync(tostring(p.UserId), { class = choice[p], at = os.time() }, MEMORY_TTL)
				end)
				if not ok then
					warn("[ClassLobby] MemoryStore write failed for " .. p.Name .. ": " .. tostring(err))
				end
			end
			pending -= 1
		end)
	end
	local t0 = os.clock()
	while pending > 0 and os.clock() - t0 < 5 do
		task.wait(0.05)
	end
	local list = {}
	for _, p in ipairs(group) do
		table.insert(list, p.Name .. "=" .. tostring(choice[p]))
	end
	dprint("locked: " .. table.concat(list, ", "))
	return true
end

-- START asks first: does everyone in the lobby have a class? (false + who is missing; the host is told)
local function ready(members, host)
	local missing = {}
	for _, p in ipairs(members) do
		if typeof(p) == "Instance" and p:IsA("Player") and p.Parent == Players and not choice[p] then
			table.insert(missing, string.upper(p.DisplayName))
		end
	end
	if #missing > 0 then
		if typeof(host) == "Instance" and host:IsA("Player") then
			sendState(host, "WAITING FOR A CLASS: " .. table.concat(missing, ", "))
		end
		return false, missing
	end
	return true
end

local api = Instance.new("BindableFunction")
api.Name = "ClassLobby"
api.OnInvoke = function(cmd, members, extra)
	if cmd == "ready" and type(members) == "table" then
		return ready(members, extra)
	elseif cmd == "lock" and type(members) == "table" then
		return lock(members)
	elseif cmd == "unlock" and type(members) == "table" then
		for _, p in ipairs(members) do
			locked[p] = nil
			if typeof(p) == "Instance" and p:IsA("Player") then
				sendState(p)
			end
		end
		return true
	elseif cmd == "settle" then
		settle()
		return true
	end
	return false
end
api.Parent = ServerStorage

-- previews for the menu's cards: one statue per class (ReplicatedStorage > ClassPreviews)
task.spawn(function()
	local folder = Instance.new("Folder")
	folder.Name = "ClassPreviews"
	for _, id in ipairs(ClassConfig.ORDER) do
		local m = ClassAvatar.preview(id)
		if m then
			m.Parent = folder
		end
	end
	folder.Parent = ReplicatedStorage
end)

Players.PlayerAdded:Connect(function(plr)
	plr.CharacterAppearanceLoaded:Connect(function()
		if choice[plr] then
			dress(plr) -- (a respawn in the lobby keeps the class look)
		end
	end)
end)

Players.PlayerRemoving:Connect(function(plr)
	-- (frees their class for their old group: LobbyServer's own removal tells this script to settle)
	choice[plr], pickedAt[plr], locked[plr], lastPick[plr], dressToken[plr] = nil, nil, nil, nil, nil
	task.defer(settle)
end)
