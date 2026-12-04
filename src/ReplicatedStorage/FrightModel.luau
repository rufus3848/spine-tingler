--[[
	SPINETINGLER - Fright model
	------------------------------------------------------------
	SETUP: ModuleScript in ReplicatedStorage (used by FrightAI on the server
	and FrightClient on each player).

	Builds Fright out of parts: a small black figure with long, needle-thin
	limbs and a detailed face - bulging human eyes (veins, iris, tear ducts,
	lids) and a cheek-to-cheek mouth of sharp white teeth.

	A pose is a table of joint positions plus the head CFrame and how far the
	mouth is open, so two poses can be blended (the lunge does that).
	  FrightModel.build()                       -> Model
	  FrightModel.hang(ceilingPoint, facing, t, lookAt) -> pose
	  FrightModel.inFace(cameraCFrame, distance, t, open) -> pose
	  FrightModel.lerp(a, b, k)                 -> pose
	  FrightModel.pose(model, pose)
]]

local FrightModel = {}

-- seconds; the server and the victim's screen both follow this timeline
FrightModel.TIMING = {
	snap = 0.1, -- your head is yanked round to look at it
	lunge = 0.26, -- it drops off the ceiling into your face
	tackle = 0.3, -- you are slammed onto your back
	pin = 1.5, -- it holds you down
	dust = 0.6, -- it crumbles away (its face goes last, still staring at you)
	getUp = 1.1, -- you sit up and get to your feet
	glance = 2.3, -- you look left, then right, before you can move again
}
FrightModel.TIMING.recover = FrightModel.TIMING.getUp + FrightModel.TIMING.glance

local SKIN = Color3.fromRGB(13, 11, 13)
local SKIN_DARK = Color3.fromRGB(4, 3, 4)
local LID = Color3.fromRGB(24, 19, 21)
local SCLERA = Color3.fromRGB(196, 192, 182) -- Neon: the whites glow faintly in the dark
local IRIS = Color3.fromRGB(70, 84, 86) -- grey-hazel, very human
local IRIS_INNER = Color3.fromRGB(104, 84, 52)
local LIMBAL = Color3.fromRGB(16, 18, 19)
local VEIN = Color3.fromRGB(150, 22, 26)
local TOOTH = Color3.fromRGB(247, 245, 238)
local GUM = Color3.fromRGB(98, 18, 24)
local MOUTH = Color3.fromRGB(22, 2, 5)
local CARUNCLE = Color3.fromRGB(160, 70, 74)

local UP = Vector3.new(0, 1, 0)
local rigs = setmetatable({}, { __mode = "k" })

local function newPart(model, name, size, color, material, class)
	local p = Instance.new(class or "Part")
	p.Name = name
	p.Size = size
	p.Color = color
	p.Material = material or Enum.Material.Leather
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Massless = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = model
	return p
end

-- ellipsoid (a Part with a sphere mesh stretches to its Size)
local function blob(model, name, size, color, material)
	local p = newPart(model, name, size, color, material)
	local m = Instance.new("SpecialMesh")
	m.MeshType = Enum.MeshType.Sphere
	m.Parent = p
	return p
end

local function ball(model, name, d, color, material)
	local p = newPart(model, name, Vector3.new(d, d, d), color, material)
	p.Shape = Enum.PartType.Ball
	return p
end

local function cyl(model, name, color, material)
	local p = newPart(model, name, Vector3.new(1, 0.1, 0.1), color, material)
	p.Shape = Enum.PartType.Cylinder
	return p
end

--// THE FACE ------------------------------------------------------
-- Head-local space: -Z is the way the face looks, +Y up. The skull is an
-- ellipsoid with these half-sizes.
local HA, HB, HC = 0.53, 0.66, 0.56

-- a point on the skin at (x, y), pushed out along the skin normal by `out`,
-- facing out of the face (LookVector = outward)
local function skin(x, y, out)
	local k = 1 - (x / HA) ^ 2 - (y / HB) ^ 2
	local z = -HC * math.sqrt(math.max(k, 0.02))
	local p = Vector3.new(x, y, z)
	local n = Vector3.new(x / HA ^ 2, y / HB ^ 2, z / HC ^ 2).Unit
	p += n * (out or 0)
	return CFrame.lookAt(p, p + n, UP)
