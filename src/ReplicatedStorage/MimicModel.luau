--[[
	SPINETINGLER - The Mimic (shared)
	------------------------------------------------------------
	SETUP: ModuleScript in ReplicatedStorage. Used by ServerScriptService > MimicAI (which builds
	it, moves it and throws its limbs) and StarterPlayerScripts > MimicClient (which animates its
	true form and plays every sound and effect, on each player's own screen).

	The Mimic lives only in the Stone Maze. It walks the corridors looking exactly like one of the
	players. Get close and it stops, turns to you, and splits open into its true form: a tall, thin,
	hunched skeleton, bone-white, all built here from plain parts (nothing to keep in the place).

	The skeleton stands on the origin facing -Z, like every rig in the game. Its joints are
	Motor6Ds with these names, posed by MimicClient (a plain CFrame.Angles pitch on a joint that
	points UP tips it backwards, on one that points DOWN, such as an arm or a leg, swings it forwards):
	  Root (root -> pelvis), Waist (pelvis -> spine), Chest (spine -> ribcage), Neck (ribcage -> skull),
	  Jaw, ShoulderL/R, ElbowL/R, WristL/R, HipL/R, KneeL/R, AnkleL/R.
	Every part of a limb it can throw carries a "Limb" attribute (ArmL, ArmR, LegL, LegR).
]]

local MimicModel = {}

--// CONFIG ------------------------------------------------------
MimicModel.BONE = Color3.fromRGB(226, 220, 202) -- bone white
MimicModel.BONE_DARK = Color3.fromRGB(178, 170, 148) -- joints, teeth, the older bits
MimicModel.SOCKET = Color3.fromRGB(8, 6, 6) -- eye sockets and the nose hole
MimicModel.HUNCH = 0.55 -- radians it leans forward from the hips (0 = bolt upright)
MimicModel.THIN = 1 -- bone thickness (1 = normal; lower = thinner)

-- the order it throws its limbs in (ArmL/ArmR/LegL/LegR, each once). Right arm first, then
-- it tears its legs off with the arm it has left (and drags itself), and flings that last.
MimicModel.LIMB_ORDER = { "ArmR", "LegL", "LegR", "ArmL" }
--// END CONFIG --------------------------------------------------

local LEG_TOP = 0.45 -- hips sit this far below the root's centre
local THIGH, SHIN, FOOT = 3.8, 3.55, 0.25
local UPPER_ARM, FOREARM, FINGERS = 3.8, 3.6, 1.6
local SPINE = 3.4

-- height of the root's centre above the floor when it stands (feet flat on the floor)
MimicModel.ROOT_HEIGHT = LEG_TOP + THIGH + SHIN + FOOT / 2 + 0.2
MimicModel.ROOT_SIZE = Vector3.new(2, 2, 1.2)
MimicModel.HIP_HEIGHT = MimicModel.ROOT_HEIGHT - MimicModel.ROOT_SIZE.Y / 2
MimicModel.CRAWL_HIP_HEIGHT = 0.5 -- once a leg is gone it drags itself along the floor, this low
MimicModel.HEIGHT = 14 -- roughly, feet to the top of the skull (a player is about 5.5)

local function part(m, name, size, cf, color, shape)
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Color = color or MimicModel.BONE
	p.Material = Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Anchored = false
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Massless = true
	if shape then
		p.Shape = shape
	end
	p.Parent = m
	return p
end

-- a round bone from a to b, d thick
local function bone(m, name, a, b, d, color)
	d *= MimicModel.THIN
	return part(m, name, Vector3.new((b - a).Magnitude, d, d), CFrame.lookAt((a + b) / 2, b) * CFrame.Angles(0, math.rad(90), 0), color, Enum.PartType.Cylinder)
end

local function knob(m, name, pos, d, color)
	return part(m, name, Vector3.new(d, d, d), CFrame.new(pos), color or MimicModel.BONE_DARK, Enum.PartType.Ball)
end

-- an oval (a block with a stretched sphere mesh: Ball parts can't be stretched)
local function oval(m, name, size, cf, color)
	local p = part(m, name, size, cf, color)
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = p
	return p
end

local function weld(a, b)
	local w = Instance.new("WeldConstraint")
	w.Part0 = a
	w.Part1 = b
	w.Parent = b
end

local function motor(name, p0, p1, at)
	local j = Instance.new("Motor6D")
	j.Name = name
	j.Part0 = p0
	j.Part1 = p1
	j.C0 = p0.CFrame:Inverse() * at
	j.C1 = p1.CFrame:Inverse() * at
	j.Parent = p1
	return j
end

local function tag(list, limb)
	for _, p in ipairs(list) do
		p:SetAttribute("Limb", limb)
	end
end

-- builds the skeleton (not parented): a Model with a HumanoidRootPart and a Humanoid
function MimicModel.build()
	local m = Instance.new("Model")
	m.Name = "Mimic"
	local R0 = CFrame.new(0, MimicModel.ROOT_HEIGHT, 0)

	local root = part(m, "HumanoidRootPart", MimicModel.ROOT_SIZE, R0)
	root.Transparency = 1
	root.CanCollide = true
	root.CanQuery = true
	root.Massless = false
	m.PrimaryPart = root

	-- pelvis
	local pelvis = part(m, "Pelvis", Vector3.new(1.6, 0.8, 0.9), R0, MimicModel.BONE_DARK)
	motor("Root", root, pelvis, R0)
	for _, s in ipairs({ -1, 1 }) do
		weld(pelvis, part(m, "Ilium", Vector3.new(1.0, 1.2, 0.28), R0 * CFrame.new(s * 0.75, 0.25, 0) * CFrame.Angles(0, s * 0.35, s * -0.4)))
	end

	-- spine, leaning forward
	local Jw = R0 * CFrame.new(0, 0.45, 0.2) * CFrame.Angles(-MimicModel.HUNCH, 0, 0)
	local spine = bone(m, "Spine", Jw.Position, (Jw * CFrame.new(0, SPINE, 0)).Position, 0.42, MimicModel.BONE_DARK)
	motor("Waist", pelvis, spine, Jw)
	for y = 0.2, SPINE - 0.2, 0.42 do
		weld(spine, part(m, "Vertebra", Vector3.new(0.5, 0.2, 0.55), Jw * CFrame.new(0, y, 0.22) * CFrame.Angles(0.35, 0, 0), MimicModel.BONE))
	end

	-- ribcage
	local Jc = Jw * CFrame.new(0, SPINE, 0)
	local chest = part(m, "Chest", Vector3.new(0.5, 0.5, 0.5), Jc * CFrame.new(0, -0.6, -0.5))
	chest.Transparency = 1
	motor("Chest", spine, chest, Jc)
	for k = 0, 5 do
		local y = -0.35 - k * 0.42
		local w = 1.1 - k * 0.07
		for _, s in ipairs({ -1, 1 }) do
			local a = (Jc * CFrame.new(s * 0.2, y, 0.2)).Position
			local b = (Jc * CFrame.new(s * w, y - 0.18, -0.4)).Position
			local c = (Jc * CFrame.new(s * 0.3, y - 0.34, -1.05 + k * 0.04)).Position
			weld(chest, bone(m, "Rib", a, b, 0.15))
			weld(chest, bone(m, "Rib", b, c, 0.14))
		end
	end
	weld(chest, bone(m, "Sternum", (Jc * CFrame.new(0, -0.2, -1.12)).Position, (Jc * CFrame.new(0, -2.0, -1.0)).Position, 0.24, MimicModel.BONE_DARK))
	for _, s in ipairs({ -1, 1 }) do
		weld(chest, bone(m, "Collarbone", (Jc * CFrame.new(0, -0.1, -0.85)).Position, (Jc * CFrame.new(s * 1.3, -0.2, -0.2)).Position, 0.2))
		weld(chest, part(m, "ShoulderBlade", Vector3.new(0.9, 1.3, 0.14), Jc * CFrame.new(s * 0.75, -0.85, 0.45) * CFrame.Angles(0, s * -0.3, s * 0.15)))
	end

	-- neck and skull (tipped back so it looks ahead, not at the floor)
	local Jn = Jc * CFrame.new(0, 0.1, -0.05) * CFrame.Angles(MimicModel.HUNCH * 0.85, 0, 0)
	local neck = bone(m, "NeckBone", Jn.Position, (Jn * CFrame.new(0, 1.15, 0)).Position, 0.3, MimicModel.BONE_DARK)
	motor("Neck", chest, neck, Jn)
	for y = 0.15, 1.0, 0.3 do
		weld(neck, part(m, "Vertebra", Vector3.new(0.45, 0.16, 0.45), Jn * CFrame.new(0, y, 0.05)))
	end
	local S = Jn * CFrame.new(0, 1.15 + 0.85, -0.25)
	local skull = oval(m, "Skull", Vector3.new(1.45, 1.75, 1.9), S)
	weld(neck, skull)
	weld(skull, part(m, "Brow", Vector3.new(1.35, 0.24, 0.32), S * CFrame.new(0, 0.18, -0.82)))
	for _, s in ipairs({ -1, 1 }) do
		weld(skull, oval(m, "EyeSocket", Vector3.new(0.46, 0.52, 0.3), S * CFrame.new(s * 0.32, -0.05, -0.82), MimicModel.SOCKET))
		weld(skull, part(m, "Cheekbone", Vector3.new(0.28, 0.22, 0.55), S * CFrame.new(s * 0.55, -0.42, -0.55) * CFrame.Angles(0, s * 0.3, 0)))
	end
	weld(skull, part(m, "NoseHole", Vector3.new(0.22, 0.34, 0.1), S * CFrame.new(0, -0.38, -0.9), MimicModel.SOCKET))
	weld(skull, part(m, "UpperTeeth", Vector3.new(0.8, 0.22, 0.2), S * CFrame.new(0, -0.72, -0.72), MimicModel.BONE_DARK))
	local jawAt = S * CFrame.new(0, -0.55, 0.2)
	local jaw = part(m, "Jaw", Vector3.new(1.0, 0.28, 1.05), S * CFrame.new(0, -1.0, -0.38))
	motor("Jaw", skull, jaw, jawAt)
	weld(jaw, part(m, "LowerTeeth", Vector3.new(0.78, 0.2, 0.18), S * CFrame.new(0, -0.86, -0.78), MimicModel.BONE_DARK))

	-- arms: long, nearly to the floor (shoulders tipped back so they hang straight down)
	for _, side in ipairs({ { "L", -1 }, { "R", 1 } }) do
		local n, s = side[1], side[2]
		local limb = {}
		local Js = Jc * CFrame.new(s * 1.35, -0.25, -0.15) * CFrame.Angles(MimicModel.HUNCH, 0, 0)
		local upper = bone(m, "UpperArm" .. n, Js.Position, (Js * CFrame.new(0, -UPPER_ARM, 0)).Position, 0.3)
		motor("Shoulder" .. n, chest, upper, Js)
		local shoulderKnob = knob(m, "ShoulderKnob" .. n, Js.Position, 0.55)
		weld(upper, shoulderKnob)
		local Je = Js * CFrame.new(0, -UPPER_ARM, 0) * CFrame.Angles(0.15, 0, 0)
		local elbowKnob = knob(m, "ElbowKnob" .. n, Je.Position, 0.42)
		weld(upper, elbowKnob)
		local fore = bone(m, "Forearm" .. n, (Je * CFrame.new(0.09, 0, 0)).Position, (Je * CFrame.new(0.09, -FOREARM, 0)).Position, 0.17)
		motor("Elbow" .. n, upper, fore, Je)
		local ulna = bone(m, "Ulna" .. n, (Je * CFrame.new(-0.09, 0, 0)).Position, (Je * CFrame.new(-0.09, -FOREARM, 0)).Position, 0.14)
		weld(fore, ulna)
		local Jh = Je * CFrame.new(0, -FOREARM, 0)
		local palm = part(m, "Palm" .. n, Vector3.new(0.62, 0.75, 0.18), Jh * CFrame.new(0, -0.38, 0))
		motor("Wrist" .. n, fore, palm, Jh)
		table.insert(limb, upper)
		table.insert(limb, shoulderKnob)
		table.insert(limb, elbowKnob)
		table.insert(limb, fore)
		table.insert(limb, ulna)
		table.insert(limb, palm)
		for k, x in ipairs({ -0.24, -0.08, 0.08, 0.24 }) do
			local len = FINGERS * (k == 1 and 0.8 or 1)
			local f = bone(m, "Finger" .. n, (Jh * CFrame.new(x, -0.72, 0)).Position, (Jh * CFrame.new(x * 1.5, -0.72 - len, -0.3)).Position, 0.1)
			weld(palm, f)
			table.insert(limb, f)
		end
		local thumb = bone(m, "Thumb" .. n, (Jh * CFrame.new(-s * 0.3, -0.3, -0.05)).Position, (Jh * CFrame.new(-s * 0.55, -1.15, -0.4)).Position, 0.1)
		weld(palm, thumb)
		table.insert(limb, thumb)
		tag(limb, "Arm" .. n)
	end

	-- legs
	for _, side in ipairs({ { "L", -1 }, { "R", 1 } }) do
		local n, s = side[1], side[2]
		local limb = {}
		local Jh = R0 * CFrame.new(s * 0.72, -LEG_TOP, 0)
		local thigh = bone(m, "Thigh" .. n, Jh.Position, (Jh * CFrame.new(0, -THIGH, 0)).Position, 0.4)
		motor("Hip" .. n, pelvis, thigh, Jh)
		local hipKnob = knob(m, "HipKnob" .. n, Jh.Position, 0.6)
		weld(thigh, hipKnob)
		local Jk = Jh * CFrame.new(0, -THIGH, 0)
		local kneeKnob = knob(m, "KneeKnob" .. n, Jk.Position, 0.52)
		weld(thigh, kneeKnob)
		local shin = bone(m, "Shin" .. n, Jk.Position, (Jk * CFrame.new(0, -SHIN, 0)).Position, 0.3)
		motor("Knee" .. n, thigh, shin, Jk)
		local fibula = bone(m, "Fibula" .. n, (Jk * CFrame.new(s * 0.16, -0.2, 0.05)).Position, (Jk * CFrame.new(s * 0.16, -SHIN + 0.2, 0.05)).Position, 0.13)
		weld(shin, fibula)
		local Ja = Jk * CFrame.new(0, -SHIN, 0)
		local foot = part(m, "Foot" .. n, Vector3.new(0.55, FOOT, 1.7), Ja * CFrame.new(0, -0.2, -0.45), MimicModel.BONE_DARK)
		motor("Ankle" .. n, shin, foot, Ja)
		table.insert(limb, thigh)
		table.insert(limb, hipKnob)
		table.insert(limb, kneeKnob)
		table.insert(limb, shin)
		table.insert(limb, fibula)
		table.insert(limb, foot)
		for _, x in ipairs({ -0.18, 0, 0.18 }) do
			local t = bone(m, "Toe" .. n, (Ja * CFrame.new(x, -0.25, -1.2)).Position, (Ja * CFrame.new(x * 1.2, -0.3, -1.75)).Position, 0.1)
			weld(foot, t)
			table.insert(limb, t)
		end
		tag(limb, "Leg" .. n)
	end

	local hum = Instance.new("Humanoid")
	hum.RigType = Enum.HumanoidRigType.R15
	hum.HipHeight = MimicModel.HIP_HEIGHT
	hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	hum.NameDisplayDistance = 0
	hum.RequiresNeck = false
	hum.BreakJointsOnDeath = false
	hum.Parent = m
	return m
end

-- every part of one throwable limb
function MimicModel.limbParts(model, limb)
	local list = {}
	for _, p in ipairs(model:GetDescendants()) do
		if p:IsA("BasePart") and p:GetAttribute("Limb") == limb then
			table.insert(list, p)
		end
	end
	return list
end

-- the middle of a set of parts
function MimicModel.centre(parts)
	local sum, n = Vector3.zero, 0
	for _, p in ipairs(parts) do
		sum += p.Position
		n += 1
	end
	return n > 0 and sum / n or nil
end

-- "ArmR,LegL" -> { ArmR = true, LegL = true }
function MimicModel.limbSet(s)
	local set = {}
	for _, l in ipairs(string.split(s or "", ",")) do
		if l ~= "" then
			set[l] = true
		end
	end
	return set
end

return MimicModel
