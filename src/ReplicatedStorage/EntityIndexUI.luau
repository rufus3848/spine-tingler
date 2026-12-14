--[[
	SPINETINGLER - Entity Index screen (the creature archive)
	------------------------------------------------------------
	SETUP: ModuleScript named "EntityIndexUI" in ReplicatedStorage, in BOTH places. Keep the copies
	identical. Needs ReplicatedStorage > HorrorUI, EntityRegistry and EntityModels (the preview models).
	The lobby's title menu (LobbyMenuClient) and the game (EntityIndexClient) each make one with
	EntityIndexUI.new() and give it a button; everything else is in here.

	THE SCREEN: a classified archive. A scrolling grid of large photo cards, one per creature in
	EntityRegistry, each with a name band across it and its habitat at the bottom; hovering (or
	selecting it with a controller) shows OPEN FILE. A card you haven't discovered is a black
	silhouette marked UNDISCOVERED, and it won't open. "DISCOVERED n / N" at the top.
	Opening a card shows its file: the real model in a viewport (drag, swipe or the right stick
	turns it; it turns slowly on its own when left alone), its name, habitat, threat, description,
	behaviour and field notes.
	B / Backspace goes back (file > grid > closed). Works with a mouse, touch and a controller,
	at any screen size (the grid picks 1-4 columns, the file goes side by side or stacked).

	Only the cards on screen draw their viewport, nothing spins except the open file, and the
	whole screen is hidden (nothing rendered) while closed.

	The unlocks are READ from the Player's "EntityIndex" attribute (the server sets it): the
	client never decides what is discovered.

	API
	  local ui = EntityIndexUI.new({ displayOrder = 60, sinkKeys = { Enum.KeyCode.One, ... } })
	  ui:open()  ui:close()  ui:toggle()  ui:isOpen()  ui:back() (true if it handled it)
	  ui:toast(id)                  a small "NEW ENTRY" note for a fresh discovery
	  ui.OpenChanged.Event          fires (isOpen) when it opens or closes
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local RunService = game:GetService("RunService")
local ContextActionService = game:GetService("ContextActionService")

local HorrorUI = require(ReplicatedStorage:WaitForChild("HorrorUI"))
local Registry = require(ReplicatedStorage:WaitForChild("EntityRegistry"))

local C, F = HorrorUI.Colors, HorrorUI.Fonts
local make, tween = HorrorUI.make, HorrorUI.tween

--// CONFIG ------------------------------------------------------
local HEADING_TAG = "// ARCHIVE 13  -  CLASSIFIED SPECIMENS"
local TITLE = "ENTITY INDEX"
local CARD_MIN_WIDTH = 250 -- pixels: the grid fits as many columns of at least this as it can (1-4)
local CARD_ASPECT = 0.95 -- card height = width x this
local PHOTO_BACK = Color3.fromRGB(58, 54, 52) -- the backdrop behind each creature photo
local PHOTO_BACK_EDGE = Color3.fromRGB(16, 14, 14)
local VIEW_FOV = 30
local AUTO_TURN = 12 -- degrees a second the open file's model turns on its own
local AUTO_TURN_AFTER = 2.5 -- seconds after you let go before it starts turning again
local DRAG_SPEED = 0.4 -- degrees per pixel dragged
local STICK_SPEED = 140 -- degrees a second at full right stick
local TOAST_TIME = 4.5 -- seconds the NEW ENTRY note stays up
--// END CONFIG --------------------------------------------------

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local EntityIndexUI = {}
EntityIndexUI.__index = EntityIndexUI

-- "THE BRUTE" -> "T H E   B R U T E" (the wide tracking of a typed case label)
local function spaced(s)
	local out = {}
	for word in string.gmatch(s, "%S+") do
		local letters = {}
		for _, cp in utf8.codes(word) do
			table.insert(letters, utf8.char(cp))
		end
		table.insert(out, table.concat(letters, " "))
	end
	return table.concat(out, "   ")
end

local function modelsFolder()
	return ReplicatedStorage:FindFirstChild(Registry.MODELS_FOLDER)
end

-- a still copy of an entity's preview model, ready for a ViewportFrame (or nil)
local function previewModel(entry)
	local folder = modelsFolder()
	local src = folder and folder:FindFirstChild(entry.model)
	if not src then
		return nil
	end
	local m = src:Clone()
	for _, d in ipairs(m:GetDescendants()) do
		if d:IsA("LuaSourceContainer") or d:IsA("Sound") or d:IsA("Light") or d:IsA("ParticleEmitter") then
			d:Destroy()
		end
	end
	return m
end

-- where a camera looking at `model` goes: yaw/pitch in degrees around the model's middle,
-- far enough back to fit a viewport of width/height `aspect`
local function cameraCF(model, view, aspect, yawOffset, pitchOffset)
	local cf, size = model:GetBoundingBox()
	local centre = cf.Position
	local half = math.tan(math.rad(VIEW_FOV / 2))
	local fitH = (size.Y * 0.5) / half
	local fitW = (math.max(size.X, size.Z) * 0.5) / (half * math.max(aspect, 0.2))
	local dist = math.max(fitH, fitW) * 1.12 / ((view and view.zoom) or 1) + math.max(size.X, size.Z) * 0.5
	local yaw = math.rad(((view and view.yaw) or 180) + (yawOffset or 0))
	local pitch = math.rad(math.clamp(((view and view.pitch) or 0) + (pitchOffset or 0), -70, 70))
	local offset = (CFrame.Angles(0, yaw, 0) * CFrame.Angles(pitch, 0, 0)):VectorToWorldSpace(Vector3.new(0, 0, dist))
	return CFrame.lookAt(centre + offset, centre)
end

local function frameCamera(cam, model, view, aspect, yawOffset, pitchOffset)
	cam.FieldOfView = VIEW_FOV
	cam.CFrame = cameraCF(model, view, aspect, yawOffset, pitchOffset)
	return cam.CFrame
end

-- light from over the viewer's left shoulder, whichever way the camera points
local function lightFor(vp, camCF)
	vp.LightDirection = (camCF.LookVector * 0.7 + camCF.RightVector * 0.45 - camCF.UpVector * 0.6).Unit
end

local function inputKind()
	local last = UserInputService:GetLastInputType()
	if last.Name:sub(1, 7) == "Gamepad" then
		return "gamepad"
	elseif last == Enum.UserInputType.Touch then
		return "touch"
	end
	return "mouse"
end

function EntityIndexUI.new(opts)
	opts = opts or {}
	local self = setmetatable({}, EntityIndexUI)
	self.OpenChanged = Instance.new("BindableEvent")
	self.opened = false
	self.cards = {}
	self.fresh = {} -- ids discovered this session and not opened yet (marked NEW)
	self.sinkKeys = opts.sinkKeys or {}
	self.connections = {}
	self.actionName = "EntityIndexBack_" .. tostring(math.random(1, 1e6))

	local old = playerGui:FindFirstChild("EntityIndexGui")
	if old then
		old:Destroy()
	end
	local gui = make("ScreenGui", {
		Name = "EntityIndexGui",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = opts.displayOrder or 60,
	}, playerGui)
	self.gui = gui

	local selectionBox = make("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) })
	HorrorUI.stroke(selectionBox, C.bloodBright, 2)
	self.selectionBox = selectionBox

	-- ------------------------------------------------------------ the archive (closed: invisible)
	local root = make("Frame", { Name = "Root", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false }, gui)
	self.root = root
	-- a full-screen button behind the panel: swallows clicks, and (Modal) frees the mouse in first person
	local backdrop = make("TextButton", {
		Name = "Backdrop",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		Text = "",
		Modal = true,
		Selectable = false,
	}, root)
	self.backdrop = backdrop

	local panel = HorrorUI.panel(root, {
		Name = "Panel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, -40, 1, -40),
		BackgroundColor3 = C.black,
		BackgroundTransparency = 0.06,
		ZIndex = 2,
	}, { scratchAlpha = 0.82, bracketLength = 14 })
	make("UISizeConstraint", { MaxSize = Vector2.new(1440, 940) }, panel)
	self.panel = panel
	-- film grain and faint scanlines over everything in the panel (kept light)
	local fx = make("Frame", { Name = "FX", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 50 }, panel)
	HorrorUI.texture(fx, "grain", 0.94, { ZIndex = 50 })
	HorrorUI.texture(fx, "scanlines", 0.9, { ZIndex = 51 })

	-- header
	local header = make("Frame", { Name = "Header", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 96), ZIndex = 3 }, panel)
	self.headerTag = HorrorUI.tag(header, HEADING_TAG, {
		Position = UDim2.fromOffset(28, 20),
		Size = UDim2.new(1, -56, 0, 14),
		TextSize = 12,
		TextColor3 = C.bloodBright,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 3,
	})
	self.title = HorrorUI.label(header, TITLE, F.title, 44, C.text, {
		Position = UDim2.fromOffset(26, 34),
		Size = UDim2.new(0.6, 0, 0, 50),
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 3,
	})
	self.counter = HorrorUI.label(header, "", F.techBold, 15, C.text, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -150, 0, 46),
		Size = UDim2.fromOffset(260, 20),
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = 3,
	})
	self.status = HorrorUI.label(header, "", F.tech, 11, C.muted, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -150, 0, 68),
		Size = UDim2.fromOffset(460, 14),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 3,
	})
	self.closeButton = self:smallButton(header, "CLOSE", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -26, 0, 40),
		Size = UDim2.fromOffset(110, 34),
		ZIndex = 4,
	})
	self.closeButton.Activated:Connect(function()
		self:close()
	end)
	HorrorUI.rule(header, { Position = UDim2.new(0, 28, 1, -6), Size = UDim2.new(1, -56, 0, 1), ZIndex = 3 })

	-- footer hints
	self.hint = HorrorUI.label(panel, "", F.tech, 11, C.dim, {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 28, 1, -12),
		Size = UDim2.new(1, -56, 0, 14),
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 3,
	})

	-- the grid of cards
	local scroll = make("ScrollingFrame", {
		Name = "Grid",
		Position = UDim2.fromOffset(20, 104),
		Size = UDim2.new(1, -40, 1, -140),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 4,
		ScrollBarImageColor3 = C.blood,
		ScrollBarImageTransparency = 0.2,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		VerticalScrollBarInset = Enum.ScrollBarInset.ScrollBar,
		Selectable = false,
		ZIndex = 3,
	}, panel)
	self.scroll = scroll
	make("UIPadding", {
		PaddingTop = UDim.new(0, 10),
		PaddingBottom = UDim.new(0, 14),
		PaddingLeft = UDim.new(0, 8),
		PaddingRight = UDim.new(0, 8),
	}, scroll)
	self.grid = make("UIGridLayout", {
		CellPadding = UDim2.fromOffset(22, 22),
		CellSize = UDim2.fromOffset(300, 285),
		SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
	}, scroll)

	for _, entry in ipairs(Registry.ENTRIES) do
		self:makeCard(entry)
	end

	self:makeDetail()
	self:makeToast()

	-- covers the panel and fades away as it opens (the "smooth open")
	self.cover = make("Frame", {
		Name = "Cover",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = C.black,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 60,
		Visible = false,
	}, panel)

	-- keep everything sized for the screen
	local function relayout()
		self:layout()
	end
	panel:GetPropertyChangedSignal("AbsoluteSize"):Connect(relayout)
	scroll:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
		self:cull()
	end)
	scroll:GetPropertyChangedSignal("AbsoluteCanvasSize"):Connect(function()
		self:cull()
	end)

	-- the server's unlocks
	player:GetAttributeChangedSignal(Registry.ATTRIBUTE):Connect(function()
		self:refresh()
	end)
	player:GetAttributeChangedSignal(Registry.STATUS_ATTRIBUTE):Connect(function()
		self:refresh()
	end)
	UserInputService.LastInputTypeChanged:Connect(function()
		self:drawHints()
	end)

	self:refresh()
	task.defer(relayout)
	-- the preview models may replicate a moment after us
	task.spawn(function()
		if not modelsFolder() then
			ReplicatedStorage:WaitForChild(Registry.MODELS_FOLDER, 30)
		end
		self:cull()
	end)
	return self
