--[[
	SPINETINGLER - Modification terminal (the LOBBY place)
	------------------------------------------------------------
	LocalScript in StarterPlayer > StarterPlayerScripts (the LOBBY place). Replaced PerkMenuClient.
	Needs ReplicatedStorage > ModificationConfig, Progression, HorrorUI and the ModificationServer script.

	- The player card in the top-right corner: level, XP bar and FUNDS (money from selling ore).
	- The station in the modification room (ModRoomClient, after its scan) opens the terminal: a short biometric scan, then
	  CHEST / HEAD / ARMS / LEGS. Each path shows its three tiers (what they do, the good and the bad,
	  recharge, price, level needed, and exactly what's missing), a rotating preview of the hardware,
	  and your loadout (two modifications per run: slot 1 = ability key 1, slot 2 = ability key 2).
	  Everything is checked by the server; the screen redraws from what the server sends back.
	- Other scripts open / close it with ModTerminalGui > SetOpen (true / false); the gui's "Open"
	  attribute says whether it's showing (LobbyMenuClient hides the title meanwhile).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local RunService = game:GetService("RunService")
local Debris = game:GetService("Debris")

local Config = require(ReplicatedStorage:WaitForChild("ModificationConfig"))
local Progression = require(ReplicatedStorage:WaitForChild("Progression"))
local HorrorUI = require(ReplicatedStorage:WaitForChild("HorrorUI"))
local C, F = HorrorUI.Colors, HorrorUI.Fonts
local make, tween = HorrorUI.make, HorrorUI.tween

local remotes = ReplicatedStorage:WaitForChild("ModRemotes")
local getState = remotes:WaitForChild("GetState")
local buyRemote = remotes:WaitForChild("Buy")
local loadoutRemote = remotes:WaitForChild("SetLoadout")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

--// CONFIG ------------------------------------------------------
local W, H = 980, 640
-- graphite, steel and a restrained cyan; red only for warnings (the same look as the game's ability HUD)
local T = {
	bg = Color3.fromRGB(11, 13, 15),
	panel = Color3.fromRGB(18, 21, 24),
	panel2 = Color3.fromRGB(24, 28, 32),
	edge = Color3.fromRGB(52, 60, 66),
	edgeHi = Color3.fromRGB(92, 104, 112),
	cyan = Color3.fromRGB(96, 214, 232),
	cyanDim = Color3.fromRGB(42, 96, 106),
	ice = Color3.fromRGB(196, 236, 244),
	text = Color3.fromRGB(226, 230, 232),
	muted = Color3.fromRGB(122, 132, 138),
	dim = Color3.fromRGB(70, 78, 84),
	good = Color3.fromRGB(120, 214, 176),
	warn = Color3.fromRGB(214, 58, 52),
}
local SND = { electric = "rbxassetid://9116276051", servo = "rbxassetid://9118939725", hiss = "rbxassetid://80904932277803" }
--// END CONFIG --------------------------------------------------

local function sound(id, volume, speed)
	local s = make("Sound", { SoundId = id, Volume = volume, PlaybackSpeed = speed or 1 }, playerGui)
	s:Play()
	Debris:AddItem(s, 5)
end

local function money(n)
	local s = tostring(math.floor(math.max(0, n) + 0.5)):reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return "£" .. (s:sub(1, 1) == "," and s:sub(2) or s)
end
assert(money(1240) == "£1,240" and money(50000) == "£50,000", "money format")

local old = playerGui:FindFirstChild("ModTerminalGui")
if old then
	old:Destroy()
end
local gui = make("ScreenGui", { Name = "ModTerminalGui", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 110, ZIndexBehavior = Enum.ZIndexBehavior.Sibling }, playerGui)
gui:SetAttribute("Open", false)
local setOpenEvent = make("BindableEvent", { Name = "SetOpen" }, gui)

local selectionBox = make("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) })
HorrorUI.stroke(selectionBox, T.cyan, 1)

local function box(parent, props, edge)
	local f = make("Frame", { BackgroundColor3 = T.panel, BorderSizePixel = 0 }, parent)
	for k, v in pairs(props) do
		f[k] = v
	end
	HorrorUI.stroke(f, edge or T.edge, 1)
	return f
end

local function btn(parent, text, props, style)
	-- style: "go" (cyan), "plain", "off", "warn"
	local fill = ({ go = Color3.fromRGB(16, 44, 50), plain = T.panel2, off = T.panel, warn = Color3.fromRGB(40, 14, 14) })[style]
	local edge = ({ go = T.cyan, plain = T.edgeHi, off = T.edge, warn = T.warn })[style]
	local b = make("TextButton", {
		BackgroundColor3 = fill,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = text,
		FontFace = F.techBold,
		TextSize = 12,
		TextColor3 = style == "off" and T.dim or (style == "go" and T.ice or (style == "warn" and T.warn or T.text)),
		Selectable = style ~= "off",
		SelectionImageObject = selectionBox,
	}, parent)
	for k, v in pairs(props) do
		b[k] = v
	end
	local s = HorrorUI.stroke(b, edge, 1)
	if style ~= "off" then
		b.MouseEnter:Connect(function()
			HorrorUI.playSound("hover")
			tween(s, 0.12, { Color = T.ice })
		end)
		b.MouseLeave:Connect(function()
			tween(s, 0.2, { Color = edge })
		end)
	end
	return b
end

local function lbl(parent, text, font, size, color, props)
	return HorrorUI.label(parent, text, font, size, color, props or {})
end

--// PLAYER CARD (top right, always visible) -------------------------
local card = box(gui, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -20, 0, 20), Size = UDim2.fromOffset(260, 94), BackgroundColor3 = C.black, BackgroundTransparency = 0.15 }, C.charcoal)
HorrorUI.brackets(card, C.blood, 7, 1, -3)
HorrorUI.autoScale(card, 1080, 0.6, 1.4)
local badge = make("Frame", { Position = UDim2.fromOffset(10, 10), Size = UDim2.fromOffset(48, 48), BackgroundColor3 = C.crimson, BorderSizePixel = 0 }, card)
HorrorUI.stroke(badge, C.bloodBright, 1)
local badgeScale = make("UIScale", {}, badge)
lbl(badge, "LV", F.tech, 9, C.muted, { Position = UDim2.fromOffset(3, 1), Size = UDim2.fromOffset(20, 10) })
local cardLevel = lbl(badge, "1", F.title, 24, C.text, { Size = UDim2.new(1, 0, 1, 4), Position = UDim2.fromOffset(0, 2), TextXAlignment = Enum.TextXAlignment.Center })
lbl(card, string.upper(player.DisplayName), F.heading, 17, C.text, { Position = UDim2.fromOffset(70, 8), Size = UDim2.new(1, -80, 0, 20), TextTruncate = Enum.TextTruncate.AtEnd })
local barBack = make("Frame", { Position = UDim2.fromOffset(70, 32), Size = UDim2.new(1, -82, 0, 6), BackgroundColor3 = Color3.fromRGB(20, 10, 10), BorderSizePixel = 0 }, card)
HorrorUI.stroke(barBack, C.charcoal, 1)
local cardBar = make("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = C.blood, BorderSizePixel = 0 }, barBack)
local cardXP = lbl(card, "", F.tech, 10, C.muted, { Position = UDim2.fromOffset(70, 44), Size = UDim2.new(1, -82, 0, 14) })
make("Frame", { Position = UDim2.fromOffset(10, 66), Size = UDim2.new(1, -20, 0, 1), BackgroundColor3 = C.charcoal, BorderSizePixel = 0 }, card)
lbl(card, "// FUNDS", F.tech, 10, C.muted, { Position = UDim2.fromOffset(10, 73), Size = UDim2.fromOffset(100, 14) })
local cardMoney = lbl(card, "£0", F.title, 17, C.text, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 69), Size = UDim2.fromOffset(160, 20), TextXAlignment = Enum.TextXAlignment.Right })

local function drawCard()
	local level = player:GetAttribute("Level") or 1
	local xp = player:GetAttribute("XP") or 0
	local xpNext = player:GetAttribute("XPNext") or Progression.xpToNext(level)
	if cardLevel.Text ~= tostring(level) and cardLevel.Text ~= "1" then
		badgeScale.Scale = 1.35
		tween(badgeScale, 0.5, { Scale = 1 }, Enum.EasingStyle.Back)
	end
	cardLevel.Text = tostring(level)
	tween(cardBar, 0.5, { Size = UDim2.fromScale(math.clamp(xp / xpNext, 0, 1), 1) })
	cardXP.Text = ("%d / %d XP"):format(xp, xpNext)
	local m = player:GetAttribute("Money")
	cardMoney.Text = money(typeof(m) == "number" and m or 0)
end
for _, a in ipairs({ "Level", "XP", "XPNext", "Money" }) do
	player:GetAttributeChangedSignal(a):Connect(drawCard)
end
drawCard()

--// THE TERMINAL --------------------------------------------------------
local dim = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 1, BorderSizePixel = 0, Visible = false }, gui)
local screen = make("CanvasGroup", {
	Name = "Terminal",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.52),
	Size = UDim2.fromOffset(W, H),
	BackgroundColor3 = T.bg,
	BackgroundTransparency = 0.04,
	GroupTransparency = 1,
	Visible = false,
}, gui)
HorrorUI.stroke(screen, T.edge, 1)
HorrorUI.texture(screen, "scanlines", 0.92)
make("Frame", { Size = UDim2.new(1, 0, 0, 2), BackgroundColor3 = T.cyan, BorderSizePixel = 0, ZIndex = 3 }, screen)
local screenScale = make("UIScale", { Scale = 0.95 }, screen)
local fitScale = HorrorUI.autoScale(gui, 1080, 0.5, 1.25)
fitScale.Parent = nil

