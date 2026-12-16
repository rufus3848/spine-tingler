--[[
	SPINETINGLER - Interaction prompts in the horror UI style
	------------------------------------------------------------
	SETUP: LocalScript in StarterPlayer > StarterPlayerScripts (the game). Nothing else to set up.
	Uses ReplicatedStorage > HorrorUI.

	Every ProximityPrompt in the game ("Pick up", "Chop", "Revive", any new ones) is drawn by this
	script instead of Roblox's rounded default: a small dark key box with a thin red border, the
	action in condensed type, the object in small technical type, and a red bar that fills while
	you hold. This changes only how prompts LOOK on this player's screen; what they do, their
	keys, hold times and ranges are still set by the server scripts that make them.
	- Keyboard: shows the prompt's key, e.g. [E] or [R].
	- Controller: shows its button, e.g. (X).
	- Touch: the key box is a button: tap it (or hold it, for hold prompts).
]]

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local HorrorUI = require(ReplicatedStorage:WaitForChild("HorrorUI"))
local C, F = HorrorUI.Colors, HorrorUI.Fonts
local make = HorrorUI.make

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

--// CONFIG ------------------------------------------------------
local WIDTH = 230 -- pixels
local HEIGHT = 50
--// END CONFIG --------------------------------------------------

-- every prompt uses this script's look (only on this screen: Style is a local change)
local function claim(obj)
	if obj:IsA("ProximityPrompt") then
		obj.Style = Enum.ProximityPromptStyle.Custom
	end
end
for _, d in ipairs(workspace:GetDescendants()) do
	claim(d)
end
workspace.DescendantAdded:Connect(claim)

local function keyText(prompt, inputType)
	if inputType == Enum.ProximityPromptInputType.Touch then
		return "TAP"
	elseif inputType == Enum.ProximityPromptInputType.Gamepad then
		local name = prompt.GamepadKeyCode.Name
		return (name:gsub("^Button", ""))
	end
	local ok, s = pcall(function()
		return UserInputService:GetStringForKeyCode(prompt.KeyboardKeyCode)
	end)
	if not ok or s == "" then
		s = prompt.KeyboardKeyCode.Name
	end
	return string.upper(s)
end