end

-- the grin: corners curl up, the opening is tallest in the middle
local MOUTH_HALF = 0.37
local function mouthY(x)
	return -0.25 + 0.12 * (x / MOUTH_HALF) ^ 2
end
local function mouthH(x, open)
	local taper = math.sqrt(math.max(0, 1 - (x / (MOUTH_HALF + 0.02)) ^ 2))
	return (0.12 + open * 0.2) * taper + 0.02
end

-- one sharp tooth = two wedges back to back, a triangle pointing along `s`
-- (s = -1 hangs down from the upper gum, +1 sticks up from the lower)
local function toothHalves(base, w, L, s, roll)
	local f = base * CFrame.Angles(0, 0, roll)
	local r, u = f.RightVector, f.UpVector
	local Y = u * s
	local out = {}
	for _, Z in ipairs({ r, -r }) do
		local X = Y:Cross(Z)
		local c = base.Position - Z * (w / 4) + Y * (L / 2)
		table.insert(out, CFrame.fromMatrix(c, X, Y, Z))
	end
	return out
end

local function buildFace(model, head, faceParts)
	local rng = Random.new(666)
	-- add(part, function(open) -> head-local CFrame, size or nil)
	local function add(p, fn)
		table.insert(faceParts, { p = p, fn = fn })
	end
	local function fixed(p, cf)
		add(p, function()
			return cf
		end)
	end

	-- cracks across the forehead
	for i = 1, 4 do
		local c = cyl(model, "Crack", Color3.fromRGB(30, 26, 28))
		local x, y = rng:NextNumber(-0.3, 0.3), rng:NextNumber(0.38, 0.55)
		local len = rng:NextNumber(0.12, 0.24)
		c.Size = Vector3.new(len, 0.014, 0.014)
		fixed(c, skin(x, y, 0.002) * CFrame.Angles(0, 0, rng:NextNumber(-0.8, 0.8)))
	end

	-- no nose, just two slits
	for _, sx in ipairs({ -1, 1 }) do
		fixed(blob(model, "Nostril", Vector3.new(0.03, 0.05, 0.03), SKIN_DARK, Enum.Material.SmoothPlastic), skin(sx * 0.04, -0.11, 0.004) * CFrame.Angles(0, 0, sx * 0.35))
	end

	-- EYES: sunk into the skull so the skin cuts an almond outline,
	-- wide enough that white shows above and below the iris
	local R = 0.155 -- how far the eye reaches forward from its centre
	local AX, AY = 0.2, 0.155 -- half-width and half-height of the eyeball
	for _, sx in ipairs({ -1, 1 }) do
		local ex, ey = sx * 0.2, 0.16
		local socket = skin(ex, ey, 0)
		-- eyeball centre, deep in the skull; both eyes look straight at you, a touch cross-eyed
		local c = CFrame.new(socket.Position + Vector3.new(0, 0, R * 0.74)) * CFrame.Angles(0, sx * 0.06, 0)
		local function onEye(dx, dy, depth)
			-- a point just off the front of the eye, offset dx/dy from the centre of the gaze
			local d = (c.LookVector + c.RightVector * dx + c.UpVector * dy).Unit
			local p = c.Position + d * (R + depth)
			return CFrame.lookAt(p, p + d, c.UpVector)
		end
		-- a point on the eyeball's skin at local (x, y), turned by `roll`
		local function onWhite(x, y, roll)
			local z = -R * math.sqrt(math.max(0.02, 1 - (x / AX) ^ 2 - (y / AY) ^ 2))
			local n = Vector3.new(x / AX ^ 2, y / AY ^ 2, z / R ^ 2).Unit
			local p = Vector3.new(x, y, z) + n * 0.002
			return c * CFrame.lookAt(p, p - n, Vector3.new(0, 1, 0)) * CFrame.Angles(0, 0, roll)
		end
		fixed(blob(model, "Eye", Vector3.new(AX * 2, AY * 2, R * 2), SCLERA, Enum.Material.Neon), c)
		-- thin red veins creeping in from the corners, each with a branch
		for v = 1, 7 do
			local a = (v / 7) * math.pi * 2 + rng:NextNumber(-0.25, 0.25)
			local rr = rng:NextNumber(0.4, 0.6)
			local x, y = math.cos(a) * AX * rr, math.sin(a) * AY * rr
			local len = rng:NextNumber(0.04, 0.075)
			local vein = cyl(model, "EyeVein", VEIN)
			vein.Size = Vector3.new(len, 0.007, 0.007)
			fixed(vein, onWhite(x, y, -a + rng:NextNumber(-0.3, 0.3)))
			local twig = cyl(model, "EyeVein", VEIN)
			twig.Size = Vector3.new(len * 0.55, 0.005, 0.005)
			local k = 0.55
			fixed(twig, onWhite(x * k + x * 0.25, y * k + y * 0.25, -a + rng:NextNumber(0.5, 0.9) * (v % 2 == 0 and 1 or -1)))
		end
		-- iris, layered: dark limbal ring, grey-blue iris, amber ring, pupil, wet glint
		local layers = {
			{ "EyeRing", 0.175, LIMBAL, 0.002 },
			{ "EyeIris", 0.155, IRIS, 0.006 },
			{ "EyeIrisInner", 0.08, IRIS_INNER, 0.009 },
			{ "EyePupil", 0.05, Color3.new(0, 0, 0), 0.012 },
		}
		for _, l in ipairs(layers) do
			local disc = cyl(model, l[1], l[3])
			disc.Size = Vector3.new(0.01, l[2], l[2])
			-- a cylinder's axis is its X: turn it to face out of the eye
			fixed(disc, onEye(0, 0, l[4]) * CFrame.Angles(0, math.rad(90), 0))
		end
		fixed(ball(model, "EyeGlint", 0.03, Color3.new(1, 1, 1), Enum.Material.Neon), onEye(-0.22 * sx, 0.25, 0.02))
		-- wet pink tear duct in the inner corner
		fixed(blob(model, "TearDuct", Vector3.new(0.03, 0.03, 0.03), CARUNCLE, Enum.Material.SmoothPlastic), c * CFrame.new(-sx * 0.14, -0.01, -0.12))
	end

	-- MOUTH: a dark cavity, red gums, two rows of sharp white teeth
	local SEG = 8
	for i = 0, SEG - 1 do
		local x = -MOUTH_HALF + (i + 0.5) * (2 * MOUTH_HALF / SEG)
		local w = 2 * MOUTH_HALF / SEG + 0.03
		local hole = blob(model, "Mouth", Vector3.new(w, 0.2, 0.08), MOUTH)
		add(hole, function(open)
			local h = mouthH(x, open)
			return skin(x, mouthY(x) - open * 0.04, -0.03), Vector3.new(w, h, 0.08)
		end)
		local top = newPart(model, "Gum", Vector3.new(w, 0.045, 0.05), GUM)
		add(top, function(open)
			return skin(x, mouthY(x) - open * 0.04 + mouthH(x, open) / 2 - 0.015, -0.005)
		end)
		local bottom = newPart(model, "Gum", Vector3.new(w, 0.045, 0.05), GUM)
		add(bottom, function(open)
			return skin(x, mouthY(x) - open * 0.04 - mouthH(x, open) / 2 + 0.015, -0.005)
		end)
	end
	for row = 1, 2 do
		local s = row == 1 and -1 or 1
		local N = 16
		for i = 0, N - 1 do
			local x = -MOUTH_HALF * 0.92 + (i + 0.5) * (2 * MOUTH_HALF * 0.92 / N)
			local fang = (i == 3 or i == N - 4)
			local w = 0.042
			local L = (fang and 0.15 or 0.085) * (1 - 0.35 * (math.abs(x) / MOUTH_HALF) ^ 2) + rng:NextNumber(-0.01, 0.01)
			local roll = rng:NextNumber(-0.18, 0.18) -- a little crooked
			local shade = rng:NextNumber(0.94, 1)
			local col = Color3.new(TOOTH.R * shade, TOOTH.G * shade, TOOTH.B * shade)
			for half = 1, 2 do
				local t = newPart(model, "Tooth", Vector3.new(0.03, L, w / 2), col, Enum.Material.SmoothPlastic, "WedgePart")
				t.Reflectance = 0.08
				add(t, function(open)
					local edge = mouthY(x) - open * 0.04 - s * (mouthH(x, open) / 2 - 0.03)
					local halves = toothHalves(skin(x, edge, 0.012), w, L, s, roll)
					return halves[half]
				end)
			end
		end
	end
	-- the corners of the mouth are torn up into the cheeks
	for _, sx in ipairs({ -1, 1 }) do
		local tear = blob(model, "CheekTear", Vector3.new(0.16, 0.022, 0.03), Color3.fromRGB(90, 10, 14))
		fixed(tear, skin(sx * 0.42, mouthY(MOUTH_HALF) + 0.05, 0.002) * CFrame.Angles(0, 0, sx * 0.5))
	end
