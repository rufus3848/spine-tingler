--[[
	SPINETINGLER - Class menu (the LOBBY place)
	------------------------------------------------------------
	SETUP: LocalScript in StarterPlayer > StarterPlayerScripts (the LOBBY place). Needs
	ReplicatedStorage > HorrorUI, ClassConfig, ClassUI, and the ClassLobbyServer script (which makes
	ReplicatedStorage > ClassRemotes and ClassPreviews).
	Reference copy: lobby/StarterPlayerScripts/ClassMenuClient.client.luau (paste it into the lobby
	place by hand: Rojo doesn't sync lobby/).

	- Only inside a lobby: the CLASS button in the lobby panel (LobbyMenuClient) opens it by firing
	  ClassMenuGui > SetOpen (true / false); the gui's "Open" attribute says whether it's showing. It
	  closes by itself if you leave the lobby. The host can't START until everyone has a class.
	- A card per class: a statue of the class body, its emblem, name, role and abilities, and whether
	  it's free, taken (by whom) or yours. Click a card to take it. Below: who's in your lobby and which
	  class each of them holds.
	- The server decides everything (ClassLobbyServer): this screen only asks and draws what it's told.
	  B / Backspace or X closes it.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local RunService = game:GetService("RunService")

local HorrorUI = require(ReplicatedStorage:WaitForChild("HorrorUI"))
local ClassConfig = require(ReplicatedStorage:WaitForChild("ClassConfig"))
local ClassUI = require(ReplicatedStorage:WaitForChild("ClassUI"))
local C, F = HorrorUI.Colors, HorrorUI.Fonts
local make, tween = HorrorUI.make, HorrorUI.tween

local remotes = ReplicatedStorage:WaitForChild("ClassRemotes")
local chooseRemote = remotes:WaitForChild("ChooseClass")
local stateRemote = remotes:WaitForChild("ClassState")
local getState = remotes:WaitForChild("GetClassState")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

--// CONFIG ------------------------------------------------------
local SCREEN_W, SCREEN_H = 1010, 600
local CARD_W, CARD_H, CARD_GAP = 182, 420, 12
local SPIN_SPEED = 0.25 -- radians a second the class statues turn
--// END CONFIG --------------------------------------------------

local old = playerGui:FindFirstChild("ClassMenuGui")
if old then
	old:Destroy()
end
local gui = make("ScreenGui", {
	Name = "ClassMenuGui",
	ResetOnSpawn = false,
	IgnoreGuiInset = true,
	DisplayOrder = 110, -- above the title screen
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	Enabled = true,
}, playerGui)
gui:SetAttribute("Open", false)
local setOpenEvent = make("BindableEvent", { Name = "SetOpen" }, gui)

local selectionBox = make("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) })
HorrorUI.stroke(selectionBox, C.bloodBright, 1)

local dim = make("Frame", {
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = Color3.new(0, 0, 0),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	Visible = false,
}, gui)

-- (a plain Frame, not a CanvasGroup: the statues are ViewportFrames)
local screen = make("Frame", {
	Name = "ClassScreen",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.52),
	Size = UDim2.fromOffset(SCREEN_W, SCREEN_H),
	BackgroundColor3 = C.black,
	BackgroundTransparency = 0.08,
	BorderSizePixel = 0,
	Visible = false,
}, gui)
HorrorUI.stroke(screen, C.charcoal, 1)
HorrorUI.texture(screen, "scratches", 0.55)
HorrorUI.brackets(screen, C.blood, 12, 1, 5)
make("Frame", { Size = UDim2.new(1, 0, 0, 2), BackgroundColor3 = C.blood, BorderSizePixel = 0, ZIndex = 3 }, screen)
local screenScale = make("UIScale", { Scale = 1 }, screen)
local fitScale = HorrorUI.autoScale(gui, 1080, 0.5, 1.3)
fitScale.Parent = nil
local function fit()
	-- (never wider than the screen)
	local vp = workspace.CurrentCamera.ViewportSize
	return math.min(fitScale.Scale, (vp.X - 40) / SCREEN_W, (vp.Y - 40) / SCREEN_H)
end

HorrorUI.tag(screen, "// FILE 03  -  PERSONNEL", { Position = UDim2.fromOffset(26, 18), Size = UDim2.fromOffset(300, 14), TextColor3 = C.bloodBright })
HorrorUI.label(screen, "CLASS", F.title, 42, C.text, { Position = UDim2.fromOffset(24, 30), Size = UDim2.fromOffset(200, 48) })
HorrorUI.label(screen, "One of each per lobby. Everyone picks one before the host can start; picks lock on the way down.", F.body, 14, C.muted, {
	Position = UDim2.fromOffset(170, 40),
	Size = UDim2.new(1, -250, 0, 36),
	TextWrapped = true,
	TextYAlignment = Enum.TextYAlignment.Top,
})

local close = make("TextButton", {
	Name = "CloseButton",
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -18, 0, 18),
	Size = UDim2.fromOffset(34, 34),
	BackgroundColor3 = C.panel,
	BackgroundTransparency = 0.2,
	AutoButtonColor = false,
	Text = "X",
	FontFace = F.techBold,
	TextSize = 16,
	TextColor3 = C.text,
	SelectionImageObject = selectionBox,
	ZIndex = 5,
}, screen)
local closeStroke = HorrorUI.stroke(close, C.charcoal, 1)
close.MouseEnter:Connect(function()
	tween(closeStroke, 0.15, { Color = C.bloodBright })
end)
close.MouseLeave:Connect(function()
	tween(closeStroke, 0.2, { Color = C.charcoal })
end)

--// CARDS ---------------------------------------------------------
local cardsBox = make("Frame", {
	Position = UDim2.fromOffset(24, 92),
	Size = UDim2.new(1, -48, 0, CARD_H),
	BackgroundTransparency = 1,
}, screen)
make("UIListLayout", {
	FillDirection = Enum.FillDirection.Horizontal,
	HorizontalAlignment = Enum.HorizontalAlignment.Center,
	Padding = UDim.new(0, CARD_GAP),
	SortOrder = Enum.SortOrder.LayoutOrder,
}, cardsBox)

local cards = {} -- [id] = { ... }
local state = { group = {}, locked = false } -- what the server last said
local statues = {} -- { model, cam, base }

local function holderOf(id)
	for _, m in ipairs(state.group or {}) do
		if m.class == id then
			return m
		end
	end
	return nil
end

local function makeCard(id, order)
	local def = ClassConfig.get(id)
	local card = make("TextButton", {
		Name = id,
		LayoutOrder = order,
		Size = UDim2.fromOffset(CARD_W, CARD_H),
		BackgroundColor3 = C.panel,
		BackgroundTransparency = 0.15,
		AutoButtonColor = false,
		Text = "",
		Selectable = true,
		SelectionImageObject = selectionBox,
		ClipsDescendants = false,
	}, cardsBox)
	local stroke = HorrorUI.stroke(card, C.charcoal, 1)
	HorrorUI.texture(card, "scratches", 0.7)
	local brackets, bracketParts = HorrorUI.brackets(card, C.bloodBright, 12, 2, -5)
	brackets.Visible = false

	-- the statue
	local vp = make("ViewportFrame", {
		Position = UDim2.fromOffset(1, 1),
		Size = UDim2.new(1, -2, 0, 170),
		BackgroundColor3 = Color3.fromRGB(10, 8, 9),
		BackgroundTransparency = 0,
		Ambient = Color3.fromRGB(120, 110, 104),
		LightColor = Color3.fromRGB(255, 236, 216),
		LightDirection = Vector3.new(-0.6, -1, -0.8),
		BorderSizePixel = 0,
	}, card)
	make("UIGradient", {
		Rotation = 90,
		Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(120, 90, 90)),
	}, vp)
	local cam = make("Camera", { FieldOfView = 34 }, vp)
	vp.CurrentCamera = cam
	task.spawn(function()
		local previews = ReplicatedStorage:WaitForChild("ClassPreviews", 30)
		local src = previews and previews:WaitForChild(id, 30)
		if src then
			local m = src:Clone()
			m.Parent = vp
			table.insert(statues, { model = m, cam = cam, base = m:GetPivot() })
			cam.CFrame = CFrame.lookAt(Vector3.new(0, 3.3, -11.5), Vector3.new(0, 2.75, 0))
		end
	end)

	-- emblem, name, role
	local iconBox = make("Frame", { Position = UDim2.fromOffset(12, 182), Size = UDim2.fromOffset(24, 24), BackgroundTransparency = 1 }, card)
	local icon = ClassUI.icon(iconBox, id, def.color)
	local name = HorrorUI.label(card, def.name, F.title, 24, C.text, { Position = UDim2.fromOffset(44, 178), Size = UDim2.new(1, -50, 0, 28) })
	HorrorUI.tag(card, "// " .. def.role, { Position = UDim2.fromOffset(12, 210), Size = UDim2.new(1, -20, 0, 12) })
	make("Frame", { Position = UDim2.fromOffset(12, 226), Size = UDim2.new(1, -24, 0, 1), BackgroundColor3 = C.charcoal, BorderSizePixel = 0 }, card)

	-- abilities
	-- (each line has room for three rows of text)
	local y = 234
	for _, line in ipairs(def.abilities) do
		HorrorUI.label(card, "- " .. line, F.body, 13, C.text, {
			Position = UDim2.fromOffset(12, y),
			Size = UDim2.new(1, -20, 0, 46),
			TextWrapped = true,
			TextYAlignment = Enum.TextYAlignment.Top,
		})
		y += 50
	end
	HorrorUI.label(card, def.blurb, F.body, 12, C.dim, {
		Position = UDim2.fromOffset(12, y + 2),
		Size = UDim2.new(1, -20, 0, 44),
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
	})

	-- status bar at the bottom: AVAILABLE / TAKEN BY ... / SELECTED
	local statusBar = make("Frame", {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 1, 1, -1),
		Size = UDim2.new(1, -2, 0, 30),
		BackgroundColor3 = C.black,
		BackgroundTransparency = 0.2,
		BorderSizePixel = 0,
	}, card)
	local status = HorrorUI.label(statusBar, "", F.techBold, 11, C.muted, {
		Size = UDim2.fromScale(1, 1),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})

	local c = { card = card, stroke = stroke, brackets = brackets, status = status, statusBar = statusBar, name = name, icon = icon, def = def, hot = false }
	cards[id] = c

	local function hover(on)
		c.hot = on
		if on then
			HorrorUI.playSound("hover")
		end
		c.redraw()
	end
	card.MouseEnter:Connect(function()
		hover(true)
	end)
	card.MouseLeave:Connect(function()
		hover(false)
	end)
	card.SelectionGained:Connect(function()
		hover(true)
	end)
	card.SelectionLost:Connect(function()
		hover(false)
	end)
	card.Activated:Connect(function()
		HorrorUI.playSound("click")
		local h = holderOf(id)
		if state.locked then
			return
		end
		if h and not h.you then
			HorrorUI.glitch(status, 0.18)
			return
		end
		chooseRemote:FireServer(id)
	end)

	c.redraw = function()
		local h = holderOf(id)
		local mine = h and h.you
		local takenBy = h and not h.you
		c.brackets.Visible = mine == true
		c.stroke.Color = mine and C.bloodBright or (c.hot and not takenBy and C.blood or C.charcoal)
		c.card.BackgroundColor3 = mine and Color3.fromRGB(28, 12, 12) or C.panel
		c.name.TextColor3 = takenBy and C.muted or C.text
		ClassUI.recolor(c.icon, takenBy and C.dim or def.color)
		if mine then
			c.status.Text = state.locked and "LOCKED IN" or "SELECTED"
			c.status.TextColor3 = C.text
			c.statusBar.BackgroundColor3 = C.crimson
		elseif takenBy then
			c.status.Text = "TAKEN  ·  " .. string.upper(h.name)
			c.status.TextColor3 = C.bloodBright
			c.statusBar.BackgroundColor3 = C.black
		else
			c.status.Text = c.hot and "> TAKE THIS CLASS" or "AVAILABLE"
			c.status.TextColor3 = c.hot and C.text or C.muted
			c.statusBar.BackgroundColor3 = C.black
		end
	end
	c.redraw()
	return c
