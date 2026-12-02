--[[
	SPINETINGLER - Flashlight
	------------------------------------------------------------
	SETUP:
	1. Insert a LocalScript into StarterPlayer > StarterPlayerScripts.
	   (Preferably NOT StarterGui, which can restart the script on respawn.)
	2. Paste this entire file into it.
	3. Press Play. The flashlight is always on while you're alive.
	   Press F to FLASH it: a blinding burst (with a sound) that recharges.
	   3 flashes into the monster's face within 5 seconds blind it.
	   The flash sound comes from SpinetinglerSFX (put your flash id there).

	The beam follows exactly where the player is looking.
	It is local to the player, so other players won't see the beam.
]]

--// CONFIG ------------------------------------------------------
local FLASH_KEY = Enum.KeyCode.F
local START_ON = true -- the light is always on while alive

-- The flash (F)
local FLASH_CHARGE_TIME = 0.32 -- seconds of charge-up in your flash sound before the bang (measured: it hits at ~0.32 s, peaks at ~0.4 s).
-- The light goes off exactly this long after pressing F. If the flash looks early,
-- raise it; if it looks late, lower it.
local FLASH_COOLDOWN = 1.1 -- seconds from one press until the next is allowed
local FLASH_BRIGHTNESS = 40 -- beam brightness at the peak of the flash
local FLASH_ANGLE = 95 -- the beam widens this much during the flash
local FLASH_HOLD = 0.06 -- seconds at full power
local FLASH_FADE = 0.35 -- seconds to fade back to normal
local FLASH_SCREEN = 0.5 -- how white the screen goes (0 = none, 1 = fully white)
local FLASH_ROOM_LIGHT = 7 -- a burst of light all around you, not only in the beam
local RECHARGE_DIM = 0.45 -- right after a flash the beam drops to this fraction and recovers

local BRIGHTNESS = 6 -- the wide beam (was 1.4)
local RANGE = 60 -- how far the beam reaches (studs). 60 is the most Roblox allows for a light.
local ANGLE = 60 -- cone width in degrees (max 180)

-- A second, tighter and brighter beam in the middle of the first one (a hot spot)
local CORE_BRIGHTNESS = 8
local CORE_ANGLE = 24
local COLOR = Color3.fromRGB(255, 238, 205)

-- In first person the camera sits inside the player's head; the beam part is
-- outside the character, so shadows are fine here.
local SHADOWS = true -- the beam casts real shadows

-- Locks the camera to first person (only once the main menu is closed)
local LOCK_FIRST_PERSON = true

-- How much the beam trails behind when you turn (0 = rigid, higher = tighter).
-- A little lag makes the light feel like it's held in your hand.
local BEAM_LAG = 22

-- Optional click sound: paste an "rbxassetid://..." id between the quotes
local CLICK_SOUND_ID = ""
--// END CONFIG --------------------------------------------------

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")

local player = Players.LocalPlayer

-- Tells the server when the light is flashed (this is what blinds the monster)
local flashRemote
task.spawn(function()
	flashRemote = game:GetService("ReplicatedStorage"):WaitForChild("FlashlightFlash", 15)
end)
local playerGui = player:WaitForChild("PlayerGui")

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
-- the hot spot always follows the main beam's on/off state
spot:GetPropertyChangedSignal("Enabled"):Connect(function()
	core.Enabled = spot.Enabled
end)

local clickSound
if CLICK_SOUND_ID ~= "" then
	clickSound = Instance.new("Sound")
	clickSound.SoundId = CLICK_SOUND_ID
	clickSound.Volume = 0.6
	clickSound.Parent = part
end

-- Keep the light on the camera, even if the camera object gets replaced
-- Runs after the camera, the sprint effects and the monster-stare zoom, so the beam follows the final view
pcall(function()
	RunService:UnbindFromRenderStep("SpinetinglerFlashlight")
end)
RunService:BindToRenderStep("SpinetinglerFlashlight", Enum.RenderPriority.Camera.Value + 10, function(dt)
	local cam = workspace.CurrentCamera
	if part.Parent ~= cam then
		part.Parent = cam
	end
	local target = cam.CFrame
	if BEAM_LAG > 0 then
		-- position follows the camera exactly, only the aim trails slightly
		local alpha = 1 - math.exp(-BEAM_LAG * math.min(dt, 0.05))
		part.CFrame = CFrame.new(target.Position) * part.CFrame.Rotation:Lerp(target.Rotation, alpha)
	else
		part.CFrame = target
	end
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
local charging = false
RunService.RenderStepped:Connect(function(dt)
	local since = os.clock() - lastFlash
	if since < FLASH_HOLD then
		flashAmt = 1
	else
		flashAmt = math.max(0, 1 - (since - FLASH_HOLD) / FLASH_FADE)
	end
	recharge = math.min(1, RECHARGE_DIM + (1 - RECHARGE_DIM) * math.clamp((since - FLASH_HOLD) / FLASH_COOLDOWN, 0, 1))
	local k = flashAmt * flashAmt
	spot.Brightness = BRIGHTNESS * recharge + (FLASH_BRIGHTNESS - BRIGHTNESS) * k
	core.Brightness = CORE_BRIGHTNESS * recharge + (FLASH_BRIGHTNESS - CORE_BRIGHTNESS) * k
	spot.Angle = ANGLE + (FLASH_ANGLE - ANGLE) * k
	burst.Brightness = FLASH_ROOM_LIGHT * k
	whiteout.BackgroundTransparency = 1 - FLASH_SCREEN * k
end)

local function flash()
	if charging or os.clock() - lastPress < FLASH_COOLDOWN then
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
	if processed or input.KeyCode ~= FLASH_KEY then
		return
	end
	-- Ignore the key while the main menu is open or the player is dead
	if playerGui:FindFirstChild("SpinetinglerMenu") or not isAlive() then
		return
	end
	flash()
end)

-- Switch off on death and start fresh after respawning
local function onCharacter(char)
	spot.Enabled = START_ON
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
player.CharacterAdded:Connect(onCharacter)

-- First person lock. The mouse cursor is released while the main menu is open
-- so its buttons can be clicked, then locked once the game starts.
if LOCK_FIRST_PERSON then
	task.spawn(function()
		while true do
			-- the mouse is freed while the menu is open or while spectating (so the buttons can be clicked)
			local menuOpen = playerGui:FindFirstChild("SpinetinglerMenu") ~= nil or player:GetAttribute("Spectating") == true
			local wanted = menuOpen and Enum.CameraMode.Classic or Enum.CameraMode.LockFirstPerson
			if player.CameraMode ~= wanted then
				player.CameraMode = wanted
			end
			task.wait(0.1)
		end
	end)
end
