--[[
	SPINETINGLER - The headquarters (each player's screen)
	------------------------------------------------------------
	LocalScript in StarterPlayer > StarterPlayerScripts. Works with StagingService (server) and the hall
	HeadquartersBuilder builds. Nothing to set up by hand.

	While the player's InStaging attribute is set (the server puts them in the headquarters):
	- the hall's air and sounds; one lamp stutters, the red warning lights breathe;
	- the stations (pressed with E / X / a tap): the CLASS BAYS, the equipment CABINETS and the quartermaster's
	  COUNTER (both open this menu on the right page), the OBJECTIVE BOARD, and the FIELD TERMINAL to report
	  ready. This screen writes their signs for this player; the server decides what a press does;
	- you walk and look around normally (first person). The PREPARATION menu (TAB, or the button; Select
	  on a controller) frees the mouse and holds the camera still while it's open; it has one tab per feature:
	    CLASS  the five classes, who holds which (one player per class), yours marked
	    EQUIPMENT  what you own and what you take down with you
	    SHOP   the quartermaster: equipment, upgrades, supplies and curios, paid in FUNDS
	    OBJECTIVES  this expedition's three
	    DIFFICULTY  your vote (one each, changeable until the team is ready); the votes per tier and
	                who cast them; locks when the hole opens (most votes, a tie goes to the easier one)
	  New features later = a new entry in TABS below (and a handler in StagingService);
	- the TEAM bar at the bottom: everyone here, their class and READY / PREPARING, and the
	  READY button (Y on a controller). Class and gear can't change while you're ready.
	When the whole team is ready (ReplicatedStorage StagingState = "AllReady"): THE TEAM IS READY,
	a deep boom, the hole glows red, the screen goes black, and IntroCutsceneClient takes over (this
	screen waits for the cutscene's own black screen before it removes itself, so nothing shows in
	between). Every request goes to the server (StagingAction), which checks it; this screen only
	draws what the server says (player attributes Class, StagingReady, Bring, Gear..., Money).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local Lighting = game:GetService("Lighting")
local SoundService = game:GetService("SoundService")
local StarterGui = game:GetService("StarterGui")
local ProximityPromptService = game:GetService("ProximityPromptService")
local CollectionService = game:GetService("CollectionService")

local HorrorUI = require(ReplicatedStorage:WaitForChild("HorrorUI"))
local UIState = require(ReplicatedStorage:WaitForChild("UIState"))
local ClassConfig = require(ReplicatedStorage:WaitForChild("ClassConfig"))
local ClassUI = require(ReplicatedStorage:WaitForChild("ClassUI"))
local EquipmentConfig = require(ReplicatedStorage:WaitForChild("EquipmentConfig"))
local ObjectiveConfig = require(ReplicatedStorage:WaitForChild("ObjectiveConfig"))
local DifficultyConfig = require(ReplicatedStorage:WaitForChild("DifficultyConfig"))
local QuotaConfig = require(ReplicatedStorage:WaitForChild("QuotaConfig"))
local Story = require(ReplicatedStorage:WaitForChild("StoryConfig"))
local StoryCutscene = require(ReplicatedStorage:WaitForChild("StoryCutscene"))
local C, F = HorrorUI.Colors, HorrorUI.Fonts
local make, tween, label = HorrorUI.make, HorrorUI.tween, HorrorUI.label

--// CONFIG ------------------------------------------------------
local LOCATION = Story.OFFICE
local TITLE = "HEADQUARTERS"
local SUBTITLE = "Pick a class, take your equipment, read the board, then report ready."
local TOGGLE_KEYS = { [Enum.KeyCode.Tab] = true, [Enum.KeyCode.ButtonSelect] = true }
local READY_KEYS = { [Enum.KeyCode.ButtonY] = true }
local FADE_AFTER_ALL_READY = 2.2 -- seconds after THE TEAM IS READY before the screen goes black (server waits 3)

-- the menu's tabs, in order (add new preparation features here)
local TABS = {
	{ id = "class", label = "CLASS" },
	{ id = "gear", label = "EQUIPMENT" },
	{ id = "shop", label = "SHOP", plain = true }, -- (plain: lays itself out, no scrolling list)
	{ id = "objectives", label = "OBJECTIVES" },
	{ id = "difficulty", label = "DIFFICULTY" },
}

-- the hall's air on this screen only (put back when the headquarters is left)
local AIR = {
	Ambient = Color3.fromRGB(52, 48, 46),
	OutdoorAmbient = Color3.fromRGB(52, 48, 46),
	Brightness = 0, -- (no sun or moon: it's underground)
	ClockTime = 0,
	FogStart = 0,
	FogEnd = 100000,
}
local FOG = { Density = 0.22, Offset = 0, Color = Color3.fromRGB(58, 50, 44), Decay = Color3.fromRGB(26, 20, 18), Glare = 0, Haze = 1 }
-- the tomb's own screen effects, switched off up here and back on when the street is left
local HIDE_EFFECTS = { "TombGrade", "TombFocus" }

-- sounds (free, Creator Store: ProSoundEffects unless noted)
local SOUNDS = {
	hall = { id = "rbxassetid://9125742262", volume = 0.14 }, -- air moving through the building
	engine = { id = "rbxassetid://86237059218057", volume = 0.035 }, -- a generator, somewhere behind the walls
	hole = { id = "rbxassetid://9125742111", volume = 0.5 }, -- cold air breathing out of the hole (at the hole)
	boom = { id = "rbxassetid://9113551995", volume = 0.9 }, -- the team is ready
}
--// END CONFIG --------------------------------------------------

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local remote = ReplicatedStorage:WaitForChild("StagingAction")

local function serverNow()
	return workspace:GetServerTimeNow()
end

local function getControls()
	local ok, controls = pcall(function()
		local ps = player:FindFirstChildOfClass("PlayerScripts")
		local module = ps and ps:FindFirstChild("PlayerModule")
		return module and require(module):GetControls()
	end)
	return ok and controls or nil
end

local function setResetButton(on)
	task.spawn(function()
		for _ = 1, 10 do
			if pcall(StarterGui.SetCore, StarterGui, "ResetButtonCallback", on) then
				return
			end
			task.wait(0.5)
		end
	end)
end

local function parseList(s)
	local t = {}
	for id in string.gmatch(s or "", "[^,]+") do
		table.insert(t, id)
	end
	return t
end

--// THE SCREEN ----------------------------------------------------
local active = false

local function run()
	if active then
		return
	end
	active = true
	UIState.set(UIState.Staging)
	local cleanup = {} -- functions run when the street is left
	local conns = {}
	local function conn(c)
		table.insert(conns, c)
		return c
	end

	local gui = make("ScreenGui", {
		Name = "SpinetinglerStaging",
		IgnoreGuiInset = true,
		ResetOnSpawn = false,
		DisplayOrder = 60,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, playerGui)
	local black = make("Frame", {
		Name = "Black",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BorderSizePixel = 0,
		ZIndex = 100,
	}, gui)

	--// camera, controls, core UI
	local cam = workspace.CurrentCamera
	local function hookCamera()
		local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		if hum then
			cam.CameraType = Enum.CameraType.Custom
			cam.CameraSubject = hum
			hum.AutoRotate = true
		end
	end
	hookCamera()
	conn(player.CharacterAdded:Connect(function(char)
		char:WaitForChild("Humanoid", 5)
		hookCamera()
	end))
	local controls = getControls()
	if controls then
		controls:Enable()
	end
	pcall(function()
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.All, true)
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Health, false)
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
	end)
	setResetButton(false) -- (a reset up here would down you: Health 0 means DOWN in this game)

	--// the night air
	local saved = {}
	for k, v in pairs(AIR) do
		saved[k] = Lighting[k]
		Lighting[k] = v
	end
	local atmo = make("Atmosphere", { Name = "StagingAir" })
	for k, v in pairs(FOG) do
		atmo[k] = v
	end
	local oldAtmos = {}
	for _, a in ipairs(Lighting:GetChildren()) do
		if a:IsA("Atmosphere") then
			table.insert(oldAtmos, a)
			a.Parent = nil
		end
	end
	atmo.Parent = Lighting
	local grade = make("ColorCorrectionEffect", { Name = "StagingGrade", Saturation = -0.3, Contrast = 0.06, TintColor = Color3.fromRGB(212, 222, 240) }, Lighting)
	local hidden = {}
	for _, name in ipairs(HIDE_EFFECTS) do
		local e = Lighting:FindFirstChild(name)
		if e and e:IsA("PostEffect") and e.Enabled then
			e.Enabled = false
			table.insert(hidden, e)
		end
	end
	local baseplate = workspace:FindFirstChild("Baseplate")
	local baseplateWas = baseplate and baseplate.Transparency
	if baseplate then
		baseplate.Transparency = 1 -- (on this screen only: it hangs in the sky somewhere)
	end
	-- (IntroCutsceneClient waits for this to go before it saves the lighting it puts back in the tomb)
	Lighting:SetAttribute("StagingAir", true)
	local airRestored = false
	local function restoreAir()
		if airRestored then
			return
		end
		airRestored = true
		for k, v in pairs(saved) do
			Lighting[k] = v
		end
		atmo:Destroy()
		grade:Destroy()
		for _, e in ipairs(hidden) do
			e.Enabled = true
		end
		for _, a in ipairs(oldAtmos) do
			a.Parent = Lighting
		end
		if baseplate and baseplate.Parent then
			baseplate.Transparency = baseplateWas
		end
		Lighting:SetAttribute("StagingAir", nil)
	end
	table.insert(cleanup, restoreAir)

	--// sounds
	local soundFolder = make("Folder", { Name = "StagingSounds" }, SoundService)
	local function loop(def, parent, rolloff)
		local s = make("Sound", { SoundId = def.id, Looped = true, Volume = 0 }, parent or soundFolder)
		if rolloff then
			s.RollOffMode = Enum.RollOffMode.InverseTapered
			s.RollOffMinDistance = rolloff[1]
			s.RollOffMaxDistance = rolloff[2]
		end
		s:Play()
		tween(s, 3, { Volume = def.volume })
		return s
	end
	loop(SOUNDS.hall)
	make("EqualizerSoundEffect", { HighGain = -20, MidGain = -8, LowGain = 2 }, loop(SOUNDS.engine)) -- (through a wall)
	local menuOpen = false -- (the PREPARATION menu; set further down)
	local allReady = false -- (the whole team is ready: nothing can change any more)
	local storyOn = false -- (the opening cutscene is on this screen: StoryCutscene)
	local refreshStations -- (the stations' signs, defined further down)
	local dirty = true -- (redraw soon)
	local function mark()
		dirty = true
	end
	local street = workspace:FindFirstChild("IntroStreet")
	local holePart = street and street:FindFirstChild("HoleMouth")
	if holePart then
		loop(SOUNDS.hole, holePart, { 6, 60 })
	end
	table.insert(cleanup, function()
		for _, s in ipairs(soundFolder:GetDescendants()) do
			if s:IsA("Sound") then
				tween(s, 0.6, { Volume = 0 })
			end
		end
		for _, s in ipairs(holePart and holePart:GetChildren() or {}) do
			if s:IsA("Sound") then
				s:Destroy()
			end
		end
		task.delay(0.7, function()
			soundFolder:Destroy()
		end)
	end)

	--// one tired lamp stutters, the warning lights breathe
	conn(RunService.Heartbeat:Connect(function()
		local t = os.clock()
		for i, holder in ipairs(CollectionService:GetTagged("HeadquartersFlicker")) do
			local l = holder:FindFirstChildWhichIsA("Light")
			if l then
				l.Enabled = math.noise(t * 5, i * 7.3) > -0.38
			end
		end
		for i, holder in ipairs(CollectionService:GetTagged("HeadquartersWarning")) do
			local l = holder:FindFirstChildWhichIsA("Light")
			if l then
				l.Brightness = 0.7 + 0.5 * math.sin(t * 1.6 + i)
			end
		end
	end))

	--// LAYOUT ------------------------------------------------------
	local root = make("Frame", { Name = "Root", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 }, gui)

	-- top left: where you are
	local header = make("Frame", { Position = UDim2.fromOffset(34, 30), Size = UDim2.fromOffset(560, 110), BackgroundTransparency = 1 }, root)
	HorrorUI.autoScale(header, 1080, 0.6, 1.3)
	HorrorUI.tag(header, LOCATION, { Size = UDim2.new(1, 0, 0, 14), TextColor3 = C.bloodBright, TextSize = 12 })
	local again = ReplicatedStorage:GetAttribute("StagingAgain") -- (back from Layer 2: Entrance: go on, or go home)
	label(header, again and "YOU MADE IT BACK" or TITLE, F.title, 44, C.text, { Position = UDim2.fromOffset(0, 16), Size = UDim2.new(1, 0, 0, 50) })
	label(header, again and Story.AFTER_WELL .. " Or leave for the lobby with what you carry." or SUBTITLE, F.body, 16, C.muted, { Position = UDim2.fromOffset(0, 66), Size = UDim2.new(1, 0, 0, 20) })
	HorrorUI.rule(header, { Position = UDim2.fromOffset(0, 92), Size = UDim2.fromOffset(300, 1) })

	-- the notice line (top middle)
	local toast = make("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 34),
		Size = UDim2.fromOffset(460, 34),
		BackgroundColor3 = C.panel,
		BackgroundTransparency = 1,
		FontFace = F.techBold,
		TextSize = 14,
		TextColor3 = C.text,
		TextTransparency = 1,
		Text = "",
		ZIndex = 40,
	}, root)
	local toastStroke = HorrorUI.stroke(toast, C.blood, 1, 1)
	HorrorUI.autoScale(toast, 1080, 0.6, 1.3)
	local toastToken = 0
	local function notify(text)
		toastToken += 1
		local my = toastToken
		toast.Text = text
		tween(toast, 0.15, { TextTransparency = 0, BackgroundTransparency = 0.15 })
		tween(toastStroke, 0.15, { Transparency = 0 })
		HorrorUI.glitch(toast, 0.12)
		task.delay(2.6, function()
			if toastToken == my and toast.Parent then
				tween(toast, 0.4, { TextTransparency = 1, BackgroundTransparency = 1 })
				tween(toastStroke, 0.4, { Transparency = 1 })
			end
		end)
	end
	conn(remote.OnClientEvent:Connect(function(kind, text)
		if kind == "notice" and type(text) == "string" then
			notify(text)
		end
	end))

	local function send(action, value)
		HorrorUI.playSound("click")
		remote:FireServer(action, value)
	end

	--// THE PREPARATION MENU (right) ---------------------------------
	local menu = HorrorUI.panel(root, {
		Name = "Menu",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -30, 0.46, 0),
		Size = UDim2.fromOffset(700, 640),
		ZIndex = 10,
	})
	HorrorUI.autoScale(menu, 1080, 0.6, 1.3)
	HorrorUI.tag(menu, "// PREPARATION", { Position = UDim2.fromOffset(16, 10), Size = UDim2.new(1, -32, 0, 14), TextColor3 = C.bloodBright, ZIndex = 11 })
	local closeBtn = make("TextButton", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -8, 0, 2), Size = UDim2.fromOffset(120, 28), BackgroundTransparency = 1, FontFace = F.tech, TextSize = 12, TextColor3 = C.muted, TextXAlignment = Enum.TextXAlignment.Right, ZIndex = 12,
		Text = UserInputService.PreferredInput == Enum.PreferredInput.Touch and "CLOSE  X" or UserInputService.PreferredInput == Enum.PreferredInput.Gamepad and "[B] CLOSE" or "[TAB] CLOSE" }, menu)
	local tabBar = make("Frame", { Position = UDim2.fromOffset(16, 30), Size = UDim2.new(1, -32, 0, 34), BackgroundTransparency = 1, ZIndex = 11 }, menu)
	make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, tabBar)
	local pages = make("Frame", { Position = UDim2.fromOffset(16, 74), Size = UDim2.new(1, -32, 1, -90), BackgroundTransparency = 1, ZIndex = 11, ClipsDescendants = true }, menu)

	local tabButtons, tabPages, tabRefresh = {}, {}, {}
	local currentTab = nil
	local function showTab(id)
		currentTab = id
		for tid, b in pairs(tabButtons) do
			local on = tid == id
			b.TextColor3 = on and C.text or C.muted
			b.BackgroundColor3 = on and C.crimson or C.black
			tabPages[tid].Visible = on
		end
		if tabPages[id]:IsA("ScrollingFrame") then
			tabPages[id].CanvasPosition = Vector2.zero -- (each tab opens at the top)
		end
	end

	-- a clickable card (sharp, thin border). Returns the button and its stroke.
	local function card(parent, height, order)
		local b = make("TextButton", {
			Size = UDim2.new(1, -8, 0, height),
			BackgroundColor3 = C.black,
			BackgroundTransparency = 0.25,
			AutoButtonColor = false,
			Text = "",
			LayoutOrder = order,
			ZIndex = 12,
		}, parent)
		local s = HorrorUI.stroke(b, C.charcoal, 1)
		b.MouseEnter:Connect(function()
			if b.Active then
				HorrorUI.playSound("hover")
				b.BackgroundTransparency = 0.05
			end
		end)
		b.MouseLeave:Connect(function()
			b.BackgroundTransparency = 0.25
		end)
		return b, s
	end

	local function scrollPage(id)
		local page = make("ScrollingFrame", {
			Name = id,
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ScrollBarThickness = 3,
			ScrollBarImageColor3 = C.blood,
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
			CanvasSize = UDim2.new(),
			Visible = false,
			ZIndex = 11,
		}, pages)
		make("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, page)
		return page
	end

	local function myReady()
		return player:GetAttribute("StagingReady") == true
	end

	--// CLASS tab
	local builders = {}
	builders.class = function(page)
		local head = label(page, "", F.heading, 18, C.text, { Size = UDim2.new(1, -8, 0, 24), LayoutOrder = 0, ZIndex = 12 })
		local cards = {}
		for i, id in ipairs(ClassConfig.ORDER) do
			local def = ClassConfig.get(id)
			local b, stroke = card(page, 112, i)
			local stripe = make("Frame", { Size = UDim2.new(0, 3, 1, 0), BackgroundColor3 = def.color, BorderSizePixel = 0, ZIndex = 13 }, b)
			local iconBox = make("Frame", { Position = UDim2.fromOffset(14, 14), Size = UDim2.fromOffset(40, 40), BackgroundTransparency = 1, ZIndex = 13 }, b)
			ClassUI.icon(iconBox, id, def.color, 13)
			label(b, def.name, F.title, 22, C.text, { Position = UDim2.fromOffset(66, 8), Size = UDim2.new(1, -180, 0, 26), ZIndex = 13 })
			label(b, def.role, F.tech, 11, C.muted, { Position = UDim2.fromOffset(66, 34), Size = UDim2.new(1, -180, 0, 14), ZIndex = 13 })
			label(b, def.blurb, F.body, 13, C.muted, { Position = UDim2.fromOffset(66, 50), Size = UDim2.new(1, -78, 0, 18), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 13 })
			label(b, "+ " .. table.concat(def.abilities, "\n+ "), F.tech, 11, C.text, { Position = UDim2.fromOffset(66, 70), Size = UDim2.new(1, -78, 0, 36), TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top, TextTransparency = 0.15, ZIndex = 13 })
			local status = label(b, "", F.techBold, 11, C.muted, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 12), Size = UDim2.fromOffset(150, 14), TextXAlignment = Enum.TextXAlignment.Right, ZIndex = 13 })
			b.Activated:Connect(function()
				if b.Active then
					send("class", id)
				end
			end)
			cards[id] = { b = b, stroke = stroke, status = status, stripe = stripe }
		end
		return function()
			local holders = {}
			for _, p in ipairs(Players:GetPlayers()) do
				local c = p:GetAttribute("Class")
				if c and p ~= player then
					holders[c] = p
				end
			end
			local mine = player:GetAttribute("Class")
			local def = ClassConfig.get(mine)
			head.Text = "CURRENT CLASS:  " .. (def and def.name or "NONE") .. (player:GetAttribute("StagingPicked") and "" or "  (NOT PICKED YET)")
			for id, c in pairs(cards) do
				local other = holders[id]
				local picked = player:GetAttribute("StagingPicked") == true
				if id == mine and picked then
					c.status.Text = "■ SELECTED"
					c.status.TextColor3 = C.bloodBright
					c.stroke.Color = C.bloodBright
					c.b.Active = false
				elseif id == mine then
					c.status.Text = myReady() and "ASSIGNED" or "ASSIGNED: CONFIRM"
					c.status.TextColor3 = C.bloodBright
					c.stroke.Color = C.blood
					c.b.Active = not myReady()
				elseif other then
					c.status.Text = "TAKEN: " .. string.upper(other.DisplayName)
					c.status.TextColor3 = C.dim
					c.stroke.Color = C.charcoal
					c.b.Active = false
				else
					c.status.Text = myReady() and "LOCKED (READY)" or "AVAILABLE"
					c.status.TextColor3 = C.muted
					c.stroke.Color = C.charcoal
					c.b.Active = not myReady()
				end
				local dimmed = other ~= nil and id ~= mine
				for _, d in ipairs(c.b:GetDescendants()) do
					if d:IsA("TextLabel") and d ~= c.status then
						d.TextTransparency = dimmed and 0.6 or 0
					end
				end
				c.stripe.BackgroundTransparency = dimmed and 0.7 or 0
			end
		end
	end

	--// EQUIPMENT tab: what comes with you, and what you own for good
	local function money(n)
		local str = tostring(math.floor(n)):reverse():gsub("(%d%d%d)", "%1,"):reverse()
		return "£" .. (str:sub(1, 1) == "," and str:sub(2) or str)
	end
	local function tierOf(def)
		return def.attr and player:GetAttribute(def.attr) or def.from or 0
	end
	local function onLoan(id)
		return id == "camera" and tierOf(EquipmentConfig.byId.camera) < 1 and ReplicatedStorage:GetAttribute("CameraLoan") == true
	end
	local function itemIcon(parent, props)
		local img = make("ImageLabel", { BackgroundTransparency = 1, ScaleType = Enum.ScaleType.Fit, ZIndex = 13 }, parent)
		for k, v in pairs(props) do
			img[k] = v
		end
		return img
	end
	-- the item's picture at `tier` (some of the older things have none: their first letter instead)
	local function drawIcon(img, letter, def, tier)
		local cell, sheet = EquipmentConfig.icon(def, tier), EquipmentConfig.ICONS
		local loot = QuotaConfig.lootById[def.id]
		cell = cell or (loot and loot.icon)
		img.Image = cell and sheet.image or ""
		if cell then
			img.ImageRectSize = Vector2.one * sheet.cell
			img.ImageRectOffset = Vector2.new(cell[1], cell[2]) * sheet.cell
		end
		letter.Text = cell and "" or def.name:sub(1, 1)
	end
	local function toolCount()
		local n = 0
		for _, c in ipairs({ player:FindFirstChildOfClass("Backpack") or false, player.Character or false }) do
			for _, t in ipairs(c and c:GetChildren() or {}) do
				n += t:IsA("Tool") and 1 or 0
			end
		end
		return n
	end
	local openItem -- (set by the shop tab: shows one item)

	builders.gear = function(page)
		local head = label(page, "", F.heading, 18, C.text, { Size = UDim2.new(1, -8, 0, 24), LayoutOrder = 0, ZIndex = 12 })
		local kit = label(page, "", F.tech, 12, C.muted, { Size = UDim2.new(1, -8, 0, 32), TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top, LayoutOrder = 1, ZIndex = 12 })
		local cards = {}
		local function row(def, order, height)
			local b, stroke = card(page, height, order)
			local img = itemIcon(b, { Position = UDim2.fromOffset(10, (height - 56) / 2), Size = UDim2.fromOffset(56, 56) })
			local letter = label(b, "", F.title, 30, C.dim, { Position = UDim2.fromOffset(10, 0), Size = UDim2.new(0, 56, 1, 0), TextXAlignment = Enum.TextXAlignment.Center, ZIndex = 13 })
			label(b, def.name, F.title, 20, C.text, { Position = UDim2.fromOffset(80, 8), Size = UDim2.new(1, -250, 0, 24), ZIndex = 13 })
			local detail = label(b, "", F.body, 13, C.muted, { Position = UDim2.fromOffset(80, 32), Size = UDim2.new(1, -94, 0, height - 38), TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top, ZIndex = 13 })
			local status = label(b, "", F.techBold, 12, C.muted, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 12), Size = UDim2.fromOffset(160, 14), TextXAlignment = Enum.TextXAlignment.Right, ZIndex = 13 })
			cards[def.id] = { b = b, stroke = stroke, status = status, detail = detail, def = def, img = img, letter = letter }
			return b
		end
		HorrorUI.tag(page, "// BRING WITH YOU", { Size = UDim2.new(1, -8, 0, 14), LayoutOrder = 2, TextColor3 = C.bloodBright, ZIndex = 12 })
		HorrorUI.tag(page, "// PERMANENT UPGRADES", { Size = UDim2.new(1, -8, 0, 14), LayoutOrder = 20, TextColor3 = C.bloodBright, ZIndex = 12 })
		for i, def in ipairs(EquipmentConfig.SHOP) do
			if def.carry or def.kind == "gear" then
				local b = row(def, (def.carry and 2 or 20) + i, def.carry and 78 or 66)
				b.Activated:Connect(function()
					if def.carry and (tierOf(def) > 0 or onLoan(def.id)) then
						if not myReady() then
							send("toggleGear", def.id)
						else
							notify("CANCEL READY TO CHANGE EQUIPMENT")
						end
					else
						openItem(def.id) -- (not owned, or an upgrade: the quartermaster has it)
					end
				end)
			end
		end
		return function()
			local bring = parseList(player:GetAttribute("Bring"))
			head.Text = ("CARRYING:  %d / %d SLOTS"):format(toolCount(), EquipmentConfig.slots(player))
			kit.Text = ("EVERYONE HAS AN AXE AND A FLASHLIGHT. MEDKITS: %d (THEY TAKE NO SLOT). FLASK, CAMERA AND BEAR TAKE ONE EACH."):format(player:GetAttribute("Medkits") or ClassConfig.medkits(player:GetAttribute("Class")))
			for id, c in pairs(cards) do
				local tier, def = tierOf(c.def), c.def
				drawIcon(c.img, c.letter, def, tier)
				if def.carry then
					local loan = onLoan(id)
					local owned, taken = tier > 0 or loan, table.find(bring, id) ~= nil
					c.detail.Text = loan and ("On loan for this expedition's objective: %d photographs. Buy your own for %d."):format(EquipmentConfig.CAMERA.loan, EquipmentConfig.CAMERA.film) or def.blurb
					c.status.Text = not owned and "NOT OWNED: SHOP" or taken and "■ BRINGING IT" or loan and "BORROW IT" or "LEFT HERE"
					c.status.TextColor3 = taken and C.bloodBright or C.muted
					c.stroke.Color = taken and C.bloodBright or C.charcoal
				else
					local next = EquipmentConfig.nextPrice(id, tier)
					c.detail.Text = def.stats[tier] or ""
					c.status.Text = (tier > def.from and ("TIER %d"):format(tier - def.from) or "STANDARD") .. (next and "   " .. money(next) or "   MAX")
				end
			end
		end
	end

	--// SHOP tab: the quartermaster (EquipmentConfig.SHOP, bought with FUNDS through ShopService)
	builders.shop = function(page)
		local head = label(page, "", F.title, 26, C.text, { Size = UDim2.new(1, 0, 0, 28), ZIndex = 12 })
		local bar = make("Frame", { Position = UDim2.fromOffset(0, 34), Size = UDim2.new(1, 0, 0, 30), BackgroundTransparency = 1, ZIndex = 12 }, page)
		make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, bar)
		local list = make("ScrollingFrame", { Position = UDim2.fromOffset(0, 74), Size = UDim2.new(0, 330, 1, -74), BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 3, ScrollBarImageColor3 = C.blood, AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), ZIndex = 11 }, page)
		make("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, list)
		local side = make("Frame", { Position = UDim2.fromOffset(344, 74), Size = UDim2.new(1, -344, 1, -74), BackgroundColor3 = C.black, BackgroundTransparency = 0.25, BorderSizePixel = 0, ZIndex = 11 }, page)
		HorrorUI.stroke(side, C.charcoal, 1)

		local shown, category = EquipmentConfig.SHOP[1].id, EquipmentConfig.CATEGORIES[1]
		local rows, catButtons = {}, {}
		for i, cat in ipairs(EquipmentConfig.CATEGORIES) do
			local b = make("TextButton", { Size = UDim2.fromOffset(150, 28), BackgroundColor3 = C.black, AutoButtonColor = false, FontFace = F.button, TextSize = 15, TextColor3 = C.muted, Text = cat, LayoutOrder = i, ZIndex = 12 }, bar)
			HorrorUI.stroke(b, C.charcoal, 1)
			b.Activated:Connect(function()
				HorrorUI.playSound("click")
				category = cat
				for _, def in ipairs(EquipmentConfig.SHOP) do
					if def.cat == cat then
						shown = def.id
						break
					end
				end
				list.CanvasPosition = Vector2.zero
				tabRefresh.shop()
			end)
			catButtons[cat] = b
		end
		for i, def in ipairs(EquipmentConfig.SHOP) do
			local b, stroke = card(list, 60, i)
			local img = itemIcon(b, { Position = UDim2.fromOffset(6, 6), Size = UDim2.fromOffset(48, 48) })
			local letter = label(b, "", F.title, 26, C.dim, { Position = UDim2.fromOffset(6, 0), Size = UDim2.new(0, 48, 1, 0), TextXAlignment = Enum.TextXAlignment.Center, ZIndex = 13 })
			label(b, def.name, F.title, 19, C.text, { Position = UDim2.fromOffset(64, 7), Size = UDim2.new(1, -70, 0, 24), ZIndex = 13 })
			local note = label(b, "", F.tech, 12, C.muted, { Position = UDim2.fromOffset(64, 33), Size = UDim2.new(1, -150, 0, 14), ZIndex = 13 })
			local price = label(b, "", F.techBold, 14, C.text, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 32), Size = UDim2.fromOffset(90, 16), TextXAlignment = Enum.TextXAlignment.Right, ZIndex = 13 })
			b.Activated:Connect(function()
				HorrorUI.playSound("click")
				shown = def.id
				tabRefresh.shop()
			end)
			rows[def.id] = { b = b, stroke = stroke, img = img, letter = letter, note = note, price = price, def = def }
		end

		-- the one you're looking at
		local dImg = itemIcon(side, { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 12), Size = UDim2.fromOffset(128, 128) })
		local dLetter = label(side, "", F.title, 80, C.dim, { Position = UDim2.fromOffset(0, 12), Size = UDim2.new(1, 0, 0, 128), TextXAlignment = Enum.TextXAlignment.Center, ZIndex = 13 })
		local dName = label(side, "", F.title, 28, C.text, { Position = UDim2.fromOffset(16, 146), Size = UDim2.new(1, -32, 0, 32), TextXAlignment = Enum.TextXAlignment.Center, ZIndex = 13 })
		local dBlurb = label(side, "", F.body, 15, C.muted, { Position = UDim2.fromOffset(16, 180), Size = UDim2.new(1, -32, 0, 62), TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Center, TextYAlignment = Enum.TextYAlignment.Top, ZIndex = 13 })
		local dNow = label(side, "", F.tech, 13, C.muted, { Position = UDim2.fromOffset(16, 250), Size = UDim2.new(1, -32, 0, 50), TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top, ZIndex = 13 })
		local dNext = label(side, "", F.techBold, 13, C.text, { Position = UDim2.fromOffset(16, 304), Size = UDim2.new(1, -32, 0, 54), TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top, ZIndex = 13 })
		local buy = make("TextButton", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 16, 1, -16), Size = UDim2.new(1, -32, 0, 50), BackgroundColor3 = C.crimson, AutoButtonColor = false, FontFace = F.title, TextSize = 24, TextColor3 = C.text, Text = "", ZIndex = 13 }, side)
		local buyStroke = HorrorUI.stroke(buy, C.bloodBright, 1)
		buy.Activated:Connect(function()
			if buy.Active then
				send("buy", shown)
			end
		end)

		function openItem(id)
			if EquipmentConfig.byId[id] then
				shown, category = id, EquipmentConfig.byId[id].cat
			end
			showTab("shop")
			tabRefresh.shop()
		end
		return function()
			local funds = player:GetAttribute("Money") or 0
			head.Text = "FUNDS   " .. money(funds)
			for cat, b in pairs(catButtons) do
				b.TextColor3 = cat == category and C.text or C.muted
				b.BackgroundColor3 = cat == category and C.crimson or C.black
			end
			local function owned(def, tier)
				if def.kind == "gear" then
					return def.carry and (tier > 0 and "OWNED" or "NOT OWNED") or (tier > def.from and "TIER " .. (tier - def.from) or "STANDARD")
				elseif def.kind == "stock" then
					return "YOU HAVE " .. tier
				elseif def.id == "medkit" then
					return "YOU HAVE " .. (player:GetAttribute("Medkits") or 0)
				end
				return "THIS EXPEDITION ONLY"
			end
			for id, r in pairs(rows) do
				local def, tier = r.def, tierOf(r.def)
				local cost = EquipmentConfig.nextPrice(id, tier)
				r.b.Visible = def.cat == category
				drawIcon(r.img, r.letter, def, tier + 1)
				r.note.Text = owned(def, tier)
				r.price.Text = cost and money(cost) or def.kind == "stock" and "FULL" or def.carry and "" or "MAX"
				r.price.TextColor3 = cost and funds >= cost and C.text or C.dim
				r.stroke.Color = id == shown and C.bloodBright or C.charcoal
			end
			local def = EquipmentConfig.byId[shown]
			local tier = tierOf(def)
			local cost = EquipmentConfig.nextPrice(shown, tier)
			drawIcon(dImg, dLetter, def, cost and tier + 1 or tier)
			dName.Text, dBlurb.Text = def.name, def.blurb
			local loot = QuotaConfig.lootById[shown]
			if def.stats then
				dNow.Text = "NOW:  " .. (def.stats[tier] or "-")
				dNext.Text = cost and "NEXT:  " .. (def.stats[tier + 1] or "-") or "NOTHING BETTER EXISTS."
			else
				dNow.Text = owned(def, tier)
				dNext.Text = loot and "Worth " .. money(def.price * EquipmentConfig.CURIO_WORTH) .. " if you carry it out." or def.kind == "stock" and "Pays only the one who brought it." or "Takes a slot. Gone when the expedition ends."
				if shown == "medkit" then
					dNext.Text = "Takes no slot. A revive uses one."
				end
			end
			local can = cost ~= nil and funds >= cost
			buy.Text = not cost and (def.kind == "stock" and "ENOUGH OF THOSE" or "OWNED") or can and ((def.kind == "gear" and not def.carry) and "UPGRADE  " or "BUY  ") .. money(cost) or money(cost - funds) .. " SHORT"
			buy.Active = can
			buy.BackgroundColor3 = can and C.crimson or C.black
			buy.TextColor3 = can and C.text or C.dim
			buyStroke.Color = can and C.bloodBright or C.charcoal
		end
	end

	--// OBJECTIVES tab: this expedition's three (the same as on the big board)
	builders.objectives = function(page)
		label(page, "THIS EXPEDITION", F.heading, 18, C.text, { Size = UDim2.new(1, -8, 0, 24), LayoutOrder = 0, ZIndex = 12 })
		label(page, "They're the whole team's. You can leave without them: everyone who gets out is paid for the ones that got done.", F.body, 14, C.muted, { Size = UDim2.new(1, -8, 0, 40), TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top, LayoutOrder = 1, ZIndex = 12 })
		local made
		return function()
			local text = ReplicatedStorage:GetAttribute("Objectives") or ""
			if made == text then
				return
			end
			made = text
			for _, c in ipairs(page:GetChildren()) do
				if c:IsA("TextButton") then
					c:Destroy()
				end
			end
			local i = 0
			for id in text:gmatch("([%w_]+):%d+:%d+") do
				local def = ObjectiveConfig.byId[id]
				if def then
					i += 1
					local b = card(page, 126, 1 + i)
					b.Active = false
					local sheet = EquipmentConfig.ICONS
					itemIcon(b, { Position = UDim2.fromOffset(12, 18), Size = UDim2.fromOffset(88, 88), Image = sheet.image, ImageRectSize = Vector2.one * sheet.cell, ImageRectOffset = Vector2.new(def.icon[1], def.icon[2]) * sheet.cell })
					label(b, def.name, F.title, 23, C.text, { Position = UDim2.fromOffset(114, 10), Size = UDim2.new(1, -126, 0, 28), ZIndex = 13 })
					label(b, def.desc, F.body, 14, C.muted, { Position = UDim2.fromOffset(114, 38), Size = UDim2.new(1, -126, 0, 36), TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top, ZIndex = 13 })
					label(b, def.goal, F.techBold, 13, C.text, { Position = UDim2.fromOffset(114, 78), Size = UDim2.new(1, -126, 0, 16), ZIndex = 13 })
					label(b, ("%s    %s EACH    FOR %s"):format(ObjectiveConfig.LEVELS[def.level], money(ObjectiveConfig.REWARD[def.level]), Story.client(def.id)), F.techBold, 12, C.bloodBright, { Position = UDim2.fromOffset(114, 100), Size = UDim2.new(1, -126, 0, 14), ZIndex = 13 })
				end
			end
		end
	end

	--// DIFFICULTY tab (the host picks; everyone sees the pick)
	local function pct(x)
		return ("x%g"):format(x)
	end
	builders.difficulty = function(page)
		local head = label(page, "", F.heading, 18, C.text, { Size = UDim2.new(1, -8, 0, 24), LayoutOrder = 0, ZIndex = 12 })
		local sub = label(page, "", F.tech, 11, C.muted, { Size = UDim2.new(1, -8, 0, 28), TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top, LayoutOrder = 1, ZIndex = 12 })
		local cards = {}
		for i, tier in ipairs(DifficultyConfig.TIERS) do
			local b, stroke = card(page, 100, 10 + i)
			local stripe = make("Frame", { Size = UDim2.new(0, 3, 1, 0), BackgroundColor3 = tier.color, BorderSizePixel = 0, ZIndex = 13 }, b)
			label(b, tier.name, F.title, 22, C.text, { Position = UDim2.fromOffset(14, 6), Size = UDim2.new(1, -150, 0, 26), ZIndex = 13 })
			label(b, DifficultyConfig.pips(tier), F.tech, 12, tier.color, { Position = UDim2.fromOffset(14, 32), Size = UDim2.fromOffset(120, 14), ZIndex = 13 })
			label(b, tier.blurb, F.body, 12, C.muted, { Position = UDim2.fromOffset(14, 48), Size = UDim2.new(1, -28, 0, 16), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 13 })
			local m = tier.mult
			label(b, ("DMG %s  SPAWNS %s  SPEED %s  STAMINA %s  SUPPLIES %s"):format(pct(m.damage), pct(m.spawn), pct(m.speed), pct(m.staminaMax), pct(m.resources)),
				F.tech, 10, C.dim, { Position = UDim2.fromOffset(14, 66), Size = UDim2.new(1, -28, 0, 12), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 13 })
			-- what it pays: XP and ore money
			local rw = m.rewards or 1
			label(b, ("REWARDS %s  (XP AND ORE MONEY)"):format(pct(rw)), F.techBold, 10, rw > 1 and C.text or (rw < 1 and C.dim or C.muted),
				{ Position = UDim2.fromOffset(14, 82), Size = UDim2.new(1, -28, 0, 12), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 13 })
			local big = label(b, pct(rw), F.title, 26, rw > 1 and tier.color or C.dim, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 4), Size = UDim2.fromOffset(80, 28), TextXAlignment = Enum.TextXAlignment.Right, ZIndex = 13 })
			local status = label(b, "", F.techBold, 11, C.muted, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 32), Size = UDim2.fromOffset(150, 14), TextXAlignment = Enum.TextXAlignment.Right, ZIndex = 13 })
			b.Activated:Connect(function()
				if b.Active and ReplicatedStorage:GetAttribute("DifficultyPick") ~= tier.id then
					send("difficulty", tier.id)
				end
			end)
			cards[tier.id] = { b = b, stroke = stroke, stripe = stripe, status = status, big = big }
		end
		return function()
			local locked = ReplicatedStorage:GetAttribute("DifficultyLocked") == true or allReady
			local pickId = locked and ReplicatedStorage:GetAttribute("Difficulty") or ReplicatedStorage:GetAttribute("DifficultyPick")
			local pick = DifficultyConfig.get(pickId) or DifficultyConfig.current()
			local isHost = ReplicatedStorage:GetAttribute("DifficultyHost") == player.UserId
			local hostName = string.upper(tostring(ReplicatedStorage:GetAttribute("DifficultyHostName") or "THE HOST"))
			head.Text = (locked and "LOCKED:  " or "DIFFICULTY:  ") .. pick.name .. ("   %s REWARDS"):format(pct(pick.mult.rewards or 1))
			head.TextColor3 = locked and pick.color or C.text
			if locked then
				sub.Text = "THE DIFFICULTY IS SET FOR THIS RUN."
			elseif isHost then
				sub.Text = "YOU'RE THE HOST: YOU PICK THE DIFFICULTY. HARDER PAYS MORE XP AND MONEY. IT LOCKS WHEN THE HOLE OPENS."
			else
				sub.Text = hostName .. " (THE HOST) PICKS THE DIFFICULTY. HARDER PAYS MORE XP AND MONEY. IT LOCKS WHEN THE HOLE OPENS."
			end
			for id, c in pairs(cards) do
				local isPick = id == pick.id
				if locked then
					c.status.Text = isPick and "■ LOCKED IN" or ""
					c.status.TextColor3 = C.bloodBright
					c.stroke.Color = isPick and C.bloodBright or C.charcoal
				elseif isPick then
					c.status.Text = "■ PICKED"
					c.status.TextColor3 = C.bloodBright
					c.stroke.Color = C.bloodBright
				else
					c.status.Text = isHost and "PICK" or ""
					c.status.TextColor3 = C.muted
					c.stroke.Color = C.charcoal
				end
				-- only the host's cards can be pressed
				c.b.Active = isHost and not locked
				local dimmed = (locked or not isHost) and not isPick
				for _, d in ipairs(c.b:GetDescendants()) do
					if d:IsA("TextLabel") and d ~= c.status then
						d.TextTransparency = dimmed and 0.6 or 0
					end
				end
				c.stripe.BackgroundTransparency = dimmed and 0.7 or 0
			end
		end
	end

	for i, tab in ipairs(TABS) do
		local b = make("TextButton", {
			Size = UDim2.fromOffset(129, 34),
			BackgroundColor3 = C.black,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			FontFace = F.button,
			TextSize = 18,
			TextColor3 = C.muted,
			Text = tab.label,
			LayoutOrder = i,
			ZIndex = 12,
		}, tabBar)
		HorrorUI.stroke(b, C.charcoal, 1)
		b.Activated:Connect(function()
			HorrorUI.playSound("click")
			showTab(tab.id)
		end)
		tabButtons[tab.id] = b
		local page = tab.plain and make("Frame", { Name = tab.id, Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false, ZIndex = 11 }, pages) or scrollPage(tab.id)
		tabPages[tab.id] = page
		tabRefresh[tab.id] = builders[tab.id] and builders[tab.id](page) or function() end
	end
	showTab(TABS[1].id)

	-- The menu starts closed: you walk and look around normally. While it's open the mouse is free
	-- for the buttons, and the camera and your legs are held still (a free cursor in first person
	-- used to drag the view around with it).
	local function setMenu(open, fromPad)
		menuOpen = open
		menu.Visible = open
		-- (on a phone the menu reaches down over the team bar and its READY button: one or the other)
		local team = root:FindFirstChild("Team")
		if team then
			team.Visible = not (open and cam.ViewportSize.Y < 700)
		end
		local ctl = getControls()
		if open then
			cam.CameraType = Enum.CameraType.Scriptable -- (stays exactly where it is)
			if ctl then
				ctl:Disable()
			end
			-- controller: the selection box starts on the open tab (the D-pad / stick moves it, A presses).
			-- (deferred: Select also starts Roblox's own selection mode, which picks a button of its own)
			if fromPad or UserInputService.PreferredInput == Enum.PreferredInput.Gamepad then
				task.defer(function()
					if menuOpen then
						GuiService.SelectedObject = tabButtons[currentTab] or tabButtons[TABS[1].id]
					end
				end)
			end
		else
			-- (drop any controller selection on this screen, or the stick would keep moving it, not you)
			if GuiService.SelectedObject and GuiService.SelectedObject:IsDescendantOf(gui) then
				GuiService.SelectedObject = nil
			end
			if cam.CameraType == Enum.CameraType.Scriptable then
				cam.CameraType = Enum.CameraType.Custom
			end
			if ctl then
				ctl:Enable()
			end
			UserInputService.MouseIconEnabled = false
		end
	end
	setMenu(false)
	-- the stations' own prompts (cabinets, counter) open the menu on the right page
	local function openPrompt(pp)
		conn(pp.Triggered:Connect(function(who)
			if who ~= player or allReady then
				return
			end
			local tab, item = pp:GetAttribute("OpenTab"), pp:GetAttribute("OpenItem")
			setMenu(true)
			if tab == "shop" and item then
				openItem(item)
			elseif tabPages[tab] then
				showTab(tab)
			end
			mark()
		end))
	end
	for _, pp in ipairs(CollectionService:GetTagged("HeadquartersOpen")) do
		openPrompt(pp)
	end
	conn(CollectionService:GetInstanceAddedSignal("HeadquartersOpen"):Connect(openPrompt))
	-- back to the lobby (twice: the first press only asks)
	local leave = make("TextButton", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 1, 8), Size = UDim2.fromOffset(200, 28), BackgroundColor3 = C.black, BackgroundTransparency = 0.2, AutoButtonColor = false, FontFace = F.button, TextSize = 15, TextColor3 = C.muted, Text = "LEAVE FOR THE LOBBY", ZIndex = 12 }, menu)
	HorrorUI.stroke(leave, C.charcoal, 1)
	local sure = false
	leave.Activated:Connect(function()
		HorrorUI.playSound("click")
		local menuRemote = ReplicatedStorage:FindFirstChild("ReturnToMenu")
		if sure and menuRemote then
			menuRemote:FireServer()
			leave.Text = "LEAVING..."
			return
		end
		sure = true
		leave.Text = "PRESS AGAIN TO LEAVE"
		task.delay(3, function()
			sure = false
			if leave.Parent then
				leave.Text = "LEAVE FOR THE LOBBY"
			end
		end)
	end)
	RunService:BindToRenderStep("SpinetinglerStagingMouse", Enum.RenderPriority.Camera.Value + 7, function()
		if menuOpen then
			UserInputService.MouseBehavior = Enum.MouseBehavior.Default
			UserInputService.MouseIconEnabled = true
		end
	end)
	-- a small dot in the middle while walking about (what you're looking at)
	local dot = make("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(4, 4), BackgroundColor3 = C.text, BackgroundTransparency = 0.35, BorderSizePixel = 0, ZIndex = 5 }, root)
	conn(RunService.RenderStepped:Connect(function()
		dot.Visible = not menuOpen
	end))
	table.insert(cleanup, function()
		pcall(function()
			RunService:UnbindFromRenderStep("SpinetinglerStagingMouse")
		end)
	end)

	--// THE TEAM BAR (bottom) ------------------------------------------
	local bar = HorrorUI.panel(root, {
		Name = "Team",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -26),
		Size = UDim2.fromOffset(860, 104),
		ZIndex = 10,
	})
	HorrorUI.autoScale(bar, 1080, 0.6, 1.3)
	HorrorUI.tag(bar, "// TEAM", { Position = UDim2.fromOffset(14, 8), Size = UDim2.fromOffset(200, 12), TextColor3 = C.bloodBright, ZIndex = 11 })
	local statusLine = HorrorUI.tag(bar, "", { Position = UDim2.fromOffset(14, 8), Size = UDim2.new(1, -230, 0, 12), TextXAlignment = Enum.TextXAlignment.Right, ZIndex = 11 })
	local roster = make("Frame", { Position = UDim2.fromOffset(14, 28), Size = UDim2.new(1, -230, 0, 62), BackgroundTransparency = 1, ZIndex = 11 }, bar)
	make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, roster)
	local readyBtn = make("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -16, 0.5, 4),
		Size = UDim2.fromOffset(190, 66),
		BackgroundColor3 = C.crimson,
		AutoButtonColor = false,
		FontFace = F.title,
		TextSize = 30,
		TextColor3 = C.text,
		Text = "READY",
		ZIndex = 12,
	}, bar)
	local readyStroke = HorrorUI.stroke(readyBtn, C.bloodBright, 1)
	local readyHint = HorrorUI.tag(bar, "", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -16, 1, 2), Size = UDim2.fromOffset(300, 12), TextXAlignment = Enum.TextXAlignment.Right, ZIndex = 11 })
	closeBtn.Activated:Connect(function()
		HorrorUI.playSound("click")
		setMenu(false)
	end)
	local menuBtn = make("TextButton", {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 0, 0, -8),
		Size = UDim2.fromOffset(200, 28),
		BackgroundColor3 = C.black,
		BackgroundTransparency = 0.2,
		AutoButtonColor = false,
		FontFace = F.button,
		TextSize = 15,
		TextColor3 = C.text,
		Text = UserInputService.PreferredInput == Enum.PreferredInput.Gamepad and "PREPARATION  [SELECT]"
			or UserInputService.PreferredInput == Enum.PreferredInput.Touch and "PREPARATION"
			or "PREPARATION  [TAB]",
		ZIndex = 12,
	}, bar)
	HorrorUI.stroke(menuBtn, C.charcoal, 1)
	menuBtn.Activated:Connect(function()
		HorrorUI.playSound("click")
		setMenu(not menuOpen)
	end)

	local function toggleReady()
		if allReady then
			return
		end
		send("ready", not myReady())
	end
	readyBtn.Activated:Connect(toggleReady)
	readyBtn.MouseEnter:Connect(function()
		HorrorUI.playSound("hover")
	end)

	local chips = {}
	local function chip(p)
		local f = make("Frame", { Size = UDim2.fromOffset(148, 62), BackgroundColor3 = C.black, BackgroundTransparency = 0.25, ZIndex = 12 }, roster)
		local stroke = HorrorUI.stroke(f, C.charcoal, 1)
		local stripe = make("Frame", { Size = UDim2.new(0, 3, 1, 0), BackgroundColor3 = C.charcoal, BorderSizePixel = 0, ZIndex = 13 }, f)
		local iconBox = make("Frame", { Position = UDim2.fromOffset(10, 8), Size = UDim2.fromOffset(22, 22), BackgroundTransparency = 1, ZIndex = 13 }, f)
		local name = label(f, string.upper(p.DisplayName), F.heading, 15, C.text, { Position = UDim2.fromOffset(38, 6), Size = UDim2.new(1, -44, 0, 18), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 13 })
		local cls = label(f, "", F.tech, 10, C.muted, { Position = UDim2.fromOffset(38, 24), Size = UDim2.new(1, -44, 0, 12), ZIndex = 13 })
		local st = label(f, "", F.techBold, 12, C.muted, { Position = UDim2.fromOffset(10, 40), Size = UDim2.new(1, -16, 0, 14), ZIndex = 13 })
		return { f = f, stroke = stroke, stripe = stripe, iconBox = iconBox, name = name, cls = cls, st = st, icon = nil, iconId = nil }
	end

	--// THE EXPEDITION KIT on the street: labels and lights for this player -------------
	local function promptIn(model)
		return model:FindFirstChildWhichIsA("ProximityPrompt", true)
	end
	local function setPrompt(pp, enabled, actionText)
		if pp then
			pp.Enabled = enabled
			if pp.ActionText ~= actionText then
				pp.ActionText = actionText
			end
		end
	end
	local function setStatus(model, text, color)
		local plate = model:FindFirstChild("Plate")
		local lbl = plate and plate:FindFirstChild("Sign") and plate.Sign:FindFirstChild("Status")
		if lbl then
			lbl.Text = text
			lbl.TextColor3 = color
		end
	end
	refreshStations = function(team)
		local st = workspace:FindFirstChild("IntroStreet")
		st = st and st:FindFirstChild("Stations")
		if not st then
			return
		end
		local ready = myReady()
		local picked = player:GetAttribute("StagingPicked") == true
		local mine = player:GetAttribute("Class")
		local holders = {}
		for _, p in ipairs(Players:GetPlayers()) do
			local c = p:GetAttribute("Class")
			if c and p ~= player then
				holders[c] = p
			end
		end
		local bring = parseList(player:GetAttribute("Bring"))
		for _, model in ipairs(st:GetChildren()) do
			local classId, itemId = model:GetAttribute("ClassId"), model:GetAttribute("ItemId")
			if classId then
				local pp, other = promptIn(model), holders[classId]
				if allReady then
					setPrompt(pp, false, "")
				elseif classId == mine then
					setPrompt(pp, not picked and not ready, "Keep this class")
					setStatus(model, picked and "YOURS" or "ASSIGNED TO YOU", C.bloodBright)
				elseif other then
					setPrompt(pp, false, "Taken")
					setStatus(model, "TAKEN: " .. string.upper(other.DisplayName), C.dim)
				else
					setPrompt(pp, not ready, "Take this class")
					setStatus(model, "AVAILABLE", C.muted)
				end
			elseif itemId then
				local def = EquipmentConfig.byId[itemId]
				local tier, cost = tierOf(def), EquipmentConfig.nextPrice(itemId, tierOf(def))
				local price = cost and money(cost) or ""
				if table.find(bring, itemId) then
					setStatus(model, "BRINGING IT", C.bloodBright)
				elseif def.carry then
					setStatus(model, tier > 0 and "YOURS: LEFT HERE" or onLoan(itemId) and "ON LOAN TODAY" or price, C.muted)
				else
					setStatus(model, (tier > def.from and "TIER " .. (tier - def.from) or "STANDARD") .. (cost and "   NEXT " .. price or "   MAX"), C.muted)
				end
				setPrompt(promptIn(model), not allReady, "Look at it")
			elseif model.Name == "ShopCounter" then
				local till = model:FindFirstChild("Till")
				if till then
					till.Sign.Money.Text = money(player:GetAttribute("Money") or 0)
				end
				setPrompt(promptIn(model), not allReady, "Buy and upgrade")
			elseif model.Name == "FieldRadio" then
				setPrompt(promptIn(model), not allReady, ready and "Cancel ready" or "Report ready")
				local panel = model:FindFirstChild("Screen")
				if panel then
					panel.Sign.Count.Text = ("%d / %d READY"):format(ReplicatedStorage:GetAttribute("StagingReadyCount") or 0, ReplicatedStorage:GetAttribute("StagingTotal") or #team)
					panel.Sign.Head.Text = ready and "YOU ARE READY" or "EXPEDITION"
				end
				local board = model:FindFirstChild("Board")
				local sg = board and board:FindFirstChild("Sign")
				if sg then
					for k = 1, 8 do
						local row = sg:FindFirstChild("Row" .. k)
						local p = team[k]
						if row then
							if p then
								local def = ClassConfig.get(p:GetAttribute("Class"))
								local r = p:GetAttribute("StagingReady") == true
								local kit = {}
								for _, id in ipairs(parseList(p:GetAttribute("Bring"))) do
									table.insert(kit, EquipmentConfig.byId[id].name)
								end
								row.Text = ("%s  %s  -  %s%s"):format(r and "[X]" or "[  ]", string.upper(p.DisplayName), def and def.name or "?", #kit > 0 and "  -  " .. table.concat(kit, ", ") or "")
								row.TextColor3 = r and Color3.fromRGB(226, 222, 210) or Color3.fromRGB(150, 148, 140)
							else
								row.Text = ""
							end
						end
					end
					-- the quota: "QUOTA £1,840 / ROOM 100" (QuotaService)
					local tl = sg:FindFirstChild("Title")
					local q = ReplicatedStorage:GetAttribute("QuotaIndex")
					if tl and q then
						tl.Text = ("QUOTA %s / ROOM %d"):format(money(ReplicatedStorage:GetAttribute("QuotaTarget") or 0),
							ReplicatedStorage:GetAttribute("QuotaLift") or 100)
					end
					-- the difficulty the host picked (and who that is)
					local dl = sg:FindFirstChild("Difficulty")
					if dl then
						local locked = ReplicatedStorage:GetAttribute("DifficultyLocked") == true
						local def = DifficultyConfig.get(locked and ReplicatedStorage:GetAttribute("Difficulty")
							or ReplicatedStorage:GetAttribute("DifficultyPick")) or DifficultyConfig.current()
						dl.Text = "DIFFICULTY: " .. def.name
						dl.TextColor3 = def.color
					end
					local hl = sg:FindFirstChild("Host")
					if hl then
						local name = ReplicatedStorage:GetAttribute("DifficultyHostName")
						hl.Text = name and ("HOST: " .. string.upper(name)) or ""
					end
				end
			end
		end
	end

	local function refresh()
		-- the team: everyone on the street, sorted
		local list = {}
		for _, p in ipairs(Players:GetPlayers()) do
			if p:GetAttribute("InStaging") then
				table.insert(list, p)
			end
		end
		table.sort(list, function(a, b)
			return a.UserId < b.UserId
		end)
		local seen = {}
		for i, p in ipairs(list) do
			seen[p] = true
			local c = chips[p] or chip(p)
			chips[p] = c
			c.f.LayoutOrder = i
			local id = p:GetAttribute("Class")
			local def = ClassConfig.get(id)
			if c.iconId ~= id then
				if c.icon then
					c.icon:Destroy()
				end
				c.icon = def and ClassUI.icon(c.iconBox, id, def.color, 13) or nil
				c.iconId = id
			end
			c.cls.Text = (def and def.name or "NO CLASS") .. (p == player and "  (YOU)" or "")
			local ready = p:GetAttribute("StagingReady") == true
			c.st.Text = ready and "■ READY" or "PREPARING..."
			c.st.TextColor3 = ready and C.text or C.dim
			c.name.TextColor3 = ready and C.text or C.muted
			c.stripe.BackgroundColor3 = ready and C.bloodBright or C.charcoal
			c.stroke.Color = ready and C.blood or C.charcoal
		end
		for p, c in pairs(chips) do
			if not seen[p] then
				c.f:Destroy()
				chips[p] = nil
			end
		end

		-- the count and the clock
		local total = ReplicatedStorage:GetAttribute("StagingTotal") or #list
		local readyCount = ReplicatedStorage:GetAttribute("StagingReadyCount") or 0
		local text = ("%d / %d READY"):format(readyCount, total)
		local diff = DifficultyConfig.get(ReplicatedStorage:GetAttribute("DifficultyLocked") and ReplicatedStorage:GetAttribute("Difficulty")
			or ReplicatedStorage:GetAttribute("DifficultyPick")) or DifficultyConfig.current()
		text ..= "   -   DIFFICULTY: " .. diff.name
		local endsAt = ReplicatedStorage:GetAttribute("StagingEndsAt")
		if typeof(endsAt) == "number" then
			local left = math.max(0, math.floor(endsAt - serverNow()))
			text ..= ("   -   THE DESCENT STARTS ANYWAY IN %d:%02d"):format(left // 60, left % 60)
			statusLine.TextColor3 = left <= 30 and C.bloodBright or C.muted
		end
		statusLine.Text = text

		-- my button
		local mine = myReady()
		if allReady then
			readyBtn.Text = "DESCENDING"
			readyBtn.BackgroundColor3 = C.black
			readyHint.Text = ""
		elseif mine then
			readyBtn.Text = "CANCEL"
			readyBtn.BackgroundColor3 = C.black
			readyStroke.Color = C.charcoalLight
			readyHint.Text = readyCount < total and "WAITING FOR THE OTHERS..." or ""
		else
			readyBtn.Text = "READY"
			readyBtn.BackgroundColor3 = C.crimson
			readyStroke.Color = C.bloodBright
			readyHint.Text = not player:GetAttribute("StagingPicked") and "PICK A CLASS FIRST"
				or (UserInputService.GamepadEnabled and "[Y] READY, OR USE THE TERMINAL" or "READY HERE OR AT THE TERMINAL")
		end
		for _, fn in pairs(tabRefresh) do
			fn()
		end
		refreshStations(list)
	end

	-- redraw on anything that matters (and a slow tick for the clock)
	local function watch(p)
		conn(p.AttributeChanged:Connect(mark))
	end
	for _, p in ipairs(Players:GetPlayers()) do
		watch(p)
	end
	conn(Players.PlayerAdded:Connect(function(p)
		watch(p)
		mark()
	end))
	conn(Players.PlayerRemoving:Connect(function()
		task.defer(mark)
	end))
	conn(ReplicatedStorage.AttributeChanged:Connect(mark))
	task.spawn(function()
		local lastTick = 0
		while active and gui.Parent do
			if dirty or os.clock() - lastTick > 0.5 then
				dirty = false
				lastTick = os.clock()
				local ok, err = pcall(refresh)
				if not ok then
					warn("[Staging] screen refresh failed: " .. tostring(err))
				end
			end
			task.wait(0.05)
		end
	end)

	conn(UserInputService.InputBegan:Connect(function(input, processed)
		if storyOn or UserInputService:GetFocusedTextBox() then
			return
		end
		if TOGGLE_KEYS[input.KeyCode] then
			setMenu(not menuOpen, input.KeyCode == Enum.KeyCode.ButtonSelect)
		elseif menuOpen and input.KeyCode == Enum.KeyCode.ButtonB then
			setMenu(false) -- (B backs out of the menu on a controller)
		elseif READY_KEYS[input.KeyCode] and not processed then
			toggleReady()
		end
	end))

	--// THE TEAM IS READY -------------------------------------------
	local banner = make("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.4), Size = UDim2.fromOffset(700, 120), BackgroundTransparency = 1, Visible = false, ZIndex = 50 }, root)
	HorrorUI.autoScale(banner, 1080, 0.6, 1.3)
	local bTitle = label(banner, "THE TEAM IS READY", F.title, 64, C.text, { Size = UDim2.new(1, 0, 0, 72), TextXAlignment = Enum.TextXAlignment.Center, TextTransparency = 1, ZIndex = 51 })
	local bSub = label(banner, "THE SHAFT IS OPEN", F.techBold, 16, C.bloodBright, { Position = UDim2.fromOffset(0, 78), Size = UDim2.new(1, 0, 0, 20), TextXAlignment = Enum.TextXAlignment.Center, TextTransparency = 1, ZIndex = 51 })
	local function onAllReady()
		if allReady then
			return
		end
		allReady = true
		mark()
		setMenu(false)
		banner.Visible = true
		tween(bTitle, 0.4, { TextTransparency = 0 })
		tween(bSub, 0.6, { TextTransparency = 0 })
		HorrorUI.glitch(bTitle, 0.2)
		local boom = make("Sound", { SoundId = SOUNDS.boom.id, Volume = SOUNDS.boom.volume }, soundFolder)
		boom:Play()
		tween(grade, 2, { TintColor = Color3.fromRGB(240, 205, 200), Contrast = 0.2 })
		task.delay(FADE_AFTER_ALL_READY, function()
			if gui.Parent then
				tween(black, 0.6, { BackgroundTransparency = 0 })
			end
		end)
	end
	conn(ReplicatedStorage:GetAttributeChangedSignal("StagingState"):Connect(function()
		if ReplicatedStorage:GetAttribute("StagingState") == "AllReady" then
			onAllReady()
		end
	end))
	if ReplicatedStorage:GetAttribute("StagingState") == "AllReady" then
		onAllReady()
	end

	--// fade in (once the loading screen has gone)
	task.spawn(function()
		local t0 = os.clock()
		while playerGui:FindFirstChild("SpinetinglerMenu") and os.clock() - t0 < 4 do
			task.wait(0.05)
		end
		-- the opening, under this screen's black (not a second time: back from the well)
		if not again and not allReady then
			storyOn = true
			root.Visible = false
			ProximityPromptService.Enabled = false
			task.defer(function() -- (its own black is up by then: this one would cover the picture)
				gui.Enabled = not storyOn
			end)
			StoryCutscene.play(function()
				return allReady or not player:GetAttribute("InStaging")
			end)
			storyOn = false
			gui.Enabled = true
			root.Visible = true
			if UIState.get() == UIState.Staging and player:GetAttribute("InStaging") then
				ProximityPromptService.Enabled = true
				hookCamera()
				UserInputService.MouseIconEnabled = false
			end
		end
		if not allReady then
			tween(black, 1.2, { BackgroundTransparency = 1 }, Enum.EasingStyle.Sine)
		end
	end)

	if again then
		task.delay(2.5, function() -- (not at once: the menu holds the camera still, and it's still on its way up from the well)
			if gui.Parent and not allReady and not menuOpen then
				local hrp = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
				if hrp then
					cam.CFrame = hrp.CFrame.Rotation + cam.CFrame.Position -- (they come out of a well: still looking at their feet)
				end
				setMenu(true) -- (LEAVE FOR THE LOBBY is under it)
			end
		end)
	end

	--// leave the street (the cutscene starts, or something went wrong)
	while player:GetAttribute("InStaging") do
		task.wait(0.1)
	end
	black.BackgroundTransparency = 0
	-- the tomb's lighting back at once, under the black (the cutscene saves it as it starts)
	pcall(restoreAir)
	-- wait for the cutscene's own black screen, so nothing shows in between
	local t0 = os.clock()
	while player:GetAttribute("InIntro") and not playerGui:FindFirstChild("SpinetinglerIntro") and os.clock() - t0 < 3 do
		task.wait()
	end
	active = false
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	for _, fn in ipairs(cleanup) do
		pcall(fn)
	end
	setResetButton(true)
	gui:Destroy()
	if not playerGui:FindFirstChild("SpinetinglerIntro") then
		-- no cutscene came (it's off, or broke): straight into the game
		hookCamera()
		UIState.set(player:GetAttribute("Extracted") and UIState.Dead or UIState.InGame)
	end
end

local function onFlag()
	if player:GetAttribute("InStaging") and not active then
		task.spawn(function()
			local ok, err = pcall(run)
			if not ok then
				warn("[Staging] the staging screen broke: " .. tostring(err))
				active = false
				local g = playerGui:FindFirstChild("SpinetinglerStaging")
				if g then
					g:Destroy()
				end
				setResetButton(true)
			end
		end)
	end
end
player:GetAttributeChangedSignal("InStaging"):Connect(onFlag)
onFlag()
