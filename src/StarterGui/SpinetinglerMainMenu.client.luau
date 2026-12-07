--[[
	SPINETINGLER - Main Menu
	------------------------------------------------------------
	SETUP:
	1. In Roblox Studio, insert a LocalScript into StarterGui.
	2. Paste this entire file into it.
	3. (Optional) Add a Part named "MenuCamera" to Workspace and point it
	   at a creepy scene. The menu will use it as the background shot.
	4. Press Play to test.

	Everything (buttons, credits, effects) is created by this script.
]]

--// CONFIG ------------------------------------------------------
local GAME_TITLE = "SPINETINGLER"
local TAGLINE = "You're being watched."

local CREDITS = {
	{ role = "Created By", name = "Rufus" },
	{ role = "Scripting", name = "Rufus" },
	{ role = "Building", name = "Rufus" },
	{ role = "Sound & Music", name = "Rufus" },
	{ role = "Special Thanks", name = "Claude" },
}

local COLORS = {
	bg = Color3.fromRGB(5, 5, 7),
	text = Color3.fromRGB(205, 200, 195),
	dim = Color3.fromRGB(110, 105, 100),
	blood = Color3.fromRGB(150, 12, 12),
	bloodBright = Color3.fromRGB(220, 25, 25),
	button = Color3.fromRGB(14, 12, 12),
}

local FONT_TITLE = Enum.Font.GothamBlack
local FONT_BODY = Enum.Font.Gotham

-- Optional sounds: paste an "rbxassetid://..." id between the quotes.
local HOVER_SOUND_ID = "rbxassetid://111612005166196"
local CLICK_SOUND_ID = "rbxassetid://88417291126033"
local MUSIC_ID = "rbxassetid://9038335294"

-- Runs when the player presses Play (after the fade to black).
local function onGameStart()
	-- Tells the server the game has started (the brute's timers wait for this)
	task.spawn(function()
		local remote = game:GetService("ReplicatedStorage"):WaitForChild("GameStarted", 10)
		if remote then
			remote:FireServer()
		end
	end)
	-- Put your own start logic here: teleport, spawn, begin intro, etc.
end
--// END CONFIG --------------------------------------------------

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local Lighting = game:GetService("Lighting")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local camera = workspace.CurrentCamera

local function tween(obj, time, props, style, dir)
	local t = TweenService:Create(
		obj,
		TweenInfo.new(time, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out),
		props
	)
	t:Play()
	return t
end

-- A revive respawns the body (SpinetinglerRevive sets ReviveAt first, then LoadCharacter), and
-- this script is copied in again on every spawn. A revived player is mid-run: no menu, or it
-- would take the camera and cover the screen, so they couldn't see themselves.
if typeof(player:GetAttribute("ReviveAt")) == "Vector3" then
	camera.CameraType = Enum.CameraType.Custom
	pcall(function()
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.All, true)
		-- the custom HUD replaces these two
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Health, false)
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
	end)
	return
end

--// Scene setup: freeze controls, hide core UI, blur, scriptable camera
pcall(function()
	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.All, false)
end)

-- Freeze movement without blocking the menu if PlayerModule is slow or missing
local controls
task.spawn(function()
	local ok, result = pcall(function()
		local module = player:WaitForChild("PlayerScripts", 10):WaitForChild("PlayerModule", 10)
		return require(module):GetControls()
	end)
	if ok and result then
		controls = result
		controls:Disable()
	end
end)

local blur = Instance.new("BlurEffect")
blur.Size = 0
blur.Parent = Lighting
tween(blur, 2, { Size = 10 })

camera.CameraType = Enum.CameraType.Scriptable
local menuCamPart = workspace:FindFirstChild("MenuCamera")
local baseCFrame = menuCamPart and menuCamPart.CFrame or camera.CFrame

local swayConn = RunService.RenderStepped:Connect(function()
	local t = os.clock()
	local sway = CFrame.Angles(math.sin(t * 0.35) * 0.012, math.cos(t * 0.27) * 0.016, math.sin(t * 0.2) * 0.004)
	camera.CFrame = baseCFrame * sway
end)

