--[[
	SPINETINGLER - Sprint
	------------------------------------------------------------
	SETUP:
	1. Insert a LocalScript into StarterPlayer > StarterPlayerScripts.
	2. Paste this entire file into it.
	3. Press Play. Hold LEFT SHIFT while moving forward to sprint.

	WHAT YOU GET (everything eases in and out, nothing snaps):
	- Speed builds up and falls away along an S-curve.
	- Head bob: vertical bounce, side-to-side sway and a small roll,
	  all synced to how fast you are actually moving.
	- A slight forward dip of the view while sprinting.
	- Lean into your strafing direction.
	- Field of view widens while sprinting.
	- Landing impact: the camera dips and springs back after a fall.
	- Breathing sway, which turns into heavy panting when stamina is low.
	- Stamina with a thin bar at the bottom of the screen.

	SMOOTHNESS (v4):
	- The stride lengthens with speed, so the bob matches your footsteps and
	  never buzzes. Sprint start has a quick kick, speeding up / stopping
	  moves the view with inertia, and your arms swing harder while sprinting.

	SMOOTHNESS (v3):
	- Your speed is filtered, so bumps and collisions can't jerk the bob.
	- Short moments of "not touching the floor" (stairs, bumps) are ignored.
	- Every camera movement goes through a filter (OUTPUT_SMOOTHING).
	  Lower it for a softer, floatier feel, raise it for a tighter one.

	CROUCH + SLIDE (v5):
	- Hold C (or Left Ctrl) to crouch: slower, lower view.
	- Press C while sprinting to SLIDE: a burst of speed in the direction you
	  were running, the view drops low and tilts, then you come up (or stay
	  crouched if you keep holding C). Costs a little stamina (StaminaConfig DASH_COST).

	In first person the arms use Roblox's built-in run animation. To use
	your own animation, paste its id into SPRINT_ANIMATION_ID.
]]

local RunService = game:GetService("RunService")
if not RunService:IsClient() then
	warn("[Sprint] This must be a LocalScript in StarterPlayerScripts, not a normal Script.")
	return
end

--// CONFIG ------------------------------------------------------
local SPRINT_KEY = Enum.KeyCode.LeftShift

local WALK_SPEED = 12
local SPRINT_SPEED = 38
local SPRINT_RAMP_TIME = 0.3 -- seconds to go from walking to full sprint (and back)

-- Crouch and slide
local CROUCH_KEYS = { Enum.KeyCode.C, Enum.KeyCode.LeftControl }
local CROUCH_SPEED = 7
local CROUCH_HEIGHT = 1.6 -- how far the view drops when crouching (studs)
local SLIDE_SPEED = 54 -- speed at the start of a slide
local SLIDE_TIME = 0.8 -- seconds a slide lasts
local SLIDE_HEIGHT = 2.3 -- how far the view drops during a slide
local SLIDE_TILT = 6 -- degrees the view rolls during a slide
local SLIDE_FOV = 14 -- extra field of view during a slide
local SLIDE_COOLDOWN = 0.45
local SLIDE_STAMINA -- (stamina per slide: ReplicatedStorage.StaminaConfig DASH_COST)
local SLIDE_JUMP_DRAG = 0.15 -- jumping out of a slide keeps its speed in the air; this much is lost per second
local SLIDE_JUMP_STEER = 2.5 -- how quickly you can turn in the air after a slide jump

-- Stamina syringe (picked up in the tomb, equipped and clicked)
local SYRINGE_BOOST_TIME = 3 -- seconds the boost lasts
local SYRINGE_SPEED_BONUS = 7 -- extra studs/second during the boost
local SYRINGE_FOV = 6 -- extra field of view during the boost
-- (it also refills stamina completely, and stamina does not drain during the boost)

-- Stamina: the numbers live in ReplicatedStorage.StaminaConfig (change them there)
local StaminaConfig = require(game:GetService("ReplicatedStorage"):WaitForChild("StaminaConfig"))
local STAMINA_ENABLED = StaminaConfig.ENABLED
local MAX_STAMINA = StaminaConfig.MAX_STAMINA
local DRAIN = StaminaConfig.SPRINT_DRAIN -- per second while sprinting
local REGEN = StaminaConfig.REGEN -- per second while resting
local REGEN_DELAY = StaminaConfig.REGEN_DELAY -- seconds after sprinting before it recovers
local EXHAUST_RECOVER = StaminaConfig.EXHAUST_RECOVER -- once exhausted, sprinting returns at this much
SLIDE_STAMINA = StaminaConfig.DASH_COST

