--[[
	AsperSound: plays Asper's sounds on this screen (which ones, how loud, how far: AsperConfig.SOUNDS and MIX).
	------------------------------------------------------------
	ModuleScript in ReplicatedStorage, client only. His recordings are many to a file: each plays only its own stretch of it.
	His own group in the game's master, with the reverb of a narrow stone passage, so the volume setting works on him too.

	AsperSound.play("Breath", part or attachment or Vector3, { i = which, volume = x, speed = x, muffled = 0-1 })     nil as place = in your head
]]

local SoundService = game:GetService("SoundService")
local Debris = game:GetService("Debris")
local ContentProvider = game:GetService("ContentProvider")
local C = require(script.Parent:WaitForChild("AsperConfig"))

local A = {}
local rng, last = Random.new(), {}

local group
function A.group()
	if not group then
		group = Instance.new("SoundGroup")
		group.Name = "AsperRoom"
		group.Parent = SoundService:WaitForChild("SpinetinglerMaster", 10) or SoundService
		local r = Instance.new("ReverbSoundEffect")
		r.DecayTime, r.Density, r.Diffusion, r.DryLevel, r.WetLevel = 1.7, 1, 0.7, 0, -11
		r.Parent = group
	end
	return group
end

function A.play(kind, place, o)
	o = o or {}
	local list = kind == "Whisper" and C.WHISPERS or C.SOUNDS[kind]
	local i = o.i or rng:NextInteger(1, #list)
	if not o.i and #list > 1 and i == last[kind] then
		i = i % #list + 1
	end
	last[kind] = i
	local d, mix = list[i], C.MIX[kind]
	local at = place
	if typeof(place) == "Vector3" then
		at = Instance.new("Attachment")
		at.WorldPosition = place
		at.Parent = workspace.Terrain
		Debris:AddItem(at, d[3] + 3)
	end
	local s = Instance.new("Sound")
	s.Name = "Asper" .. kind
	s.SoundId = "rbxassetid://" .. d[1]
	s.PlaybackRegionsEnabled = true
	s.PlaybackRegion = NumberRange.new(d[2], d[2] + d[3])
	s.Volume = mix[1] * (o.volume or 1)
	s.PlaybackSpeed = o.speed or 1
	s.SoundGroup = A.group()
	if at then
		s.RollOffMode = Enum.RollOffMode.InverseTapered
		s.RollOffMinDistance, s.RollOffMaxDistance = mix[2] or 6, mix[3] or 80
	end
	if o.muffled and o.muffled > 0 then
		local eq = Instance.new("EqualizerSoundEffect")
		eq.HighGain, eq.MidGain, eq.LowGain = -26 * o.muffled, -8 * o.muffled, 1
		eq.Parent = s
	end
	s.Parent = at or SoundService
	s:Play()
	Debris:AddItem(s, d[3] / s.PlaybackSpeed + 1.5)
	return s
end

-- held in memory from the start: a sound first asked for when it's needed comes late
function A.preload()
	local held = Instance.new("Folder")
	held.Name = "AsperPreload"
	for _, id in { C.WHISPERS[1][1], C.SOUNDS.Breath[1][1], C.LOOP } do
		local s = Instance.new("Sound")
		s.SoundId, s.SoundGroup = "rbxassetid://" .. id, A.group()
		s.Parent = held
	end
	held.Parent = SoundService
	pcall(ContentProvider.PreloadAsync, ContentProvider, held:GetChildren())
end

return A
