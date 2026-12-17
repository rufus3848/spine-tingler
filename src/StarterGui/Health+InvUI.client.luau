--[[
	SPINETINGLER - Gameplay HUD (inventory + health)
	------------------------------------------------------------
	SETUP: LocalScript in StarterGui (the game). Uses ReplicatedStorage > HorrorUI for its look.

	Bottom-right: 4 inventory slots with the health bar below them, in the survival horror style
	(dark scratched slots, thin borders, the held item's slot outlined in red with red corner marks).
	The HUD only shows while ReplicatedStorage > UIState says InGame (never over the loading screen,
	the intro cutscene or the death screen), and fades out when nothing
	is happening (it comes back when you pick something up, use a slot or your health changes).

	Slots show any Tools the player owns.
	- Keyboard: 1-4 equip / unequip, Backspace drops the held item.
	- Mouse / touch: click or tap a slot.
	- Controller: L1 / R1 (LB / RB) equip the previous / next item.
	The default Roblox health bar and hotbar are hidden.
]]

--// CONFIG ------------------------------------------------------
local SLOT_COUNT = 6 -- the most slots there can be (4, plus 2 from the street shop's satchel); player attribute GearSatchel says how many show
local BASE_SLOTS = 4
local SLOT_SIZE = 60 -- pixels at 1080p (the whole HUD scales with the screen)
local SLOT_GAP = 8
local BAR_HEIGHT = 6
local MARGIN = 26 -- distance from screen edge
local LOW_HEALTH = 0.3 -- below this share of max health the bar pulses

-- Auto-hide behaviour
local IDLE_TRANSPARENCY = 1 -- 1 = fully invisible when idle, 0.7 = faint ghost
local VISIBLE_TIME = 3 -- seconds the HUD stays visible after something changes
local FADE_IN_TIME = 0.2
local FADE_OUT_TIME = 1
local PAD = 10 -- room so the outlines and corner marks aren't clipped by the fade group

local DEBUG = true -- prints to Output every time something makes the HUD appear
--// END CONFIG --------------------------------------------------

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local StarterGui = game:GetService("StarterGui")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local HorrorUI = require(ReplicatedStorage:WaitForChild("HorrorUI"))
local UIState = require(ReplicatedStorage:WaitForChild("UIState"))
local C, F = HorrorUI.Colors, HorrorUI.Fonts
local make = HorrorUI.make

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local KEYS = {
	Enum.KeyCode.One,
	Enum.KeyCode.Two,
	Enum.KeyCode.Three,
	Enum.KeyCode.Four,
	Enum.KeyCode.Five,
	Enum.KeyCode.Six,
}

local TOTAL_WIDTH = SLOT_COUNT * SLOT_SIZE + (SLOT_COUNT - 1) * SLOT_GAP
local HEADER = 16
local CONTENT_HEIGHT = HEADER + SLOT_SIZE + 12 + 14 + BAR_HEIGHT

--// GUI ---------------------------------------------------------
-- (this script runs again on every spawn: never leave two HUDs on screen)
local old = playerGui:FindFirstChild("SpinetinglerHUD")
if old then
	old:Destroy()
end

local gui = make("ScreenGui", {
	Name = "SpinetinglerHUD",
	ResetOnSpawn = false,
	IgnoreGuiInset = true,
	DisplayOrder = 10,
	Enabled = false, -- shown only while UIState is InGame (see the end of this script)
}, playerGui)

-- CanvasGroup fades everything inside it (slots, bar, outlines) as one piece
local fadeGroup = make("CanvasGroup", {
	Name = "FadeGroup",
	AnchorPoint = Vector2.new(1, 1),
	Position = UDim2.new(1, -(MARGIN - PAD), 1, -(MARGIN - PAD)),
	Size = UDim2.fromOffset(TOTAL_WIDTH + PAD * 2, CONTENT_HEIGHT + PAD * 2),
	BackgroundTransparency = 1,
	GroupTransparency = IDLE_TRANSPARENCY,
}, gui)
local hudScale = HorrorUI.autoScale(fadeGroup, 1080, 0.7, 1.4)
hudScale.Parent = nil -- (a UIScale on a CanvasGroup scales from its centre; scale it via its size instead)
local function applyScale()
	local s = hudScale.Scale
	fadeGroup.Size = UDim2.fromOffset((TOTAL_WIDTH + PAD * 2) * s, (CONTENT_HEIGHT + PAD * 2) * s)
end
hudScale:GetPropertyChangedSignal("Scale"):Connect(applyScale)

local container = make("Frame", {
	Position = UDim2.fromOffset(PAD, PAD),
	Size = UDim2.fromOffset(TOTAL_WIDTH, CONTENT_HEIGHT),
	BackgroundTransparency = 1,
}, fadeGroup)
local innerScale = make("UIScale", {}, container)
local function applyInner()
	innerScale.Scale = hudScale.Scale
	container.Position = UDim2.fromOffset(PAD * hudScale.Scale, PAD * hudScale.Scale)
end
hudScale:GetPropertyChangedSignal("Scale"):Connect(applyInner)
applyScale()
applyInner()

-- Show the HUD, then fade it out again after VISIBLE_TIME seconds
local hideToken = 0
local function showHUD(reason)
	if DEBUG then
		print("[HUD] shown because:", reason or "unknown")
	end
	hideToken += 1
	local token = hideToken
	TweenService:Create(fadeGroup, TweenInfo.new(FADE_IN_TIME), { GroupTransparency = 0 }):Play()
	task.delay(VISIBLE_TIME, function()
		if token == hideToken then
			TweenService:Create(fadeGroup, TweenInfo.new(FADE_OUT_TIME), {
				GroupTransparency = IDLE_TRANSPARENCY,
			}):Play()
		end
	end)
end

-- header: "// INVENTORY" and the held item's name
local invTag = HorrorUI.tag(container, "// INVENTORY", { Size = UDim2.fromOffset(160, 12) })
local heldLabel = HorrorUI.label(container, "", F.tech, 10, C.text, {
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.fromScale(1, 0),
	Size = UDim2.fromOffset(TOTAL_WIDTH - 170, 12),
	TextXAlignment = Enum.TextXAlignment.Right,
	TextTruncate = Enum.TextTruncate.AtEnd,
})

-- Inventory row (above the health bar)
local slotRow = make("Frame", {
	Name = "Slots",
	Position = UDim2.fromOffset(0, HEADER),
	Size = UDim2.fromOffset(TOTAL_WIDTH, SLOT_SIZE),
	BackgroundTransparency = 1,
}, container)

local slots = {}

for i = 1, SLOT_COUNT do
	local btn = make("TextButton", {
		Name = "Slot" .. i,
		Position = UDim2.fromOffset((i - 1) * (SLOT_SIZE + SLOT_GAP), 0),
		Size = UDim2.fromOffset(SLOT_SIZE, SLOT_SIZE),
		BackgroundColor3 = C.panel,
		BackgroundTransparency = 0.3,
		AutoButtonColor = false,
		Text = "",
		BorderSizePixel = 0,
	}, slotRow)
	local stroke = HorrorUI.stroke(btn, C.charcoal, 1)
	HorrorUI.texture(btn, "scratches", 0.5)

	-- the red glow rising from the bottom of the held item's slot
	local glow = make("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = C.blood,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 1,
	}, btn)
	make("UIGradient", {
		Rotation = -90,
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.2),
			NumberSequenceKeypoint.new(0.6, 0.9),
			NumberSequenceKeypoint.new(1, 1),
		}),
	}, glow)

	local icon = make("ImageLabel", {
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.52),
		Size = UDim2.fromScale(0.66, 0.66),
		Image = "",
		Visible = false,
		ZIndex = 3,
	}, btn)

	local nameLabel = HorrorUI.label(btn, "", F.heading, 14, C.text, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.56),
		Size = UDim2.fromScale(0.88, 0.5),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextScaled = true,
		ZIndex = 3,
	})
	make("UITextSizeConstraint", { MaxTextSize = 15, MinTextSize = 8 }, nameLabel)

	local numberLabel = HorrorUI.label(btn, tostring(i), F.techBold, 11, C.dim, {
		Position = UDim2.fromOffset(4, 2),
		Size = UDim2.fromOffset(14, 13),
		TextYAlignment = Enum.TextYAlignment.Top,
		ZIndex = 3,
	})

	local brackets, bracketParts = HorrorUI.brackets(btn, C.bloodBright, 9, 1, -4)
	brackets.Visible = false

	btn.MouseEnter:Connect(function()
		if not slots[i].equipped then
			TweenService:Create(stroke, TweenInfo.new(0.12), { Color = C.charcoalLight }):Play()
		end
	end)
	btn.MouseLeave:Connect(function()
		if not slots[i].equipped then
			TweenService:Create(stroke, TweenInfo.new(0.2), { Color = C.charcoal }):Play()
		end
	end)

	slots[i] = {
		button = btn,
		stroke = stroke,
		glow = glow,
		brackets = brackets,
		icon = icon,
		nameLabel = nameLabel,
		numberLabel = numberLabel,
		tool = nil,
		equipped = false,
	}