-- Camera
local BASE_FOV = 75
local SPRINT_FOV = 102
local SPRINT_DIP = 1.2 -- degrees the view dips forward while sprinting

-- Head bob. y/x are in studs, roll/pitch in degrees.
local BOB = {
	walk = { y = 0.05, x = 0.035, roll = 0.4, pitch = 0.25, yaw = 0.25 },
	sprint = { y = 0.2, x = 0.13, roll = 1.7, pitch = 1.2, yaw = 0.9 },
}
-- Studs travelled per full bob cycle (one left step + one right step). It lengthens
-- as you speed up, like a real stride, so sprinting never turns into a frantic buzz.
local WALK_STRIDE = 7
local SPRINT_STRIDE = 14

local SPRINT_KICK = 1.6 -- the quick dip of the view when a sprint starts (0 = off)
local INERTIA = 1 -- speeding up pushes the view back, stopping hard pitches it forward (0 = off)
local ARM_PUMP = 0.9 -- exaggerates your arms' swing while sprinting (0 = off)
local PANTING = true -- heavy breathing sway when stamina is low
local LEAN = 1 -- degrees of tilt when strafing
local BREATHING = false
local OUTPUT_SMOOTHING = 10 -- how strongly the camera movement is filtered (higher = tighter)

-- Optional: custom sprint animation id, e.g. "rbxassetid://1234567890"
local SPRINT_ANIMATION_ID = ""
--// END CONFIG --------------------------------------------------

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local UIState = require(game:GetService("ReplicatedStorage"):WaitForChild("UIState")) -- (only InGame shows the HUD)

local function damp(current, target, rate, dt)
	return current + (target - current) * (1 - math.exp(-rate * dt))
end

--// STAMINA BAR -------------------------------------------------
local old = playerGui:FindFirstChild("SpinetinglerSprintUI")
if old then
	old:Destroy()
end

-- The look (ReplicatedStorage > HorrorUI): a thin segmented crimson bar at the bottom of the
-- screen with a small STAMINA label. It eases down while you sprint and back up while you rest,
-- glows a little brighter red when you're nearly out, and fades away when it's full.
local HorrorUI = require(game:GetService("ReplicatedStorage"):WaitForChild("HorrorUI"))
local UIC = HorrorUI.Colors
local STAMINA_SEGMENTS = 20
local STAMINA_LOW = 0.25 -- below this share the bar warns you (no flashing)

local gui = HorrorUI.make("ScreenGui", {
	Name = "SpinetinglerSprintUI",
	ResetOnSpawn = false,
	IgnoreGuiInset = true,
	DisplayOrder = 9,
}, playerGui)

local staminaGroup = HorrorUI.make("CanvasGroup", {
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -30),
	Size = UDim2.fromOffset(250, 26),
	BackgroundTransparency = 1,
	GroupTransparency = 1,
}, gui)
local staminaBox = HorrorUI.make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 }, staminaGroup)
local staminaScale = HorrorUI.autoScale(staminaBox, 1080, 0.75, 1.4)
staminaScale.Parent = nil
local function scaleStamina()
	local s = staminaScale.Scale
	staminaGroup.Size = UDim2.fromOffset(250 * s, 26 * s)
	staminaBox.Size = UDim2.fromOffset(250, 26)
	local inner = staminaBox:FindFirstChild("Scale") or HorrorUI.make("UIScale", { Name = "Scale" }, staminaBox)
	inner.Scale = s
end
staminaScale:GetPropertyChangedSignal("Scale"):Connect(scaleStamina)
scaleStamina()

local staminaLabel = HorrorUI.tag(staminaBox, "STAMINA", { Size = UDim2.fromOffset(120, 12) })
local staminaState = HorrorUI.label(staminaBox, "", HorrorUI.Fonts.tech, 10, UIC.muted, {
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.fromScale(1, 0),
	Size = UDim2.fromOffset(120, 12),
	TextXAlignment = Enum.TextXAlignment.Right,
})

local barBack = HorrorUI.make("Frame", {
	Position = UDim2.fromOffset(1, 17),
	Size = UDim2.new(1, -2, 0, 5),
	BackgroundColor3 = Color3.fromRGB(16, 10, 10),
	BackgroundTransparency = 0.15,
	BorderSizePixel = 0,
}, staminaBox)
HorrorUI.stroke(barBack, UIC.charcoal, 1)

