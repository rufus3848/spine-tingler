--[[
	AsperConfig: every number, sound and line of ASPER, THE WATCHER OF THE DEEP CATACOMBS (Layer 2), in one place.
	------------------------------------------------------------
	ModuleScript in ReplicatedStorage. Read by AsperStalk + AsperAI (server) and AsperClient + AsperVisions (your screen).
	How it escalates, and nothing skips a step:
	  WATCHED   only your own observers, now and then             > enough sightings (STALK)
	  HAUNTED   Asper exists for you. He comes near: visions       > five of them (VISION.MAX)
	  INSANE    slower, and your eyes can't be trusted any more
	  ENRAGED   for everybody at once: everyone insane, or all five faces awake. Now he hunts.
]]

local AsperConfig = {}

--// THE THREE RULES (AsperStalk) -----------------------------------
-- how many sightings of your own observer bring Asper. They're separate on purpose: none writes to another's counter
AsperConfig.STALK = {
	SOLO = 8, -- nobody else has set foot in Layer 2 this run
	SEPARATED = 3, -- there are others, and you're not with them
	GROUP_LEFT = 2, -- after GROUP_TIME together: everybody in the group is this many away, whatever they had
	GROUP_TIME = 300, -- seconds together, without a break
	GROUP_RANGE = 45, -- studs: this near a teammate is "together" (A near B near C: all three are)
	GRACE = 6, -- seconds apart before it counts as apart
}

--// THE OBSERVERS ---------------------------------------------------
AsperConfig.OBSERVER = {
	FIRST = { 22, 42 }, -- seconds after you arrive
	GAP = { 26, 62 }, -- between one sighting and the next chance of one
	SOLO_GAP = { 20, 48 }, -- (alone you need eight)
	MISS_GAP = { 5, 12 }, -- it was there and you never looked
	FACE_FASTER = 0.09, -- every awake face takes this share off the gaps
	WINDOW = 26, -- seconds it has to find a good place and be noticed
	SEEN_TIME = 0.28, -- seconds it has to be plainly on your screen to count
	RANGE = 40, -- studs: further than this isn't a sighting (past it the dark hides them: DeepConfig.AIR, TORCH)
	APPROACH = 13, -- studs: come this near and it's gone
	AHEAD = 0.7, -- how often it comes up somewhere in front of you...
	SOLO_AHEAD = 0.92, -- ...and when you're on your own
	CALM_SPEED = 15, -- studs a second: faster than this you're running (walking is 12), and none comes out: you'd never see it
	CALM_TIME = 0.7, -- seconds you have to have been standing or walking first
	FADE = 1.3, -- seconds it takes to come up out of the dark when that happens before your eyes
	SIZE = 1.5, -- how big they are (1 = about 3 studs, 1.5 = 4.6; you are 5.3). The rig in CreatureRigs is scaled to match: its RigScale
	CALLS = { 1.2, 3.5 }, -- seconds one stands there unnoticed before it clears its throat
	WHISPER = 0.8, -- how often it says something
	STIR = { 30, 85 }, -- between the small sounds of one you never see
	KINDS = { End = 4, Distant = 4, Corner = 4, Cower = 3, Wedge = 2, Peek = 5, Behind = 5 }, -- how often each (never the same twice running)
	HOLD = { End = { 1.6, 4 }, Distant = { 2.2, 5 }, Corner = { 0.35, 0.8 }, Cower = { 0.9, 2.2 }, Wedge = { 1.2, 2.6 }, Peek = { 1.4, 3.2 }, Behind = { 1.2, 3 } }, -- seconds it stays once seen
}

--// THE NOTE ----------------------------------------------------------------
-- a scrap of paper somebody left, lying where one of them stood. Rare: a find, not a pick-up
AsperConfig.NOTE = {
	CHANCE = 0.09, -- per sighting
	FROM = 3, -- never before anybody's third sighting
	GAP = 240, -- seconds between two of them
	MOST = 2, -- in one run
	AFTER = 9, -- seconds after the sighting (whatever stood there has gone by then)
	REACH = 9, -- studs
}

--// THE FIRST TIME ------------------------------------------------------
AsperConfig.MANIFEST = { LENGTH = 15, LOOK_DOWN = 1.7, EMERGE = 9.3 } -- seconds: all of it / your eyes on the floor / when he unfolds
AsperConfig.THOUGHTS = {
	"Someone is here with me.", "I am being watched... and I am scared.", "This was a bad idea.", "I never should've come here.",
	"I know someone is watching me.", "My body is sinking.", "I will not make it out of here.",
}

