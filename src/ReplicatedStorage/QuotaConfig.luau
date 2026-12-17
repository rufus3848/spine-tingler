--[[
	QuotaConfig: the quota loop's numbers, the loot you can find and the street shop, in one place.
	------------------------------------------------------------
	ModuleScript in ReplicatedStorage (the game). Read by the server (QuotaService, ShopService,
	TombGenerator, OreSystem) and the clients (HUD, street SHOP tab, chalk board, dive report).

	THE LOOP: a session is a string of DIVES. Every DIVES_PER_QUOTA dives the team's haul (everything
	brought up an extraction borehole) is checked against the QUOTA. Hit it: everyone is paid what's
	over it (as FUNDS, x the difficulty's rewards) and the next, bigger quota starts. Miss it, or wipe
	(everyone dies on one dive): DISMISSED, back to the lobby. Your score is the quotas hit in a row.
	Each dive is a fresh server (new rooms, new street): QuotaService carries the state across.
]]

local QuotaConfig = {}

--// CONFIG ------------------------------------------------------
QuotaConfig.DIVES_PER_QUOTA = 3
QuotaConfig.QUOTAS = { 1500, 3000, 5000 } -- the first quotas (FUNDS); after the last one each is x GROWTH
QuotaConfig.GROWTH = 1.6
-- the quota x this for the number of players in the run (1, 2, 3, 4+)
QuotaConfig.TEAM_SCALE = { 0.4, 0.6, 0.8, 1 }
-- the quota x this per difficulty (harder = a bigger quota, but it also pays more: DifficultyConfig rewards)
QuotaConfig.DIFFICULTY_SCALE = { Story = 0.7, Normal = 1, Hard = 1.2, Nightmare = 1.4, Hell = 1.6 }

