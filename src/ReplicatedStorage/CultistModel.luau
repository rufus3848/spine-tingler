--[[
	SPINETINGLER - The Singing Cultist (shared)
	------------------------------------------------------------
	SETUP: ModuleScript in ReplicatedStorage. Used by ServerScriptService > CultistAI (which builds
	and moves it) and StarterPlayerScripts > CultistClient (which poses it and runs the jumpscare).

	The model's meshes live in the place: ServerStorage.CultistRig, a Model of six MeshParts
	(Hood, Robe, ArmL, ArmR, HandL, HandR) standing on the origin and facing -Z. The joints, the
	eyes and the root are added here in code, so the place only has to keep the meshes.

	It never moves while anyone can see it, so it has no running animation: what you see is the
	pose it froze in, a different one each time you look back (POSES). The server picks the pose
	while nobody is looking (the "Pose" attribute); every client snaps the joints to it.
]]

local CultistModel = {}

--// CONFIG ------------------------------------------------------
CultistModel.HEIGHT = 10.5 -- studs, hood tip to hem (a player is about 5.5)
CultistModel.EYE_COLOR = Color3.fromRGB(255, 18, 8)
CultistModel.EYE_SIZE = 0.07 -- each eye is a pinprick this wide (studs)

-- the jumpscare, in seconds from the moment you turn round and see it
CultistModel.SCARE = {
	snap = 0.12, -- your view is wrenched onto it
	rise = 0.32, -- it rears up over you, the hood lifting, eyes flaring
	lunge = 0.55, -- it lunges into your face
	strike = 0.68, -- it hits you (half your health)
	vanish = 1.15, -- the screen cuts to black and it's gone
	length = 1.6,
}
--// END CONFIG --------------------------------------------------

-- joint angles (radians): { pitch, yaw, roll }. lean = the whole body pivoting at the hem.
-- Shoulder pitch is negative to raise the arm forward; roll swings it out to the side.
local function J(x, y, z)
	return { x or 0, y or 0, z or 0 }
end
CultistModel.POSES = {
	-- the stone statue: head bowed, hands hanging
	Statue = { Lean = J(0.04), Neck = J(0.35), ShoulderL = J(-0.15, 0, 0.05), ShoulderR = J(-0.15, 0, -0.05), WristL = J(), WristR = J() },
	-- frozen mid-sprint, bent low and leaning into it, one arm thrown forward
	Sprint = { Lean = J(0.42), Neck = J(-0.35), ShoulderL = J(-1.3, 0, 0.1), ShoulderR = J(0.7, 0, -0.1), WristL = J(-0.5), WristR = J(0.3) },
	-- both arms reaching straight out for you
	Reach = { Lean = J(0.22), Neck = J(-0.1, 0, 0.25), ShoulderL = J(-1.5, 0, 0.12), ShoulderR = J(-1.45, 0, -0.12), WristL = J(-0.35), WristR = J(-0.35) },
	-- the neck broken sideways, arms limp
	Broken = { Lean = J(0.08, 0, 0.12), Neck = J(0.1, 0.2, 1.25), ShoulderL = J(0.1, 0, 0.15), ShoulderR = J(0.05), WristL = J(), WristR = J(0.4) },
	-- arms flung up and wide, head thrown back: mid-hymn
	Hymn = { Lean = J(-0.12), Neck = J(-0.6), ShoulderL = J(-2.4, 0, 0.6), ShoulderR = J(-2.4, 0, -0.6), WristL = J(-0.4), WristR = J(-0.4) },
	-- low and hunched, hands clawing up at its hood
	Clawing = { Lean = J(0.55, 0, -0.08), Neck = J(0.45), ShoulderL = J(-2.1, 0, -0.25), ShoulderR = J(-2.05, 0, 0.25), WristL = J(-1.1), WristR = J(-1.1) },
	-- one long arm pointing straight at you, head cocked
	Pointing = { Lean = J(0.15), Neck = J(-0.05, 0.25, -0.45), ShoulderL = J(0.15), ShoulderR = J(-1.55, 0, -0.05), WristL = J(), WristR = J(-0.15) },
	-- crouched almost to the floor, about to spring
	Crouch = { Lean = J(0.85), Neck = J(-0.95), ShoulderL = J(-0.6, 0, 0.3), ShoulderR = J(-0.6, 0, -0.3), WristL = J(-0.6), WristR = J(-0.6) },
}
-- the poses it can be caught in while hunting (not Statue)
CultistModel.HUNT_POSES = { "Sprint", "Reach", "Broken", "Hymn", "Clawing", "Pointing", "Crouch" }

