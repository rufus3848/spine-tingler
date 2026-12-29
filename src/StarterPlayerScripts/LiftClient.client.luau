--[[
	SPINETINGLER - The extraction lift (this player's screen)
	------------------------------------------------------------
	LocalScript in StarterPlayerScripts. Draws everything the lift does from its attributes (State, StateAt...: set
	by ElevatorService, which decides it all). The cab itself never moves: while it travels the shaft's walls roll
	past it outside the bars, so the ride is the same and perfectly smooth on every screen.

	  gates      slide shut and open (with the server's collision bars)
	  machinery  sheave, cog, counterweight, the lever and the depth needle
	  light      the cage lamp: weak and flickering, worse and worse as it falls, then red, then nothing
	  camera     a lurch at every start and stop, a tremble on the way up, a beating on the way down
	  sound      gate, motor, cables, groaning steel, the klaxon, the crash (all from the lift itself)
	Also the sign at the top of the screen in the lift room: who is still missing, the quota, the gates' countdown.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")
local Debris = game:GetService("Debris")

local HorrorUI = require(ReplicatedStorage:WaitForChild("HorrorUI"))
local UIState = require(ReplicatedStorage:WaitForChild("UIState"))
local QuotaConfig = require(ReplicatedStorage:WaitForChild("QuotaConfig"))
local C, F = HorrorUI.Colors, HorrorUI.Fonts
local make, tween = HorrorUI.make, HorrorUI.tween

local player = Players.LocalPlayer
local rng = Random.new()

--// CONFIG ------------------------------------------------------
local TIME = QuotaConfig.LIFT
local TILE = 13 -- studs: the height of one piece of shaft wall
local OPENING = 12.5 -- studs: the height of the gates' openings
local CLIMB_TILES = 12 -- pieces of wall that pass on the way up
local CLIMB = OPENING + 0.3 + TILE * CLIMB_TILES -- studs (so the next landing's opening lines up exactly)
local DEEP_TILES = 14 -- pieces of wall that pass on the way down to Layer 2
local DROP = OPENING + 0.4 + TILE * DEEP_TILES -- studs
local FALL_JAM = 2.4 -- seconds of struggling upwards before it lets go
local FALL_ACCEL = 12 -- studs/s^2 after that
local GATE_SLIDE = 5.4

local SOUNDS = { -- (Roblox's licensed ProSoundEffects library) id, volume, speed, looped
	gateShut = { 9117915383, 1.3, 0.9 }, -- prison door, slid shut hard
	gateOpen = { 9117909316, 1.1, 0.85 },
	lever = { 9120098454, 1.2, 0.7 },
	wake = { 9116982942, 1.1, 0.85 }, -- a big floor motor spinning up, clunking into place
	motor = { 9113910249, 0.9, 0.72, true }, -- conveyor, clanky motor: the winch
	rumble = { 9125970489, 0.8, 0.8, true }, -- a constant low roar: the shaft going by
	chain = { 9113762317, 0.6, 0.8 },
	buzz = { 5638169483, 0.55, 0.8 }, -- an old AC buzzer: the verdict
	klaxon = { 5638169483, 0.9, 0.55 },
	arc = { 9114237487, 0.7, 1 },
	stop = { 9114206566, 1.1, 0.8 }, -- the cab slamming onto its catches
	crash = { 9114206219, 3, 0.6 },
	crash2 = { 9114205783, 3, 0.42 },
	hall = { 9114244977, 0.28, 0.6, true }, -- the room's own air
	good = { 9116163448, 0.5, 0.6 },
}
local GROANS = { 9114882891, 9120332419, 9120333752, 9126148927, 9116623943 }
local HITS = { 9114206219, 9114205783, 9114206566 }
--// END CONFIG --------------------------------------------------

local function now()
	return workspace:GetServerTimeNow()
end

local function play(l, key, speed)
	local d = SOUNDS[key]
	local s = make("Sound", { Name = key, SoundId = "rbxassetid://" .. d[1], Volume = d[2], PlaybackSpeed = speed or d[3], Looped = d[4] or false, RollOffMinDistance = 14, RollOffMaxDistance = 130 }, l.root)
	s:Play()
	if not d[4] then
		Debris:AddItem(s, 14)
	end
	return s
end
local function playOne(l, pool, volume, speed)
	local at = make("Attachment", { WorldPosition = (l.cab * CFrame.new(rng:NextNumber(-8, 8), rng:NextNumber(2, 14), rng:NextNumber(-8, 8))).Position }, workspace.Terrain)
	local s = make("Sound", { SoundId = "rbxassetid://" .. pool[rng:NextInteger(1, #pool)], Volume = volume, PlaybackSpeed = speed, RollOffMinDistance = 12, RollOffMaxDistance = 120 }, at)
	s:Play()
	Debris:AddItem(at, 8)
end

--// WHERE IT IS ---------------------------------------------------
-- how far it has climbed (studs, negative = fallen) and how fast, `t` seconds into a state
local function travel(state, t, deep)
	if state == "Ascending" then
		-- slow away, steady, slow in (a trapezoid that covers exactly CLIMB)
		local T, r = TIME.ascend, 3.2
		local v = CLIMB / (T - r)
		t = math.clamp(t, 0, T)
		if t < r then
			return v * t * t / (2 * r), v * t / r
		elseif t > T - r then
			local b = T - t
			return CLIMB - v * b * b / (2 * r), v * b / r
		end
		return v * (t - r / 2), v
	elseif state == "Descending" then
		-- the same, downwards, and slower to settle: it's a long way
		local T, r = TIME.deep, 4
		local v = DROP / (T - r)
		t = math.clamp(t, 0, T)
		if t < r then
			return -v * t * t / (2 * r), -v * t / r
		elseif t > T - r then
			local b = T - t
			return -DROP + v * b * b / (2 * r), -v * b / r
		end
		return -v * (t - r / 2), -v
	elseif state == "Open" and deep then
		return -DROP, 0
	elseif state == "Arrived" or state == "Returned" or state == "Home" or state == "Open" then
		return CLIMB, 0
	elseif state == "Falling" or state == "Crashed" then
		t = math.clamp(t, 0, TIME.descend)
		if t < FALL_JAM then
			-- it strains upwards, jerking, and stops
			local k = math.min(1, t / 1.3)
			return 2.2 * k * (2 - k) + (t < 1.6 and math.sin(t * 22) * 0.05 or 0), t < 1.3 and 2 or 0
		end
		local f = t - FALL_JAM
		return 2.2 - FALL_ACCEL * f * f / 2, -FALL_ACCEL * f
	end
	return 0, 0
end

local function openness(state, t)
	local function ease(k)
		k = math.clamp(k, 0, 1)
		return k * k * (3 - 2 * k)
	end
	local front = state == "Waiting" and 1 or (state == "Closing" and 1 - ease((t - 0.35) / 2) or 0)
	local rear = state == "Open" and ease((t - 0.2) / 2.2) or 0
	return front, rear
end

--// ONE LIFT --------------------------------------------------------
local lifts = {}

local function add(model)
	if lifts[model] then
		return
	end
	local root = model.PrimaryPart or model:WaitForChild("Root", 20)
	if not root then
		return
	end
	local l = { model = model, root = root, cab = root.CFrame * CFrame.Angles(0, math.pi, 0), gates = {}, turn = {}, side = {}, cover = {}, loops = {}, groanAt = 0, hitAt = 0 }
	local function rest(p)
		return root.CFrame:ToObjectSpace(p.CFrame)
	end
	for _, p in ipairs(model:GetChildren()) do
		local gate = p:GetAttribute("Gate")
		local kind = p.Name:match("^(%a+)__")
		if gate then
			table.insert(l.gates, { part = p, rest = l.cab:ToObjectSpace(p.CFrame), side = gate:sub(-1) == "L" and -1 or 1, front = gate:sub(1, 5) == "Front" })
		elseif kind == "Sheave" or kind == "Cog" or kind == "Lever" or kind == "Needle" or kind == "Weight" then
			l.turn[kind] = l.turn[kind] or {}
			table.insert(l.turn[kind], { part = p, rest = rest(p) })
		elseif kind == "Bulb" then
			l.bulb = p
			l.light = p:FindFirstChild("CabLight")
			l.lightBase = l.light and l.light.Brightness or 1
			l.bulbColor = p.Color
		elseif p.Name == "ShaftTile" then
			local off = l.cab:ToObjectSpace(p:GetPivot())
			table.insert(l.side, { tile = p, x = off.X, rot = off.Rotation })
		end
	end
	-- (in the kit's own frame, which is the cab's turned round: the centres things turn about)
	l.centre = { Sheave = Vector3.new(0, 23.5, 0), Cog = Vector3.new(5.6, 23.5, 0), Lever = Vector3.new(-6.3, 3.5, -5.4), Needle = Vector3.new(-6.3, 7, -5.8) }
	local tile = ReplicatedStorage:WaitForChild("StationKit"):WaitForChild("Tile")
	for _, z in ipairs({ 1, -1 }) do
		for _ = 1, 4 do
			local t = tile:Clone()
			table.insert(l.cover, { tile = t, z = z, rot = z == 1 and CFrame.new() or CFrame.Angles(0, math.pi, 0) })
		end
	end
	l.loops.hall = play(l, "hall")
	lifts[model] = l
	model.Destroying:Connect(function()
		for _, c in ipairs(l.cover) do
			c.tile:Destroy()
		end
		lifts[model] = nil
	end)
end

local shake, fovAdd, roll = 0, 0, 0 -- this frame's camera disturbance (the lift you're in)

local function loop(l, key, volume, speed)
	local s = l.loops[key]
	if not s then
		if volume <= 0.01 then
			return
		end
		s = play(l, key)
		l.loops[key] = s
	end
	s.Volume = volume
	s.PlaybackSpeed = speed
end

-- things that happen once, as a state begins (or `late`: this screen only just saw it)
local function enter(l, state, late)
	if late then
		return
	end
	if state == "Closing" then
		play(l, "gateShut")
		task.delay(1.7, play, l, "lever")
		task.delay(2, play, l, "wake")
	elseif state == "Verdict" then
		play(l, "buzz")
		for k = 1, 3 do
			task.delay(k * 0.9, play, l, "arc", rng:NextNumber(0.8, 1.2))
		end
		task.delay(TIME.verdict - 0.6, play, l, l.model:GetAttribute("Met") and "good" or "klaxon")
	elseif state == "Ascending" then
		play(l, "chain")
		play(l, "stop", 1.1)
		l.jolt = 0.8
	elseif state == "Arrived" then
		play(l, "stop")
		l.jolt = 1
	elseif state == "Falling" then
		play(l, "chain", 0.6)
		play(l, "stop", 1.2)
		l.jolt = 0.7
		task.delay(1.35, function() -- the winch jams
			playOne(l, HITS, 1.3, 0.8)
			l.jolt = 1.2
		end)
		task.delay(FALL_JAM, function() -- the cable goes
			playOne(l, HITS, 1.8, 1.3)
			play(l, "gateShut", 1.5)
			l.jolt = 2
		end)
	elseif state == "Descending" then
		play(l, "lever")
		play(l, "chain", 0.7)
		play(l, "stop", 0.9)
		l.jolt = 0.9
		task.delay(TIME.deep - 0.15, function() -- the bottom
			play(l, "stop", 0.7)
			l.jolt = 1.3
		end)
	elseif state == "Crashed" then
		play(l, "crash")
		play(l, "crash2")
		l.jolt = 4
	elseif state == "Open" then
		play(l, "lever")
		play(l, "gateOpen")
	end
end

local function inCab(l)
	local cam = workspace.CurrentCamera
	local p = l.cab:PointToObjectSpace(cam.CFrame.Position)
	return math.abs(p.X) < 9 and math.abs(p.Z) < 9 and p.Y > -3 and p.Y < 13
end

local function step(l, dt)
	local m = l.model
	local state = m:GetAttribute("State") or "Waiting"
	local t = now() - (m:GetAttribute("StateAt") or now())
	if state ~= l.state then
		local first = l.state == nil
		l.state = state
		enter(l, state, first and t > 1)
	end
	local deep = m:GetAttribute("Deep") == true
	local pos, vel = travel(state, t, deep)
	local near = (workspace.CurrentCamera.CFrame.Position - l.cab.Position).Magnitude < 140
	if not near then
		return
	end
	local speed = math.abs(vel)
	local mine = inCab(l)
	l.jolt = (l.jolt or 0) * math.exp(-dt * 4.5)

	-- gates
	local front, rear = openness(state, t)
	for _, g in ipairs(l.gates) do
		local k = g.front and front or rear
		local judder = (k > 0.02 and k < 0.98) and rng:NextNumber(-0.02, 0.02) or 0
		g.part.CFrame = l.cab * CFrame.new(g.side * GATE_SLIDE * k, judder, speed > 1 and rng:NextNumber(-1, 1) * math.min(0.05, speed * 0.0006) or 0) * g.rest
	end

	-- the machinery over the cab, the lever, the needle, the counterweight (all about the kit's X axis or facing you)
	local rc = l.root.CFrame
	local function spin(kind, turn)
		local c = l.centre[kind]
		for _, p in ipairs(l.turn[kind] or {}) do
			p.part.CFrame = rc * CFrame.new(c) * turn * CFrame.new(-c) * p.rest
		end
	end
	spin("Sheave", CFrame.Angles(pos / 2.3, 0, 0))
	spin("Cog", CFrame.Angles(-pos / 1.4, 0, 0))
	local pulled = state == "Waiting" and 0 or (state == "Closing" and math.clamp((t - 1.6) / 0.25, 0, 1) or (state == "Open" and 0 or 1))
	spin("Lever", CFrame.Angles(math.rad(-38 * pulled), 0, 0))
	local dial = state == "Waiting" and -100 or math.clamp(-100 + pos / CLIMB * 200, -118, 100)
	if state == "Verdict" then
		dial = -40 + math.noise(now() * 2.2, 3) * 150
	elseif state == "Falling" and t > FALL_JAM then
		dial = -118 + math.noise(now() * 9, 1) * 16
	end
	spin("Needle", CFrame.Angles(0, 0, math.rad(dial)))
	for _, p in ipairs(l.turn.Weight or {}) do
		p.part.CFrame = rc * CFrame.new(0, math.clamp(-pos * 0.06, -10, 5), 0) * p.rest
	end

	-- the shaft: the side walls always, the front and rear covers only once it is off its landing
	local wrapped = pos % TILE
	for i, s in ipairs(l.side) do
		s.tile:PivotTo(l.cab * CFrame.new(s.x, ((i - 1) % 4 - 1) * TILE - wrapped, 0) * s.rot)
	end
	local kMin = math.floor((pos - OPENING - TILE - 8) / TILE) + 1
	for i, c in ipairs(l.cover) do
		local k = kMin + (i - 1) % 4
		-- (wall k hangs above the first landing for k >= 0 and below it for k < 0; behind you the next landing's
		-- opening comes after CLIMB_TILES of them)
		local y = (k >= 0 and OPENING or -0.4) + k * TILE - pos
		local shown = math.abs(pos) > 0.05 and y < 24 and y > -TILE - 8 and not (c.z == -1 and pos > 0 and k >= CLIMB_TILES) and not (c.z == -1 and deep and k < -DEEP_TILES)
		if shown then
			c.tile:PivotTo(l.cab * CFrame.new(0, y, c.z * 9.6) * c.rot)
			if not c.tile.Parent then
				c.tile.Parent = workspace
			end
		elseif c.tile.Parent then
			c.tile.Parent = nil
		end
	end

	-- the lamp
	if l.light then
		local tt = now()
		local flick = math.noise(tt * 9, 7.3) > 0.28 and 0.25 or 1
		local b, color = flick * (0.85 + 0.15 * math.noise(tt * 3, 2)), l.bulbColor
		if state == "Verdict" then
			b *= math.noise(tt * 14, 1) > 0 and 1 or 0.1
		elseif state == "Falling" then
			local k = math.clamp(t / TIME.descend, 0, 1)
			b = math.noise(tt * (8 + 20 * k), 4) > (0.3 - k * 0.75) and 0.08 or 1 - k * 0.4
			if t > FALL_JAM + 1.4 then
				color = Color3.fromRGB(255, 36, 20)
				b = (math.sin(tt * 8) > 0 and 1 or 0.12) * (t > TIME.descend - 1.3 and 0 or 1)
			end
		elseif state == "Descending" or (state == "Open" and deep) then
			-- the current gives out the further down it goes
			local k = state == "Open" and 1 or math.clamp(t / (TIME.deep * 0.7), 0, 1)
			b *= (1 - 0.86 * k) * (math.noise(tt * (6 + 9 * k), 11) > 0.42 - 0.3 * k and 0.12 or 1)
		elseif state == "Crashed" then
			b = 0
		end
		l.light.Brightness = l.lightBase * b * (color ~= l.bulbColor and 2 or 1)
		l.light.Color = color
		l.bulb.Color = color:Lerp(Color3.fromRGB(30, 20, 14), 1 - math.clamp(b + 0.1, 0, 1))
		l.bulb.Material = b > 0.2 and Enum.Material.Neon or Enum.Material.SmoothPlastic
	end

	-- sound that follows the speed
	local up = state == "Ascending" or state == "Descending"
	loop(l, "motor", up and 0.35 + math.min(0.55, speed * 0.04) or (state == "Falling" and (t < 1.35 and 1 or 0) or 0), up and 0.55 + speed * 0.014 or 0.45 + 0.1 * math.sin(now() * 30))
	loop(l, "rumble", math.min(up and 0.6 or 2.6, speed * (up and 0.04 or 0.028)), up and 0.6 + speed * 0.012 or 0.5 + math.min(1.5, speed * 0.013))
	if l.loops.hall then
		l.loops.hall.Volume = SOUNDS.hall[2] * (speed > 1 and 0.2 or 1)
	end
	local falling = state == "Falling" and t > FALL_JAM
	if (speed > 2 or state == "Verdict") and now() > l.groanAt then
		l.groanAt = now() + (falling and rng:NextNumber(0.25, 0.7) or rng:NextNumber(1.4, 3.4))
		playOne(l, GROANS, falling and 1.5 or 0.7, rng:NextNumber(0.55, 0.9) * (falling and 1.25 or 1))
	end
	if falling and now() > l.hitAt then
		l.hitAt = now() + math.max(0.22, 1.5 - speed * 0.011)
		playOne(l, HITS, 1.1 + speed * 0.006, rng:NextNumber(0.8, 1.2))
		l.jolt = math.max(l.jolt, 0.7 + speed * 0.009)
	end
	if falling and (not l.klaxonAt or now() > l.klaxonAt) and t > FALL_JAM + 1.2 and t < TIME.descend - 1 then
		l.klaxonAt = now() + 1.25
		play(l, "klaxon")
	end

	if mine then
		shake = math.max(shake, l.jolt * 0.02 + (up and speed * 0.00022 or math.min(0.03, speed * 0.00026)))
		if falling then
			fovAdd = math.min(16, speed * 0.15)
			roll = math.sin(now() * 1.9) * math.min(0.05, speed * 0.0005)
		end
	end
end

-- the camera: last frame's shake comes off before the camera scripts run, this frame's goes on after them all
local lastShake, lastFov = nil, 0
RunService:BindToRenderStep("LiftPre", Enum.RenderPriority.Camera.Value - 5, function()
	local cam = workspace.CurrentCamera
	if lastShake then
		cam.CFrame *= lastShake:Inverse()
		lastShake = nil
	end
	if lastFov ~= 0 then
		cam.FieldOfView -= lastFov
		lastFov = 0
	end
end)
RunService:BindToRenderStep("Lift", Enum.RenderPriority.Last.Value, function(dt)
	shake, fovAdd, roll = 0, 0, 0
	for _, l in pairs(lifts) do
		step(l, dt)
	end
	if shake > 0.0005 then
		local cam = workspace.CurrentCamera
		local t = now() * 17
		lastShake = CFrame.new(math.noise(t, 1) * shake * 4, math.noise(t, 2) * shake * 6, 0) * CFrame.Angles(math.noise(t, 3) * shake, math.noise(t, 4) * shake, math.noise(t, 5) * shake * 1.3 + roll)
		cam.CFrame *= lastShake
		if fovAdd > 0 then
			cam.FieldOfView += fovAdd
			lastFov = fovAdd
		end
	end
end)

--// THE SIGN --------------------------------------------------------
local gui = make("ScreenGui", { Name = "LiftSign", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 12, Enabled = false }, player:WaitForChild("PlayerGui"))
local box = make("Frame", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 64), Size = UDim2.fromOffset(440, 74), BackgroundColor3 = C.black, BackgroundTransparency = 0.3, BorderSizePixel = 0 }, gui)
HorrorUI.autoScale(box, 1080, 0.65, 1.3)
HorrorUI.stroke(box, C.charcoal, 1)
HorrorUI.texture(box, "scratches", 0.6)
local head = HorrorUI.label(box, "", F.title, 24, C.text, { Position = UDim2.fromOffset(0, 6), Size = UDim2.new(1, 0, 0, 28), TextXAlignment = Enum.TextXAlignment.Center })
local line = HorrorUI.label(box, "", F.tech, 11, C.muted, { Position = UDim2.fromOffset(10, 34), Size = UDim2.new(1, -20, 0, 14), TextXAlignment = Enum.TextXAlignment.Center, TextTruncate = Enum.TextTruncate.AtEnd })
local bar = make("Frame", { Position = UDim2.new(0, 14, 1, -16), Size = UDim2.new(1, -28, 0, 5), BackgroundColor3 = Color3.fromRGB(20, 8, 8), BorderSizePixel = 0 }, box)
local fill = make("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = C.blood, BorderSizePixel = 0 }, bar)

local function money(n)
	return "£" .. tostring(math.floor(n or 0)):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
end

task.spawn(function()
	while true do
		task.wait(0.2)
		local l
		if player:GetAttribute("Biome") == "Extraction" and UIState.gameplay() then
			local hrp = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			for _, x in pairs(lifts) do
				if hrp and (x.cab.Position - hrp.Position).Magnitude < 90 and x.model:GetAttribute("State") == "Waiting" then
					l = x
				end
			end
		end
		gui.Enabled = l ~= nil
		if l then
			local m = l.model
			local crew, aboard = m:GetAttribute("Crew") or 1, m:GetAttribute("Aboard") or 0
			local boardAt = m:GetAttribute("BoardAt")
			local haul, target = ReplicatedStorage:GetAttribute("QuotaHaul") or 0, ReplicatedStorage:GetAttribute("QuotaTarget") or 1
			local quota = ("TEAM QUOTA  %s / %s"):format(money(haul), money(target))
			if boardAt then
				head.Text = ("GATES CLOSING IN %d"):format(math.max(0, math.ceil(boardAt - now())))
				head.TextColor3 = C.bloodBright
				line.Text = haul >= target and quota .. "  -  MET" or quota .. "  -  NOT MET: STEP OUT AND SELL"
			else
				head.Text = ("ALL HANDS ABOARD  %d / %d"):format(aboard, crew)
				head.TextColor3 = C.text
				local missing = m:GetAttribute("Missing") or ""
				line.Text = quota .. ((aboard > 0 and missing ~= "") and ("  -  WAITING FOR " .. string.upper(missing)) or "")
			end
			line.TextColor3 = haul >= target and C.text or C.bloodBright
			fill.Size = UDim2.fromScale(math.clamp(haul / math.max(1, target), 0, 1), 1)
			fill.BackgroundColor3 = haul >= target and C.text or C.blood
		end
	end
end)

--// START ---------------------------------------------------------
CollectionService:GetInstanceAddedSignal("ExtractionLift"):Connect(add)
for _, m in ipairs(CollectionService:GetTagged("ExtractionLift")) do
	task.spawn(add, m)
end
