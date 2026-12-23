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

	SLIDE + BUNNY HOP (v6):
	- A slide scrapes over the gravel (a looped scrape that fades and drops in pitch as you slow),
	  your body drops into a real slide pose (lead leg out, trailing leg tucked, leaning back; every
	  player sees it through the "Sliding" character attribute), and the view rolls, shudders with
	  the ground and widens.
	- Jump out of a slide and you keep its speed. Jump again the moment you land (hold Space) and
	  every hop adds speed (HOP_GAIN, HOP_ADD) up to HOP_MAX; land with C held to slide again at that
	  speed. Miss the hop window and the extra speed bleeds off smoothly instead of stopping dead.
	- At speed: running into a wall square-on stops the hop; at an angle you glance along it.
	  Bumps don't count as hops (you must actually jump), and you can't trip over at speed.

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
local SPRINT_PAD = Enum.KeyCode.ButtonL3 -- controller: click the left stick to sprint (until you stop running forward)
local CROUCH_PAD = Enum.KeyCode.ButtonB -- controller: hold B to crouch (press it while sprinting to slide)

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
local SLIDE_TILT = 8 -- degrees the view rolls during a slide
local SLIDE_FOV = 14 -- extra field of view during a slide
local SLIDE_COOLDOWN = 0.45
local SLIDE_STAMINA -- (stamina per slide: ReplicatedStorage.StaminaConfig DASH_COST)
local SLIDE_JUMP_DRAG = 0.06 -- jumping out of a slide keeps its speed in the air; this share is lost per second
local SLIDE_JUMP_STEER = 2.5 -- how quickly you can turn in the air after a slide jump
local SLIDE_SHAKE = 0.35 -- degrees the view shudders over the ground at full slide speed
local SLIDE_SCRAPE_ID = "rbxassetid://9114658419" -- the gravel scrape looped under a slide (Pro Sound Effects)
local SLIDE_SCRAPE_VOLUME = 0.6

-- Bunny hopping (jumping again the moment you land after a slide jump)
local HOP_FIRST_GAIN = 1.06 -- jumping out of a slide multiplies its speed by this
local HOP_GAIN = 1.12 -- every hop after that multiplies your speed by this...
local HOP_ADD = 3 -- ...and adds this
local HOP_MAX = 84 -- the fastest bunny hopping can take you (sprint is 38, a slide starts at 54)
local HOP_WINDOW = 0.16 -- seconds after landing in which a jump still counts as a hop
local HOP_BLEED = 3 -- once you stop hopping, how quickly the extra speed bleeds away (higher = quicker)
local HOP_FOV = 16 -- extra field of view at HOP_MAX

-- Stamina syringe (picked up in the tomb, equipped and clicked)
local SYRINGE_BOOST_TIME = 3 -- seconds the boost lasts
local SYRINGE_SPEED_BONUS = 7 -- extra studs/second during the boost
local SYRINGE_FOV = 6 -- extra field of view during the boost
-- (it also refills stamina completely, and stamina does not drain during the boost)

-- Stamina: the numbers live in ReplicatedStorage.StaminaConfig (change them there)
local StaminaConfig = require(game:GetService("ReplicatedStorage"):WaitForChild("StaminaConfig"))
local AxeConfig = require(game:GetService("ReplicatedStorage"):WaitForChild("AxeConfig")) -- (blocking slows you: BLOCK_WALK_SPEED)
local MAD_SPEED = require(game:GetService("ReplicatedStorage"):WaitForChild("AsperConfig")).MAD_SPEED
local STAMINA_ENABLED = StaminaConfig.ENABLED
local MAX_STAMINA = StaminaConfig.MAX_STAMINA
local DRAIN = StaminaConfig.SPRINT_DRAIN -- per second while sprinting
local REGEN = StaminaConfig.REGEN -- per second while resting
local REGEN_DELAY = StaminaConfig.REGEN_DELAY -- seconds after sprinting before it recovers
local EXHAUST_RECOVER = StaminaConfig.EXHAUST_RECOVER -- once exhausted, sprinting returns at this much

