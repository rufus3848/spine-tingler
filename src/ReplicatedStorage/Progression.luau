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

-- XP needed to get from `level` to the next one, steeper every level: XP_SCALE * level ^ 1.5
-- With 125: level 10 after ~14k XP in all, level 20 after ~84k, level 30 after ~236k: about 50 runs
-- that reach room 90 (a run to room 90 pays ~4,500 XP). Raise XP_SCALE to make levelling slower.
Progression.XP_SCALE = 125
Progression.XP_CURVE = 2 -- bump this whenever the curve changes: saves are re-levelled from their totalXP
function Progression.xpToNext(level)
	return math.floor(Progression.XP_SCALE * level ^ 1.5)
end

-- the level (and XP towards the next one) that `total` XP earned in all comes to on this curve
function Progression.levelFromTotal(total)
	local level, xp = 1, math.max(0, math.floor(total or 0))
	while xp >= Progression.xpToNext(level) do
		xp -= Progression.xpToNext(level)
		level += 1
	end
	return level, xp
end
assert(Progression.levelFromTotal(0) == 1 and Progression.levelFromTotal(Progression.xpToNext(1)) == 2, "levelFromTotal")

-- (Perks were replaced by modifications, and those by equipment: see ReplicatedStorage.EquipmentConfig.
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
		gear = {}, -- [id] = tier, or how many (EquipmentConfig)
		bring = {}, -- [id] = true: what comes along from the cabinets
		modsRefunded = 0, -- (new players have no modifications to pay back)
		modsMigrated = true, -- (new players have no perks to refund)
		xpCurve = Progression.XP_CURVE, -- (which XP curve `level` was worked out on)
	}
end

return Progression
