--[[
	SPINETINGLER - Sound effects (barricades, the axe, ore, sliding, flash)
	------------------------------------------------------------
	SETUP:
	Insert a LocalScript into StarterPlayer > StarterPlayerScripts, name it
	SpinetinglerSFX (exactly), and paste this whole file in.

	PUT YOUR SOUND IDS IN THE "id" FIELDS BELOW.
	A sound can also be several LAYERS played together (each its own id, volume,
	pitch range, delay and optional length in seconds). A layer may list several
	recordings in "ids" instead of one "id": each hit picks one at random, never the
	same one twice running, so repeated chops never sound like a loop.
	Every sound plays through one shared catacomb echo (ROOM below), and sounds far
	away or behind a wall lose their top end and arrive a moment later (DISTANCE).
	The barricade sounds are layered: your own uploads plus real recorded wood impacts, snaps and crashes
	from Roblox's free Pro Sound Effects library, so every hit sounds different.
	Hits near you also kick the camera a little (CAMERA_SHAKE).
	Your own axe swings play their sounds straight away on your screen (SpinetinglerAxe fires the
	Play bindable); the server sends the same sounds to everyone else.
	Every id is checked when the game starts. If Roblox can't load one, the
	Output says so once and a built-in fallback (your footstep sound, pitched)
	plays instead, so there is never silence.

	"Failed to load sound ...: Temp read failed" means Roblox could not fetch
	that upload. Usually one of these:
	  - it was uploaded a few minutes ago and is still being checked
	    (moderation). Wait 5-30 minutes and try again.
	  - it was uploaded by a different account / group than the one that owns
	    this game. Upload it with the owner, or on the Creator Dashboard open
	    the audio > Permissions and add this experience.
	  - the upload was rejected (check Creator Dashboard > Audio).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local ContentProvider = game:GetService("ContentProvider")
local Debris = game:GetService("Debris")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

--// CONFIG ------------------------------------------------------
local FALLBACK_ID = "rbxassetid://84939363835764" -- your footstep sound (known to load)

-- fallback = list of { speedMin, speedMax, volume, delay } layers of the fallback sound
local SFX = {
	chop = { -- axe biting into the planks
		layers = {
			{ id = "rbxassetid://124719136373441", volume = 0.7, speed = { 0.92, 1.08 } }, -- your chop_hit (now under the real recordings)
			{ ids = { 9120950231, 9120950762, 9120948013 }, volume = 1.3, speed = { 0.8, 0.95 }, length = 0.5 }, -- heavy wooden thud (3 takes)
			{ ids = { 9120965080, 9120965769, 9120965777 }, volume = 1.7, speed = { 1.0, 1.2 }, length = 0.4 }, -- the grain cracking (3 takes)
			{ id = "rbxassetid://9120808956", volume = 1.7, speed = { 0.95, 1.08 }, length = 0.6 }, -- a real axe biting wood (the lead)
			{ id = "rbxassetid://9126242455", volume = 0.6, speed = { 1.0, 1.15 }, length = 0.4, delay = 0.03 }, -- splinters tearing off
		},
		fallback = { { 0.45, 0.6, 3.5, 0 }, { 1.5, 1.9, 1.8, 0.015 } },
	},
	snap = { -- one plank splitting off
		layers = {
			{ id = "rbxassetid://9120801590", volume = 0.5, speed = { 0.95, 1.12 }, length = 0.9 }, -- wood break, snap, splinter
			{ id = "rbxassetid://130624669842911", volume = 0.25, speed = { 0.9, 1.15 } }, -- your plank_snap
		},
		fallback = { { 1.7, 2.3, 1.1, 0 }, { 0.8, 1.1, 0.6, 0.025 } },
	},
	land = { -- a broken piece of plank clattering onto the floor
		layers = {
			{ id = "rbxassetid://9120946512", volume = 0.28, speed = { 1.1, 1.45 }, length = 0.35 },
		},
	},
	crash = { -- the whole barricade giving way
		layers = {
			{ id = "rbxassetid://9120873989", volume = 0.85, speed = { 0.92, 1.05 } }, -- wooden gate crash, splintering
			{ id = "rbxassetid://77872133244435", volume = 0.55, speed = { 0.95, 1.05 } }, -- your barricade_collapse
			{ id = "rbxassetid://9120855655", volume = 0.55, speed = { 0.95, 1.1 }, delay = 0.3 }, -- boards falling, clattering
		},
		fallback = {
			{ 0.3, 0.3, 4.5, 0 },
			{ 0.45, 0.45, 3.2, 0.05 },
			{ 1.4, 2.4, 2, 0.12 },
			{ 1.4, 2.4, 1.8, 0.22 },
			{ 1.4, 2.4, 1.6, 0.33 },
			{ 1.4, 2.4, 1.4, 0.45 },
		},
	},
	swing = { -- the axe cutting the air: real recordings of a solid stick swung hard, pitched down for a heavy head
		layers = {
			{ ids = { 9119740460, 9119742292, 9119739480, 9119739860, 9119740203, 9119738974 }, volume = 1.3, speed = { 0.72, 0.84 } }, -- the swoosh (6 takes)
			{ ids = { 9119742292, 9119739480, 9119740203, 9119738974 }, volume = 0.55, speed = { 0.52, 0.6 }, delay = 0.015 }, -- the weight under it: the same air, an octave down
		},
	},
	oreHit = { -- the pick striking ore: a bright steel "tink" ringing off, with a short stone crunch and grit under it
		layers = {
			{ ids = { 9113447112, 9113447191, 9116713284, 9116741873 }, volume = 1.7, speed = { 1.08, 1.22 }, length = 0.5 }, -- the tink (anvil and hammer strikes, first hit only)
			{ ids = { 9118627630, 9118627392, 9118630399, 9118628381 }, volume = 1.0, speed = { 0.95, 1.1 }, length = 0.3 }, -- the stone crunching under it (4 takes)
			{ id = "rbxassetid://9116652038", volume = 0.45, speed = { 1.35, 1.55 }, length = 0.7, delay = 0.02 }, -- the steel ringing on after
			{ id = "rbxassetid://9118770617", volume = 0.45, speed = { 0.95, 1.15 }, startAt = 0.2, length = 0.5, delay = 0.07 }, -- grit sifting off the face
			{ ids = { 9116328255, 9116327919 }, volume = 0.35, speed = { 1.05, 1.25 }, startAt = 0.3, length = 0.6, delay = 0.12 }, -- a few pebbles skittering down
		},
	},
	wallHit = { -- the blade glancing off the catacomb walls
		layers = {
			{ ids = { 9118629276, 9118629291, 9118628592, 9118618455 }, volume = 1.3, speed = { 0.9, 1.1 }, length = 0.45 }, -- rock hit (4 takes)
			{ id = "rbxassetid://9116652038", volume = 0.6, speed = { 1.0, 1.2 }, length = 0.6 }, -- the steel ringing
			{ id = "rbxassetid://9118770617", volume = 0.2, speed = { 1.0, 1.2 }, startAt = 0.3, length = 0.4, delay = 0.06 }, -- a little dust off the wall
		},
	},
	axeEquip = { -- drawing the axe: a metal clank and the cells whirring up
		layers = {
			{ id = "rbxassetid://9113757296", volume = 0.7, speed = { 1.05, 1.2 }, length = 0.5 }, -- chain on metal, ringing
			{ id = "rbxassetid://9118939725", volume = 0.35, speed = { 1.2, 1.35 }, length = 0.45, delay = 0.06 }, -- servo burst
		},
	},
	axeBlock = { -- raising the guard: the taped handle rasping down through your glove as the axe tips over
		layers = {
			{ id = "rbxassetid://9113312791", volume = 0.4, speed = { 1.6, 1.8 }, length = 0.2 }, -- a slide on grit, pitched up: tape through the glove
			{ id = "rbxassetid://9114374049", volume = 0.3, speed = { 1.7, 1.9 }, startAt = 0.25, length = 0.18 }, -- the head swinging over
		},
	},
	axeCatch = { -- your left hand catching the head end: a heavy glove slap, the axe rattling, the cells whining
		layers = {
			{ id = "rbxassetid://9118624147", volume = 0.75, speed = { 0.62, 0.7 }, length = 0.2 }, -- a deep slap (glove on the handle)
			{ id = "rbxassetid://9113757296", volume = 0.28, speed = { 0.9, 1.0 }, length = 0.3, delay = 0.015 }, -- loose metal rattle
			{ id = "rbxassetid://9118939725", volume = 0.14, speed = { 1.3, 1.45 }, length = 0.2, delay = 0.05 }, -- servo
		},
	},
	blockHit = { -- a blow landing on the guard: a heavy crack, the steel ringing out, the LEDs spitting
		layers = {
			{ id = "rbxassetid://9118627630", volume = 1.6, speed = { 0.7, 0.8 }, length = 0.55 }, -- heavy hit, pitched down
			{ id = "rbxassetid://9118580168", volume = 1.1, speed = { 0.85, 0.95 }, length = 0.4 }, -- metal struck
			{ id = "rbxassetid://9116652038", volume = 0.7, speed = { 0.75, 0.85 }, length = 0.9 }, -- the steel ringing, long
			{ id = "rbxassetid://9116276051", volume = 0.35, speed = { 1.1, 1.3 }, length = 0.25, delay = 0.02 }, -- electric crackle
		},
	},
	orePiece = { -- a piece of ore cracking free of the deposit and dropping (OreClient)
		layers = {
			{ id = "rbxassetid://9118607982", volume = 1.2, speed = { 0.9, 1.05 }, length = 0.5 }, -- rock splitting off rock
			{ ids = { 9113806887, 9113806404 }, volume = 0.9, speed = { 1.15, 1.35 }, length = 0.8, delay = 0.12 }, -- the chunk thudding onto the floor
			{ ids = { 9116328255, 9116327919 }, volume = 0.4, speed = { 1.0, 1.2 }, startAt = 0.2, length = 0.9, delay = 0.1 }, -- loose stones following it down
		},
	},
	oreDepleted = { -- the last of a deposit giving way: a big crack, a slide of rubble, dust settling
		layers = {
			{ id = "rbxassetid://9118584349", volume = 1.3, speed = { 0.9, 1.0 } }, -- boulder cracking and tumbling
			{ id = "rbxassetid://9118690959", volume = 0.8, speed = { 0.95, 1.05 }, delay = 0.25, length = 2.2 }, -- shale sliding into debris
			{ id = "rbxassetid://9118770617", volume = 0.5, speed = { 0.9, 1.0 }, delay = 0.6 }, -- dust and grit settling
		},
	},
	coffinWood = { -- the axe biting a coffin lid: old wood over a hollow box, the chains jumping
		layers = {
			{ ids = { 9120950231, 9120950762, 9120948013 }, volume = 1.5, speed = { 0.62, 0.74 }, length = 0.6 }, -- the hollow thud
			{ ids = { 9120965080, 9120965769, 9120965777 }, volume = 1.5, speed = { 0.9, 1.1 }, length = 0.45 }, -- the grain cracking
			{ id = "rbxassetid://9113757296", volume = 0.45, speed = { 0.95, 1.15 }, length = 0.5, delay = 0.02 }, -- chains
			{ id = "rbxassetid://9126242455", volume = 0.5, speed = { 0.9, 1.05 }, length = 0.4, delay = 0.04 }, -- splinters
		},
	},
	coffinStone = { -- ...and a stone one: a dead crack, chips skittering, the chains jumping
		layers = {
			{ ids = { 9118629276, 9118629291, 9118628592, 9118618455 }, volume = 1.6, speed = { 0.7, 0.85 }, length = 0.5 },
			{ ids = { 9118627630, 9118627392, 9118630399 }, volume = 1.1, speed = { 0.75, 0.9 }, length = 0.4 },
			{ id = "rbxassetid://9113757296", volume = 0.45, speed = { 0.95, 1.15 }, length = 0.5, delay = 0.02 },
			{ ids = { 9116328255, 9116327919 }, volume = 0.4, speed = { 0.95, 1.1 }, startAt = 0.3, length = 0.7, delay = 0.1 },
		},
	},
	coffinBreakWood = { -- the lid giving way: the crash, the chains running off, boards landing
		layers = {
			{ id = "rbxassetid://9120873989", volume = 1.2, speed = { 0.78, 0.88 } },
			{ id = "rbxassetid://9120801590", volume = 0.8, speed = { 0.8, 0.95 }, length = 1 },
			{ id = "rbxassetid://9113762317", volume = 0.7, speed = { 1.1, 1.25 }, length = 1.2, delay = 0.12 }, -- chain pulled through
			{ id = "rbxassetid://9120855655", volume = 0.7, speed = { 0.85, 0.95 }, delay = 0.35 },
		},
	},
	coffinBreakStone = { -- ...a stone lid: it splits, slabs slide off, dust
		layers = {
			{ id = "rbxassetid://9118584349", volume = 1.6, speed = { 0.75, 0.85 } },
			{ id = "rbxassetid://9118690959", volume = 1.1, speed = { 0.8, 0.9 }, delay = 0.25, length = 2.4 },
			{ id = "rbxassetid://9113762317", volume = 0.7, speed = { 1.1, 1.25 }, length = 1.2, delay = 0.1 },
			{ id = "rbxassetid://9118770617", volume = 0.6, speed = { 0.8, 0.95 }, delay = 0.7 },
		},
	},
	itemPlace = { -- a piece of loot set down on steel rollers
		layers = {
			{ id = "rbxassetid://9116742703", volume = 0.35, speed = { 1.3, 1.5 }, length = 0.35 },
			{ ids = { 9113806887, 9113806404 }, volume = 0.4, speed = { 1.4, 1.6 }, length = 0.3 },
		},
	},
	itemPickup = { -- a piece of loot into the backpack: cloth, a chink of metal
		layers = {
			{ id = "rbxassetid://9118624147", volume = 0.3, speed = { 1.3, 1.5 }, length = 0.2 },
			{ id = "rbxassetid://9113757296", volume = 0.22, speed = { 1.5, 1.7 }, length = 0.25, delay = 0.03 },
		},
	},
	buttonPress = { -- a big machine button going home
		layers = {
			{ ids = { 9120098454, 9120095628, 9120091305 }, volume = 1.1, speed = { 0.75, 0.85 } },
			{ id = "rbxassetid://9116537007", volume = 0.25, speed = { 1.3, 1.4 }, length = 0.3, delay = 0.02 },
		},
	},
	slideStart = { -- dropping into a slide: body hitting the dirt and skidding
		layers = {
			{ id = "rbxassetid://9113312791", volume = 0.9, speed = { 0.95, 1.1 }, length = 0.55 }, -- body slide on dirt
		},
	},
	hopLand = { -- touching down mid bunny-hop: a quick scuff
		layers = {
			{ id = "rbxassetid://9118624147", volume = 0.45, speed = { 1.05, 1.25 }, length = 0.3 }, -- dirt slap
		},
	},
	flash = { -- the flashlight flash, F (has its own charge-up at the start)
		id = "rbxassetid://89288987041962",
		volume = 2.5,
		speed = { 1, 1 }, -- not varied, so the charge-up always lines up with the flash
		fallback = { { 2.6, 3.0, 2.5, 0 }, { 0.5, 0.6, 2, 0.01 } },
	},
}

-- Camera kick (degrees) when a hit happens right next to you; fades out by SHAKE_RANGE studs
local CAMERA_SHAKE = { coffinWood = 1, coffinStone = 1.2, coffinBreakWood = 1.8, coffinBreakStone = 2.2, chop = 0.9, snap = 0.2, crash = 1.6, oreHit = 1.1, wallHit = 0.8, blockHit = 1.4, orePiece = 0.5, oreDepleted = 1.4 }
local SHAKE_RANGE = 30

-- The space every sound plays in: a stone catacomb (one shared echo for all of them)
local ROOM = {
	decay = 1.5, -- seconds the echo takes to die away
	wet = -6, -- how loud the echo is (dB; 0 = as loud as the sound itself)
	density = 0.9, -- 0..1: how dense the reflections are (stone = dense)
	diffusion = 0.7, -- 0..1: how smeared the reflections are
}
-- How a sound changes with distance and walls
local DISTANCE = {
	muffleFrom = 18, -- studs: closer than this, nothing is taken off
	muffleTo = 120, -- by this far away the top end is down by muffleDb
	muffleDb = -24,
	wallDb = -14, -- extra top end taken off when a wall is between you and the sound
	wallVolume = 0.65, -- and it's this much quieter
	soundSpeed = 1225, -- studs per second (343 m/s at 0.28 m a stud): far hits land a little after you see them
	volumeJitter = { 0.88, 1.05 }, -- every layer of every hit is a slightly different loudness
}
--// END CONFIG --------------------------------------------------

local rng = Random.new()
local failed = {} -- kind -> true when its id can't be loaded

local function normalize(id)
	id = tostring(id or ""):gsub("%s+", "")
	if id == "" then
		return ""
	end
	if id:match("^%d+$") then
		return "rbxassetid://" .. id
	end
	return id
end

-- every id (and every layer's id) is checked once; anything that can't load is skipped
local function check(entry, label, onFail)
	entry.id = normalize(entry.id)
	if entry.id == "" then
		return
	end
	task.spawn(function()
		local probe = Instance.new("Sound")
		probe.SoundId = entry.id
		local bad = false
		local ok = pcall(function()
			ContentProvider:PreloadAsync({ probe }, function(_, status)
				if status ~= Enum.AssetFetchStatus.Success then
					bad = true
				end
			end)
		end)
		if bad or not ok then
			onFail()
			warn("[SFX] The '" .. label .. "' sound (" .. entry.id .. ") can't be loaded" .. ", so it is skipped. See the notes at the top of SpinetinglerSFX.")
		end
		probe:Destroy()
	end)
end
for kind, def in pairs(SFX) do
	if def.layers then
		for _, layer in ipairs(def.layers) do
			if layer.ids then
				-- a pool of takes: drop any that can't load, the layer only fails when none are left
				local pool = {}
				for _, id in ipairs(layer.ids) do
					local entry = { id = id }
					table.insert(pool, entry)
					check(entry, kind, function()
						entry.failed = true
					end)
				end
				layer.pool = pool
			else
				check(layer, kind, function()
					layer.failed = true
				end)
			end
		end
	else
		check(def, kind, function()
			failed[kind] = true
		end)
	end
end

-- the shared catacomb echo
local group = Instance.new("SoundGroup")
group.Name = "SpinetinglerSFXRoom"
group.Volume = 1
group.Parent = SoundService
do
	local verb = Instance.new("ReverbSoundEffect")
	verb.DecayTime = ROOM.decay
	verb.Density = ROOM.density
	verb.Diffusion = ROOM.diffusion
	verb.DryLevel = 0
	verb.WetLevel = ROOM.wet
	verb.Parent = group
end

local occludeParams = RaycastParams.new()
occludeParams.FilterType = Enum.RaycastFilterType.Exclude
occludeParams.IgnoreWater = true

-- how a sound at `pos` reaches your ears: { muffle (dB), volume multiplier, delay (s) }
local function acoustics(pos)
	local cam = workspace.CurrentCamera
	if not pos or not cam then
		return nil
	end
	local from = cam.CFrame.Position
	local d = (pos - from).Magnitude
	local k = math.clamp((d - DISTANCE.muffleFrom) / (DISTANCE.muffleTo - DISTANCE.muffleFrom), 0, 1)
	local a = { muffle = DISTANCE.muffleDb * k, volume = 1, delay = d / DISTANCE.soundSpeed }
	if d > 6 then
		-- something solid between you and the sound (characters and see-through things don't count). The ray
		-- stops 3 studs short, so the plank or rock making the sound never counts as its own wall.
		local ray = (pos - from).Unit * (d - 3)
		local ignore = { player.Character }
		local hit = workspace:Raycast(from, ray, occludeParams)
		local tries = 0
		while hit and tries < 3 and (not hit.Instance.CanCollide or hit.Instance.Transparency > 0.5 or hit.Instance:FindFirstAncestorOfClass("Model") and hit.Instance:FindFirstAncestorOfClass("Model"):FindFirstChildOfClass("Humanoid")) do
			table.insert(ignore, hit.Instance)
			occludeParams.FilterDescendantsInstances = ignore
			hit = workspace:Raycast(from, ray, occludeParams)
			tries += 1
		end
		occludeParams.FilterDescendantsInstances = {}
		if hit then
			a.muffle += DISTANCE.wallDb
			a.volume = DISTANCE.wallVolume
		end
	end
	return a
end

local function emit(id, volume, speed, pos, delay, startAt, length, acoustic)
	task.delay((delay or 0) + (acoustic and acoustic.delay or 0), function()
		local s = Instance.new("Sound")
		s.SoundId = id
		s.Volume = volume * (acoustic and acoustic.volume or 1) * rng:NextNumber(DISTANCE.volumeJitter[1], DISTANCE.volumeJitter[2])
		s.PlaybackSpeed = speed
		s.SoundGroup = group
		if acoustic and acoustic.muffle < -0.5 then
			local eq = Instance.new("EqualizerSoundEffect")
			eq.HighGain = acoustic.muffle
			eq.MidGain = acoustic.muffle * 0.35
			eq.LowGain = 0
			eq.Parent = s
		end
		local holder
		if pos then
			holder = Instance.new("Attachment")
			holder.WorldPosition = pos
			holder.Parent = workspace.Terrain
			s.RollOffMode = Enum.RollOffMode.InverseTapered
			s.RollOffMinDistance = 14
			s.RollOffMaxDistance = 150
			s.Parent = holder
		else
			s.Parent = SoundService
		end
		if startAt and startAt > 0 then
			s.TimePosition = startAt
		end
		s:Play()
		if length then
			task.delay(length / math.max(speed, 0.05), function()
				TweenService:Create(s, TweenInfo.new(0.12), { Volume = 0 }):Play()
			end)
		end
		Debris:AddItem(holder or s, 6)
	end)
end

--// CAMERA KICK -------------------------------------------------
-- Taken off just before the camera updates and put back just after (like the sprint
-- tilt), so it can never build up and drift.
local shake, shakeT, lastKick, kickOn = 0, 0, CFrame.new(), false
RunService:BindToRenderStep("SpinetinglerSFXShakePre", Enum.RenderPriority.Camera.Value - 3, function()
	if kickOn then
		kickOn = false
		local cam = workspace.CurrentCamera
		cam.CFrame = cam.CFrame * lastKick:Inverse()
	end
end)
RunService:BindToRenderStep("SpinetinglerSFXShake", Enum.RenderPriority.Camera.Value + 4, function(dt)
	if shake < 0.01 then
		return
	end
	shakeT += dt
	shake *= math.exp(-9 * dt)
	local a = math.rad(shake)
	lastKick = CFrame.Angles(
		math.noise(shakeT * 30, 1.1) * a + a * 0.5, -- a little upward jolt
		math.noise(shakeT * 30, 4.4) * a,
		math.noise(shakeT * 30, 7.7) * a * 0.6
	)
	local cam = workspace.CurrentCamera
	if cam.CameraType == Enum.CameraType.Custom then
		cam.CFrame = cam.CFrame * lastKick
		kickOn = true
	end
end)

local function kick(kind, pos)
	local amount = CAMERA_SHAKE[kind]
	local cam = workspace.CurrentCamera
	if not amount or not pos or not cam then
		return
	end
	local d = (cam.CFrame.Position - pos).Magnitude
	if d < SHAKE_RANGE then
		shake = math.max(shake, amount * (1 - d / SHAKE_RANGE))
	end
end

local function play(kind, pos, startAt)
	local def = SFX[kind]
	if not def then
		return
	end
	kick(kind, pos)
	local acoustic = acoustics(pos)
	if def.layers then
		local played = false
		for _, layer in ipairs(def.layers) do
			local id = layer.id
			if layer.pool then
				-- a random take from the pool, never the one this layer played last
				local choices = {}
				for _, e in ipairs(layer.pool) do
					if not e.failed and e.id ~= "" then
						table.insert(choices, e.id)
					end
				end
				if #choices > 1 then
					for i = #choices, 1, -1 do
						if choices[i] == layer.last then
							table.remove(choices, i)
						end
					end
				end
				id = choices[rng:NextInteger(1, math.max(1, #choices))]
				layer.last = id
			end
			if id and id ~= "" and not layer.failed then
				played = true
				local sp = layer.speed or { 1, 1 }
				emit(id, layer.volume, rng:NextNumber(sp[1], sp[2]), pos, layer.delay or 0, layer.startAt or startAt, layer.length, acoustic)
			end
		end
		if played or not def.fallback then
			return
		end
	end
	if def.id and def.id ~= "" and not failed[kind] then
		emit(def.id, def.volume, rng:NextNumber(def.speed[1], def.speed[2]), pos, 0, startAt, nil, acoustic)
	elseif def.fallback then
		for _, layer in ipairs(def.fallback) do
			emit(FALLBACK_ID, layer[3], rng:NextNumber(layer[1], layer[2]), pos, layer[4])
		end
	end
end

-- other LocalScripts (the flashlight, the axe, sliding) play sounds through this
local bindable = Instance.new("BindableEvent")
bindable.Name = "Play"
bindable.Parent = script
bindable.Event:Connect(play)

-- the server (barricades, the axe, other players' flashes) plays sounds through this
task.spawn(function()
	local remote = ReplicatedStorage:WaitForChild("SpinetinglerSFX", 30)
	if remote then
		remote.OnClientEvent:Connect(play)
	end
end)
