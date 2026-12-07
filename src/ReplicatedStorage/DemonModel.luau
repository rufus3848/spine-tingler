--[[
	SPINETINGLER - The Angered Demon (shared)
	------------------------------------------------------------
	SETUP: ModuleScript in ReplicatedStorage. Used by ServerScriptService > DemonAI (which builds
	and moves it) and StarterPlayerScripts > DemonClient (which animates it on every screen).

	The meshes live in the place: ServerStorage.DemonRig, a Model of six MeshParts (Head, Torso,
	ArmL, Blade, LegL, LegR) standing on the origin and facing -Z. If it's missing, a plainer demon
	is built out of parts instead. The joints, the eyes and the root are added here in code.

	All of its movement is procedural (no animation assets): the server only moves the root and
	sets attributes on the model (State, T0); every client works out the pose from those, so
	everyone sees the same thing and nothing per-frame goes over the network.
]]

local DemonModel = {}

--// CONFIG ------------------------------------------------------
DemonModel.HEIGHT = 7.4 -- studs, head to feet (a player is about 5.5)
DemonModel.EYE_COLOR = Color3.fromRGB(255, 255, 255)
DemonModel.EYE_SIZE = 0.09 -- each eye is a pinprick this wide (studs)
DemonModel.STRIDE = 6.5 -- studs per step cycle (bigger = longer, heavier strides)

-- the kill, in seconds from when it catches you (the camera, sounds and pose all run on this)
DemonModel.KILL = {
	turn = 0.75, -- your view is dragged round onto it
	whisper = 2.75, -- after holding on it for 2 seconds: "dont move"
	prep = 3.55, -- it draws the blade back
	lunge = 3.85, -- it lunges into your face
	strike = 4.1, -- the blade goes through you (you die here)
	length = 4.6,
}
--// END CONFIG --------------------------------------------------

local function noise(t, seed)
	return math.noise(t, seed, 0.5)
end
local function ease(k)
	k = math.clamp(k, 0, 1)
	return k * k * (3 - 2 * k)
end

-- a sudden jerk now and then: 0 most of the time, snapping to +-1 for a moment
local function twitch(t, seed, rate)
	local n = noise(t * rate, seed)
	return math.abs(n) > 0.32 and math.sign(n) * math.min(1, (math.abs(n) - 0.32) * 6) or 0
end

-- a joint rotation: pitch (positive = forward/down toward where it faces), yaw, roll. It faces
-- -Z, and a plain CFrame.Angles pitch tips things backwards (+Z), hence the minus.
local function A(pitch, yaw, roll)
	return CFrame.Angles(-pitch, yaw, roll)
end

-- the pose for a moment: joint name -> CFrame (Transform). `s` = { state, t (seconds in that
-- state), phase (step cycle), speed, clock }
function DemonModel.solve(s)
	local t, ph, c = s.t, s.phase, s.clock
	local walk = math.clamp(s.speed / 20, 0, 1)
	local swing = math.sin(ph * math.pi * 2)
	local bob = math.abs(math.cos(ph * math.pi * 2))
	local J = {}

	if s.state == "Kill" then
		local K = DemonModel.KILL
		local breath = math.sin(c * 2.4) * 0.03
		-- standing over you, head tilting slowly further than a neck should go
		local tilt = ease(t / K.whisper) * 0.55
		local lean = breath + ease((t - K.turn) / (K.whisper - K.turn)) * 0.12
		local headIn = ease((t - K.whisper) / 0.6) * 0.35 -- leaning in to whisper
		local prep = ease((t - K.prep) / (K.lunge - K.prep))
		local lunge = ease((t - K.lunge) / (K.strike - K.lunge))
		local fwd = lunge * 2.6 -- (the whole body closes in: legs and all)
		J.Waist = CFrame.new(0, -prep * 0.35, -fwd) * A(lean + headIn * 0.3 + prep * -0.25 + lunge * 0.55, prep * -0.35 + lunge * 0.4, 0)
		J.Neck = A(headIn + lunge * -0.4 + twitch(c, 3, 9) * 0.06, twitch(c, 4, 7) * 0.08, tilt - lunge * 0.4)
		J.ShoulderL = A(0.2 + prep * 0.3 + lunge * 1.2, 0, 0.15 + lunge * 0.3)
		-- the blade: hanging, raised high over its head, then slashed down and forward through you
		J.ShoulderR = A(0.1 + prep * 2.5 - lunge * 1.7, prep * -0.3 + lunge * 0.3, -0.1 - prep * 0.3 + lunge * 0.3)
		J.HipL = CFrame.new(0, 0, -fwd) * A(lunge * 0.45, 0, 0)
		J.HipR = CFrame.new(0, 0, -fwd) * A(lunge * -0.35, 0, 0)
		return J
	end

	local angered = s.state == "Angered"
	local rage = angered and math.clamp(t / 0.45, 0, 1) or 0
	-- the moment it snaps: rears back, head thrown up, blade raised (then folds forward)
	local rear = angered and math.max(0, 1 - math.abs(t - 0.25) / 0.25) or 0

	local amp = (angered and 0.95 or 0.6) * walk
	local lean = (angered and 0.5 or 0.2) * walk + (angered and 0.15 or 0) - rear * 0.75
	local heave = math.sin(c * (angered and 7 or 1.6)) * (angered and 0.04 or 0.03)
	local drop = bob * walk * (angered and 0.45 or 0.3) -- heavy: it sinks into each step

	J.Waist = CFrame.new(0, -drop, 0) * A(lean + heave, swing * 0.12 * walk, swing * 0.05 * walk)
	J.HipL = A(swing * amp, 0, 0)
	J.HipR = A(-swing * amp, 0, 0)

	local jerk = angered and 0.35 or 0.18
	local headYaw = twitch(c, 1, angered and 3 or 0.9) * jerk + noise(c * 0.4, 7) * 0.15
	local headPitch = -lean * 0.6 + twitch(c, 2, angered and 4 or 1.1) * jerk * 0.6 + rear * -0.9
	local headRoll = noise(c * 0.3, 9) * 0.25 + (angered and math.sin(c * 31) * 0.06 or 0)
	if s.state == "Retreat" then
		headYaw = 2.1 -- looking back over its shoulder at you as it goes
		headRoll += 0.35
	end
	J.Neck = A(headPitch, headYaw, headRoll)

	J.ShoulderL = A(-swing * amp * 0.8 + rage * 0.7 + rear * 1.4, 0, 0.12 + rage * 0.35 + noise(c * 2, 5) * 0.1 * rage)
	-- the blade drags low as it walks; angered, it's held up and forward, ready
	J.ShoulderR = A(swing * amp * 0.35 + rage * 1.15 + rear * 1.9, rage * 0.3, -0.12 - rage * 0.25)
	return J
