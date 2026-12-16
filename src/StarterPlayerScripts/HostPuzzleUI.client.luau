--[[
	SPINETINGLER - The Host's puzzle screen
	------------------------------------------------------------
	SETUP: LocalScript in StarterPlayer > StarterPlayerScripts. Needs ReplicatedStorage > HorrorUI
	and the HostEvent / HostAction remotes (HostAI makes them).

	Shown to everyone standing in a room where the Host is playing its game. Everyone sees the
	same puzzle, the clock, and what everyone else is pointing at (their names sit on the answer
	they've picked), so the room can argue it out. Anyone can HOLD "LOCK IN" to answer for the
	group, but if it's wrong, the one who locked it in is the one who gets eaten.

	This screen never knows the answer: it only says what you picked, and the server decides.
	Press G (or the tab on the panel) to put the puzzle away and look around; G again to bring it
	back. While it's open the mouse is free.

	PUZZLE DRAWERS: one per puzzle type ("riddle", "chess"). To add a new type of puzzle, add a
	drawer to DRAWERS (build / update) and the type to ServerScriptService > HostPuzzles.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")

local HorrorUI = require(ReplicatedStorage:WaitForChild("HorrorUI"))
local C, F = HorrorUI.Colors, HorrorUI.Fonts
local make, label, tween = HorrorUI.make, HorrorUI.label, HorrorUI.tween

--// CONFIG ------------------------------------------------------
local TOGGLE_KEY = Enum.KeyCode.G
local TOGGLE_PAD = Enum.KeyCode.ButtonY
local LOCK_PAD = Enum.KeyCode.ButtonX -- controller: hold X to lock in (A picks an answer)
local HOLD_TIME = 1.0 -- seconds to hold LOCK IN
local OPEN_DELAY = 1.5 -- seconds after it finishes its bow (and starts asking) before the puzzle screen slides up
local PANEL_SIZE = Vector2.new(860, 600)
-- the chess pieces are uploaded images (Roblox's fonts have no chess symbols), two layers each:
-- the body and its outline. Yours (white) are pale with a dark outline, its are black with a red one.
local PIECE_ICONS = {
	K = { body = "rbxassetid://103711543751253", edge = "rbxassetid://73910696738207" },
	Q = { body = "rbxassetid://72399045931274", edge = "rbxassetid://117320756324283" },
	R = { body = "rbxassetid://94841048617946", edge = "rbxassetid://136898627937161" },
	B = { body = "rbxassetid://105508271822103", edge = "rbxassetid://86607745020794" },
	N = { body = "rbxassetid://86348376282228", edge = "rbxassetid://134895120936118" },
	P = { body = "rbxassetid://77044352389646", edge = "rbxassetid://139855478369678" },
}
local PIECE_NAMES = { K = "King", Q = "Queen", R = "Rook", B = "Bishop", N = "Knight", P = "Pawn" }
local HOW_THEY_MOVE = {
	{ "K", "King", "one square, any direction" },
	{ "Q", "Queen", "any distance, straight or diagonal" },
	{ "R", "Rook", "any distance, straight" },
	{ "B", "Bishop", "any distance, diagonal" },
	{ "N", "Knight", "an L: two one way, one across (jumps)" },
	{ "P", "Pawn", "one square up (takes diagonally)" },
}
local LIGHT_SQ = Color3.fromRGB(104, 94, 82)
local DARK_SQ = Color3.fromRGB(40, 33, 31)
local WHITE_PC = Color3.fromRGB(232, 222, 204)
local BLACK_PC = Color3.fromRGB(12, 8, 8)
--// END CONFIG --------------------------------------------------

local player = Players.LocalPlayer
local eventRemote = ReplicatedStorage:WaitForChild("HostEvent")
local actionRemote = ReplicatedStorage:WaitForChild("HostAction")

-- what we know
local state = nil -- the last snapshot from the server
local myPick = nil -- the answer key I'm pointing at
local open = true -- the panel is out (false: put away with G)
local built = nil -- { type, id, drawer data } for the puzzle on screen
local stampUntil = 0

--// THE SCREEN ------------------------------------------------------------
local gui = make("ScreenGui", {
	Name = "HostPuzzle",
	IgnoreGuiInset = true,
	ResetOnSpawn = false,
	DisplayOrder = 30,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	Enabled = false,
}, player:WaitForChild("PlayerGui"))

-- the room darkens and goes red at the edges while the game is on
local vignette = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = C.black, BackgroundTransparency = 1, BorderSizePixel = 0 }, gui)
make("UIGradient", {
	Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.25), NumberSequenceKeypoint.new(0.5, 1), NumberSequenceKeypoint.new(1, 0.25) }),
	Rotation = 0,
}, vignette)

local holder = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 }, gui)
local scaler = make("Frame", {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.53),
	Size = UDim2.fromOffset(PANEL_SIZE.X, PANEL_SIZE.Y),
	BackgroundTransparency = 1,
}, holder)
HorrorUI.autoScale(scaler, 1080, 0.55, 1.25)

