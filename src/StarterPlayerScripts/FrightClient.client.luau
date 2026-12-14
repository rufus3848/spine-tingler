--[[
	SPINETINGLER - Fright (player side)
	------------------------------------------------------------
	SETUP: LocalScript in StarterPlayer > StarterPlayerScripts.
	Works with ServerScriptService > FrightAI and ReplicatedStorage > FrightModel.

	- Every hanging Fright turns its head to stare at YOU (smooth, on your screen).
	- If your crosshair lands on its face, the server is told, and if it agrees:
	  your view is yanked to it, it drops into your face screaming, you are
	  slammed onto your back and it pins you down - face an inch from yours,
	  twitching, teeth bared - then it crumbles to black dust.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local TweenService = game:GetService("TweenService")
local Lighting = game:GetService("Lighting")
local Debris = game:GetService("Debris")

local FrightModel = require(ReplicatedStorage:WaitForChild("FrightModel"))
local lookRemote = ReplicatedStorage:WaitForChild("FrightLook")
local scareRemote = ReplicatedStorage:WaitForChild("FrightScare")
local T = FrightModel.TIMING

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

--// CONFIG ------------------------------------------------------
local LOOK_RANGE = 85 -- studs
local LOOK_ANGLE = math.rad(3.5) -- how close to its face the crosshair has to be...
local LOOK_RADIUS = 1.1 -- ...or within this many studs of it (whichever is looser)
local SCREECH = "rbxassetid://6929727004"
local SLAM = "rbxassetid://7385343500"
local BREATH = "rbxassetid://80904932277803"
local DUST = "rbxassetid://9118770347"
--// END CONFIG --------------------------------------------------

local UP = Vector3.new(0, 1, 0)
local rng = Random.new()
local seeds = setmetatable({}, { __mode = "k" })
local lastPose = setmetatable({}, { __mode = "k" })
local dusted = setmetatable({}, { __mode = "k" })
local scaring = false
local lastAsk = 0
local clock = 0

local function sound(id, volume, speed, parent)
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = volume
	s.PlaybackSpeed = speed or 1
	s.Parent = parent or playerGui
	s:Play()
	Debris:AddItem(s, 8)
	return s
end

-- smootherstep: eases in and out with no jolt at either end
local function ease(x)
	x = math.clamp(x, 0, 1)
	return x * x * x * (x * (x * 6 - 15) + 10)
end

local function myCharacter()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum and hum.Health > 0 then
		return char
	end
	return nil
end

--// DISINTEGRATE ----------------------------------------------------
local function dust(model)
	if dusted[model] then
		return
	end
	dusted[model] = true
	local head = model.PrimaryPart
	if not head then
		return
	end
	-- a cloud of black ash and flakes where it was
	local holder = Instance.new("Part")
	holder.Name = "FrightAsh"
	holder.Size = Vector3.new(1.5, 2, 1.5)
	holder.Transparency = 1
	holder.Anchored = true
	holder.CanCollide = false
	holder.CanQuery = false
	holder.CanTouch = false
	holder.CFrame = head.CFrame
	holder.Parent = workspace
	Debris:AddItem(holder, 3)
	for i, spec in ipairs({
		{ 90, NumberRange.new(0.04, 0.12), NumberRange.new(1.5, 5), Color3.fromRGB(8, 7, 8) }, -- flakes
		{ 30, NumberRange.new(0.4, 1.1), NumberRange.new(0.5, 2), Color3.fromRGB(25, 22, 24) }, -- smoke
	}) do
		local e = Instance.new("ParticleEmitter")
		e.Rate = 0
		e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, spec[2].Min), NumberSequenceKeypoint.new(0.6, spec[2].Max), NumberSequenceKeypoint.new(1, 0) })
		e.Speed = spec[3]
		e.SpreadAngle = Vector2.new(180, 180)
		e.Lifetime = NumberRange.new(0.7, 1.6)
		e.Drag = 3
		e.Acceleration = Vector3.new(0, i == 1 and -2 or 1.5, 0)
		e.RotSpeed = NumberRange.new(-200, 200)
		e.Rotation = NumberRange.new(0, 360)
		e.Color = ColorSequence.new(spec[4])
		e.LightEmission = 0
		e.LightInfluence = 1
		e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, i == 1 and 0 or 0.5), NumberSequenceKeypoint.new(1, 1) })
		e.Parent = holder
		e:Emit(spec[1])
	end
	sound(DUST, 1.6, 0.8, holder)

	-- every piece falls apart at its own moment: drifts, spins, shrinks, fades.
	-- The body goes first; the face goes last and keeps staring at you while it does.
	local headCF0 = head.CFrame
	local pieces = {}
	for _, p in ipairs(model:GetDescendants()) do
		if p:IsA("BasePart") then
			local onFace = p == head or (p.Position - headCF0.Position).Magnitude < 0.85
			table.insert(pieces, {
				p = p,
				cf = p.CFrame,
				rel = onFace and headCF0:ToObjectSpace(p.CFrame) or nil,
				size = p.Size,
				delay = onFace and (p == head and T.dust * 0.8 or rng:NextNumber(T.dust * 0.35, T.dust * 0.8)) or rng:NextNumber(0, T.dust * 0.45),
				drift = Vector3.new(rng:NextNumber(-1, 1), rng:NextNumber(-0.3, 1.2), rng:NextNumber(-1, 1)) * rng:NextNumber(0.6, 2),
				spin = CFrame.Angles(rng:NextNumber(-3, 3), rng:NextNumber(-3, 3), rng:NextNumber(-3, 3)),
			})
		end
	end
	local t0 = os.clock()
	local conn
	conn = RunService.RenderStepped:Connect(function()
		local e = os.clock() - t0
		local done = true
		-- the head turns to whoever is watching, with small twitches, until it is gone
		local camPos = workspace.CurrentCamera.CFrame.Position
		local headPos = headCF0.Position + Vector3.new(0, 0.15, 0) * math.min(e, 1)
		local stare = CFrame.lookAt(headPos, camPos) * CFrame.Angles(0, 0, math.noise(e * 9, 3.3) * 0.35)
		for _, d in ipairs(pieces) do
			if d.p.Parent then
				local k = math.clamp((e - d.delay) / (T.dust * 0.45), 0, 1)
				if k < 1 then
					done = false
				end
				d.p.Transparency = k
				d.p.Size = d.size * (1 - 0.7 * k)
				local base = d.rel and stare * d.rel or d.cf
				d.p.CFrame = (base + d.drift * k):Lerp(base * d.spin + d.drift * k, k * 0.5)
			end
		end
		if done or e > T.dust * 1.6 + 0.5 then
			conn:Disconnect()
			for _, d in ipairs(pieces) do
				if d.p.Parent then
					d.p.Transparency = 1
				end
			end
		end
	end)
