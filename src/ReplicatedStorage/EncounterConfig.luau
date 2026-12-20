--[[
	EncounterConfig: every number and sound of the cave encounter (the Watcher, then the Demon), in one place.
	------------------------------------------------------------
	ModuleScript in ReplicatedStorage. Read by ServerScriptService > EncounterAI (which decides everything)
	and StarterPlayerScripts > WatcherClient / DemonClient (which show it).

	THE ENCOUNTER, in order:
	  Warning   an old man's cough right beside you, then a drone that lasts exactly DRONE seconds
	  Observe   the Watcher is in front of you. Stop, crouch, and don't move for OBSERVE seconds
	  (passed)  it folds back into the dark and that's it
	  Scare     someone moved or stood up: it goes for EVERYONE in the encounter (it never does damage)
	  Grace     the Demon gets up behind you and screams for exactly GRACE seconds. Run
	  Chase     it always comes, however far you got. Run at once and you only just make it
	  Kill      it caught someone: its own jumpscare, then they go down as usual
	  Leaving   it gives up and is dragged back into the dark
]]

local C = {}

--// CONFIG ------------------------------------------------------
-- Where: cave rooms only (Biomes.isCave), every EVERY rooms, from FIRST_ROOM on: 60, 70, 80, 90, 150, 160...
C.FIRST_ROOM = 60
C.EVERY = 10
C.TOGETHER = 1 -- players within this many rooms of whoever walked in are in it together

-- The Watcher (seconds)
C.COUGH = 2.6
C.DRONE = 1
C.OBSERVE = 2
C.SETTLE = 0.5 -- of those two seconds, how long you have to stop and get down before it judges you
C.MOVE_LIMIT = 1.1 -- studs: further than this from where you were when it started judging = you moved
C.SPEED_LIMIT = 2.2 -- studs a second: faster than this = you moved (a crouched step is 7)
C.WATCHER_DISTANCE = 6.5 -- studs in front of you it stands (its jumpscare is animated for exactly this)
C.WATCHER_SCARE = 1.34 -- how long its jumpscare lasts
C.WATCHER_HIT = 0.265 -- when it reaches your face (the scream in the sound is here too)
C.RELEASE = 1.1 -- after a pass: how long it takes to go

-- The Demon's head start for you
C.GRACE = 5
C.BEHIND = 24 -- studs behind the rearmost of you it gets up (measured along the tunnel)
C.BEHIND_MIN = 10 -- never closer than this
C.ADRENALINE = 1.5 -- your stamina is refilled when it appears and doesn't drain during the grace, or for this long after

-- The chase. How late you started running decides how long it lasts and how close it gets
C.SPRINT = 38 -- your sprint (SpinetinglerSprint SPRINT_SPEED)
C.FULL_HEADSTART = 110 -- studs gained during the grace that count as "ran at once"
C.CHASE_SHORT = 6.5 -- seconds it hunts someone who ran at once...
C.CHASE_LONG = 12 -- ...and someone who didn't move
C.LOSE_GAP = 7.5 -- studs behind you it is when it gives up, if you ran at once (close enough to touch)...
C.LOSE_GAP_LATE = 4 -- ...and if you didn't (nearer than CATCH: you have to do better than just run)
C.SPEED_MIN = 39.5 -- studs a second: always faster than your sprint
C.SPEED_LATE = 1 -- added to that for someone who hesitated
C.SPEED_MAX = 86 -- when you're far ahead it comes this fast to close the distance
C.ACCEL = 90 -- studs a second, per second
C.CATCH = 4.5 -- studs
C.HOLD = 0.35 -- seconds it's right on your heels before it gives up
C.CHASE_LIMIT = 24 -- seconds: whatever happens, it's over by then
C.PRESS = 17 -- studs: closer than this it reaches for you, blade up

