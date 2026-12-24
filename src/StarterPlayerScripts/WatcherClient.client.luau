--[[
	SPINETINGLER - The Watcher (player side)
	------------------------------------------------------------
	SETUP: LocalScript in StarterPlayer > StarterPlayerScripts. Works with ServerScriptService > EncounterAI (which decides
	everything and keeps the time), ReplicatedStorage > EncounterConfig, CreatureRig, WatcherClipData and CreatureRigs.Watcher.

	Everyone in an encounter gets their own Watcher, on their own screen, down the tunnel from their own eyes:
	- A dying man's cough behind you, among the cave's own noises, half a second of drone, then nothing at all.
	- The dark blinks, and he is far down the tunnel, looking at you. The whole game goes quiet but your own heart.
	  Every time the light fails he's closer, until he's right in front of you. Your view closes in on him.
	- You kept still: he folds up backwards into the dark. Then something breathes out behind you, while your eyes, the
	  light and the caves ease back to normal.
	- Somebody didn't: a beat of nothing, then he comes at your face from wherever he was (his Blender clip "Scare"),
	  and when you can see again you're looking the way out, in silence. What gets up behind you is DemonClient's.
	Whatever happens (you die, the server stops it, time runs out) the camera, light, colour and sounds are given back.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local SoundService = game:GetService("SoundService")
local ContentProvider = game:GetService("ContentProvider")

local C = require(ReplicatedStorage:WaitForChild("EncounterConfig"))
local CreatureRig = require(ReplicatedStorage:WaitForChild("CreatureRig"))
local Sounds = require(ReplicatedStorage:WaitForChild("EncounterSound"))
local UIState = require(ReplicatedStorage:WaitForChild("UIState"))
local WarningText = require(ReplicatedStorage:WaitForChild("WarningText"))
local remote = ReplicatedStorage:WaitForChild("Encounter")

--// CONFIG ------------------------------------------------------
local BLINK = 0.11 -- seconds of black each time the light fails
local STARE_FOV = 46 -- your view closes in to this while he looks at you
local EYE_HEIGHT = 4.9 -- studs: how far above its feet your eyes are in the scare (animated for this)
local SCARE_FOV = 58
local RIM = { color = Color3.fromRGB(150, 170, 200), brightness = 1.5, range = 13 } -- a cold light behind it, so you see its outline
local FILL = { color = Color3.fromRGB(190, 200, 215), brightness = 0.5, range = 9 } -- and barely anything in front
--// END CONFIG --------------------------------------------------

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera
local rng = Random.new()
local W = nil -- the one on this screen: { id, t0, phase, rig, ... }

-- everything loaded before it's needed: late is worse than never in a scare
task.spawn(Sounds.preload)
task.spawn(function()
	pcall(ContentProvider.PreloadAsync, ContentProvider, ReplicatedStorage:WaitForChild("CreatureRigs"):GetChildren())
	CreatureRig.preload("Watcher")
	CreatureRig.preload("Demon")
end)

local function serverTime()
	return workspace:GetServerTimeNow()
end
local function flat(v)
	return Vector3.new(v.X, 0, v.Z)
end

--// THE SCREEN ----------------------------------------------------
local gui = Instance.new("ScreenGui")
gui.Name = "WatcherFX"
gui.IgnoreGuiInset = true
gui.ResetOnSpawn = false
gui.DisplayOrder = 501 -- (over the crosshair and the rest of the HUD: when it's black, it's black)
gui.Enabled = false
gui.Parent = player:WaitForChild("PlayerGui")
local function cover(color, transparency, z)
	local f = Instance.new("Frame")
	f.Size = UDim2.fromScale(1, 1)
	f.BackgroundColor3 = color
	f.BackgroundTransparency = transparency
	f.BorderSizePixel = 0
	f.ZIndex = z
	f.Parent = gui
	return f
end
local edges = {}
for _, rot in ipairs({ 0, 90 }) do -- the dark closing in from the corners of your eyes
	local f = cover(Color3.new(0, 0, 0), 1, 1)
	local g = Instance.new("UIGradient")
	g.Rotation = rot
	g.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.34, 1), NumberSequenceKeypoint.new(0.66, 1), NumberSequenceKeypoint.new(1, 0) })
	g.Parent = f
	table.insert(edges, f)
