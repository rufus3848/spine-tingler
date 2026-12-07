--[[
	SPINETINGLER - Intro Cutscene (each player's screen)
	------------------------------------------------------------
	SETUP: LocalScript in StarterPlayer > StarterPlayerScripts. Works with
	IntroCutscene (Script, ServerScriptService), which builds the street and the
	sewer hole and says when to start. Nothing to set up by hand.

	WHAT YOU SEE:
	  0.0 s  fade in on a wide shot of the dark street, everyone around the hole
	  4.0 s  the camera circles slowly round the group
	  7.5 s  a look straight down the hole into the dark
	 10.5 s  "JUMP" - press SPACE / A / tap the button, or you jump on your own a
	         moment later (players go one after another). You watch the others go
	         until it is your turn.
	         The camera follows you over the edge and down the shaft, the screen goes
	         black just before the bottom, and comes back up in Room 1 when the
	         server has everyone down. Then your controls come back.

	Every screen counts from the server's clock, so a player with a slow connection
	just joins in at the right shot instead of holding anyone up. Whatever happens
	(an error, the server giving up, a timeout), the camera and controls always come
	back.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local SoundService = game:GetService("SoundService")
local StarterGui = game:GetService("StarterGui")

if not RunService:IsClient() then
	warn("[IntroClient] This must be a LocalScript in StarterPlayerScripts.")
	return
end

--// CONFIG ------------------------------------------------------
-- Shot times (seconds into the cutscene). JUMP_OPEN must match IntroCutscene.
local SHOT_ORBIT = 4.0
local SHOT_DOWN = 7.5
local JUMP_OPEN = 10.5

local JUMP_UP_SPEED = 44 -- how hard you push off the edge (upwards)
local JUMP_TIME = 0.55 -- seconds to reach the middle of the hole
local FALL_SPEED = 70 -- top falling speed down the shaft (studs/second)
local FADE_ABOVE_CEILING = 14 -- the screen goes black this far above Room 1's ceiling

local FIELD_OF_VIEW = 70
local MAX_TIME = 70 -- the screen gives up and hands control back after this long, no matter what

-- The street's night air (the tomb's thick dust comes back once the screen is black)
local STREET_AMBIENT = Color3.fromRGB(16, 18, 24) -- a little moonlight on everything
local STREET_FOG = { Density = 0.15, Haze = 0.5, Color = Color3.fromRGB(34, 38, 48), Decay = Color3.fromRGB(12, 14, 20) }

local TITLE = "THE CATACOMBS OF PARIS"
local SUBTITLE = "20 metres under the streets"

-- Sounds (all free, from the Creator Store, by ProSoundEffects)
local SOUNDS = {
	rain = { id = "rbxassetid://9112852465", volume = 0.35, looped = true }, -- drizzle on the street
	drone = { id = "rbxassetid://9119409849", volume = 0.45, looped = true }, -- low uneasy hum
	hole = { id = "rbxassetid://9125742111", volume = 0.7, looped = true }, -- cold air breathing out of the hole
	fall = { id = "rbxassetid://9119462099", volume = 0.9, looped = false }, -- wind rushing past as you fall
	land = { id = "rbxassetid://9113524447", volume = 0.8, looped = false }, -- hitting the ground
}
--// END CONFIG --------------------------------------------------

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local function serverNow()
	return workspace:GetServerTimeNow()
end

local function tween(obj, time, props, style)
	local tw = TweenService:Create(obj, TweenInfo.new(time, style or Enum.EasingStyle.Quad, Enum.EasingDirection.Out), props)
	tw:Play()
	return tw
end

local function smooth(a)
	a = math.clamp(a, 0, 1)
	return a * a * (3 - 2 * a)
end

--// FAILING STREET LAMP (runs whenever one is near, cutscene or not) ----
task.spawn(function()
	local rng = Random.new()
	while true do
		for _, head in ipairs(CollectionService:GetTagged("IntroBrokenLamp")) do
			if head:IsA("BasePart") then
				local on = rng:NextNumber() > 0.18
				for _, l in ipairs(head:GetChildren()) do
					if l:IsA("Light") then
						l.Enabled = on
					end
				end
				head.Transparency = on and 0.15 or 0.7
			end
		end
		task.wait(rng:NextNumber(0.04, 0.35))
	end
end)

--// THE STREET'S AIR -------------------------------------------
local savedAir = nil

local function streetAir()
	if savedAir then
		return
	end
	local atmo = Lighting:FindFirstChildOfClass("Atmosphere")
	savedAir = { ambient = Lighting.Ambient, outdoor = Lighting.OutdoorAmbient, atmo = atmo }
	Lighting.Ambient = STREET_AMBIENT
	Lighting.OutdoorAmbient = STREET_AMBIENT
	if atmo then
		for k, v in pairs(STREET_FOG) do
			savedAir[k] = atmo[k]
			atmo[k] = v
		end
	end
end

local function tombAir()
	if not savedAir then
		return
	end
	Lighting.Ambient = savedAir.ambient
	Lighting.OutdoorAmbient = savedAir.outdoor
	if savedAir.atmo and savedAir.atmo.Parent then
		for k in pairs(STREET_FOG) do
			savedAir.atmo[k] = savedAir[k]
		end
	end
	savedAir = nil
end

--// THE CUTSCENE ------------------------------------------------
local active = false

local function getControls()
	local ok, controls = pcall(function()
		local module = player:WaitForChild("PlayerScripts", 5):WaitForChild("PlayerModule", 5)
		return require(module):GetControls()
	end)
	return ok and controls or nil
end

local function makeSound(def, parent)
	local s = Instance.new("Sound")
	s.SoundId = def.id
	s.Volume = 0
	s.Looped = def.looped
	s.Parent = parent
	return s, def.volume
end

local function run()
	if active then
		return
	end
	active = true

	local cam = workspace.CurrentCamera
	local controls = getControls()
	if controls then
		controls:Disable()
	end

	--// screen: black cover, jump prompt, title
	local gui = Instance.new("ScreenGui")
	gui.Name = "SpinetinglerIntro"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 1000 -- above the main menu and its loading screen
	gui.Parent = playerGui

	local black = Instance.new("Frame")
	black.Size = UDim2.fromScale(1, 1)
	black.BackgroundColor3 = Color3.new(0, 0, 0)
	black.BackgroundTransparency = 0
	black.BorderSizePixel = 0
	black.ZIndex = 10
	black.Parent = gui

	-- cinema bars
	local bars = {}
	for i, anchor in ipairs({ 0, 1 }) do
		local b = Instance.new("Frame")
		b.AnchorPoint = Vector2.new(0, anchor)
		b.Position = UDim2.fromScale(0, anchor)
		b.Size = UDim2.fromScale(1, 0)
		b.BackgroundColor3 = Color3.new(0, 0, 0)
		b.BorderSizePixel = 0
		b.ZIndex = 5
		b.Parent = gui
		bars[i] = b
	end

	local prompt = Instance.new("TextButton")
	prompt.AnchorPoint = Vector2.new(0.5, 0.5)
	prompt.Position = UDim2.fromScale(0.5, 0.78)
	prompt.Size = UDim2.fromOffset(320, 70)
	prompt.BackgroundTransparency = 1
	prompt.Text = ""
	prompt.Font = Enum.Font.GothamBlack
	prompt.TextSize = 34
	prompt.TextColor3 = Color3.fromRGB(205, 200, 195)
	prompt.TextTransparency = 1
	prompt.AutoButtonColor = false
	prompt.ZIndex = 6
	prompt.Parent = gui
	local promptStroke = Instance.new("UIStroke")
	promptStroke.Color = Color3.new(0, 0, 0)
	promptStroke.Thickness = 2
	promptStroke.Transparency = 1
	promptStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	promptStroke.Parent = prompt
	local hint = Instance.new("TextLabel")
	hint.AnchorPoint = Vector2.new(0.5, 0)
	hint.Position = UDim2.new(0.5, 0, 1, 0)
	hint.Size = UDim2.fromOffset(320, 20)
	hint.BackgroundTransparency = 1
	hint.Font = Enum.Font.Gotham
	hint.TextSize = 15
	hint.TextColor3 = Color3.fromRGB(150, 145, 140)
	hint.TextTransparency = 1
	hint.Text = UserInputService.TouchEnabled and "tap here" or (UserInputService.GamepadEnabled and "press A or SPACE" or "press SPACE")
	hint.ZIndex = 6
	hint.Parent = prompt

	local title = Instance.new("TextLabel")
	title.AnchorPoint = Vector2.new(0.5, 0.5)
	title.Position = UDim2.fromScale(0.5, 0.42)
	title.Size = UDim2.fromScale(0.8, 0.07)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.GothamBlack
	title.TextScaled = true
	title.Text = TITLE
	title.TextColor3 = Color3.fromRGB(205, 200, 195)
	title.TextTransparency = 1
	title.ZIndex = 12
	title.Parent = gui
	local sub = title:Clone()
	sub.Position = UDim2.fromScale(0.5, 0.49)
	sub.Size = UDim2.fromScale(0.6, 0.03)
	sub.Font = Enum.Font.Gotham
	sub.Text = SUBTITLE
	sub.TextColor3 = Color3.fromRGB(150, 12, 12)
	sub.Parent = gui

	--// effects (only on this screen)
	local cc = Instance.new("ColorCorrectionEffect")
	cc.Name = "IntroGrade"
	cc.Saturation = -0.35
	cc.Contrast = 0.15
	cc.Brightness = 0.02
	cc.TintColor = Color3.fromRGB(215, 225, 240)
	cc.Parent = Lighting
	local dof = Instance.new("DepthOfFieldEffect")
	dof.Name = "IntroFocus"
	dof.FarIntensity = 0.45
	dof.NearIntensity = 0.2
	dof.InFocusRadius = 14
	dof.FocusDistance = 20
	dof.Parent = Lighting
	streetAir()

	local soundFolder = Instance.new("Folder")
	soundFolder.Name = "IntroSounds"
	soundFolder.Parent = SoundService
	local rain, rainVol = makeSound(SOUNDS.rain, soundFolder)
	local drone, droneVol = makeSound(SOUNDS.drone, soundFolder)
	local holeSound, holeVol = makeSound(SOUNDS.hole, soundFolder)
	local fallSound, fallVol = makeSound(SOUNDS.fall, soundFolder)
	local landSound, landVol = makeSound(SOUNDS.land, soundFolder)
	local oldReverb = SoundService.AmbientReverb

	local oldFov = cam.FieldOfView
	cam.CameraType = Enum.CameraType.Scriptable
	cam.FieldOfView = FIELD_OF_VIEW

	--// the timeline, as the server set it
	local function read()
		return {
			t0 = ReplicatedStorage:GetAttribute("IntroT0"),
			hole = ReplicatedStorage:GetAttribute("IntroHole"),
			ceiling = ReplicatedStorage:GetAttribute("IntroCeiling"),
			jumpOpen = ReplicatedStorage:GetAttribute("IntroJumpOpen"),
			spot = player:GetAttribute("IntroSpot"),
			autoJump = player:GetAttribute("IntroAutoJump"),
		}
	end
	local info = read()
	local started = os.clock()
	while not (info.t0 and info.hole and info.ceiling and info.spot and info.autoJump) do
		if os.clock() - started > 10 or not player:GetAttribute("InIntro") then
			break
		end
		task.wait(0.05)
		info = read()
	end
	local ok = info.t0 and info.hole and info.ceiling and info.spot and info.autoJump
	local hole = ok and info.hole or Vector3.zero
	local spot = ok and info.spot or Vector3.zero
	local lookAt = hole + Vector3.new(0, 2, 0)
	local outward = Vector3.new(spot.X - hole.X, 0, spot.Z - hole.Z)
	outward = outward.Magnitude > 0.1 and outward.Unit or Vector3.new(0, 0, 1)

	local jumped = false
	local jumpAt = nil
	local fadingOut = false
	local finished = false
	local camPos, camLook = nil, nil
	local shake = 0

	local function character()
		local char = player.Character
		return char, char and char:FindFirstChildOfClass("Humanoid"), char and char:FindFirstChild("HumanoidRootPart")
	end

	local function startSounds()
		for s, v in pairs({ [rain] = rainVol, [drone] = droneVol, [holeSound] = holeVol * 0.4 }) do
			s:Play()
			tween(s, 2, { Volume = v })
		end
	end

	local function doJump()
		if jumped or not ok then
			return
		end
		local _, hum, hrp = character()
		if not (hum and hrp) or hum.Health <= 0 then
			return
		end
		jumped = true
		jumpAt = os.clock()
		tween(prompt, 0.2, { TextTransparency = 1 })
		tween(hint, 0.2, { TextTransparency = 1 })
		tween(promptStroke, 0.2, { Transparency = 1 })
		prompt.Active = false
		hum:ChangeState(Enum.HumanoidStateType.Jumping)
		local flat = Vector3.new(hole.X - hrp.Position.X, 0, hole.Z - hrp.Position.Z)
		hrp.AssemblyLinearVelocity = flat / JUMP_TIME + Vector3.new(0, JUMP_UP_SPEED, 0)
		fallSound.TimePosition = 0
		fallSound.Volume = 0
		fallSound:Play()
		tween(fallSound, 0.8, { Volume = fallVol })
		tween(holeSound, 0.6, { Volume = holeVol })
		SoundService.AmbientReverb = Enum.ReverbType.SewerPipe
	end

	local inputConn = UserInputService.InputBegan:Connect(function(input)
		if input.KeyCode == Enum.KeyCode.Space or input.KeyCode == Enum.KeyCode.ButtonA then
			if ok and serverNow() >= info.jumpOpen then
				doJump()
			end
		end
	end)
	prompt.MouseButton1Click:Connect(function()
		if ok and serverNow() >= info.jumpOpen then
			doJump()
		end
	end)

	--// one frame of the camera
	local promptShown = false
	local function shotAt(t, dt)
		local char, hum, hrp = character()
		local myPos = hrp and hrp.Position or spot
		local pos, look, fov

		if jumped and hrp then
			-- FOLLOW: over the edge with you, then down the shaft above your head
			local since = os.clock() - jumpAt
			local behind = myPos + outward * 7 + Vector3.new(0, 4, 0)
			local above = Vector3.new(hole.X, math.max(myPos.Y + 9, hole.Y - 60), hole.Z) + outward * 1.2
			local a = smooth((since - 0.15) / 0.7)
			pos = behind:Lerp(above, a)
			if myPos.Y < hole.Y - 4 then
				pos = Vector3.new(pos.X, math.min(pos.Y, myPos.Y + 9), pos.Z)
			end
			look = myPos - Vector3.new(0, 2 + a * 8, 0)
			fov = FIELD_OF_VIEW + 12 * a
			shake = 0.12 * a
		elseif t < SHOT_ORBIT then
			-- WIDE: a slow crane down the street onto the group round the hole
			local a = smooth(t / SHOT_ORBIT)
			local from = hole + Vector3.new(-30, 20, 34)
			local to = hole + Vector3.new(-21, 11, 23)
			pos = from:Lerp(to, a)
			look = lookAt
			fov = 60
		elseif t < SHOT_DOWN then
			-- ORBIT: round the group, low, the hole always in the middle
			local a = smooth((t - SHOT_ORBIT) / (SHOT_DOWN - SHOT_ORBIT))
			local ang = math.rad(135 + 110 * a)
			local radius = 19 - 3 * a
			pos = hole + Vector3.new(math.cos(ang) * radius, 6.5 - 1.5 * a, math.sin(ang) * radius)
			look = lookAt
			fov = 62
		elseif t < JUMP_OPEN then
			-- DOWN THE HOLE: straight over it, pushing slowly into the dark
			local a = smooth((t - SHOT_DOWN) / (JUMP_OPEN - SHOT_DOWN))
			pos = hole + Vector3.new(0.6, 15 - 8 * a, 0.6) + outward * 0.8
			look = hole - Vector3.new(0, 40, 0)
			fov = 70 - 14 * a
		else
			-- WAITING YOUR TURN: over your shoulder, watching the others go
			pos = myPos + outward * 7.5 + Vector3.new(0, 4.2, 0) + outward:Cross(Vector3.yAxis) * 2.2
			look = lookAt - Vector3.new(0, 3, 0)
			fov = 64
			if not promptShown then
				promptShown = true
				prompt.Text = "JUMP"
				prompt.Active = true
				tween(prompt, 0.4, { TextTransparency = 0 })
				tween(hint, 0.4, { TextTransparency = 0.2 })
				tween(promptStroke, 0.4, { Transparency = 0 })
				tween(holeSound, 1, { Volume = holeVol * 0.8 })
			end
		end

		-- ease the camera between shots instead of cutting hard (follow shots stay tight)
		local rate = jumped and 14 or 3.2
		if not camPos or (t < 0.05) then
			camPos, camLook = pos, look
		else
			local k = 1 - math.exp(-rate * dt)
			camPos = camPos:Lerp(pos, k)
			camLook = camLook:Lerp(look, k)
		end
		local cf = CFrame.lookAt(camPos, camLook)
		if shake > 0 then
			local tt = os.clock()
			cf *= CFrame.Angles(math.noise(tt * 9, 1) * shake, math.noise(tt * 9, 2) * shake, math.noise(tt * 9, 3) * shake * 0.5)
		end
		cam.CameraType = Enum.CameraType.Scriptable
		cam.CFrame = cf
		cam.FieldOfView = cam.FieldOfView + (fov - cam.FieldOfView) * (1 - math.exp(-4 * dt))
		dof.FocusDistance = math.max((camPos - (jumped and myPos or lookAt)).Magnitude, 4)

		-- your body during the fall: steer it into the middle of the hole, then keep the fall slow enough to see
		if jumped and hrp and hum and hum.Health > 0 then
			local v = hrp.AssemblyLinearVelocity
			local since = os.clock() - jumpAt
			if since > JUMP_TIME then
				local pull = Vector3.new(hole.X - myPos.X, 0, hole.Z - myPos.Z) * 4
				hrp.AssemblyLinearVelocity = Vector3.new(pull.X, math.max(v.Y, -FALL_SPEED), pull.Z)
			end
			if not fadingOut and myPos.Y < info.ceiling + FADE_ABOVE_CEILING then
				fadingOut = true
				tween(black, 0.35, { BackgroundTransparency = 0 }).Completed:Connect(tombAir)
				tween(fallSound, 0.6, { Volume = 0 })
				for _, s in ipairs({ rain, drone, holeSound }) do
					tween(s, 0.6, { Volume = 0 })
				end
			end
		end
	end

	--// play it
	local function finish(handBack)
		if finished then
			return
		end
		finished = true
		tombAir()
		inputConn:Disconnect()
		pcall(function()
			RunService:UnbindFromRenderStep("SpinetinglerIntro")
		end)
		SoundService.AmbientReverb = oldReverb

		local char, hum = character()
		if handBack and hum and hum.Health > 0 then
			-- the real game: normal third-person camera on your body, controls back
			cam.CameraType = Enum.CameraType.Custom
			cam.CameraSubject = hum
			cam.FieldOfView = oldFov > 1 and oldFov or FIELD_OF_VIEW
			pcall(function()
				StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.All, true)
				-- the custom HUD replaces these two
				StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Health, false)
				StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
			end)
			if controls then
				controls:Enable()
			end
			landSound.Volume = landVol
			landSound:Play()
			-- slowly open your eyes in the dark
			for _, b in ipairs(bars) do
				tween(b, 2.5, { Size = UDim2.fromScale(1, 0) })
			end
			tween(title, 1.2, { TextTransparency = 0.05 })
			tween(sub, 1.2, { TextTransparency = 0.15 })
			task.wait(1.4)
			tween(black, 2.2, { BackgroundTransparency = 1 }, Enum.EasingStyle.Sine)
			tween(cc, 2.5, { Saturation = 0, Contrast = 0, Brightness = 0, TintColor = Color3.new(1, 1, 1) })
			tween(dof, 2.5, { FarIntensity = 0, NearIntensity = 0 })
			task.wait(2.2)
			tween(title, 1.5, { TextTransparency = 1 })
			tween(sub, 1.5, { TextTransparency = 1 })
			task.wait(1.6)
		else
			-- died, or the character is gone: just get out of the way (spectating takes over)
			if controls then
				controls:Enable()
			end
			if cam.CameraType == Enum.CameraType.Scriptable and hum then
				cam.CameraType = Enum.CameraType.Custom
				cam.CameraSubject = hum
			end
			cam.FieldOfView = oldFov > 1 and oldFov or FIELD_OF_VIEW
		end
		cc:Destroy()
		dof:Destroy()
		gui:Destroy()
		task.delay(3, function()
			soundFolder:Destroy()
		end)
		active = false
	end

	if not ok then
		warn("[IntroClient] the cutscene never got its details from the server: handing control back")
		finish(true)
		return
	end

	-- the black screen is up; start the shots on the server's clock
	local faded = false
	RunService:BindToRenderStep("SpinetinglerIntro", Enum.RenderPriority.Camera.Value + 10, function(dt)
		if finished then
			return
		end
		local good, err = pcall(function()
			local t = serverNow() - info.t0
			if t >= 0 and not faded then
				faded = true
				startSounds()
				tween(black, 1.6, { BackgroundTransparency = 1 }, Enum.EasingStyle.Sine)
				for _, b in ipairs(bars) do
					tween(b, 1.2, { Size = UDim2.fromScale(1, 0.1) })
				end
			end
			shotAt(math.max(t, 0), math.min(dt, 0.1))
			-- your turn (or a bit past it, if this screen arrived late)
			if not jumped and serverNow() >= info.autoJump then
				doJump()
			end
		end)
		if not good then
			warn("[IntroClient] camera error: " .. tostring(err))
		end
	end)

	-- wait for the server to say everyone is down (or for something to go wrong)
	local char, hum = character()
	local diedConn = hum and hum.Died:Connect(function()
		task.defer(finish, false)
	end)
	while player:GetAttribute("InIntro") and not finished do
		if os.clock() - started > MAX_TIME then
			warn("[IntroClient] the cutscene took too long: handing control back")
			break
		end
		task.wait(0.1)
	end
	if diedConn then
		diedConn:Disconnect()
	end
	if not finished then
		-- make sure the screen is black for the move into position, then reveal
		black.BackgroundTransparency = math.min(black.BackgroundTransparency, 0)
		finish(true)
	end
end

local function onFlag()
	if player:GetAttribute("InIntro") and not active then
		task.spawn(function()
			local ok, err = pcall(run)
			if not ok then
				warn("[IntroClient] the cutscene broke: " .. tostring(err))
				-- whatever happened, give the player their game back
				active = false
				tombAir()
				local cam = workspace.CurrentCamera
				local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
				pcall(function()
					RunService:UnbindFromRenderStep("SpinetinglerIntro")
				end)
				if hum then
					cam.CameraType = Enum.CameraType.Custom
					cam.CameraSubject = hum
				end
				local controls = getControls()
				if controls then
					controls:Enable()
				end
				local g = playerGui:FindFirstChild("SpinetinglerIntro")
				if g then
					g:Destroy()
				end
				for _, n in ipairs({ "IntroGrade", "IntroFocus" }) do
					local e = Lighting:FindFirstChild(n)
					if e then
						e:Destroy()
					end
				end
			end
		end)
	end
end

player:GetAttributeChangedSignal("InIntro"):Connect(onFlag)
onFlag()