end

--// THE JUMPSCARE ----------------------------------------------------
local gui = Instance.new("ScreenGui")
gui.Name = "FrightScare"
gui.IgnoreGuiInset = true
gui.ResetOnSpawn = false
gui.DisplayOrder = 900
gui.Parent = playerGui
local flash = Instance.new("Frame")
flash.Size = UDim2.fromScale(1, 1)
flash.BorderSizePixel = 0
flash.BackgroundTransparency = 1
flash.ZIndex = 3
flash.Parent = gui
local tint = Instance.new("Frame")
tint.Size = UDim2.fromScale(1, 1)
tint.BorderSizePixel = 0
tint.BackgroundColor3 = Color3.fromRGB(90, 0, 0)
tint.BackgroundTransparency = 1
tint.Parent = gui
-- dark edges closing in
local vignette = Instance.new("Frame")
vignette.Size = UDim2.fromScale(1, 1)
vignette.BackgroundColor3 = Color3.new(0, 0, 0)
vignette.BackgroundTransparency = 1
vignette.BorderSizePixel = 0
vignette.ZIndex = 2
vignette.Parent = gui
local vgrad = Instance.new("UIGradient")
vgrad.Transparency = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0),
	NumberSequenceKeypoint.new(0.22, 1),
	NumberSequenceKeypoint.new(0.78, 1),
	NumberSequenceKeypoint.new(1, 0),
})
vgrad.Parent = vignette

-- the look-around after getting up: {seconds, yaw} keyframes (left is positive)
local GLANCE = {
	{ 0, 0 },
	{ 0.55, 1.0 },
	{ 0.85, 1.0 },
	{ 1.6, -1.0 },
	{ 1.9, -1.0 },
	{ 2.3, 0 },
}