lbl(screen, "// AUGMENTATION TERMINAL  /  UNIT 07  /  BIOMETRIC LINK", F.tech, 10, T.cyan, { Position = UDim2.fromOffset(24, 14), Size = UDim2.fromOffset(500, 14) })
lbl(screen, "MODIFICATIONS", F.title, 36, T.text, { Position = UDim2.fromOffset(22, 28), Size = UDim2.fromOffset(400, 42) })
local subject = lbl(screen, "", F.tech, 11, T.muted, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -70, 0, 18), Size = UDim2.fromOffset(420, 14), TextXAlignment = Enum.TextXAlignment.Right })
local fundsBig = lbl(screen, "", F.title, 24, T.ice, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -70, 0, 34), Size = UDim2.fromOffset(300, 28), TextXAlignment = Enum.TextXAlignment.Right })
local close = btn(screen, "X", { Name = "CloseButton", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -18, 0, 18), Size = UDim2.fromOffset(36, 36), TextSize = 14 }, "plain")
make("Frame", { Position = UDim2.fromOffset(24, 78), Size = UDim2.new(1, -48, 0, 1), BackgroundColor3 = T.edge, BorderSizePixel = 0 }, screen)

-- section tabs
local SECTIONS = { { "CHEST", { "chest" } }, { "HEAD", { "head" } }, { "ARMS", { "armR", "armL" } }, { "LEGS", { "legs" } } }
local tabRow = make("Frame", { Position = UDim2.fromOffset(24, 90), Size = UDim2.fromOffset(600, 34), BackgroundTransparency = 1 }, screen)
make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, tabRow)
local subRow = make("Frame", { Position = UDim2.fromOffset(24, 130), Size = UDim2.fromOffset(600, 26), BackgroundTransparency = 1, Visible = false }, screen)
make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, subRow)

