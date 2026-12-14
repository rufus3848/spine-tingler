--[[
	SPINETINGLER - Modifications (LOBBY place, server)
	------------------------------------------------------------
	Script in ServerScriptService (the LOBBY place). Replaced PerkServer. Needs ServerScriptService >
	PlayerProfile and ReplicatedStorage > ModificationConfig.

	Buying, the two-slot loadout and the ability keys. Every request is checked here (level, funds,
	tier order, ownership, keys) and the profile is saved straight away, so it's stored before the
	player is teleported into the game. The client never sends a price or an amount of money.

	Remotes (made here, in ReplicatedStorage > ModRemotes):
	  GetState    (RemoteFunction) -> snapshot
	  Buy         (RemoteFunction) (pathId) -> ok, message, snapshot
	  SetLoadout  (RemoteFunction) ({ pathId, pathId }) -> ok, message, snapshot
	  SetKeys     (RemoteFunction) (key1, key2: KeyCode names) -> ok, message, snapshot
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Config = require(ReplicatedStorage:WaitForChild("ModificationConfig"))
local Progression = require(ReplicatedStorage:WaitForChild("Progression"))
local Profile = require(ServerScriptService:WaitForChild("PlayerProfile"))

local RATE = 0.3 -- seconds between requests

local folder = ReplicatedStorage:FindFirstChild("ModRemotes") or Instance.new("Folder")
folder.Name = "ModRemotes"
folder.Parent = ReplicatedStorage
local function remote(name)
	local r = folder:FindFirstChild(name) or Instance.new("RemoteFunction")
	r.Name = name
	r.Parent = folder
	return r
end

-- what the terminal draws (a copy: the client never touches the real data)
local function snapshot(plr, withRefund)
	local d = Profile.get(plr)
	if not d then
		return nil
	end
	local snap = {
		level = d.level,
		xp = d.xp,
		xpNext = Progression.xpToNext(d.level),
		money = type(d.money) == "number" and math.max(0, math.floor(d.money)) or 0,
		best = d.best,
		runs = d.runs,
		mods = table.clone(d.mods),
		loadout = table.clone(d.loadout),
		keys = table.clone(d.keys),
		saving = Profile.canSave(plr),
	}
	if withRefund and d.perkRefund then
		snap.refund = d.perkRefund -- (perks were removed: shown once)
		d.perkRefund = nil
	end
	return snap
end

local last = {}
local function gate(plr)
	local t = os.clock()
	if t - (last[plr] or 0) < RATE then
		return false
	end
	last[plr] = t
	return true
end

local function commit(plr)
	Profile.publish(plr)
	task.spawn(Profile.save, plr)
end

remote("GetState").OnServerInvoke = function(plr)
	return snapshot(plr, true)
end

remote("Buy").OnServerInvoke = function(plr, id)
	if not gate(plr) then
		return false, "Slow down", snapshot(plr)
	end
	local d = Profile.get(plr)
	if typeof(id) ~= "string" or not Config.byId[id] or not d then
		return false, "Unknown modification", snapshot(plr)
	end
	local owned = d.mods[id] or 0
	local money = type(d.money) == "number" and d.money or 0
	local ok, why = Config.canBuy(id, owned, d.level, money)
	if not ok then
		return false, why, snapshot(plr)
	end
	local tier = owned + 1
	d.money = money - Config.TIERS[tier].cost
	d.mods[id] = tier
	local message = Config.byId[id].tiers[tier].name .. " installed"
	if not table.find(d.loadout, id) and #d.loadout < Config.MAX_EQUIPPED then
		table.insert(d.loadout, id) -- (straight on if a slot is free)
		message ..= " and equipped"
	end
	commit(plr)
	return true, message, snapshot(plr)
end

remote("SetLoadout").OnServerInvoke = function(plr, list)
	if not gate(plr) then
		return false, "Slow down", snapshot(plr)
	end
	local d = Profile.get(plr)
	if typeof(list) ~= "table" or not d then
		return false, "Bad request", snapshot(plr)
	end
	local clean, seen = {}, {}
	for i = 1, Config.MAX_EQUIPPED do
		local id = list[i]
		if id ~= nil then
			if typeof(id) ~= "string" or not Config.byId[id] or (d.mods[id] or 0) < 1 or seen[id] then
				return false, "You can only equip modifications you own, once each", snapshot(plr)
			end
			seen[id] = true
			table.insert(clean, id)
		end
	end
	if #list > Config.MAX_EQUIPPED then
		return false, "Only two modifications per run", snapshot(plr)
	end
	d.loadout = clean
	commit(plr)
	return true, "Loadout saved", snapshot(plr)
end

remote("SetKeys").OnServerInvoke = function(plr, k1, k2)
	if not gate(plr) then
		return false, "Slow down", snapshot(plr)
	end
	local d = Profile.get(plr)
	if not d then
		return false, "Bad request", snapshot(plr)
	end
	if not (Config.validKey(k1) and Config.validKey(k2)) then
		return false, "That key is used by the game", snapshot(plr)
	elseif k1 == k2 then
		return false, "Both ability slots can't share a key", snapshot(plr)
	end
	d.keys = { k1, k2 }
	commit(plr)
	return true, "Ability keys saved", snapshot(plr)
end

Players.PlayerRemoving:Connect(function(plr)
	last[plr] = nil
end)
