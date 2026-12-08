--[[
	SPINETINGLER - Join cover
	------------------------------------------------------------
	SETUP: LocalScript in ReplicatedFirst (the game). Nothing to set up by hand.

	ReplicatedFirst runs before anything else on the client, so this puts a black screen up the
	moment you join, before the baseplate, the half-built tomb or any HUD can be drawn. It then
	takes over from Roblox's own loading screen, and stays until the loading screen (or the intro
	cutscene) has its own black screen up, so there is never a gap between them.

	It also sets the player's UI state to Loading (see ReplicatedStorage > UIState), which keeps
	every gameplay HUD hidden until the game says otherwise.
]]

--// CONFIG ------------------------------------------------------
local MAX_TIME = 60 -- seconds: never cover the screen longer than this (if the loading screen broke)
local FADE_TIME = 0.4 -- the cover's fade once the loading screen is underneath it
--// END CONFIG --------------------------------------------------

local Players = game:GetService("Players")
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
player:SetAttribute("UIState", "Loading") -- (ReplicatedStorage > UIState reads this)
local playerGui = player:WaitForChild("PlayerGui")

local gui = Instance.new("ScreenGui")
gui.Name = "SpinetinglerJoinCover"
gui.IgnoreGuiInset = true
gui.ResetOnSpawn = false
gui.DisplayOrder = 2000 -- above everything while the game's own screens build themselves

local black = Instance.new("Frame")
black.Size = UDim2.fromScale(1, 1)
black.BackgroundColor3 = Color3.new(0, 0, 0)
black.BorderSizePixel = 0
black.Active = false
black.Parent = gui
gui.Parent = playerGui

-- our black screen is up, so Roblox's loading screen can go: nothing shows through in between
pcall(function()
	ReplicatedFirst:RemoveDefaultLoadingScreen()
end)

-- the loading screen (StarterGui > SpinetinglerMainMenu) or the intro cutscene's black screen
local function covered()
	return playerGui:FindFirstChild("SpinetinglerMenu") or playerGui:FindFirstChild("SpinetinglerIntro")
end

local started = os.clock()
while not covered() and os.clock() - started < MAX_TIME do
	task.wait(0.1)
end
task.wait(0.2) -- (one beat for that screen to draw)

local fade = TweenService:Create(black, TweenInfo.new(FADE_TIME), { BackgroundTransparency = 1 })
fade:Play()
fade.Completed:Wait()
gui:Destroy()
