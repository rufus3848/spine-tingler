--[[
	SPINETINGLER - TV static when the brute is close
	------------------------------------------------------------
	SETUP:
	Insert a LocalScript into StarterPlayer > StarterPlayerScripts, name it
	SpinetinglerGlitch, and paste this whole file in (replace the old one).

	WHAT IT DOES:
	Like an old analogue TV losing its signal: a WARNING that the brute is near, not a wall
	in front of your eyes. As the brute gets closer:
	- faint black-and-white snow fades in, mostly round the edges of the screen (the middle
	  stays clear so you can still see corridors, doors and the brute itself),
	- faint scanlines and a soft dark vignette creep in,
	- a faint rolling bar drifts down the screen,
	- now and then a thin line tears across the picture.
	It builds up slowly as it comes closer and dies away slowly as it leaves.
	STATIC_STRENGTH scales all of it at once (0.5 = half, 2 = double).
	- a static hiss gets louder (upload tv_static.wav and put its id in
	  STATIC_SOUND_ID; leave "" for no hiss).
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local SoundService = game:GetService("SoundService")
local ContentProvider = game:GetService("ContentProvider")

local player = Players.LocalPlayer

--// CONFIG ------------------------------------------------------
local STATIC_STRENGTH = 1 -- overall strength of the whole effect (0 = off, 1 = normal, 2 = double)
local START_DISTANCE = 70 -- studs: the first faint snow appears here
local FULL_DISTANCE = 8 -- studs: as strong as it gets
local MAX_STATIC = 0.14 -- how opaque the snow gets at full strength (0-1; it was 0.32)
local CLEAR_CENTRE = 0.3 -- how much snow there is in the middle of the screen compared to the edges (0 = none)
local VIGNETTE = 0.3 -- how dark the edges get at full strength (0-1)
local SCANLINES_DARK = 0.1 -- how dark the scanlines get at full strength (0-1)
local MAX_TEARS = 3 -- most tear lines across the picture at once
local RISE_SPEED = 1.2 -- how fast it builds up as the brute comes closer (higher = faster)
local FALL_SPEED = 0.8 -- how fast it fades as the brute moves away
local DROPOUTS = false -- bursts of solid static / black when it is right on top of you (off: too much)
local ROWS = 80 -- grain rows (lower = cheaper, coarser)
local COLUMNS = 4 -- grain strips per row
local UPDATE_RATE = 24 -- times per second the snow changes (old TVs ~ 25-30)
local STATIC_SOUND_ID = "" -- tv_static.wav id, e.g. "rbxassetid://123..."
local STATIC_MAX_VOLUME = 1.4
local REQUIRE_CHASE = false -- true = only while it is chasing / staring
--// END CONFIG --------------------------------------------------

local rng = Random.new()
local playerGui = player:WaitForChild("PlayerGui")

local old = playerGui:FindFirstChild("SpinetinglerGlitch")
if old then
	old:Destroy()
end

local gui = Instance.new("ScreenGui")
gui.Name = "SpinetinglerGlitch"
gui.IgnoreGuiInset = true
gui.ResetOnSpawn = false
gui.DisplayOrder = 900
gui.Parent = playerGui

local root = Instance.new("Frame")
root.Size = UDim2.fromScale(1, 1)
root.BackgroundTransparency = 1
root.Visible = false
root.Parent = gui

local function frame(parent, color, z)
	local f = Instance.new("Frame")
	f.BackgroundColor3 = color
	f.BorderSizePixel = 0
	f.BackgroundTransparency = 1
	f.ZIndex = z or 1
	f.Parent = parent
	return f
end

-- ---------------------------------------------------------------- precomputed noise
-- Building sequences every frame is slow, so a bank of random patterns is made once
-- and the strips just pick from it.
local KEYS = 20 -- the most keypoints a sequence may have
local LEVELS = 14
local PATTERNS = 28

local colorBank = {}
for p = 1, PATTERNS * 2 do
	local kp = {}
	for i = 0, KEYS - 1 do
		local v = rng:NextNumber() ^ 0.9
		if rng:NextNumber() < 0.08 then
			v = 1
		end
		kp[i + 1] = ColorSequenceKeypoint.new(i / (KEYS - 1), Color3.new(v, v, v))
	end
	colorBank[p] = ColorSequence.new(kp)
end

local alphaBank = {} -- [level][pattern]
for level = 1, LEVELS do
	local o = level / LEVELS
	alphaBank[level] = {}
	for p = 1, PATTERNS do
		local kp = {}
		for i = 0, KEYS - 1 do
			local r = rng:NextNumber()
			local a = o * (0.25 + 0.75 * r)
			if rng:NextNumber() < 0.15 then
				a = 0 -- a gap in the grain
			end
			kp[i + 1] = NumberSequenceKeypoint.new(i / (KEYS - 1), 1 - math.clamp(a, 0, 1))
		end
		alphaBank[level][p] = NumberSequence.new(kp)
	end
end

-- ---------------------------------------------------------------- the snow
local snow = frame(root, Color3.new(1, 1, 1), 1)
snow.Size = UDim2.fromScale(1, 1)

local cells = {}
for r = 0, ROWS - 1 do
	for c = 0, COLUMNS - 1 do
		local f = frame(snow, Color3.new(1, 1, 1), 1)
		-- less snow towards the middle of the screen
		local cx, cy = (c + 0.5) / COLUMNS, (r + 0.5) / ROWS
		local edgeness = math.max(math.abs(cx - 0.5), math.abs(cy - 0.5)) * 2
		f.BackgroundTransparency = 1 - (CLEAR_CENTRE + (1 - CLEAR_CENTRE) * edgeness ^ 1.5)
		f.Position = UDim2.fromScale(c / COLUMNS, r / ROWS)
		f.Size = UDim2.fromScale(1 / COLUMNS + 0.002, 1 / ROWS + 0.002)
		local g = Instance.new("UIGradient")
		g.Parent = f
		table.insert(cells, { frame = f, grad = g, row = r })
	end
end

-- ---------------------------------------------------------------- scanlines
local scan = frame(root, Color3.new(0, 0, 0), 3)
scan.Size = UDim2.fromScale(1, 1)
local scanLines = {}
local SCANLINES = 140
for i = 0, SCANLINES - 1 do
	local l = frame(scan, Color3.new(0, 0, 0), 3)
	l.Position = UDim2.fromScale(0, i / SCANLINES)
	l.Size = UDim2.new(1, 0, 0, 1)
	table.insert(scanLines, l)
end

-- ---------------------------------------------------------------- rolling bar
local bar = frame(root, Color3.fromRGB(235, 235, 235), 2)
bar.Size = UDim2.fromScale(1, 0.14)
local barGrad = Instance.new("UIGradient")
barGrad.Rotation = 90
barGrad.Transparency = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 1),
	NumberSequenceKeypoint.new(0.5, 0),
	NumberSequenceKeypoint.new(1, 1),
})
barGrad.Parent = bar
local barY = 0

