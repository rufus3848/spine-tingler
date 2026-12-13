--[[
	SPINETINGLER - The look of every screen (shared by all the UI scripts)
	------------------------------------------------------------
	SETUP: ModuleScript in ReplicatedStorage, named HorrorUI. Nothing else to do: the menu, HUD,
	stamina bar, flash meter, prompts, death / revive / results screens all require() it, so
	changing a colour or font here changes it everywhere.
	The LOBBY place has an identical copy (its menu, lobbies and perks screens use it too):
	when you change this file, paste the same code into the lobby's ReplicatedStorage > HorrorUI.

	THE STYLE: an early-2000s survival horror interface. Almost-black see-through panels, thin
	charcoal borders, deep blood-red accents, sharp corners (no rounded boxes), small technical
	labels, faint film grain, scratches and CRT scanlines.

	TEXTURES (uploaded to Roblox, made for this game; nothing to place by hand):
	- grain      256x256 tiling film grain (white and black specks)
	- scratches  512x512 light scratches, grime and specks for panels
	- scanlines  4x3 tile, one dark row in three
	- interference  a soft red noise band (the proximity warning's rolling band)

	PLAYER SETTINGS (the lobby menu's SETTINGS panel): read with HorrorUI.getSetting(name), watch
	with HorrorUI.settingChanged(name, fn). They last until the player leaves Roblox's client, and
	follow them from the lobby into the game (TeleportService teleport settings, client side).
	- "Overlay": 1 / 0.5 / 0   how strong the red proximity warning is
	- "Grain":   true / false   film grain on the menus and HUD
	- "Music":   1 / 0.5 / 0    menu music volume
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")
local TweenService = game:GetService("TweenService")
local SoundService = game:GetService("SoundService")

local HorrorUI = {}

--// CONFIG ------------------------------------------------------
HorrorUI.Colors = {
	blood = Color3.fromRGB(150, 16, 16), -- deep blood red: the main accent
	bloodBright = Color3.fromRGB(196, 30, 26), -- hovered / selected / warnings
	crimson = Color3.fromRGB(82, 8, 10), -- dark crimson: secondary accent, fills
	black = Color3.fromRGB(7, 6, 7), -- almost-black: backgrounds
	panel = Color3.fromRGB(14, 12, 13), -- panel fill
	charcoal = Color3.fromRGB(44, 40, 40), -- borders, empty bars
	charcoalLight = Color3.fromRGB(70, 64, 62), -- borders that need to stand out a little
	text = Color3.fromRGB(214, 206, 192), -- dirty off-white
	muted = Color3.fromRGB(128, 121, 114), -- secondary information
	dim = Color3.fromRGB(78, 73, 70), -- tertiary (hints, disabled)
}

HorrorUI.Fonts = {
	title = Font.new("rbxasset://fonts/families/Oswald.json", Enum.FontWeight.Bold), -- big condensed headings
	heading = Font.new("rbxasset://fonts/families/Oswald.json", Enum.FontWeight.SemiBold),
	button = Font.new("rbxasset://fonts/families/Oswald.json", Enum.FontWeight.Medium),
	body = Font.new("rbxasset://fonts/families/SpecialElite.json"), -- gritty typewriter text
	tech = Font.new("rbxasset://fonts/families/RobotoMono.json", Enum.FontWeight.Medium), -- small technical labels
	techBold = Font.new("rbxasset://fonts/families/RobotoMono.json", Enum.FontWeight.Bold),
}

HorrorUI.Textures = {
	grain = "rbxassetid://92290643447953",
	scratches = "rbxassetid://115715235297516",
	scanlines = "rbxassetid://132497009299672",
	interference = "rbxassetid://81813919336646",
}

HorrorUI.Sounds = {
	-- hover: the same digital tick as click, fainter and higher, so moving over a button and
	-- pressing it sound like one family
	hover = { id = "rbxassetid://89765038046476", volume = 0.12, speed = 1.4, start = 0.045 },
	-- a short, clean digital tick ("Futuristic UI Digital Click"): start skips its 45 ms lead-in so
	-- it lands on the press; speed pitches it up a touch for a crisper, sleeker edge
	click = { id = "rbxassetid://89765038046476", volume = 0.32, speed = 1.08, start = 0.045 },
}

local DEFAULT_SETTINGS = {
	Overlay = 1,
	Grain = true,
	Music = 1,
}
--// END CONFIG --------------------------------------------------

local player = Players.LocalPlayer

-- ------------------------------------------------------------ settings
-- (a teleport setting is the player's choice carried over from the other place)
local function carried(name)
	if not RunService:IsClient() then
		return nil
	end
	local ok, v = pcall(TeleportService.GetTeleportSetting, TeleportService, "HUI_" .. name)
	if ok and typeof(v) == typeof(DEFAULT_SETTINGS[name]) then
		return v
	end
	return nil
end

function HorrorUI.getSetting(name)
	local v = player and player:GetAttribute("HUI_" .. name)
	if v == nil then
		v = carried(name)
	end
	if v == nil then
		return DEFAULT_SETTINGS[name]
	end
	return v
end

function HorrorUI.setSetting(name, value)
	if player then
		player:SetAttribute("HUI_" .. name, value)
		pcall(TeleportService.SetTeleportSetting, TeleportService, "HUI_" .. name, value)
	end
end

function HorrorUI.settingChanged(name, fn)
	if not player then
		return nil
	end
	return player:GetAttributeChangedSignal("HUI_" .. name):Connect(function()
		fn(HorrorUI.getSetting(name))
	end)
end

-- ------------------------------------------------------------ building blocks
function HorrorUI.make(class, props, parent)
	local i = Instance.new(class)
	for k, v in pairs(props or {}) do
		i[k] = v
	end
	if parent then
		i.Parent = parent
	end
	return i
end
local make = HorrorUI.make

function HorrorUI.tween(obj, time, props, style, dir)
	local t = TweenService:Create(obj, TweenInfo.new(time, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), props)
	t:Play()
	return t
end

-- a thin sharp border
function HorrorUI.stroke(obj, color, thickness, transparency)
	return make("UIStroke", {
		Color = color or HorrorUI.Colors.charcoal,
		Thickness = thickness or 1,
		Transparency = transparency or 0,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		LineJoinMode = Enum.LineJoinMode.Miter,
	}, obj)
end

-- a label with the theme's defaults
function HorrorUI.label(parent, text, font, size, color, props)
	local l = make("TextLabel", {
		BackgroundTransparency = 1,
		Text = text or "",
		FontFace = font or HorrorUI.Fonts.body,
		TextSize = size or 14,
		TextColor3 = color or HorrorUI.Colors.text,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, parent)
	for k, v in pairs(props or {}) do
		l[k] = v
	end
	return l
end

-- red L-shaped marks just outside each corner of a frame (the "targeting" corners)
function HorrorUI.brackets(obj, color, length, thickness, inset)
	length = length or 8
	thickness = thickness or 1
	inset = inset or -3
	local holder = make("Frame", {
		Name = "Brackets",
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -inset * 2, 1, -inset * 2),
		Position = UDim2.fromOffset(inset, inset),
		ZIndex = 20,
	}, obj)
	local parts = {}
	for _, c in ipairs({ { 0, 0 }, { 1, 0 }, { 0, 1 }, { 1, 1 } }) do
		local ax, ay = c[1], c[2]
		local h = make("Frame", {
			AnchorPoint = Vector2.new(ax, ay),
			Position = UDim2.fromScale(ax, ay),
			Size = UDim2.fromOffset(length, thickness),
			BackgroundColor3 = color or HorrorUI.Colors.blood,
			BorderSizePixel = 0,
			ZIndex = holder.ZIndex,
		}, holder)
		local v = make("Frame", {
			AnchorPoint = Vector2.new(ax, ay),
			Position = UDim2.fromScale(ax, ay),
			Size = UDim2.fromOffset(thickness, length),
			BackgroundColor3 = color or HorrorUI.Colors.blood,
			BorderSizePixel = 0,
			ZIndex = holder.ZIndex,
		}, holder)
		table.insert(parts, h)
		table.insert(parts, v)
	end
	return holder, parts
end

-- animated textures: grain jumps around (like film), the rest stay put
local moving = {}
local moveConn
local function ensureMover()
	if moveConn then
		return
	end
	local acc = 0
	local rng = Random.new()
	moveConn = RunService.RenderStepped:Connect(function(dt)
		acc += dt
		if acc < 1 / 18 then -- film runs at ~18 fps here
			return
		end
		acc = 0
		for img in pairs(moving) do
			if img.Parent == nil then
				moving[img] = nil
			elseif img.Visible then
				img.Position = UDim2.fromOffset(-rng:NextInteger(0, 255), -rng:NextInteger(0, 255))
			end
		end
	end)
end

-- a texture laid over a frame. kind = "grain" | "scratches" | "scanlines"
function HorrorUI.texture(parent, kind, transparency, props)
	local tile = kind == "scanlines" and UDim2.fromOffset(4, 3)
		or kind == "grain" and UDim2.fromOffset(256, 256)
		or UDim2.fromOffset(512, 512)
	local img = make("ImageLabel", {
		Name = "Tex_" .. kind,
		BackgroundTransparency = 1,
		Image = HorrorUI.Textures[kind],
		ImageTransparency = transparency or 0.8,
		ScaleType = Enum.ScaleType.Tile,
		TileSize = tile,
		Size = kind == "grain" and UDim2.new(1, 256, 1, 256) or UDim2.fromScale(1, 1),
		-- (the UI uses Sibling ZIndex: 0 puts the texture under the parent's other children,
		-- above its background; pass ZIndex in props to put it over them)
		ZIndex = 0,
		Active = false,
	}, parent)
	for k, v in pairs(props or {}) do
		img[k] = v
	end
	if kind == "grain" then
		-- (grain is bigger than its frame and jumps around inside it, so its parent clips it)
		if parent:IsA("GuiObject") then
			parent.ClipsDescendants = true
		end
		moving[img] = true
		ensureMover()
		img.Visible = HorrorUI.getSetting("Grain")
		HorrorUI.settingChanged("Grain", function(on)
			if img.Parent then
				img.Visible = on
			end
		end)
	end
	return img
end

-- a dark see-through panel: thin border, scratched surface, optional red corner marks
function HorrorUI.panel(parent, props, opts)
	opts = opts or {}
	local p = make("Frame", {
		BackgroundColor3 = HorrorUI.Colors.panel,
		BackgroundTransparency = 0.18,
		BorderSizePixel = 0,
	}, parent)
	for k, v in pairs(props or {}) do
		p[k] = v
	end
	local s = HorrorUI.stroke(p, opts.border or HorrorUI.Colors.charcoal, 1)
	-- a faint red wash down the panel, darker at the bottom
	make("UIGradient", {
		Rotation = 90,
		Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(150, 120, 120)),
	}, p)
	if opts.scratches ~= false then
		HorrorUI.texture(p, "scratches", opts.scratchAlpha or 0.55)
	end
	local br
	if opts.brackets ~= false then
		br = HorrorUI.brackets(p, opts.bracketColor or HorrorUI.Colors.blood, opts.bracketLength or 10, 1, -4)
	end
	return p, s, br
end

-- a small technical tag, e.g. "// VITALS"
function HorrorUI.tag(parent, text, props)
	local l = HorrorUI.label(parent, text, HorrorUI.Fonts.tech, 10, HorrorUI.Colors.muted, props)
	return l
end

-- a thin red line, e.g. under a heading
function HorrorUI.rule(parent, props)
	local r = make("Frame", {
		BackgroundColor3 = HorrorUI.Colors.blood,
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, 1),
	}, parent)
	make("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(0.7, 0.3),
			NumberSequenceKeypoint.new(1, 1),
		}),
	}, r)
	for k, v in pairs(props or {}) do
		r[k] = v
	end
	return r