local function noiseShake(e, amp, speed)
	local n = e * speed
	return CFrame.Angles(math.noise(n, 1.3) * amp, math.noise(n, 7.1) * amp, math.noise(n, 3.7) * amp * 1.5)
end

-- the death screen's brute scare is playing (HorrorDeathScreen sets it): the camera is its
local function deathScareActive()
	return player:GetAttribute("DeathScare") == true
end

local function runScare(fright)
	if scaring or deathScareActive() then
		return
	end
	local char = myCharacter()
	local head = fright.PrimaryPart
	if not char or not head then
		return
	end
	scaring = true
	local cam = workspace.CurrentCamera
	local startCF = cam.CFrame
	local startFov = cam.FieldOfView
	local eye = startCF.Position
	local hangPose = lastPose[fright] or FrightModel.hang(fright:GetAttribute("Ceiling") or head.Position, fright:GetAttribute("Facing") or Vector3.new(0, 0, -1), 0, eye)
	local target = hangPose.head.Position
	local lookDir = (target - eye).Unit
	local flat = Vector3.new(lookDir.X, 0, lookDir.Z)
	flat = flat.Magnitude > 0.05 and flat.Unit or Vector3.new(startCF.LookVector.X, 0, startCF.LookVector.Z).Unit

	-- where you land: on your back, looking up at it, a little rolled over
	local params = RaycastParams.new()
	params.FilterDescendantsInstances = { char, fright }
	local hit = workspace:Raycast(eye, Vector3.new(0, -14, 0), params)
	local floorY = hit and hit.Position.Y or eye.Y - 5
	local floorPos = Vector3.new(eye.X, floorY + 0.75, eye.Z) - flat * 1.2
	local floorCF = CFrame.lookAt(floorPos, floorPos + UP + flat * 0.3, flat) * CFrame.Angles(0, 0, math.rad(rng:NextNumber() < 0.5 and -18 or 18))
	local standCF = CFrame.lookAt(eye, eye + flat)
	local sitPos = Vector3.new(eye.X, floorY + 2.6, eye.Z) - flat * 0.6
	local sitCF = CFrame.lookAt(sitPos, sitPos + flat - UP * 0.35)

	cam.CameraType = Enum.CameraType.Scriptable
	local grade = Instance.new("ColorCorrectionEffect")
	grade.Name = "FrightGrade"
	grade.Parent = Lighting
	local blur = Instance.new("BlurEffect")
	blur.Name = "FrightBlur"
	blur.Size = 0
	blur.Parent = Lighting

	-- a cold light under its chin, so the face and teeth read in the dark
	local lamp = Instance.new("Part")
	lamp.Name = "FrightLamp"
	lamp.Size = Vector3.new(0.2, 0.2, 0.2)
	lamp.Transparency = 1
	lamp.Anchored = true
	lamp.CanCollide = false
	lamp.CanQuery = false
	lamp.CanTouch = false
	lamp.Parent = workspace
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(205, 215, 255)
	light.Range = 7
	light.Brightness = 0
	light.Shadows = false
	light.Parent = lamp

	local screech = sound(SCREECH, 3, 1.05)
	local breath
	local slammed, dusting = false, false
	local twist, nextTwist = CFrame.new(), 0
	local t0 = os.clock()
	local A = T.snap
	local B = A + T.lunge
	local C = B + T.tackle
	local D = C + T.pin
	local E = D + T.dust
	local F = E + T.recover

	local hidden = {}
	local function finish()
		RunService:UnbindFromRenderStep("FrightScare")
		-- (if the brute's death scare has taken over, the camera is its: don't hand it back mid-scare)
		if not deathScareActive() then
			if cam.CameraType == Enum.CameraType.Scriptable then
				cam.CameraType = Enum.CameraType.Custom
			end
			cam.FieldOfView = startFov
		end
		grade:Destroy()
		blur:Destroy()
		lamp:Destroy()
		-- un-hide everything we hid. The camera puts the body back by itself, but it never
		-- touches parts of a held tool, so without this the axe would stay invisible for good.
		for p in pairs(hidden) do
			if p.Parent then
				p.LocalTransparencyModifier = 0
			end
		end
		vignette.BackgroundTransparency = 1
		tint.BackgroundTransparency = 1
		scaring = false
	end

	RunService:BindToRenderStep("FrightScare", Enum.RenderPriority.Camera.Value + 60, function()
		local e = os.clock() - t0
		if e >= F or not myCharacter() or deathScareActive() then
			finish() -- (also bails out if you go down mid-scare, so the death screen can have the camera)
			return
		end
		-- you don't see your own body while it is on you
		for _, p in ipairs(char:GetDescendants()) do
			if p:IsA("BasePart") then
				p.LocalTransparencyModifier = 1
				hidden[p] = true
			end
		end
		local camCF, P
		if e < A then
			-- 1. your head is yanked round to it (it twitches as it notices)
			local k = 1 - (1 - e / A) ^ 3
			camCF = CFrame.lookAt(eye, eye + startCF.LookVector:Lerp(lookDir, k))
			cam.FieldOfView = startFov - 8 * k
			P = hangPose
			P = { J = P.J, head = P.head * CFrame.Angles(0, 0, math.sin(e * 90) * 0.15), open = 0.3 + k * 0.4 }
		elseif e < B then
			-- 2. it drops off the ceiling into your face, accelerating, jaw unhinging
			local k = (e - A) / T.lunge
			camCF = CFrame.lookAt(eye, eye + lookDir) * noiseShake(e, 0.02 + 0.05 * k, 30)
			cam.FieldOfView = startFov - 8 + 14 * k * k
			P = FrightModel.lerp(hangPose, FrightModel.inFace(camCF, 1.3, e, 1), k * k)
			light.Brightness = 3 * k
		elseif e < C then
			-- 3. impact: white flash, and you go over backwards with it riding you down
			if not slammed then
				slammed = true
				sound(SLAM, 2.5, 0.9)
				flash.BackgroundColor3 = Color3.new(1, 1, 1)
				flash.BackgroundTransparency = 0
				TweenService:Create(flash, TweenInfo.new(0.2), { BackgroundTransparency = 1 }):Play()
				blur.Size = 24
				TweenService:Create(blur, TweenInfo.new(0.5), { Size = 4 }):Play()
				tint.BackgroundTransparency = 0.7
				vignette.BackgroundTransparency = 0
			end
			local k = (e - B) / T.tackle
			local eased = 1 - (1 - k) ^ 3
			local from = CFrame.lookAt(eye, eye + lookDir)
			camCF = from:Lerp(floorCF, eased) * noiseShake(e, 0.22 * (1 - eased) + 0.02, 16)
			cam.FieldOfView = startFov + 6 - 10 * eased
			P = FrightModel.inFace(camCF, 1.3 - 0.1 * eased, e, 1)
			grade.Saturation = -0.6
			grade.Contrast = 0.35
		elseif e < D then
			-- 4. pinned. Its face an inch from yours, twitching, breathing on you
			if not breath then
				breath = sound(BREATH, 2.2, 1.35)
				screech.Volume = 1.2
			end
			local k = (e - C) / T.pin
			if e >= nextTwist then
				nextTwist = e + rng:NextNumber(0.07, 0.25)
				twist = CFrame.Angles(rng:NextNumber(-0.25, 0.25), rng:NextNumber(-0.2, 0.2), rng:NextNumber(-0.6, 0.6))
			end
			camCF = floorCF * noiseShake(e, 0.025 + 0.02 * math.sin(e * 9), 12)
			cam.FieldOfView = startFov - 4 - 6 * k
			P = FrightModel.inFace(camCF, 1.18 + math.sin(e * 5) * 0.05, e, 0.75 + 0.25 * math.abs(math.sin(e * 7)))
			P.head = P.head * twist
			local pulse = (math.sin(e * 11) + 1) / 2
			tint.BackgroundTransparency = 0.88 - 0.08 * pulse -- (light, so its eyes stay white)
			grade.TintColor = Color3.fromRGB(255, 232 - 20 * pulse, 232 - 20 * pulse)
		elseif e < E then
			-- 5. it comes apart into ash
			if not dusting then
				dusting = true
				dust(fright)
				if breath then
					TweenService:Create(breath, TweenInfo.new(0.3), { Volume = 0 }):Play()
				end
				TweenService:Create(screech, TweenInfo.new(0.3), { Volume = 0 }):Play()
				TweenService:Create(tint, TweenInfo.new(0.6), { BackgroundTransparency = 1 }):Play()
				TweenService:Create(light, TweenInfo.new(0.5), { Brightness = 0 }):Play()
			end
			camCF = floorCF * noiseShake(e, 0.015, 6)
		elseif e < E + T.getUp then
			-- 6. you get up: roll up onto your elbows and sit, then push up onto your feet
			local k = (e - E) / T.getUp
			if k < 0.45 then
				local a = ease(k / 0.45)
				camCF = floorCF:Lerp(sitCF, a) * CFrame.Angles(0, 0, math.sin(a * math.pi) * 0.1)
			else
				local a = ease((k - 0.45) / 0.55)
				-- a small dip as your legs take the weight
				camCF = sitCF:Lerp(standCF, a) * CFrame.new(0, -math.sin(a * math.pi) * 0.25, 0) * CFrame.Angles(math.sin(a * math.pi) * 0.06, 0, 0)
			end
			camCF = camCF * CFrame.new(0, math.sin(e * 4) * 0.03, 0) -- still breathing hard
			local a = ease(k)
			cam.FieldOfView = startFov - 10 + 10 * a
			vignette.BackgroundTransparency = a
			grade.Saturation = -0.6 * (1 - a)
			grade.Contrast = 0.35 * (1 - a)
		else
			-- 7. you look left... and right... before you dare move again
			local g = e - E - T.getUp
			local yaw = 0
			for i = 1, #GLANCE - 1 do
				local a, b = GLANCE[i], GLANCE[i + 1]
				if g >= a[1] and g <= b[1] then
					yaw = a[2] + (b[2] - a[2]) * ease((g - a[1]) / (b[1] - a[1]))
					break
				end
			end
			-- the head leads with a slight tilt and dips a little mid-turn
			local turning = math.abs(math.sin(yaw * 3)) * 0.04
			camCF = standCF * CFrame.Angles(0, yaw, 0) * CFrame.Angles(-turning, 0, -yaw * 0.06)
			camCF = camCF * CFrame.new(0, math.sin(e * 3) * 0.02, 0)
			cam.FieldOfView = startFov
			vignette.BackgroundTransparency = 1
			grade.Saturation = 0
			grade.Contrast = 0
		end
		cam.CFrame = camCF
		if P and fright.Parent and not dusted[fright] then
			FrightModel.pose(fright, P)
		end
		lamp.Position = camCF.Position - camCF.UpVector * 0.7 + camCF.LookVector * 0.3
	end)