local barFill = HorrorUI.make("Frame", {
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = UIC.blood,
	BorderSizePixel = 0,
	ZIndex = 2,
}, barBack)
-- the gaps between segments
for n = 1, STAMINA_SEGMENTS - 1 do
	HorrorUI.make("Frame", {
		Position = UDim2.new(n / STAMINA_SEGMENTS, -1, 0, 0),
		Size = UDim2.new(0, 2, 1, 0),
		BackgroundColor3 = Color3.fromRGB(6, 4, 4),
		BorderSizePixel = 0,
		ZIndex = 3,
	}, barBack)
end
local shownStamina = 1 -- the bar's eased value (0-1)

--// STATE -------------------------------------------------------
local hum, hrp
local sprintTrack

local stamina = MAX_STAMINA
local exhausted = false
local regenTimer = 0
local breathPhase = 0
local boostUntil, boostAlpha = 0, 0

local speedBlend, sprintAlpha, moveAlpha, panting, uiAlpha = 0, 0, 0, 0, 0
local speedS = 0 -- filtered ground speed
local airTime = 0
local phase, lean = 0, 0
local sBobX, sBobY, sPitch, sRoll, sYaw = 0, 0, 0, 0, 0 -- filtered camera outputs
local kick, kickVel = 0, 0 -- sprint-start dip (degrees) and its spring speed
local wasSprinting = false
local inertiaPitch, inertiaRoll = 0, 0
local prevFlat = Vector3.zero
local armAmt = 0
local armJoints, armRec, armSearchT = {}, {}, 0
local land, landVel, prevVelY = 0, 0, 0
local fov = BASE_FOV
local t = 0
local crouchAlpha, slideAlpha = 0, 0
local slideT, slideDir, slideSide, lastSlide = 0, Vector3.zero, 1, -99
local slideStart = 0 -- speed this slide started at
local carrySpeed, carryDir = 0, Vector3.zero -- momentum kept from a slide jump until you land
local crouchWasDown = false
local sentCrouch = false -- what the server was last told (so other players see the pose)

-- The camera tilt we added last frame (so it can be removed before the next one)
local lastTilt = CFrame.new()
local tiltApplied = false

-- R15 arm joints, so the arm swing can be exaggerated while sprinting
local function findArmJoints(character)
	armJoints = {}
	armRec = {}
	if not character then
		return
	end
	for _, name in ipairs({ "RightShoulder", "LeftShoulder", "RightElbow", "LeftElbow" }) do
		local j = character:FindFirstChild(name, true)
		if j and j:IsA("Motor6D") then
			table.insert(armJoints, j)
		end
	end
end

-- Scales up the arm pose the default animation is already playing. This is safe
-- whichever way the joints are oriented, and it can never build up from frame to frame.
local function applyArms(amount, dt)
	if ARM_PUMP <= 0 then
		return
	end
	if #armJoints == 0 then
		armSearchT += dt
		if armSearchT > 1 then
			armSearchT = 0
			findArmJoints(hum and hum.Parent)
		end
		return
	end
	if amount < 0.01 then
		return
	end
	local factor = 1 + ARM_PUMP * amount
	for _, j in ipairs(armJoints) do
		if j.Parent then
			local rec = armRec[j]
			local cur = j.Transform
			local base = (rec ~= nil and cur == rec.written) and rec.base or cur
			local final = CFrame.new():Lerp(base, factor)
			j.Transform = final
			armRec[j] = { base = base, written = final }
		end
	end
end

local function setup(character)
	local h = character:WaitForChild("Humanoid")
	local r = character:WaitForChild("HumanoidRootPart")
	hum, hrp = h, r
	findArmJoints(character)
	kick, kickVel, wasSprinting, prevFlat = 0, 0, false, Vector3.zero

	stamina = MAX_STAMINA
	exhausted = false
	regenTimer = 0
	speedBlend, speedS, airTime = 0, 0, 0
	land, landVel, prevVelY = 0, 0, 0
	slideT, crouchAlpha, slideAlpha, carrySpeed = 0, 0, 0, 0
	hum.WalkSpeed = WALK_SPEED

	hum.StateChanged:Connect(function(_, new)
		if new == Enum.HumanoidStateType.Landed then
			local fall = math.max(0, -prevVelY)
			landVel = -math.clamp(fall * 0.06, 0, 5)
		end
	end)

	sprintTrack = nil
	if SPRINT_ANIMATION_ID ~= "" then
		local animator = hum:WaitForChild("Animator", 5)
		if animator then
			local anim = Instance.new("Animation")
			anim.AnimationId = SPRINT_ANIMATION_ID
			sprintTrack = animator:LoadAnimation(anim)
			sprintTrack.Priority = Enum.AnimationPriority.Action
			sprintTrack.Looped = true
		end
	end
