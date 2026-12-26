--[[
	EquipmentConfig: everything the headquarters sells, and what each piece of equipment does.
	------------------------------------------------------------
	ModuleScript in ReplicatedStorage (the game). Read by the server (ShopService, EquipmentService, InventoryService,
	SpinetinglerRevive, BruteAI) and the clients (the headquarters menu, the HUD, the flashlight, the sprint).

	TO ADD AN ITEM: a line in SHOP (and, for something you carry, its builder in EquipmentService or LootTools).
	kind:
	  "gear"    yours for good, saved in the profile's `gear` table. prices = the price of each step up from `from`
	            (from = 0: not owned yet, 1 = everyone starts with it). attr = the player attribute that shows the tier
	  "stock"   bought ahead and used up: `gear` holds how many you have (the Teddy Bear)
	  "supply"  a tool in your backpack now, for this expedition (medkit: one more medkit)
	  "fun"     a toy for this expedition        "novelty"  a collectible from QuotaConfig.LOOT
	carry = true: you choose at the equipment cabinets whether to bring it (it takes a slot)
]]

local EquipmentConfig = {}

--// CONFIG ------------------------------------------------------
EquipmentConfig.ICONS = { image = "rbxassetid://102362637928317", cell = 128 }

EquipmentConfig.SHOP = {
	{ id = "backpack", kind = "gear", cat = "UPGRADES", from = 0, attr = "GearBackpack", name = "BACKPACK", prices = { 1500, 5000, 12000 }, models = { "GearBackpack1", "GearBackpack2", "GearBackpack3" }, icon = { { 0, 0 }, { 1, 0 }, { 2, 0 } },
		blurb = "Permanent. More slots to carry things out in.", stats = { [0] = "8 slots", "10 slots", "12 slots", "14 slots" } },
	{ id = "flash", kind = "gear", cat = "UPGRADES", from = 1, attr = "GearFlash", name = "FLASHLIGHT", prices = { 2000, 6000, 14000 }, models = { "GearFlashlight1", "GearFlashlight2", "GearFlashlight3" }, icon = { { 4, 0 }, { 5, 0 }, { 6, 0 } },
		blurb = "Permanent. A brighter, wider beam. The Priest's flash recharges sooner.", stats = { "Standard beam (Priest: flash every 10 s)", "+20% light, wider (Priest: 8.5 s)", "+40% light, wider (Priest: 7 s)", "+65% light, widest (Priest: 6 s)" } },
	{ id = "kit", kind = "gear", cat = "UPGRADES", from = 0, attr = "GearKit", name = "FIELD SURGERY", prices = { 2500, 7000, 15000 }, models = { "GearMedkit1", "GearMedkit2", "GearMedkit3" }, icon = { { 0, 1 }, { 1, 1 }, { 2, 1 } },
		blurb = "Permanent. Better medkits. You still need one to revive anybody.", stats = { [0] = "1.5 s revive, back at 50% health", "1.2 s revive, 60% health", "0.9 s revive, 70% health", "0.65 s, 85% health, first medkit each run is kept" } },
	{ id = "axe", kind = "gear", cat = "UPGRADES", from = 1, attr = "GearAxe", name = "AXE", prices = { 2500, 8000 }, blurb = "Permanent. Chops planks and mines ore faster.", stats = { "Salvaged axe", "Sharpened", "Forged" } },
	{ id = "satchel", kind = "gear", cat = "UPGRADES", from = 0, attr = "GearSatchel", name = "ORE SATCHEL", prices = { 1500, 5000 }, blurb = "Permanent. Room for more ore.", stats = { [0] = "Standard", "+6 pieces of ore", "+12 pieces of ore" } },

	{ id = "flask", kind = "gear", cat = "EQUIPMENT", from = 0, attr = "GearFlask", carry = true, name = "FLASK", prices = { 600 }, models = { "GearFlask" }, icon = { { 7, 0 } },
		blurb = "Four drinks of water. Each gives stamina back and makes running easier for a while. Refill it at a well.", stats = { [0] = "Not owned", "4 drinks: +45 stamina, 30% less drain for 12 s" } },
	{ id = "camera", kind = "gear", cat = "EQUIPMENT", from = 0, attr = "GearCamera", carry = true, name = "CAMERA", prices = { 1200 }, models = { "GearCamera" }, icon = { { 3, 0 } },
		blurb = "Photographs of the things down there sell. The flash also blinds the Brute up close.", stats = { [0] = "Not owned", "8 photographs an expedition" } },
	{ id = "teddy", kind = "stock", cat = "EQUIPMENT", attr = "GearTeddy", carry = true, name = "TEDDY BEAR", price = 500, max = 5, models = { "GearTeddy" }, icon = { { 3, 1 } },
		blurb = "Does nothing at all. Carry it out alive yourself and it pays £400, every time. Lose it and it's gone." },

	{ id = "medkit", kind = "supply", cat = "SUPPLIES", name = "MEDKIT", price = 300, max = 6, models = { "GearMedkit1" }, icon = { { 0, 1 } }, blurb = "One more medkit for reviving a teammate." },
	{ id = "flare", kind = "supply", cat = "SUPPLIES", name = "FLARE", price = 150, blurb = "Light it near the Brute to blind it on the spot." },
	{ id = "battery", kind = "supply", cat = "SUPPLIES", name = "BATTERY", price = 100, blurb = "Recharges the Priest's flash instantly. No use to anybody else." },
	{ id = "glowstick", kind = "supply", cat = "SUPPLIES", name = "GLOWSTICK", price = 20, blurb = "Drop it to mark the way. Lasts the expedition." },

	{ id = "duck", kind = "novelty", cat = "CURIOS", name = "SQUEAKY DUCK", price = 160, blurb = "It squeaks. That is all it does." },
	{ id = "whoopee", kind = "novelty", cat = "CURIOS", name = "WHOOPEE CUSHION", price = 90, blurb = "For morale." },
	{ id = "hammer", kind = "novelty", cat = "CURIOS", name = "SQUEAKY HAMMER", price = 200, blurb = "Harmless. Deeply satisfying." },
	{ id = "bell", kind = "novelty", cat = "CURIOS", name = "BRASS BELL", price = 180, blurb = "Everything hears it. Everything." },
	{ id = "kazoo", kind = "fun", cat = "CURIOS", name = "KAZOO", price = 50, blurb = "Why." },
	{ id = "airhorn", kind = "fun", cat = "CURIOS", name = "AIR HORN", price = 200, blurb = "Very loud. Everything hears it." },
	{ id = "disco", kind = "fun", cat = "CURIOS", name = "DISCO BALL", price = 400, blurb = "Drop it for a party. Everything hears that too." },
}
EquipmentConfig.CATEGORIES = { "UPGRADES", "EQUIPMENT", "SUPPLIES", "CURIOS" }
EquipmentConfig.CABINETS = { "flask", "camera", "teddy", "backpack", "flash", "kit" } -- the six cabinets, from the briefing end
EquipmentConfig.CURIO_WORTH = 0.35 -- a curio bought in the shop is worth this share of its price if you carry it out (never a profit)

