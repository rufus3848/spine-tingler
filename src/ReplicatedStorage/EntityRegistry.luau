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
			.. "One flash from the Priest's flashlight (F) straight into its face, in range and in plain sight, blinds it for two "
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
		description = "A tall stone statue of a cloaked figure, head bowed, twice your height. Awake, it wears a long "
			.. "mask of cracked clay with the jaw tied on, and there is only a throat behind it. Every time you look back it is standing in some new, worse pose.",
		behaviour = "Each stretch of catacombs from room 110 onward keeps one statue. Walk past its room and it wakes.\n\n"
			.. "It never takes a step while anyone is looking at it. Look away and it runs at you on wet, slapping feet, singing a "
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
		id = "Watcher",
		name = "THE WATCHER",
		file = "CASE 04",
		habitat = "The caves, every tenth room from room 60",
		threat = "SEVERE",
		radius = 50,
		model = "Watcher",
		view = { yaw = 180, pitch = -2, zoom = 1 },
		description = "Someone very old, wrapped in a grey cloak that has been rotting for longer than the tunnels have had a "
			.. "name. Bare black legs. Black threads trailing from the hem. Under the hood there is no face at all, only two "
			.. "small white lights, and steam.",
		behaviour = "You hear him first: a dying man's cough, right at your shoulder. Then your "
			.. "light goes out. When it comes back he is far down the tunnel, looking at you.\n\nStop. Don't move until "
			.. "he's gone: it is only four seconds. Every time the light fails, he is closer. You can look at him. You can't "
			.. "take a step, and neither can anyone with you.\n\nIf anybody does, he goes for "
			.. "all of you. He doesn't hurt you. He is only telling it where you are.",
		lore = "Nobody has found any sign that he is looking for something. He only seems to be checking.",
	},
	{
		id = "Demon",
		name = "THE DEMON",
		file = "CASE 05",
		habitat = "All of the caves, wherever the Watcher has been disturbed",
		threat = "LETHAL",
		radius = 55,
		model = "Demon",
		view = { yaw = 200, pitch = -4, zoom = 1 },
		description = "Taller than a man, starved to the bone, dead black skin dried tight over ribs and cords of muscle. A long, "
			.. "smooth skull with far too much mouth, two white pinprick eyes, and one arm that is nothing but a blade.",
		behaviour = "It comes when the Watcher calls it. It gets up off the floor behind you and it screams for five seconds. "
			.. "That is all the start you get. Run.\n\nIt always comes after you, however far you got, and it is faster than you "
			.. "are. Run the moment it screams, don't stop, and it loses you with its claws almost in your back. Wait, and it "
			.. "hunts you for longer, from closer.\n\nIf it catches you it drops out of sight, comes up into your face, and "
			.. "brings the blade down. You're down, and your team can revive you.",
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
		id = "Host",
		name = "THE HOST",
		file = "CASE 08",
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
		id = "Dormeur",
		name = "LE DORMEUR",
		file = "CASE 09",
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
	{
		id = "Observer",
		name = "THE OBSERVERS",
		file = "CASE 10",
		habitat = "Layer 2: Entrance",
		threat = "UNKNOWN",
		radius = 40,
		model = "Observer",
		view = { yaw = 200, pitch = -4, zoom = 1.05 },
		description = "Small, thin and wrong in the joints, a head shorter than you. Each one wears a broken piece of a "
			.. "carved stone face, and two faint lights look out from behind it.",
		behaviour = "They come out while you stand still or walk, never while you run. One leans round a corner. One hangs "
			.. "by its feet from the roof. One sits and rocks with its back to you. No two in a row are the same.\n\nThe ones you "
			.. "see are yours: nobody else can see them, however close they stand. Walk up to one and it is gone. Go off by "
			.. "yourself and they come more often.\n\nThey have never touched anybody. They only count. Every one you see "
			.. "brings you nearer to him, and the eighth is enough.",
		lore = "Two surveyors stood side by side and argued about what was at the end of the tunnel. Both were telling the truth.",
	},
	{
		id = "Asper",
		name = "ASPER",
		file = "CASE 11",
		habitat = "Layer 2: Entrance",
		threat = "LETHAL",
		radius = 40,
		model = "Asper",
		view = { yaw = 200, pitch = -4, zoom = 1 },
		description = "The Watcher of the deep tunnels. Tall, starved and the colour of the rock, with a long narrow jaw, "
			.. "raw gums and every tooth set apart from the next. He unfolds more than he stands up.",
		behaviour = "See eight of his observers and your mind goes. You slow down, your eyes can't be trusted, and he starts to "
			.. "come near: on the floor, along the walls, across the roof, or a few steps behind you until you turn round. "
			.. "What he shows you isn't real, and until five stone faces are awake he can't lay a hand on anyone.\n\nThe "
			.. "fifth face makes him angry. From then on everybody sees him and he hunts you one at a time. When he shows "
			.. "himself he stands dead still for two seconds. That is all the start you get: run, and don't stop to "
			.. "look. Stay close and he takes you. No guard and no axe will stop him, and the only way out is the well.",
		lore = "A scrap of paper turns up down there now and then. It says to stay together, and to travel in straight lines.",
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
