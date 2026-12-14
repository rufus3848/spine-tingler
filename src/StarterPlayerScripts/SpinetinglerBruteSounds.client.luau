--[[
	SPINETINGLER - Heartbeat while chased + sting when the brute stares
	------------------------------------------------------------
	SETUP:
	Insert a LocalScript into StarterPlayer > StarterPlayerScripts, name it
	SpinetinglerBruteSounds, and paste this whole file in.

	WHAT IT DOES:
	- HEARTBEAT: starts when the brute is chasing you. It beats faster and
	  louder the closer it gets, and slows down and fades once you lose it.
	- STARE SOUND: a low hit plus a shriek every time you get a clear line of sight
	  to the brute (barricades don't block it; walls do).

	SOUNDS:
	With the ids left empty it uses Roblox's built-in bass sound, slowed down
	and layered, so it works straight away. For a much better result, upload
	heartbeat.wav and stare_sting.wav (included with this script) at
	create.roblox.com > Creator Hub > Audio, and paste YOUR ids below.
	(Roblox only plays audio uploaded by you / your group, or Roblox's own.)
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local CollectionService = game:GetService("CollectionService")

local player = Players.LocalPlayer

--// CONFIG ------------------------------------------------------
-- heartbeat.wav: ONE lub-dub per play (about 0.9 s long). Leave "" for the built-in fallback.
local HEARTBEAT_ID = "rbxassetid://87137334865541"
-- stare_sting.wav (about 3 s). Leave "" for the built-in fallback.
local STARE_ID = "rbxassetid://134660032285228"

local HEARTBEAT_RANGE = 160 -- the brute must be this close (studs) for you to hear your heart
local BPM_FAR = 80 -- beats per minute when it is far away
local BPM_NEAR = 170 -- beats per minute when it is right behind you
local VOLUME_FAR = 0.8
local VOLUME_NEAR = 3
local FADE_OUT_TIME = 4 -- seconds the heartbeat takes to calm down after the chase ends

local STARE_VOLUME = 2.5
local STARE_COOLDOWN = 6 -- seconds before the sting can play again
local SIGHT_RANGE = 150 -- studs: how far away you can notice it
local SIGHT_FRONT_DOT = 0.35 -- how far to the side it can be and still count (1 = dead centre, 0 = 90 degrees)
local SIGHT_LOST_TIME = 1.5 -- it must be out of sight this long before the next sighting plays the sound again
--// END CONFIG --------------------------------------------------

-- Fallbacks use sounds that already play in YOUR game (your footstep and scream ids),
-- slowed right down so they become a deep thump / growl. Roblox's own built-in
-- sound files turned out not to be reliable.
local BUILTIN_THUMP = "rbxassetid://84939363835764"
local GROWL_ID = "rbxassetid://85438846694496"
local DEBUG = false -- prints what happens to the Output window

local function newSound(id, volume, speed)
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = volume
	s.PlaybackSpeed = speed or 1
	s.RollOffMaxDistance = 0
	s.Parent = SoundService
	return s
end

-- ---------------------------------------------------------------- helpers
local function brutePos(model)
	local skull = model:FindFirstChild("Head") or model:FindFirstChild("BruteSkull") -- (the mesh rig calls it Head)
	if skull then
		return skull.Position
	end
	local root = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
	return root and root.Position
end

local function localRoot()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then
		return nil
	end
	return char:FindFirstChild("HumanoidRootPart")
end

-- ---------------------------------------------------------------- heartbeat
local beatLoud = newSound(HEARTBEAT_ID ~= "" and HEARTBEAT_ID or BUILTIN_THUMP, 1, HEARTBEAT_ID ~= "" and 1 or 0.3)
local beatSoft = newSound(BUILTIN_THUMP, 0.7, 0.4) -- the "dub" of the built-in version

local intensity = 0 -- 0 calm .. 1 brute on top of you
local active = 0 -- fades 1 -> 0 after the chase ends
local nextBeat = 0
local lastBeatMsg = 0

local function chaseIntensity()
	local root = localRoot()
	if not root then
		return nil
	end
	local best = nil
	for _, model in ipairs(CollectionService:GetTagged("Brute")) do
		if model.Parent and model:GetAttribute("Action") == "Chase" then
			local p = brutePos(model)
			if p then
				local d = (p - root.Position).Magnitude
				if d < HEARTBEAT_RANGE then
					local k = 1 - d / HEARTBEAT_RANGE
					best = math.max(best or 0, k)
				end
			end
		end
	end
	return best
end

local function playBeat(vol)
	if DEBUG and os.clock() - (lastBeatMsg or 0) > 3 then
		lastBeatMsg = os.clock()
		dprint("heartbeat, volume", math.floor(vol * 100) / 100)
	end
	if HEARTBEAT_ID ~= "" then
		beatLoud.Volume = vol
		beatLoud.TimePosition = 0
		beatLoud:Play()
	else
		-- lub ... dub with the built-in bass sound
		beatLoud.Volume = vol
		beatLoud.TimePosition = 0
		beatLoud:Play()
		task.delay(0.2, function()
			beatSoft.Volume = vol * 0.7
			beatSoft.TimePosition = 0
			beatSoft:Play()
		end)
	end
end

RunService.Heartbeat:Connect(function(dt)
	local k = chaseIntensity()
	if k then
		intensity += (k - intensity) * math.min(1, dt * 3)
		active += (1 - active) * math.min(1, dt * 6)
	else
		active = math.max(0, active - dt / FADE_OUT_TIME)
	end

	if active <= 0.02 then
		intensity = 0
		return
	end

	local now = os.clock()
	if now >= nextBeat then
		local bpm = BPM_FAR + (BPM_NEAR - BPM_FAR) * intensity
		-- the heart also slows as it calms after the chase
		bpm = bpm * (0.6 + 0.4 * active)
		local vol = (VOLUME_FAR + (VOLUME_NEAR - VOLUME_FAR) * intensity) * active
		playBeat(vol)
		local gap = 60 / bpm
		if HEARTBEAT_ID == "" then
			gap = math.max(gap, 0.4)
		end
		nextBeat = now + gap
	end
end)

-- ---------------------------------------------------------------- stare sting
local stareMain = STARE_ID ~= "" and newSound(STARE_ID, STARE_VOLUME, 1) or nil
local fallbackLow = newSound(BUILTIN_THUMP, STARE_VOLUME * 1.3, 0.2)
local fallbackMid = newSound(GROWL_ID, STARE_VOLUME * 0.8, 0.45)
local fallbackRise = newSound(GROWL_ID, STARE_VOLUME * 0.5, 0.9)
for _, s in ipairs({ fallbackLow, fallbackMid, fallbackRise }) do
	local reverb = Instance.new("ReverbSoundEffect")
	reverb.DecayTime = 3
	reverb.Density = 1
	reverb.Diffusion = 1
	reverb.DryLevel = -2
	reverb.WetLevel = 2
	reverb.Parent = s
end

local lastStare = 0
local function dprint(...)
	if DEBUG then
		warn("[BruteSounds]", ...)
	end
end

local function playStare()
	dprint("playing the stare sound")
	if os.clock() - lastStare < STARE_COOLDOWN then
		return
	end
	lastStare = os.clock()
	if stareMain then
		stareMain.TimePosition = 0
		stareMain:Play()
	else
		fallbackLow:Play()
		task.delay(0.05, function()
			fallbackMid:Play()
		end)
		task.delay(0.4, function()
			fallbackRise.PlaybackSpeed = 0.6
			fallbackRise.Volume = STARE_VOLUME * 0.5
			fallbackRise:Play()
			-- the rising whine
			local t0 = os.clock()
			local conn
			conn = RunService.Heartbeat:Connect(function()
				local a = os.clock() - t0
				if a > 1.5 then
					conn:Disconnect()
					fallbackRise:Stop()
					return
				end
				fallbackRise.PlaybackSpeed = 0.6 + a * 0.5
				fallbackRise.Volume = STARE_VOLUME * 0.5 * (1 - a / 1.5)
			end)
		end)
	end
end

-- Plays whenever you get a clear look at the brute. Barricades (planks) do NOT
-- block the view, but walls, doors and everything else do.
local seen = false
local lostAt = 0
local accum = 0

local function barrierParts()
	local list = {}
	for _, inst in ipairs(CollectionService:GetTagged("PlankBarrier")) do
		table.insert(list, inst)
	end
	return list
end

local function canSee(model)
	local cam = workspace.CurrentCamera
	local root = localRoot()
	local target = model:FindFirstChild("Head") or model:FindFirstChild("BruteSkull") or model.PrimaryPart
	if not cam or not root or not target then
		return false
	end
	local from = cam.CFrame.Position
	local toTarget = target.Position - from
	local dist = toTarget.Magnitude
	if dist > SIGHT_RANGE or dist < 0.5 then
		return false
	end
	if cam.CFrame.LookVector:Dot(toTarget.Unit) < SIGHT_FRONT_DOT then
		return false -- behind you / far off to the side
	end

	local ignore = { player.Character, model }
	for _, inst in ipairs(CollectionService:GetTagged("Brute")) do
		table.insert(ignore, inst)
	end
	for _, inst in ipairs(barrierParts()) do
		table.insert(ignore, inst)
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	params.IgnoreWater = true
	-- (invisible parts and glass-like decorations are skipped by the hit loop below)
	local origin = from
	for _ = 1, 6 do
		local hit = workspace:Raycast(origin, target.Position - origin, params)
		if not hit then
			return true
		end
		local part = hit.Instance
		if part.Transparency >= 0.9 or not part.CanCollide then
			local list = params.FilterDescendantsInstances
			table.insert(list, part)
			params.FilterDescendantsInstances = list
		else
			return false
		end
	end
	return false
end

RunService.Heartbeat:Connect(function(dt)
	accum += dt
	if accum < 0.15 then
		return
	end
	accum = 0

	local visible = false
	for _, model in ipairs(CollectionService:GetTagged("Brute")) do
		if model.Parent and canSee(model) then
			visible = true
			break
		end
	end

	if visible then
		if not seen and os.clock() - lostAt >= SIGHT_LOST_TIME then
			playStare()
		end
		seen = true
	elseif seen then
		seen = false
		lostAt = os.clock()
	end
end)

-- ---------------------------------------------------------------- self check
task.spawn(function()
	local list = { beatLoud, beatSoft, fallbackLow, fallbackMid, fallbackRise }
	if stareMain then
		table.insert(list, stareMain)
	end
	pcall(function()
		game:GetService("ContentProvider"):PreloadAsync(list)
	end)
	task.wait(1)
	for _, s in ipairs(list) do
		if s.IsLoaded then
			dprint("loaded OK:", s.SoundId)
		else
			warn("[BruteSounds] COULD NOT LOAD " .. s.SoundId .. " - use an id you uploaded yourself")
		end
	end
	dprint("ready")
end)