end

-- ------------------------------------------------------------ small pieces
function EntityIndexUI:smallButton(parent, text, props)
	local b = make("TextButton", {
		BackgroundColor3 = C.panel,
		BackgroundTransparency = 0.2,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = text,
		FontFace = F.button,
		TextSize = 17,
		TextColor3 = C.text,
		Selectable = true,
		SelectionImageObject = self.selectionBox,
	}, parent)
	for k, v in pairs(props or {}) do
		b[k] = v
	end
	local s = HorrorUI.stroke(b, C.charcoalLight, 1)
	local function hot(on)
		if on then
			HorrorUI.playSound("hover")
			tween(s, 0.15, { Color = C.bloodBright })
			tween(b, 0.15, { TextColor3 = Color3.fromRGB(240, 232, 218) })
		else
			tween(s, 0.2, { Color = C.charcoalLight })
			tween(b, 0.2, { TextColor3 = C.text })
		end
	end
	b.MouseEnter:Connect(function()
		hot(true)
	end)
	b.MouseLeave:Connect(function()
		hot(false)
	end)
	b.SelectionGained:Connect(function()
		hot(true)
	end)
	b.SelectionLost:Connect(function()
		hot(false)
	end)
	b.Activated:Connect(function()
		HorrorUI.playSound("click")
	end)
	return b