-- the tiers of the selected path
local pathTitle = lbl(screen, "", F.heading, 22, T.text, { Position = UDim2.fromOffset(24, 160), Size = UDim2.fromOffset(600, 26) })
local pathBlurb = lbl(screen, "", F.tech, 11, T.muted, { Position = UDim2.fromOffset(24, 186), Size = UDim2.fromOffset(600, 14) })
local tierList = make("Frame", { Position = UDim2.fromOffset(24, 208), Size = UDim2.fromOffset(600, 404), BackgroundTransparency = 1 }, screen)
make("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, tierList)

-- the preview of the hardware
local previewBox = box(screen, { Position = UDim2.fromOffset(644, 90), Size = UDim2.fromOffset(312, 262), BackgroundColor3 = Color3.fromRGB(8, 10, 12) })
lbl(previewBox, "// HARDWARE PREVIEW", F.tech, 10, T.cyan, { Position = UDim2.fromOffset(10, 6), Size = UDim2.fromOffset(200, 12), ZIndex = 3 })
local previewName = lbl(previewBox, "", F.tech, 10, T.muted, { AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 10, 1, -6), Size = UDim2.new(1, -20, 0, 12), ZIndex = 3 })
local viewport = make("ViewportFrame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Ambient = Color3.fromRGB(90, 100, 110), LightColor = Color3.fromRGB(220, 235, 245), LightDirection = Vector3.new(-1, -1, -0.6) }, previewBox)
local vpCam = make("Camera", { FieldOfView = 30 }, viewport)
viewport.CurrentCamera = vpCam
for y = 0, 1, 0.25 do -- a measuring grid behind it
	make("Frame", { Position = UDim2.new(0, 0, y, 0), Size = UDim2.new(1, 0, 0, 1), BackgroundColor3 = T.cyanDim, BackgroundTransparency = 0.75, BorderSizePixel = 0 }, previewBox)
end

-- the loadout
local loadoutBox = box(screen, { Position = UDim2.fromOffset(644, 362), Size = UDim2.fromOffset(312, 250) })
lbl(loadoutBox, "// LOADOUT  -  TWO PER RUN", F.tech, 10, T.cyan, { Position = UDim2.fromOffset(12, 8), Size = UDim2.fromOffset(280, 12) })
local slotFrames = {}
for i = 1, 2 do
	local s = box(loadoutBox, { Position = UDim2.fromOffset(12, 28 + (i - 1) * 64), Size = UDim2.new(1, -24, 0, 56), BackgroundColor3 = T.panel2 })
	local key = box(s, { Position = UDim2.fromOffset(8, 11), Size = UDim2.fromOffset(34, 34), BackgroundColor3 = T.bg }, T.cyanDim)
	local keyLabel = lbl(key, "Q", F.techBold, 15, T.ice, { Size = UDim2.fromScale(1, 1), TextXAlignment = Enum.TextXAlignment.Center })
	local title = lbl(s, "", F.heading, 15, T.text, { Position = UDim2.fromOffset(52, 8), Size = UDim2.new(1, -60, 0, 18), TextTruncate = Enum.TextTruncate.AtEnd })
	local sub = lbl(s, "", F.tech, 10, T.muted, { Position = UDim2.fromOffset(52, 30), Size = UDim2.new(1, -60, 0, 14) })
	slotFrames[i] = { frame = s, key = keyLabel, title = title, sub = sub }
end
local equipButton = btn(loadoutBox, "EQUIP", { Position = UDim2.fromOffset(12, 162), Size = UDim2.new(1, -24, 0, 34) }, "go")
local loadoutNote = lbl(loadoutBox, "", F.tech, 10, T.muted, { Position = UDim2.fromOffset(12, 204), Size = UDim2.new(1, -24, 0, 36), TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top })

local toast = lbl(screen, "", F.techBold, 12, T.good, { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -6), Size = UDim2.new(1, -40, 0, 16), TextXAlignment = Enum.TextXAlignment.Center, TextTransparency = 1, ZIndex = 5 })

