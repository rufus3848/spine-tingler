--[[
	SPINETINGLER - Perks screen (the LOBBY place)
	------------------------------------------------------------
	SETUP: LocalScript in StarterPlayer > StarterPlayerScripts (the LOBBY place).
	Needs ReplicatedStorage > Progression, ReplicatedStorage > HorrorUI and the PerkServer script.

	- A player card in the top-right corner: level, XP bar, unspent perk points.
	- The title screen's PERKS entry (or the P key) opens the perks screen: your level and
	  progress, your equipped slots, and a card for every perk in Progression.PERKS with its
	  state: locked (level needed), unlock, equip, or equipped (click to take it off). New perks
	  appear here by themselves once they're added to Progression.
	- Other scripts open / close it by firing PerkMenuGui > SetOpen (true / false); the gui's
	  "Open" attribute says whether it's showing (LobbyMenuClient hides the title meanwhile).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")

local Progression = require(ReplicatedStorage:WaitForChild("Progression"))
local HorrorUI = require(ReplicatedStorage:WaitForChild("HorrorUI"))
local C, F = HorrorUI.Colors, HorrorUI.Fonts
local make, tween = HorrorUI.make, HorrorUI.tween

local remotes = ReplicatedStorage:WaitForChild("PerkRemotes")
local getProfile = remotes:WaitForChild("GetProfile")
local perkAction = remotes:WaitForChild("PerkAction")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

--// CONFIG ------------------------------------------------------
local GOLD = Color3.fromRGB(222, 196, 150) -- perk points (a worn, pale gold)
local SCREEN_W, SCREEN_H = 680, 560
--// END CONFIG --------------------------------------------------

local old = playerGui:FindFirstChild("PerkMenuGui")
if old then
	old:Destroy()
end
local gui = make("ScreenGui", {
	Name = "PerkMenuGui",
	ResetOnSpawn = false,
	IgnoreGuiInset = true,
	DisplayOrder = 110, -- above the title screen
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, playerGui)
gui:SetAttribute("Open", false)
local setOpenEvent = make("BindableEvent", { Name = "SetOpen" }, gui)

local selectionBox = make("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) })
HorrorUI.stroke(selectionBox, C.bloodBright, 1)

-- a segmented bar (the XP bars)
local function segBar(parent, props, segments)
	local back = make("Frame", { BackgroundColor3 = Color3.fromRGB(20, 10, 10), BorderSizePixel = 0 }, parent)
	for k, v in pairs(props) do
		back[k] = v
	end
	HorrorUI.stroke(back, C.charcoal, 1)
	local fill = make("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = C.blood, BorderSizePixel = 0, ZIndex = (props.ZIndex or 1) + 1 }, back)
	for n = 1, segments - 1 do
		make("Frame", {
			Position = UDim2.new(n / segments, -1, 0, 0),
			Size = UDim2.new(0, 2, 1, 0),
			BackgroundColor3 = Color3.fromRGB(8, 5, 5),
			BorderSizePixel = 0,
			ZIndex = (props.ZIndex or 1) + 2,
		}, back)
	end
	return back, fill
end

-- a small sharp button
local function button(parent, text, props, style)
	-- style: "primary" (red), "gold" (unlock), "plain", "off" (greyed out)
	local fills = { primary = C.crimson, gold = Color3.fromRGB(34, 26, 16), plain = C.panel, off = C.panel }
	local borders = { primary = C.blood, gold = GOLD, plain = C.charcoalLight, off = C.charcoal }
	local b = make("TextButton", {
		BackgroundColor3 = fills[style],
		BackgroundTransparency = style == "off" and 0.4 or 0.05,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = text,
		FontFace = F.button,
		TextSize = 15,
		TextColor3 = style == "off" and C.dim or (style == "gold" and GOLD or C.text),
		Selectable = style ~= "off",
		SelectionImageObject = selectionBox,
	}, parent)
	for k, v in pairs(props) do
		b[k] = v
	end
	local s = HorrorUI.stroke(b, borders[style], 1)
	if style ~= "off" then
		b.MouseEnter:Connect(function()
			HorrorUI.playSound("hover")
			tween(s, 0.15, { Color = C.bloodBright })
		end)
		b.MouseLeave:Connect(function()
			tween(s, 0.2, { Color = borders[style] })
		end)
	end
	return b
end

--// PLAYER CARD (top right, always visible) -------------------------
local card = HorrorUI.panel(gui, {
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -20, 0, 20),
	Size = UDim2.fromOffset(260, 68),
	BackgroundColor3 = C.black,
	BackgroundTransparency = 0.15,
}, { bracketLength = 7 })
HorrorUI.autoScale(card, 1080, 0.6, 1.4)
local cardBadge = make("Frame", { Position = UDim2.fromOffset(10, 10), Size = UDim2.fromOffset(48, 48), BackgroundColor3 = C.crimson, BorderSizePixel = 0 }, card)
HorrorUI.stroke(cardBadge, C.bloodBright, 1)
local cardBadgeScale = make("UIScale", {}, cardBadge)
HorrorUI.label(cardBadge, "LV", F.tech, 9, C.muted, { Position = UDim2.fromOffset(3, 1), Size = UDim2.fromOffset(20, 10) })
local cardLevel = HorrorUI.label(cardBadge, "1", F.title, 24, C.text, { Size = UDim2.new(1, 0, 1, 4), Position = UDim2.fromOffset(0, 2), TextXAlignment = Enum.TextXAlignment.Center })
HorrorUI.label(card, string.upper(player.DisplayName), F.heading, 17, C.text, {
	Position = UDim2.fromOffset(70, 8),
	Size = UDim2.new(1, -80, 0, 20),
	TextTruncate = Enum.TextTruncate.AtEnd,
})
local _, cardBar = segBar(card, { Position = UDim2.fromOffset(70, 32), Size = UDim2.new(1, -82, 0, 6) }, 12)
local cardXP = HorrorUI.label(card, "", F.tech, 10, C.muted, { Position = UDim2.fromOffset(70, 44), Size = UDim2.new(1, -82, 0, 14) })
local cardPoints = HorrorUI.label(card, "", F.techBold, 10, GOLD, {
	Position = UDim2.fromOffset(70, 44),
	Size = UDim2.new(1, -82, 0, 14),
	TextXAlignment = Enum.TextXAlignment.Right,
})

--// PERKS SCREEN ---------------------------------------------------
local dim = make("Frame", {
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = Color3.new(0, 0, 0),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	Visible = false,
}, gui)

local screen = make("CanvasGroup", {
	Name = "PerksScreen",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.52),
	Size = UDim2.fromOffset(SCREEN_W, SCREEN_H),
	BackgroundColor3 = C.black,
	BackgroundTransparency = 0.08,
	GroupTransparency = 1,
	Visible = false,
}, gui)
HorrorUI.stroke(screen, C.charcoal, 1)
HorrorUI.texture(screen, "scratches", 0.55)
HorrorUI.brackets(screen, C.blood, 12, 1, 5)
make("Frame", { Size = UDim2.new(1, 0, 0, 2), BackgroundColor3 = C.blood, BorderSizePixel = 0, ZIndex = 3 }, screen)
local screenScale = make("UIScale", { Scale = 0.94 }, screen)
local fitScale = HorrorUI.autoScale(gui, 1080, 0.5, 1.3)
fitScale.Parent = nil

HorrorUI.tag(screen, "// FILE 02  -  CONDITIONING", { Position = UDim2.fromOffset(26, 18), Size = UDim2.fromOffset(300, 14), TextColor3 = C.bloodBright })
HorrorUI.label(screen, "PERKS", F.title, 42, C.text, { Position = UDim2.fromOffset(24, 30), Size = UDim2.fromOffset(300, 48) })
HorrorUI.label(screen, "Level up by dying deep in the catacombs. Spend perk points here, and equip perks to take them down with you.", F.body, 14, C.muted, {
	Position = UDim2.fromOffset(190, 40),
	Size = UDim2.new(1, -270, 0, 36),
	TextWrapped = true,
	TextYAlignment = Enum.TextYAlignment.Top,
})
local close = button(screen, "X", {
	Name = "CloseButton",
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -18, 0, 18),
	Size = UDim2.fromOffset(34, 34),
	FontFace = F.techBold,
	TextSize = 15,
}, "plain")
HorrorUI.rule(screen, { Position = UDim2.fromOffset(26, 84), Size = UDim2.new(1, -52, 0, 1) })

-- stats strip: level badge, XP bar, records, points
local strip = make("Frame", { Position = UDim2.fromOffset(24, 96), Size = UDim2.new(1, -48, 0, 70), BackgroundColor3 = C.panel, BackgroundTransparency = 0.2, BorderSizePixel = 0 }, screen)
HorrorUI.stroke(strip, C.charcoal, 1)
local bigBadge = make("Frame", { Position = UDim2.fromOffset(10, 9), Size = UDim2.fromOffset(52, 52), BackgroundColor3 = C.crimson, BorderSizePixel = 0 }, strip)
HorrorUI.stroke(bigBadge, C.bloodBright, 1)
HorrorUI.label(bigBadge, "LEVEL", F.tech, 8, C.muted, { Position = UDim2.fromOffset(3, 1), Size = UDim2.fromOffset(40, 10) })
local bigLevel = HorrorUI.label(bigBadge, "1", F.title, 26, C.text, { Position = UDim2.fromOffset(0, 4), Size = UDim2.fromScale(1, 1), TextXAlignment = Enum.TextXAlignment.Center })
local _, bar = segBar(strip, { Position = UDim2.fromOffset(76, 16), Size = UDim2.new(1, -260, 0, 8) }, 20)
local barText = HorrorUI.label(strip, "", F.tech, 11, C.muted, { Position = UDim2.fromOffset(76, 30), Size = UDim2.new(1, -260, 0, 14) })
local records = HorrorUI.label(strip, "", F.tech, 10, C.dim, { Position = UDim2.fromOffset(76, 47), Size = UDim2.new(1, -260, 0, 14) })
local pointsBox = make("Frame", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -12, 0.5, 0), Size = UDim2.fromOffset(160, 42), BackgroundColor3 = Color3.fromRGB(30, 23, 14), BorderSizePixel = 0 }, strip)
local pointsStroke = HorrorUI.stroke(pointsBox, GOLD, 1, 0.5)
local pointsText = HorrorUI.label(pointsBox, "0 PERK POINTS", F.heading, 17, GOLD, { Size = UDim2.fromScale(1, 1), TextXAlignment = Enum.TextXAlignment.Center })

