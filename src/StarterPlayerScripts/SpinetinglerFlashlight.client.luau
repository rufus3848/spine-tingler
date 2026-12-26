--[[
	SPINETINGLER - Flashlight
	------------------------------------------------------------
	SETUP:
	1. Insert a LocalScript into StarterPlayer > StarterPlayerScripts.
	   (Preferably NOT StarterGui, which can restart the script on respawn.)
	2. Paste this entire file into it.
	3. Press Play. The flashlight is always on while you're alive.
	   The PRIEST (and nobody else: ClassConfig.canFlash) can press F to FLASH it: a blinding burst
	   (with a sound) that recharges. A flash into the brute's face blinds it.
	   The flash sound comes from SpinetinglerSFX (put your flash id there).

	The beam follows exactly where the player is looking.
	It is local to the player, so other players won't see the beam.
]]

--// CONFIG ------------------------------------------------------
local FLASH_KEY = Enum.KeyCode.F
local FLASH_PAD = Enum.KeyCode.ButtonY -- controller (Xbox Y)
local START_ON = true -- the light is always on while alive

-- The flash (F)
local FLASH_CHARGE_TIME = 0.32 -- seconds of charge-up in your flash sound before the bang (measured: it hits at ~0.32 s, peaks at ~0.4 s).
-- The light goes off exactly this long after pressing F. If the flash looks early,
-- raise it; if it looks late, lower it.
-- (how much brighter, wider and quicker to recharge a better flashlight is: ReplicatedStorage.EquipmentConfig.FLASH)
local BEAM_RECOVER = 1.2 -- seconds for the normal beam to come back to full after a flash
local FLASH_BRIGHTNESS = 60 -- beam brightness at the peak of the flash
local FLASH_ANGLE = 95 -- the beam widens this much during the flash
local FLASH_HOLD = 0.06 -- seconds at full power
local FLASH_FADE = 0.35 -- seconds to fade back to normal
local FLASH_SCREEN = 0.5 -- how white the screen goes (0 = none, 1 = fully white)
local FLASH_ROOM_LIGHT = 7 -- a burst of light all around you, not only in the beam
local RECHARGE_DIM = 0.45 -- right after a flash the beam drops to this fraction and recovers

local BRIGHTNESS = 3.4 -- the main beam (at NEAR_FULL studs and beyond)
local RANGE = 60 -- how far the beam reaches (studs). 60 is the most Roblox allows for a light.
local ANGLE = 42 -- cone width in degrees (max 180)

