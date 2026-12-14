--[[
	SPINETINGLER - Modifications (the shared settings)
	------------------------------------------------------------
	ModuleScript named "ModificationConfig" in ReplicatedStorage, in BOTH places (the lobby and the
	game). Keep the two copies identical. Every number of the modification system lives here.

	Modifications replaced the old perks. There are five paths: CHEST, HEAD, RIGHT ARM (offence),
	LEFT ARM (defence) and LEGS. Each has three tiers, bought in order in the lobby's modification
	terminal with FUNDS (the money from selling ore) once you are a high enough level. Buying is
	permanent and saved (PlayerProfile: data.mods).

	You take TWO paths into a run (data.loadout). An equipped path gives you every tier you own of it
	(owning Legs tier 3 = sliding + boosting with two charges). The first equipped path's active
	ability is on ability slot 1 (Q by default), the second's on slot 2 (R). Passive tiers just work.

	Who uses it:
	  lobby: ModificationServer (buying, loadout, keybinds), ModTerminalClient (the terminal),
	         LobbyMenuClient (settings: ability keys)
	  game:  ModService (abilities, cooldowns, healing, blocks, fire, tracker, noise),
	         ModClient (keys, HUD, tracker display, effects), SpinetinglerSprint (stamina, slide,
	         oxygen, boost), SpinetinglerAxe + TombGenerator (strike speed), BruteAI (noise, fire)
	  both:  PlayerProfile (saves it)
]]

local ModificationConfig = {}

-- Price and level needed for each tier: the same for every path
ModificationConfig.TIERS = {
	{ cost = 1000, level = 10 },
	{ cost = 10000, level = 20 },
	{ cost = 50000, level = 30 },
}

ModificationConfig.MAX_EQUIPPED = 2 -- paths you can take into one run

-- Ability keys: the defaults, and keys that can't be chosen because the game already uses them
ModificationConfig.DEFAULT_KEYS = { "Q", "R" }
ModificationConfig.RESERVED_KEYS = {
	W = true, A = true, S = true, D = true, Space = true, LeftShift = true, RightShift = true,
	C = true, LeftControl = true, RightControl = true, E = true, F = true, B = true, J = true,
	P = true, M = true, Tab = true, Escape = true, Backspace = true, Return = true, Slash = true,
	Backquote = true, One = true, Two = true, Three = true, Four = true, Five = true, Six = true,
	Seven = true, Eight = true, Nine = true, Zero = true, Unknown = true,
}

