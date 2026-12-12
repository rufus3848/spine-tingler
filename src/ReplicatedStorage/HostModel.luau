--[[
	SPINETINGLER - The Host (model + animation)
	------------------------------------------------------------
	SETUP: ModuleScript in ReplicatedStorage (used by HostAI on the server and HostClient on
	each player). Nothing to place by hand.

	The Host is built out of plain parts: an unnaturally tall, thin figure in a rotten crimson
	tailcoat and a battered top hat. Chalk-white face, black eye-pits with a red pinprick in each,
	and a grin that runs far too wide, on a neck that stretches when it is interested in you.

	Every part is anchored. A part knows which "bone" it hangs off and where (the attributes Bone
	and Offset), so any client can rebuild the rig from the replicated model alone. The server only
	says where the Host stands (the model's Base attribute) and what it is doing (Anim + AnimT0, in
	server time); each client poses it every frame, so every player sees the same animation.

	  HostModel.build()                      -> Model (rest pose, at the origin)
	  HostModel.animate(anim, t, ctx)       -> pose (a table of joint angles)
	  HostModel.apply(model, base, pose)    poses every part (client: every frame)
	  HostModel.headPosition(base, pose)    where its head is (for cameras)
]]

local HostModel = {}

-- seconds; the server and every client follow the same timeline
HostModel.TIMING = {
	intro = 2.8, -- the bow and the hat tip when the game begins
	react = 0.9, -- the gleeful little dance after a wrong answer
	blink = 0.3, -- gone for this long between vanishing and appearing
	eat = 2.7, -- the whole meal
	grab = 0.45, -- (within eat) it has hold of you
	chomp = 1.0, -- (within eat) the bite
	gulp = 2.15, -- (within eat) the swallow
	laugh = 1.3, -- back at the door, laughing
	sulk = 3.2, -- you got it right: the tantrum, the slow clap, the hat
}
HostModel.EAT_DISTANCE = 4.4 -- studs behind its victim that it appears

local SKIN = Color3.fromRGB(200, 194, 182) -- chalky white
local SKIN_SHADE = Color3.fromRGB(150, 141, 132)
local COAT = Color3.fromRGB(96, 11, 15)
local COAT_DARK = Color3.fromRGB(46, 6, 9)
local BLACK = Color3.fromRGB(10, 9, 10)
local SHIRT = Color3.fromRGB(196, 188, 170)
local GOLD = Color3.fromRGB(170, 130, 50)
local MOUTH = Color3.fromRGB(30, 3, 6)
local TOOTH = Color3.fromRGB(236, 230, 212)
local EYE = Color3.fromRGB(255, 36, 28)
local BOW = Color3.fromRGB(150, 16, 18)

-- proportions (studs)
local FOOT = 0.3
local THIGH = 3.9
local SHIN = 3.9
local HIP_Y = FOOT + SHIN + THIGH
local TORSO = 3.8
local UARM = 3.5
local LARM = 3.3
local NECK = 1.5
HostModel.HIP_Y = HIP_Y
HostModel.TORSO = TORSO
HostModel.HEIGHT = HIP_Y + TORSO + NECK + 2.7 + 2.4

local function A(x, y, z)
	return CFrame.Angles(x or 0, y or 0, z or 0)
end

--// THE REST POSE ---------------------------------------------------------
-- Angles are radians. Body: +X leans back / -X forward. Head: +X looks up. Arms and legs:
-- +X swings forward, "Out" spreads away from the body. Elbows +X bend forward, knees -X bend back.
local REST = {
	bob = 0, shiftX = 0, shiftZ = 0,
	hipX = 0, hipY = 0, hipZ = 0,
	spineX = -0.06, spineY = 0, spineZ = 0,
	neckX = 0.05, neckY = 0, neckZ = 0, neckLen = NECK,
	headX = 0, headY = 0, headZ = 0,
	jaw = 0,
	hatX = 0, hatZ = 0, hatLift = 0,
	armLX = 0.1, armLY = 0, armLOut = 0.1, elbowL = 0.2, wristL = 0, curlL = 0.35, spreadL = 0.1,
	armRX = 0.1, armRY = 0, armROut = 0.1, elbowR = 0.2, wristR = 0, curlR = 0.35, spreadR = 0.1,
	legLX = 0, legLOut = 0.04, kneeL = -0.02, ankleL = 0,
	legRX = 0, legROut = 0.04, kneeR = -0.02, ankleR = 0,
	f1 = 0, f2 = 0, f3 = 0, f4 = 0, -- extra curl per finger (both hands)
	track = 1, -- how much its head turns to follow whoever it is looking at
}
HostModel.REST = REST