end

-- the model's joints by name (look them up once, then pass the table to pose)
function DemonModel.joints(model)
	local list = {}
	for _, m in ipairs(model:GetDescendants()) do
		if m:IsA("Motor6D") then
			list[m.Name] = m
		end
	end
	return list
end

-- sets the joints from a solved pose (clients only: Transforms don't replicate)
function DemonModel.pose(joints, J)
	for name, cf in pairs(J) do
		local m = joints[name]
		if m then
			m.Transform = cf
		end
	end
end

-- (server) the eyes flare when it's angered; the outline turns blood red
function DemonModel.setAngered(model, on)
	for _, d in ipairs(model:GetDescendants()) do
		if d.Name == "EyeGlow" and d:IsA("PointLight") then
			d.Brightness = on and 4 or 1.2
			d.Range = on and 6 or 3.5
		elseif d:IsA("Highlight") then
			d.OutlineColor = on and Color3.fromRGB(120, 0, 0) or Color3.fromRGB(40, 40, 46)
			d.OutlineTransparency = on and 0.35 or 0.7
		elseif d.Name == "Shadow" and d:IsA("ParticleEmitter") then
			d.Rate = on and 40 or 12
		end
	end
end

-- (server) a new demon: from ServerStorage.DemonRig if the place has it, otherwise from parts.
-- Rooted at its feet (the anchored, invisible Root is what the server moves).
function DemonModel.build()
	local src = game:GetService("ServerStorage"):FindFirstChild("DemonRig")
	local model
	if src then
		model = src:Clone()
	else
		-- fallback: a gaunt figure out of plain parts (feet on the origin, facing -Z)
		model = Instance.new("Model")
		local function part(name, size, pos, shape)
			local p = Instance.new("Part")
			p.Name = name
			p.Size = size
			p.Position = pos
			if shape then
				p.Shape = shape
			end
			p.Parent = model
			return p
		end
		part("LegL", Vector3.new(0.45, 3.3, 0.45), Vector3.new(-0.42, 1.65, 0))
		part("LegR", Vector3.new(0.45, 3.3, 0.45), Vector3.new(0.42, 1.65, 0))
		part("Torso", Vector3.new(1.5, 2.6, 0.7), Vector3.new(0, 4.6, 0))
		part("Head", Vector3.new(0.9, 1.15, 0.95), Vector3.new(0, 6.5, -0.1), Enum.PartType.Ball)
		part("ArmL", Vector3.new(0.35, 3.4, 0.35), Vector3.new(-1.0, 4.2, 0))
		local blade = part("Blade", Vector3.new(0.12, 4.4, 0.55), Vector3.new(1.0, 3.7, -0.1))
		blade.Material = Enum.Material.Glass
	end
	model.Name = "AngeredDemon"

	local parts = {}
	for _, p in ipairs(model:GetDescendants()) do
		if p:IsA("BasePart") then
			p.Anchored = false
			p.CanCollide = false
			p.CanTouch = false
			p.CanQuery = false
			p.Massless = true
			p.CastShadow = true
			-- completely black: no skin, no texture, nothing catches the light
			if p:IsA("MeshPart") then
				p.TextureID = ""
			end
			if p.Name ~= "Blade" then
				p.Material = Enum.Material.SmoothPlastic
			end
			p.Color = Color3.fromRGB(10, 10, 12) -- (black; not pure 0 so light can still catch its shape)
			p.Reflectance = 0
			for _, sa in ipairs(p:GetChildren()) do
				if sa:IsA("SurfaceAppearance") then
					sa:Destroy()
				end
			end
			parts[p.Name] = p
		end
	end
	-- scale so it stands HEIGHT tall (the rig stands on the origin)
	local _, size = model:GetBoundingBox()
	local k = DemonModel.HEIGHT / size.Y
	for _, p in pairs(parts) do
		p.Size *= k
		p.CFrame = CFrame.new(p.Position * k) * p.CFrame.Rotation
	end

	local root = Instance.new("Part")
	root.Name = "Root"
	root.Transparency = 1
	root.Anchored = true
	root.CanCollide = false
	root.CanQuery = false
	root.CanTouch = false
	root.Size = Vector3.new(1.5, 0.2, 1.5)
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
	local function top(p, inset)
		return CFrame.new(p.Position + Vector3.new(0, p.Size.Y / 2 - (inset or 0), 0))
	end
	local torso, head = parts.Torso, parts.Head
	local hip = torso.Position.Y - torso.Size.Y / 2
	-- the torso bends at the hips; the legs swing from the hips (off the root, so a lean doesn't
	-- lift its feet); the head turns at the neck; the arm and blade swing at the shoulders
	joint("Waist", root, torso, CFrame.new(0, hip, 0))
	joint("HipL", root, parts.LegL, top(parts.LegL, 0.1))
	joint("HipR", root, parts.LegR, top(parts.LegR, 0.1))
	joint("Neck", torso, head, CFrame.new(head.Position - Vector3.new(0, head.Size.Y * 0.45, 0)))
	joint("ShoulderL", torso, parts.ArmL, top(parts.ArmL, 0.15))
	joint("ShoulderR", torso, parts.Blade, top(parts.Blade, 0.15))

	-- two pinprick white eyes, burning, and a faint light so you see them before anything else
	for _, side in ipairs({ -1, 1 }) do
		local eye = Instance.new("Part")
		eye.Name = "Eye"
		eye.Shape = Enum.PartType.Ball
		eye.Size = Vector3.one * DemonModel.EYE_SIZE
		eye.Material = Enum.Material.Neon
		eye.Color = DemonModel.EYE_COLOR
		eye.CanCollide = false
		eye.CanQuery = false
		eye.CanTouch = false
		eye.Massless = true
		eye.CastShadow = false
		eye.CFrame = CFrame.new(head.Position + Vector3.new(side * head.Size.X * 0.17, head.Size.Y * 0.05, -head.Size.Z * 0.47))
		eye.Parent = model
		local weld = Instance.new("WeldConstraint")
		weld.Part0, weld.Part1 = head, eye
		weld.Parent = eye
	end
	local glow = Instance.new("PointLight")
	glow.Name = "EyeGlow"
	glow.Color = DemonModel.EYE_COLOR
	glow.Brightness = 1.2
	glow.Range = 3.5
	glow.Shadows = false
	glow.Parent = head

	-- the faintest edge, so its shape still reads against the dark (it's darker than the dark)
	local edge = Instance.new("Highlight")
	edge.FillTransparency = 1
	edge.OutlineColor = Color3.fromRGB(40, 40, 46)
	edge.OutlineTransparency = 0.7
	edge.DepthMode = Enum.HighlightDepthMode.Occluded
	edge.Parent = model

	-- black haze coming off it
	local shadow = Instance.new("ParticleEmitter")
	shadow.Name = "Shadow"
	shadow.Texture = "rbxasset://textures/particles/smoke_main.dds"
	shadow.Color = ColorSequence.new(Color3.new(0, 0, 0))
	shadow.LightInfluence = 0
	shadow.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.3, 0.55), NumberSequenceKeypoint.new(1, 1) })
	shadow.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.8), NumberSequenceKeypoint.new(1, 2.2) })
	shadow.Lifetime = NumberRange.new(0.8, 1.4)
	shadow.Speed = NumberRange.new(0.3, 0.9)
	shadow.SpreadAngle = Vector2.new(180, 180)
	shadow.Rate = 12
	shadow.Parent = torso
	return model
end

return DemonModel