--// GUI
local gui = Instance.new("ScreenGui")
gui.Name = "SpinetinglerMenu"
gui.IgnoreGuiInset = true
gui.ResetOnSpawn = false
gui.DisplayOrder = 100
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = playerGui

-- Dark backdrop (semi-transparent so a MenuCamera scene shows through)
local backdrop = Instance.new("Frame")
backdrop.Size = UDim2.fromScale(1, 1)
backdrop.BackgroundColor3 = COLORS.bg
backdrop.BackgroundTransparency = menuCamPart and 0.35 or 0.05
backdrop.BorderSizePixel = 0
backdrop.ZIndex = 1
backdrop.Parent = gui

-- Vignette: dark gradient edges
local function vignetteStrip(anchor, pos, size, rotation)
	local f = Instance.new("Frame")
	f.AnchorPoint = anchor
	f.Position = pos
	f.Size = size
	f.BackgroundColor3 = Color3.new(0, 0, 0)
	f.BorderSizePixel = 0
	f.ZIndex = 2
	local g = Instance.new("UIGradient")
	g.Rotation = rotation
	g.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(1, 1),
	})
	g.Parent = f
	f.Parent = gui
end
vignetteStrip(Vector2.new(0, 0), UDim2.fromScale(0, 0), UDim2.fromScale(1, 0.3), 90) -- top
vignetteStrip(Vector2.new(0, 1), UDim2.fromScale(0, 1), UDim2.fromScale(1, 0.3), -90) -- bottom
vignetteStrip(Vector2.new(0, 0), UDim2.fromScale(0, 0), UDim2.fromScale(0.25, 1), 0) -- left
vignetteStrip(Vector2.new(1, 0), UDim2.fromScale(1, 0), UDim2.fromScale(0.25, 1), 180) -- right

-- Main menu container
local menu = Instance.new("Frame")
menu.Name = "Menu"
menu.Size = UDim2.fromScale(1, 1)
menu.BackgroundTransparency = 1
menu.ZIndex = 5
menu.Parent = gui

-- Title
local title = Instance.new("TextLabel")
title.Name = "Title"
title.AnchorPoint = Vector2.new(0.5, 0.5)
title.Position = UDim2.fromScale(0.5, 0.25)
title.Size = UDim2.fromScale(0.9, 0.2)
title.BackgroundTransparency = 1
title.Text = GAME_TITLE
title.Font = FONT_TITLE
title.TextScaled = true
title.TextColor3 = COLORS.blood
title.TextTransparency = 1
title.ZIndex = 6
title.Parent = menu

local titleConstraint = Instance.new("UITextSizeConstraint")
titleConstraint.MaxTextSize = 120
titleConstraint.Parent = title

local titleStroke = Instance.new("UIStroke")
titleStroke.Color = Color3.new(0, 0, 0)
titleStroke.Thickness = 3
titleStroke.Transparency = 1
titleStroke.Parent = title

local tagline = Instance.new("TextLabel")
tagline.AnchorPoint = Vector2.new(0.5, 0.5)
tagline.Position = UDim2.fromScale(0.5, 0.38)
tagline.Size = UDim2.fromScale(0.6, 0.04)
tagline.BackgroundTransparency = 1
tagline.Text = TAGLINE
tagline.Font = FONT_BODY
tagline.TextScaled = true
tagline.TextColor3 = COLORS.dim
tagline.TextTransparency = 1
tagline.ZIndex = 6
tagline.Parent = menu

local taglineConstraint = Instance.new("UITextSizeConstraint")
taglineConstraint.MaxTextSize = 24
taglineConstraint.Parent = tagline

-- Sounds
local function makeSound(id, volume, looped)
	if id == "" then
		return nil
	end
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = volume
	s.Looped = looped or false
	s.Parent = gui
	return s
end
local hoverSound = makeSound(HOVER_SOUND_ID, 0.4)
local clickSound = makeSound(CLICK_SOUND_ID, 0.6)
local music = makeSound(MUSIC_ID, 0.5, true)
if music then
	music:Play()