--// THE SKELETON ----------------------------------------------------------
-- base: where its feet are (facing -Z). Returns bone name -> CFrame.
function HostModel.bones(base, p)
	local b = {}
	local hips = base * CFrame.new(p.shiftX, HIP_Y + p.bob, p.shiftZ) * A(p.hipX, p.hipY, p.hipZ)
	b.hips = hips
	local torso = hips * A(p.spineX, p.spineY, p.spineZ)
	b.torso = torso
	local neck = torso * CFrame.new(0, TORSO, 0) * A(p.neckX, p.neckY, p.neckZ)
	b.neck = neck
	local head = neck * CFrame.new(0, p.neckLen, 0) * A(p.headX, p.headY, p.headZ)
	b.head = head
	b.jaw = head * CFrame.new(0, 0.62, -0.42) * A(-p.jaw, 0, 0)
	b.hat = head * CFrame.new(0, 2.5 + p.hatLift, 0) * A(p.hatX, 0, p.hatZ)
	for _, side in ipairs({ "L", "R" }) do
		local s = side == "L" and -1 or 1
		local sh = torso * CFrame.new(s * 1.12, TORSO - 0.4, 0) * A(p["arm" .. side .. "X"], p["arm" .. side .. "Y"] * s, s * p["arm" .. side .. "Out"])
		b["uArm" .. side] = sh
		local el = sh * CFrame.new(0, -UARM, 0) * A(p["elbow" .. side], 0, 0)
		b["lArm" .. side] = el
		local hand = el * CFrame.new(0, -LARM, 0) * A(p["wrist" .. side], 0, 0)
		b["hand" .. side] = hand
		local curl, spread = p["curl" .. side], p["spread" .. side]
		for i = 1, 4 do
			local k = i - 2.5
			b["finger" .. side .. i] = hand * CFrame.new(k * 0.15, -0.7, 0) * A(curl + p["f" .. i], 0, k * spread)
		end
		local hip = hips * CFrame.new(s * 0.5, 0, 0) * A(p["leg" .. side .. "X"], 0, s * p["leg" .. side .. "Out"])
		b["thigh" .. side] = hip
		local knee = hip * CFrame.new(0, -THIGH, 0) * A(p["knee" .. side], 0, 0)
		b["shin" .. side] = knee
		b["foot" .. side] = knee * CFrame.new(0, -SHIN, 0) * A(p["ankle" .. side], 0, 0)
	end
	return b
end

function HostModel.headPosition(base, pose)
	return (HostModel.bones(base, pose).head * CFrame.new(0, 1.3, 0)).Position
end

