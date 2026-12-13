--[[
	SPINETINGLER - The Host (each player's screen: animation, effects, being eaten)
	------------------------------------------------------------
	SETUP: LocalScript in StarterPlayer > StarterPlayerScripts. Needs ReplicatedStorage > HostModel
	and the HostEvent remote (HostAI makes it). The puzzle screen itself is HostPuzzleUI.

	- Poses every Host near you, every frame, from the attributes the server sets (Base, Anim,
	  AnimT0, LookAt, Hidden, Hurry), so everyone sees the same thing at the same time.
	  While it's just standing there its head follows YOU, on everyone's screen.
	- Its speech: a line of text over its head, typed out.
	- The puffs of black smoke and red embers when it vanishes and appears.
	- If it's eating you: your view is wrenched round to look up at it as it comes down on you.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")

local HostModel = require(ReplicatedStorage:WaitForChild("HostModel"))
local T = HostModel.TIMING
local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

--// CONFIG ------------------------------------------------------
local ANIMATE_RANGE = 260 -- studs: Hosts further away than this aren't posed
local SPEECH_TIME = 4.5 -- seconds a line stays over its head
local SPEECH_FONT = Font.new("rbxasset://fonts/families/SpecialElite.json")
--// END CONFIG --------------------------------------------------

local function serverNow()
	return workspace:GetServerTimeNow()
end

--// SPEECH ----------------------------------------------------------------
-- (plain tables, NOT weak ones: Roblox can drop an Instance key from a weak table while the Host
-- is still there, which made a fresh speech bubble pile up on top of the old one and replayed the
-- flicker-in every few seconds. Entries are removed when the Host goes away, below.)
local bubbles = {}
local function bubbleFor(model)
	local b = bubbles[model]
	if b and b.gui.Parent then
		return b
	end
	local skull = model:FindFirstChild("Skull")
	if not skull then
		return nil
	end
	local gui = Instance.new("BillboardGui")
	gui.Name = "HostSpeech"
	gui.Adornee = skull
	gui.Size = UDim2.fromOffset(420, 90)
	gui.StudsOffsetWorldSpace = Vector3.new(0, 4.6, 0)
	gui.MaxDistance = 110
	gui.LightInfluence = 0
	gui.ResetOnSpawn = false
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.FontFace = SPEECH_FONT
	label.TextSize = 26
	label.TextWrapped = true
	label.TextColor3 = Color3.fromRGB(228, 218, 200)
	label.TextStrokeColor3 = Color3.fromRGB(90, 0, 4)
	label.TextStrokeTransparency = 0.25
	label.TextTransparency = 1
	label.TextStrokeTransparency = 1
	label.Text = ""
	label.Parent = gui
	gui.Parent = player:WaitForChild("PlayerGui")
	b = { gui = gui, label = label, shownT = nil }
	bubbles[model] = b
	return b
end

local function updateSpeech(model)
	local text = model:GetAttribute("Speech")
	local t0 = model:GetAttribute("SpeechT")
	local b = bubbleFor(model)
	if not b then
		return
	end
	if typeof(text) ~= "string" or typeof(t0) ~= "number" or model:GetAttribute("Hidden") then
		b.label.TextTransparency = 1
		b.label.TextStrokeTransparency = 1
		return
	end
	local age = serverNow() - t0
	if age > SPEECH_TIME + 0.6 or age < 0 then
		b.label.TextTransparency = 1
		b.label.TextStrokeTransparency = 1
		return
	end
	-- typed out, then fades
	local n = math.clamp(math.floor(age * 38), 0, #text)
	b.label.Text = string.sub(text, 1, n)
	local fade = math.clamp((age - SPEECH_TIME) / 0.6, 0, 1)
	b.label.TextTransparency = fade
	b.label.TextStrokeTransparency = 0.25 + 0.75 * fade
	-- a tremble in the words
	b.gui.StudsOffsetWorldSpace = Vector3.new(0, 4.6 + 0.04 * math.sin(age * 30), 0)
end

--// POSING EVERY HOST -----------------------------------------------------
local hiddenState = {} -- [model] = { hidden, since, shown }

-- when a Host goes away (it left, or its room was cleared), its speech goes with it
CollectionService:GetInstanceRemovedSignal("TheHost"):Connect(function(model)
	local b = bubbles[model]
	if b then
		b.gui:Destroy()
		bubbles[model] = nil
	end
	hiddenState[model] = nil
end)

local function updateHidden(model)
	local want = model:GetAttribute("Hidden") == true
	local s = hiddenState[model]
	if not s then
		s = { hidden = nil, since = 0 }
		hiddenState[model] = s
	end
	if s.hidden ~= want then
		s.hidden = want
		s.since = os.clock()
	end
	-- it doesn't just appear: it flickers in, like a bad picture
	local e = os.clock() - s.since
	local show
	if want then
		show = false
	elseif e < 0.22 then
		show = math.floor(e * 40) % 2 == 0
	else
		show = true
	end
	if s.shown ~= show then
		s.shown = show
		HostModel.setHidden(model, not show)
	end
end

RunService.RenderStepped:Connect(function()
	local camPos = camera.CFrame.Position
	for _, model in ipairs(CollectionService:GetTagged("TheHost")) do
		local base = model:GetAttribute("Base")
		if model:IsDescendantOf(workspace) and typeof(base) == "CFrame" then
			updateHidden(model)
			updateSpeech(model)
			if (base.Position - camPos).Magnitude < ANIMATE_RANGE then
				local anim = model:GetAttribute("Anim") or "Idle"
				local t = serverNow() - (model:GetAttribute("AnimT0") or 0)
				local pose = HostModel.animate(anim, t, { hurry = model:GetAttribute("Hurry") == true })
				local look = model:GetAttribute("LookAt")
				HostModel.lookAt(base, pose, typeof(look) == "Vector3" and look or camPos)
				HostModel.apply(model, base, pose)
			end
		end
	end
end)

--// SMOKE AND EMBERS ------------------------------------------------------
local function puff(pos, big)
	local p = Instance.new("Part")
	p.Name = "HostPuff"
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Transparency = 1
	p.Size = Vector3.new(3, 12, 3)
	p.CFrame = CFrame.new(pos)
	p.Parent = workspace
	local smoke = Instance.new("ParticleEmitter")
	smoke.Texture = "rbxasset://textures/particles/smoke_main.dds"
	smoke.Color = ColorSequence.new(Color3.fromRGB(6, 4, 5), Color3.fromRGB(30, 6, 8))
	smoke.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 2.5), NumberSequenceKeypoint.new(1, 7) })
	smoke.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.15), NumberSequenceKeypoint.new(1, 1) })
	smoke.Lifetime = NumberRange.new(0.6, 1.3)
	smoke.Speed = NumberRange.new(4, 12)
	smoke.SpreadAngle = Vector2.new(180, 180)
	smoke.Drag = 5
	smoke.Rotation = NumberRange.new(0, 360)
	smoke.RotSpeed = NumberRange.new(-90, 90)
	smoke.LightInfluence = 0.3
	smoke.Enabled = false
	smoke.Parent = p
	local embers = Instance.new("ParticleEmitter")
	embers.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	embers.Color = ColorSequence.new(Color3.fromRGB(255, 50, 30), Color3.fromRGB(120, 0, 0))
	embers.LightEmission = 1
	embers.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.45), NumberSequenceKeypoint.new(1, 0) })
	embers.Lifetime = NumberRange.new(0.5, 1.1)
	embers.Speed = NumberRange.new(8, 22)
	embers.SpreadAngle = Vector2.new(180, 180)
	embers.Acceleration = Vector3.new(0, -14, 0)
	embers.Drag = 2
	embers.Enabled = false
	embers.Parent = p
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 40, 20)
	light.Range = 22
	light.Brightness = 4
	light.Parent = p
	smoke:Emit(big and 45 or 30)
	embers:Emit(big and 40 or 25)
	TweenService:Create(light, TweenInfo.new(0.5), { Brightness = 0 }):Play()
	Debris:AddItem(p, 2)
