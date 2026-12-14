--[[
	SPINETINGLER - Entity Index in the game (button, key and NEW ENTRY notes)
	------------------------------------------------------------
	SETUP: LocalScript in StarterPlayer > StarterPlayerScripts (the game). Needs ReplicatedStorage >
	EntityIndexUI, EntityRegistry, HorrorUI, UIState, and the server's EntityIndex.

	A small ENTITY INDEX button in the top-left corner (next to ADMIN, if you have it), J on a
	keyboard, D-pad up on a controller. It only shows while playing or dead (spectating), never over
	the loading screen or the intro. While the archive is open the mouse is free (the panel is
	Modal) and the hotbar / flashlight keys do nothing; B / Backspace closes it.
	When the server says you've met something new (EntityDiscovered), a NEW ENTRY note slides down.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local HorrorUI = require(ReplicatedStorage:WaitForChild("HorrorUI"))
local UIState = require(ReplicatedStorage:WaitForChild("UIState"))
local EntityIndexUI = require(ReplicatedStorage:WaitForChild("EntityIndexUI"))
local Registry = require(ReplicatedStorage:WaitForChild("EntityRegistry"))

local C, F = HorrorUI.Colors, HorrorUI.Fonts
local make, tween = HorrorUI.make, HorrorUI.tween

--// CONFIG ------------------------------------------------------
local KEY = Enum.KeyCode.J
local PAD_BUTTON = Enum.KeyCode.DPadUp
local NOTE_DELAY = 4 -- seconds after a discovery before its NEW ENTRY note shows
-- keys that do nothing while the archive is open (hotbar, drop, flashlight, item cycling)
local SINK_KEYS = {
	Enum.KeyCode.One,
	Enum.KeyCode.Two,
	Enum.KeyCode.Three,
	Enum.KeyCode.Four,
	Enum.KeyCode.Five,
	Enum.KeyCode.Six,
	Enum.KeyCode.Q,
	Enum.KeyCode.E,
	Enum.KeyCode.F,
	Enum.KeyCode.ButtonL1,
	Enum.KeyCode.ButtonR1,
	Enum.KeyCode.DPadDown, -- (opens the satchel)
}
--// END CONFIG --------------------------------------------------

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local ui = EntityIndexUI.new({ displayOrder = 1010, sinkKeys = SINK_KEYS })

-- the archive may be opened while playing, or while dead / spectating
local function allowed()
	local s = UIState.get()
	return s == UIState.InGame or s == UIState.Dead
end

-- ------------------------------------------------------------ the button
local old = playerGui:FindFirstChild("EntityIndexButton")
if old then
	old:Destroy()
end
local gui = make("ScreenGui", {
	Name = "EntityIndexButton",
	ResetOnSpawn = false,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	DisplayOrder = 49,
	Enabled = allowed(),
}, playerGui)

local button = make("TextButton", {
	Name = "Open",
	Position = UDim2.fromOffset(12, 12),
	Size = UDim2.fromOffset(150, 26),
	BackgroundColor3 = C.panel,
	BackgroundTransparency = 0.2,
	BorderSizePixel = 0,
	AutoButtonColor = false,
	Text = "",
	Selectable = false,
}, gui)
local stroke = HorrorUI.stroke(button, C.charcoalLight, 1)
local mark = make("Frame", {
	Position = UDim2.fromOffset(0, 0),
	Size = UDim2.new(0, 2, 1, 0),
	BackgroundColor3 = C.blood,
	BorderSizePixel = 0,
}, button)
local label = HorrorUI.label(button, "ENTITY INDEX", F.button, 14, C.text, {
	Position = UDim2.fromOffset(10, 0),
	Size = UDim2.new(1, -46, 1, 0),
})
local keyTag = HorrorUI.label(button, "[J]", F.tech, 11, C.muted, {
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -8, 0, 0),
	Size = UDim2.fromOffset(34, 26),
	TextXAlignment = Enum.TextXAlignment.Right,
})
local dot = make("Frame", { -- lit while a new entry hasn't been looked at
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.new(1, 0, 0, 0),
	Size = UDim2.fromOffset(7, 7),
	BackgroundColor3 = C.bloodBright,
	BorderSizePixel = 0,
	Visible = false,
}, button)

button.MouseEnter:Connect(function()
	HorrorUI.playSound("hover")
	tween(stroke, 0.15, { Color = C.bloodBright })
	tween(mark, 0.15, { Size = UDim2.new(0, 5, 1, 0), BackgroundColor3 = C.bloodBright })
end)
button.MouseLeave:Connect(function()
	tween(stroke, 0.2, { Color = C.charcoalLight })
	tween(mark, 0.2, { Size = UDim2.new(0, 2, 1, 0), BackgroundColor3 = C.blood })
end)
button.Activated:Connect(function()
	if allowed() then
		ui:toggle()
	end
end)

-- sit beside the ADMIN button when there is one
local function place()
	local admin = playerGui:FindFirstChild("SpinetinglerAdmin")
	button.Position = UDim2.fromOffset(admin and 120 or 12, 12)
end
place()
playerGui.ChildAdded:Connect(function(c)
	if c.Name == "SpinetinglerAdmin" then
		place()
	end
end)

local function drawKey()
	local last = UserInputService:GetLastInputType()
	if last.Name:sub(1, 7) == "Gamepad" then
		keyTag.Text = "[UP]"
	elseif last == Enum.UserInputType.Touch then
		keyTag.Text = ""
	else
		keyTag.Text = "[J]"
	end
end
UserInputService.LastInputTypeChanged:Connect(drawKey)
drawKey()

local function onState()
	gui.Enabled = allowed()
	if not allowed() then
		ui:close()
	end
end
UIState.changed(onState)
onState()

ui.OpenChanged.Event:Connect(function(open)
	if open then
		dot.Visible = false
	end
	label.TextColor3 = open and C.bloodBright or C.text
end)

UserInputService.InputBegan:Connect(function(input, processed)
	if processed or UserInputService:GetFocusedTextBox() then
		return
	end
	if (input.KeyCode == KEY or input.KeyCode == PAD_BUTTON) and allowed() then
		ui:toggle()
	end
end)

-- ------------------------------------------------------------ NEW ENTRY notes
local pending = {}
local function hint()
	local last = UserInputService:GetLastInputType()
	if last.Name:sub(1, 7) == "Gamepad" then
		return "D-PAD UP: OPEN THE ENTITY INDEX"
	elseif last == Enum.UserInputType.Touch then
		return "TAP ENTITY INDEX (TOP LEFT) TO READ IT"
	end
	return "PRESS J TO OPEN THE ENTITY INDEX"
end
local function flush()
	if not allowed() then
		return -- (shown once you're back in the game: never over a cutscene or loading screen)
	end
	while #pending > 0 do
		ui:toast(table.remove(pending, 1), hint())
		if not ui:isOpen() then
			dot.Visible = true
		end
	end
end
UIState.changed(flush)

local remote = ReplicatedStorage:WaitForChild("EntityDiscovered", 60)
if remote then
	remote.OnClientEvent:Connect(function(id)
		if typeof(id) ~= "string" or not Registry.byId[id] then
			return
		end
		table.insert(pending, id)
		-- (a moment later: discoveries often happen mid-jumpscare, and the note mustn't spoil it)
		task.delay(NOTE_DELAY, flush)
	end)
end