local panel = HorrorUI.panel(scaler, { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 0.08 }, { bracketLength = 14 })
HorrorUI.texture(panel, "grain", 0.92)
HorrorUI.texture(panel, "scanlines", 0.9, { ZIndex = 30 })
-- a red glow behind the panel that pulses when time is short
local glow = make("ImageLabel", {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.new(1, 90, 1, 90),
	BackgroundTransparency = 1,
	Image = "rbxasset://textures/ui/Glow.png",
	ImageColor3 = C.blood,
	ImageTransparency = 0.75,
	ScaleType = Enum.ScaleType.Slice,
	SliceCenter = Rect.new(22, 22, 42, 42),
	ZIndex = 0,
}, scaler)
glow.ZIndex = -1

-- header
local tagLabel = HorrorUI.tag(panel, "// THE HOST'S GAME", { Position = UDim2.fromOffset(28, 18), Size = UDim2.fromOffset(400, 14), ZIndex = 5 })
local title = label(panel, "A RIDDLE", F.title, 40, C.bloodBright, { Position = UDim2.fromOffset(26, 32), Size = UDim2.fromOffset(560, 46), ZIndex = 5 })
make("UIStroke", { Color = Color3.new(0, 0, 0), Thickness = 1.5, Transparency = 0.3 }, title)
local timerLabel = label(panel, "02:30", F.techBold, 30, C.text, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -28, 0, 30), Size = UDim2.fromOffset(160, 36), TextXAlignment = Enum.TextXAlignment.Right, ZIndex = 5 })
local timerTag = HorrorUI.tag(panel, "BEFORE IT GETS HUNGRY", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -28, 0, 18), Size = UDim2.fromOffset(220, 14), TextXAlignment = Enum.TextXAlignment.Right, ZIndex = 5 })
local timerBack = make("Frame", { Position = UDim2.new(0, 26, 0, 86), Size = UDim2.new(1, -52, 0, 3), BackgroundColor3 = C.charcoal, BorderSizePixel = 0, ZIndex = 5 }, panel)
local timerBar = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = C.blood, BorderSizePixel = 0, ZIndex = 6 }, timerBack)
-- what it last said
local speech = label(panel, "", F.body, 18, C.muted, { Position = UDim2.fromOffset(28, 96), Size = UDim2.new(1, -56, 0, 24), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 5 })

-- the puzzle goes here
local content = make("Frame", { Position = UDim2.fromOffset(26, 128), Size = UDim2.new(1, -52, 1, -128 - 96), BackgroundTransparency = 1, ZIndex = 5 }, panel)

-- footer: your pick and the LOCK IN button
HorrorUI.rule(panel, { Position = UDim2.new(0, 26, 1, -92), Size = UDim2.new(1, -52, 0, 1), ZIndex = 5 })
HorrorUI.tag(panel, "YOUR ANSWER", { Position = UDim2.new(0, 28, 1, -80), Size = UDim2.fromOffset(300, 14), ZIndex = 5 })
local pickLabel = label(panel, "- point at an answer -", F.heading, 24, C.dim, { Position = UDim2.new(0, 28, 1, -64), Size = UDim2.new(1, -360, 0, 30), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 5 })
local warnLabel = label(panel, "Hold to lock in for the group. If it's wrong, YOU get eaten.", F.tech, 12, C.muted, { Position = UDim2.new(0, 28, 1, -30), Size = UDim2.new(1, -360, 0, 16), ZIndex = 5 })

local lockBtn = make("TextButton", {
	AnchorPoint = Vector2.new(1, 1),
	Position = UDim2.new(1, -28, 1, -22),
	Size = UDim2.fromOffset(280, 58),
	BackgroundColor3 = C.crimson,
	BackgroundTransparency = 0.1,
	BorderSizePixel = 0,
	Text = "",
	AutoButtonColor = false,
	ZIndex = 6,
}, panel)
local lockStroke = HorrorUI.stroke(lockBtn, C.blood, 1)
local lockFill = make("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = C.bloodBright, BorderSizePixel = 0, ZIndex = 6 }, lockBtn)
local lockText = label(lockBtn, "HOLD TO LOCK IN", F.title, 26, C.text, { Size = UDim2.fromScale(1, 1), TextXAlignment = Enum.TextXAlignment.Center, ZIndex = 7 })
HorrorUI.brackets(lockBtn, C.bloodBright, 8, 1, -4)

-- G: put it away / bring it back
local hideBtn = make("TextButton", {
	AnchorPoint = Vector2.new(1, 1),
	Position = UDim2.new(1, 0, 0, -6),
	Size = UDim2.fromOffset(190, 24),
	BackgroundColor3 = C.panel,
	BackgroundTransparency = 0.2,
	BorderSizePixel = 0,
	Text = "[G]  LOOK AROUND",
	FontFace = F.tech,
	TextSize = 12,
	TextColor3 = C.muted,
	AutoButtonColor = false,
	ZIndex = 8,
}, scaler)
HorrorUI.stroke(hideBtn, C.charcoal, 1)

-- the small reminder while it's put away
local pill = make("TextButton", {
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -150),
	Size = UDim2.fromOffset(460, 44),
	BackgroundColor3 = C.panel,
	BackgroundTransparency = 0.15,
	BorderSizePixel = 0,
	Text = "",
	AutoButtonColor = false,
	Visible = false,
}, holder)
HorrorUI.stroke(pill, C.blood, 1)
HorrorUI.brackets(pill, C.blood, 8, 1, -4)
local pillText = label(pill, "THE HOST IS WAITING  ·  [G] TO ANSWER", F.heading, 20, C.text, { Size = UDim2.fromScale(1, 1), TextXAlignment = Enum.TextXAlignment.Center })
HorrorUI.autoScale(pill, 1080, 0.6, 1.2)

