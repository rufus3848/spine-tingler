--[[
	SPINETINGLER - The Angered Demon (player side)
	------------------------------------------------------------
	SETUP: LocalScript in StarterPlayer > StarterPlayerScripts (the game).
	Works with ServerScriptService > DemonAI and ReplicatedStorage > DemonModel.

	- Animates every demon (DemonModel.solve: heavy, twitching strides; hunched and jerking when
	  angered; looking back over its shoulder as it slinks off).
	- When it's angered at YOU: your screen bleeds deep red, occult sigils surface faintly across
	  it, and now and then, somewhere, small text: "they are coming".
	- When it catches you (DemonKill): your view is dragged round onto it, held there for two
	  seconds, it whispers "dont move" right by your ear, then lunges with its blade. The game's
	  own death screen and spectating take over from there; your team can still revive you.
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

-- the kill
local WHISPER_TEXT = "dont move" -- spoken (text to speech, pitched down, whispered)
local WHISPER_VOICE = "9" -- the text-to-speech voice ("1" to "10")
local WHISPER_SOUND = "rbxassetid://9126213995" -- breathy whisper bed under the words
local HIT_SOUNDS = { { "rbxassetid://94263689957700", 2.5, 0.9 }, { "rbxassetid://7385343500", 2, 0.75 } }
local STING_SOUND = { "rbxassetid://6929727004", 2.2, 0.5 } -- as it lunges
local KILL_FOV = 48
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
	for _, id in ipairs({ 9116461348, 9120494643, 136542763428450, 6929727004, 76863516153951 }) do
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

--// ANIMATION ---------------------------------------------------
local anim = {} -- [model] = { joints, last, phase, speed, state, t0 }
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
			a.phase = (a.phase + moved / DemonModel.STRIDE) % 1
			local state = m:GetAttribute("State") or "Hunt"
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
local killing = nil -- the model, while the sequence plays

local flash = Instance.new("Frame")
flash.Size = UDim2.fromScale(1, 1)
flash.BackgroundColor3 = Color3.fromRGB(150, 0, 0)
flash.BackgroundTransparency = 1
flash.BorderSizePixel = 0
local killGui = Instance.new("ScreenGui")
killGui.Name = "DemonKill"
killGui.IgnoreGuiInset = true
killGui.ResetOnSpawn = false
killGui.DisplayOrder = 62
killGui.Parent = playerGui
flash.Parent = killGui

-- "dont move", spoken by a voice made from text, pitched down, close and breathy. Made (and
-- loaded) when the kill starts; returns the function that says it.
local function prepareWhisper(near)
	local parts = {}
	local ok = pcall(function()
		local tts = Instance.new("AudioTextToSpeech")
		tts.Text = WHISPER_TEXT
		tts.VoiceId = WHISPER_VOICE
		tts.Speed = 0.72
		tts.Pitch = -6
		tts.Volume = 1.2
		local pitch = Instance.new("AudioPitchShifter")
		pitch.Pitch = 0.78
		local reverb = Instance.new("AudioReverb")
		reverb.WetLevel = -8
		reverb.DecayTime = 0.9
		local out = Instance.new("AudioDeviceOutput")
		parts = { tts, pitch, reverb, out }
		for _, i in ipairs(parts) do
			i.Parent = near
		end
		local function wire(a, b)
			local w = Instance.new("Wire")
			w.SourceInstance, w.TargetInstance = a, b
			w.Parent = near
			table.insert(parts, w)
		end
		wire(tts, pitch)
		wire(pitch, reverb)
		wire(reverb, out)
	end)
	if not ok then
		warn("[Demon] couldn't make the whisper (text to speech unavailable)")
	end
	return function()
		oneShot(WHISPER_SOUND, 0.35, 0.8)
		if parts[1] then
			parts[1]:Play()
		end
		for _, i in ipairs(parts) do
			Debris:AddItem(i, 4)
		end
	end
end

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
lamp.Range = 13
lamp.Brightness = 2.4
lamp.Shadows = true
lamp.Parent = faceLight

local function endKill(cam, oldFov, model)
	RunService:UnbindFromRenderStep("DemonKillCam")
	faceLight.Parent = nil
	cam.FieldOfView = oldFov
	flash.BackgroundTransparency = 1
	local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	cam.CameraType = Enum.CameraType.Custom
	if hum then
		cam.CameraSubject = hum
	end
	-- the angered sounds come back up (they were hushed for the whisper)
	if model then
		for _, s in ipairs(model:GetDescendants()) do
			if s:IsA("Sound") and s:GetAttribute("_v") then
				s.Volume = s:GetAttribute("_v")
				s:SetAttribute("_v", nil)
			end
		end
	end
	killing = nil
end

killRemote.OnClientEvent:Connect(function(model, start)
	if typeof(model) ~= "Instance" or not model:IsDescendantOf(workspace) then
		return
	end
	if not start then
		if killing == model then
			killing = false -- (the loop below sees this and ends)
		end
		return
	end
	if killing then
		return
	end
	local head = model:FindFirstChild("Head", true)
	local char = player.Character
	local myHead = char and char:FindFirstChild("Head")
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not (head and myHead and hum) then
		return
	end
	killing = model
	local cam = workspace.CurrentCamera
	local from, oldFov = cam.CFrame, cam.FieldOfView
	cam.CameraType = Enum.CameraType.Scriptable
	local whisper = prepareWhisper(myHead)
	local start0 = os.clock()
	local cues = {
		{ KILL.whisper, function()
			-- everything else goes quiet around the words
			for _, s in ipairs(model:GetDescendants()) do
				if s:IsA("Sound") and not s:GetAttribute("_v") then
					s:SetAttribute("_v", s.Volume)
					s.Volume *= 0.1
				end
			end
			whisper()
		end },
		{ KILL.lunge - 0.08, function()
			oneShot(STING_SOUND[1], STING_SOUND[2], STING_SOUND[3])
		end },
		{ KILL.strike, function()
			for _, h in ipairs(HIT_SOUNDS) do
				oneShot(h[1], h[2], h[3])
			end
			flash.BackgroundTransparency = 0.1
		end },
	}
	local eye0 = myHead.Position + Vector3.new(0, 0.35, 0)
	faceLight.Parent = workspace
	RunService:BindToRenderStep("DemonKillCam", Enum.RenderPriority.Camera.Value + 2, function()
		local t = os.clock() - start0
		if killing ~= model or t > KILL.length or not model.Parent then
			endKill(cam, oldFov, model)
			return
		end
		local face = head.Position
		-- held on it, breathing; drawn in a little as it leans in to whisper; then it's in your face
		local push = math.clamp((t - KILL.whisper) / (KILL.lunge - KILL.whisper), 0, 1) * 0.6
		local eye = eye0 + (face - eye0).Unit * push
		local amp = 0.004 + (t > KILL.lunge and 0.05 or 0) + (t > KILL.strike and 0.2 * math.exp(-(t - KILL.strike) * 6) or 0)
		local shake = CFrame.Angles(math.noise(t * 28, 1) * amp, math.noise(t * 28, 2) * amp, math.noise(t * 22, 3) * amp)
		local sway = CFrame.Angles(math.sin(t * 1.7) * 0.006, math.sin(t * 1.3) * 0.008, 0) -- (your own breathing)
		local cf = CFrame.lookAt(eye, face) * sway * shake
		if t < KILL.turn then
			-- dragged round: slow to start, whipping through the middle, settling on it
			local k = t / KILL.turn
			k = k < 0.5 and 4 * k ^ 3 or 1 - (-2 * k + 2) ^ 3 / 2
			cf = from:Lerp(cf, k)
		end
		if t > KILL.strike then
			local k = math.clamp((t - KILL.strike) / 0.15, 0, 1)
			cf *= CFrame.Angles(0, 0, 0.35 * k) * CFrame.new(0.3 * k, -0.4 * k, 0)
		end
		cam.CFrame = cf
		-- the light hangs just below your eyes, between you and it
		faceLight.CFrame = CFrame.new(eye + (face - eye).Unit * 1.2 - Vector3.new(0, 0.9, 0))
		local close = math.clamp((t - KILL.prep) / (KILL.strike - KILL.prep), 0, 1)
		cam.FieldOfView = oldFov + (KILL_FOV - oldFov) * math.min(1, t / KILL.turn) * 0.5 + (KILL_FOV - oldFov) * 0.5 * close
		flash.BackgroundTransparency = math.min(1, flash.BackgroundTransparency + 0.025)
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