end
local black = cover(Color3.new(0, 0, 0), 1, 5)
local grade = Instance.new("ColorCorrectionEffect")
grade.Name = "WatcherGrade"
grade.Enabled = false
grade.Parent = Lighting

local function point(name)
	local p = Instance.new("Part")
	p.Name = name
	p.Size = Vector3.new(0.2, 0.2, 0.2)
	p.Transparency = 1
	p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch = true, false, false, false
	p.Parent = workspace
	return p
end

--// WHERE IT STANDS -------------------------------------------------
local ray = RaycastParams.new()
ray.FilterType = Enum.RaycastFilterType.Include
-- how many of these places down the tunnel you can see, one after another (it bends)
local function visible(eye, places)
	local n = 0
	for i, p in ipairs(places) do
		if workspace:Raycast(eye, p + Vector3.new(0, 5.6, 0) - eye, ray) then
			break
		end
		n = i
	end
	return n
end

-- the way you're looking, unless there's no tunnel to see that way. Gives the places he'll stand, far to near
local function findSpots(eye, look, ahead, back)
	ray.FilterDescendantsInstances = CollectionService:GetTagged("CaveShell")
	local best, n, score
	for _, places in ipairs({ ahead, back }) do
		local seen = visible(eye, places)
		if seen > 0 then
			local facing = flat(places[math.min(seen, 4)] - eye).Unit:Dot(look) > 0
			local v = math.min(seen, 5) + (facing and 2 or 0)
			if not score or v > score then
				best, n, score = places, seen, v
			end
		end
	end
	if not best then
		return nil
	end
	local spots = { best[n] }
	for _, c in ipairs(C.CLOSER) do
		table.insert(spots, best[math.clamp(math.round(n * c[3]), math.min(2, n), n)])
	end
	return spots
end

--// GIVING EVERYTHING BACK -------------------------------------------
local function cleanup(keepQuiet)
	local w = W
	W = nil
	RunService:UnbindFromRenderStep("Watcher")
	gui.Enabled = false
	black.BackgroundTransparency = 1
	grade.Enabled = false
	if w then
		for _, s in pairs(w.sounds) do
			s:stop(keepQuiet == true and 0 or 0.15)
		end
		if keepQuiet ~= true then
			Sounds.hush(1, 1.5)
		end
		if w.rig then
			w.rig:destroy()
		end
		for _, p in ipairs(w.parts) do
			p:Destroy()
		end
		if w.fov then
			camera.FieldOfView = w.fov
			if camera.CameraType == Enum.CameraType.Scriptable then
				camera.CameraType = Enum.CameraType.Custom
			end
		end
	end
end

local function part(name)
	local p = point(name)
	table.insert(W.parts, p)
	return p
end