-- the big stamp (WRONG / CORRECT / TIME'S UP) and the line under it
local stamp = label(scaler, "WRONG", F.title, 120, C.bloodBright, {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.44),
	Size = UDim2.fromOffset(800, 140),
	TextXAlignment = Enum.TextXAlignment.Center,
	Rotation = -7,
	TextTransparency = 1,
	ZIndex = 40,
})
local stampStroke = make("UIStroke", { Color = Color3.new(0, 0, 0), Thickness = 3, Transparency = 1 }, stamp)
local stampSub = label(scaler, "", F.body, 28, C.text, {
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.fromScale(0.5, 0.56),
	Size = UDim2.fromOffset(800, 40),
	TextXAlignment = Enum.TextXAlignment.Center,
	TextTransparency = 1,
	ZIndex = 40,
})
local stampSubStroke = make("UIStroke", { Color = Color3.new(0, 0, 0), Thickness = 2, Transparency = 1 }, stampSub)
local stampShade = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = C.black, BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 35 }, panel)

-- a Modal button frees the mouse from first person while the panel is out
local modal = make("TextButton", { Size = UDim2.fromOffset(0, 0), BackgroundTransparency = 1, Text = "", Modal = true, Visible = false, Selectable = false }, gui)

local function showStamp(text, sub, color, hold)
	stamp.Text = text
	stamp.TextColor3 = color or C.bloodBright
	stampSub.Text = sub or ""
	stamp.TextTransparency = 0
	stampStroke.Transparency = 0.2
	stampSub.TextTransparency = 0
	stampSubStroke.Transparency = 0.3
	stampShade.BackgroundTransparency = 0.35
	stamp.Size = UDim2.fromOffset(1100, 190)
	tween(stamp, 0.18, { Size = UDim2.fromOffset(800, 140) }, Enum.EasingStyle.Back)
	HorrorUI.glitch(stamp, 0.25)
	stampUntil = os.clock() + (hold or 2.2)
	task.delay(hold or 2.2, function()
		if os.clock() >= stampUntil - 0.01 then
			tween(stamp, 0.5, { TextTransparency = 1 })
			tween(stampStroke, 0.5, { Transparency = 1 })
			tween(stampSub, 0.5, { TextTransparency = 1 })
			tween(stampSubStroke, 0.5, { Transparency = 1 })
			tween(stampShade, 0.5, { BackgroundTransparency = 1 })
		end
	end)
end

--// HELPERS ---------------------------------------------------------------
local function hoverable(btn, onEnter, onLeave)
	btn.MouseEnter:Connect(function()
		HorrorUI.playSound("hover")
		if onEnter then
			onEnter()
		end
	end)
	btn.MouseLeave:Connect(function()
		if onLeave then
			onLeave()
		end
	end)
end

local function myId()
	return tostring(player.UserId)
end

-- who (other than me) is pointing at `key`
local function pointersAt(key)
	local names = {}
	if state and state.selections then
		for uid, s in pairs(state.selections) do
			if s.key == key and uid ~= myId() then
				table.insert(names, s.name)
			end
		end
	end
	table.sort(names)
	return names
end

local function canAnswer()
	if not state or state.phase ~= "Asking" then
		return false
	end
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	return hum ~= nil and hum.Health > 0 and not char:GetAttribute("Downed")
end

local function usingPad()
	return UserInputService.PreferredInput == Enum.PreferredInput.Gamepad
end

-- only the player the Host picked can lock in
local function isAnswerer()
	return state ~= nil and state.answererId == myId()
end

local function sendPick(key)
	myPick = key
	if state then
		actionRemote:FireServer("Select", state.id, key or "")
	end
end

--// PUZZLE DRAWERS --------------------------------------------------------
local DRAWERS = {}

