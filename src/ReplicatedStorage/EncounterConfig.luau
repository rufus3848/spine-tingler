--[[
	EncounterConfig: every number and sound of the cave encounter (the Watcher, then the Demon), in one place.
	------------------------------------------------------------
	ModuleScript in ReplicatedStorage. Read by ServerScriptService > EncounterAI (which decides everything)
	and StarterPlayerScripts > WatcherClient / DemonClient (which show it).

	THE ENCOUNTER, in order:
	  Warning   a dying man's cough behind you, hidden in the noises of the cave, then a drone, cut dead
	  Observe   darkness. Then he is far down the tunnel, looking at you, for OBSERVE seconds. Every time the light
	            fails, he is closer. Stop, and don't move
	  (passed)  he's gone. Then something breathes out behind you
	  Scare     someone moved: one beat of nothing (SNAP), then he goes for EVERYONE in the encounter,
	            from wherever he was (it never does damage), and a moment of complete silence (HUSH)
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
C.COUGH = 2.1
C.COUGH_AT = Vector3.new(5, -0.3, 8) -- where the cough comes from: behind you, to one side or the other (the false alarms too)
C.DRONE = 0.5
C.OBSERVE = 4
C.SETTLE = 0.7 -- of those four seconds, how long you have to stop before it judges you
C.MOVE_LIMIT = 1.1 -- studs: further than this from where you were when it started judging = you moved
C.SPEED_LIMIT = 2.2 -- studs a second: faster than this = you moved (a crouched step is 7)
C.DARK = 0.25 -- how long it's pitch black and silent before he's there
-- Each time he comes in a run you get less warning: the drone cuts the cough off sooner and he judges sooner.
-- From COUGH + DRONE + SETTLE (3.3 s to stop) on his first appearance down to these by appearance RAMP_TO (and no lower)
-- (at the hardest: 0.5 + DRONE 0.5 + 0.7 = 1.7 s to stop)
C.COUGH_MIN = 0.5
C.SETTLE_MIN = 0.7 -- (must stay above DARK: he has to be there before anyone is judged)
C.RAMP_TO = 9 -- (there are 9 Watcher rooms in a run: only the last is at the hardest)
C.WATCHER_FAR = 30 -- studs down the tunnel he first stands (nearer if it bends before that)
C.CLOSER = { { 1.5, 1.95, 0.62 }, { 2.5, 2.85, 0.36 }, { 3.35, 3.55, 0 } } -- when the light fails (between these seconds) and how much of the distance is left after
C.WATCHER_DISTANCE = 6.5 -- studs: as close as he comes (and where his jumpscare starts: it's animated for exactly this)
C.SNAP = 0.3 -- the beat of nothing before he comes
C.WATCHER_SCARE = 1.34 -- how long its jumpscare lasts
C.WATCHER_HIT = 0.265 -- when it reaches your face (the scream in the sound is here too)
C.HUSH = 0.9 -- dead silence after it, before the Demon
C.RELEASE = 2.6 -- after a pass: he goes, and then the breath behind you
C.FADE = 5.5 -- and this long for your eyes, the light and the sound of the caves to ease back to normal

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

-- SOUNDS. Real recordings from Roblox's licensed libraries (Pro Sound Effects, APM), in layers that play together:
--   { id, volume, speed =, start = (seconds into the recording), length = (seconds, then cut dead), delay =,
--     looped = true, echo = true (with the cave's echo) }
-- The jumpscares are lined up so that every layer's loudest moment lands when it reaches your face (WATCHER_HIT,
-- KILL.hit, KILL.strike): change a `start` and it goes out of step.
C.LOUDNESS = 1 -- all of it, up or down (a limiter stops it crackling; the rest of the game has its own volume)
C.SOUNDS = {
	-- (the cough is only a little louder than the cave's own muttering, SpinetinglerAmbience: you have to be listening)
	WatcherCough = {
		{ 9116461801, 0.15, speed = 0.8, start = 0.3, length = 1.75, echo = true }, -- a man coughing his lungs up, slowed
		{ 9126167604, 0.05, speed = 0.72, start = 1.2, length = 1.5, echo = true }, -- wet, underneath it
		{ 9120659004, 0.6, speed = 0.85, delay = 1.5, length = 0.8 }, -- and the wheeze trying to get its air back
	},
	WatcherDrone = { -- everything sucked out of the room, then cut off
		{ 9126102694, 0.5, start = 1.2, length = 0.5 },
		{ 9112840575, 1.2, start = 2, length = 0.5 },
	},
	WatcherAppear = { { 9120575390, 1, speed = 0.9, echo = true } }, -- a bowed waterphone
	WatcherCloser = { -- the light fails
		{ 9119560180, 4, speed = 0.8 }, -- wet bones
		{ 9116271264, 0.9, speed = 0.9 }, -- the bulb
	},
	WatcherBreath = { { 9120659004, 7, speed = 0.75, looped = true } }, -- strained wheezing
	Dread = { { 9112840575, 1.1, start = 4, looped = true } }, -- an oppressive low presence
	Heart = { { 9126087850, 2, speed = 0.8 }, { 9126087850, 1.3, speed = 0.72, delay = 0.2 } },
	WatcherVanish = { { 9114039650, 4, start = 1.5, length = 1.8 }, { 9125442175, 1 } }, -- a voice, backwards
	WatcherBehind = { { 9114573457, 6, start = 3.4 } }, -- a long breath out, on your neck
	WatcherScare = { -- loudest at WATCHER_HIT (0.265)
		{ 9120769331, 1, start = 0.06, length = 1.3 }, -- a sonic boom
		{ 1841093255, 1.2, start = 0.17, length = 1.3 }, -- a film horror hit
		{ 9114038246, 1.5, start = 1, length = 1.3 }, -- a demon shrieking
		{ 9114397739, 1.1, start = 0.2, length = 1.3 }, -- a woman screaming
		{ 9125474863, 0.9, start = 0.35, length = 1.3 }, -- something that isn't either
	},
	DemonAppear = { { 9114224354, 1.4, echo = true }, { 9125484367, 1.3 }, { 9119560180, 5, speed = 0.7, delay = 0.2 } }, -- the ground breaking, and bones
	DemonScream = { -- the whole grace, 5 seconds, from the first instant: two screams, the second over the top of the first
		{ 9114038247, 1.7, start = 3.2, length = 3, echo = true },
		{ 9114037509, 2, start = 1.7, length = 3 }, -- (the harsh one: the pitch your brain can't ignore)
		{ 9114038148, 1.7, start = 1.6, delay = 2, length = 3, echo = true },
		{ 9114037936, 2, start = 4.4, delay = 2.4, length = 2.6 },
		{ 9113980507, 1.2, speed = 0.85, start = 1, length = 5 },
	},
	DemonChase = { -- roaring, pounding metal, and something low getting worse
		{ 9113980507, 3, speed = 0.8, looped = true },
		{ 9125783076, 10, speed = 1.15, start = 0.3, looped = true },
		{ 1843821151, 1.6, start = 6, looped = true },
	},
	DemonSnarl1 = { { 9125629454, 1.6, speed = 0.8, start = 0.2 } },
	DemonSnarl2 = { { 9116303194, 2, speed = 0.75 } },
	DemonSnarl3 = { { 9125475148, 1.6, speed = 0.8 } },
	DemonStep1 = { { 9125404320, 1.8, speed = 1.2, length = 0.4 } },
	DemonStep2 = { { 9125402735, 1.8, speed = 1.2, length = 0.4 } },
	DemonStep3 = { { 9125403433, 1.8, speed = 1.2, length = 0.4 } },
	DemonVanish = { { 9114039101, 4, start = 3.9, length = 1.7 }, { 9125442175, 1.4, speed = 0.8 } },
	DemonScare = { -- loudest at KILL.hit (0.25); the blade at KILL.strike (1.10)
		{ 9120769456, 1, start = 0.88, length = 1 },
		{ 1841093328, 1.2, start = 0.28, length = 1.5 },
		{ 9114038256, 1.5, start = 0.9, length = 1.14 },
		{ 9118314102, 1.3, start = 0.43, length = 1.14 }, -- a pig, through a machine
		{ 9114397912, 1.1, start = 0.5, length = 1.14 }, -- (you)
		{ 9116197520, 2.5, delay = 1.06 },
		{ 9125619646, 2.5, delay = 1.01 },
		{ 9125484367, 1.5, delay = 1, length = 0.6 },
	},
}
--// END CONFIG --------------------------------------------------

-- the cough and settle times for his `n`th appearance this run (1 = first), easing to the minimums by RAMP_TO
function C.watcherTiming(n)
	local k = math.clamp((n - 1) / (C.RAMP_TO - 1), 0, 1)
	return C.COUGH * (1 - k) + C.COUGH_MIN * k, C.SETTLE * (1 - k) + C.SETTLE_MIN * k -- (this form lands exactly on the minimums)
end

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
assert(C.CLOSER[#C.CLOSER][2] < C.OBSERVE and C.DARK < C.SETTLE, "he must be there before anyone is judged, and arrive in time")
do
	local c1, s1 = C.watcherTiming(1)
	local c9, s9 = C.watcherTiming(99)
	local c3, s3 = C.watcherTiming(3)
	assert(c1 == C.COUGH and s1 == C.SETTLE and c9 == C.COUGH_MIN and s9 == C.SETTLE_MIN and c3 < c1 and c3 > c9 and s3 <= s1 and s3 >= s9, "watcher ramp")
	assert(C.SETTLE_MIN > C.DARK and C.COUGH_MIN > 0, "he must be there before anyone is judged")
end
assert(C.hesitation(C.BEHIND) == 1 and C.hesitation(500) == 0, "hesitation")

return C
