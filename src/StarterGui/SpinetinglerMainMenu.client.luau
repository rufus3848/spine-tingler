--[[
	SPINETINGLER - Main Menu
	------------------------------------------------------------
	SETUP:
	1. LocalScript in StarterGui (the game). Uses ReplicatedStorage > HorrorUI for its look.
	2. (Optional) Add a Part named "MenuCamera" to Workspace and point it at a creepy
	   scene. The menu will use it as the background shot.

	Everything (buttons, settings, credits, loading screen, effects) is created by this script.

	THE LOOK: an early-2000s survival horror title screen. A slowly swaying shot of the tomb
	behind a dark, grainy, scanlined screen with a low red haze; the title on the left with a
	red double image; numbered menu entries with a red marker that slides out on hover
	(PC, mobile and controller: a controller moves through the entries with the stick / d-pad).
]]

--// CONFIG ------------------------------------------------------
local GAME_TITLE = "SPINETINGLER"
local TAGLINE = "You're being watched."
local LOCATION_TAG = "CATACOMBES DE PARIS  /  -20 M" -- the small red line above the title
local FOOTER = "A GAME BY RUFUS" -- bottom right

local CREDITS = {
	{ role = "Created By", name = "Rufus" },
	{ role = "Scripting", name = "Rufus" },
	{ role = "Building", name = "Rufus" },
	{ role = "Sound & Music", name = "Rufus" },
	{ role = "Special Thanks", name = "Claude" },
}

local MUSIC_ID = "rbxassetid://9038335294"
local MUSIC_VOLUME = 0.5

-- Runs when the player presses Play (after the fade to black).
local function onGameStart()
	-- Tells the server the game has started (the brute's timers wait for this)
	task.spawn(function()
		local remote = game:GetService("ReplicatedStorage"):WaitForChild("GameStarted", 10)
		if remote then
			remote:FireServer()
		end
	end)
end
--// END CONFIG --------------------------------------------------

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local Lighting = game:GetService("Lighting")
local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local HorrorUI = require(ReplicatedStorage:WaitForChild("HorrorUI"))
local C, F = HorrorUI.Colors, HorrorUI.Fonts
local make, tween = HorrorUI.make, HorrorUI.tween

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local camera = workspace.CurrentCamera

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

-- (never two menus at once)
local oldMenu = playerGui:FindFirstChild("SpinetinglerMenu")
if oldMenu then
	oldMenu:Destroy()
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
tween(blur, 2, { Size = 12 })

camera.CameraType = Enum.CameraType.Scriptable
local menuCamPart = workspace:FindFirstChild("MenuCamera")
local baseCFrame = menuCamPart and menuCamPart.CFrame or camera.CFrame

local swayConn = RunService.RenderStepped:Connect(function()
	local t = os.clock()
	local sway = CFrame.Angles(math.sin(t * 0.35) * 0.012, math.cos(t * 0.27) * 0.016, math.sin(t * 0.2) * 0.004)
	camera.CFrame = baseCFrame * sway
end)

--// GUI
local gui = make("ScreenGui", {
	Name = "SpinetinglerMenu",
	IgnoreGuiInset = true,
	ResetOnSpawn = false,
	DisplayOrder = 100,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, playerGui)

-- ------------------------------------------------------------ background
local backdrop = make("Frame", {
	Name = "Backdrop",
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = C.black,
	BackgroundTransparency = menuCamPart and 0.4 or 0.05,
	BorderSizePixel = 0,
	ZIndex = 1,
}, gui)

-- a failing light: the scene darkens and recovers now and then
local lamp = make("Frame", {
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = Color3.new(0, 0, 0),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	ZIndex = 2,
}, gui)

-- low red haze rising from the bottom, breathing slowly
local haze = make("Frame", {
	AnchorPoint = Vector2.new(0, 1),
	Position = UDim2.fromScale(0, 1),
	Size = UDim2.fromScale(1, 0.55),
	BackgroundColor3 = Color3.fromRGB(70, 4, 4),
	BackgroundTransparency = 0.55,
	BorderSizePixel = 0,
	ZIndex = 2,
}, gui)
local hazeGrad = make("UIGradient", {
	Rotation = -90,
	Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.2),
		NumberSequenceKeypoint.new(0.5, 0.75),
		NumberSequenceKeypoint.new(1, 1),
	}),
}, haze)