end

-- ------------------------------------------------------------ cards
function EntityIndexUI:makeCard(entry)
	local card = make("TextButton", {
		Name = entry.id,
		LayoutOrder = entry.order,
		BackgroundColor3 = C.panel,
		BackgroundTransparency = 0,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
		Selectable = true,
		SelectionImageObject = self.selectionBox,
		ClipsDescendants = true,
		ZIndex = 4,
	}, self.scroll)
	local stroke = HorrorUI.stroke(card, C.charcoal, 1)

	-- the "photograph": a dim backdrop, lighter in the middle, the creature in a viewport on it
	local photo = make("Frame", {
		Name = "Photo",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = PHOTO_BACK,
		BorderSizePixel = 0,
		ZIndex = 4,
	}, card)
	make("UIGradient", {
		Rotation = 90,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, PHOTO_BACK_EDGE),
			ColorSequenceKeypoint.new(0.42, PHOTO_BACK),
			ColorSequenceKeypoint.new(1, PHOTO_BACK_EDGE),
		}),
	}, photo)
	local vp = make("ViewportFrame", {
		Name = "View",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Ambient = Color3.fromRGB(120, 112, 108),
		LightColor = Color3.fromRGB(255, 242, 228),
		Visible = false,
		ZIndex = 5,
	}, photo)
	local cam = make("Camera", { FieldOfView = VIEW_FOV }, vp)
	vp.CurrentCamera = cam
	HorrorUI.texture(photo, "scratches", 0.7, { ZIndex = 6 })

	-- dark wash along the bottom, name band across the lower middle, habitat at the bottom
	local shade = make("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BorderSizePixel = 0,
		ZIndex = 7,
	}, card)
	make("UIGradient", {
		Rotation = 90,
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.55),
			NumberSequenceKeypoint.new(0.25, 1),
			NumberSequenceKeypoint.new(0.6, 1),
			NumberSequenceKeypoint.new(1, 0.15),
		}),
	}, shade)

	local band = make("Frame", {
		Name = "NameBand",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.7),
		Size = UDim2.new(1, 0, 0, 40),
		BackgroundColor3 = Color3.fromRGB(6, 5, 6),
		BackgroundTransparency = 0.18,
		BorderSizePixel = 0,
		ZIndex = 8,
	}, card)
	make("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.14, 0.1),
			NumberSequenceKeypoint.new(0.86, 0.1),
			NumberSequenceKeypoint.new(1, 1),
		}),
	}, band)
	local bandRule = make("Frame", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 1),
		Size = UDim2.new(0.7, 0, 0, 1),
		BackgroundColor3 = C.blood,
		BackgroundTransparency = 0.5,
		BorderSizePixel = 0,
		ZIndex = 9,
	}, band)
	local name = HorrorUI.label(band, "", F.heading, 22, C.text, {
		Size = UDim2.fromScale(1, 1),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 9,
	})
	local habitat = HorrorUI.label(card, "", F.tech, 12, C.muted, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -10),
		Size = UDim2.new(1, -20, 0, 16),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 9,
	})
	local fileTag = HorrorUI.label(card, entry.file, F.tech, 11, C.dim, {
		Position = UDim2.fromOffset(12, 10),
		Size = UDim2.fromOffset(120, 14),
		ZIndex = 9,
	})
	local newTag = HorrorUI.label(card, "NEW", F.techBold, 11, C.text, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -10, 0, 8),
		Size = UDim2.fromOffset(44, 18),
		BackgroundColor3 = C.blood,
		BackgroundTransparency = 0.1,
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = false,
		ZIndex = 10,
	})
	-- the hover band across the top: OPEN FILE (or CLASSIFIED for an undiscovered one)
	local hoverBand = make("Frame", {
		Size = UDim2.new(1, 0, 0, 34),
		BackgroundColor3 = Color3.fromRGB(10, 8, 9),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 11,
	}, card)
	local hoverText = HorrorUI.label(hoverBand, "", F.tech, 13, C.text, {
		Size = UDim2.fromScale(1, 1),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextTransparency = 1,
		ZIndex = 12,
	})

	local c = {
		entry = entry,
		card = card,
		stroke = stroke,
		vp = vp,
		cam = cam,
		name = name,
		habitat = habitat,
		fileTag = fileTag,
		newTag = newTag,
		band = band,
		bandRule = bandRule,
		hoverBand = hoverBand,
		hoverText = hoverText,
		model = nil,
		built = false,
		unlocked = false,
		hot = false,
	}
	self.cards[entry.id] = c

	local function hot(on)
		if c.hot == on then
			return
		end
		c.hot = on
		if on then
			HorrorUI.playSound("hover")
			tween(stroke, 0.15, { Color = c.unlocked and C.bloodBright or C.blood })
			tween(hoverBand, 0.2, { BackgroundTransparency = 0.25 })
			tween(hoverText, 0.2, { TextTransparency = 0 })
			tween(bandRule, 0.2, { BackgroundTransparency = 0, Size = UDim2.new(0.86, 0, 0, 1) })
			if c.model and c.unlocked then -- (a slight turn toward you: the only thumbnail that moves)
				tween(cam, 0.7, { CFrame = cameraCF(c.model, entry.view, self:cardAspect(), -12, 0) })
			end
		else
			tween(stroke, 0.2, { Color = C.charcoal })
			tween(hoverBand, 0.25, { BackgroundTransparency = 1 })
			tween(hoverText, 0.2, { TextTransparency = 1 })
			tween(bandRule, 0.25, { BackgroundTransparency = 0.5, Size = UDim2.new(0.7, 0, 0, 1) })
			if c.model then
				tween(cam, 0.5, { CFrame = cameraCF(c.model, entry.view, self:cardAspect(), 0, 0) })
			end
		end
	end
	card.MouseEnter:Connect(function()
		hot(true)
	end)
	card.MouseLeave:Connect(function()
		hot(false)
	end)
	card.SelectionGained:Connect(function()
		hot(true)
	end)
	card.SelectionLost:Connect(function()
		hot(false)
	end)
	card.Activated:Connect(function()
		if c.unlocked then
			HorrorUI.playSound("click")
			self:openDetail(entry.id)
		else
			HorrorUI.playSound("hover")
			HorrorUI.glitch(c.band, 0.14)
		end
	end)
	return c