EquipmentConfig.SLOTS = { [0] = 8, 10, 12, 14 } -- carrying slots for each backpack tier

EquipmentConfig.FLASK = {
	water = 4, -- drinks in a full flask
	stamina = 45, -- given back by one drink
	drain = 0.7, -- running costs this share of the normal stamina...
	lasts = 12, -- ...for this many seconds
	gap = 2.5, -- seconds between drinks
}
EquipmentConfig.CAMERA = {
	film = 8, -- photographs an expedition
	loan = 3, -- photographs in the camera the headquarters lends you when an objective needs one
	gap = 3, -- seconds between photographs
	range = 60, -- studs: further away than this it's only a blur
	cone = 24, -- degrees off the middle of your view it may be
	blind = 16, -- the flash blinds the Brute this close
	noise = 22, -- studs the shutter is heard from
}
EquipmentConfig.TEDDY_BONUS = 400

-- medkit tiers (0 = the standard kit): seconds held, share of health they come back with, medkits a run that aren't used up
EquipmentConfig.KIT = {
	[0] = { hold = 1.5, health = 0.5, saved = 0 },
	{ hold = 1.2, health = 0.6, saved = 0 },
	{ hold = 0.9, health = 0.7, saved = 0 },
	{ hold = 0.65, health = 0.85, saved = 1 },
}
-- flashlight tiers (1 = what everyone starts with): x brightness, degrees wider, seconds to recharge the flash
EquipmentConfig.FLASH = {
	{ light = 1, wider = 0, recharge = 10 },
	{ light = 1.2, wider = 5, recharge = 8.5 },
	{ light = 1.4, wider = 10, recharge = 7 },
	{ light = 1.65, wider = 16, recharge = 6 },
}
--// END CONFIG --------------------------------------------------

EquipmentConfig.byId = {}
for _, def in ipairs(EquipmentConfig.SHOP) do
	EquipmentConfig.byId[def.id] = def
end

-- the highest tier of a piece of gear
function EquipmentConfig.top(def)
	return def.kind == "stock" and def.max or def.from + #def.prices
end

-- the price of the next step up from `tier` (nil: nothing left to buy)
function EquipmentConfig.nextPrice(id, tier)
	local def = EquipmentConfig.byId[id]
	if not def then
		return nil
	elseif def.kind == "gear" then
		return def.prices[tier - def.from + 1]
	elseif def.kind == "stock" then
		return tier < def.max and def.price or nil
	end
	return def.price
end

local function tierOf(plr, attr, low, high)
	local v = plr:GetAttribute(attr)
	return type(v) == "number" and math.clamp(math.floor(v), low, high) or low
end
function EquipmentConfig.slots(plr)
	return EquipmentConfig.SLOTS[tierOf(plr, "GearBackpack", 0, 3)]
end
function EquipmentConfig.kit(plr)
	return EquipmentConfig.KIT[tierOf(plr, "GearKit", 0, 3)]
end
function EquipmentConfig.flash(plr)
	return EquipmentConfig.FLASH[tierOf(plr, "GearFlash", 1, 4)]
end
-- the picture for tier `tier` of a shop item: its cell on the ICONS sheet, or nil
function EquipmentConfig.icon(def, tier)
	return def.icon and def.icon[math.clamp((tier or 1) - (def.from == 1 and 1 or 0), 1, #def.icon)] or nil
end

-- self-check
do
	assert(EquipmentConfig.nextPrice("axe", 1) == 2500 and EquipmentConfig.nextPrice("axe", 3) == nil, "gear prices")
	assert(EquipmentConfig.nextPrice("flask", 0) == 600 and EquipmentConfig.nextPrice("flask", 1) == nil, "one-off gear")
	assert(EquipmentConfig.nextPrice("teddy", 5) == nil and EquipmentConfig.nextPrice("flare", 0) == 150, "stock and supplies")
	for _, def in ipairs(EquipmentConfig.SHOP) do
		assert(table.find(EquipmentConfig.CATEGORIES, def.cat), "category of " .. def.id)
		if def.kind == "gear" then
			for t = def.from, EquipmentConfig.top(def) do
				assert(def.stats[t], ("stats of %s, tier %d"):format(def.id, t))
			end
		else
			assert(def.price and def.price > 0, "price of " .. def.id)
		end
	end
end

return EquipmentConfig