end

if player.Character then
	task.spawn(setup, player.Character)
end
player.CharacterAdded:Connect(setup)

-- The server bumps this attribute when a stamina syringe is used
player:GetAttributeChangedSignal("SyringeUsed"):Connect(function()
	stamina = MAX_STAMINA
	exhausted = false
	regenTimer = 0
	boostUntil = os.clock() + SYRINGE_BOOST_TIME
end)

--// INPUT -------------------------------------------------------
-- Read straight from the keyboard, so nothing in Roblox can swallow the key
local function sprintHeld()
	return UserInputService:IsKeyDown(SPRINT_KEY) and UserInputService:GetFocusedTextBox() == nil
end

local function crouchHeld()
	if UserInputService:GetFocusedTextBox() then
		return false
	end
	for _, key in ipairs(CROUCH_KEYS) do
		if UserInputService:IsKeyDown(key) then
			return true
		end
	end
	return false
end

-- the whoosh of a slide (the axe-swing sound from SpinetinglerSFX)
local function playSlideSound()
	local sfx = player:FindFirstChild("PlayerScripts") and player.PlayerScripts:FindFirstChild("SpinetinglerSFX")
	local ev = sfx and sfx:FindFirstChild("Play")
	if ev then
		ev:Fire("swing")
	end
end

--// UPDATE ------------------------------------------------------
local function updateBar(dt, show)
	uiAlpha = damp(uiAlpha, show and 1 or 0, 6, dt)
	staminaGroup.GroupTransparency = 1 - uiAlpha
	local ratio = math.clamp(stamina / MAX_STAMINA, 0, 1)
	shownStamina = damp(shownStamina, ratio, 12, dt) -- (smooth drain and refill)
	barFill.Size = UDim2.fromScale(shownStamina, 1)
	if boostAlpha > 0.05 then
		-- syringe boost: the bar runs pale
		barFill.BackgroundColor3 = UIC.text
		staminaState.Text = "BOOST"
		staminaState.TextColor3 = UIC.text
		staminaLabel.TextColor3 = UIC.muted
	elseif exhausted then
		barFill.BackgroundColor3 = UIC.crimson
		staminaState.Text = "EXHAUSTED"
		staminaState.TextColor3 = UIC.bloodBright
		staminaLabel.TextColor3 = UIC.bloodBright
	elseif ratio < STAMINA_LOW then
		-- nearly out: a slow red glow, no flashing
		local p = (math.sin(os.clock() * 4) + 1) / 2
		barFill.BackgroundColor3 = UIC.blood:Lerp(UIC.bloodBright, p)
		staminaState.Text = "LOW"
		staminaState.TextColor3 = UIC.bloodBright
		staminaLabel.TextColor3 = UIC.bloodBright
	else
		barFill.BackgroundColor3 = UIC.blood
		staminaState.Text = ("%d%%"):format(math.floor(ratio * 100 + 0.5))
		staminaState.TextColor3 = UIC.muted
		staminaLabel.TextColor3 = UIC.muted
	end
end

