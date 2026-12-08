--[[
	SPINETINGLER - Revive marker
	------------------------------------------------------------
	SETUP: LocalScript in StarterPlayer > StarterPlayerScripts (the game).
	Works with ServerScriptService > SpinetinglerRevive, which tags the body of each downed
	player "ReviveMarker".

	Over every downed teammate: a red marker like the exit one, bobbing and pulsing, with
	their name, the seconds they have left and how far away they are, visible through walls.
	Close enough to revive them and it tells you to hold R. You don't see your own.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local CollectionService = game:GetService("CollectionService")

--// CONFIG ------------------------------------------------------
-- (fonts and colours from ReplicatedStorage > HorrorUI)
local HorrorUI = require(game:GetService("ReplicatedStorage"):WaitForChild("HorrorUI"))
local COLOR = Color3.fromRGB(226, 70, 60) -- a brighter blood red, so it reads at a distance
local STROKE = Color3.fromRGB(28, 4, 4)
local HOLD_HINT_RANGE = 12 -- studs: this close it says "hold R"
--// END CONFIG --------------------------------------------------

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local UIState = require(game:GetService("ReplicatedStorage"):WaitForChild("UIState")) -- (only InGame shows the HUD)
local markers = {} -- [part] = { bb, labels..., glow, pop }

local FONT_FOR = {
	[Enum.Font.GothamBlack] = HorrorUI.Fonts.title,
	[Enum.Font.GothamBold] = HorrorUI.Fonts.tech,
}

local function label(parent, text, size, y, h, font)
	local l = Instance.new("TextLabel")
	l.Text = text
	l.FontFace = FONT_FOR[font or Enum.Font.GothamBlack] or HorrorUI.Fonts.title
	l.TextSize = size
	l.TextColor3 = COLOR
	l.BackgroundTransparency = 1
	l.Position = UDim2.new(0, 0, 0, y)
	l.Size = UDim2.new(1, 0, 0, h)
	local stroke = Instance.new("UIStroke")
	stroke.Color = STROKE
	stroke.Thickness = 1.5
	stroke.Parent = l
	l.Parent = parent
	return l
end

local function add(part)
	if markers[part] or part:GetAttribute("UserId") == player.UserId then
		return
	end
	local bb = Instance.new("BillboardGui")
	bb.Name = "ReviveMarkerGui"
	bb.Size = UDim2.fromOffset(150, 128)
	bb.StudsOffset = Vector3.new(0, 4.5, 0)
	bb.AlwaysOnTop = true
	bb.LightInfluence = 0
	bb.MaxDistance = 600
	bb.Adornee = part
	local group = Instance.new("Frame")
	group.Size = UDim2.fromScale(1, 1)
	group.BackgroundTransparency = 1
	group.Parent = bb
	local pop = Instance.new("UIScale")
	pop.Scale = 0.6
	pop.Parent = group
	local m = {
		bb = bb,
		title = label(group, "R E V I V E", 17, 0, 18),
		name = label(group, string.upper(part:GetAttribute("Who") or "?"), 12, 18, 16, Enum.Font.GothamBold),
		who = string.upper(part:GetAttribute("Who") or "?"),
		cross = label(group, "✚", 34, 38, 44),
		dist = label(group, "", 12, 86, 16, Enum.Font.GothamBold),
		hint = label(group, "HOLD [R]", 11, 104, 16, Enum.Font.GothamBold),
		born = os.clock(),
	}
	local glow = Instance.new("PointLight")
	glow.Color = COLOR
	glow.Range = 14
	glow.Brightness = 0
	glow.Shadows = false
	glow.Parent = part
	m.glow = glow
	bb.Parent = playerGui
	TweenService:Create(pop, TweenInfo.new(0.5, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	markers[part] = m
end

local function drop(part)
	local m = markers[part]
	if m then
		m.bb:Destroy()
		m.glow:Destroy()
		markers[part] = nil
	end
end

CollectionService:GetInstanceAddedSignal("ReviveMarker"):Connect(add)
CollectionService:GetInstanceRemovedSignal("ReviveMarker"):Connect(drop)
for _, part in ipairs(CollectionService:GetTagged("ReviveMarker")) do
	add(part)
end

RunService.Heartbeat:Connect(function()
	if not next(markers) then
		return
	end
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	-- only the living can revive anyone (and not from the menu)
	local show = hum and hum.Health > 0 and not player:GetAttribute("Spectating") and UIState.gameplay()
	local cam = workspace.CurrentCamera
	local now = os.clock()
	for part, m in pairs(markers) do
		if not part.Parent then
			drop(part)
		else
			m.bb.Enabled = show == true
			local t = now - m.born
			local pulse = (math.sin(t * 3.6) + 1) / 2
			m.bb.StudsOffset = Vector3.new(0, 4.5 + math.sin(t * 2.4) * 0.4, 0)
			m.cross.Position = UDim2.new(0, 0, 0, 38 + math.sin(t * 4.8) * 4)
			m.cross.TextTransparency = 0.15 * pulse
			m.title.TextTransparency = 0.1 + 0.2 * pulse
			local d = (part.Position - cam.CFrame.Position).Magnitude
			m.dist.Text = ("%d m"):format(math.floor(d / 3.57 + 0.5)) -- (1 metre is about 3.57 studs)
			-- how long they have left before they bleed out
			local ends = part.Parent and part.Parent:GetAttribute("BleedOutAt")
			m.name.Text = ends and ("%s  ·  %dS"):format(m.who, math.max(0, math.ceil(ends - workspace:GetServerTimeNow()))) or m.who
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			m.hint.Visible = hrp ~= nil and (hrp.Position - part.Position).Magnitude < HOLD_HINT_RANGE
			m.glow.Brightness = show and (0.4 + 0.6 * pulse) or 0
		end
	end
end)