end

-- how many slots this player has (the satchel adds some); the row stays on the right edge of the screen
local function activeSlots()
	return math.clamp(BASE_SLOTS + (player:GetAttribute("GearSatchel") or 0), 1, SLOT_COUNT)
end
local function layoutSlots()
	local n = activeSlots()
	for i, slot in ipairs(slots) do
		slot.button.Visible = i <= n
		slot.button.Position = UDim2.fromOffset(TOTAL_WIDTH - (n - i + 1) * SLOT_SIZE - (n - i) * SLOT_GAP, 0)
	end
end
layoutSlots()
player:GetAttributeChangedSignal("GearSatchel"):Connect(layoutSlots)

-- Health: label, number, segmented bar with a trail that shows the damage you just took
local barY = HEADER + SLOT_SIZE + 12
HorrorUI.tag(container, "VITALS", { Position = UDim2.fromOffset(0, barY - 2), Size = UDim2.fromOffset(80, 12) })
local healthNumber = HorrorUI.label(container, "", F.techBold, 11, C.text, {
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, 0, 0, barY - 2),
	Size = UDim2.fromOffset(80, 12),
	TextXAlignment = Enum.TextXAlignment.Right,
})

local barBack = make("Frame", {
	Name = "HealthBar",
	AnchorPoint = Vector2.new(0, 1),
	Position = UDim2.fromScale(0, 1),
	Size = UDim2.fromOffset(TOTAL_WIDTH, BAR_HEIGHT),
	BackgroundColor3 = Color3.fromRGB(20, 8, 8),
	BorderSizePixel = 0,
}, container)
HorrorUI.stroke(barBack, C.charcoal, 1)

