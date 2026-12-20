--[[
	SPINETINGLER - The Watcher (player side)
	------------------------------------------------------------
	SETUP: LocalScript in StarterPlayer > StarterPlayerScripts. Works with ServerScriptService > EncounterAI (which decides
	everything and keeps the time), ReplicatedStorage > EncounterConfig, CreatureRig, WatcherClipData and CreatureRigs.Watcher.

	Everyone in an encounter gets their own Watcher, on their own screen, in front of their own eyes:
	- An old man's cough at your shoulder, then one second of drone.
	- The dark blinks, and it is standing in front of you, unfolding. Steam leaks from around its face. It keeps facing you.
	- You kept still: it folds up backwards into the dark.
	- Somebody didn't: it comes at your face (its Blender clip "Scare", made for this exact distance), and when you can
	  see again you're looking the way out. What gets up behind you is DemonClient's.
	Whatever happens (you die, the server stops it, time runs out) the camera, light, colour and sounds are given back.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local SoundService = game:GetService("SoundService")
local ContentProvider = game:GetService("ContentProvider")
local Debris = game:GetService("Debris")

local C = require(ReplicatedStorage:WaitForChild("EncounterConfig"))
local CreatureRig = require(ReplicatedStorage:WaitForChild("CreatureRig"))
local UIState = require(ReplicatedStorage:WaitForChild("UIState"))
local remote = ReplicatedStorage:WaitForChild("Encounter")

--// CONFIG ------------------------------------------------------
local BLINK = 0.09 -- seconds of black it arrives in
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
task.spawn(function()
	local list = {}
	for _, spec in pairs(C.SOUNDS) do
		local s = Instance.new("Sound")
		s.SoundId = spec[1]
		table.insert(list, s)
	end
	for _, rig in ipairs(ReplicatedStorage:WaitForChild("CreatureRigs"):GetChildren()) do
		table.insert(list, rig)
	end
	pcall(ContentProvider.PreloadAsync, ContentProvider, list)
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
gui.DisplayOrder = 61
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

--// SOUNDS --------------------------------------------------------
local function sound(name, parent, o)
	o = o or {}
	local spec = C.SOUNDS[name]
	local s = Instance.new("Sound")
	s.Name = name
	s.SoundId = spec[1]
	s.Volume = spec[2] * (o.volume or 1)
	s.PlaybackSpeed = spec[3]
	s.Looped = o.looped == true
	s.RollOffMode = Enum.RollOffMode.InverseTapered
	s.RollOffMinDistance = 7
	s.RollOffMaxDistance = 90
	s.Parent = parent
	s:Play()
	if not s.Looped then
		Debris:AddItem(s, 8)
	end
	return s
end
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
-- in front of where you're looking; if that's a wall, the nearest way round that isn't. Only the cave itself counts
local function findSpot(eye, look)
	ray.FilterDescendantsInstances = CollectionService:GetTagged("CaveShell")
	local best, bestRoom
	for _, deg in ipairs({ 0, 18, -18, 36, -36, 60, -60, 90, -90, 125, -125, 180 }) do
		local dir = CFrame.Angles(0, math.rad(deg), 0):VectorToWorldSpace(look)
		local hit = workspace:Raycast(eye - Vector3.new(0, 1, 0), dir * (C.WATCHER_DISTANCE + 2.5), ray)
		local room = hit and hit.Distance or C.WATCHER_DISTANCE + 2.5
		if not bestRoom or room > bestRoom + 1 then
			best, bestRoom = dir, room
		end
		if room >= C.WATCHER_DISTANCE + 1.5 then
			best, bestRoom = dir, room
			break
		end
	end
	local at = eye + best * math.clamp(bestRoom - 1.5, 3.2, C.WATCHER_DISTANCE)
	local ground = workspace:Raycast(at, Vector3.new(0, -12, 0), ray)
	return ground and ground.Position or at - Vector3.new(0, EYE_HEIGHT, 0), best
end

--// GIVING EVERYTHING BACK -------------------------------------------
local function cleanup()
	local w = W
	W = nil
	RunService:UnbindFromRenderStep("Watcher")
	gui.Enabled = false
	black.BackgroundTransparency = 1
	grade.Enabled = false
	if w then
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
	local spot, dir = findSpot(eye, look)
	if dir:Dot(look) < 0.9 and camera.CameraType ~= Enum.CameraType.Scriptable then
		camera.CFrame = CFrame.lookAt(eye, eye + dir) -- (you were facing a wall: in the blink, you aren't any more)
	end
	W.rig = CreatureRig.new("Watcher", workspace)
	W.spot = spot
	W.facing = -dir
	W.rig:play("Appear")
	W.rig:step(0, CFrame.lookAt(spot, spot + W.facing))

	local face = part("WatcherFace")
	W.face = face
	face.Position = spot + Vector3.new(0, 6, 0)
	sound("WatcherAppear", face)
	W.breath = sound("WatcherBreath", face, { looped = true })
	W.steam = sound("WatcherSteam", face, { looped = true })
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
		p.Position = spot + dir * l[2] + Vector3.new(0, l[3], 0)
		local lamp = Instance.new("PointLight")
		lamp.Color, lamp.Brightness, lamp.Range, lamp.Shadows = l[1].color, l[1].brightness, l[1].range, false
		lamp.Parent = p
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
		camera.FieldOfView = W.fov + (SCARE_FOV - W.fov) * turn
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
	if not hum or hum.Health <= 0 or t > 12 or player:GetAttribute("DeathScare") then
		cleanup()
		return
	end

	if w.phase == "Warning" then
		-- at your shoulder, wherever you turn
		w.mouth.CFrame = camera.CFrame * CFrame.new(w.side * 2.1, -0.3, 1.6)
		local dark = math.clamp((t - C.COUGH) / C.DRONE, 0, 1)
		if not w.droned and t >= C.COUGH then
			w.droned = true
			sound("WatcherDrone", SoundService)
		end
		for _, e in ipairs(edges) do
			e.BackgroundTransparency = 1 - 0.75 * dark
		end
		grade.Saturation, grade.Brightness, grade.Contrast = -0.5 * dark, -0.03 * dark, 0.1 * dark
		if t >= C.COUGH + C.DRONE then
			w.phase = "Here"
			w.hereAt = t
			black.BackgroundTransparency = 0
			appear()
			if not w.rig then
				cleanup()
			end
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
			cleanup()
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
		if not w.screamed and s >= 0 then
			w.screamed = true
			local snd = sound("WatcherScare", SoundService)
			snd.TimePosition = math.clamp(s, 0, 0.4) -- (a late message never puts the scream out of step with the lunge)
		end
		scareCamera(s)
	else
		black.BackgroundTransparency = t - w.hereAt > BLINK and 1 or 0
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
			rig:fadeTo(math.clamp((g - 0.5) / 0.45, 0, 1))
			for _, e in ipairs(edges) do
				e.BackgroundTransparency = math.min(1, e.BackgroundTransparency + dt)
			end
			grade.Saturation *= math.exp(-dt * 4)
			if g > C.RELEASE then
				cleanup()
				return
			end
		else
			-- the two seconds: your pulse in the edges of everything
			local beat = math.max(0, math.sin(t * 8.4)) ^ 5
			for _, e in ipairs(edges) do
				e.BackgroundTransparency = 0.25 - 0.13 * beat
			end
		end
	end
	if w.face and W then
		local f = rig:frame("Head") * w.faceAt
		w.face.CFrame = CFrame.lookAt(f, f + w.facing)
	end
end

--// WHAT THE SERVER SAYS ------------------------------------------------
local ON = {}

function ON.warning(id, t0)
	cleanup()
	if not UIState.gameplay() then
		return
	end
	camera = workspace.CurrentCamera
	W = { id = id, t0 = t0, phase = "Warning", parts = {}, side = rng:NextNumber() < 0.5 and -1 or 1 }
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
	W.mouth = part("WatcherCoughAt")
	sound("WatcherCough", W.mouth)
	local layer = sound("CoughLayer", W.mouth)
	task.delay(2.4, function()
		layer:Stop()
	end)
	gui.Enabled, grade.Enabled = true, true
	RunService:BindToRenderStep("Watcher", Enum.RenderPriority.Camera.Value + 12, update)
end

function ON.pass(id, t0)
	if W and W.id == id and W.rig then
		W.phase, W.passAt = "Leaving", t0
		W.rig:play("Vanish", { fade = 0.12 })
		sound("WatcherVanish", W.face)
		W.breath:Stop()
		W.steam:Stop()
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
	W.phase, W.scareAt, W.onward = "Scare", t0, onward
	W.fov = camera.FieldOfView
	W.eye, W.camFrom = camera.CFrame.Position, camera.CFrame
	local dir = flat(W.spot - W.eye)
	W.facing = dir.Magnitude > 0.1 and -dir.Unit or W.facing
	W.lamp = part("WatcherLamp")
	local lamp = Instance.new("PointLight")
	lamp.Color, lamp.Brightness, lamp.Range, lamp.Shadows = Color3.fromRGB(190, 205, 235), 1.7, 8, false
	lamp.Parent = W.lamp
	camera.CameraType = Enum.CameraType.Scriptable
	W.rig:play("Scare", { fade = 0.05, at = math.clamp(serverTime() - t0, 0, 0.3) })
	W.breath:Stop()
end

ON["end"] = function(id)
	if W and W.id == id then
		cleanup()
	end
end

remote.OnClientEvent:Connect(function(what, id, ...)
	if ON[what] then
		ON[what](id, ...)
	end
end)
player.CharacterRemoving:Connect(cleanup)