end

-- scales a pixel-sized HUD for the screen: 1 at 1080p, smaller on phones, bigger on 4K
function HorrorUI.autoScale(obj, base, min, max)
	base = base or 1080
	local scale = make("UIScale", {}, obj)
	local cam = workspace.CurrentCamera
	local function update()
		local h = cam.ViewportSize.Y
		scale.Scale = math.clamp(h / base, min or 0.62, max or 1.4)
	end
	update()
	cam:GetPropertyChangedSignal("ViewportSize"):Connect(update)
	return scale
end

-- a short glitch: the object jumps sideways and flickers for a moment
function HorrorUI.glitch(obj, duration)
	duration = duration or 0.16
	task.spawn(function()
		local rng = Random.new()
		local base = obj.Position
		local t0 = os.clock()
		while os.clock() - t0 < duration and obj.Parent do
			obj.Position = base + UDim2.fromOffset(rng:NextInteger(-6, 6), rng:NextInteger(-1, 1))
			task.wait(0.03)
		end
		if obj.Parent then
			obj.Position = base
		end
	end)
end

-- UI sounds (one Sound each, reused)
local soundCache = {}
local lastPlayed = {} -- [kind] = os.clock() of its last play
function HorrorUI.playSound(kind)
	local def = HorrorUI.Sounds[kind]
	if not def or def.id == "" then
		return
	end
	-- (one sound per press: a button that plays its own click and UIClickSounds' click for every
	-- button land in the same frame; the second is skipped instead of restarting the first)
	local now = os.clock()
	if lastPlayed[kind] and now - lastPlayed[kind] < 0.06 then
		return
	end
	lastPlayed[kind] = now
	local s = soundCache[kind]
	if not s or not s.Parent then
		s = make("Sound", { Name = "HUI_" .. kind, SoundId = def.id, Volume = def.volume, PlaybackSpeed = def.speed or 1 }, SoundService)
		soundCache[kind] = s
	end
	s.TimePosition = def.start or 0
	s:Play()
end

return HorrorUI
