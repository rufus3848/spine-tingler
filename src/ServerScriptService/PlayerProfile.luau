--[[
	SPINETINGLER - Player profiles (saved level, XP and perks)
	------------------------------------------------------------
	SETUP: ModuleScript named "PlayerProfile" in ServerScriptService, in BOTH
	places. Keep the two copies identical. Needs ReplicatedStorage > Progression.

	Loads each player's profile when they join, and saves it when they leave,
	when the server shuts down, every few minutes, and whenever a script calls
	Profile.save (after a death, after buying a perk).

	If loading fails (DataStores down, or Studio without "Enable Studio Access to
	API Services") the player gets a fresh profile that is NEVER saved, so a
	failed load can't wipe their real progress.
]]

local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Progression = require(ReplicatedStorage:WaitForChild("Progression"))

local AUTOSAVE_EVERY = 180 -- seconds

local store
do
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

-- fills in anything an older save is missing and drops perks that no longer exist
local function reconcile(data)
	local fresh = Progression.defaultData()
	if type(data) ~= "table" then
		return fresh
	end
	for k, v in pairs(fresh) do
		if data[k] == nil then
			data[k] = v
		end
	end
	for id in pairs(data.owned) do
		if not Progression.byId[id] then
			data.owned[id] = nil
		end
	end
	for i = #data.equipped, 1, -1 do
		local id = data.equipped[i]
		if not Progression.byId[id] or not data.owned[id] then
			table.remove(data.equipped, i)
		end
	end
	return data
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
	plr:SetAttribute("PerkPoints", d.perkPoints)
	plr:SetAttribute("BestRoom", d.best)
	plr:SetAttribute("EquippedPerks", table.concat(d.equipped, ","))
	-- (FUNDS: changed only by the main place's Economy; shown here so the lobby menu has it too)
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
	profiles[plr] = { data = reconcile(data), canSave = canSave }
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

-- Adds XP, levelling up as many times as it covers (a perk point per level).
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
		d.perkPoints += Progression.PERK_POINTS_PER_LEVEL
		result.levelsGained += 1
	end
	result.level, result.xp, result.perkPoints = d.level, d.xp, d.perkPoints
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
