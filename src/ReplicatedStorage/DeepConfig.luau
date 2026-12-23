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
DeepConfig.FACES = 5
DeepConfig.FACE_RING = { 3, 5 } -- junctions from the start (one face in each fifth of the half circle)
DeepConfig.FACE_REACH = 3.6 -- studs from the stone: walk up to it and put your hand on it
DeepConfig.FACE_TOUCH_TIME = 0.35 -- seconds you have to stay there
DeepConfig.COUNTDOWN = 600 -- seconds from the fifth face to the way down opening
DeepConfig.EXIT_DEPTH = 12 -- studs down the shaft at which you're put in the next room

--// FOSSILS ------------------------------------------------------
-- chance per junction. (The pieces, their worth and their rarity: QuotaConfig.LOOT, kind "Quarry Fossil")
DeepConfig.FOSSIL_CHANCE = { Pocket = 0.42, deadEnd = 0.1, Quarry = 0.1, Fontis = 0.12, Cavein = 0.07, other = 0.012 }

--// LOADING ------------------------------------------------------
DeepConfig.SOLID_IN, DeepConfig.SOLID_OUT = 125, 165 -- server: collisions exist this close to any player / go beyond this
DeepConfig.DRAW_IN, DeepConfig.DRAW_OUT = 92, 118 -- your screen: stone is drawn this close / goes beyond this
DeepConfig.DRAW_PER_FRAME = 45 -- pieces placed a frame at most

--// THE AIR ------------------------------------------------------
DeepConfig.AIR = { fogEnd = 72, density = 0.36, haze = 1.5, color = Color3.fromRGB(26, 22, 17), tint = Color3.fromRGB(240, 232, 216), ambient = Color3.fromRGB(17, 15, 13) }

--// SOUND (Pro Sound Effects, licensed through Roblox) -----------
-- Each was measured (peak loudness), so the volumes even them out. { id, volume, slowest, fastest }
DeepConfig.SOUNDS = {
	crumble = { { 9118690959, 0.5, 0.6, 0.85 }, { 9118692384, 0.6, 0.55, 0.8 }, { 9116327919, 0.9, 0.55, 0.8 }, { 9116328255, 0.95, 0.55, 0.8 }, { 9118691818, 0.35, 0.5, 0.7 }, { 9118689425, 0.6, 0.55, 0.8 } },
	slide = { { 9113223786, 1.5, 0.45, 0.65 }, { 9125881620, 0.8, 0.45, 0.65 }, { 9125882559, 0.75, 0.42, 0.6 } }, -- a lot of rock, a long way off
	pebble = { { 9118588165, 0.4, 0.85, 1.25 }, { 9118587494, 0.38, 0.85, 1.25 }, { 9118587698, 0.4, 0.85, 1.25 }, { 9118608146, 0.36, 0.8, 1.2 }, { 9118691819, 0.25, 0.9, 1.2 } },
	drip = { { 9126190654, 0.3, 0.8, 1.05 }, { 9126190492, 0.3, 0.8, 1.05 }, { 9126190343, 0.3, 0.8, 1.05 }, { 9126190246, 0.5, 0.8, 1.05 }, { 9126190341, 0.32, 0.8, 1.05 }, { 9126191004, 0.3, 0.8, 1.05 }, { 9126190364, 0.3, 0.8, 1.1 }, { 9126190441, 0.45, 0.8, 1.05 }, { 9114226496, 0.8, 0.8, 1 }, { 9114226523, 0.9, 0.8, 1 } },
	groan = { { 9126239755, 1.6, 0.3, 0.42 }, { 9120838740, 2.6, 0.28, 0.4 }, { 9120839552, 2.4, 0.26, 0.38 }, { 9116327919, 0.7, 0.3, 0.4 } }, -- the weight of the roof
	rumble = { { 9114344096, 0.5, 0.4, 0.55 }, { 9114343925, 1.8, 0.45, 0.6 }, { 9113223786, 0.9, 0.3, 0.4 } },
	air = { { 9114229142, 1.3, 0.55, 0.8 } },
	water = { { 9120582260, 0.8, 0.6, 0.8 }, { 9120609628, 0.35, 0.55, 0.75 }, { 9113363856, 1.1, 0.6, 0.8 } }, -- something moves the water, far away
	grind = { { 9113807070, 1.1, 0.5, 0.55 } }, -- the capstone
	fall = { { 9118588165, 0.9, 0.45, 0.55 }, { 9118587494, 0.9, 0.42, 0.5 } },
}
-- the game's own, made for the faces (assets/DeepCatacombs/source/sound.py)
DeepConfig.FACE_WAKE = { id = 116001841690355, volume = 0.9 }
DeepConfig.FACE_LAST = { id = 130935716335816, volume = 1.1 }
DeepConfig.FACE_HUM = { id = 9112863325, volume = 0.16, speed = 0.42, range = 62 } -- a sleeping face can be heard, just, if you stand still
-- always there (looped): volume in a wide place / in a squeeze
DeepConfig.BEDS = {
	{ id = 9114625552, speed = 0.62, wide = 0.05, tight = 0.17 }, -- air being drawn through narrow passages
	{ id = 9112840575, speed = 0.48, wide = 0.3, tight = 0.2 }, -- the ground itself
}
DeepConfig.TRICKLE = { id = 9120607704, volume = 0.2, speed = 0.8, range = 60 } -- by the nearest flooded junction
-- how often each thing is heard (seconds, fewest and most) and from how far (studs along the tunnels)
DeepConfig.EVENTS = {
	drip = { gap = { 1.6, 6 }, range = { 6, 55 } },
	pebble = { gap = { 11, 32 }, range = { 8, 60 } },
	crumble = { gap = { 34, 85 }, range = { 28, 95 } },
	crumbleNear = { gap = { 75, 190 }, range = { 7, 16 }, use = "crumble", dust = true },
	slide = { gap = { 80, 200 }, range = { 80, 130 } },
	groan = { gap = { 28, 75 }, range = { 14, 60 } },
	rumble = { gap = { 70, 170 }, range = { 40, 90 } },
	air = { gap = { 18, 50 }, range = { 14, 45 } },
	water = { gap = { 40, 100 }, range = { 35, 90 }, wetOnly = true },
}
-- footsteps (SpingtinglerFootsteps lays these over the step)
DeepConfig.STEPS = {
	debris = { { 9118770617, 0.2, 0.9, 1.15, 0.45, 0.8 }, { 9118691819, 0.13, 1, 1.25 }, { 9118608146, 0.1, 1.1, 1.4 } }, -- (id, volume, slowest, fastest, from, to)
	water = { { 9119481001, 2.2, 0.8, 1 }, { 9119480292, 2.6, 0.8, 1 }, { 9119480297, 2, 0.8, 1 }, { 9119481268, 1.2, 0.8, 1 }, { 9119480570, 1.3, 0.8, 1 }, { 9119480584, 1.9, 0.8, 1 } },
	deep = { { 9120609652, 0.65, 0.7, 0.85 }, { 9120583277, 1.6, 0.6, 0.75 }, { 9120582975, 1.7, 0.6, 0.75 }, { 9120583261, 1.6, 0.6, 0.75 }, { 9120582976, 1.8, 0.6, 0.75 } },
}
--// END CONFIG --------------------------------------------------

return DeepConfig