--// VISIONS -----------------------------------------------------------
AsperConfig.VISION = {
	MAX = 5, -- never more for one player
	RANGE = 40, -- studs: he has to be this near...
	BLIND_RANGE = 20, -- ...or this near with rock in between
	FIRST = { 14, 28 }, -- seconds after he first shows himself
	GAP = { 34, 70 }, -- between two of them
	CHANCE = 0.12, -- a second, while he is near enough and the gap is over
	POSE = 3, -- seconds he stands in front of you first
	LENGTH = { 4.5, 5.5, 6.5, 8, 10 }, -- the first to the fifth
	-- which visions can be the first, second... (never the same one twice for one player)
	TIERS = {
		{ "Silhouette", "Movement", "Voice", "Steps" }, { "Teammate", "Hanging", "WrongWalls", "Silhouette", "Steps" }, { "Stretch", "Taken", "Teammate", "WrongWalls", "Gutter" },
		{ "Taken", "Stretch", "Hall", "Hanging", "Gutter" }, { "Hall", "Taken", "Stretch", "Gutter" },
	},
	POSES = { "PoseStill", "PoseNeck", "PoseLimbs", "PoseFold", "PoseTwist", "PoseShrink" },
	BACK_TO_YOU = { PoseFold = true }, -- (he bends over backwards until his face is looking at you, upside down)
}
AsperConfig.MAD_SPEED = 0.8 -- insane: this share of your speed (SpinetinglerSprint)

--// HOW HE GETS ABOUT ---------------------------------------------------
AsperConfig.SPEED = { Walk = 7, Slow = 3.4, Near = 3, Crawl = 9, Climb = 8, Ceiling = 7, CrawlFast = 34, Follow = 16, Lunge = 62 }
AsperConfig.STRIDE = { Walk = 4.2, Slow = 2.6, Near = 1.6, Crawl = 3.2, CrawlFast = 7.4, Climb = 3.4, Ceiling = 3.0, Follow = 3.4 } -- studs a cycle of each clip covers
AsperConfig.PERCEIVE = 150 -- studs: further than this your screen isn't told about him

--// ENRAGED ------------------------------------------------------------
AsperConfig.RAGE = {
	GRACE = 14, -- seconds from the roar to his first move
	REST = { 24, 44 }, -- seconds he only stalks after somebody got away
	KILL_REST = { 26, 40 }, -- ...and after he has killed
	REVIVED = 15, -- seconds he leaves alone somebody who was just picked up
	SPOT = 0.45, -- how squarely you have to face him to have noticed him (1 = dead centre)
	FOLLOW = { 6.5, 34 }, -- studs behind you / the most seconds he keeps it up
	REVEAL_AT = 12, -- studs: how near he is when he shows himself
	WINDOW = 2, -- seconds you get
	ESCAPE = 28, -- studs away from him by then: he lets go of it
	LUNGE = 0.9, -- seconds the rush may last. Not there by then: you're away
	GRAB = 4.6, -- studs
}
-- your eyes in the grabs, in HIS space (studs): from > to, moving over these seconds. The clips are animated for exactly these numbers
AsperConfig.GRAB = { clip = "Grab", length = 2.4, hit = 2.1, from = Vector3.new(0, 4.9, -3.2), to = Vector3.new(0, 4.75, -2.1), move = { 0.25, 0.8 } }
AsperConfig.DEAD_END = { clip = "DeadEnd", length = 7.9, hit = 7.6, from = Vector3.new(0, 4.9, -3.2), to = Vector3.new(0, 5.32, -1.85), move = { 0.5, 3.2 } }

--// SOUND ---------------------------------------------------------------
-- Real recordings only (Pro Sound Effects, licensed through Roblox): people breathing and whispering, joints, palms, skin, stone. Nothing
-- made by a computer: the owner's rule (23 Dec 2026). Played by DeepSound. A take is { id, level, slowest, fastest }, or several played
-- together, each `at` its own second. Where each recording starts and how loud it is: DeepTakes (measure a new one before adding it).
local function one(level, slow, fast, ids)
	local out = {}
	for i, id in ids do
		out[i] = { id, level, slow, fast }
	end
	return out