-- EXTRACTION BOREHOLES: one every BOREHOLE_EVERY rooms (or the next room with space, if that one can't take it)
QuotaConfig.BOREHOLE_EVERY = 15
QuotaConfig.DEPTH_BONUS = 0.3 -- what's brought up pays x(1 + this for every borehole after the first): x1, x1.3, x1.6...
QuotaConfig.EXTRACT_HOLD = 2.5 -- seconds holding E at the rope
QuotaConfig.HAUL_RANGE = 16 -- a downed teammate this close to the borehole is hauled up with you

-- LOOT lying in the rooms. value = { min, max } FUNDS, weight = how much it slows you (see WEIGHT_*),
-- chance = how likely it is picked when a room gets loot, minRoom = the first room it can be in.
-- noise: "music" plays while held (monsters hear it), "squeak" squeaks when you click or sprint,
-- "whisper" mutters now and then (only you hear it). grave = only at Le Dormeur's bone wall.
QuotaConfig.LOOT = {
	{ id = "candlestick", name = "Brass Candlestick", value = { 30, 50 }, weight = 1, chance = 30, minRoom = 1,
		color = Color3.fromRGB(196, 150, 70), material = Enum.Material.Metal, size = Vector3.new(0.5, 2.2, 0.5) },
	{ id = "rifle", name = "Old Rifle", value = { 100, 140 }, weight = 3, chance = 14, minRoom = 1,
		color = Color3.fromRGB(78, 56, 38), material = Enum.Material.Wood, size = Vector3.new(0.35, 0.5, 4.2) },
	{ id = "watch", name = "Gold Pocket Watch", value = { 180, 240 }, weight = 0.3, chance = 5, minRoom = 10,
		color = Color3.fromRGB(232, 186, 70), material = Enum.Material.Metal, size = Vector3.new(0.7, 0.7, 0.2), round = true },
	{ id = "gramophone", name = "Gramophone", value = { 160, 200 }, weight = 4, chance = 7, minRoom = 5, noise = "music",
		color = Color3.fromRGB(96, 62, 34), material = Enum.Material.Wood, size = Vector3.new(1.6, 1, 1.6) },
	{ id = "duck", name = "Squeaky Rubber Duck", value = { 10, 20 }, weight = 0.3, chance = 10, minRoom = 1, noise = "squeak",
		color = Color3.fromRGB(240, 206, 40), material = Enum.Material.SmoothPlastic, size = Vector3.new(0.8, 0.8, 0.9), round = true },
	{ id = "mannequin", name = "Mannequin Head", value = { 50, 70 }, weight = 2, chance = 10, minRoom = 1,
		color = Color3.fromRGB(214, 196, 178), material = Enum.Material.SmoothPlastic, size = Vector3.new(1.1, 1.4, 1.1), round = true },
	{ id = "statue", name = "Stone Saint", value = { 550, 650 }, weight = 14, chance = 3, minRoom = 20,
		color = Color3.fromRGB(150, 146, 136), material = Enum.Material.Limestone, size = Vector3.new(1.2, 3.6, 1.2) },
	{ id = "skull", name = "Strange Skull", value = { 300, 400 }, weight = 1, chance = 3, minRoom = 30, noise = "whisper",
		color = Color3.fromRGB(206, 196, 168), material = Enum.Material.Limestone, size = Vector3.new(0.9, 1, 1.1), round = true },
	-- grave goods (Le Dormeur's wall only)
	{ id = "ring", name = "Signet Ring", value = { 80, 140 }, weight = 0.1, chance = 0, grave = true,
		color = Color3.fromRGB(232, 186, 70), material = Enum.Material.Metal, size = Vector3.new(0.4, 0.4, 0.15), round = true },
	{ id = "crucifix", name = "Silver Crucifix", value = { 120, 200 }, weight = 0.4, chance = 0, grave = true,
		color = Color3.fromRGB(200, 204, 210), material = Enum.Material.Metal, size = Vector3.new(0.6, 1.1, 0.12) },
	{ id = "coins", name = "Burial Coins", value = { 150, 300 }, weight = 0.6, chance = 0, grave = true,
		color = Color3.fromRGB(190, 150, 70), material = Enum.Material.Metal, size = Vector3.new(0.8, 0.3, 0.8), round = true },
}
QuotaConfig.LOOT_ROOM_CHANCE = 0.55 -- chance a room has loot lying about (x the difficulty's resources)
QuotaConfig.LOOT_SECOND_CHANCE = 0.25 -- chance such a room has a second piece
QuotaConfig.DEPTH_VALUE = 0.006 -- loot is worth this much more per room deeper (room 50: x1.3)

-- carrying: each point of weight slows you by WEIGHT_SLOW (never below WEIGHT_MIN of your speed);
-- a teammate within HELP_RANGE halves the slow-down (the Stone Saint really wants two people)
QuotaConfig.WEIGHT_SLOW = 0.035
QuotaConfig.WEIGHT_MIN = 0.4
QuotaConfig.HELP_RANGE = 9

-- THE SHOP (the gear bench on the street). kind:
--   "supply"  bought for this dive: a tool in your hands now (medkit: one more medkit)
--   "gear"    yours for good, in tiers (prices = the price of tier 2, 3...)
--   "fun"     a toy for this dive
QuotaConfig.SHOP = {
	{ id = "medkit", kind = "supply", name = "MEDKIT", price = 300, blurb = "One more medkit for reviving a teammate.", max = 6 },
	{ id = "flare", kind = "supply", name = "FLARE", price = 150, blurb = "Light it near the Brute to blind it on the spot." },
	{ id = "battery", kind = "supply", name = "BATTERY", price = 100, blurb = "Recharges your flash instantly." },
	{ id = "glowstick", kind = "supply", name = "GLOWSTICK", price = 20, blurb = "Drop it to mark the way. Lasts the dive." },
	{ id = "axe", kind = "gear", name = "AXE", prices = { 2500, 8000 }, blurb = "Chops planks and mines ore faster." },
	{ id = "flash", kind = "gear", name = "FLASHLIGHT", prices = { 2000, 6000 }, blurb = "Brighter beam, the flash recharges faster." },
	{ id = "satchel", kind = "gear", name = "SATCHEL", prices = { 1500, 5000 }, blurb = "One more slot to carry loot in, per tier." },
	{ id = "airhorn", kind = "fun", name = "AIR HORN", price = 200, blurb = "Very loud. Everything hears it." },
	{ id = "disco", kind = "fun", name = "DISCO BALL", price = 400, blurb = "Drop it for a party. Everything hears that too." },
	{ id = "camera", kind = "fun", name = "CAMERA", price = 500, blurb = "Flash photo: briefly blinds the Brute up close." },
	{ id = "kazoo", kind = "fun", name = "KAZOO", price = 50, blurb = "Why." },
}
QuotaConfig.BASE_SLOTS = 4 -- hotbar slots before the satchel (the axe takes one)

-- sounds (Roblox's licensed ProSoundEffects library unless noted)
QuotaConfig.SOUNDS = {
	gramophone = { id = "rbxassetid://9118083554", volume = 0.7 }, -- record player, needle on the run-out groove
	squeak = { id = "rbxassetid://9125994570", volume = 0.9 },
	whisper = { id = "rbxassetid://2643071410", volume = 0.35 }, -- (strikeyless, Creator Store)
	airhorn = { id = "rbxassetid://9114075901", volume = 1 },
	kazoo = { id = "rbxassetid://9114898840", volume = 0.8 },
	winch = { id = "rbxassetid://9113762317", volume = 0.9 }, -- chain pull: the borehole's rope
}
--// END CONFIG --------------------------------------------------

QuotaConfig.lootById = {}
QuotaConfig.shopById = {}
for _, def in ipairs(QuotaConfig.LOOT) do
	QuotaConfig.lootById[def.id] = def
end
for _, def in ipairs(QuotaConfig.SHOP) do
	QuotaConfig.shopById[def.id] = def
end

-- the quota for quota number `index` (1, 2...) with `players` in the run on difficulty `diffId`
function QuotaConfig.quotaFor(index, players, diffId)
	local base = QuotaConfig.QUOTAS[index]
	if not base then
		base = QuotaConfig.QUOTAS[#QuotaConfig.QUOTAS] * QuotaConfig.GROWTH ^ (index - #QuotaConfig.QUOTAS)
	end
	local team = QuotaConfig.TEAM_SCALE[math.clamp(players, 1, #QuotaConfig.TEAM_SCALE)]
	local diff = QuotaConfig.DIFFICULTY_SCALE[diffId] or 1
	return math.floor(base * team * diff / 10 + 0.5) * 10
end

-- what something brought up the borehole in room `room` pays: x1 at the first borehole, +DEPTH_BONUS each one after
function QuotaConfig.depthMult(room)
	local k = math.max(1, math.floor((room or 0) / QuotaConfig.BOREHOLE_EVERY))
	return 1 + QuotaConfig.DEPTH_BONUS * (k - 1)
end

-- LE DORMEUR's bone walls (TombGenerator builds them, DormeurAI wakes them)
QuotaConfig.NEST_FROM = 8 -- no bone wall before this room
QuotaConfig.NEST_GAP = 10 -- at least this many rooms between two bone walls
QuotaConfig.NEST_CHANCE = 0.25 -- chance a plain catacomb room (past the gap) has one
QuotaConfig.GRAVE_GOODS = { 2, 3 } -- grave goods lying at its foot (fewest, most)

-- the grave goods' ids
QuotaConfig.GRAVE = {}
for _, def in ipairs(QuotaConfig.LOOT) do
	if def.grave then
		table.insert(QuotaConfig.GRAVE, def.id)
	end
end

-- a random loot id for room `room` (not grave goods), or nil
function QuotaConfig.pickLoot(room, rng)
	local total = 0
	for _, def in ipairs(QuotaConfig.LOOT) do
		if not def.grave and room >= (def.minRoom or 1) then
			total += def.chance
		end
	end
	local r = rng:NextNumber() * total
	for _, def in ipairs(QuotaConfig.LOOT) do
		if not def.grave and room >= (def.minRoom or 1) then
			r -= def.chance
			if r <= 0 then
				return def.id
			end
		end
	end
	return nil
end

-- what one piece of loot `id` found in room `room` is worth
function QuotaConfig.rollValue(id, room, rng)
	local def = QuotaConfig.lootById[id]
	local v = rng:NextInteger(def.value[1], def.value[2]) * (1 + QuotaConfig.DEPTH_VALUE * math.max(0, room - 1))
	return math.floor(v + 0.5)
end

-- speed multiplier for carrying `weight` (helped: a teammate is close)
function QuotaConfig.carrySpeed(weight, helped)
	local slow = weight * QuotaConfig.WEIGHT_SLOW * (helped and 0.5 or 1)
	return math.clamp(1 - slow, QuotaConfig.WEIGHT_MIN, 1)
end

-- the price of the next tier of gear `id` when you have `tier` (1 = the starting kit), or nil at the top
function QuotaConfig.gearPrice(id, tier)
	local def = QuotaConfig.shopById[id]
	return def and def.prices and def.prices[tier] or nil
end

-- self-check (runs once when first required)
do
	assert(QuotaConfig.quotaFor(1, 4, "Normal") == 1500, "quota 1, four players, Normal")
	assert(QuotaConfig.quotaFor(1, 1, "Normal") == 600, "solo quota is 40%")
	assert(QuotaConfig.quotaFor(4, 4, "Normal") == 8000, "quota 4 grows by GROWTH")
	assert(QuotaConfig.quotaFor(1, 4, "Hell") == 2400, "Hell's quota is bigger")
	assert(QuotaConfig.depthMult(15) == 1 and math.abs(QuotaConfig.depthMult(30) - 1.3) < 1e-9, "depth bonus")
	assert(QuotaConfig.carrySpeed(0, false) == 1 and QuotaConfig.carrySpeed(100, false) == QuotaConfig.WEIGHT_MIN, "carry speed")
	assert(QuotaConfig.carrySpeed(14, true) > QuotaConfig.carrySpeed(14, false), "a helper makes it lighter")
	assert(QuotaConfig.gearPrice("axe", 1) == 2500 and QuotaConfig.gearPrice("axe", 3) == nil, "gear tiers")
	local rng = Random.new(1)
	for _ = 1, 200 do
		local id = QuotaConfig.pickLoot(1, rng)
		assert(id and not QuotaConfig.lootById[id].grave and QuotaConfig.lootById[id].minRoom <= 1, "loot in room 1")
	end
end

return QuotaConfig
