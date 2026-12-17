--[[
	SPINETINGLER - Entity registry (every creature in the Entity Index)
	------------------------------------------------------------
	SETUP: ModuleScript named "EntityRegistry" in ReplicatedStorage, in BOTH places (the lobby
	and the game). Keep the two copies identical, like HorrorUI.

	One entry per creature. The Entity Index screen (EntityIndexUI) draws a card for each entry,
	in this order, and the server (ServerScriptService > EntityIndex) only accepts ids listed here.

	TO ADD A CREATURE:
	1. Add an entry below (both copies).
	2. Put a still copy of its model in ReplicatedStorage > EntityModels, named the same as
	   `model` (anchored, no scripts, sounds or lights: it is only ever drawn in a ViewportFrame).
	   Without one, its card shows an empty frame.
	3. In its AI script, call EntityIndex.near("<id>", where, model) every so often while it is out,
	   and EntityIndex.discover(player, "<id>") when it attacks or scares someone.

	THE FIELDS
	  id          saved in player data: NEVER rename one players may already have
	  name        shown on the card and the detail page
	  file        the small "case file" number on the detail page
	  habitat     where it is found (shown on the card and the detail page)
	  threat      a short threat rating for the detail page
	  radius      studs: a player this close WITH a clear line of sight has met it
	  model       the name of its preview model in ReplicatedStorage > EntityModels
	  view        how the preview camera frames it: yaw/pitch (degrees), zoom (1 = fit, bigger = closer)
	  description what it looks like (atmosphere)
	  behaviour   what it does: written from what its script really does, nothing invented
	  lore        notes from the expeditions' archive
]]

local EntityRegistry = {}