-- equipped slots
HorrorUI.tag(screen, "EQUIPPED", { Position = UDim2.fromOffset(26, 178), Size = UDim2.fromOffset(200, 14) })
local slotRow = make("Frame", { Position = UDim2.fromOffset(24, 196), Size = UDim2.new(1, -48, 0, 60), BackgroundTransparency = 1 }, screen)
make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, slotRow)

HorrorUI.tag(screen, "ALL PERKS", { Position = UDim2.fromOffset(26, 268), Size = UDim2.fromOffset(200, 14) })
local list = make("ScrollingFrame", {
	Position = UDim2.fromOffset(24, 286),
	Size = UDim2.new(1, -48, 1, -324),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	CanvasSize = UDim2.new(),
	AutomaticCanvasSize = Enum.AutomaticSize.Y,
	ScrollBarThickness = 3,
	ScrollBarImageColor3 = C.blood,
}, screen)
make("UIGridLayout", { CellSize = UDim2.fromOffset(200, 164), CellPadding = UDim2.fromOffset(10, 10), SortOrder = Enum.SortOrder.LayoutOrder }, list)
make("UIPadding", { PaddingTop = UDim.new(0, 2), PaddingLeft = UDim.new(0, 2) }, list)

local toast = HorrorUI.label(screen, "", F.tech, 12, GOLD, {
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -12),
	Size = UDim2.new(1, -40, 0, 18),
	TextXAlignment = Enum.TextXAlignment.Center,
	TextTransparency = 1,
})

