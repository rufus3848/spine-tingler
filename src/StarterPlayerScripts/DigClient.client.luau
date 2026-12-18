--[[
	SPINETINGLER - Dig (player side)
	------------------------------------------------------------
	SETUP: LocalScript in StarterPlayer > StarterPlayerScripts (the game).
	Works with ServerScriptService > DigAI and ReplicatedStorage > DigModel.

	- Animates every Dig on your screen (twitchy, jerky, always turning its
	  head to stare at you).
	- Its hot breath steams out of its mouth into the cold cave air, in heavy
	  puffs (faster and harder while it digs, or when it's on you).
	- Dirt flies wherever its claws tear through the floor; while it tunnels
	  toward you the ground shakes and dirt sifts down from the roof.
	- When it goes for you (the timing of every beat: DigAnimator's Anim.SCARE;
	  camera and sound settings: DigModel.SCARE):
	  1. your view is torn round onto it as it surges at you, head first
	  2. it is right in your face, the mouth opening wider and wider; it gathers itself...
	  3. ...and strikes, jaws at their widest, a claw slashing across your screen
	  4. it holds on you, breathing, until everything goes dark
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")
local Lighting = game:GetService("Lighting")

local DigModel = require(ReplicatedStorage:WaitForChild("DigModel"))
local Anim = require(ReplicatedStorage:WaitForChild("DigAnimator"))
local scareRemote = ReplicatedStorage:WaitForChild("DigScare")
local T = DigModel.TIMING

--// CONFIG ------------------------------------------------------
-- seconds between its breaths, by what it's doing (leave a state out: no steam then)
local BREATH_EVERY = { Watch = 2.4, Burst = 0.8, Burrow = 0.8, Scare = 0.65 }
local STEAM = 1 -- how much steam each breath puffs out (0 = none, 2 = twice as thick)
local STEAM_COLOR = Color3.fromRGB(216, 218, 224)
local SHAKE = 1 -- how hard your view shakes when it digs near you (0 = never)
local SHAKE_RANGE = 70 -- ...felt from up to this many studs away
local SCRAPE_SOUND = "rbxassetid://9120634046" -- a claw tearing through the floor
--// END CONFIG --------------------------------------------------

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local FX = DigModel.SCARE

local function sound(id, volume, speed)
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = volume
	s.PlaybackSpeed = speed
	s.Parent = playerGui
	s:Play()
	Debris:AddItem(s, 6)
end

local function sfx(kind)
	local s = player:FindFirstChild("PlayerScripts") and player.PlayerScripts:FindFirstChild("SpinetinglerSFX")
	local ev = s and s:FindFirstChild("Play")
	if ev then
		ev:Fire(kind)
	end
end

--// DIRT, STEAM AND SHAKE ---------------------------------------------
local SMOKE = "rbxasset://textures/particles/smoke_main.dds"
local function keys(...)
	local list, args = {}, { ... }
	for i = 1, #args, 2 do
		table.insert(list, NumberSequenceKeypoint.new(args[i], args[i + 1]))
	end
	return NumberSequence.new(list)
end

-- one invisible emitter part, moved to wherever dirt needs throwing
local fxPart = Instance.new("Part")
fxPart.Name = "DigFX"
fxPart.Anchored = true
fxPart.CanCollide = false
fxPart.CanQuery = false
fxPart.CanTouch = false
fxPart.Transparency = 1
fxPart.Size = Vector3.new(1.5, 0.2, 1.5)
fxPart.Parent = workspace
local function emitter(props)
	local e = Instance.new("ParticleEmitter")
	e.Texture = SMOKE
	e.Rate = 0
	e.LightInfluence = 0.6 -- (a little of its own light, or it vanishes in the dark caves)
	e.Rotation = NumberRange.new(0, 360)
	e.RotSpeed = NumberRange.new(-150, 150)
	for k, v in pairs(props) do
		e[k] = v
	end
	e.Parent = fxPart
	return e
end
local clods = emitter({ Color = ColorSequence.new(Color3.fromRGB(60, 45, 31)), Size = keys(0, 0.9, 1, 0.5), Transparency = keys(0, 0, 0.8, 0.2, 1, 1), Lifetime = NumberRange.new(0.6, 1.1), Speed = NumberRange.new(14, 26), SpreadAngle = Vector2.new(35, 35), Acceleration = Vector3.new(0, -70, 0) })
local grit = emitter({ Color = ColorSequence.new(Color3.fromRGB(34, 27, 21)), Size = NumberSequence.new(0.22), Lifetime = NumberRange.new(0.7, 1.2), Speed = NumberRange.new(18, 34), SpreadAngle = Vector2.new(45, 45), Acceleration = Vector3.new(0, -90, 0) })
local dust = emitter({ Color = ColorSequence.new(Color3.fromRGB(96, 80, 63)), Size = keys(0, 1.5, 1, 5), Transparency = keys(0, 0.55, 1, 1), Lifetime = NumberRange.new(1.4, 2.4), Speed = NumberRange.new(2, 6), SpreadAngle = Vector2.new(60, 60), Drag = 1.5, Acceleration = Vector3.new(0, 1, 0) })
local sift = emitter({ Color = ColorSequence.new(Color3.fromRGB(78, 64, 50)), Size = keys(0, 0.12, 1, 0.3), Transparency = keys(0, 0.1, 1, 0.7), Lifetime = NumberRange.new(0.8, 1.3), Speed = NumberRange.new(1, 3), SpreadAngle = Vector2.new(15, 15), EmissionDirection = Enum.NormalId.Bottom, Acceleration = Vector3.new(0, -40, 0) })

local function throwDirt(pos, n)
	fxPart.CFrame = CFrame.new(pos)
	clods:Emit(n)
	grit:Emit(n * 2)
	dust:Emit(math.ceil(n / 3))
end

-- a thick cloud of dust that rolls out of the hole and hangs in the air
local haze = emitter({ Color = ColorSequence.new(Color3.fromRGB(88, 74, 58)), LightInfluence = 0.7, Size = keys(0, 2, 0.4, 6, 1, 9), Transparency = keys(0, 0.45, 0.5, 0.7, 1, 1), Lifetime = NumberRange.new(3, 5), Speed = NumberRange.new(4, 10), SpreadAngle = Vector2.new(80, 80), Drag = 1.4, Acceleration = Vector3.new(0, 0.6, 0), RotSpeed = NumberRange.new(-20, 20) })

-- The floor blowing open as it breaks out: real clods of earth thrown out of the hole (they
-- bounce and roll, then sink away), a burst of grit and a slow cloud of dust.
local BURST_CLODS = 18 -- clods of earth thrown out when it breaks out of the floor
local function burstOpen(at, H)
	local s = H / 14
	fxPart.CFrame = CFrame.new(at + Vector3.new(0, 0.5, 0))
	clods:Emit(40)
	grit:Emit(80)
	haze:Emit(18)
	for _ = 1, BURST_CLODS do
		local clod = Instance.new("Part")
		clod.Name = "DigClod"
		clod.Size = Vector3.new(math.random() + 0.4, math.random() * 0.6 + 0.3, math.random() + 0.4) * 0.8 * s
		clod.Material = Enum.Material.Ground
		clod.Color = Color3.fromRGB(58 + math.random(-8, 8), 44 + math.random(-6, 6), 32 + math.random(-5, 5))
		clod.CanQuery = false
		clod.CanTouch = false
		local a = math.random() * math.pi * 2
		local out = Vector3.new(math.cos(a), 0, math.sin(a))
		clod.CFrame = CFrame.new(at + out * 0.15 * H + Vector3.new(0, 0.6, 0)) * CFrame.Angles(math.random() * 6, math.random() * 6, math.random() * 6)
		clod.Parent = workspace
		clod.AssemblyLinearVelocity = (out * (0.4 + math.random()) + Vector3.new(0, 1.3 + math.random(), 0)).Unit * (14 + math.random() * 22) * math.sqrt(s)
		clod.AssemblyAngularVelocity = Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5) * 25
		task.delay(2.5 + math.random(), function()
			if clod.Parent then
				clod.Anchored = true
				game:GetService("TweenService"):Create(clod, TweenInfo.new(1.2), { Transparency = 1, Size = clod.Size * 0.5 }):Play()
				Debris:AddItem(clod, 1.3)
			end
		end)
	end
end

-- the steam of its breath, sized to it
local function steamEmitter(parent, s, wisp)
	local e = Instance.new("ParticleEmitter")
	e.Name = wisp and "BreathWisp" or "Breath"
	e.Texture = SMOKE
	e.Color = ColorSequence.new(STEAM_COLOR)
	e.LightInfluence = 0.85 -- (a touch of its own glow, so it shows in the dark; lower = brighter)
	e.Brightness = 1
	e.Rate = 0
	e.EmissionDirection = Enum.NormalId.Front
	e.Rotation = NumberRange.new(0, 360)
	e.RotSpeed = NumberRange.new(-35, 35)
	if wisp then
		-- thin fast threads at the front of each breath
		e.Size = keys(0, 0.12 * s, 1, 1.1 * s)
		e.Transparency = keys(0, 0.8, 0.3, 0.85, 1, 1)
		e.Lifetime = NumberRange.new(0.5, 1)
		e.Speed = NumberRange.new(6 * s, 10 * s)
		e.SpreadAngle = Vector2.new(8, 8)
		e.Drag = 3
		e.Acceleration = Vector3.new(0, 1.2 * s, 0)
	else
		-- the thick cloud: bursts out, slows, billows and rises as it cools
		e.Size = keys(0, 0.25 * s, 0.3, 1.2 * s, 1, 3.2 * s)
		e.Transparency = keys(0, 0.65, 0.2, 0.65, 0.6, 0.86, 1, 1)
		e.Lifetime = NumberRange.new(1.4, 2.4)
		e.Speed = NumberRange.new(4 * s, 8 * s)
		e.SpreadAngle = Vector2.new(22, 22)
		e.Drag = 2.2
		e.Acceleration = Vector3.new(0, 0.9 * s, 0)
	end
	e.Parent = parent
	return e
end

local fx = setmetatable({}, { __mode = "k" }) -- [model] = its steam, paws, breathing clock
local function fxOf(model)
	local f = fx[model]
	if f then
		return f
	end
	local r = Anim.rigOf(model)
	local H = model:GetAttribute("Height") or 14
	f = { paws = {}, nextBreath = 0, breathAt = -99, acc = 0 }
	local head = model:FindFirstChild("Head")
	if head then
		local mouth = Instance.new("Attachment")
		mouth.Name = "BreathFrom"
		mouth.Position = r.mouthOff.Position
		mouth.Parent = head
		f.core = steamEmitter(mouth, H / 14, false)
		f.wisp = steamEmitter(mouth, H / 14, true)
	end
	for _, side in ipairs({ "L", "R" }) do
		local wrist = r.j["Wrist" .. side]
		if wrist and wrist.Part1 then
			local scrape = Instance.new("Sound")
			scrape.SoundId = SCRAPE_SOUND
			scrape.Volume = 2.2
			scrape.RollOffMinDistance = 10
			scrape.RollOffMaxDistance = 110
			scrape.Parent = wrist.Part1
			table.insert(f.paws, { part = wrist.Part1, scrape = scrape })
		end
	end
	fx[model] = f
	return f
end

local function updateFx(model, bones, now, dt)
	local f = fxOf(model)
	local root = model:GetAttribute("Root")
	local state = model:GetAttribute("State")
	local H = model:GetAttribute("Height") or 14
	local ground = root.Position.Y

	-- the moment it breaks out of the floor
	if state == "Burst" and f.state ~= "Burst" then
		burstOpen(root.Position, H)
	end
	f.state = state

	-- dirt flies wherever a claw tears down into, or up out of, the floor
	if state == "Burst" or state == "Burrow" then
		for _, p in ipairs(f.paws) do
			local at = p.part.Position
			local below = at.Y < ground + 0.06 * H
			if p.below ~= nil and below ~= p.below then
				throwDirt(Vector3.new(at.X, ground + 0.2, at.Z), 10)
				p.scrape.PlaybackSpeed = 1.2 + math.random() * 0.4
				p.scrape.TimePosition = math.random() * 20
				p.scrape:Play()
				task.delay(0.35, function()
					p.scrape:Stop()
				end)
			end
			p.below = below
		end
	end

	-- its breath: a heavy puff of steam every few seconds, only while its mouth is above ground
	local every = BREATH_EVERY[state]
	if state == "Scare" and now - (model:GetAttribute("T0") or now) < T.kill then
		every = nil -- (not while it's lunging at you: the steam would hide it)
	end
	local mouth = bones and bones.mouth
	if f.core and every and STEAM > 0 and mouth and mouth.Y > ground + 0.1 * H then
		if now >= f.nextBreath then
			f.breathAt = now
			f.nextBreath = now + every * (0.85 + 0.3 * math.random())
		end
		local e = now - f.breathAt
		if e < 0.6 then
			-- the breath swells and dies away
			f.acc += math.sin(e / 0.6 * math.pi) * 45 * STEAM * dt
			local n = math.floor(f.acc)
			if n > 0 then
				f.acc -= n
				f.core:Emit(n)
				f.wisp:Emit(n)
			end
		end
	end
end

-- every Dig, every frame
local heads = setmetatable({}, { __mode = "k" }) -- [model] = its head frame and mouth this frame
RunService:BindToRenderStep("DigAnimate", Enum.RenderPriority.Camera.Value - 1, function(dt)
	local cam = workspace.CurrentCamera
	local now = workspace:GetServerTimeNow()
	for _, model in ipairs(CollectionService:GetTagged("Dig")) do
		local root = model:GetAttribute("Root")
		if typeof(root) == "CFrame" and (root.Position - cam.CFrame.Position).Magnitude < 300 then
			local bones = DigModel.animate(model, now, cam.CFrame.Position)
			heads[model] = bones
			updateFx(model, bones, now, dt)
		end
	end
end)

-- the ground shaking: from it tunnelling toward you (DigAI's DigTunnel, its "Strength" rising
-- as it closes in), or breaking out / digging back down nearby
local scaring = false
local shaken = CFrame.new()
local nextSift = 0
RunService:BindToRenderStep("DigShakeUndo", Enum.RenderPriority.First.Value, function()
	-- (take last frame's shake back off first, so the camera scripts never build on it)
	if shaken ~= CFrame.new() then
		local cam = workspace.CurrentCamera
		cam.CFrame *= shaken:Inverse()
		shaken = CFrame.new()
	end
end)
RunService:BindToRenderStep("DigShake", Enum.RenderPriority.Camera.Value + 2, function()
	local cam = workspace.CurrentCamera
	if scaring or SHAKE <= 0 or cam.CameraType == Enum.CameraType.Scriptable then
		return
	end
	local at = cam.CFrame.Position
	local k = 0
	for _, tunnel in ipairs(CollectionService:GetTagged("DigTunnel")) do
		local s = tunnel:GetAttribute("Strength") or 0
		k = math.max(k, s * math.clamp(1 - (tunnel.Position - at).Magnitude / SHAKE_RANGE, 0, 1))
	end
	for _, model in ipairs(CollectionService:GetTagged("Dig")) do
		local state, root = model:GetAttribute("State"), model:GetAttribute("Root")
		if (state == "Burst" or state == "Burrow") and typeof(root) == "CFrame" then
			k = math.max(k, 0.8 * math.clamp(1 - (root.Position - at).Magnitude / SHAKE_RANGE, 0, 1))
		end
	end
	if k < 0.02 then
		return
	end
	local t = os.clock()
	local a = SHAKE * k
	shaken = CFrame.new(math.noise(t * 25, 1) * a * 0.25, math.noise(t * 25, 2) * a * 0.25, 0)
		* CFrame.Angles(math.noise(t * 21, 3) * a * 0.03, math.noise(t * 21, 4) * a * 0.03, math.noise(t * 15, 5) * a * 0.025)
	cam.CFrame *= shaken
	-- dirt sifting down from the roof around you
	if k > 0.15 and t >= nextSift then
		nextSift = t + 0.35 / k * (0.5 + math.random())
		local from = at + Vector3.new(math.random(-12, 12), 0, math.random(-12, 12))
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Include
		params.FilterDescendantsInstances = { workspace.Terrain, table.unpack(CollectionService:GetTagged("CaveShell")) }
		local roof = workspace:Raycast(from, Vector3.new(0, 40, 0), params)
		if roof then
			fxPart.CFrame = CFrame.new(roof.Position - Vector3.new(0, 0.3, 0))
			sift:Emit(math.random(6, 14))
		end
	end
end)

--// THE JUMPSCARE ---------------------------------------------------
local gui = Instance.new("ScreenGui")
gui.Name = "DigScare"
gui.IgnoreGuiInset = true
gui.ResetOnSpawn = false
gui.DisplayOrder = 60
gui.Parent = playerGui

-- the screen going dark at the end
local dark = Instance.new("Frame")
dark.Size = UDim2.fromScale(1, 1)
dark.BackgroundColor3 = Color3.new(0, 0, 0)
dark.BackgroundTransparency = 1
dark.BorderSizePixel = 0
dark.ZIndex = 5
dark.Parent = gui

local flash = Instance.new("Frame")
flash.Size = UDim2.fromScale(1, 1)
flash.BackgroundColor3 = Color3.fromRGB(150, 0, 0)
flash.BackgroundTransparency = 1
flash.BorderSizePixel = 0
flash.Parent = gui

-- three claw marks torn diagonally across the screen
local marks = {}
for i = 1, 3 do
	local m = Instance.new("Frame")
	m.AnchorPoint = Vector2.new(0.5, 0.5)
	m.Position = UDim2.fromScale(0.5 + (i - 2) * 0.09, 0.5 + (i - 2) * 0.05)
	m.Size = UDim2.new(0, 0, 0, 14 - math.abs(i - 2) * 4)
	m.Rotation = 38
	m.BackgroundColor3 = Color3.fromRGB(120, 0, 4)
	m.BorderSizePixel = 0
	m.Visible = false
	m.Parent = gui
	local g = Instance.new("UIGradient")
	g.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.15, 0), NumberSequenceKeypoint.new(0.85, 0), NumberSequenceKeypoint.new(1, 1) })
	g.Parent = m
	local core = Instance.new("Frame")
	core.AnchorPoint = Vector2.new(0.5, 0.5)
	core.Position = UDim2.fromScale(0.5, 0.5)
	core.Size = UDim2.fromScale(1, 0.35)
	core.BackgroundColor3 = Color3.fromRGB(30, 0, 0)
	core.BorderSizePixel = 0
	core.Parent = m
	marks[i] = m
end

scareRemote.OnClientEvent:Connect(function(model)
	if scaring or typeof(model) ~= "Instance" or not model:IsDescendantOf(workspace) then
		return
	end
	scaring = true
	local cam = workspace.CurrentCamera
	local C = FX.camera
	local H = model:GetAttribute("Height") or 14
	local oldFov = cam.FieldOfView
	local from = cam.CFrame
	cam.CameraType = Enum.CameraType.Scriptable
	local grade = Instance.new("ColorCorrectionEffect")
	grade.Saturation = -0.5
	grade.Contrast = 0.25
	grade.Parent = Lighting
	-- a cold light under its face, so it can be seen in the dark
	local lamp = Instance.new("Part")
	lamp.Name = "DigScareLight"
	lamp.Anchored = true
	lamp.CanCollide = false
	lamp.CanQuery = false
	lamp.CanTouch = false
	lamp.Transparency = 1
	lamp.Size = Vector3.new(0.2, 0.2, 0.2)
	lamp.Parent = workspace
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(150, 170, 205)
	light.Brightness = C.faceLight
	light.Range = 1.1 * H
	light.Shadows = true
	light.Parent = lamp

	local function at(beat, plus)
		return (beat == "start" and 0 or T[beat]) + plus
	end
	local cues = {}
	for _, c in ipairs(FX.sounds) do
		table.insert(cues, { time = at(c[4], c[5]), id = c[1], volume = c[2], speed = c[3] })
	end
	-- each jolt of the camera dies away quickly: { when, how hard }
	local kicks = { { 0, C.shakeAppear }, { T.strike, C.shakeStrike }, { T.kill, C.shakeHit } }

	local slashed, finished = false, false
	local start = os.clock()
	local function finish()
		if finished then
			return
		end
		finished = true
		RunService:UnbindFromRenderStep("DigScareCam")
		grade:Destroy()
		lamp:Destroy()
		cam.FieldOfView = oldFov
		flash.BackgroundTransparency = 1
		for _, m in ipairs(marks) do
			m.Visible = false
		end
		-- if you lived (it was taken away mid-scare) or you're down and crawling
		-- (SpinetinglerRevive), hand the camera back
		local char = player.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if hum and (hum.Health > 0 or char:GetAttribute("Downed")) then
			cam.CameraType = Enum.CameraType.Custom
			cam.CameraSubject = hum
		end
		task.delay(0.6, function()
			dark.BackgroundTransparency = 1
		end)
		scaring = false
	end
	-- interrupted: it was removed, or you respawned
	local gone = model.AncestryChanged:Connect(function()
		if not model:IsDescendantOf(workspace) then
			finish()
		end
	end)
	local respawn = player.CharacterAdded:Connect(finish)

	RunService:BindToRenderStep("DigScareCam", Enum.RenderPriority.Camera.Value + 1, function()
		local t = os.clock() - start
		local bones = heads[model]
		local head = bones and bones.head
		if not head then
			return
		end
		local mouth = bones.mouth or (head * CFrame.new(0, 0, -0.2 * H)).Position

		-- how far in front of its mouth the camera sits, beat by beat
		local d
		if t < T.appear then
			d = C.distStart + (C.distClose - C.distStart) * (1 - (1 - t / T.appear) ^ 3)
		elseif t < T.recoil then
			local u = (t - T.appear) / (T.recoil - T.appear)
			d = C.distClose + (C.distNear - C.distClose) * u * u * (3 - 2 * u)
		elseif t < T.strike then
			d = C.distNear + (C.distStrike - C.distNear) * (1 - (1 - (t - T.recoil) / (T.strike - T.recoil)) ^ 4)
		else
			d = C.distStrike + 0.01 * math.sin(t * 2.3)
		end

		-- the shake: a small constant tremor, plus a jolt at each beat that dies away
		local amp = C.tremor
		for _, k in ipairs(kicks) do
			if t >= k[1] then
				amp += k[2] * math.exp(-(t - k[1]) * C.shakeDecay)
			end
		end
		amp *= H
		local jolt = Vector3.new(math.noise(t * 31, 1), math.noise(t * 31, 2), math.noise(t * 31, 3)) * amp
		local tilt = CFrame.Angles(math.noise(t * 23, 4) * amp * 0.05, math.noise(t * 23, 5) * amp * 0.05, math.noise(t * 17, 6) * amp * 0.08)
		local eye = mouth + head.LookVector * d * H + jolt
		local cf = CFrame.lookAt(eye, mouth + Vector3.new(0, 0.04 * H, 0)) * tilt -- (a touch above the mouth: its eyes in frame too)
		if t < C.swing then
			cf = from:Lerp(cf, 1 - (1 - t / C.swing) ^ 2) -- (your view torn round onto it)
		end
		if slashed then
			-- knocked sideways by the hit
			local k = math.clamp((t - T.kill) / 0.25, 0, 1)
			cf *= CFrame.Angles(0, 0, -0.5 * (1 - (1 - k) ^ 2)) * CFrame.new(-0.12 * H * k, -0.06 * H * k, 0)
		end
		cam.CFrame = cf
		-- the view narrows as it closes in, and kicks wide for an instant on the strike
		local close = math.clamp(t / T.close, 0, 1)
		local punch = t >= T.strike and C.fovPunch * math.exp(-(t - T.strike) * 10) or 0
		cam.FieldOfView = C.fov - (C.fov - C.fovClose) * close * close * (3 - 2 * close) + punch
		-- the cold light just below and in front of its face
		lamp.CFrame = CFrame.new(mouth + head.LookVector * 0.12 * H - Vector3.new(0, 0.12 * H, 0))

		for i = #cues, 1, -1 do
			if t >= cues[i].time then
				sound(cues[i].id, cues[i].volume, cues[i].speed)
				table.remove(cues, i)
			end
		end

		if not slashed and t >= T.kill - 0.05 then
			slashed = true
			sfx("chop")
			flash.BackgroundTransparency = 0.25
			for i, m in ipairs(marks) do
				m.Visible = true
				m.Size = UDim2.new(0, 0, 0, m.Size.Y.Offset)
				task.delay((i - 1) * 0.025, function()
					m:TweenSize(UDim2.new(1.3, 0, 0, m.Size.Y.Offset), Enum.EasingDirection.Out, Enum.EasingStyle.Quad, 0.09, true)
				end)
			end
		end
		if slashed then
			flash.BackgroundTransparency = math.min(0.6, flash.BackgroundTransparency + 0.01)
		end
		-- and at the very end, everything goes dark
		dark.BackgroundTransparency = 1 - math.clamp((t - (T.hold - C.darkFade)) / C.darkFade, 0, 1)
	end)

	task.wait(T.hold)
	gone:Disconnect()
	respawn:Disconnect()
	finish()
end)