-- RIDDLE: the question, then the answers to choose from
DRAWERS.riddle = {
	build = function(pz)
		local d = { rows = {} }
		local q = label(content, pz.prompt, F.body, 25, C.text, {
			Size = UDim2.new(1, 0, 0, 108),
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Center,
			TextYAlignment = Enum.TextYAlignment.Center,
			ZIndex = 6,
		})
		make("UITextSizeConstraint", { MaxTextSize = 25, MinTextSize = 14 }, q)
		q.TextScaled = true
		local list = make("Frame", { Position = UDim2.fromOffset(40, 118), Size = UDim2.new(1, -80, 1, -118), BackgroundTransparency = 1, ZIndex = 6 }, content)
		make("UIListLayout", { Padding = UDim.new(0, 7), SortOrder = Enum.SortOrder.LayoutOrder }, list)
		for i, opt in ipairs(pz.options) do
			local row = make("TextButton", {
				LayoutOrder = i,
				Size = UDim2.new(1, 0, 0, 44),
				BackgroundColor3 = C.black,
				BackgroundTransparency = 0.35,
				BorderSizePixel = 0,
				Text = "",
				AutoButtonColor = false,
				ZIndex = 7,
			}, list)
			local stroke = HorrorUI.stroke(row, C.charcoal, 1)
			local letter = label(row, opt.key, F.title, 26, C.blood, { Position = UDim2.fromOffset(14, 0), Size = UDim2.fromOffset(30, 44), TextXAlignment = Enum.TextXAlignment.Center, ZIndex = 8 })
			local text = label(row, opt.text, F.heading, 24, C.text, { Position = UDim2.fromOffset(58, 0), Size = UDim2.new(1, -300, 1, 0), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 8 })
			local strike = make("Frame", { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 52, 0.5, 0), Size = UDim2.new(0, 0, 0, 3), BackgroundColor3 = C.bloodBright, BorderSizePixel = 0, ZIndex = 9 }, row)
			local who = label(row, "", F.tech, 13, C.muted, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -14, 0, 0), Size = UDim2.new(0, 230, 1, 0), TextXAlignment = Enum.TextXAlignment.Right, TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 8 })
			local r = { key = opt.key, row = row, stroke = stroke, letter = letter, text = text, strike = strike, who = who, hover = false }
			d.rows[i] = r
			hoverable(row, function()
				r.hover = true
			end, function()
				r.hover = false
			end)
			row.Activated:Connect(function()
				if not canAnswer() or (state.wrong and state.wrong[opt.key]) then
					return
				end
				HorrorUI.playSound("click")
				sendPick(myPick ~= opt.key and opt.key or nil)
			end)
		end
		return d
	end,
	update = function(d, pz)
		for _, r in ipairs(d.rows) do
			local wrongBy = state.wrong and state.wrong[r.key]
			local mine = myPick == r.key
			if wrongBy then
				r.text.TextColor3 = C.dim
				r.letter.TextColor3 = C.dim
				r.stroke.Color = C.crimson
				r.row.BackgroundTransparency = 0.6
				r.strike.Size = UDim2.new(0, math.min(r.text.TextBounds.X + 16, r.row.AbsoluteSize.X - 300), 0, 3)
				r.who.Text = wrongBy == "?" and "WRONG" or ("WRONG  ·  ATE " .. string.upper(wrongBy))
				r.who.TextColor3 = C.blood
			else
				r.text.TextColor3 = mine and C.text or (r.hover and C.text or Color3.fromRGB(190, 182, 170))
				r.letter.TextColor3 = mine and C.bloodBright or C.blood
				r.stroke.Color = mine and C.bloodBright or (r.hover and C.charcoalLight or C.charcoal)
				r.row.BackgroundColor3 = mine and C.crimson or C.black
				r.row.BackgroundTransparency = mine and 0.25 or (r.hover and 0.2 or 0.35)
				r.strike.Size = UDim2.new(0, 0, 0, 3)
				local names = pointersAt(r.key)
				if mine then
					table.insert(names, 1, "YOU")
				end
				r.who.Text = #names > 0 and ("◂ " .. string.upper(table.concat(names, ", "))) or ""
				r.who.TextColor3 = mine and C.bloodBright or C.muted
			end
		end
	end,
	describe = function(pz, key)
		for _, o in ipairs(pz.options) do
			if o.key == key then
				return o.key .. ".  " .. o.text
			end
		end
		return key
	end,
}

-- CHESS: a board you click on (your piece, then where it goes)
local FILES = "abcdefgh"
local function sqName(f, r)
	return string.sub(FILES, f, f) .. r
end
local function isWhite(pc)
	return pc ~= nil and string.upper(pc) == pc
