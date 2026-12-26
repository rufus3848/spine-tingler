--[[
	DifficultyConfig: the five difficulties and every number they change, in one place.
	------------------------------------------------------------
	ModuleScript in ReplicatedStorage (the game). Read by the server (monsters, revive, loot, ore)
	and by the clients (stamina, the staging street's DIFFICULTY tab). Change the numbers here,
	nothing else needs touching.

	HOW IT'S PICKED: the HOST (whoever started the lobby) picks it on the Paris street (the DIFFICULTY
	tab in StagingClient, through StagingService); everyone else sees the pick there and on the chalk
	board. Nobody picks = Normal. When the team is ready and the hole opens,
	ServerScriptService.DifficultyService locks it, and it can't change for the rest of the run.

	WHAT EVERY SCRIPT READS: ReplicatedStorage attribute "Difficulty" (the tier's id; not set = Normal).
	Use the helpers below (DifficultyConfig.mult("damage"), .chance(0.3), .speed(24) ...) rather than
	reading the table: they read the locked tier at the moment they're called, so nothing is ever
	applied twice (not on a respawn, not on a new room) and a value read before the lock is just Normal.

	THE MULTIPLIERS (1 = Normal):
	  spawn         how often monsters turn up: chances x this, waits / gaps / rooms underground / this
	  damage        every monster hit (a kill that's meant to kill still kills)
	  staminaMax    your stamina bar (after the Scout's x1.2 and the chest modification)
	  staminaRegen  how fast it comes back
	  staminaDrain  how fast sprinting drains it, and what a slide costs
	  speed         monster chase / hunt speeds (never pushed past SPEED_CAP: see below)
	  healing       health a revive gives back, and natural regeneration
	  resources     loot: stamina syringes, ore pieces (never below one: see below)
	  detection     how far monsters notice / see / sense you
	  rewards       what the run pays: XP on death, and the money the ore you deposit sells for (each
	                piece is worth more, making up for the fewer pieces: a run's ore money is x this overall)

	THE RAMP: every run starts easier than its tier and gets harder each time the team rides a lift and
	carries on (RAMP below, x the tier's own numbers; QuotaService counts the lifts: attribute "QuotaStreak").
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DifficultyConfig = {}

--// CONFIG ------------------------------------------------------
DifficultyConfig.DEFAULT = "Normal" -- the tier until the host picks one (and until it locks)

-- the tiers, easiest first. pips = the challenge indicator (out of 5).
DifficultyConfig.TIERS = {
	{
		id = "Story", name = "STORY", pips = 1,
		color = Color3.fromRGB(120, 138, 132), -- a cold grey-green
		blurb = "For the story. Slower, weaker monsters, more supplies, more stamina.",
		mult = { spawn = 0.65, damage = 0.65, staminaMax = 1.4, staminaRegen = 1.4, staminaDrain = 0.8, speed = 0.85, healing = 1.25, resources = 1.4, detection = 0.8, rewards = 0.75 },
	},
	{
		id = "Normal", name = "NORMAL", pips = 2,
		color = Color3.fromRGB(214, 206, 192), -- the UI's off-white
		blurb = "The catacombs as they were meant to be.",
		mult = { spawn = 1, damage = 1, staminaMax = 1, staminaRegen = 1, staminaDrain = 1, speed = 1, healing = 1, resources = 1, detection = 1, rewards = 1 },
	},
	{
		id = "Hard", name = "HARD", pips = 3,
		color = Color3.fromRGB(176, 112, 58), -- rust
		blurb = "They come more often, hit harder and hear you sooner.",
		mult = { spawn = 1.25, damage = 1.25, staminaMax = 0.9, staminaRegen = 0.9, staminaDrain = 1.08, speed = 1.08, healing = 0.9, resources = 0.85, detection = 1.15, rewards = 1.3 },
	},
	{
		id = "Nightmare", name = "NIGHTMARE", pips = 4,
		color = Color3.fromRGB(176, 28, 24), -- blood
		blurb = "Few supplies, short breath, and everything down here is faster than it should be.",
		mult = { spawn = 1.55, damage = 1.6, staminaMax = 0.8, staminaRegen = 0.75, staminaDrain = 1.16, speed = 1.17, healing = 0.75, resources = 0.7, detection = 1.3, rewards = 1.7 },
	},
	{
		id = "Hell", name = "HELL", pips = 5,
		color = Color3.fromRGB(236, 40, 30), -- bright crimson
		blurb = "Twice the damage. Almost nothing to find. Don't stop running.",
		mult = { spawn = 1.9, damage = 2.0, staminaMax = 0.7, staminaRegen = 0.6, staminaDrain = 1.25, speed = 1.3, healing = 0.6, resources = 0.55, detection = 1.5, rewards = 2.2 },
	},
}

-- THE RAMP: monsters start gentle and get a bit worse after every lift the team carries on from, on every tier.
-- start = x the tier's number before the first lift, step = added per lift, max = it stops getting worse here.
-- (Normal plays like its full self after the third lift, then goes past it.) Anything not listed never changes.
DifficultyConfig.RAMP = {
	spawn = { start = 0.7, step = 0.1, max = 1.4 },
	damage = { start = 0.75, step = 0.08, max = 1.3 },
	speed = { start = 0.92, step = 0.025, max = 1.1 },
	detection = { start = 0.85, step = 0.05, max = 1.25 },
}

-- floors and caps, so no tier becomes impossible
DifficultyConfig.MAX_CHANCE = 0.95 -- a spawn chance never goes above this (something always stays left to luck)
DifficultyConfig.SPEED_CAP = 38 -- studs/s (= the player's sprint): a monster is never sped up past a sprinting
-- player (one already faster than that by design keeps its own speed, it just isn't sped up further)
DifficultyConfig.MIN_SPRINT_SECONDS = 6 -- a full bar always lasts at least this long sprinting (from full)
DifficultyConfig.MIN_STAMINA_REGEN = 10 -- per second: the slowest stamina ever comes back
DifficultyConfig.MIN_STAMINA_MAX = 60 -- the smallest bar there can be
DifficultyConfig.MAX_REVIVE_HEALTH = 0.9 -- share of max health: a revive never gives back more than this
--// END CONFIG --------------------------------------------------

DifficultyConfig.byId = {}
DifficultyConfig.ORDER = {}
for i, t in ipairs(DifficultyConfig.TIERS) do
	t.index = i
	DifficultyConfig.byId[t.id] = t
	table.insert(DifficultyConfig.ORDER, t.id)
end

-- the tier now (the locked one, or Normal until then)
function DifficultyConfig.current()
	local id = ReplicatedStorage:GetAttribute("Difficulty")
	return DifficultyConfig.byId[id] or DifficultyConfig.byId[DifficultyConfig.DEFAULT]
end

function DifficultyConfig.get(id)
	return DifficultyConfig.byId[id]
end

-- how much of the ramp is on after `lifts` lifts (nil = this run, now): what the tier's number is multiplied by
function DifficultyConfig.ramp(key, lifts)
	local r = DifficultyConfig.RAMP[key]
	if not r then
		return 1
	end
	return math.min(r.start + r.step * (lifts or ReplicatedStorage:GetAttribute("QuotaStreak") or 0), r.max)
end

-- one multiplier of the tier now, with the ramp (1 if the key is unknown)
function DifficultyConfig.mult(key)
	return (DifficultyConfig.current().mult[key] or 1) * DifficultyConfig.ramp(key)
end

-- "  ■■■□□" style challenge indicator
function DifficultyConfig.pips(tier)
	local n = tier and tier.pips or 0
	return string.rep("■", n) .. string.rep("□", 5 - n)
end

--// HELPERS (for the monsters and loot) -------------------------
-- a spawn / appearance chance (0-1): more often on harder tiers
function DifficultyConfig.chance(p)
	local s = DifficultyConfig.mult("spawn")
	if p >= DifficultyConfig.MAX_CHANCE then
		return p
	end
	return math.clamp(p * s, 0, DifficultyConfig.MAX_CHANCE)
end

-- a wait / gap / cooldown before something turns up again (seconds): shorter on harder tiers
function DifficultyConfig.wait(seconds)
	return seconds / DifficultyConfig.mult("spawn")
end

-- a gap counted in rooms (whole rooms, at least 1): fewer on harder tiers
function DifficultyConfig.rooms(n)
	return math.max(1, math.floor(n / DifficultyConfig.mult("spawn") + 0.5))
end

-- how long a monster stays out, in rooms (whole rooms, at least 1): longer on harder tiers
function DifficultyConfig.stay(n)
	return math.max(1, math.floor(n * DifficultyConfig.mult("spawn") + 0.5))
end

-- one monster hit (health)
function DifficultyConfig.damage(amount)
	return amount * DifficultyConfig.mult("damage")
end

-- a monster's speed (studs/s); never sped up past SPEED_CAP
function DifficultyConfig.speed(base)
	local v = base * DifficultyConfig.mult("speed")
	if v > base then
		v = math.min(v, math.max(base, DifficultyConfig.SPEED_CAP))
	end
	return v
end

-- a range a monster notices you from (studs)
function DifficultyConfig.range(studs)
	return studs * DifficultyConfig.mult("detection")
end

-- health given back (any amount)
function DifficultyConfig.heal(amount)
	return amount * DifficultyConfig.mult("healing")
end

-- a loot chance (0-1)
function DifficultyConfig.lootChance(p)
	return math.clamp(p * DifficultyConfig.mult("resources"), 0, 1)
end

-- a number of items (whole, never below 1 if there was at least 1)
function DifficultyConfig.count(n)
	if n <= 0 then
		return 0
	end
	return math.max(1, math.floor(n * DifficultyConfig.mult("resources") + 0.5))
end

--// REWARDS ----------------------------------------------------
-- XP for a run (SpinetinglerProgress): whole XP, x rewards
function DifficultyConfig.xp(amount)
	return math.max(0, math.floor(amount * DifficultyConfig.mult("rewards") + 0.5))
end

-- what each deposited ore piece sells for, as a share of its normal price (OreSystem -> Economy).
-- Harder tiers give fewer pieces (resources), so each is worth rewards / resources: the run's ore
-- money comes out at x rewards overall.
function DifficultyConfig.oreValue()
	local m = DifficultyConfig.current().mult
	return (m.rewards or 1) / math.max(0.05, m.resources or 1)
end

-- the stamina numbers for this tier, from the class / modification ones (SpinetinglerSprint)
-- returns max, regen, drain, slideCost
function DifficultyConfig.stamina(max, regen, drain, slideCost)
	local m = DifficultyConfig.current().mult
	local newMax = math.max(math.min(max, DifficultyConfig.MIN_STAMINA_MAX), max * m.staminaMax)
	local newRegen = math.max(math.min(regen, DifficultyConfig.MIN_STAMINA_REGEN), regen * m.staminaRegen)
	local newDrain = math.min(drain * m.staminaDrain, math.max(drain, newMax / DifficultyConfig.MIN_SPRINT_SECONDS))
	return newMax, newRegen, newDrain, slideCost * m.staminaDrain
end

return DifficultyConfig
