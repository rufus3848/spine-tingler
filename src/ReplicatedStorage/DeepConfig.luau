--[[
	DeepConfig: every number, sound id and point of interest of LAYER 2, THE DEEP CATACOMBS, in one place.
	------------------------------------------------------------
	ModuleScript in ReplicatedStorage. Read by DeepLayout (the endless tunnels), DeepCatacombs (server: collisions,
	faces, countdown, exit, fossils) and DeepClient / SpingtinglerFootsteps (what you see and hear).

	WHAT IS REAL AND WHAT IS MADE UP. Real: the quarrying of Lutetian limestone under Paris, dry-stone packing walls
	(hagues), stacked roof pillars (piliers a bras), bell-shaped cave-ins (fontis), the inspection's masonry and its
	carved dates (it was founded in 1777), a well the quarrymen dug (the "footbath"), and the sea fossils.
	Made up for the game: the five stone faces, the capped well with the ladder, the eye mark and every inscription.
]]

local DeepConfig = {}

--// THE TUNNELS (studs) ------------------------------------------
DeepConfig.CELL = 52 -- one junction about every this far
DeepConfig.JITTER = 8 -- each junction is pushed up to this far off its place, so nothing lines up
DeepConfig.WARP = 26 -- and the whole network bends by up to this much over a few hundred studs
DeepConfig.KINK = 0.11 -- how far a passage bows sideways (share of its length)
DeepConfig.LOOP_CHANCE = 0.3 -- an extra passage between two junctions (loops). Every junction can always be walked back from
DeepConfig.COLLAPSE_CHANCE = 0.3 -- where there's no passage: how often one began there and has fallen in
DeepConfig.LIMIT = 90 -- junctions from the start the network goes on for (90 = about 4,700 studs; further, Roblox's maths gets shaky)
DeepConfig.WATER_LEVEL = -5 -- one water table for the whole network: whatever dips below it is flooded
-- passages: weight = how often, half = half the clear width, height = clear height (a player is about 5.3 tall)
DeepConfig.PASSAGES = {
	{ name = "Squeeze", weight = 18, half = 1.85, height = { 6.5, 6.9 } },
	{ name = "Narrow", weight = 38, half = 2.6, height = { 6.8, 7.5 } },
	{ name = "Tunnel", weight = 31, half = 3.8, height = { 7.4, 8.4 } },
	{ name = "Wide", weight = 13, half = 5.2, height = { 8.2, 9 } },
}

--// POINTS OF INTEREST -------------------------------------------
-- weight = how often (out of the total with `plain`), radius / height of its chamber, exits = fewest and most passages it
-- may have, wet = true only flooded / false only dry, from = junctions from the start before it can turn up
DeepConfig.PLAIN_WEIGHT = 100
DeepConfig.POIS = {
	{ id = "Quarry", weight = 13, radius = { 10, 12 }, height = { 11, 14 }, exits = { 1, 4 }, wet = false, from = 1 }, -- a forgotten working face
	{ id = "PillarHall", weight = 5, radius = { 12.5, 14 }, height = { 15, 18.5 }, exits = { 2, 4 }, from = 2 }, -- a great void on stacked pillars
	{ id = "Fontis", weight = 6, radius = { 11.5, 12.5 }, height = { 9, 9.5 }, exits = { 1, 3 }, wet = false, from = 2 }, -- the roof has come down in a bell
	{ id = "Refuge", weight = 7, radius = { 6.5, 7.5 }, height = { 7.6, 8.4 }, exits = { 1, 2 }, wet = false, from = 1 }, -- somebody's table
	{ id = "Pocket", weight = 16, radius = { 4.6, 5.6 }, height = { 6.7, 7.1 }, exits = { 1, 1 }, wet = false, from = 1 }, -- a hidden hole at the end of a passage
	{ id = "Marked", weight = 7, radius = { 6, 7 }, height = { 7.6, 8.6 }, exits = { 1, 3 }, from = 2 }, -- something cut into the wall
	{ id = "Circle", weight = 3, radius = { 9, 10 }, height = { 9, 10.5 }, exits = { 1, 3 }, wet = false, from = 3 }, -- stones set out by someone
	{ id = "Cavein", weight = 12, radius = { 6, 8 }, height = { 8.5, 10 }, exits = { 1, 4 }, from = 1 }, -- half choked with fallen roof
	{ id = "Cistern", weight = 8, radius = { 9, 12 }, height = { 8, 10 }, exits = { 1, 4 }, wet = true, from = 1 }, -- standing water, still as glass
}

--// THE FIVE FACES AND THE WAY DOWN ------------------------------
DeepConfig.FACES = 5 -- how many have to be woken
DeepConfig.FACE_SPOTS = 12 -- how many there are to find (any FACES of them will do), spread evenly over the half circle round the start
DeepConfig.FACE_RING = { 2, 6 } -- junctions from the start: the nearest and the furthest
DeepConfig.FACE_REACH = 9 -- studs: how near you have to be for the prompt (E) to come up
DeepConfig.FACE_TOUCH_TIME = 0.6 -- seconds you hold it: your hand on the stone
DeepConfig.CARVINGS = 0 -- how often a junction has another, smaller face in its walls (never wakes). 0 = every face you find can be woken
DeepConfig.COUNTDOWN = 600 -- seconds from the fifth face to the way down opening
DeepConfig.SHOW_AFTER, DeepConfig.SHOW_EVERY = 600, 360 -- seconds after somebody first sets foot down here that a sleeping face is marked for everyone, and then another every so often (until five are awake)
DeepConfig.EXIT_DEPTH = 12 -- studs down the shaft at which you're put in the next room

--// FOSSILS ------------------------------------------------------
-- chance per junction. (The pieces, their worth and their rarity: QuotaConfig.LOOT, kind "Quarry Fossil")
DeepConfig.FOSSIL_CHANCE = { Pocket = 0.42, deadEnd = 0.1, Quarry = 0.1, Fontis = 0.12, Cavein = 0.07, other = 0.012 }

--// LOADING ------------------------------------------------------
DeepConfig.SOLID_IN, DeepConfig.SOLID_OUT = 125, 165 -- server: collisions exist this close to any player / go beyond this
DeepConfig.DRAW_IN, DeepConfig.DRAW_OUT = 92, 118 -- your screen: stone is drawn this close / goes beyond this
DeepConfig.DRAW_PER_FRAME = 45 -- pieces placed a frame at most

--// THE AIR AND THE DARK -----------------------------------------
-- exposure = how far your eyes have opened (0.6 everywhere else in the game: down here they get nothing to open for)
DeepConfig.AIR = { fogEnd = 58, density = 0.42, haze = 1.1, color = Color3.fromRGB(9, 9, 9), tint = Color3.fromRGB(236, 236, 230), ambient = Color3.fromRGB(3, 3, 4), exposure = 0.12 }
-- your torch down here (shares of what it is in the rest of the game): near stone clear, the far end of a passage a guess.
-- glint = the light that comes off wet rock; nearDim = how far it eases down on a wall in front of your face
DeepConfig.TORCH = { reach = 0.8, beam = 1.7, core = 1.9, spill = 0.75, bounce = 1.6 }

--// SOUND --------------------------------------------------------
-- Real recordings only (Pro Sound Effects, licensed through Roblox): stones, water, timber, a pipe, breath. No made sounds and no
-- horror tones: the owner's rule (23 Dec 2026). Where each starts and how loud it is: DeepTakes. Played by DeepSound, which bends
-- and echoes them through the real tunnels. { id, level (1 loud, 0.3 ordinary, 0.05 barely there), slowest, fastest }
DeepConfig.SOUNDS = {
	crumble = { { 9118690959, 0.4, 0.6, 0.85 }, { 9118692384, 0.42, 0.55, 0.8 }, { 9116327919, 0.4, 0.55, 0.8 }, { 9116328255, 0.42, 0.55, 0.8 }, { 9118691818, 0.4, 0.5, 0.7 }, { 9118689425, 0.38, 0.55, 0.8 }, { 9118589474, 0.4, 0.6, 0.85 }, { 9118588970, 0.36, 0.6, 0.9 }, { 9118586430, 0.36, 0.6, 0.85 } }, -- loose stone letting go
	slide = { { 9113223786, 0.7, 0.45, 0.65 }, { 9125881620, 0.65, 0.45, 0.65 }, { 9125882559, 0.65, 0.42, 0.6 }, { 9125392745, 0.7, 0.45, 0.6 }, { 9125392674, 0.65, 0.45, 0.6 }, { 9125870440, 0.6, 0.6, 0.8 } }, -- a lot of rock, a long way off
	pebble = { { 9118588165, 0.26, 0.85, 1.25 }, { 9118587494, 0.24, 0.85, 1.25 }, { 9118587698, 0.24, 0.85, 1.25 }, { 9118608146, 0.2, 0.8, 1.2 }, { 9118691819, 0.2, 0.9, 1.2 }, { 9117266254, 0.2, 0.8, 1.1 }, { 9117266497, 0.16, 0.8, 1.1 } },
	grit = { { 9114034463, 0.2, 0.7, 0.95 }, { 9114034406, 0.16, 0.7, 1 }, { 9118770617, 0.16, 0.8, 1.05 } }, -- a handful of dirt off the roof
	drip = { { 9126190654, 0.3, 0.8, 1.05 }, { 9126190492, 0.26, 0.8, 1.05 }, { 9126190343, 0.26, 0.8, 1.05 }, { 9126190246, 0.3, 0.8, 1.05 }, { 9126190341, 0.28, 0.8, 1.05 }, { 9126191004, 0.3, 0.8, 1.05 }, { 9126190364, 0.3, 0.8, 1.1 }, { 9126190441, 0.2, 0.8, 1.05 } },
	groan = { { 9126282484, 0.34, 0.42, 0.55 }, { 9126282061, 0.32, 0.4, 0.55 }, { 9126282111, 0.32, 0.4, 0.55 }, { 9126239755, 0.3, 0.45, 0.65 }, { 9125883255, 0.4, 0.4, 0.55 }, { 9125876219, 0.34, 0.4, 0.55 } }, -- the weight of the roof: old props, then the rock itself
	rumble = { { 9113221411, 0.5, 0.4, 0.55 }, { 9113222322, 0.5, 0.4, 0.55 }, { 9113223222, 0.5, 0.4, 0.55 }, { 9114362615, 0.5, 0.35, 0.5 } }, -- under everything
	air = { { 9126166848, 0.2, 0.42, 0.6 }, { 9126167059, 0.16, 0.42, 0.6 } }, -- a draught finding its way through. (It is a person breathing out, slowed: is it the place, or somebody?)
	water = { { 9120582260, 0.3, 0.55, 0.75 }, { 9113363856, 0.22, 0.6, 0.8 }, { 9126194982, 0.2, 0.55, 0.75 } }, -- something moves the water, far away
	unknown = { { 9113135641, 0.34, 0.6, 0.8 }, { 9113134899, 0.3, 0.55, 0.75 }, { 9113135630, 0.3, 0.55, 0.75 }, { 9116549551, 0.26, 0.6, 0.8 }, { 9125874341, 0.26, 0.6, 0.8 }, { 9113531800, 0.24, 0.6, 0.8 }, { 9113470969, 0.24, 0.6, 0.75 } }, -- knocks, a drag, a weight set down. Nobody will ever tell you
	grind = { { { 9113807070, 0.8, 0.5, 0.55 }, { 9125883521, 0.9, 0.5, 0.55, at = 0.5 } } }, -- the capstone
	fall = { { 9125392275, 0.8, 0.55, 0.65 }, { 9125392439, 0.8, 0.55, 0.65 }, { 9118588165, 0.7, 0.45, 0.55 } },
	-- a face wakes: the slab shifts in its bed, something behind it settles, dust, and it draws a breath
	faceWake = { { { 9118582680, 0.85, 0.72 }, { 9125874341, 0.6, 0.6, at = 0.35 }, { 9114034463, 0.35, 0.75, at = 1.9 }, { 9125873702, 0.4, 0.55, at = 2.4 }, { 9114554782, 0.3, 0.42, at = 3.4 } } },
	-- the fifth: the whole quarry shifts its weight
	faceLast = { { { 9118582680, 0.9, 0.55 }, { 9113221683, 1, 0.55, at = 0.8 }, { 9113219397, 0.7, 0.6, at = 2.4 }, { 9125392745, 0.9, 0.5, at = 4.2 }, { 9114555214, 0.4, 0.36, at = 7 }, { 9113222322, 0.7, 0.45, at = 8 } } },
}
-- a sleeping face can be heard, just, if you stand still: a low hollow draught behind the stone
DeepConfig.FACE_HUM = { take = { 9112775414, 0.12, 1.25 }, range = 58 }
-- always there (looped): level in a wide place / in a squeeze. The inside of a long pipe, and air in a deep shaft
DeepConfig.BEDS = {
	{ take = { 9112775175, 1, 0.7 }, wide = 0.17, tight = 0.11 },
	{ take = { 9118747859, 1, 0.62 }, wide = 0.05, tight = 0.11 },
}
DeepConfig.TRICKLES = { { 9120607704, 0.2, 0.85 }, { 9120607665, 0.18, 0.8 } } -- by the two nearest flooded junctions
DeepConfig.TRICKLE_RANGE = 64
-- how often each thing is heard (seconds, fewest and most) and from how far (studs)
DeepConfig.EVENTS = {
	drip = { gap = { 1.8, 8 }, range = { 6, 60 } },
	pebble = { gap = { 14, 42 }, range = { 8, 60 } },
	grit = { gap = { 40, 110 }, range = { 6, 24 }, dust = 0.5 },
	crumble = { gap = { 45, 110 }, range = { 28, 95 } },
	crumbleNear = { gap = { 95, 230 }, range = { 7, 18 }, use = "crumble", dust = 1 },
	slide = { gap = { 110, 260 }, range = { 80, 130 } },
	groan = { gap = { 45, 120 }, range = { 14, 60 }, after = 0.55 }, -- (after: how often stone answers it, a moment later, from the same place)
	rumble = { gap = { 90, 210 }, range = { 40, 90 }, after = 0.35 },
	air = { gap = { 30, 85 }, range = { 14, 48 } },
	water = { gap = { 45, 120 }, range = { 35, 90 }, wetOnly = true },
	unknown = { gap = { 75, 200 }, range = { 34, 95 } },
}
DeepConfig.FAINT = 0.3 -- this share of them is so quiet you won't be sure
-- every so often the whole place holds its breath: nothing at all, then one small sound
DeepConfig.HUSH = { every = { 100, 220 }, length = { 16, 38 }, beds = 0.3 }
-- footsteps (SpingtinglerFootsteps lays these over the step)
DeepConfig.STEPS = {
	debris = { { 9118770617, 0.14, 0.9, 1.15 }, { 9118691819, 0.13, 1, 1.25 }, { 9118608146, 0.1, 1.1, 1.4 }, { 9117268552, 0.14, 0.9, 1.15 }, { 9117267146, 0.12, 0.9, 1.15 } },
	water = { { 9119481001, 0.3, 0.8, 1 }, { 9119480292, 0.3, 0.8, 1 }, { 9119480297, 0.3, 0.8, 1 }, { 9119481268, 0.3, 0.8, 1 }, { 9119480570, 0.3, 0.8, 1 }, { 9119480584, 0.3, 0.8, 1 } },
	deep = { { 9120609652, 0.4, 0.7, 0.85 }, { 9120583277, 0.4, 0.6, 0.75 }, { 9120582975, 0.4, 0.6, 0.75 }, { 9120583261, 0.4, 0.6, 0.75 }, { 9120582976, 0.4, 0.6, 0.75 } },
}
--// END CONFIG --------------------------------------------------

return DeepConfig
