--[[
	SPINETINGLER - Dig (player side)
	------------------------------------------------------------
	SETUP: LocalScript in StarterPlayer > StarterPlayerScripts (the game).
	Works with ServerScriptService > DigAI and ReplicatedStorage > DigModel.

	- Animates every Dig on your screen (twitchy, jerky, always turning its
	  head to stare at you).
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
local scareRemote = ReplicatedStorage:WaitForChild("DigScare")
local T = DigModel.TIMING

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

-- every Dig, every frame
local heads = setmetatable({}, { __mode = "k" }) -- [model] = its head frame and mouth this frame
RunService:BindToRenderStep("DigAnimate", Enum.RenderPriority.Camera.Value - 1, function()
	local cam = workspace.CurrentCamera
	local now = workspace:GetServerTimeNow()
	for _, model in ipairs(CollectionService:GetTagged("Dig")) do
		local root = model:GetAttribute("Root")
		if typeof(root) == "CFrame" and (root.Position - cam.CFrame.Position).Magnitude < 300 then
			local bones = DigModel.animate(model, now, cam.CFrame.Position)
			heads[model] = bones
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

local scaring = false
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
		-- if you somehow lived (it was taken away mid-scare), hand the camera back
		local char = player.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if hum and hum.Health > 0 then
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