end

function EntityIndexUI:cardAspect()
	local cell = self.grid.CellSize
	return cell.X.Offset / math.max(1, cell.Y.Offset)
end

-- builds (once) the card's model, and draws it as a photo or a black silhouette
function EntityIndexUI:buildCard(c)
	if not c.built then
		local m = previewModel(c.entry)
		if not m then
			return
		end
		c.built = true
		c.model = m
		m.Parent = c.vp
		frameCamera(c.cam, m, c.entry.view, self:cardAspect(), 0, 0)
		lightFor(c.vp, c.cam.CFrame)
	end
	c.vp.ImageColor3 = c.unlocked and Color3.new(1, 1, 1) or Color3.new(0, 0, 0)
	c.vp.ImageTransparency = c.unlocked and 0 or 0.05
end

-- only the cards on screen draw their viewport
function EntityIndexUI:cull()
	if not self.opened or self.detailOpen then
		for _, c in pairs(self.cards) do
			c.vp.Visible = false
		end
		return
	end
	local top = self.scroll.AbsolutePosition.Y
	local bottom = top + self.scroll.AbsoluteSize.Y
	for _, c in pairs(self.cards) do
		local y = c.card.AbsolutePosition.Y
		local onScreen = y + c.card.AbsoluteSize.Y > top - 20 and y < bottom + 20
		if onScreen then
			self:buildCard(c)
		end
		c.vp.Visible = onScreen and c.built
	end
end

-- ------------------------------------------------------------ unlocks
function EntityIndexUI:unlocked()
	return Registry.parse(player:GetAttribute(Registry.ATTRIBUTE))
end

