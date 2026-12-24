--[[
	SPINETINGLER - Money notifications (top-right)
	------------------------------------------------------------
	LocalScript in StarterPlayer > StarterPlayerScripts. Uses ReplicatedStorage > HorrorUI and
	OreConfig. Listens to ReplicatedStorage.OreSystem.MoneyChanged (sent by the server's Economy
	whenever this player's FUNDS go up or down).

	Each change slides in at the top right: "+£250" in green or "-£100" in red, counting up to the
	amount, with what it was for underneath ("ORE SOLD", "PURCHASE"). Each one is gone exactly
	5 seconds after it appeared. Up to MAX_VISIBLE stack downwards; any more wait their turn.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local HorrorUI = require(ReplicatedStorage:WaitForChild("HorrorUI"))
local OreConfig = require(ReplicatedStorage:WaitForChild("OreConfig"))
local C, F = HorrorUI.Colors, HorrorUI.Fonts
local make, tween = HorrorUI.make, HorrorUI.tween

--// CONFIG ------------------------------------------------------
local LIFETIME = 5 -- seconds from appearing to gone (exactly)
local OUT_TIME = 0.35 -- the exit animation (part of LIFETIME)
local IN_TIME = 0.3
local MAX_VISIBLE = 4
local WIDTH, HEIGHT = 270, 46
local GAIN = Color3.fromRGB(104, 196, 124) -- a sickly, muted green: still reads as "gained"
local GAIN_DARK = Color3.fromRGB(22, 54, 30)
local LOSS = C.bloodBright
local LOSS_DARK = C.crimson
--// END CONFIG --------------------------------------------------

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local old = playerGui:FindFirstChild("MoneyToasts")
if old then
	old:Destroy()
end
local gui = make("ScreenGui", {
	Name = "MoneyToasts",
	ResetOnSpawn = false,
	IgnoreGuiInset = true,
	DisplayOrder = 950, -- (over the HUD and the death screen's text, under nothing important)
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, playerGui)

local stack = make("Frame", {
	Name = "Stack",
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -24, 0, 64), -- (clear of Roblox's top bar)
	Size = UDim2.fromOffset(WIDTH + 12, (HEIGHT + 8) * MAX_VISIBLE),
	BackgroundTransparency = 1,
}, gui)
HorrorUI.autoScale(stack, 1080, 0.7, 1.3)
make("UIListLayout", {
	FillDirection = Enum.FillDirection.Vertical,
	HorizontalAlignment = Enum.HorizontalAlignment.Right,
	SortOrder = Enum.SortOrder.LayoutOrder,
	Padding = UDim.new(0, 8),
}, stack)

local queue = {}
local visible = 0
local order = 0

local function playTone(gain)
	local def = OreConfig.SOUNDS.beep
	local s = make("Sound", { SoundId = def.id, Volume = def.volume * 0.8, PlaybackSpeed = gain and 1.25 or 0.7 }, gui)
	s:Play()
	s.Ended:Connect(function()
		s:Destroy()
	end)
end

local function show(amount, reason)
	visible += 1
	order += 1
	local gain = amount > 0
	local accent, dark = gain and GAIN or LOSS, gain and GAIN_DARK or LOSS_DARK

	-- a slot in the stack (it holds its place while the card inside slides)
	local slot = make("Frame", {
		Name = "Toast",
		LayoutOrder = order,
		Size = UDim2.fromOffset(WIDTH + 12, HEIGHT),
		BackgroundTransparency = 1,
		ClipsDescendants = false,
	}, stack)
	local group = make("CanvasGroup", {
		Size = UDim2.fromOffset(WIDTH, HEIGHT),
		Position = UDim2.fromOffset(40, 0),
		BackgroundTransparency = 1,
		GroupTransparency = 1,
	}, slot)
	local card = HorrorUI.panel(group, {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 0.12,
	}, { bracketColor = accent, bracketLength = 7, scratchAlpha = 0.6, border = dark })
	-- coloured bar on the left edge, and a faint wash of the colour behind the number
	make("Frame", {
		Size = UDim2.new(0, 3, 1, 0),
		BackgroundColor3 = accent,
		BorderSizePixel = 0,
		ZIndex = 3,
	}, card)
	local wash = make("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = accent,
		BackgroundTransparency = 0.88,
		BorderSizePixel = 0,
		ZIndex = 1,
	}, card)
	make("UIGradient", {
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 1) }),
	}, wash)

	local sign = gain and "+" or "-"
	local amountLabel = HorrorUI.label(card, sign .. OreConfig.money(0), F.title, 24, accent, {
		Position = UDim2.fromOffset(14, 4),
		Size = UDim2.new(1, -24, 0, 24),
		ZIndex = 4,
	})
	HorrorUI.label(card, "// " .. string.upper(reason ~= "" and reason or (gain and "FUNDS RECEIVED" or "FUNDS SPENT")), F.tech, 10, C.muted, {
		Position = UDim2.fromOffset(15, 28),
		Size = UDim2.new(1, -24, 0, 12),
		ZIndex = 4,
	})
	HorrorUI.label(card, OreConfig.CURRENCY_NAME, F.tech, 9, C.dim, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -10, 0, 6),
		Size = UDim2.fromOffset(60, 10),
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = 4,
	})

	playTone(gain)
	local born = os.clock()
	tween(group, IN_TIME, { Position = UDim2.fromOffset(0, 0), GroupTransparency = 0 }, Enum.EasingStyle.Quint)
	HorrorUI.glitch(amountLabel, 0.12)

	-- count up to the amount, then hold
	local target = math.abs(amount)
	local conn
	conn = RunService.Heartbeat:Connect(function() -- (Heartbeat: runs even when no frames are drawn)
		local k = math.clamp((os.clock() - born) / 0.6, 0, 1)
		local eased = 1 - (1 - k) ^ 3
		amountLabel.Text = sign .. OreConfig.money(target * eased)
		if k >= 1 then
			conn:Disconnect()
		end
	end)

	-- gone at exactly LIFETIME after it appeared
	task.delay(LIFETIME - OUT_TIME, function()
		tween(group, OUT_TIME, { Position = UDim2.fromOffset(40, 0), GroupTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		task.wait(OUT_TIME)
		if conn.Connected then
			conn:Disconnect()
		end
		slot:Destroy()
		visible -= 1
		-- the next one waiting takes its place
		local nextOne = table.remove(queue, 1)
		if nextOne then
			show(nextOne[1], nextOne[2])
		end
	end)
end

local function notify(amount, reason)
	if typeof(amount) ~= "number" or amount == 0 then
		return
	end
	if visible >= MAX_VISIBLE then
		-- several sales in a burst: fold same-reason entries still waiting into one
		local last = queue[#queue]
		if last and last[2] == reason and (last[1] > 0) == (amount > 0) then
			last[1] += amount
		else
			table.insert(queue, { amount, reason })
		end
		return
	end
	show(amount, reason or "")
end

task.spawn(function()
	local remotes = ReplicatedStorage:WaitForChild("OreSystem", 60)
	local ev = remotes and remotes:WaitForChild("MoneyChanged", 30)
	if ev then
		ev.OnClientEvent:Connect(notify)
	end
end)