local function lerpJ(a, b, k)
	return { a[1] + (b[1] - a[1]) * k, a[2] + (b[2] - a[2]) * k, a[3] + (b[3] - a[3]) * k }
end
local function blend(a, b, k)
	local out = {}
	for name, v in pairs(a) do
		out[name] = lerpJ(v, b[name] or v, k)
	end
	return out
end
local function ease(k)
	k = math.clamp(k, 0, 1)
	return k * k * (3 - 2 * k)
end

-- the jumpscare as a pose at time t (shared, so everyone watching sees it the same)
local SCARE_RISE = { Lean = J(-0.2), Neck = J(-0.25), ShoulderL = J(-2.6, 0, 0.9), ShoulderR = J(-2.6, 0, -0.9), WristL = J(-0.9), WristR = J(-0.9) }
local SCARE_LUNGE = { Lean = J(0.5), Neck = J(0.3, 0, 0.15), ShoulderL = J(-1.75, 0, -0.35), ShoulderR = J(-1.75, 0, 0.35), WristL = J(-1.3), WristR = J(-1.3) }
function CultistModel.scarePose(t)
	local S, P = CultistModel.SCARE, CultistModel.POSES
	if t < S.snap then
		return P.Reach
	elseif t < S.rise then
		return blend(P.Reach, SCARE_RISE, ease((t - S.snap) / (S.rise - S.snap)))
	elseif t < S.lunge then
		local p = blend(SCARE_RISE, SCARE_LUNGE, ease((t - S.rise) / (S.lunge - S.rise)) ^ 2)
		p.Neck = lerpJ(p.Neck, J(0.3, math.sin(t * 90) * 0.08, 0.15 + math.sin(t * 70) * 0.1), 0.6) -- (its head juddering)
		return p
	end
	return SCARE_LUNGE
end

