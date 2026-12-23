--[[
	SPINETINGLER - Admin menu
	------------------------------------------------------------
	SETUP: LocalScript in StarterPlayer > StarterPlayerScripts (the game).
	Works with ServerScriptService > SpinetinglerAdmin, which decides who is an admin.

	Only shows up for admins. Press P (or the small ADMIN button) to open it.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local CollectionService = game:GetService("CollectionService")

--// CONFIG ------------------------------------------------------
local TOGGLE_KEY = Enum.KeyCode.P
--// END CONFIG --------------------------------------------------

local player = Players.LocalPlayer
if not player:GetAttribute("Admin") then
	player:GetAttributeChangedSignal("Admin"):Wait()
end
local remote = ReplicatedStorage:WaitForChild("AdminCommand")

local gui = Instance.new("ScreenGui")
gui.Name = "SpinetinglerAdmin"
gui.ResetOnSpawn = false
gui.DisplayOrder = 50
gui.Parent = player:WaitForChild("PlayerGui")

-- (hidden, like the rest of the HUD, unless playing: never over the loading screen or the intro)
local UIState = require(ReplicatedStorage:WaitForChild("UIState"))
gui.Enabled = UIState.gameplay()
UIState.changed(function()
	gui.Enabled = UIState.gameplay()
end)

local function button(parent, text, pos, size)
	local b = Instance.new("TextButton")
	b.Text = text
	b.Font = Enum.Font.Code
	b.TextSize = 16
	b.TextColor3 = Color3.fromRGB(225, 215, 200)
	b.BackgroundColor3 = Color3.fromRGB(28, 22, 18)
	b.BorderSizePixel = 0
	b.AutoButtonColor = true
	b.Position = pos
	b.Size = size
	b.Parent = parent
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 4)
	corner.Parent = b
	return b
end

local open = button(gui, "ADMIN [P]", UDim2.new(0, 12, 0, 12), UDim2.fromOffset(100, 26))

local panel = Instance.new("Frame")
panel.Position = UDim2.new(0, 12, 0, 44)
panel.Size = UDim2.fromOffset(220, 636)
panel.BackgroundColor3 = Color3.fromRGB(14, 11, 9)
panel.BackgroundTransparency = 0.1
panel.BorderSizePixel = 0
panel.Visible = false
panel.Parent = gui
Instance.new("UICorner").Parent = panel

local status = Instance.new("TextLabel")
status.BackgroundTransparency = 1
status.Position = UDim2.fromOffset(10, 606)
status.Size = UDim2.new(1, -20, 0, 22)
status.Font = Enum.Font.Code
status.TextSize = 14
status.TextColor3 = Color3.fromRGB(160, 150, 135)
status.TextXAlignment = Enum.TextXAlignment.Left
status.Text = ""
status.Parent = panel

-- The server puts you in front of the cultist but can't turn your camera (and in first person
-- your body turns to the camera): once you're beside it, look at its face.
local function faceCultist()
	for _ = 1, 60 do
		task.wait(0.25)
		local m = CollectionService:GetTagged("Cultist")[1]
		local char = player.Character
		if m and char and (char:GetPivot().Position - m:GetPivot().Position).Magnitude < 13 then
			local cam = workspace.CurrentCamera
			for _ = 1, 5 do
				cam.CFrame = CFrame.lookAt(cam.CFrame.Position, m:GetPivot().Position + Vector3.new(0, 6.4, 0))
				task.wait()
			end
			return
		end
	end
end

local function command(text, y, name, wait, after)
	button(panel, text, UDim2.fromOffset(10, y), UDim2.new(1, -20, 0, 38)).Activated:Connect(function()
		remote:FireServer(name)
		if after then
			task.spawn(after)
		end
		status.Text = wait
		task.delay(4, function()
			status.Text = ""
		end)
	end)
end
command("Teleport to the caves", 10, "Cave", "digging the way down...")
command("Teleport to room 100", 56, "Room100", "walking you to room 100...")
command("Teleport to cave stage 2", 102, "Cave2", "digging down to room 150...")
command("Teleport to the stone maze", 148, "Maze", "walking you to the maze...")
command("Spawn the Mimic (maze)", 194, "Mimic", "something is copying you...")
command("Teleport to the mansion", 240, "Mansion", "walking you to the mansion...")
command("Collect all 5 papers", 286, "MansionPapers", "the seal is breaking...")
command("Spawn the Sakasama", 332, "Sakasama", "something is on the ceiling...")
command("Teleport to the first lift", 378, "Lift", "walking you to room 200...")
command("Teleport to the cultist", 424, "Cultist", "something is singing...", faceCultist)
command("Teleport to Layer 2", 470, "Deep", "a long way down...")
command("Next stone face (Layer 2)", 516, "DeepFace", "it's looking at you...")
command("Open the well now (Layer 2)", 562, "DeepHurry", "ten seconds (needs all five)...")

local function toggle()
	panel.Visible = not panel.Visible
end
open.Activated:Connect(toggle)
UserInputService.InputBegan:Connect(function(input, typing)
	if not typing and input.KeyCode == TOGGLE_KEY then
		toggle()
	end
end)