end

-- Button factory
local function makeButton(text, yScale)
	local btn = Instance.new("TextButton")
	btn.Name = text .. "Button"
	btn.AnchorPoint = Vector2.new(0.5, 0.5)
	btn.Position = UDim2.fromScale(0.5, yScale)
	btn.Size = UDim2.fromScale(0.24, 0.075)
	btn.BackgroundColor3 = COLORS.button
	btn.BackgroundTransparency = 1
	btn.AutoButtonColor = false
	btn.Text = text
	btn.Font = FONT_BODY
	btn.TextScaled = true
	btn.TextColor3 = COLORS.text
	btn.TextTransparency = 1
	btn.ZIndex = 6
	btn.Parent = menu

	local size = Instance.new("UISizeConstraint")
	size.MinSize = Vector2.new(180, 40)
	size.MaxSize = Vector2.new(380, 70)
	size.Parent = btn

	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0.18, 0)
	pad.PaddingBottom = UDim.new(0.18, 0)
	pad.Parent = btn

	local stroke = Instance.new("UIStroke")
	stroke.Color = COLORS.dim
	stroke.Thickness = 1.5
	stroke.Transparency = 1
	stroke.Parent = btn

	btn.MouseEnter:Connect(function()
		if hoverSound then
			hoverSound:Play()
		end
		tween(btn, 0.2, { TextColor3 = COLORS.bloodBright, BackgroundTransparency = 0.3 })
		tween(stroke, 0.2, { Color = COLORS.bloodBright })
		tween(btn, 0.2, { Size = UDim2.fromScale(0.26, 0.08) })
	end)
	btn.MouseLeave:Connect(function()
		tween(btn, 0.25, { TextColor3 = COLORS.text, BackgroundTransparency = 0.6 })
		tween(stroke, 0.25, { Color = COLORS.dim })
		tween(btn, 0.25, { Size = UDim2.fromScale(0.24, 0.075) })
	end)

	return btn, stroke
end

local playBtn, playStroke = makeButton("PLAY", 0.55)
local creditsBtn, creditsStroke = makeButton("CREDITS", 0.66)

-- Credits panel
local creditsFrame = Instance.new("Frame")
creditsFrame.Name = "Credits"
creditsFrame.AnchorPoint = Vector2.new(0.5, 0.5)
creditsFrame.Position = UDim2.fromScale(0.5, 0.5)
creditsFrame.Size = UDim2.fromScale(0.5, 0.7)
creditsFrame.BackgroundColor3 = COLORS.bg
creditsFrame.BackgroundTransparency = 0.15
creditsFrame.Visible = false
creditsFrame.ZIndex = 10
creditsFrame.Parent = gui

local creditsSize = Instance.new("UISizeConstraint")
creditsSize.MinSize = Vector2.new(300, 300)
creditsSize.MaxSize = Vector2.new(700, 600)
creditsSize.Parent = creditsFrame

local creditsStrokeFrame = Instance.new("UIStroke")
creditsStrokeFrame.Color = COLORS.blood
creditsStrokeFrame.Thickness = 2
creditsStrokeFrame.Parent = creditsFrame

local creditsTitle = Instance.new("TextLabel")
creditsTitle.Size = UDim2.fromScale(1, 0.14)
creditsTitle.Position = UDim2.fromScale(0, 0.03)
creditsTitle.BackgroundTransparency = 1
creditsTitle.Text = "CREDITS"
creditsTitle.Font = FONT_TITLE
creditsTitle.TextScaled = true
creditsTitle.TextColor3 = COLORS.blood
creditsTitle.ZIndex = 11
creditsTitle.Parent = creditsFrame

local list = Instance.new("Frame")
list.Size = UDim2.fromScale(0.86, 0.58)
list.Position = UDim2.fromScale(0.07, 0.19)
list.BackgroundTransparency = 1
list.ZIndex = 11
list.Parent = creditsFrame

local layout = Instance.new("UIListLayout")
layout.Padding = UDim.new(0.02, 0)
layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Parent = list

