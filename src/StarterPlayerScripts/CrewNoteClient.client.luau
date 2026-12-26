--[[
	SPINETINGLER - Crew 13's pages (client)
	------------------------------------------------------------
	LocalScript in StarterPlayerScripts. ExpeditionProps (server) leaves the pages in the rooms: each has a "Read" prompt
	with a CrewNote attribute, which page it is (StoryConfig.NOTES). Reading one only opens it on your own screen: the page
	stays where it is for the others, and the game doesn't stop. E, a click, a tap or B puts it away; so does walking off or going down.
]]

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local HorrorUI = require(ReplicatedStorage:WaitForChild("HorrorUI"))
local UIState = require(ReplicatedStorage:WaitForChild("UIState"))
local Story = require(ReplicatedStorage:WaitForChild("StoryConfig"))
local F = HorrorUI.Fonts
local make, label, tween = HorrorUI.make, HorrorUI.label, HorrorUI.tween

--// CONFIG ------------------------------------------------------
local PAPER = Color3.fromRGB(176, 163, 134)
local INK = Color3.fromRGB(38, 30, 25)
local WALK_OFF = 14 -- studs from it before it's put away
local RUSTLE = { "rbxassetid://9117233449", 0.6 }
--// END CONFIG --------------------------------------------------

local player = Players.LocalPlayer
local open -- the page on screen

local function show(prompt, note)
	if open then
		open:Destroy()
	end
	local gui = make("ScreenGui", { Name = "CrewNote", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 14 }, player:WaitForChild("PlayerGui"))
	open = gui
	local page = make("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.62), Size = UDim2.fromOffset(430, 520), Rotation = -2.5, BackgroundColor3 = PAPER, BorderSizePixel = 0 }, gui)
	HorrorUI.autoScale(page, 1080, 0.55, 1.3)
	make("UIGradient", { Rotation = 70, Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(150, 138, 122)) }, page)
	HorrorUI.texture(page, "scratches", 0.7)
	label(page, note.text, F.body, 23, INK, { Position = UDim2.fromOffset(36, 40), Size = UDim2.new(1, -72, 1, -110), TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top, LineHeight = 1.15 })
	local pref = UserInputService.PreferredInput
	label(page, pref == Enum.PreferredInput.Touch and "TAP TO PUT IT AWAY" or pref == Enum.PreferredInput.Gamepad and "[B]  PUT IT AWAY" or "[E]  PUT IT AWAY", F.techBold, 13, INK, {
		AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 0, 1, -22), Size = UDim2.new(1, 0, 0, 16), TextXAlignment = Enum.TextXAlignment.Center, TextTransparency = 0.35,
	})
	tween(page, 0.35, { Position = UDim2.fromScale(0.5, 0.48) })
	local rustle = make("Sound", { SoundId = RUSTLE[1], Volume = RUSTLE[2] }, gui)
	rustle:Play()

	local t0 = os.clock()
	local conn = UserInputService.InputBegan:Connect(function(input)
		if os.clock() - t0 < 0.5 then
			return -- (the press that picked it up)
		end
		if input.KeyCode == Enum.KeyCode.E or input.KeyCode == Enum.KeyCode.ButtonB or input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			gui:Destroy()
		end
	end)
	gui.Destroying:Once(function()
		conn:Disconnect()
		if open == gui then
			open = nil
		end
	end)
	local spot = prompt.Parent -- (an Attachment)
	while gui.Parent do
		local char = player.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		if not hrp or char:GetAttribute("Downed") or not UIState.gameplay() or not spot:IsDescendantOf(workspace) or (hrp.Position - spot.WorldPosition).Magnitude > WALK_OFF then
			gui:Destroy()
		end
		task.wait(0.2)
	end
end

ProximityPromptService.PromptTriggered:Connect(function(prompt, who)
	local note = who == player and Story.NOTES[prompt:GetAttribute("CrewNote")]
	if note then
		show(prompt, note)
	end
end)
