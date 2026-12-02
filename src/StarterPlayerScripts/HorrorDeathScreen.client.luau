--[[
	SPINETINGLER - Death jumpscare
	------------------------------------------------------------
	SETUP:
	Put this in a LocalScript inside StarterPlayer > StarterPlayerScripts
	(replace the old death screen script completely).

	WHAT HAPPENS WHEN YOU DIE NEXT TO THE MONSTER:
	- The camera whips up into the monster's face, a few studs from its teeth.
	- Its jaw stretches as wide as it goes, its arms reach for the camera and
	  its tendrils lash, using the real model (not a flat picture).
	- The camera shakes hard, the screen flashes, a light shows its face,
	  and the view slowly pushes in even closer.
	- Hard cut to black with the death text, then the spectate view fades in
	  (SpinetinglerSpectate). Set HAND_OFF_TO_SPECTATE = false to wait for a
	  respawn instead.

	If you die to something else (a fall, etc.) there is no monster to show,
	so you just get a flash and the black death text.

	Works with both monster models: the old block monster's head is called
	"MonsterSkull", the mesh creature's is called "Head".
]]

local RunService = game:GetService("RunService")
if not RunService:IsClient() then
	warn("[DeathScreen] This must be a LocalScript in StarterPlayerScripts.")
	return
end

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local CollectionService = game:GetService("CollectionService")

local player = Players.LocalPlayer

--// CONFIG ------------------------------------------------------
local JUMPSCARE_SOUND = "rbxassetid://85438846694496" -- your scream (leave "" for none)
local SOUND_VOLUME = 5 -- 0-10

local DEATH_TEXT = "IT FOUND YOU"
local SCARE_TIME = 2.4 -- seconds the face fills the screen before the cut to black
local SNAP_TIME = 0.14 -- how fast the camera whips onto its face
local FACE_DISTANCE = 3.4 -- studs from its face when the camera lands
local PUSH_IN = 0.4 -- how much closer it creeps while it screams (0 = none)
local SHAKE = 0.3 -- radians of camera shake at the start
local FIND_RANGE = 45 -- the monster must be this close when you die

-- true = after the jumpscare, hand over to SpinetinglerSpectate (no respawning).
-- false = old behaviour: wait for the player to respawn.
local HAND_OFF_TO_SPECTATE = true
local BLACK_HOLD = 2 -- seconds the death text stays on black before the spectate view fades in
--// END CONFIG --------------------------------------------------

local playerGui = player:WaitForChild("PlayerGui")

local old = playerGui:FindFirstChild("HorrorDeathScreen")
if old then
	old:Destroy()
end

local gui = Instance.new("ScreenGui")
gui.Name = "HorrorDeathScreen"
gui.IgnoreGuiInset = true
gui.ResetOnSpawn = false
gui.DisplayOrder = 1000
gui.Parent = playerGui

local overlay = Instance.new("Frame")
overlay.Name = "Overlay"
overlay.Size = UDim2.fromScale(1, 1)
overlay.BackgroundColor3 = Color3.new(0, 0, 0)
overlay.BackgroundTransparency = 1
overlay.BorderSizePixel = 0
overlay.ZIndex = 1
overlay.Parent = gui

local deathText = Instance.new("TextLabel")
deathText.AnchorPoint = Vector2.new(0.5, 0.5)
deathText.Position = UDim2.fromScale(0.5, 0.5)
deathText.Size = UDim2.fromScale(0.8, 0.12)
deathText.BackgroundTransparency = 1
deathText.Text = DEATH_TEXT
deathText.TextColor3 = Color3.fromRGB(170, 0, 0)
deathText.TextScaled = true
deathText.Font = Enum.Font.GothamBlack
deathText.TextTransparency = 1
deathText.ZIndex = 2
deathText.Parent = gui

local sound
if JUMPSCARE_SOUND ~= "" then
	sound = Instance.new("Sound")
	sound.Name = "JumpscareSound"
	sound.SoundId = JUMPSCARE_SOUND
	sound.Volume = SOUND_VOLUME
	sound.Parent = gui
end

local rng = Random.new()
local active = false

-- the monster's head: "MonsterSkull" on the block monster, "Head" on the mesh creature
local function headOf(model)
	return model:FindFirstChild("MonsterSkull") or model:FindFirstChild("Head")
end

local function findMonster(char)
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not hrp then
		return nil
	end
	local best, bestDist = nil, FIND_RANGE
	for _, model in ipairs(CollectionService:GetTagged("Monster")) do
		local skull = headOf(model)
		if skull and model.Parent then
			local d = (skull.Position - hrp.Position).Magnitude
			if d < bestDist then
				best, bestDist = model, d
			end
		end
	end
	return best
end

local function waitForRespawn()
	local done = false
	local conn = player.CharacterAdded:Connect(function()
		done = true
	end)
	local waited = 0
	while not done and waited < 10 do
		waited += task.wait(0.1)
	end
	conn:Disconnect()
	task.wait(0.6)
end

