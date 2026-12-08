--[[
	SPINETINGLER - The opening warning
	------------------------------------------------------------
	SETUP: LocalScript in StarterPlayer > StarterPlayerScripts (the game). Nothing else to set up:
	BruteAI sets ReplicatedStorage's "RoundStartedAt" attribute when the game starts.

	Once per round, the moment you're actually in the tomb (the intro is over, the menu is
	closed and you're alive), the screen darkens a little and

	    RUN.
	    DON'T LET IT CATCH YOU.

	fades in over a low sting, flickers like a bad signal for a few seconds and fades away.
	Players who load in late get it as soon as they're in. Respawning or being revived never
	shows it again (this script only runs once per visit, and remembers which round it showed).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

--// CONFIG ------------------------------------------------------
local LINE_1 = "RUN."
local LINE_2 = "DON'T LET IT CATCH YOU."
local DELAY = 1.2 -- seconds after you're in the tomb before it appears
local FADE_IN = 0.9 -- seconds
local HOLD = 4.5 -- seconds it stays up
local FADE_OUT = 1.3 -- seconds
local FONT = Font.new("rbxasset://fonts/families/Oswald.json", Enum.FontWeight.Bold) -- the game's condensed heading font (HorrorUI)
local TEXT_COLOR = Color3.fromRGB(214, 206, 192) -- dirty off-white
local EDGE_COLOR = Color3.fromRGB(40, 4, 4) -- dark red outline
local GHOST_COLOR = Color3.fromRGB(150, 16, 16) -- the blood-red double image that jitters behind it
local FLICKER = true -- the text flickers and jitters like a bad signal
local DARKEN = 0.45 -- how much the screen darkens behind the words (0 = not at all)
local SOUND_ID = "rbxassetid://85438846694496" -- a short low sting (the game's own)
local SOUND_VOLUME = 0.9
--// END CONFIG --------------------------------------------------

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local UIState = require(game:GetService("ReplicatedStorage"):WaitForChild("UIState")) -- (only InGame shows the HUD)
local shownRound = nil -- the round this player has already seen it for

local function inTheTomb()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	return hum ~= nil
		and hum.Health > 0
		and not player:GetAttribute("InIntro")
		and not player:GetAttribute("Spectating")
		and UIState.gameplay()
end

local function label(parent, text, y, height)
	local l = Instance.new("TextLabel")
	l.AnchorPoint = Vector2.new(0.5, 0.5)
	l.Position = UDim2.fromScale(0.5, y)
	l.Size = UDim2.fromScale(0.9, height)
	l.BackgroundTransparency = 1
	l.Text = text
	l.FontFace = FONT
	l.TextScaled = true
	l.TextColor3 = TEXT_COLOR
	l.TextTransparency = 1
	l.Parent = parent
	return l
end

local function show()
	local gui = Instance.new("ScreenGui")
	gui.Name = "SpinetinglerRoundWarning"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 60
	gui.Parent = playerGui

	-- a dark band across the middle of the screen, soft at the top and bottom
	local band = Instance.new("Frame")
	band.Size = UDim2.fromScale(1, 1)
	band.BackgroundColor3 = Color3.new(0, 0, 0)
	band.BorderSizePixel = 0
	band.BackgroundTransparency = 1
	band.Parent = gui
	local bandGrad = Instance.new("UIGradient")
	bandGrad.Rotation = 90
	bandGrad.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.3, 0.35),
		NumberSequenceKeypoint.new(0.7, 0.35),
		NumberSequenceKeypoint.new(1, 1),
	})
	bandGrad.Parent = band

	local holder = Instance.new("Frame")
	holder.Size = UDim2.fromScale(1, 1)
	holder.BackgroundTransparency = 1
	holder.Parent = gui

	-- the red double image first, so it sits behind the words
	local ghost1 = label(holder, LINE_1, 0.43, 0.16)
	local ghost2 = label(holder, LINE_2, 0.56, 0.07)
	local main1 = label(holder, LINE_1, 0.43, 0.16)
	local main2 = label(holder, LINE_2, 0.56, 0.07)
	for _, g in ipairs({ ghost1, ghost2 }) do
		g.TextColor3 = GHOST_COLOR
	end
	local strokes = {}
	for _, l in ipairs({ main1, main2 }) do
		local s = Instance.new("UIStroke")
		s.Color = EDGE_COLOR
		s.Thickness = 1.5
		s.Transparency = 1
		s.Parent = l
		table.insert(strokes, s)
	end

	local sound = Instance.new("Sound")
	sound.SoundId = SOUND_ID
	sound.Volume = SOUND_VOLUME
	sound.Parent = SoundService
	sound:Play()

	local rng = Random.new()
	local start = os.clock()
	local total = FADE_IN + HOLD + FADE_OUT
	local dip, dipUntil = 0, 0
	local conn
	conn = RunService.RenderStepped:Connect(function()
		local t = os.clock() - start
		if t >= total then
			conn:Disconnect()
			gui:Destroy()
			task.delay(3, function()
				sound:Destroy()
			end)
			return
		end
		-- fade in, hold, fade out (smoothstep at both ends)
		local a
		if t < FADE_IN then
			a = t / FADE_IN
		elseif t < FADE_IN + HOLD then
			a = 1
		else
			a = 1 - (t - FADE_IN - HOLD) / FADE_OUT
		end
		a = a * a * (3 - 2 * a)

		-- a bad signal: now and then the words drop out for a moment and jump sideways
		local jx, jy = 0, 0
		if FLICKER then
			local now = os.clock()
			if now >= dipUntil and rng:NextNumber() < 0.025 then
				dip = rng:NextNumber(0.35, 0.9)
				dipUntil = now + rng:NextNumber(0.03, 0.1)
			end
			if now >= dipUntil then
				dip = 0
			end
			if rng:NextNumber() < 0.06 then
				jx = rng:NextNumber(-0.006, 0.006)
			end
			jy = math.noise(t * 6, 1) * 0.002
		end
		local textA = a * (1 - dip)
		for _, l in ipairs({ main1, main2 }) do
			l.TextTransparency = 1 - textA
		end
		for _, s in ipairs(strokes) do
			s.Transparency = 1 - textA * 0.9
		end
		main1.Position = UDim2.fromScale(0.5 + jx, 0.43 + jy)
		main2.Position = UDim2.fromScale(0.5 + jx * 0.6, 0.56 + jy)
		-- the red ghost drifts and twitches a little behind
		local gx = math.noise(t * 3, 2) * 0.004 + (FLICKER and rng:NextNumber() < 0.1 and rng:NextNumber(-0.008, 0.008) or 0)
		ghost1.Position = UDim2.fromScale(0.5 + gx + 0.003, 0.43 + jy)
		ghost2.Position = UDim2.fromScale(0.5 + gx * 0.6 + 0.002, 0.56 + jy)
		ghost1.TextTransparency = 1 - a * 0.45
		ghost2.TextTransparency = 1 - a * 0.45
		band.BackgroundTransparency = 1 - a * DARKEN
	end)
end

-- shows it once per round, as soon as this player is actually in the tomb
local checking = false
local function check()
	if checking then
		return
	end
	local round = ReplicatedStorage:GetAttribute("RoundStartedAt")
	if round == nil or round == shownRound then
		return
	end
	checking = true
	task.spawn(function()
		while ReplicatedStorage:GetAttribute("RoundStartedAt") == round and not inTheTomb() do
			task.wait(0.25)
		end
		if ReplicatedStorage:GetAttribute("RoundStartedAt") == round and shownRound ~= round then
			shownRound = round
			task.wait(DELAY)
			show()
		end
		checking = false
		check() -- (in case a new round started meanwhile)
	end)
end

ReplicatedStorage:GetAttributeChangedSignal("RoundStartedAt"):Connect(check)
check()
