--[[
	SPINETINGLER - The Demon (player side)
	------------------------------------------------------------
	SETUP: LocalScript in StarterPlayer > StarterPlayerScripts. Works with ServerScriptService > EncounterAI,
	ReplicatedStorage > EncounterConfig, CreatureRig, DemonClipData and CreatureRigs.Demon.

	The server moves one invisible part (tag "Demon") and says what it's doing (State, T0). This draws the creature there,
	smoothly, on every screen, from its Blender clips:
	- Grace: it gets up off the floor behind you and screams for exactly five seconds.
	- Chase: it runs, its stride matched to the ground it covers; close in, the claw comes out and the blade goes up.
	  Its feet shake your view. If it's after YOU: the red, the sigils, "they are coming", and your own panicked breath.
	- Kill, if it's you: its own jumpscare (Blender clip "Scare") on a copy made for your eyes only. The blade lands at
	  KILL.strike, when the server downs you; the death screen and spectating take over from there. Everyone else sees
	  it cut you down.
	- Leaving: it's dragged backwards into the dark.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local SoundService = game:GetService("SoundService")

local C = require(ReplicatedStorage:WaitForChild("EncounterConfig"))
local CreatureRig = require(ReplicatedStorage:WaitForChild("CreatureRig"))
local Sounds = require(ReplicatedStorage:WaitForChild("EncounterSound"))
local remote = ReplicatedStorage:WaitForChild("Encounter")
local KILL = C.KILL

--// CONFIG ------------------------------------------------------
local ANIMATE_RANGE = 320 -- studs: further from your camera than this it isn't animated
local RUN_STRIDE, STALK_STRIDE = 15, 5.2 -- studs to one whole cycle (two steps) of its Run and Stalk clips (demon_anim.py)

-- hunting you: the red
local RED_FADE_IN = 0.35 -- seconds (sudden)
local RED_FADE_OUT = 1.6
local SIGILS = 5 -- how many sigils can be on screen at once (they come and go)
local COMING_TEXT = "they are coming"
local COMING_EVERY = { 2.5, 7 } -- seconds between the text appearing (random)

local STEP_HEARING = 170 -- studs its footsteps carry
local STEP_SHAKE_RANGE = 45 -- studs: nearer than this, each step jolts your view
local STEP_SHAKE = 1.2 -- degrees at point blank
local SNARL_EVERY = { 2.2, 4.5 } -- seconds between snarls while it's close

-- the kill
local EYE_HEIGHT = 4.9 -- studs: how far above its feet your eyes are in the scare (animated for this)
local KILL_FOV = 56
local KILL_LIGHT = Color3.fromRGB(200, 212, 255) -- a cold light on its face, so you see it in the dark

local BREATH_SOUND = "rbxassetid://94952921557556" -- fast panicked breathing (looped): yours, while it's close behind
local BREATH_RANGE = 70 -- studs
--// END CONFIG --------------------------------------------------

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local rng = Random.new()

local function myDemonState()
	for _, m in ipairs(CollectionService:GetTagged("Demon")) do
		if m:IsDescendantOf(workspace) and m:GetAttribute("Target") == player.UserId then
			return m, m:GetAttribute("State")
		end
	end
	return nil
end

--// THE CREATURE --------------------------------------------------
local drawn = {} -- [model] = { rig, cf, phase, speed, state, ... } (plain table: cleared when the model goes)
local stepShake = 0 -- degrees of view jolt, set by its steps, decays (applied further down)
local killing = nil -- the kill playing on this screen

-- black haze pouring off it, so it's never a clean shape
local function haze(parent)
	local e = Instance.new("ParticleEmitter")
	e.Texture = "rbxasset://textures/particles/smoke_main.dds"
	e.Color = ColorSequence.new(Color3.new(0, 0, 0))
	e.LightInfluence = 0
	e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.3, 0.6), NumberSequenceKeypoint.new(1, 1) })
	e.Size = NumberSequence.new(0.7, 2.2)
	e.Lifetime = NumberRange.new(0.5, 1.1)
	e.Speed = NumberRange.new(0.3, 1)
	e.SpreadAngle = Vector2.new(180, 180)
	e.Rate = 16
	e.Parent = parent
	return e
