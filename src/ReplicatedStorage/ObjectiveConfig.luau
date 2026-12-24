--[[
	ObjectiveConfig: the pool the three objectives of an expedition are drawn from.
	------------------------------------------------------------
	ModuleScript in ReplicatedStorage (the game). ObjectiveService (server) draws them, counts them and publishes them;
	the briefing board, the headquarters menu and the HUD show them.

	TO ADD ONE: a line in POOL. Something then has to call ObjectiveService.advance(event, ...):
	  event    what completes it (ObjectiveService.advance("photo", player, "Brute") -> event "photo", target "Brute")
	  need     how many times (1 if left out)
	  level    1 easy, 2 medium, 3 hard. Every draw has at least one easy one and at most one hard one
	  group    no two from the same group in one expedition
	  prop     ExpeditionProps puts this in the rooms (PROPS there), `need` of them
	  from     the first room the thing it needs can turn up in
]]

local ObjectiveConfig = {}

--// CONFIG ------------------------------------------------------
ObjectiveConfig.COUNT = 3
ObjectiveConfig.REWARD = { 350, 650, 1100 } -- FUNDS for each player who gets out, by level (x the difficulty's rewards)
ObjectiveConfig.LEVELS = { "ROUTINE", "HAZARDOUS", "EXTREME" }

ObjectiveConfig.POOL = {
	{ id = "photo_brute", event = "photo", target = "Brute", level = 2, group = "brute", from = 3, icon = { 3, 0 }, name = "DOCUMENT THE BRUTE", desc = "Photograph the Brute with a camera.", goal = "One clear photograph, within 60 studs" },
	{ id = "photo_dormeur", event = "photo", target = "Dormeur", level = 2, group = "photo", from = 8, icon = { 3, 0 }, name = "DOCUMENT LE DORMEUR", desc = "Wake what sleeps in the bone walls, and photograph it.", goal = "One clear photograph while it's out" },
	{ id = "photo_host", event = "photo", target = "TheHost", level = 3, group = "photo", from = 8, icon = { 3, 0 }, name = "DOCUMENT THE HOST", desc = "Find the Host in its room and photograph it.", goal = "One clear photograph, within 60 studs" },
	{ id = "photo_fright", event = "photo", target = "Fright", level = 3, group = "photo", from = 21, icon = { 3, 0 }, name = "DOCUMENT THE FRIGHT", desc = "It hangs from the ceilings past room 20. Look up.", goal = "One clear photograph, within 60 studs" },
	{ id = "photo_ritual", event = "photo", target = "Ritual", level = 1, group = "ritual", prop = "Ritual", from = 5, icon = { 3, 0 }, name = "EVIDENCE OF A RITUAL", desc = "Somebody has been lighting candles down there. Photograph the circle.", goal = "One photograph of the circle" },
	{ id = "ruby", event = "loot", target = "ruby", level = 1, prop = "Ruby", from = 5, icon = { 7, 3 }, name = "RECOVER THE CARDINAL'S RUBY", desc = "A great ruby on a gold stand. Pick it up. Carry it out and it's worth far more.", goal = "Pick up the ruby" },
	{ id = "relic", event = "loot", target = "relic", level = 2, prop = "Relic", from = 14, icon = { 6, 3 }, name = "RECOVER THE RELIQUARY", desc = "A gold reliquary, hidden deeper than anyone should go.", goal = "Pick up the reliquary, past room 14" },
	{ id = "survive_brute", event = "survive", target = "Brute", level = 2, group = "brute", from = 3, icon = { 2, 1 }, name = "SURVIVE THE BRUTE", desc = "Be hunted by the Brute and outlast it. Hiding away from it doesn't count.", goal = "20 seconds hunted, on your feet when it gives up" },
	{ id = "documents", event = "documents", level = 1, prop = "Documents", need = 3, from = 3, icon = { 5, 3 }, name = "COLLECT THE CASE FILES", desc = "The last team's papers are scattered through the rooms.", goal = "Find 3 files" },
	{ id = "generator", event = "generator", level = 2, prop = "Generator", from = 8, icon = { 4, 3 }, name = "RESTORE THE POWER", desc = "Start the old generator. It's loud, and it takes a while to catch.", goal = "Start it and stay near it for 20 seconds" },
	{ id = "case", event = "case", level = 1, prop = "Case", from = 6, icon = { 4, 3 }, name = "FIND THE SURVEY CASE", desc = "A surveyor left a green instrument case behind.", goal = "Find the case" },
	{ id = "crate", event = "crate", level = 1, prop = "Crate", from = 6, icon = { 4, 3 }, name = "INVESTIGATE THE KNOCKING", desc = "Something is knocking inside a chained crate. Follow the sound.", goal = "Listen at the crate" },
	{ id = "depth", event = "depth", level = 2, need = 25, from = 1, icon = { 4, 0 }, name = "SURVEY THE DEEP ROOMS", desc = "Nobody has mapped this far in years.", goal = "Reach room 25" },
}

-- what a photograph is worth (FUNDS, once a run for each player and kind, paid if they get out) and where to find the thing:
-- the CollectionService tag on it
ObjectiveConfig.PHOTOS = {
	Brute = { name = "THE BRUTE", value = 260, tag = "Brute" },
	TheHost = { name = "THE HOST", value = 300, tag = "TheHost" },
	Dormeur = { name = "LE DORMEUR", value = 300, tag = "Dormeur" },
	Fright = { name = "THE FRIGHT", value = 340, tag = "Fright" },
	Cultist = { name = "A CULTIST", value = 320, tag = "Cultist" },
	Demon = { name = "THE DEMON", value = 420, tag = "Demon" },
	Mimic = { name = "THE MIMIC", value = 480, tag = "Mimic" },
	Sakasama = { name = "SAKASAMA", value = 520, tag = "Sakasama" },
	Ritual = { name = "A RITUAL CIRCLE", value = 90, tag = "RitualEvidence" },
}

-- surviving the Brute: it has to be hunting you, this close, for this long in all; hiding doesn't count
ObjectiveConfig.SURVIVE = { range = 75, seconds = 20 }
--// END CONFIG --------------------------------------------------

ObjectiveConfig.byId = {}
for _, def in ipairs(ObjectiveConfig.POOL) do
	ObjectiveConfig.byId[def.id] = def
end

-- three different objectives: at least one easy, at most one hard, never two of one group
function ObjectiveConfig.draw(rng)
	local bag = table.clone(ObjectiveConfig.POOL)
	for i = #bag, 2, -1 do
		local j = rng:NextInteger(1, i)
		bag[i], bag[j] = bag[j], bag[i]
	end
	local list, groups, hard = {}, {}, false
	local function take(def)
		if (def.group and groups[def.group]) or table.find(list, def) or (def.level == 3 and hard) then
			return
		end
		table.insert(list, def)
		hard = hard or def.level == 3
		if def.group then
			groups[def.group] = true
		end
	end
	for _, def in ipairs(bag) do -- (the easy one first)
		if def.level == 1 then
			take(def)
			break
		end
	end
	for _, def in ipairs(bag) do
		if #list >= ObjectiveConfig.COUNT then
			break
		end
		take(def)
	end
	table.sort(list, function(a, b)
		return a.level == b.level and a.id < b.id or a.level < b.level
	end)
	return list
end

-- self-check: a few hundred draws keep the rules
do
	local rng = Random.new(7)
	for _ = 1, 300 do
		local list = ObjectiveConfig.draw(rng)
		local seen, easy, hard = {}, 0, 0
		for _, d in ipairs(list) do
			assert(not seen[d.id] and not (d.group and seen[d.group]), "an objective came up twice")
			seen[d.id] = true
			if d.group then
				seen[d.group] = true
			end
			easy += d.level == 1 and 1 or 0
			hard += d.level == 3 and 1 or 0
		end
		assert(#list == ObjectiveConfig.COUNT and easy >= 1 and hard <= 1, "the mix of objectives")
	end
	for _, def in ipairs(ObjectiveConfig.POOL) do
		assert(def.event ~= "photo" or ObjectiveConfig.PHOTOS[def.target], "photo target of " .. def.id)
	end
end

return ObjectiveConfig