local barTrail = make("Frame", {
	Name = "Trail",
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = Color3.fromRGB(110, 70, 60),
	BorderSizePixel = 0,
	ZIndex = 1,
}, barBack)
local barFill = make("Frame", {
	Name = "Fill",
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = C.blood,
	BorderSizePixel = 0,
	ZIndex = 2,
}, barBack)
make("UIGradient", {
	Rotation = 90,
	Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(150, 150, 150)),
}, barFill)
-- notches every 10%
for n = 1, 9 do
	make("Frame", {
		Position = UDim2.new(n / 10, 0, 0, 0),
		Size = UDim2.new(0, 1, 1, 0),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.25,
		BorderSizePixel = 0,
		ZIndex = 3,
	}, barBack)
end

--// INVENTORY LOGIC ---------------------------------------------
local order = {} -- tools in the order they were picked up
local connections = {}
local currentCharacter, currentHumanoid

local function ownsTool(tool)
	local backpack = player:FindFirstChildOfClass("Backpack")
	return tool.Parent == currentCharacter or (backpack ~= nil and tool.Parent == backpack)
end

local function refreshSlots()
	local changed = false -- true when an item was received or lost

	-- drop tools the player no longer owns
	for i = #order, 1, -1 do
		if not ownsTool(order[i]) then
			table.remove(order, i)
			changed = true
		end
	end

	-- add any new tools
	local function collect(parent)
		if not parent then
			return
		end
		for _, child in ipairs(parent:GetChildren()) do
			if child:IsA("Tool") and not table.find(order, child) then
				table.insert(order, child)
				changed = true
			end
		end
	end
	collect(player:FindFirstChildOfClass("Backpack"))
	collect(currentCharacter)

	local held = ""
	for i, slot in ipairs(slots) do
		local tool = order[i]
		slot.tool = tool
		local equipped = tool ~= nil and tool.Parent == currentCharacter

		if tool then
			if tool.TextureId ~= "" then
				slot.icon.Image = tool.TextureId
				slot.icon.Visible = true
				slot.nameLabel.Text = ""
			else
				slot.icon.Visible = false
				slot.nameLabel.Text = string.upper(tool.Name)
			end
			slot.button.BackgroundTransparency = 0.15
		else
			slot.icon.Visible = false
			slot.nameLabel.Text = ""
			slot.button.BackgroundTransparency = 0.35
		end

		if equipped ~= slot.equipped then
			slot.equipped = equipped
			local ti = TweenInfo.new(0.15)
			TweenService:Create(slot.stroke, ti, { Color = equipped and C.bloodBright or C.charcoal, Thickness = equipped and 1.5 or 1 }):Play()
			TweenService:Create(slot.glow, ti, { BackgroundTransparency = equipped and 0.35 or 1 }):Play()
			slot.brackets.Visible = equipped
			if equipped then
				HorrorUI.glitch(slot.icon.Visible and slot.icon or slot.nameLabel, 0.1)
			end
		end
		slot.numberLabel.TextColor3 = equipped and C.bloodBright or (tool and C.muted or C.dim)
		if equipped then
			held = string.upper(tool.Name)
		end
	end
	heldLabel.Text = held
	-- what the loot you carry is worth (QuotaConfig: tools with a Value)
	local worth = 0
	for _, tool in ipairs(order) do
		local v = tool:GetAttribute("Value")
		if type(v) == "number" then
			worth += v
		end
	end
	invTag.Text = worth > 0 and ("// INVENTORY  £" .. math.floor(worth)) or "// INVENTORY"

	if changed then
		showHUD("item received or lost")
	end
