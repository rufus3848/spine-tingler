--[[
	SPINETINGLER - Progression (levels, XP and perks: the shared settings)
	------------------------------------------------------------
	SETUP: ModuleScript named "Progression" in ReplicatedStorage, in BOTH places
	(the menu place and the game). Keep the two copies identical.

	XP is only paid out when you die, for the furthest room you reached that run.
	Every room is worth a little more than the one before it.
]]

local Progression = {}

Progression.DATASTORE = "SpinetinglerProfiles_v1" -- changing this starts everyone from scratch

-- XP for reaching room `room` (summed over every room you got through)
function Progression.xpForRoom(room)
	return 5 + room
end

-- XP paid on death when the deepest room you reached that run was `best`
function Progression.xpForRun(best)
	local total = 0
	for r = 1, math.max(0, math.floor(best)) do
		total += Progression.xpForRoom(r)
	end
	return total
end

-- XP needed to get from `level` to the next one: steep, and steeper every level
-- (500, 1414, 2598, 4000, 5590 ... 15811 at level 10)
function Progression.xpToNext(level)
	return math.floor(500 * level ^ 1.5)
end

Progression.PERK_POINTS_PER_LEVEL = 1

-- how many perks can be equipped at once
function Progression.slotsForLevel(level)
	return math.min(4, 1 + math.floor(level / 5))
end

--// PERKS ---------------------------------------------------------
-- To add a perk: add an entry here (both copies), then give it an effect in the
-- game's SpinetinglerPerks script (EFFECTS table, same id).
--   id      saved in player data: never rename one that players already own
--   unlock  level needed to buy it
--   cost    perk points
Progression.PERKS = {
	{ id = "thick_skin", name = "Thick Skin", icon = "🛡", description = "+20 max health.", unlock = 2, cost = 1 },
	{ id = "second_wind", name = "Second Wind", icon = "❤", description = "Your health comes back twice as fast.", unlock = 4, cost = 1 },
	{ id = "iron_will", name = "Iron Will", icon = "✊", description = "Take 15% less damage from the things down there.", unlock = 6, cost = 2 },
}

Progression.byId = {}
for _, perk in ipairs(Progression.PERKS) do
	Progression.byId[perk.id] = perk
end

-- a brand new player's saved data
function Progression.defaultData()
	return {
		v = 1,
		level = 1,
		xp = 0, -- towards the next level
		totalXP = 0,
		best = 0, -- deepest room ever reached
		runs = 0,
		perkPoints = 0,
		owned = {}, -- [perkId] = true
		equipped = {}, -- { perkId, ... }
	}
end

return Progression