end

for i, id in ipairs(ClassConfig.ORDER) do
	makeCard(id, i)
end

--// YOUR LOBBY -----------------------------------------------------
local lobbyLine = HorrorUI.label(screen, "", F.tech, 12, C.muted, {
	Position = UDim2.fromOffset(28, 92 + CARD_H + 16),
	Size = UDim2.new(1, -56, 0, 16),
	TextTruncate = Enum.TextTruncate.AtEnd,
})
local noticeLabel = HorrorUI.label(screen, "", F.techBold, 13, C.bloodBright, {
	Position = UDim2.fromOffset(28, 92 + CARD_H + 38),
	Size = UDim2.new(1, -56, 0, 18),
	TextTransparency = 1,
})

local noticeToken = 0
local function showNotice(text)
	noticeToken += 1
	local my = noticeToken
	noticeLabel.Text = "> " .. text
	noticeLabel.TextTransparency = 0
	HorrorUI.glitch(noticeLabel, 0.15)
	task.delay(3, function()
		if noticeToken == my then
			tween(noticeLabel, 0.6, { TextTransparency = 1 })
		end
	end)
end

local function drawLobby()
	local parts = {}
	for _, m in ipairs(state.group or {}) do
		local def = ClassConfig.get(m.class)
		table.insert(parts, ("%s%s  %s"):format(m.you and "YOU " or "", string.upper(m.name), def and ("[" .. def.name .. "]") or "[NO CLASS]"))
	end
	lobbyLine.Text = "YOUR LOBBY   " .. table.concat(parts, "     ")
