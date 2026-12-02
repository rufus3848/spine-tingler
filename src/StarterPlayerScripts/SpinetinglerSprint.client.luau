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

local WALK_SPEED = 9
local SPRINT_SPEED = 33
local SPRINT_RAMP_TIME = 0.5 -- seconds to go from walking to full sprint (and back)

-- Stamina syringe (picked up in the tomb, equipped and clicked)
local SYRINGE_BOOST_TIME = 3 -- seconds the boost lasts
local SYRINGE_SPEED_BONUS = 7 -- extra studs/second during the boost
local SYRINGE_FOV = 6 -- extra field of view during the boost
-- (it also refills stamina completely, and stamina does not drain during the boost)

-- Stamina
local STAMINA_ENABLED = true
local MAX_STAMINA = 120
local DRAIN = 10 -- per second while sprinting
local REGEN = 15 -- per second while resting
local REGEN_DELAY = 1.2 -- seconds after sprinting before it recovers
local EXHAUST_RECOVER = 30 -- once exhausted, sprinting returns at this much

-- Camera
local BASE_FOV = 75
local SPRINT_FOV = 90
local SPRINT_DIP = 0.35 -- degrees the view dips forward while sprinting

-- Head bob. y/x are in studs, roll/pitch in degrees.
local BOB = {
	walk = { y = 0.05, x = 0.035, roll = 0.4, pitch = 0.25, yaw = 0.25 },
	sprint = { y = 0.15, x = 0.1, roll = 1.1, pitch = 0.8, yaw = 0.7 },
}
-- Studs travelled per full bob cycle (one left step + one right step). It lengthens
-- as you speed up, like a real stride, so sprinting never turns into a frantic buzz.
local WALK_STRIDE = 7
local SPRINT_STRIDE = 15

local SPRINT_KICK = 1 -- the quick dip of the view when a sprint starts (0 = off)
local INERTIA = 1 -- speeding up pushes the view back, stopping hard pitches it forward (0 = off)
local ARM_PUMP = 0.5 -- exaggerates your arms' swing while sprinting (0 = off)
local PANTING = true -- heavy breathing sway when stamina is low
local LEAN = 1 -- degrees of tilt when strafing
local BREATHING = false
local OUTPUT_SMOOTHING = 7 -- how strongly the camera movement is filtered (higher = tighter)

-- Optional: custom sprint animation id, e.g. "rbxassetid://1234567890"
local SPRINT_ANIMATION_ID = ""
--// END CONFIG --------------------------------------------------

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local function damp(current, target, rate, dt)
	return current + (target - current) * (1 - math.exp(-rate * dt))
end

--// STAMINA BAR -------------------------------------------------
local old = playerGui:FindFirstChild("SpinetinglerSprintUI")
if old then
	old:Destroy()
end

local gui = Instance.new("ScreenGui")
gui.Name = "SpinetinglerSprintUI"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 9
gui.Parent = playerGui

local barBack = Instance.new("Frame")
barBack.AnchorPoint = Vector2.new(0.5, 1)
barBack.Position = UDim2.new(0.5, 0, 1, -34)
barBack.Size = UDim2.fromOffset(220, 5)
barBack.BackgroundColor3 = Color3.new(0, 0, 0)
barBack.BackgroundTransparency = 1
barBack.BorderSizePixel = 0
barBack.Parent = gui

local barFill = Instance.new("Frame")
barFill.Size = UDim2.fromScale(1, 1)
barFill.BackgroundColor3 = Color3.fromRGB(225, 225, 225)
barFill.BackgroundTransparency = 1
barFill.BorderSizePixel = 0
barFill.Parent = barBack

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

--// UPDATE ------------------------------------------------------
local function updateBar(dt, show)
	uiAlpha = damp(uiAlpha, show and 1 or 0, 6, dt)
	barBack.BackgroundTransparency = 1 - 0.55 * uiAlpha
	barFill.BackgroundTransparency = 1 - 0.9 * uiAlpha
	barFill.Size = UDim2.fromScale(math.clamp(stamina / MAX_STAMINA, 0, 1), 1)
	barFill.BackgroundColor3 = exhausted and Color3.fromRGB(190, 30, 30)
		or (boostAlpha > 0.05 and Color3.fromRGB(120, 255, 150) or Color3.fromRGB(225, 225, 225))
end

local function step(dt)
	t += dt
	local cam = workspace.CurrentCamera
	local menuOpen = playerGui:FindFirstChild("SpinetinglerMenu") ~= nil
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
	local wantSprint = sprintHeld() and forwardish and (not STAMINA_ENABLED or (not exhausted and stamina > 0))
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
	hum.WalkSpeed = damp(hum.WalkSpeed, base + (SPRINT_SPEED - base) * eased + SYRINGE_SPEED_BONUS * boostAlpha, 20, dt)

	-- Filtered ground speed, so collisions and bumps can't jerk the bob
	local vel = hrp.AssemblyLinearVelocity
	local flat = Vector3.new(vel.X, 0, vel.Z).Magnitude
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
	local a = moveAlpha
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
	hum.CameraOffset = Vector3.new(sBobX, sBobY + breathY + land, 0)
	fov = damp(fov, BASE_FOV + (SPRINT_FOV - BASE_FOV) * eased + SYRINGE_FOV * boostAlpha - kick * 0.6, 4, dt)
	cam.FieldOfView = fov

	-- Remember the tilt so it can be taken off again before the camera updates next frame
	lastTilt = CFrame.Angles(
		sPitch + breathY * 0.6 - math.rad(SPRINT_DIP) * eased + math.rad(kick) + inertiaPitch,
		sYaw,
		sRoll + lean + inertiaRoll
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
end)