for i, entry in ipairs(CREDITS) do
	local row = Instance.new("Frame")
	row.LayoutOrder = i
	row.Size = UDim2.new(1, 0, 1 / (#CREDITS + 1), 0)
	row.BackgroundTransparency = 1
	row.ZIndex = 11
	row.Parent = list

	local role = Instance.new("TextLabel")
	role.Size = UDim2.fromScale(1, 0.4)
	role.BackgroundTransparency = 1
	role.Text = string.upper(entry.role)
	role.Font = FONT_BODY
	role.TextScaled = true
	role.TextColor3 = COLORS.dim
	role.ZIndex = 12
	role.Parent = row

	local name = Instance.new("TextLabel")
	name.Position = UDim2.fromScale(0, 0.4)
	name.Size = UDim2.fromScale(1, 0.6)
	name.BackgroundTransparency = 1
	name.Text = entry.name
	name.Font = FONT_BODY
	name.TextScaled = true
	name.TextColor3 = COLORS.text
	name.ZIndex = 12
	name.Parent = row
end

local backBtn = Instance.new("TextButton")
backBtn.AnchorPoint = Vector2.new(0.5, 1)
backBtn.Position = UDim2.fromScale(0.5, 0.95)
backBtn.Size = UDim2.fromScale(0.3, 0.09)
backBtn.BackgroundColor3 = COLORS.button
backBtn.BackgroundTransparency = 0.5
backBtn.AutoButtonColor = false
backBtn.Text = "BACK"
backBtn.Font = FONT_BODY
backBtn.TextScaled = true
backBtn.TextColor3 = COLORS.text
backBtn.ZIndex = 11
backBtn.Parent = creditsFrame

local backPad = Instance.new("UIPadding")
backPad.PaddingTop = UDim.new(0.15, 0)
backPad.PaddingBottom = UDim.new(0.15, 0)
backPad.Parent = backBtn

local backStroke = Instance.new("UIStroke")
backStroke.Color = COLORS.dim
backStroke.Thickness = 1.5
backStroke.Parent = backBtn

backBtn.MouseEnter:Connect(function()
	tween(backBtn, 0.2, { TextColor3 = COLORS.bloodBright })
	tween(backStroke, 0.2, { Color = COLORS.bloodBright })
end)
backBtn.MouseLeave:Connect(function()
	tween(backBtn, 0.2, { TextColor3 = COLORS.text })
	tween(backStroke, 0.2, { Color = COLORS.dim })
end)

-- Fade-to-black overlay (used when starting the game)
local fade = Instance.new("Frame")
fade.Size = UDim2.fromScale(1, 1)
fade.BackgroundColor3 = Color3.new(0, 0, 0)
fade.BackgroundTransparency = 1
fade.BorderSizePixel = 0
fade.ZIndex = 50
fade.Active = false
fade.Parent = gui

--// Intro animation
task.spawn(function()
	task.wait(0.6)
	tween(title, 2.5, { TextTransparency = 0 })
	tween(titleStroke, 2.5, { Transparency = 0 })
	task.wait(1.5)
	tween(tagline, 2, { TextTransparency = 0.2 })
	task.wait(0.8)
	for _, b in ipairs({ playBtn, creditsBtn }) do
		tween(b, 1, { TextTransparency = 0, BackgroundTransparency = 0.6 })
		tween(b:FindFirstChildOfClass("UIStroke"), 1, { Transparency = 0.2 })
		task.wait(0.25)
	end
end)

-- Title flicker
local running = true
task.spawn(function()
	while running do
		task.wait(math.random(15, 45) / 10)
		if not running then
			break
		end
		for _ = 1, math.random(2, 5) do
			title.TextTransparency = math.random() * 0.8
			task.wait(0.04 + math.random() * 0.06)
		end
		title.TextTransparency = 0
	end
end)

--// Loading screen (shown after Play, until the game is actually ready)
local LOADING_MIN_TIME = 2.5 -- seconds it stays up at least, so it never just flickers
local LOADING_MAX_TIME = 20 -- never wait longer than this
local LOADING_LINES = {
	"Descending into the catacombs...",
	"Six million dead lie down here.",
	"Don't let it see you first.",
	"Press F to flash it in the face.",
	"The planks won't hold it for long.",
	"Listen for your heartbeat.",
	"Some passages are too tight to stand up in. Not for it.",
}

local loading = Instance.new("CanvasGroup")
loading.Name = "Loading"
loading.Size = UDim2.fromScale(1, 1)
loading.BackgroundColor3 = Color3.new(0, 0, 0)
loading.BorderSizePixel = 0
loading.GroupTransparency = 1
loading.Visible = false
loading.ZIndex = 200
loading.Parent = gui

local loadTitle = Instance.new("TextLabel")
loadTitle.AnchorPoint = Vector2.new(0.5, 0.5)
loadTitle.Position = UDim2.fromScale(0.5, 0.42)
loadTitle.Size = UDim2.fromScale(0.6, 0.1)
loadTitle.BackgroundTransparency = 1
loadTitle.Font = FONT_TITLE
loadTitle.Text = "SPINETINGLER"
loadTitle.TextScaled = true
loadTitle.TextColor3 = COLORS.blood
loadTitle.ZIndex = 201
loadTitle.Parent = loading

local loadLine = Instance.new("TextLabel")
loadLine.AnchorPoint = Vector2.new(0.5, 0.5)
loadLine.Position = UDim2.fromScale(0.5, 0.52)
loadLine.Size = UDim2.fromScale(0.7, 0.035)
loadLine.BackgroundTransparency = 1
loadLine.Font = FONT_BODY
loadLine.TextScaled = true
loadLine.TextColor3 = COLORS.dim
loadLine.ZIndex = 201
loadLine.Parent = loading

local barBack = Instance.new("Frame")
barBack.AnchorPoint = Vector2.new(0.5, 0.5)
barBack.Position = UDim2.fromScale(0.5, 0.6)
barBack.Size = UDim2.new(0.3, 0, 0, 3)
barBack.BackgroundColor3 = Color3.fromRGB(35, 30, 30)
barBack.BorderSizePixel = 0
barBack.ZIndex = 201
barBack.Parent = loading

local barFill = Instance.new("Frame")
barFill.Size = UDim2.fromScale(0, 1)
barFill.BackgroundColor3 = COLORS.bloodBright
barFill.BorderSizePixel = 0
barFill.ZIndex = 202
barFill.Parent = barBack

local loadStatus = Instance.new("TextLabel")
loadStatus.AnchorPoint = Vector2.new(0.5, 0.5)
loadStatus.Position = UDim2.fromScale(0.5, 0.64)
loadStatus.Size = UDim2.fromScale(0.4, 0.022)
loadStatus.BackgroundTransparency = 1
loadStatus.Font = FONT_BODY
loadStatus.TextScaled = true
loadStatus.TextColor3 = Color3.fromRGB(70, 66, 62)
loadStatus.ZIndex = 201
loadStatus.Parent = loading

local function runLoadingScreen()
	loading.Visible = true
	loadLine.Text = LOADING_LINES[math.random(1, #LOADING_LINES)]
	tween(loading, 0.5, { GroupTransparency = 0 })

	local started = os.clock()
	local progress, shown = 0, 0
	local alive = true
	task.spawn(function()
		local nextLine = os.clock() + 3
		while alive do
			local dt = task.wait()
			shown += (progress - shown) * math.min(1, dt * 6)
			barFill.Size = UDim2.fromScale(math.clamp(shown, 0, 1), 1)
			loadTitle.TextTransparency = 0.1 + math.random() * (math.random() < 0.05 and 0.6 or 0.08)
			if os.clock() > nextLine then
				nextLine = os.clock() + 3
				loadLine.Text = LOADING_LINES[math.random(1, #LOADING_LINES)]
			end
		end
	end)
	local function timeUp()
		return os.clock() - started > LOADING_MAX_TIME
	end

	-- 1. the character
	loadStatus.Text = "waking up"
	local char = player.Character
	while not (char and char:FindFirstChild("HumanoidRootPart") and char:FindFirstChildOfClass("Humanoid")) and not timeUp() do
		task.wait(0.1)
		char = player.Character
	end
	progress = 0.25

	-- 2. the tomb around it (the floor under its feet has to exist)
	loadStatus.Text = "finding the way down"
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	while not timeUp() do
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		if hrp and workspace:FindFirstChild("TombRooms") then
			params.FilterDescendantsInstances = { char }
			if workspace:Raycast(hrp.Position, Vector3.new(0, -12, 0), params) then
				break
			end
		end
		task.wait(0.1)
	end
	progress = 0.5

	-- 3. sounds and anything else the game's scripts have created so far
	loadStatus.Text = "listening"
	local list = {}
	for _, where in ipairs({ game:GetService("SoundService"), workspace, player:FindFirstChild("PlayerGui"), game:GetService("ReplicatedStorage") }) do
		if where then
			for _, d in ipairs(where:GetDescendants()) do
				if d:IsA("Sound") and d.SoundId ~= "" then
					table.insert(list, d)
				end
			end
		end
	end
	if #list > 0 then
		local done = 0
		local finished = false
		task.spawn(function()
			pcall(function()
				game:GetService("ContentProvider"):PreloadAsync(list, function()
					done += 1
					progress = 0.5 + 0.45 * done / #list
				end)
			end)
			finished = true
		end)
		while not finished and not timeUp() do
			task.wait(0.1)
		end
	end
	progress = 1
	loadStatus.Text = ""

	while os.clock() - started < LOADING_MIN_TIME do
		task.wait(0.05)
	end
	task.wait(0.3)
	alive = false
end

--// Button logic
local busy = false

creditsBtn.MouseButton1Click:Connect(function()
	if busy then
		return
	end
	if clickSound then
		clickSound:Play()
	end
	menu.Visible = false
	creditsFrame.Visible = true
end)

backBtn.MouseButton1Click:Connect(function()
	if clickSound then
		clickSound:Play()
	end
	creditsFrame.Visible = false
	menu.Visible = true
end)

playBtn.MouseButton1Click:Connect(function()
	if busy then
		return
	end
	busy = true
	if clickSound then
		clickSound:Play()
	end

	if music then
		tween(music, 1.5, { Volume = 0 })
	end
	tween(fade, 1.5, { BackgroundTransparency = 0 }).Completed:Wait()
	task.wait(0.4)

	-- LOADING SCREEN: stays up (controls still frozen) until the character is in the
	-- tomb, the room under it has arrived and the game's sounds are downloaded.
	menu.Visible = false
	backdrop.Visible = false
	runLoadingScreen()

	-- Tell the server we're in, then wait (still frozen) until every player has pressed Play
	onGameStart()
	local RS = game:GetService("ReplicatedStorage")
	while not RS:GetAttribute("GameRunning") and not player:GetAttribute("InIntro") do
		loadStatus.Text = ("waiting for the others  %d / %d"):format(RS:GetAttribute("ReadyCount") or 0, RS:GetAttribute("PlayerCount") or 1)
		task.wait(0.2)
	end
	loadStatus.Text = ""

	-- The intro cutscene is starting (IntroCutsceneClient): it has already put up its own black
	-- screen and takes over the camera and controls from here, and hands them back in Room 1.
	if player:GetAttribute("InIntro") then
		running = false
		swayConn:Disconnect()
		blur:Destroy()
		gui:Destroy()
		return
	end

	-- Hand control back to the player
	running = false
	swayConn:Disconnect()
	blur:Destroy()
	camera.CameraType = Enum.CameraType.Custom
	pcall(function()
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.All, true)
		-- the custom HUD replaces these two
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Health, false)
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
	end)
	if controls then
		controls:Enable()
	end

	fade.BackgroundTransparency = 1
	tween(loading, 1.2, { GroupTransparency = 1 }).Completed:Wait()
	gui:Destroy()
end)