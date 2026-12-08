--[[
	SPINETINGLER - The Angered Demon (player side)
	------------------------------------------------------------
	SETUP: LocalScript in StarterPlayer > StarterPlayerScripts (the game).
	Works with ServerScriptService > DemonAI and ReplicatedStorage > DemonModel.

	- Animates every demon (DemonModel.solve: heavy, twitching strides; hunched and jerking when
	  angered; looking back over its shoulder as it slinks off).
	- When it's angered at YOU: your screen bleeds deep red, occult sigils surface faintly across
	  it, and now and then, somewhere, small text: "they are coming".
	- Its footsteps: deep, heavy footfalls synced to its stride (louder, with a slam, when it's
	  angered), and your view jolts with each one when it's close.
	- When it catches you (DemonKill): one black frame, then it's right in front of wherever you're
	  looking (you are never turned round), shrieking in your face with its blade up, and brings it
	  down through you. The game's own death screen and spectating take over from there; your team
	  can still revive you.
	- Trapped between it and Dig (Dig has come up in front of you while the demon is close
	  behind): you start breathing frantically, faster and more desperately the longer it lasts.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local Debris = game:GetService("Debris")
local SoundService = game:GetService("SoundService")

local DemonModel = require(ReplicatedStorage:WaitForChild("DemonModel"))
local killRemote = ReplicatedStorage:WaitForChild("DemonKill")
local KILL = DemonModel.KILL

--// CONFIG ------------------------------------------------------
local ANIMATE_RANGE = 320 -- studs: demons further from your camera than this aren't animated

-- angered at you: the red
local RED_FADE_IN = 0.35 -- seconds (sudden)
local RED_FADE_OUT = 1.6
local SIGILS = 5 -- how many sigils can be on screen at once (they come and go)
local COMING_TEXT = "they are coming"
local COMING_EVERY = { 2.5, 7 } -- seconds between the text appearing (random)

-- its footsteps (all played together on every footfall, from where it is)
local STEP_LAYERS = {
	{ "rbxassetid://84939363835764", 3.2, { 0.4, 0.47 } }, -- your footstep, dropped way down: a huge foot
	{ "rbxassetid://9120950231", 2.4, { 0.5, 0.6 }, 0.55 }, -- a heavy thud under it (first 0.55 s of the clip)
}
local STEP_ANGRY_LAYER = { "rbxassetid://7385343500", 1.2, { 0.55, 0.65 }, 0.5 } -- a slam on top while it charges
local STEP_ANGRY_BOOST = 1.4 -- louder while angered
local STEP_HEARING = 170 -- studs
local STEP_SHAKE_RANGE = 45 -- studs: nearer than this, each step jolts your view
local STEP_SHAKE = 0.7 -- degrees at point blank (doubled while it's angered)

-- the kill
local KILL_DISTANCE = 3.6 -- studs in front of you it appears (keep equal to DemonAI's KILL_DISTANCE)
local HIT_SOUNDS = { { "rbxassetid://94263689957700", 2.5, 0.9 }, { "rbxassetid://7385343500", 2, 0.75 } }
local STING_SOUND = { "rbxassetid://6929727004", 2.2, 0.5 } -- as it lunges
local KILL_FOV = 52
local KILL_LIGHT = Color3.fromRGB(200, 212, 255) -- a cold light on its face, so you see it in the dark

-- trapped between it and Dig
local TRAP_DEMON_RANGE = 45 -- studs: the demon this close...
local TRAP_DIG_RANGE = 60 -- ...and Dig up out of the ground this close in front of you
local TRAP_CONE = 70 -- degrees either side of where you face that count as "in front"
local BREATH_SOUND = "rbxassetid://94952921557556" -- fast panicked breathing (looped)
--// END CONFIG --------------------------------------------------

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local rng = Random.new()

-- the sounds DemonAI plays the moment it appears or snaps (the cough, the wheeze, the scream),
-- loaded now so they aren't late when it happens
task.spawn(function()
	local list = {}
	for _, id in ipairs({ 9116461348, 9120494643, 136542763428450, 6929727004, 76863516153951, 84939363835764, 9120950231, 7385343500, 94263689957700 }) do
		local s = Instance.new("Sound")
		s.SoundId = "rbxassetid://" .. id
		table.insert(list, s)
	end
	pcall(function()
		game:GetService("ContentProvider"):PreloadAsync(list)
	end)
end)

local function oneShot(id, volume, speed, parent)
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = volume
	s.PlaybackSpeed = speed or 1
	s.Parent = parent or SoundService
	s:Play()
	Debris:AddItem(s, 10)
	return s
end

local function myDemonState()
	for _, m in ipairs(CollectionService:GetTagged("Demon")) do
		if m:IsDescendantOf(workspace) and m:GetAttribute("Target") == player.UserId then
			return m, m:GetAttribute("State")
		end
	end
	return nil
end

--// ANIMATION + FOOTSTEPS ---------------------------------------
local anim = {} -- [model] = { joints, last, phase, speed, steps }
local stepShake = 0 -- degrees of view jolt, set by its steps, decays (applied further down)
local clipCut = setmetatable({}, { __mode = "k" }) -- [sound] = play count, so a late cut can't stop a newer step

local function stepSound(spec, parent)
	local s = Instance.new("Sound")
	s.SoundId = spec[1]
	s.RollOffMode = Enum.RollOffMode.InverseTapered
	s.RollOffMinDistance = 14
	s.RollOffMaxDistance = STEP_HEARING
	s.Parent = parent
	return s
end

-- two sounds per layer, alternated, so a step never cuts off the one before it
local function layer(spec, parent)
	return { spec = spec, sounds = { stepSound(spec, parent), stepSound(spec, parent) }, n = 1 }
end

local function fire(l, boost, pitchUp)
	l.n = l.n % 2 + 1
	local s, spec = l.sounds[l.n], l.spec
	s.Volume = spec[2] * boost
	s.PlaybackSpeed = rng:NextNumber(spec[3][1], spec[3][2]) + pitchUp
	s.TimePosition = 0
	s:Play()
	if spec[4] then
		local n = (clipCut[s] or 0) + 1
		clipCut[s] = n
		task.delay(spec[4], function()
			if clipCut[s] == n then
				s:Stop()
			end
		end)
	end
end

local function footstep(a, root, angry, dist)
	if dist > STEP_HEARING then
		return
	end
	if not a.steps then
		a.steps = { angry = layer(STEP_ANGRY_LAYER, root) }
		for i, spec in ipairs(STEP_LAYERS) do
			a.steps[i] = layer(spec, root)
		end
	end
	local boost, up = angry and STEP_ANGRY_BOOST or 1, angry and 0.05 or 0
	for _, l in ipairs(a.steps) do
		fire(l, boost, up)
	end
	if angry then
		fire(a.steps.angry, 1, 0)
	end
	if dist < STEP_SHAKE_RANGE then
		stepShake = math.max(stepShake, STEP_SHAKE * (angry and 2 or 1) * (1 - dist / STEP_SHAKE_RANGE) ^ 2)
	end
end
CollectionService:GetInstanceRemovedSignal("Demon"):Connect(function(m)
	anim[m] = nil
end)

RunService:BindToRenderStep("DemonPose", Enum.RenderPriority.Camera.Value - 1, function(dt)
	local camPos = workspace.CurrentCamera.CFrame.Position
	local now = workspace:GetServerTimeNow()
	local clock = os.clock()
	for _, m in ipairs(CollectionService:GetTagged("Demon")) do
		local root = m.PrimaryPart
		if root and m:IsDescendantOf(workspace) and (root.Position - camPos).Magnitude < ANIMATE_RANGE then
			local a = anim[m]
			if not a then
				a = { joints = DemonModel.joints(m), last = root.Position, phase = 0, speed = 0 }
				anim[m] = a
			end
			local moved = Vector3.new(root.Position.X - a.last.X, 0, root.Position.Z - a.last.Z).Magnitude
			a.last = root.Position
			if moved > 8 then
				moved = 0 -- (a jump, not a step)
			end
			a.speed += ((dt > 0 and moved / dt or 0) - a.speed) * math.min(1, dt * 8)
			local advanced = a.phase + moved / DemonModel.STRIDE
			local footfall = math.floor(advanced * 2) > math.floor(a.phase * 2) -- (a foot lands at 0 and 0.5)
			a.phase = advanced % 1
			local state = m:GetAttribute("State") or "Hunt"
			if footfall and state ~= "Kill" then
				footstep(a, root, state == "Angered", (root.Position - camPos).Magnitude)
			end
			DemonModel.pose(a.joints, DemonModel.solve({
				state = state,
				t = now - (m:GetAttribute("T0") or now),
				phase = a.phase,
				speed = a.speed,
				clock = clock + (m:GetAttribute("T0") or 0) % 100,
			}))
		end
	end
end)

--// ANGERED: THE RED ---------------------------------------------
local gui = Instance.new("ScreenGui")
gui.Name = "DemonFX"
gui.IgnoreGuiInset = true
gui.ResetOnSpawn = false
gui.DisplayOrder = 55
gui.Enabled = false
gui.Parent = playerGui

local red = Instance.new("Frame")
red.Size = UDim2.fromScale(1, 1)
red.BackgroundColor3 = Color3.fromRGB(70, 0, 0)
red.BorderSizePixel = 0
red.BackgroundTransparency = 1
red.Parent = gui
-- darker at the edges, like the blood is gathering at the corners of your eyes
local function edge(rot)
	local f = Instance.new("Frame")
	f.Size = UDim2.fromScale(1, 1)
	f.BackgroundColor3 = Color3.fromRGB(25, 0, 0)
	f.BorderSizePixel = 0
	f.Parent = red
	local g = Instance.new("UIGradient")
	g.Rotation = rot
	g.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.28, 1), NumberSequenceKeypoint.new(0.72, 1), NumberSequenceKeypoint.new(1, 0) })
	g.Parent = f
	return f
end
local edges = { edge(0), edge(90) }

local sigilLayer = Instance.new("Frame")
sigilLayer.Size = UDim2.fromScale(1, 1)
sigilLayer.BackgroundTransparency = 1
sigilLayer.Parent = gui

local grade = Instance.new("ColorCorrectionEffect")
grade.Name = "DemonRed"
grade.Enabled = false
grade.Parent = Lighting

-- one sigil: a double ring, an inverted pentagram drawn edge to edge, a ring of old glyphs
local GLYPHS = { "ᛉ", "ᛟ", "ᚦ", "ᛗ", "ᛞ", "ᚱ", "ᛇ", "ᛜ", "ᚾ", "ᛏ", "ᛒ", "ᚨ" }
local function line(parent, a, b, thick, color)
	local mid, d = (a + b) / 2, b - a
	local f = Instance.new("Frame")
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.Position = UDim2.fromScale(mid.X, mid.Y)
	f.Size = UDim2.new(d.Magnitude, 0, 0, thick)
	f.Rotation = math.deg(math.atan2(d.Y, d.X))
	f.BackgroundColor3 = color
	f.BorderSizePixel = 0
	f.BackgroundTransparency = 1
	f.Parent = parent
	return f
end
local function ring(parent, scale, thick, color)
	local f = Instance.new("Frame")
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.Position = UDim2.fromScale(0.5, 0.5)
	f.Size = UDim2.fromScale(scale, scale)
	f.BackgroundTransparency = 1
	f.Parent = parent
	Instance.new("UICorner", f).CornerRadius = UDim.new(0.5, 0)
	local s = Instance.new("UIStroke")
	s.Thickness = thick
	s.Color = color
	s.Transparency = 1
	s.Parent = f
	return s
end
local function makeSigil()
	local color = Color3.fromRGB(150, 8, 8)
	local holder = Instance.new("Frame")
	holder.AnchorPoint = Vector2.new(0.5, 0.5)
	holder.BackgroundTransparency = 1
	local aspect = Instance.new("UIAspectRatioConstraint")
	aspect.Parent = holder
	ring(holder, 1, 2, color)
	ring(holder, 0.9, 1, color)
	ring(holder, 0.62, 1, color)
	-- the five points, point down, joined every second one
	local pts = {}
	for i = 0, 4 do
		local ang = math.rad(90 + i * 72)
		pts[i] = Vector2.new(0.5 + math.cos(ang) * 0.45, 0.5 + math.sin(ang) * 0.45)
	end
	for i = 0, 4 do
		line(holder, pts[i], pts[(i + 2) % 5], 2, color)
	end
	-- glyphs around the rim
	for i = 0, 11 do
		local ang = math.rad(i * 30 + 15)
		local l = Instance.new("TextLabel")
		l.AnchorPoint = Vector2.new(0.5, 0.5)
		l.Position = UDim2.fromScale(0.5 + math.cos(ang) * 0.475, 0.5 + math.sin(ang) * 0.475)
		l.Size = UDim2.fromScale(0.08, 0.08)
		l.Rotation = i * 30 + 105
		l.BackgroundTransparency = 1
		l.Text = GLYPHS[i % #GLYPHS + 1]
		l.TextScaled = true
		l.Font = Enum.Font.Garamond
		l.TextColor3 = color
		l.TextTransparency = 1
		l.Parent = holder
	end
	holder.Parent = sigilLayer
	-- everything in it, to fade together (each one's own transparency)
	local fade = {}
	for _, d in ipairs(holder:GetDescendants()) do
		if d:IsA("UIStroke") then
			table.insert(fade, { d, "Transparency" })
		elseif d:IsA("TextLabel") then
			table.insert(fade, { d, "TextTransparency" })
		elseif d:IsA("Frame") and d.Parent == holder and not d:FindFirstChildOfClass("UIStroke") then
			table.insert(fade, { d, "BackgroundTransparency" })
		end
	end
	return holder, fade
end

local sigils = {} -- { frame, fade, born, life, spin, peak }
for _ = 1, SIGILS do
	local frame, fade = makeSigil()
	table.insert(sigils, { frame = frame, fade = fade, born = -math.huge, life = 0, shown = -1 })
end
local function placeSigil(s, now)
	local size = rng:NextInteger(80, 200)
	s.frame.Size = UDim2.fromOffset(size, size)
	s.frame.Position = UDim2.fromScale(rng:NextNumber(0.06, 0.94), rng:NextNumber(0.08, 0.92))
	s.frame.Rotation = rng:NextNumber(0, 360)
	s.born, s.life = now + rng:NextNumber(0, 2.5), rng:NextNumber(2.5, 5)
	s.spin = rng:NextNumber(-8, 8)
	s.peak = rng:NextNumber(0.05, 0.14) -- (subtle: never more than faint)
end

local redAlpha, wasAngry, angrySince = 0, false, 0
local nextText = 0
local function comingText()
	local l = Instance.new("TextLabel")
	l.AnchorPoint = Vector2.new(0.5, 0.5)
	l.Position = UDim2.fromScale(rng:NextNumber(0.12, 0.88), rng:NextNumber(0.12, 0.88))
	l.Size = UDim2.fromOffset(220, 22)
	l.BackgroundTransparency = 1
	l.Text = COMING_TEXT
	l.Font = Enum.Font.SpecialElite
	l.TextSize = rng:NextInteger(13, 17)
	l.TextColor3 = rng:NextNumber() < 0.5 and Color3.fromRGB(10, 0, 0) or Color3.fromRGB(190, 20, 20)
	l.Rotation = rng:NextNumber(-6, 6)
	l.Parent = gui
	local born, life = os.clock(), rng:NextNumber(0.5, 1.3)
	local conn
	conn = RunService.RenderStepped:Connect(function()
		local t = os.clock() - born
		if t > life or not gui.Enabled then
			conn:Disconnect()
			l:Destroy()
			return
		end
		l.Position += UDim2.fromOffset(rng:NextNumber(-1, 1), rng:NextNumber(-1, 1)) -- (a faint tremble)
		l.TextTransparency = t > life - 0.12 and 1 or 0
	end)
end

RunService.RenderStepped:Connect(function(dt)
	local _, state = myDemonState()
	local angry = state == "Angered"
	local now = os.clock()
	if angry and not wasAngry then
		angrySince = now
		nextText = now + rng:NextNumber(1, 2.5)
		for _, s in ipairs(sigils) do
			placeSigil(s, now)
		end
	end
	wasAngry = angry
	redAlpha = math.clamp(redAlpha + (angry and dt / RED_FADE_IN or -dt / RED_FADE_OUT), 0, 1)
	if redAlpha <= 0 then
		if gui.Enabled then
			gui.Enabled = false
			grade.Enabled = false
		end
		return
	end
	gui.Enabled = true
	grade.Enabled = true
	-- the red throbs with a heartbeat
	local beat = math.max(0, math.sin(now * 7.5)) ^ 6
	local onset = math.max(0, 1 - (now - angrySince) / 0.5) * (angry and 1 or 0) -- (the first hit is hardest)
	red.BackgroundTransparency = 1 - redAlpha * (0.2 + beat * 0.06 + onset * 0.3)
	for _, e in ipairs(edges) do
		e.BackgroundTransparency = 1 - redAlpha * 0.6
	end
	-- (red, not darker: you still have to be able to see where you're running)
	grade.TintColor = Color3.new(1, 1 - redAlpha * 0.32, 1 - redAlpha * 0.34)
	grade.Saturation = -0.25 * redAlpha
	grade.Contrast = 0.15 * redAlpha

	for _, s in ipairs(sigils) do
		local t = now - s.born
		if t > s.life and angry then
			placeSigil(s, now)
			t = now - s.born
		end
		local k = (t >= 0 and t <= s.life) and math.sin(math.pi * t / s.life) or 0
		local tr = 1 - k * s.peak * redAlpha
		if math.abs(tr - s.shown) > 0.004 then -- (only touch the ~30 pieces when it visibly changes)
			s.shown = tr
			for _, f in ipairs(s.fade) do
				f[1][f[2]] = tr
			end
		end
		s.frame.Rotation += s.spin * dt
	end
	if angry and now >= nextText then
		nextText = now + rng:NextNumber(COMING_EVERY[1], COMING_EVERY[2])
		comingText()
	end
end)

--// THE KILL ----------------------------------------------------
-- It never turns you round: it appears in front of wherever you're looking (on your screen it's
-- put exactly in front of your camera; everyone else sees where the server put it, in front of you).
local killing = nil -- the model, while the sequence plays

local killGui = Instance.new("ScreenGui")
killGui.Name = "DemonKill"
killGui.IgnoreGuiInset = true
killGui.ResetOnSpawn = false
killGui.DisplayOrder = 62
killGui.Parent = playerGui
local flash = Instance.new("Frame")
flash.Size = UDim2.fromScale(1, 1)
flash.BackgroundColor3 = Color3.new(0, 0, 0)
flash.BackgroundTransparency = 1
flash.BorderSizePixel = 0
flash.Parent = killGui

local faceLight = Instance.new("Part")
faceLight.Name = "DemonKillLight"
faceLight.Size = Vector3.new(0.2, 0.2, 0.2)
faceLight.Transparency = 1
faceLight.Anchored = true
faceLight.CanCollide = false
faceLight.CanQuery = false
faceLight.CanTouch = false
local lamp = Instance.new("PointLight")
lamp.Color = KILL_LIGHT
lamp.Range = 11
lamp.Brightness = 2.6
lamp.Shadows = true
lamp.Parent = faceLight

local wallParams = RaycastParams.new()
wallParams.FilterType = Enum.RaycastFilterType.Exclude
wallParams.RespectCanCollide = true

local function endKill(cam, oldFov)
	RunService:UnbindFromRenderStep("DemonKillCam")
	faceLight.Parent = nil
	cam.FieldOfView = oldFov
	flash.BackgroundTransparency = 1
	local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	cam.CameraType = Enum.CameraType.Custom
	if hum then
		cam.CameraSubject = hum
	end
	killing = nil
end

killRemote.OnClientEvent:Connect(function(model, start)
	if typeof(model) ~= "Instance" or not model:IsDescendantOf(workspace) then
		return
	end
	if not start then
		if killing == model then
			killing = false -- (the camera loop below sees this and ends)
		end
		return
	end
	if killing then
		return
	end
	local head = model:FindFirstChild("Head", true)
	local char = player.Character
	local myHead = char and char:FindFirstChild("Head")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not (head and myHead and hrp and hum) then
		return
	end
	killing = model
	local cam = workspace.CurrentCamera
	local oldFov = cam.FieldOfView

	-- the way you're facing right now (yaw only: you are never turned)
	local look = cam.CFrame.LookVector * Vector3.new(1, 0, 1)
	if look.Magnitude < 0.1 then
		look = hrp.CFrame.LookVector * Vector3.new(1, 0, 1)
	end
	look = look.Magnitude > 0.1 and look.Unit or Vector3.new(0, 0, -1)
	local eye = myHead.Position + Vector3.new(0, 0.3, 0) + look * 0.6 -- (just in front of your own head)

	-- it stands right in front of you; nearer if there's a wall, so it's never inside it
	wallParams.FilterDescendantsInstances = { char, model }
	local wall = workspace:Raycast(eye, look * KILL_DISTANCE, wallParams)
	local dist = math.clamp(wall and wall.Distance + 1.2 or KILL_DISTANCE, 2.2, KILL_DISTANCE)
	local feetY = hrp.Position.Y - hrp.Size.Y / 2 - hum.HipHeight
	local spot = Vector3.new(eye.X, feetY, eye.Z) + look * dist
	model:PivotTo(CFrame.lookAt(spot, spot - look)) -- (on your screen only; the server moves it on after)

	cam.CameraType = Enum.CameraType.Scriptable
	flash.BackgroundColor3 = Color3.new(0, 0, 0)
	flash.BackgroundTransparency = 0 -- one black frame hides it appearing
	faceLight.Parent = workspace
	local start0 = os.clock()
	local cues = {
		{ KILL.cut, function()
			flash.BackgroundTransparency = 1
			oneShot(STING_SOUND[1], STING_SOUND[2], STING_SOUND[3])
		end },
		{ KILL.strike, function()
			for _, h in ipairs(HIT_SOUNDS) do
				oneShot(h[1], h[2], h[3])
			end
			flash.BackgroundColor3 = Color3.fromRGB(150, 0, 0)
			flash.BackgroundTransparency = 0.05
		end },
	}
	RunService:BindToRenderStep("DemonKillCam", Enum.RenderPriority.Camera.Value + 2, function(dt)
		local t = os.clock() - start0
		if killing ~= model or t > KILL.length or not model.Parent or not head.Parent then
			endKill(cam, oldFov)
			return
		end
		local face = head.Position
		-- look at its face by tilting up or down only, never sideways
		local h = math.max(0.6, (face - eye):Dot(look))
		local aim = eye + look * h
		aim = Vector3.new(aim.X, face.Y, aim.Z)
		local struck = t >= KILL.strike
		local amp = struck and 0.22 * math.exp(-(t - KILL.strike) * 7) or 0.015 + 0.035 * math.min(1, t / KILL.rear)
		local shake = CFrame.Angles(math.noise(t * 30, 1) * amp, math.noise(t * 30, 2) * amp, math.noise(t * 24, 3) * amp * 0.8)
		local cf = CFrame.lookAt(eye, aim) * shake
		if struck then
			-- knocked down and sideways by the blow
			local k = math.clamp((t - KILL.strike) / 0.35, 0, 1)
			k = 1 - (1 - k) ^ 3
			cf *= CFrame.Angles(-0.25 * k, 0, 0.55 * k) * CFrame.new(0.2 * k, -1.4 * k, 0)
			flash.BackgroundTransparency = math.min(1, flash.BackgroundTransparency + dt * 1.6)
		end
		cam.CFrame = cf
		-- a cold light hanging between you and it, so its face reads in the dark
		faceLight.CFrame = CFrame.new(eye + (face - eye).Unit * 1 - Vector3.new(0, 0.7, 0))
		-- narrow (it fills the screen), pushing in as the blade comes, then thrown wide by the hit
		if struck then
			cam.FieldOfView = KILL_FOV + (oldFov + 10 - KILL_FOV) * math.min(1, (t - KILL.strike) / 0.12)
		else
			cam.FieldOfView = KILL_FOV - 6 * (t / KILL.strike)
		end
		for i = #cues, 1, -1 do
			if t >= cues[i][1] then
				local f = cues[i][2]
				table.remove(cues, i)
				task.spawn(f)
			end
		end
	end)
end)

-- a new body (revived) never inherits a half-played kill
player.CharacterAdded:Connect(function()
	if killing then
		killing = false
	end
end)

--// ITS FOOTSTEPS: THE JOLT ----------------------------------------
-- Same pattern as SpinetinglerSprint: take the jolt off just before Roblox's camera reads the
-- view, put it back on after, so it never accumulates.
local jolt, joltOn = CFrame.identity, false
RunService:BindToRenderStep("DemonStepJoltPre", Enum.RenderPriority.Camera.Value - 2, function()
	if joltOn then
		joltOn = false
		local cam = workspace.CurrentCamera
		cam.CFrame *= jolt:Inverse()
	end
end)
RunService:BindToRenderStep("DemonStepJolt", Enum.RenderPriority.Camera.Value + 3, function(dt)
	stepShake *= math.exp(-dt * 10)
	local cam = workspace.CurrentCamera
	if stepShake < 0.01 or killing or cam.CameraType == Enum.CameraType.Scriptable then
		return
	end
	local k, c = math.rad(stepShake), os.clock()
	jolt = CFrame.Angles(-k, k * 0.5 * math.noise(c * 25, 1), k * 0.7 * math.noise(c * 25, 2))
	cam.CFrame *= jolt
	joltOn = true
end)

--// TRAPPED BETWEEN TWO OF THEM ----------------------------------
local breath = Instance.new("Sound")
breath.SoundId = BREATH_SOUND
breath.Looped = true
breath.Volume = 0
breath.Parent = SoundService
local trapped, trappedFor = false, 0

local function isTrapped()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not (hum and hrp and hum.Health > 0) or killing then
		return false
	end
	local demonNear = false
	for _, m in ipairs(CollectionService:GetTagged("Demon")) do
		local root = m.PrimaryPart
		local st = m:GetAttribute("State")
		if root and (st == "Hunt" or st == "Angered") and (root.Position - hrp.Position).Magnitude < TRAP_DEMON_RANGE then
			demonNear = true
		end
	end
	if not demonNear then
		return false
	end
	local look = Vector3.new(hrp.CFrame.LookVector.X, 0, hrp.CFrame.LookVector.Z).Unit
	for _, d in ipairs(CollectionService:GetTagged("Dig")) do
		local rootCF = d:GetAttribute("Root")
		local st = d:GetAttribute("State")
		if typeof(rootCF) == "CFrame" and st ~= "Burrow" and d:IsDescendantOf(workspace) then
			local to = rootCF.Position - hrp.Position
			local f = Vector3.new(to.X, 0, to.Z)
			if f.Magnitude < TRAP_DIG_RANGE and f.Magnitude > 0.1 and look:Dot(f.Unit) > math.cos(math.rad(TRAP_CONE)) then
				return true
			end
		end
	end
	return false
end

task.spawn(function()
	while true do
		local dt = task.wait(0.2)
		trapped = isTrapped()
		trappedFor = trapped and trappedFor + dt or 0
		-- louder and faster the longer it lasts; fades out (quickly) when it's over
		local want = trapped and math.min(1.6, 0.7 + trappedFor * 0.12) or 0
		if trapped and not breath.IsPlaying then
			breath.TimePosition = rng:NextNumber(0, 2)
			breath:Play()
		end
		breath.Volume += (want - breath.Volume) * (trapped and 0.5 or 0.35)
		breath.PlaybackSpeed = 1 + math.min(0.35, trappedFor * 0.04)
		if not trapped and breath.Volume < 0.03 and breath.IsPlaying then
			breath:Stop()
		end
	end
end)