function EntityIndexUI:refresh()
	local set = self:unlocked()
	local n, total = 0, #Registry.ENTRIES
	for _, entry in ipairs(Registry.ENTRIES) do
		local c = self.cards[entry.id]
		local on = set[entry.id] == true
		if on then
			n += 1
		end
		c.unlocked = on
		c.name.Text = on and spaced(entry.name) or spaced("UNDISCOVERED")
		c.name.TextColor3 = on and C.text or C.dim
		c.habitat.Text = on and string.upper(entry.habitat) or "- - - - - - - -"
		c.hoverText.Text = on and "OPEN FILE" or "CLASSIFIED"
		c.hoverText.TextColor3 = on and C.text or C.bloodBright
		c.newTag.Visible = on and self.fresh[entry.id] == true
		if c.built then
			self:buildCard(c)
		end
	end
	self.counter.Text = ("DISCOVERED  %d / %d"):format(n, total)
	local status = player:GetAttribute(Registry.STATUS_ATTRIBUTE)
	if status == "Offline" then
		self.status.Text = "! ARCHIVE UNREACHABLE: SHOWING THIS SESSION ONLY. RETRYING..."
		self.status.TextColor3 = C.bloodBright
	elseif status == "Ready" then
		self.status.Text = "RECORDS SYNCHRONISED"
		self.status.TextColor3 = C.dim
	else
		self.status.Text = "RETRIEVING RECORDS..."
		self.status.TextColor3 = C.muted
	end
	-- an open file that is somehow no longer unlocked closes
	if self.detailOpen and not set[self.detailId] then
		self:closeDetail()
	end
end

function EntityIndexUI:drawHints()
	local kind = inputKind()
	if self.detailOpen then
		self.hint.Text = kind == "gamepad" and "[RIGHT STICK] TURN     [B] BACK"
			or kind == "touch" and "DRAG THE SPECIMEN TO TURN IT"
			or "DRAG TO TURN     [B] / [BACKSPACE] BACK"
		self.viewHint.Text = kind == "gamepad" and "RIGHT STICK TO TURN" or "DRAG TO TURN"
	else
		self.hint.Text = kind == "gamepad" and "[A] OPEN FILE     [B] CLOSE"
			or kind == "touch" and "TAP A FILE TO OPEN IT"
			or "[CLICK] OPEN FILE     [B] / [BACKSPACE] CLOSE"
	end
end

-- ------------------------------------------------------------ the file (detail view)
function EntityIndexUI:makeDetail()
	local d = make("Frame", {
		Name = "Detail",
		Position = UDim2.fromOffset(20, 104),
		Size = UDim2.new(1, -40, 1, -140),
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 20,
	}, self.panel)
	self.detail = d

	-- the specimen
	local viewBox = make("Frame", {
		Name = "ViewBox",
		BackgroundColor3 = PHOTO_BACK,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		ZIndex = 20,
	}, d)
	make("UIGradient", {
		Rotation = 90,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, PHOTO_BACK_EDGE),
			ColorSequenceKeypoint.new(0.45, PHOTO_BACK),
			ColorSequenceKeypoint.new(1, PHOTO_BACK_EDGE),
		}),
	}, viewBox)
	HorrorUI.stroke(viewBox, C.charcoalLight, 1)
	HorrorUI.brackets(viewBox, C.blood, 12, 1, -5)
	self.viewBox = viewBox
	local vp = make("ViewportFrame", {
		Name = "View",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Ambient = Color3.fromRGB(132, 124, 120),
		LightColor = Color3.fromRGB(255, 244, 232),
		Active = true,
		ZIndex = 21,
	}, viewBox)
	local cam = make("Camera", { FieldOfView = VIEW_FOV }, vp)
	vp.CurrentCamera = cam
	self.detailVP, self.detailCam = vp, cam
	HorrorUI.texture(viewBox, "scratches", 0.75, { ZIndex = 22 })
	self.viewHint = HorrorUI.label(viewBox, "", F.tech, 11, C.muted, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -10),
		Size = UDim2.new(1, -20, 0, 14),
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 23,
	})
	self.viewFile = HorrorUI.label(viewBox, "", F.tech, 11, C.dim, {
		Position = UDim2.fromOffset(12, 10),
		Size = UDim2.new(1, -24, 0, 14),
		ZIndex = 23,
	})

	-- the text
	local info = make("Frame", { Name = "Info", BackgroundTransparency = 1, ZIndex = 20 }, d)
	self.info = info
	self.dFile = HorrorUI.tag(info, "", { Position = UDim2.fromOffset(0, 0), Size = UDim2.new(1, 0, 0, 14), TextSize = 12, TextColor3 = C.bloodBright, ZIndex = 21 })
	self.dName = HorrorUI.label(info, "", F.title, 42, C.text, {
		Position = UDim2.fromOffset(0, 16),
		Size = UDim2.new(1, 0, 0, 50),
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 21,
	})
	HorrorUI.rule(info, { Position = UDim2.fromOffset(0, 70), Size = UDim2.new(1, 0, 0, 1), ZIndex = 21 })
	self.dMeta = HorrorUI.label(info, "", F.tech, 12, C.muted, {
		Position = UDim2.fromOffset(0, 78),
		Size = UDim2.new(1, 0, 0, 30),
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		ZIndex = 21,
	})
	local textScroll = make("ScrollingFrame", {
		Name = "Text",
		Position = UDim2.fromOffset(0, 112),
		Size = UDim2.new(1, 0, 1, -164),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 4,
		ScrollBarImageColor3 = C.blood,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		VerticalScrollBarInset = Enum.ScrollBarInset.ScrollBar,
		Selectable = true,
		SelectionImageObject = self.selectionBox,
		ZIndex = 21,
	}, info)
	self.textScroll = textScroll
	make("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, textScroll)
	make("UIPadding", { PaddingRight = UDim.new(0, 12) }, textScroll)
	self.sections = {}
	for i, s in ipairs({ { "description", "// DESCRIPTION" }, { "behaviour", "// OBSERVED BEHAVIOUR" }, { "lore", "// FIELD NOTES" } }) do
		local head = HorrorUI.tag(textScroll, s[2], {
			LayoutOrder = i * 2 - 1,
			Size = UDim2.new(1, 0, 0, 22),
			TextSize = 12,
			TextColor3 = C.bloodBright,
			TextYAlignment = Enum.TextYAlignment.Bottom,
			ZIndex = 22,
		})
		local body = HorrorUI.label(textScroll, "", F.body, 17, C.text, {
			LayoutOrder = i * 2,
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			TextWrapped = true,
			TextYAlignment = Enum.TextYAlignment.Top,
			LineHeight = 1.12,
			ZIndex = 22,
		})
		if s[1] == "lore" then
			body.TextColor3 = C.muted
		end
		self.sections[s[1]] = { head = head, body = body }
	end
	self.backButton = self:smallButton(info, "<<  BACK", {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 0, 1, -4),
		Size = UDim2.fromOffset(140, 38),
		ZIndex = 22,
	})
	self.backButton.Activated:Connect(function()
		self:closeDetail()
	end)

	-- turning the specimen: drag (mouse / touch) or the right stick
	self.yaw, self.pitch, self.lastTouch = 0, 0, 0
	local dragging, lastPos = nil, nil
	vp.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging, lastPos = input, input.Position
		end
	end)
	UserInputService.InputChanged:Connect(function(input)
		if not dragging or not self.detailOpen then
			return
		end
		local ok = (dragging.UserInputType == Enum.UserInputType.Touch and input == dragging)
			or (dragging.UserInputType == Enum.UserInputType.MouseButton1 and input.UserInputType == Enum.UserInputType.MouseMovement)
		if ok then
			local delta = input.Position - lastPos
			lastPos = input.Position
			self.yaw -= delta.X * DRAG_SPEED
			self.pitch = math.clamp(self.pitch - delta.Y * DRAG_SPEED, -55, 55)
			self.lastTouch = os.clock()
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if dragging and (input == dragging or input.UserInputType == Enum.UserInputType.MouseButton1) then
			dragging = nil
			self.lastTouch = os.clock()
		end
	end)
