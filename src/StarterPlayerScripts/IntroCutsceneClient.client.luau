--[[
	SPINETINGLER - Intro Cutscene (each player's screen)
	------------------------------------------------------------
	SETUP: LocalScript in StarterPlayer > StarterPlayerScripts. Works with
	IntroCutscene (Script, ServerScriptService), which builds the street and the
	sewer hole and says when to start. Nothing to set up by hand.

	It starts when the Paris staging area closes (InIntro set and InStaging gone: the
	whole team pressed READY in StagingClient). Shot times come from IntroCutscene.

	WHAT YOU SEE (about 6-8 s in all):
	  0.0 s  fade in on the group round the hole, the camera craning down the street
	  1.6 s  over the hole, looking straight down into the dark
	  3.2 s  everyone jumps in, one after another (IntroCutscene's AUTO_JUMP: the
	         server starts every jump itself, in order). With AUTO_JUMP off it's the
	         old "PRESS SPACE TO JUMP" (A on a controller, a big button on a phone).
	         The camera follows you over the edge and down the shaft, the screen goes
	         black just before the bottom, and comes back up in Room 1 when the
	         server has everyone down (all at the same moment). Then your controls come back.

	THE FALL (why it doesn't spin): the server locks your body's facing with an
	AlignOrientation and moves it with a LinearVelocity, and hands its physics to
	this computer. Every physics step this script sets that velocity from one smooth
	path (pathAt: hop, ease into the middle of the hole, fall). The Humanoid doesn't
	turn the body (AutoRotate off), can't trip (FallingDown/Ragdoll off), and
	nothing else touches the body's velocity or rotation. Roblox's own jump and fall
	animations play as normal.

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

-- which screen this player is on (Cutscene now; Transition while the black lifts in Room 1;
-- InGame once it has, which is when the gameplay HUD shows)
local UIState = require(ReplicatedStorage:WaitForChild("UIState"))

--// CONFIG ------------------------------------------------------
-- (shot times - when the camera looks down the hole, when the jump opens - come from IntroCutscene's CONFIG)
local REVEAL_TIME = 1.2 -- seconds the black takes to lift in Room 1

-- (the jump's shape - how high, how fast - comes from IntroCutscene's CONFIG)
local PATH_CORRECTION = 8 -- how firmly the body is kept on the path (higher = tighter)
local LANDING_SPEED = 30 -- below Room 1's ceiling the fall slows to this for a soft landing
local FADE_ABOVE_CEILING = 14 -- the screen goes black this far above Room 1's ceiling
local REQUEST_RETRY = 2 -- seconds: if the server hasn't started the jump by then, the prompt comes back

local FIELD_OF_VIEW = 70
local MAX_TIME = 100 -- the screen gives up and hands control back after this long, no matter what

-- The street's night air (the tomb's thick dust comes back once the screen is black)
local STREET_AMBIENT = Color3.fromRGB(52, 48, 46) -- the headquarters' lamps on everything
local STREET_FOG = { Density = 0.22, Offset = 0, Haze = 1, Glare = 0, Color = Color3.fromRGB(58, 50, 44), Decay = Color3.fromRGB(26, 20, 18) } -- (the same air as the staging area: StagingClient's FOG)

local TITLE = "THE CATACOMBS OF PARIS"
local SUBTITLE = "20 metres under the streets"
local TITLE_AGAIN, SUBTITLE_AGAIN = "LAYER 2", "the Deep Catacombs" -- (the second jump: after Layer 2: Entrance)
local TITLE_LIFT, SUBTITLE_LIFT = "THE DESCENT CONTINUES", "back down to the lift" -- (carrying on from a lift)

-- Sounds (all free, from the Creator Store, by ProSoundEffects)
local SOUNDS = {
	rain = { id = "rbxassetid://9125742262", volume = 0.14, looped = true }, -- air moving through the headquarters (StagingClient's hall)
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
	-- (the staging area's night air is still up for a moment: wait until it has put the tomb's back)
	local t0 = os.clock()
	while Lighting:GetAttribute("StagingAir") and os.clock() - t0 < 1.5 do
		task.wait()
	end
	local atmo = Lighting:FindFirstChildOfClass("Atmosphere")
	local made = false
	if not atmo then
		-- (the place has none: a temporary one for the street, removed again in tombAir)
		atmo = Instance.new("Atmosphere")
		atmo.Name = "IntroAir"
		atmo.Parent = Lighting
		made = true
	end
	savedAir = { ambient = Lighting.Ambient, outdoor = Lighting.OutdoorAmbient, atmo = atmo, made = made, fogStart = Lighting.FogStart, fogEnd = Lighting.FogEnd }
	-- (the tomb's black fog ends at 90 studs: lifted so the tower shows behind the group)
	Lighting.FogStart = 0
	Lighting.FogEnd = 100000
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
	Lighting.FogStart = savedAir.fogStart
	Lighting.FogEnd = savedAir.fogEnd
	if savedAir.made then
		savedAir.atmo:Destroy()
	elseif savedAir.atmo and savedAir.atmo.Parent then
		for k in pairs(STREET_FOG) do
			savedAir.atmo[k] = savedAir[k]
		end
	end
	savedAir = nil
end

--// THE CUTSCENE ------------------------------------------------
local active = false

-- (never waits: this place has no PlayerModule, and waiting for it left the screen
-- uncovered for 5 s at the start of the cutscene, showing the baseplate)
local function getControls()
	local ok, controls = pcall(function()
		local ps = player:FindFirstChildOfClass("PlayerScripts")
		local module = ps and ps:FindFirstChild("PlayerModule")
		return module and require(module):GetControls()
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
	UIState.set(UIState.Cutscene)

	local cam = workspace.CurrentCamera

	--// screen: black cover, jump prompt, title (the black goes up first, before anything can yield)
	local gui = Instance.new("ScreenGui")
	gui.Name = "SpinetinglerIntro"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 1000 -- above the main menu and its loading screen

	local black = Instance.new("Frame")
	black.Size = UDim2.fromScale(1, 1)
	black.BackgroundColor3 = Color3.new(0, 0, 0)
	black.BackgroundTransparency = 0
	black.BorderSizePixel = 0
	black.ZIndex = 10
	black.Parent = gui
	gui.Parent = playerGui

	local controls = getControls()
	if controls then
		controls:Disable()
	end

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

	-- the jump prompt: words on PC and controller, a big button on a phone (it is a
	-- button everywhere, so clicking it works too)
	-- (fonts and colours from ReplicatedStorage > HorrorUI)
	local HorrorUI = require(game:GetService("ReplicatedStorage"):WaitForChild("HorrorUI"))
	local prompt = Instance.new("TextButton")
	prompt.AnchorPoint = Vector2.new(0.5, 0.5)
	prompt.Position = UDim2.fromScale(0.5, 0.76)
	prompt.Size = UDim2.fromOffset(420, 70)
	prompt.BackgroundColor3 = Color3.fromRGB(12, 10, 10)
	prompt.BackgroundTransparency = 1
	prompt.Text = ""
	prompt.FontFace = HorrorUI.Fonts.title
	prompt.TextSize = 34
	prompt.TextColor3 = HorrorUI.Colors.text
	prompt.TextTransparency = 1
	prompt.AutoButtonColor = false
	prompt.Active = false
	prompt.Selectable = false
	prompt.ZIndex = 6
	prompt.Parent = gui
	local promptCorner = Instance.new("UICorner")
	promptCorner.CornerRadius = UDim.new(0, 0) -- (sharp corners, like the rest of the UI)
	promptCorner.Parent = prompt
	local promptStroke = Instance.new("UIStroke")
	promptStroke.Color = Color3.new(0, 0, 0)
	promptStroke.Thickness = 2
	promptStroke.Transparency = 1
	promptStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	promptStroke.Parent = prompt
	local hint = Instance.new("TextLabel")
	hint.AnchorPoint = Vector2.new(0.5, 0)
	hint.Position = UDim2.new(0.5, 0, 1, 4)
	hint.Size = UDim2.fromOffset(420, 20)
	hint.BackgroundTransparency = 1
	hint.FontFace = HorrorUI.Fonts.tech
	hint.TextSize = 13
	hint.TextColor3 = HorrorUI.Colors.muted
	hint.TextTransparency = 1
	hint.Text = ""
	hint.ZIndex = 6
	hint.Parent = prompt

	-- which words to show: follows whatever the player last touched
	local function inputKind()
		local last = UserInputService:GetLastInputType()
		if last == Enum.UserInputType.Touch then
			return "touch"
		elseif string.sub(last.Name, 1, 7) == "Gamepad" then
			return "pad"
		elseif last == Enum.UserInputType.Keyboard or string.sub(last.Name, 1, 5) == "Mouse" then
			return "pc"
		end
		if UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then
			return "touch"
		elseif UserInputService.GamepadEnabled and not UserInputService.KeyboardEnabled then
			return "pad"
		end
		return "pc"
	end
	local promptBg = 1 -- background see-through-ness when shown (the phone button has one)
	local function dressPrompt()
		local kind = inputKind()
		if kind == "touch" then
			prompt.Text = "TAP TO JUMP"
			prompt.Size = UDim2.fromOffset(300, 96)
			promptBg = 0.35
			hint.Text = ""
		elseif kind == "pad" then
			prompt.Text = "PRESS  A  TO JUMP"
			prompt.Size = UDim2.fromOffset(420, 70)
			promptBg = 1
			hint.Text = "(SPACE on a keyboard)"
		else
			prompt.Text = "PRESS SPACE TO JUMP"
			prompt.Size = UDim2.fromOffset(420, 70)
			promptBg = 1
			hint.Text = "(A on a controller)"
		end
	end
	dressPrompt()

	-- a line on the black screen while you wait at the bottom for the others
	local waitLabel = Instance.new("TextLabel")
	waitLabel.AnchorPoint = Vector2.new(0.5, 0.5)
	waitLabel.Position = UDim2.fromScale(0.5, 0.86)
	waitLabel.Size = UDim2.fromOffset(420, 24)
	waitLabel.BackgroundTransparency = 1
	waitLabel.FontFace = HorrorUI.Fonts.body
	waitLabel.TextSize = 18
	waitLabel.TextColor3 = HorrorUI.Colors.muted
	waitLabel.TextTransparency = 1
	waitLabel.Text = "waiting for the others to jump..."
	waitLabel.ZIndex = 12
	waitLabel.Parent = gui

	local title = Instance.new("TextLabel")
	title.AnchorPoint = Vector2.new(0.5, 0.5)
	title.Position = UDim2.fromScale(0.5, 0.42)
	title.Size = UDim2.fromScale(0.8, 0.07)
	title.BackgroundTransparency = 1
	title.FontFace = HorrorUI.Fonts.title
	title.TextScaled = true
	local again = ReplicatedStorage:GetAttribute("StagingAgain")
	title.Text = again == "lift" and TITLE_LIFT or (again and TITLE_AGAIN or TITLE)
	title.TextColor3 = HorrorUI.Colors.text
	title.TextTransparency = 1
	title.ZIndex = 12
	title.Parent = gui
	local sub = title:Clone()
	sub.Position = UDim2.fromScale(0.5, 0.49)
	sub.Size = UDim2.fromScale(0.6, 0.03)
	sub.FontFace = HorrorUI.Fonts.tech
	sub.Text = again == "lift" and SUBTITLE_LIFT or (again and SUBTITLE_AGAIN or SUBTITLE)
	sub.TextColor3 = HorrorUI.Colors.bloodBright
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
			jumpBy = ReplicatedStorage:GetAttribute("IntroJumpBy"),
			jumpUp = ReplicatedStorage:GetAttribute("IntroJumpUp") or 30,
			jumpTime = ReplicatedStorage:GetAttribute("IntroJumpTime") or 0.55,
			fallSpeed = ReplicatedStorage:GetAttribute("IntroFallSpeed") or 70,
			shotDown = ReplicatedStorage:GetAttribute("IntroShotDown") or 1.6,
			auto = ReplicatedStorage:GetAttribute("IntroAutoJump") == true,
			spot = player:GetAttribute("IntroSpot"),
		}
	end
	local function complete(i)
		return i.t0 and i.hole and i.ceiling and i.spot and i.jumpOpen and i.jumpBy
	end
	local info = read()
	local started = os.clock()
	while not complete(info) do
		if os.clock() - started > 10 or not player:GetAttribute("InIntro") then
			break
		end
		task.wait(0.05)
		info = read()
	end
	local ok = complete(info)
	local SHOT_DOWN = info.shotDown
	local JUMP_OPEN = ok and (info.jumpOpen - info.t0) or 3.2
	local hole = ok and info.hole or Vector3.zero
	local spot = ok and info.spot or Vector3.zero
	local lookAt = hole + Vector3.new(0, 2, 0)
	local outward = Vector3.new(spot.X - hole.X, 0, spot.Z - hole.Z)
	outward = outward.Magnitude > 0.1 and outward.Unit or Vector3.new(0, 0, 1)

	local jumped = false
	local jumpAt = nil -- os.clock() of the jump's start (the server's moment, not when we heard)
	local jumpedAt = nil -- the same moment on the server's clock
	local requested = false
	local requestedAt = 0
	local landing = false
	local gaveUp = false -- (never pressed jump: the server moves us down behind a black screen)
	local fadingOut = false
	local finished = false
	local camPos, camLook = nil, nil
	local shake = 0
	local savedStates = nil
	local pathConn, jumpedConn = nil, nil

	local function character()
		local char = player.Character
		return char, char and char:FindFirstChildOfClass("Humanoid"), char and char:FindFirstChild("HumanoidRootPart")
	end
	-- Keep the body facing the hole while you stand there: with camera-relative rotation
	-- (UserGameSettings.RotationType) the Humanoid turns your body to follow the camera,
	-- so as the cinematic camera circled, your body turned with it on your own screen.
	local _, startHum = character()
	if startHum then
		startHum.AutoRotate = false
	end

	local function startSounds()
		for s, v in pairs({ [rain] = rainVol, [drone] = droneVol, [holeSound] = holeVol * 0.4 }) do
			s:Play()
			tween(s, 2, { Volume = v })
		end
	end

	local function hidePrompt()
		prompt.Active = false
		tween(prompt, 0.2, { TextTransparency = 1, BackgroundTransparency = 1 })
		tween(hint, 0.2, { TextTransparency = 1 })
		tween(promptStroke, 0.2, { Transparency = 1 })
	end

	-- The jump's path, the same one the server started: from the edge, a small hop
	-- that eases into the middle of the hole, then straight down at a steady speed.
	-- Returns where the body should be t seconds into the jump, and how fast it moves.
	local g = workspace.Gravity
	local function pathAt(t)
		local T = info.jumpTime
		local flat = Vector3.new(hole.X - spot.X, 0, hole.Z - spot.Z)
		local u = math.clamp(t / T, 0, 1)
		local pos = spot + flat * (1 - (1 - u) * (1 - u))
		local vel = u < 1 and flat * (2 * (1 - u) / T) or Vector3.zero
		local up, fall = info.jumpUp, info.fallSpeed
		local tc = (up + fall) / g -- when the fall reaches top speed
		local y, vy
		if t < tc then
			y = spot.Y + up * t - 0.5 * g * t * t
			vy = up - g * t
		else
			y = spot.Y + up * tc - 0.5 * g * tc * tc - fall * (t - tc)
			vy = -fall
		end
		return Vector3.new(pos.X, y, pos.Z), Vector3.new(vel.X, vy, vel.Z)
	end

	-- the server said yes: our body is ours to move, start the jump
	local function beginJump(serverJumpTime)
		if jumped or finished or not ok then
			return
		end
		local _, hum, hrp = character()
		if not (hum and hrp) or hum.Health <= 0 then
			return
		end
		jumped = true
		jumpedAt = serverJumpTime
		jumpAt = os.clock() - math.max(serverNow() - serverJumpTime, 0)
		hidePrompt()
		-- the Humanoid must not turn the body or trip over: only the path moves it
		hum.AutoRotate = false -- (off since the start; this makes sure)
		savedStates = {}
		for _, st in ipairs({ Enum.HumanoidStateType.FallingDown, Enum.HumanoidStateType.Ragdoll }) do
			savedStates[st] = hum:GetStateEnabled(st)
			hum:SetStateEnabled(st, false)
		end
		-- (only the animation: the Humanoid's own jump has no power here, JumpPower is 0)
		hum:ChangeState(Enum.HumanoidStateType.Jumping)

		-- every physics step, keep the body on the path (before the physics runs, so
		-- nothing fights it; a correction pulls it back if it drifts or lags)
		pathConn = RunService.Stepped:Connect(function()
			local _, h, root = character()
			if not (h and root) or h.Health <= 0 then
				return
			end
			local drive = root:FindFirstChild("IntroDrive")
			if not drive then
				return -- (not arrived yet, or the server has let go)
			end
			if landing then
				if h.FloorMaterial ~= Enum.Material.Air then
					drive.Enabled = false -- on the floor: stand on it normally
				end
				return
			end
			if root.Position.Y < info.ceiling - 2 then
				-- through Room 1's ceiling: slow down and let the floor catch you (a limited
				-- push, so it can never force the body through the floor)
				landing = true
				drive.MaxForce = root.AssemblyMass * g * 3
				drive.VectorVelocity = Vector3.new(0, -LANDING_SPEED, 0)
				return
			end
			local want, vel = pathAt(serverNow() - jumpedAt)
			local fix = (want - root.Position) * PATH_CORRECTION
			if fix.Magnitude > 25 then
				fix = fix.Unit * 25
			end
			drive.VectorVelocity = vel + fix
			root.AssemblyAngularVelocity = Vector3.zero
		end)

		fallSound.TimePosition = 0
		fallSound.Volume = 0
		fallSound:Play()
		tween(fallSound, 0.8, { Volume = fallVol })
		tween(holeSound, 0.6, { Volume = holeVol })
		SoundService.AmbientReverb = Enum.ReverbType.SewerPipe
	end

	-- you pressed jump: ask the server (it checks everything and starts the jump)
	local jumpRemote = ReplicatedStorage:FindFirstChild("IntroJump")
	local function requestJump()
		if not ok or jumped or requested or gaveUp or finished then
			return
		end
		if serverNow() < info.jumpOpen then
			return
		end
		requested = true
		requestedAt = os.clock()
		hidePrompt()
		if jumpRemote then
			jumpRemote:FireServer()
		end
	end

	jumpedConn = player:GetAttributeChangedSignal("IntroJumpedAt"):Connect(function()
		local at = player:GetAttribute("IntroJumpedAt")
		if typeof(at) == "number" then
			beginJump(at)
		end
	end)

	local inputConn = UserInputService.InputBegan:Connect(function(input)
		if UserInputService:GetFocusedTextBox() then
			return -- (typing in the chat)
		end
		if input.KeyCode == Enum.KeyCode.Space or input.KeyCode == Enum.KeyCode.ButtonA then
			requestJump()
		end
	end)
	local typeConn = UserInputService.LastInputTypeChanged:Connect(function()
		if not requested and not jumped then
			dressPrompt()
			if prompt.Active then
				prompt.BackgroundTransparency = promptBg
			end
		end
	end)
	prompt.Activated:Connect(requestJump)

	--// one frame of the camera
	local promptShown = false
	local function shotAt(t, dt)
		local char, hum, hrp = character()
		local myPos = hrp and hrp.Position or spot
		local pos, look, fov

		if jumped and hrp then
			-- FOLLOW: over the edge with you, then down the shaft above your head
			local since = os.clock() - jumpAt
			-- (5 studs out: the street is narrow, further would put the camera in a building)
			local behind = myPos + outward * 5 + Vector3.new(0, 4.5, 0)
			local above = Vector3.new(hole.X, math.max(myPos.Y + 9, hole.Y - 60), hole.Z) + outward * 1.2
			local a = smooth((since - 0.15) / 0.7)
			pos = behind:Lerp(above, a)
			if myPos.Y < hole.Y - 4 then
				pos = Vector3.new(pos.X, math.min(pos.Y, myPos.Y + 9), pos.Z)
			end
			look = myPos - Vector3.new(0, 2 + a * 8, 0)
			fov = FIELD_OF_VIEW + 12 * a
			shake = 0.12 * a
		elseif t < SHOT_DOWN then
			-- CRANE: down the street (the tower far behind the group) onto the ring round the hole
			local a = smooth(t / SHOT_DOWN)
			local from = hole + Vector3.new(4, 17, 30)
			local to = hole + Vector3.new(2, 9, 17)
			pos = from:Lerp(to, a)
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
			pos = myPos + outward * 5 + Vector3.new(0, 4.5, 0) + outward:Cross(Vector3.yAxis) * 1.8
			look = lookAt - Vector3.new(0, 3, 0)
			fov = 64
			local showIt = not requested and not gaveUp and not info.auto
			if requested and os.clock() - requestedAt > REQUEST_RETRY then
				requested = false -- (the server didn't take it, e.g. pressed a moment too early: ask again)
				showIt = true
				promptShown = false
			end
			if showIt and not promptShown then
				promptShown = true
				dressPrompt()
				prompt.Active = true
				tween(prompt, 0.4, { TextTransparency = 0, BackgroundTransparency = promptBg })
				tween(hint, 0.4, { TextTransparency = 0.2 })
				tween(promptStroke, 0.4, { Transparency = 0 })
				tween(holeSound, 1, { Volume = holeVol * 0.8 })
			end
			if showIt and promptShown and t > JUMP_OPEN + 0.5 then
				-- a slow pulse so it is hard to miss
				prompt.TextTransparency = 0.25 - 0.25 * math.cos(os.clock() * 3)
			end
			-- never pressed it (gone AFK): black screen, the server moves you down without a jump
			if not gaveUp and serverNow() >= info.jumpBy then
				gaveUp = true
				hidePrompt()
				tween(black, 0.6, { BackgroundTransparency = 0 }).Completed:Connect(tombAir)
				for _, s in ipairs({ rain, drone, holeSound }) do
					tween(s, 0.6, { Volume = 0 })
				end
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

		-- (the body itself is moved by the physics step in beginJump, not here)
		if jumped and hrp and hum and hum.Health > 0 then
			if not fadingOut and myPos.Y < info.ceiling + FADE_ABOVE_CEILING then
				fadingOut = true
				tween(black, 0.35, { BackgroundTransparency = 0 }).Completed:Connect(function()
					tombAir()
					if not finished then
						tween(waitLabel, 1, { TextTransparency = 0.2 })
					end
				end)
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
		typeConn:Disconnect()
		jumpedConn:Disconnect()
		if pathConn then
			pathConn:Disconnect()
			pathConn = nil
		end
		pcall(function()
			RunService:UnbindFromRenderStep("SpinetinglerIntro")
		end)
		SoundService.AmbientReverb = oldReverb

		local char, hum = character()
		-- the Humanoid back to normal (the server also gives back turning and legs)
		if hum then
			hum.AutoRotate = true
			for st, was in pairs(savedStates or {}) do
				hum:SetStateEnabled(st, was)
			end
		end
		tween(waitLabel, 0.4, { TextTransparency = 1 })
		if handBack and hum and hum.Health > 0 then
			UIState.set(UIState.Transition)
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
			-- open your eyes in the dark (short: everyone is down, the game starts now)
			for _, b in ipairs(bars) do
				tween(b, REVEAL_TIME + 0.4, { Size = UDim2.fromScale(1, 0) })
			end
			tween(title, 0.5, { TextTransparency = 0.05 })
			tween(sub, 0.5, { TextTransparency = 0.15 })
			task.wait(0.5)
			tween(black, REVEAL_TIME, { BackgroundTransparency = 1 }, Enum.EasingStyle.Sine)
			tween(cc, REVEAL_TIME + 0.3, { Saturation = 0, Contrast = 0, Brightness = 0, TintColor = Color3.new(1, 1, 1) })
			tween(dof, REVEAL_TIME + 0.3, { FarIntensity = 0, NearIntensity = 0 })
			task.wait(REVEAL_TIME)
			UIState.set(UIState.InGame) -- the black has lifted: the HUD fades in now
			tween(title, 1.2, { TextTransparency = 1 })
			tween(sub, 1.2, { TextTransparency = 1 })
			task.wait(1.3)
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
				tween(black, 0.8, { BackgroundTransparency = 1 }, Enum.EasingStyle.Sine)
				for _, b in ipairs(bars) do
					tween(b, 1.2, { Size = UDim2.fromScale(1, 0.1) })
				end
			end
			shotAt(math.max(t, 0), math.min(dt, 0.1))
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
	-- (InIntro is also on while the player is in the Paris staging area: the cutscene waits for that to end)
	if player:GetAttribute("InIntro") and not player:GetAttribute("InStaging") and not active then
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
					hum.AutoRotate = true
					hum:SetStateEnabled(Enum.HumanoidStateType.FallingDown, true)
					hum:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, true)
				end
				local controls = getControls()
				if controls then
					controls:Enable()
				end
				if hum and hum.Health > 0 then
					UIState.set(UIState.InGame)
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
player:GetAttributeChangedSignal("InStaging"):Connect(onFlag)
onFlag()
