--[[
	SPINETINGLER - Spectate
	------------------------------------------------------------
	SETUP:
	Insert a LocalScript into StarterPlayer > StarterPlayerScripts and paste
	this in. It needs SpinetinglerSession (Script in ServerScriptService) and
	the updated HorrorDeathScreen.

	WHEN YOU DIE:
	- After the death jumpscare you watch a player who is still alive, from
	  behind and slightly above.
	- LEFT / RIGHT arrows (or A / D, or Q / E, or the on-screen arrows)
	  switch between the living players.
	- Hold the RIGHT MOUSE BUTTON and move the mouse to look around, scroll to
	  zoom in and out. Otherwise the camera swings in behind them by itself.
	- The MAIN MENU button (top right) sends you to the main menu game.
	- In Layer 2 the same happens to whoever goes down the well first: they watch the others until
	  everyone alive is in it (the server's DeepWaiting attribute), then all go on together.
	- When everyone is dead a countdown appears and everybody is sent to the
	  menu automatically.
]]

local RunService = game:GetService("RunService")
if not RunService:IsClient() then
	warn("[Spectate] This must be a LocalScript in StarterPlayerScripts.")
	return
end

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

--// CONFIG ------------------------------------------------------
local MENU_BUTTON_TEXT = "MAIN MENU"

local CAM_DISTANCE = 11 -- studs behind the player you are watching
local MIN_DISTANCE = 5
local MAX_DISTANCE = 26
local CAM_HEIGHT = 1.2 -- studs above their head the camera looks at
local FOLLOW_SMOOTHING = 9 -- higher = tighter follow
local AUTO_ALIGN = 1.3 -- how quickly the view swings in behind them (0 = never)
local MOUSE_SENSITIVITY = 0.005
local FIELD_OF_VIEW = 70

-- The tomb is pitch black and other players' flashlights are not visible to you,
-- so a faint cold light follows the spectator camera.
local SPECTATE_LIGHT = true
local LIGHT_BRIGHTNESS = 1.1
local LIGHT_RANGE = 45

local SWITCH_KEYS = {
	[Enum.KeyCode.Right] = 1,
	[Enum.KeyCode.D] = 1,
	[Enum.KeyCode.E] = 1,
	[Enum.KeyCode.Left] = -1,
	[Enum.KeyCode.A] = -1,
	[Enum.KeyCode.Q] = -1,
	-- controller
	[Enum.KeyCode.DPadRight] = 1,
	[Enum.KeyCode.ButtonR1] = 1,
	[Enum.KeyCode.DPadLeft] = -1,
	[Enum.KeyCode.ButtonL1] = -1,
}
local MENU_PAD = Enum.KeyCode.ButtonX -- controller: back to the main menu
local STICK_SPEED = 2.6 -- controller: how fast the right stick turns the view (radians per second)
local STICK_DEADZONE = 0.2

local SCARE_WAIT = 8 -- max seconds to wait for the death jumpscare to finish
--// END CONFIG --------------------------------------------------

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

-- (the look comes from ReplicatedStorage > HorrorUI, like every other screen)
local HorrorUI = require(game:GetService("ReplicatedStorage"):WaitForChild("HorrorUI"))
local COLORS = {
	bg = HorrorUI.Colors.panel,
	text = HorrorUI.Colors.text,
	dim = HorrorUI.Colors.charcoalLight,
	blood = HorrorUI.Colors.blood,
	bloodBright = HorrorUI.Colors.bloodBright,
}

local function damp(current, target, rate, dt)
	return current + (target - current) * (1 - math.exp(-rate * dt))
end

local function tween(obj, time, props)
	TweenService:Create(obj, TweenInfo.new(time, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), props):Play()
end

--// UI ----------------------------------------------------------
local old = playerGui:FindFirstChild("SpinetinglerSpectateUI")
if old then
	old:Destroy()
end

local gui = Instance.new("ScreenGui")
gui.Name = "SpinetinglerSpectateUI"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 900
gui.Enabled = false
gui.Parent = playerGui

local function styleButton(btn, stroke)
	btn.MouseEnter:Connect(function()
		tween(btn, 0.15, { TextColor3 = COLORS.bloodBright, BackgroundTransparency = 0.25 })
		tween(stroke, 0.15, { Color = COLORS.bloodBright })
	end)
	btn.MouseLeave:Connect(function()
		tween(btn, 0.2, { TextColor3 = COLORS.text, BackgroundTransparency = 0.45 })
		tween(stroke, 0.2, { Color = COLORS.dim })
	end)
end

local function makeButton(text, size, pos, anchor)
	local btn = Instance.new("TextButton")
	btn.AnchorPoint = anchor
	btn.Position = pos
	btn.Size = size
	btn.BackgroundColor3 = COLORS.bg
	btn.BackgroundTransparency = 0.45
	btn.AutoButtonColor = false
	btn.Text = text
	btn.Font = Enum.Font.Gotham
	btn.TextSize = 18
	btn.TextColor3 = COLORS.text
	btn.Parent = gui
	local stroke = Instance.new("UIStroke")
	stroke.Color = COLORS.dim
	stroke.Thickness = 1.5
	stroke.Parent = btn
	styleButton(btn, stroke)
	return btn, stroke
end

-- Main menu button (top right)
local menuBtn = makeButton(MENU_BUTTON_TEXT, UDim2.fromOffset(170, 42), UDim2.new(1, -20, 0, 20), Vector2.new(1, 0))

-- Switch bar (bottom centre)
local prevBtn = makeButton("<", UDim2.fromOffset(46, 46), UDim2.new(0.5, -150, 1, -70), Vector2.new(0.5, 0.5))
local nextBtn = makeButton(">", UDim2.fromOffset(46, 46), UDim2.new(0.5, 150, 1, -70), Vector2.new(0.5, 0.5))
prevBtn.TextSize = 24
nextBtn.TextSize = 24

local spectatingLabel = Instance.new("TextLabel")
spectatingLabel.AnchorPoint = Vector2.new(0.5, 0.5)
spectatingLabel.Position = UDim2.new(0.5, 0, 1, -90)
spectatingLabel.Size = UDim2.fromOffset(240, 18)
spectatingLabel.BackgroundTransparency = 1
spectatingLabel.Text = "SPECTATING"
spectatingLabel.Font = Enum.Font.Gotham
spectatingLabel.TextSize = 13
spectatingLabel.TextColor3 = COLORS.dim
spectatingLabel.Parent = gui

local nameLabel = Instance.new("TextLabel")
nameLabel.AnchorPoint = Vector2.new(0.5, 0.5)
nameLabel.Position = UDim2.new(0.5, 0, 1, -68)
nameLabel.Size = UDim2.fromOffset(240, 30)
nameLabel.BackgroundTransparency = 1
nameLabel.Text = ""
nameLabel.Font = Enum.Font.GothamBold
nameLabel.TextSize = 24
nameLabel.TextColor3 = COLORS.text
nameLabel.Parent = gui
local nameStroke = Instance.new("UIStroke")
nameStroke.Color = Color3.new(0, 0, 0)
nameStroke.Thickness = 2
nameStroke.Parent = nameLabel

local hintLabel = Instance.new("TextLabel")
hintLabel.AnchorPoint = Vector2.new(0.5, 0.5)
hintLabel.Position = UDim2.new(0.5, 0, 1, -30)
hintLabel.Size = UDim2.fromOffset(520, 18)
hintLabel.BackgroundTransparency = 1
hintLabel.Text = "Left / Right to switch   -   hold right mouse to look   -   scroll to zoom"
hintLabel.Font = Enum.Font.Gotham
hintLabel.TextSize = 13
hintLabel.TextColor3 = COLORS.dim
hintLabel.TextTransparency = 0.3
hintLabel.Parent = gui

-- Big message (everyone dead / nobody left to watch)
local bigLabel = Instance.new("TextLabel")
bigLabel.AnchorPoint = Vector2.new(0.5, 0.5)
bigLabel.Position = UDim2.fromScale(0.5, 0.2)
bigLabel.Size = UDim2.fromScale(0.8, 0.07)
bigLabel.BackgroundTransparency = 1
bigLabel.Text = ""
bigLabel.Font = Enum.Font.GothamBlack
bigLabel.TextScaled = true
bigLabel.TextColor3 = COLORS.blood
bigLabel.Visible = false
bigLabel.Parent = gui
local bigStroke = Instance.new("UIStroke")
bigStroke.Color = Color3.new(0, 0, 0)
bigStroke.Thickness = 3
bigStroke.Parent = bigLabel

local subLabel = Instance.new("TextLabel")
subLabel.AnchorPoint = Vector2.new(0.5, 0.5)
subLabel.Position = UDim2.fromScale(0.5, 0.26)
subLabel.Size = UDim2.fromScale(0.6, 0.035)
subLabel.BackgroundTransparency = 1
subLabel.Text = ""
subLabel.Font = Enum.Font.Gotham
subLabel.TextScaled = true
subLabel.TextColor3 = COLORS.text
subLabel.Visible = false
subLabel.Parent = gui

-- the horror UI style: sharp buttons with thin borders, condensed / typewriter / technical type
for _, b in ipairs({ menuBtn, prevBtn, nextBtn }) do
	b.FontFace = HorrorUI.Fonts.button
	local s = b:FindFirstChildOfClass("UIStroke")
	s.Thickness = 1
	s.LineJoinMode = Enum.LineJoinMode.Miter
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	HorrorUI.texture(b, "scratches", 0.6)
end
menuBtn.TextSize = 20
spectatingLabel.FontFace = HorrorUI.Fonts.tech
spectatingLabel.TextColor3 = HorrorUI.Colors.bloodBright
spectatingLabel.Text = "// SPECTATING"
spectatingLabel.TextSize = 12
nameLabel.FontFace = HorrorUI.Fonts.heading
nameLabel.TextSize = 28
nameStroke.Thickness = 1.5
hintLabel.FontFace = HorrorUI.Fonts.tech
hintLabel.TextSize = 12
hintLabel.TextColor3 = HorrorUI.Colors.muted
bigLabel.FontFace = HorrorUI.Fonts.title
bigLabel.TextColor3 = HorrorUI.Colors.bloodBright
bigStroke.Thickness = 1.5
subLabel.FontFace = HorrorUI.Fonts.body
subLabel.TextColor3 = HorrorUI.Colors.text

--// STATE -------------------------------------------------------
local spectating = false
local target = nil
local yaw, pitch, dist = 0, -0.22, CAM_DISTANCE
local lastFocus = nil
local lightPart = nil
local menuClickedAt = 0
local padLook = Vector2.zero -- the right stick (controller look-around)
local touchLookAt = -99 -- when a finger last dragged the view (phones)

local function updateHint()
	if UserInputService.PreferredInput == Enum.PreferredInput.Gamepad then
		hintLabel.Text = "D-pad / LB RB to switch   -   right stick to look   -   [X] main menu"
	elseif UserInputService.PreferredInput == Enum.PreferredInput.Touch then
		hintLabel.Text = "Tap the arrows to switch   -   drag to look"
	else
		hintLabel.Text = "Left / Right to switch   -   hold right mouse to look   -   scroll to zoom"
	end
end
updateHint()
UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(updateHint)

-- Still in the run? The server's "Alive" attribute (SpinetinglerSession) decides, not the body:
-- a downed player has 0 health but is still alive, and a body far away may not be loaded on this
-- screen at all. Players who rode the lift out are done, so they aren't watched.
local function isAlive(plr)
	if plr:GetAttribute("Alive") ~= true or plr:GetAttribute("Extracted") or plr:GetAttribute("DeepWaiting") then
		return false
	end
	local char = plr.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	-- (a body that really died here counts at once, before the attribute arrives)
	return not (hum and hum.Health <= 0 and not char:GetAttribute("Downed") and char:GetAttribute("AllowDeath"))
end

-- tells the server who we watch, so it loads the map around them for us
local spectateRemote = nil
local function tellServer(plr)
	task.spawn(function()
		spectateRemote = spectateRemote or ReplicatedStorage:WaitForChild("SpectateTarget", 10)
		if spectateRemote then
			spectateRemote:FireServer(plr)
		end
	end)
end

local function aliveOthers()
	local list = {}
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= player and isAlive(plr) then
			table.insert(list, plr)
		end
	end
	table.sort(list, function(a, b)
		return a.UserId < b.UserId
	end)
	return list
end

local function behindYaw(plr)
	local hrp = plr.Character and plr.Character:FindFirstChild("HumanoidRootPart")
	if not hrp then
		return yaw
	end
	local look = hrp.CFrame.LookVector
	return math.atan2(-look.X, -look.Z)
end

local function setTarget(plr)
	if spectating and plr ~= target then
		tellServer(plr)
	end
	target = plr
	if plr then
		nameLabel.Text = plr.DisplayName
		yaw = behindYaw(plr)
		pitch = -0.22
	else
		nameLabel.Text = "-"
	end
	local many = #aliveOthers() > 1
	prevBtn.Visible = many
	nextBtn.Visible = many
end

local function switchTarget(step)
	local list = aliveOthers()
	if #list == 0 then
		setTarget(nil)
		return
	end
	local index = 0
	for i, plr in ipairs(list) do
		if plr == target then
			index = i
			break
		end
	end
	local nextIndex = ((index - 1 + step) % #list) + 1
	if index == 0 then
		nextIndex = 1
	end
	setTarget(list[nextIndex])
	lastFocus = nil -- cut straight to the new player
end

--// START / STOP ------------------------------------------------
local function makeLight()
	if not SPECTATE_LIGHT or lightPart then
		return
	end
	lightPart = Instance.new("Part")
	lightPart.Name = "SpectateLight"
	lightPart.Size = Vector3.new(0.2, 0.2, 0.2)
	lightPart.Transparency = 1
	lightPart.Anchored = true
	lightPart.CanCollide = false
	lightPart.CanQuery = false
	lightPart.CanTouch = false
	lightPart.Parent = workspace
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(185, 195, 230)
	light.Brightness = LIGHT_BRIGHTNESS
	light.Range = LIGHT_RANGE
	light.Shadows = false
	light.Parent = lightPart
end

local function startSpectating()
	if spectating then
		return
	end
	spectating = true
	player:SetAttribute("Spectating", true)
	gui.Enabled = true
	local cam = workspace.CurrentCamera
	cam.CameraType = Enum.CameraType.Scriptable
	cam.FieldOfView = FIELD_OF_VIEW
	dist = CAM_DISTANCE
	lastFocus = nil
	makeLight()
	switchTarget(1)
end

local function stopSpectating()
	if not spectating then
		return
	end
	spectating = false
	padLook = Vector2.zero
	player:SetAttribute("Spectating", nil)
	gui.Enabled = false
	target = nil
	lastFocus = nil
	if lightPart then
		lightPart:Destroy()
		lightPart = nil
	end
	local cam = workspace.CurrentCamera
	cam.CameraType = Enum.CameraType.Custom
	cam.FieldOfView = 75
	-- the new body's Humanoid may not exist yet, so wait for it (else the camera stays on the old body)
	local char = player.Character
	local hum = char and (char:FindFirstChildOfClass("Humanoid") or char:WaitForChild("Humanoid", 5))
	if hum then
		cam.CameraSubject = hum
	end
	menuBtn.Text = MENU_BUTTON_TEXT
end

--// CAMERA ------------------------------------------------------
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.RespectCanCollide = true

pcall(function()
	RunService:UnbindFromRenderStep("SpinetinglerSpectate")
end)
RunService:BindToRenderStep("SpinetinglerSpectate", Enum.RenderPriority.Camera.Value + 5, function(dt)
	if not spectating then
		return
	end
	dt = math.min(dt, 0.05)
	local cam = workspace.CurrentCamera
	cam.CameraType = Enum.CameraType.Scriptable
	UserInputService.MouseBehavior = Enum.MouseBehavior.Default

	-- if the player we are watching dies or leaves, move on
	if target and not isAlive(target) then
		switchTarget(1)
	elseif not target and #aliveOthers() > 0 then
		switchTarget(1)
	end

	local char = target and target.Character
	local head = char and (char:FindFirstChild("Head") or char:FindFirstChild("HumanoidRootPart"))
	if head then
		local focus = head.Position + Vector3.new(0, CAM_HEIGHT, 0)
		if lastFocus then
			lastFocus = lastFocus:Lerp(focus, 1 - math.exp(-FOLLOW_SMOOTHING * dt))
		else
			lastFocus = focus
		end

		-- the right stick looks around
		local stickOn = padLook.Magnitude > STICK_DEADZONE
		if stickOn then
			yaw -= padLook.X * STICK_SPEED * dt
			pitch = math.clamp(pitch + padLook.Y * STICK_SPEED * 0.6 * dt, -1.3, 0.7)
		end

		-- swing in behind them unless the player is looking around
		if AUTO_ALIGN > 0 and not stickOn and os.clock() - touchLookAt > 1.5 and not UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2) then
			local diff = ((behindYaw(target) - yaw + math.pi) % (math.pi * 2)) - math.pi
			yaw += diff * (1 - math.exp(-AUTO_ALIGN * dt))
		end
	end

	if lastFocus then
		local rot = CFrame.Angles(0, yaw, 0) * CFrame.Angles(pitch, 0, 0)
		local desired = lastFocus + rot:VectorToWorldSpace(Vector3.new(0, 0, dist))

		local ignore = {}
		if char then
			table.insert(ignore, char)
		end
		if player.Character then
			table.insert(ignore, player.Character)
		end
		if lightPart then
			table.insert(ignore, lightPart)
		end
		rayParams.FilterDescendantsInstances = ignore
		local toCam = desired - lastFocus
		local hit = workspace:Raycast(lastFocus, toCam, rayParams)
		if hit then
			desired = hit.Position - toCam.Unit * 0.8
		end

		cam.CFrame = CFrame.lookAt(desired, lastFocus)
		if lightPart then
			lightPart.CFrame = CFrame.new(desired)
		end
	end
end)

--// INPUT -------------------------------------------------------
UserInputService.InputBegan:Connect(function(input, processed)
	if processed or not spectating then
		return
	end
	local step = SWITCH_KEYS[input.KeyCode]
	if step then
		switchTarget(step)
	end
end)

UserInputService.InputChanged:Connect(function(input, processed)
	if not spectating then
		return
	end
	if input.UserInputType == Enum.UserInputType.MouseMovement then
		if UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2) then
			yaw -= input.Delta.X * MOUSE_SENSITIVITY
			pitch = math.clamp(pitch - input.Delta.Y * MOUSE_SENSITIVITY, -1.3, 0.7)
		end
	elseif input.UserInputType == Enum.UserInputType.Touch and not processed then
		-- (phones: drag a finger anywhere off the buttons to look around)
		touchLookAt = os.clock()
		yaw -= input.Delta.X * MOUSE_SENSITIVITY * 1.4
		pitch = math.clamp(pitch - input.Delta.Y * MOUSE_SENSITIVITY * 1.4, -1.3, 0.7)
	elseif input.KeyCode == Enum.KeyCode.Thumbstick2 then
		padLook = Vector2.new(input.Position.X, input.Position.Y)
	elseif input.UserInputType == Enum.UserInputType.MouseWheel and not processed then
		dist = math.clamp(dist - input.Position.Z * 1.5, MIN_DISTANCE, MAX_DISTANCE)
	end
end)