end

local function useSlot(i)
	local slot = slots[i]
	if not slot or not slot.tool or not currentHumanoid or currentHumanoid.Health <= 0 then
		return
	end
	showHUD("slot used")
	if slot.tool.Parent == currentCharacter then
		currentHumanoid:UnequipTools()
	else
		currentHumanoid:EquipTool(slot.tool)
	end
end

-- controller: the next / previous item that exists (wraps around)
local function cycle(dir)
	if not currentCharacter or #order == 0 then
		return
	end
	local cur = 0
	for i, slot in ipairs(slots) do
		if slot.tool and slot.tool.Parent == currentCharacter then
			cur = i
		end
	end
	local count = math.min(#order, activeSlots())
	local nextIdx = cur == 0 and (dir > 0 and 1 or count) or ((cur - 1 + dir) % count) + 1
	if nextIdx ~= cur then
		useSlot(nextIdx)
	end
end

for i, slot in ipairs(slots) do
	slot.button.MouseButton1Click:Connect(function()
		useSlot(i)
	end)
end

-- Drop the held item with Backspace, R3 (click the right stick) on a controller, or the DROP button
-- on a phone (the server script handles the actual drop)
local dropRemote
task.spawn(function()
	dropRemote = ReplicatedStorage:WaitForChild("DropItem", 15)
end)
local function dropHeld()
	if dropRemote and currentCharacter and currentCharacter:FindFirstChildOfClass("Tool") then
		dropRemote:FireServer()
	end
end
require(ReplicatedStorage:WaitForChild("TouchControls")).add("Drop", {
	label = "DROP",
	slot = "drop",
	visible = function()
		return currentCharacter ~= nil and currentCharacter.Parent ~= nil and currentCharacter:FindFirstChildOfClass("Tool") ~= nil
	end,
	onDown = function()
		if UIState.gameplay() then
			dropHeld()
		end
	end,
})

UserInputService.InputBegan:Connect(function(input, processed)
	if processed or not UIState.gameplay() then
		return -- (no equipping or dropping during the loading screen, the intro or while dead)
	end
	if input.KeyCode == Enum.KeyCode.Backspace or input.KeyCode == Enum.KeyCode.ButtonR3 then
		dropHeld()
		return
	end
	if input.KeyCode == Enum.KeyCode.ButtonR1 then
		cycle(1)
		return
	elseif input.KeyCode == Enum.KeyCode.ButtonL1 then
		cycle(-1)
		return
	end
	for i = 1, activeSlots() do
		if input.KeyCode == KEYS[i] then
			useSlot(i)
			return
		end
	end
end)

--// HEALTH LOGIC ------------------------------------------------
local healthRatio = 1
local trailToken = 0
local function updateHealth(humanoid)
	local ratio = math.clamp(humanoid.Health / math.max(humanoid.MaxHealth, 1), 0, 1)
	healthNumber.Text = tostring(math.max(0, math.ceil(humanoid.Health)))
	TweenService:Create(barFill, TweenInfo.new(0.25, Enum.EasingStyle.Quad), {
		Size = UDim2.fromScale(ratio, 1),
	}):Play()
	trailToken += 1
	local token = trailToken
	if ratio < healthRatio then
		-- the trail holds for a moment, then drains to the new health
		task.delay(0.45, function()
			if token == trailToken then
				TweenService:Create(barTrail, TweenInfo.new(0.6, Enum.EasingStyle.Quad), { Size = UDim2.fromScale(ratio, 1) }):Play()
			end
		end)
	else
		barTrail.Size = UDim2.fromScale(ratio, 1)
	end
	healthRatio = ratio
end

-- low health: the bar breathes a little brighter (slow, no flashing)
RunService.Heartbeat:Connect(function()
	if not gui.Enabled then
		return
	end
	if healthRatio < LOW_HEALTH and healthRatio > 0 then
		local p = (math.sin(os.clock() * 3) + 1) / 2
		barFill.BackgroundColor3 = C.blood:Lerp(C.bloodBright, p)
		healthNumber.TextColor3 = C.bloodBright
	else
		barFill.BackgroundColor3 = C.blood
		healthNumber.TextColor3 = C.text
	end
end)

--// CHARACTER SETUP ---------------------------------------------
local function onCharacter(character)
	for _, c in ipairs(connections) do
		c:Disconnect()
	end
	table.clear(connections)
	table.clear(order)

	currentCharacter = character
	local humanoid = character:WaitForChild("Humanoid")
	currentHumanoid = humanoid
	local backpack = player:WaitForChild("Backpack")

	local lastHealth = humanoid.Health
	table.insert(connections, humanoid.HealthChanged:Connect(function(health)
		if health ~= lastHealth then
			lastHealth = health
			showHUD("health changed to " .. tostring(health))
		end
		updateHealth(humanoid)
	end))
	table.insert(connections, humanoid:GetPropertyChangedSignal("MaxHealth"):Connect(function()
		updateHealth(humanoid)
	end))
	table.insert(connections, backpack.ChildAdded:Connect(refreshSlots))
	table.insert(connections, backpack.ChildRemoved:Connect(refreshSlots))
	table.insert(connections, character.ChildAdded:Connect(refreshSlots))
	table.insert(connections, character.ChildRemoved:Connect(refreshSlots))

	healthRatio = 1
	barFill.Size = UDim2.fromScale(1, 1)
	barTrail.Size = UDim2.fromScale(1, 1)
	updateHealth(humanoid)
	refreshSlots()
end

if player.Character then
	task.spawn(onCharacter, player.Character)
end
player.CharacterAdded:Connect(onCharacter)

--// HIDE DEFAULT UI + SHOW ONLY IN GAME ----------------------
local function hideDefaultUI()
	pcall(function()
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Health, false)
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
	end)
end

-- The HUD is on screen only while playing (UIState InGame): hidden during the loading screen, the
-- intro cutscene, the fade into the game, and while dead (the death screen takes over).
local function applyState(state)
	local playing = state == UIState.InGame
	if playing == gui.Enabled then
		return
	end
	gui.Enabled = playing
	if playing then
		-- the loading screen and the intro switch Roblox's own UI back on when they end
		task.spawn(function()
			for _ = 1, 5 do
				hideDefaultUI()
				task.wait(0.2)
			end
		end)
		showHUD("game start") -- brief reveal when play starts
	end
end
UIState.changed(applyState)
applyState(UIState.get())