--// IT'S HERE --------------------------------------------------------
local function appear()
	local char = player.Character
	local head = char and char:FindFirstChild("Head")
	if not head then
		return
	end
	camera = workspace.CurrentCamera
	local eye = camera.CFrame.Position
	local look = flat(camera.CFrame.LookVector)
	look = look.Magnitude > 0.05 and look.Unit or Vector3.new(0, 0, -1)
	W.spots = findSpots(eye, look, W.ahead or {}, W.back or {}) or { head.Position + look * C.WATCHER_DISTANCE - Vector3.new(0, EYE_HEIGHT, 0) }
	local spot = W.spots[1]
	local dir = flat(spot - eye).Unit
	if dir:Dot(look) < 0.94 and camera.CameraType ~= Enum.CameraType.Scriptable then
		camera.CFrame = CFrame.lookAt(eye, eye + dir) -- (in the dark, you've been turned to face him)
	end
	W.rig = CreatureRig.new("Watcher", workspace)
	W.spot = spot
	W.facing = -dir
	W.rig:play("Appear")
	W.rig:step(0, CFrame.lookAt(spot, spot + W.facing))

	local face = part("WatcherFace")
	W.face = face
	face.Position = spot + Vector3.new(0, 6, 0)
	W.sounds.appear = Sounds.play("WatcherAppear", SoundService)
	W.sounds.breath = Sounds.play("WatcherBreath", face, { near = 5, far = 60 })
	W.sounds.dread = Sounds.play("Dread", SoundService)
	for k = 1, 2 do -- steam, leaking out round its face without a pause: a thin hot jet and the cloud it becomes
		local e = Instance.new("ParticleEmitter")
		e.Texture = "rbxasset://textures/particles/smoke_main.dds"
		e.Color = ColorSequence.new(Color3.fromRGB(205, 212, 220))
		e.LightInfluence = 0.8
		e.LightEmission = 0.05
		e.Size = NumberSequence.new(k == 1 and { NumberSequenceKeypoint.new(0, 0.08), NumberSequenceKeypoint.new(1, 0.7) } or { NumberSequenceKeypoint.new(0, 0.4), NumberSequenceKeypoint.new(1, 1.9) })
		e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.12, k == 1 and 0.72 or 0.86), NumberSequenceKeypoint.new(1, 1) })
		e.Lifetime = k == 1 and NumberRange.new(0.7, 1.2) or NumberRange.new(1.6, 2.6)
		e.Speed = k == 1 and NumberRange.new(0.8, 1.9) or NumberRange.new(0.2, 0.6)
		e.SpreadAngle = Vector2.new(70, 70)
		e.EmissionDirection = Enum.NormalId.Front
		e.Acceleration = Vector3.new(0, 1.1, 0)
		e.Drag = 1.2
		e.Rotation = NumberRange.new(0, 360)
		e.RotSpeed = NumberRange.new(-25, 25)
		e.Rate = k == 1 and 26 or 9
		e.Parent = face
	end
	-- the shadow it came out of, falling away from it
	local smoke = Instance.new("ParticleEmitter")
	smoke.Texture = "rbxasset://textures/particles/smoke_main.dds"
	smoke.Color = ColorSequence.new(Color3.new(0, 0, 0))
	smoke.LightInfluence = 0
	smoke.Size = NumberSequence.new(2.4, 4.5)
	smoke.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.15), NumberSequenceKeypoint.new(1, 1) })
	smoke.Lifetime = NumberRange.new(0.5, 1.1)
	smoke.Speed = NumberRange.new(1, 4)
	smoke.SpreadAngle = Vector2.new(180, 180)
	smoke.Rate = 0
	local body = part("WatcherBody")
	body.Size = Vector3.new(2.4, 5, 2)
	body.Position = spot + Vector3.new(0, 3, 0)
	smoke.Parent = body
	smoke:Emit(26)
	for _, l in ipairs({ { RIM, 3, 8.2 }, { FILL, -3, 5.4 } }) do
		local p = part("WatcherLight")
		local lamp = Instance.new("PointLight")
		lamp.Color, lamp.Brightness, lamp.Range, lamp.Shadows = l[1].color, l[1].brightness, l[1].range, false
		lamp.Parent = p
		table.insert(W.lights, { part = p, along = l[2], up = l[3], lamp = lamp, bright = lamp.Brightness })
	end
end

-- his lights go where he goes, and his eyes stay the same two points of light however far off he is
local function stand(spot)
	W.spot = spot
	local to = flat(camera.CFrame.Position - spot)
	W.facing = to.Magnitude > 0.1 and to.Unit or W.facing
	for _, l in ipairs(W.lights) do
		l.part.Position = spot - W.facing * l.along + Vector3.new(0, l.up, 0)
	end
	for _, e in ipairs(W.rig.eyes) do
		e.part.Size = Vector3.one * 0.13 * (1 + math.max(0, to.Magnitude - 8) / 20)
	end
end

