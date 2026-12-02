--[[
	SPINETINGLER - Gameplay HUD
	------------------------------------------------------------
	SETUP:
	1. Insert a SECOND LocalScript into StarterGui (next to the menu script).
	2. Paste this entire file into it.
	3. Press Play.

	Bottom-right: 4 inventory slots with a slim red health bar below them.
	The HUD stays hidden until the main menu's Play button is pressed.
	Slots show any Tools the player owns. Press 1-4 or click a slot to
	equip / unequip. The default Roblox health bar and hotbar are hidden.
]]

--// CONFIG ------------------------------------------------------
local SLOT_COUNT = 4
local SLOT_SIZE = 52 -- pixels
local SLOT_GAP = 8
local BAR_HEIGHT = 10
local MARGIN = 20 -- distance from screen edge

-- Auto-hide behaviour
local IDLE_TRANSPARENCY = 1 -- 1 = fully invisible when idle, 0.7 = faint ghost
local VISIBLE_TIME = 3 -- seconds the HUD stays visible after something changes
local FADE_IN_TIME = 0.2
local FADE_OUT_TIME = 1
local PAD = 6 -- room so the outlines aren't clipped by the fade group

local DEBUG = false -- prints to Output every time something makes the HUD appear

local COLORS = {
	slot = Color3.fromRGB(14, 12, 12),
	text = Color3.fromRGB(205, 200, 195),
	dim = Color3.fromRGB(110, 105, 100),
	black = Color3.new(0, 0, 0),
	health = Color3.fromRGB(190, 15, 15),
	healthBack = Color3.fromRGB(30, 6, 6),
	selected = Color3.fromRGB(220, 25, 25),
}

local FONT = Enum.Font.SpecialElite
--// END CONFIG --------------------------------------------------

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local StarterGui = game:GetService("StarterGui")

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

--// GUI ---------------------------------------------------------
local gui = Instance.new("ScreenGui")
gui.Name = "SpinetinglerHUD"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 10
gui.Enabled = false -- shown once the menu is gone
gui.Parent = playerGui

local CONTENT_HEIGHT = SLOT_SIZE + 10 + BAR_HEIGHT

-- CanvasGroup fades everything inside it (slots, bar, outlines) as one piece
local fadeGroup = Instance.new("CanvasGroup")
fadeGroup.Name = "FadeGroup"
fadeGroup.AnchorPoint = Vector2.new(1, 1)
fadeGroup.Position = UDim2.new(1, -(MARGIN - PAD), 1, -(MARGIN - PAD))
fadeGroup.Size = UDim2.fromOffset(TOTAL_WIDTH + PAD * 2, CONTENT_HEIGHT + PAD * 2)
fadeGroup.BackgroundTransparency = 1
fadeGroup.GroupTransparency = IDLE_TRANSPARENCY
fadeGroup.Parent = gui

local container = Instance.new("Frame")
container.Position = UDim2.fromOffset(PAD, PAD)
container.Size = UDim2.fromOffset(TOTAL_WIDTH, CONTENT_HEIGHT)
container.BackgroundTransparency = 1
container.Parent = fadeGroup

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

-- Inventory row (above the health bar)
local slotRow = Instance.new("Frame")
slotRow.Name = "Slots"
slotRow.Position = UDim2.fromOffset(0, 0)
slotRow.Size = UDim2.fromOffset(TOTAL_WIDTH, SLOT_SIZE)
slotRow.BackgroundTransparency = 1
slotRow.Parent = container

local rowLayout = Instance.new("UIListLayout")
rowLayout.FillDirection = Enum.FillDirection.Horizontal
rowLayout.Padding = UDim.new(0, SLOT_GAP)
rowLayout.SortOrder = Enum.SortOrder.LayoutOrder
rowLayout.Parent = slotRow

local slots = {}