end
AsperConfig.SOUNDS = {
	-- whispers with no words you can make out: the last ones have the echo of a room you aren't in
	Notice = one(0.6, 0.86, 0.96, { 9113812589, 9113812773 }), -- a man clears his throat, close by (Pro Sound Effects)
	Whisper = one(0.36, 0.78, 0.98, { 9126213995, 9126213744, 9126213993, 9126214321, 9126213992, 9126214304, 9126213984, 9114228524, 9126214616, 9126214611, 9126214610, 9114228525 }),
	-- HIM: slow, wet, too deep a chest for how thin he is
	Breath = one(0.34, 0.55, 0.7, { 9114554782, 9114555214, 9120659004, 9120658787, 9114554949, 9114556036, 9114555699 }),
	Bones = one(0.4, 0.68, 0.9, { 9113546532, 9113540587, 9113547606, 9113538757, 9113547596, 9113540932, 9113540935, 9119560180, 9119558965 }),
	Slap = one(0.26, 0.62, 0.82, { 9120085853, 9113532901, 9113534543, 9113531800 }), -- a bare palm set down on stone
	Scrape = one(0.24, 0.6, 0.82, { 9118747222, 9118746991, 9118656216, 9118655385, 9125873702 }), -- skin and nail dragged along it
	Throat = one(0.2, 0.55, 0.7, { 9120441684, 9120442051, 9125583637, 9120005523 }), -- something catching in there
	Voice = one(0.26, 0.82, 0.94, { 9126165262, 9126166220, 9126166225, 9126165595, 9126166224 }), -- a man calling, too far down a tunnel to make out
	-- THE OBSERVERS: small, dry, stone against stone
	Mask = one(0.16, 0.95, 1.25, { 9125874628, 9125873702, 9119071703, 9125876389 }),
	Skitter = one(0.2, 0.95, 1.25, { 9117267146, 9117268552, 9117270219, 9117266497 }),
	-- THE MOMENTS
	Reveal = { { { 9114029789, 2.2, 0.5 }, { 9119560180, 1.8, 0.75 }, { 9125392439, 1.9, 0.6 }, { 9125874341, 0.5, 0.6, at = 0.12 }, { 9114554782, 0.5, 0.45, at = 1.1 } } },
	Impact = { { { 9113470802, 3, 0.7 }, { 9125392940, 2.6, 0.55 }, { 9113540935, 2.2, 0.6 } } },
	Manifest = { { { 9113221411, 0.5, 0.55 }, { 9126214616, 0.2, 0.72, at = 1.6 }, { 9126214610, 0.24, 0.72, at = 4.4 }, { 9125873702, 0.34, 0.5, at = 6.2 }, { 9114228525, 0.28, 0.7, at = 6.8 }, { 9118655911, 0.4, 0.6, at = 7.6 }, { 9113547606, 0.7, 0.62, at = 9.3 }, { 9119560180, 0.6, 0.62, at = 10.2 }, { 9114554782, 0.55, 0.42, at = 10.9 } } },
	VisionIn = { { { 9114555214, 0.4, 0.5 }, { 9126214611, 0.22, 0.72, at = 0.5 }, { 9125876389, 0.3, 0.45, at = 0.2 } }, { { 9114554949, 0.4, 0.42 }, { 9126214610, 0.22, 0.75, at = 0.4 }, { 9125873702, 0.32, 0.45, at = 0.3 } } },
	VisionOut = { { { 9114556036, 0.32, 0.55 }, { 9126190364, 0.25, 0.85, at = 1.1 } }, { { 9114555699, 0.32, 0.55 }, { 9126190246, 0.25, 0.85, at = 1.2 } } },
	-- timed to the clip: lifted at 0.5, looks at 3.6 and 4.6, opens from 5, closes at 7.6
	DeadEnd = { { { 9113532901, 0.4, 0.6, at = 0.15 }, { 9118747222, 0.25, 0.55, at = 0.6 }, { 9114554782, 0.6, 0.42, at = 1.3 }, { 9113540935, 0.6, 0.7, at = 3.62 }, { 9113547596, 0.6, 0.65, at = 4.52 }, { 9120005523, 0.42, 0.7, at = 4.2 }, { 9120659004, 0.4, 0.55, at = 2.9 }, { 9119558969, 0.45, 0.8, at = 5 }, { 9114558319, 1.8, 0.45, at = 7.25 }, { 9113470802, 3, 0.7, at = 7.6 }, { 9125392940, 2.6, 0.55, at = 7.6 } } },
	Rage = { { { 9113221683, 1.8, 0.6 }, { 9118582680, 1.5, 0.6, at = 0.6 }, { 9114029889, 0.6, 0.34, at = 1.3 }, { 9125392745, 0.8, 0.5, at = 2.6 }, { 9120005523, 0.3, 0.45, at = 3 }, { 9113222322, 0.7, 0.45, at = 5 } } },
}
-- from how near and how far each carries (studs); not here = in your head
AsperConfig.REACH = {
	Notice = { 6, 70 }, Whisper = { 4, 56 }, Breath = { 4, 60 }, Bones = { 6, 70 }, Slap = { 4, 58 }, Scrape = { 5, 64 }, Throat = { 4, 50 }, Voice = { 7, 90 }, Mask = { 4, 44 }, Skitter = { 4, 52 }, Reveal = { 16, 160 },
}
-- near him: the air of a very long pipe, under everything
AsperConfig.LOOP = { 9112775414, 1, 0.82 }
-- WHILE A VISION IS ON: an old set left on in another room. Real television and shortwave recordings, thinned to a bad line and kept
-- under the breathing and the whispers. level = the first vision to the fifth; bursts = seconds between the crackles
AsperConfig.STATIC = {
	BED = { { take = { 9126097283, 1, 0.92 }, from = 1, to = 6.7 }, { take = { 9126097291, 1, 0.84 }, from = 1.6, to = 8.8 } },
	SIGNAL = { take = { 9119108923, 1, 0.7 }, share = 0.55 }, -- something almost being received, from the second vision on
	BURSTS = { { 9120424284, 0.5, 0.7, 0.9 }, { 9120424781, 0.5, 0.7, 0.9 }, { 9117060042, 0.4, 0.6, 0.8 }, { 9117059851, 0.4, 0.6, 0.8 } },
	LEVEL = { 0.07, 0.085, 0.105, 0.125, 0.15 },
	GAP = { 2.2, 6 },
	IN = 0.55, OUT = 0.8, -- how fast it comes and goes (higher = faster)
	THIN = { low = -26, mid = -2, high = -15 }, -- dB: a small old speaker
}
--// END CONFIG --------------------------------------------------------

return AsperConfig