-- ---------------------------------------------------------------- tearing
local TEAR_COLORS = {
	Color3.fromRGB(255, 255, 255),
	Color3.fromRGB(255, 40, 70),
	Color3.fromRGB(40, 255, 230),
	Color3.fromRGB(200, 200, 200),
}
local tears = {}
for i = 1, 8 do
	local t = frame(root, Color3.new(1, 1, 1), 4)
	t.Visible = false
	tears[i] = t
end

-- ---------------------------------------------------------------- vignette
local vignette = {}
local function edge(pos, size, rot)
	local f = frame(root, Color3.new(0, 0, 0), 5)
	f.Position = pos
	f.Size = size
	f.BackgroundTransparency = 0
	local g = Instance.new("UIGradient")
	g.Rotation = rot
	g.Transparency = NumberSequence.new(0, 1)
	g.Parent = f
	table.insert(vignette, f)
end
edge(UDim2.fromScale(0, 0), UDim2.fromScale(0.25, 1), 0)
edge(UDim2.fromScale(0.75, 0), UDim2.fromScale(0.25, 1), 180)
edge(UDim2.fromScale(0, 0), UDim2.fromScale(1, 0.25), 90)
edge(UDim2.fromScale(0, 0.75), UDim2.fromScale(1, 0.25), 270)

-- ---------------------------------------------------------------- signal loss
local blackout = frame(root, Color3.new(0, 0, 0), 6)
blackout.Size = UDim2.fromScale(1, 1)
blackout.Visible = false

-- ---------------------------------------------------------------- hiss
local hiss
local hissOk = false
if STATIC_SOUND_ID ~= "" then
	hiss = Instance.new("Sound")
	hiss.SoundId = STATIC_SOUND_ID
	hiss.Looped = true
	hiss.Volume = 0
	hiss.Parent = SoundService
	task.spawn(function()
		pcall(function()
			ContentProvider:PreloadAsync({ hiss }, function(_, status)
				hissOk = status == Enum.AssetFetchStatus.Success
			end)
		end)
		if not hissOk then
			warn("[Glitch] The static sound (" .. STATIC_SOUND_ID .. ") can't be loaded, so there is no hiss. Check the id and that it belongs to this game's owner.")
		end
	end)
end

-- ---------------------------------------------------------------- logic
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
			local state = model:GetAttribute("State")
			local counts = not REQUIRE_CHASE or state == "Chase" or state == "Stare" or state == "Break"
			local p = model:FindFirstChild("BruteSkull") or model.PrimaryPart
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

