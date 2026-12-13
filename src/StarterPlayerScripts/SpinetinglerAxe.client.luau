--[[
	SPINETINGLER - The salvaged axe: viewmodel, swings, camera, hit feedback (this player's screen)
	------------------------------------------------------------
	LocalScript in StarterPlayer > StarterPlayerScripts. Tuning lives in ReplicatedStorage.AxeConfig.

	YOUR AXE
	- Click / tap / R2 swings it. So does E at a boarded-up doorway or an ore deposit (the prompt);
	  if the axe is in your backpack, E takes it out first. No axe at all: the prompt says so.
	- First person: you see your gloved hand and the axe (ReplicatedStorage.ToolModels.SalvagedAxe,
	  ViewHand + AxeBody). It sways behind your view when you turn, bobs with your steps, drops to
	  your side while you sprint and swings wide while you slide. Raising it in when you equip it.
	- A swing: wind-up over the shoulder (the view lifts a little), a fast strike (the view nods
	  into it, the field of view snaps in), then a springy recovery. Hitting something stops the
	  blade dead for a moment and kicks it back; the LEDs flare. Hitting nothing follows through.
	- Your own hits are felt at once: the sound, sparks on stone, the camera kick (SpinetinglerSFX).
	  The server decides what really broke or came loose (TombGenerator, OreSystem).

	EVERYONE ELSE'S AXE
	- The server stamps each swing on the Tool (SwingAt, server time), and this script swings that
	  player's arm and body in step with it (AxeConfig.BODY_KEYS).

	Without the Blender model in ReplicatedStorage.ToolModels there is no first-person hand: the
	axe stays in the character's hand and the arm swing still plays.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local ProximityPromptService = game:GetService("ProximityPromptService")
local Debris = game:GetService("Debris")

local AxeConfig = require(ReplicatedStorage:WaitForChild("AxeConfig"))
local UIState = require(ReplicatedStorage:WaitForChild("UIState"))

local player = Players.LocalPlayer
local rng = Random.new()

local BARRIER_TAG, ORE_TAG = "PlankBarrier", "OreDeposit"
local K = AxeConfig.VIEW_KEYS

local function damp(current, target, rate, dt)
	return current + (target - current) * (1 - math.exp(-rate * dt))
end
local function easeOutCubic(k)
	return 1 - (1 - k) ^ 3
end
local function easeInQuad(k)
	return k * k
end
local function easeOutBack(k)
	local c = 1.6
	return 1 + (c + 1) * (k - 1) ^ 3 + c * (k - 1) ^ 2
end

--// SOUNDS (through SpinetinglerSFX) -----------------------------
local function sfx(kind, pos)
	local ps = player:FindFirstChild("PlayerScripts")
	local s = ps and ps:FindFirstChild("SpinetinglerSFX")
	local ev = s and s:FindFirstChild("Play")
	if ev then
		ev:Fire(kind, pos)
	end
end

--// STATE --------------------------------------------------------
local tool = nil -- the axe in your hand, or nil
local equippedAt = 0
local swingStart = -math.huge -- os.clock() of your current swing
local nextSwing = 0
local impactDone = true
local hitKind = nil -- what this swing struck: "wood", "stone" or nil (air)
local glowFlash = 0
local pendingSwing = nil -- an E press waiting for the axe to come out of the backpack

-- the camera effect added last frame (taken off again before the camera updates)
local camApplied, camLast, fovApplied = false, CFrame.new(), 0

-- sway / bob
local lastLook = nil
local swayX, swayY, swayR = 0, 0, 0
local bobPhase, bobAmt = 0, 0
local sprintBlend, slideBlend = 0, 0

--// VIEWMODEL -----------------------------------------------------
local view = nil -- { model, parts = { {part, rel} }, glows = { parts } }

local function template()
	local folder = ReplicatedStorage:FindFirstChild("ToolModels")
	local m = folder and folder:FindFirstChild("SalvagedAxe")
	if m and m:FindFirstChild("GripRef") and m:FindFirstChild("AxeBody") and m:FindFirstChild("ViewHand") then
		return m
	end
	return nil
end

local function destroyView()
	if view then
		view.model:Destroy()
		view = nil
	end
end

local function buildView()
	destroyView()
	local tpl = template()
	if not tpl then
		return
	end
	local model = Instance.new("Model")
	model.Name = "AxeViewmodel"
	local gripRef = tpl.GripRef.CFrame
	local parts, glows = {}, {}
	for _, name in ipairs({ "AxeBody", "AxeGlow", "ViewHand", "HandGlow" }) do
		local src = tpl:FindFirstChild(name)
		if src and src:IsA("BasePart") then
			local p = src:Clone()
			p.Anchored = true
			p.CanCollide = false
			p.CanQuery = false
			p.CanTouch = false
			p.CastShadow = false
			p.Massless = true
			if name == "AxeGlow" or name == "HandGlow" then
				p.Material = Enum.Material.Neon
				p.Color = AxeConfig.GLOW_COLOR
				table.insert(glows, p)
			end
			p.Parent = model
			table.insert(parts, { part = p, rel = gripRef:ToObjectSpace(src.CFrame) })
		end
	end
	-- the cuff LED lights your glove and the grip a little, so the hand reads in the dark (diegetic, tiny range)
	local hand = model:FindFirstChild("ViewHand")
	if hand and AxeConfig.VIEW_LIGHT > 0 then
		local l = Instance.new("PointLight")
		l.Color = AxeConfig.GLOW_COLOR
		l.Range = 2.4
		l.Brightness = AxeConfig.VIEW_LIGHT
		l.Shadows = false
		l.Parent = hand
	end
	model.Parent = workspace.CurrentCamera
	view = { model = model, parts = parts, glows = glows }
end

local function setToolHidden(hidden)
	if not tool then
		return
	end
	for _, d in ipairs(tool:GetDescendants()) do
		if d:IsA("BasePart") then
			d.LocalTransparencyModifier = hidden and 1 or 0
		end
	end
end

--// TARGETS --------------------------------------------------------
local function myRoot()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not (hum and hrp) or hum.Health <= 0 or char:GetAttribute("Downed") then
		return nil
	end
	return char, hum, hrp
end

local function canSwing()
	local char = myRoot()
	local cam = workspace.CurrentCamera
	return char ~= nil and tool ~= nil and tool.Parent == char and UIState.gameplay() and cam.CameraType == Enum.CameraType.Custom
end

-- a spray of sparks (metal on stone) and a flash, only on this screen
local function sparks(pos, normal)
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Transparency = 1
	p.Size = Vector3.new(0.1, 0.1, 0.1)
	p.CFrame = CFrame.lookAt(pos, pos + (normal or Vector3.yAxis))
	p.Parent = workspace
	local e = Instance.new("ParticleEmitter")
	e.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	e.Color = ColorSequence.new(Color3.fromRGB(255, 236, 190), Color3.fromRGB(255, 120, 40))
	e.LightEmission = 1
	e.LightInfluence = 0
	e.Size = NumberSequence.new(0.09, 0)
	e.Squash = NumberSequence.new(-1.6)
	e.Orientation = Enum.ParticleOrientation.VelocityParallel
	e.Lifetime = NumberRange.new(0.12, 0.32)
	e.Speed = NumberRange.new(14, 30)
	e.SpreadAngle = Vector2.new(55, 55)
	e.EmissionDirection = Enum.NormalId.Front
	e.Acceleration = Vector3.new(0, -70, 0)
	e.Rate = 0
	e.Parent = p
	e:Emit(rng:NextInteger(9, 15))
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 190, 120)
	light.Range = 7
	light.Brightness = 3
	light.Shadows = false
	light.Parent = p
	task.delay(0.06, function()
		light.Brightness = 0.8
	end)
	task.delay(0.12, function()
		light.Enabled = false
	end)
	Debris:AddItem(p, 1)
end

-- what your own swing hit, on your screen (the server works it out again for real)
local swingHint = nil
local function localImpact()
	local char, _, hrp = myRoot()
	if not char then
		return
	end
	local kind, target = AxeConfig.findTarget(hrp.CFrame, CollectionService:GetTagged(BARRIER_TAG), CollectionService:GetTagged(ORE_TAG), swingHint)
	if kind == "barrier" then
		sfx("chop", target.Position)
		hitKind = "wood"
	elseif kind == "ore" then
		local core = target:FindFirstChild("Ore") or target:FindFirstChild("Rock") or target.PrimaryPart
		local at = core and core.Position or target:GetPivot().Position
		sfx("oreHit", at)
		local toMe = (hrp.Position - at) * Vector3.new(1, 0, 1)
		sparks(at + (toMe.Magnitude > 0.1 and toMe.Unit * 0.8 or Vector3.zero) + Vector3.new(0, 0.5, 0), toMe.Magnitude > 0.1 and toMe.Unit or nil)
		hitKind = "stone"
	else
		-- nothing to break: did the blade meet a wall or the floor in front of you?
		local cam = workspace.CurrentCamera
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = { char, cam }
		params.RespectCanCollide = true
		local hit = workspace:Raycast(cam.CFrame.Position, (cam.CFrame.LookVector * 0.85 - cam.CFrame.UpVector * 0.25).Unit * 6.5, params)
		if hit and not (hit.Instance.Parent and hit.Instance.Parent:FindFirstChildOfClass("Humanoid")) then
			sfx("wallHit", hit.Position)
			sparks(hit.Position + hit.Normal * 0.1, hit.Normal)
			hitKind = "stone"
		else
			hitKind = nil
		end
	end
	if hitKind then
		glowFlash = 1
	end
end

--// SWINGING ---------------------------------------------------------
local swingRemote = nil
task.spawn(function()
	swingRemote = ReplicatedStorage:WaitForChild("AxeSwing", 60)
end)

local function swing(hint)
	if not canSwing() then
		return
	end
	local now = os.clock()
	if now < nextSwing then
		return
	end
	nextSwing = now + AxeConfig.COOLDOWN
	swingStart = now
	impactDone = false
	hitKind = nil
	swingHint = hint
	if swingRemote then
		swingRemote:FireServer(hint)
	end
	task.delay(AxeConfig.WINDUP * 0.7, function()
		if swingStart == now then
			local _, _, hrp = myRoot()
			sfx("swing", hrp and hrp.Position)
		end
	end)
end

local hooked = setmetatable({}, { __mode = "k" }) -- tools whose Activated is already connected
local function onEquipped(t)
	tool = t
	equippedAt = os.clock()
	nextSwing = os.clock() + AxeConfig.EQUIP_TIME * 0.7
	buildView()
	local _, _, hrp = myRoot()
	sfx("axeEquip", hrp and hrp.Position)
	if not hooked[t] then
		hooked[t] = true
		t.Activated:Connect(function()
			if tool == t then
				swing(nil)
			end
		end)
	end
	if pendingSwing then
		local hint = pendingSwing
		pendingSwing = nil
		task.delay(AxeConfig.EQUIP_TIME * 0.75, function()
			swing(hint)
		end)
	end
end

local function onUnequipped(t)
	if tool == t then
		setToolHidden(false)
		tool = nil
		destroyView()
	end
end

local function watchCharacter(char)
	char.ChildAdded:Connect(function(c)
		if c:IsA("Tool") and c.Name == "Axe" then
			onEquipped(c)
		end
	end)
	char.ChildRemoved:Connect(function(c)
		if c:IsA("Tool") then
			onUnequipped(c)
		end
	end)
	local held = char:FindFirstChild("Axe")
	if held and held:IsA("Tool") then
		onEquipped(held)
	end
end
player.CharacterAdded:Connect(function(char)
	tool = nil
	destroyView()
	watchCharacter(char)
end)
if player.Character then
	watchCharacter(player.Character)
end

--// PROMPTS: E chops / mines with the axe ------------------------------
local function axeInBackpack()
	local bp = player:FindFirstChildOfClass("Backpack")
	local a = bp and bp:FindFirstChild("Axe")
	return a and a:IsA("Tool") and a or nil
end

local function promptTarget(prompt)
	local m = prompt:FindFirstAncestorWhichIsA("Model")
	if m and CollectionService:HasTag(m, ORE_TAG) then
		return m
	end
	return prompt.Parent -- (a plank hitbox)
end

local function labelPrompt(prompt)
	local base = prompt:GetAttribute("AxePrompt")
	if type(base) ~= "string" then
		return
	end
	local char = player.Character
	local holding = char and char:FindFirstChild("Axe") ~= nil
	prompt.ActionText = (holding or axeInBackpack()) and base or (base .. " (needs the axe)")
end

ProximityPromptService.PromptShown:Connect(labelPrompt)

ProximityPromptService.PromptTriggered:Connect(function(prompt)
	if type(prompt:GetAttribute("AxePrompt")) ~= "string" then
		return
	end
	local char, hum = myRoot()
	if not char then
		return
	end
	local hint = promptTarget(prompt)
	if tool and tool.Parent == char then
		swing(hint)
	else
		local a = axeInBackpack()
		if a then
			pendingSwing = hint
			hum:EquipTool(a)
		end
	end
end)

--// CAMERA: take last frame's swing tilt off before the camera runs, put the new one on after ----
pcall(function()
	RunService:UnbindFromRenderStep("SpinetinglerAxePre")
end)
pcall(function()
	RunService:UnbindFromRenderStep("SpinetinglerAxe")
end)
RunService:BindToRenderStep("SpinetinglerAxePre", Enum.RenderPriority.Camera.Value - 2, function()
	local cam = workspace.CurrentCamera
	if camApplied then
		camApplied = false
		cam.CFrame = cam.CFrame * camLast:Inverse()
	end
	if fovApplied ~= 0 then
		cam.FieldOfView += fovApplied
		fovApplied = 0
	end
end)

local function lerpKey(a, b, k)
	return a.p:Lerp(b.p, k), a.r:Lerp(b.r, k)
end

-- the viewmodel's swing offset (camera-space position, hand-space rotation) and the camera tilt (degrees)
local function swingPose(t)
	local stage, k = AxeConfig.stage(t)
	if stage == "windup" then
		local e = easeOutCubic(k)
		local p, r = lerpKey(K.ready, K.windup, e)
		return p, r, AxeConfig.CAM_WINDUP * math.sin(k * math.pi * 0.5), 0
	elseif stage == "strike" then
		local e = easeInQuad(k)
		local p, r = lerpKey(K.windup, K.strike, e)
		return p, r, AxeConfig.CAM_WINDUP:Lerp(AxeConfig.CAM_STRIKE, e), AxeConfig.CAM_FOV_PUNCH * e
	elseif stage == "recover" then
		local held = t - AxeConfig.IMPACT_AT
		if hitKind and held < AxeConfig.HIT_STOP then
			-- hit-stop: the blade is stuck in it, trembling
			local j = math.sin(held / AxeConfig.HIT_STOP * math.pi) * 0.03 -- (zero at both ends: no pop)
			return K.strike.p + Vector3.new(rng:NextNumber(-j, j), rng:NextNumber(-j, j), 0), K.strike.r, AxeConfig.CAM_STRIKE, AxeConfig.CAM_FOV_PUNCH
		end
		local kk = hitKind and math.clamp((held - AxeConfig.HIT_STOP) / (AxeConfig.RECOVER - AxeConfig.HIT_STOP), 0, 1) or k
		if not hitKind then
			-- missed: the axe carries on through, then comes back
			local through = math.sin(math.min(kk * 2.2, 1) * math.pi * 0.5) * (1 - kk)
			local p, r = lerpKey(K.strike, K.ready, easeOutBack(kk))
			return p + Vector3.new(-0.2, -0.35, 0) * through, r + Vector3.new(-0.5, 0, 0) * through, AxeConfig.CAM_STRIKE * (1 - easeOutCubic(kk)), AxeConfig.CAM_FOV_PUNCH * (1 - kk) ^ 2
		end
		local p, r = lerpKey(K.strike, K.ready, easeOutBack(kk))
		-- the kick back off whatever it hit
		local recoil = math.sin(math.min(kk / 0.35, 1) * math.pi) * AxeConfig.HIT_RECOIL * (hitKind == "stone" and 1.3 or 0.8)
		return p + Vector3.new(0.1, 0.25, 0.15) * recoil, r + Vector3.new(0.6, 0, 0.1) * recoil, AxeConfig.CAM_STRIKE * (1 - easeOutCubic(kk)), AxeConfig.CAM_FOV_PUNCH * (1 - kk) ^ 3
	end
	return Vector3.zero, Vector3.zero, Vector3.zero, 0
end

local function angles(v)
	return CFrame.Angles(v.X, v.Y, v.Z)
end

--// EVERYONE'S BODY: the arm swing on top of the tool-holding pose ----------
local bodyRec = setmetatable({}, { __mode = "k" }) -- joint -> { base, written }
local function offsetJoint(j, offset)
	local rec = bodyRec[j]
	local cur = j.Transform
	local base = (rec ~= nil and cur == rec.written) and rec.base or cur
	local final = base * offset
	j.Transform = final
	bodyRec[j] = { base = base, written = final }
end

local function bodyPose(t)
	local B = AxeConfig.BODY_KEYS
	local stage, k = AxeConfig.stage(t)
	local function mix(a, b, e, key)
		return a[key]:Lerp(b[key], e)
	end
	local a, b, e
	if stage == "windup" then
		a, b, e = B.ready, B.windup, easeOutCubic(k)
	elseif stage == "strike" then
		a, b, e = B.windup, B.strike, easeInQuad(k)
	elseif stage == "recover" then
		a, b, e = B.strike, B.ready, easeOutCubic(k)
	else
		return nil
	end
	return mix(a, b, e, "shoulder"), mix(a, b, e, "elbow"), mix(a, b, e, "waist")
end

local function poseBodies()
	local serverNow = workspace:GetServerTimeNow()
	for _, plr in ipairs(Players:GetPlayers()) do
		local char = plr.Character
		local axe = char and char:FindFirstChild("Axe")
		if axe and axe:IsA("Tool") then
			local t
			if plr == player then
				t = os.clock() - swingStart
			else
				local at = axe:GetAttribute("SwingAt")
				t = typeof(at) == "number" and (serverNow - at) or math.huge
			end
			if t >= 0 and t < AxeConfig.TOTAL then
				local sh, el, wa = bodyPose(t)
				if sh then
					local upper = char:FindFirstChild("RightUpperArm")
					local lower = char:FindFirstChild("RightLowerArm")
					local torso = char:FindFirstChild("UpperTorso")
					local shoulder = upper and upper:FindFirstChild("RightShoulder")
					local elbow = lower and lower:FindFirstChild("RightElbow")
					local waist = torso and torso:FindFirstChild("Waist")
					if shoulder then
						offsetJoint(shoulder, angles(sh))
					end
					if elbow then
						offsetJoint(elbow, angles(el))
					end
					if waist then
						offsetJoint(waist, angles(wa))
					end
				end
			end
		end
	end
end

--// EVERY FRAME (after the camera and the sprint script) ---------------
RunService:BindToRenderStep("SpinetinglerAxe", Enum.RenderPriority.Camera.Value + 3, function(dt)
	dt = math.min(dt, 0.05)
	local cam = workspace.CurrentCamera
	local now = os.clock()
	local char, hum, hrp = myRoot()
	local t = now - swingStart

	-- the hit lands (on your screen)
	if not impactDone and t >= AxeConfig.IMPACT_AT then
		impactDone = true
		localImpact()
	end
	glowFlash = math.max(0, glowFlash - dt * 3.5)

	poseBodies()

	local active = tool ~= nil and char ~= nil and tool.Parent == char and UIState.gameplay() and cam.CameraType == Enum.CameraType.Custom
	local head = char and char:FindFirstChild("Head")
	local firstPerson = active and head ~= nil and (cam.CFrame.Position - head.Position).Magnitude < 1.6

	-- camera swing (only for your own swings, only in play)
	local sp, sr, camDeg, fovPunch = swingPose(t)
	if active then
		camLast = CFrame.Angles(math.rad(camDeg.X), math.rad(camDeg.Y), math.rad(camDeg.Z))
		cam.CFrame = cam.CFrame * camLast
		camApplied = true
		if fovPunch > 0.01 then
			cam.FieldOfView -= fovPunch
			fovApplied = fovPunch
		end
	end

	-- LEDs: a slow uneven breathing glow, flaring on a hit
	local idle = AxeConfig.GLOW_IDLE + math.noise(now * 1.7, 3.1) * 0.12
	local glowT = idle + (AxeConfig.GLOW_FLASH - idle) * glowFlash
	if tool then
		local g = tool:FindFirstChild("AxeGlow")
		if g and g:IsA("BasePart") then
			g.Transparency = glowT
		end
	end

	if not (firstPerson and view) then
		if view then
			view.model.Parent = nil
		end
		setToolHidden(false)
		lastLook = nil
		return
	end
	view.model.Parent = cam
	setToolHidden(true)

	-- sway: the axe lags behind your turning, springing back
	local look = cam.CFrame.LookVector
	if lastLook then
		local yawD = math.atan2(-look.X, -look.Z) - math.atan2(-lastLook.X, -lastLook.Z)
		yawD = (yawD + math.pi) % (math.pi * 2) - math.pi
		local pitchD = math.asin(math.clamp(look.Y, -1, 1)) - math.asin(math.clamp(lastLook.Y, -1, 1))
		swayX = damp(swayX, math.clamp(-yawD * 6, -0.35, 0.35) * AxeConfig.VIEW_SWAY, 10, dt)
		swayY = damp(swayY, math.clamp(-pitchD * 6, -0.3, 0.3) * AxeConfig.VIEW_SWAY, 10, dt)
	end
	swayR = damp(swayR, swayX * 0.6, 8, dt)
	lastLook = look

	-- bob with your steps; sprint and slide stances
	local vel = hrp.AssemblyLinearVelocity
	local speed = Vector3.new(vel.X, 0, vel.Z).Magnitude
	local grounded = hum.FloorMaterial ~= Enum.Material.Air
	local sliding = player:GetAttribute("Sliding") == true
	bobAmt = damp(bobAmt, (grounded and not sliding and speed > 1) and math.clamp(speed / 16, 0, 1.6) or 0, 8, dt)
	bobPhase = (bobPhase + dt * (4 + speed * 0.32)) % (math.pi * 2)
	local bob = Vector3.new(math.cos(bobPhase) * 0.045, -math.abs(math.sin(bobPhase)) * 0.06, 0) * bobAmt * AxeConfig.VIEW_BOB
	sprintBlend = damp(sprintBlend, (grounded and not sliding and speed > 26 and t > AxeConfig.TOTAL) and 1 or 0, 7, dt)
	slideBlend = damp(slideBlend, sliding and 1 or 0, 12, dt)

	-- raising it in on equip
	local ek = math.clamp((now - equippedAt) / AxeConfig.EQUIP_TIME, 0, 1)
	local raise = 1 - easeOutBack(ek)
	local equipCF = CFrame.new(0.35 * raise, -1.4 * raise, 0.5 * raise) * CFrame.Angles(0.9 * raise, 0, 0.5 * raise)

	local breathe = math.sin(now * 1.6) * 0.012
	local stance = CFrame.new():Lerp(AxeConfig.VIEW_SPRINT, sprintBlend) * CFrame.new():Lerp(AxeConfig.VIEW_SLIDE, slideBlend)
	local root = cam.CFrame
		* CFrame.new(sp + bob + Vector3.new(swayX * 0.6, swayY * 0.5 + breathe, 0))
		* equipCF
		* AxeConfig.VIEW_OFFSET
		* stance
		* CFrame.Angles(swayY * 0.4, swayX * 0.5, swayR * 0.5)
		* angles(sr)
	for _, e in ipairs(view.parts) do
		e.part.CFrame = root * e.rel
	end
	for _, g in ipairs(view.glows) do
		g.Transparency = glowT
	end
end)

-- self-check: the swing pose is continuous where the stages meet (no visible pop)
do
	local eps = 1e-4
	for _, at in ipairs({ AxeConfig.WINDUP, AxeConfig.IMPACT_AT }) do
		hitKind = "wood"
		local p1 = swingPose(at - eps)
		local p2 = swingPose(at + eps)
		assert((p1 - p2).Magnitude < 0.05, "axe swing pose jumps at t=" .. at)
	end
	hitKind = nil
	local pEnd = swingPose(AxeConfig.TOTAL - eps)
	assert(pEnd.Magnitude < 0.08, "axe swing does not return to the ready pose")
end
