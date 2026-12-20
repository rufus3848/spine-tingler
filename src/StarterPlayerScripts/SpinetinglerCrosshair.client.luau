--[[
	SPINETINGLER - Dot crosshair
	------------------------------------------------------------
	SETUP:
	Insert a LocalScript into StarterPlayer > StarterPlayerScripts, name it
	SpinetinglerCrosshair, and paste this whole file in.

	WHAT IT DOES:
	- Hides Roblox's own cursor / crosshair while the mouse is locked to the
	  centre of the screen (normal gameplay).
	- Shows a small dot in the middle of the screen instead.
	- When the mouse is free (main menu, spectating, any menu), the dot hides
	  and the normal cursor comes back so buttons stay clickable.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer

--// CONFIG ------------------------------------------------------
local DOT_SIZE = 5 -- pixels across
local DOT_COLOR = Color3.fromRGB(255, 255, 255)
local DOT_TRANSPARENCY = 0.15 -- 0 = solid
local OUTLINE = true -- thin dark outline so it shows on bright areas too
--// END CONFIG --------------------------------------------------

local playerGui = player:WaitForChild("PlayerGui")
local UIState = require(game:GetService("ReplicatedStorage"):WaitForChild("UIState")) -- (only InGame shows the HUD)

local old = playerGui:FindFirstChild("SpinetinglerCrosshair")
if old then
	old:Destroy()
end

local gui = Instance.new("ScreenGui")
gui.Name = "SpinetinglerCrosshair"
gui.IgnoreGuiInset = true
gui.ResetOnSpawn = false
gui.DisplayOrder = 500
gui.Parent = playerGui

local dot = Instance.new("Frame")
dot.Name = "Dot"
dot.AnchorPoint = Vector2.new(0.5, 0.5)
dot.Position = UDim2.fromScale(0.5, 0.5)
dot.Size = UDim2.fromOffset(DOT_SIZE, DOT_SIZE)
dot.BackgroundColor3 = DOT_COLOR
dot.BackgroundTransparency = DOT_TRANSPARENCY
dot.BorderSizePixel = 0
dot.Visible = false
dot.Parent = gui

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(1, 0)
corner.Parent = dot

if OUTLINE then
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.new(0, 0, 0)
	stroke.Transparency = 0.5
	stroke.Thickness = 1
	stroke.Parent = dot
end

-- Menus free the mouse with a "Modal" button, but MouseBehavior still says LockCenter then, so look for the button itself
local modals = {}
local function track(d)
	if d:IsA("GuiButton") and d.Modal then
		modals[d] = true
	end
end
playerGui.DescendantAdded:Connect(track)
playerGui.DescendantRemoving:Connect(function(d)
	modals[d] = nil
end)
for _, d in ipairs(playerGui:GetDescendants()) do
	track(d)
end

-- is a menu with one of those buttons on screen?
local function menuOpen()
	for button in pairs(modals) do
		local at, shown = button, true
		while shown and at and at ~= playerGui do
			if at:IsA("GuiObject") then
				shown = at.Visible
			elseif at:IsA("LayerCollector") then
				shown = at.Enabled
			end
			at = at.Parent
		end
		if shown then
			return true
		end
	end
	return false
end

-- Runs every frame so other scripts can't bring the old cursor back
RunService.RenderStepped:Connect(function()
	local locked = UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter
		and not player:GetAttribute("Spectating")
		and UIState.gameplay()
		and not menuOpen()
	dot.Visible = locked
	local wantIcon = not locked
	if UserInputService.MouseIconEnabled ~= wantIcon then
		UserInputService.MouseIconEnabled = wantIcon
	end
end)