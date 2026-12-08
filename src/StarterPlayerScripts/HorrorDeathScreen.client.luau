--[[
	SPINETINGLER - Death jumpscare
	------------------------------------------------------------
	SETUP:
	Put this in a LocalScript inside StarterPlayer > StarterPlayerScripts
	(replace the old death screen script completely).

	WHAT HAPPENS WHEN YOU DIE NEXT TO THE BRUTE:
	1. A single black frame of silence. Then it is in your face: the camera
	   slams to a couple of studs from its teeth and keeps pushing in while the
	   view narrows (a "dolly zoom", the world seems to stretch away behind it).
	   The picture shakes, loses its colour, pulses red, and single-frame
	   flashes cut in like the image is failing.
	2. It stops screaming, tilts its head and draws its arm back...
	3. ...and punches you. The scream cuts dead, the screen cracks from the
	   impact point, flashes white then red, blurs, and the camera is knocked
	   sideways onto the floor, looking up at it standing over you.
	4. Slow fade to black, the death text, then the spectate view fades in
	   (SpinetinglerSpectate). Set HAND_OFF_TO_SPECTATE = false to wait for a
	   respawn instead.

	If you die to something else (a fall, etc.) there is no brute to show,
	so you just get a red flash and the black death text.

	GOING DOWN (SpinetinglerRevive): when you're "killed" but your team can still revive you,
	the scare plays then, and afterwards your view comes back so you can crawl. Only if you
	actually die (the time runs out, or nobody is left standing) do you get the black death
	text and spectating, without the scare a second time.
]]

local RunService = game:GetService("RunService")
if not RunService:IsClient() then
	warn("[DeathScreen] This must be a LocalScript in StarterPlayerScripts.")
	return
end

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")

local player = Players.LocalPlayer

--// CONFIG ------------------------------------------------------
local JUMPSCARE_SOUND = "rbxassetid://85438846694496" -- your scream (leave "" for none)
local SOUND_VOLUME = 6 -- 0-10

local DEATH_TEXT = "IT FOUND YOU"
local FIND_RANGE = 45 -- the brute must be this close when you die

local FACE_DISTANCE = 2.6 -- studs from its face when the camera lands
local SCREAM_TIME = 1.5 -- seconds it screams in your face
local WINDUP_TIME = 0.45 -- seconds it draws its arm back
local KNOCK_TIME = 0.45 -- seconds the punch takes to throw you to the floor
local FLOOR_TIME = 1.6 -- seconds lying there, looking up at it, before the fade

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
overlay.ZIndex = 4
overlay.Parent = gui

local tint = Instance.new("Frame") -- red pulse / blood wash
tint.Name = "Tint"
tint.Size = UDim2.fromScale(1, 1)
tint.BackgroundColor3 = Color3.fromRGB(120, 0, 0)
tint.BackgroundTransparency = 1
tint.BorderSizePixel = 0
tint.ZIndex = 2
tint.Parent = gui

local cracks = Instance.new("Frame")
cracks.Name = "Cracks"
cracks.Size = UDim2.fromScale(1, 1)
cracks.BackgroundTransparency = 1
cracks.ZIndex = 3
cracks.Parent = gui

