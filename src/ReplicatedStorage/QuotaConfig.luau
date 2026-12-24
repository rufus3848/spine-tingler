--[[
	QuotaConfig: the quota's numbers, the coffins and everything worth picking up, in one place.
	------------------------------------------------------------
	ModuleScript in ReplicatedStorage (the game). Read by the server (QuotaService, CoffinService,
	ChuteService, ElevatorService, ShopService, TombGenerator) and the clients (HUD, backpack, results).

	THE LOOP: locked coffins in the tombs (CoffinService) hold jewellery and fossils; the caves have ore.
	Sell the loot at a recovery chute and the ore at the ore machine at the end of the caves: the money is
	yours at once, and counts towards the TEAM QUOTA. At the end of each major biome an old lift
	(ElevatorService) takes everyone still alive: quota met, it goes up (results: RETURN TO LOBBY or
	CONTINUE RUN); quota missed, it drops and everyone in it dies.

	THE QUOTA IS WORKED OUT, NOT PICKED: expected() adds up what the rooms of this stretch should earn
	(coffins x pieces x average value at that depth, ore the team can actually carry out of the caves);
	the quota is SHARE of that, x the difficulty. Change loot or ore and the quota follows.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Biomes = require(ReplicatedStorage:WaitForChild("Biomes"))
local EquipmentConfig = require(ReplicatedStorage:WaitForChild("EquipmentConfig"))

local QuotaConfig = {}

--// CONFIG ------------------------------------------------------
-- THE QUOTA
QuotaConfig.SHARE = 0.34 -- the first quota: this share of what the stretch should earn
QuotaConfig.SHARE_STEP = 0.05 -- +this for every quota already met in the run...
QuotaConfig.SHARE_MAX = 0.6 -- ...up to this (never a perfect run)
-- a stretch with nothing new to earn in it (the maze and mansion): this share of the last quota. What you made
-- over the last quota counts towards it, and so does loot you kept; it's never more than REACH of what the
-- team already has in hand when it sets off, so it can't be impossible.
QuotaConfig.DRY_SHARE = 0.15
QuotaConfig.REACH = 0.8
-- the quota x this per difficulty (harder = a bigger quota, but everything sells for more: DifficultyConfig rewards)
QuotaConfig.DIFFICULTY_SCALE = { Story = 0.7, Normal = 1, Hard = 1.2, Nightmare = 1.4, Hell = 1.6 }

-- RARITIES: weight = how often (out of the total), color = its name in the menus
QuotaConfig.RARITY_ORDER = { "Common", "Uncommon", "Rare", "Legendary" }
QuotaConfig.RARITIES = {
	Common = { weight = 55, color = Color3.fromRGB(168, 160, 146) },
	Uncommon = { weight = 28, color = Color3.fromRGB(126, 152, 112) },
	Rare = { weight = 13, color = Color3.fromRGB(112, 142, 178) },
	Legendary = { weight = 4, color = Color3.fromRGB(206, 160, 72) },
}

-- LOOT. To add a piece: a model "Loot<model>" in ReplicatedStorage.StationKit (a Root part and meshes), an icon,
-- and a line here. value = FUNDS in room 1 (DEPTH_VALUE makes it worth more deeper), weight = how much it slows
-- you, icon = its cell on the ICONS sheet (column, row from 0) or an image id of its own.
QuotaConfig.ICONS = { image = "rbxassetid://131118644382650", cell = 204.8 } -- (the 1280 x 512 sheet is stored at 1024 x 410)
QuotaConfig.SHEETS = { QuotaConfig.ICONS, EquipmentConfig.ICONS } -- (an icon's third number: which sheet it's on, 1 if left out)
QuotaConfig.LOOT = {
	{ id = "signet", name = "Worn Signet Ring", kind = "Ancient Jewellery", rarity = "Common", value = 85, weight = 0.1, model = "SignetRing", icon = { 3, 1 } },
	{ id = "cuff", name = "Sapphire Burial Cuff", kind = "Ancient Jewellery", rarity = "Uncommon", value = 150, weight = 0.3, model = "Bracelet", icon = { 1, 0 } },
	{ id = "bloodring", name = "Cardinal's Blood Ring", kind = "Ancient Jewellery", rarity = "Rare", value = 290, weight = 0.1, model = "Ring", icon = { 2, 1 } },
	{ id = "necklace", name = "Abbess's Emerald Necklace", kind = "Ancient Jewellery", rarity = "Rare", value = 270, weight = 0.3, model = "Necklace", icon = { 0, 1 } },
	{ id = "eye", name = "Eye of Saint-Denis", kind = "Ancient Jewellery", rarity = "Legendary", value = 600, weight = 0.4, model = "GemPendant", icon = { 4, 0 } },
	{ id = "femur", name = "Fossilised Femur", kind = "Ancient Fossil", rarity = "Common", value = 75, weight = 1.2, model = "FossilBone", icon = { 2, 0 } },
	{ id = "ammonite", name = "Lutetian Ammonite", kind = "Ancient Fossil", rarity = "Common", value = 65, weight = 1, model = "Ammonite", icon = { 0, 0 } },
	{ id = "tooth", name = "Megalosaur Tooth", kind = "Ancient Fossil", rarity = "Uncommon", value = 140, weight = 0.5, model = "FossilTooth", icon = { 3, 0 } },
	{ id = "trilobite", name = "Trilobite Slab", kind = "Ancient Fossil", rarity = "Uncommon", value = 160, weight = 1.2, model = "Trilobite", icon = { 4, 1 } },
	{ id = "raptor", name = "Prehistoric Raptor Skull", kind = "Ancient Fossil", rarity = "Legendary", value = 560, weight = 1.5, model = "RaptorSkull", icon = { 1, 1 } },
	-- the sea floor Paris is built from (Lutetian limestone, about 45 million years old). `only`: found lying in the Deep
	-- Catacombs and nowhere else (never in a coffin), so finding one is an event
	{ id = "nummulite", name = "Nummulite Slab", kind = "Quarry Fossil", rarity = "Common", value = 110, weight = 0.8, model = "QuarryNummulite", icon = "rbxassetid://82331794881304", only = true },
	{ id = "turret", name = "Turret Shells in Limestone", kind = "Quarry Fossil", rarity = "Common", value = 125, weight = 0.8, model = "QuarryTurret", icon = "rbxassetid://81083928864580", only = true },
	{ id = "urchin", name = "Petrified Sea Urchin", kind = "Quarry Fossil", rarity = "Uncommon", value = 210, weight = 0.6, model = "QuarryUrchin", icon = "rbxassetid://119694241995749", only = true },
	{ id = "crab", name = "Lutetian Crab", kind = "Quarry Fossil", rarity = "Rare", value = 380, weight = 0.7, model = "QuarryCrab", icon = "rbxassetid://122251810115468", only = true },
	{ id = "campanile", name = "Campanile Giganteum", kind = "Quarry Fossil", rarity = "Legendary", value = 760, weight = 1.4, model = "QuarryCampanile", icon = "rbxassetid://109244347964291", only = true },
	-- funny things lying about in any biome (`only`: never in a coffin; ExpeditionProps leaves them about; what they do: NoveltyConfig)
	{ id = "violin", name = "Untuned Violin", kind = "Novelty", rarity = "Rare", value = 420, weight = 0.8, model = "Violin", hold = 2.3, icon = { 2, 3, 2 }, only = true, blurb = "Two strings left, and neither agrees with the other." },
	{ id = "gramophone", name = "Travelling Gramophone", kind = "Novelty", rarity = "Legendary", value = 680, weight = 2.5, model = "Gramophone", hold = 2.2, icon = { 4, 2, 2 }, only = true, blurb = "Set it down and it plays. Things come to listen." },
	{ id = "duck", name = "Squeaky Rubber Duck", kind = "Novelty", rarity = "Common", value = 95, weight = 0.2, model = "Duck", icon = { 1, 2, 2 }, only = true, blurb = "Squeaks when squeezed." },
	{ id = "clownhorn", name = "Clown Horn", kind = "Novelty", rarity = "Uncommon", value = 150, weight = 0.4, model = "ClownHorn", icon = { 6, 1, 2 }, only = true, blurb = "Honk." },
	{ id = "mouse", name = "Wind-Up Mouse", kind = "Novelty", rarity = "Uncommon", value = 130, weight = 0.2, model = "Mouse", icon = { 6, 2, 2 }, only = true, blurb = "Still runs, in a circle." },
	{ id = "alarmclock", name = "Broken Alarm Clock", kind = "Novelty", rarity = "Uncommon", value = 170, weight = 0.5, model = "AlarmClock", icon = { 4, 1, 2 }, only = true, blurb = "It's always the wrong time to wake something." },
	{ id = "musicbox", name = "Ballerina Music Box", kind = "Novelty", rarity = "Rare", value = 340, weight = 0.6, model = "MusicBox", icon = { 7, 2, 2 }, only = true, blurb = "She hasn't stopped turning since 1911." },
	{ id = "toyphone", name = "Toy Telephone", kind = "Novelty", rarity = "Uncommon", value = 145, weight = 0.5, model = "ToyPhone", icon = { 1, 3, 2 }, only = true, blurb = "Somebody is on the line." },
	{ id = "doll", name = "Porcelain Doll", kind = "Novelty", rarity = "Rare", value = 310, weight = 0.6, model = "Doll", icon = { 0, 2, 2 }, only = true, blurb = "It was facing the other way a moment ago." },
	{ id = "bell", name = "Tiny Brass Bell", kind = "Novelty", rarity = "Common", value = 100, weight = 0.2, model = "Bell", icon = { 5, 1, 2 }, only = true, blurb = "Rings much further than it should." },
	{ id = "cone", name = "Miniature Traffic Cone", kind = "Novelty", rarity = "Common", value = 60, weight = 0.3, model = "Cone", icon = { 7, 1, 2 }, only = true, blurb = "Safety first." },
	{ id = "hammer", name = "Squeaky Hammer", kind = "Novelty", rarity = "Common", value = 110, weight = 0.4, model = "Hammer", icon = { 5, 2, 2 }, only = true, blurb = "Tested on nothing at all." },
	{ id = "figurine", name = "Dancing Figurine", kind = "Novelty", rarity = "Uncommon", value = 220, weight = 0.4, model = "Figurine", icon = { 2, 2, 2 }, only = true, blurb = "Dances whether you want it to or not." },
	{ id = "pocketwatch", name = "Stopped Pocket Watch", kind = "Novelty", rarity = "Rare", value = 380, weight = 0.1, model = "PocketWatch", icon = { 0, 3, 2 }, only = true, blurb = "Stopped at 02:47." },
	{ id = "gnome", name = "Garden Gnome", kind = "Novelty", rarity = "Uncommon", value = 240, weight = 1.2, model = "Gnome", icon = { 3, 2, 2 }, only = true, blurb = "Nobody knows how it got down here." },
	{ id = "whoopee", name = "Whoopee Cushion", kind = "Novelty", rarity = "Common", value = 50, weight = 0.1, model = "Whoopee", icon = { 3, 3, 2 }, only = true, blurb = "A classic." },
	-- what the objectives send you for (ObjectiveConfig)
	{ id = "ruby", name = "The Cardinal's Ruby", kind = "Expedition Find", rarity = "Legendary", value = 850, weight = 0.4, folder = "PropRuby", icon = { 7, 3, 2 }, only = true, blurb = "Worth far more on the surface." },
	{ id = "relic", name = "Gold Reliquary", kind = "Expedition Find", rarity = "Legendary", value = 700, weight = 1, folder = "PropRelic", icon = { 6, 3, 2 }, only = true, blurb = "Whatever is inside, it isn't a saint." },
}
QuotaConfig.DEPTH_VALUE = 0.006 -- loot is worth this much more per room deeper (room 50: x1.3)

-- COFFINS (tomb rooms only, never the caves, the maze or the mansion)
QuotaConfig.COFFIN = {
	models = { "CoffinStone", "CoffinWood", "CoffinIron" }, -- (in ServerStorage.StationKit)
	gap = { 5, 15 }, -- rooms from one coffin to the next
	hits = 6, -- axe blows to break one open
	reach = 9, -- studs from its middle you can hit it from
	pieces = { 2, 3 }, -- loot in one, for one player...
	perPlayer = 0.35, -- ...x(1 + this for every player after the first)
	lobbyPieces = 2, -- each player's own coffin on the street: always exactly this many
	clearance = 11, -- studs kept clear round the doorways
}

-- THE RECOVERY CHUTES (jewellery and fossils): one in a tomb room about every SELL_EVERY rooms, and one by each lift
QuotaConfig.SELL_EVERY = 25
QuotaConfig.CHUTE = { trayMax = 8, reach = 12, pressGap = 1, cycle = 4.2 } -- pieces on the tray; studs; seconds between presses; seconds it runs

-- THE LIFT (seconds)
QuotaConfig.LIFT = {
	boarding = 5, -- everyone aboard: this long before the gates shut (stops if anyone steps out)
	closing = 3, verdict = 4.5, ascend = 15, descend = 12,
	deep = 20, -- the ride down to Layer 2, with its title (DeepClient)
	vote = 30, -- to choose RETURN or CONTINUE; nobody choosing (or a tie) means RETURN
	results = 12, -- the results screen before everyone goes back to the lobby
}

-- carrying: each point of weight slows you by WEIGHT_SLOW (never below WEIGHT_MIN of your speed);
-- a teammate within HELP_RANGE halves the slow-down
QuotaConfig.WEIGHT_SLOW = 0.035
QuotaConfig.WEIGHT_MIN = 0.4
QuotaConfig.HELP_RANGE = 9

-- (the shop and the equipment, with every price: ReplicatedStorage.EquipmentConfig)
QuotaConfig.BASE_SLOTS = 8 -- everything you can carry besides ore, without a backpack (EquipmentConfig.SLOTS adds more): the hotbar shows these, the backpack page all of them

-- sounds of the shop's toys (Roblox's licensed ProSoundEffects library)
QuotaConfig.SOUNDS = {
	gramophone = { id = "rbxassetid://9118083554", volume = 0.7 }, -- record player (the disco ball's music)
	airhorn = { id = "rbxassetid://9114075901", volume = 1 },
	kazoo = { id = "rbxassetid://9114898840", volume = 0.8 },
}

-- LE DORMEUR's bone walls (TombGenerator builds them, DormeurAI wakes them)
QuotaConfig.NEST_FROM = 8 -- no bone wall before this room
QuotaConfig.NEST_GAP = 10 -- at least this many rooms between two bone walls
QuotaConfig.NEST_CHANCE = 0.25 -- chance a plain catacomb room (past the gap) has one
QuotaConfig.GRAVE_GOODS = { 1, 2 } -- pieces of jewellery lying at its foot (fewest, most): the bait
--// END CONFIG --------------------------------------------------

QuotaConfig.lootById = {}
for _, def in ipairs(QuotaConfig.LOOT) do
	QuotaConfig.lootById[def.id] = def
end

-- a random piece: the rarity first, then any piece of that rarity (`kind`: only jewellery / only fossils)
function QuotaConfig.pickLoot(rng, kind)
	local byRarity, total = {}, 0
	for _, def in ipairs(QuotaConfig.LOOT) do
		if (not kind and not def.only) or def.kind == kind then
			if not byRarity[def.rarity] then
				byRarity[def.rarity] = {}
				total += QuotaConfig.RARITIES[def.rarity].weight
			end
			table.insert(byRarity[def.rarity], def.id)
		end
	end
	local r = rng:NextNumber() * total
	local last
	for _, rarity in ipairs(QuotaConfig.RARITY_ORDER) do
		local list = byRarity[rarity]
		if list then
			last = list
			r -= QuotaConfig.RARITIES[rarity].weight
			if r <= 0 then
				break
			end
		end
	end
	return last[rng:NextInteger(1, #last)]
end

-- what one piece of loot `id` found in room `room` is worth
function QuotaConfig.valueOf(id, room)
	return math.floor(QuotaConfig.lootById[id].value * (1 + QuotaConfig.DEPTH_VALUE * math.max(0, (room or 1) - 1)) + 0.5)
end

-- pieces in one coffin for `players` in the run; roll 0..1 (a fraction is the chance of one more)
function QuotaConfig.coffinPieces(players, roll, chance)
	local c = QuotaConfig.COFFIN
	local n = (c.pieces[1] + roll * (c.pieces[2] - c.pieces[1])) * (1 + c.perPlayer * (math.clamp(players, 1, 8) - 1))
	return math.max(1, math.floor(n) + (chance < n % 1 and 1 or 0))
end

-- the average worth of a random piece in room 1
function QuotaConfig.averageValue()
	local sum, weight = 0, 0
	for rarity, r in pairs(QuotaConfig.RARITIES) do
		local n, v = 0, 0
		for _, def in ipairs(QuotaConfig.LOOT) do
			if def.rarity == rarity and not def.only then
				n += 1
				v += def.value
			end
		end
		if n > 0 then
			sum += r.weight * v / n
			weight += r.weight
		end
	end
	return sum / weight
end

-- what a team of `players` should be able to earn in rooms `from`..`to` if it found and sold everything (Normal)
function QuotaConfig.expected(from, to, players)
	local OreConfig = require(ReplicatedStorage:WaitForChild("OreConfig"))
	local c = QuotaConfig.COFFIN
	local avg = QuotaConfig.averageValue()
	local piecesPerRoom = (c.pieces[1] + c.pieces[2]) / 2 * (1 + c.perPlayer * (players - 1)) / ((c.gap[1] + c.gap[2]) / 2)
	local loot, ore = 0, 0
	local pieces, worth = 0, 0 -- ore in the stretch of caves being walked through
	if from <= 1 then
		loot += c.lobbyPieces * players * avg -- (the street's coffins)
	end
	for room = from, to do
		if Biomes.isCave(room) then
			local n, v = OreConfig.expectedInRoom(room, players)
			pieces += n
			worth += v
			if Biomes.isCaveEnd(room) or room == to then
				-- (it sells at the end of the caves, so only what the satchels hold gets there)
				ore += math.min(1, OreConfig.SATCHEL_CAPACITY * players / math.max(1, pieces)) * worth
				pieces, worth = 0, 0
			end
		elseif Biomes.of(room) == "Tomb" then
			loot += piecesPerRoom * avg * (1 + QuotaConfig.DEPTH_VALUE * (room - 1))
		end
	end
	return loot + ore, loot, ore
end

-- the quota at lift room `lift`, for rooms from..lift. met = quotas already met this run, last = the last quota,
-- inHand = what the team already has towards it (surplus + everything it carries)
function QuotaConfig.quotaFor(from, lift, players, diffId, met, last, inHand)
	local diff = QuotaConfig.DIFFICULTY_SCALE[diffId] or 1
	local earn = QuotaConfig.expected(from, lift, math.clamp(players, 1, 8))
	local q
	if earn > 0 then
		q = earn * math.min(QuotaConfig.SHARE + QuotaConfig.SHARE_STEP * (met or 0), QuotaConfig.SHARE_MAX) * diff
	else
		q = math.min((last or 0) * QuotaConfig.DRY_SHARE, (inHand or 0) * QuotaConfig.REACH)
	end
	return math.floor(q / 10 + 0.5) * 10
end

-- speed multiplier for carrying `weight` (helped: a teammate is close)
function QuotaConfig.carrySpeed(weight, helped)
	local slow = weight * QuotaConfig.WEIGHT_SLOW * (helped and 0.5 or 1)
	return math.clamp(1 - slow, QuotaConfig.WEIGHT_MIN, 1)
end

-- self-check (runs once when first required)
do
	assert(QuotaConfig.carrySpeed(0, false) == 1 and QuotaConfig.carrySpeed(100, false) == QuotaConfig.WEIGHT_MIN, "carry speed")
	local names = {}
	for _, def in ipairs(QuotaConfig.LOOT) do
		assert(not names[def.name] and QuotaConfig.RARITIES[def.rarity] and def.value > 0, "loot " .. def.id)
		names[def.name] = true
	end
	local rng = Random.new(1)
	for _ = 1, 50 do
		assert(QuotaConfig.lootById[QuotaConfig.pickLoot(rng)], "pickLoot")
		assert(QuotaConfig.lootById[QuotaConfig.pickLoot(rng, "Ancient Fossil")].kind == "Ancient Fossil", "pickLoot by kind")
	end
	assert(QuotaConfig.coffinPieces(1, 0, 1) == 2 and QuotaConfig.coffinPieces(1, 1, 1) == 3, "coffin pieces, solo")
end

return QuotaConfig