end

--// THE BODY ------------------------------------------------------
local SEGMENTS = {
	-- {from, to, thickness}
	{ "hipL", "kneeL", 0.2 },
	{ "kneeL", "ankleL", 0.15 },
	{ "ankleL", "toeL", 0.1 },
	{ "hipR", "kneeR", 0.2 },
	{ "kneeR", "ankleR", 0.15 },
	{ "ankleR", "toeR", 0.1 },
	{ "shoulderL", "elbowL", 0.16 },
	{ "elbowL", "wristL", 0.12 },
	{ "shoulderR", "elbowR", 0.16 },
	{ "elbowR", "wristR", 0.12 },
	{ "neckBase", "neckTop", 0.13 },
}
local KNOBS = { kneeL = 0.24, kneeR = 0.24, elbowL = 0.2, elbowR = 0.2, ankleL = 0.15, ankleR = 0.15, wristL = 0.14, wristR = 0.14 }
for _, side in ipairs({ "L", "R" }) do
	for f = 1, 4 do
		local k, t = "f" .. side .. f .. "k", "f" .. side .. f .. "t"
		table.insert(SEGMENTS, { "wrist" .. side, k, 0.055 })
		table.insert(SEGMENTS, { k, t, 0.038 })
	end
end

function FrightModel.build()
	local model = Instance.new("Model")
	model.Name = "Fright"
	local rig = { segs = {}, knobs = {}, face = {} }

	local head = blob(model, "Head", Vector3.new(HA * 2, HB * 2, HC * 2), SKIN)
	rig.head = head
	model.PrimaryPart = head

	rig.torso = blob(model, "Torso", Vector3.new(0.78, 1.6, 0.44), SKIN)
	rig.pelvis = blob(model, "Pelvis", Vector3.new(0.66, 0.42, 0.4), SKIN)
	rig.ribs = {}
	for i = 1, 4 do
		local rib = cyl(model, "Rib", Color3.fromRGB(26, 22, 25))
		rib.Size = Vector3.new(0.62 - i * 0.05, 0.05, 0.05)
		rig.ribs[i] = rib
	end
	rig.spine = {}
	for i = 1, 6 do
		rig.spine[i] = ball(model, "Vertebra", 0.11, SKIN)
	end

	for i, s in ipairs(SEGMENTS) do
		local p = cyl(model, "Limb", SKIN)
		p.Size = Vector3.new(1, s[3], s[3])
		rig.segs[i] = p
	end
	for name, d in pairs(KNOBS) do
		rig.knobs[name] = ball(model, "Joint", d, SKIN)
	end

	buildFace(model, head, rig.face)
	-- unique names, so a copy replicated to a client can be matched part for part
	for i, child in ipairs(model:GetChildren()) do
		if child ~= head then
			child.Name ..= "_" .. i
		end
	end
	rigs[model] = rig
	return model