-- the death text: big condensed red letters, a darker red double image, a thin red line and a
-- small technical line under it (the look comes from ReplicatedStorage > HorrorUI)
local HorrorUI = require(game:GetService("ReplicatedStorage"):WaitForChild("HorrorUI"))
local deathText = Instance.new("TextLabel")
deathText.AnchorPoint = Vector2.new(0.5, 0.5)
deathText.Position = UDim2.fromScale(0.5, 0.48)
deathText.Size = UDim2.fromScale(0.8, 0.14)
deathText.BackgroundTransparency = 1
deathText.Text = DEATH_TEXT
deathText.TextColor3 = HorrorUI.Colors.bloodBright
deathText.TextScaled = true
deathText.FontFace = HorrorUI.Fonts.title
deathText.TextTransparency = 1
deathText.ZIndex = 5
deathText.Parent = gui
local deathGhost = deathText:Clone()
deathGhost.TextColor3 = HorrorUI.Colors.crimson
deathGhost.Position = UDim2.new(0.5, 5, 0.48, 3)
deathGhost.ZIndex = 4
deathGhost.Parent = gui
local deathRule = HorrorUI.rule(gui, {
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.fromScale(0.5, 0.56),
	Size = UDim2.new(0.3, 0, 0, 1),
	BackgroundTransparency = 1,
	ZIndex = 5,
})
deathRule:FindFirstChildOfClass("UIGradient").Transparency = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 1),
	NumberSequenceKeypoint.new(0.5, 0),
	NumberSequenceKeypoint.new(1, 1),
})
local deathSub = HorrorUI.label(gui, "VITAL SIGNS LOST", HorrorUI.Fonts.tech, 14, HorrorUI.Colors.muted, {
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.fromScale(0.5, 0.575),
	Size = UDim2.fromScale(0.6, 0.03),
	TextXAlignment = Enum.TextXAlignment.Center,
	TextTransparency = 1,
	ZIndex = 5,
})
-- (the double image, the line and the small text follow the big text's fade)
deathText:GetPropertyChangedSignal("TextTransparency"):Connect(function()
	local a = deathText.TextTransparency
	deathGhost.TextTransparency = 1 - (1 - a) * 0.6
	deathRule.BackgroundTransparency = a
	deathSub.TextTransparency = a
end)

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

local function findBrute(char)
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not hrp then
		return nil
	end
	local best, bestDist = nil, FIND_RANGE
	for _, model in ipairs(CollectionService:GetTagged("Brute")) do
		local skull = model:FindFirstChild("BruteSkull")
		if skull and model.Parent then
			local d = (skull.Position - hrp.Position).Magnitude
			if d < bestDist then
				best, bestDist = model, d
			end
		end
	end
	return best
end

-- sounds from SpinetinglerSFX (the barricade crash and axe chop make a sickening hit)
local function sfx(kind)
	local s = player:FindFirstChild("PlayerScripts") and player.PlayerScripts:FindFirstChild("SpinetinglerSFX")
	local ev = s and s:FindFirstChild("Play")
	if ev then
		ev:Fire(kind)
	end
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

-- the scare itself: the brute in your face, or (killed by something with its own scare) nothing
-- extra, or a red flash
local function playScare(char, cam)
	local brute = not char:GetAttribute("KilledBy") and findBrute(char) -- (Dig already did its own scare)
	local skull = brute and brute:FindFirstChild("BruteSkull")

	if skull then
		-- 1. one black frame of silence, then it is there
		overlay.BackgroundColor3 = Color3.new(0, 0, 0)
		overlay.BackgroundTransparency = 0
		task.wait(0.07)
		overlay.BackgroundTransparency = 1
		if sound then
			sound:Play()
		end
		cam.CameraType = Enum.CameraType.Scriptable
		brute:SetAttribute("Jumpscare", true)
		brute:SetAttribute("ScarePunch", 0)

		local grade = Instance.new("ColorCorrectionEffect")
		grade.Name = "ScareGrade"
		grade.Parent = Lighting
		local blur = Instance.new("BlurEffect")
		blur.Name = "ScareBlur"
		blur.Size = 0
		blur.Parent = Lighting

		-- a cold light under its face, so it can be seen in the dark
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
		light.Range = 16
		light.Brightness = 3
		light.Shadows = true
		light.Parent = lightPart

		local rayParams = RaycastParams.new()
		rayParams.FilterType = Enum.RaycastFilterType.Exclude
		rayParams.FilterDescendantsInstances = { brute, char }

		local t0 = os.clock()
		local strikeAt = SCREAM_TIME + WINDUP_TIME
		local wound, struck = false, false
		local impactCF, floorCF
		local nextFlash = 0.35
		local conn
		conn = RunService.RenderStepped:Connect(function()
			local e = os.clock() - t0
			if not skull.Parent then
				return
			end
			local root = brute.PrimaryPart or skull
			local fwd = root.CFrame.LookVector * Vector3.new(1, 0, 1)
			fwd = fwd.Magnitude > 0.01 and fwd.Unit or Vector3.new(0, 0, -1)
			local face = skull.Position

			if e < strikeAt then
				-- 2. screaming in your face: pushing in while the view narrows (dolly zoom)
				local p = e / strikeAt
				local camPos = face + fwd * (FACE_DISTANCE * (1 - 0.3 * p)) - Vector3.new(0, 0.2, 0)
				local amp = 0.05 + 0.14 * math.exp(-e * 3)
				local n = e * 22
				local cf = CFrame.lookAt(camPos, face) * CFrame.Angles(
					math.noise(n, 1.3) * amp,
					math.noise(n, 7.1) * amp,
					math.noise(n, 3.7) * amp * 1.6
				)
				cam.CFrame = cf
				cam.FieldOfView = 108 - 48 * (1 - (1 - p) ^ 2)
				lightPart.Position = camPos + Vector3.new(0, -0.8, 0)
				impactCF = cf

				-- failing picture: drained colour, hard contrast, red pulse, single-frame flashes
				local pulse = (math.sin(e * 18) + 1) / 2
				grade.Saturation = -0.75
				grade.Contrast = 0.45 + 0.25 * pulse
				grade.TintColor = Color3.fromRGB(255, 205 - 50 * pulse, 205 - 50 * pulse)
				grade.Brightness = 0
				tint.BackgroundTransparency = 0.85 - 0.12 * pulse
				if e >= nextFlash then
					nextFlash = e + rng:NextNumber(0.18, 0.45)
					grade.Brightness = rng:NextNumber() < 0.5 and 0.6 or -0.6
				end

				-- 3. it goes quiet and draws its arm back
				if e >= SCREAM_TIME and not wound then
					wound = true
					brute:SetAttribute("ScarePunch", 1)
				end
				-- the fist starts moving a moment before it lands
				if e >= strikeAt - 0.07 then
					brute:SetAttribute("ScarePunch", 2)
				end
			else
				-- 4. the punch
				if not struck then
					struck = true
					if sound then
						sound:Stop() -- the scream cuts dead on impact
					end
					sfx("crash")
					sfx("chop")
					overlay.BackgroundColor3 = Color3.new(1, 1, 1)
					overlay.BackgroundTransparency = 0
					TweenService:Create(overlay, TweenInfo.new(0.25), { BackgroundTransparency = 1 }):Play()
					tint.BackgroundTransparency = 0.35
					TweenService:Create(tint, TweenInfo.new(1.6), { BackgroundTransparency = 0.7 }):Play()
					blur.Size = 30
					TweenService:Create(blur, TweenInfo.new(1.2), { Size = 10 }):Play()
					grade.Brightness = 0.3
					grade.Saturation = -0.9

					-- knocked back and sideways onto the floor, looking up at it
					local side = rng:NextNumber() < 0.5 and -1 or 1
					local right = fwd:Cross(Vector3.new(0, 1, 0))
					local landAt = impactCF.Position + fwd * 5 + right * side * 1.5
					local hit = workspace:Raycast(landAt + Vector3.new(0, 4, 0), Vector3.new(0, -30, 0), rayParams)
					local floorY = hit and hit.Position.Y or (root.Position.Y - 8)
					landAt = Vector3.new(landAt.X, floorY + 0.7, landAt.Z)
					floorCF = CFrame.lookAt(landAt, face) * CFrame.Angles(0, 0, math.rad(75 * side))
				end
				local k = math.clamp((e - strikeAt) / KNOCK_TIME, 0, 1)
				local eased = 1 - (1 - k) ^ 3
				-- violent jolt that settles to a dazed drift
				local amp = 0.25 * (1 - eased) + 0.015
				local n = e * 14
				cam.CFrame = impactCF:Lerp(floorCF, eased) * CFrame.Angles(
					math.noise(n, 2.2) * amp,
					math.noise(n, 5.5) * amp,
					math.noise(n, 8.8) * amp
				)
				cam.FieldOfView = 60 + 25 * (1 - eased) + math.sin(e * 2.5) * 2
				grade.Brightness = grade.Brightness * 0.9
				grade.Contrast = 0.3
				lightPart.Position = face + fwd * 2 + Vector3.new(0, -1.5, 0)
				light.Brightness = 3 * (0.7 + 0.3 * math.noise(e * 8, 0.5))
			end
		end)

		task.wait(strikeAt + KNOCK_TIME + FLOOR_TIME)
		-- 5. slow fade to black
		overlay.BackgroundColor3 = Color3.new(0, 0, 0)
		TweenService:Create(overlay, TweenInfo.new(0.9), { BackgroundTransparency = 0 }):Play()
		task.wait(0.95)
		conn:Disconnect()
		brute:SetAttribute("Jumpscare", nil)
		brute:SetAttribute("ScarePunch", nil)
		lightPart:Destroy()
		grade:Destroy()
		blur:Destroy()
		cracks:ClearAllChildren()
		tint.BackgroundTransparency = 1
	elseif char:GetAttribute("KilledBy") == "Demon" then
		-- the demon plays its own kill (DemonClient): let it finish, no second scream over it
		local K = require(game:GetService("ReplicatedStorage"):WaitForChild("DemonModel")).KILL
		task.wait(K.length - K.strike)
	elseif char:GetAttribute("KilledBy") then
		-- (Dig plays its own: DigClient)
		task.wait(0.8)
	else
		-- nothing to show: dim red flash
		if sound then
			sound:Play()
		end
		overlay.BackgroundColor3 = Color3.fromRGB(70, 0, 0)
		overlay.BackgroundTransparency = 0.4
		task.wait(0.5)
	end
end

local scared = setmetatable({}, { __mode = "k" }) -- [character] = its scare already played

-- `downed`: you've gone down, not died: the scare, then your view back so you can crawl
local function runScare(char, downed)
	while active do
		task.wait(0.1) -- (down and then dead close together: one after the other)
	end
	active = true
	local cam = workspace.CurrentCamera
	if not scared[char] then
		scared[char] = true
		playScare(char, cam)
	end

	if downed then
		-- Dig and the demon hand the camera back themselves; after the brute's (or the red
		-- flash) it's ours to give back
		if not char:GetAttribute("KilledBy") and char:GetAttribute("Downed") then
			local hum = char:FindFirstChildOfClass("Humanoid")
			cam.CameraType = Enum.CameraType.Custom
			if hum then
				cam.CameraSubject = hum
			end
			cam.FieldOfView = 75
		end
		TweenService:Create(overlay, TweenInfo.new(0.8), { BackgroundTransparency = 1 }):Play()
		TweenService:Create(tint, TweenInfo.new(0.8), { BackgroundTransparency = 1 }):Play()
		active = false
		return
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
	character:GetAttributeChangedSignal("Downed"):Connect(function()
		if character:GetAttribute("Downed") then
			task.spawn(runScare, character, true)
		end
	end)
end

player.CharacterAdded:Connect(setupCharacter)
if player.Character then
	task.spawn(setupCharacter, player.Character)
end
