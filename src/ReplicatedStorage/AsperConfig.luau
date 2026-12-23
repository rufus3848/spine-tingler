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
	FIRST = { 40, 75 }, -- seconds after you arrive
	GAP = { 55, 140 }, -- between one sighting and the next chance of one
	SOLO_GAP = { 38, 90 }, -- (alone you need eight)
	MISS_GAP = { 10, 24 }, -- it was there and you never looked
	FACE_FASTER = 0.09, -- every awake face takes this share off the gaps
	WINDOW = 26, -- seconds it has to find a good place and be noticed
	SEEN_TIME = 0.28, -- seconds it has to be plainly on your screen to count
	RANGE = 64, -- studs: further than this isn't a sighting
	APPROACH = 13, -- studs: come this near and it's gone
	WHISPER = 0.55, -- how often it says something
	KINDS = { End = 5, Distant = 4, Corner = 5, Cower = 4, Wedge = 2 }, -- how often each (never the same twice running)
	HOLD = { End = { 1.6, 4 }, Distant = { 2.2, 5 }, Corner = { 0.35, 0.8 }, Cower = { 0.9, 2.2 }, Wedge = { 1.2, 2.6 } }, -- seconds it stays once seen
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
		{ "Silhouette", "Movement", "Voice" }, { "Teammate", "Hanging", "WrongWalls", "Silhouette" }, { "Stretch", "Taken", "Teammate", "WrongWalls" },
		{ "Taken", "Stretch", "Hall", "Hanging" }, { "Hall", "Taken", "Stretch" },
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
-- original, made for him (assets/Asper/source/sound.py). Each file holds many: { file, start, length } in seconds
local W, B = 81006168647858, 129453248285510
AsperConfig.LOOP = 88250814818747 -- the air itself, near him
AsperConfig.WHISPERS = {}
for i, s in {
	{ 0.2, 2.202, "How did you make it this far?" },
	{ 2.702, 2.931, "You're not supposed to be here." },
	{ 5.933, 3.295, "You should have stayed above." },
	{ 9.528, 1.295, "I can see you." },
	{ 11.122, 1.873, "He knows you're here." },
	{ 13.295, 2.76, "You shouldn't have followed." },
	{ 16.355, 1.9, "It's not safe down here." },
	{ 18.554, 1.808, "Don't look behind you." },
	{ 20.662, 2.644, "You have been here before." },
	{ 23.606, 3.011, "He is waiting." },
	{ 26.917, 2.032, "He counts your steps." },
	{ 29.249, 2.975, "There was only ever one of you." },
	{ 32.525, 2.267, "They can't see me. Only you." },
	{ 35.092, 3.059, "Your light is getting smaller." },
	{ 38.451, 4.095, "He came down for a drink, and never went back up." },
	{ 42.846, 3.009, "He had his keys in his hand." },
	{ 46.155, 2.934, "Eleven years. Nobody came." },
	{ 49.389, 2.908, "The door was right there." },
	{ 52.597, 1.608, "Don't tell the others." },
	{ 54.505, 2.942, "We used to have faces." },
	{ 57.748, 2.456, "You've passed this wall already." },
	{ 60.504, 2.619, "That wasn't your friend." },
	{ 63.423, 3.176, "Stand still. He likes it when you stand still." },
	{ 66.899, 3.483, "Put your hand on the stone." },
	{ 70.682, 1.877, "Tu n'aurais pas dû descendre." },
	{ 72.859, 1.846, "Il t'attend." },
	{ 75.005, 1.519, "Où sont mes clés ?" },
	{ 76.824, 1.901, "Ne te retourne pas." },
	{ 79.025, 1.678, "Encore un pas." },
	{ 81.003, 2.897, "Je suis tout près de la sortie." },
} do
	AsperConfig.WHISPERS[i] = { W, s[1], s[2], s[3] }
end
AsperConfig.SOUNDS = {
	Breath = { { B, 0.2, 6.174 }, { B, 6.674, 5.782 }, { B, 12.756, 4.891 }, { B, 17.947, 5.747 }, { B, 23.994, 5.71 } },
	Bones = { { B, 30.003, 2.1 }, { B, 32.403, 2.1 }, { B, 34.803, 2.1 }, { B, 37.203, 2.1 }, { B, 39.603, 2.1 } },
	Slap = { { B, 42.003, 0.85 }, { B, 43.153, 0.85 }, { B, 44.303, 0.85 }, { B, 45.453, 0.85 } },
	Scrape = { { B, 46.603, 2.3 }, { B, 49.203, 2.3 } },
	Reveal = { { B, 51.803, 2.95 } },
	Impact = { { B, 55.053, 3.0 } },
	Manifest = { { B, 58.353, 14.2 } },
	VisionIn = { { B, 72.853, 4.0 }, { B, 77.153, 4.0 } },
	VisionOut = { { B, 81.453, 3.3 } },
	DeadEnd = { { B, 85.053, 9.2 } },
	Rage = { { B, 94.553, 8.5 } },
	Voice = { { B, 103.353, 3.477 }, { B, 107.13, 3.961 }, { B, 111.392, 2.949 } },
}
-- how loud each is and from how far it carries: { volume, near, far }
AsperConfig.MIX = {
	Whisper = { 0.34, 3, 46 }, Breath = { 0.55, 4, 60 }, Bones = { 0.5, 6, 70 }, Slap = { 0.32, 4, 55 }, Scrape = { 0.4, 5, 70 }, Voice = { 0.4, 6, 70 },
	Reveal = { 1.5, 16, 160 }, Impact = { 1.9 }, Manifest = { 0.9 }, VisionIn = { 0.75 }, VisionOut = { 0.7 }, DeadEnd = { 1.7 }, Rage = { 1.2 },
}
--// END CONFIG --------------------------------------------------------

return AsperConfig
