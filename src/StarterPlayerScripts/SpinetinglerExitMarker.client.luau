--[[
	SPINETINGLER - Exit marker
	------------------------------------------------------------
	SETUP: LocalScript in StarterPlayer > StarterPlayerScripts (the game).

	If you wander back into a room you've already been through, or you've been in
	the same room for more than LINGER seconds, a pale marker appears over the
	doorway that leads on (the right way), bobbing and pulsing, with how far away
	it is. It fades out again once you move on to a new room.
	Rooms carry an "ExitPos" attribute (set by TombGenerator) for this.
	The Scout (ReplicatedStorage.ClassConfig: exitLinger, exitRange) gets it sooner and can see it
	from further away.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local UIState = require(game:GetService("ReplicatedStorage"):WaitForChild("UIState")) -- (only InGame shows the HUD)
local rooms = workspace:WaitForChild("TombRooms")

local LINGER = 10 -- seconds in one room before the marker shows
local MAX_DISTANCE = 600 -- studs: further than this the marker isn't drawn
local ClassConfig = require(game:GetService("ReplicatedStorage"):WaitForChild("ClassConfig"))
-- (fonts and colours from ReplicatedStorage > HorrorUI)
local HorrorUI = require(game:GetService("ReplicatedStorage"):WaitForChild("HorrorUI"))
local COLOR = HorrorUI.Colors.text -- dirty off-white, so it never reads as a monster warning

local best, current, enteredAt = 0, nil, os.clock()

-- the marker: an invisible anchor at the doorway with a billboard and a faint glow
local anchor = Instance.new("Part")
anchor.Name = "ExitMarker"
anchor.Anchored = true
anchor.CanCollide = false
anchor.CanQuery = false
anchor.CanTouch = false
anchor.Transparency = 1
anchor.Size = Vector3.new(0.2, 0.2, 0.2)
local glow = Instance.new("PointLight")
glow.Color = COLOR
glow.Range = 16
glow.Brightness = 0
glow.Shadows = false
glow.Parent = anchor

local bb = Instance.new("BillboardGui")
bb.Size = UDim2.fromOffset(110, 120)
bb.AlwaysOnTop = true
bb.LightInfluence = 0
bb.MaxDistance = MAX_DISTANCE
bb.Parent = anchor

-- the Scout's bonus (the server sets the player's Class)
local linger = LINGER
local function applyClass()
	local def = ClassConfig.get(player:GetAttribute("Class"))
	linger = def and def.exitLinger or LINGER
	bb.MaxDistance = MAX_DISTANCE * (def and def.exitRange or 1)
end
applyClass()
player:GetAttributeChangedSignal("Class"):Connect(applyClass)
-- (a plain Frame: CanvasGroups don't draw inside billboards, so the fade is done per label)
local group = Instance.new("Frame")
group.Size = UDim2.fromScale(1, 1)
group.BackgroundTransparency = 1
group.Parent = bb
local pop = Instance.new("UIScale")
pop.Parent = group

local function label(text, size, y, h)
	local l = Instance.new("TextLabel")
	l.Text = text
	l.FontFace = HorrorUI.Fonts.title
	l.TextSize = size
	l.TextColor3 = COLOR
	l.BackgroundTransparency = 1
	l.Position = UDim2.new(0, 0, 0, y)
	l.Size = UDim2.new(1, 0, 0, h)
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(20, 12, 10)
	stroke.Thickness = 1.5
	stroke.Parent = l
	l.Parent = group
	return l
end
local title = label("E X I T", 17, 0, 18)
local arrow = label("▼", 44, 22, 50)
local dist = label("", 13, 78, 16)
dist.FontFace = HorrorUI.Fonts.tech

local shown = false
local alpha = 0 -- 0 = invisible, 1 = fully shown (faded towards `shown` every frame)
local function setShown(on)
	if on == shown then
		return
	end
	shown = on
	if on then
		anchor.Parent = workspace
		pop.Scale = 0.6
		TweenService:Create(pop, TweenInfo.new(0.5, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	end
end

player.CharacterAdded:Connect(function()
	best, current, enteredAt = 0, nil, os.clock()
	setShown(false)
end)

local t = 0
RunService.Heartbeat:Connect(function(dt)
	t += dt
	alpha = math.clamp(alpha + (shown and dt * 2.5 or -dt * 2), 0, 1)
	if alpha <= 0 and not shown then
		anchor.Parent = nil
	end
	local idx = player:GetAttribute("TombRoom")
	if idx ~= current then
		current = idx
		enteredAt = os.clock()
	end
	if typeof(idx) ~= "number" then
		setShown(false)
		return
	end
	best = math.max(best, idx)

	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local alive = hum and hum.Health > 0 and not player:GetAttribute("Spectating")
	local menuOpen = not UIState.gameplay()
	local room = rooms:FindFirstChild("Room_" .. idx)
	-- a cell of a big hall opens straight into the next cell: the real exit is further on
	local n = idx
	while room and room:GetAttribute("OpenExit") and rooms:FindFirstChild("Room_" .. (n + 1)) do
		n += 1
		room = rooms:FindFirstChild("Room_" .. n)
	end
	local exitPos = room and room:GetAttribute("ExitPos")
	-- (never in the Stone Maze: finding the way out is the point)
	local inMaze = room and room:GetAttribute("Biome") == "Maze"
	local want = alive and not menuOpen and not inMaze and typeof(exitPos) == "Vector3" and (idx < best or os.clock() - enteredAt > linger)
	setShown(want == true)
	if not want then
		return
	end

	-- bob, pulse, and say how far
	anchor.Position = exitPos + Vector3.new(0, 7.5 + math.sin(t * 2.4) * 0.5, 0)
	local pulse = (math.sin(t * 3.2) + 1) / 2
	arrow.Position = UDim2.new(0, 0, 0, 22 + math.sin(t * 4.8) * 5)
	local fade = 1 - alpha
	arrow.TextTransparency = fade + alpha * 0.15 * pulse
	title.TextTransparency = fade + alpha * (0.1 + 0.2 * pulse)
	dist.TextTransparency = fade
	for _, l in ipairs({ arrow, title, dist }) do
		l.UIStroke.Transparency = fade
	end
	glow.Brightness = (0.4 + 0.5 * pulse) * alpha
	local cam = workspace.CurrentCamera
	dist.Text = ("%d m"):format(math.floor((exitPos - cam.CFrame.Position).Magnitude / 3.57 + 0.5)) -- (1 metre is about 3.57 studs)
end)
