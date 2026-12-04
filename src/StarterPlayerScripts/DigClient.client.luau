--[[
	SPINETINGLER - Dig (player side)
	------------------------------------------------------------
	SETUP: LocalScript in StarterPlayer > StarterPlayerScripts (the game).
	Works with ServerScriptService > DigAI and ReplicatedStorage > DigModel.

	- Animates every Dig on your screen (twitchy, jerky, always turning its
	  head to stare at you).
	- When it goes for you: your view snaps onto its face, it lunges with its
	  mouth gaping open, draws back a claw and slashes straight across your
	  screen.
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

local SCREECH = "rbxassetid://6929727004"
local SCREAM = "rbxassetid://85438846694496"
local SLAM = "rbxassetid://7385343500"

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
	if scaring or typeof(model) ~= "Instance" then
		return
	end
	scaring = true
	local cam = workspace.CurrentCamera
	local H = model:GetAttribute("Height") or 14
	local oldFov = cam.FieldOfView
	cam.CameraType = Enum.CameraType.Scriptable
	local grade = Instance.new("ColorCorrectionEffect")
	grade.Saturation = -0.5
	grade.Contrast = 0.25
	grade.Parent = Lighting

	sound(SCREECH, 3, 0.72)
	sound(SCREAM, 2, 1.25)
	local slashed = false
	local start = os.clock()
	RunService:BindToRenderStep("DigScareCam", Enum.RenderPriority.Camera.Value + 1, function()
		local t = os.clock() - start
		local bones = heads[model]
		local head = bones and bones.head
		if not head then
			return
		end
		-- in front of its mouth, looking into it: far at first, then it is right in your face
		local mouth = bones.mouth or (head * CFrame.new(0, 0, -0.2 * H)).Position
		local u = math.clamp((t - T.snap) / T.lunge, 0, 1)
		local d = (0.6 - 0.46 * (1 - (1 - u) ^ 3)) * H
		local shake = (t < T.snap and 0.02 or 0.05 + (slashed and 0.25 or 0)) * H
		local jolt = Vector3.new(math.noise(t * 31, 1), math.noise(t * 31, 2), math.noise(t * 31, 3)) * shake
		local eye = mouth + head.LookVector * d + jolt
		local cf = CFrame.lookAt(eye, mouth)
		if slashed then
			-- knocked sideways by the hit
			local k = math.clamp((t - T.kill) / 0.25, 0, 1)
			cf *= CFrame.Angles(0, 0, -0.5 * (1 - (1 - k) ^ 2)) * CFrame.new(-0.12 * H * k, -0.06 * H * k, 0)
		end
		cam.CFrame = cf
		cam.FieldOfView = 70 - 12 * u

		if not slashed and t >= T.kill - 0.05 then
			slashed = true
			sfx("chop")
			sound(SLAM, 2.5, 0.8)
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
	end)

	task.wait(T.kill + 1.1)
	RunService:UnbindFromRenderStep("DigScareCam")
	grade:Destroy()
	cam.FieldOfView = oldFov
	flash.BackgroundTransparency = 1
	for _, m in ipairs(marks) do
		m.Visible = false
	end
	scaring = false
end)
