--[[
	SPINETINGLER - Player profiles (saved level, XP, funds and equipment)
	------------------------------------------------------------
	SETUP: ModuleScript named "PlayerProfile" in ServerScriptService, in BOTH
	places. Keep the two copies identical. Needs ReplicatedStorage > Progression.

	Loads each player's profile when they join, and saves it when they leave,
	when the server shuts down, every few minutes, and whenever a script calls
	Profile.save (after a death, after buying equipment).

	If loading fails (DataStores down, or Studio without "Enable Studio Access to
	API Services") the player gets a fresh profile that is NEVER saved, so a
	failed load can't wipe their real progress.
]]

local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Progression = require(ReplicatedStorage:WaitForChild("Progression"))

local AUTOSAVE_EVERY = 180 -- seconds

-- TESTING WITHOUT TOUCHING ANYBODY'S SAVE: in Studio only, set the attribute TestFunds (a number) on ServerStorage.
-- Everyone then plays with a fresh profile holding that many FUNDS, which is never saved. Clear it afterwards.
local testFunds = game:GetService("RunService"):IsStudio() and game:GetService("ServerStorage"):GetAttribute("TestFunds") or nil

local store
if testFunds then
	warn("[Profile] TestFunds is set: nobody's real profile is loaded or saved")
else
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(Progression.DATASTORE)
	end)
	store = ok and result or nil
end

local Profile = {}
local profiles = {} -- [player] = { data = {...}, canSave = bool }

local function key(plr)
	return "u_" .. plr.UserId
end

-- runs fn, retrying with a growing wait if the DataStore call errors
local function retry(what, fn)
	for attempt = 1, 4 do
		local ok, result = pcall(fn)
		if ok then
			return true, result
		end
		warn(("[Profile] %s failed (try %d): %s"):format(what, attempt, tostring(result)))
		task.wait(attempt * 1.5)
	end
	return false, nil
end

-- What the old perks cost in perk points (perks were replaced by modifications on 14 Dec 2026)
local LEGACY_PERK_COST = { thick_skin = 1, second_wind = 1, iron_will = 2 }
local PERK_REFUND = 500 -- FUNDS for every perk point that was spent on a perk

-- What the modifications cost, tier by tier (they were replaced by equipment on 23 Dec 2026)
local LEGACY_MOD_COST = { 1000, 10000, 50000 }
-- The owners' accounts were GIVEN every modification for testing, so there is nothing to pay back to them
local MODS_WERE_FREE = {
	[141032777] = true, -- CulturedRufus
	[2654835011] = true, -- Xincorp
}