end

scareRemote.OnClientEvent:Connect(function(fright)
	if typeof(fright) == "Instance" and fright:IsA("Model") then
		runScare(fright)
	end
end)

--// HANGING: STARE AT ME, AND WATCH WHERE I LOOK ---------------------------
RunService.RenderStepped:Connect(function(dt)
	clock += dt
	local cam = workspace.CurrentCamera
	local camCF = cam.CFrame
	local char = myCharacter()
	local menuOpen = playerGui:FindFirstChild("SpinetinglerMenu") ~= nil
	for _, fright in ipairs(CollectionService:GetTagged("Fright")) do
		local state = fright:GetAttribute("State")
		local head = fright.PrimaryPart
		if state == "Dust" then
			dust(fright)
		elseif state == "Hanging" and head then
			local ceil = fright:GetAttribute("Ceiling")
			if typeof(ceil) == "Vector3" and (ceil - camCF.Position).Magnitude < 160 then
				seeds[fright] = seeds[fright] or rng:NextNumber(0, 100)
				local P = FrightModel.hang(ceil, fright:GetAttribute("Facing") or Vector3.new(0, 0, -1), clock + seeds[fright], camCF.Position)
				FrightModel.pose(fright, P)
				lastPose[fright] = P

				-- is the crosshair on its face?
				local v = P.head.Position - camCF.Position
				local dist = v.Magnitude
				if char and not scaring and not menuOpen and cam.CameraType == Enum.CameraType.Custom and dist < LOOK_RANGE and os.clock() - lastAsk > 0.5 then
					local angle = math.acos(math.clamp(camCF.LookVector:Dot(v.Unit), -1, 1))
					if angle < math.max(LOOK_ANGLE, math.atan(LOOK_RADIUS / dist)) then
						local params = RaycastParams.new()
						params.FilterDescendantsInstances = { char, cam, fright }
						local hit = workspace:Raycast(camCF.Position, v, params)
						if not hit or (hit.Position - camCF.Position).Magnitude > dist - 1 then
							lastAsk = os.clock()
							lookRemote:FireServer(fright)
						end
					end
				end
			end
		end
	end
end)