-- vignette: dark edges, heavier on the left behind the title
local function vignetteStrip(anchor, pos, size, rotation, strength)
	local f = make("Frame", {
		AnchorPoint = anchor,
		Position = pos,
		Size = size,
		BackgroundColor3 = Color3.new(0, 0, 0),
		BorderSizePixel = 0,
		ZIndex = 3,
	}, gui)
	make("UIGradient", {
		Rotation = rotation,
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1 - strength),
			NumberSequenceKeypoint.new(1, 1),
		}),
	}, f)
end
vignetteStrip(Vector2.new(0, 0), UDim2.fromScale(0, 0), UDim2.fromScale(1, 0.3), 90, 1)
vignetteStrip(Vector2.new(0, 1), UDim2.fromScale(0, 1), UDim2.fromScale(1, 0.3), -90, 1)
vignetteStrip(Vector2.new(0, 0), UDim2.fromScale(0, 0), UDim2.fromScale(0.6, 1), 0, 0.85)
vignetteStrip(Vector2.new(1, 0), UDim2.fromScale(1, 0), UDim2.fromScale(0.2, 1), 180, 1)

-- film grain and CRT lines over everything
local fx = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 40 }, gui)
HorrorUI.texture(fx, "grain", 0.86, { ZIndex = 1 })
HorrorUI.texture(fx, "scanlines", 0.88, { ZIndex = 2 })

-- the glitch flash used when moving between screens: a few bars across the picture
local glitchLayer = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 45 }, gui)
local glitchBars = {}
for i = 1, 4 do
	glitchBars[i] = make("Frame", {
		BackgroundColor3 = C.blood,
		BorderSizePixel = 0,
		Visible = false,
	}, glitchLayer)
end
local function screenGlitch()
	task.spawn(function()
		local rng = Random.new()
		for _ = 1, 3 do
			for _, b in ipairs(glitchBars) do
				b.Visible = rng:NextNumber() < 0.75
				b.Position = UDim2.fromScale(rng:NextNumber(-0.2, 0.4), rng:NextNumber())
				b.Size = UDim2.new(rng:NextNumber(0.3, 1), 0, 0, rng:NextInteger(2, 14))
				b.BackgroundColor3 = rng:NextNumber() < 0.7 and C.blood or C.text
				b.BackgroundTransparency = rng:NextNumber(0.55, 0.85)
			end
			task.wait(0.035)
		end
		for _, b in ipairs(glitchBars) do
			b.Visible = false
		end
	end)
end

-- ------------------------------------------------------------ main menu
local menu = make("Frame", {
	Name = "Menu",
	Size = UDim2.fromScale(1, 1),
	BackgroundTransparency = 1,
	ZIndex = 10,
}, gui)

-- everything on the left sits in one column, built in pixels and scaled to the screen
local column = make("Frame", {
	Name = "Column",
	AnchorPoint = Vector2.new(0, 0.5),
	Position = UDim2.new(0.07, 0, 0.5, 0),
	Size = UDim2.fromOffset(640, 620),
	BackgroundTransparency = 1,
	ZIndex = 10,
}, menu)
HorrorUI.autoScale(column, 1080, 0.5, 1.5)

local locTag = HorrorUI.label(column, LOCATION_TAG, F.tech, 14, C.bloodBright, {
	Position = UDim2.fromOffset(4, 0),
	Size = UDim2.fromOffset(500, 18),
	TextTransparency = 1,
})

-- the title: off-white with a red double image behind it, and scratched
local titleBox = make("Frame", {
	Position = UDim2.fromOffset(0, 20),
	Size = UDim2.fromOffset(640, 132),
	BackgroundTransparency = 1,
	ClipsDescendants = true,
}, column)
local titleGhost = HorrorUI.label(titleBox, GAME_TITLE, F.title, 124, C.blood, {
	Size = UDim2.fromScale(1, 1),
	Position = UDim2.fromOffset(4, 2),
	TextTransparency = 1,
	ZIndex = 1,
})
local title = HorrorUI.label(titleBox, GAME_TITLE, F.title, 124, C.text, {
	Name = "Title",
	Size = UDim2.fromScale(1, 1),
	TextTransparency = 1,
	ZIndex = 2,
})
local titleStroke = HorrorUI.stroke(title, Color3.new(0, 0, 0), 1, 1)
titleStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
-- worn: dark scratches across the letters
local wear = HorrorUI.texture(titleBox, "scratches", 1, { ZIndex = 3, ImageColor3 = Color3.fromRGB(10, 6, 6) })

