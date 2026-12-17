--[[
	SPINETINGLER - Run results (XP after death)
	------------------------------------------------------------
	SETUP: LocalScript in StarterPlayer > StarterPlayerScripts (the game).
	Uses ReplicatedStorage > HorrorUI for its look.

	After the death screen, shows how deep you got and the XP it earned, as a small field
	report: the number counts up, the segmented level bar fills, and if you levelled up the
	bar flashes, the level number jumps and you're told how many levels you gained.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local HorrorUI = require(ReplicatedStorage:WaitForChild("HorrorUI"))
local C, F = HorrorUI.Colors, HorrorUI.Fonts

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local resultsRemote = ReplicatedStorage:WaitForChild("RunResults")

--// CONFIG ------------------------------------------------------
local SHOW_AFTER = 5.5 -- seconds after death (lets the death screen play first)
local SHOW_FOR = 7
local XP_COLOR = Color3.fromRGB(222, 196, 150) -- the XP number (a worn, pale gold)
--// END CONFIG --------------------------------------------------

local make = HorrorUI.make

local old = playerGui:FindFirstChild("RunResults")
if old then
	old:Destroy()
end

local gui = make("ScreenGui", { Name = "RunResults", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 1001, Enabled = false }, playerGui)
local panel = make("CanvasGroup", {
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -24), -- bottom of the screen, clear of the menu buttons
	Size = UDim2.fromOffset(440, 214),
	BackgroundColor3 = C.black,
	BackgroundTransparency = 0.12,
	GroupTransparency = 1,
}, gui)
HorrorUI.stroke(panel, C.charcoal, 1)
HorrorUI.texture(panel, "scratches", 0.5)
local scale = make("UIScale", { Scale = 0.9 }, panel)
local fitScale = HorrorUI.autoScale(gui, 1080, 0.6, 1.4)
fitScale.Parent = nil
local function fitted()
	return fitScale.Scale
end

-- red edge along the top
make("Frame", { Size = UDim2.new(1, 0, 0, 2), BackgroundColor3 = C.blood, BorderSizePixel = 0, ZIndex = 3 }, panel)

HorrorUI.tag(panel, "// FIELD REPORT", { Position = UDim2.fromOffset(22, 14), Size = UDim2.fromOffset(200, 12), TextColor3 = C.bloodBright })
HorrorUI.tag(panel, "DEEPEST POINT REACHED", { Position = UDim2.fromOffset(22, 34), Size = UDim2.fromOffset(240, 12) })
local roomLabel = HorrorUI.label(panel, "ROOM 0", F.title, 40, C.text, { Position = UDim2.fromOffset(20, 46), Size = UDim2.fromOffset(260, 46) })
local xpLabel = HorrorUI.label(panel, "+0 XP", F.heading, 26, XP_COLOR, {
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -22, 0, 54),
	Size = UDim2.fromOffset(160, 32),
	TextXAlignment = Enum.TextXAlignment.Right,
})
-- the difficulty and what it multiplied the XP by
local diffLabel = HorrorUI.label(panel, "", F.tech, 10, C.muted, {
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -22, 0, 86),
	Size = UDim2.fromOffset(240, 12),
	TextXAlignment = Enum.TextXAlignment.Right,
})
HorrorUI.rule(panel, { Position = UDim2.fromOffset(22, 102), Size = UDim2.new(1, -44, 0, 1) })

-- level: a square badge and a segmented bar
local badge = make("Frame", { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 22, 0, 140), Size = UDim2.fromOffset(46, 46), BackgroundColor3 = C.crimson, BorderSizePixel = 0 }, panel)
HorrorUI.stroke(badge, C.bloodBright, 1)
local badgeScale = make("UIScale", {}, badge)
local levelLabel = HorrorUI.label(badge, "1", F.title, 22, C.text, { Size = UDim2.new(1, 0, 1, 4), Position = UDim2.fromOffset(0, 2), TextXAlignment = Enum.TextXAlignment.Center })
HorrorUI.label(badge, "LV", F.tech, 9, C.muted, { Position = UDim2.fromOffset(3, 1), Size = UDim2.fromOffset(20, 10) })