local intensity = 0
local acc = 0
local lastScan = -1
local dropLeft, nextDrop = 0, 0
local tearLeft = 0

local function scramble(k, boost)
	local level = math.clamp(math.ceil(math.min(1, k * MAX_STATIC + boost) * LEVELS), 1, LEVELS)
	local bank = alphaBank[level]
	for _, c in ipairs(cells) do
		c.grad.Color = colorBank[rng:NextInteger(1, #colorBank)]
		c.grad.Transparency = bank[rng:NextInteger(1, PATTERNS)]
		c.grad.Offset = Vector2.new(rng:NextNumber(-0.04, 0.04), 0)
	end
end

RunService.RenderStepped:Connect(function(dt)
	dt = math.min(dt, 0.1)
	local menuOpen = playerGui:FindFirstChild("SpinetinglerMenu") ~= nil
	local d = (not menuOpen and not player:GetAttribute("Spectating")) and bruteDistance() or nil

	local target = 0
	if d and d < START_DISTANCE then
		target = math.clamp((START_DISTANCE - d) / (START_DISTANCE - FULL_DISTANCE), 0, 1)
		target = target ^ 1.6
	end
	-- (eases toward the target: never a sudden jump in either direction)
	intensity += (target - intensity) * math.min(1, dt * (target > intensity and RISE_SPEED or FALL_SPEED))
	local k = math.min(1, intensity * STATIC_STRENGTH)

	if hiss then
		if hissOk and k > 0.02 then
			if not hiss.IsPlaying then
				hiss:Play()
			end
			hiss.Volume = STATIC_MAX_VOLUME * k ^ 1.5 * rng:NextNumber(0.85, 1.15)
			hiss.PlaybackSpeed = 0.9 + 0.25 * k
		elseif hiss.IsPlaying then
			hiss:Stop()
		end
	end

	if k < 0.012 then
		root.Visible = false
		return
	end
	root.Visible = true

	-- dropouts: whole-screen bursts of static, sometimes black
	local boost = 0
	if DROPOUTS and k > 0.7 then
		local now = os.clock()
		if dropLeft > 0 then
			dropLeft -= dt
			boost = 0.3
			if dropLeft <= 0 then
				blackout.Visible = false
				nextDrop = now + rng:NextNumber(0.3, 2.2) * (1.4 - k)
			end
		elseif now >= nextDrop then
			dropLeft = rng:NextNumber(0.05, 0.22)
			blackout.BackgroundTransparency = rng:NextNumber(0.4, 0.75)
			blackout.Visible = rng:NextNumber() < 0.35
		end
	else
		blackout.Visible = false
		dropLeft = 0
	end

	-- the snow changes at TV rate
	acc += dt
	if acc >= 1 / UPDATE_RATE then
		acc = 0
		scramble(k, boost)
	end

	-- scanlines and vignette only update when the strength changes noticeably
	if math.abs(k - lastScan) > 0.02 then
		lastScan = k
		local st = 1 - SCANLINES_DARK * k
		for _, l in ipairs(scanLines) do
			l.BackgroundTransparency = st
		end
		for _, v in ipairs(vignette) do
			v.BackgroundTransparency = 1 - VIGNETTE * k
		end
	end

	-- rolling bar drifts down the screen
	barY = (barY + dt * (0.08 + 0.25 * k)) % 1.3
	bar.Position = UDim2.fromScale(0, barY - 0.15)
	bar.BackgroundTransparency = 1 - 0.05 * k

	-- tearing
	tearLeft -= dt
	if tearLeft <= 0 then
		tearLeft = rng:NextNumber(0.03, 0.09)
		local active = rng:NextNumber() < (0.08 + 0.4 * k) and math.min(MAX_TEARS, math.floor(1 + k * MAX_TEARS)) or 0
		for i, t in ipairs(tears) do
			if i <= active then
				local h = rng:NextNumber(0.002, 0.006 + 0.03 * k)
				local w = rng:NextNumber(0.3, 1)
				t.Position = UDim2.fromScale(rng:NextNumber() < 0.5 and 0 or rng:NextNumber(0, 1 - w), rng:NextNumber(0, 1))
				t.Size = UDim2.fromScale(w, h)
				t.BackgroundColor3 = TEAR_COLORS[rng:NextInteger(1, #TEAR_COLORS)]
				t.BackgroundTransparency = rng:NextNumber(0.75, 0.95)
				t.Visible = true
			else
				t.Visible = false
			end
		end
		-- the whole picture of snow jumps sideways now and then (horizontal hold slipping)
		snow.Position = UDim2.fromScale(rng:NextNumber() < 0.1 * k and rng:NextNumber(-0.01, 0.01) or 0, 0)
	end
end)