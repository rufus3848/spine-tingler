--[[
	SPINETINGLER - Death jumpscare
	------------------------------------------------------------
	SETUP:
	Put this in a LocalScript inside StarterPlayer > StarterPlayerScripts
	(replace the old death screen script completely).

	WHAT HAPPENS WHEN YOU DIE NEXT TO THE BRUTE:
	1. A single black frame of silence. Then it is in your face: the camera
	   slams to a couple of studs from its teeth and keeps pushing in while the
	   view narrows (a "dolly zoom", the world seems to stretch away behind it).
	   The picture shakes, loses its colour, pulses red, and single-frame
	   flashes cut in like the image is failing.
	2. It stops screaming, tilts its head and draws its arm back...
	3. ...and punches you. The scream cuts dead, the screen cracks from the
	   impact point, flashes white then red, blurs, and the camera is knocked
	   sideways onto the floor, looking up at it standing over you.
	4. Slow fade to black, the death text, then the spectate view fades in
	   (SpinetinglerSpectate). Set HAND_OFF_TO_SPECTATE = false to wait for a
	   respawn instead.

	THE STAGED SCARE (bruteScare, tune it in SCARE below; about 6.3 s):
	It is played on a LOCAL copy of the brute (ReplicatedStorage.BrutePuppet, posed straight from the
	Blender clips by BruteClips), so the real brute is hidden on your screen and keeps hunting the
	others while yours plays out. It plays whenever the brute is near you as you go down, OR it hit
	you (BruteHit) within the last BRUTE_KILL_WINDOW seconds: so it can't be skipped, not even when
	a Fright has you pinned to the floor (FrightClient lets go of the camera: player "DeathScare").
	1. Black. Two tiny eyes far away in the dark: they blink, come closer, cock to one side, go out.
	2. Silence. Then it is in your face screaming: head thrown back, jaw unhinged, twitching in
	   stop-motion while the picture fails (drained colour, red pulse, single-frame flashes).
	3. It goes quiet, rears back and hits you: white flash, the screen cracks from the impact,
	   and you are knocked onto the floor, looking up at it while your heartbeat slows.
	4. It stoops down over you until its face fills the view, then cut to black.
	Without BrutePuppet (or if staging it fails) the old scare plays on the real brute instead.

	If you die to something else (a fall, etc.) there is no brute to show,
	so you just get a red flash and the black death text.

	GOING DOWN (SpinetinglerRevive): when you're "killed" but your team can still revive you,
	the scare plays then, and afterwards your view comes back so you can crawl. Only if you
	actually die (the time runs out, or nobody is left standing) do you get the black death
	text and spectating, without the scare a second time.
]]

local RunService = game:GetService("RunService")
if not RunService:IsClient() then
	warn("[DeathScreen] This must be a LocalScript in StarterPlayerScripts.")
	return
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")

local player = Players.LocalPlayer

--// CONFIG ------------------------------------------------------
local JUMPSCARE_SOUND = "rbxassetid://85438846694496" -- your scream (leave "" for none)
local SOUND_VOLUME = 6 -- 0-10

local DEATH_TEXT = "IT FOUND YOU"
local FIND_RANGE = 45 -- the brute must be this close when you die

local FACE_DISTANCE = 2.6 -- studs from its face when the camera lands
local SCREAM_TIME = 1.5 -- seconds it screams in your face
local WINDUP_TIME = 0.45 -- seconds it draws its arm back
local KNOCK_TIME = 0.45 -- seconds the punch takes to throw you to the floor
local FLOOR_TIME = 1.6 -- seconds lying there, looking up at it, before the fade

-- The brute's hit counts as the kill for this many seconds, even if it isn't next to you any more
-- (knocked away, or a Fright has you): the jumpscare still plays.
local BRUTE_KILL_WINDOW = 3

