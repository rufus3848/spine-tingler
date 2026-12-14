--[[
	SPINETINGLER - Title screen and lobbies (the LOBBY place, 133133689833350)
	------------------------------------------------------------
	SETUP: LocalScript in StarterPlayer > StarterPlayerScripts of the LOBBY place.
	Needs ReplicatedStorage > HorrorUI (the same module as the game place), the LobbyRemotes
	folder and the LobbyServer script. ModTerminalClient draws the modification terminal and the player card.
	The ENTITY INDEX entry needs ReplicatedStorage > EntityIndexUI, EntityRegistry and EntityModels,
	and ServerScriptService > EntityIndex + EntityIndexServer (all the same as the game place).

	THE LOOK: the same early-2000s survival horror title screen as the game: dark, grainy,
	scanlined, low red haze, the title on the left with a red double image, numbered entries.
	- PLAY      opens the lobbies: create one (optional name), join one, start it (host) or leave.
	            In a lobby, CLASS opens the class screen (ClassMenuClient): Medic, Scout, Brawler,
	            Miner, Carpenter, one of each per lobby (ClassLobbyServer decides). The host can only
	            START once everyone in the lobby has a class; then everyone is teleported into the game.
	- MODIFICATIONS  opens the modification terminal (ModTerminalClient). The M key does too.
	- ENTITY INDEX  the creature archive (EntityIndexUI): every creature you've met in the game.
	- SETTINGS  warning overlay, film grain, music volume (these follow the player into the game), and
	            the two ability keys for modifications (saved in the profile by ModificationServer).
	- CREDITS
	PC, mobile and controller (stick / d-pad moves between entries, B or Backspace goes back).
	The M key opens the lobbies.
]]

--// CONFIG ------------------------------------------------------
local GAME_TITLE = "SO FAR BELOW"
local TAGLINE = "You're being watched."
local LOCATION_TAG = "CATACOMBES DE PARIS  /  SURFACE" -- the small red line above the title
local FOOTER = "A GAME BY RUFUS" -- bottom right

local CREDITS = {
	{ role = "Created By", name = "Rufus" },
	{ role = "Scripting", name = "Rufus" },
	{ role = "Building", name = "Rufus" },
	{ role = "Sound & Music", name = "Rufus" },
	{ role = "Special Thanks", name = "Claude" },
}

local MUSIC_ID = "rbxassetid://125295792074994" -- Creepy Horror Spooky Ambient
local MUSIC_VOLUME = 0.5 -- at the "FULL" music setting
--// END CONFIG --------------------------------------------------

local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")
local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TeleportService = game:GetService("TeleportService")

local HorrorUI = require(ReplicatedStorage:WaitForChild("HorrorUI"))
local EntityIndexUI = require(ReplicatedStorage:WaitForChild("EntityIndexUI"))
local C, F = HorrorUI.Colors, HorrorUI.Fonts
local make, tween = HorrorUI.make, HorrorUI.tween

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local remotes = ReplicatedStorage:WaitForChild("LobbyRemotes")
local getLobbiesRemote = remotes:WaitForChild("GetLobbies")
local createLobbyRemote = remotes:WaitForChild("CreateLobby")
local joinLobbyRemote = remotes:WaitForChild("JoinLobby")
local leaveLobbyRemote = remotes:WaitForChild("LeaveLobby")
local lobbyUpdatedRemote = remotes:WaitForChild("LobbyUpdated")
local lobbyStatusRemote = remotes:WaitForChild("LobbyStatus")
local startGameRemote = remotes:WaitForChild("StartGame")


--// Scene: core UI the menu replaces, frozen controls (chat and the player list stay)
pcall(function()
	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Health, false)
	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.EmotesMenu, false)
end)
task.spawn(function()
	local ok, controls = pcall(function()
		local module = player:WaitForChild("PlayerScripts", 10):WaitForChild("PlayerModule", 10)
		return require(module):GetControls()
	end)
	if ok and controls then
		controls:Disable()
	end
end)

--// GUI
local old = playerGui:FindFirstChild("LobbyMenuGui")
if old then
	old:Destroy()
end
local gui = make("ScreenGui", {
	Name = "LobbyMenuGui",
	IgnoreGuiInset = true,
	ResetOnSpawn = false,
	DisplayOrder = 100,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, playerGui)

-- ------------------------------------------------------------ background (covers the world)
make("Frame", {
	Name = "Backdrop",
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = C.black,
	BorderSizePixel = 0,
	ZIndex = 1,
}, gui)

-- a failing light: the screen darkens and recovers now and then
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

-- a faint glow in the middle, like a lamp somewhere down the tunnel
local glow = make("Frame", {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.62, 0.45),
	Size = UDim2.fromScale(0.9, 1.1),
	BackgroundColor3 = Color3.fromRGB(46, 36, 32),
	BackgroundTransparency = 0.5,
	BorderSizePixel = 0,
	ZIndex = 2,
}, gui)
make("UIGradient", {
	Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.5, 0.2),
		NumberSequenceKeypoint.new(1, 1),
	}),
}, glow)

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

-- red eyes that open somewhere in the dark now and then
local eyesLayer = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 4 }, gui)