-- the biometric scan when it opens
local scan = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = T.bg, BorderSizePixel = 0, ZIndex = 20, Visible = false }, screen)
local scanText = lbl(scan, "", F.techBold, 14, T.cyan, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.45), Size = UDim2.fromOffset(600, 18), TextXAlignment = Enum.TextXAlignment.Center, ZIndex = 21 })
local scanBarBack = make("Frame", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(320, 3), BackgroundColor3 = T.edge, BorderSizePixel = 0, ZIndex = 21 }, scan)
local scanBar = make("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = T.cyan, BorderSizePixel = 0, ZIndex = 22 }, scanBarBack)
local scanLine = make("Frame", { Size = UDim2.new(1, 0, 0, 2), BackgroundColor3 = T.cyan, BackgroundTransparency = 0.4, BorderSizePixel = 0, ZIndex = 23 }, scan)

--// PREVIEW MODELS (built from parts; one per path) ------------------------
local STEEL, DARK, RUBBER = Color3.fromRGB(150, 156, 160), Color3.fromRGB(46, 50, 54), Color3.fromRGB(28, 30, 32)
local function part(model, size, cf, color, material, shape)
	return make("Part", { Size = size, CFrame = cf, Color = color, Material = material or Enum.Material.Metal, Shape = shape or Enum.PartType.Block, Anchored = true, TopSurface = Enum.SurfaceType.Smooth, BottomSurface = Enum.SurfaceType.Smooth }, model)
end
local function led(model, cf, size)
	return part(model, size or Vector3.new(0.12, 0.12, 0.12), cf, T.cyan, Enum.Material.Neon)
end
local CYL = Enum.PartType.Cylinder
local BUILD = {
	chest = function(m) -- a harness plate with twin oxygen cells and a regulator
		part(m, Vector3.new(2.2, 2.6, 0.35), CFrame.new(0, 0, 0), DARK, Enum.Material.DiamondPlate)
		for _, x in ipairs({ -0.55, 0.55 }) do
			part(m, Vector3.new(2.4, 0.62, 0.62), CFrame.new(x, 0.1, 0.5) * CFrame.Angles(0, 0, math.rad(90)), STEEL, Enum.Material.Metal, CYL)
			part(m, Vector3.new(0.25, 0.4, 0.4), CFrame.new(x, 1.35, 0.5) * CFrame.Angles(0, 0, math.rad(90)), DARK, Enum.Material.Metal, CYL)
			part(m, Vector3.new(0.2, 0.66, 0.66), CFrame.new(x, -0.4, 0.5) * CFrame.Angles(0, 0, math.rad(90)), RUBBER, Enum.Material.Rubber, CYL)
		end
		part(m, Vector3.new(0.9, 0.35, 0.3), CFrame.new(0, 1.5, 0.45), DARK)
		led(m, CFrame.new(0, 1.5, 0.62), Vector3.new(0.5, 0.06, 0.04))
		part(m, Vector3.new(0.12, 1.4, 0.12), CFrame.new(0, 0.8, 0.75) * CFrame.Angles(math.rad(25), 0, 0), RUBBER, Enum.Material.Rubber)
	end,
	head = function(m) -- a head band with a sensor lens and an emitter pod
		part(m, Vector3.new(0.4, 2.3, 2.3), CFrame.Angles(0, 0, math.rad(90)), DARK, Enum.Material.Metal, CYL)
		part(m, Vector3.new(0.45, 2.0, 2.0), CFrame.Angles(0, 0, math.rad(90)), RUBBER, Enum.Material.Rubber, CYL)
		part(m, Vector3.new(0.6, 0.7, 0.7), CFrame.new(0.55, 0.15, 1.05) * CFrame.Angles(0, math.rad(90), 0), STEEL, Enum.Material.Metal, CYL)
		led(m, CFrame.new(0.55, 0.15, 1.38), Vector3.new(0.05, 0.4, 0.4))
		part(m, Vector3.new(0.5, 0.4, 0.8), CFrame.new(-0.9, 0.5, 0.2), STEEL)
		part(m, Vector3.new(0.08, 0.9, 0.08), CFrame.new(-0.9, 1.05, 0.1), DARK)
		led(m, CFrame.new(-0.9, 1.52, 0.1))
	end,
	armR = function(m) -- a striker gauntlet with a canister launcher on the forearm
		part(m, Vector3.new(2.6, 0.8, 0.8), CFrame.Angles(0, 0, 0), DARK, Enum.Material.Metal, CYL)
		for x = -0.9, 0.9, 0.6 do
			part(m, Vector3.new(0.14, 0.9, 0.9), CFrame.new(x, 0, 0), STEEL, Enum.Material.Metal, CYL)
		end
		part(m, Vector3.new(1.6, 0.42, 0.42), CFrame.new(0.1, 0.62, 0), STEEL, Enum.Material.Metal, CYL)
		part(m, Vector3.new(0.5, 0.36, 0.36), CFrame.new(1.0, 0.62, 0), Color3.fromRGB(150, 70, 30), Enum.Material.Metal, CYL)
		led(m, CFrame.new(-0.6, 0.62, 0.22), Vector3.new(0.5, 0.05, 0.04))
	end,
	armL = function(m) -- a reactive forearm plate with an injector
		part(m, Vector3.new(2.6, 0.8, 0.8), CFrame.Angles(0, 0, 0), DARK, Enum.Material.Metal, CYL)
		part(m, Vector3.new(2.2, 0.12, 1.4), CFrame.new(0, 0.48, 0), STEEL, Enum.Material.DiamondPlate)
		part(m, Vector3.new(0.9, 0.3, 0.3), CFrame.new(-0.4, -0.5, 0.25), STEEL, Enum.Material.Metal, CYL)
		part(m, Vector3.new(0.5, 0.16, 0.16), CFrame.new(0.2, -0.5, 0.25), Color3.fromRGB(150, 220, 210), Enum.Material.Glass, CYL)
		led(m, CFrame.new(0.8, 0.56, 0), Vector3.new(0.05, 0.04, 1.0))
	end,
	legs = function(m) -- a thigh strut with knee actuator and charge cells
		part(m, Vector3.new(0.5, 2.4, 0.5), CFrame.new(0, 0.6, 0), DARK)
		part(m, Vector3.new(0.7, 0.7, 0.7), CFrame.new(0, -0.65, 0) * CFrame.Angles(0, math.rad(90), 0), STEEL, Enum.Material.Metal, CYL)
		part(m, Vector3.new(0.4, 1.8, 0.4), CFrame.new(0, -1.5, 0.15) * CFrame.Angles(math.rad(8), 0, 0), DARK)
		for _, y in ipairs({ 0.9, 0.35 }) do
			part(m, Vector3.new(0.5, 0.32, 0.32), CFrame.new(0.38, y, 0) * CFrame.Angles(0, 0, math.rad(90)), STEEL, Enum.Material.Metal, CYL)
			led(m, CFrame.new(0.38, y, 0.18), Vector3.new(0.3, 0.05, 0.04))
		end
		part(m, Vector3.new(0.14, 1.6, 0.14), CFrame.new(-0.32, -0.2, 0.2), STEEL)
	end,
}
local previewModel, previewSpin = nil, 0
local function showPreview(id)
	if previewModel then
		previewModel:Destroy()
	end
	previewModel = make("Model", { Name = id }, nil)
	BUILD[id](previewModel)
	previewModel.Parent = viewport
	previewName.Text = Config.byId[id].name
	vpCam.CFrame = CFrame.lookAt(Vector3.new(0, 1.6, 9), Vector3.zero)
end
RunService.RenderStepped:Connect(function(dt)
	if previewModel and screen.Visible then
		previewSpin += dt * 0.6
		previewModel:PivotTo(CFrame.Angles(0.25, previewSpin, 0))
	end
end)

--// DRAWING ----------------------------------------------------------------
local snap -- the latest state from the server
local busy = false
local currentSection, currentPath = 1, "chest"

local function showToast(msg, good)
	toast.Text = string.upper(msg or "")
	toast.TextColor3 = good and T.good or T.warn
	toast.TextTransparency = 0
	task.delay(2.6, function()
		if toast.Text == string.upper(msg or "") then
			tween(toast, 0.6, { TextTransparency = 1 })
		end
	end)
end

local drawAll -- (below)

local function act(remoteFn, ...)
	if busy then
		return false
	end
	busy = true
	HorrorUI.playSound("click")
	local ok, success, message, newSnap = pcall(remoteFn.InvokeServer, remoteFn, ...)
	busy = false
	if not ok then
		showToast("No link to the server: try again", false)
		return false
	end
	if newSnap then
		snap = newSnap
	end
	showToast(message, success)
	drawAll()
	return success
end

local tabButtons, subButtons = {}, {}

local function bullet(parent, text, color, y)
	return lbl(parent, text, F.tech, 10, color, { Position = UDim2.fromOffset(14, y), Size = UDim2.new(1, -190, 0, 13), TextTruncate = Enum.TextTruncate.AtEnd })
end

local function drawTiers()
	for _, c in ipairs(tierList:GetChildren()) do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
	local path = Config.byId[currentPath]
	pathTitle.Text = (path.side and (path.side .. "  -  ") or "") .. path.name
	pathBlurb.Text = string.upper(path.blurb)
	local owned = snap and snap.mods[currentPath] or 0
	for t, tier in ipairs(path.tiers) do
		local req = Config.TIERS[t]
		local have = owned >= t
		local isNext = owned + 1 == t
		local c = box(tierList, { LayoutOrder = t, Size = UDim2.new(1, 0, 0, 126), BackgroundColor3 = have and Color3.fromRGB(16, 30, 33) or T.panel }, have and T.cyanDim or T.edge)
		make("Frame", { Size = UDim2.new(0, 3, 1, 0), BackgroundColor3 = have and T.cyan or (isNext and T.edgeHi or T.dim), BorderSizePixel = 0 }, c)
		lbl(c, ("TIER %d  /  %s"):format(t, tier.kind == "active" and "ACTIVE ABILITY" or "PASSIVE"), F.tech, 10, have and T.cyan or T.muted, { Position = UDim2.fromOffset(14, 8), Size = UDim2.fromOffset(300, 12) })
		lbl(c, tier.name, F.heading, 18, have and T.ice or T.text, { Position = UDim2.fromOffset(14, 22), Size = UDim2.new(1, -200, 0, 22) })
		lbl(c, tier.desc, F.tech, 10, T.muted, { Position = UDim2.fromOffset(14, 46), Size = UDim2.new(1, -200, 0, 13), TextTruncate = Enum.TextTruncate.AtEnd })
		local y = 62
		if t > 1 and path.tiers[1].kind == "passive" then
			-- tiers stack: the tier 1 passive stays on under every later tier
			bullet(c, "+  KEEPS TIER 1: " .. path.tiers[1].name, T.cyan, y)
			y += 14
		end
		for _, p in ipairs(tier.pros) do
			if y < 112 then
				bullet(c, "+  " .. p, T.good, y)
				y += 14
			end
		end
		for _, p in ipairs(tier.cons) do
			if y < 112 then
				bullet(c, "-  " .. p, T.warn, y)
				y += 14
			end
		end
		-- the right-hand column: requirements and the action
		local col = make("Frame", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 8), Size = UDim2.fromOffset(170, 110), BackgroundTransparency = 1 }, c)
		lbl(col, ("COST  %s"):format(money(req.cost)), F.techBold, 11, T.text, { Size = UDim2.new(1, 0, 0, 14), TextXAlignment = Enum.TextXAlignment.Right })
		local levelOk = snap and snap.level >= req.level
		lbl(col, ("REQUIRED LEVEL  %d"):format(req.level), F.tech, 10, levelOk and T.muted or T.warn, { Position = UDim2.fromOffset(0, 16), Size = UDim2.new(1, 0, 0, 13), TextXAlignment = Enum.TextXAlignment.Right })
		lbl(col, tier.cooldown and ("RECHARGE  %ds"):format(tier.cooldown) or "ALWAYS ON", F.tech, 10, T.muted, { Position = UDim2.fromOffset(0, 31), Size = UDim2.new(1, 0, 0, 13), TextXAlignment = Enum.TextXAlignment.Right })
		local label, style, canBuy
		if have then
			label, style = "INSTALLED", "plain"
		elseif not isNext then
			label, style = ("LOCKED  -  INSTALL TIER %d FIRST"):format(t - 1), "off"
		else
			local ok, why = Config.canBuy(currentPath, owned, snap and snap.level or 1, snap and snap.money or 0)
			if ok then
				label, style, canBuy = ("INSTALL  /  %s"):format(money(req.cost)), "go", true
			else
				label, style = string.upper(why or "LOCKED"), "off"
			end
		end
		local b = btn(col, label, { AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 0, 1, 0), Size = UDim2.new(1, 0, 0, 34), TextSize = label:len() > 26 and 10 or 12, TextWrapped = true }, style)
		if have then
			b.TextColor3 = T.cyan
		end
		if canBuy then
			b.Activated:Connect(function()
				if act(buyRemote, currentPath) then
					sound(SND.servo, 0.6, 0.9)
					sound(SND.hiss, 0.5, 1.6)
					local flash = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = T.cyan, BackgroundTransparency = 0.55, BorderSizePixel = 0, ZIndex = 8 }, screen)
					tween(flash, 0.6, { BackgroundTransparency = 1 })
					Debris:AddItem(flash, 0.7)
				else
					sound(SND.electric, 0.4, 0.6)
				end
			end)
		end
	end