end

function EntityIndexUI:openDetail(id)
	local entry = Registry.byId[id]
	if not entry or not self:unlocked()[id] then
		return
	end
	self.detailOpen, self.detailId = true, id
	self.fresh[id] = nil
	self.cards[id].newTag.Visible = false
	if self.detailModel then
		self.detailModel:Destroy()
	end
	self.detailModel = previewModel(entry)
	if self.detailModel then
		self.detailModel.Parent = self.detailVP
	end
	self.yaw, self.pitch, self.lastTouch = 0, 0, os.clock()
	self.dFile.Text = entry.file .. "  //  SPECIMEN FILE  //  CLEARANCE: DISCOVERED"
	self.dName.Text = entry.name
	self.dMeta.Text = ("HABITAT  %s          THREAT  %s"):format(string.upper(entry.habitat), entry.threat)
	self.viewFile.Text = entry.file .. "  -  " .. spaced(entry.name)
	self.sections.description.body.Text = entry.description or ""
	self.sections.behaviour.body.Text = entry.behaviour or ""
	self.sections.lore.body.Text = entry.lore or ""
	self.sections.lore.head.Visible = entry.lore ~= nil
	self.sections.lore.body.Visible = entry.lore ~= nil
	self.textScroll.CanvasPosition = Vector2.zero

	self.scroll.Visible = false
	self.detail.Visible = true
	self:cull()
	self:drawHints()
	-- slide in
	self.detail.Position = UDim2.fromOffset(44, 104)
	tween(self.detail, 0.28, { Position = UDim2.fromOffset(20, 104) })
	HorrorUI.glitch(self.dName, 0.14)
	self:updateDetailCamera(0)
	if inputKind() == "gamepad" then
		GuiService.SelectedObject = self.backButton
	end

	if self.detailConn then
		self.detailConn:Disconnect()
	end
	self.detailConn = RunService.RenderStepped:Connect(function(dt)
		self:updateDetailCamera(dt)
	end)
end

function EntityIndexUI:updateDetailCamera(dt)
	local m = self.detailModel
	if not m then
		return
	end
	-- the right stick turns it
	if UserInputService.GamepadEnabled then
		for _, k in ipairs(UserInputService:GetGamepadState(Enum.UserInputType.Gamepad1)) do
			if k.KeyCode == Enum.KeyCode.Thumbstick2 then
				local v = k.Position
				if v.Magnitude > 0.2 then
					self.yaw -= v.X * STICK_SPEED * dt
					self.pitch = math.clamp(self.pitch + v.Y * STICK_SPEED * 0.6 * dt, -55, 55)
					self.lastTouch = os.clock()
				end
			end
		end
	end
	-- left alone, it turns slowly
	if os.clock() - self.lastTouch > AUTO_TURN_AFTER then
		self.yaw += AUTO_TURN * dt
	end
	local box = self.viewBox.AbsoluteSize
	local cf = frameCamera(self.detailCam, m, Registry.byId[self.detailId].view, box.X / math.max(1, box.Y), self.yaw, self.pitch)
	lightFor(self.detailVP, cf)
end