--// DRAWING ----------------------------------------------------------
local snap -- the latest profile from the server
local busy = false

local function showToast(msg, good)
	toast.Text = string.upper(msg)
	toast.TextColor3 = good and GOLD or C.bloodBright
	toast.TextTransparency = 0
	task.delay(2.2, function()
		if toast.Text == string.upper(msg) then
			tween(toast, 0.6, { TextTransparency = 1 })
		end
	end)
end

local function drawCard()
	local level = player:GetAttribute("Level") or (snap and snap.level) or 1
	local xp = player:GetAttribute("XP") or 0
	local xpNext = player:GetAttribute("XPNext") or Progression.xpToNext(level)
	local points = player:GetAttribute("PerkPoints") or 0
	if cardLevel.Text ~= tostring(level) and cardLevel.Text ~= "1" then
		cardBadgeScale.Scale = 1.35
		tween(cardBadgeScale, 0.5, { Scale = 1 }, Enum.EasingStyle.Back)
	end
	cardLevel.Text = tostring(level)
	tween(cardBar, 0.5, { Size = UDim2.fromScale(math.clamp(xp / xpNext, 0, 1), 1) })
	cardXP.Text = ("%d / %d XP"):format(xp, xpNext)
	cardPoints.Text = points > 0 and ("%d PT%s"):format(points, points > 1 and "S" or "") or ""
end