end

local function drawLoadout()
	local loadout = snap and snap.loadout or {}
	for i = 1, 2 do
		local s = slotFrames[i]
		local id = loadout[i]
		local path = id and Config.byId[id]
		s.key.Text = snap and snap.keys[i] or Config.DEFAULT_KEYS[i]
		if path then
			local tier = snap.mods[id] or 0
			local active, at = Config.activeTier(id, tier)
			s.title.Text = path.name
			s.title.TextColor3 = T.ice
			s.sub.Text = active and ("TIER %d  /  %s ON THIS KEY"):format(tier, active.name) or ("TIER %d  /  PASSIVE ONLY"):format(tier)
			if at and at ~= tier then
				s.sub.Text = ("TIER %d  /  %s"):format(tier, active.name)
			end
		else
			s.title.Text = "EMPTY SLOT"
			s.title.TextColor3 = T.dim
			s.sub.Text = "INSTALL AND EQUIP A MODIFICATION"
		end
	end
	local owned = snap and (snap.mods[currentPath] or 0) or 0
	local equippedAt = table.find(loadout, currentPath)
	local name = Config.byId[currentPath].name
	if owned < 1 then
		equipButton.Text = "NOT INSTALLED"
		equipButton.TextColor3 = T.dim
	elseif equippedAt then
		equipButton.Text = "UNEQUIP  " .. name
		equipButton.TextColor3 = T.text
	elseif #loadout >= Config.MAX_EQUIPPED then
		equipButton.Text = "SWAP INTO SLOT 2  /  " .. name
		equipButton.TextColor3 = T.ice
	else
		equipButton.Text = "EQUIP  " .. name
		equipButton.TextColor3 = T.ice
	end
	loadoutNote.Text = "Slot 1's ability is on " .. (snap and snap.keys[1] or "Q") .. ", slot 2's on " .. (snap and snap.keys[2] or "R")
		.. ". Change the keys in SETTINGS. Passive tiers need no key."
		.. (snap and not snap.saving and "  PROGRESS NOT SAVED." or "")