--// BUILDING IT -----------------------------------------------------------
local function newPart(model, name, size, color, material, bone, offset, shape)
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if shape == "blob" then
		local m = Instance.new("SpecialMesh")
		m.MeshType = Enum.MeshType.Sphere
		m.Parent = p
	elseif shape == "ball" then
		p.Shape = Enum.PartType.Ball
	elseif shape == "cyl" then
		-- (a cylinder's axis is X: stood upright, `size` is given as height, diameter, diameter)
		p.Shape = Enum.PartType.Cylinder
		offset = offset * A(0, 0, math.pi / 2)
	elseif shape == "wedge" then
		local m = Instance.new("SpecialMesh")
		m.MeshType = Enum.MeshType.Wedge
		m.Parent = p
	end
	p:SetAttribute("Bone", bone)
	p:SetAttribute("Offset", offset)
	p.Parent = model
	return p
end

function HostModel.build()
	local model = Instance.new("Model")
	model.Name = "TheHost"
	local root = Instance.new("Part")
	root.Name = "Root"
	root.Size = Vector3.new(2, 2, 2)
	root.Transparency = 1
	root.Anchored = true
	root.CanCollide = false
	root.CanQuery = false
	root.CanTouch = false
	root.Parent = model
	model.PrimaryPart = root

	local fabric = Enum.Material.Fabric
	local function P(name, bone, size, x, y, z, color, material, shape, rot)
		return newPart(model, name, size, color, material, bone, CFrame.new(x, y, z) * (rot or CFrame.identity), shape)
	end

	-- the head: long chalk-white face
	P("Skull", "head", Vector3.new(1.75, 2.75, 1.7), 0, 1.3, 0, SKIN, Enum.Material.Slate, "blob")
	P("Chin", "head", Vector3.new(1.1, 1, 1.1), 0, 0.55, -0.1, SKIN, Enum.Material.Slate, "blob")
	for _, s in ipairs({ -1, 1 }) do
		P("Cheek", "head", Vector3.new(0.5, 0.36, 0.42), s * 0.6, 1.12, -0.6, SKIN_SHADE, Enum.Material.Slate, "blob")
		P("EyePit", "head", Vector3.new(0.56, 0.74, 0.3), s * 0.38, 1.78, -0.7, BLACK, Enum.Material.SmoothPlastic, "blob", A(0, 0, s * -0.3))
		local pupil = P("Pupil", "head", Vector3.new(0.15, 0.15, 0.15), s * 0.37, 1.72, -0.84, EYE, Enum.Material.Neon, "ball")
		pupil.CastShadow = false
		-- the grin carries on up its cheeks, far too wide
		P("GrinLine", "head", Vector3.new(0.62, 0.07, 0.12), s * 0.84, 1.03, -0.55, BLACK, Enum.Material.SmoothPlastic, nil, A(0, s * 0.75, s * 0.55))
		P("Brow", "head", Vector3.new(0.6, 0.1, 0.16), s * 0.4, 2.2, -0.68, SKIN_SHADE, Enum.Material.Slate, nil, A(0, 0, s * 0.35))
	end
	P("Nose", "head", Vector3.new(0.18, 0.4, 0.2), 0, 1.4, -0.86, SKIN_SHADE, Enum.Material.Slate, "wedge", A(0, math.pi, 0))
	P("Mouth", "head", Vector3.new(1.4, 0.48, 0.42), 0, 0.82, -0.62, MOUTH, Enum.Material.SmoothPlastic, "blob")
	for i = 0, 10 do
		local x = -0.6 + i * 0.12
		local tooth = P("Tooth", "head", Vector3.new(0.1, 0.2, 0.08), x, 0.9, -0.8 + 0.16 * (x / 0.6) ^ 2, TOOTH, Enum.Material.SmoothPlastic)
		tooth.CastShadow = false
	end
	-- the jaw (hinged: it opens wide enough to fit a head)
	P("Jaw", "jaw", Vector3.new(1.3, 0.42, 1.0), 0, -0.2, -0.22, SKIN, Enum.Material.Slate, "blob")
	P("Tongue", "jaw", Vector3.new(0.7, 0.16, 0.6), 0, 0, -0.25, Color3.fromRGB(120, 26, 34), Enum.Material.SmoothPlastic, "blob")
	for i = 0, 9 do
		local x = -0.54 + i * 0.12
		local tooth = P("Tooth", "jaw", Vector3.new(0.1, 0.18, 0.08), x, 0.06, -0.6 + 0.16 * (x / 0.54) ^ 2, TOOTH, Enum.Material.SmoothPlastic)
		tooth.CastShadow = false
	end
	-- the top hat: battered, with a blood-red band
	P("Brim", "hat", Vector3.new(0.12, 2.8, 2.8), 0, 0, 0, BLACK, fabric, "cyl")
	P("Crown", "hat", Vector3.new(2.4, 1.6, 1.6), 0.05, 1.2, 0, BLACK, fabric, "cyl", A(0.06, 0, 0.05))
	P("Band", "hat", Vector3.new(0.36, 1.66, 1.66), 0, 0.3, 0, BOW, fabric, "cyl")
	local card = P("Card", "hat", Vector3.new(0.5, 0.72, 0.04), 0.72, 0.62, -0.32, SHIRT, Enum.Material.SmoothPlastic, nil, A(0, -0.9, 0.3))
	local mark = Instance.new("SurfaceGui")
	mark.Face = Enum.NormalId.Front
	mark.PixelsPerStud = 80
	mark.LightInfluence = 1
	mark.Parent = card
	local q = Instance.new("TextLabel")
	q.Size = UDim2.fromScale(1, 1)
	q.BackgroundTransparency = 1
	q.Text = "?"
	q.TextScaled = true
	q.TextColor3 = BOW
	q.FontFace = Font.new("rbxasset://fonts/families/Oswald.json", Enum.FontWeight.Bold)
	q.Parent = mark
	-- the neck (stretches)
	local neck = P("Neck", "neck", Vector3.new(0.4, NECK, 0.4), 0, NECK / 2, 0, SKIN_SHADE, Enum.Material.Slate)
	neck:SetAttribute("Stretch", true)
	-- the body: tailcoat, frilled collar, bow tie
	P("Coat", "torso", Vector3.new(1.95, TORSO, 1.05), 0, TORSO / 2, 0, COAT, fabric)
	P("Shirt", "torso", Vector3.new(0.55, 2.7, 0.06), 0, TORSO - 1.4, -0.53, SHIRT, fabric)
	for _, s in ipairs({ -1, 1 }) do
		P("Lapel", "torso", Vector3.new(0.26, 2.2, 0.07), s * 0.4, TORSO - 1.25, -0.56, COAT_DARK, fabric, nil, A(0, 0, s * 0.18))
		P("Shoulder", "torso", Vector3.new(0.9, 0.55, 1.0), s * 1.0, TORSO - 0.35, 0, COAT, fabric, "blob")
		P("BowWing", "torso", Vector3.new(0.42, 0.3, 0.14), s * 0.24, TORSO - 0.42, -0.6, BOW, fabric, nil, A(0, 0, s * 0.15))
		for _, y in ipairs({ 0.9, 1.5, 2.1 }) do
			P("Button", "torso", Vector3.new(0.14, 0.14, 0.14), s * 0.45, y, -0.55, GOLD, Enum.Material.Metal, "ball")
		end
	end
	P("Knot", "torso", Vector3.new(0.16, 0.16, 0.16), 0, TORSO - 0.42, -0.64, BOW, fabric, "ball")
	P("Collar", "torso", Vector3.new(1.5, 0.38, 1.15), 0, TORSO, 0, SHIRT, fabric, "blob")
	P("Pelvis", "hips", Vector3.new(1.6, 0.9, 1.0), 0, -0.05, 0, BLACK, fabric)
	for _, s in ipairs({ -1, 1 }) do
		P("CoatTail", "hips", Vector3.new(0.78, 3.1, 0.12), s * 0.4, -1.4, 0.5, COAT_DARK, fabric, nil, A(0.14, 0, s * 0.06))
	end
	-- arms, long hands, longer fingers
	for _, side in ipairs({ "L", "R" }) do
		P("Sleeve", "uArm" .. side, Vector3.new(0.62, UARM, 0.62), 0, -UARM / 2, 0, COAT, fabric)
		P("Cuff", "lArm" .. side, Vector3.new(0.6, 0.34, 0.6), 0, -0.1, 0, SHIRT, fabric)
		P("Forearm", "lArm" .. side, Vector3.new(0.32, LARM, 0.32), 0, -LARM / 2, 0, SKIN_SHADE, Enum.Material.Slate)
		P("Palm", "hand" .. side, Vector3.new(0.66, 0.8, 0.22), 0, -0.35, 0, SKIN, Enum.Material.Slate)
		for i = 1, 4 do
			local len = (i == 2 or i == 3) and 1.35 or 1.1
			P("Finger", "finger" .. side .. i, Vector3.new(0.1, len, 0.1), 0, -len / 2, 0, SKIN_SHADE, Enum.Material.Slate)
			P("Nail", "finger" .. side .. i, Vector3.new(0.11, 0.22, 0.11), 0, -len, 0, BLACK, Enum.Material.SmoothPlastic)
		end
		P("Thigh", "thigh" .. side, Vector3.new(0.56, THIGH, 0.56), 0, -THIGH / 2, 0, BLACK, fabric)
		P("Shin", "shin" .. side, Vector3.new(0.46, SHIN, 0.46), 0, -SHIN / 2, 0, BLACK, fabric)
		P("Spat", "foot" .. side, Vector3.new(0.5, 0.4, 0.6), 0, 0.15, 0, SHIRT, fabric)
		local shoe = P("Shoe", "foot" .. side, Vector3.new(0.56, 0.32, 1.95), 0, -0.14, -0.55, BLACK, Enum.Material.SmoothPlastic)
		shoe.Reflectance = 0.15
	end

	-- just enough light to see it by in the dark (and the red of its eyes)
	local skull = model:FindFirstChild("Skull")
	local glow = Instance.new("PointLight")
	glow.Name = "FaceGlow"
	glow.Color = Color3.fromRGB(255, 120, 100)
	glow.Range = 10
	glow.Brightness = 0.7
	glow.Shadows = false
	glow.Parent = skull
	local coat = model:FindFirstChild("Coat")
	local fill = Instance.new("PointLight")
	fill.Name = "Fill"
	fill.Color = Color3.fromRGB(255, 205, 170)
	fill.Range = 12
	fill.Brightness = 0.5
	fill.Shadows = false
	fill.Parent = coat

	HostModel.apply(model, CFrame.identity, HostModel.animate("Idle", 0))
	return model
end

--// POSING ----------------------------------------------------------------
local rigs = {} -- [model] = its posable parts (a plain table: a weak one can lose a live model)
local function rigOf(model)
	local r = rigs[model]
	if not r then
		model.AncestryChanged:Connect(function()
			if not model:IsDescendantOf(game) then
				rigs[model] = nil
			end
		end)
	end
	local count = #model:GetChildren()
	if r and r.count == count and #r.parts > 0 and r.parts[1].part.Parent == model then
		return r
	end
	r = { parts = {}, list = {}, cfs = {}, count = count }
	for _, p in ipairs(model:GetChildren()) do
		if p:IsA("BasePart") and p:GetAttribute("Bone") then
			table.insert(r.parts, { part = p, bone = p:GetAttribute("Bone"), offset = p:GetAttribute("Offset") or CFrame.identity, stretch = p:GetAttribute("Stretch") })
			table.insert(r.list, p)
		end
	end
	rigs[model] = r
	return r
end

function HostModel.apply(model, base, pose)
	local r = rigOf(model)
	local b = HostModel.bones(base, pose)
	for i, e in ipairs(r.parts) do
		local cf = b[e.bone] or base
		if e.stretch then
			local L = pose.neckLen
			if math.abs(e.part.Size.Y - L) > 0.02 then
				e.part.Size = Vector3.new(e.part.Size.X, L, e.part.Size.Z)
			end
			r.cfs[i] = cf * CFrame.new(0, L / 2, 0)
		else
			r.cfs[i] = cf * e.offset
		end
	end
	workspace:BulkMoveTo(r.list, r.cfs, Enum.BulkMoveMode.FireCFrameChanged)
	if model.PrimaryPart then
		model.PrimaryPart.CFrame = base * CFrame.new(0, HIP_Y, 0)
	end
end

-- every part shown, or hidden (this screen only)
function HostModel.setHidden(model, hidden)
	local v = hidden and 1 or 0
	for _, p in ipairs(model:GetDescendants()) do
		if p:IsA("BasePart") then
			p.LocalTransparencyModifier = v
		elseif p:IsA("Light") then
			p.Enabled = not hidden
		elseif p:IsA("SurfaceGui") then
			p.Enabled = not hidden
		end
	end
end

--// ANIMATION -------------------------------------------------------------
local sin, cos, pi, clamp = math.sin, math.cos, math.pi, math.clamp
local function smooth(k)
	k = clamp(k, 0, 1)
	return k * k * (3 - 2 * k)
end

-- a pose from keyframes: { {time, {field = value, ...}}, ... } (fields not given are REST)
local function keys(frames, t)
	local p = table.clone(REST)
	local a, b = frames[1], frames[#frames]
	for i = 1, #frames - 1 do
		if t >= frames[i][1] and t <= frames[i + 1][1] then
			a, b = frames[i], frames[i + 1]
			break
		end
	end
	if t < frames[1][1] then
		b = a
	end
	local k = (b[1] > a[1]) and smooth((t - a[1]) / (b[1] - a[1])) or 1
	if t >= frames[#frames][1] then
		a, b, k = b, b, 1
	end
	for f, rest in pairs(REST) do
		local va = a[2][f]
		local vb = b[2][f]
		if va == nil then
			va = rest
		end
		if vb == nil then
			vb = rest
		end
		p[f] = va + (vb - va) * k
	end
	return p
end

-- slow sway, the odd violent twitch of the head, fingers drumming
local function idleLayer(p, t)
	p.bob += 0.06 * sin(t * 1.7)
	p.hipZ += 0.04 * sin(t * 0.8)
	p.neckLen += 0.18 * sin(t * 0.55)
	p.headZ += 0.32 * sin(t * 0.5)
	local k = t % 4.3
	if k < 0.16 then
		p.headZ += 0.7 * sin(k / 0.16 * pi)
		p.headY += 0.4 * sin(k / 0.16 * pi)
	end
	for i = 1, 4 do
		p["f" .. i] += 0.45 * math.max(0, sin(t * 7 - i * 0.9))
	end
	return p
end

local STEEPLE = { armLX = 0.35, armRX = 0.35, armLOut = -0.32, armROut = -0.32, elbowL = 1.55, elbowR = 1.55, curlL = 0.15, curlR = 0.15, spreadL = 0.25, spreadR = 0.25 }

local ANIMS = {}

function ANIMS.Idle(t)
	return idleLayer(keys({ { 0, STEEPLE } }, 0), t)
end

-- before anyone comes in: waiting at the door, leaning, peering towards the way in
function ANIMS.Waiting(t)
	local p = keys({ { 0, STEEPLE } }, 0)
	p.spineX = -0.18
	p.neckX = -0.25
	p.neckLen = NECK + 0.9
	p.headX = 0.15
	return idleLayer(p, t)
end

-- the game is on: arms flung wide, a deep theatrical bow with a tip of the hat, jazz hands
function ANIMS.Intro(t)
	local p = keys({
		{ 0, STEEPLE },
		{ 0.45, { armLX = 0.4, armRX = 0.4, armLOut = 2.1, armROut = 2.1, elbowL = 0.2, elbowR = 0.2, headX = 0.45, neckLen = NECK + 1.4, spineX = 0.12, jaw = 0.45, curlL = -0.2, curlR = -0.2, spreadL = 0.5, spreadR = 0.5 } },
		{ 1.05, { hipX = -0.95, spineX = -0.25, headX = -0.2, neckLen = NECK + 0.3, armRX = 1.6, armROut = -0.5, elbowR = 1.7, armLX = 0.2, armLOut = 1.6, elbowL = 0.3, hatLift = 0.9, hatX = -0.5, legRX = 0.25, kneeR = -0.4, legLX = -0.3 } },
		{ 1.75, { hipX = -0.95, spineX = -0.25, headX = -0.1, neckLen = NECK + 0.3, armRX = 1.6, armROut = -0.5, elbowR = 1.7, armLX = 0.2, armLOut = 1.6, elbowL = 0.3, hatLift = 0.9, hatX = -0.5, legRX = 0.25, kneeR = -0.4, legLX = -0.3 } },
		{ 2.3, { armLX = 0.6, armRX = 0.6, armLOut = 1.3, armROut = 1.3, elbowL = 1.3, elbowR = 1.3, wristL = -0.5, wristR = -0.5, curlL = -0.35, curlR = -0.35, spreadL = 0.6, spreadR = 0.6, jaw = 0.25, headZ = 0.4, neckLen = NECK + 0.8 } },
		{ 2.8, STEEPLE },
	}, t)
	if t > 1.75 and t < 2.6 then
		p.wristL += 0.4 * sin(t * 40) -- jazz hands
		p.wristR += 0.4 * sin(t * 40 + 1)
	end
	p.track = t > 0.3 and t < 1.9 and 0.2 or 0.8
	return p
end

-- waiting for an answer: swaying, drumming its fingers, now and then leaning right in with its
-- head on one side; when time is short it taps its foot and checks a watch it doesn't have
function ANIMS.Asking(t, ctx)
	local cyc = t % 7
	local lean = cyc > 4.5 and cyc < 6.3 and smooth((cyc - 4.5) / 0.35) * smooth((6.3 - cyc) / 0.35) or 0
	local p = keys({ { 0, STEEPLE } }, 0)
	p.spineX -= 0.25 * lean
	p.neckX -= 0.35 * lean
	p.neckLen += 1.8 * lean
	p.headZ += 0.8 * lean
	p.jaw += 0.12 * lean
	if ctx and ctx.hurry then
		-- foot tapping, and the watch
		p.legRX = 0.15
		p.ankleR = -0.35 * math.max(0, sin(t * 9))
		p.armLX, p.armLOut, p.elbowL, p.wristL = 0.9, -0.1, 2.1, -0.3
		p.headX = -0.35
	end
	return idleLayer(p, t)
end

-- a wrong answer: it can hardly contain itself. Two little hops, clapping, and its head spins
-- all the way round
function ANIMS.Gleeful(t)
	local p = keys({ { 0, STEEPLE } }, 0)
	p.bob = 0.9 * math.abs(sin(t * pi / 0.42))
	p.kneeL, p.kneeR = -0.4 * (1 - math.abs(sin(t * pi / 0.42))), -0.4 * (1 - math.abs(sin(t * pi / 0.42)))
	local clap = 0.5 + 0.5 * sin(t * 26)
	p.armLX, p.armRX = 1.1, 1.1
	p.armLOut, p.armROut = -0.1 - 0.45 * clap, -0.1 - 0.45 * clap
	p.elbowL, p.elbowR = 0.5, 0.5
	p.curlL, p.curlR = -0.1, -0.1
	p.headY = 2 * pi * smooth((t - 0.1) / 0.55)
	p.jaw = 0.5
	p.neckLen = NECK + 0.8
	p.track = 0
	return p
end

-- the meal. It appears right behind you, rears up over you, mouth opening wider than a mouth can,
-- takes hold of your shoulders, and comes down over your head. Then it shakes you like a dog,
-- sits back up chewing, and swallows with a great exaggerated gulp, patting its stomach.
local EAT_LOOM = { spineX = 0.1, neckLen = NECK + 2.6, headX = -0.5, jaw = 0.25, armLX = 1.2, armRX = 1.2, armLOut = 0.9, armROut = 0.9, elbowL = 0.4, elbowR = 0.4, curlL = -0.3, curlR = -0.3, spreadL = 0.6, spreadR = 0.6 }
-- (GRAB and DOWN were solved for: mouth over a head ~5 studs up, EAT_DISTANCE in front)
local EAT_GRAB = { hipX = -0.3, spineX = -0.6, neckX = -1.4, neckLen = NECK, headX = -0.2, jaw = 1.35, armLX = 1.45, armRX = 1.45, armLOut = -0.1, armROut = -0.1, elbowL = 0.55, elbowR = 0.55, curlL = 1.1, curlR = 1.1, spreadL = 0.2, spreadR = 0.2, kneeL = -0.3, kneeR = -0.3, legLX = 0.2, legRX = 0.2 }
local EAT_DOWN = { bob = -1.6, hipX = -0.6, spineX = -0.6, neckX = -1.5, neckLen = NECK, headX = 0.4, jaw = 1.5, armLX = 1.0, armRX = 1.0, armLOut = -0.05, armROut = -0.05, elbowL = 0.9, elbowR = 0.9, curlL = 1.3, curlR = 1.3, legLX = 0.8, legRX = 0.8, kneeL = -1.3, kneeR = -1.3, ankleL = 0.5, ankleR = 0.5 }
local EAT_UP = { spineX = 0.15, neckX = 0.1, neckLen = NECK + 0.8, headX = 0.35, jaw = 0.2, armLX = 0.5, armRX = 0.7, armLOut = 0.1, armROut = -0.25, elbowL = 1.2, elbowR = 1.5, curlL = 0.6, curlR = 0.6 }
function ANIMS.Eat(t)
	local T = HostModel.TIMING
	local p = keys({
		{ 0, { neckLen = NECK, spineX = 0.05 } },
		{ 0.3, EAT_LOOM },
		{ T.grab + 0.15, EAT_GRAB },
		{ T.chomp - 0.08, EAT_GRAB },
		{ T.chomp + 0.05, EAT_DOWN },
		{ T.chomp + 0.55, EAT_DOWN },
		{ T.chomp + 0.85, EAT_UP },
		{ T.gulp, EAT_UP },
		{ T.eat, STEEPLE },
	}, t)
	if t > T.chomp + 0.05 and t < T.chomp + 0.55 then
		-- shaking it like a dog with a rag (the head stays down where your head was)
		p.headZ += 0.45 * sin((t - T.chomp) * 34)
		p.hipZ += 0.06 * sin((t - T.chomp) * 34)
		p.jaw = 0.25 + 0.15 * sin((t - T.chomp) * 50)
	end
	if t >= T.chomp + 0.55 and t < T.gulp then
		p.jaw = 0.12 + 0.18 * math.abs(sin(t * 14)) -- chewing
		p.headZ += 0.15 * sin(t * 7)
	end
	if t >= T.gulp and t < T.gulp + 0.35 then
		local k = (t - T.gulp) / 0.35
		p.headX += 0.5 * sin(k * pi) -- the gulp
		p.neckLen += 0.6 * sin(k * pi)
		p.elbowR += 0.25 * sin(k * pi * 6) -- patting its stomach
	end
	p.track = 0
	return p
end

-- back at the door, laughing: head thrown back, shoulders shaking, jaw flapping
function ANIMS.Laugh(t)
	local p = keys({
		{ 0, { headX = 0.55, neckX = 0.25, neckLen = NECK + 0.6, armLX = 0.55, armRX = 0.55, armLOut = -0.2, armROut = -0.2, elbowL = 1.3, elbowR = 1.3, spineX = 0.15 } },
		{ 1.0, { headX = 0.55, neckX = 0.25, neckLen = NECK + 0.6, armLX = 0.55, armRX = 0.55, armLOut = -0.2, armROut = -0.2, elbowL = 1.3, elbowR = 1.3, spineX = 0.15 } },
		{ 1.3, STEEPLE },
	}, t)
	if t < 1.1 then
		p.bob += 0.1 * sin(t * 32)
		p.spineX += 0.05 * sin(t * 32)
		p.jaw = 0.35 + 0.3 * sin(t * 24)
	end
	p.track = 0.3
	return p
end

-- you got it right. It is NOT pleased: a slump, a stamping tantrum, a slow sarcastic clap,
-- and it tips its hat as it steps aside
function ANIMS.Sulk(t)
	local p = keys({
		{ 0, STEEPLE },
		{ 0.5, { spineX = 0.1, neckX = 0.35, headX = -0.7, neckLen = NECK - 0.6, armLX = 0, armRX = 0, armLOut = 0.05, armROut = 0.05, elbowL = 0, elbowR = 0, curlL = 0.9, curlR = 0.9 } },
		{ 0.9, { spineX = 0.1, neckX = 0.2, headX = -0.2, neckLen = NECK - 0.2, armLX = 0.3, armRX = 0.3, armLOut = 0.35, armROut = 0.35, elbowL = 1.6, elbowR = 1.6, curlL = 1.5, curlR = 1.5 } },
		{ 1.8, { spineX = 0.1, neckX = 0.2, headX = -0.2, neckLen = NECK - 0.2, armLX = 0.3, armRX = 0.3, armLOut = 0.35, armROut = 0.35, elbowL = 1.6, elbowR = 1.6, curlL = 1.5, curlR = 1.5 } },
		{ 2.0, { armLX = 1.1, armRX = 1.1, armLOut = -0.2, armROut = -0.2, elbowL = 0.6, elbowR = 0.6, headX = 0.1, headZ = -0.3 } },
		{ 2.6, { armLX = 1.1, armRX = 1.1, armLOut = -0.2, armROut = -0.2, elbowL = 0.6, elbowR = 0.6, headX = 0.1, headZ = -0.3 } },
		{ 2.9, { armRX = 2.6, armROut = -0.3, elbowR = 1.9, hatLift = 0.7, hatX = 0.4, hatZ = -0.3, shiftX = 1.6, headZ = 0.25, legLOut = 0.3 } },
		{ 3.2, { armRX = 2.6, armROut = -0.3, elbowR = 1.9, hatLift = 0.7, hatX = 0.4, hatZ = -0.3, shiftX = 2.6, headZ = 0.25 } },
	}, t)
	if t > 0.9 and t < 1.8 then
		-- the tantrum: stamping, fists shaking
		local s = sin((t - 0.9) * 20)
		p.legRX = 0.55 * math.max(0, s)
		p.kneeR = -0.9 * math.max(0, s)
		p.bob -= 0.08 * math.max(0, -s)
		p.armLX += 0.25 * sin(t * 30)
		p.armRX += 0.25 * sin(t * 30 + 1)
		p.headZ += 0.25 * sin(t * 22)
	end
	if t > 2.0 and t < 2.6 then
		local clap = 0.5 + 0.5 * cos((t - 2.0) * 2 * pi / 0.3)
		p.armLOut = -0.2 - 0.35 * (1 - clap)
		p.armROut = -0.2 - 0.35 * (1 - clap)
	end
	p.track = t < 0.5 and 1 or 0.3
	return p
end

function HostModel.animate(anim, t, ctx)
	local fn = ANIMS[anim] or ANIMS.Idle
	return fn(math.max(0, t), ctx)
end

-- turn the head (as much as `pose.track` allows) towards a point in the world
function HostModel.lookAt(base, pose, target)
	if not target or pose.track <= 0 then
		return pose
	end
	local b = HostModel.bones(base, pose)
	local d = b.neck:PointToObjectSpace(target)
	local yaw = math.atan2(-d.X, -d.Z)
	local pitch = math.atan2(d.Y - pose.neckLen - 1.3, math.sqrt(d.X * d.X + d.Z * d.Z))
	pose.headY += clamp(yaw, -1.3, 1.3) * pose.track
	pose.headX += clamp(pitch, -0.9, 0.8) * pose.track
	return pose
end

return HostModel