-- A tight, very bright hot spot in the middle of the beam (like a real torch's reflector)
local CORE_BRIGHTNESS = 2.4
local CORE_ANGLE = 17
-- The eye adjusts to a wall right in front of you: the beam eases down to NEAR_DIM as the thing it
-- lands on comes closer than NEAR_FULL studs, so nearby stone never burns out to white
local NEAR_FULL = 30
local NEAR_DIM = 0.3
-- A wide, dim halo around the beam (the spill light a real torch leaks)
local SPILL_BRIGHTNESS = 2
local SPILL_ANGLE = 96
local COLOR = Color3.fromRGB(255, 246, 228) -- neutral white, slightly warm

-- Light bouncing off whatever the beam hits, softly lighting the area around it
-- (this is what makes it look real instead of a cut-out circle)
local BOUNCE_BRIGHTNESS = 0.8
local BOUNCE_RANGE = 16

-- The torch is held in your right hand, below the camera, and aims at your crosshair.
-- Because it isn't at your eyes, shadows stretch and move as you walk around things.
local HAND_OFFSET = Vector3.new(0.75, -0.65, -0.4)
local SWAY = 0.012 -- hand shake / walking sway (radians)
local FLICKER = true -- every so often the bulb stutters for a moment

local SHADOWS = true -- the beam casts real shadows

-- Locks the camera to first person (only once the main menu is closed)
local LOCK_FIRST_PERSON = true

-- How much the beam trails behind when you turn (0 = rigid, higher = tighter).
-- A little lag makes the light feel like it's held in your hand.
local BEAM_LAG = 22

-- Optional click sound: paste an "rbxassetid://..." id between the quotes
local CLICK_SOUND_ID = ""
-- Layer 2 is darker: the torch's shares down there are ReplicatedStorage.DeepConfig.TORCH
--// END CONFIG --------------------------------------------------

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")

local player = Players.LocalPlayer

-- Tells the server when the light is switched on (this is what blinds the brute)
local flashRemote
task.spawn(function()
	flashRemote = game:GetService("ReplicatedStorage"):WaitForChild("FlashlightFlash", 15)
end)
local playerGui = player:WaitForChild("PlayerGui")
local UIState = require(game:GetService("ReplicatedStorage"):WaitForChild("UIState")) -- (only InGame shows the HUD)

-- Remove any leftover flashlight from a previous run of this script
local camera = workspace.CurrentCamera
local leftover = camera:FindFirstChild("FlashlightPart")
if leftover then
	leftover:Destroy()
end

-- Invisible part glued to the camera that carries the light
local part = Instance.new("Part")
part.Name = "FlashlightPart"
part.Size = Vector3.new(0.2, 0.2, 0.2)
part.Transparency = 1
part.Anchored = true
part.CanCollide = false
part.CanQuery = false
part.CanTouch = false
part.CastShadow = false
part.CFrame = camera.CFrame
part.Parent = camera

local spot = Instance.new("SpotLight")
spot.Face = Enum.NormalId.Front
spot.Angle = ANGLE
spot.Range = RANGE
spot.Brightness = BRIGHTNESS
spot.Color = COLOR
spot.Shadows = SHADOWS
spot.Enabled = START_ON
spot.Parent = part

local core = Instance.new("SpotLight")
core.Face = Enum.NormalId.Front
core.Angle = CORE_ANGLE
core.Range = RANGE
core.Brightness = CORE_BRIGHTNESS
core.Color = COLOR
core.Shadows = false
core.Enabled = START_ON
core.Parent = part
local spill = Instance.new("SpotLight")
spill.Face = Enum.NormalId.Front
spill.Angle = SPILL_ANGLE
spill.Range = 30
spill.Brightness = SPILL_BRIGHTNESS
spill.Color = COLOR
spill.Shadows = false
spill.Enabled = START_ON
spill.Parent = part

-- the bounce light sits where the beam lands
local bouncePart = part:Clone()
bouncePart.Name = "FlashlightBounce"
bouncePart:ClearAllChildren() -- (the copy brought the torch's own lamps: a second torch that jumped about wherever the beam landed)
bouncePart.Parent = camera
local bounce = Instance.new("PointLight")
bounce.Range = BOUNCE_RANGE
bounce.Brightness = 0
bounce.Color = COLOR
bounce.Shadows = false
bounce.Parent = bouncePart

-- everything else always follows the main beam's on/off state
spot:GetPropertyChangedSignal("Enabled"):Connect(function()
	core.Enabled = spot.Enabled
	spill.Enabled = spot.Enabled
	bounce.Enabled = spot.Enabled
end)

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.RespectCanCollide = false
local bounceAmt = 0 -- 0..1, how strongly the beam is landing on something close
local swayT = 0
local near = 1 -- NEAR_DIM..1, from how far away the beam lands
local aimDist = 20 -- how far off the crosshair's target is (eased: past the edge of a pillar it leaps from 3 studs to 60)
local reach = 1 -- how far out the hand is held: 1 = HAND_OFFSET, 0 = drawn in

local clickSound
if CLICK_SOUND_ID ~= "" then
	clickSound = Instance.new("Sound")
	clickSound.SoundId = CLICK_SOUND_ID
	clickSound.Volume = 0.6
	clickSound.Parent = part
end

-- Keep the light on the camera, even if the camera object gets replaced
-- Runs after the camera, the sprint effects and the brute-stare zoom, so the beam follows the final view
pcall(function()
	RunService:UnbindFromRenderStep("SpinetinglerFlashlight")
end)
RunService:BindToRenderStep("SpinetinglerFlashlight", Enum.RenderPriority.Camera.Value + 10, function(dt)
	local cam = workspace.CurrentCamera
	if part.Parent ~= cam then
		part.Parent = cam
	end
	if bouncePart.Parent ~= cam then
		bouncePart.Parent = cam
	end
	dt = math.min(dt, 0.05)
	local camCF = cam.CFrame
	local char = player.Character
	rayParams.FilterDescendantsInstances = char and { char, cam } or { cam }

	-- aim from the hand at whatever is under the crosshair, so the beam centre stays on it
	local aimHit = workspace:Raycast(camCF.Position, camCF.LookVector * 200, rayParams)
	aimDist += (math.clamp(aimHit and aimHit.Distance or RANGE, 3, RANGE) - aimDist) * (1 - math.exp(-7 * dt))
	local aimPoint = camCF.Position + camCF.LookVector * aimDist
	-- (never inside the wall you're brushing past: the beam would go out)
	local hand = camCF:VectorToWorldSpace(HAND_OFFSET)
	local wall = workspace:Raycast(camCF.Position, hand.Unit * (hand.Magnitude + 0.7), rayParams)
	reach += ((wall and math.clamp((wall.Distance - 0.7) / hand.Magnitude, 0, 1) or 1) - reach) * (1 - math.exp(-16 * dt))
	local handPos = camCF.Position + hand * reach

	-- the hand sways more while walking
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	local speed = hrp and Vector3.new(hrp.AssemblyLinearVelocity.X, 0, hrp.AssemblyLinearVelocity.Z).Magnitude or 0
	swayT += dt * (1 + speed * 0.35)
	local s = SWAY * (1 + speed * 0.08)
	local sway = CFrame.Angles(math.noise(swayT * 0.8, 1.7) * s, math.noise(swayT * 0.8, 9.2) * s, 0)
	local target = CFrame.lookAt(handPos, aimPoint) * sway

	if BEAM_LAG > 0 then
		-- position follows the hand exactly, only the aim trails slightly
		local alpha = 1 - math.exp(-BEAM_LAG * dt)
		part.CFrame = CFrame.new(target.Position) * part.CFrame.Rotation:Lerp(target.Rotation, alpha)
	else
		part.CFrame = target
	end

	-- bounce light: just in front of where the beam lands, brighter the closer the surface
	local hit = workspace:Raycast(part.Position, part.CFrame.LookVector * RANGE, rayParams)
	local want = 0
	local dist = hit and (hit.Position - part.Position).Magnitude or RANGE
	local wantNear = NEAR_DIM + (1 - NEAR_DIM) * math.clamp(dist / NEAR_FULL, 0, 1)
	near += (wantNear - near) * (1 - math.exp(-4 * dt))
	if hit then
		local d = (hit.Position - part.Position).Magnitude
		want = (1 - d / RANGE) ^ 1.5
		bouncePart.Position = bouncePart.Position:Lerp(hit.Position + hit.Normal * 1.6, 1 - math.exp(-14 * dt))
		local c = hit.Instance:IsA("BasePart") and hit.Instance.Color or COLOR
		bounce.Color = bounce.Color:Lerp(COLOR:Lerp(c, 0.45), 1 - math.exp(-8 * dt))
	end
	bounceAmt += (want - bounceAmt) * (1 - math.exp(-12 * dt))
end)

local function isAlive()
	local char = player.Character
	local humanoid = char and char:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil and humanoid.Health > 0
end

-- white-out overlay for the flash
local flashGui = playerGui:FindFirstChild("FlashlightFlashGui") or Instance.new("ScreenGui")
flashGui.Name = "FlashlightFlashGui"
flashGui.IgnoreGuiInset = true
flashGui.ResetOnSpawn = false
flashGui.DisplayOrder = 950
flashGui.Parent = playerGui
local whiteout = flashGui:FindFirstChild("White") or Instance.new("Frame")
whiteout.Name = "White"
whiteout.Size = UDim2.fromScale(1, 1)
whiteout.BackgroundColor3 = Color3.fromRGB(255, 250, 240)
whiteout.BackgroundTransparency = 1
whiteout.BorderSizePixel = 0
whiteout.Parent = flashGui

-- light that floods the whole room for an instant
local burst = Instance.new("PointLight")
burst.Range = 40
burst.Brightness = 0
burst.Color = COLOR
burst.Shadows = false
burst.Parent = part

local function playSfx(kind)
	local sfx = player:FindFirstChild("PlayerScripts") and player.PlayerScripts:FindFirstChild("SpinetinglerSFX")
	local ev = sfx and sfx:FindFirstChild("Play")
	if ev then
		ev:Fire(kind)
	end
end

-- 0 = normal, 1 = peak of the flash; recharge scales the normal beam after a flash
local flashAmt, recharge, lastFlash = 0, 1, -99
local lastPress = -99
-- the street shop's flashlight tier (player attribute GearFlash, 1 = the starting torch)
local EquipmentConfig = require(game:GetService("ReplicatedStorage"):WaitForChild("EquipmentConfig"))
local ClassConfig = require(game:GetService("ReplicatedStorage"):WaitForChild("ClassConfig"))
local function cooldown() -- (BruteAI checks the same)
	return EquipmentConfig.flash(player).recharge
end
-- a battery (LootTools) recharges the flash at once
player:GetAttributeChangedSignal("FlashRefillAt"):Connect(function()
	lastPress = -99
end)
local charging = false
local updateMeter -- (defined below, with the charge meter)
local rng = Random.new()
local flickerIn, flickerFor = rng:NextNumber(10, 25), 0
local DEEP = require(game:GetService("ReplicatedStorage"):WaitForChild("DeepConfig")).TORCH
local deep = 0 -- 0 the rest of the game .. 1 the Deep Catacombs (eased as you go down)
local function share(name)
	return 1 + (DEEP[name] - 1) * deep
end
RunService.RenderStepped:Connect(function(dt)
	local since = os.clock() - lastFlash
	if since < FLASH_HOLD then
		flashAmt = 1
	else
		flashAmt = math.max(0, 1 - (since - FLASH_HOLD) / FLASH_FADE)
	end
	recharge = math.min(1, RECHARGE_DIM + (1 - RECHARGE_DIM) * math.clamp((since - FLASH_HOLD) / BEAM_RECOVER, 0, 1))
	if updateMeter then
		updateMeter(dt)
	end
	local k = flashAmt * flashAmt
	-- an old bulb: now and then it stutters for a split second
	if FLICKER then
		flickerIn -= dt
		if flickerIn <= 0 then
			flickerFor = rng:NextNumber(0.15, 0.45)
			flickerIn = rng:NextNumber(18, 45)
		end
		if flickerFor > 0 then
			flickerFor -= dt
			recharge *= 1 - 0.6 * math.sin(math.pi * math.clamp(flickerFor / 0.45, 0, 1)) * (0.6 + 0.4 * math.noise(os.clock() * 14, 5)) -- (it sinks and comes back: no strobing)
		end
	end
	recharge *= player:GetAttribute("TorchShare") or 1 -- (AsperClient: what he leaves you of it)
	local tier = EquipmentConfig.flash(player)
	local tierLight, angle = tier.light, ANGLE + tier.wider
	deep += ((player:GetAttribute("Biome") == "Catacombs" and 1 or 0) - deep) * (1 - math.exp(-0.7 * dt))
	spot.Range, core.Range, spill.Range = RANGE * share("reach"), RANGE * share("reach"), 30 * share("reach")
	spot.Brightness = BRIGHTNESS * share("beam") * tierLight * recharge * near + (FLASH_BRIGHTNESS - BRIGHTNESS) * k
	core.Brightness = CORE_BRIGHTNESS * share("core") * tierLight * recharge * near + (FLASH_BRIGHTNESS - CORE_BRIGHTNESS) * k
	spill.Brightness = SPILL_BRIGHTNESS * share("spill") * recharge + 4 * k
	bounce.Brightness = BOUNCE_BRIGHTNESS * share("bounce") * bounceAmt * (recharge + 6 * k)
	spot.Angle = angle + (FLASH_ANGLE - angle) * k
	burst.Brightness = FLASH_ROOM_LIGHT * k
	whiteout.BackgroundTransparency = 1 - FLASH_SCREEN * k
end)

--// FLASH CHARGE METER ------------------------------------------
-- A small bar in the bottom-left corner: empties when you flash, refills over
-- cooldown() with a moving shine, and pops with a glow when it is ready again.
local TweenService = game:GetService("TweenService")
local meterGui = playerGui:FindFirstChild("FlashMeterGui") or Instance.new("ScreenGui")
meterGui.Name = "FlashMeterGui"
meterGui.IgnoreGuiInset = true
meterGui.ResetOnSpawn = false
meterGui.DisplayOrder = 8
meterGui:ClearAllChildren()
meterGui.Parent = playerGui

local holder = Instance.new("Frame")
holder.AnchorPoint = Vector2.new(0, 1)
holder.Position = UDim2.new(0, 28, 1, -30)
holder.Size = UDim2.fromOffset(160, 30)
holder.BackgroundTransparency = 1
holder.Parent = meterGui
local pop = Instance.new("UIScale")
pop.Parent = holder

-- (the look comes from ReplicatedStorage > HorrorUI: thin, sharp, the same family as the stamina bar)
local HorrorUI = require(game:GetService("ReplicatedStorage"):WaitForChild("HorrorUI"))
local UIC = HorrorUI.Colors
pop.Scale = 1
local fitScale = HorrorUI.autoScale(holder, 1080, 0.75, 1.4)
fitScale.Parent = nil
local function fit()
	-- (one UIScale does the pop, so the screen size goes into the frame's size and text sizes)
	local s = fitScale.Scale
	holder.Size = UDim2.fromOffset(160 * s, 30 * s)
	holder.Position = UDim2.new(0, 28 * s, 1, -30 * s)
end
fitScale:GetPropertyChangedSignal("Scale"):Connect(fit)

local function flashText()
	local pref = UserInputService.PreferredInput
	return pref == Enum.PreferredInput.Gamepad and "FLASH  [Y]" or pref == Enum.PreferredInput.Touch and "FLASH" or "FLASH  [F]"
end
local label = HorrorUI.label(holder, flashText(), HorrorUI.Fonts.tech, 10, UIC.text, {
	Size = UDim2.new(1, 0, 0.4, 0),
	TextScaled = true,
})
HorrorUI.make("UITextSizeConstraint", { MaxTextSize = 14 }, label)

local back = Instance.new("Frame")
back.Position = UDim2.fromScale(0, 0.62)
back.Size = UDim2.new(1, 0, 0.18, 0)
back.BackgroundColor3 = Color3.fromRGB(16, 10, 10)
back.BackgroundTransparency = 0.15
back.BorderSizePixel = 0
back.Parent = holder
HorrorUI.stroke(back, UIC.charcoal, 1)

local fill = Instance.new("Frame")
fill.Size = UDim2.fromScale(1, 1)
fill.BorderSizePixel = 0
fill.BackgroundColor3 = UIC.text
fill.Parent = back
fit()
local shine = Instance.new("UIGradient")
shine.Transparency = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0),
	NumberSequenceKeypoint.new(0.45, 0),
	NumberSequenceKeypoint.new(0.5, -0.6), -- (brighter band)
	NumberSequenceKeypoint.new(0.55, 0),
	NumberSequenceKeypoint.new(1, 0),
})
shine.Color = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(200, 200, 200)),
	ColorSequenceKeypoint.new(0.5, Color3.new(1, 1, 1)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(200, 200, 200)),
})
shine.Parent = fill
local glow = Instance.new("UIStroke")
glow.Color = UIC.bloodBright
glow.Thickness = 1.5
glow.Transparency = 1
glow.LineJoinMode = Enum.LineJoinMode.Miter
glow.Parent = back