end

local function apply(s)
	if type(s) ~= "table" then
		return
	end
	state = s
	for _, c in pairs(cards) do
		c.redraw()
	end
	drawLobby()
	if type(s.notice) == "string" and s.notice ~= "" then
		showNotice(s.notice)
	end
	if s.inLobby == false and gui:GetAttribute("Open") then
		setOpenEvent:Fire(false) -- (left the lobby: no class screen)
	end
end
stateRemote.OnClientEvent:Connect(apply)

local function refresh()
	local ok, s = pcall(getState.InvokeServer, getState)
	if ok then
		apply(s)
	end
end

-- the statues turn slowly
RunService.RenderStepped:Connect(function()
	if not screen.Visible then
		return
	end
	local a = os.clock() * SPIN_SPEED
	for _, st in ipairs(statues) do
		if st.model.Parent then
			st.model:PivotTo(st.base * CFrame.Angles(0, math.sin(a) * 0.6, 0))
		end
	end
end)

--// OPEN / CLOSE ---------------------------------------------------
local open = false
local function setOpen(on)
	if on == open then
		return
	end
	open = on
	gui:SetAttribute("Open", on)
	if on then
		screen.Visible = true
		dim.Visible = true
		local base = fit()
		screenScale.Scale = base * 0.94
		tween(dim, 0.3, { BackgroundTransparency = 0.45 })
		tween(screenScale, 0.45, { Scale = base }, Enum.EasingStyle.Back)
		if UserInputService.GamepadEnabled then
			GuiService.SelectedObject = cards[ClassConfig.ORDER[1]].card
		end
		task.spawn(refresh)
	else
		if GuiService.SelectedObject and GuiService.SelectedObject:IsDescendantOf(screen) then
			GuiService.SelectedObject = nil
		end
		tween(dim, 0.2, { BackgroundTransparency = 1 })
		tween(screenScale, 0.2, { Scale = fit() * 0.96 }).Completed:Connect(function()
			if not open then
				screen.Visible = false
				dim.Visible = false
			end
		end)
	end
end

setOpenEvent.Event:Connect(function(on)
	setOpen(on == true)
end)
close.Activated:Connect(function()
	HorrorUI.playSound("click")
	setOpen(false)
end)
UserInputService.InputBegan:Connect(function(input, processed)
	if processed or UserInputService:GetFocusedTextBox() or not open then
		return
	end
	if input.KeyCode == Enum.KeyCode.ButtonB or input.KeyCode == Enum.KeyCode.Backspace then
		setOpen(false)
	end
end)
workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
	if open then
		screenScale.Scale = fit()
	end
end)

task.spawn(refresh)