-- The Demon's jumpscare (seconds from when it catches you; the pose, camera and sound all run on these)
C.KILL_DISTANCE = 6 -- studs in front of your eyes it starts (animated for exactly this)
C.KILL = { hit = 0.25, rear = 0.78, strike = 1.10, length = 1.55 }
C.LEAVING = 1.35
C.REST = 12 -- and at least this long before the next encounter (run past one while being hunted and it waits for you)

-- Sounds: { id, volume, speed }. 2 or louder counts as a jumpscare (SpinetinglerVolume turns those down more)
C.SOUNDS = {
	WatcherCough = { "rbxassetid://92240064427580", 1.5, 1 },
	CoughLayer = { "rbxassetid://9116461348", 1.3, 0.78 }, -- a recorded cough under ours (its first 2.4 s), slowed to an old man's
	WatcherDrone = { "rbxassetid://72584761764526", 1.1, 1 },
	WatcherAppear = { "rbxassetid://130813409560481", 1.8, 1 },
	WatcherBreath = { "rbxassetid://105212810270062", 1, 1 },
	WatcherSteam = { "rbxassetid://110284761272872", 0.5, 1 },
	WatcherScare = { "rbxassetid://86037300994655", 5, 1 },
	WatcherVanish = { "rbxassetid://127431663825787", 1.1, 1 },
	DemonAppear = { "rbxassetid://96279716006099", 1.8, 1 },
	DemonScream = { "rbxassetid://104020656751954", 4.6, 1 },
	DemonChase = { "rbxassetid://127978881131702", 1.6, 1 },
	DemonIdle = { "rbxassetid://76352449193391", 0.9, 1 },
	DemonStep1 = { "rbxassetid://86250083962173", 1.5, 1 },
	DemonStep2 = { "rbxassetid://137551415927357", 1.5, 1 },
	DemonStep3 = { "rbxassetid://79848927316086", 1.5, 1 },
	DemonSnarl = { "rbxassetid://135132095483666", 1.7, 1 },
	DemonVanish = { "rbxassetid://107579545064158", 1.5, 1 },
	DemonScare = { "rbxassetid://98340677236739", 5, 1 },
}
--// END CONFIG --------------------------------------------------

-- does an encounter wait in room `idx`? (the caller checks it's a cave)
function C.isEncounterRoom(idx)
	return idx >= C.FIRST_ROOM and idx % C.EVERY == 0
end

-- how late they were, 0 (ran at once) to 1 (never moved), from the gap when the chase starts
function C.hesitation(gap)
	return 1 - math.clamp((gap - C.BEHIND) / C.FULL_HEADSTART, 0, 1)
end

-- how long it hunts them, and how close behind it should be by the end. `speedMult` = the difficulty's (DifficultyConfig)
function C.chasePlan(gap, speedMult)
	local h = C.hesitation(gap)
	local long = (C.CHASE_SHORT + (C.CHASE_LONG - C.CHASE_SHORT) * h) * math.clamp(speedMult, 0.8, 1.1)
	return long, C.LOSE_GAP + (C.LOSE_GAP_LATE - C.LOSE_GAP) * h, C.SPEED_MIN + C.SPEED_LATE * h + math.max(0, speedMult - 1) * 4
end

-- the speed it wants: whatever brings it to `endGap` behind them by the time it gives up. Never slower than
-- `floor` (faster than a sprint), so it never lets up: stumble, and it has you
function C.chaseSpeed(gap, theirSpeed, left, endGap, floor)
	local want = theirSpeed + (gap - endGap) / math.max(left - C.HOLD, 0.5)
	return math.clamp(want, floor, C.SPEED_MAX)
end

assert(C.SPEED_MIN > C.SPRINT, "the Demon must be faster than a sprinting player")
assert(C.isEncounterRoom(60) and not C.isEncounterRoom(50) and not C.isEncounterRoom(61) and C.isEncounterRoom(150), "encounter rooms")
assert(C.hesitation(C.BEHIND) == 1 and C.hesitation(500) == 0, "hesitation")

return C