local function step(dt)
	t += dt
	local cam = workspace.CurrentCamera
	local menuOpen = not UIState.gameplay() -- (loading screen, intro, fade-in or dead)
	local alive = hum ~= nil and hrp ~= nil and hum.Parent ~= nil and hum.Health > 0
	local active = alive and not menuOpen and cam.CameraType == Enum.CameraType.Custom

	if not active then
		-- Menu open, dead, or camera in script control: relax everything
		if alive then
			hum.CameraOffset = Vector3.zero
		end
		speedBlend = math.max(0, speedBlend - dt / SPRINT_RAMP_TIME)
		sprintAlpha = damp(sprintAlpha, 0, 8, dt)
		moveAlpha = damp(moveAlpha, 0, 8, dt)
		sBobX, sBobY, sPitch, sRoll, sYaw, lean = 0, 0, 0, 0, 0, 0
		kick, kickVel, inertiaPitch, inertiaRoll = 0, 0, 0, 0
		wasSprinting, prevFlat = false, Vector3.zero
		slideT, crouchAlpha, slideAlpha, carrySpeed = 0, 0, 0, 0
		if sentCrouch then
			sentCrouch = false
			local remote = game:GetService("ReplicatedStorage"):FindFirstChild("SetCrouch")
			if remote then
				remote:FireServer(false)
			end
		end
		if not menuOpen then
			fov = damp(fov, BASE_FOV, 6, dt)
		end
		updateBar(dt, false)
		return
	end

	-- Movement info
	local moveDir = hum.MoveDirection
	local moving = moveDir.Magnitude > 0.1
	local look = cam.CFrame.LookVector
	local flatLook = Vector3.new(look.X, 0, look.Z)
	local forwardish = moving and flatLook.Magnitude > 0.01 and moveDir:Dot(flatLook.Unit) > 0.35

	-- "On the ground" ignores brief bumps, so the bob doesn't stutter over small steps
	if hum.FloorMaterial ~= Enum.Material.Air then
		airTime = 0
	else
		airTime += dt
	end
	local onGround = airTime < 0.12

	-- Sprint + stamina
	local crouchDown = crouchHeld()
	local crouchPressed = crouchDown and not crouchWasDown
	crouchWasDown = crouchDown
	local wantSprint = sprintHeld() and forwardish and not crouchDown and slideT <= 0 and (not STAMINA_ENABLED or (not exhausted and stamina > 0))
	if wantSprint and not wasSprinting then
		kickVel -= 20 * SPRINT_KICK
	end
	wasSprinting = wantSprint
	if STAMINA_ENABLED then
		if wantSprint then
			if os.clock() >= boostUntil then
				stamina = math.max(0, stamina - DRAIN * dt)
			end
			regenTimer = REGEN_DELAY
			if stamina <= 0 then
				exhausted = true
			end
		else
			regenTimer -= dt
			if regenTimer <= 0 then
				stamina = math.min(MAX_STAMINA, stamina + REGEN * dt)
			end
		end
		if exhausted and stamina >= EXHAUST_RECOVER then
			exhausted = false
		end
	end

	-- Eased speed: the sprint builds up and drops away along an S-curve
	local rampStep = dt / SPRINT_RAMP_TIME
	if wantSprint then
		speedBlend = math.min(1, speedBlend + rampStep)
	else
		speedBlend = math.max(0, speedBlend - rampStep * 1.3)
	end
	local eased = speedBlend * speedBlend * (3 - 2 * speedBlend)
	sprintAlpha = eased

	local base = exhausted and WALK_SPEED * 0.85 or WALK_SPEED
	boostAlpha = damp(boostAlpha, os.clock() < boostUntil and 1 or 0, 10, dt)
	-- Filtered ground speed, so collisions and bumps can't jerk the bob
	local vel = hrp.AssemblyLinearVelocity
	local flat = Vector3.new(vel.X, 0, vel.Z).Magnitude

	-- Slide: press crouch while running fast
	-- Landing from a slide jump with crouch held goes straight into another slide at the kept speed
	local grounded = hum.FloorMaterial ~= Enum.Material.Air -- (not the forgiving onGround: this must be exact)
	local chain = carrySpeed > 0 and grounded and crouchDown
	if (crouchPressed or chain) and slideT <= 0 and onGround and flat > SPRINT_SPEED * 0.6
		and (chain or os.clock() - lastSlide > SLIDE_COOLDOWN) and (not STAMINA_ENABLED or stamina >= SLIDE_STAMINA) then
		slideT = SLIDE_TIME
		lastSlide = os.clock()
		slideDir = Vector3.new(vel.X, 0, vel.Z).Unit
		slideStart = chain and math.max(carrySpeed, CROUCH_SPEED) or SLIDE_SPEED + SYRINGE_SPEED_BONUS * boostAlpha
		carrySpeed = 0
		slideSide = moveDir:Dot(cam.CFrame.RightVector) < 0 and 1 or -1
		if STAMINA_ENABLED then
			stamina = math.max(0, stamina - SLIDE_STAMINA)
			regenTimer = REGEN_DELAY
		end
		kickVel -= 30
		playSlideSound()
	end
	local sliding = slideT > 0
	if sliding and hum.FloorMaterial == Enum.Material.Air and vel.Y > 1 then
		-- jumped out of the slide (caught the instant you leave the floor): keep its speed through the air
		local k = math.clamp(slideT / SLIDE_TIME, 0, 1) ^ 0.7
		carrySpeed = CROUCH_SPEED + (slideStart - CROUCH_SPEED) * k
		carryDir = slideDir
		slideT = 0
		sliding = false
	end
	if carrySpeed > 0 and grounded and not sliding then
		carrySpeed = 0 -- landed without chaining a slide: back to normal running
	end
	if sliding then
		slideT -= dt
		local k = math.clamp(slideT / SLIDE_TIME, 0, 1) ^ 0.7 -- fast at first, easing out
		local speed = CROUCH_SPEED + (slideStart - CROUCH_SPEED) * k
		hum.WalkSpeed = speed
		-- follow the slope under you, so on lumpy cave dirt the slide rides over it instead of digging in
		local params = RaycastParams.new()
		params.FilterDescendantsInstances = { hrp.Parent }
		local ground = workspace:Raycast(hrp.Position, Vector3.new(0, -(hum.HipHeight + hrp.Size.Y / 2 + 2), 0), params)
		local v = Vector3.new(slideDir.X * speed, 0, slideDir.Z * speed)
		if ground and ground.Normal.Y < 0.55 then
			slideT = 0 -- ran into a wall of dirt: stop sliding
		elseif ground then
			v -= ground.Normal * v:Dot(ground.Normal)
			v = v.Unit * speed
			hrp.AssemblyLinearVelocity = Vector3.new(v.X, math.max(vel.Y, v.Y), v.Z)
		else
			hrp.AssemblyLinearVelocity = Vector3.new(v.X, vel.Y, v.Z)
		end
	elseif carrySpeed > 0 then
		-- in the air after a slide jump: momentum, with a little steering
		if moving then
			local want = Vector3.new(moveDir.X, 0, moveDir.Z).Unit
			local turned = carryDir:Lerp(want, math.min(1, SLIDE_JUMP_STEER * dt))
			if turned.Magnitude > 0.05 then -- (pressing straight back would cancel it out)
				carryDir = turned.Unit
			end
		end
		carrySpeed *= 1 - SLIDE_JUMP_DRAG * dt
		hum.WalkSpeed = carrySpeed
		hrp.AssemblyLinearVelocity = Vector3.new(carryDir.X * carrySpeed, vel.Y, carryDir.Z * carrySpeed)
	else
		local target = base + (SPRINT_SPEED - base) * eased + SYRINGE_SPEED_BONUS * boostAlpha
		if crouchDown then
			target = CROUCH_SPEED
		end
		hum.WalkSpeed = damp(hum.WalkSpeed, target, 20, dt)
	end
	crouchAlpha = damp(crouchAlpha, (crouchDown or sliding) and 1 or 0, 14, dt)
	if (crouchDown or sliding) ~= sentCrouch then
		sentCrouch = crouchDown or sliding
		local remote = game:GetService("ReplicatedStorage"):FindFirstChild("SetCrouch")
		if remote then
			remote:FireServer(sentCrouch)
		end
	end
	slideAlpha = damp(slideAlpha, sliding and 1 or 0, sliding and 18 or 7, dt)
	speedS = damp(speedS, flat, 10, dt)
	moveAlpha = damp(moveAlpha, (onGround and speedS > 1) and 1 or 0, 6, dt)

	-- Bob phase follows distance travelled, so steps match speed
	if onGround then
		local stride = WALK_STRIDE + (SPRINT_STRIDE - WALK_STRIDE) * eased
		phase = (phase + (speedS * dt / stride) * math.pi * 2) % (math.pi * 2)
	end

	local function mix(key)
		return BOB.walk[key] + (BOB.sprint[key] - BOB.walk[key]) * eased
	end
	local a = moveAlpha * (1 - slideAlpha) * (1 - 0.35 * crouchAlpha)
	local bobY = math.sin(phase * 2) * mix("y") * a
	local bobX = math.cos(phase) * mix("x") * a
	local bobRoll = math.rad(math.cos(phase) * mix("roll")) * a
	local bobPitch = math.rad(math.sin(phase * 2 + 0.6) * mix("pitch")) * a
	local bobYaw = math.rad(math.sin(phase) * mix("yaw")) * a

	-- Every output goes through a filter so nothing can jump
	local k = OUTPUT_SMOOTHING
	sBobX = damp(sBobX, bobX, k, dt)
	sBobY = damp(sBobY, bobY, k, dt)
	sRoll = damp(sRoll, bobRoll, k, dt)
	sPitch = damp(sPitch, bobPitch, k, dt)
	sYaw = damp(sYaw, bobYaw, k, dt)

	-- Lean into strafing
	local leanTarget = -moveDir:Dot(cam.CFrame.RightVector) * math.rad(LEAN) * (0.4 + 0.6 * eased)
	lean = damp(lean, leanTarget, 5, dt)

	-- Breathing, heavier when stamina runs low
	local low = 0
	if STAMINA_ENABLED then
		low = exhausted and 1 or math.clamp((35 - stamina) / 35, 0, 1)
	end
	panting = damp(panting, low, 2.5, dt)
	local breathY = 0
	local breathAmp = (BREATHING and 0.012 or 0) + (PANTING and panting * 0.035 or 0)
	if breathAmp > 0 then
		-- integrate the phase: changing the speed of a sine that is driven by raw time
		-- makes it jump wildly, which was the jitter at low stamina
		breathPhase = (breathPhase + dt * (1.3 + panting * 1.4) * math.pi) % (math.pi * 2)
		breathY = math.sin(breathPhase) * breathAmp
	end

	-- Landing spring
	landVel += (-90 * land - 12 * landVel) * dt
	land += landVel * dt

	-- Sprint-start kick: a quick dip of the view that springs back
	kickVel += (-70 * kick - 9 * kickVel) * dt
	kick += kickVel * dt

	-- Inertia: speeding up pushes the view back a little, stopping suddenly pitches it forward
	if INERTIA > 0 then
		local flatVel = Vector3.new(vel.X, 0, vel.Z)
		local accel = (flatVel - prevFlat) / math.max(dt, 1e-3)
		prevFlat = flatVel
		local lookFlat = Vector3.new(look.X, 0, look.Z)
		local fwdAccel, rightAccel = 0, 0
		if lookFlat.Magnitude > 0.01 then
			fwdAccel = accel:Dot(lookFlat.Unit)
			rightAccel = accel:Dot(cam.CFrame.RightVector)
		end
		local pitchTarget = math.rad(math.clamp(fwdAccel * 0.04, -2.5, 2.5)) * INERTIA
		local rollTarget = math.rad(math.clamp(-rightAccel * 0.02, -1.5, 1.5)) * INERTIA
		inertiaPitch = damp(inertiaPitch, pitchTarget, 7, dt)
		inertiaRoll = damp(inertiaRoll, rollTarget, 7, dt)
	end

	-- Apply
	local drop = CROUCH_HEIGHT * crouchAlpha + (SLIDE_HEIGHT - CROUCH_HEIGHT) * slideAlpha
	-- never lower the view into the floor (bumpy cave dirt can be higher than your feet)
	local head = hrp.Parent and hrp.Parent:FindFirstChild("Head")
	if head and drop > 0 then
		local params = RaycastParams.new()
		params.FilterDescendantsInstances = { hrp.Parent }
		local below = workspace:Raycast(head.Position, Vector3.new(0, -8, 0), params)
		if below then
			drop = math.min(drop, math.max(0, head.Position.Y - below.Position.Y - 1.8))
		end
	end
	hum.CameraOffset = Vector3.new(sBobX, sBobY + breathY + land - drop, 0)
	fov = damp(fov, BASE_FOV + (SPRINT_FOV - BASE_FOV) * eased + SYRINGE_FOV * boostAlpha + SLIDE_FOV * slideAlpha - kick * 0.6, sliding and 9 or 5, dt)
	cam.FieldOfView = fov

	-- Remember the tilt so it can be taken off again before the camera updates next frame
	lastTilt = CFrame.Angles(
		sPitch + breathY * 0.6 - math.rad(SPRINT_DIP) * eased + math.rad(kick) + inertiaPitch,
		sYaw,
		sRoll + lean + inertiaRoll + math.rad(SLIDE_TILT) * slideAlpha * slideSide
	)
	cam.CFrame = cam.CFrame * lastTilt
	tiltApplied = true

	-- Arms: exaggerate the swing while sprinting
	armAmt = damp(armAmt, eased * moveAlpha, 8, dt)
	applyArms(armAmt, dt)

	-- Optional custom animation
	if sprintTrack then
		if wantSprint and onGround and flat > 2 then
			if not sprintTrack.IsPlaying then
				sprintTrack:Play(0.25)
			end
		elseif sprintTrack.IsPlaying then
			sprintTrack:Stop(0.25)
		end
	end

	updateBar(dt, STAMINA_ENABLED and (stamina < MAX_STAMINA - 0.5 or boostAlpha > 0.05))
	prevVelY = vel.Y