prevBtn.MouseButton1Click:Connect(function()
	switchTarget(-1)
end)
nextBtn.MouseButton1Click:Connect(function()
	switchTarget(1)
end)

local function goToMenu()
	if os.clock() - menuClickedAt < 3 or player:GetAttribute("RunOver") then
		return
	end
	menuClickedAt = os.clock()
	menuBtn.Text = "RETURNING..."
	task.spawn(function()
		local remote = ReplicatedStorage:WaitForChild("ReturnToMenu", 10)
		if remote then
			remote:FireServer()
		end
	end)
	task.delay(8, function()
		if spectating then
			menuBtn.Text = MENU_BUTTON_TEXT
		end
	end)
end
menuBtn.MouseButton1Click:Connect(goToMenu)
UserInputService.InputBegan:Connect(function(input)
	if spectating and input.KeyCode == MENU_PAD then
		goToMenu()
	end
end)

--// EVERYONE DEAD MESSAGE ---------------------------------------
local function refreshMessage()
	local remaining = ReplicatedStorage:GetAttribute("AllDeadCountdown")
	local results = ReplicatedStorage:GetAttribute("DiveResult") ~= nil
	if results then
		-- (the run is over: SpinetinglerDiveReport covers the screen with the results. Only MAIN MENU stays.)
		for _, g in ipairs({ spectatingLabel, nameLabel, hintLabel, prevBtn, nextBtn }) do
			g.Visible = false
		end
	end
	if player:GetAttribute("RunOver") then
		-- (SpinetinglerSession: there was no menu game to send you to, e.g. in Studio)
		bigLabel.Text = "RUN OVER"
		bigLabel.Visible = not results
		subLabel.Text = "No main menu to return to here. Stop the test to play again."
		subLabel.Visible = not results
		menuBtn.Text = "RUN OVER"
	elseif results then
		bigLabel.Visible = false
		subLabel.Visible = false
	elseif remaining ~= nil then
		bigLabel.Text = "EVERYONE IS DEAD"
		bigLabel.Visible = true
		subLabel.Text = "Back to headquarters in " .. tostring(remaining) .. "..."
		subLabel.Visible = true
	elseif spectating and player:GetAttribute("DeepWaiting") then
		local here, down = 0, 0
		for _, plr in ipairs(Players:GetPlayers()) do
			if plr:GetAttribute("Alive") and plr:GetAttribute("Biome") == "Catacombs" then
				here += 1
				down += plr:GetAttribute("DeepWaiting") and 1 or 0
			end
		end
		bigLabel.Text = "WAITING FOR THE OTHERS"
		bigLabel.Visible = true
		subLabel.Text = down .. " of " .. here .. " in the well"
		subLabel.Visible = true
	elseif spectating and #aliveOthers() == 0 then
		bigLabel.Text = "NO ONE LEFT TO WATCH"
		bigLabel.Visible = true
		subLabel.Visible = false
	else
		bigLabel.Visible = false
		subLabel.Visible = false
	end
