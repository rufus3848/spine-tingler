--[[
	SPINETINGLER - Entity Index (server): who has met which creature, saved forever
	------------------------------------------------------------
	SETUP: ModuleScript named "EntityIndex" in ServerScriptService, in BOTH places (the lobby and
	the game), plus the Script EntityIndexServer that starts it. Keep the copies identical.
	Needs ReplicatedStorage > EntityRegistry.

	WHAT IT DOES
	- Loads each player's discoveries when they join and puts them on the Player as the attribute
	  "EntityIndex" ("Brute,Dig,..."), with "EntityIndexStatus": Loading, Ready, or Offline (the
	  save couldn't be read: the screen says so). The client only ever READS these.
	- The monster scripts tell it when someone has met a creature:
	    EntityIndex.near(id, where, model)  "this creature is here": everyone within its registry
	                                        radius who has a clear line of sight to `where` has met it
	                                        (cheap: it checks each creature at most every NEAR_EVERY s)
	    EntityIndex.discover(player, id)    it attacked or scared this player
	- A new discovery is saved straight away and the player's screen gets EntityDiscovered (a
	  "NEW ENTRY" note). Nothing is ever taken away.

	SAVING
	One DataStore shared by both places (same universe), key "u_<UserId>", value
	{ v = 1, found = { [id] = os.time() first met } }. Every write is an UpdateAsync that MERGES
	(adds ours to whatever is saved), so a failed load, two servers or the lobby and the game
	saving at once can never wipe anything. Retries with a growing wait; a failed load keeps
	retrying in the background, and discoveries made meanwhile are still merged in when saved.

	REMOTES: only EntityDiscovered (server -> client). Nothing is read from clients.
]]

local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")

local Registry = require(ReplicatedStorage:WaitForChild("EntityRegistry"))

--// CONFIG ------------------------------------------------------
local DATASTORE = "SpinetinglerEntityIndex_v1" -- changing this wipes everyone's index
local NEAR_EVERY = 0.4 -- seconds between line-of-sight checks for one creature
local RELOAD_EVERY = 45 -- seconds between tries when a load failed
local FLESH_WALL_EVERY = 0.5 -- walls of flesh have no AI script, so they're checked here
--// END CONFIG --------------------------------------------------

local EntityIndex = {}

local store
do
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(DATASTORE)
	end)
	store = ok and result or nil
end

local discovered = ReplicatedStorage:FindFirstChild("EntityDiscovered")
if not discovered then
	discovered = Instance.new("RemoteEvent")
	discovered.Name = "EntityDiscovered"
	discovered.Parent = ReplicatedStorage
end

-- [player] = { found = { [id] = time }, loaded = bool, dirty = bool, saving = bool }
local state = {}

local function key(plr)
	return "u_" .. plr.UserId
end

local function retry(what, fn)
	for attempt = 1, 4 do
		local ok, result = pcall(fn)
		if ok then
			return true, result
		end
		warn(("[EntityIndex] %s failed (try %d): %s"):format(what, attempt, tostring(result)))
		if attempt < 4 then
			task.wait(attempt * 1.5)
		end
	end
	return false, nil
end

-- copies the saved data's found ids (valid shape only) into `into`; returns true if any were new
local function mergeFound(into, data)
	local added = false
	if type(data) == "table" and type(data.found) == "table" then
		for id, t in pairs(data.found) do
			if type(id) == "string" and #id <= 40 then
				local when = type(t) == "number" and t or 0
				if into[id] == nil then
					into[id] = when
					added = true
				elseif when > 0 and (into[id] == 0 or when < into[id]) then
					into[id] = when -- keep the earliest
				end
			end
		end
	end
	return added
end

local function publish(plr)
	local s = state[plr]
	if not s or not plr.Parent then
		return
	end
	local ids = {}
	for _, e in ipairs(Registry.ENTRIES) do
		if s.found[e.id] then
			table.insert(ids, e.id)
		end
	end
	plr:SetAttribute(Registry.ATTRIBUTE, table.concat(ids, ","))
	plr:SetAttribute(Registry.STATUS_ATTRIBUTE, s.loaded and "Ready" or (s.failed and "Offline" or "Loading"))
end

-- UpdateAsync merge: whatever is saved + ours. Runs again if something new came in meanwhile.
local function save(plr)
	local s = state[plr]
	if not s or not store or s.saving then
		return
	end
	s.saving = true
	while s.dirty and state[plr] == s do
		s.dirty = false
		local mine = table.clone(s.found)
		local userId = plr.UserId
		local ok, result = retry("saving " .. plr.Name, function()
			return store:UpdateAsync(key(plr), function(old)
				local data = { v = 1, found = {} }
				mergeFound(data.found, old)
				mergeFound(data.found, { found = mine })
				return data
			end, { userId })
		end)
		if ok then
			-- the save also tells us everything saved before (e.g. a load that failed)
			mergeFound(s.found, result)
			if not s.loaded then
				s.loaded, s.failed = true, false
			end
			publish(plr)
		else
			s.dirty = true -- try again on the next discovery, on leaving, or on shutdown
			break
		end
	end
	s.saving = false
