--[[
	SPINETINGLER - Run results (XP after death)
	------------------------------------------------------------
	SETUP: LocalScript in StarterPlayer > StarterPlayerScripts (the game).

	After the death screen, shows how deep you got and the XP it earned: the
	number counts up, the level bar fills, and if you levelled up the bar
	flashes, the level number pops and you're told about the new perk points.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local resultsRemote = ReplicatedStorage:WaitForChild("RunResults")

local SHOW_AFTER = 5.5 -- seconds after death (lets the death screen play first)
local SHOW_FOR = 7

local RED = Color3.fromRGB(170, 25, 25)
local PALE = Color3.fromRGB(235, 220, 210)

local function make(class, props, parent)
	local i = Instance.new(class)
	for k, v in pairs(props) do
		i[k] = v
	end
	i.Parent = parent
	return i
end

local gui = make("ScreenGui", { Name = "RunResults", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 1001, Enabled = false }, playerGui)
local panel = make("CanvasGroup", {
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -24), -- bottom of the screen, clear of the menu buttons
	Size = UDim2.fromOffset(420, 210),
	BackgroundColor3 = Color3.fromRGB(14, 10, 10),
	BackgroundTransparency = 0.1,
	GroupTransparency = 1,
}, gui)
make("UICorner", { CornerRadius = UDim.new(0, 12) }, panel)
make("UIStroke", { Color = RED, Thickness = 2, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, panel)
local scale = make("UIScale", { Scale = 0.9 }, panel)

make("TextLabel", { Text = "YOU REACHED", Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = Color3.fromRGB(200, 70, 70), BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 16), Size = UDim2.new(1, 0, 0, 16) }, panel)
local roomLabel = make("TextLabel", { Text = "ROOM 0", Font = Enum.Font.GothamBlack, TextSize = 34, TextColor3 = PALE, BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 34), Size = UDim2.new(1, 0, 0, 38) }, panel)
local xpLabel = make("TextLabel", { Text = "+0 XP", Font = Enum.Font.GothamBold, TextSize = 22, TextColor3 = Color3.fromRGB(255, 200, 120), BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 76), Size = UDim2.new(1, 0, 0, 26) }, panel)

local badge = make("Frame", { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 26, 0, 136), Size = UDim2.fromOffset(46, 46), BackgroundColor3 = RED }, panel)
make("UICorner", { CornerRadius = UDim.new(1, 0) }, badge)
local badgeScale = make("UIScale", {}, badge)
local levelLabel = make("TextLabel", { Text = "1", Font = Enum.Font.GothamBlack, TextSize = 20, TextColor3 = Color3.new(1, 1, 1), BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }, badge)
make("TextLabel", { Text = "LV", Font = Enum.Font.GothamBold, TextSize = 9, TextColor3 = Color3.fromRGB(255, 200, 200), BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 2), Size = UDim2.new(1, 0, 0, 10) }, badge)

local barBack = make("Frame", { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 86, 0, 136), Size = UDim2.new(1, -112, 0, 12), BackgroundColor3 = Color3.fromRGB(40, 22, 22), BorderSizePixel = 0 }, panel)
make("UICorner", { CornerRadius = UDim.new(1, 0) }, barBack)
local barFill = make("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = Color3.fromRGB(220, 60, 50), BorderSizePixel = 0 }, barBack)
make("UICorner", { CornerRadius = UDim.new(1, 0) }, barFill)
local barText = make("TextLabel", { Text = "", Font = Enum.Font.Gotham, TextSize = 11, TextColor3 = Color3.fromRGB(200, 170, 170), BackgroundTransparency = 1, AnchorPoint = Vector2.new(0, 0), Position = UDim2.new(0, 86, 0, 146), Size = UDim2.new(1, -112, 0, 14), TextXAlignment = Enum.TextXAlignment.Right }, panel)

local note = make("TextLabel", { Text = "", Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = Color3.fromRGB(255, 210, 120), BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 172), Size = UDim2.new(1, 0, 0, 18), TextTransparency = 1 }, panel)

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
	levelLabel.Text = tostring(r.fromLevel)
	barFill.Size = UDim2.fromScale(math.clamp(r.fromXP / r.fromXPNext, 0, 1), 1)
	barText.Text = ("%d / %d XP"):format(r.fromXP, r.fromXPNext)
	note.TextTransparency = 1
	gui.Enabled = true
	scale.Scale = 0.9
	tween(panel, 0.5, { GroupTransparency = 0 })
	tween(scale, 0.6, { Scale = 1 }, Enum.EasingStyle.Back)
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
		barFill.BackgroundColor3 = Color3.new(1, 1, 1)
		tween(barFill, 0.4, { BackgroundColor3 = Color3.fromRGB(220, 60, 50) })
		badgeScale.Scale = 1.45
		tween(badgeScale, 0.5, { Scale = 1 }, Enum.EasingStyle.Back)
		barFill.Size = UDim2.fromScale(0, 1)
	end
	tween(barFill, 0.6, { Size = UDim2.fromScale(math.clamp(r.xp / r.xpNext, 0, 1), 1) })
	barText.Text = ("%d / %d XP"):format(r.xp, r.xpNext)

	if r.levelsGained > 0 then
		note.Text = ("LEVEL UP!  +%d PERK POINT%s"):format(r.levelsGained, r.levelsGained > 1 and "S" or "")
	elseif not r.saved then
		note.Text = "(progress not saved: no data access)"
		note.TextColor3 = Color3.fromRGB(150, 130, 130)
	else
		note.Text = ""
	end
	tween(note, 0.4, { TextTransparency = 0 })

	task.wait(SHOW_FOR)
	tween(panel, 0.8, { GroupTransparency = 1 }).Completed:Wait()
	gui.Enabled = false
	busy = false
end)