-- he's looking at you. `t` = seconds since the server started counting
local function stare(t)
	local w = W
	if t >= w.nextBeat then -- your heart, faster and faster
		local k = math.clamp(t / C.OBSERVE, 0, 1)
		w.nextBeat = t + 0.95 - 0.5 * k
		w.beatAt = t
		w.sounds.heart = Sounds.play("Heart", SoundService, { volume = 0.55 + 0.75 * k })
	end
	local step = w.closer[w.step]
	if step and w.spots[w.step + 1] and t >= step then
		w.step += 1
		w.darkUntil = t + BLINK
		stand(w.spots[w.step])
		w.sounds.closer = Sounds.play("WatcherCloser", SoundService, { volume = 0.6 + 0.25 * w.step })
		Sounds.thump()
	end
	black.BackgroundTransparency = t < w.darkUntil and 0 or 1
	local k = math.clamp((t - C.DARK) / (C.OBSERVE - C.DARK), 0, 1)
	camera.FieldOfView = w.fov + (STARE_FOV - w.fov) * k * k * (3 - 2 * k)
	grade.Saturation, grade.Contrast = -0.5 - 0.35 * k, 0.1 + 0.15 * k
	local beat = math.exp(-(t - w.beatAt) * 6)
	for _, e in ipairs(edges) do
		e.BackgroundTransparency = 0.3 - 0.22 * k - 0.12 * beat
	end
end

-- the eyes it goes for: where yours are, held still, with it thrown at them
local function scareCamera(t)
	local eye = W.eye
	local rig = W.rig
	-- it starts from exactly WATCHER_DISTANCE away with your eyes EYE_HEIGHT up, wherever it was standing
	local k = math.clamp(t / 0.16, 0, 1)
	local from = eye - W.facing * C.WATCHER_DISTANCE - Vector3.new(0, EYE_HEIGHT, 0)
	local at = W.spot:Lerp(from, k * k * (3 - 2 * k))
	rig:step(W.dt, CFrame.lookAt(at, at + W.facing))

	local target = rig:frame("Head") * W.faceAt
	local turn = math.clamp(t / 0.09, 0, 1)
	local aim = CFrame.lookAt(eye, eye - W.facing):Lerp(CFrame.lookAt(eye, target), 0.45)
	local cf = W.camFrom:Lerp(aim, turn)
	local hit = t - C.WATCHER_HIT
	if hit > 0 then
		-- knocked back off your balance, then shaken with it while it's on you
		local kick = math.exp(-hit * 7)
		local hold = math.clamp(1 - (hit - 0.5) / 0.35, 0, 1)
		local n = function(s, f)
			return math.noise(t * f, s) * 2
		end
		cf *= CFrame.new(0, 0, 0.5 * kick) * CFrame.Angles(0.16 * kick + 0.03 * hold * n(1, 19), 0.035 * hold * n(2, 23), 0.1 * kick * n(3, 9) + 0.06 * hold * n(4, 15))
		camera.FieldOfView = SCARE_FOV + 16 * math.exp(-hit * 11) - 5 * math.min(1, hit)
		grade.Contrast = 0.15 + 0.7 * math.exp(-hit * 16)
		grade.Brightness = -0.02 + 0.22 * math.exp(-hit * 26)
		grade.Saturation = -0.7
	else
		camera.FieldOfView = W.fovFrom + (SCARE_FOV - W.fovFrom) * turn
	end
	camera.CFrame = cf
	W.lamp.Position = eye + (target - eye) * 0.35 + Vector3.new(0, 0.7, 0)
	-- the last of it is nothing but black
	black.BackgroundTransparency = t > C.WATCHER_SCARE - 0.24 and math.clamp(1 - (t - (C.WATCHER_SCARE - 0.24)) / 0.07, 0, 1) or 1
end