--// THE PATHS ------------------------------------------------------------------
-- kind: "passive" (always on while equipped) or "active" (on an ability key, with a recharge)
-- The numbers each tier's effect uses sit next to it.
ModificationConfig.PATHS = {
	{
		id = "chest",
		section = "CHEST",
		name = "RESPIRATORY RIG",
		blurb = "Stamina, endurance and oxygen.",
		tiers = {
			{
				name = "ENHANCED STAMINA",
				kind = "passive",
				desc = "A pressurised lung-assist harness under the ribs.",
				pros = { "+20 maximum stamina (stacks with the Scout's bonus)" },
				cons = {},
				staminaBonus = 20,
			},
			{
				name = "OXYGEN TANK",
				kind = "active",
				desc = "A shoulder-mounted tank floods your lungs on demand.",
				pros = { "Refills your stamina completely", "Keeps Enhanced Stamina" },
				cons = { "Loud hiss when it vents" },
				cooldown = 120,
			},
			{
				name = "ADVANCED OXYGEN TANK",
				kind = "active",
				desc = "A twin-cell tank with a faster recharge pump.",
				pros = { "Refills your stamina completely", "Recharges twice as fast" },
				cons = { "Loud hiss when it vents" },
				cooldown = 60,
			},
		},
	},
	{
		id = "head",
		section = "HEAD",
		name = "SENSOR ARRAY",
		blurb = "Awareness: ore and what's hunting you.",
		tiers = {
			{
				name = "ENHANCED ORE VISION",
				kind = "passive",
				desc = "A tuned optic that picks out mineral seams in the dark.",
				pros = { "Ore deposits glow a little brighter" },
				cons = {},
				oreGlow = { range = 10, brightness = 1.1 },
			},
			{
				name = "CREATURE TRACKER",
				kind = "active",
				desc = "An acoustic pulse maps every creature within about two rooms.",
				pros = { "Shows the direction and distance of nearby creatures", "Keeps Ore Vision" },
				cons = { "The pulse is LOUD: creatures that hear it come for you" },
				cooldown = 45,
				range = 150, -- studs (a room is about 90)
				duration = 10, -- seconds the display stays live
				noise = 110, -- studs creatures can hear the pulse from
			},
			{
				name = "ADVANCED CREATURE TRACKER",
				kind = "active",
				desc = "A shielded emitter: a further, quieter pulse.",
				pros = { "Slightly further range", "Much quieter pulse", "Updates faster" },
				cons = { "Creatures close by can still hear it" },
				cooldown = 40,
				range = 180,
				duration = 12,
				noise = 45,
			},
		},
	},
	{
		id = "armR",
		section = "ARMS",
		side = "RIGHT ARM  /  OFFENCE",
		name = "STRIKER ASSEMBLY",
		blurb = "Offence: faster blows and fire.",
		tiers = {
			{
				name = "IMPROVED STRIKE",
				kind = "passive",
				desc = "Servo-assisted tendons drive the axe arm.",
				pros = { "Swing the axe 35% faster" },
				cons = {},
				strikeSpeed = 1.35,
			},
			{
				name = "MOLOTOV",
				kind = "active",
				desc = "Throws an incendiary canister that skips off walls and floors.",
				pros = { "Fire blocks a creature's path for 1 second", "Keeps Improved Strike" },
				cons = { "Short burn", "Takes practice to land" },
				cooldown = 60,
				fire = 1,
				radius = 7,
			},
			{
				name = "INCENDIARY GRENADE",
				kind = "active",
				desc = "A thermite charge with a far longer burn.",
				pros = { "Fire blocks a creature's path for 3 seconds", "Brighter, louder burn" },
				cons = { "Same recharge as the Molotov" },
				cooldown = 60,
				fire = 3,
				radius = 8,
			},
		},
	},
	{
		id = "armL",
		section = "ARMS",
		side = "LEFT ARM  /  DEFENCE",
		name = "BULWARK ASSEMBLY",
		blurb = "Defence: blocking and healing.",
		tiers = {
			{
				name = "DEFENSIVE BLOCKS",
				kind = "passive",
				desc = "A reactive plate on the forearm takes the hit for you.",
				pros = { "Two blocks per run: each one stops a whole blow" },
				cons = { "Doesn't stop the Demon, Dig or the Host" },
				blocks = 2,
			},
			{
				name = "SELF HEALING",
				kind = "active",
				desc = "Injects a coagulant and stimulant mix.",
				pros = { "Heals 10 health a second for 5 seconds (50 total)", "Keeps Defensive Blocks" },
				cons = { "Stops if you go down" },
				cooldown = 90,
				rate = 10,
				duration = 5,
				cap = 50,
			},
			{
				name = "AREA HEALING",
				kind = "active",
				desc = "Vents the mix as a mist that heals everyone close by.",
				pros = { "Heals you and teammates nearby 15 a second for 5 seconds (75 each)" },
				cons = { "Teammates must stay close", "Longer recharge" },
				cooldown = 120,
				rate = 15,
				duration = 5,
				cap = 75,
				radius = 16,
			},
		},
	},
	{
		id = "legs",
		section = "LEGS",
		name = "LOCOMOTION FRAME",
		blurb = "Mobility: sliding and boosting.",
		tiers = {
			{
				name = "SLIDING",
				kind = "passive",
				desc = "Knee and hip actuators let you drop into a slide at full sprint.",
				pros = { "Unlocks the slide (C while sprinting)" },
				cons = {},
			},
			{
				name = "BOOST",
				kind = "active",
				desc = "A charge in the thigh struts launches you forward through the air.",
				pros = { "Faster than a slide", "Land holding C to slide on with the speed" },
				cons = { "One charge", "Needs good timing" },
				cooldown = 60,
				charges = 1,
				speed = 70, -- studs a second forward
				lift = 26, -- studs a second upward
			},
			{
				name = "ADVANCED BOOST",
				kind = "active",
				desc = "Twin charge cells and a faster recharge.",
				pros = { "Two charges", "Each recharges in 30 seconds" },
				cons = {},
				cooldown = 30,
				charges = 2,
				speed = 70,
				lift = 26,
			},
		},
	},
}