-- fills in anything an older save is missing
local function reconcile(data, userId)
	local fresh = Progression.defaultData()
	if type(data) ~= "table" then
		return fresh
	end
	local isOld = data.modsMigrated == nil
	local owesMods = data.modsRefunded == nil -- (read before the defaults below fill it in)
	local recurve = data.xpCurve ~= Progression.XP_CURVE
	for k, v in pairs(fresh) do
		if data[k] == nil then
			data[k] = v
		end
	end
	-- ONE-TIME: perks are gone, so the perk points spent on them come back as FUNDS. The old
	-- fields (perkPoints, owned, equipped) are left as they were; nothing uses them any more.
	if isOld then
		local spent = 0
		if type(data.owned) == "table" then
			for id in pairs(data.owned) do
				spent += LEGACY_PERK_COST[id] or 0
			end
		end
		if spent > 0 then
			data.money = (type(data.money) == "number" and data.money or 0) + spent * PERK_REFUND
			data.perkRefund = spent * PERK_REFUND -- (shown once by the lobby terminal)
		end
		data.modsMigrated = true
	end
	-- the XP curve changed: work the level out again from all the XP ever earned (never lower)
	if recurve then
		local level, xp = Progression.levelFromTotal(data.totalXP)
		if type(data.level) ~= "number" or level >= data.level then
			data.level, data.xp = level, xp
		end
		data.xpCurve = Progression.XP_CURVE
	end
	-- ONE-TIME: modifications are gone, so every FUND spent on them comes back. What was owned is kept in
	-- modsBefore, only as a record.
	if owesMods then
		local back = 0
		if type(data.mods) == "table" then
			for _, tier in pairs(data.mods) do
				if type(tier) == "number" and tier == tier then
					for t = 1, math.clamp(math.floor(tier), 0, #LEGACY_MOD_COST) do
						back += LEGACY_MOD_COST[t]
					end
				end
			end
			data.modsBefore = data.mods
		end
		if MODS_WERE_FREE[userId] then
			back = 0
		end
		if back > 0 then
			data.money = (type(data.money) == "number" and data.money or 0) + back
		end
		data.mods, data.loadout, data.keys = {}, {}, nil
		data.modsRefunded = back
		return data, back -- (the amount only comes back this once: the lobby's player card says so)
	end
	return data
end

-- self-check: modifications are paid back in full, once
do
	local d = reconcile({ money = 5, modsMigrated = true, mods = { legs = 3, chest = 1 } })
	assert(d.money == 5 + 61000 + 1000 and next(d.mods) == nil and d.modsBefore.legs == 3, "modification refund")
	assert(reconcile(d).money == 62005 and reconcile(nil).money == nil, "the refund came twice")
	d = reconcile({ money = 5, modsMigrated = true, mods = { legs = 3 } }, 2654835011)
	assert(d.money == 5 and d.modsRefunded == 0 and next(d.mods) == nil, "free modifications were paid back")
end

-- copies the numbers other scripts and the GUI read onto the player
function Profile.publish(plr)
	local prof = profiles[plr]
	if not prof then
		return
	end
	local d = prof.data
	plr:SetAttribute("Level", d.level)
	plr:SetAttribute("XP", d.xp)
	plr:SetAttribute("XPNext", Progression.xpToNext(d.level))
	plr:SetAttribute("BestRoom", d.best)
	-- (FUNDS: earned and spent through the main place's Economy; equipment tiers: EquipmentService)
	plr:SetAttribute("Money", type(d.money) == "number" and math.max(0, math.floor(d.money)) or 0)
	plr:SetAttribute("ProfileSaving", prof.canSave)
end

local function load(plr)
	local data, canSave = nil, false
	if store then
		local ok, result = retry("loading " .. plr.Name, function()
			return store:GetAsync(key(plr))
		end)
		if ok then
			data, canSave = result, true
		end
	end
	if not plr.Parent then
		return
	end
	if not canSave then
		warn("[Profile] couldn't load " .. plr.Name .. "'s profile: playing with a fresh one that won't be saved")
	end
	local clean, refund = reconcile(data, plr.UserId)
	profiles[plr] = { data = clean, canSave = canSave }
	if refund and refund > 0 then
		plr:SetAttribute("ModsRefund", refund)
	end
	if testFunds then
		profiles[plr].data.money = testFunds
	end
	Profile.publish(plr)
end

-- the player's data table (waits for it to load; nil if they leave first)
function Profile.get(plr)
	local waited = 0
	while plr.Parent and not profiles[plr] and waited < 30 do
		waited += task.wait(0.1)
	end
	local prof = profiles[plr]
	return prof and prof.data
end

function Profile.canSave(plr)
	local prof = profiles[plr]
	return prof ~= nil and prof.canSave
end

function Profile.save(plr)
	local prof = profiles[plr]
	if not (prof and prof.canSave and store) then
		return false
	end
	local data = prof.data
	-- shortcut: last write wins between the menu and the game; fine while a player is only ever in one place at a time
	return (retry("saving " .. plr.Name, function()
		store:UpdateAsync(key(plr), function()
			return data
		end)
	end))
end

-- Adds XP, levelling up as many times as it covers.
-- Returns what changed, for the results screen.
function Profile.addXP(plr, amount)
	local d = Profile.get(plr)
	if not d then
		return nil
	end
	local result = { fromLevel = d.level, fromXP = d.xp, gained = amount, levelsGained = 0 }
	d.xp += amount
	d.totalXP += amount
	while d.xp >= Progression.xpToNext(d.level) do
		d.xp -= Progression.xpToNext(d.level)
		d.level += 1
		result.levelsGained += 1
	end
	result.level, result.xp = d.level, d.xp
	Profile.publish(plr)
	return result
end

Players.PlayerAdded:Connect(load)
for _, plr in ipairs(Players:GetPlayers()) do
	task.spawn(load, plr)
end

Players.PlayerRemoving:Connect(function(plr)
	Profile.save(plr)
	profiles[plr] = nil
end)

game:BindToClose(function()
	local pending = 0
	for plr in pairs(profiles) do
		pending += 1
		task.spawn(function()
			Profile.save(plr)
			pending -= 1
		end)
	end
	local waited = 0
	while pending > 0 and waited < 25 do
		waited += task.wait(0.2)
	end
end)

task.spawn(function()
	while true do
		task.wait(AUTOSAVE_EVERY)
		for plr in pairs(profiles) do
			task.spawn(Profile.save, plr)
		end
	end
end)

return Profile
