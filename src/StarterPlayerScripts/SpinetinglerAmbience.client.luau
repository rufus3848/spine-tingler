--[[
	SPINETINGLER - Room ambience
	------------------------------------------------------------
	SETUP: LocalScript in StarterPlayer > StarterPlayerScripts (the game).

	In the catacomb rooms (not the dirt tunnels) a low, breathing drone sits
	under everything, and every so often a quiet sound comes from somewhere
	in the dark around you: a drip, wood creaking, something settling, chains,
	a whisper, a far-off moan. Each one comes from a random direction a fair
	way off, so you never quite know where. In the tunnels it all fades out.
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

-- is the player somewhere the ambience belongs? (in a catacomb room, alive, menu closed)
local function inRoom()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not (hum and hum.Health > 0) or playerGui:FindFirstChild("SpinetinglerMenu") then
		return false
	end
	local idx = player:GetAttribute("TombRoom")
	local room = typeof(idx) == "number" and rooms:FindFirstChild("Room_" .. idx)
	return room ~= nil and room:GetAttribute("RoomType") ~= "Dirt Tunnel"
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

-- a sound from somewhere in the dark, 18-40 studs away in a random direction
local function oneShot()
	local pick = ONE_SHOTS[math.random(#ONE_SHOTS)]
	local cam = workspace.CurrentCamera
	local a = math.random() * math.pi * 2
	local pos = cam.CFrame.Position + Vector3.new(math.cos(a), 0, math.sin(a)) * (18 + math.random() * 22) + Vector3.new(0, math.random() * 8 - 2, 0)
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
RunService.Heartbeat:Connect(function()
	local on = inRoom()
	setActive(on)
	if on and os.clock() >= nextShot then
		nextShot = os.clock() + GAP[1] + math.random() * (GAP[2] - GAP[1])
		oneShot()
	end
end)