EntityRegistry.ENTRIES = {
	{
		id = "Brute",
		name = "THE BRUTE",
		file = "CASE 01",
		habitat = "The Catacombs",
		threat = "EXTREME",
		radius = 70,
		model = "Brute",
		view = { yaw = 200, pitch = -6, zoom = 1.05 },
		description = "Something huge and starved, completely black, that stands twice the height of a man. "
			.. "A hinged jaw crammed with teeth, eyes that glow white in the dark, tendrils trailing from its back "
			.. "and claws long enough to drag along the floor.",
		behaviour = "Nothing hunts you for the first ten rooms. After that it comes up through the floor, or pushes "
			.. "out of a wall, in a room one of you is standing in. It stares for a few seconds, then runs you down, "
			.. "tearing planks off barricades one at a time to get through. It ducks and crawls through low passages.\n\n"
			.. "One flash of your flashlight (F) straight into its face, in range and in plain sight, blinds it for two "
			.. "seconds.\n\nEach hunt lasts six to ten rooms. Then it stops dead and sinks into the floor. It stays down "
			.. "for at least four rooms and doesn't always come back when they're up. It never follows you into the Stone Maze.",
		lore = "Expedition logs call it the thing under the floor. Every team that went down heard it before they saw it. "
			.. "The ones who saw it are not in the logs.",
	},
	{
		id = "Cultist",
		name = "SINGING CULTIST",
		file = "CASE 02",
		habitat = "The Catacombs, room 110 onward",
		threat = "SEVERE",
		radius = 50,
		model = "Cultist",
		view = { yaw = 180, pitch = -4, zoom = 1 },
		description = "A tall stone statue of a cloaked figure, head bowed, twice your height. Two pinpricks of red "
			.. "burn deep inside the hood. Every time you look back it is standing in some new, worse pose.",
		behaviour = "Each stretch of catacombs from room 110 onward keeps one statue. Walk past its room and it wakes.\n\n"
			.. "It never moves while anyone is looking at it. Look away and it runs at you on wet, slapping feet, singing a "
			.. "hymn as it comes.\n\nWhen it reaches you it doesn't strike. It slips round behind your back and follows you "
			.. "there, silent except for the faintest breath. Turn round and it is in your face, and you are left on half "
			.. "your health. Then it is gone, and a while later it is a statue again somewhere behind you. Once everyone "
			.. "reaches the caves, it is gone for good.",
		lore = "The hymn has been recorded on three separate occasions. The words don't match any known liturgy. "
			.. "Every recording ends at the same verse.",
	},
	{
		id = "Fright",
		name = "FRIGHT",
		file = "CASE 03",
		habitat = "High ceilings, room 21 onward",
		threat = "MODERATE",
		radius = 45,
		model = "Fright",
		view = { yaw = 180, pitch = 4, zoom = 1.15 },
		description = "A small black thing hanging upside down from the ceiling on needle-thin limbs. Its eyes are "
			.. "horribly human: bulging, veined, wet. Its mouth runs from cheek to cheek, full of small white teeth. "
			.. "It breathes quietly, and its head turns to follow you as you pass.",
		behaviour = "From room 21 on, some rooms tall enough to hang from hold one.\n\nDon't look at it. If your "
			.. "crosshair lands on it while you're within range and nothing is in the way, it drops into your face, "
			.. "slams you onto your back and pins you there. Then it crumbles to dust, its face going last, still "
			.. "staring at you. It hurts, and you have to get back on your feet before you can move again.",
		lore = "Surveyors learned to walk the tall chambers with their eyes on the floor. Listen for the breathing.",
	},
	{
		id = "Dig",
		name = "DIG",
		file = "CASE 04",
		habitat = "The Dirt Tunnels",
		threat = "LETHAL",
		radius = 50,
		model = "Dig",
		view = { yaw = 190, pitch = -4, zoom = 1 },
		description = "A huge, hunched, mole-like thing as tall as the tunnel. Matted fur, a raw red snout that ends "
			.. "in a star of feelers, sunken eyes, oversized digging forearms and long, crooked claws. Its mouth stays "
			.. "shut until it comes for you.",
		behaviour = "You hear it first: a deep rumble and the grinding of claws through rock, getting closer under the "
			.. "floor. The ground shakes harder and dirt sifts down from the roof. Then the floor ahead of you bursts open "
			.. "and it claws its way out and stands there, watching you.\n\nWalk up to it and it jumps you: mouth wide, "
			.. "one slash, and you're down.\n\nKeep your distance and after a few seconds it tears its way back down "
			.. "into the floor and leaves you alone.",
		lore = "The tunnels below the ossuary were never dug by quarrymen. Nobody has ever found the spoil.",
	},
	{
		id = "Demon",
		name = "ANGERED DEMON",
		file = "CASE 05",
		habitat = "The deep caves, rooms 150-199",
		threat = "LETHAL",
		radius = 55,
		model = "Demon",
		view = { yaw = 200, pitch = -4, zoom = 1 },
		description = "Taller than a man, starved to the bone. Ribs, cords of muscle and two white pinprick eyes. "
			.. "One arm ends in a long blade.",
		behaviour = "It only lives in the second stretch of caves. Once everyone still alive is past room 155, it "
			.. "appears out of sight a few rooms behind whoever is furthest back, and it hunts through the tunnels at "
			.. "your walking pace, faster if you get a long way ahead.\n\nGet close and it snaps. It stands and screams "
			.. "for two seconds, your screen bleeding red, then it charges. It's slower than your sprint, but it speeds "
			.. "up if you get far away.\n\nIf it catches you it is suddenly right in front of you, wherever you're "
			.. "looking, shrieking in your face, and it drives the blade down through you. You're down, and your team "
			.. "can revive you. Then it slinks back about five rooms and starts hunting again.",
		lore = "The second team reached room 160. Their last transmission was breathing, much faster than any human "
			.. "breathes.",
	},
	{
		id = "WallCrawler",
		name = "WALL CRAWLER",
		file = "CASE 06",
		habitat = "The Stone Maze",
		threat = "SEVERE",
		radius = 40,
		model = "WallCrawler",
		view = { yaw = 160, pitch = -10, zoom = 1.1 },
		description = "Nobody has seen all of it. Only one long, pale, rotting arm, bruised grey-green, with knotted "
			.. "joints and fingers far too long, each ending in a black claw. And, for the one it catches, a face.",
		behaviour = "It lives inside the walls of the Stone Maze and creeps along behind the brick toward whoever is "
			.. "nearest.\n\nFirst comes the warning: scraping inside the wall, cracks, dust. Then the arm bursts out "
			.. "toward where you're about to be, usually from a wall ahead of you, sometimes beside or behind. Get out of "
			.. "the way and it closes on nothing.\n\nIf it catches you, it drags you to the wall, and a bloodless face "
			.. "comes out of the hole and screams at you. It does one heavy wound, lets go, and pulls back into the wall.",
		lore = "Masons who rebuilt the maze walls reported warm patches in the brick. They were told to stop reporting them.",
	},
	{
		id = "Mimic",
		name = "THE MIMIC",
		file = "CASE 07",
		habitat = "The Stone Maze",
		threat = "HIGH",
		radius = 45,
		model = "Mimic",
		view = { yaw = 200, pitch = -4, zoom = 1 },
		description = "It looks exactly like one of your team: their face, their clothes. No name over its head, "
			.. "nothing in its hands. Underneath, it is a tall, thin, hunched skeleton, bone-white.",
		behaviour = "It walks the corridors of the Stone Maze wearing the face of someone in your game. It stops, looks "
			.. "about, sometimes breaks into a run. It never goes near the one it copied.\n\nCome close in plain sight and "
			.. "it stops, turns to face you, and splits open into its true form. From then on it wants only you.\n\nIt "
			.. "doesn't grab. It tears off its own limbs and throws them at you, one at a time, with a wind-up you can see "
			.. "and hear: right arm, left leg, right leg, left arm. A limb can be dodged and stops at walls. Once a leg is "
			.. "gone it drags itself along the floor. With nothing left to throw it stumbles, collapses and fades away.",
		lore = "Head counts in the maze must be done by voice. Never by sight.",
	},
	{
		id = "FleshWall",
		name = "WALL OF FLESH",
		file = "CASE 08",
		habitat = "Anywhere you turn back",
		threat = "LOW",
		radius = 35,
		model = "FleshWall",
		view = { yaw = 180, pitch = -2, zoom = 1.1 },
		description = "A membrane of raw flesh stretched across a doorway. Swollen lumps pulse like a heartbeat, dark "
			.. "veins run through it, and long smooth tentacles writhe out of puckered holes, curling toward whoever "
			.. "comes close.",
		behaviour = "Go back five rooms or more from the deepest you've reached and it grows out of nothing across the "
			.. "doorway behind you, sealing the way further back.\n\nThe tunnels don't let you retreat.",
		lore = "The catacombs are said to have closed around every expedition that tried to turn back.",
	},
	{
		id = "Host",
		name = "THE HOST",
		file = "CASE 09",
		habitat = "The Catacombs, room 8 onward (never the caves)",
		threat = "SEVERE",
		radius = 45,
		model = "Host",
		view = { yaw = 180, pitch = -8, zoom = 1 },
		description = "A thing in a top hat and a moth-eaten tailcoat, eighteen feet tall and mostly legs. Its neck "
			.. "stretches when it's interested. Its grin is far too wide, its pupils are two red coals, and the card in "
			.. "its hatband just says \"?\".",
		behaviour = "Sometimes it is already standing in front of a room's exit when you walk in, and the planks won't "
			.. "come off while it's there. It asks the room a question: a riddle, or a chess position with one winning "
			.. "move. Everyone sees the same puzzle and what everyone else is pointing at, and anyone can hold LOCK IN "
			.. "to answer for the group.\n\nRight, and it sulks off and the way is open. Wrong, and it vanishes, "
			.. "reappears behind whoever locked the answer in, and eats them. Let the clock run out and it picks "
			.. "someone at random. Then it goes back to the door and asks again, with that answer struck off.\n\n"
			.. "The Brute will not set foot in a room where it is holding its game.",
		lore = "Survivors describe it as polite. Every one of them mentions the applause.",
	},
	{
		id = "Sakasama",
		name = "THE SAKASAMA",
		file = "CASE 10",
		habitat = "The Abandoned Mansion (just past the Stone Maze)",
		threat = "LETHAL",
		radius = 40,
		model = "Sakasama",
		view = { yaw = 160, pitch = -10, zoom = 1.05 },
		description = "A tall, starved woman in a long, filthy white burial gown, barefoot, with wet black hair "
			.. "hanging to her hips and down over her face. Her skin is grey, her arms too long, and her fingers are "
			.. "stained black at the tips. You will not see her face unless she is close enough to touch you: one eye, "
			.. "wide open and bloodshot, and a mouth that keeps opening.",
		behaviour = "She walks the old house slowly, upright, room to room, and stops to listen. Now and then she "
			.. "freezes for a heartbeat and jerks on, like a film missing frames. She opens wardrobes "
			.. "and cupboards: the ones in the room she has stopped in, the ones she passes, and every one near where "
			.. "she last saw you. She can't see you in there and doesn't know which one you chose, but if she opens "
			.. "yours, she eats you.\n\nWhen she wants to frighten you she drops to all fours: across the ceiling, down "
			.. "the walls, or suddenly dragging herself at you on her elbows in the middle of a chase. Dropping off the ceiling onto you is "
			.. "her favourite trick. Break her line of sight and she loses you.\n\nFind the five papers to break the "
			.. "seal on the door out.",
		lore = "Sakasama: \"upside down\". The family kept the doors taped shut from the outside.",
	},
	{
		id = "Dormeur",
		name = "LE DORMEUR",
		file = "CASE 11",
		habitat = "The catacombs: walls of stacked bones in some rooms",
		threat = "HIGH",
		radius = 45,
		model = "Dormeur",
		view = { yaw = 210, pitch = -18, zoom = 1.1 },
		description = "A wall of bone ends stacked like firewood, floor to ceiling, that rises and falls as if it were "
			.. "breathing. Grave goods lie at its foot. What lives inside is pale, starved and far too long: a spine "
			.. "of ten vertebrae, three pairs of thin arms bent up like a spider's knees, and a long head with no "
			.. "eyes and a jaw that never quite closes.",
		behaviour = "It is asleep. Noise near its wall wakes it a little at a time: running, chopping, mining, loud "
			.. "loot and toys, and talking (your microphone counts). Walking is nearly silent and crouching is silent. "
			.. "When the room goes quiet it settles again, and you can hear its breathing slow down.\n\nWake it fully "
			.. "and the wall bursts. It crawls out after whoever made the most noise, for about twenty seconds, never "
			.. "far from its wall. If it reaches you, you go down. Then it crawls back inside and sleeps.\n\nThe rings, "
			.. "crosses and coins at its feet are worth a lot. Take them quietly.",
		lore = "The quarrymen bricked up whatever they found in the deep galleries. The bones were stacked later, by someone who wanted it to stay asleep.",
	},
}

-- id -> entry, and each entry's position in the list
EntityRegistry.byId = {}
for i, e in ipairs(EntityRegistry.ENTRIES) do
	e.order = i
	EntityRegistry.byId[e.id] = e
end

function EntityRegistry.get(id)
	return EntityRegistry.byId[id]
end

-- "Brute,Dig" -> { Brute = true, Dig = true } (only ids in the registry)
function EntityRegistry.parse(text)
	local set = {}
	if typeof(text) == "string" then
		for id in string.gmatch(text, "[^,]+") do
			if EntityRegistry.byId[id] then
				set[id] = true
			end
		end
	end
	return set
end

EntityRegistry.ATTRIBUTE = "EntityIndex" -- on the Player: the ids they've discovered, comma separated
EntityRegistry.STATUS_ATTRIBUTE = "EntityIndexStatus" -- "Loading" | "Ready" | "Offline"
EntityRegistry.MODELS_FOLDER = "EntityModels" -- ReplicatedStorage > EntityModels (preview models)

return EntityRegistry