local wasReady = true
local meterT = 0
updateMeter = function(dt)
	local menuOpen = not UIState.gameplay()
	holder.Visible = not menuOpen and isAlive() and ClassConfig.canFlash(player)
	meterT += dt
	local charge = math.clamp((os.clock() - lastPress) / cooldown(), 0, 1)
	local ready = charge >= 1 and not charging
	local eased = 1 - (1 - charge) ^ 2
	fill.Size = UDim2.fromScale(charging and 0 or math.max(eased, 0.001), 1)
	if ready then
		-- full: pale, with a soft breathing red edge
		fill.BackgroundColor3 = UIC.text
		glow.Transparency = 0.45 + 0.35 * (math.sin(meterT * 3) + 1) / 2
		shine.Offset = Vector2.new(-1, 0)
		label.TextTransparency = 0
	else
		-- charging: dark crimson that pales as it fills, with a shine sliding along it
		fill.BackgroundColor3 = UIC.crimson:Lerp(UIC.text, charge)
		glow.Transparency = 1
		shine.Offset = Vector2.new(((meterT * 0.8) % 2) - 1, 0)
		label.TextTransparency = 0.35
	end
	if ready and not wasReady then
		-- recharged: pop, flash the outline, say so
		label.Text = "FLASH READY"
		pop.Scale = 1.25
		TweenService:Create(pop, TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		glow.Transparency = 0
		task.delay(1.2, function()
			label.Text = flashText()
		end)
	elseif not ready and wasReady then
		label.Text = "RECHARGING"
	end
	wasReady = ready
end

local function flash()
	if not ClassConfig.canFlash(player) or charging or os.clock() - lastPress < cooldown() then
		return
	end
	lastPress = os.clock()
	charging = true
	playSfx("flash") -- starts with the charge-up
	if clickSound then
		clickSound:Play()
	end
	task.delay(FLASH_CHARGE_TIME, function()
		charging = false
		if not isAlive() then
			return
		end
		lastFlash = os.clock() -- the burst of light
		if flashRemote then
			flashRemote:FireServer(workspace.CurrentCamera.CFrame.LookVector, FLASH_CHARGE_TIME)
		end
	end)
end

UserInputService.InputBegan:Connect(function(input, processed)
	if processed or (input.KeyCode ~= FLASH_KEY and input.KeyCode ~= FLASH_PAD) then
		return
	end
	-- (Y also puts the Host's puzzle away, so it doesn't flash while you're in its game)
	if input.KeyCode == FLASH_PAD and player:GetAttribute("InPuzzle") then
		return
	end
	-- Ignore the key unless playing (loading screen, intro cutscene, fade-in, dead)
	if not UIState.gameplay() or not isAlive() then
		return
	end
	flash()
end)
-- Phones: a FLASH button (ReplicatedStorage.TouchControls), same rules as the key
require(game:GetService("ReplicatedStorage"):WaitForChild("TouchControls")).add("Flash", {
	label = "FLASH",
	slot = "flash",
	visible = function()
		return ClassConfig.canFlash(player)
	end,
	onDown = function()
		if UIState.gameplay() and isAlive() then
			flash()
		end
	end,
})

UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(function()
	if wasReady then
		label.Text = flashText()
	end
end)

-- Switch off on death and start fresh after respawning
local function onCharacter(char)
	spot.Enabled = START_ON and UIState.get() ~= UIState.Staging
	lastFlash = -99
	lastPress = -99
	local humanoid = char:WaitForChild("Humanoid", 10)
	if humanoid then
		humanoid.Died:Connect(function()
			spot.Enabled = false
		end)
	end
end

if player.Character then
	task.spawn(onCharacter, player.Character)
end

-- off on the Paris street (the staging area has its own lamps), back on when it's left
local wasStaging = false
UIState.changed(function(state)
	local staging = state == UIState.Staging
	if staging then
		spot.Enabled = false
	elseif wasStaging then
		spot.Enabled = START_ON and isAlive()
	end
	wasStaging = staging
end)
player.CharacterAdded:Connect(onCharacter)

-- First person lock. The mouse cursor is released while the main menu is open
-- so its buttons can be clicked, then locked once the game starts.
if LOCK_FIRST_PERSON then
	task.spawn(function()
		while true do
			-- the mouse is freed while the menu is open or while spectating (so the buttons can be clicked)
			local menuOpen = UIState.get() == UIState.Loading or player:GetAttribute("Spectating") == true
			local wanted = menuOpen and Enum.CameraMode.Classic or Enum.CameraMode.LockFirstPerson
			if player.CameraMode ~= wanted then
				player.CameraMode = wanted
			end
			task.wait(0.1)
		end
	end)
end