end

--// CROUCH POSE -------------------------------------------------
-- Every player's legs bend and their body sinks when they crouch (the server
-- copies each player's "Crouching" state onto their character so everyone sees it).
-- Added on top of whatever animation is playing, so walking while crouched still works.
local CROUCH_HIP, CROUCH_KNEE, CROUCH_LEAN = 1.25, -2.0, -0.3
local poseState = setmetatable({}, { __mode = "k" }) -- character -> { alpha, joints, rec }

local function offsetJoint(st, j, offset, pre)
	-- same trick as the arm pump: never stack on top of what we wrote last frame
	local rec = st.rec[j]
	local cur = j.Transform
	local base = (rec ~= nil and cur == rec.written) and rec.base or cur
	local final = pre and (offset * base) or (base * offset)
	j.Transform = final
	st.rec[j] = { base = base, written = final }
end

local function poseCrouch(char, target, dt)
	local st = poseState[char]
	if not st then
		local function j(part, name)
			local p = char:FindFirstChild(part)
			local m = p and p:FindFirstChild(name)
			return m and m:IsA("Motor6D") and m or nil
		end
		st = {
			alpha = 0,
			rec = {},
			root = j("LowerTorso", "Root"),
			waist = j("UpperTorso", "Waist"),
			legs = {
				{ j("RightUpperLeg", "RightHip"), j("RightLowerLeg", "RightKnee"), j("RightFoot", "RightAnkle") },
				{ j("LeftUpperLeg", "LeftHip"), j("LeftLowerLeg", "LeftKnee"), j("LeftFoot", "LeftAnkle") },
			},
		}
		local hip, knee, ankle = st.legs[1][1], st.legs[1][2], st.legs[1][3]
		if not (st.root and hip and knee and ankle) then
			return -- not an R15 character
		end
		st.thigh = (knee.C0.Position - hip.C1.Position).Magnitude
		st.shin = (ankle.C0.Position - knee.C1.Position).Magnitude
		poseState[char] = st
	end
	st.alpha = damp(st.alpha, target, 14, dt)
	local a = st.alpha
	if a < 0.01 then
		return
	end
	local h, k = CROUCH_HIP * a, CROUCH_KNEE * a
	-- sink the body by exactly how much shorter the bent legs are, so the feet stay on the floor
	local drop = st.thigh * (1 - math.cos(h)) + st.shin * (1 - math.cos(h + k))
	offsetJoint(st, st.root, CFrame.new(0, -drop, 0), true)
	if st.waist then
		offsetJoint(st, st.waist, CFrame.Angles(CROUCH_LEAN * a, 0, 0))
	end
	for _, leg in ipairs(st.legs) do
		if leg[1] and leg[2] and leg[3] then
			offsetJoint(st, leg[1], CFrame.Angles(h, 0, 0))
			offsetJoint(st, leg[2], CFrame.Angles(k, 0, 0))
			offsetJoint(st, leg[3], CFrame.Angles(-(h + k), 0, 0)) -- keeps the soles flat
		end
	end