local titleRule = HorrorUI.rule(column, { Position = UDim2.fromOffset(4, 158), Size = UDim2.fromOffset(0, 2) })
local tagline = HorrorUI.label(column, TAGLINE, F.body, 24, C.muted, {
	Position = UDim2.fromOffset(4, 170),
	Size = UDim2.fromOffset(600, 30),
	TextTransparency = 1,
})

-- menu entries
local selectionBox = make("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) })
HorrorUI.stroke(selectionBox, C.bloodBright, 1)

local entries = {}
local function makeEntry(parent, text, index, y, width)
	width = width or 380
	local btn = make("TextButton", {
		Name = text .. "Button",
		Position = UDim2.fromOffset(0, y),
		Size = UDim2.fromOffset(width, 56),
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		Text = "",
		Selectable = true,
		SelectionImageObject = selectionBox,
		ZIndex = 10,
	}, parent)

	-- red wash behind the hovered entry, fading out to the right
	local wash = make("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = C.crimson,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 1,
	}, btn)
	make("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(0.6, 0.6),
			NumberSequenceKeypoint.new(1, 1),
		}),
	}, wash)

	local num = HorrorUI.label(btn, ("%02d"):format(index), F.tech, 13, C.dim, {
		Position = UDim2.fromOffset(6, 0),
		Size = UDim2.fromOffset(26, 56),
		ZIndex = 3,
	})
	local marker = make("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 36, 0.5, 0),
		Size = UDim2.fromOffset(2, 22),
		BackgroundColor3 = C.blood,
		BorderSizePixel = 0,
		ZIndex = 3,
	}, btn)
	local label = HorrorUI.label(btn, text, F.button, 36, C.text, {
		Position = UDim2.fromOffset(52, 0),
		Size = UDim2.new(1, -52, 1, 0),
		ZIndex = 3,
	})
	local underline = make("Frame", {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 36, 1, 0),
		Size = UDim2.new(1, -36, 0, 1),
		BackgroundColor3 = C.charcoal,
		BorderSizePixel = 0,
		ZIndex = 2,
	}, btn)
	make("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(1, 1),
		}),
	}, underline)

	local entry = { btn = btn, wash = wash, num = num, marker = marker, label = label, underline = underline, hot = false }

	local function hot(on)
		if entry.hot == on then
			return
		end
		entry.hot = on
		if on then
			HorrorUI.playSound("hover")
			tween(wash, 0.18, { BackgroundTransparency = 0.25 })
			tween(marker, 0.18, { Size = UDim2.fromOffset(8, 30), BackgroundColor3 = C.bloodBright })
			tween(label, 0.18, { Position = UDim2.fromOffset(62, 0), TextColor3 = Color3.fromRGB(236, 228, 214) })
			tween(num, 0.18, { TextColor3 = C.bloodBright })
			tween(underline, 0.18, { BackgroundColor3 = C.blood })
			HorrorUI.glitch(num, 0.1)
		else
			tween(wash, 0.25, { BackgroundTransparency = 1 })
			tween(marker, 0.25, { Size = UDim2.fromOffset(2, 22), BackgroundColor3 = C.blood })
			tween(label, 0.25, { Position = UDim2.fromOffset(52, 0), TextColor3 = C.text })
			tween(num, 0.25, { TextColor3 = C.dim })
			tween(underline, 0.25, { BackgroundColor3 = C.charcoal })
		end
	end
	btn.MouseEnter:Connect(function()
		hot(true)
	end)
	btn.MouseLeave:Connect(function()
		hot(false)
	end)
	btn.SelectionGained:Connect(function()
		hot(true)
	end)
	btn.SelectionLost:Connect(function()
		hot(false)
	end)
	entry.reset = function()
		hot(false)
	end
	table.insert(entries, entry)
	return btn, entry