end

drawAll = function()
	if snap then
		subject.Text = ("SUBJECT  %s   /   LEVEL %d   /   DEEPEST ROOM %d"):format(string.upper(player.DisplayName), snap.level, snap.best or 0)
		fundsBig.Text = money(snap.money)
	end
	for i, b in ipairs(tabButtons) do
		local on = i == currentSection
		b.BackgroundColor3 = on and Color3.fromRGB(16, 44, 50) or T.panel2
		b.TextColor3 = on and T.ice or T.muted
	end
	local paths = SECTIONS[currentSection][2]
	subRow.Visible = #paths > 1
	for i, b in ipairs(subButtons) do
		local on = paths[i] == currentPath
		b.BackgroundColor3 = on and Color3.fromRGB(16, 44, 50) or T.panel2
		b.TextColor3 = on and T.ice or T.muted
	end
	pathTitle.Position = UDim2.fromOffset(24, #paths > 1 and 160 or 134)
	pathBlurb.Position = UDim2.fromOffset(24, #paths > 1 and 186 or 160)
	tierList.Position = UDim2.fromOffset(24, #paths > 1 and 208 or 182)
	drawTiers()
	drawLoadout()
end

for i, s in ipairs(SECTIONS) do
	local b = btn(tabRow, s[1], { LayoutOrder = i, Size = UDim2.fromOffset(120, 34), TextSize = 13 }, "plain")
	b.Activated:Connect(function()
		HorrorUI.playSound("click")
		currentSection, currentPath = i, s[2][1]
		showPreview(currentPath)
		drawAll()
	end)
	tabButtons[i] = b
end
for i, id in ipairs({ "armR", "armL" }) do
	local b = btn(subRow, i == 1 and "RIGHT ARM  /  OFFENCE" or "LEFT ARM  /  DEFENCE", { LayoutOrder = i, Size = UDim2.fromOffset(180, 26), TextSize = 11 }, "plain")
	b.Activated:Connect(function()
		HorrorUI.playSound("click")
		currentPath = id
		showPreview(id)
		drawAll()
	end)
	subButtons[i] = b
end

equipButton.Activated:Connect(function()
	if not snap or (snap.mods[currentPath] or 0) < 1 then
		return
	end
	local list = table.clone(snap.loadout)
	local at = table.find(list, currentPath)
	if at then
		table.remove(list, at)
	elseif #list >= Config.MAX_EQUIPPED then
		list[2] = currentPath
	else
		table.insert(list, currentPath)
	end
	if act(loadoutRemote, list) then
		sound(SND.servo, 0.4, 1.3)
	end
end)

local function refresh()
	for _ = 1, 20 do
		local ok, result = pcall(getState.InvokeServer, getState)
		if ok and result then
			snap = result
			drawAll()
			if result.refund then
				showToast(("Perks were retired: %s refunded to your funds"):format(money(result.refund)), true)
			end
			return
		end
		task.wait(0.5)
	end
end

-- keep the screen in step with changes made elsewhere (keys set in SETTINGS, funds)
for _, a in ipairs({ "ModKey1", "ModKey2", "ModOwned", "ModLoadout", "Money", "Level" }) do
	player:GetAttributeChangedSignal(a):Connect(function()
		if gui:GetAttribute("Open") then
			task.spawn(refresh)
		end
	end)
end

--// OPEN / CLOSE (with the scan) ----------------------------------------------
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
		screenScale.Scale = base * 0.95
		tween(dim, 0.3, { BackgroundTransparency = 0.35 })
		tween(screen, 0.3, { GroupTransparency = 0 })
		tween(screenScale, 0.45, { Scale = base }, Enum.EasingStyle.Back)
		showPreview(currentPath)
		-- the scan: link, read the subject, read the installed hardware
		scan.Visible = true
		scan.BackgroundTransparency = 0
		scanBar.Size = UDim2.fromScale(0, 1)
		scanLine.Position = UDim2.fromScale(0, 0)
		sound(SND.electric, 0.35, 0.8)
		sound(SND.servo, 0.3, 1.2)
		task.spawn(refresh)
		task.spawn(function()
			local steps = { "ESTABLISHING BIOMETRIC LINK", "SCANNING SUBJECT  -  " .. string.upper(player.DisplayName), "READING INSTALLED HARDWARE" }
			for i, s in ipairs(steps) do
				if not open then
					return
				end
				scanText.Text = s
				tween(scanBar, 0.28, { Size = UDim2.fromScale(i / #steps, 1) })
				tween(scanLine, 0.28, { Position = UDim2.fromScale(0, i / #steps) })
				task.wait(0.3)
			end
			tween(scan, 0.35, { BackgroundTransparency = 1 })
			tween(scanText, 0.2, { TextTransparency = 1 })
			task.wait(0.36)
			scan.Visible = false
			scanText.TextTransparency = 0
		end)
		if UserInputService.GamepadEnabled then
			GuiService.SelectedObject = close
		end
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
	if open and (input.KeyCode == Enum.KeyCode.Backspace or input.KeyCode == Enum.KeyCode.ButtonB) then
		setOpen(false)
	end
end)

task.spawn(refresh)