-- puts `model` in pose `p` (a POSES entry); run on clients (joint Transforms don't replicate).
-- (It faces -Z, and a plain CFrame.Angles pitch tips things backwards, so pitch is negated to
-- make the POSES behave as their notes above say.)
function CultistModel.pose(model, p)
	for name, a in pairs(p) do
		local joint = model:FindFirstChild(name, true)
		if joint and joint:IsA("Motor6D") then
			joint.Transform = CFrame.Angles(-a[1], a[2], a[3])
		end
	end
end

-- (server) a new cultist from ServerStorage.CultistRig: scaled, rooted at its feet, jointed,
-- with its two pinprick eyes. Returns nil if the place has no CultistRig.
function CultistModel.build()
	local src = game:GetService("ServerStorage"):FindFirstChild("CultistRig")
	if not src then
		warn("[Cultist] ServerStorage.CultistRig is missing")
		return nil
	end
	local model = src:Clone()
	model.Name = "SingingCultist"
	local parts = {}
	for _, p in ipairs(model:GetDescendants()) do
		if p:IsA("BasePart") then
			p.Anchored = false
			p.CanCollide = false
			p.CanTouch = false
			p.Massless = true
			parts[p.Name] = p
		end
	end
	-- scale it so the hood tip stands HEIGHT above its feet (the rig stands on the origin)
	local _, size = model:GetBoundingBox()
	local s = CultistModel.HEIGHT / size.Y
	for _, p in pairs(parts) do
		p.Size *= s
		p.CFrame = CFrame.new(p.Position * s) * p.CFrame.Rotation
	end

	local root = Instance.new("Part")
	root.Name = "Root"
	root.Transparency = 1
	root.Anchored = true
	root.CanCollide = false
	root.CanQuery = false
	root.CanTouch = false
	root.Size = Vector3.new(2, 0.2, 2)
	root.CFrame = CFrame.new()
	root.Parent = model
	model.PrimaryPart = root

	local function joint(name, p0, p1, pivot)
		local m = Instance.new("Motor6D")
		m.Name = name
		m.Part0, m.Part1 = p0, p1
		m.C0 = p0.CFrame:Inverse() * pivot
		m.C1 = p1.CFrame:Inverse() * pivot
		m.Parent = p0
	end
	local function top(p)
		return CFrame.new(p.Position + Vector3.new(0, p.Size.Y / 2, 0))
	end
	local robe, hood = parts.Robe, parts.Hood
	-- the whole body leans from the hem; the hood turns at the neck; arms swing at the
	-- shoulders (the top of each sleeve); hands bend at the wrists
	joint("Lean", root, robe, CFrame.new())
	joint("Neck", robe, hood, CFrame.new(hood.Position - Vector3.new(0, hood.Size.Y * 0.35, 0)))
	joint("ShoulderL", robe, parts.ArmL, top(parts.ArmL))
	joint("ShoulderR", robe, parts.ArmR, top(parts.ArmR))
	joint("WristL", parts.ArmL, parts.HandL, top(parts.HandL))
	joint("WristR", parts.ArmR, parts.HandR, top(parts.HandR))

	-- two pinprick red eyes deep in the hood's empty dark, and the faintest red glow
	for _, side in ipairs({ -1, 1 }) do
		local eye = Instance.new("Part")
		eye.Name = "Eye"
		eye.Shape = Enum.PartType.Ball
		eye.Size = Vector3.one * CultistModel.EYE_SIZE
		eye.Material = Enum.Material.Neon
		eye.Color = CultistModel.EYE_COLOR
		eye.CanCollide = false
		eye.CanQuery = false
		eye.CanTouch = false
		eye.Massless = true
		eye.CFrame = CFrame.new(hood.Position + Vector3.new(side * hood.Size.X * 0.09, -hood.Size.Y * 0.08, -hood.Size.Z * 0.18))
		eye.Parent = model
		local weld = Instance.new("WeldConstraint")
		weld.Part0, weld.Part1 = hood, eye
		weld.Parent = eye
	end
	local glow = Instance.new("PointLight")
	glow.Name = "EyeGlow"
	glow.Color = CultistModel.EYE_COLOR
	glow.Brightness = 0.6
	glow.Range = 2.5
	glow.Shadows = false
	glow.Parent = hood
	return model
end

-- (server) stone, or cloth: a statue is grey stone with no light in its eyes
function CultistModel.setStone(model, stone)
	for _, p in ipairs(model:GetDescendants()) do
		if p:IsA("MeshPart") then
			if p:GetAttribute("Texture") == nil then
				p:SetAttribute("Texture", p.TextureID)
				p:SetAttribute("Color", p.Color)
				p:SetAttribute("Material", p.Material.Name)
			end
			p.TextureID = stone and "" or p:GetAttribute("Texture")
			p.Material = stone and Enum.Material.Slate or Enum.Material[p:GetAttribute("Material")]
			p.Color = stone and Color3.fromRGB(118, 114, 108) or p:GetAttribute("Color")
		elseif p.Name == "Eye" then
			p.Transparency = stone and 1 or 0
		elseif p:IsA("PointLight") and p.Name == "EyeGlow" then
			p.Enabled = not stone
		end
	end
end

return CultistModel