end

local function load(plr)
	local s = { found = {}, loaded = false, failed = false, dirty = false, saving = false }
	state[plr] = s
	publish(plr)
	while state[plr] == s and plr.Parent and not s.loaded do
		local ok, data = false, nil
		if store then
			ok, data = retry("loading " .. plr.Name, function()
				return store:GetAsync(key(plr))
			end)
		end
		if state[plr] ~= s then
			return
		end
		if ok then
			mergeFound(s.found, data)
			s.loaded, s.failed = true, false
			publish(plr)
			if s.dirty then
				task.spawn(save, plr)
			end
		else
			s.failed = true
			publish(plr)
			warn("[EntityIndex] couldn't load " .. plr.Name .. "'s index: trying again in " .. RELOAD_EVERY .. " s")
			task.wait(RELOAD_EVERY)
		end
	end
end

-- `player` has met creature `id` (unknown ids and repeats are ignored)
function EntityIndex.discover(plr, id)
	if typeof(plr) ~= "Instance" or not plr:IsA("Player") or not Registry.byId[id] then
		return
	end
	local s = state[plr]
	if not s or s.found[id] then
		return
	end
	s.found[id] = os.time()
	s.dirty = true
	print(("[EntityIndex] %s discovered %s"):format(plr.Name, id))
	publish(plr)
	discovered:FireClient(plr, id)
	task.spawn(save, plr)
end

function EntityIndex.has(plr, id)
	local s = state[plr]
	return s ~= nil and s.found[id] ~= nil
end

-- line of sight from a player's head to `point`
local losParams = RaycastParams.new()
losParams.FilterType = Enum.RaycastFilterType.Exclude
losParams.RespectCanCollide = true

local lastNear = setmetatable({}, { __mode = "k" }) -- [model or id] = os.clock()

-- creature `id` is at `point` (Vector3). `model` (optional) is ignored by the sight line and
-- used to throttle the check. Everyone in range with a clear line of sight has met it.
function EntityIndex.near(id, point, model)
	local entry = Registry.byId[id]
	if not entry or typeof(point) ~= "Vector3" then
		return
	end
	local k = model or id
	local now = os.clock()
	if now - (lastNear[k] or 0) < NEAR_EVERY then
		return
	end
	lastNear[k] = now
	local ignore = nil
	for _, plr in ipairs(Players:GetPlayers()) do
		local s = state[plr]
		local char = plr.Character
		local head = char and char:FindFirstChild("Head")
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if s and not s.found[id] and head and hum and not plr:GetAttribute("Spectating") then
			local v = point - head.Position
			if v.Magnitude <= entry.radius then
				if not ignore then
					ignore = { model }
					for _, p in ipairs(Players:GetPlayers()) do
						if p.Character then
							table.insert(ignore, p.Character)
						end
					end
					losParams.FilterDescendantsInstances = ignore
				end
				if workspace:Raycast(head.Position, v, losParams) == nil then
					EntityIndex.discover(plr, id)
				end
			end
		end
	end
end

-- walls of flesh (TombGenerator grows them, tagged FleshWall; no AI script of their own)
task.spawn(function()
	while true do
		task.wait(FLESH_WALL_EVERY)
		for _, wall in ipairs(CollectionService:GetTagged("FleshWall")) do
			if wall:IsA("Model") and wall:IsDescendantOf(workspace) then
				local cf = wall:GetPivot()
				EntityIndex.near("FleshWall", cf.Position + Vector3.new(0, 3, 0), wall)
			end
		end
	end
end)

Players.PlayerAdded:Connect(load)
for _, plr in ipairs(Players:GetPlayers()) do
	task.spawn(load, plr)
end

Players.PlayerRemoving:Connect(function(plr)
	local s = state[plr]
	if s then
		local waited = 0
		while s.saving and waited < 15 do -- (let a save that's already going finish first)
			waited += task.wait(0.1)
		end
		if s.dirty then
			save(plr)
		end
	end
	state[plr] = nil
end)

game:BindToClose(function()
	local pending = 0
	for plr, s in pairs(state) do
		if s.dirty then
			pending += 1
			task.spawn(function()
				save(plr)
				pending -= 1
			end)
		end
	end
	local waited = 0
	while pending > 0 and waited < 20 do
		waited += task.wait(0.2)
	end
end)

return EntityIndex