end
-- where a white piece could go (ignores check: it's only to help you see the moves)
local function destinations(pieces, from)
	local pc = pieces[from]
	local out = {}
	if not isWhite(pc) then
		return out
	end
	local f0 = string.find(FILES, string.sub(from, 1, 1), 1, true)
	local r0 = tonumber(string.sub(from, 2, 2))
	local function at(f, r)
		return pieces[sqName(f, r)]
	end
	local function inside(f, r)
		return f >= 1 and f <= 8 and r >= 1 and r <= 8
	end
	local function add(f, r)
		if inside(f, r) and not isWhite(at(f, r)) then
			out[sqName(f, r)] = true
		end
	end
	local function ray(df, dr)
		local f, r = f0 + df, r0 + dr
		while inside(f, r) do
			local there = at(f, r)
			if there then
				if not isWhite(there) then
					out[sqName(f, r)] = true
				end
				break
			end
			out[sqName(f, r)] = true
			f += df
			r += dr
		end
	end
	local kind = string.upper(pc)
	if kind == "R" or kind == "Q" then
		ray(1, 0)
		ray(-1, 0)
		ray(0, 1)
		ray(0, -1)
	end
	if kind == "B" or kind == "Q" then
		ray(1, 1)
		ray(1, -1)
		ray(-1, 1)
		ray(-1, -1)
	end
	if kind == "N" then
		for _, m in ipairs({ { 1, 2 }, { 2, 1 }, { -1, 2 }, { -2, 1 }, { 1, -2 }, { 2, -1 }, { -1, -2 }, { -2, -1 } }) do
			add(f0 + m[1], r0 + m[2])
		end
	end
	if kind == "K" then
		for df = -1, 1 do
			for dr = -1, 1 do
				if df ~= 0 or dr ~= 0 then
					add(f0 + df, r0 + dr)
				end
			end
		end
	end
	if kind == "P" then
		if inside(f0, r0 + 1) and not at(f0, r0 + 1) then
			out[sqName(f0, r0 + 1)] = true
			if r0 == 2 and not at(f0, r0 + 2) then
				out[sqName(f0, r0 + 2)] = true
			end
		end
		for _, df in ipairs({ -1, 1 }) do
			local there = inside(f0 + df, r0 + 1) and at(f0 + df, r0 + 1)
			if there and not isWhite(there) then
				out[sqName(f0 + df, r0 + 1)] = true
			end
		end
	end
	return out
end

-- one piece: its picture (body, then outline on top)
local function pieceToken(parent, pc, size, zIndex, props)
	local white = isWhite(pc)
	local icon = PIECE_ICONS[string.upper(pc)]
	local holder = make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(size, size),
		BackgroundTransparency = 1,
		ZIndex = zIndex,
	}, parent)
	for k, v in pairs(props or {}) do
		holder[k] = v
	end
	for layer, colour in pairs({
		body = white and WHITE_PC or BLACK_PC,
		edge = white and Color3.fromRGB(26, 18, 18) or C.bloodBright,
	}) do
		make("ImageLabel", {
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			Image = icon and icon[layer] or "",
			ImageColor3 = colour,
			ScaleType = Enum.ScaleType.Fit,
			ZIndex = zIndex + (layer == "edge" and 1 or 0),
		}, holder)
	end
	return holder
end

