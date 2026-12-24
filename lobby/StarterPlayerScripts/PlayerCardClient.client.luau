--[[
	SPINETINGLER - Player card (the LOBBY place)
	------------------------------------------------------------
	LocalScript in StarterPlayer > StarterPlayerScripts (the LOBBY place). The card in the top-right corner of
	the title screen: level, XP bar and FUNDS. FUNDS are spent at the headquarters, inside the game (EquipmentService).
	Replaced ModTerminalClient, which also drew the old modification terminal.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Progression = require(ReplicatedStorage:WaitForChild("Progression"))
local HorrorUI = require(ReplicatedStorage:WaitForChild("HorrorUI"))
local C, F = HorrorUI.Colors, HorrorUI.Fonts
local make, tween = HorrorUI.make, HorrorUI.tween

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local function money(n)
	local s = tostring(math.floor(math.max(0, n) + 0.5)):reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return "£" .. (s:sub(1, 1) == "," and s:sub(2) or s)
end
assert(money(1240) == "£1,240" and money(50000) == "£50,000", "money format")

local gui = make("ScreenGui", { Name = "PlayerCardGui", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 110, ZIndexBehavior = Enum.ZIndexBehavior.Sibling }, playerGui)

--// PLAYER CARD (top right, always visible) -------------------------
local card = make("Frame", { BorderSizePixel = 0, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -20, 0, 20), Size = UDim2.fromOffset(260, 94), BackgroundColor3 = C.black, BackgroundTransparency = 0.15 }, gui)
HorrorUI.stroke(card, C.charcoal, 1)
HorrorUI.brackets(card, C.blood, 7, 1, -3)
HorrorUI.autoScale(card, 1080, 0.6, 1.4)
local badge = make("Frame", { Position = UDim2.fromOffset(10, 10), Size = UDim2.fromOffset(48, 48), BackgroundColor3 = C.crimson, BorderSizePixel = 0 }, card)
HorrorUI.stroke(badge, C.bloodBright, 1)
local badgeScale = make("UIScale", {}, badge)
HorrorUI.label(badge, "LV", F.tech, 9, C.muted, { Position = UDim2.fromOffset(3, 1), Size = UDim2.fromOffset(20, 10) })
local cardLevel = HorrorUI.label(badge, "1", F.title, 24, C.text, { Size = UDim2.new(1, 0, 1, 4), Position = UDim2.fromOffset(0, 2), TextXAlignment = Enum.TextXAlignment.Center })
HorrorUI.label(card, string.upper(player.DisplayName), F.heading, 17, C.text, { Position = UDim2.fromOffset(70, 8), Size = UDim2.new(1, -80, 0, 20), TextTruncate = Enum.TextTruncate.AtEnd })
local barBack = make("Frame", { Position = UDim2.fromOffset(70, 32), Size = UDim2.new(1, -82, 0, 6), BackgroundColor3 = Color3.fromRGB(20, 10, 10), BorderSizePixel = 0 }, card)
HorrorUI.stroke(barBack, C.charcoal, 1)
local cardBar = make("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = C.blood, BorderSizePixel = 0 }, barBack)
local cardXP = HorrorUI.label(card, "", F.tech, 10, C.muted, { Position = UDim2.fromOffset(70, 44), Size = UDim2.new(1, -82, 0, 14) })
make("Frame", { Position = UDim2.fromOffset(10, 66), Size = UDim2.new(1, -20, 0, 1), BackgroundColor3 = C.charcoal, BorderSizePixel = 0 }, card)
HorrorUI.label(card, "// FUNDS", F.tech, 10, C.muted, { Position = UDim2.fromOffset(10, 73), Size = UDim2.fromOffset(100, 14) })
local cardMoney = HorrorUI.label(card, "£0", F.title, 17, C.text, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 69), Size = UDim2.fromOffset(160, 20), TextXAlignment = Enum.TextXAlignment.Right })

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

-- once, after the update that replaced modifications: what they cost came back (PlayerProfile)
local function drawRefund()
	local back = player:GetAttribute("ModsRefund")
	if typeof(back) == "number" and back > 0 and not card:FindFirstChild("Refund") then
		HorrorUI.label(card, ("MODIFICATIONS RETIRED: %s RETURNED TO YOUR FUNDS"):format(money(back)), F.tech, 10, C.bloodBright, { Name = "Refund", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 1, 8), Size = UDim2.fromOffset(360, 14), TextXAlignment = Enum.TextXAlignment.Right })
	end
end
player:GetAttributeChangedSignal("ModsRefund"):Connect(drawRefund)
drawRefund()
