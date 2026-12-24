--[[
	NoveltyConfig: what the funny things do when you use them (click / tap / R2 with one in your hands).
	------------------------------------------------------------
	ModuleScript in ReplicatedStorage (the game). The pieces themselves (name, value, rarity, model, icon) are the
	"Novelty" lines of QuotaConfig.LOOT; NoveltyService (server) checks each use, ItemFxClient plays it on every screen.

	  sound, volume, speed   what it plays            lasts   seconds it goes on for (using it again stops it early)
	  gap     seconds before it can be used again     noise   studs creatures hear it from (nil: they don't care)
	  pose    how it's held: "play" (violin), "raise", "shake", "swing", "squeeze", "crank", "ear"
	  spin    turns a second of the model's Spin part, Key turns the Key part
	  place   it stands on the floor while it plays, and you pick it up again
]]

local NoveltyConfig = {}

--// CONFIG ------------------------------------------------------
NoveltyConfig.HEARD = 90 -- studs: past this nobody hears the sound
NoveltyConfig.PER_ROOM = 0.16 -- chance of one lying in a room (x the difficulty's supplies)
NoveltyConfig.FROM_ROOM = 2

NoveltyConfig.ITEMS = {
	violin = { sound = "rbxassetid://1847236390", volume = 0.8, lasts = 6, gap = 1, noise = 60, pose = "play" },
	gramophone = { sound = "rbxassetid://9118083554", volume = 0.8, lasts = 45, gap = 2, noise = 80, spin = 1.3, place = true },
	duck = { sound = "rbxassetid://9125994570", volume = 1, lasts = 0.7, gap = 0.6, noise = 40, pose = "squeeze" },
	clownhorn = { sound = "rbxassetid://3722232094", volume = 0.9, lasts = 1, gap = 1, noise = 70, pose = "squeeze" },
	mouse = { sound = "rbxassetid://9120219923", volume = 0.8, lasts = 5, gap = 1.5, pose = "crank", key = 1.5 },
	alarmclock = { sound = "rbxassetid://119790184191001", volume = 0.7, lasts = 5, gap = 2, noise = 90, pose = "shake" },
	musicbox = { sound = "rbxassetid://9117040377", volume = 0.8, lasts = 5, gap = 1.5, pose = "crank", spin = 0.4, key = 0.8 },
	toyphone = { sound = "rbxassetid://9114567026", volume = 0.6, lasts = 4, gap = 2, noise = 35, pose = "ear", spin = 0.6 },
	doll = { sound = "rbxassetid://9113785147", volume = 0.7, speed = 0.8, lasts = 1.6, gap = 2.5, pose = "raise" },
	bell = { sound = "rbxassetid://9113584742", volume = 0.7, lasts = 4, gap = 1.5, noise = 110, pose = "shake" },
	cone = { pose = "raise", lasts = 1.2, gap = 1.5 },
	hammer = { sound = "rbxassetid://9125994773", volume = 1, speed = 0.9, lasts = 0.6, gap = 0.7, noise = 25, pose = "swing" },
	figurine = { sound = "rbxassetid://9120224646", volume = 0.7, lasts = 4, gap = 1.5, pose = "raise", spin = 1.2 },
	pocketwatch = { sound = "rbxassetid://4940109913", volume = 0.7, lasts = 2, gap = 1, pose = "raise" },
	gnome = { sound = "rbxassetid://103108520866678", volume = 0.7, speed = 0.62, lasts = 2.4, gap = 3, noise = 30, pose = "shake" },
	whoopee = { sound = "rbxassetid://138132180123464", volume = 0.9, lasts = 0.9, gap = 0.9, noise = 30, pose = "squeeze" },
}
--// END CONFIG --------------------------------------------------

return NoveltyConfig
