--[[
	SPINETINGLER - The salvaged axe: viewmodel, swings, camera, hit feedback (this player's screen)
	------------------------------------------------------------
	LocalScript in StarterPlayer > StarterPlayerScripts. Tuning lives in ReplicatedStorage.AxeConfig.

	YOUR AXE
	- Click / tap / R2 swings it. So does E at a boarded-up doorway or an ore deposit (the prompt);
	  if the axe is in your backpack, E takes it out first. No axe at all: the prompt says so.
	- First person: you see your gloved hand and the axe (ReplicatedStorage.ToolModels.SalvagedAxe,
	  ViewHand + AxeBody). It sways behind your view when you turn, bobs with your steps and drops to
	  your side while you sprint. Raising it in when you equip it.
	- Sliding: the axe whips down into a low brace out in front of you, chatters over the ground
	  while you skid and flicks back up when the slide ends; your free left hand drops to the ground
	  beside you, knuckles skimming the dirt, and is pulled back out when you come up (AxeConfig.SLIDE_*).
	- Crouching: the axe drops into a low, tucked carry (it dips as you go down and settles, lifts as
	  you stand), and crouch-walking turns the bob into a slow rolling creep (AxeConfig.CROUCH_*).
	- Blocking: hold right click / L2 / the BLOCK button. The axe tips over to the left and turns in
	  your fist as the handle slides down through your right hand (the hand only tilts), then your left
	  hand comes up and catches the head end, which drops into it (a mirror of the right glove, built
	  once from ViewHand's mesh with an EditableMesh). It stops one blow (the server decides: AxeBlock);
	  the blow drives the guard back into you, then it drops and can't come up for a few seconds.
	  No swinging, sprinting or sliding with the guard up.
	- A swing: wind-up over the shoulder (the view lifts a little), a fast strike (the view nods
	  into it, the field of view snaps in), then a springy recovery. Hitting something stops the
	  blade dead for a moment and kicks it back; the LEDs flare. Hitting nothing follows through.
	- Your own hits are felt at once: the sound, sparks on stone, the camera kick (SpinetinglerSFX).
	  The server decides what really broke or came loose (TombGenerator, OreSystem).

	EVERYONE ELSE'S AXE
	- The server stamps each swing on the Tool (SwingAt, server time), and this script swings that
	  player's arm and body in step with it (AxeConfig.BODY_KEYS).
	- Crouched or sliding with the axe (the character's `Crouching` / `Sliding`): the axe arm tucks the axe
	  in low / swings out for balance, the free arm guards / reaches for the ground (AxeConfig.BODY_CROUCH,
	  BODY_SLIDE), on top of SpinetinglerSprint's legs.
	- A raised guard (the character's `Blocking` attribute) brings both arms up across the body
	  (AxeConfig.BLOCK_BODY); a blocked blow (`BlockedAt`) shoves them back and rings out (blockHit).

	Without the Blender model in ReplicatedStorage.ToolModels there is no first-person hand: the
	axe stays in the character's hand and the arm swing still plays.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ContextActionService = game:GetService("ContextActionService")
local AssetService = game:GetService("AssetService")
local Debris = game:GetService("Debris")

local AxeConfig = require(ReplicatedStorage:WaitForChild("AxeConfig"))
local ModificationConfig = require(ReplicatedStorage:WaitForChild("ModificationConfig"))
-- Improved Strike (Right Arm modification): the whole swing runs this many times faster
local function strikeRate(plr)
	return ModificationConfig.equippedTier(plr, "armR") >= 1 and ModificationConfig.byId.armR.tiers[1].strikeSpeed or 1
end
local UIState = require(ReplicatedStorage:WaitForChild("UIState"))
-- the axe can be used in play and on the street before it (your own coffin is there)
local function axeAllowed()
	return UIState.gameplay() or UIState.get() == UIState.Staging
end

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
local function smooth(k)
	return k * k * (3 - 2 * k)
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
local sprintBlend = 0

-- the slide: when the current slide began (os.clock), when the last one ended
local wasSliding, slideT0, slideT1 = false, -math.huge, -math.huge
local slideHandK = 0 -- your left hand: 0 = out of view, 1 = on the ground beside you

-- the crouch: how far into the low carry (0..1), and when you last went down (+1) or stood up (-1)
local crouchK, wasCrouching, crouchChangeAt, crouchChangeDir = 0, false, -math.huge, 0

-- the guard
local BLOCK_ACTION = "SpinetinglerAxeBlock"
local blockWant = false -- the block input is held
local blockUp = false -- the guard is up on this screen (and the server has been told)
local blockK = 0 -- 0 = ready pose, 1 = guard fully raised
local blockCooldownUntil = 0
local blockImpactAt = -math.huge -- os.clock() of the last blow on your guard
local blockCatchAt = -math.huge -- os.clock() your left hand last caught the axe
local blockRemote = nil
task.spawn(function()
	blockRemote = ReplicatedStorage:WaitForChild("AxeBlock", 60)
end)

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

-- The left glove: the right one (ViewHand + HandGlow) mirrored across the handle's length (your two
-- hands on a broom handle are mirror images like that: knuckles the same way, thumbs pointing at each
-- other), built once per session from the mesh with an EditableMesh (there is no left-hand asset).
-- Vertices go straight into GripRef space, so the new part sits at `rel` (its bounds centre) from the
-- grip, like the others.
-- { { part, rel, glow } } once built; false if it can't be built (the guard is then one-handed).
local leftHand = nil
local leftBuilding = false

local function mirroredPart(src, gripCF)
	local rel = gripCF:ToObjectSpace(src.CFrame)
	local rot = rel.Rotation
	local scale = src.Size / src.MeshSize
	local from = AssetService:CreateEditableMeshAsync(Content.fromUri(src.MeshId))
	local to = AssetService:CreateEditableMesh()
	local function flip(v)
		return Vector3.new(v.X, -v.Y, v.Z) -- (GripRef Y runs up the handle)
	end
	local vmap, nmap, umap = {}, {}, {}
	local verts, pos = from:GetVertices(), {}
	local lo, hi = Vector3.one * math.huge, -Vector3.one * math.huge
	for i, v in ipairs(verts) do
		local p = flip(rel * (from:GetPosition(v) * scale))
		lo, hi = lo:Min(p), hi:Max(p)
		pos[i] = p
	end
	-- (an EditableMesh is drawn round the part's origin as it stands, not re-centred: centre it here)
	local centre = (lo + hi) / 2
	for i, v in ipairs(verts) do
		vmap[v] = to:AddVertex(pos[i] - centre)
	end
	for _, n in ipairs(from:GetNormals()) do
		nmap[n] = to:AddNormal(flip(rot * from:GetNormal(n)))
	end
	for _, u in ipairs(from:GetUVs()) do
		umap[u] = to:AddUV(from:GetUV(u))
	end
	for _, f in ipairs(from:GetFaces()) do
		-- (a mirror turns every triangle inside out: wind them the other way)
		local fv, fn, fu = from:GetFaceVertices(f), from:GetFaceNormals(f), from:GetFaceUVs(f)
		local nf = to:AddTriangle(vmap[fv[1]], vmap[fv[3]], vmap[fv[2]])
		if #fn == 3 then
			to:SetFaceNormals(nf, { nmap[fn[1]], nmap[fn[3]], nmap[fn[2]] })
		end
		if #fu == 3 then
			to:SetFaceUVs(nf, { umap[fu[1]], umap[fu[3]], umap[fu[2]] })
		end
	end
	from:Destroy()
	local part = AssetService:CreateMeshPartAsync(Content.fromObject(to))
	part.Name = "Left" .. src.Name
	part.Color = src.Color
	part.Material = src.Material
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Massless = true
	local sa = src:FindFirstChildOfClass("SurfaceAppearance")
	if sa then
		sa:Clone().Parent = part
	end
	return part, CFrame.new(centre)
end

local function buildLeftHand()
	if leftHand ~= nil or leftBuilding then
		return
	end
	local tpl = template()
	if not tpl then
		return
	end
	leftBuilding = true
	task.spawn(function()
		local ok, err = pcall(function()
			local list = {}
			for _, name in ipairs({ "ViewHand", "HandGlow" }) do
				local src = tpl:FindFirstChild(name)
				if src and src:IsA("MeshPart") then
					local part, rel = mirroredPart(src, tpl.GripRef.CFrame)
					if name == "HandGlow" then
						part.Material = Enum.Material.Neon
						part.Color = AxeConfig.GLOW_COLOR
					elseif AxeConfig.VIEW_LIGHT > 0 then
						-- (its own cuff LED's fill light, like the right glove's: the glove is black and the left is unlit)
						local l = Instance.new("PointLight")
						l.Color = AxeConfig.GLOW_COLOR
						l.Range = 2.4
						l.Brightness = AxeConfig.VIEW_LIGHT
						l.Shadows = false
						l.Parent = part
					end
					table.insert(list, { part = part, rel = rel, glow = name == "HandGlow" })
				end
			end
			leftHand = list
		end)
		if not ok then
			leftHand = false
			warn("[SpinetinglerAxe] couldn't build the left glove (the guard will be one-handed): " .. tostring(err))
		end
		leftBuilding = false
	end)
end

local function destroyView()
	if view then
		if leftHand then
			for _, e in ipairs(leftHand) do
				e.part.Parent = nil -- (kept for the next viewmodel: it can't be rebuilt cheaply)
			end
		end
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
			-- (the glove and its LED follow your hand, which slides along the handle while blocking)
			table.insert(parts, { part = p, rel = gripRef:ToObjectSpace(src.CFrame), hand = name == "ViewHand" or name == "HandGlow" })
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
	buildLeftHand()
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
	return char ~= nil and tool ~= nil and tool.Parent == char and axeAllowed() and cam.CameraType == Enum.CameraType.Custom
		and blockK <= 0 and not blockUp
end

-- may the guard be up right now (on this screen)?
local function canBlock()
	local char = myRoot()
	local cam = workspace.CurrentCamera
	return char ~= nil and tool ~= nil and tool.Parent == char and axeAllowed() and cam.CameraType == Enum.CameraType.Custom
		and os.clock() >= blockCooldownUntil and player:GetAttribute("Sliding") ~= true
		and (os.clock() - swingStart) * strikeRate(player) >= AxeConfig.IMPACT_AT -- (a swing already landing finishes first)
end

local function setBlock(up)
	if up == blockUp then
		return
	end
	blockUp = up
	player:SetAttribute("AxeBlocking", up or nil) -- (SpinetinglerSprint: no sprint or slide, slower walk)
	if blockRemote then
		blockRemote:FireServer(up)
	end
	if up then
		local _, _, hrp = myRoot()
		sfx("axeBlock", hrp and hrp.Position)
	end
end

local function onBlockInput(_, state)
	if state == Enum.UserInputState.Begin then
		blockWant = true
	elseif state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then
		blockWant = false
	end
	return Enum.ContextActionResult.Pass -- (right drag still turns the camera in third person)
end

-- a blow landed on your guard (the server said so: your character's BlockedAt)
local function onBlocked()
	blockImpactAt = os.clock()
	blockCooldownUntil = blockImpactAt + AxeConfig.BLOCK_COOLDOWN
	blockWant = false -- (raise it again with a fresh press)
	glowFlash = 1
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
	local kind, target = AxeConfig.findTarget(hrp.CFrame, CollectionService:GetTagged(BARRIER_TAG), CollectionService:GetTagged(ORE_TAG), swingHint, CollectionService:GetTagged("Coffin"))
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
	elseif kind == "coffin" then
		local at = target.PrimaryPart.Position + Vector3.new(0, 2.2, 0)
		local stone = target:GetAttribute("Kind") == "stone"
		sfx(stone and "coffinStone" or "coffinWood", at)
		if stone then
			sparks(at:Lerp(hrp.Position, 0.35), ((hrp.Position - at) * Vector3.new(1, 0, 1)).Unit)
		end
		hitKind = stone and "stone" or "wood"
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
	nextSwing = now + AxeConfig.COOLDOWN / strikeRate(player)
	swingStart = now
	impactDone = false
	hitKind = nil
	swingHint = hint
	if swingRemote then
		swingRemote:FireServer(hint)
	end
	task.delay(AxeConfig.WINDUP * 0.7 / strikeRate(player), function()
		if swingStart == now then
			local _, _, hrp = myRoot()
			sfx("swing", hrp and hrp.Position)
		end
	end)
end

local hooked = setmetatable({}, { __mode = "k" }) -- tools whose Activated is already connected
-- Phones: tap the screen to swing (Roblox's tool tap), hold the BLOCK button to guard
-- (ReplicatedStorage.TouchControls; only shown while the axe is out)
require(game:GetService("ReplicatedStorage"):WaitForChild("TouchControls")).add("Block", {
	label = "BLOCK",
	slot = "block",
	hold = true,
	visible = function()
		return tool ~= nil
	end,
	onDown = function()
		if tool then
			blockWant = true
		end
	end,
	onUp = function()
		blockWant = false
	end,
})
local function onEquipped(t)
	tool = t
	equippedAt = os.clock()
	blockWant, blockK = false, 0
	ContextActionService:BindAction(BLOCK_ACTION, onBlockInput, false, Enum.UserInputType.MouseButton2, Enum.KeyCode.ButtonL2)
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
		ContextActionService:UnbindAction(BLOCK_ACTION)
		blockWant, blockK = false, 0
		setBlock(false)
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
	ContextActionService:UnbindAction(BLOCK_ACTION)
	blockWant, blockK, blockCooldownUntil = false, 0, 0
	setBlock(false)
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
	if m and (CollectionService:HasTag(m, ORE_TAG) or CollectionService:HasTag(m, "Coffin")) then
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

local blockAmt = setmetatable({}, { __mode = "k" }) -- char -> 0..1 how far that body's guard is up
local stanceAmt = setmetatable({}, { __mode = "k" }) -- char -> { c = crouched 0..1, s = sliding 0..1 }
local seenBlocking = setmetatable({}, { __mode = "k" }) -- char -> last Blocking value seen (for the raise sound)
local seenBlockedAt = setmetatable({}, { __mode = "k" }) -- char -> last BlockedAt seen (for the impact)

local function joint(char, partName, jointName)
	local part = char:FindFirstChild(partName)
	return part and part:FindFirstChild(jointName)
end

local function poseBodies(dt, selfFirstPerson)
	local serverNow = workspace:GetServerTimeNow()
	for _, plr in ipairs(Players:GetPlayers()) do
		local char = plr.Character
		local axe = char and char:FindFirstChild("Axe")
		if axe and axe:IsA("Tool") then
			local hrp = char:FindFirstChild("HumanoidRootPart")

			-- the guard: a blow just landed on it? (once per new BlockedAt; the first value seen is old news)
			local blockedAt = char:GetAttribute("BlockedAt")
			if seenBlockedAt[char] == nil then
				seenBlockedAt[char] = blockedAt or false
			elseif typeof(blockedAt) == "number" and blockedAt ~= seenBlockedAt[char] then
				seenBlockedAt[char] = blockedAt
				if serverNow - blockedAt < 1 then
					sfx("blockHit", hrp and hrp.Position)
					if plr == player then
						onBlocked()
					end
				end
			end
			local blocking = char:GetAttribute("Blocking") == true
			if plr ~= player and blocking and seenBlocking[char] == false then
				-- (your own guard is heard the moment you raise it)
				sfx("axeBlock", hrp and hrp.Position)
				task.delay(AxeConfig.BLOCK_RAISE * AxeConfig.BLOCK_CATCH_K, function()
					if char:GetAttribute("Blocking") then
						sfx("axeCatch", hrp and hrp.Position)
					end
				end)
			end
			seenBlocking[char] = blocking

			local amt
			if plr == player then
				-- (in first person the viewmodel's hands do it: raised real arms would poke into view)
				amt = selfFirstPerson and 0 or smooth(blockK)
			else
				amt = damp(blockAmt[char] or 0, blocking and 1 or 0, blocking and 14 or 9, dt)
				blockAmt[char] = amt
			end
			local shove = 0
			if typeof(blockedAt) == "number" and not (plr == player and selfFirstPerson) then
				local k = (serverNow - blockedAt) / AxeConfig.BLOCK_IMPACT_TIME
				if k >= 0 and k < 1 then
					shove = math.sin(math.min(k / 0.15, 1) * math.pi * 0.5) * (1 - k) ^ 2
				end
			end

			-- the swing on top of the tool-holding pose
			local t
			if plr == player then
				t = (os.clock() - swingStart) * strikeRate(player)
			else
				local at = axe:GetAttribute("SwingAt")
				t = typeof(at) == "number" and (serverNow - at) * (axe:GetAttribute("SwingRate") or 1) or math.huge
			end
			local sh, el, wa
			if t >= 0 and t < AxeConfig.TOTAL then
				sh, el, wa = bodyPose(t)
			end

			-- crouched / sliding (yours from this screen at once, everyone else's from their character)
			local sliding, crouched
			if plr == player then
				sliding = player:GetAttribute("Sliding") == true
				crouched = player:GetAttribute("Crouching") == true
			else
				sliding = char:GetAttribute("Sliding") == true
				crouched = char:GetAttribute("Crouching") == true
			end
			crouched = crouched and not sliding -- (the server keeps Crouching on through a slide)
			local st = stanceAmt[char]
			if not st then
				st = { c = 0, s = 0 }
				stanceAmt[char] = st
			end
			st.c = damp(st.c, crouched and 1 or 0, 11, dt)
			st.s = damp(st.s, sliding and 1 or 0, sliding and 16 or 8, dt)
			local cw, sw = st.c * (1 - amt), st.s * (1 - amt) -- (the guard wins over both)
			if plr == player and selfFirstPerson then
				cw, sw = 0, 0 -- (in first person the viewmodel does it)
			end

			if sh or amt > 0.001 or shove > 0.001 or cw > 0.001 or sw > 0.001 then
				-- one offset per joint per frame (offsetJoint replaces its own last write)
				local B = AxeConfig.BLOCK_BODY
				local C, S = AxeConfig.BODY_CROUCH, AxeConfig.BODY_SLIDE
				local sv = AxeConfig.BLOCK_BODY_SHOVE * shove
				local rs = angles((sh or Vector3.zero) + B.rightShoulder * amt + sv + C.rightShoulder * cw + S.rightShoulder * sw)
				local re = angles((el or Vector3.zero) + B.rightElbow * amt + C.rightElbow * cw + S.rightElbow * sw)
				local wa2 = angles((wa or Vector3.zero) + B.waist * amt)
				local j = joint(char, "RightUpperArm", "RightShoulder")
				if j then
					offsetJoint(j, rs)
				end
				j = joint(char, "RightLowerArm", "RightElbow")
				if j then
					offsetJoint(j, re)
				end
				j = joint(char, "UpperTorso", "Waist")
				if j then
					offsetJoint(j, wa2)
				end
				if amt > 0.001 or shove > 0.001 or cw > 0.001 or sw > 0.001 then
					j = joint(char, "RightHand", "RightWrist")
					if j then
						offsetJoint(j, angles(B.rightWrist * amt + C.rightWrist * cw + S.rightWrist * sw))
					end
					j = joint(char, "LeftUpperArm", "LeftShoulder")
					if j then
						offsetJoint(j, angles(B.leftShoulder * amt + sv + C.leftShoulder * cw + S.leftShoulder * sw))
					end
					j = joint(char, "LeftLowerArm", "LeftElbow")
					if j then
						offsetJoint(j, angles(B.leftElbow * amt + C.leftElbow * cw + S.leftElbow * sw))
					end
				end
			end
		end
	end
end

--// THE SLIDE: into the brace, chattering over the ground, flicking back out ------
local slideP, slideR = Vector3.zero, Vector3.zero -- last frame's slide offset
local slideFromP, slideFromR = Vector3.zero, Vector3.zero -- where the current change (in/out) started from

local function slidePose(now, sliding, speedFrac)
	local SK = AxeConfig.SLIDE_KEYS
	if sliding then
		local k = math.clamp((now - slideT0) / AxeConfig.SLIDE_IN, 0, 1)
		local e = easeOutBack(k)
		local p = slideFromP:Lerp(SK.brace.p, e)
		local r = slideFromR:Lerp(SK.brace.r, e)
		-- the blade chattering over the ground (fades in with the drop, scales with your speed)
		local amp = AxeConfig.SLIDE_SHUDDER * speedFrac * k
		local n1, n2 = math.noise(now * 31, 7.3), math.noise(now * 27, 1.9)
		return p + Vector3.new(n1, n2, 0) * amp, r + Vector3.new(n2 * 2.5, 0, n1 * 3) * amp
	end
	local k = (now - slideT1) / AxeConfig.SLIDE_OUT
	if k >= 0 and k < 1 then
		-- back up to the ready pose through a flick (the top of the arc is SLIDE_KEYS.flick)
		local e = easeOutCubic(k)
		local arc = math.sin(k * math.pi) * (1 - k * 0.4)
		return slideFromP:Lerp(Vector3.zero, e) + SK.flick.p * arc, slideFromR:Lerp(Vector3.zero, e) + SK.flick.r * arc
	end
	return Vector3.zero, Vector3.zero
end

-- your left hand in a slide: where its fist sits (camera space, where its grip would be). Slapped down
-- onto the ground with a small bounce, shuddering over it with your speed, pulled back out smoothly.
local function slideHandPose(now, k, landing, speedFrac)
	local e = landing and easeOutBack(k) or smooth(k)
	local amp = AxeConfig.SLIDE_HAND_SHUDDER * speedFrac * k
	local n1, n2 = math.noise(now * 29, 4.1), math.noise(now * 33, 8.6)
	local chatter = CFrame.new(n1 * amp * 0.6, math.abs(n2) * amp, 0) * CFrame.Angles(n2 * amp * 3, 0, n1 * amp * 4)
	return workspace.CurrentCamera.CFrame * CFrame.new(AxeConfig.SLIDE_HAND_FROM * (1 - e)) * AxeConfig.SLIDE_HAND * chatter
end

-- going down into a crouch: a dip that settles with a small overshoot (standing up: the same, lifting).
-- Signed: 0 at both ends, so it never pops.
local function crouchSettle(now)
	local k = (now - crouchChangeAt) / AxeConfig.CROUCH_SETTLE_TIME
	if k < 0 or k >= 1 then
		return 0
	end
	return math.sin(k * math.pi * 1.5) * (1 - k) ^ 2 * crouchChangeDir
end

-- a blow on your guard: 0..1 how hard it is shoving the axe back right now
local function blockShove(now)
	local k = (now - blockImpactAt) / AxeConfig.BLOCK_IMPACT_TIME
	if k < 0 or k >= 1 then
		return 0, k
	end
	return math.sin(math.min(k / 0.12, 1) * math.pi * 0.5) * (1 - k) ^ 2, k
end

local BLOCK_MIN_CHANGE = 0.13 -- seconds between raise/lower messages (keeps under the server's limit)
local blockChangedAt = -math.huge

--// EVERY FRAME (after the camera and the sprint script) ---------------
RunService:BindToRenderStep("SpinetinglerAxe", Enum.RenderPriority.Camera.Value + 3, function(dt)
	dt = math.min(dt, 0.05)
	local cam = workspace.CurrentCamera
	local now = os.clock()
	local char, hum, hrp = myRoot()
	local t = (now - swingStart) * strikeRate(player) -- (Improved Strike runs the swing faster)

	-- the hit lands (on your screen)
	if not impactDone and t >= AxeConfig.IMPACT_AT then
		impactDone = true
		localImpact()
	end
	glowFlash = math.max(0, glowFlash - dt * 3.5)

	-- the guard: up while the input is held and allowed; a blocked blow holds it up a moment, then drops it
	local wantUp = blockWant and canBlock()
	if wantUp ~= blockUp and now - blockChangedAt >= BLOCK_MIN_CHANGE then
		blockChangedAt = now
		setBlock(wantUp)
	end
	local shove = blockShove(now)
	local guardHeld = blockUp or (now - blockImpactAt < AxeConfig.BLOCK_IMPACT_HOLD)
	local prevK = blockK
	if guardHeld then
		blockK = math.min(1, blockK + dt / AxeConfig.BLOCK_RAISE)
	else
		blockK = math.max(0, blockK - dt / AxeConfig.BLOCK_LOWER)
	end
	if blockUp and prevK < AxeConfig.BLOCK_CATCH_K and blockK >= AxeConfig.BLOCK_CATCH_K then
		blockCatchAt = now -- your left hand closes on the axe
		sfx("axeCatch", hrp and hrp.Position)
	end

	local active = tool ~= nil and char ~= nil and tool.Parent == char and axeAllowed() and cam.CameraType == Enum.CameraType.Custom
	local head = char and char:FindFirstChild("Head")
	-- (crouching/sliding drops the camera by the Humanoid's CameraOffset: that is still first person)
	local firstPerson = active and head ~= nil and (cam.CFrame.Position - head.Position).Magnitude < 1.6 + hum.CameraOffset.Magnitude

	poseBodies(dt, firstPerson and view ~= nil)

	-- camera swing (only for your own swings, only in play), and the jolt of a blow on your guard
	local sp, sr, camDeg, fovPunch = swingPose(t)
	camDeg += AxeConfig.CAM_BLOCK_IMPACT * shove
	fovPunch += 2 * shove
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

	-- bob with your steps; the sprint carry and the slide
	local vel = hrp.AssemblyLinearVelocity
	local speed = Vector3.new(vel.X, 0, vel.Z).Magnitude
	local grounded = hum.FloorMaterial ~= Enum.Material.Air
	local sliding = player:GetAttribute("Sliding") == true
	-- the crouch carry: eased in and out, with a dip as you go down (a lift as you stand) that settles
	local crouching = player:GetAttribute("Crouching") == true and not sliding
	if crouching ~= wasCrouching then
		wasCrouching = crouching
		crouchChangeAt = now
		crouchChangeDir = crouching and 1 or -1
	end
	crouchK = damp(crouchK, crouching and 1 or 0, 3 / (crouching and AxeConfig.CROUCH_IN or AxeConfig.CROUCH_OUT), dt)
	local settle = crouchSettle(now)
	local crouchP = AxeConfig.CROUCH_VIEW.p * crouchK + AxeConfig.CROUCH_SETTLE.p * settle
	local crouchR = AxeConfig.CROUCH_VIEW.r * crouchK + AxeConfig.CROUCH_SETTLE.r * settle

	bobAmt = damp(bobAmt, (grounded and not sliding and speed > 1) and math.clamp(speed / 16, 0, 1.6) or 0, 8, dt)
	-- (crouched, the steps are slower and heavier: more sway and roll, less bounce)
	bobPhase = (bobPhase + dt * (4 + speed * 0.32) * (1 - 0.3 * crouchK)) % (math.pi * 2)
	local bob = Vector3.new(math.cos(bobPhase) * 0.045 * (1 + 0.9 * crouchK), -math.abs(math.sin(bobPhase)) * 0.06 * (1 - 0.35 * crouchK), 0) * bobAmt * AxeConfig.VIEW_BOB
	crouchR += Vector3.new(0, 0, math.cos(bobPhase) * AxeConfig.CROUCH_CREEP * crouchK * math.min(bobAmt * 2, 1))
	sprintBlend = damp(sprintBlend, (grounded and not sliding and speed > 26 and t > AxeConfig.TOTAL) and 1 or 0, 7, dt)
	if sliding ~= wasSliding then
		wasSliding = sliding
		slideFromP, slideFromR = slideP, slideR -- (a slide chained mid-flick starts from wherever the axe is)
		if sliding then
			slideT0 = now
		else
			slideT1 = now
		end
	end
	slideP, slideR = slidePose(now, sliding, math.clamp(speed / AxeConfig.SLIDE_FULL_SPEED, 0, 1))

	-- raising it in on equip
	local ek = math.clamp((now - equippedAt) / AxeConfig.EQUIP_TIME, 0, 1)
	local raise = 1 - easeOutBack(ek)
	local equipCF = CFrame.new(0.35 * raise, -1.4 * raise, 0.5 * raise) * CFrame.Angles(0.9 * raise, 0, 0.5 * raise)

	local breathe = math.sin(now * 1.6) * 0.012
	local stance = CFrame.new():Lerp(AxeConfig.VIEW_SPRINT, sprintBlend)
	local root = cam.CFrame
		* CFrame.new(sp + slideP + crouchP + bob + Vector3.new(swayX * 0.6, swayY * 0.5 + breathe, 0))
		* equipCF
		* AxeConfig.VIEW_OFFSET
		* stance
		* CFrame.Angles(swayY * 0.4, swayX * 0.5, swayR * 0.5)
		* angles(sr + slideR + crouchR)

	-- the guard. Your right hand (handRoot) only tilts, taking the shortest way to the guard, and slides
	-- BLOCK_HAND_SLIDE down the handle; the axe (root) tips over through it, turning BLOCK_HAND_TWIST in
	-- your fist. Both meet BLOCK_POSE exactly at the end. Then the head end drops into your left hand.
	local handRoot = root
	local e = smooth(blockK)
	local twist = AxeConfig.BLOCK_HAND_TWIST
	if e > 0 then
		local I, C = AxeConfig.BLOCK_IMPACT, AxeConfig.BLOCK_CATCH
		local ck = (now - blockCatchAt) / AxeConfig.BLOCK_CATCH_TIME
		local catch = (ck >= 0 and ck < 1) and math.sin(ck * math.pi) * (1 - ck) or 0
		local tremble = shove * 0.02
		local guard = cam.CFrame
			* CFrame.new(bob * 0.5 + I.p * shove + C.p * catch + Vector3.new(swayX * 0.5 + rng:NextNumber(-tremble, tremble), swayY * 0.4 + breathe + rng:NextNumber(-tremble, tremble), 0))
			* AxeConfig.BLOCK_POSE
			* CFrame.Angles(swayX * 0.3, swayR * 0.3, swayY * 0.3)
			* angles(I.r * shove + C.r * catch)
		local slide = AxeConfig.BLOCK_HAND_SLIDE * smooth(math.clamp(blockK / 0.7, 0, 1))
		handRoot = root:Lerp(guard * CFrame.new(0, -AxeConfig.BLOCK_HAND_SLIDE, 0) * CFrame.Angles(0, twist, 0), e)
		root = handRoot * CFrame.new(0, slide, 0) * CFrame.Angles(0, -twist * e, 0)
	end
	for _, p in ipairs(view.parts) do
		p.part.CFrame = (p.hand and handRoot or root) * p.rel
	end
	for _, g in ipairs(view.glows) do
		g.Transparency = glowT
	end

	-- the left hand comes up from below as the axe tips over, closing on the handle at the catch
	-- (held the same way round as the right hand, so it turns the handle by the same twist)
	-- (sliding instead: it drops to the ground beside you, knuckles skimming the dirt)
	local handTarget = (sliding and blockK <= 0) and 1 or 0
	if handTarget > slideHandK then
		slideHandK = math.min(1, slideHandK + dt / AxeConfig.SLIDE_HAND_IN)
	else
		slideHandK = math.max(0, slideHandK - dt / AxeConfig.SLIDE_HAND_OUT)
	end
	if leftHand then
		local hk = math.clamp((blockK - 0.4) / (AxeConfig.BLOCK_CATCH_K - 0.4), 0, 1)
		local show = hk > 0 or slideHandK > 0
		local reach, grip
		if hk > 0 then
			reach = cam.CFrame * CFrame.new(Vector3.new(-0.7, -1.3, 0.45) * (1 - easeOutCubic(hk))) * cam.CFrame:Inverse()
			grip = root * CFrame.new(0, AxeConfig.BLOCK_LEFT_GRIP, 0) * CFrame.Angles(0, twist + AxeConfig.BLOCK_LEFT_TURN, 0)
		elseif slideHandK > 0 then
			reach = CFrame.identity
			grip = slideHandPose(now, slideHandK, handTarget > 0, math.clamp(speed / AxeConfig.SLIDE_FULL_SPEED, 0, 1))
		end
		for _, l in ipairs(leftHand) do
			if show then
				l.part.CFrame = reach * grip * l.rel
				l.part.Parent = view.model
				if l.glow then
					l.part.Transparency = glowT
				end
			elseif l.part.Parent then
				l.part.Parent = nil
			end
		end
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

-- self-check: the slide flick lands exactly on the ready pose, and a blow's shove starts and ends at rest
do
	slideFromP, slideFromR, slideT1 = Vector3.one, Vector3.one, 0
	local p, r = slidePose(AxeConfig.SLIDE_OUT - 1e-4, false, 0)
	assert(p.Magnitude < 0.01 and r.Magnitude < 0.01, "the slide flick does not end on the ready pose")
	slideFromP, slideFromR, slideT1 = Vector3.zero, Vector3.zero, -math.huge
	crouchChangeAt, crouchChangeDir = 0, 1
	assert(math.abs(crouchSettle(0)) < 1e-6 and math.abs(crouchSettle(AxeConfig.CROUCH_SETTLE_TIME - 1e-4)) < 1e-4, "the crouch dip pops")
	crouchChangeAt, crouchChangeDir = -math.huge, 0
	blockImpactAt = 0
	assert(blockShove(0) < 1e-6 and blockShove(AxeConfig.BLOCK_IMPACT_TIME - 1e-4) < 1e-4, "a blow on the guard pops")
	blockImpactAt = -math.huge
end