-- film grain and CRT lines over everything
local fx = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 40 }, gui)
HorrorUI.texture(fx, "grain", 0.86, { ZIndex = 1 })
HorrorUI.texture(fx, "scanlines", 0.88, { ZIndex = 2 })

-- the glitch flash used when moving between screens
local glitchLayer = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 45 }, gui)
local glitchBars = {}
for i = 1, 4 do
	glitchBars[i] = make("Frame", { BackgroundColor3 = C.blood, BorderSizePixel = 0, Visible = false }, glitchLayer)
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

-- ------------------------------------------------------------ title column
local menu = make("Frame", { Name = "Menu", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 10 }, gui)

local column = make("Frame", {
	Name = "Column",
	AnchorPoint = Vector2.new(0, 0.5),
	Position = UDim2.new(0.07, 0, 0.5, 0),
	Size = UDim2.fromOffset(640, 726),
	BackgroundTransparency = 1,
	ZIndex = 10,
}, menu)
HorrorUI.autoScale(column, 1080, 0.5, 1.5)

local locTag = HorrorUI.label(column, LOCATION_TAG, F.tech, 14, C.bloodBright, {
	Position = UDim2.fromOffset(4, 0),
	Size = UDim2.fromOffset(500, 18),
	TextTransparency = 1,
})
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
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 1) }),
	}, underline)

	local entry = { btn = btn, num = num, label = label, hot = false }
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
	Size = UDim2.fromOffset(420, 346),
	BackgroundTransparency = 1,
}, column)
local playBtn, playEntry = makeEntry(buttonsBox, "PLAY", 1, 0)
local perksBtn, perksEntry = makeEntry(buttonsBox, "MODIFICATIONS", 2, 66)
local indexBtn, indexEntry = makeEntry(buttonsBox, "ENTITY INDEX", 3, 132)
local settingsBtn, settingsEntry = makeEntry(buttonsBox, "SETTINGS", 4, 198)
local creditsBtn, creditsEntry = makeEntry(buttonsBox, "CREDITS", 5, 264)
local menuEntries = { playEntry, perksEntry, indexEntry, settingsEntry, creditsEntry }
for _, e in ipairs(menuEntries) do
	e.btn.Visible = false
end


-- what lobby you're in, under the entries
local lobbyHint = HorrorUI.label(column, "", F.tech, 14, C.muted, {
	Position = UDim2.fromOffset(4, 606),
	Size = UDim2.fromOffset(600, 18),
})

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

-- ------------------------------------------------------------ panels
local function makePanel(name, heading, tagText, width, height)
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
		Size = UDim2.fromOffset(width, height),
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
	return holder, p, back
end

-- a small sharp button (CREATE, JOIN, START, LEAVE)
local function smallButton(parent, text, props, kind)
	-- kind: "primary" (red), "plain", "off" (greyed out, does nothing)
	local fill = kind == "primary" and C.crimson or C.panel
	local b = make("TextButton", {
		BackgroundColor3 = fill,
		BackgroundTransparency = kind == "primary" and 0.05 or 0.25,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = text,
		FontFace = F.button,
		TextSize = 18,
		TextColor3 = kind == "off" and C.dim or C.text,
		Selectable = kind ~= "off",
		SelectionImageObject = selectionBox,
		ZIndex = 22,
	}, parent)
	for k, v in pairs(props or {}) do
		b[k] = v
	end
	local base = kind == "primary" and C.blood or C.charcoalLight
	local s = HorrorUI.stroke(b, kind == "off" and C.charcoal or base, 1)
	if kind ~= "off" then
		b.MouseEnter:Connect(function()
			HorrorUI.playSound("hover")
			tween(s, 0.15, { Color = C.bloodBright })
			tween(b, 0.15, { TextColor3 = Color3.fromRGB(240, 232, 218) })
		end)
		b.MouseLeave:Connect(function()
			tween(s, 0.2, { Color = base })
			tween(b, 0.2, { TextColor3 = C.text })
		end)
		b.Activated:Connect(function()
			HorrorUI.playSound("click")
			HorrorUI.glitch(b, 0.08)
		end)
	end
	return b
end

-- ---------------------------------------------- lobbies
local LOBBY_W, LOBBY_H = 680, 650
local lobbiesFrame, lobbiesPanel, lobbiesBack = makePanel("Lobbies", "LOBBIES", "// FILE 01  -  EXPEDITIONS", LOBBY_W, LOBBY_H)

HorrorUI.tag(lobbiesPanel, "NEW LOBBY", { Position = UDim2.fromOffset(34, 114), Size = UDim2.fromOffset(200, 14), ZIndex = 21 })
local nameBox = make("TextBox", {
	Position = UDim2.fromOffset(34, 132),
	Size = UDim2.fromOffset(LOBBY_W - 68 - 160, 42),
	BackgroundColor3 = C.panel,
	BackgroundTransparency = 0.1,
	BorderSizePixel = 0,
	ClearTextOnFocus = false,
	Text = "",
	PlaceholderText = "Lobby name (optional)",
	PlaceholderColor3 = C.dim,
	FontFace = F.body,
	TextSize = 18,
	TextColor3 = C.text,
	TextXAlignment = Enum.TextXAlignment.Left,
	ZIndex = 22,
}, lobbiesPanel)
make("UIPadding", { PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12) }, nameBox)
local nameStroke = HorrorUI.stroke(nameBox, C.charcoalLight, 1)
nameBox.Focused:Connect(function()
	tween(nameStroke, 0.15, { Color = C.bloodBright })
end)
nameBox.FocusLost:Connect(function()
	tween(nameStroke, 0.2, { Color = C.charcoalLight })
end)
local createButton = smallButton(lobbiesPanel, "CREATE", {
	Name = "CreateButton",
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.fromOffset(LOBBY_W - 34, 132),
	Size = UDim2.fromOffset(148, 42),
}, "primary")