end

-- A model built on the server arrives on clients without its rig table:
-- build a throwaway copy and match the parts up by their unique names.
local function getRig(model)
	local rig = rigs[model]
	if rig then
		return rig
	end
	local temp = FrightModel.build()
	local tempRig = rigs[temp]
	local map = setmetatable({}, {
		__index = function(_, p)
			return model:FindFirstChild(p.Name)
		end,
	})
	rig = { segs = {}, knobs = {}, face = {}, ribs = {}, spine = {} }
	rig.head, rig.torso, rig.pelvis = map[tempRig.head], map[tempRig.torso], map[tempRig.pelvis]
	for i, p in ipairs(tempRig.segs) do
		rig.segs[i] = map[p]
	end
	for k, p in pairs(tempRig.knobs) do
		rig.knobs[k] = map[p]
	end
	for i, p in ipairs(tempRig.ribs) do
		rig.ribs[i] = map[p]
	end
	for i, p in ipairs(tempRig.spine) do
		rig.spine[i] = map[p]
	end
	for i, f in ipairs(tempRig.face) do
		rig.face[i] = { p = map[f.p], fn = f.fn }
	end
	local need = #temp:GetChildren()
	temp:Destroy()
	if #model:GetChildren() >= need then
		rigs[model] = rig -- (only remember it once every part has arrived)
	end
	return rig
