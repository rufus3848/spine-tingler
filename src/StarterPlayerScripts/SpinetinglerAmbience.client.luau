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
	and turns brown, and the sounds are close by: water dripping, old timbers
	creaking, earth shifting and settling around you.

	In the Stone Maze (room 200) cold wind moans down the corridors, the
	fog closes in grey, and the walls creak, settle and scratch. Some of that
	scratching is just the stone. Some of it is the Wall Crawler, moving
	through the walls (its real position, from workspace.WallCrawler).
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")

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

-- the caves { id, volume, slowest, fastest playback }
local CAVE_GAP = { 4, 10 }
local CAVE_SHOTS = {
	{ "rbxassetid://9126190654", 0.45, 0.8, 1 }, -- drips
	{ "rbxassetid://9126190343", 0.45, 0.8, 1 },
	{ "rbxassetid://9120838740", 0.3, 0.35, 0.5 }, -- a timber prop groaning
	{ "rbxassetid://9126239755", 0.3, 0.35, 0.5 }, -- earth settling
	{ "rbxassetid://9120839552", 0.25, 0.3, 0.45 },
}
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
local CRAWLER_SCRATCH_GAP = { 6, 14 } -- seconds between scratches from where the Wall Crawler really is
local CRAWLER_SCRATCH_RANGE = 60 -- only heard within this many studs

local beds = {}
for _, b in ipairs(BED) do
	local s = Instance.new("Sound")
	s.Name = "AmbienceBed"
	s.SoundId = b.id
	s.Looped = true
	s.PlaybackSpeed = b.speed
	s.Volume = 0
	s.Parent = game:GetService("SoundService") -- (not PlayerGui: that is emptied on every respawn)
	s:Play()
	table.insert(beds, { sound = s, volume = b.volume })
end
local mazeBeds = {}
for _, b in ipairs(MAZE_BED) do
	local s = Instance.new("Sound")
	s.Name = "MazeAmbienceBed"
	s.SoundId = b.id
	s.Looped = true
	s.PlaybackSpeed = b.speed
	s.Volume = 0
	s.Parent = game:GetService("SoundService")
	s:Play()
	table.insert(mazeBeds, { sound = s, volume = b.volume })
end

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
	return room:GetAttribute("RoomType") == "Dirt Tunnel" and "cave" or "stone"
end

-- the air: tweened between the catacombs and the caves
local Lighting = game:GetService("Lighting")
local stoneAir
local airNow = "stone"
local function setAir(kind) -- "stone", "cave", "maze" or "mansion"
	if kind == airNow then
		return
	end
	local atmo, grade = Lighting:FindFirstChild("TombAtmosphere"), Lighting:FindFirstChild("TombGrade")
	if not (atmo and grade) then
		return
	end
	stoneAir = stoneAir or { fogEnd = Lighting.FogEnd, density = atmo.Density, haze = atmo.Haze, color = atmo.Color, tint = grade.TintColor }
	airNow = kind
	local a = (kind == "cave" and CAVE_AIR) or (kind == "maze" and MAZE_AIR) or (kind == "mansion" and MANSION_AIR) or stoneAir
	local info = TweenInfo.new(kind ~= "stone" and 3 or 4)
	TweenService:Create(Lighting, info, { FogEnd = a.fogEnd }):Play()
	TweenService:Create(atmo, info, { Density = a.density, Haze = a.haze, Color = a.color }):Play()
	TweenService:Create(grade, info, { TintColor = a.tint }):Play()
end

local active = false
local function setActive(on)
	if on == active then
		return
	end
	active = on
	for _, b in ipairs(beds) do
		TweenService:Create(b.sound, TweenInfo.new(on and 4 or 2.5), { Volume = on and b.volume * BED_VOLUME or 0 }):Play()
	end
end
local mazeActive = false
local function setMazeActive(on)
	if on == mazeActive then
		return
	end
	mazeActive = on
	for _, b in ipairs(mazeBeds) do
		TweenService:Create(b.sound, TweenInfo.new(on and 4 or 2.5), { Volume = on and b.volume * BED_VOLUME or 0 }):Play()
	end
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
	s.Parent = holder
	s:Play()
	Debris:AddItem(holder, 30)
end

local nextShot = os.clock() + GAP[1]
local nextScratch = 0
RunService.Heartbeat:Connect(function()
	local z = zone()
	setActive(z == "stone")
	setMazeActive(z == "maze" or z == "mansion")
	setAir((z == "cave" and "cave") or (z == "maze" and "maze") or (z == "mansion" and "mansion") or "stone")
	if z and os.clock() >= nextShot then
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
