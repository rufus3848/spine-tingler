--[[
	SPINETINGLER - Sound effects (barricades, axe, flash)
	------------------------------------------------------------
	SETUP:
	Insert a LocalScript into StarterPlayer > StarterPlayerScripts, name it
	SpinetinglerSFX (exactly), and paste this whole file in.

	PUT YOUR SOUND IDS IN THE "id" FIELDS BELOW.
	A sound can also be several LAYERS played together (each its own id, volume,
	pitch range, delay and optional length in seconds). The barricade sounds are
	layered: your own uploads plus real recorded wood impacts, snaps and crashes
	from Roblox's free Pro Sound Effects library, so every hit sounds different.
	Hits near you also kick the camera a little (CAMERA_SHAKE).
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

--// CONFIG ------------------------------------------------------
local FALLBACK_ID = "rbxassetid://84939363835764" -- your footstep sound (known to load)

-- fallback = list of { speedMin, speedMax, volume, delay } layers of the fallback sound
local SFX = {
	chop = { -- axe biting into the planks
		layers = {
			{ id = "rbxassetid://124719136373441", volume = 2, speed = { 0.92, 1.08 } }, -- your chop_hit
			{ id = "rbxassetid://9120950231", volume = 2.4, speed = { 0.85, 1.05 }, length = 0.5 }, -- heavy wooden thud
			{ id = "rbxassetid://9120965080", volume = 1.3, speed = { 1.05, 1.3 }, length = 0.35 }, -- the grain cracking
		},
		fallback = { { 0.45, 0.6, 3.5, 0 }, { 1.5, 1.9, 1.8, 0.015 } },
	},
	snap = { -- one plank splitting off
		layers = {
			{ id = "rbxassetid://9120801590", volume = 2.4, speed = { 0.95, 1.12 }, length = 1.1 }, -- wood break, snap, splinter
			{ id = "rbxassetid://130624669842911", volume = 1.3, speed = { 0.9, 1.15 } }, -- your plank_snap
		},
		fallback = { { 1.7, 2.3, 2.8, 0 }, { 0.8, 1.1, 1.6, 0.025 } },
	},
	land = { -- a broken piece of plank clattering onto the floor
		layers = {
			{ id = "rbxassetid://9120946512", volume = 0.9, speed = { 1.1, 1.45 }, length = 0.35 },
		},
	},
	crash = { -- the whole barricade giving way
		layers = {
			{ id = "rbxassetid://9120873989", volume = 3.2, speed = { 0.92, 1.05 } }, -- wooden gate crash, splintering
			{ id = "rbxassetid://77872133244435", volume = 2.2, speed = { 0.95, 1.05 } }, -- your barricade_collapse
			{ id = "rbxassetid://9120855655", volume = 2, speed = { 0.95, 1.1 }, delay = 0.3 }, -- boards falling, clattering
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
	swing = { -- whoosh of the axe (axe_swing.wav); no fallback, silent until you add an id
		id = "rbxassetid://72744394272044",
		volume = 1.6,
		speed = { 0.92, 1.1 },
	},
	flash = { -- the flashlight flash, F (has its own charge-up at the start)
		id = "rbxassetid://89288987041962",
		volume = 2.5,
		speed = { 1, 1 }, -- not varied, so the charge-up always lines up with the flash
		fallback = { { 2.6, 3.0, 2.5, 0 }, { 0.5, 0.6, 2, 0.01 } },
	},
}

-- Camera kick (degrees) when a hit happens right next to you; fades out by SHAKE_RANGE studs
local CAMERA_SHAKE = { chop = 0.9, snap = 0.35, crash = 2.2 }
local SHAKE_RANGE = 30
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
			check(layer, kind, function()
				layer.failed = true
			end)
		end
	else
		check(def, kind, function()
			failed[kind] = true
		end)
	end
end

local function emit(id, volume, speed, pos, delay, startAt, length)
	task.delay(delay or 0, function()
		local s = Instance.new("Sound")
		s.SoundId = id
		s.Volume = volume
		s.PlaybackSpeed = speed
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
	if def.layers then
		local played = false
		for _, layer in ipairs(def.layers) do
			if layer.id ~= "" and not layer.failed then
				played = true
				local sp = layer.speed or { 1, 1 }
				emit(layer.id, layer.volume, rng:NextNumber(sp[1], sp[2]), pos, layer.delay or 0, startAt, layer.length)
			end
		end
		if played or not def.fallback then
			return
		end
	end
	if def.id and def.id ~= "" and not failed[kind] then
		emit(def.id, def.volume, rng:NextNumber(def.speed[1], def.speed[2]), pos, 0, startAt)
	elseif def.fallback then
		for _, layer in ipairs(def.fallback) do
			emit(FALLBACK_ID, layer[3], rng:NextNumber(layer[1], layer[2]), pos, layer[4])
		end
	end
end

-- other LocalScripts (the flashlight) play sounds through this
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
