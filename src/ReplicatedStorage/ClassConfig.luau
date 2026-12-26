--[[
	SPINETINGLER - Classes: who they are and every number they change (shared)
	------------------------------------------------------------
	ModuleScript in ReplicatedStorage, in BOTH places (lobby and game): copy this file into both.
	Read by:
	  lobby  ClassLobbyServer (who may pick what), LobbyMenuClient's CLASS screen (ClassUI)
	  game   ClassService (the server: medkits, Brawler's guard, Miner, Carpenter, avatars),
	         SpinetinglerSprint (Scout stamina), SpinetinglerExitMarker (Scout marker),
	         SpinetinglerFlashlight and BruteAI (the Priest's flash),
	         ClassHUD (the small indicator), ClassAvatar (the look of each class)

	The SERVER decides every player's class (the player's "Class" attribute, set only by the
	server). Clients only read it to draw things and to tune their own stamina bar.

	RULES
	- One player per class in a run (a lobby group). Changing class frees the old one; so does leaving.
	- Picks lock when the round starts. Anyone without one gets the first free class in ORDER;
	  if all six are taken (more than six players) they play as the SURVIVOR (no ability).
	- Everyone spawns with DEFAULT_MEDKITS medkits (the Medic with more). A revive needs one and
	  uses exactly one, only when it completes.

	TO ADD A CLASS: an entry in CLASSES (and its id in ORDER), a look in ClassAvatar.LOOKS, an icon in
	ClassUI.ICONS, and its effect wherever it acts (see the existing ones: search for its id).
]]

local ClassConfig = {}

--// CONFIG ------------------------------------------------------
ClassConfig.DEFAULT_MEDKITS = 1 -- every class (and the Survivor) spawns with this many
ClassConfig.ORDER = { "Medic", "Scout", "Brawler", "Miner", "Carpenter", "Priest" } -- menu order, and who gets a free class first
ClassConfig.FALLBACK = "Survivor" -- (not pickable: only when every class is already taken)

ClassConfig.CLASSES = {
	Medic = {
		name = "MEDIC",
		role = "FIELD MEDIC",
		blurb = "Patched up more friends than anyone down here. Carries the supplies.",
		color = Color3.fromRGB(170, 46, 40),
		abilities = { "Starts with 4 medkits (everyone else: 1)", "A revive uses 1 medkit, only when it completes" },
		medkits = 4,
	},
	Scout = {
		name = "SCOUT",
		role = "PATHFINDER",
		blurb = "Light on their feet. Always knows which way is out.",
		color = Color3.fromRGB(120, 132, 92),
		abilities = { "+20% max stamina and stamina recovery", "Sees the exit marker sooner and from further away" },
		staminaMax = 1.2, -- x the normal maximum (StaminaConfig.MAX_STAMINA)
		staminaRegen = 1.2, -- x the normal recovery per second (StaminaConfig.REGEN)
		exitLinger = 5, -- seconds in a room before the exit marker shows (everyone else: 10)
		exitRange = 1.5, -- x how far away the marker can still be seen
	},
	Brawler = {
		name = "BRAWLER",
		role = "BRUISER",
		blurb = "Padded, heavy and stubborn. Takes the hit nobody else could.",
		color = Color3.fromRGB(150, 104, 58),
		abilities = { "Survives ONE blow that would down them, once per run", "Not damage over time, not scripted kills" },
		guardHealth = 0.3, -- share of max health they keep when the guard saves them
		guardGrace = 1.0, -- seconds after the save when the rest of the same attack can't hurt them
		guardMinHit = 15, -- a single drop of at least this much health counts as a blow...
		guardDotGap = 1.0, -- ...or any drop with no other damage in the last this many seconds
		-- kills that are a whole scripted sequence (a cutscene / kill animation): the guard never stops these
		guardIgnores = { Demon = true, Host = true, Asper = true },
	},
	Miner = {
		name = "MINER",
		role = "PROSPECTOR",
		blurb = "Knows the seams. Gets more out of every deposit.",
		color = Color3.fromRGB(190, 150, 60),
		abilities = { "+50% ore pieces from mining (1 extra every 2)", "Only ore mining: nothing else" },
		oreBonus = 0.5, -- extra pieces per mined piece (0.5 = one bonus piece every second piece)
	},
	Carpenter = {
		name = "CARPENTER",
		role = "JOINER",
		blurb = "Has taken apart more barricades than they ever built.",
		color = Color3.fromRGB(132, 100, 70),
		abilities = { "Chops plank barricades in 2 blows instead of 3", "The axe still swings at the normal speed" },
		chopPower = 1.5, -- barricade hits each blow counts as (planks take 3: 1.5 clears them in 2)
	},
	Priest = {
		name = "PRIEST",
		role = "LIGHT BEARER",
		blurb = "Came down to bless the dead. Stayed for the living.",
		color = Color3.fromRGB(206, 190, 142),
		abilities = { "The only one who can FLASH the flashlight", "A flash in the Brute's face blinds it" },
		canFlash = true, -- (nobody else can: ClassConfig.canFlash. How often: EquipmentConfig.FLASH)
	},
	Survivor = {
		name = "SURVIVOR",
		role = "NO SPECIALITY",
		blurb = "Every class was taken.",
		color = Color3.fromRGB(110, 104, 98),
		abilities = { "No special ability" },
		hidden = true, -- (not shown in the lobby's class menu)
	},
}
--// END CONFIG --------------------------------------------------

function ClassConfig.get(id)
	return type(id) == "string" and ClassConfig.CLASSES[id] or nil
end

-- a class a player may pick in the lobby
function ClassConfig.pickable(id)
	local c = ClassConfig.get(id)
	return c ~= nil and not c.hidden
end

function ClassConfig.medkits(id)
	local c = ClassConfig.get(id)
	return c and c.medkits or ClassConfig.DEFAULT_MEDKITS
end

-- may this player flash their flashlight? (SpinetinglerFlashlight shows it, BruteAI on the server decides)
function ClassConfig.canFlash(plr)
	local c = ClassConfig.get(plr:GetAttribute("Class"))
	return c ~= nil and c.canFlash == true
end

-- (maximum stamina, recovery per second) for this class, from StaminaConfig's base values
function ClassConfig.stamina(id, baseMax, baseRegen)
	local c = ClassConfig.get(id)
	return baseMax * (c and c.staminaMax or 1), baseRegen * (c and c.staminaRegen or 1)
end

-- the first class in ORDER nobody in `taken` ([id] = true) holds, or the fallback
function ClassConfig.firstFree(taken)
	for _, id in ipairs(ClassConfig.ORDER) do
		if not taken[id] then
			return id
		end
	end
	return ClassConfig.FALLBACK
end

-- self-check
for _, id in ipairs(ClassConfig.ORDER) do
	assert(ClassConfig.CLASSES[id] and not ClassConfig.CLASSES[id].hidden, "ClassConfig.ORDER lists a class that isn't pickable: " .. id)
end
assert(ClassConfig.CLASSES[ClassConfig.FALLBACK], "ClassConfig.FALLBACK must be a class")

return ClassConfig