local function build(prompt, inputType)
	local bb = make("BillboardGui", {
		Name = "Prompt_" .. prompt.ActionText,
		Size = UDim2.fromOffset(WIDTH, HEIGHT),
		SizeOffset = Vector2.new(0, 0),
		StudsOffsetWorldSpace = Vector3.new(0, 0.5, 0),
		AlwaysOnTop = true,
		LightInfluence = 0,
		ResetOnSpawn = false,
		Active = true,
		Adornee = prompt.Parent,
	})

	-- (a plain Frame: CanvasGroups don't draw inside billboards; it pops in with a UIScale)
	local root = make("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
	}, bb)
	local pop = make("UIScale", { Scale = 0.85 }, root)

	-- the key box
	local isTouch = inputType == Enum.ProximityPromptInputType.Touch
	local key = make(isTouch and "TextButton" or "Frame", {
		Position = UDim2.fromOffset(4, 4),
		Size = UDim2.fromOffset(HEIGHT - 8, HEIGHT - 8),
		BackgroundColor3 = C.panel,
		BackgroundTransparency = 0.1,
		BorderSizePixel = 0,
	}, root)
	if isTouch then
		key.Text = ""
		key.AutoButtonColor = false
	end
	local keyStroke = HorrorUI.stroke(key, C.blood, 1)
	HorrorUI.texture(key, "scratches", 0.5)
	local keyLabel = HorrorUI.label(key, keyText(prompt, inputType), F.techBold, 15, C.text, {
		Size = UDim2.fromScale(1, 1),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextScaled = #keyText(prompt, inputType) > 3,
		ZIndex = 2,
	})
	make("UITextSizeConstraint", { MaxTextSize = 15 }, keyLabel)

	-- the hold bar along the bottom of the key box
	local holdBar = make("Frame", {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(0, 0, 0, 3),
		BackgroundColor3 = C.bloodBright,
		BorderSizePixel = 0,
		ZIndex = 3,
	}, key)

	-- the text: object (small) over action (big)
	local textX = HEIGHT + 4
	local object = HorrorUI.label(root, string.upper(prompt.ObjectText), F.tech, 10, C.muted, {
		Position = UDim2.fromOffset(textX, 6),
		Size = UDim2.new(1, -textX, 0, 12),
		TextTransparency = prompt.ObjectText == "" and 1 or 0,
	})
	local action = HorrorUI.label(root, string.upper(prompt.ActionText), F.heading, 20, C.text, {
		Position = UDim2.fromOffset(textX, prompt.ObjectText == "" and 10 or 17),
		Size = UDim2.new(1, -textX, 0, 24),
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	local actionStroke = HorrorUI.stroke(action, Color3.new(0, 0, 0), 1, 0.4)
	actionStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual

	local conns = {}
	local function connect(sig, fn)
		table.insert(conns, sig:Connect(fn))
	end

	-- text can change while shown (e.g. "Chop (equip the axe)")
	connect(prompt:GetPropertyChangedSignal("ActionText"), function()
		action.Text = string.upper(prompt.ActionText)
	end)
	connect(prompt:GetPropertyChangedSignal("ObjectText"), function()
		object.Text = string.upper(prompt.ObjectText)
		object.TextTransparency = prompt.ObjectText == "" and 1 or 0
	end)

	-- holding
	local holdTween
	connect(prompt.PromptButtonHoldBegan, function()
		if prompt.HoldDuration > 0 then
			holdBar.Size = UDim2.new(0, 0, 0, 3)
			holdTween = TweenService:Create(holdBar, TweenInfo.new(prompt.HoldDuration, Enum.EasingStyle.Linear), { Size = UDim2.new(1, 0, 0, 3) })
			holdTween:Play()
			TweenService:Create(keyStroke, TweenInfo.new(0.15), { Color = C.bloodBright }):Play()
		end
	end)
	connect(prompt.PromptButtonHoldEnded, function()
		if holdTween then
			holdTween:Cancel()
		end
		TweenService:Create(holdBar, TweenInfo.new(0.15), { Size = UDim2.new(0, 0, 0, 3) }):Play()
		TweenService:Create(keyStroke, TweenInfo.new(0.2), { Color = C.blood }):Play()
	end)
	connect(prompt.Triggered, function()
		-- a short red flash on the key box
		key.BackgroundColor3 = C.blood
		TweenService:Create(key, TweenInfo.new(0.3), { BackgroundColor3 = C.panel }):Play()
		HorrorUI.glitch(action, 0.1)
	end)

	-- touch: the key box is the button
	if isTouch then
		connect(key.InputBegan, function(input)
			if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
				prompt:InputHoldBegin()
			end
		end)
		connect(key.InputEnded, function(input)
			if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
				prompt:InputHoldEnd()
			end
		end)
	end

	bb.Parent = playerGui
	TweenService:Create(pop, TweenInfo.new(0.15, Enum.EasingStyle.Back), { Scale = 1 }):Play()

	return function()
		for _, c in ipairs(conns) do
			c:Disconnect()
		end
		bb:Destroy()
	end
end

-- Prompts (and pressing them) only while playing, or on the Paris street before the descent (its
-- lockers, gear bench and radio): none over the loading screen, the intro cutscene or the fade into
-- the game, and none while dead. (This only affects this player's screen.)
local UIState = require(ReplicatedStorage:WaitForChild("UIState"))
local function applyPromptState()
	ProximityPromptService.Enabled = UIState.gameplay() or UIState.get() == UIState.Staging
end
UIState.changed(applyPromptState)
applyPromptState()

ProximityPromptService.PromptShown:Connect(function(prompt, inputType)
	if prompt.Style == Enum.ProximityPromptStyle.Default then
		return -- (Roblox draws this one itself)
	end
	local cleanup = build(prompt, inputType)
	prompt.PromptHidden:Once(cleanup)
end)