function EntityIndexUI:closeDetail()
	if not self.detailOpen then
		return
	end
	self.detailOpen = false
	if self.detailConn then
		self.detailConn:Disconnect()
		self.detailConn = nil
	end
	if self.detailModel then
		self.detailModel:Destroy()
		self.detailModel = nil
	end
	self.detail.Visible = false
	self.scroll.Visible = true
	self:cull()
	self:drawHints()
	local c = self.cards[self.detailId]
	if inputKind() == "gamepad" and c then
		GuiService.SelectedObject = c.card
	end
end

-- ------------------------------------------------------------ sizes
function EntityIndexUI:layout()
	local size = self.panel.AbsoluteSize
	local w, h = size.X, size.Y
	if w < 10 then
		return
	end
	local compact = w < 760 or h < 520
	-- header
	local headerH = compact and 74 or 96
	self.title.TextSize = compact and 30 or 44
	self.title.Position = UDim2.fromOffset(compact and 16 or 26, compact and 26 or 34)
	self.title.Size = UDim2.new(0.6, 0, 0, compact and 36 or 50)
	self.headerTag.Position = UDim2.fromOffset(compact and 18 or 28, compact and 10 or 20)
	self.closeButton.Size = UDim2.fromOffset(compact and 84 or 110, compact and 30 or 34)
	self.closeButton.Position = UDim2.new(1, compact and -14 or -26, 0, compact and 30 or 40)
	local right = compact and -108 or -150
	self.counter.Position = UDim2.new(1, right, 0, compact and 30 or 46)
	self.counter.TextSize = compact and 12 or 15
	self.counter.Size = UDim2.fromOffset(math.max(120, w * 0.4), 20)
	self.status.Position = UDim2.new(1, right, 0, compact and 50 or 68)
	self.status.Size = UDim2.fromOffset(math.max(120, w * 0.5), 14)
	self.status.TextSize = compact and 9 or 11
	self.panel.Header.Size = UDim2.new(1, 0, 0, headerH)
	local pad = compact and 10 or 20
	local bodyTop = headerH + 8
	local bodyBottom = compact and 28 or 36
	self.scroll.Position = UDim2.fromOffset(pad, bodyTop)
	self.scroll.Size = UDim2.new(1, -pad * 2, 1, -(bodyTop + bodyBottom))
	self.hint.Position = UDim2.new(0, compact and 16 or 28, 1, compact and -8 or -12)
	self.hint.TextSize = compact and 9 or 11

	-- grid: as many columns of at least CARD_MIN_WIDTH as fit (1-4)
	local gap = compact and 12 or 22
	local inner = math.max(100, self.scroll.AbsoluteSize.X - 16 - 6)
	local minW = compact and 180 or CARD_MIN_WIDTH
	local cols = math.clamp(math.floor((inner + gap) / (minW + gap)), 1, 4)
	local cellW = math.floor((inner - gap * (cols - 1)) / cols)
	local cellH = math.floor(cellW * CARD_ASPECT)
	self.grid.CellPadding = UDim2.fromOffset(gap, gap)
	self.grid.CellSize = UDim2.fromOffset(cellW, cellH)
	local nameSize = math.clamp(math.floor(cellW / 14), 14, 26)
	for _, c in pairs(self.cards) do
		c.name.TextSize = nameSize
		c.band.Size = UDim2.new(1, 0, 0, nameSize + 18)
		c.habitat.TextSize = math.clamp(math.floor(cellW / 26), 10, 13)
		if c.model then
			frameCamera(c.cam, c.model, c.entry.view, cellW / math.max(1, cellH), 0, 0)
		end
	end

	-- the file: side by side when there's room, otherwise the specimen above its text
	self.detail.Position = UDim2.fromOffset(pad, bodyTop)
	self.detail.Size = UDim2.new(1, -pad * 2, 1, -(bodyTop + bodyBottom))
	local side = w >= 760
	if side then
		self.viewBox.Position = UDim2.fromOffset(0, 0)
		self.viewBox.Size = UDim2.new(0.5, -14, 1, 0)
		self.info.Position = UDim2.new(0.5, 14, 0, 0)
		self.info.Size = UDim2.new(0.5, -14, 1, 0)
	else
		self.viewBox.Position = UDim2.fromOffset(0, 0)
		self.viewBox.Size = UDim2.new(1, 0, 0.42, 0)
		self.info.Position = UDim2.new(0, 0, 0.42, 10)
		self.info.Size = UDim2.new(1, 0, 0.58, -10)
	end
	local bodySize = compact and 14 or 17
	for _, s in pairs(self.sections) do
		s.body.TextSize = bodySize
	end
	self.dName.TextSize = compact and 28 or 42
	self.dName.Size = UDim2.new(1, 0, 0, compact and 34 or 50)
	local ruleY = compact and 52 or 70
	self.dMeta.Position = UDim2.fromOffset(0, ruleY + 8)
	self.dMeta.TextSize = compact and 10 or 12
	self.textScroll.Position = UDim2.fromOffset(0, ruleY + 40)
	self.textScroll.Size = UDim2.new(1, 0, 1, -(ruleY + 40 + 50))
	for _, child in ipairs(self.info:GetChildren()) do
		if child:IsA("Frame") and child.Size.Y.Offset == 1 then
			child.Position = UDim2.fromOffset(0, ruleY)
		end
	end
	self:cull()
end

-- ------------------------------------------------------------ open / close
function EntityIndexUI:isOpen()
	return self.opened
end