end

--// POSES ---------------------------------------------------------
-- four long bony fingers fanning out from a wrist
local function hand(J, side, wrist, along, across, curl, spread)
	local palm = along:Cross(across).Unit
	for f = 1, 4 do
		local a = (f - 2.5) * spread
		local dir = (along * math.cos(a) + across * math.sin(a)).Unit
		local knuckle = wrist + dir * 0.24
		local tipDir = (dir + palm * curl).Unit
		J["f" .. side .. f .. "k"] = knuckle
		J["f" .. side .. f .. "t"] = knuckle + tipDir * (f == 1 and 0.4 or 0.6)
	end
end

-- Hanging upside down from its feet, arms dangling, its head twisted upright
-- to stare at `lookAt` (nil = straight ahead).
function FrightModel.hang(ceil, facing, t, lookAt)
	local f = Vector3.new(facing.X, 0, facing.Z)
	f = f.Magnitude > 0.01 and f.Unit or Vector3.new(0, 0, -1)
	local rgt = f:Cross(UP)
	local down = -UP
	local sway = Vector3.new(math.sin(t * 0.6) * 0.12, 0, math.sin(t * 0.45 + 1) * 0.12)
	local J = {}
	for _, side in ipairs({ { "L", -1 }, { "R", 1 } }) do
		local s, sx = side[1], side[2]
		J["toe" .. s] = ceil + rgt * sx * 0.45 + f * 0.3
		J["ankle" .. s] = ceil + rgt * sx * 0.45 - f * 0.05 + down * 0.3
		J["knee" .. s] = ceil + rgt * sx * 0.55 + f * 0.75 + down * 3.2 + sway * 0.3
		J["hip" .. s] = ceil + rgt * sx * 0.26 + down * 6.1 + sway * 0.6
	end
	local hipMid = ceil + down * 6.1 + sway * 0.6
	local shoulderMid = hipMid + down * 1.65 + f * 0.15 + sway
	for _, side in ipairs({ { "L", -1 }, { "R", 1 } }) do
		local s, sx = side[1], side[2]
		local swing = math.sin(t * 0.9 + sx) * 0.15
		J["shoulder" .. s] = shoulderMid + rgt * sx * 0.42
		J["elbow" .. s] = J["shoulder" .. s] + down * 2.5 + rgt * sx * 0.3 + f * (0.35 + swing)
		J["wrist" .. s] = J["elbow" .. s] + down * 2.3 + f * (0.2 + swing) - rgt * sx * 0.1
		hand(J, s, J["wrist" .. s], (J["wrist" .. s] - J["elbow" .. s]).Unit, rgt * sx, 0.5, 0.28)
	end
	J.neckBase = shoulderMid + down * 0.1
	local headPos = J.neckBase + down * 0.75 + f * 0.25
	local target = lookAt or (headPos + f * 10)
	-- slow tilt plus small jerks, never quite still
	local tilt = 0.4 + math.sin(t * 0.33) * 0.25 + (math.noise(t * 3, 7.7) > 0.35 and 0.3 or 0)
	local headCF = CFrame.lookAt(headPos, target, UP) * CFrame.Angles(0, 0, tilt)
	J.neckTop = headCF.Position + headCF.UpVector * 0.45 + headCF.LookVector * -0.3
	return { J = J, head = headCF, open = 0.08 + math.max(0, math.sin(t * 1.4)) * 0.06 }
end