local actOn -- (defined below)

local function drawScreen()
	if not snap then
		return
	end
	bigLevel.Text = tostring(snap.level)
	bar.Size = UDim2.fromScale(0, 1)
	tween(bar, 0.7, { Size = UDim2.fromScale(math.clamp(snap.xp / snap.xpNext, 0, 1), 1) })
	barText.Text = ("%d / %d XP TO LEVEL %d"):format(snap.xp, snap.xpNext, snap.level + 1)
	records.Text = ("DEEPEST ROOM %d   /   RUNS %d%s"):format(snap.best, snap.runs, snap.saving and "" or "   /   PROGRESS NOT SAVED")
	pointsText.Text = ("%d PERK POINT%s"):format(snap.perkPoints, snap.perkPoints == 1 and "" or "S")
	pointsStroke.Transparency = snap.perkPoints > 0 and 0 or 0.6

	local owned = {}
	for _, id in ipairs(snap.owned) do
		owned[id] = true
	end

	-- slots: equipped perks, empty slots, then locked ones (unlock every 5 levels)
	for _, c in ipairs(slotRow:GetChildren()) do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
	for i = 1, 4 do
		local id = snap.equipped[i]
		local perk = id and Progression.byId[id]
		local open = i <= snap.slots
		local slot = make("TextButton", {
			LayoutOrder = i,
			Size = UDim2.fromOffset(152, 60),
			BackgroundColor3 = perk and Color3.fromRGB(34, 12, 12) or C.panel,
			BackgroundTransparency = open and 0.1 or 0.5,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Text = "",
			Selectable = perk ~= nil,
			SelectionImageObject = selectionBox,
		}, slotRow)
		HorrorUI.stroke(slot, perk and C.bloodBright or C.charcoal, 1, open and 0 or 0.5)
		HorrorUI.label(slot, tostring(i), F.techBold, 10, perk and C.bloodBright or C.dim, { Position = UDim2.fromOffset(5, 3), Size = UDim2.fromOffset(12, 12) })
		if perk then
			HorrorUI.brackets(slot, C.bloodBright, 6, 1, -3)
			HorrorUI.label(slot, perk.icon, F.body, 24, C.text, { Position = UDim2.fromOffset(12, 0), Size = UDim2.fromOffset(34, 60), TextXAlignment = Enum.TextXAlignment.Center })
			HorrorUI.label(slot, string.upper(perk.name), F.heading, 15, C.text, { Position = UDim2.fromOffset(52, 12), Size = UDim2.new(1, -58, 0, 18), TextTruncate = Enum.TextTruncate.AtEnd })
			HorrorUI.label(slot, "CLICK TO UNEQUIP", F.tech, 9, C.muted, { Position = UDim2.fromOffset(52, 33), Size = UDim2.new(1, -58, 0, 12) })
			slot.Activated:Connect(function()
				actOn("unequip", perk.id, slot)
			end)
		else
			HorrorUI.label(slot, open and "EMPTY SLOT" or ("UNLOCKS AT LV %d"):format(i == 1 and 1 or (i - 1) * 5), F.tech, 10, open and C.muted or C.dim, {
				Size = UDim2.fromScale(1, 1),
				TextXAlignment = Enum.TextXAlignment.Center,
			})
		end
	end

	-- one card per perk
	for _, c in ipairs(list:GetChildren()) do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
	for order, perk in ipairs(Progression.PERKS) do
		local isOwned = owned[perk.id]
		local isEquipped = table.find(snap.equipped, perk.id) ~= nil
		local locked = snap.level < perk.unlock
		local c = make("Frame", { LayoutOrder = order, BackgroundColor3 = isEquipped and Color3.fromRGB(26, 10, 10) or C.panel, BackgroundTransparency = 0.1, BorderSizePixel = 0 }, list)
		local baseBorder = isEquipped and C.blood or C.charcoal
		local stroke = HorrorUI.stroke(c, baseBorder, 1)
		HorrorUI.texture(c, "scratches", 0.7)
		local iconBack = make("Frame", { Position = UDim2.fromOffset(10, 10), Size = UDim2.fromOffset(42, 42), BackgroundColor3 = locked and C.panel or C.crimson, BorderSizePixel = 0 }, c)
		HorrorUI.stroke(iconBack, locked and C.charcoal or C.blood, 1)
		HorrorUI.label(iconBack, perk.icon, F.body, 22, C.text, { Size = UDim2.fromScale(1, 1), TextXAlignment = Enum.TextXAlignment.Center, TextTransparency = locked and 0.6 or 0 })
		HorrorUI.label(c, string.upper(perk.name), F.heading, 17, C.text, {
			Position = UDim2.fromOffset(60, 10),
			Size = UDim2.new(1, -66, 0, 22),
			TextTruncate = Enum.TextTruncate.AtEnd,
			TextTransparency = locked and 0.45 or 0,
		})
		HorrorUI.label(c, ("%d PT%s  /  LV %d"):format(perk.cost, perk.cost == 1 and "" or "S", perk.unlock), F.tech, 10, C.muted, { Position = UDim2.fromOffset(60, 34), Size = UDim2.new(1, -66, 0, 14) })
		HorrorUI.label(c, perk.description, F.body, 13, Color3.fromRGB(190, 182, 170), {
			Position = UDim2.fromOffset(10, 60),
			Size = UDim2.new(1, -20, 0, 52),
			TextWrapped = true,
			TextYAlignment = Enum.TextYAlignment.Top,
		})

		local label, action, style
		if isEquipped then
			label, action, style = "EQUIPPED", "unequip", "plain"
		elseif isOwned then
			label, action, style = "EQUIP", "equip", "primary"
		elseif locked then
			label, style = "LOCKED  /  LEVEL " .. perk.unlock, "off"
		elseif snap.perkPoints >= perk.cost then
			label, action, style = ("UNLOCK  /  %d PT"):format(perk.cost), "buy", "gold"
		else
			label, style = "NOT ENOUGH POINTS", "off"
		end
		local b = button(c, label, { Position = UDim2.new(0, 10, 1, -40), Size = UDim2.new(1, -20, 0, 30) }, style)
		if isEquipped then
			b.TextColor3 = C.bloodBright
		end
		if action then
			b.Activated:Connect(function()
				actOn(action, perk.id, c)
			end)
		end
		c.MouseEnter:Connect(function()
			tween(stroke, 0.15, { Color = isEquipped and C.bloodBright or C.charcoalLight })
		end)
		c.MouseLeave:Connect(function()
			tween(stroke, 0.2, { Color = baseBorder })
		end)
	end
