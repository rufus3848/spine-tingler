--[[
	AsperConfig: every number, sound and line of ASPER, THE WATCHER OF THE DEEP CATACOMBS (Layer 2), in one place.
	------------------------------------------------------------
	ModuleScript in ReplicatedStorage. Read by AsperStalk + AsperAI (server) and AsperClient + AsperVisions (your screen).
	How it escalates, and nothing skips a step:
	  WATCHED   only your own observers, now and then             > enough sightings (STALK)
	  HAUNTED   Asper exists for you. He comes near: visions       > five of them (VISION.MAX)
	  INSANE    slower, and your eyes can't be trusted any more. The visions go on, further apart; the tricks come faster
	  ENRAGED   for everybody at once, and ONLY when five faces are awake (owner's rule, 23 Dec 2026). Until then he never lays a
	            hand on anybody: whatever charges you, follows you or drops on you goes straight through.
	Between all of it, from the first sightings on: TRICKS (AsperTricks), small things done to one player. Nothing repeats itself twice
	running: observers have seventeen ways to be seen, he has six ways of arriving, sixteen visions and ten tricks.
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
	STING = 0.8, -- how often the sight of one comes with a blow of sound (nearer: louder). Always, for the ones that go for you
	RISE = 0.55, -- one that comes up before your eyes: how often it climbs out of the floor instead of out of the dark
	STIR = { 30, 85 }, -- between the small sounds of one you never see
	-- how often each (none comes back until four others have been). End, Distant: it stands there. Corner, Cower, Peek, Behind: half hidden. Wedge:
	-- jammed under the roof. Hang: by its feet from it. Overhead: crawls along it, over you. Creep: nearer every time you look away. Rush: it
	-- comes. Crowd: there are more of them. Knock: its head, on the wall. Rock: sat rocking, its back to you. Beckon, Point, Dance: as they say
	KINDS = { End = 3, Distant = 3, Corner = 3, Cower = 2, Wedge = 2, Peek = 4, Behind = 4, Hang = 4, Overhead = 3, Creep = 4, Rush = 3, Crowd = 3, Knock = 3, Rock = 3, Beckon = 3, Point = 3, Dance = 2 },
	FRESH = 4, -- (that many others in between)
	EARLY = { Rush = 2, Crowd = 3, Creep = 1, Overhead = 1, Dance = 2 }, -- not before this many sightings: the first ones only stand and look
	HOLD = { End = { 1.6, 4 }, Distant = { 2.2, 5 }, Corner = { 0.35, 0.8 }, Cower = { 0.9, 2.2 }, Wedge = { 1.2, 2.6 }, Peek = { 1.4, 3.2 }, Behind = { 1.2, 3 },
		Hang = { 1.8, 3.4 }, Overhead = { 1.4, 2 }, Creep = { 60, 60 }, Rush = { 60, 60 }, Crowd = { 1.8, 3.2 }, Knock = { 2.6, 3.6 }, Rock = { 2.2, 3.4 }, Beckon = { 3.4, 4 }, Point = { 2.2, 2.8 }, Dance = { 2.6, 4.2 } }, -- seconds it stays once seen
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
	-- which visions can be the first, second... (never the same one twice for one player; insane, any but the last few)
	TIERS = {
		{ "Silhouette", "Movement", "Voice", "Steps", "Overhead" }, { "Teammate", "Hanging", "WrongWalls", "Silhouette", "Steps", "Shoulder", "Eyes" },
		{ "Stretch", "Taken", "Teammate", "WrongWalls", "Gutter", "Charge", "Overhead", "Shoulder" },
		{ "Taken", "Stretch", "Hall", "Hanging", "Gutter", "Choir", "Charge", "Eyes" }, { "Hall", "Taken", "Stretch", "Gutter", "Choir", "Charge" },
	},
	AFTER = { 70, 130 }, -- seconds between two of them once you're insane
	ARRIVE = 3, -- the most seconds his arrival takes, on top of POSE
	-- how he comes before one. Blink: there, between one moment and the next. Rise: unfolds out of the floor. Drop: off the roof. Stages: your light goes,
	-- and he's nearer each time it's back. Rush: at you on all fours, and stops dead. Behind: he waits for you to turn round
	ARRIVALS = { "Blink", "Rise", "Drop", "Stages", "Rush", "Behind" },
	POSES = { "PoseStill", "PoseNeck", "PoseLimbs", "PoseFold", "PoseTwist", "PoseShrink" },
	BACK_TO_YOU = { PoseFold = true }, -- (he bends over backwards until his face is looking at you, upside down)
}
-- TRICKS: between the visions, and before there are any. Something small is done to you, and nothing shows who did it (AsperTricks)
AsperConfig.TRICK = {
	FROM = 2, -- not before this many sightings
	GAP = { Watched = { 55, 110 }, Haunted = { 36, 80 }, Insane = { 22, 50 } }, -- seconds
	-- which ones, by how far gone you are
	Watched = { "Knocks", "Laugh", "Drag", "Echo", "Patter" },
	Haunted = { "Knocks", "Laugh", "Drag", "Echo", "Patter", "Ear", "Out", "Turned", "Round" },
	Insane = { "Knocks", "Laugh", "Echo", "Patter", "Ear", "Out", "Turned", "Round", "Glimpse", "Glimpse" },
	LENGTH = 7, -- the most seconds one takes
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
	KnockHit = one(0.55, 0.95, 1.1, { 9118613845, 9118614045, 9118614058 }), -- a stone forehead on a stone wall
	Creak = one(0.4, 0.42, 0.6, { 9125405369, 9125407239, 9125407481 }), -- something hanging, and what it hangs by
	Whimper = one(0.26, 0.72, 0.86, { 9119446906, 9119446669 }), -- a woman, trying to be quiet
	Laugh = one(0.3, 0.72, 0.9, { 9113785260, 9113785343, 9113785147, 9113785350 }), -- a child
	Knock3 = { { { 9120885468, 0.55, 0.8 }, { 9120885223, 0.5, 0.8, at = 0.55 }, { 9120885468, 0.6, 0.76, at = 1.1 } }, { { 9126267420, 0.5, 0.8 }, { 9126267420, 0.5, 0.8, at = 0.34 }, { 9120885223, 0.7, 0.7, at = 1.2 } } },
	Drag = { { { 9118655385, 0.5, 0.5 }, { 9118613457, 0.3, 0.5, at = 2.6 } }, { { 9118655911, 0.5, 0.55 }, { 9118614045, 0.3, 0.5, at = 3.4 } } }, -- a weight, along the other side of the wall
	Growl = one(0.42, 0.42, 0.52, { 9116300504, 9116303194 }), -- a lion breathing out, half as fast: his chest
	Gasp = one(0.5, 0.8, 0.95, { 9113588193, 9113588357, 9113588516, 9113588903 }), -- a breath sucked in, right beside you
	-- THE BLOWS. When you SEE one of them: stone, scraped strings, and somebody's breath sucked in. Never the same one twice running
	Sting = {
		{ { 9118614437, 1.5, 0.5 }, { 9117325570, 0.9, 0.45 }, { 9113588193, 0.6, 0.85, at = 0.12 } },
		{ { 9113343298, 1.7, 0.6, cut = 3 }, { 9120431111, 0.7, 0.62 }, { 9113588357, 0.55, 0.8, at = 0.1 } },
		{ { 9118612945, 1.5, 0.42 }, { 9116808634, 0.55, 0.62, cut = 2.4 }, { 9113582284, 1.1, 0.7 } },
		{ { 9117325234, 1.2, 0.4 }, { 9113540935, 1.4, 0.7 }, { 9120445392, 0.6, 0.6, at = 0.3 } },
		{ { 9118614718, 1.4, 0.55 }, { 9125392439, 0.8, 0.45 }, { 9120445203, 0.7, 0.55, at = 0.05 }, { 9113588516, 0.5, 0.8, at = 0.35 } },
	},
	-- ...and the same from a long way off: no blow, only the strings and the cold of it
	Tingle = { { { 9120431111, 0.34, 0.45 }, { 9126214611, 0.14, 0.72, at = 0.4 } }, { { 9117325234, 0.3, 0.32 }, { 9113588516, 0.2, 0.7, at = 0.2 } }, { { 9116810374, 0.24, 0.5, cut = 4 }, { 9126213995, 0.16, 0.8, at = 0.5 } } },
	-- one of them goes for you. (Pigs, a woman, stone. Cut off dead: what comes after it is nothing at all)
	Shriek = {
		{ { 9117369876, 2.4, 0.62, cut = 1.3 }, { 9114397739, 1.5, 0.8, cut = 1.1 }, { 9118614437, 2, 0.6 }, { 9126229255, 1.4, 0.7 } },
		{ { 9117370072, 2.4, 0.6, cut = 1.2 }, { 9125628981, 1.6, 1.15, cut = 1 }, { 9118615307, 2, 0.6 }, { 9126229255, 1.4, 0.8 } },
		{ { 9117370040, 2.3, 0.55, cut = 1.3 }, { 9114397912, 1.5, 0.75, cut = 1.1 }, { 9118613457, 2, 0.55 }, { 9113540935, 1.6, 0.6 } },
	},
	-- HIM, in front of you
	Appear = {
		{ { 9118614437, 2, 0.4 }, { 9117325234, 1.5, 0.34 }, { 9116300504, 0.9, 0.42, at = 0.35 }, { 9113547606, 0.8, 0.6, at = 1 } },
		{ { 9113343298, 2.2, 0.5 }, { 9120431111, 1.1, 0.5 }, { 9116303194, 0.9, 0.42, at = 0.3 }, { 9119560180, 0.8, 0.62, at = 1.1 } },
		{ { 9118612945, 2, 0.38 }, { 9116808634, 1, 0.5, cut = 3 }, { 9114554782, 0.8, 0.42, at = 0.5 }, { 9113540935, 1.4, 0.62, at = 0.9 } },
		{ { 9125392439, 1.8, 0.45 }, { 9117325570, 1.5, 0.36 }, { 9120005523, 0.7, 0.5, at = 0.4, cut = 3 }, { 9113588903, 0.8, 0.7, at = 0.1 } },
	},
	-- THE MOMENTS
	Reveal = {
		{ { 9114029789, 2.4, 0.5 }, { 9119560180, 1.8, 0.75 }, { 9125392439, 2, 0.6 }, { 9125628981, 2, 0.62 }, { 9114397739, 1.3, 0.55, cut = 1.6 }, { 9125874341, 0.5, 0.6, at = 0.12 }, { 9114554782, 0.6, 0.45, at = 1.1 } },
		{ { 9118614437, 2.6, 0.45 }, { 9116302511, 2.2, 0.55 }, { 9117369876, 1.6, 0.42, cut = 1.7 }, { 9113540935, 1.8, 0.6, at = 0.1 }, { 9116300504, 0.9, 0.42, at = 1 } },
		{ { 9118612945, 2.6, 0.42 }, { 9116303194, 2.2, 0.58 }, { 9114397912, 1.3, 0.5, cut = 1.6 }, { 9117325234, 1.5, 0.36 }, { 9114554782, 0.6, 0.45, at = 1.1 } },
	},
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
	Notice = { 6, 70 }, Whisper = { 4, 56 }, Breath = { 4, 60 }, Bones = { 6, 70 }, Slap = { 4, 58 }, Scrape = { 5, 64 }, Throat = { 4, 50 }, Voice = { 7, 90 }, Mask = { 4, 44 }, Skitter = { 5, 60 }, Reveal = { 16, 160 },
	KnockHit = { 7, 90 }, Creak = { 5, 56 }, Whimper = { 5, 60 }, Laugh = { 6, 70 }, Knock3 = { 5, 60 }, Drag = { 6, 70 }, Growl = { 7, 90 }, Gasp = { 3, 30 },
}
-- near him: the air of a very long pipe, under everything
AsperConfig.LOOP = { 9112775414, 1, 0.82 }
-- your heart: comes up when one of them startles you, when he's near, and when he's hunting (level at its loudest, and how much faster it goes)
AsperConfig.HEART = { take = { 9785208731, 1, 0.92 }, level = 0.5, faster = 0.55 }
-- HE IS ANGRY (from the fifth face to the ladder). Under everything, always there and never even; and what happens in the dark meanwhile.
-- level = calm between two hunts > near = when he's close or coming
AsperConfig.ANGER = {
	BEDS = {
		{ take = { 9113220885, 1, 0.42 }, level = 0.34, near = 0.75, from = 0.6, to = 7.2 }, -- rock on the move, far under you
		{ take = { 9116810374, 1, 0.36 }, level = 0.1, near = 0.34, from = 0.8, to = 6.8 }, -- iron drawn over stone, somewhere
		{ take = { 9116300504, 1, 0.4 }, level = 0.12, near = 0.42, from = 0.3, to = 3.8 }, -- breath: the whole place has it
	},
	EVENTS = { -- gap = seconds; range = studs; shake = how much the ground does
		tremor = { gap = { 22, 48 }, range = { 14, 40 }, shake = 0.55, dust = 5, takes = { { { 9114219668, 1, 0.55 }, { 9118690959, 0.6, 0.6, at = 1.2 } }, { { 9113221127, 1.1, 0.5 }, { 9118692384, 0.6, 0.6, at = 1.6 } }, { { 9113220695, 1.1, 0.5 }, { 9125881620, 0.8, 0.5, at = 0.8 } } } },
		slam = { gap = { 7, 20 }, range = { 26, 80 }, shake = 0.12, takes = { { 9118613457, 1.2, 0.4, 0.55 }, { 9118614718, 1.2, 0.4, 0.55 }, { 9118613845, 1.2, 0.38, 0.5 }, { 9113343286, 1.1, 0.45, 0.55 } } }, -- his fists, on the walls
		cry = { gap = { 26, 60 }, range = { 45, 95 }, takes = { { 9125628981, 1, 0.45, 0.55 }, { 9114397739, 0.6, 0.45, 0.5, cut = 5 }, { 9117369876, 0.7, 0.36, 0.42 }, { 9126165595, 0.5, 0.6, 0.7 } } }, -- him. Or somebody he had once
		scrape = { gap = { 14, 36 }, range = { 16, 50 }, takes = { { 9116808634, 0.5, 0.45, 0.6 }, { 9116810374, 0.5, 0.42, 0.55 }, { 9118655385, 0.55, 0.5, 0.6 } } },
	},
	WARNING = "If you see him DO NOT hesitate to run away",
	WARN_AFTER = 11.5, -- seconds after the fifth face wakes ("THE STONE HAS HEARD YOU" has gone by then)
	WARN_FOR = 9,
}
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