end

ReplicatedStorage:GetAttributeChangedSignal("AllDeadCountdown"):Connect(refreshMessage)
player:GetAttributeChangedSignal("RunOver"):Connect(refreshMessage)
task.spawn(function()
	while true do
		task.wait(0.5)
		refreshMessage()
	end
end)

--// DEATH / RESPAWN ---------------------------------------------
local function onCharacter(char)
	-- a new character means we are back in the game
	stopSpectating()
	player:SetAttribute("ScareFinished", nil)

	local hum = char:WaitForChild("Humanoid", 10)
	if not hum then
		return
	end
	hum.Died:Connect(function()
		player:SetAttribute("ScareFinished", nil)
		task.spawn(function()
			-- let the jumpscare play first (HorrorDeathScreen sets this when it is done)
			local waited = 0
			while not player:GetAttribute("ScareFinished") and waited < SCARE_WAIT do
				waited += task.wait(0.1)
			end
			if player.Character == char then
				startSpectating()
			end
		end)
	end)
end

player.CharacterAdded:Connect(onCharacter)
if player.Character then
	task.spawn(onCharacter, player.Character)
end

-- rode the lift home (ElevatorService: Extracted): the run is over for you (the results cover the screen)
player:GetAttributeChangedSignal("Extracted"):Connect(function()
	if player:GetAttribute("Extracted") then
		task.delay(2.4, function() -- (after the choice)
			local UIState = require(ReplicatedStorage:WaitForChild("UIState"))
			UIState.set("Dead") -- (no gameplay HUD while you watch)
			startSpectating()
		end)
	end
end)

-- down Layer 2's well before the others (DeepCatacombs): watch them until everybody's in
player:GetAttributeChangedSignal("DeepWaiting"):Connect(function()
	local UIState = require(ReplicatedStorage:WaitForChild("UIState"))
	if player:GetAttribute("DeepWaiting") then
		UIState.set("Dead") -- (no gameplay HUD while you watch)
		startSpectating()
	else
		task.wait(0.6) -- (DeepClient has the screen dark by then)
		stopSpectating()
		if not player:GetAttribute("InStaging") then -- (already up in the headquarters: StagingClient's)
			UIState.set("InGame")
		end
	end
end)

-- your own revive marker is for your teammates, not for you
workspace.ChildAdded:Connect(function(c)
	if c.Name == "Revive_" .. player.Name then
		task.defer(function()
			c:Destroy()
		end)
	end
end)
