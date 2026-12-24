--[[
	SPINETINGLER - The quartermaster (server)
	------------------------------------------------------------
	ModuleScript in ServerScriptService (the game). Sells what's in ReplicatedStorage.EquipmentConfig.SHOP for
	FUNDS (Economy: the only code that changes money):
	  gear     yours for good: the next tier (saved in the profile's `gear` table)
	  stock    one more of something you use up (the Teddy Bear), saved in the same table
	  supply / fun / novelty   a tool in your backpack now, for this expedition; the medkit is one more
	           Medkits instead (ClassService's count, up to its max)
	StagingService's HANDLERS.buy calls ShopService.buy (only while you're in the headquarters).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Config = require(ReplicatedStorage:WaitForChild("EquipmentConfig"))
local Profile = require(ServerScriptService:WaitForChild("PlayerProfile"))
local LootTools = require(ServerScriptService:WaitForChild("LootTools"))
local InventoryService = require(ServerScriptService:WaitForChild("InventoryService"))
local EquipmentService = require(ServerScriptService:WaitForChild("EquipmentService"))

local ShopService = {}

local function economy()
	local ok, Economy = pcall(function()
		return require(ServerScriptService:WaitForChild("Economy", 5))
	end)
	return ok and Economy or nil
end

-- Buys `id` for `plr`. Returns true, or false and a notice for the player.
function ShopService.buy(plr, id)
	local def = type(id) == "string" and Config.byId[id]
	if not def then
		return false, nil
	end
	local Economy = economy()
	local d = Profile.get(plr)
	if not (Economy and d) then
		return false, "THE SHOP ISN'T READY"
	end
	local g = EquipmentService.gear(d)
	local kept = def.kind == "gear" or def.kind == "stock" -- (saved; anything else is a tool for this expedition)
	local price = Config.nextPrice(id, kept and g[id] or 0)
	if not price then
		return false, def.kind == "stock" and "YOU HAVE ENOUGH OF THOSE" or def.name .. " IS FULLY UPGRADED"
	end
	local backpack = plr:FindFirstChildOfClass("Backpack")
	if id == "medkit" then
		if (plr:GetAttribute("Medkits") or 0) >= def.max then
			return false, "YOU CAN'T CARRY MORE MEDKITS"
		end
	elseif not kept and (not backpack or InventoryService.isFull(plr)) then
		return false, "NO ROOM: PUT SOMETHING BACK FIRST"
	end
	if Economy.money(plr) < price then
		return false, "NOT ENOUGH FUNDS"
	end
	-- (no yields from the check to here: the money and the goods change in one step)
	if not Economy.addMoney(plr, -price, "BOUGHT " .. def.name) then
		return false, "NOT ENOUGH FUNDS"
	end
	if kept then
		local first = def.carry and g[id] == 0
		g[id] += 1
		if first and not InventoryService.isFull(plr) then
			d.bring = type(d.bring) == "table" and d.bring or {}
			d.bring[id] = true -- (the first one comes along straight away)
			EquipmentService.issue(plr)
		end
		EquipmentService.publish(plr, d)
		task.spawn(Profile.save, plr)
	elseif id == "medkit" then
		plr:SetAttribute("Medkits", (plr:GetAttribute("Medkits") or 0) + 1)
		plr:SetAttribute("BoughtMedkits", (plr:GetAttribute("BoughtMedkits") or 0) + 1) -- (kept if you change class: ClassService)
	elseif def.kind == "novelty" then
		LootTools.loot(id, math.floor(price * Config.CURIO_WORTH), CFrame.new()).Parent = backpack
	else
		LootTools.supply(id).Parent = backpack
	end
	print(("[Shop] %s bought %s for %d"):format(plr.Name, id, price))
	return true
end

return ShopService
