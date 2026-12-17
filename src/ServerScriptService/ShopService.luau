--[[
	SPINETINGLER - The street shop (server)
	------------------------------------------------------------
	ModuleScript in ServerScriptService (the game). The gear bench on the Paris street sells what's in
	ReplicatedStorage.QuotaConfig.SHOP for FUNDS (Economy: the only code that changes money):
	  supply / fun   a tool in your backpack now, for this dive (LootTools builds it); the medkit is
	                 one more Medkits instead (ClassService's count, up to its max)
	  gear           yours for good: the next tier (saved in the profile's `gear` table)
	StagingService's HANDLERS.buy calls ShopService.buy (only while you're on the street).
	Gear tiers are published as player attributes GearAxe, GearFlash (1 = the starting kit) and
	GearSatchel (extra slots, 0 = none): TombGenerator, BruteAI, OreSystem, the flashlight and the HUD read them.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local QuotaConfig = require(ReplicatedStorage:WaitForChild("QuotaConfig"))
local Profile = require(ServerScriptService:WaitForChild("PlayerProfile"))
local LootTools = require(ServerScriptService:WaitForChild("LootTools"))

local ShopService = {}

local function economy()
	local ok, Economy = pcall(function()
		return require(ServerScriptService:WaitForChild("Economy", 5))
	end)
	return ok and Economy or nil
end

-- the profile's gear tiers, cleaned up ({ axe = 1..3, flash = 1..3, satchel = 0..2 })
local function gear(d)
	if type(d.gear) ~= "table" then
		d.gear = {}
	end
	for _, id in ipairs({ "axe", "flash", "satchel" }) do
		local def = QuotaConfig.shopById[id]
		local lo = id == "satchel" and 0 or 1
		local hi = lo + #def.prices
		local v = d.gear[id]
		d.gear[id] = (type(v) == "number" and v == v) and math.clamp(math.floor(v), lo, hi) or lo
	end
	return d.gear
end

local function publish(plr, d)
	local g = gear(d)
	plr:SetAttribute("GearAxe", g.axe)
	plr:SetAttribute("GearFlash", g.flash)
	plr:SetAttribute("GearSatchel", g.satchel)
end

local function toolCount(plr)
	local n = 0
	for _, c in ipairs({ plr:FindFirstChildOfClass("Backpack"), plr.Character }) do
		for _, t in ipairs(c and c:GetChildren() or {}) do
			if t:IsA("Tool") then
				n += 1
			end
		end
	end
	return n
end

-- Buys `id` for `plr`. Returns true, or false and a notice for the player.
function ShopService.buy(plr, id)
	local def = type(id) == "string" and QuotaConfig.shopById[id]
	if not def then
		return false, nil
	end
	local Economy = economy()
	local d = Profile.get(plr)
	if not (Economy and d) then
		return false, "THE SHOP ISN'T READY"
	end
	local g = gear(d)

	local price
	if def.kind == "gear" then
		local tier = id == "satchel" and g.satchel + 1 or g[id]
		price = QuotaConfig.gearPrice(id, tier)
		if not price then
			return false, def.name .. " IS FULLY UPGRADED"
		end
	else
		price = def.price
		if id == "medkit" then
			if (plr:GetAttribute("Medkits") or 0) >= def.max then
				return false, "YOU CAN'T CARRY MORE MEDKITS"
			end
		elseif toolCount(plr) >= QuotaConfig.BASE_SLOTS + (plr:GetAttribute("GearSatchel") or 0) then
			return false, "NO ROOM: DROP SOMETHING FIRST"
		end
	end
	if Economy.money(plr) < price then
		return false, "NOT ENOUGH FUNDS"
	end
	-- (no yields from the check to here: the money and the goods change in one step)
	if not Economy.addMoney(plr, -price, "BOUGHT " .. def.name) then
		return false, "NOT ENOUGH FUNDS"
	end
	if def.kind == "gear" then
		g[id] += 1
		publish(plr, d)
		task.spawn(Profile.save, plr)
	elseif id == "medkit" then
		plr:SetAttribute("Medkits", (plr:GetAttribute("Medkits") or 0) + 1)
		plr:SetAttribute("BoughtMedkits", (plr:GetAttribute("BoughtMedkits") or 0) + 1) -- (kept if you change class: ClassService)
	else
		local tool = LootTools.supply(id)
		local backpack = plr:FindFirstChildOfClass("Backpack")
		if tool and backpack then
			tool.Parent = backpack
		end
	end
	print(("[Shop] %s bought %s for %d"):format(plr.Name, id, price))
	return true
end

local function onPlayer(plr)
	task.spawn(function()
		local d = Profile.get(plr) -- (waits for the profile to load)
		if d and plr.Parent == Players then
			publish(plr, d)
		end
	end)
end
Players.PlayerAdded:Connect(onPlayer)
for _, plr in ipairs(Players:GetPlayers()) do
	onPlayer(plr)
end

return ShopService