-- On top of you, face filling the view: `cam` is the camera, the face sits
-- `dist` studs in front of it. Arms grab past the edges of the screen.
function FrightModel.inFace(cam, dist, t, open)
	local F, U, Rt = cam.LookVector, cam.UpVector, cam.RightVector
	local J = {}
	local headPos = cam.Position + F * dist - U * 0.06
	local headCF = CFrame.lookAt(headPos, cam.Position, U)
	local shoulderMid = headPos + F * 0.95 - U * 0.55
	local hipMid = shoulderMid + F * 1.4 - U * 0.5
	for _, side in ipairs({ { "L", -1 }, { "R", 1 } }) do
		local s, sx = side[1], side[2]
		J["shoulder" .. s] = shoulderMid + Rt * sx * 0.45
		J["elbow" .. s] = J["shoulder" .. s] + Rt * sx * 1.1 + U * 0.6 - F * 0.2
		J["wrist" .. s] = cam.Position + Rt * sx * 0.95 - U * 0.55 + F * 0.45
		hand(J, s, J["wrist" .. s], (-F * 0.5 - U * 0.5 - Rt * sx * 0.3).Unit, Rt * sx, 0.8, 0.3)
		J["hip" .. s] = hipMid + Rt * sx * 0.28
		J["knee" .. s] = J["hip" .. s] + Rt * sx * 1.1 + U * 0.9 - F * 0.6
		J["ankle" .. s] = J["knee" .. s] + F * 1.6 - U * 0.4
		J["toe" .. s] = J["ankle" .. s] - F * 0.4 - U * 0.2
	end
	J.neckBase = shoulderMid + U * 0.1
	J.neckTop = headPos + F * 0.35 - U * 0.25
	return { J = J, head = headCF, open = open }
end

function FrightModel.lerp(a, b, k)
	local J = {}
	for name, p in pairs(a.J) do
		J[name] = p:Lerp(b.J[name], k)
	end
	return { J = J, head = a.head:Lerp(b.head, k), open = a.open + (b.open - a.open) * k }
end

local function segCF(a, b)
	local d = b - a
	local len = d.Magnitude
	if len < 1e-3 then
		return CFrame.new(a), 0.01
	end
	return CFrame.lookAt((a + b) / 2, b) * CFrame.Angles(0, math.rad(90), 0), len
end

local function setSize(p, size)
	if (p.Size - size).Magnitude > 0.005 then
		p.Size = size
	end
end

function FrightModel.pose(model, P)
	local rig = getRig(model)
	if not rig or not rig.head or not rig.head.Parent then
		return
	end
	local J = P.J
	local parts, cfs = {}, {}
	local function put(p, cf)
		if not p then
			return -- (a part that has not replicated yet)
		end
		table.insert(parts, p)
		table.insert(cfs, cf)
	end

	for i, s in ipairs(SEGMENTS) do
		local cf, len = segCF(J[s[1]], J[s[2]])
		if rig.segs[i] then
			setSize(rig.segs[i], Vector3.new(len, s[3], s[3]))
		end
		put(rig.segs[i], cf)
	end
	for name, p in pairs(rig.knobs) do
		put(p, CFrame.new(J[name]))
	end

	-- torso between the shoulders and hips
	local sMid = (J.shoulderL + J.shoulderR) / 2
	local hMid = (J.hipL + J.hipR) / 2
	local up = sMid - hMid
	local len = up.Magnitude
	up = up.Unit
	local right = (J.shoulderR - J.shoulderL).Unit
	right = (right - up * right:Dot(up)).Unit
	local torsoCF = CFrame.fromMatrix((sMid + hMid) / 2, right, up)
	if rig.torso then
		setSize(rig.torso, Vector3.new(0.78, len + 0.3, 0.44))
	end
	put(rig.torso, torsoCF)
	put(rig.pelvis, CFrame.fromMatrix(hMid, right, up))
	for i, rib in ipairs(rig.ribs) do
		put(rib, torsoCF * CFrame.new(0, len * 0.4 - i * 0.17, -0.19))
	end
	for i, v in ipairs(rig.spine) do
		put(v, torsoCF * CFrame.new(0, len * 0.5 - (i - 1) * (len / 5), 0.21))
	end

	put(rig.head, P.head)
	for _, f in ipairs(rig.face) do
		local cf, size = f.fn(P.open)
		if size and f.p then
			setSize(f.p, size)
		end
		put(f.p, P.head * cf)
	end
	workspace:BulkMoveTo(parts, cfs, Enum.BulkMoveMode.FireCFrameChanged)
end

return FrightModel