ModificationConfig.byId = {}
for i, p in ipairs(ModificationConfig.PATHS) do
	p.order = i
	ModificationConfig.byId[p.id] = p
end

-- The tier of path `id` this player gets in a run: 0 unless it is equipped (attribute set by ModService)
function ModificationConfig.equippedTier(plr, id)
	local t = plr:GetAttribute("Mod_" .. id)
	return typeof(t) == "number" and t or 0
end

-- The ability a path gives at `tier`: the highest active tier you own, or nil if it's all passive
function ModificationConfig.activeTier(id, tier)
	local p = ModificationConfig.byId[id]
	if not p then
		return nil
	end
	for t = math.min(tier, 3), 1, -1 do
		if p.tiers[t].kind == "active" then
			return p.tiers[t], t
		end
	end
	return nil
end

-- Can a player with `level`, `money` and `owned` tier of path `id` buy the next one?
-- Returns ok, message (the message says exactly what's missing)
function ModificationConfig.canBuy(id, owned, level, money)
	local p = ModificationConfig.byId[id]
	if not p then
		return false, "Unknown modification"
	end
	local nextTier = (owned or 0) + 1
	if nextTier > 3 then
		return false, "Fully upgraded"
	end
	local req = ModificationConfig.TIERS[nextTier]
	if level < req.level then
		return false, ("Locked: reach level %d"):format(req.level)
	elseif money < req.cost then
		return false, ("Not enough funds: £%d more needed"):format(req.cost - money)
	end
	return true, nil
end

-- Is `name` (a KeyCode name) a key abilities may use?
function ModificationConfig.validKey(name)
	if typeof(name) ~= "string" or ModificationConfig.RESERVED_KEYS[name] then
		return false
	end
	local ok, key = pcall(function()
		return Enum.KeyCode[name]
	end)
	return ok and key ~= nil and key.Value >= 8 and key.Value <= 340 -- (keyboard keys only)
end

-- self-check
do
	assert(#ModificationConfig.TIERS == 3 and ModificationConfig.TIERS[3].level == 30, "tier table")
	for _, p in ipairs(ModificationConfig.PATHS) do
		assert(#p.tiers == 3, p.id .. " needs 3 tiers")
		for _, t in ipairs(p.tiers) do
			assert(t.kind ~= "active" or (t.cooldown and t.cooldown > 0), p.id .. ": an active tier needs a cooldown")
		end
	end
	assert(ModificationConfig.canBuy("legs", 0, 10, 1000) == true, "canBuy: tier 1 at level 10")
	assert(ModificationConfig.canBuy("legs", 0, 9, 99999) == false, "canBuy: level gate")
	assert(ModificationConfig.canBuy("legs", 1, 30, 9999) == false, "canBuy: funds gate")
	assert(ModificationConfig.canBuy("legs", 3, 99, 1e9) == false, "canBuy: maxed")
	assert(ModificationConfig.activeTier("legs", 1) == nil and select(2, ModificationConfig.activeTier("legs", 3)) == 3, "activeTier")
	assert(ModificationConfig.validKey("Q") and ModificationConfig.validKey("R") and not ModificationConfig.validKey("W"), "validKey")
end

return ModificationConfig
