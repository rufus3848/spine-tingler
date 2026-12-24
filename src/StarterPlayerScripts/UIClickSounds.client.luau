--[[
	SPINETINGLER - The click on every button
	------------------------------------------------------------
	LocalScript in StarterPlayer > StarterPlayerScripts (the same script in the game and the lobby).
	Uses ReplicatedStorage > HorrorUI.

	Every button on this player's screen (TextButton / ImageButton anywhere in PlayerGui, including
	screens on parts such as the ore stations' terminals, and ones made later) plays HorrorUI's
	"click" when it is pressed: mouse, touch or controller. Buttons that already play the click
	themselves don't double up (HorrorUI.playSound plays one click per press).
	To keep a button silent, give it the attribute NoClickSound = true.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local HorrorUI = require(ReplicatedStorage:WaitForChild("HorrorUI"))

local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
local hooked = setmetatable({}, { __mode = "k" })

local function hook(obj)
	if hooked[obj] or not obj:IsA("GuiButton") then
		return
	end
	hooked[obj] = true
	obj.Activated:Connect(function()
		if not obj:GetAttribute("NoClickSound") then
			HorrorUI.playSound("click")
		end
	end)
end

playerGui.DescendantAdded:Connect(hook)
for _, d in ipairs(playerGui:GetDescendants()) do
	hook(d)
end