local function endScare(cam)
	cam.CameraType = Enum.CameraType.Custom
	cam.FieldOfView = 75
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum then
		cam.CameraSubject = hum
	end
	TweenService:Create(overlay, TweenInfo.new(1.4), { BackgroundTransparency = 1 }):Play()
	TweenService:Create(deathText, TweenInfo.new(0.8), { TextTransparency = 1 }):Play()
	task.wait(1.5)
end

local function runScare(char)
	if active then
		return
	end
	active = true

	local cam = workspace.CurrentCamera
	local monster = findMonster(char)
	local skull = monster and headOf(monster)

	if sound then
		sound:Play()
	end

	if skull then
		-- take over the camera and let the monster pose for it
		local startCF = cam.CFrame
		local startFov = cam.FieldOfView
		cam.CameraType = Enum.CameraType.Scriptable
		monster:SetAttribute("Jumpscare", true)

		-- a cold light so its face can be seen in the dark
		local lightPart = Instance.new("Part")
		lightPart.Name = "JumpscareLight"
		lightPart.Size = Vector3.new(0.2, 0.2, 0.2)
		lightPart.Transparency = 1
		lightPart.Anchored = true
		lightPart.CanCollide = false
		lightPart.CanQuery = false
		lightPart.CanTouch = false
		lightPart.Parent = workspace
		local light = Instance.new("PointLight")
		light.Color = Color3.fromRGB(215, 225, 255)
		light.Range = 18
		light.Brightness = 3
		light.Shadows = false
		light.Parent = lightPart

		-- white flash
		overlay.BackgroundColor3 = Color3.new(1, 1, 1)
		overlay.BackgroundTransparency = 0.15
		TweenService:Create(overlay, TweenInfo.new(0.3), { BackgroundTransparency = 1 }):Play()

		local elapsed = 0
		local nextBlink = rng:NextNumber(0.7, 1.0)
		local blinkOff = 0
		local conn
		conn = RunService.RenderStepped:Connect(function(dt)
			dt = math.min(dt, 0.05)
			elapsed += dt
			if not skull.Parent then
				return
			end

			local progress = math.clamp(elapsed / SCARE_TIME, 0, 1)
			local dist = FACE_DISTANCE * (1 - PUSH_IN * progress)
			local face = skull.Position + Vector3.new(0, 0.1, 0)
			local camPos = face + skull.CFrame.LookVector * dist
			local target = CFrame.lookAt(camPos, face)

			local snap = math.clamp(elapsed / SNAP_TIME, 0, 1)
			snap = 1 - (1 - snap) ^ 4
			local cf = startCF:Lerp(target, snap)

			-- violent shake that settles into a shiver
			local amp = SHAKE * math.exp(-elapsed * 1.6) + 0.025
			cf = cf * CFrame.Angles(rng:NextNumber(-amp, amp), rng:NextNumber(-amp, amp), rng:NextNumber(-amp, amp) * 1.4)
			cam.CFrame = cf
			cam.FieldOfView = startFov + (100 - startFov) * snap - 32 * progress * snap

			lightPart.CFrame = CFrame.new(camPos + skull.CFrame.LookVector * 0.5 + Vector3.new(0, 0.6, 0))

			-- quick blackouts, like the light is failing
			if blinkOff > 0 then
				blinkOff -= dt
				if blinkOff <= 0 then
					overlay.BackgroundTransparency = 1
				end
			elseif elapsed >= nextBlink and progress < 0.9 then
				nextBlink = elapsed + rng:NextNumber(0.25, 0.6)
				blinkOff = 0.06
				overlay.BackgroundColor3 = Color3.new(0, 0, 0)
				overlay.BackgroundTransparency = 0
			end
		end)

		task.wait(SCARE_TIME)
		conn:Disconnect()
		monster:SetAttribute("Jumpscare", nil)
		lightPart:Destroy()
	else
		-- nothing to show: dim red flash
		overlay.BackgroundColor3 = Color3.fromRGB(70, 0, 0)
		overlay.BackgroundTransparency = 0.4
		task.wait(0.5)
	end

	-- hard cut to black
	overlay.BackgroundColor3 = Color3.new(0, 0, 0)
	overlay.BackgroundTransparency = 0
	deathText.TextTransparency = 1
	TweenService:Create(deathText, TweenInfo.new(0.6), { TextTransparency = 0 }):Play()

	if HAND_OFF_TO_SPECTATE then
		task.wait(BLACK_HOLD)
		-- the spectate script takes the camera from here
		player:SetAttribute("ScareFinished", true)
		TweenService:Create(overlay, TweenInfo.new(1.2), { BackgroundTransparency = 1 }):Play()
		TweenService:Create(deathText, TweenInfo.new(0.8), { TextTransparency = 1 }):Play()
		task.wait(1.3)
	else
		waitForRespawn()
		endScare(cam)
	end
	active = false
end

local function setupCharacter(character)
	local humanoid = character:WaitForChild("Humanoid", 10)
	if not humanoid then
		return
	end
	humanoid.Died:Connect(function()
		task.spawn(runScare, character)
	end)
end

player.CharacterAdded:Connect(setupCharacter)
if player.Character then
	task.spawn(setupCharacter, player.Character)
end
