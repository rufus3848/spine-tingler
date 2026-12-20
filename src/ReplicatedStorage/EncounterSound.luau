--[[
	EncounterSound: plays the cave encounter's sounds (the Watcher, the Demon) on this screen.
	------------------------------------------------------------
	ModuleScript in ReplicatedStorage, used by WatcherClient and DemonClient. Which sounds, how loud and how they are
	layered is EncounterConfig.SOUNDS; this only plays them.

	They have their own volume group, so SpinetinglerVolume doesn't turn them down like it does the rest of the game,
	with a limiter on it: as loud as it goes without crackling. hush() turns everything ELSE in the game down, because
	what makes a scream loud is the silence before it.

	local s = EncounterSound.play("WatcherScare", SoundService, { late = 0.1 })   -- a part as parent = heard from there
	s:stop(0.2)      EncounterSound.hush(0, 0.3)      EncounterSound.thump()
]]

local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local ContentProvider = game:GetService("ContentProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local C = require(ReplicatedStorage:WaitForChild("EncounterConfig"))

local E = {}

local function group(name, parent, volume)
	local g = Instance.new("SoundGroup")
	g.Name = name
	g.Volume = volume
	g.Parent = parent
	return g
end
local dry = group("SpinetinglerEncounter", SoundService, C.LOUDNESS)
local limiter = Instance.new("CompressorSoundEffect")
limiter.Threshold, limiter.Ratio, limiter.Attack, limiter.Release, limiter.GainMakeup = -4, 20, 0.001, 0.08, 0
limiter.Parent = dry
local cave = group("SpinetinglerEncounterCave", dry, 1) -- for the layers marked `echo`
local reverb = Instance.new("ReverbSoundEffect")
reverb.DecayTime, reverb.Density, reverb.Diffusion, reverb.DryLevel, reverb.WetLevel = 3.2, 1, 1, 0, -7
reverb.Parent = cave

local Playing = {}
Playing.__index = Playing

-- stops it: dead at once, or faded out over `fade` seconds
function Playing:stop(fade)
	self.stopped = true
	for _, s in ipairs(self.sounds) do
		if fade and fade > 0 and s.Parent then
			TweenService:Create(s, TweenInfo.new(fade), { Volume = 0 }):Play()
			task.delay(fade, s.Destroy, s)
		else
			s:Destroy()
		end
	end
	table.clear(self.sounds)
end

-- o: volume, speed (both multiply), late (seconds it should already have been going), near / far (studs)
function E.play(name, parent, o)
	o = o or {}
	local self = setmetatable({ sounds = {} }, Playing)
	for _, l in ipairs(C.SOUNDS[name]) do
		local speed = (l.speed or 1) * (o.speed or 1)
		local wait = (l.delay or 0) - (o.late or 0)
		local function go()
			if self.stopped or not parent.Parent then
				return
			end
			local s = Instance.new("Sound")
			s.Name = name
			s.SoundId = "rbxassetid://" .. l[1]
			s.Volume = l[2] * (o.volume or 1)
			s.PlaybackSpeed = speed
			s.Looped = l.looped == true
			s.SoundGroup = l.echo and cave or dry
			s.RollOffMode = Enum.RollOffMode.InverseTapered
			s.RollOffMinDistance, s.RollOffMaxDistance = o.near or 12, o.far or 220
			s.TimePosition = (l.start or 0) + math.max(0, -wait) * speed
			s.Parent = parent
			s:Play()
			table.insert(self.sounds, s)
			if l.length then
				task.delay(l.length + math.min(0, wait), s.Destroy, s) -- (cut dead: the silence after it is part of it)
			elseif not s.Looped then
				s.Ended:Once(function()
					s:Destroy()
				end)
			end
		end
		if wait > 0.01 then
			task.delay(wait, go)
		elseif not l.length or l.length > -wait then
			go()
		end
	end
	return self
end

-- everything else in the game: 0 = silent, 1 = back to normal. Comes back by itself if nobody gives it back
local normal, hushes = nil, 0
function E.hush(level, time)
	local master = SoundService:FindFirstChild("SpinetinglerMaster")
	if not master then
		return
	end
	normal = normal or master.Volume
	hushes += 1
	local mine = hushes
	TweenService:Create(master, TweenInfo.new(time or 0.3), { Volume = normal * level }):Play()
	if level < 1 then
		task.delay(45, function()
			if hushes == mine then
				E.hush(1, 1)
			end
		end)
	end
end

-- the hit, in their hands: controllers and phones
function E.thump()
	pcall(function()
		local h = Instance.new("HapticEffect")
		h.Type = Enum.HapticEffectType.GameplayExplosion
		h.Parent = workspace
		h:Play()
		task.delay(2, h.Destroy, h)
	end)
end

-- every recording, held in memory from the start (kept in the game: dropped, they'd be loaded again, late)
function E.preload()
	local held = Instance.new("Folder")
	held.Name = "EncounterPreload"
	for _, layers in pairs(C.SOUNDS) do
		for _, l in ipairs(layers) do
			local id = "rbxassetid://" .. l[1]
			if not held:FindFirstChild(id) then
				local s = Instance.new("Sound")
				s.Name, s.SoundId, s.SoundGroup = id, id, dry
				s.Parent = held
			end
		end
	end
	held.Parent = SoundService
	pcall(ContentProvider.PreloadAsync, ContentProvider, held:GetChildren())
end

return E
