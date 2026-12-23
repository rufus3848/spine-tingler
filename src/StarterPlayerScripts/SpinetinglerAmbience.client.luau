--[[
	SPINETINGLER - Room ambience
	------------------------------------------------------------
	SETUP: LocalScript in StarterPlayer > StarterPlayerScripts (the game).

	In the catacomb rooms (not the dirt tunnels) a low, breathing drone sits
	under everything, and every so often a quiet sound comes from somewhere
	in the dark around you: a drip, wood creaking, something settling, chains,
	a whisper, a far-off moan. Each one comes from a random direction a fair
	way off, so you never quite know where.

	In the dirt caves that fades out and the air closes in: the fog comes nearer
	and turns brown, water drips, old timbers creak, earth settles. And there's a man
	down there losing his mind. You never see him. He mutters, laughs, sobs, coughs,
	always somewhere behind you, so quiet you're not sure you heard it. The longer you
	stay, the closer he gets and the less he stops, until it's all at once, round your
	head. Then nothing at all for a while, and it starts again. The Watcher's own
	cough is made to hide among these (EncounterConfig), and every so often
	his EXACT cough comes from the exact same place, and nobody comes.

	In the Stone Maze (room 200) cold wind moans down the corridors, the
	fog closes in grey, and the walls creak, settle and scratch. Some of that
	scratching is just the stone. Some of it is the Wall Crawler, moving
	through the walls (its real position, from workspace.WallCrawler).
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")
local SoundService = game:GetService("SoundService")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Encounter = require(ReplicatedStorage:WaitForChild("EncounterConfig"))
local EncounterSound = require(ReplicatedStorage:WaitForChild("EncounterSound"))

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local rooms = workspace:WaitForChild("TombRooms")

local BED_VOLUME = 1 -- master volume of the drone (each layer has its own below)
local GAP = { 7, 16 } -- seconds between the little sounds

-- the drone: quiet layers that loop
local BED = {
	{ id = "rbxassetid://9112863181", volume = 0.14, speed = 0.75 }, -- deep rumbling breaths
	{ id = "rbxassetid://9114244667", volume = 0.08, speed = 0.6 }, -- airy, washy low end
}

-- the little sounds { id, volume, slowest, fastest playback }
local ONE_SHOTS = {
	{ "rbxassetid://9126190654", 0.35, 0.9, 1.05 }, -- drips
	{ "rbxassetid://9126190343", 0.35, 0.85, 1 },
	{ "rbxassetid://9120838740", 0.25, 0.45, 0.6 }, -- old wood creaking (slowed into a groan)
	{ "rbxassetid://9120839552", 0.22, 0.4, 0.55 },
	{ "rbxassetid://9126239755", 0.18, 0.5, 0.7 }, -- something heavy settling
	{ "rbxassetid://9117906985", 0.2, 0.7, 0.9 }, -- chains
	{ "rbxassetid://2643071410", 0.16, 0.85, 1 }, -- whispers
	{ "rbxassetid://9125490326", 0.14, 0.45, 0.6 }, -- a far-off moan
	{ "rbxassetid://9120494643", 0.12, 0.8, 0.95 }, -- slow breathing, close
}

-- the caves { id, volume, slowest, fastest playback }. All of it QUIET: you should have to listen for it
local CAVE_BED = {
	{ id = "rbxassetid://9112840575", volume = 0.35, speed = 0.7 }, -- something very low, and wrong
	{ id = "rbxassetid://9112863325", volume = 0.18, speed = 0.65 }, -- the rock breathing
}
local CAVE_GAP = { 5, 11 }
local CAVE_SHOTS = {
	{ "rbxassetid://9126190654", 0.25, 0.8, 1 }, -- drips
	{ "rbxassetid://9126190343", 0.3, 0.8, 1 },
	{ "rbxassetid://9120838740", 1.4, 0.35, 0.5 }, -- a timber prop groaning
	{ "rbxassetid://9126239755", 0.7, 0.35, 0.5 }, -- earth settling
	{ "rbxassetid://9120839552", 1.2, 0.3, 0.45 },
	{ "rbxassetid://9118633669", 0.3, 0.8, 1 }, -- stones shifting, as if under a foot
	{ "rbxassetid://9114229142", 0.8, 0.7, 0.85 }, -- air moving, far down
}
-- the man in the caves: what he does, { id, volume, slowest, fastest }
local MAD = {
	{ "rbxassetid://9126165262", 1, 0.8, 0.95 }, -- talking to himself, no words you can make out
	{ "rbxassetid://9126166220", 0.8, 0.8, 0.95 },
	{ "rbxassetid://9126166225", 0.8, 0.75, 0.95 },
	{ "rbxassetid://9126165595", 0.7, 0.8, 0.95 },
	{ "rbxassetid://9126166224", 0.8, 0.75, 0.9 },
	{ "rbxassetid://9114571613", 0.9, 0.7, 0.85 }, -- a breathy laugh
	{ "rbxassetid://9114572131", 0.2, 0.65, 0.8 },
	{ "rbxassetid://9114571779", 1, 0.65, 0.8 },
	{ "rbxassetid://9113996909", 0.5, 0.65, 0.75 }, -- sobbing
	{ "rbxassetid://9125572110", 0.35, 0.8, 0.9 }, -- panting, frightened
	{ "rbxassetid://9116448654", 0.6, 0.8, 0.9 }, -- coughing (so a cough down here isn't always the Watcher)
	{ "rbxassetid://9113948545", 0.2, 0.8, 0.9 },
}
local MAD_CLOSE = { -- right behind your head, barely there
	{ "rbxassetid://9126213744", 0.35, 0.75, 0.9 }, -- whispers with no words in them
	{ "rbxassetid://9126214321", 0.4, 0.75, 0.9 },
	{ "rbxassetid://9126213993", 0.45, 0.75, 0.9 },
	{ "rbxassetid://9114573103", 1, 0.9, 1 }, -- a breath out
}
local MAD_GAP = { 11, 4 } -- seconds between them: when you've just come in, and at his worst (about; never regular)
local MAD_FAR = { 34, 9 } -- studs away: the same
local MAD_TIME = 80 -- seconds from calm to his worst
local MAD_LOUD = 1.7 -- how loud he is (all of him: keep it under the Watcher's cough)
local MAD_CLOSE_CHANCE = 0.22 -- how often it's right behind you instead
local FALSE_COUGH = { 18, 40 } -- seconds between false alarms: the Watcher's own cough, with no Watcher
local MAD_FIT = 5 -- how many at once when he breaks
local MAD_SILENCE = { 9, 15 } -- and then nothing, not even the drone, for this long
-- how the air looks in the caves (the catacomb look is whatever the server set)
local CAVE_AIR = {
	fogEnd = 42,
	density = 0.58,
	haze = 2.8,
	color = Color3.fromRGB(34, 25, 17),
	tint = Color3.fromRGB(238, 224, 205),
}

-- the Stone Maze { id, volume, slowest, fastest playback }
local MAZE_GAP = { 5, 12 }
local MAZE_BED = {
	{ id = "rbxassetid://9114625552", volume = 0.22, speed = 0.8 }, -- eerie wind down the corridors
	{ id = "rbxassetid://9113586681", volume = 0.06, speed = 0.7 }, -- a low breathing tone
}
local MAZE_SHOTS = {
	{ "rbxassetid://9113926672", 0.2, 0.5, 0.7 }, -- distant scratching on stone
	{ "rbxassetid://9120634046", 0.14, 0.5, 0.65 }, -- something clawing, far off
	{ "rbxassetid://9116327919", 0.3, 0.55, 0.75 }, -- stone creaking and settling
	{ "rbxassetid://9118690959", 0.25, 0.5, 0.7 }, -- a loose stone dropping somewhere
	{ "rbxassetid://9126239755", 0.25, 0.4, 0.55 }, -- something heavy settling
}
local MAZE_AIR = { -- (the maze is wide and tall: the fog sits further off, cold and blue-grey; the oil lamps are the warmth)
	fogEnd = 95,
	density = 0.3,
	haze = 1.6,
	color = Color3.fromRGB(22, 26, 34),
	tint = Color3.fromRGB(212, 222, 240), -- cold
}
-- the Abandoned Mansion: warm, dusty, lantern-lit, a light haze (uses the maze's wind and one-shots)
local MANSION_AIR = {
	fogEnd = 70,
	density = 0.42,
	haze = 2.2,
	color = Color3.fromRGB(40, 30, 22),
	tint = Color3.fromRGB(240, 222, 200), -- old wood and candlelight
}
-- Layer 2, the Deep Catacombs: its air only (all its sound is DeepClient's)
local DEEP_AIR = require(ReplicatedStorage:WaitForChild("DeepConfig")).AIR
local CRAWLER_SCRATCH_GAP = { 6, 14 } -- seconds between scratches from where the Wall Crawler really is
local CRAWLER_SCRATCH_RANGE = 60 -- only heard within this many studs

-- a set of looping layers, silent until it's switched on
local function makeBed(name, layers)
	local set = { on = false }
	for _, b in ipairs(layers) do
		local s = Instance.new("Sound")
		s.Name = name
		s.SoundId = b.id
		s.Looped = true
		s.PlaybackSpeed = b.speed
		s.Volume = 0
		s.Parent = SoundService -- (not PlayerGui: that is emptied on every respawn)
		s:Play()
		table.insert(set, { sound = s, volume = b.volume })
	end
	return set
end
local function setBed(set, on)
	if on == set.on then
		return
	end
	set.on = on
	for _, b in ipairs(set) do
		TweenService:Create(b.sound, TweenInfo.new(on and 4 or 2.5), { Volume = on and b.volume * BED_VOLUME or 0 }):Play()
	end
end
local stoneBed = makeBed("AmbienceBed", BED)
local caveBed = makeBed("CaveAmbienceBed", CAVE_BED)
local mazeBed = makeBed("MazeAmbienceBed", MAZE_BED)

-- where is the player? "stone" (a catacomb room), "cave", or nil (dead, menu open)
local function zone()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not (hum and hum.Health > 0) or playerGui:FindFirstChild("SpinetinglerMenu") then
		return nil
	end
	local idx = player:GetAttribute("TombRoom")
	local room = typeof(idx) == "number" and rooms:FindFirstChild("Room_" .. idx)
	if not room then
		return nil
	end
	if room:GetAttribute("Biome") == "Maze" then
		return "maze"
	end
	if room:GetAttribute("Biome") == "Mansion" then
		return "mansion"
	end
	if room:GetAttribute("Biome") == "Catacombs" then
		return "deep"
	end
	return room:GetAttribute("RoomType") == "Dirt Tunnel" and "cave" or "stone"
end

-- the air: tweened between the catacombs and the caves
local Lighting = game:GetService("Lighting")
local stoneAir
local airNow = "stone"
local nextShot = os.clock() + GAP[1]
local function setAir(kind) -- "stone", "cave", "maze" or "mansion"
	if kind == airNow then
		return
	end
	local atmo, grade = Lighting:FindFirstChild("TombAtmosphere"), Lighting:FindFirstChild("TombGrade")
	if not (atmo and grade) then
		return
	end
	stoneAir = stoneAir or { fogEnd = Lighting.FogEnd, density = atmo.Density, haze = atmo.Haze, color = atmo.Color, tint = grade.TintColor, ambient = Lighting.Ambient, exposure = Lighting.ExposureCompensation }
	airNow = kind
	local a = (kind == "cave" and CAVE_AIR) or (kind == "maze" and MAZE_AIR) or (kind == "mansion" and MANSION_AIR) or (kind == "deep" and DEEP_AIR) or stoneAir
	local info = TweenInfo.new(kind ~= "stone" and 3 or 4)
	local ambient = a.ambient or stoneAir.ambient
	TweenService:Create(Lighting, info, { FogEnd = a.fogEnd, Ambient = ambient, OutdoorAmbient = ambient, ExposureCompensation = a.exposure or stoneAir.exposure }):Play()
	TweenService:Create(atmo, info, { Density = a.density, Haze = a.haze, Color = a.color }):Play()
	TweenService:Create(grade, info, { TintColor = a.tint }):Play()
end

-- a sound from somewhere in the dark, in a random direction:
-- 18-40 studs away in the catacombs, close by (5-17) in the caves
local function oneShot(z, at, pickOverride)
	local cave = z == "cave"
	local list = (cave and CAVE_SHOTS) or ((z == "maze" or z == "mansion") and MAZE_SHOTS) or ONE_SHOTS
	local pick = pickOverride or list[math.random(#list)]
	local cam = workspace.CurrentCamera
	local a = math.random() * math.pi * 2
	local dist = (cave and 5 + math.random() * 12) or ((z == "maze" or z == "mansion") and 14 + math.random() * 22) or 18 + math.random() * 22
	local pos = at or cam.CFrame.Position + Vector3.new(math.cos(a), 0, math.sin(a)) * dist + Vector3.new(0, math.random() * 8 - 2, 0)
	local holder = Instance.new("Part")
	holder.Name = "AmbienceSource"
	holder.Anchored = true
	holder.CanCollide = false
	holder.CanQuery = false
	holder.CanTouch = false
	holder.Transparency = 1
	holder.Size = Vector3.new(0.2, 0.2, 0.2)
	holder.Position = pos
	holder.Parent = workspace
	local s = Instance.new("Sound")
	s.SoundId = pick[1]
	s.Volume = pick[2]
	s.PlaybackSpeed = pick[3] + math.random() * (pick[4] - pick[3])
	s.RollOffMode = Enum.RollOffMode.InverseTapered
	s.RollOffMinDistance = 10
	s.RollOffMaxDistance = 90
	if cave then -- (with the tunnels' echo on it, and the further off, the duller)
		s.SoundGroup = SoundService:FindFirstChild("SpinetinglerSFXRoom", true)
		local eq = Instance.new("EqualizerSoundEffect")
		eq.LowGain, eq.MidGain = 0, 0
		eq.HighGain = -math.clamp((pos - cam.CFrame.Position).Magnitude * 0.7, 0, 20)
		eq.Parent = s
	end
	s.Parent = holder
	s:Play()
	Debris:AddItem(holder, 30)
end

--// THE MAN IN THE CAVES -------------------------------------------------
local mad = { nerve = 0, nextAt = 0, quietUntil = 0, coughAt = 0, last = nil }

-- one sound from him: behind you (never where you're looking), or right at your ear
local function madSound(close)
	local list = close and MAD_CLOSE or MAD
	local pick
	repeat
		pick = list[math.random(#list)]
	until pick ~= mad.last
	mad.last = pick
	local dist = close and 1.5 + math.random() * 1.5 or MAD_FAR[1] + (MAD_FAR[2] - MAD_FAR[1]) * mad.nerve + math.random() * 6
	local cam = workspace.CurrentCamera.CFrame
	local back = -cam.LookVector * Vector3.new(1, 0, 1)
	back = CFrame.Angles(0, math.rad(math.random(-75, 75)), 0):VectorToWorldSpace(back.Magnitude > 0.05 and back.Unit or Vector3.zAxis)
	oneShot("cave", cam.Position + back * dist, { pick[1], pick[2] * MAD_LOUD, pick[3], pick[4] })
end

-- the Watcher's cough, exactly as he does it (same recordings, same place, same loudness). Not while he's really here
local function falseCough()
	if workspace:FindFirstChild("WatcherCoughAt") or #CollectionService:GetTagged("Demon") > 0 then
		return
	end
	local mouth = Instance.new("Part")
	mouth.Name = "FalseCoughAt"
	mouth.Size = Vector3.new(0.2, 0.2, 0.2)
	mouth.Transparency = 1
	mouth.Anchored, mouth.CanCollide, mouth.CanQuery, mouth.CanTouch = true, false, false, false
	mouth.Parent = workspace
	local at = CFrame.new(Encounter.COUGH_AT * Vector3.new(math.random() < 0.5 and -1 or 1, 1, 1))
	mouth.CFrame = workspace.CurrentCamera.CFrame * at
	EncounterSound.play("WatcherCough", mouth)
	local follow = RunService.RenderStepped:Connect(function() -- (it stays behind you as you turn, like his)
		mouth.CFrame = workspace.CurrentCamera.CFrame * at
	end)
	task.delay(4, function()
		follow:Disconnect()
		mouth:Destroy()
	end)
end

local function madness(now, dt)
	if now < mad.quietUntil then
		return
	end
	if now >= mad.coughAt then
		mad.coughAt = now + FALSE_COUGH[1] + math.random() * (FALSE_COUGH[2] - FALSE_COUGH[1])
		falseCough()
	end
	setBed(caveBed, true)
	mad.nerve = math.min(1, mad.nerve + dt / MAD_TIME)
	if now < mad.nextAt then
		return
	end
	if mad.nerve >= 1 then
		-- he breaks: everything at once, all round your head, and then nothing
		for i = 1, MAD_FIT do
			task.delay((i - 1) * 0.45 + math.random() * 0.3, madSound, i % 2 == 0)
		end
		local silence = MAD_FIT * 0.45 + 2
		mad.nerve = 0
		mad.quietUntil = now + silence + MAD_SILENCE[1] + math.random() * (MAD_SILENCE[2] - MAD_SILENCE[1])
		mad.nextAt = mad.quietUntil + 3
		nextShot = mad.quietUntil + 1
		task.delay(silence, function()
			setBed(caveBed, false)
			for _, p in ipairs(workspace:GetChildren()) do
				if p.Name == "AmbienceSource" then
					p:Destroy() -- (cut off mid-word)
				end
			end
		end)
		return
	end
	mad.nextAt = now + (MAD_GAP[1] + (MAD_GAP[2] - MAD_GAP[1]) * mad.nerve) * (0.5 + math.random())
	madSound(math.random() < MAD_CLOSE_CHANCE)
end

local nextScratch = 0
RunService.Heartbeat:Connect(function(dt)
	local z = zone()
	setBed(stoneBed, z == "stone")
	setBed(mazeBed, z == "maze" or z == "mansion")
	if z == "cave" then
		madness(os.clock(), dt)
	else
		setBed(caveBed, false)
		mad.nerve, mad.quietUntil, mad.nextAt = 0, 0, os.clock() + 6
		mad.coughAt = os.clock() + FALSE_COUGH[1]
	end
	setAir((z == "cave" and "cave") or (z == "maze" and "maze") or (z == "mansion" and "mansion") or (z == "deep" and "deep") or "stone")
	if z and z ~= "deep" and os.clock() >= nextShot then
		local gap = (z == "cave" and CAVE_GAP) or ((z == "maze" or z == "mansion") and MAZE_GAP) or GAP
		nextShot = os.clock() + gap[1] + math.random() * (gap[2] - gap[1])
		oneShot(z)
	end
	-- the Wall Crawler scratching its way through the walls toward you
	if z == "maze" and os.clock() >= nextScratch then
		nextScratch = os.clock() + CRAWLER_SCRATCH_GAP[1] + math.random() * (CRAWLER_SCRATCH_GAP[2] - CRAWLER_SCRATCH_GAP[1])
		local crawler = workspace:FindFirstChild("WallCrawler")
		local lurk = crawler and crawler:GetAttribute("Lurk")
		local cam = workspace.CurrentCamera
		if typeof(lurk) == "Vector3" and crawler:GetAttribute("State") == "Lurking" and (lurk - cam.CFrame.Position).Magnitude < CRAWLER_SCRATCH_RANGE then
			oneShot(z, lurk + Vector3.new(0, 3, 0), MAZE_SHOTS[math.random(1, 2)])
		end
	end
end)
