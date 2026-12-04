--[[
	SPINETINGLER - Mouse unlock
	------------------------------------------------------------
	SETUP: LocalScript in StarterPlayer > StarterPlayerScripts (the game).

	Press L to free the mouse (to click buttons, like the admin menu) and L again
	to lock it back into first person. While it's free your view stops turning
	with the mouse, and a small note in the corner says so.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

--// CONFIG ------------------------------------------------------
local TOGGLE_KEY = Enum.KeyCode.L
--// END CONFIG --------------------------------------------------

local player = Players.LocalPlayer
local free = false

local gui = Instance.new("ScreenGui")
gui.Name = "SpinetinglerMouseUnlock"
gui.ResetOnSpawn = false
gui.DisplayOrder = 40
gui.Enabled = false
gui.Parent = player:WaitForChild("PlayerGui")

local note = Instance.new("TextLabel")
note.AnchorPoint = Vector2.new(0.5, 0)
note.Position = UDim2.new(0.5, 0, 0, 12)
note.Size = UDim2.fromOffset(240, 24)
note.BackgroundColor3 = Color3.fromRGB(14, 11, 9)
note.BackgroundTransparency = 0.25
note.BorderSizePixel = 0
note.Font = Enum.Font.Code
note.TextSize = 14
note.TextColor3 = Color3.fromRGB(225, 215, 200)
note.Text = "MOUSE FREE - press L to lock"
note.Parent = gui
Instance.new("UICorner").Parent = note

UserInputService.InputBegan:Connect(function(input, typing)
	if not typing and input.KeyCode == TOGGLE_KEY then
		free = not free
		gui.Enabled = free
	end
end)

-- the first person camera locks the mouse every frame, so this unlocks it again just after
RunService:BindToRenderStep("SpinetinglerMouseUnlock", Enum.RenderPriority.Camera.Value + 6, function()
	if free then
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
	end
end)