local SQ = 44
DRAWERS.chess = {
	build = function(pz)
		local d = { squares = {}, selected = nil }
		local boardFrame = make("Frame", { Position = UDim2.fromOffset(22, 2), Size = UDim2.fromOffset(SQ * 8, SQ * 8), BackgroundColor3 = C.black, BorderSizePixel = 0, ZIndex = 6 }, content)
		HorrorUI.stroke(boardFrame, C.charcoalLight, 2)
		HorrorUI.brackets(boardFrame, C.blood, 12, 1, -6)
		for r = 1, 8 do
			label(content, tostring(r), F.tech, 12, C.muted, { Position = UDim2.fromOffset(4, 2 + (8 - r) * SQ), Size = UDim2.fromOffset(14, SQ), TextXAlignment = Enum.TextXAlignment.Center, ZIndex = 6 })
		end
		for f = 1, 8 do
			label(content, string.sub(FILES, f, f), F.tech, 12, C.muted, { Position = UDim2.fromOffset(22 + (f - 1) * SQ, 4 + 8 * SQ), Size = UDim2.fromOffset(SQ, 14), TextXAlignment = Enum.TextXAlignment.Center, ZIndex = 6 })
		end
		for f = 1, 8 do
			for r = 1, 8 do
				local name = sqName(f, r)
				local light = (f + r) % 2 == 1
				local sq = make("TextButton", {
					Position = UDim2.fromOffset((f - 1) * SQ, (8 - r) * SQ),
					Size = UDim2.fromOffset(SQ, SQ),
					BackgroundColor3 = light and LIGHT_SQ or DARK_SQ,
					BorderSizePixel = 0,
					Text = "",
					AutoButtonColor = false,
					ZIndex = 7,
				}, boardFrame)
				local pc = pz.pieces[name]
				local piece = pc and pieceToken(sq, pc, 40, 9)
				local ring = make("UIStroke", { Color = C.bloodBright, Thickness = 3, Transparency = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, sq)
				local dot = make("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(12, 12), BackgroundColor3 = C.bloodBright, BackgroundTransparency = 0.15, BorderSizePixel = 0, Visible = false, ZIndex = 10 }, sq)
				dot.Rotation = 45 -- (a small diamond: no round corners in this UI)
				local cross = label(sq, "✕", F.title, 30, C.bloodBright, { Size = UDim2.fromScale(1, 1), TextXAlignment = Enum.TextXAlignment.Center, TextTransparency = 1, ZIndex = 11 })
				local chip = label(sq, "", F.techBold, 9, C.text, { AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 1, 1, -1), Size = UDim2.new(1, -2, 0, 11), BackgroundTransparency = 0.1, BackgroundColor3 = C.crimson, TextXAlignment = Enum.TextXAlignment.Center, TextTruncate = Enum.TextTruncate.AtEnd, Visible = false, ZIndex = 12 })
				d.squares[name] = { btn = sq, piece = piece, ring = ring, dot = dot, cross = cross, chip = chip, light = light }
				sq.Activated:Connect(function()
					if not canAnswer() then
						return
					end
					if isWhite(pz.pieces[name]) then
						-- pick up one of your pieces (again to put it down)
						d.selected = d.selected ~= name and name or nil
						HorrorUI.playSound("hover")
					elseif d.selected and destinations(pz.pieces, d.selected)[name] then
						local key = d.selected .. name
						if not (state.wrong and state.wrong[key]) then
							HorrorUI.playSound("click")
							sendPick(key)
						end
						d.selected = nil
					else
						d.selected = nil
					end
				end)
			end
		end

		-- the right-hand column: what to do, how the pieces move, what's been tried
		local x = 22 + SQ * 8 + 30
		local col = make("Frame", { Position = UDim2.fromOffset(x, 0), Size = UDim2.new(1, -x, 1, 0), BackgroundTransparency = 1, ZIndex = 6 }, content)
		HorrorUI.tag(col, "// POSITION: " .. string.upper(pz.name or "?"), { Size = UDim2.new(1, 0, 0, 14), ZIndex = 6 })
		label(col, pz.prompt, F.body, 17, C.text, { Position = UDim2.fromOffset(0, 18), Size = UDim2.new(1, 0, 0, 66), TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top, ZIndex = 6 })
		label(col, "Pale pieces are YOURS (white), black pieces are its. Click one of yours, then a red dot to move it.", F.tech, 12, C.muted, { Position = UDim2.fromOffset(0, 86), Size = UDim2.new(1, 0, 0, 30), TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top, ZIndex = 6 })
		HorrorUI.tag(col, "HOW THEY MOVE", { Position = UDim2.fromOffset(0, 122), Size = UDim2.new(1, 0, 0, 14), ZIndex = 6 })
		for i, m in ipairs(HOW_THEY_MOVE) do
			local y = 138 + (i - 1) * 22
			pieceToken(col, m[1], 18, 6, { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.fromOffset(2, y + 11) })
			label(col, m[2] .. "  —  " .. m[3], F.tech, 12, C.muted, { Position = UDim2.fromOffset(28, y), Size = UDim2.new(1, -28, 0, 22), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 6 })
		end
		HorrorUI.tag(col, "STRUCK OFF", { Position = UDim2.fromOffset(0, 278), Size = UDim2.new(1, 0, 0, 14), ZIndex = 6 })
		d.struck = label(col, "nothing yet", F.tech, 12, C.dim, { Position = UDim2.fromOffset(0, 294), Size = UDim2.new(1, 0, 0, 60), TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top, ZIndex = 6 })
		return d
	end,
	update = function(d, pz)
		local dests = d.selected and destinations(pz.pieces, d.selected) or {}
		-- who is pointing where (their move's target square gets their name)
		local chips = {}
		if state.selections then
			for uid, s in pairs(state.selections) do
				if typeof(s.key) == "string" and #s.key == 4 then
					local to = string.sub(s.key, 3, 4)
					chips[to] = chips[to] or {}
					table.insert(chips[to], uid == myId() and "YOU" or string.upper(s.name))
				end
			end
		end
		local pickFrom = myPick and string.sub(myPick, 1, 2)
		local pickTo = myPick and string.sub(myPick, 3, 4)
		local wrongTo = {}
		local struck = {}
		for key, by in pairs(state.wrong or {}) do
			wrongTo[string.sub(key, 3, 4)] = true
			local pc = pz.pieces[string.sub(key, 1, 2)]
			table.insert(struck, (PIECE_NAMES[string.upper(pc or "")] or "?") .. " " .. string.sub(key, 1, 2) .. "→" .. string.sub(key, 3, 4) .. (by ~= "?" and ("  (ate " .. by .. ")") or ""))
		end
		d.struck.Text = #struck > 0 and table.concat(struck, "\n") or "nothing yet"
		d.struck.TextColor3 = #struck > 0 and C.blood or C.dim
		for name, s in pairs(d.squares) do
			local ringOn = name == d.selected or name == pickFrom or name == pickTo
			s.ring.Transparency = ringOn and 0 or 1
			s.ring.Color = name == d.selected and C.text or C.bloodBright
			s.dot.Visible = dests[name] == true
			s.cross.TextTransparency = wrongTo[name] and 0.35 or 1
			local c = chips[name]
			s.chip.Visible = c ~= nil
			s.chip.Text = c and table.concat(c, ",") or ""
			s.btn.BackgroundColor3 = (name == pickTo) and C.crimson or (s.light and LIGHT_SQ or DARK_SQ)
		end
	end,
	describe = function(pz, key)
		local pc = pz.pieces[string.sub(key, 1, 2)]
		return (PIECE_NAMES[string.upper(pc or "")] or "Piece") .. "  " .. string.sub(key, 1, 2) .. "  →  " .. string.sub(key, 3, 4)
	end,
}

--// SHOWING IT ------------------------------------------------------------
local function clearContent()
	for _, c in ipairs(content:GetChildren()) do
		c:Destroy()
	end
	built = nil
end

local function setVisible()
	local active = state ~= nil
	gui.Enabled = active
	panel.Visible = active and open
	hideBtn.Visible = active and open
	pill.Visible = active and not open
	modal.Visible = active and open
	vignette.BackgroundTransparency = active and 0.55 or 1
end

local function rebuildIfNeeded()
	local pz = state and state.puzzle
	if not pz then
		clearContent()
		return
	end
	if built and built.id == state.id and built.type == pz.type then
		return
	end
	clearContent()
	local drawer = DRAWERS[pz.type]
	if not drawer then
		label(content, "(an unknown kind of puzzle)", F.body, 20, C.muted, { Size = UDim2.fromScale(1, 1), TextXAlignment = Enum.TextXAlignment.Center })
		return
	end
	built = { id = state.id, type = pz.type, drawer = drawer, data = drawer.build(pz) }
	title.Text = pz.title or "A GAME"
	HorrorUI.glitch(title, 0.3)
end

-- with a controller, the selection box sits on the puzzle while it's out, and comes off when it's put away
local function updateSelection()
	local sel = GuiService.SelectedObject
	local inGui = sel ~= nil and sel:IsDescendantOf(gui)
	if not (state and open and usingPad()) then
		if inGui then
			GuiService.SelectedObject = nil
		end
		return
	end
	if inGui and sel.Visible then
		return
	end
	for _, d in ipairs(content:GetDescendants()) do
		if d:IsA("GuiButton") and d.Visible then
			GuiService.SelectedObject = d
			return
		end
	end
end

local function refresh()
	setVisible()
	updateSelection()
	hideBtn.Text = usingPad() and "[Y]  LOOK AROUND" or "[G]  LOOK AROUND"
	if not state then
		return
	end
	rebuildIfNeeded()
	local pz = state.puzzle
	tagLabel.Text = "// THE HOST'S GAME  ·  ROOM " .. tostring(state.room) .. "  ·  " .. tostring(state.members or 1) .. " PLAYING"
	speech.Text = state.line and ("\u{201C}" .. state.line .. "\u{201D}") or ""
	-- your pick (dropped if it's been struck off)
	if myPick and state.wrong and state.wrong[myPick] then
		myPick = nil
	end
	if pz and built and myPick then
		pickLabel.Text = built.drawer.describe(pz, myPick)
		pickLabel.TextColor3 = C.text
	else
		pickLabel.Text = "- point at an answer -"
		pickLabel.TextColor3 = C.dim
	end
	if built and pz then
		built.drawer.update(built.data, pz)
	end
	local mineToAnswer = isAnswerer()
	local ok = canAnswer() and mineToAnswer and myPick ~= nil
	if state.phase ~= "Asking" then
		lockText.Text = "..."
	elseif not mineToAnswer then
		lockText.Text = "NOT YOUR TURN"
	else
		lockText.Text = ok and (usingPad() and "HOLD [X] TO LOCK IN" or "HOLD TO LOCK IN") or "PICK AN ANSWER"
	end
	if mineToAnswer then
		warnLabel.Text = "YOU must answer for the group. If it's wrong, someone at random gets eaten."
		warnLabel.TextColor3 = C.bloodBright
	else
		warnLabel.Text = string.upper(state.answerer or "someone") .. " must answer. Point to help. Wrong = someone random is eaten."
		warnLabel.TextColor3 = C.muted
	end
	lockText.TextColor3 = ok and C.text or C.dim
	lockStroke.Color = ok and C.bloodBright or C.charcoal
	lockBtn.BackgroundColor3 = ok and C.crimson or C.black
end

-- the clock (every frame)
RunService.RenderStepped:Connect(function()
	if not state then
		return
	end
	local left = state.deadline and math.max(0, state.deadline - workspace:GetServerTimeNow()) or (state.remaining or 0)
	local txt = string.format("%02d:%02d", math.floor(left / 60), math.floor(left % 60))
	timerLabel.Text = txt
	pillText.Text = "THE HOST IS WAITING  ·  " .. (usingPad() and "[Y]" or "[G]") .. " TO ANSWER  ·  " .. txt
	timerBar.Size = UDim2.fromScale(math.clamp(left / 150, 0, 1), 1)
	local hurry = left <= 25 and state.phase == "Asking" and state.deadline ~= nil
	local pulse = hurry and (0.5 + 0.5 * math.sin(os.clock() * 8)) or 0
	timerLabel.TextColor3 = hurry and C.bloodBright:Lerp(C.text, 1 - pulse) or C.text
	glow.ImageTransparency = hurry and (0.35 + 0.4 * (1 - pulse)) or 0.78
	timerTag.Text = state.deadline and "BEFORE IT GETS HUNGRY" or "CLOCK STOPPED"
end)

--// LOCK IN (hold) -------------------------------------------------------
local holding = false
local holdStart = 0
local function cancelHold()
	holding = false
	tween(lockFill, 0.15, { Size = UDim2.fromScale(0, 1) })
end
local function beginHold()
	if holding or not (canAnswer() and isAnswerer() and myPick) then
		return
	end
	holding = true
	holdStart = os.clock()
	lockFill.Size = UDim2.fromScale(0, 1)
	tween(lockFill, HOLD_TIME, { Size = UDim2.fromScale(1, 1) }, Enum.EasingStyle.Linear)
	HorrorUI.playSound("hover")
	local id = state.id
	local key = myPick
	task.delay(HOLD_TIME, function()
		if holding and os.clock() - holdStart >= HOLD_TIME - 0.05 and state and state.id == id and myPick == key and canAnswer() and isAnswerer() then
			holding = false
			HorrorUI.playSound("click")
			lockText.Text = "LOCKED IN"
			actionRemote:FireServer("Submit", id, key)
			task.delay(0.4, function()
				lockFill.Size = UDim2.fromScale(0, 1)
			end)
		end
	end)
end
lockBtn.MouseButton1Down:Connect(beginHold)
lockBtn.MouseButton1Up:Connect(cancelHold)
-- controller: hold X (while the puzzle is out)
UserInputService.InputBegan:Connect(function(input)
	if input.KeyCode == LOCK_PAD and state and open then
		beginHold()
	end
end)
UserInputService.InputEnded:Connect(function(input)
	if input.KeyCode == LOCK_PAD and holding then
		cancelHold()
	end
end)
lockBtn.MouseLeave:Connect(function()
	if holding then
		cancelHold()
	end
end)

--// PUTTING IT AWAY -------------------------------------------------------
local function toggle()
	if not state then
		return
	end
	open = not open
	HorrorUI.playSound("click")
	refresh()
end
hideBtn.Activated:Connect(toggle)
pill.Activated:Connect(toggle)
UserInputService.InputBegan:Connect(function(input, typing)
	if typing then
		return
	end
	if input.KeyCode == TOGGLE_KEY or input.KeyCode == TOGGLE_PAD then
		toggle()
	end
end)

-- the mouse is free while the panel is out (first person locks it every frame)
RunService:BindToRenderStep("HostPuzzleMouse", Enum.RenderPriority.Camera.Value + 7, function()
	if state and open and gui.Enabled then
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		UserInputService.MouseIconEnabled = true
	end
end)

--// FROM THE SERVER -------------------------------------------------------
local lastPhase, lastVictim
local opened = false -- the screen has come up (or been called up) for this game
local function onState(snap)
	local newGame = not state or state.id ~= snap.id
	local prevPhase = state and state.phase
	state = snap
	if newGame then
		myPick = nil
		open = false -- (not straight away: it bows and introduces itself first)
		opened = false
		lastPhase, lastVictim = nil, nil
	end
	-- the screen slides up a moment after it has finished its bow and started asking
	if not opened and snap.phase ~= "Intro" and snap.phase ~= "Waiting" then
		opened = true
		local id = snap.id
		task.delay(OPEN_DELAY, function()
			if state and state.id == id and not open then
				open = true
				scaler.Position = UDim2.fromScale(0.5, 0.6)
				tween(scaler, 0.45, { Position = UDim2.fromScale(0.5, 0.53) }, Enum.EasingStyle.Quint)
				refresh()
			end
		end)
	end
	-- (my pick follows what the server has for me)
	local mine = snap.selections and snap.selections[myId()]
	if mine then
		myPick = mine.key
	elseif snap.phase ~= "Asking" then
		myPick = nil
	end
	if snap.phase ~= prevPhase or snap.victim ~= lastVictim then
		if snap.phase == "Punish" and snap.victim and snap.victim ~= lastVictim then
			local me = snap.victim == player.DisplayName
			showStamp(snap.note == "timeout" and "TIME'S UP" or "WRONG", me and "It's behind you." or (snap.victim .. " is being eaten."), C.bloodBright, 3.2)
		elseif snap.phase == "Punish" and prevPhase ~= "Punish" then
			showStamp(snap.note == "timeout" and "TIME'S UP" or "WRONG", "...", C.bloodBright, 1.2)
		elseif snap.phase == "Solved" and snap.note ~= "bored" then
			showStamp("CORRECT", (snap.solvedBy or "Someone") .. ": " .. (snap.solvedAnswer or "") .. ".  It is not pleased.", C.text, 3)
		elseif snap.phase == "Solved" then
			showStamp("IT'S BORED", "The way is open.", C.text, 3)
		end
		lastPhase, lastVictim = snap.phase, snap.victim
	end
	refresh()
end

eventRemote.OnClientEvent:Connect(function(kind, a, b)
	if kind == "State" and typeof(a) == "table" then
		onState(a)
	elseif kind == "Select" and state and a == state.id and typeof(b) == "table" then
		state.selections = b
		-- (my pick is whatever the server has for me)
		local mine = b[myId()]
		myPick = mine and mine.key or nil
		refresh()
	elseif kind == "Close" and state and (a == nil or a == state.id) then
		-- leave the CORRECT stamp up for a moment, then go
		local id = state.id
		task.delay(state.phase == "Solved" and 1.2 or 0, function()
			if state and state.id == id then
				state = nil
				myPick = nil
				clearContent()
				cancelHold()
				refresh()
				UserInputService.MouseBehavior = Enum.MouseBehavior.Default
			end
		end)
	end
end)

-- dead or down: nothing to answer with (the screen stays, so you can watch)
player.CharacterAdded:Connect(function()
	state = nil
	clearContent()
	refresh()
end)

UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(refresh)
setVisible()