end

local function poseAllCrouchers(dt)
	for _, plr in ipairs(Players:GetPlayers()) do
		local char = plr.Character
		if char and char.Parent then
			local target = (plr == player) and crouchAlpha or (char:GetAttribute("Crouching") and 1 or 0)
			poseCrouch(char, target, dt)
		end
	end
end

--// RENDER HOOKS ------------------------------------------------
-- Roblox's camera reads the camera's current view every frame to work out where
-- you are looking. If our tilt were left on it, it would be added to again and
-- again and the view would drift. So: take the tilt off just BEFORE the camera
-- runs, then put the new tilt on just AFTER it.
pcall(function()
	RunService:UnbindFromRenderStep("SpinetinglerSprintPre")
end)
pcall(function()
	RunService:UnbindFromRenderStep("SpinetinglerSprint")
end)

RunService:BindToRenderStep("SpinetinglerSprintPre", Enum.RenderPriority.Camera.Value - 1, function()
	if tiltApplied then
		tiltApplied = false
		local cam = workspace.CurrentCamera
		cam.CFrame = cam.CFrame * lastTilt:Inverse()
	end
end)

RunService:BindToRenderStep("SpinetinglerSprint", Enum.RenderPriority.Camera.Value + 1, function(dt)
	step(math.min(dt, 0.05))
	poseAllCrouchers(math.min(dt, 0.05))
end)