-- The staged scare (seconds unless said otherwise)
local SCARE = {
	dark = 1.25, -- the eyes in the dark
	hush = 0.2, -- silence before it is in your face
	scream = 1.7, -- screaming in your face
	wind = 0.42, -- it rears back (the scream cuts dead)
	knock = 0.5, -- the blow throws you onto the floor
	floor = 2.1, -- on your back, looking up as it stoops over you
	faceFar = 5.2, -- studs from its eyes to your eyes when it appears (its eyes are ~1.9 studs apart)...
	faceNear = 3.3, -- ...pushing in to this while it screams (its jaw juts ~0.7 studs past its eyes)
	aimDrop = 0.9, -- the view aims this far below its eyes, so the eyes and the open mouth share the frame
	fovFar = 88, -- the view narrows from this to fovNear while it screams (dolly zoom)
	fovNear = 50,
	twitchMin = 0.06, -- stop-motion: each held head pose lasts this long...
	twitchMax = 0.16, -- ...to this
	jawOpen = 0.35, -- extra jaw opening while it screams (radians)
	heartbeat = "rbxassetid://87137334865541", -- (SpinetinglerBruteSounds' heartbeat: one lub-dub)
	breath = "rbxassetid://76863516153951", -- (BruteAI's breathing)
	sting = "rbxassetid://134660032285228", -- (the stare sting, as it rears back)
}

-- true = after the jumpscare, hand over to SpinetinglerSpectate (no respawning).
-- false = old behaviour: wait for the player to respawn.
local HAND_OFF_TO_SPECTATE = true
local BLACK_HOLD = 2 -- seconds the death text stays on black before the spectate view fades in
--// END CONFIG --------------------------------------------------

local playerGui = player:WaitForChild("PlayerGui")

local old = playerGui:FindFirstChild("HorrorDeathScreen")
if old then
	old:Destroy()
end

local gui = Instance.new("ScreenGui")
gui.Name = "HorrorDeathScreen"
gui.IgnoreGuiInset = true
gui.ResetOnSpawn = false
gui.DisplayOrder = 1000
gui.Parent = playerGui

local overlay = Instance.new("Frame")
overlay.Name = "Overlay"
overlay.Size = UDim2.fromScale(1, 1)
overlay.BackgroundColor3 = Color3.new(0, 0, 0)
overlay.BackgroundTransparency = 1
overlay.BorderSizePixel = 0
overlay.ZIndex = 4
overlay.Parent = gui

local tint = Instance.new("Frame") -- red pulse / blood wash
tint.Name = "Tint"
tint.Size = UDim2.fromScale(1, 1)
tint.BackgroundColor3 = Color3.fromRGB(120, 0, 0)
tint.BackgroundTransparency = 1
tint.BorderSizePixel = 0
tint.ZIndex = 2
tint.Parent = gui

local cracks = Instance.new("Frame")
cracks.Name = "Cracks"
cracks.Size = UDim2.fromScale(1, 1)
cracks.BackgroundTransparency = 1
cracks.ZIndex = 3
cracks.Parent = gui

-- the death text: big condensed red letters, a darker red double image, a thin red line and a
-- small technical line under it (the look comes from ReplicatedStorage > HorrorUI)
local HorrorUI = require(game:GetService("ReplicatedStorage"):WaitForChild("HorrorUI"))
local UIState = require(game:GetService("ReplicatedStorage"):WaitForChild("UIState"))
local deathText = Instance.new("TextLabel")
deathText.AnchorPoint = Vector2.new(0.5, 0.5)
deathText.Position = UDim2.fromScale(0.5, 0.48)
deathText.Size = UDim2.fromScale(0.8, 0.14)
deathText.BackgroundTransparency = 1
deathText.Text = DEATH_TEXT
deathText.TextColor3 = HorrorUI.Colors.bloodBright
deathText.TextScaled = true
deathText.FontFace = HorrorUI.Fonts.title
deathText.TextTransparency = 1
deathText.ZIndex = 5
deathText.Parent = gui
local deathGhost = deathText:Clone()
deathGhost.TextColor3 = HorrorUI.Colors.crimson
deathGhost.Position = UDim2.new(0.5, 5, 0.48, 3)
deathGhost.ZIndex = 4
deathGhost.Parent = gui
local deathRule = HorrorUI.rule(gui, {
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.fromScale(0.5, 0.56),
	Size = UDim2.new(0.3, 0, 0, 1),
	BackgroundTransparency = 1,
	ZIndex = 5,
})
deathRule:FindFirstChildOfClass("UIGradient").Transparency = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 1),
	NumberSequenceKeypoint.new(0.5, 0),
	NumberSequenceKeypoint.new(1, 1),
})
local deathSub = HorrorUI.label(gui, "VITAL SIGNS LOST", HorrorUI.Fonts.tech, 14, HorrorUI.Colors.muted, {
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.fromScale(0.5, 0.575),
	Size = UDim2.fromScale(0.6, 0.03),
	TextXAlignment = Enum.TextXAlignment.Center,
	TextTransparency = 1,
	ZIndex = 5,
})
-- (the double image, the line and the small text follow the big text's fade)
deathText:GetPropertyChangedSignal("TextTransparency"):Connect(function()
	local a = deathText.TextTransparency
	deathGhost.TextTransparency = 1 - (1 - a) * 0.6
	deathRule.BackgroundTransparency = a
	deathSub.TextTransparency = a
end)

local sound
if JUMPSCARE_SOUND ~= "" then
	sound = Instance.new("Sound")
	sound.Name = "JumpscareSound"
	sound.SoundId = JUMPSCARE_SOUND
	sound.Volume = SOUND_VOLUME
	sound.Parent = gui
end

local rng = Random.new()
local active = false

local function findBrute(char)
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not hrp then
		return nil
	end
	local best, bestDist = nil, FIND_RANGE
	for _, model in ipairs(CollectionService:GetTagged("Brute")) do
		local skull = model:FindFirstChild("Head") or model:FindFirstChild("BruteSkull") -- (the mesh rig's is Head)
		if skull and model.Parent then
			local d = (skull.Position - hrp.Position).Magnitude
			if d < bestDist then
				best, bestDist = model, d
			end
		end
	end
	return best
end

-- sounds from SpinetinglerSFX (the barricade crash and axe chop make a sickening hit)
local function sfx(kind)
	local s = player:FindFirstChild("PlayerScripts") and player.PlayerScripts:FindFirstChild("SpinetinglerSFX")
	local ev = s and s:FindFirstChild("Play")
	if ev then
		ev:Fire(kind)
	end
end

local function waitForRespawn()
	local done = false
	local conn = player.CharacterAdded:Connect(function()
		done = true
	end)
	local waited = 0
	while not done and waited < 10 do
		waited += task.wait(0.1)
	end
	conn:Disconnect()
	task.wait(0.6)
end

local function endScare(cam)
	cam.CameraType = Enum.CameraType.Custom
	cam.FieldOfView = 75
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum then
		cam.CameraSubject = hum
	end
	TweenService:Create(overlay, TweenInfo.new(1.4), { BackgroundTransparency = 1 }):Play()
	TweenService:Create(deathText, TweenInfo.new(0.8), { TextTransparency = 1 }):Play()
	task.wait(1.5)
end

--// THE STAGED BRUTE SCARE ---------------------------------------------
-- (see the top of this script; tune it in SCARE)
local BruteClips = require(ReplicatedStorage:WaitForChild("BruteClips"))
local Debris = game:GetService("Debris")
local UP = Vector3.new(0, 1, 0)

-- when the brute last hit YOU (BruteAI fires BruteHit at the one it hit)
local lastBruteHit = -math.huge
task.spawn(function()
	local hitRemote = ReplicatedStorage:WaitForChild("BruteHit", 60)
	if hitRemote then
		hitRemote.OnClientEvent:Connect(function()
			lastBruteHit = os.clock()
		end)
	end
end)

local function smoother(x)
	x = math.clamp(x, 0, 1)
	return x * x * x * (x * (x * 6 - 15) + 10)
end
local function outCubic(x)
	x = math.clamp(x, 0, 1)
	return 1 - (1 - x) ^ 3
end
local function shake(e, amp, speed)
	local n = e * speed
	return CFrame.Angles(math.noise(n, 1.3) * amp, math.noise(n, 7.1) * amp, math.noise(n, 3.7) * amp * 1.6)
end
local function oneShot(id, volume, speed, parent)
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = volume
	s.PlaybackSpeed = speed or 1
	s.Parent = parent or gui
	s:Play()
	Debris:AddItem(s, 10)
	return s
end
local function flat(v)
	v = Vector3.new(v.X, 0, v.Z)
	return v.Magnitude > 0.05 and v.Unit or nil
end

-- the screen cracks from `at` (pixels): jagged branches of thin lines, a few rings round the impact
local function drawCracks(at)
	cracks:ClearAllChildren()
	local size = gui.AbsoluteSize
	local reach = math.max(size.X, size.Y) * 0.55
	local function seg(a, b, w, tr)
		local d = b - a
		local f = Instance.new("Frame")
		f.AnchorPoint = Vector2.new(0.5, 0.5)
		f.Position = UDim2.fromOffset((a.X + b.X) / 2, (a.Y + b.Y) / 2)
		f.Size = UDim2.fromOffset(d.Magnitude + 1, w)
		f.Rotation = math.deg(math.atan2(d.Y, d.X))
		f.BackgroundColor3 = Color3.fromRGB(235, 235, 240)
		f.BackgroundTransparency = tr
		f.BorderSizePixel = 0
		f.ZIndex = 3
		f.Parent = cracks
	end
	local branches = rng:NextInteger(9, 13)
	for i = 1, branches do
		local ang = (i / branches) * math.pi * 2 + rng:NextNumber(-0.25, 0.25)
		local p = at
		local len = reach * rng:NextNumber(0.35, 1)
		local steps = rng:NextInteger(4, 7)
		for s = 1, steps do
			ang += rng:NextNumber(-0.45, 0.45)
			local q = p + Vector2.new(math.cos(ang), math.sin(ang)) * (len / steps) * rng:NextNumber(0.7, 1.3)
			seg(p, q, math.max(1, 3 - s * 0.4), 0.05 + s * 0.08)
			-- a short side crack now and then
			if rng:NextNumber() < 0.35 then
				local a2 = ang + rng:NextNumber(0.6, 1.2) * (rng:NextNumber() < 0.5 and -1 or 1)
				seg(q, q + Vector2.new(math.cos(a2), math.sin(a2)) * rng:NextNumber(15, 60), 1, 0.35)
			end
			p = q
		end
	end
	-- rings round the impact point
	for r = 1, 2 do
		local radius = 18 + r * 22 + rng:NextNumber(-6, 6)
		local n = 9 + r * 3
		local prev
		for j = 0, n do
			local a = (j / n) * math.pi * 2
			local q = at + Vector2.new(math.cos(a), math.sin(a)) * radius * rng:NextNumber(0.85, 1.15)
			if prev then
				seg(prev, q, 1, 0.3 + r * 0.15)
			end
			prev = q
		end
	end
end

local function buildPuppet()
	local src = ReplicatedStorage:FindFirstChild("BrutePuppet")
	if not src then
		return nil
	end
	local model = src:Clone()
	model.Name = "BruteScarePuppet"
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("BasePart") then
			d.Anchored = d.Name == "HumanoidRootPart" -- (the AnimationConstraints carry the rest)
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
		elseif d:IsA("BaseScript") or d:IsA("Sound") then
			d:Destroy()
		end
	end
	local hum = model:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	end
	local root = model:FindFirstChild("HumanoidRootPart")
	local head = model:FindFirstChild("Head") or model:FindFirstChild("BruteSkull")
	if not (root and head) then
		model:Destroy()
		return nil
	end
	model.PrimaryPart = root
	return model, root, head
end

-- hides a model on this screen only (restored by `restore`)
local function hideLocally(model, hidden)
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("BasePart") and hidden[d] == nil then
			hidden[d] = d.LocalTransparencyModifier
			d.LocalTransparencyModifier = 1
		elseif d:IsA("Light") and hidden[d] == nil then
			hidden[d] = d.Enabled
			d.Enabled = false
		end
	end
end
local function restore(hidden)
	for d, v in pairs(hidden) do
		if d.Parent then
			if d:IsA("Light") then
				d.Enabled = v
			else
				d.LocalTransparencyModifier = v
			end
		end
	end
end

-- self-check: every stage has a length, and the faces come in the right order
do
	for _, k in ipairs({ "dark", "hush", "scream", "wind", "knock", "floor" }) do
		assert(type(SCARE[k]) == "number" and SCARE[k] > 0, "SCARE." .. k .. " must be > 0")
	end
	assert(SCARE.faceNear < SCARE.faceFar and SCARE.fovNear < SCARE.fovFar, "SCARE: it must push IN")
	assert(SCARE.wind > 0.07, "SCARE.wind must be longer than the fist's lead-in")
end

local function bruteScare(char, cam, brute)
	local model, root, head = buildPuppet()
	if not model then
		return false
	end
	local p = BruteClips.puppet(model)
	local eyeL, eyeR = head:FindFirstChild("EyeL"), head:FindFirstChild("EyeR")
	local function facePoint()
		if eyeL and eyeR and eyeL:IsA("Attachment") and eyeR:IsA("Attachment") then
			return (eyeL.WorldPosition + eyeR.WorldPosition) / 2
		end
		return head.Position
	end
	local eyeColor = Color3.fromRGB(255, 236, 214)
	local glow = head:FindFirstChild("EyeLGlow")
	if glow and glow:IsA("BasePart") then
		eyeColor = glow.Color
	end
	local eyeGap = (eyeL and eyeR) and (eyeL.WorldPosition - eyeR.WorldPosition).Magnitude or 0.9

	-- where to stage it: at your spot, at standing eye height (even if a Fright has you on the floor)
	local hidden = {}
	local exclude = { char, model }
	for _, m in ipairs(CollectionService:GetTagged("Brute")) do
		table.insert(exclude, m)
	end
	for _, m in ipairs(CollectionService:GetTagged("Fright")) do
		table.insert(exclude, m)
	end
	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.FilterDescendantsInstances = exclude
	local hrp = char:FindFirstChild("HumanoidRootPart")
	local base = hrp and hrp.Position or cam.CFrame.Position
	local down = workspace:Raycast(base + UP * 2, Vector3.new(0, -16, 0), rayParams)
	local floorY = down and down.Position.Y or base.Y - 3
	local eye = Vector3.new(base.X, floorY + 4.6, base.Z)
	local ceiling = workspace:Raycast(Vector3.new(eye.X, floorY + 0.5, eye.Z), UP * 6, rayParams)
	if ceiling then
		eye = Vector3.new(eye.X, math.max(floorY + 2, ceiling.Position.Y - 0.9), eye.Z)
	end
	-- facing the way the brute was (or your view), turned to whichever way has room for its head
	local want = (brute and flat(brute:GetPivot().Position - eye)) or flat(cam.CFrame.LookVector) or Vector3.new(0, 0, -1)
	local dir, bestRoom = want, -1
	for _, cand in ipairs({ want, -want, want:Cross(UP), -want:Cross(UP) }) do
		local hit = workspace:Raycast(eye, cand * 6, rayParams)
		local room = hit and (hit.Position - eye).Magnitude or 6
		if room > bestRoom + 0.5 then
			dir, bestRoom = cand, room
		end
	end
	local right = dir:Cross(UP)
	local facing = CFrame.lookAt(Vector3.zero, -dir) -- the puppet looks back at you

	-- nobody else on this screen while it plays: the real brute (still hunting the others), any
	-- Fright, and your own body
	for _, m in ipairs(CollectionService:GetTagged("Brute")) do
		hideLocally(m, hidden)
	end
	for _, m in ipairs(CollectionService:GetTagged("Fright")) do
		hideLocally(m, hidden)
	end
	hideLocally(char, hidden)

	-- pose it once off-screen, then bring it in (behind the black)
	local rootPos = eye + dir * SCARE.faceFar - facing:VectorToWorldSpace(root.CFrame:PointToObjectSpace(facePoint()))
	root.CFrame = facing + rootPos
	model.Parent = workspace

	cam.CameraType = Enum.CameraType.Scriptable
	cam.CFrame = CFrame.lookAt(eye, eye + dir)
	overlay.BackgroundColor3 = Color3.new(0, 0, 0)
	overlay.BackgroundTransparency = 0

	local grade = Instance.new("ColorCorrectionEffect")
	grade.Name = "ScareGrade"
	grade.Parent = Lighting
	local blur = Instance.new("BlurEffect")
	blur.Name = "ScareBlur"
	blur.Size = 0
	blur.Parent = Lighting
	-- a cold light low by your face (lighting it from below), and a red rim light behind its head
	local lamp = Instance.new("Part")
	lamp.Name = "JumpscareLight"
	lamp.Size = Vector3.new(0.2, 0.2, 0.2)
	lamp.Transparency = 1
	lamp.Anchored = true
	lamp.CanCollide = false
	lamp.CanQuery = false
	lamp.CanTouch = false
	lamp.Parent = workspace
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(205, 218, 255)
	light.Range = 16
	light.Brightness = 0
	light.Shadows = true
	light.Parent = lamp
	local rimPart = lamp:Clone()
	rimPart.Name = "JumpscareRim"
	rimPart:ClearAllChildren()
	rimPart.Parent = workspace
	local back = Instance.new("PointLight")
	back.Color = Color3.fromRGB(255, 40, 30)
	back.Range = 11
	back.Brightness = 0
	back.Shadows = true
	back.Parent = rimPart
	-- the game's bloom turns its tiny neon eyes into huge blobs this close: turned down while it plays
	local bloom = Lighting:FindFirstChildOfClass("BloomEffect")
	local bloomWas = bloom and bloom.Intensity
	if bloom then
		bloom.Intensity = bloomWas * 0.2
	end
	-- the gameplay HUD steps aside (UIState), and comes back afterwards if nothing else changed it
	local uiWas = UIState and UIState.get and UIState.get()
	if UIState and UIState.set then
		pcall(UIState.set, "Cutscene")
	end

	-- the eyes in the dark (a ViewportFrame over the black: nothing else in it)
	local vp = Instance.new("ViewportFrame")
	vp.Size = UDim2.fromScale(1, 1)
	vp.BackgroundTransparency = 1
	vp.Ambient = Color3.new(0, 0, 0)
	vp.LightColor = Color3.new(0, 0, 0)
	vp.ZIndex = 6
	vp.Parent = gui
	local vpCam = Instance.new("Camera")
	vpCam.FieldOfView = 40
	vpCam.CFrame = CFrame.new()
	vpCam.Parent = vp
	vp.CurrentCamera = vpCam
	local eyes = {}
	for i = 1, 2 do
		local core = Instance.new("Part")
		core.Shape = Enum.PartType.Ball
		core.Material = Enum.Material.Neon
		core.Color = eyeColor
		core.Size = Vector3.new(0.16, 0.16, 0.16)
		core.Parent = vp
		local halo = Instance.new("Part")
		halo.Shape = Enum.PartType.Ball
		halo.Material = Enum.Material.Neon
		halo.Color = eyeColor
		halo.Transparency = 0.86
		halo.Size = Vector3.new(0.42, 0.42, 0.42)
		halo.Parent = vp
		eyes[i] = { core = core, halo = halo, side = i == 1 and -1 or 1 }
	end

	local T1 = SCARE.dark
	local T2 = T1 + SCARE.hush
	local T3 = T2 + SCARE.scream
	local T4 = T3 + SCARE.wind
	local T5 = T4 + SCARE.knock
	local T6 = T5 + SCARE.floor
	local IMPACT_LEAD = 0.07 -- the fist starts moving this long before it lands

	local scream, breath
	local struck, floorReady = false, false
	local landAt, floorCF, impactCF
	local standDist, ceilingDrop = 4.4, 0
	local side = rng:NextNumber() < 0.5 and -1 or 1
	local camLook = eye + dir * SCARE.faceFar - UP * SCARE.aimDrop
	local twistCF, nextTwist = CFrame.identity, 0
	local nextFlash = 0
	local strikeW, windW = 0, 0
	local beats = { 0.15, 0.85 } -- heartbeats in the dark
	local nextBeat = 1
	local floorBeat = 0
	local heldPose = nil -- a pose skipped this frame (stop-motion: some frames the puppet just doesn't move)
	local t0 = os.clock()
	local finished = false

	local function finish()
		if finished then
			return
		end
		finished = true
		RunService:UnbindFromRenderStep("BruteScare")
		if scream then
			scream:Stop()
		end
		if breath then
			breath:Stop()
		end
		model:Destroy()
		vp:Destroy()
		lamp:Destroy()
		rimPart:Destroy()
		if bloom and bloom.Parent then
			bloom.Intensity = bloomWas
		end
		if uiWas and UIState.get() == "Cutscene" then
			pcall(UIState.set, uiWas)
		end
		grade:Destroy()
		blur:Destroy()
		cracks:ClearAllChildren()
		tint.BackgroundTransparency = 1
		restore(hidden)
	end

	local function step(dt)
		dt = math.min(dt, 0.05)
		local e = os.clock() - t0
		if e >= T6 or not model.Parent then
			overlay.BackgroundColor3 = Color3.new(0, 0, 0)
			overlay.BackgroundTransparency = 0 -- hard cut to black
			finish()
			return
		end
		cam.CameraType = Enum.CameraType.Scriptable -- (nothing else gets the camera back mid-scare)

		-- heartbeats
		if nextBeat <= #beats and e >= beats[nextBeat] then
			oneShot(SCARE.heartbeat, 2.5, 1)
			nextBeat += 1
		end

		local pose, neck, jaw, desiredFace, followRate
		local camCF
		if e < T2 then
			------------------------------------------------ 1. the eyes in the dark, then silence
			local open = 0
			local dist, tilt, drift = 55, 0, Vector3.zero
			if e < T1 then
				open = math.clamp((e - 0.12) / 0.06, 0, 1)
				if e > 0.45 and e < 0.54 then
					open = math.abs(e - 0.495) / 0.045 -- a blink
				end
				if e > 0.98 and e < 1.06 then
					open = math.abs(e - 1.02) / 0.04 -- another, quicker
				end
				if e > 1.12 then
					open = math.max(0, 1 - (e - 1.12) / 0.07) -- and they go out
				end
				local a = smoother((e - 0.55) / 0.3) -- the first step closer...
				local b = smoother((e - 0.86) / 0.18) -- ...and the second
				dist = 55 - 31 * a - 10 * b
				tilt = math.rad(24) * smoother((e - 0.82) / 0.14) -- its head cocks over
				drift = Vector3.new(math.noise(e * 0.7, 2) * 0.4, math.noise(e * 0.7, 9) * 0.25, 0)
			end
			for _, ey in ipairs(eyes) do
				local offset = CFrame.Angles(0, 0, tilt) * Vector3.new(ey.side * eyeGap / 2, 0, 0)
				local at = CFrame.new(Vector3.new(0, 0, -dist) + drift + offset)
				ey.core.CFrame = at
				ey.halo.CFrame = at
				ey.core.Size = Vector3.new(0.16, 0.16 * math.max(open, 0.001), 0.16)
				ey.halo.Size = Vector3.new(0.42, 0.42 * math.max(open, 0.001), 0.42)
				ey.core.Transparency = open > 0.02 and 0 or 1
				ey.halo.Transparency = open > 0.02 and 0.86 or 1
			end
			-- behind the black: it is already in its scream pose, settling into place
			pose = { { "Scare", 0, 1 } }
			neck = CFrame.Angles(0.6, 0, 0)
			jaw = SCARE.jawOpen
			desiredFace = eye + dir * SCARE.faceFar
			followRate = 30
			camCF = CFrame.lookAt(eye, eye + dir)
		elseif e < T3 then
			------------------------------------------------ 2. screaming in your face
			local tt = e - T2
			local k = tt / SCARE.scream
			if not scream then
				vp.Visible = false
				overlay.BackgroundTransparency = 1
				if sound then
					scream = sound
					scream.TimePosition = 0
					scream.Volume = SOUND_VOLUME
					scream:Play()
				end
				light.Brightness = 4.5
				back.Brightness = 2.5
			end
			-- head thrown back as it appears, then it lunges forward into you
			local pitch = 0.6 - 0.68 * smoother((tt - 0.28) / 0.14)
			-- stop-motion: the head jumps between held, broken angles (only once it has lunged)
			if tt > 0.45 and tt >= nextTwist then
				nextTwist = tt + rng:NextNumber(SCARE.twitchMin, SCARE.twitchMax)
				twistCF = CFrame.Angles(rng:NextNumber(-0.18, 0.18), rng:NextNumber(-0.3, 0.3), rng:NextNumber(-0.55, 0.55))
				if rng:NextNumber() < 0.3 then
					grade.Brightness = rng:NextNumber() < 0.5 and 0.55 or -0.55 -- a failing frame
				end
			end
			pose = { { "Scare", tt, 1 } }
			neck = CFrame.Angles(pitch, 0, 0) * twistCF
			jaw = SCARE.jawOpen * smoother(tt / 0.15) * (0.85 + 0.15 * math.sin(tt * 40))
			desiredFace = eye + dir * (SCARE.faceFar + (SCARE.faceNear - SCARE.faceFar) * outCubic(k))
			followRate = 5 -- slow, so the head's own jerks still read
			local amp = 0.04 + 0.13 * math.exp(-tt * 3)
			camCF = CFrame.lookAt(eye, camLook) * shake(e, amp, 22)
			cam.FieldOfView = SCARE.fovFar - (SCARE.fovFar - SCARE.fovNear) * (1 - (1 - k) ^ 2)
			-- the failing picture: drained colour, hard contrast, a red pulse
			local pulse = (math.sin(tt * 18) + 1) / 2
			grade.Saturation = -0.75
			grade.Contrast = 0.45 + 0.25 * pulse
			grade.TintColor = Color3.fromRGB(255, 205 - 50 * pulse, 205 - 50 * pulse)
			grade.Brightness *= 0.55
			tint.BackgroundTransparency = 0.86 - 0.12 * pulse
			if tt >= nextFlash then
				nextFlash = tt + rng:NextNumber(0.2, 0.45)
				overlay.BackgroundColor3 = Color3.new(0, 0, 0)
				overlay.BackgroundTransparency = 0 -- a single black frame
			else
				overlay.BackgroundTransparency = 1
			end
			-- now and then a frame where it simply doesn't move
			if rng:NextNumber() < 0.08 then
				heldPose = true
			end
		elseif e < T4 then
			------------------------------------------------ 3. silence: it rears back
			local tt = e - T3
			local k = tt / SCARE.wind
			if scream and scream.IsPlaying then
				scream:Stop() -- cut dead
				oneShot(SCARE.sting, 1.4, 0.85)
				oneShot(SCARE.heartbeat, 3.5, 0.85)
				overlay.BackgroundTransparency = 1
			end
			windW = smoother(k / 0.6)
			if e > T4 - IMPACT_LEAD then
				strikeW = math.min(1, strikeW + dt * 32)
			end
			pose = { { "Scare", SCARE.scream, 1 }, { "ScareWind", 0, windW * (1 - strikeW), true }, { "ScareStrike", 0, strikeW, true } }
			neck = CFrame.Angles(-0.08 - 0.1 * windW, 0, 0.38 * smoother(k / 0.7)) -- head cocked over, looking down at you
			jaw = SCARE.jawOpen * (1 - 0.65 * smoother(k))
			desiredFace = eye + dir * (SCARE.faceNear + 0.95 * outCubic(k))
			followRate = 12
			camCF = CFrame.lookAt(eye, camLook) * shake(e, 0.012, 9)
			cam.FieldOfView = SCARE.fovNear + 8 * smoother(k)
			grade.Brightness = 0
			grade.Saturation = -0.8
			grade.Contrast = 0.5
			tint.BackgroundTransparency = 0.82
			impactCF = camCF
		else
			------------------------------------------------ 4. the blow, and you on the floor
			if not struck then
				struck = true
				sfx("crash")
				sfx("chop")
				oneShot(SCARE.heartbeat, 4, 0.7)
				overlay.BackgroundColor3 = Color3.new(1, 1, 1)
				overlay.BackgroundTransparency = 0
				TweenService:Create(overlay, TweenInfo.new(0.28), { BackgroundTransparency = 1 }):Play()
				tint.BackgroundTransparency = 0.35
				TweenService:Create(tint, TweenInfo.new(1.6), { BackgroundTransparency = 0.8 }):Play()
				blur.Size = 32
				TweenService:Create(blur, TweenInfo.new(1.1), { Size = 4 }):Play()
				grade.Brightness = 0.35
				grade.Saturation = -0.9
				local vs = cam.ViewportSize
				drawCracks(Vector2.new(vs.X * rng:NextNumber(0.42, 0.6), vs.Y * rng:NextNumber(0.38, 0.55)))
				-- knocked back and sideways onto the floor (straight down if something is in the way)
				local want = eye - dir * 1.3 + right * side * 0.9
				if workspace:Raycast(eye, want - eye, rayParams) then
					want = eye
				end
				local hit = workspace:Raycast(want + UP * 2, Vector3.new(0, -16, 0), rayParams)
				landAt = Vector3.new(want.X, (hit and hit.Position.Y or floorY) + 0.7, want.Z)
				-- where it stands over you: the closest spot from which its face isn't hidden from you
				-- (benches, tombs, pillars), and how far it must stoop to fit under the ceiling
				local faceUp = p.standH + 2.2 -- (its face is about this high when it stands)
				standDist, ceilingDrop = 3.4, 0
				for _, d in ipairs({ 4.4, 3.6, 2.8, 2 }) do
					local feet = Vector3.new(landAt.X, floorY, landAt.Z) + dir * d
					local faceAt = feet + UP * faceUp
					if not workspace:Raycast(landAt, faceAt - landAt, rayParams) then
						standDist = d
						break
					end
				end
				local feet = Vector3.new(landAt.X, floorY, landAt.Z) + dir * standDist
				local roof = workspace:Raycast(feet + UP * 0.5, UP * (faceUp + 2), rayParams)
				if roof then
					ceilingDrop = math.max(0, (floorY + faceUp + 1.2) - roof.Position.Y)
				end
			end
			local tt = e - T4
			impactCF = impactCF or CFrame.lookAt(eye, camLook)
			-- (during the flash) it is standing over where you'll land
			if not floorReady and tt > 0.05 then
				floorReady = true
				local feet = Vector3.new(landAt.X, floorY, landAt.Z) + dir * standDist
				rootPos = feet + UP * (p.standH - ceilingDrop)
				root.CFrame = facing + rootPos
			end
			strikeW = math.max(0, strikeW - dt * 2.5)
			local kf = math.clamp((e - T5) / SCARE.floor, 0, 1)
			local stoop = smoother(kf)
			pose = { { "Stare", tt, 1 }, { "ScareStrike", 0, strikeW, true } }
			neck = CFrame.Angles(-0.3 - 0.4 * stoop, 0, 0.12 * math.sin(tt * 0.9))
			jaw = 0.3 * stoop
			if floorReady then
				-- it stoops down over you (the root sinks and leans in; the floor hides its legs)
				local feet = Vector3.new(landAt.X, floorY, landAt.Z) + dir * (standDist - math.min(1.7, standDist - 1) * stoop)
				rootPos = feet + UP * (p.standH - ceilingDrop - 2.8 * stoop)
				root.CFrame = facing * CFrame.Angles(-0.35 * stoop, 0, 0) + rootPos
			end
			followRate = nil
			if not breath and tt > 0.35 then
				breath = Instance.new("Sound")
				breath.SoundId = SCARE.breath
				breath.Volume = 2.4
				breath.PlaybackSpeed = 0.85
				breath.Looped = true
				breath.RollOffMinDistance = 6
				breath.Parent = head
				breath:Play()
			end
			-- your heart slowing down
			if e >= T5 and e >= floorBeat then
				floorBeat = e + 0.55 + 0.8 * kf
				oneShot(SCARE.heartbeat, 3 - 1.8 * kf, 0.95 - 0.15 * kf)
				blur.Size = math.max(blur.Size, 9)
				TweenService:Create(blur, TweenInfo.new(0.5), { Size = 2 + 4 * kf }):Play()
			end
			local kk = outCubic(tt / SCARE.knock)
			local roll = math.rad(30) * side * (1 - 0.6 * stoop)
			floorCF = CFrame.lookAt(landAt, camLook) * CFrame.Angles(0, 0, roll)
			local amp = 0.25 * (1 - kk) + 0.012
			camCF = impactCF:Lerp(floorCF, kk) * shake(e, amp, 14) * CFrame.new(0, math.sin(e * 3.2) * 0.03, 0)
			cam.FieldOfView = 62 + 25 * (1 - kk) - 20 * stoop
			grade.Brightness *= 0.9
			grade.Contrast = 0.3
			grade.Saturation = -0.9 - 0.1 * stoop
			light.Brightness = 3.6 * (0.75 + 0.25 * math.noise(e * 7, 0.5))
			back.Brightness = 2
		end

		-- pose the puppet (and keep its face where it should be)
		if pose and not heldPose then
			local layers = {}
			for i, L in ipairs(pose) do
				layers[i] = { L[1], L[2], L[3], L[4] }
			end
			BruteClips.posePuppet(p, layers, neck, jaw)
		end
		heldPose = nil
		if desiredFace and followRate then
			rootPos += (desiredFace - facePoint()) * (1 - math.exp(-followRate * dt))
			root.CFrame = facing + rootPos
		end
		local face = facePoint()
		camLook = camLook:Lerp(face - UP * SCARE.aimDrop, 1 - math.exp(-16 * dt))
		cam.CFrame = camCF
		local toFace = face - camCF.Position
		if floorReady then
			-- (on the floor: the light hangs just in front of its face, not by yours, so it lights it
			-- and not the floor beside you)
			lamp.Position = face - (toFace.Magnitude > 0.1 and toFace.Unit * 2.6 or Vector3.zero) - UP * 0.6
		else
			lamp.Position = camCF.Position - UP * 1.1 + (toFace.Magnitude > 0.1 and toFace.Unit * 0.5 or Vector3.zero)
		end
		rimPart.Position = face + dir * 3.2 + UP * 1.6 -- (behind its head, from where you see it)
	end

	RunService:BindToRenderStep("BruteScare", Enum.RenderPriority.Camera.Value + 80, function(dt)
		local ok, err = pcall(step, dt)
		if not ok then
			-- never leave you stuck in a broken scare: straight to black
			warn("[DeathScreen] brute scare: " .. tostring(err))
			overlay.BackgroundColor3 = Color3.new(0, 0, 0)
			overlay.BackgroundTransparency = 0
			finish()
		end
	end)

	-- wait it out (and clean up even if something removes the puppet early)
	while not finished and os.clock() - t0 < T6 + 2 do
		task.wait()
	end
	finish()
	return true
end

-- the scare itself: the brute in your face, or (killed by something with its own scare) nothing
-- extra, or a red flash
local function playScare(char, cam)
	local killedBy = char:GetAttribute("KilledBy") -- (Dig, the demon... already did their own scare)
	local brute = not killedBy and findBrute(char)
	if not killedBy and (brute or os.clock() - lastBruteHit < BRUTE_KILL_WINDOW) then
		-- tell any other scare on this screen (a Fright pinning you) to let go of the camera first
		player:SetAttribute("DeathScare", true)
		RunService.RenderStepped:Wait()
		RunService.RenderStepped:Wait()
		local ok, played = pcall(bruteScare, char, cam, brute)
		if not ok then
			warn("[DeathScreen] brute scare failed: " .. tostring(played))
			RunService:UnbindFromRenderStep("BruteScare")
		end
		player:SetAttribute("DeathScare", nil)
		if ok and played then
			return
		end
	end
	local skull = brute and (brute:FindFirstChild("Head") or brute:FindFirstChild("BruteSkull"))

	if skull then
		-- 1. one black frame of silence, then it is there
		overlay.BackgroundColor3 = Color3.new(0, 0, 0)
		overlay.BackgroundTransparency = 0
		task.wait(0.07)
		overlay.BackgroundTransparency = 1
		if sound then
			sound:Play()
		end
		cam.CameraType = Enum.CameraType.Scriptable
		brute:SetAttribute("Jumpscare", true)
		brute:SetAttribute("ScarePunch", 0)

		local grade = Instance.new("ColorCorrectionEffect")
		grade.Name = "ScareGrade"
		grade.Parent = Lighting
		local blur = Instance.new("BlurEffect")
		blur.Name = "ScareBlur"
		blur.Size = 0
		blur.Parent = Lighting

		-- a cold light under its face, so it can be seen in the dark
		local lightPart = Instance.new("Part")
		lightPart.Name = "JumpscareLight"
		lightPart.Size = Vector3.new(0.2, 0.2, 0.2)
		lightPart.Transparency = 1
		lightPart.Anchored = true
		lightPart.CanCollide = false
		lightPart.CanQuery = false
		lightPart.CanTouch = false
		lightPart.Parent = workspace
		local light = Instance.new("PointLight")
		light.Color = Color3.fromRGB(215, 225, 255)
		light.Range = 16
		light.Brightness = 3
		light.Shadows = true
		light.Parent = lightPart

		local rayParams = RaycastParams.new()
		rayParams.FilterType = Enum.RaycastFilterType.Exclude
		rayParams.FilterDescendantsInstances = { brute, char }

		local t0 = os.clock()
		local strikeAt = SCREAM_TIME + WINDUP_TIME
		local wound, struck = false, false
		local impactCF, floorCF
		local nextFlash = 0.35
		local conn
		conn = RunService.RenderStepped:Connect(function()
			local e = os.clock() - t0
			if not skull.Parent then
				return
			end
			local root = brute.PrimaryPart or skull
			local fwd = root.CFrame.LookVector * Vector3.new(1, 0, 1)
			fwd = fwd.Magnitude > 0.01 and fwd.Unit or Vector3.new(0, 0, -1)
			local face = skull.Position

			if e < strikeAt then
				-- 2. screaming in your face: pushing in while the view narrows (dolly zoom)
				local p = e / strikeAt
				local camPos = face + fwd * (FACE_DISTANCE * (1 - 0.3 * p)) - Vector3.new(0, 0.2, 0)
				local amp = 0.05 + 0.14 * math.exp(-e * 3)
				local n = e * 22
				local cf = CFrame.lookAt(camPos, face) * CFrame.Angles(
					math.noise(n, 1.3) * amp,
					math.noise(n, 7.1) * amp,
					math.noise(n, 3.7) * amp * 1.6
				)
				cam.CFrame = cf
				cam.FieldOfView = 108 - 48 * (1 - (1 - p) ^ 2)
				lightPart.Position = camPos + Vector3.new(0, -0.8, 0)
				impactCF = cf

				-- failing picture: drained colour, hard contrast, red pulse, single-frame flashes
				local pulse = (math.sin(e * 18) + 1) / 2
				grade.Saturation = -0.75
				grade.Contrast = 0.45 + 0.25 * pulse
				grade.TintColor = Color3.fromRGB(255, 205 - 50 * pulse, 205 - 50 * pulse)
				grade.Brightness = 0
				tint.BackgroundTransparency = 0.85 - 0.12 * pulse
				if e >= nextFlash then
					nextFlash = e + rng:NextNumber(0.18, 0.45)
					grade.Brightness = rng:NextNumber() < 0.5 and 0.6 or -0.6
				end

				-- 3. it goes quiet and draws its arm back
				if e >= SCREAM_TIME and not wound then
					wound = true
					brute:SetAttribute("ScarePunch", 1)
				end
				-- the fist starts moving a moment before it lands
				if e >= strikeAt - 0.07 then
					brute:SetAttribute("ScarePunch", 2)
				end
			else
				-- 4. the punch
				if not struck then
					struck = true
					if sound then
						sound:Stop() -- the scream cuts dead on impact
					end
					sfx("crash")
					sfx("chop")
					overlay.BackgroundColor3 = Color3.new(1, 1, 1)
					overlay.BackgroundTransparency = 0
					TweenService:Create(overlay, TweenInfo.new(0.25), { BackgroundTransparency = 1 }):Play()
					tint.BackgroundTransparency = 0.35
					TweenService:Create(tint, TweenInfo.new(1.6), { BackgroundTransparency = 0.7 }):Play()
					blur.Size = 30
					TweenService:Create(blur, TweenInfo.new(1.2), { Size = 10 }):Play()
					grade.Brightness = 0.3
					grade.Saturation = -0.9

					-- knocked back and sideways onto the floor, looking up at it
					local side = rng:NextNumber() < 0.5 and -1 or 1
					local right = fwd:Cross(Vector3.new(0, 1, 0))
					local landAt = impactCF.Position + fwd * 5 + right * side * 1.5
					local hit = workspace:Raycast(landAt + Vector3.new(0, 4, 0), Vector3.new(0, -30, 0), rayParams)
					local floorY = hit and hit.Position.Y or (root.Position.Y - 8)
					landAt = Vector3.new(landAt.X, floorY + 0.7, landAt.Z)
					floorCF = CFrame.lookAt(landAt, face) * CFrame.Angles(0, 0, math.rad(75 * side))
				end
				local k = math.clamp((e - strikeAt) / KNOCK_TIME, 0, 1)
				local eased = 1 - (1 - k) ^ 3
				-- violent jolt that settles to a dazed drift
				local amp = 0.25 * (1 - eased) + 0.015
				local n = e * 14
				cam.CFrame = impactCF:Lerp(floorCF, eased) * CFrame.Angles(
					math.noise(n, 2.2) * amp,
					math.noise(n, 5.5) * amp,
					math.noise(n, 8.8) * amp
				)
				cam.FieldOfView = 60 + 25 * (1 - eased) + math.sin(e * 2.5) * 2
				grade.Brightness = grade.Brightness * 0.9
				grade.Contrast = 0.3
				lightPart.Position = face + fwd * 2 + Vector3.new(0, -1.5, 0)
				light.Brightness = 3 * (0.7 + 0.3 * math.noise(e * 8, 0.5))
			end
		end)

		task.wait(strikeAt + KNOCK_TIME + FLOOR_TIME)
		-- 5. slow fade to black
		overlay.BackgroundColor3 = Color3.new(0, 0, 0)
		TweenService:Create(overlay, TweenInfo.new(0.9), { BackgroundTransparency = 0 }):Play()
		task.wait(0.95)
		conn:Disconnect()
		brute:SetAttribute("Jumpscare", nil)
		brute:SetAttribute("ScarePunch", nil)
		lightPart:Destroy()
		grade:Destroy()
		blur:Destroy()
		cracks:ClearAllChildren()
		tint.BackgroundTransparency = 1
	elseif char:GetAttribute("KilledBy") == "Demon" then
		-- the demon plays its own kill (DemonClient): let it finish, no second scream over it
		local K = require(game:GetService("ReplicatedStorage"):WaitForChild("DemonModel")).KILL
		task.wait(K.length - K.strike)
	elseif char:GetAttribute("KilledBy") then
		-- (Dig plays its own: DigClient)
		task.wait(0.8)
	else
		-- nothing to show: dim red flash
		if sound then
			sound:Play()
		end
		overlay.BackgroundColor3 = Color3.fromRGB(70, 0, 0)
		overlay.BackgroundTransparency = 0.4
		task.wait(0.5)
	end
end

local scared = setmetatable({}, { __mode = "k" }) -- [character] = its scare already played

-- `downed`: you've gone down, not died: the scare, then your view back so you can crawl
local function runScare(char, downed)
	while active do
		task.wait(0.1) -- (down and then dead close together: one after the other)
	end
	active = true
	local cam = workspace.CurrentCamera
	if not scared[char] then
		scared[char] = true
		playScare(char, cam)
	end

	if downed then
		-- Dig and the demon hand the camera back themselves; after the brute's (or the red
		-- flash) it's ours to give back
		if not char:GetAttribute("KilledBy") and char:GetAttribute("Downed") then
			local hum = char:FindFirstChildOfClass("Humanoid")
			cam.CameraType = Enum.CameraType.Custom
			if hum then
				cam.CameraSubject = hum
			end
			cam.FieldOfView = 75
		end
		TweenService:Create(overlay, TweenInfo.new(0.8), { BackgroundTransparency = 1 }):Play()
		TweenService:Create(tint, TweenInfo.new(0.8), { BackgroundTransparency = 1 }):Play()
		active = false
		return
	end

	-- hard cut to black
	overlay.BackgroundColor3 = Color3.new(0, 0, 0)
	overlay.BackgroundTransparency = 0
	deathText.TextTransparency = 1
	TweenService:Create(deathText, TweenInfo.new(0.6), { TextTransparency = 0 }):Play()

	if HAND_OFF_TO_SPECTATE then
		task.wait(BLACK_HOLD)
		-- the spectate script takes the camera from here
		player:SetAttribute("ScareFinished", true)
		TweenService:Create(overlay, TweenInfo.new(1.2), { BackgroundTransparency = 1 }):Play()
		TweenService:Create(deathText, TweenInfo.new(0.8), { TextTransparency = 1 }):Play()
		task.wait(1.3)
	else
		waitForRespawn()
		endScare(cam)
	end
	active = false
end

local function setupCharacter(character)
	local humanoid = character:WaitForChild("Humanoid", 10)
	if not humanoid then
		return
	end
	humanoid.Died:Connect(function()
		task.spawn(runScare, character)
	end)
	character:GetAttributeChangedSignal("Downed"):Connect(function()
		if character:GetAttribute("Downed") then
			task.spawn(runScare, character, true)
		end
	end)
end

player.CharacterAdded:Connect(setupCharacter)
if player.Character then
	task.spawn(setupCharacter, player.Character)
end
