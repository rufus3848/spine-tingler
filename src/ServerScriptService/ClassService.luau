--[[
	SPINETINGLER - Classes in the game (server)
	------------------------------------------------------------
	ModuleScript in ServerScriptService (the game). Needs ReplicatedStorage > ClassConfig, ClassAvatar.
	Required by SpinetinglerSession (spawns each body in its class look), SpinetinglerRevive
	(medkits, the Brawler's guard), TombGenerator (the Carpenter's chop) and OreSystem (the Miner).

	WHERE A PLAYER'S CLASS COMES FROM
	The lobby's server (ClassLobbyServer) writes every player's locked class into the MemoryStore hash
	map MEMORY_MAP (key = UserId) just before it teleports the group here. Only servers can write
	there, so a player can't choose someone else's class (teleport data passes through the client,
	so it's never used for this). This server reads it when the player joins:
	- the class is theirs if nobody here already holds it;
	- otherwise (taken, no entry, a late joiner, a Studio test) they get the first free class in
	  ClassConfig.ORDER, or the Survivor if all five are taken.
	A player who leaves frees their class for whoever joins next.

	ON THE PLAYER (set here only):
	  Class         the class id ("Medic", ...)
	  Medkits       medkits left (everyone starts with ClassConfig.DEFAULT_MEDKITS, the Medic more)
	  BrawlerGuard  "Ready" / "Used" (Brawler only)
	Each game server is one run, and the class is given once per run (a revive is the same body:
	nothing is given again), so medkits and the guard reset with every new round.

	ClassNotice (RemoteEvent, server -> one client): ("medkit_required") / ("medkit_used", left) /
	("guard_used") / ("revived_you", byName). ClassHUD shows them.
	ADMIN / TESTS: ServerStorage.AdminSetClass:Invoke(player, classId) re-dresses and re-equips a player.

	CHANGING CLASS IN THE PARIS STAGING AREA (StagingService):
	ClassService.choose(plr, id) swaps the player to a FREE class and re-dresses the body at once.
	Same rule as the lobby: one player per class, checked and taken with no yield in between.
	ClassService.lock() is called when the staging area closes: no changes after that.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local MemoryStoreService = game:GetService("MemoryStoreService")

local ClassConfig = require(ReplicatedStorage:WaitForChild("ClassConfig"))
local ClassAvatar = require(ReplicatedStorage:WaitForChild("ClassAvatar"))

--// CONFIG ------------------------------------------------------
local MEMORY_MAP = "SpinetinglerClasses_v1" -- (the lobby's ClassLobbyServer writes the same map)
local READ_TIMEOUT = 4 -- seconds to wait for the MemoryStore before giving a free class
local DEBUG = true
--// END CONFIG --------------------------------------------------

local ClassService = {}

local function dprint(...)
	if DEBUG then
		print("[Class]", ...)
	end
end

local map
pcall(function()
	map = MemoryStoreService:GetHashMap(MEMORY_MAP)
end)

local notice = Instance.new("RemoteEvent")
notice.Name = "ClassNotice"
notice.Parent = ReplicatedStorage

local classOf = {} -- [player] = class id
local holder = {} -- [class id] = player (the five unique classes)
local guardState = {} -- [character] = { lastHitAt, graceUntil, savedHealth }

function ClassService.notify(plr, kind, ...)
	if plr and plr.Parent == Players then
		notice:FireClient(plr, kind, ...)
	end
end

function ClassService.get(plr)
	return classOf[plr]
end

function ClassService.def(plr)
	return ClassConfig.get(classOf[plr])
end

local function release(plr)
	local id = classOf[plr]
	if id and holder[id] == plr then
		holder[id] = nil
	end
	classOf[plr] = nil
end

-- gives `plr` the class `id` (it must be free, or the fallback) and everything that comes with it
local function give(plr, id)
	release(plr)
	if id ~= ClassConfig.FALLBACK then
		holder[id] = plr
	end
	classOf[plr] = id
	plr:SetAttribute("Medkits", ClassConfig.medkits(id) + (plr:GetAttribute("BoughtMedkits") or 0)) -- (+ any bought at the street shop: ShopService)
	plr:SetAttribute("BrawlerGuard", id == "Brawler" and "Ready" or nil)
	plr:SetAttribute("Class", id)
end

local function taken(except)
	local t = {}
	for id, p in pairs(holder) do
		if p ~= except then
			t[id] = true
		end
	end
	return t
end

-- what the lobby locked for this player (nil if nothing, or the MemoryStore can't be reached)
local function lobbyChoice(plr)
	if not map then
		return nil
	end
	local result, done = nil, false
	task.spawn(function()
		local ok, v = pcall(function()
			return map:GetAsync(tostring(plr.UserId))
		end)
		if ok and type(v) == "table" then
			result = v.class
		elseif not ok then
			warn("[Class] MemoryStore read failed: " .. tostring(v))
		end
		done = true
	end)
	local t0 = os.clock()
	while not done and os.clock() - t0 < READ_TIMEOUT do
		task.wait(0.05)
	end
	return result
end

local function assign(plr)
	local wanted = lobbyChoice(plr)
	if plr.Parent ~= Players or classOf[plr] then
		return
	end
	local id
	if ClassConfig.pickable(wanted) and not holder[wanted] then
		id = wanted
	else
		id = ClassConfig.firstFree(taken(plr))
	end
	give(plr, id)
	dprint(("%s is the %s (asked for %s)"):format(plr.Name, id, tostring(wanted)))
end

-- waits (up to `timeout`) for the player's class
function ClassService.waitFor(plr, timeout)
	local t0 = os.clock()
	while not classOf[plr] and plr.Parent == Players and os.clock() - t0 < (timeout or 10) do
		task.wait(0.05)
	end
	return classOf[plr]
end

-- Spawns the player's body in their class look (SpinetinglerSession's first spawn).
function ClassService.spawn(plr)
	local id = ClassService.waitFor(plr, READ_TIMEOUT + 2) or ClassConfig.FALLBACK
	if plr.Parent ~= Players or plr.Character then
		return
	end
	local ok, err = pcall(function()
		plr:LoadCharacterWithHumanoidDescription(ClassAvatar.description(id, plr))
	end)
	if not ok then
		warn("[Class] couldn't spawn " .. plr.Name .. " as the " .. id .. ": " .. tostring(err))
		pcall(function()
			plr:LoadCharacter()
		end)
	end
end

local function dress(plr, char)
	local id = classOf[plr] or ClassService.waitFor(plr, READ_TIMEOUT + 2)
	if not id or plr.Character ~= char then
		return
	end
	char:WaitForChild("UpperTorso", 5)
	char:WaitForChild("Head", 5)
	if char.Parent then
		ClassAvatar.addGear(char, id)
	end
end

--// MEDKITS ------------------------------------------------------
function ClassService.medkits(plr)
	return plr:GetAttribute("Medkits") or 0
end

-- takes one medkit if the player has one (never yields: call it right where the revive happens)
function ClassService.takeMedkit(plr)
	local n = plr:GetAttribute("Medkits") or 0
	if n < 1 then
		return false
	end
	plr:SetAttribute("Medkits", n - 1)
	return true
end

--// BRAWLER'S GUARD -----------------------------------------------
-- Called by SpinetinglerRevive for every drop in health (before it decides the player is down).
-- Returns true if the guard took it (the player is NOT down). The guard saves the Brawler from one
-- single blow that would down them, once per run; for guardGrace seconds afterwards any further
-- damage (the rest of the same attack) is undone. It ignores damage over time (small drops close
-- together) and the scripted kills in guardIgnores.
function ClassService.guard(plr, char, hum, before, after)
	local st = guardState[char]
	if not st then
		st = { lastHitAt = -math.huge, graceUntil = 0 }
		guardState[char] = st
		char.Destroying:Connect(function()
			guardState[char] = nil
		end)
	end
	local now = os.clock()
	local lastHit = st.lastHitAt
	st.lastHitAt = now

	-- the rest of the attack that the guard already stopped
	if now < st.graceUntil and not char:GetAttribute("AllowDeath") then
		hum.Health = math.max(st.savedHealth, after)
		return true
	end

	local def = ClassConfig.get(classOf[plr])
	if after > 0 or not def or classOf[plr] ~= "Brawler" or plr:GetAttribute("BrawlerGuard") ~= "Ready" then
		return false
	end
	if before <= 0 or char:GetAttribute("Downed") or char:GetAttribute("AllowDeath") then
		return false
	end
	local killer = char:GetAttribute("KilledBy")
	if killer and def.guardIgnores[killer] then
		return false -- (a scripted kill sequence: the guard can't stop it)
	end
	local drop = before - after
	if drop < def.guardMinHit and now - lastHit < def.guardDotGap then
		return false -- (damage over time: small hits close together)
	end

	plr:SetAttribute("BrawlerGuard", "Used")
	st.savedHealth = math.max(1, hum.MaxHealth * def.guardHealth)
	st.graceUntil = now + def.guardGrace
	char:SetAttribute("KilledBy", nil)
	hum.Health = st.savedHealth
	dprint(plr.Name .. "'s guard took a downing blow (" .. math.floor(drop) .. " damage)")
	ClassService.notify(plr, "guard_used")
	return true
end

--// CARPENTER / MINER ----------------------------------------------
-- how many barricade hits one axe blow from this player counts as (TombGenerator)
function ClassService.chopPower(plr)
	local def = ClassService.def(plr)
	return def and def.chopPower or 1
end

-- extra ore pieces per mined piece for this player (OreSystem), e.g. 0.5
function ClassService.oreBonus(plr)
	local def = ClassService.def(plr)
	return def and def.oreBonus or 0
end

--// PLAYERS --------------------------------------------------------
local function onPlayer(plr)
	plr.CharacterAdded:Connect(function(char)
		dress(plr, char)
	end)
	task.spawn(assign, plr)
	if plr.Character then
		task.spawn(dress, plr, plr.Character)
	end
end
Players.PlayerAdded:Connect(onPlayer)
for _, plr in ipairs(Players:GetPlayers()) do
	onPlayer(plr)
end
Players.PlayerRemoving:Connect(function(plr)
	release(plr)
end)

-- puts the player's current body in their class look (ApplyDescription yields: runs on its own)
local dressToken = {} -- [player] = number (only the newest re-dress finishes)
local function redress(plr)
	dressToken[plr] = (dressToken[plr] or 0) + 1
	local my = dressToken[plr]
	task.spawn(function()
		local char = plr.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		local id = classOf[plr]
		if not (hum and id) then
			return
		end
		pcall(function()
			hum:ApplyDescription(ClassAvatar.description(id, plr))
		end)
		if dressToken[plr] == my and plr.Character == char and char.Parent then
			ClassAvatar.addGear(char, classOf[plr])
		end
	end)
end

--// CHOOSING IN THE STAGING AREA ----------------------------------
local locked = false

-- Returns true, or false + why ("locked" / "invalid" / "taken", holderPlayer)
function ClassService.choose(plr, id)
	if locked then
		return false, "locked"
	end
	if not ClassConfig.pickable(id) then
		return false, "invalid"
	end
	if classOf[plr] == id then
		return true
	end
	-- (check and take in one step: nothing yields between here and give)
	local other = holder[id]
	if other and other ~= plr then
		return false, "taken", other
	end
	give(plr, id)
	redress(plr)
	dprint(("%s chose the %s"):format(plr.Name, id))
	return true
end

function ClassService.lock()
	locked = true
end

function ClassService.isLocked()
	return locked
end

Players.PlayerRemoving:Connect(function(plr)
	dressToken[plr] = nil
end)

-- ADMIN / TESTS (server only): change a player's class now. Re-dresses the body in place.
local admin = Instance.new("BindableFunction")
admin.Name = "AdminSetClass"
admin.OnInvoke = function(plr, id)
	if typeof(plr) ~= "Instance" or not plr:IsA("Player") or not ClassConfig.get(id) then
		return false
	end
	local other = holder[id]
	if other and other ~= plr then
		give(other, ClassConfig.firstFree(taken(other)))
	end
	give(plr, id)
	redress(plr)
	if other and other ~= plr then
		redress(other)
	end
	return true
end
admin.Parent = ServerStorage

return ClassService