local function update(dt)
	local w = W
	if not w then
		return
	end
	w.dt = dt
	local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	local t = serverTime() - w.t0
	if not hum or hum.Health <= 0 or t > 16 or player:GetAttribute("DeathScare") then
		cleanup()
		return
	end

	if w.phase == "Warning" then
		-- behind you, wherever you turn
		w.mouth.CFrame = camera.CFrame * CFrame.new(C.COUGH_AT * Vector3.new(w.side, 1, 1))
		local dark = math.clamp((t - w.cough) / C.DRONE, 0, 1)
		if not w.droned and t >= w.cough then
			w.droned = true
			w.sounds.drone = Sounds.play("WatcherDrone", SoundService)
			Sounds.hush(0, C.DRONE)
		end
		for _, e in ipairs(edges) do
			e.BackgroundTransparency = 1 - 0.85 * dark
		end
		grade.Saturation, grade.Brightness, grade.Contrast = -0.5 * dark, -0.06 * dark, 0.1 * dark
		local over = t - (w.cough + C.DRONE)
		if over >= 0 then
			black.BackgroundTransparency = 0 -- pitch black, and not a sound
			WarningText.flicker("DONT MOVE", 0.12, true) -- (from here until he has gone, or somebody moves)
		end
		if over >= C.DARK and w.ahead then
			w.phase = "Here"
			grade.Brightness = 0
			appear()
			if not w.rig then
				cleanup()
				return
			end
			stand(w.spot)
		end
		return
	end

	local rig = w.rig
	if w.phase == "Scare" then
		local s = serverTime() - w.scareAt
		if s >= C.WATCHER_SCARE then
			-- and you can see again, looking the way out
			local eye = w.eye
			camera.CFrame = CFrame.lookAt(eye, eye + w.onward)
			cleanup(true)
			gui.Enabled = true
			for _, e in ipairs(edges) do
				e.BackgroundTransparency = 1
			end
			black.BackgroundTransparency = 0
			task.spawn(function()
				for i = 1, 10 do
					task.wait(0.03)
					if W then
						return
					end
					black.BackgroundTransparency = i / 10
				end
				gui.Enabled = false
			end)
			return
		end
		if s < 0 then
			return -- the beat of nothing: he's stopped, and so has everything else
		end
		if not w.screamed then
			w.screamed = true
			-- (a late message never puts the scream out of step with the lunge. It isn't in w.sounds: it ends itself)
			Sounds.play("WatcherScare", SoundService, { late = s })
			rig:play("Scare", { fade = 0.05, at = math.min(s, 0.3) })
			w.lampLight.Enabled = true
			for _, e in ipairs(rig.eyes) do
				e.part.Size = Vector3.one * 0.13
			end
			task.delay(math.max(0, C.WATCHER_HIT - s), Sounds.thump)
		end
		scareCamera(s)
	else
		if rig.name == "Appear" and rig:done() then
			rig:play("Watch", { fade = 0.2 })
		end
		-- it turns to keep its face to yours
		local to = flat(camera.CFrame.Position - w.spot)
		if to.Magnitude > 0.5 then
			w.facing = w.facing:Lerp(to.Unit, math.min(1, dt * 5)).Unit
		end
		rig:step(dt, CFrame.lookAt(w.spot, w.spot + w.facing))
		if w.phase == "Leaving" then
			local g = serverTime() - w.passAt
			black.BackgroundTransparency = 1
			if g > 1.05 and not w.behind then
				w.behind = part("WatcherBehind")
				w.behind.CFrame = camera.CFrame * CFrame.new(0.5, -0.2, 1.4)
				w.sounds.behind = Sounds.play("WatcherBehind", w.behind)
			end
			rig:fadeTo(math.clamp((g - 0.5) / 0.45, 0, 1))
			local k = math.clamp(g / C.FADE, 0, 1)
			k = k * k * (3 - 2 * k) -- (everything on one slow curve, so there's no moment you could call the end)
			for i, e in ipairs(edges) do
				e.BackgroundTransparency = w.was.edges[i] + (1 - w.was.edges[i]) * k
			end
			grade.Saturation, grade.Contrast, grade.Brightness = w.was.saturation * (1 - k), w.was.contrast * (1 - k), w.was.brightness * (1 - k)
			camera.FieldOfView = w.was.fov + (w.fov - w.was.fov) * k
			for _, l in ipairs(w.lights) do
				l.lamp.Brightness = l.bright * math.clamp(1 - g / 1.2, 0, 1)
			end
			if g > C.FADE then
				cleanup()
				return
			end
		else
			stare(serverTime() - w.hereT0)
			WarningText.flicker("DONT MOVE", 0.12, true)
		end
	end
	if w.face and W then
		local f = rig:frame("Head") * w.faceAt
		w.face.CFrame = CFrame.lookAt(f, f + w.facing)
	end
end

--// WHAT THE SERVER SAYS ------------------------------------------------
local ON = {}

function ON.warning(id, t0, cough)
	cleanup()
	if not UIState.gameplay() then
		return
	end
	camera = workspace.CurrentCamera
	W = { id = id, t0 = t0, phase = "Warning", parts = {}, sounds = {}, lights = {}, nextBeat = C.DARK, beatAt = 0, step = 1, darkUntil = C.DARK + BLINK, side = rng:NextNumber() < 0.5 and -1 or 1, cough = type(cough) == "number" and cough or C.COUGH }
	local headRest = ReplicatedStorage.CreatureRigs.Watcher:FindFirstChild("Head", true)
	-- (the middle of its face, from the head bone: the bone's rest frame is all position here)
	local rest = CFrame.identity
	local b, chain = headRest, {}
	while b:IsA("Bone") do
		table.insert(chain, 1, b)
		b = b.Parent
	end
	for _, x in ipairs(chain) do
		rest *= x.CFrame
	end
	W.faceAt = rest:PointToObjectSpace(b.CFrame:PointToObjectSpace(Vector3.new(0, 6.1, -0.8)))
	W.fov = camera.FieldOfView
	W.closer = {}
	for i, c in ipairs(C.CLOSER) do
		W.closer[i] = rng:NextNumber(c[1], c[2]) -- (never twice the same, so nobody can brace for it)
	end
	W.mouth = part("WatcherCoughAt")
	W.sounds.cough = Sounds.play("WatcherCough", W.mouth)
	gui.Enabled, grade.Enabled = true, true
	RunService:BindToRenderStep("Watcher", Enum.RenderPriority.Camera.Value + 12, update)
end

-- the server has started judging: the places he can stand, down the tunnel either way
function ON.here(id, t0, ahead, back)
	if W and W.id == id and type(ahead) == "table" and type(back) == "table" then
		W.hereT0, W.ahead, W.back = t0, ahead, back
	end
end

function ON.pass(id, t0)
	if W and W.id == id and W.rig then
		W.phase, W.passAt = "Leaving", t0
		W.rig:play("Vanish", { fade = 0.12 })
		for _, s in pairs(W.sounds) do
			s:stop(1.6)
		end
		Sounds.hush(1, C.FADE) -- (the caves come back up from nothing)
		W.was = { fov = camera.FieldOfView, saturation = grade.Saturation, contrast = grade.Contrast, brightness = grade.Brightness, edges = {} }
		for i, e in ipairs(edges) do
			W.was.edges[i] = e.BackgroundTransparency
		end
		table.clear(W.sounds)
		W.sounds.vanish = Sounds.play("WatcherVanish", SoundService)
		for _, e in ipairs(W.face:GetChildren()) do
			if e:IsA("ParticleEmitter") then
				e.Enabled = false
			end
		end
	end
end

function ON.scare(id, t0, onward)
	if not (W and W.id == id) or typeof(onward) ~= "Vector3" then
		return
	end
	if not W.rig then
		appear()
		if not W.rig then
			return
		end
	end
	stand(W.spot)
	W.phase, W.scareAt, W.onward, W.fovFrom = "Scare", t0, onward, camera.FieldOfView
	for _, s in pairs(W.sounds) do
		s:stop()
	end
	table.clear(W.sounds)
	Sounds.hush(0, 0)
	black.BackgroundTransparency = 1
	W.eye, W.camFrom = camera.CFrame.Position, camera.CFrame
	local dir = flat(W.spot - W.eye)
	W.facing = dir.Magnitude > 0.1 and -dir.Unit or W.facing
	W.lamp = part("WatcherLamp")
	local lamp = Instance.new("PointLight")
	lamp.Color, lamp.Brightness, lamp.Range, lamp.Shadows = Color3.fromRGB(190, 205, 235), 1.7, 8, false
	lamp.Enabled = false
	lamp.Parent = W.lamp
	W.lampLight = lamp
	camera.CameraType = Enum.CameraType.Scriptable
end

ON["end"] = function(id)
	if W and W.id == id then
		if W.phase == "Leaving" then
			return -- still easing back to normal: it finishes by itself
		end
		cleanup()
	end
	Sounds.hush(1, 2)
end

remote.OnClientEvent:Connect(function(what, id, ...)
	if ON[what] then
		ON[what](id, ...)
	end
end)
player.CharacterRemoving:Connect(function()
	cleanup()
	Sounds.hush(1, 1)
end)