-- The Scout's class (ReplicatedStorage.ClassConfig: staminaMax / staminaRegen) raises the maximum and
-- the recovery. The server sets the player's "Class"; this only tunes your own bar.
local ClassConfig = require(game:GetService("ReplicatedStorage"):WaitForChild("ClassConfig"))
-- Modifications (ReplicatedStorage.ModificationConfig, switched on by the server's ModService):
--   Chest tier 1+  +20 maximum stamina, on top of the class (Scout 120 + 20 = 140)
--   Chest tier 2+  the oxygen tank refills stamina (the server bumps the player's OxygenUsed)
--   Legs tier 1+   you may slide at all
--   Legs tier 2+   the boost launches you (the server bumps the player's BoostAt)
local ModificationConfig = require(game:GetService("ReplicatedStorage"):WaitForChild("ModificationConfig"))
-- Difficulty (ReplicatedStorage.DifficultyConfig, voted on the street): multiplies the maximum, the
-- recovery, the drain and the slide cost AFTER the class and the chest (so it stacks with both), with
-- floors (DifficultyConfig MIN_*) so a full bar always gets you somewhere. Worked out again from the
-- base numbers every time, so it never stacks up on a respawn.
local DifficultyConfig = require(game:GetService("ReplicatedStorage"):WaitForChild("DifficultyConfig"))
local QuotaConfig = require(game:GetService("ReplicatedStorage"):WaitForChild("QuotaConfig")) -- (heavy loot slows you: carrySpeed)
local function applyClassStamina()
	local oldMax = MAX_STAMINA
	local me = game:GetService("Players").LocalPlayer
	MAX_STAMINA, REGEN = ClassConfig.stamina(me:GetAttribute("Class"), StaminaConfig.MAX_STAMINA, StaminaConfig.REGEN)
	if ModificationConfig.equippedTier(me, "chest") >= 1 then
		MAX_STAMINA += ModificationConfig.byId.chest.tiers[1].staminaBonus
	end
	MAX_STAMINA, REGEN, DRAIN, SLIDE_STAMINA = DifficultyConfig.stamina(MAX_STAMINA, REGEN, StaminaConfig.SPRINT_DRAIN, StaminaConfig.DASH_COST)
	return oldMax
end
local function canSlide()
	return ModificationConfig.equippedTier(game:GetService("Players").LocalPlayer, "legs") >= 1
end
applyClassStamina()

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

-- HEAVY LOOT: everything you carry with a Weight slows walking and sprinting (QuotaConfig.carrySpeed);
-- a teammate on their feet within HELP_RANGE takes half of it (carrying the statue together)
local weightMult = 1
task.spawn(function()
	while true do
		task.wait(0.25)
		local weight = 0
		for _, c in ipairs({ player:FindFirstChildOfClass("Backpack"), player.Character }) do
			for _, t in ipairs(c and c:GetChildren() or {}) do
				local w = t:IsA("Tool") and t:GetAttribute("Weight")
				if type(w) == "number" then
					weight += w
				end
			end
		end
		local helped = false
		local me = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		if weight > 0 and me then
			for _, other in ipairs(Players:GetPlayers()) do
				local oc = other ~= player and other.Character
				local ohrp = oc and oc:FindFirstChild("HumanoidRootPart")
				if ohrp and not oc:GetAttribute("Downed") and (ohrp.Position - me.Position).Magnitude <= QuotaConfig.HELP_RANGE then
					helped = true
					break
				end
			end
		end
		weightMult = QuotaConfig.carrySpeed(weight, helped)
	end
end)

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
local function onStaminaChange()
	local oldMax = applyClassStamina()
	stamina = math.clamp(stamina / oldMax * MAX_STAMINA, 0, MAX_STAMINA) -- (keeps the bar at the same fill)
end
game:GetService("Players").LocalPlayer:GetAttributeChangedSignal("Class"):Connect(onStaminaChange)
game:GetService("Players").LocalPlayer:GetAttributeChangedSignal("Mod_chest"):Connect(onStaminaChange)
game:GetService("ReplicatedStorage"):GetAttributeChangedSignal("Difficulty"):Connect(onStaminaChange)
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
local carrySpeed, carryDir = 0, Vector3.zero -- momentum kept from a slide jump / bunny hops
local landT = nil -- seconds since touching down while carrying hop speed (nil = in the air)
local hopCount = 0
local tripOff = false -- FallingDown/Ragdoll switched off by us while moving fast
local sentSliding = false
local shakeT = 0
local crouchWasDown = false
local sentCrouch = false -- what the server was last told (so other players see the pose)
local sentSlideToServer = false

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
	landT, hopCount, tripOff = nil, 0, false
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

-- The oxygen tank (Chest modification): the server approved it, refill completely
player:GetAttributeChangedSignal("OxygenUsed"):Connect(function()
	stamina = MAX_STAMINA
	exhausted = false
	regenTimer = 0
end)

-- The boost (Legs modification): the server approved it. A launch forward and a little up, carried
-- through the air like a slide jump; land holding C to slide on with the speed.
local boostGrace = 0 -- (just after launching you're still on the floor: that isn't a landing)
player:GetAttributeChangedSignal("BoostAt"):Connect(function()
	local def = ModificationConfig.activeTier("legs", ModificationConfig.equippedTier(player, "legs"))
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not (def and hum and hrp) or hum.Health <= 0 then
		return
	end
	local look = workspace.CurrentCamera.CFrame.LookVector
	local dir = Vector3.new(look.X, 0, look.Z)
	dir = dir.Magnitude > 0.05 and dir.Unit or Vector3.new(hrp.CFrame.LookVector.X, 0, hrp.CFrame.LookVector.Z).Unit
	slideT = 0
	carrySpeed, carryDir = math.min(HOP_MAX, def.speed), dir
	landT, hopCount = nil, 1
	boostGrace = os.clock() + 0.25
	hum:ChangeState(Enum.HumanoidStateType.Jumping)
	hrp.AssemblyLinearVelocity = dir * carrySpeed + Vector3.new(0, def.lift, 0)
	kickVel -= 40
end)

-- The Demon has got up behind you (EncounterAI): a full bar, and it doesn't drain until this server time
local adrenalineUntil = 0
player:GetAttributeChangedSignal("Adrenaline"):Connect(function()
	local at = player:GetAttribute("Adrenaline")
	adrenalineUntil = type(at) == "number" and at or 0
	if adrenalineUntil > 0 then
		stamina = MAX_STAMINA
		exhausted = false
		regenTimer = 0
	end
end)

-- The server bumps this attribute when a stamina syringe is used
player:GetAttributeChangedSignal("SyringeUsed"):Connect(function()
	stamina = MAX_STAMINA
	exhausted = false
	regenTimer = 0
	boostUntil = os.clock() + SYRINGE_BOOST_TIME
end)

--// INPUT -------------------------------------------------------
-- Read straight from the keyboard, so nothing in Roblox can swallow the key
local padSprint = false -- controller sprint is a toggle (holding a stick click while steering is awkward)
UserInputService.InputBegan:Connect(function(input)
	if input.KeyCode == SPRINT_PAD then
		padSprint = not padSprint
	end
end)
-- Phones: a SPRINT button (a toggle, like the controller: off again when you stop running forward)
-- and a CROUCH button (hold; tap it while sprinting to slide), from ReplicatedStorage.TouchControls
local TouchControls = require(game:GetService("ReplicatedStorage"):WaitForChild("TouchControls"))
local touchCrouch = false
local sprintButton = TouchControls.add("Sprint", {
	label = "SPRINT",
	slot = "sprint",
	onDown = function()
		padSprint = not padSprint
	end,
})
TouchControls.add("Crouch", {
	label = "CROUCH",
	slot = "crouch",
	hold = true,
	onDown = function()
		touchCrouch = true
	end,
	onUp = function()
		touchCrouch = false
	end,
})
local function padDown(key)
	for _, pad in ipairs(UserInputService:GetConnectedGamepads()) do
		if UserInputService:IsGamepadButtonDown(pad, key) then
			return true
		end
	end
	return false
end

local function sprintHeld()
	return (UserInputService:IsKeyDown(SPRINT_KEY) or padSprint) and UserInputService:GetFocusedTextBox() == nil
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
	return touchCrouch or padDown(CROUCH_PAD)
end

-- one-shot sounds from SpinetinglerSFX ("slideStart", "hopLand")
local function sfx(kind)
	local s = player:FindFirstChild("PlayerScripts") and player.PlayerScripts:FindFirstChild("SpinetinglerSFX")
	local ev = s and s:FindFirstChild("Play")
	if ev then
		ev:Fire(kind, hrp and hrp.Position)
	end
end

-- the gravel scrape under a slide: looped, its volume and pitch follow the slide's speed
local scrape = Instance.new("Sound")
scrape.Name = "SlideScrape"
scrape.SoundId = SLIDE_SCRAPE_ID
scrape.Looped = true
scrape.Volume = 0
scrape.Parent = game:GetService("SoundService")
local function updateScrape(amount, speedFrac)
	if amount > 0.02 then
		scrape.Volume = SLIDE_SCRAPE_VOLUME * amount * (0.35 + 0.65 * speedFrac)
		scrape.PlaybackSpeed = 0.78 + 0.4 * speedFrac
		if not scrape.IsPlaying then
			scrape.TimePosition = math.random() * 1.5 -- (never the same stretch of gravel twice)
			scrape:Play()
		end
	elseif scrape.IsPlaying then
		scrape:Stop()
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
		landT, hopCount = nil, 0
		updateScrape(0, 0)
		if tripOff and alive then
			tripOff = false
			hum:SetStateEnabled(Enum.HumanoidStateType.FallingDown, true)
			hum:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, true)
		end
		sentSlideToServer = false
		if player:GetAttribute("Sliding") then
			player:SetAttribute("Sliding", nil)
		end
		if player:GetAttribute("Crouching") then
			player:SetAttribute("Crouching", nil)
		end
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
	if not forwardish then
		padSprint = false -- (the controller / touch sprint switches off when you stop running forward)
	end
	if sprintButton.active ~= padSprint then
		sprintButton:setActive(padSprint)
	end

	-- "On the ground" ignores brief bumps, so the bob doesn't stutter over small steps
	if hum.FloorMaterial ~= Enum.Material.Air then
		airTime = 0
	else
		airTime += dt
	end
	local onGround = airTime < 0.12

	-- Sprint + stamina
	local crouchDown = crouchHeld()
	local blocking = player:GetAttribute("AxeBlocking") == true -- (the axe guard is up: SpinetinglerAxe)
	local crouchPressed = crouchDown and not crouchWasDown and not blocking
	crouchWasDown = crouchDown
	local wantSprint = sprintHeld() and forwardish and not crouchDown and not blocking and slideT <= 0 and (not STAMINA_ENABLED or (not exhausted and stamina > 0))
	if wantSprint and not wasSprinting then
		kickVel -= 20 * SPRINT_KICK
	end
	wasSprinting = wantSprint
	if STAMINA_ENABLED then
		if wantSprint then
			if os.clock() >= boostUntil and workspace:GetServerTimeNow() >= adrenalineUntil then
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
	-- driven insane by Asper (AsperAI): everything you do is this much slower. Worked out afresh every frame, so it can't add up or stick
	local slow = player:GetAttribute("AsperMad") and MAD_SPEED or 1

	local base = exhausted and WALK_SPEED * 0.85 or WALK_SPEED
	boostAlpha = damp(boostAlpha, os.clock() < boostUntil and 1 or 0, 10, dt)
	-- Filtered ground speed, so collisions and bumps can't jerk the bob
	local vel = hrp.AssemblyLinearVelocity
	local flat = Vector3.new(vel.X, 0, vel.Z).Magnitude

	-- Slide: press crouch while running fast
	-- Landing from a slide jump / hop with crouch held goes straight into another slide at the kept speed
	local grounded = hum.FloorMaterial ~= Enum.Material.Air -- (not the forgiving onGround: this must be exact)
	local chain = carrySpeed > 0 and grounded and crouchDown and not blocking and os.clock() >= boostGrace
	if (crouchPressed or chain) and canSlide() and slideT <= 0 and onGround and flat > SPRINT_SPEED * 0.6
		and (chain or os.clock() - lastSlide > SLIDE_COOLDOWN) and (not STAMINA_ENABLED or chain or stamina >= SLIDE_STAMINA) then
		slideT = SLIDE_TIME
		lastSlide = os.clock()
		slideDir = Vector3.new(vel.X, 0, vel.Z).Unit
		slideStart = chain and math.clamp(carrySpeed, CROUCH_SPEED, HOP_MAX) or SLIDE_SPEED + SYRINGE_SPEED_BONUS * boostAlpha
		carrySpeed, landT = 0, nil
		slideSide = moveDir:Dot(cam.CFrame.RightVector) < 0 and 1 or -1
		if STAMINA_ENABLED and not chain then -- (chaining hops into slides is free: you earned that speed)
			stamina = math.max(0, stamina - SLIDE_STAMINA)
			regenTimer = REGEN_DELAY
		end
		kickVel -= 30
		sfx("slideStart")
	end
	local sliding = slideT > 0
	if sliding and hum.FloorMaterial == Enum.Material.Air and vel.Y > 1 then
		-- jumped out of the slide (caught the instant you leave the floor): keep its speed through the air
		local k = math.clamp(slideT / SLIDE_TIME, 0, 1) ^ 0.7
		carrySpeed = math.min(HOP_MAX, (CROUCH_SPEED + (slideStart - CROUCH_SPEED) * k) * HOP_FIRST_GAIN) * slow
		carryDir = slideDir
		slideT = 0
		sliding = false
		hopCount, landT = 1, nil
	end

	-- Bunny hopping: touch down, then leave the floor again within HOP_WINDOW by jumping = a hop
	if carrySpeed > 0 and not sliding and os.clock() >= boostGrace then
		if grounded then
			if not landT then
				landT = 0
				sfx("hopLand")
				landVel -= 1.2 + 0.02 * carrySpeed -- a little dip in the view as you land
			else
				landT += dt
			end
			if landT > HOP_WINDOW then
				-- missed it: back to running, the extra speed bleeds off (below) instead of stopping dead
				hum.WalkSpeed = carrySpeed
				carrySpeed, landT, hopCount = 0, nil, 0
			end
		elseif landT then
			if vel.Y > 5 then
				-- jumped again in time (a bump or a step down doesn't count: you have to jump)
				carrySpeed = math.min(HOP_MAX * slow, carrySpeed * HOP_GAIN + HOP_ADD)
				hopCount += 1
				kickVel -= 6
			end
			landT = nil
		end
	end

	if sliding then
		slideT -= dt
		local k = math.clamp(slideT / SLIDE_TIME, 0, 1) ^ 0.7 -- fast at first, easing out
		local speed = (CROUCH_SPEED + (slideStart - CROUCH_SPEED) * k) * slow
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
		-- in the air (or the instant after landing) during a slide jump / hop: momentum, with a little steering
		if moving then
			local want = Vector3.new(moveDir.X, 0, moveDir.Z).Unit
			local turned = carryDir:Lerp(want, math.min(1, SLIDE_JUMP_STEER * dt))
			if turned.Magnitude > 0.05 then -- (pressing straight back would cancel it out)
				carryDir = turned.Unit
			end
		end
		carrySpeed *= 1 - SLIDE_JUMP_DRAG * dt
		-- walls: look ahead at chest and knee height. Square-on stops the hop, at an angle you glance off
		local params = RaycastParams.new()
		params.FilterDescendantsInstances = { hrp.Parent }
		local reach = carrySpeed * dt + 1.6
		for _, h in ipairs({ 0.5, -hum.HipHeight * 0.6 }) do
			local hit = workspace:Raycast(hrp.Position + Vector3.new(0, h, 0), carryDir * reach, params)
			if hit and math.abs(hit.Normal.Y) < 0.5 and hit.Instance.CanCollide then
				local n = Vector3.new(hit.Normal.X, 0, hit.Normal.Z).Unit
				local into = -carryDir:Dot(n)
				if into > 0.75 then
					carrySpeed = 0
				else
					local along = carryDir - n * carryDir:Dot(n)
					if along.Magnitude > 0.05 then
						carryDir = along.Unit
					end
					carrySpeed *= 1 - math.max(0, into) * 0.6
				end
				break
			end
		end
		if carrySpeed > 0 then
			hum.WalkSpeed = carrySpeed
			hrp.AssemblyLinearVelocity = Vector3.new(carryDir.X * carrySpeed, vel.Y, carryDir.Z * carrySpeed)
		else
			-- stopped by a wall: no leftover speed to zoom off with when you turn
			landT, hopCount = nil, 0
			hum.WalkSpeed = math.min(hum.WalkSpeed, SPRINT_SPEED)
		end
	else
		local target = (base + (SPRINT_SPEED - base) * eased) * weightMult + SYRINGE_SPEED_BONUS * boostAlpha
		if crouchDown then
			target = CROUCH_SPEED
		end
		if blocking then
			target = math.min(target, AxeConfig.BLOCK_WALK_SPEED)
		end
		target *= slow
		-- extra speed left over from hopping bleeds away smoothly; anything else follows quickly
		hum.WalkSpeed = damp(hum.WalkSpeed, target, hum.WalkSpeed > target + 1 and HOP_BLEED or 20, dt)
	end

	-- at speed you can't trip over (a stumble at 80 studs/s would fling you); given back afterwards
	local fast = sliding or carrySpeed > 0 or hum.WalkSpeed > SPRINT_SPEED + 4
	if fast ~= tripOff then
		tripOff = fast
		hum:SetStateEnabled(Enum.HumanoidStateType.FallingDown, not fast)
		hum:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, not fast)
	end
	if sliding ~= sentSliding then
		sentSliding = sliding
		player:SetAttribute("Sliding", sliding or nil) -- (read by SpinetinglerAxe on this screen)
	end
	-- (crouched on your feet, not sliding: SpinetinglerAxe's low carry; no wait for the server's echo)
	local crouchedNow = (crouchDown and not sliding) or nil
	if player:GetAttribute("Crouching") ~= crouchedNow then
		player:SetAttribute("Crouching", crouchedNow)
	end
	crouchAlpha = damp(crouchAlpha, (crouchDown or sliding) and 1 or 0, 14, dt)
	if (crouchDown or sliding) ~= sentCrouch or sliding ~= sentSlideToServer then
		sentCrouch = crouchDown or sliding
		sentSlideToServer = sliding
		local remote = game:GetService("ReplicatedStorage"):FindFirstChild("SetCrouch")
		if remote then
			remote:FireServer(sentCrouch, sliding)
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
	local hopFrac = math.clamp((math.max(carrySpeed, sliding and hum.WalkSpeed or 0) - SPRINT_SPEED) / (HOP_MAX - SPRINT_SPEED), 0, 1)
	fov = damp(fov, BASE_FOV + (SPRINT_FOV - BASE_FOV) * eased + SYRINGE_FOV * boostAlpha + SLIDE_FOV * slideAlpha + HOP_FOV * hopFrac - kick * 0.6, sliding and 9 or 5, dt)
	local slideFrac = sliding and math.clamp((hum.WalkSpeed - CROUCH_SPEED) / (SLIDE_SPEED - CROUCH_SPEED), 0, 1) or 0
	updateScrape(slideAlpha * (grounded and 1 or 0.3), slideFrac)
	shakeT += dt * (8 + 22 * slideFrac)
	local shake = math.rad(SLIDE_SHAKE) * slideAlpha * slideFrac
	cam.FieldOfView = fov

	-- Remember the tilt so it can be taken off again before the camera updates next frame
	lastTilt = CFrame.Angles(
		sPitch + breathY * 0.6 - math.rad(SPRINT_DIP) * eased + math.rad(kick) + inertiaPitch + math.noise(shakeT, 1.3) * shake + math.rad(2) * slideAlpha,
		sYaw + math.noise(shakeT, 5.1) * shake * 0.5,
		sRoll + lean + inertiaRoll + math.rad(SLIDE_TILT) * slideAlpha * slideSide + math.noise(shakeT, 9.7) * shake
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
-- The slide pose (every player sees it, from the "Sliding" attribute): the right leg shoots out in
-- front nearly straight, the left folds under, the body leans back and sinks by SLIDE_DROP studs.
local SLIDE_LEGS = { { hip = 1.45, knee = -0.25 }, { hip = 0.35, knee = -2.3 } } -- right, left
local SLIDE_LEAN, SLIDE_DROP = 0.55, 1.75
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

local function poseCrouch(char, target, slideTarget, dt)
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
	st.slide = damp(st.slide or 0, slideTarget, slideTarget > 0.5 and 16 or 8, dt)
	local a, sl = st.alpha, st.slide
	if a < 0.01 and sl < 0.01 then
		return
	end
	local h, k = CROUCH_HIP * a, CROUCH_KNEE * a
	-- sink the body by exactly how much shorter the bent legs are, so the feet stay on the floor
	local drop = st.thigh * (1 - math.cos(h)) + st.shin * (1 - math.cos(h + k))
	drop += (SLIDE_DROP - drop) * sl
	offsetJoint(st, st.root, CFrame.new(0, -drop, 0), true)
	if st.waist then
		offsetJoint(st, st.waist, CFrame.Angles(CROUCH_LEAN * a * (1 - sl) + SLIDE_LEAN * sl, 0, 0))
	end
	for i, leg in ipairs(st.legs) do
		if leg[1] and leg[2] and leg[3] then
			local sh, sk = SLIDE_LEGS[i].hip, SLIDE_LEGS[i].knee
			local lh = h + (sh - h) * sl
			local lk = k + (sk - k) * sl
			offsetJoint(st, leg[1], CFrame.Angles(lh, 0, 0))
			offsetJoint(st, leg[2], CFrame.Angles(lk, 0, 0))
			-- soles flat when crouching; when sliding the lead foot points up, heel on the ground
			offsetJoint(st, leg[3], CFrame.Angles(-(lh + lk) * (1 - 0.6 * sl), 0, 0))
		end
	end
end

local function poseAllCrouchers(dt)
	for _, plr in ipairs(Players:GetPlayers()) do
		local char = plr.Character
		if char and char.Parent then
			local target = (plr == player) and crouchAlpha or (char:GetAttribute("Crouching") and 1 or 0)
			local slide = (plr == player) and slideAlpha or (char:GetAttribute("Sliding") and 1 or 0)
			poseCrouch(char, target, slide, dt)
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