for i = 1, SLOT_COUNT do
	local btn = Instance.new("TextButton")
	btn.Name = "Slot" .. i
	btn.LayoutOrder = i
	btn.Size = UDim2.fromOffset(SLOT_SIZE, SLOT_SIZE)
	btn.BackgroundColor3 = COLORS.slot
	btn.BackgroundTransparency = 0.25
	btn.AutoButtonColor = false
	btn.Text = ""
	btn.Parent = slotRow

	local stroke = Instance.new("UIStroke")
	stroke.Color = COLORS.black
	stroke.Thickness = 2
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = btn

	local icon = Instance.new("ImageLabel")
	icon.BackgroundTransparency = 1
	icon.AnchorPoint = Vector2.new(0.5, 0.5)
	icon.Position = UDim2.fromScale(0.5, 0.5)
	icon.Size = UDim2.fromScale(0.7, 0.7)
	icon.Image = ""
	icon.Visible = false
	icon.Parent = btn

	local nameLabel = Instance.new("TextLabel")
	nameLabel.BackgroundTransparency = 1
	nameLabel.AnchorPoint = Vector2.new(0.5, 0.5)
	nameLabel.Position = UDim2.fromScale(0.5, 0.55)
	nameLabel.Size = UDim2.fromScale(0.86, 0.5)
	nameLabel.Text = ""
	nameLabel.Font = FONT
	nameLabel.TextScaled = true
	nameLabel.TextColor3 = COLORS.text
	nameLabel.Parent = btn

	local nameLimit = Instance.new("UITextSizeConstraint")
	nameLimit.MaxTextSize = 14
	nameLimit.MinTextSize = 8
	nameLimit.Parent = nameLabel

	local numberLabel = Instance.new("TextLabel")
	numberLabel.BackgroundTransparency = 1
	numberLabel.Position = UDim2.fromOffset(4, 2)
	numberLabel.Size = UDim2.fromOffset(14, 14)
	numberLabel.Text = tostring(i)
	numberLabel.Font = FONT
	numberLabel.TextSize = 12
	numberLabel.TextColor3 = COLORS.dim
	numberLabel.TextXAlignment = Enum.TextXAlignment.Left
	numberLabel.TextYAlignment = Enum.TextYAlignment.Top
	numberLabel.Parent = btn

	slots[i] = {
		button = btn,
		stroke = stroke,
		icon = icon,
		nameLabel = nameLabel,
		numberLabel = numberLabel,
		tool = nil,
	}
end

-- Health bar (slim, red, black outline)
local barBack = Instance.new("Frame")
barBack.Name = "HealthBar"
barBack.AnchorPoint = Vector2.new(0, 1)
barBack.Position = UDim2.fromScale(0, 1)
barBack.Size = UDim2.fromOffset(TOTAL_WIDTH, BAR_HEIGHT)
barBack.BackgroundColor3 = COLORS.healthBack
barBack.BorderSizePixel = 0
barBack.Parent = container

local barStroke = Instance.new("UIStroke")
barStroke.Color = COLORS.black
barStroke.Thickness = 2
barStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
barStroke.Parent = barBack

local barFill = Instance.new("Frame")
barFill.Name = "Fill"
barFill.Size = UDim2.fromScale(1, 1)
barFill.BackgroundColor3 = COLORS.health
barFill.BorderSizePixel = 0
barFill.Parent = barBack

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
				slot.nameLabel.Text = tool.Name
			end
			slot.button.BackgroundTransparency = 0.1
		else
			slot.icon.Visible = false
			slot.nameLabel.Text = ""
			slot.button.BackgroundTransparency = 0.25
		end

		slot.stroke.Color = equipped and COLORS.selected or COLORS.black
		slot.numberLabel.TextColor3 = equipped and COLORS.selected or COLORS.dim
	end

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

for i, slot in ipairs(slots) do
	slot.button.MouseButton1Click:Connect(function()
		useSlot(i)
	end)
end

-- Drop the held item with Backspace (the server script handles the actual drop)
local dropRemote
task.spawn(function()
	dropRemote = game:GetService("ReplicatedStorage"):WaitForChild("DropItem", 15)
end)

UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	if input.KeyCode == Enum.KeyCode.Backspace then
		if dropRemote and currentCharacter and currentCharacter:FindFirstChildOfClass("Tool") then
			dropRemote:FireServer()
		end
		return
	end
	for i = 1, SLOT_COUNT do
		if input.KeyCode == KEYS[i] then
			useSlot(i)
			return
		end
	end
end)

--// HEALTH LOGIC ------------------------------------------------
local function updateHealth(humanoid)
	local ratio = math.clamp(humanoid.Health / math.max(humanoid.MaxHealth, 1), 0, 1)
	TweenService:Create(barFill, TweenInfo.new(0.25, Enum.EasingStyle.Quad), {
		Size = UDim2.fromScale(ratio, 1),
	}):Play()
end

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

	barFill.Size = UDim2.fromScale(1, 1)
	updateHealth(humanoid)
	refreshSlots()
end

if player.Character then
	task.spawn(onCharacter, player.Character)
end
player.CharacterAdded:Connect(onCharacter)

--// HIDE DEFAULT UI + WAIT FOR MENU -----------------------------
local function hideDefaultUI()
	pcall(function()
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Health, false)
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
	end)
end

task.spawn(function()
	-- Wait for the main menu to appear, then for it to be removed
	local menu = playerGui:WaitForChild("SpinetinglerMenu", 5)
	while menu and menu.Parent do
		task.wait(0.1)
	end

	-- The menu re-enables core UI when it closes, so hide it again
	for _ = 1, 5 do
		hideDefaultUI()
		task.wait(0.2)
	end
	gui.Enabled = true
	showHUD("game start") -- brief reveal when the game starts
end)