end

local function loop(a, name)
	if a.loopName ~= name then
		a.loopName = name
		if a.loop then
			a.loop:stop(0.25)
		end
		a.loop = name and Sounds.play(name, a.at, { near = 40, far = 420 }) or nil
	end
end

local function forget(m)
	local a = drawn[m]
	if a then
		drawn[m] = nil
		a.rig:destroy()
		loop(a, nil)
		a.at:Destroy()
	end
end
CollectionService:GetInstanceRemovedSignal("Demon"):Connect(forget)

local function make(m, root)
	local at = Instance.new("Part") -- (its sounds and haze ride on this, at its chest)
	at.Name = "DemonAt"
	at.Size = Vector3.new(1.2, 2.4, 1)
	at.Transparency = 1
	at.Anchored, at.CanCollide, at.CanQuery, at.CanTouch = true, false, false, false
	at.CFrame = root.CFrame + Vector3.new(0, 4.5, 0)
	at.Parent = workspace
	haze(at)
	local glow = Instance.new("PointLight")
	glow.Color, glow.Brightness, glow.Range, glow.Shadows = Color3.new(1, 1, 1), 1.1, 5, false
	glow.Parent = at
	local a = { rig = CreatureRig.new("Demon", workspace), at = at, cf = root.CFrame, last = root.Position, phase = 0, speed = 0, nextSnarl = 0 }
	drawn[m] = a
	return a
end

local function footstep(a, dist, hard)
	if dist > STEP_HEARING then
		return
	end
	Sounds.play("DemonStep" .. rng:NextInteger(1, 3), a.at, { near = 16, far = STEP_HEARING, speed = rng:NextNumber(0.92, 1.08), volume = hard and 1 or 0.55 })
	if hard and dist < STEP_SHAKE_RANGE then
		stepShake = math.max(stepShake, STEP_SHAKE * (1 - dist / STEP_SHAKE_RANGE) ^ 2)
	end
end