end

local buttonsBox = make("Frame", {
	Position = UDim2.fromOffset(0, 250),
	Size = UDim2.fromOffset(420, 220),
	BackgroundTransparency = 1,
}, column)
local playBtn, playEntry = makeEntry(buttonsBox, "PLAY", 1, 0)
local settingsBtn, settingsEntry = makeEntry(buttonsBox, "SETTINGS", 2, 66)
local creditsBtn, creditsEntry = makeEntry(buttonsBox, "CREDITS", 3, 132)
local menuEntries = { playEntry, settingsEntry, creditsEntry }
for _, e in ipairs(menuEntries) do
	e.btn.Visible = false
end

-- small technical readouts in the corners
local readout = HorrorUI.label(menu, "", F.tech, 13, C.muted, {
	AnchorPoint = Vector2.new(0, 1),
	Position = UDim2.new(0, 28, 1, -22),
	Size = UDim2.fromOffset(520, 16),
	TextTransparency = 1,
	ZIndex = 12,
})
local recDot = make("Frame", {
	AnchorPoint = Vector2.new(0, 0.5),
	Position = UDim2.new(0, 14, 1, -30),
	Size = UDim2.fromOffset(7, 7),
	BackgroundColor3 = C.bloodBright,
	BorderSizePixel = 0,
	BackgroundTransparency = 1,
	ZIndex = 12,
}, menu)
local footer = HorrorUI.label(menu, FOOTER, F.tech, 13, C.dim, {
	AnchorPoint = Vector2.new(1, 1),
	Position = UDim2.new(1, -28, 1, -22),
	Size = UDim2.fromOffset(400, 16),
	TextXAlignment = Enum.TextXAlignment.Right,
	TextTransparency = 1,
	ZIndex = 12,
})

-- ------------------------------------------------------------ panels (settings, credits)
local function makePanel(name, heading, tagText, height)
	local holder = make("Frame", {
		Name = name,
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 20,
	}, gui)
	local p = HorrorUI.panel(holder, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(600, height),
		BackgroundColor3 = C.black,
		BackgroundTransparency = 0.12,
		ZIndex = 20,
	})
	HorrorUI.autoScale(p, 1080, 0.5, 1.4)
	HorrorUI.tag(p, tagText, { Position = UDim2.fromOffset(32, 26), Size = UDim2.fromOffset(400, 14), TextColor3 = C.bloodBright, ZIndex = 21 })
	HorrorUI.label(p, heading, F.title, 46, C.text, { Position = UDim2.fromOffset(30, 40), Size = UDim2.fromOffset(500, 54), ZIndex = 21 })
	HorrorUI.rule(p, { Position = UDim2.fromOffset(32, 100), Size = UDim2.new(1, -64, 0, 1), ZIndex = 21 })
	local back, backEntry = makeEntry(p, "BACK", 0, height - 84, 220)
	back.Position = UDim2.fromOffset(24, height - 80)
	backEntry.num.Text = "<<"
	return holder, p, back, backEntry
end

-- credits
local creditsFrame, creditsPanel, backBtn, backEntry = makePanel("Credits", "CREDITS", "// FILE 03  -  PERSONNEL", 540)
for i, entry in ipairs(CREDITS) do
	local y = 118 + (i - 1) * 58
	HorrorUI.label(creditsPanel, string.upper(entry.role), F.tech, 12, C.muted, {
		Position = UDim2.fromOffset(34, y),
		Size = UDim2.fromOffset(500, 16),
		ZIndex = 21,
	})
	HorrorUI.label(creditsPanel, entry.name, F.heading, 26, C.text, {
		Position = UDim2.fromOffset(34, y + 16),
		Size = UDim2.fromOffset(500, 32),
		ZIndex = 21,
	})
end