end

-- (InvokeServer returns three values; pcall puts them after `ok`)
actOn = function(action, id, flashTarget)
	if busy then
		return
	end
	busy = true
	HorrorUI.playSound("click")
	local ok, success, message, newSnap = pcall(perkAction.InvokeServer, perkAction, action, id)
	busy = false
	if not ok then
		showToast("Couldn't reach the server, try again", false)
		return
	end
	if newSnap then
		snap = newSnap
		drawScreen()
		drawCard()
	end
	showToast(message or "", success)
	if success and flashTarget and flashTarget.Parent then
		local flash = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = C.bloodBright, BackgroundTransparency = 0.6, BorderSizePixel = 0, ZIndex = 5 }, flashTarget)
		tween(flash, 0.5, { BackgroundTransparency = 1 })
		task.delay(0.55, function()
			flash:Destroy()
		end)
	end
end

local function refresh()
	for _ = 1, 20 do
		local ok, result = pcall(getProfile.InvokeServer, getProfile)
		if ok and result then
			snap = result
			drawScreen()
			drawCard()
			return
		end
		task.wait(0.5)
	end
end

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
		screen.GroupTransparency = 1
		local base = fitScale.Scale
		screenScale.Scale = base * 0.94
		tween(dim, 0.3, { BackgroundTransparency = 0.45 })
		tween(screen, 0.3, { GroupTransparency = 0 })
		tween(screenScale, 0.45, { Scale = base }, Enum.EasingStyle.Back)
		if UserInputService.GamepadEnabled then
			GuiService.SelectedObject = close
		end
		task.spawn(refresh)
	else
		if GuiService.SelectedObject and GuiService.SelectedObject:IsDescendantOf(screen) then
			GuiService.SelectedObject = nil
		end
		tween(dim, 0.2, { BackgroundTransparency = 1 })
		tween(screenScale, 0.2, { Scale = fitScale.Scale * 0.96 })
		tween(screen, 0.2, { GroupTransparency = 1 }).Completed:Connect(function()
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
	if processed or UserInputService:GetFocusedTextBox() then
		return
	end
	if input.KeyCode == Enum.KeyCode.P then
		HorrorUI.playSound("click")
		setOpen(not open)
	end
end)

for _, attr in ipairs({ "Level", "XP", "XPNext", "PerkPoints" }) do
	player:GetAttributeChangedSignal(attr):Connect(drawCard)
end
drawCard()
task.spawn(refresh)
