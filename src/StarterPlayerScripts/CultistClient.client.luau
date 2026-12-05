--[[
	SPINETINGLER - The Singing Cultist (player side)
	------------------------------------------------------------
	SETUP: LocalScript in StarterPlayer > StarterPlayerScripts (the game).
	Works with ServerScriptService > CultistAI and ReplicatedStorage > CultistModel.

	- Holds every cultist in the pose the server picked for it (it never moves while seen, so
	  you only ever see the pose it froze in).
	- The jumpscare, when you turn round and it's at your back (timings: CultistModel.SCARE):
	  your view is wrenched onto it, it rears up over you with its tiny eyes flaring, lunges
	  into your face and hits you, and the screen cuts to black. When it comes back, it's gone.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local Debris = game:GetService("Debris")

local CultistModel = require(ReplicatedStorage:WaitForChild("CultistModel"))
local scareRemote = ReplicatedStorage:WaitForChild("CultistScare")
local S = CultistModel.SCARE

--// CONFIG ------------------------------------------------------
local INHALE_SOUND = "rbxassetid://9120494643" -- the sharp breath as you turn and see it
local SCREECH_SOUND = "rbxassetid://6929727004" -- as it rears up
local STING_SOUND = "rbxassetid://85438846694496" -- as it lunges
local HIT_SOUND = "rbxassetid://7385343500" -- as it hits you
local FOV_CLOSE = 50 -- your view narrows to this as it fills it
local SHAKE = 1 -- how violently your view shakes (0 = not at all)
--// END CONFIG --------------------------------------------------

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local function sound(id, volume, speed)
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = volume
	s.PlaybackSpeed = speed or 1
	s.Parent = playerGui
	s:Play()
	Debris:AddItem(s, 8)
end

-- every cultist, every frame: in its pose (or, mid-jumpscare, the scare animation)
RunService:BindToRenderStep("CultistPose", Enum.RenderPriority.Camera.Value - 1, function()
	local now = workspace:GetServerTimeNow()
	for _, model in ipairs(CollectionService:GetTagged("Cultist")) do
		if model:IsDescendantOf(workspace) then
			if model:GetAttribute("State") == "Scare" then
				CultistModel.pose(model, CultistModel.scarePose(now - (model:GetAttribute("T0") or now)))
			else
				CultistModel.pose(model, CultistModel.POSES[model:GetAttribute("Pose")] or CultistModel.POSES.Statue)
			end
		end
	end
end)

--// THE JUMPSCARE ---------------------------------------------------
local gui = Instance.new("ScreenGui")
gui.Name = "CultistScare"
gui.IgnoreGuiInset = true
gui.ResetOnSpawn = false
gui.DisplayOrder = 61
gui.Parent = playerGui
local function cover(color)
	local f = Instance.new("Frame")
	f.Size = UDim2.fromScale(1, 1)
	f.BackgroundColor3 = color
	f.BackgroundTransparency = 1
	f.BorderSizePixel = 0
	f.Parent = gui
	return f
end
local flash = cover(Color3.fromRGB(140, 0, 0))
local black = cover(Color3.new(0, 0, 0))

local scaring = false
scareRemote.OnClientEvent:Connect(function(model)
	if scaring or typeof(model) ~= "Instance" or not model:IsDescendantOf(workspace) then
		return
	end
	local hood = model:FindFirstChild("Hood", true)
	local char = player.Character
	local head = char and char:FindFirstChild("Head")
	if not hood or not head then
		return
	end
	scaring = true
	local cam = workspace.CurrentCamera
	local from, oldFov = cam.CFrame, cam.FieldOfView
	cam.CameraType = Enum.CameraType.Scriptable
	local grade = Instance.new("ColorCorrectionEffect")
	grade.Saturation = -0.6
	grade.Contrast = 0.3
	grade.Parent = Lighting
	-- its eyes flare
	local eyes, glow = {}, hood:FindFirstChild("EyeGlow")
	for _, e in ipairs(model:GetDescendants()) do
		if e.Name == "Eye" then
			table.insert(eyes, { part = e, size = e.Size })
		end
	end
	sound(INHALE_SOUND, 0.9, 2.2)

	local start = os.clock()
	local cues = { { S.rise - 0.2, SCREECH_SOUND, 2.5, 0.95 }, { S.lunge - 0.08, STING_SOUND, 2.5, 1 }, { S.strike, HIT_SOUND, 2, 0.9 } }
	local hit = false
	RunService:BindToRenderStep("CultistScareCam", Enum.RenderPriority.Camera.Value + 1, function()
		local t = os.clock() - start
		local face = hood.Position
		local eye = head.Position + Vector3.new(0, 0.4, 0)
		-- pulled toward it as it lunges, until its hood fills your view
		local pull = math.clamp((t - S.rise) / (S.lunge - S.rise), 0, 1) ^ 2
		local pos = eye:Lerp(face + (eye - face).Unit * 1.1, pull * 0.85)
		local amp = SHAKE * (0.012 + (t > S.rise and 0.05 or 0) + (t > S.strike and 0.18 * math.exp(-(t - S.strike) * 7) or 0))
		local shake = CFrame.Angles(math.noise(t * 30, 1) * amp, math.noise(t * 30, 2) * amp, math.noise(t * 25, 3) * amp)
		local cf = CFrame.lookAt(pos, face) * shake
		if t < S.snap then
			cf = from:Lerp(cf, 1 - (1 - t / S.snap) ^ 3) -- (wrenched round onto it)
		end
		if hit then
			-- knocked sideways by the blow
			local k = math.clamp((t - S.strike) / 0.2, 0, 1)
			cf *= CFrame.Angles(0, 0, 0.45 * k) * CFrame.new(0.4 * k, -0.3 * k, 0.6 * k)
		end
		cam.CFrame = cf
		local close = math.clamp(t / S.lunge, 0, 1)
		cam.FieldOfView = oldFov + (FOV_CLOSE - oldFov) * close * close
		-- the pinprick eyes swell and burn as it rears up
		local flare = math.clamp((t - S.snap) / (S.rise - S.snap), 0, 1)
		for _, e in ipairs(eyes) do
			e.part.Size = e.size * (1 + flare * 1.6)
		end
		if glow then
			glow.Brightness = 0.6 + flare * 6
		end
		for i = #cues, 1, -1 do
			if t >= cues[i][1] then
				sound(cues[i][2], cues[i][3], cues[i][4])
				table.remove(cues, i)
			end
		end
		if not hit and t >= S.strike then
			hit = true
			flash.BackgroundTransparency = 0.15
		end
		if hit then
			flash.BackgroundTransparency = math.min(1, flash.BackgroundTransparency + 0.03)
		end
		-- the cut to black (and when it lifts, it's gone)
		black.BackgroundTransparency = t >= S.vanish and math.clamp((t - S.vanish - 0.25) / 0.35, 0, 1) or 1
	end)

	task.wait(S.length)
	RunService:UnbindFromRenderStep("CultistScareCam")
	grade:Destroy()
	for _, e in ipairs(eyes) do
		e.part.Size = e.size
	end
	if glow then
		glow.Brightness = 0.6
	end
	flash.BackgroundTransparency = 1
	black.BackgroundTransparency = 1
	cam.FieldOfView = oldFov
	local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if hum then
		cam.CameraType = Enum.CameraType.Custom
		cam.CameraSubject = hum
	end
	scaring = false
end)