HorrorUI.tag(lobbiesPanel, "OPEN LOBBIES", { Position = UDim2.fromOffset(34, 190), Size = UDim2.fromOffset(200, 14), ZIndex = 21 })
local listCount = HorrorUI.tag(lobbiesPanel, "", {
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.fromOffset(LOBBY_W - 34, 190),
	Size = UDim2.fromOffset(200, 14),
	TextXAlignment = Enum.TextXAlignment.Right,
	ZIndex = 21,
})
local scroll = make("ScrollingFrame", {
	Position = UDim2.fromOffset(34, 208),
	Size = UDim2.fromOffset(LOBBY_W - 68, 208),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	CanvasSize = UDim2.new(),
	AutomaticCanvasSize = Enum.AutomaticSize.Y,
	ScrollBarThickness = 3,
	ScrollBarImageColor3 = C.blood,
	ZIndex = 21,
}, lobbiesPanel)
make("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, scroll)
make("UIPadding", { PaddingTop = UDim.new(0, 1), PaddingRight = UDim.new(0, 8) }, scroll)

-- your lobby: who's in it and their classes, CLASS, START (host) and LEAVE
local mine = make("Frame", {
	Position = UDim2.fromOffset(34, 428),
	Size = UDim2.fromOffset(LOBBY_W - 68, 122),
	BackgroundColor3 = Color3.fromRGB(26, 10, 10),
	BackgroundTransparency = 0.2,
	BorderSizePixel = 0,
	Visible = false,
	ZIndex = 21,
}, lobbiesPanel)
HorrorUI.stroke(mine, C.blood, 1)
HorrorUI.brackets(mine, C.bloodBright, 8, 1, -4)
HorrorUI.tag(mine, "// YOUR LOBBY", { Position = UDim2.fromOffset(14, 10), Size = UDim2.fromOffset(200, 12), TextColor3 = C.bloodBright, ZIndex = 22 })
local mineName = HorrorUI.label(mine, "", F.heading, 22, C.text, {
	Position = UDim2.fromOffset(14, 24),
	Size = UDim2.new(1, -390, 0, 28),
	TextTruncate = Enum.TextTruncate.AtEnd,
	ZIndex = 22,
})
local mineInfo = HorrorUI.label(mine, "", F.body, 14, C.muted, {
	Position = UDim2.fromOffset(14, 54),
	Size = UDim2.new(1, -390, 0, 34),
	TextWrapped = true,
	TextYAlignment = Enum.TextYAlignment.Top,
	TextTruncate = Enum.TextTruncate.AtEnd,
	ZIndex = 22,
})
-- the class line: who still has to pick (or a message from the class server)
local mineClasses = HorrorUI.label(mine, "", F.techBold, 12, C.bloodBright, {
	Position = UDim2.fromOffset(14, 94),
	Size = UDim2.new(1, -28, 0, 16),
	TextTruncate = Enum.TextTruncate.AtEnd,
	ZIndex = 22,
})
local lobbyClassButton = smallButton(mine, "CLASS", {
	Name = "ClassButton",
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -250, 0, 30),
	Size = UDim2.fromOffset(110, 42),
}, "plain")
local startButton = smallButton(mine, "START", {
	Name = "StartButton",
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -132, 0, 30),
	Size = UDim2.fromOffset(110, 42),
	Visible = false,
}, "primary")
local leaveButton = smallButton(mine, "LEAVE", {
	Name = "LeaveButton",
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -14, 0, 30),
	Size = UDim2.fromOffset(106, 42),
}, "plain")

-- ---------------------------------------------- credits
local creditsFrame, creditsPanel, creditsBack = makePanel("Credits", "CREDITS", "// FILE 05  -  PERSONNEL", 600, 540)
for i, entry in ipairs(CREDITS) do
	local y = 118 + (i - 1) * 58
	HorrorUI.label(creditsPanel, string.upper(entry.role), F.tech, 12, C.muted, { Position = UDim2.fromOffset(34, y), Size = UDim2.fromOffset(500, 16), ZIndex = 21 })
	HorrorUI.label(creditsPanel, entry.name, F.heading, 26, C.text, { Position = UDim2.fromOffset(34, y + 16), Size = UDim2.fromOffset(500, 32), ZIndex = 21 })
end

