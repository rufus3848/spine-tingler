--[[
	SPINETINGLER - The modification room's radio (LOBBY place)
	------------------------------------------------------------
	ModuleScript in ReplicatedStorage (the LOBBY place). THE ONE PLACE TO CHANGE THE RADIO'S MUSIC.
	Read by ModRoomServer (which track is on, when the next one starts) and ModRoomClient (plays it
	from the radio's speaker, so it is spatial and only heard near the radio).

	- Add a track: add a line to TRACKS. Remove one: delete its line. Reorder: move the lines.
	- Ids must be Roblox audio this experience may play. The APM ones below are Roblox's licensed
	  library: free for every experience. Your own uploads work too (upload them with the game's owner).
	- The player's MUSIC setting (lobby SETTINGS) scales VOLUME on their own screen.
]]

local RadioConfig = {}

RadioConfig.TRACKS = {
	{ id = 1841070181, name = "Into a Groove" },
	{ id = 1841067510, name = "Sunshine People" },
	{ id = 1841069706, name = "Daring Disco" },
	{ id = 1841068048, name = "Just One More" },
	{ id = 1841067508, name = "Starburst" },
}

RadioConfig.DEFAULT_TRACK = 1 -- the track it starts on when the server starts (if SHUFFLE is off)
RadioConfig.SHUFFLE = false -- true: a random next track (never the same one twice in a row)
RadioConfig.START_ON = true -- is the radio playing when the server starts?

RadioConfig.VOLUME = 0.55 -- at the radio (the MUSIC setting FULL); it fades with distance
RadioConfig.HEAR_FROM = 7 -- studs: full volume this close
RadioConfig.HEAR_TO = 48 -- studs: silent beyond this (the room is ~40 across, so the corridor hears it faintly)
RadioConfig.TONE = { low = -4, mid = 1.5, high = -7 } -- a small speaker's sound (dB); all 0 = studio sound
RadioConfig.GAP = 1.2 -- seconds of quiet between tracks

assert(#RadioConfig.TRACKS > 0 and RadioConfig.TRACKS[RadioConfig.DEFAULT_TRACK], "RadioConfig: DEFAULT_TRACK must be one of TRACKS")

return RadioConfig