end

--// BEING EATEN ------------------------------------------------------------
local coverGui = Instance.new("ScreenGui")
coverGui.Name = "HostEatenCover"
coverGui.IgnoreGuiInset = true
coverGui.ResetOnSpawn = false
coverGui.DisplayOrder = 95
coverGui.Parent = player:WaitForChild("PlayerGui")
local cover = Instance.new("Frame")
cover.Size = UDim2.fromScale(1, 1)
cover.BackgroundColor3 = Color3.new(0, 0, 0)
cover.BackgroundTransparency = 1
cover.BorderSizePixel = 0
cover.Parent = coverGui
local redWash = Instance.new("Frame")
redWash.Size = UDim2.fromScale(1, 1)
redWash.BackgroundColor3 = Color3.fromRGB(120, 0, 0)
redWash.BackgroundTransparency = 1
redWash.BorderSizePixel = 0
redWash.Parent = coverGui

local eating = false
local function beEaten(model, base)
	if eating or not model or typeof(base) ~= "CFrame" then
		return
	end
	eating = true
	local t0 = os.clock()
	local startCF = camera.CFrame
	local startFov = camera.FieldOfView
	camera.CameraType = Enum.CameraType.Scriptable
	local char = player.Character
	local head = char and char:FindFirstChild("Head")
	local eye = head and head.Position + Vector3.new(0, 0.3, 0) or startCF.Position
	local rng = Random.new()
	local chomped = false
	RunService:BindToRenderStep("HostEaten", Enum.RenderPriority.Camera.Value + 20, function()
		local e = os.clock() - t0
		local skull = model:FindFirstChild("Skull")
		local target = skull and skull.Position or (base.Position + Vector3.new(0, 14, 0))
		-- wrenched round to look up at it, then it fills the view as it comes down
		local want = CFrame.lookAt(eye, target)
		local k = math.clamp(e / 0.28, 0, 1)
		k = 1 - (1 - k) ^ 3
		local cf = startCF.Rotation:Lerp(want.Rotation, k) + eye
		local amp = 0.012 + 0.05 * math.clamp((e - T.grab) / (T.chomp - T.grab), 0, 1)
		cf *= CFrame.Angles(rng:NextNumber(-amp, amp), rng:NextNumber(-amp, amp), rng:NextNumber(-amp, amp) * 2)
		camera.CFrame = cf
		camera.FieldOfView = startFov + (55 - startFov) * k
		redWash.BackgroundTransparency = 1 - 0.35 * math.clamp((e - T.grab) / (T.chomp - T.grab), 0, 1)
		if e >= T.chomp and not chomped then
			chomped = true
			cover.BackgroundTransparency = 0 -- teeth, then black
		end
	end)
	task.wait(T.chomp + 0.6)
	RunService:UnbindFromRenderStep("HostEaten")
	-- (spat out DOWN: the downed screen takes it from here, or the death screen if nobody is left)
	camera.FieldOfView = startFov
	camera.CameraType = Enum.CameraType.Custom
	local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if hum then
		camera.CameraSubject = hum
	end
	TweenService:Create(cover, TweenInfo.new(1.2), { BackgroundTransparency = 1 }):Play()
	TweenService:Create(redWash, TweenInfo.new(1.2), { BackgroundTransparency = 1 }):Play()
	task.wait(1.2)
	eating = false
end

local eventRemote = ReplicatedStorage:WaitForChild("HostEvent")
eventRemote.OnClientEvent:Connect(function(kind, a, b)
	if kind == "Fx" and typeof(b) == "Vector3" then
		puff(b, a == "appear")
	elseif kind == "Eaten" then
		task.spawn(beEaten, a, b)
	end
end)