function EntityIndexUI:bindKeys()
	local keys = { Enum.KeyCode.Backspace, Enum.KeyCode.B, Enum.KeyCode.ButtonB }
	for _, k in ipairs(self.sinkKeys) do
		table.insert(keys, k)
	end
	ContextActionService:BindActionAtPriority(self.actionName, function(_, inputState, input)
		if inputState == Enum.UserInputState.Begin and not UserInputService:GetFocusedTextBox() then
			if input.KeyCode == Enum.KeyCode.Backspace or input.KeyCode == Enum.KeyCode.B or input.KeyCode == Enum.KeyCode.ButtonB then
				self:back()
			end
		end
		return Enum.ContextActionResult.Sink -- (gameplay keys do nothing while the archive is open)
	end, false, Enum.ContextActionPriority.High.Value + 500, table.unpack(keys))
end

function EntityIndexUI:open()
	if self.opened then
		return
	end
	self.opened = true
	self.root.Visible = true
	self.backdrop.BackgroundTransparency = 1
	tween(self.backdrop, 0.3, { BackgroundTransparency = 0.35 })
	self.panel.Position = UDim2.new(0.5, 0, 0.5, 18)
	tween(self.panel, 0.32, { Position = UDim2.fromScale(0.5, 0.5) }, Enum.EasingStyle.Quart)
	self.cover.Visible = true
	self.cover.BackgroundTransparency = 0
	tween(self.cover, 0.35, { BackgroundTransparency = 1 }).Completed:Connect(function()
		if self.opened then
			self.cover.Visible = false
		end
	end)
	HorrorUI.playSound("click")
	HorrorUI.glitch(self.title, 0.16)
	self:refresh()
	self:layout()
	self:drawHints()
	self:bindKeys()
	if inputKind() == "gamepad" then
		local first = self.cards[Registry.ENTRIES[1].id]
		GuiService.SelectedObject = first and first.card
	end
	self.OpenChanged:Fire(true)
end

function EntityIndexUI:close()
	if not self.opened then
		return
	end
	self:closeDetail()
	self.opened = false
	ContextActionService:UnbindAction(self.actionName)
	local sel = GuiService.SelectedObject
	if sel and sel:IsDescendantOf(self.gui) then
		GuiService.SelectedObject = nil
	end
	HorrorUI.playSound("click")
	self.cover.Visible = true
	tween(self.backdrop, 0.22, { BackgroundTransparency = 1 })
	tween(self.panel, 0.22, { Position = UDim2.new(0.5, 0, 0.5, 14) }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	tween(self.cover, 0.2, { BackgroundTransparency = 0 }).Completed:Connect(function()
		if not self.opened then
			self.root.Visible = false
			self:cull()
		end
	end)
	self.OpenChanged:Fire(false)
end

function EntityIndexUI:toggle()
	if self.opened then
		self:close()
	else
		self:open()
	end
end

-- B / Backspace: the file first, then the archive. Returns true if it did something.
function EntityIndexUI:back()
	if self.detailOpen then
		self:closeDetail()
		HorrorUI.playSound("click")
		return true
	elseif self.opened then
		self:close()
		return true
	end
	return false
end

-- ------------------------------------------------------------ NEW ENTRY note
function EntityIndexUI:makeToast()
	local t = HorrorUI.panel(self.gui, {
		Name = "Toast",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, -120),
		Size = UDim2.fromOffset(340, 74),
		BackgroundColor3 = C.black,
		BackgroundTransparency = 0.1,
		Visible = false,
		ZIndex = 70,
	}, { border = C.blood, scratchAlpha = 0.8, bracketLength = 8 })
	HorrorUI.autoScale(t, 1080, 0.75, 1.2)
	self.toastFrame = t
	HorrorUI.tag(t, "// NEW ENTRY  -  ENTITY INDEX", { Position = UDim2.fromOffset(14, 10), Size = UDim2.new(1, -28, 0, 14), TextColor3 = C.bloodBright, ZIndex = 71 })
	self.toastName = HorrorUI.label(t, "", F.heading, 24, C.text, { Position = UDim2.fromOffset(14, 26), Size = UDim2.new(1, -28, 0, 28), ZIndex = 71 })
	self.toastHint = HorrorUI.label(t, "", F.tech, 10, C.muted, { Position = UDim2.fromOffset(14, 54), Size = UDim2.new(1, -28, 0, 12), ZIndex = 71 })
	self.toastQueue = {}
end

-- shows a "NEW ENTRY" note for `id` (queued if one is already up). `hint` is the small line under it.
function EntityIndexUI:toast(id, hint)
	local entry = Registry.byId[id]
	if not entry then
		return
	end
	self.fresh[id] = true
	self:refresh()
	table.insert(self.toastQueue, { entry = entry, hint = hint })
	if self.toasting then
		return
	end
	self.toasting = true
	task.spawn(function()
		while #self.toastQueue > 0 do
			local item = table.remove(self.toastQueue, 1)
			local t = self.toastFrame
			self.toastName.Text = spaced(item.entry.name)
			self.toastHint.Text = item.hint or ""
			t.Visible = true
			t.Position = UDim2.new(0.5, 0, 0, -120)
			HorrorUI.playSound("hover")
			tween(t, 0.4, { Position = UDim2.new(0.5, 0, 0, 64) }, Enum.EasingStyle.Quart)
			task.wait(0.45)
			HorrorUI.glitch(self.toastName, 0.18)
			task.wait(TOAST_TIME)
			tween(t, 0.35, { Position = UDim2.new(0.5, 0, 0, -120) }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
			task.wait(0.4)
			t.Visible = false
		end
		self.toasting = false
	end)
end

return EntityIndexUI