-- settings (kept for this visit; read by the other scripts through HorrorUI)
local settingsFrame, settingsPanel, settingsBackBtn, settingsBackEntry = makePanel("Settings", "SETTINGS", "// FILE 02  -  CONFIGURATION", 470)
local SETTINGS = {
	{
		key = "Overlay",
		name = "WARNING OVERLAY",
		info = "The red tint when it is close to you.",
		options = { { "FULL", 1 }, { "LOW", 0.5 }, { "OFF", 0 } },
	},
	{
		key = "Grain",
		name = "FILM GRAIN",
		info = "Grain over the menus and the HUD.",
		options = { { "ON", true }, { "OFF", false } },
	},
	{
		key = "Music",
		name = "MENU MUSIC",
		info = "The music on this screen.",
		options = { { "ON", true }, { "OFF", false } },
	},
}
local settingButtons = {}
for i, s in ipairs(SETTINGS) do
	local y = 122 + (i - 1) * 84
	HorrorUI.label(settingsPanel, s.name, F.heading, 24, C.text, {
		Position = UDim2.fromOffset(34, y),
		Size = UDim2.fromOffset(300, 30),
		ZIndex = 21,
	})
	HorrorUI.label(settingsPanel, s.info, F.body, 15, C.muted, {
		Position = UDim2.fromOffset(34, y + 32),
		Size = UDim2.fromOffset(330, 20),
		ZIndex = 21,
	})
	local opt = make("TextButton", {
		Name = s.key .. "Option",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromOffset(566, y + 4),
		Size = UDim2.fromOffset(170, 40),
		BackgroundColor3 = C.panel,
		BackgroundTransparency = 0.2,
		AutoButtonColor = false,
		FontFace = F.techBold,
		TextSize = 16,
		TextColor3 = C.text,
		Selectable = true,
		SelectionImageObject = selectionBox,
		ZIndex = 21,
	}, settingsPanel)
	local optStroke = HorrorUI.stroke(opt, C.charcoalLight, 1)
	local function show()
		local cur = HorrorUI.getSetting(s.key)
		for _, o in ipairs(s.options) do
			if o[2] == cur then
				opt.Text = "<   " .. o[1] .. "   >"
			end
		end
	end
	show()
	opt.MouseEnter:Connect(function()
		HorrorUI.playSound("hover")
		tween(optStroke, 0.15, { Color = C.bloodBright })
	end)
	opt.MouseLeave:Connect(function()
		tween(optStroke, 0.2, { Color = C.charcoalLight })
	end)
	opt.MouseButton1Click:Connect(function()
		HorrorUI.playSound("click")
		local cur = HorrorUI.getSetting(s.key)
		local idx = 1
		for j, o in ipairs(s.options) do
			if o[2] == cur then
				idx = j
			end
		end
		HorrorUI.setSetting(s.key, s.options[idx % #s.options + 1][2])
		show()
		HorrorUI.glitch(opt, 0.08)
	end)
	table.insert(settingButtons, opt)
end

-- ------------------------------------------------------------ sounds
local music
if MUSIC_ID ~= "" then
	music = make("Sound", { SoundId = MUSIC_ID, Volume = HorrorUI.getSetting("Music") and MUSIC_VOLUME or 0, Looped = true }, gui)
	music:Play()
	HorrorUI.settingChanged("Music", function(on)
		if music.Parent then
			tween(music, 0.6, { Volume = on and MUSIC_VOLUME or 0 })
		end
	end)
end

-- Fade-to-black overlay (used when starting the game)
local fade = make("Frame", {
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = Color3.new(0, 0, 0),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	ZIndex = 50,
	Active = false,
}, gui)

-- controllers: put the selection on the first entry of whatever is showing
local function selectFirst(btn)
	if UserInputService.GamepadEnabled then
		GuiService.SelectedObject = btn
	end
end

--// Intro animation
task.spawn(function()
	task.wait(0.6)
	tween(locTag, 1.2, { TextTransparency = 0 })
	tween(titleGhost, 2.5, { TextTransparency = 0.45 })
	tween(title, 2.5, { TextTransparency = 0 })
	tween(titleStroke, 2.5, { Transparency = 0.4 })
	tween(wear, 2.5, { ImageTransparency = 0.35 })
	task.wait(1.2)
	tween(titleRule, 0.8, { Size = UDim2.fromOffset(440, 2) }, Enum.EasingStyle.Quart)
	tween(tagline, 2, { TextTransparency = 0.1 })
	tween(readout, 2, { TextTransparency = 0.2 })
	tween(footer, 2, { TextTransparency = 0.3 })
	task.wait(0.6)
	for _, e in ipairs(menuEntries) do
		e.btn.Visible = true
		e.label.TextTransparency = 1
		tween(e.label, 0.5, { TextTransparency = 0 })
		HorrorUI.glitch(e.label, 0.12)
		task.wait(0.12)
	end
	selectFirst(playBtn)
end)

-- Ambient life: title flicker, ghost drift, failing light, haze, recording readout
local running = true
task.spawn(function()
	local rng = Random.new()
	local t0 = os.clock()
	while running do
		local t = os.clock() - t0
		titleGhost.Position = UDim2.fromOffset(4 + math.noise(t * 0.7, 1) * 6, 2 + math.noise(t * 0.5, 2) * 2)
		hazeGrad.Offset = Vector2.new(0, math.sin(t * 0.25) * 0.08)
		local secs = math.floor(t)
		readout.Text = ("REC   %02d:%02d:%02d   CAM-04   SIGNAL %d%%"):format(
			secs // 3600,
			(secs // 60) % 60,
			secs % 60,
			math.floor(18 + 9 * (math.noise(t * 0.3, 5) + 0.5))
		)
		recDot.BackgroundTransparency = (math.floor(t * 1.2) % 2 == 0) and 0.1 or 1
		if rng:NextNumber() < 0.012 then
			-- the light fails for a moment
			lamp.BackgroundTransparency = rng:NextNumber(0.35, 0.7)
			tween(lamp, rng:NextNumber(0.1, 0.4), { BackgroundTransparency = 1 })
		end
		if rng:NextNumber() < 0.006 then
			-- the title stutters
			task.spawn(function()
				for _ = 1, rng:NextInteger(2, 4) do
					title.TextTransparency = rng:NextNumber(0.2, 0.8)
					titleGhost.Position += UDim2.fromOffset(rng:NextInteger(-10, 10), 0)
					task.wait(0.04 + rng:NextNumber() * 0.05)
				end
				title.TextTransparency = 0
			end)
		end
		task.wait(1 / 30)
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
local SEGMENTS = 32

local loading = make("CanvasGroup", {
	Name = "Loading",
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = Color3.new(0, 0, 0),
	BorderSizePixel = 0,
	GroupTransparency = 1,
	Visible = false,
	ZIndex = 200,
}, gui)
HorrorUI.texture(loading, "grain", 0.82, { ZIndex = 1 })
HorrorUI.texture(loading, "scanlines", 0.85, { ZIndex = 2 })

local loadBox = make("Frame", {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(560, 230),
	BackgroundTransparency = 1,
	ZIndex = 5,
}, loading)
HorrorUI.autoScale(loadBox, 1080, 0.55, 1.4)

HorrorUI.tag(loadBox, "// DESCENT IN PROGRESS", {
	Size = UDim2.new(1, 0, 0, 16),
	TextXAlignment = Enum.TextXAlignment.Center,
	TextColor3 = C.bloodBright,
	TextSize = 13,
	ZIndex = 6,
})
local loadGhost = HorrorUI.label(loadBox, GAME_TITLE, F.title, 76, C.blood, {
	Position = UDim2.fromOffset(3, 22),
	Size = UDim2.new(1, 0, 0, 86),
	TextXAlignment = Enum.TextXAlignment.Center,
	TextTransparency = 0.5,
	ZIndex = 6,
})
local loadTitle = HorrorUI.label(loadBox, GAME_TITLE, F.title, 76, C.text, {
	Position = UDim2.fromOffset(0, 20),
	Size = UDim2.new(1, 0, 0, 86),
	TextXAlignment = Enum.TextXAlignment.Center,
	ZIndex = 7,
})
local loadLine = HorrorUI.label(loadBox, "", F.body, 20, C.muted, {
	Position = UDim2.fromOffset(0, 116),
	Size = UDim2.new(1, 0, 0, 26),
	TextXAlignment = Enum.TextXAlignment.Center,
	ZIndex = 7,
})
-- the segmented bar
local segBox = make("Frame", {
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 162),
	Size = UDim2.fromOffset(SEGMENTS * 13 - 3, 8),
	BackgroundTransparency = 1,
	ZIndex = 7,
}, loadBox)
local segs = {}
for i = 1, SEGMENTS do
	segs[i] = make("Frame", {
		Position = UDim2.fromOffset((i - 1) * 13, 0),
		Size = UDim2.fromOffset(10, 8),
		BackgroundColor3 = C.charcoal,
		BorderSizePixel = 0,
		ZIndex = 7,
	}, segBox)
end
local loadStatus = HorrorUI.label(loadBox, "", F.tech, 13, C.dim, {
	Position = UDim2.fromOffset(0, 184),
	Size = UDim2.new(1, 0, 0, 16),
	TextXAlignment = Enum.TextXAlignment.Center,
	ZIndex = 7,
})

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
			local lit = math.floor(math.clamp(shown, 0, 1) * SEGMENTS + 0.5)
			for i, s in ipairs(segs) do
				s.BackgroundColor3 = i <= lit and (i == lit and C.bloodBright or C.blood) or C.charcoal
			end
			loadTitle.TextTransparency = 0.05 + math.random() * (math.random() < 0.05 and 0.6 or 0.06)
			loadGhost.Position = UDim2.fromOffset(3 + (math.random() < 0.08 and math.random(-8, 8) or 0), 22)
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
	loadStatus.Text = "> WAKING UP"
	local char = player.Character
	while not (char and char:FindFirstChild("HumanoidRootPart") and char:FindFirstChildOfClass("Humanoid")) and not timeUp() do
		task.wait(0.1)
		char = player.Character
	end
	progress = 0.25

	-- 2. the tomb around it (the floor under its feet has to exist)
	loadStatus.Text = "> FINDING THE WAY DOWN"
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
	loadStatus.Text = "> LISTENING"
	local list = {}
	for _, where in ipairs({ game:GetService("SoundService"), workspace, player:FindFirstChild("PlayerGui"), ReplicatedStorage }) do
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

local function openPanel(frame, firstButton)
	if busy then
		return
	end
	HorrorUI.playSound("click")
	screenGlitch()
	for _, e in ipairs(entries) do
		e.reset()
	end
	menu.Visible = false
	frame.Visible = true
	selectFirst(firstButton)
end

local function closePanels()
	HorrorUI.playSound("click")
	screenGlitch()
	for _, e in ipairs(entries) do
		e.reset()
	end
	creditsFrame.Visible = false
	settingsFrame.Visible = false
	menu.Visible = true
	selectFirst(playBtn)
end

creditsBtn.MouseButton1Click:Connect(function()
	openPanel(creditsFrame, backBtn)
end)
settingsBtn.MouseButton1Click:Connect(function()
	openPanel(settingsFrame, settingButtons[1])
end)
backBtn.MouseButton1Click:Connect(closePanels)
settingsBackBtn.MouseButton1Click:Connect(closePanels)

-- (controller B / Backspace closes a panel; not Escape, which also opens Roblox's own menu)
UserInputService.InputBegan:Connect(function(input)
	if (input.KeyCode == Enum.KeyCode.ButtonB or input.KeyCode == Enum.KeyCode.Backspace) and (creditsFrame.Visible or settingsFrame.Visible) then
		closePanels()
	end
end)

playBtn.MouseButton1Click:Connect(function()
	if busy then
		return
	end
	busy = true
	HorrorUI.playSound("click")
	screenGlitch()
	HorrorUI.glitch(column, 0.2)
	GuiService.SelectedObject = nil

	if music then
		tween(music, 1.5, { Volume = 0 })
	end
	tween(fade, 1.2, { BackgroundTransparency = 0 }).Completed:Wait()
	task.wait(0.3)

	-- LOADING SCREEN: stays up (controls still frozen) until the character is in the
	-- tomb, the room under it has arrived and the game's sounds are downloaded.
	menu.Visible = false
	backdrop.Visible = false
	runLoadingScreen()

	-- Tell the server we're in, then wait (still frozen) until every player has pressed Play
	onGameStart()
	while not ReplicatedStorage:GetAttribute("GameRunning") and not player:GetAttribute("InIntro") do
		loadStatus.Text = ("> WAITING FOR THE OTHERS   %d / %d"):format(
			ReplicatedStorage:GetAttribute("ReadyCount") or 0,
			ReplicatedStorage:GetAttribute("PlayerCount") or 1
		)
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
