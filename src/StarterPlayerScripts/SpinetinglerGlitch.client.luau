--[[
	SPINETINGLER - Red warning when the brute is close
	------------------------------------------------------------
	SETUP: LocalScript in StarterPlayer > StarterPlayerScripts, named SpinetinglerGlitch
	(this replaces the old black-and-white TV static). Uses ReplicatedStorage > HorrorUI.

	WHAT IT DOES: a LIGHT red warning, never a wall in front of your eyes. Corridors, doors,
	players, the brute and items always stay clearly visible.
	- far away (beyond START_DISTANCE): nothing.
	- approaching: a very faint dark-red tint and slightly darker red edges.
	- close (CLOSE_DISTANCE): the tint gets a little stronger, faint scanlines and a soft red
	  interference band drift down the screen, now and then a faint red flicker.
	- extremely close (PULSE_DISTANCE): a slow, subtle red pulse at the edges, like a heartbeat.
	It builds up smoothly as the brute comes closer and fades smoothly back to normal when it
	leaves. The menu's SETTINGS > WARNING OVERLAY scales all of it (FULL / LOW / OFF).
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local SoundService = game:GetService("SoundService")
local ContentProvider = game:GetService("ContentProvider")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local HorrorUI = require(ReplicatedStorage:WaitForChild("HorrorUI"))

local player = Players.LocalPlayer

--// CONFIG ------------------------------------------------------
local STRENGTH = 1 -- overall strength of the whole effect (0 = off, 1 = normal, 2 = double)

-- distances (studs)
local START_DISTANCE = 70 -- the first, barely-there tint appears here
local CLOSE_DISTANCE = 25 -- "close": the tint is a little stronger
local FULL_DISTANCE = 8 -- as strong as it gets
local PULSE_DISTANCE = 14 -- closer than this: the slow red pulse at the edges

-- how strong each part gets at full strength (0 = invisible, 1 = solid). Keep these LOW.
local TINT_COLOR = Color3.fromRGB(120, 4, 4) -- the overlay's red
local EDGE_COLOR = Color3.fromRGB(46, 0, 0) -- the darker red edges
local MAX_TINT = 0.09 -- the red wash over the whole screen
local MAX_EDGES = 0.42 -- the dark red edges (the middle of the screen is never touched)
local MAX_SCANLINES = 0.07 -- faint CRT lines
local MAX_BAND = 0.1 -- the soft red interference band rolling down the screen
local FLICKER = true -- now and then a very faint red flicker (only when it is close)
local FLICKER_AMOUNT = 0.05 -- how much extra red a flicker adds
local PULSE_AMOUNT = 0.18 -- how much the edges swell on each pulse
local PULSE_RATE = 1.1 -- pulses per second

-- how quickly it reacts (higher = faster)
local RISE_SPEED = 1.4 -- as the brute comes closer
local FALL_SPEED = 0.7 -- as it moves away

local STATIC_SOUND_ID = "" -- optional low hiss that gets louder, e.g. "rbxassetid://123..."
local STATIC_MAX_VOLUME = 0.8
local REQUIRE_CHASE = false -- true = only while it is chasing / staring
--// END CONFIG --------------------------------------------------

local rng = Random.new()
local playerGui = player:WaitForChild("PlayerGui")
local UIState = require(game:GetService("ReplicatedStorage"):WaitForChild("UIState")) -- (only InGame shows the HUD)

local old = playerGui:FindFirstChild("SpinetinglerGlitch")
if old then
	old:Destroy()
end

local make = HorrorUI.make

local gui = make("ScreenGui", {
	Name = "SpinetinglerGlitch",
	IgnoreGuiInset = true,
	ResetOnSpawn = false,
	DisplayOrder = 900,
}, playerGui)

local root = make("Frame", {
	Size = UDim2.fromScale(1, 1),
	BackgroundTransparency = 1,
	Visible = false,
}, gui)

-- the red wash
local tint = make("Frame", {
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = TINT_COLOR,
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	ZIndex = 1,
}, root)

-- the darker red edges (four soft strips, the middle stays clear)
local edges = {}
local function edge(pos, size, rot)
	local f = make("Frame", {
		Position = pos,
		Size = size,
		BackgroundColor3 = EDGE_COLOR,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 2,
	}, root)
	make("UIGradient", {
		Rotation = rot,
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(0.45, 0.65),
			NumberSequenceKeypoint.new(1, 1),
		}),
	}, f)
	table.insert(edges, f)
end
edge(UDim2.fromScale(0, 0), UDim2.fromScale(0.22, 1), 0)
edge(UDim2.fromScale(0.78, 0), UDim2.fromScale(0.22, 1), 180)
edge(UDim2.fromScale(0, 0), UDim2.fromScale(1, 0.22), 90)
edge(UDim2.fromScale(0, 0.78), UDim2.fromScale(1, 0.22), 270)

-- faint scanlines
local scan = HorrorUI.texture(root, "scanlines", 1, { ZIndex = 3, ImageColor3 = Color3.fromRGB(40, 0, 0) })

-- the soft red interference band
local band = make("ImageLabel", {
	BackgroundTransparency = 1,
	Image = HorrorUI.Textures.interference,
	ImageTransparency = 1,
	ScaleType = Enum.ScaleType.Tile,
	TileSize = UDim2.fromOffset(256, 64),
	Size = UDim2.new(1, 256, 0.09, 0),
	ZIndex = 4,
}, root)
local bandY, bandX = 0, 0