-- the moment it changes what it's doing
local function changed(a, state, t)
	a.state = state
	if state == "Grace" then
		a.rig:play("Appear", { at = math.clamp(t, 0, 0.7) })
		if t < 1 then
			Sounds.play("DemonAppear", a.at, { late = t, near = 40, far = 420 })
			Sounds.thump()
		end
		Sounds.play("DemonScream", a.at, { late = t, near = 40, far = 420 })
		if player:GetAttribute("Adrenaline") then
			Sounds.hush(0.3, 0.1) -- (it's after you: the rest of the game stays under it until this is over)
		end
		loop(a, nil)
	elseif state == "Chase" then
		a.rig:play("Run", { fade = 0.14 })
		loop(a, "DemonChase")
	elseif state == "Kill" then
		a.rig:play("Attack", { fade = 0.08 })
		loop(a, nil)
	elseif state == "Leaving" then
		a.rig:play("Vanish", { fade = 0.15 })
		Sounds.play("DemonVanish", a.at, { near = 25 })
		loop(a, nil)
	end
end

RunService:BindToRenderStep("DemonPose", Enum.RenderPriority.Camera.Value - 1, function(dt)
	local camPos = workspace.CurrentCamera.CFrame.Position
	local now = workspace:GetServerTimeNow()
	for _, m in ipairs(CollectionService:GetTagged("Demon")) do
		local root = m.PrimaryPart
		if root and m:IsDescendantOf(workspace) then
			local a = drawn[m] or make(m, root)
			local state = m:GetAttribute("State") or "Grace"
			local t = now - (m:GetAttribute("T0") or now)
			if state ~= a.state then
				changed(a, state, t)
			end

			-- the server's part arrives in little jumps: follow it smoothly, guessing a moment ahead at speed
			local goal = root.CFrame + root.CFrame.LookVector * (state == "Chase" and math.min(a.speed, C.SPEED_MAX) / 16 or 0)
			local gap = (goal.Position - a.cf.Position).Magnitude
			if gap > 30 then
				a.cf = goal
			else
				a.cf = a.cf:Lerp(goal, 1 - math.exp(-dt * (state == "Chase" and 16 or 10)))
			end
			local moved = Vector3.new(a.cf.X - a.last.X, 0, a.cf.Z - a.last.Z).Magnitude
			a.last = a.cf.Position
			if moved > 8 then
				moved = 0 -- (a jump, not a step)
			end
			a.speed += ((dt > 0 and moved / dt or 0) - a.speed) * math.min(1, dt * 8)
			local dist = (a.cf.Position - camPos).Magnitude

			local rig, phase = a.rig, nil
			if state == "Grace" then
				stepShake = math.max(stepShake, 0.7 * math.max(0, 1 - dist / 130)) -- (you feel it scream)
				if rig.name == "Appear" and t >= 0.72 then
					rig:play("Scream", { fade = 0.16, at = t })
				end
			elseif state == "Chase" then
				local stalking = a.speed < 12
				local near = false
				local target = Players:GetPlayerByUserId(m:GetAttribute("Target") or 0)
				local hrp = target and target.Character and target.Character:FindFirstChild("HumanoidRootPart")
				if hrp then
					near = (hrp.Position - a.cf.Position).Magnitude < C.PRESS
				end
				rig:play(a.speed < 1.5 and "Idle" or stalking and "Stalk" or near and "Press" or "Run", { fade = 0.16 })
				if rig.name ~= "Idle" then
					local stride = stalking and STALK_STRIDE or RUN_STRIDE
					local advanced = a.phase + moved / stride
					if math.floor(advanced * 2) > math.floor(a.phase * 2) then
						footstep(a, dist, not stalking)
					end
					a.phase = advanced % 1
					phase = a.phase
				end
				if dist < 60 and now > a.nextSnarl then
					if a.nextSnarl > 0 then
						Sounds.play("DemonSnarl" .. rng:NextInteger(1, 3), a.at, { near = 18, speed = rng:NextNumber(0.88, 1.08) })
					end
					a.nextSnarl = now + rng:NextNumber(SNARL_EVERY[1], SNARL_EVERY[2])
				end
			elseif state == "Leaving" then
				rig:fadeTo(math.clamp((t - 0.75) / 0.5, 0, 1))
			end
			-- (your own kill is staged separately, in front of your eyes: the one in the cave is hidden from you)
			if killing then
				rig:fadeTo(1)
			elseif state ~= "Leaving" then
				rig:fadeTo(0)
			end
			if dist < ANIMATE_RANGE then
				rig:step(dt, a.cf, phase)
			end
			a.at.CFrame = a.cf + Vector3.new(0, 4.3, 0)
		end
	end
end)

--// HUNTING YOU: THE RED ---------------------------------------------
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
	local angry = state == "Chase"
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
local killGui = Instance.new("ScreenGui")
killGui.Name = "DemonKill"
killGui.IgnoreGuiInset = true
killGui.ResetOnSpawn = false
killGui.DisplayOrder = 502
killGui.Parent = playerGui
local flash = Instance.new("Frame")
flash.Size = UDim2.fromScale(1, 1)
flash.BackgroundColor3 = Color3.new(0, 0, 0)
flash.BackgroundTransparency = 1
flash.BorderSizePixel = 0
flash.Parent = killGui
local shock = Instance.new("ColorCorrectionEffect")
shock.Name = "DemonShock"
shock.Enabled = false
shock.Parent = Lighting

local caveParams = RaycastParams.new()
caveParams.FilterType = Enum.RaycastFilterType.Include

local function endKill()
	local k = killing
	killing = nil
	RunService:UnbindFromRenderStep("DemonKillCam")
	shock.Enabled = false
	flash.BackgroundTransparency = 1
	if k then
		Sounds.hush(1, 3)
		k.rig:destroy()
		k.lamp:Destroy()
		k.cam.FieldOfView = k.fov
		-- (the death screen may already have the camera: only give back what's still ours)
		if not player:GetAttribute("DeathScare") then
			local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
			k.cam.CameraType = Enum.CameraType.Custom
			if hum then
				k.cam.CameraSubject = hum
			end
		end
	end
end

local function startKill(id, t0)
	local char = player.Character
	if killing or not char or not char:FindFirstChild("HumanoidRootPart") then
		return
	end
	local cam = workspace.CurrentCamera
	local eye = cam.CFrame.Position
	-- it's in front of you whichever way you were looking, or the nearest way there's room for it
	local look = cam.CFrame.LookVector * Vector3.new(1, 0, 1)
	look = look.Magnitude > 0.1 and look.Unit or char.HumanoidRootPart.CFrame.LookVector
	caveParams.FilterDescendantsInstances = CollectionService:GetTagged("CaveShell")
	local best, room = look, 0
	for _, deg in ipairs({ 0, 20, -20, 45, -45, 80, -80, 120, -120, 180 }) do
		local dir = CFrame.Angles(0, math.rad(deg), 0):VectorToWorldSpace(look)
		local hit = workspace:Raycast(eye - Vector3.new(0, 0.8, 0), dir * 7, caveParams)
		local d = hit and hit.Distance or 7
		if d > room + 0.8 then
			best, room = dir, d
		end
		if d >= 6.5 then
			break
		end
	end
	local lamp = Instance.new("Part")
	lamp.Name = "DemonKillLight"
	lamp.Size = Vector3.new(0.2, 0.2, 0.2)
	lamp.Transparency = 1
	lamp.Anchored, lamp.CanCollide, lamp.CanQuery, lamp.CanTouch = true, false, false, false
	local l = Instance.new("PointLight")
	l.Color, l.Range, l.Brightness, l.Shadows = KILL_LIGHT, 11, 2.4, false
	l.Parent = lamp
	lamp.Parent = workspace
	local k = { id = id, t0 = t0, rig = CreatureRig.new("Demon", workspace), lamp = lamp, cam = cam, fov = cam.FieldOfView, look = best, eye = eye }
	killing = k
	local feet = eye + best * C.KILL_DISTANCE - Vector3.new(0, EYE_HEIGHT, 0)
	local stand = CFrame.lookAt(feet, feet - best)
	local late = math.clamp(workspace:GetServerTimeNow() - t0, 0, 0.2)
	k.start = os.clock() - late
	k.rig:play("Scare", { at = late })
	k.rig:step(0, stand)
	Sounds.play("DemonScare", SoundService, { late = late })
	Sounds.hush(0, 0)
	task.delay(math.max(0, KILL.hit - late), Sounds.thump)
	task.delay(KILL.strike - late, Sounds.thump)
	cam.CameraType = Enum.CameraType.Scriptable
	shock.Enabled = true
	local base = CFrame.lookAt(eye, eye + best)
	RunService:BindToRenderStep("DemonKillCam", Enum.RenderPriority.Camera.Value + 12, function(dt)
		local t = os.clock() - k.start
		if killing ~= k or t > KILL.length or not k.rig.model.Parent then
			endKill()
			return
		end
		k.rig:step(dt, stand)
		local face = k.rig:point("Head")
		local n = function(s, f)
			return math.noise(t * f, s) * 2
		end
		-- your eyes drop after it as it vanishes under you; the hit throws your head back; you're held there,
		-- shaken; you follow it up as it rears; and the blade puts you down on your side
		local track = t < KILL.hit and 0.35 or t < KILL.rear and 0.3 or 0.55
		k.aim = (k.aim or base):Lerp(CFrame.lookAt(eye, face), 1 - math.exp(-dt * 16))
		k.track = (k.track or 0) + (track - (k.track or 0)) * math.min(1, dt * 12)
		local cf = base:Lerp(k.aim, k.track)
		local hit, cut = t - KILL.hit, t - KILL.strike
		if hit > 0 and cut < 0 then
			local kick, hold = math.exp(-hit * 8), math.clamp((KILL.rear - t) / 0.12, 0, 1)
			cf *= CFrame.new(0, 0, 0.6 * kick) * CFrame.Angles(0.22 * kick + 0.045 * hold * n(1, 21), 0.05 * hold * n(2, 26), 0.14 * kick * n(3, 8) + 0.07 * hold * n(4, 17))
			k.cam.FieldOfView = KILL_FOV + 18 * math.exp(-hit * 12) - 7 * math.clamp((t - KILL.rear) / 0.3, 0, 1)
			shock.Contrast, shock.Brightness, shock.Saturation = 0.15 + 0.6 * math.exp(-hit * 16), 0.2 * math.exp(-hit * 26), -0.45
		elseif cut >= 0 then
			local fall = 1 - (1 - math.clamp(cut / 0.36, 0, 1)) ^ 3
			local jar = math.exp(-cut * 9)
			cf *= CFrame.new(0.5 * fall, -1.5 * fall, 0.3 * jar) * CFrame.Angles(-0.3 * jar + 0.2 * fall, 0.12 * jar, 0.95 * fall)
			k.cam.FieldOfView = KILL_FOV + 20 * math.exp(-cut * 10)
			shock.Contrast, shock.Brightness, shock.Saturation = 0.5 * jar, -0.1, -0.3
			if not k.cut then
				k.cut = true
				flash.BackgroundColor3 = Color3.fromRGB(120, 0, 0)
				flash.BackgroundTransparency = 0.15
			end
			flash.BackgroundTransparency = math.min(1, flash.BackgroundTransparency + dt * 2.6)
			if cut > 0.3 then
				flash.BackgroundColor3 = Color3.new(0, 0, 0)
				flash.BackgroundTransparency = math.clamp(1 - (cut - 0.3) / 0.1, 0, 1)
			end
		else
			k.cam.FieldOfView = k.fov + (KILL_FOV - k.fov) * math.clamp(t / 0.1, 0, 1)
			shock.Saturation = -0.45
		end
		k.cam.CFrame = cf
		lamp.Position = eye + (face - eye) * 0.4 + Vector3.new(0.4, -0.5, 0)
	end)
end

remote.OnClientEvent:Connect(function(what, id, t0)
	if what == "kill" then
		startKill(id, t0)
	elseif what == "end" and killing and killing.id == id then
		endKill()
	end
end)
player.CharacterRemoving:Connect(endKill)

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

--// YOUR OWN BREATH ------------------------------------------------
-- while it's hunting you and close: frantic, louder and faster the nearer it gets
local breath = Instance.new("Sound")
breath.Name = "DemonBreath"
breath.SoundId = BREATH_SOUND
breath.Looped = true
breath.Volume = 0
breath.Parent = SoundService
task.spawn(function()
	while true do
		task.wait(0.15)
		local m, state = myDemonState()
		local hrp = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		local near = 0
		if state == "Chase" and hrp and m.PrimaryPart and not killing then
			near = math.clamp(1 - (m.PrimaryPart.Position - hrp.Position).Magnitude / BREATH_RANGE, 0, 1)
		end
		if near > 0 and not breath.IsPlaying then
			breath.TimePosition = rng:NextNumber(0, 2)
			breath:Play()
		end
		breath.Volume += ((near > 0 and 0.5 + 0.9 * near or 0) - breath.Volume) * 0.4
		breath.PlaybackSpeed = 1 + 0.3 * near
		if near == 0 and breath.Volume < 0.03 and breath.IsPlaying then
			breath:Stop()
		end
	end
end)
