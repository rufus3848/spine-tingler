--[[
	SPINETINGLER - Progression (levels and XP: the shared settings)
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

-- (Perks were replaced by modifications: see ReplicatedStorage.ModificationConfig.
-- Old saves keep their perkPoints/owned/equipped fields untouched; nothing reads them now.)

-- a brand new player's saved data
function Progression.defaultData()
	return {
		v = 1,
		level = 1,
		xp = 0, -- towards the next level
		totalXP = 0,
		best = 0, -- deepest room ever reached
		runs = 0,
		mods = {}, -- [pathId] = highest tier owned (ModificationConfig)
		loadout = {}, -- { pathId, pathId }: what you take into a run (ability slot 1, slot 2)
		keys = { "Q", "R" }, -- ability slot keys (KeyCode names)
		modsMigrated = true, -- (new players have no perks to refund)
	}
end

return Progression