-- optional hiss
local hiss
local hissOk = false
if STATIC_SOUND_ID ~= "" then
	hiss = make("Sound", { SoundId = STATIC_SOUND_ID, Looped = true, Volume = 0 }, SoundService)
	task.spawn(function()
		pcall(function()
			ContentProvider:PreloadAsync({ hiss }, function(_, status)
				hissOk = status == Enum.AssetFetchStatus.Success
			end)
		end)
		if not hissOk then
			warn("[Glitch] The hiss sound (" .. STATIC_SOUND_ID .. ") can't be loaded, so there is no hiss.")
		end
	end)
end

-- ---------------------------------------------------------------- the brute's distance
local function bruteDistance()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not hrp or not hum or hum.Health <= 0 then
		return nil
	end
	local best
	for _, model in ipairs(CollectionService:GetTagged("Brute")) do
		if model.Parent then
			local state = model:GetAttribute("Action") -- (BruteAI: what it is doing in the chase)
			local counts = not REQUIRE_CHASE or state == "Chase" or state == "Stare" or state == "Break"
			local p = model:FindFirstChild("Head") or model:FindFirstChild("BruteSkull") or model.PrimaryPart
			if counts and p then
				local d = (p.Position - hrp.Position).Magnitude
				if not best or d < best then
					best = d
				end
			end
		end
	end
	return best
end

-- 0 far away .. 0.35 at CLOSE_DISTANCE .. 1 at FULL_DISTANCE (a gentle curve, so far = almost nothing)
local function targetFor(d)
	if not d or d >= START_DISTANCE then
		return 0
	end
	if d > CLOSE_DISTANCE then
		local a = (START_DISTANCE - d) / (START_DISTANCE - CLOSE_DISTANCE)
		return 0.35 * a ^ 1.5
	end
	local a = math.clamp((CLOSE_DISTANCE - d) / (CLOSE_DISTANCE - FULL_DISTANCE), 0, 1)
	return 0.35 + 0.65 * a
end

-- a faint red flicker (TweenService does the fade back)
local flickerBoost = make("NumberValue", { Value = 0 })
local function flicker()
	flickerBoost.Value = FLICKER_AMOUNT * rng:NextNumber(0.5, 1)
	TweenService:Create(flickerBoost, TweenInfo.new(rng:NextNumber(0.12, 0.3), Enum.EasingStyle.Quad), { Value = 0 }):Play()
end

local intensity = 0
local pulseT = 0
local nextFlicker = 0

RunService.RenderStepped:Connect(function(dt)
	dt = math.min(dt, 0.1)
	local menuOpen = not UIState.gameplay()
	local d = (not menuOpen and not player:GetAttribute("Spectating")) and bruteDistance() or nil

	-- eases toward the target in both directions: never a sudden jump
	local target = targetFor(d)
	intensity += (target - intensity) * math.min(1, dt * (target > intensity and RISE_SPEED or FALL_SPEED))
	local k = math.clamp(intensity * STRENGTH * HorrorUI.getSetting("Overlay"), 0, 1)

	if hiss then
		if hissOk and k > 0.05 then
			if not hiss.IsPlaying then
				hiss:Play()
			end
			hiss.Volume = STATIC_MAX_VOLUME * k ^ 1.6
		elseif hiss.IsPlaying then
			hiss:Stop()
		end
	end

	if k < 0.01 then
		root.Visible = false
		return
	end
	root.Visible = true

	-- pulse: only when it is extremely close, eases in with distance
	local pulse = 0
	if d and d < PULSE_DISTANCE then
		pulseT += dt * PULSE_RATE
		local beat = math.max(0, math.sin(pulseT * math.pi * 2)) ^ 3 -- a short swell, then rest
		pulse = beat * PULSE_AMOUNT * math.clamp((PULSE_DISTANCE - d) / PULSE_DISTANCE * 2, 0, 1)
	else
		pulseT = 0
	end

	-- flicker: rare, faint, only once it is close
	local now = os.clock()
	if FLICKER and k > 0.35 and now >= nextFlicker then
		nextFlicker = now + rng:NextNumber(1.2, 4) / (0.5 + k)
		flicker()
	end

	tint.BackgroundTransparency = 1 - math.clamp(MAX_TINT * k + flickerBoost.Value * k + pulse * 0.25, 0, 0.3)
	local edgeA = math.clamp(MAX_EDGES * k + pulse * k, 0, 0.75)
	for _, e in ipairs(edges) do
		e.BackgroundTransparency = 1 - edgeA
	end
	scan.ImageTransparency = 1 - MAX_SCANLINES * math.clamp((k - 0.2) / 0.8, 0, 1)

	-- the interference band drifts down the screen (and wobbles sideways a touch)
	bandY = (bandY + dt * (0.05 + 0.12 * k)) % 1.25
	if rng:NextNumber() < 0.04 then
		bandX = -rng:NextInteger(0, 255)
	end
	band.Position = UDim2.new(0, bandX, bandY - 0.12, 0)
	band.ImageTransparency = 1 - MAX_BAND * math.clamp((k - 0.25) / 0.75, 0, 1)
end)
