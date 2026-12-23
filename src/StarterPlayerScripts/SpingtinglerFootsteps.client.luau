--[[
	SPINETINGLER - Custom footsteps (replaces ALL of Roblox's character sounds)
	------------------------------------------------------------
	SETUP:
	1. Insert a LocalScript into StarterPlayer > StarterPlayerScripts.
	2. Name it:  SpinetinglerFootsteps
	   (Do NOT name it RbxCharacterSounds - a script with that exact name
	   did not run at all in testing. This script removes Roblox's own
	   walking / jumping sounds from every character itself.)
	   If you already made one called RbxCharacterSounds, DELETE it.
	3. Paste this whole file into it, replacing everything.
	4. Put your footstep sound ids in FOOTSTEP_IDS below.
	5. Press Play and look at the OUTPUT window. This script tells you exactly
	   what happened to every sound:
	      [Footsteps] ready: 2 of 2 footstep sound(s) loaded   <- all good
	      [Footsteps] COULD NOT LOAD ...                        <- see below

	IF YOU HEAR NOTHING, THE ID IS THE PROBLEM, NOT THE SCRIPT.
	Roblox only lets an experience play audio that is (a) uploaded by you or
	your group, or (b) public/free from Roblox. Audio found in the Toolbox that
	belongs to someone else usually fails silently. The Output window will say
	"COULD NOT LOAD" for it. Fix: upload the sound yourself on the Creator
	Hub (Audio), then paste YOUR id. While nothing loads, a built-in Roblox step
	sound is used so you can see the footstep system itself is working.

	WHAT YOU GET:
	- Footsteps are tied to how far you actually move, so walking is slower
	  and sprinting is faster and louder, and they stop the moment you stop.
	- Other players' footsteps are heard too (positional).
	- Optional heavy, deep footsteps for the brute.
	- UNEASY (v2): every step is darker and closer (EQ) with a short stone-tunnel reverb, its pitch
	  and loudness wander, grit crunches under some steps, and now and then a step lands a fraction
	  late. Sometimes, for you alone, a fainter step answers a moment later from a few studs behind
	  you, as if something is keeping pace.
	- CROUCHING (the "Crouching" attribute, any player): a longer, slower stride, about a third as
	  loud, muffled, with a soft scrape under each step. No grit, no echo.
	- Roblox's own sounds (Running, Jumping, Landing, ...) are removed from
	  every character, and your death sound replaces the default one.
]]

local RunService = game:GetService("RunService")
if not RunService:IsClient() then
	warn("[Footsteps] This must be a LocalScript in StarterPlayerScripts, not a normal Script.")
	return
end

--// CONFIG ------------------------------------------------------
-- One or more ids. A random one is used for each step (never the same twice in a row).
-- Plain numbers or "rbxassetid://..." both work.
local FOOTSTEP_IDS = {
	"rbxassetid://84939363835764",
	"rbxassetid://83706359800356",
}

-- Played when YOU die (replaces Roblox's death sound). "" for none.
local DEATH_SOUND_ID = "rbxassetid://2892976199"
local DEATH_VOLUME = 2
local DEATH_PITCH = 1

-- Your steps. Stride and loudness grow with speed.
-- (WALK_SPEED_REF / SPRINT_SPEED_REF should match WALK_SPEED / SPRINT_SPEED in the sprint script.)
local WALK_SPEED_REF = 9
local SPRINT_SPEED_REF = 33
local STEP_DISTANCE_WALK = 3.5 -- studs between footsteps while walking
local STEP_DISTANCE_SPRINT = 7.5 -- studs between footsteps while sprinting
local VOLUME_WALK = 1.3
local VOLUME_SPRINT = 2.2
local PITCH_MIN, PITCH_MAX = 0.82, 1.02 -- every step lands somewhere in here: lower, heavier, never even
local VOLUME_JITTER = 0.15 -- each step up to 15% louder or quieter
local MAX_HEARING_DISTANCE = 70

-- The unease (player steps only)
local GRIT_ID = "rbxassetid://9118770617" -- grit and dirt (ProSoundEffects); a short slice of it
local GRIT_REGION = NumberRange.new(0.45, 0.72) -- seconds: its densest crunch
local GRIT_CHANCE = 0.35 -- share of steps with grit underfoot
local GRIT_VOLUME = 0.18 -- relative to the step
local HITCH_CHANCE = 1 / 9 -- a step that lands a fraction late, breaking the rhythm
local HITCH_DELAY = NumberRange.new(0.05, 0.09)
local ECHO_CHANCE = 1 / 7 -- your own step answered from behind you...
local ECHO_GAP = 8 -- ...at most once every this many seconds
local ECHO_DELAY = NumberRange.new(0.32, 0.48)
local ECHO_DISTANCE = NumberRange.new(9, 14) -- studs behind you
local ECHO_VOLUME = 0.35
local ECHO_PITCH = NumberRange.new(0.76, 0.86)

-- Crouching: slower and much quieter
local STEP_DISTANCE_CROUCH = 3.4 -- at crouch speed (7) about 2 steps a second (walking is 2.6)
local VOLUME_CROUCH_MUL = 0.32
local PITCH_CROUCH = NumberRange.new(0.76, 0.86)
local SCRAPE_ID = "rbxassetid://9117188909" -- a dry brush stroke (ProSoundEffects): a soft scrape
local SCRAPE_REGION = NumberRange.new(0, 0.3)
local SCRAPE_VOLUME = 0.12

-- The sound of the place: darker steps (EQ, dB) and a short, tight stone reverb
local EQ_LOW, EQ_MID, EQ_HIGH = 3, -2, -9
local EQ_HIGH_CROUCH = -16 -- crouched steps are more muffled still
local REVERB = { DecayTime = 0.9, Density = 1, Diffusion = 0.9, WetLevel = -14, DryLevel = 0 }

local OTHER_PLAYERS_FOOTSTEPS = true -- hear other players walking

-- Heavy footsteps for the brute
local BRUTE_FOOTSTEPS = true
local BRUTE_STEP_DISTANCE = 9
local BRUTE_VOLUME = 2.6
local BRUTE_PITCH = 0.62 -- below 1 = deeper
local BRUTE_HEARING_DISTANCE = 140

-- If NONE of your ids can be loaded, play this built-in Roblox step instead
local USE_FALLBACK_IF_FAILED = false -- (the built-in sound IS Roblox's normal footstep, so it is off to avoid confusion)
local FALLBACK_ID = "rbxasset://sounds/action_footsteps_plastic.mp3"

-- Removes EVERY sound that appears inside a player's character (except this script's own
-- footsteps), whatever it is called. This catches Roblox's walking sound even if its name changes.
local REMOVE_ALL_CHARACTER_SOUNDS = true

-- A small box in the bottom-left corner of the screen showing what this script is doing.
-- It does not depend on the Output window, so if you do not see it the script is NOT running.
local STATUS_PANEL = false
local STATUS_SECONDS = 60 -- how long it stays on screen
local TEST_KEY = Enum.KeyCode.F6 -- plays one test footstep so you can check the audio itself

local DEBUG = false -- prints what is happening to the Output window
local DIAGNOSE = false -- prints a report 3 seconds after start, then names any sound that plays on a character
--// END CONFIG --------------------------------------------------

local Players = game:GetService("Players")
local ContentProvider = game:GetService("ContentProvider")
local SoundService = game:GetService("SoundService")
local CollectionService = game:GetService("CollectionService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer

-- Roblox's newer character-sound system; switch it off if this engine version lets scripts do so
pcall(function()
	SoundService.CharacterSoundsUseNewApi = Enum.RolloutState.Disabled
end)

local status = { total = 0, loaded = 0, failed = {}, fallback = false, ready = false, steps = 0, lastStep = 0, speed = 0 }
local rng = Random.new()

local function dprint(...)
	if DEBUG then
		warn("[Footsteps]", ...)
	end
end

-- Accepts 123456, "123456" or "rbxassetid://123456" (and ignores stray spaces)
local function normalizeId(id)
	if type(id) == "number" then
		id = tostring(id)
	end
	if type(id) ~= "string" then
		return nil
	end
	id = id:gsub("%s+", "")
	if id == "" or id == "0" or id == "rbxassetid://0" then
		return nil
	end
	if id:match("^%d+$") then
		id = "rbxassetid://" .. id
	end
	return id
end

--// REMOVE ROBLOX'S DEFAULT CHARACTER SOUNDS ---------------------
local DEFAULT_SOUNDS = {
	Died = true,
	Running = true,
	Swimming = true,
	Climbing = true,
	Jumping = true,
	GettingUp = true,
	FreeFalling = true,
	Landing = true,
	Splash = true,
}

local removedCount = 0
local function silence(inst)
	-- Roblox's newer audio objects, in case the character sounds use them
	if REMOVE_ALL_CHARACTER_SOUNDS and (inst:IsA("AudioPlayer") or inst:IsA("AudioEmitter")) then
		removedCount += 1
		pcall(function()
			inst:Destroy()
		end)
		return
	end
	if not inst:IsA("Sound") then
		return
	end
	local isOurs = inst.Name == "Footstep"
	if isOurs then
		return
	end
	if DEFAULT_SOUNDS[inst.Name] or REMOVE_ALL_CHARACTER_SOUNDS then
		removedCount += 1
		if DEBUG and removedCount <= 6 then
			dprint("removed a sound from a character:", inst:GetFullName())
		end
		pcall(function()
			inst.Volume = 0
			inst:Stop()
			inst:Destroy()
		end)
	end
end

local function silenceCharacter(char)
	for _, d in ipairs(char:GetDescendants()) do
		silence(d)
	end
	char.DescendantAdded:Connect(silence)
	-- the default sounds can be created a little late, so sweep again for a few seconds
	task.spawn(function()
		for _ = 1, 20 do
			task.wait(0.5)
			if not char.Parent then
				return
			end
			for _, d in ipairs(char:GetDescendants()) do
				silence(d)
			end
		end
	end)
end

--// LOAD THE SOUNDS ----------------------------------------------
local templateFolder = Instance.new("Folder")
templateFolder.Name = "SpinetinglerFootstepSounds"
templateFolder.Parent = SoundService

local stepTemplates = {} -- footstep sounds that loaded successfully
local deathTemplate = nil
local layerTemplates = {} -- ["grit" | "scrape"] = template (only if it loaded)
local ready = false

local function makeTemplate(id, name)
	local s = Instance.new("Sound")
	s.Name = name
	s.SoundId = id
	s.Parent = templateFolder
	return s
end

-- Waits until the given sounds have loaded (or 6 seconds pass). Returns the ones that did.
local function loadSounds(entries)
	local list = {}
	for _, e in ipairs(entries) do
		table.insert(list, e.sound)
	end
	pcall(function()
		ContentProvider:PreloadAsync(list)
	end)
	local started = os.clock()
	local good = {}
	for _, e in ipairs(entries) do
		while not e.sound.IsLoaded and os.clock() - started < 6 do
			task.wait(0.1)
		end
		if e.sound.IsLoaded then
			table.insert(good, e)
		else
			warn(
				"[Footsteps] COULD NOT LOAD "
					.. e.id
					.. ". Either the id is wrong, or Roblox is not allowing this experience to play it "
					.. "(audio that belongs to someone else is blocked). Upload the sound yourself on the "
					.. "Creator Hub and use your own id."
			)
		end
	end
	return good
end

task.spawn(function()
	local entries = {}
	for _, raw in ipairs(FOOTSTEP_IDS) do
		local id = normalizeId(raw)
		if id then
			table.insert(entries, { id = id, sound = makeTemplate(id, "StepTemplate") })
		end
	end

	local layerEntries = {}
	for kind, raw in pairs({ grit = GRIT_ID, scrape = SCRAPE_ID }) do
		local id = normalizeId(raw)
		if id then
			table.insert(layerEntries, { id = id, kind = kind, sound = makeTemplate(id, "Layer_" .. kind) })
		end
	end
	for _, e in ipairs(loadSounds(layerEntries)) do
		layerTemplates[e.kind] = e.sound
	end

	local deathEntries = {}
	local deathId = normalizeId(DEATH_SOUND_ID)
	if deathId then
		deathTemplate = makeTemplate(deathId, "DeathSound")
		table.insert(deathEntries, { id = deathId, sound = deathTemplate })
	end

	dprint("loading", #entries, "footstep sound(s)...")
	local good = loadSounds(entries)
	status.total = #entries
	status.loaded = #good
	local goodSet = {}
	for _, e in ipairs(good) do
		goodSet[e] = true
	end
	for _, e in ipairs(entries) do
		if not goodSet[e] then
			table.insert(status.failed, e.id)
		end
	end
	for _, e in ipairs(good) do
		table.insert(stepTemplates, e.sound)
	end
	dprint("ready:", #good, "of", #entries, "footstep sound(s) loaded")

	if #stepTemplates == 0 and USE_FALLBACK_IF_FAILED then
		warn("[Footsteps] None of your footstep ids loaded, so Roblox's built-in step sound is being used instead.")
		status.fallback = true
		local fb = { { id = FALLBACK_ID, sound = makeTemplate(FALLBACK_ID, "FallbackStep") } }
		for _, e in ipairs(loadSounds(fb)) do
			table.insert(stepTemplates, e.sound)
		end
	end

	if #deathEntries > 0 then
		if #loadSounds(deathEntries) == 0 then
			deathTemplate = nil
		end
	end

	ready = #stepTemplates > 0
	status.ready = true
end)

local function playDeathSound()
	if deathTemplate and deathTemplate.IsLoaded then
		deathTemplate.Volume = DEATH_VOLUME
		deathTemplate.PlaybackSpeed = DEATH_PITCH
		deathTemplate:Play()
	end
end

--// FOOTSTEP TRACKING --------------------------------------------
local trackers = {}
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
local printedFirst = false

local function ensurePool(tr)
	if tr.pool then
		return #tr.pool > 0
	end
	if not ready then
		return false
	end
	local pool = {}
	for _, template in ipairs(stepTemplates) do
		for _ = 1, 2 do
			local s = template:Clone()
			s.Name = "Footstep"
			s.Volume = 0
			s.RollOffMode = Enum.RollOffMode.InverseTapered
			s.RollOffMinDistance = 6
			s.RollOffMaxDistance = tr.hearing
			local eq = Instance.new("EqualizerSoundEffect")
			eq.LowGain, eq.MidGain, eq.HighGain = EQ_LOW, EQ_MID, EQ_HIGH
			eq.Parent = s
			local rv = Instance.new("ReverbSoundEffect")
			for k, v in pairs(REVERB) do
				rv[k] = v
			end
			rv.Parent = s
			s.Parent = tr.root
			table.insert(pool, s)
		end
	end
	tr.pool = pool
	-- the layers under player steps (one each is plenty: they are short and quiet)
	tr.layers = {}
	if tr.kind == "player" then
		for kind, template in pairs(layerTemplates) do
			local s = template:Clone()
			s.Name = "Footstep" -- ("Footstep": the silencer leaves our own sounds alone)
			s.PlaybackRegionsEnabled = true
			s.PlaybackRegion = kind == "grit" and GRIT_REGION or SCRAPE_REGION
			s.RollOffMode = Enum.RollOffMode.InverseTapered
			s.RollOffMinDistance = 4
			s.RollOffMaxDistance = tr.hearing * 0.6
			s.Parent = tr.root
			tr.layers[kind] = s
		end
	end
	return #pool > 0
end

local function playLayer(tr, kind, volume, pitch)
	local s = tr.layers and tr.layers[kind]
	if s then
		s.TimePosition = s.PlaybackRegion.Min
		s.Volume = volume
		s.PlaybackSpeed = pitch
		s:Play()
	end
end

-- a fainter step from a few studs behind you, a moment after yours (only you hear it)
local lastEcho = 0
local function echoStep(tr, volume)
	if not tr.isLocal or os.clock() - lastEcho < ECHO_GAP or rng:NextNumber() > ECHO_CHANCE then
		return
	end
	local template = stepTemplates[rng:NextInteger(1, #stepTemplates)]
	if not template then
		return
	end
	lastEcho = os.clock()
	local root = tr.root
	local back = -root.CFrame.LookVector * Vector3.new(1, 0, 1)
	back = back.Magnitude > 0.1 and back.Unit or Vector3.new(0, 0, 1)
	local side = Vector3.new(-back.Z, 0, back.X) * rng:NextNumber(-2.5, 2.5)
	local at = root.Position + back * rng:NextNumber(ECHO_DISTANCE.Min, ECHO_DISTANCE.Max) + side - Vector3.new(0, 2.5, 0)
	task.delay(rng:NextNumber(ECHO_DELAY.Min, ECHO_DELAY.Max), function()
		local spot = Instance.new("Part")
		spot.Anchored, spot.CanCollide, spot.CanQuery, spot.CanTouch = true, false, false, false
		spot.Transparency, spot.Size = 1, Vector3.new(0.2, 0.2, 0.2)
		spot.CFrame = CFrame.new(at)
		local s = template:Clone()
		s.Name = "Footstep"
		s.Volume = volume * ECHO_VOLUME
		s.PlaybackSpeed = rng:NextNumber(ECHO_PITCH.Min, ECHO_PITCH.Max)
		s.RollOffMode = Enum.RollOffMode.InverseTapered
		s.RollOffMinDistance, s.RollOffMaxDistance = 4, 40
		local eq = Instance.new("EqualizerSoundEffect")
		eq.LowGain, eq.MidGain, eq.HighGain = EQ_LOW, EQ_MID, EQ_HIGH - 4
		eq.Parent = s
		local rv = Instance.new("ReverbSoundEffect")
		for k, v in pairs(REVERB) do
			rv[k] = v
		end
		rv.WetLevel = REVERB.WetLevel + 4 -- (further off: a little more room in it)
		rv.Parent = s
		s.Parent = spot
		spot.Parent = workspace
		s:Play()
		game:GetService("Debris"):AddItem(spot, 2.5)
	end)
end

-- LAYER 2: what's underfoot (DeepLayout knows: bare stone, loose debris, water, deep water). Lays a splash or a crunch
-- over the step and returns how much of the ordinary step is left
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DeepLayout = require(ReplicatedStorage:WaitForChild("DeepLayout"))
local DEEP_STEPS = require(ReplicatedStorage:WaitForChild("DeepConfig")).STEPS
local function surfaceStep(tr, volume, crouched)
	local layout, origin = DeepLayout.current()
	if not layout or tr.kind ~= "player" then
		return 1
	end
	local rel = tr.root.Position - origin - Vector3.new(0, tr.hum.HipHeight + tr.root.Size.Y / 2, 0)
	if rel.Z > 0 or rel.Y < -30 or rel.Y > 40 then
		return 1 -- (not in the catacombs)
	end
	local kind = layout:surface(rel)
	local takes = DEEP_STEPS[kind]
	if not takes then
		return 1
	end
	tr.deep = tr.deep or {}
	local i = rng:NextInteger(1, #takes)
	if i == tr.lastTake then
		i = i % #takes + 1
	end
	tr.lastTake = i
	local d = takes[i]
	local s = tr.deep[d[1]]
	if not s then
		s = Instance.new("Sound")
		s.Name = "Footstep" -- (the silencer leaves our own sounds alone)
		s.SoundId = "rbxassetid://" .. d[1]
		s.RollOffMode = Enum.RollOffMode.InverseTapered
		s.RollOffMinDistance, s.RollOffMaxDistance = 6, tr.hearing
		s.SoundGroup = SoundService:FindFirstChild("DeepRoom", true)
		s.Parent = tr.root
		tr.deep[d[1]] = s
	end
	if d[5] then
		s.PlaybackRegionsEnabled = true
		s.PlaybackRegion = NumberRange.new(d[5], d[6])
		s.TimePosition = d[5]
	end
	s.Volume = d[2] * volume * (crouched and 0.4 or 1) * rng:NextNumber(0.8, 1.15)
	s.PlaybackSpeed = rng:NextNumber(d[3], d[4])
	s:Play()
	return kind == "debris" and 0.8 or 0.3
end

local function playStep(tr, volume, crouched)
	if not ensurePool(tr) then
		return
	end
	local free = {}
	for _, s in ipairs(tr.pool) do
		if not s.IsPlaying and s ~= tr.lastSound then
			table.insert(free, s)
		end
	end
	local s = #free > 0 and free[rng:NextInteger(1, #free)] or tr.pool[rng:NextInteger(1, #tr.pool)]
	tr.lastSound = s
	s.TimePosition = 0
	volume *= 1 + rng:NextNumber(-VOLUME_JITTER, VOLUME_JITTER)
	volume *= surfaceStep(tr, volume, crouched)
	local eq = s:FindFirstChildOfClass("EqualizerSoundEffect")
	if tr.kind == "brute" then
		s.PlaybackSpeed = tr.pitch * rng:NextNumber(0.94, 1.06)
	elseif crouched then
		volume *= VOLUME_CROUCH_MUL
		s.PlaybackSpeed = rng:NextNumber(PITCH_CROUCH.Min, PITCH_CROUCH.Max)
		playLayer(tr, "scrape", volume * SCRAPE_VOLUME / VOLUME_CROUCH_MUL, rng:NextNumber(0.75, 0.9))
	else
		s.PlaybackSpeed = rng:NextNumber(PITCH_MIN, PITCH_MAX)
		if rng:NextNumber() < GRIT_CHANCE then
			playLayer(tr, "grit", volume * GRIT_VOLUME, rng:NextNumber(0.9, 1.15))
		end
		echoStep(tr, volume)
	end
	if eq then
		eq.HighGain = crouched and EQ_HIGH_CROUCH or EQ_HIGH
	end
	s.Volume = volume
	s:Play()
	if tr.isLocal then
		status.steps += 1
		status.lastStep = os.clock()
	end

	if tr.isLocal and not printedFirst then
		printedFirst = true
		dprint("first footstep played (this means walking is detected and the sounds are working)")
	end
end

local function stepTracker(tr, dt)
	local root, hum = tr.root, tr.hum
	if hum.Health <= 0 then
		tr.last = nil
		tr.travelled = 0
		return
	end

	local pos = root.Position
	local last = tr.last
	tr.last = pos
	if not last or dt <= 0 then
		return
	end

	local flat = Vector3.new(pos.X - last.X, 0, pos.Z - last.Z).Magnitude
	if flat > 6 then
		tr.travelled = 0 -- teleported
		return
	end
	tr.speed += (flat / dt - tr.speed) * (1 - math.exp(-14 * dt))
	if tr.isLocal then
		status.speed = tr.speed
	end

	-- how far apart the steps are, how loud they are
	local stepDist, volume
	if tr.kind == "brute" then
		stepDist, volume = BRUTE_STEP_DISTANCE, BRUTE_VOLUME
	else
		local t = math.clamp((tr.speed - WALK_SPEED_REF) / (SPRINT_SPEED_REF - WALK_SPEED_REF), 0, 1)
		stepDist = STEP_DISTANCE_WALK + (STEP_DISTANCE_SPRINT - STEP_DISTANCE_WALK) * t
		volume = VOLUME_WALK + (VOLUME_SPRINT - VOLUME_WALK) * t
	end
	local crouched = tr.kind == "player" and tr.char:GetAttribute("Crouching") == true
	if crouched then
		stepDist = STEP_DISTANCE_CROUCH
	end

	-- standing still: get ready so the first step comes quickly after you start moving
	if flat < 0.003 then
		tr.idle += dt
		if tr.idle > 0.15 then
			tr.travelled = stepDist * 0.7
		end
		return
	end
	tr.idle = 0

	local grounded
	if tr.isLocal then
		grounded = hum.FloorMaterial ~= Enum.Material.Air
	else
		rayParams.FilterDescendantsInstances = { tr.char }
		grounded = workspace:Raycast(pos, Vector3.new(0, -(hum.HipHeight + root.Size.Y / 2 + 1.5), 0), rayParams) ~= nil
	end
	if not grounded then
		return
	end

	tr.travelled += flat
	if tr.travelled >= stepDist then
		tr.travelled -= stepDist
		if tr.kind == "player" and not crouched and rng:NextNumber() < HITCH_CHANCE then
			-- (a step a fraction late: the rhythm stumbles)
			task.delay(rng:NextNumber(HITCH_DELAY.Min, HITCH_DELAY.Max), playStep, tr, volume, false)
		else
			playStep(tr, volume, crouched)
		end
	end
end

local function addTracker(char, kind)
	if trackers[char] ~= nil then
		return
	end
	trackers[char] = false -- reserved while the character finishes loading
	task.spawn(function()
		local root = char:WaitForChild("HumanoidRootPart", 10)
		local hum = char:WaitForChild("Humanoid", 10)
		if not root or not hum or not char.Parent then
			trackers[char] = nil
			return
		end
		trackers[char] = {
			char = char,
			root = root,
			hum = hum,
			kind = kind,
			isLocal = char == player.Character,
			last = nil,
			travelled = 0,
			speed = 0,
			idle = 0,
			pool = nil,
			lastSound = nil,
			pitch = kind == "brute" and BRUTE_PITCH or 1,
			hearing = kind == "brute" and BRUTE_HEARING_DISTANCE or MAX_HEARING_DISTANCE,
		}
	end)
end

RunService.Heartbeat:Connect(function(dt)
	for char, tr in pairs(trackers) do
		if tr then
			if not char.Parent or not tr.root.Parent then
				trackers[char] = nil
			else
				stepTracker(tr, dt)
			end
		end
	end
end)

--// HOOK UP CHARACTERS -------------------------------------------
local function hookPlayer(plr)
	local function onCharacter(char)
		silenceCharacter(char)
		if plr == player or OTHER_PLAYERS_FOOTSTEPS then
			addTracker(char, "player")
		end
		if plr == player then
			local hum = char:WaitForChild("Humanoid", 10)
			if hum then
				hum.Died:Connect(playDeathSound)
			end
		end
	end
	plr.CharacterAdded:Connect(onCharacter)
	if plr.Character then
		task.spawn(onCharacter, plr.Character)
	end
end

Players.PlayerAdded:Connect(hookPlayer)
for _, plr in ipairs(Players:GetPlayers()) do
	hookPlayer(plr)
end

if BRUTE_FOOTSTEPS then
	CollectionService:GetInstanceAddedSignal("Brute"):Connect(function(model)
		addTracker(model, "brute")
	end)
	for _, model in ipairs(CollectionService:GetTagged("Brute")) do
		addTracker(model, "brute")
	end
end

--// DIAGNOSTIC ---------------------------------------------------
-- If Roblox's footsteps are still audible, this shows why.
if DIAGNOSE then
	task.spawn(function()
		task.wait(3)
		warn("[Footsteps] ---------- DIAGNOSTIC ----------")
		warn("[Footsteps] this script is running as:", script:GetFullName())
		if not script:IsDescendantOf(player) then
			warn("[Footsteps] This script is NOT inside your PlayerScripts. It must be a LocalScript in StarterPlayer > StarterPlayerScripts.")
		end
		if script.ClassName ~= "LocalScript" then
			warn("[Footsteps] This is a " .. script.ClassName .. ". It must be a LocalScript.")
		end

		warn("[Footsteps] sounds removed so far:", removedCount)
		warn("[Footsteps] Now walk around. Any sound still playing on a character will be named below.")

		-- for the next 90 seconds, name any sound that is playing on a character and is not ours
		local reported = {}
		for _ = 1, 180 do
			task.wait(0.5)
			for _, plr in ipairs(Players:GetPlayers()) do
				local char = plr.Character
				if char then
					for _, d in ipairs(char:GetDescendants()) do
						if d:IsA("Sound") and d.Name ~= "Footstep" and d.IsPlaying and not reported[d] then
							reported[d] = true
							warn("[Footsteps] A sound is playing on a character:", d:GetFullName(), "| id:", d.SoundId)
						end
					end
				end
			end
		end
	end)
end

--// ON-SCREEN STATUS PANEL ---------------------------------------
if STATUS_PANEL then
	task.spawn(function()
		local playerGui = player:WaitForChild("PlayerGui")
		local old = playerGui:FindFirstChild("FootstepStatus")
		if old then
			old:Destroy()
		end

		local gui = Instance.new("ScreenGui")
		gui.Name = "FootstepStatus"
		gui.ResetOnSpawn = false
		gui.IgnoreGuiInset = true
		gui.DisplayOrder = 2000
		gui.Parent = playerGui

		local label = Instance.new("TextLabel")
		label.AnchorPoint = Vector2.new(0, 1)
		label.Position = UDim2.new(0, 12, 1, -12)
		label.Size = UDim2.fromOffset(620, 190)
		label.BackgroundColor3 = Color3.new(0, 0, 0)
		label.BackgroundTransparency = 0.3
		label.TextColor3 = Color3.new(1, 1, 1)
		label.Font = Enum.Font.Code
		label.TextSize = 14
		label.TextXAlignment = Enum.TextXAlignment.Left
		label.TextYAlignment = Enum.TextYAlignment.Top
		label.TextWrapped = true
		label.Parent = gui

		local testNote = ""
		UserInputService.InputBegan:Connect(function(input, processed)
			if processed or input.KeyCode ~= TEST_KEY then
				return
			end
			local tpl = stepTemplates[1]
			if tpl then
				local s = tpl:Clone()
				s.Volume = 2
				s.Parent = SoundService
				s:Play()
				task.delay(6, function()
					s:Destroy()
				end)
				testNote = "test footstep played (" .. tpl.SoundId .. "). If you heard it, the audio itself works."
			else
				testNote = "no footstep sound has loaded, so there is nothing to play."
			end
		end)

		local started = os.clock()
		while gui.Parent and os.clock() - started < STATUS_SECONDS do
			local lines = {
				"FOOTSTEPS SCRIPT IS RUNNING",
				"location: " .. script:GetFullName(),
				status.ready and ("custom footstep sounds loaded: " .. status.loaded .. " of " .. status.total) or "loading sounds...",
			}
			if #status.failed > 0 then
				table.insert(lines, "COULD NOT LOAD: " .. table.concat(status.failed, ", "))
				table.insert(lines, "(wrong id, or Roblox blocks audio owned by someone else - upload your own)")
			end
			if status.fallback then
				table.insert(lines, "using Roblox's built-in step sound (your ids failed)")
			end
			table.insert(lines, "Roblox's own sounds removed: " .. removedCount)
			local stepText = "steps played: " .. status.steps
			if status.steps > 0 then
				stepText ..= string.format(" (last %.1fs ago)", os.clock() - status.lastStep)
			end
			table.insert(lines, string.format("your speed: %.1f studs/s   ", status.speed) .. stepText)
			table.insert(lines, "press " .. TEST_KEY.Name .. " to play one test footstep")
			if testNote ~= "" then
				table.insert(lines, testNote)
			end
			label.Text = table.concat(lines, "\n")
			task.wait(0.25)
		end
		gui:Destroy()
	end)
end