local barBack = make("Frame", { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 82, 0, 134), Size = UDim2.new(1, -104, 0, 8), BackgroundColor3 = Color3.fromRGB(20, 10, 10), BorderSizePixel = 0 }, panel)
HorrorUI.stroke(barBack, C.charcoal, 1)
local barFill = make("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = C.blood, BorderSizePixel = 0, ZIndex = 2 }, barBack)
for n = 1, 19 do
	make("Frame", { Position = UDim2.new(n / 20, -1, 0, 0), Size = UDim2.new(0, 2, 1, 0), BackgroundColor3 = Color3.fromRGB(8, 5, 5), BorderSizePixel = 0, ZIndex = 3 }, barBack)
end
local barText = HorrorUI.label(panel, "", F.tech, 10, C.muted, { Position = UDim2.new(0, 82, 0, 144), Size = UDim2.new(1, -104, 0, 14), TextXAlignment = Enum.TextXAlignment.Right })

local note = HorrorUI.label(panel, "", F.heading, 16, C.bloodBright, { Position = UDim2.fromOffset(0, 176), Size = UDim2.new(1, 0, 0, 20), TextXAlignment = Enum.TextXAlignment.Center, TextTransparency = 1 })

local function tween(obj, t, props, style)
	local tw = TweenService:Create(obj, TweenInfo.new(t, style or Enum.EasingStyle.Quad, Enum.EasingDirection.Out), props)
	tw:Play()
	return tw
end

local busy = false
resultsRemote.OnClientEvent:Connect(function(r)
	if typeof(r) ~= "table" or busy then
		return
	end
	busy = true
	task.wait(SHOW_AFTER)
	roomLabel.Text = "ROOM " .. tostring(r.room or 0)
	xpLabel.Text = "+0 XP"
	local rw = tonumber(r.rewards) or 1
	diffLabel.Text = type(r.difficulty) == "string" and ("%s  -  XP x%g"):format(r.difficulty, rw) or ""
	diffLabel.TextColor3 = rw > 1 and C.bloodBright or C.muted
	levelLabel.Text = tostring(r.fromLevel)
	barFill.Size = UDim2.fromScale(math.clamp(r.fromXP / r.fromXPNext, 0, 1), 1)
	barText.Text = ("%d / %d XP"):format(r.fromXP, r.fromXPNext)
	note.TextTransparency = 1
	gui.Enabled = true
	local base = fitted()
	scale.Scale = base * 0.9
	tween(panel, 0.5, { GroupTransparency = 0 })
	tween(scale, 0.6, { Scale = base }, Enum.EasingStyle.Back)
	task.wait(0.6)

	-- the XP counts up
	local steps = 30
	for i = 1, steps do
		xpLabel.Text = ("+%d XP"):format(math.floor(r.gained * i / steps))
		task.wait(0.03)
	end

	-- the bar fills, once per level gained, then to where it ends up
	local level = r.fromLevel
	for _ = 1, r.levelsGained do
		tween(barFill, 0.45, { Size = UDim2.fromScale(1, 1) }).Completed:Wait()
		level += 1
		levelLabel.Text = tostring(level)
		barFill.BackgroundColor3 = C.text
		tween(barFill, 0.4, { BackgroundColor3 = C.blood })
		badgeScale.Scale = 1.35
		tween(badgeScale, 0.5, { Scale = 1 }, Enum.EasingStyle.Back)
		HorrorUI.glitch(levelLabel, 0.15)
		barFill.Size = UDim2.fromScale(0, 1)
	end
	tween(barFill, 0.6, { Size = UDim2.fromScale(math.clamp(r.xp / r.xpNext, 0, 1), 1) })
	barText.Text = ("%d / %d XP"):format(r.xp, r.xpNext)

	if r.levelsGained > 0 then
		note.Text = ("LEVEL UP   +%d LEVEL%s"):format(r.levelsGained, r.levelsGained > 1 and "S" or "")
		note.TextColor3 = C.bloodBright
	elseif not r.saved then
		note.Text = "(progress not saved: no data access)"
		note.TextColor3 = C.muted
	else
		note.Text = ""
	end
	tween(note, 0.4, { TextTransparency = 0 })

	task.wait(SHOW_FOR)
	tween(panel, 0.8, { GroupTransparency = 1 }).Completed:Wait()
	gui.Enabled = false
	busy = false
end)