-- ---------------------------------------------- settings (they follow the player into the game)
local settingsFrame, settingsPanel, settingsBack = makePanel("Settings", "SETTINGS", "// FILE 04  -  CONFIGURATION", 600, 660)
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
		info = "How loud the music on this screen is.",
		options = { { "FULL", 1 }, { "LOW", 0.5 }, { "OFF", 0 } },
	},
}
local settingButtons = {}
for i, s in ipairs(SETTINGS) do
	local y = 122 + (i - 1) * 84
	HorrorUI.label(settingsPanel, s.name, F.heading, 24, C.text, { Position = UDim2.fromOffset(34, y), Size = UDim2.fromOffset(300, 30), ZIndex = 21 })
	HorrorUI.label(settingsPanel, s.info, F.body, 15, C.muted, { Position = UDim2.fromOffset(34, y + 32), Size = UDim2.fromOffset(330, 20), ZIndex = 21 })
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
		opt.Text = "<   " .. s.options[1][1] .. "   >"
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
	opt.Activated:Connect(function()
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

-- ability keys (modifications): click a slot, press a key. Checked and saved by the server
-- (ModificationServer: not a key the game uses, and not the same key for both).
do
	local ModificationConfig = require(ReplicatedStorage:WaitForChild("ModificationConfig"))
	local y0 = 122 + #SETTINGS * 84
	HorrorUI.label(settingsPanel, "ABILITY KEYS", F.heading, 24, C.text, { Position = UDim2.fromOffset(34, y0), Size = UDim2.fromOffset(300, 30), ZIndex = 21 })
	local keyInfo = HorrorUI.label(settingsPanel, "Modification ability slots 1 and 2.", F.body, 15, C.muted, { Position = UDim2.fromOffset(34, y0 + 32), Size = UDim2.fromOffset(330, 20), ZIndex = 21 })
	local keyButtons = {}
	local capturing = nil -- which slot is waiting for a key
	local function keyOf(i)
		local k = player:GetAttribute("ModKey" .. i)
		return ModificationConfig.validKey(k) and k or ModificationConfig.DEFAULT_KEYS[i]
	end
	local function drawKeys()
		for i, b in ipairs(keyButtons) do
			b.Text = capturing == i and "PRESS A KEY..." or ("SLOT %d   [ %s ]"):format(i, keyOf(i))
		end
	end
	local function send(k1, k2)
		local folder = ReplicatedStorage:FindFirstChild("ModRemotes")
		local setKeys = folder and folder:FindFirstChild("SetKeys")
		if not setKeys then
			keyInfo.Text = "Couldn't reach the server, try again"
			return
		end
		local ok, success, message = pcall(setKeys.InvokeServer, setKeys, k1, k2)
		keyInfo.Text = ok and (message or "") or "Couldn't reach the server, try again"
		keyInfo.TextColor3 = (ok and success) and C.muted or C.bloodBright
		drawKeys()
	end
	for i = 1, 2 do
		local b = make("TextButton", {
			Name = "AbilityKey" .. i,
			Position = UDim2.fromOffset(34 + (i - 1) * 182, y0 + 62),
			Size = UDim2.fromOffset(170, 40),
			BackgroundColor3 = C.panel,
			BackgroundTransparency = 0.2,
			AutoButtonColor = false,
			FontFace = F.techBold,
			TextSize = 15,
			TextColor3 = C.text,
			Selectable = true,
			SelectionImageObject = selectionBox,
			ZIndex = 21,
		}, settingsPanel)
		local st = HorrorUI.stroke(b, C.charcoalLight, 1)
		b.MouseEnter:Connect(function()
			HorrorUI.playSound("hover")
			tween(st, 0.15, { Color = C.bloodBright })
		end)
		b.MouseLeave:Connect(function()
			tween(st, 0.2, { Color = C.charcoalLight })
		end)
		b.Activated:Connect(function()
			HorrorUI.playSound("click")
			capturing = capturing ~= i and i or nil
			drawKeys()
		end)
		keyButtons[i] = b
		table.insert(settingButtons, b)
	end
	local reset = make("TextButton", {
		Name = "AbilityKeysDefault",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromOffset(566, y0 + 62),
		Size = UDim2.fromOffset(170, 40),
		BackgroundColor3 = C.panel,
		BackgroundTransparency = 0.2,
		AutoButtonColor = false,
		FontFace = F.techBold,
		TextSize = 14,
		TextColor3 = C.muted,
		Text = "RESTORE  Q / R",
		Selectable = true,
		SelectionImageObject = selectionBox,
		ZIndex = 21,
	}, settingsPanel)
	HorrorUI.stroke(reset, C.charcoalLight, 1)
	reset.Activated:Connect(function()
		HorrorUI.playSound("click")
		capturing = nil
		send(ModificationConfig.DEFAULT_KEYS[1], ModificationConfig.DEFAULT_KEYS[2])
	end)
	table.insert(settingButtons, reset)
	UserInputService.InputBegan:Connect(function(input)
		if not capturing or input.UserInputType ~= Enum.UserInputType.Keyboard then
			return
		end
		local name = input.KeyCode.Name
		local slot = capturing
		capturing = nil
		if name == "Escape" or name == "Backspace" then
			drawKeys() -- (cancelled)
			return
		end
		if not ModificationConfig.validKey(name) then
			keyInfo.Text = name .. " is used by the game: pick another key"
			keyInfo.TextColor3 = C.bloodBright
			drawKeys()
			return
		end
		local k = { keyOf(1), keyOf(2) }
		if k[3 - slot] == name then
			k[3 - slot] = k[slot] -- (taking the other slot's key swaps the two)
		end
		k[slot] = name
		HorrorUI.playSound("click")
		send(k[1], k[2])
	end)
	player:GetAttributeChangedSignal("ModKey1"):Connect(drawKeys)
	player:GetAttributeChangedSignal("ModKey2"):Connect(drawKeys)
	drawKeys()
end

-- ------------------------------------------------------------ music
local music = make("Sound", {
	Name = "AmbientMusic",
	SoundId = MUSIC_ID,
	Volume = MUSIC_VOLUME * HorrorUI.getSetting("Music"),
	Looped = true,
}, gui)
music:Play()
HorrorUI.settingChanged("Music", function(level)
	tween(music, 0.6, { Volume = MUSIC_VOLUME * level })
end)

-- ------------------------------------------------------------ descent (shown while teleporting)
local descent = make("CanvasGroup", {
	Name = "Descent",
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = Color3.new(0, 0, 0),
	BorderSizePixel = 0,
	GroupTransparency = 1,
	Visible = false,
	ZIndex = 200,
}, gui)
HorrorUI.texture(descent, "grain", 0.82, { ZIndex = 1 })
HorrorUI.texture(descent, "scanlines", 0.85, { ZIndex = 2 })
local descentBox = make("Frame", {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(560, 200),
	BackgroundTransparency = 1,
	ZIndex = 5,
}, descent)
HorrorUI.autoScale(descentBox, 1080, 0.55, 1.4)
HorrorUI.tag(descentBox, "// DESCENT IN PROGRESS", {
	Size = UDim2.new(1, 0, 0, 16),
	TextXAlignment = Enum.TextXAlignment.Center,
	TextColor3 = C.bloodBright,
	TextSize = 13,
	ZIndex = 6,
})
HorrorUI.label(descentBox, GAME_TITLE, F.title, 76, C.blood, {
	Position = UDim2.fromOffset(3, 22),
	Size = UDim2.new(1, 0, 0, 86),
	TextXAlignment = Enum.TextXAlignment.Center,
	TextTransparency = 0.5,
	ZIndex = 6,
})
HorrorUI.label(descentBox, GAME_TITLE, F.title, 76, C.text, {
	Position = UDim2.fromOffset(0, 20),
	Size = UDim2.new(1, 0, 0, 86),
	TextXAlignment = Enum.TextXAlignment.Center,
	ZIndex = 7,
})
local descentLine = HorrorUI.label(descentBox, "> OPENING THE WAY DOWN", F.tech, 13, C.muted, {
	Position = UDim2.fromOffset(0, 130),
	Size = UDim2.new(1, 0, 0, 16),
	TextXAlignment = Enum.TextXAlignment.Center,
	ZIndex = 7,
})

-- the same black title card stays up while Roblox moves you to the game place
pcall(function()
	local card = make("ScreenGui", { Name = "DescentCard", IgnoreGuiInset = true, DisplayOrder = 1000 })
	make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BorderSizePixel = 0 }, card)
	local t = HorrorUI.label(card, GAME_TITLE, F.title, 76, C.text, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(600, 90),
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	HorrorUI.label(card, "// DESCENT IN PROGRESS", F.tech, 13, C.bloodBright, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 0.5, -48),
		Size = UDim2.fromOffset(600, 16),
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	t.Name = "Title"
	TeleportService:SetTeleportGui(card)
end)

-- ------------------------------------------------------------ state
local myLobby = nil -- the lobby we're in (from the server), or nil
local openFrame = nil -- the panel showing, or nil for the title
local perksOpen = false
local classOpen = false
local indexOpen = false
local descending = false

-- the Entity Index (the creature archive): its own screen, over the title
local entityIndex = EntityIndexUI.new({ displayOrder = 110 })

local function selectFirst(btn)
	if UserInputService.GamepadEnabled and btn then
		GuiService.SelectedObject = btn
	end
end

local function refreshMenu()
	menu.Visible = openFrame == nil and not perksOpen and not classOpen and not indexOpen and not descending
end

local function perkGui()
	return playerGui:FindFirstChild("ModTerminalGui") -- (the modification terminal: ModTerminalClient)
end
local function setPerks(on)
	local pg = perkGui()
	local ev = pg and pg:FindFirstChild("SetOpen")
	if ev then
		ev:Fire(on)
	end
end
local function setClasses(on)
	local cg = playerGui:FindFirstChild("ClassMenuGui")
	local ev = cg and cg:FindFirstChild("SetOpen")
	if ev then
		ev:Fire(on)
	end
end

local function showPanel(frame, firstButton)
	HorrorUI.playSound("click")
	screenGlitch()
	for _, e in ipairs(entries) do
		e.reset()
	end
	if openFrame then
		openFrame.Visible = false
	end
	if frame then
		setPerks(false)
		setClasses(false)
		entityIndex:close()
	end
	openFrame = frame
	if frame then
		frame.Visible = true
	end
	refreshMenu()
	selectFirst(firstButton)
end

local function backToTitle()
	if openFrame then
		showPanel(nil, playBtn)
	end
end

-- ------------------------------------------------------------ lobby list
local function clearList()
	for _, c in ipairs(scroll:GetChildren()) do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
end

local function lobbyRow(lobby, order)
	local isMine = myLobby ~= nil and myLobby.id == lobby.id
	local isFull = lobby.playerCount >= lobby.maxPlayers
	local row = make("Frame", {
		LayoutOrder = order,
		Size = UDim2.new(1, 0, 0, 56),
		BackgroundColor3 = isMine and Color3.fromRGB(30, 12, 12) or C.panel,
		BackgroundTransparency = 0.15,
		BorderSizePixel = 0,
		ZIndex = 22,
	}, scroll)
	HorrorUI.stroke(row, isMine and C.blood or C.charcoal, 1)
	HorrorUI.label(row, ("%02d"):format(order), F.tech, 12, C.dim, { Position = UDim2.fromOffset(10, 0), Size = UDim2.fromOffset(24, 56), ZIndex = 23 })
	HorrorUI.label(row, lobby.name, F.heading, 20, C.text, {
		Position = UDim2.fromOffset(40, 7),
		Size = UDim2.new(1, -180, 0, 24),
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 23,
	})
	HorrorUI.label(row, ("HOST  %s     %d / %d"):format(string.upper(lobby.hostName), lobby.playerCount, lobby.maxPlayers), F.tech, 11, isFull and C.bloodBright or C.muted, {
		Position = UDim2.fromOffset(40, 32),
		Size = UDim2.new(1, -180, 0, 14),
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 23,
	})
	local label, kind = "JOIN", "primary"
	if isMine then
		label, kind = "JOINED", "off"
	elseif isFull then
		label, kind = "FULL", "off"
	end
	local join = smallButton(row, label, {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -10, 0.5, 0),
		Size = UDim2.fromOffset(110, 36),
		ZIndex = 23,
	}, kind)
	if kind ~= "off" then
		join.Activated:Connect(function()
			joinLobbyRemote:FireServer(lobby.id)
		end)
	end
end

local function drawList(list)
	clearList()
	listCount.Text = #list > 0 and ("%d OPEN"):format(#list) or ""
	if #list == 0 then
		HorrorUI.label(scroll, "No open lobbies yet. Create one.", F.body, 17, C.muted, {
			Size = UDim2.new(1, 0, 0, 40),
			TextXAlignment = Enum.TextXAlignment.Center,
			ZIndex = 22,
		})
		return
	end
	for i, lobby in ipairs(list) do
		lobbyRow(lobby, i)
	end
end

local function fetchList()
	task.spawn(function()
		local ok, list = pcall(getLobbiesRemote.InvokeServer, getLobbiesRemote)
		if ok and typeof(list) == "table" then
			drawList(list)
		end
	end)
end

-- classes in your lobby (from ClassLobbyServer's ClassState): who holds what, who still has to pick
local classState = nil
local classNotice, classNoticeAt = nil, 0
local function classesReady()
	if not (classState and classState.inLobby and classState.group) then
		return false
	end
	for _, m in ipairs(classState.group) do
		if not m.class then
			return false
		end
	end
	return true
end
local function drawClasses()
	if not myLobby then
		return
	end
	local parts, missing = {}, {}
	local group = classState and classState.inLobby and classState.group or {}
	for _, m in ipairs(group) do
		table.insert(parts, ("%s [%s]"):format(m.name, m.class and string.upper(m.class) or "-"))
		if not m.class then
			table.insert(missing, string.upper(m.name))
		end
	end
	local names = #parts > 0 and table.concat(parts, ",  ") or table.concat(myLobby.playerNames, ",  ")
	mineInfo.Text = myLobby.isHost and names or (names .. "   ·   waiting for the host")
	local ready = classesReady()
	if classNotice and os.clock() - classNoticeAt < 4 then
		mineClasses.Text = "> " .. classNotice
		mineClasses.TextColor3 = C.bloodBright
	elseif ready then
		mineClasses.Text = myLobby.isHost and "> EVERYONE HAS A CLASS: READY TO START" or "> EVERYONE HAS A CLASS"
		mineClasses.TextColor3 = C.muted
	else
		mineClasses.Text = "> PICK A CLASS (CLASS BUTTON). WAITING FOR: " .. table.concat(missing, ", ")
		mineClasses.TextColor3 = C.bloodBright
	end
	-- (START looks dead until everyone has a class; the server checks again)
	startButton.TextColor3 = ready and C.text or C.dim
	startButton.BackgroundColor3 = ready and C.crimson or C.panel
end
local function fetchClasses()
	task.spawn(function()
		local remotesFolder = ReplicatedStorage:FindFirstChild("ClassRemotes")
		local get = remotesFolder and remotesFolder:FindFirstChild("GetClassState")
		if get then
			local ok, st = pcall(get.InvokeServer, get)
			if ok and typeof(st) == "table" then
				classState = st
				drawClasses()
			end
		end
	end)
end
task.spawn(function()
	local remotesFolder = ReplicatedStorage:WaitForChild("ClassRemotes", 30)
	local ev = remotesFolder and remotesFolder:WaitForChild("ClassState", 10)
	if ev then
		ev.OnClientEvent:Connect(function(st)
			if typeof(st) ~= "table" then
				return
			end
			classState = st
			if type(st.notice) == "string" and st.notice ~= "" then
				classNotice, classNoticeAt = st.notice, os.clock()
				task.delay(4.1, drawClasses)
			end
			drawClasses()
		end)
	end
end)

local function drawMine()
	if myLobby then
		mine.Visible = true
		mineName.Text = myLobby.name
		local names = table.concat(myLobby.playerNames, ",  ")
		mineInfo.Text = myLobby.isHost and names or (names .. "   ·   waiting for the host")
		startButton.Visible = myLobby.isHost == true
		startButton.Text = "START"
		lobbyHint.Text = ("> IN LOBBY: %s   (%d / 4)"):format(string.upper(myLobby.name), #myLobby.playerNames)
		drawClasses()
		fetchClasses()
	else
		mine.Visible = false
		startButton.Visible = false
		lobbyHint.Text = ""
		setClasses(false)
	end
end

lobbyUpdatedRemote.OnClientEvent:Connect(function(list)
	if typeof(list) ~= "table" then
		return
	end
	-- (if the lobby we think we're in is gone, we're not in it any more)
	if myLobby then
		local still = false
		for _, lobby in ipairs(list) do
			if lobby.id == myLobby.id then
				still = true
			end
		end
		if not still then
			myLobby = nil
			drawMine()
		end
	end
	drawList(list)
end)

lobbyStatusRemote.OnClientEvent:Connect(function(status)
	myLobby = typeof(status) == "table" and status or nil
	drawMine()
	fetchList()
end)

createButton.Activated:Connect(function()
	local name = nameBox.Text
	createLobbyRemote:FireServer(name ~= "" and name or nil)
	nameBox.Text = ""
end)
leaveButton.Activated:Connect(function()
	leaveLobbyRemote:FireServer()
end)
lobbyClassButton.Activated:Connect(function()
	if myLobby then
		setClasses(true)
	end
end)
startButton.Activated:Connect(function()
	if myLobby and myLobby.isHost and startButton.Text == "START" and not classesReady() then
		classNotice, classNoticeAt = "NOT EVERYONE HAS A CLASS YET", os.clock()
		drawClasses()
		task.delay(4.1, drawClasses)
		return
	end
	if myLobby and myLobby.isHost and startButton.Text == "START" then
		startButton.Text = "STARTING"
		startGameRemote:FireServer()
		-- (if the teleport doesn't happen, the button comes back)
		task.delay(12, function()
			if startButton.Text == "STARTING" and not descending then
				startButton.Text = "START"
			end
		end)
	end
end)

-- ------------------------------------------------------------ buttons
playBtn.Activated:Connect(function()
	showPanel(lobbiesFrame, createButton)
	fetchList()
end)
perksBtn.Activated:Connect(function()
	HorrorUI.playSound("click")
	screenGlitch()
	for _, e in ipairs(entries) do
		e.reset()
	end
	setClasses(false)
	setPerks(true)
end)
indexBtn.Activated:Connect(function()
	for _, e in ipairs(entries) do
		e.reset()
	end
	if openFrame then
		openFrame.Visible = false
		openFrame = nil
	end
	setPerks(false)
	setClasses(false)
	screenGlitch()
	entityIndex:open()
end)
entityIndex.OpenChanged.Event:Connect(function(open)
	indexOpen = open
	refreshMenu()
	if not open then
		selectFirst(indexBtn)
	end
end)
settingsBtn.Activated:Connect(function()
	showPanel(settingsFrame, settingButtons[1])
end)
creditsBtn.Activated:Connect(function()
	showPanel(creditsFrame, creditsBack)
end)
for _, b in ipairs({ lobbiesBack, settingsBack, creditsBack }) do
	b.Activated:Connect(backToTitle)
end

-- the modification terminal hides the title while it's open (ModTerminalClient sets its gui's Open attribute)
task.spawn(function()
	local pg = playerGui:WaitForChild("ModTerminalGui", 30)
	if not pg then
		return
	end
	local function onPerks()
		local was = perksOpen
		perksOpen = pg:GetAttribute("Open") == true
		if perksOpen and openFrame then
			openFrame.Visible = false
			openFrame = nil
		end
		if perksOpen then
			entityIndex:close()
			setClasses(false)
		end
		refreshMenu()
		if was and not perksOpen then
			selectFirst(perksBtn)
		end
	end
	pg:GetAttributeChangedSignal("Open"):Connect(onPerks)
	onPerks()
end)

-- the class screen hides the title the same way (ClassMenuClient sets its gui's Open attribute)
task.spawn(function()
	local cg = playerGui:WaitForChild("ClassMenuGui", 30)
	if not cg then
		return
	end
	local function onClasses()
		local was = classOpen
		classOpen = cg:GetAttribute("Open") == true
		refreshMenu()
		if was and not classOpen and openFrame == lobbiesFrame then
			selectFirst(lobbyClassButton)
		end
	end
	cg:GetAttributeChangedSignal("Open"):Connect(onClasses)
	onClasses()
end)

-- keys: M opens the lobbies; B / Backspace goes back (not while typing; not Escape: Roblox's menu)
UserInputService.InputBegan:Connect(function(input, processed)
	if processed or UserInputService:GetFocusedTextBox() or descending or entityIndex:isOpen() or classOpen then
		return -- (the Entity Index and the class screen handle their own B / Backspace)
	end
	if input.KeyCode == Enum.KeyCode.ButtonB or input.KeyCode == Enum.KeyCode.Backspace then
		if openFrame then
			backToTitle()
		elseif perksOpen then
			setPerks(false)
		end
		-- (the class screen closes itself on B / Backspace)
	elseif input.KeyCode == Enum.KeyCode.M then
		if openFrame == lobbiesFrame then
			backToTitle()
		else
			showPanel(lobbiesFrame, createButton)
			fetchList()
		end
	end
end)

-- ------------------------------------------------------------ teleport
local function showDescent(on)
	if on == descending then
		return
	end
	descending = on
	if on then
		if openFrame then
			openFrame.Visible = false
			openFrame = nil
		end
		setPerks(false)
		setClasses(false)
		entityIndex:close()
		descent.Visible = true
		descentLine.Text = "> OPENING THE WAY DOWN"
		tween(descent, 0.6, { GroupTransparency = 0 })
		tween(music, 1.5, { Volume = 0 })
	else
		tween(music, 1, { Volume = MUSIC_VOLUME * HorrorUI.getSetting("Music") })
		tween(descent, 0.4, { GroupTransparency = 1 }).Completed:Connect(function()
			if not descending then
				descent.Visible = false
			end
		end)
		startButton.Text = "START"
	end
	refreshMenu()
end

player.OnTeleport:Connect(function(state)
	if state == Enum.TeleportState.Failed then
		showDescent(false)
	elseif state == Enum.TeleportState.RequestedFromServer or state == Enum.TeleportState.Started or state == Enum.TeleportState.InProgress then
		showDescent(true)
	end
end)
TeleportService.TeleportInitFailed:Connect(function(plr)
	if plr == player then
		showDescent(false)
	end
end)

-- ------------------------------------------------------------ intro animation + ambient life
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
	if not openFrame and not perksOpen and not classOpen and not indexOpen then
		selectFirst(playBtn)
	end
end)

local function eyes()
	local rng = Random.new()
	local x, y = rng:NextNumber(0.55, 0.92), rng:NextNumber(0.18, 0.7)
	local pair = {}
	for i = 0, 1 do
		local e = make("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(x, i == 0 and -9 or 9, y, 0),
			Size = UDim2.fromOffset(7, 3),
			BackgroundColor3 = Color3.fromRGB(200, 24, 20),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ZIndex = 4,
		}, eyesLayer)
		table.insert(pair, e)
	end
	for _, e in ipairs(pair) do
		tween(e, 1.2, { BackgroundTransparency = 0.35 })
	end
	task.wait(rng:NextNumber(1.5, 3))
	for _ = 1, rng:NextInteger(1, 2) do
		for _, e in ipairs(pair) do
			e.BackgroundTransparency = 1
		end
		task.wait(0.1)
		for _, e in ipairs(pair) do
			e.BackgroundTransparency = 0.35
		end
		task.wait(rng:NextNumber(0.4, 1))
	end
	for _, e in ipairs(pair) do
		tween(e, 0.8, { BackgroundTransparency = 1 })
	end
	task.wait(0.9)
	for _, e in ipairs(pair) do
		e:Destroy()
	end
end

task.spawn(function()
	while gui.Parent do
		task.wait(math.random(6, 14))
		if menu.Visible then
			pcall(eyes)
		end
	end
end)

task.spawn(function()
	local rng = Random.new()
	local t0 = os.clock()
	while gui.Parent do
		local t = os.clock() - t0
		titleGhost.Position = UDim2.fromOffset(4 + math.noise(t * 0.7, 1) * 6, 2 + math.noise(t * 0.5, 2) * 2)
		hazeGrad.Offset = Vector2.new(0, math.sin(t * 0.25) * 0.08)
		local secs = math.floor(t)
		readout.Text = ("REC   %02d:%02d:%02d   CAM-01   SIGNAL %d%%"):format(
			secs // 3600,
			(secs // 60) % 60,
			secs % 60,
			math.floor(18 + 9 * (math.noise(t * 0.3, 5) + 0.5))
		)
		recDot.BackgroundTransparency = (math.floor(t * 1.2) % 2 == 0) and 0.1 or 1
		if rng:NextNumber() < 0.012 then
			lamp.BackgroundTransparency = rng:NextNumber(0.35, 0.7)
			tween(lamp, rng:NextNumber(0.1, 0.4), { BackgroundTransparency = 1 })
		end
		if rng:NextNumber() < 0.006 then
			task.spawn(function()
				for _ = 1, rng:NextInteger(2, 4) do
					title.TextTransparency = rng:NextNumber(0.2, 0.8)
					titleGhost.Position += UDim2.fromOffset(rng:NextInteger(-10, 10), 0)
					task.wait(0.04 + rng:NextNumber() * 0.05)
				end
				title.TextTransparency = 0
			end)
		end
		if descending then
			local dots = string.rep(".", math.floor(t * 2) % 4)
			descentLine.Text = "> OPENING THE WAY DOWN" .. dots
		end
		task.wait(1 / 30)
	end
end)

drawMine()
