--[[
	SPINETINGLER - Dig (model + animation)
	------------------------------------------------------------
	SETUP: ModuleScript named "DigModel" in ReplicatedStorage (the game).
	DigAI (server) builds it; DigClient animates it on every player's screen.

	A huge, hunched, mole-like thing that stands as tall as the tunnel: matted
	black fur, bald pink mange, a long snout ending in a twitching star of pink
	feelers, tiny milky blind eyes, and huge spade paws with long curved claws
	that drip blood. Its mouth stays shut until it goes for you: then the jaw
	drops wide open on rows of teeth.

	Built from ReplicatedStorage > DigRig at a given height H, then posed through its
	Motor6D joints (DigModel.pose). DigModel.animate turns its State attribute into poses.
]]

local DigModel = {}

-- seconds
DigModel.TIMING = {
	burst = 0.55, -- bursting out of the dirt
	watch = 5, -- stands watching you this long, then burrows away
	burrow = 0.9, -- sinking back into the soil
	snap = 0.12, -- the jumpscare: your view snaps onto its face...
	lunge = 0.3, -- ...it lunges, mouth opening...
	windup = 0.35, -- ...claw drawn back...
	slash = 0.2, -- ...and the slash
	kill = 0.62, -- when the slash lands (you die)
}

-- The creature itself: ReplicatedStorage > DigRig, built from custom meshes (body, head,
-- jaw, arms, clawed paws, legs, teeth, hanging fur) and rigged with Motor6D joints:
--   Root -Waist-> Torso -Neck-> Head -JawHinge-> Jaw
--   Torso -ShoulderL/R-> UpperArm -ElbowL/R-> Forearm -WristL/R-> Paw
--   Torso -HipL/R-> Thigh -KneeL/R-> Shin
-- Root is the only anchored part, so the whole thing costs no physics. Poses are set
-- through each Motor6D's Transform (so Roblox animations can drive it later as well).
local TEMPLATE = game:GetService("ReplicatedStorage"):WaitForChild("DigRig")

function DigModel.build(H)
	local model = TEMPLATE:Clone()
	model.Name = "Dig"
	model:ScaleTo(H / TEMPLATE:GetAttribute("BaseHeight"))
	model:SetAttribute("Height", H)
	return model
end

--// POSING ----------------------------------------------------------
local cache = setmetatable({}, { __mode = "k" })

local function rigOf(model)
	local c = cache[model]
	if not c then
		c = { j = {}, mouth = {}, feelers = {}, root = model.PrimaryPart }
		for _, d in ipairs(model:GetDescendants()) do
			if d:IsA("Motor6D") then
				c.j[d.Name] = d
			elseif d:IsA("Beam") and d.Name == "Feeler" then
				table.insert(c.feelers, { beam = d, c0 = d.CurveSize0, c1 = d.CurveSize1 })
			elseif d:IsA("BasePart") and d:GetAttribute("Mouth") then
				table.insert(c.mouth, d)
			end
		end
		local head = model:FindFirstChild("Head")
		local maw = model:FindFirstChild("Maw")
		c.mouthOff = head and maw and head.CFrame:Inverse() * maw.CFrame or CFrame.new()
		cache[model] = c
	end
	return c
end

local function set(j, cf)
	if j then
		j.Transform = cf
	end
end

-- where Part1 of joint `j` ends up, given where its Part0 is
local function through(cf, j)
	return cf * j.C0 * j.Transform * j.C1:Inverse()
end

-- p: rise (0 buried .. 1 standing), bob, lean, roll, yaw (body turn), headYaw, headPitch,
-- headRoll, jaw (0..1), feel (star-nose feeler twitch), armL / armR = { raise, out, elbow, wrist }
-- Returns { head = the head's frame, mouth = the middle of its mouth } (for the jumpscare camera).
function DigModel.pose(model, rootCF, p)
	local H = model:GetAttribute("Height") or 14
	local r = rigOf(model)
	if not r.root then
		return nil
	end
	local rootAt = rootCF * CFrame.Angles(0, p.yaw or 0, 0) * CFrame.new(0, -(1 - (p.rise or 1)) * H * 1.08, 0)
	r.root.CFrame = rootAt

	local lean = (p.lean or 0.28) - 0.28 -- (the model is already hunched; this is extra)
	local roll = p.roll or 0
	set(r.j.Waist, CFrame.new(0, p.bob or 0, 0) * CFrame.Angles(-lean * 0.9, 0, roll))
	-- the legs stay planted while the body leans over them
	set(r.j.HipL, CFrame.Angles(lean * 0.9, 0, -roll))
	set(r.j.HipR, CFrame.Angles(lean * 0.9, 0, -roll))
	set(r.j.KneeL, CFrame.new())
	set(r.j.KneeR, CFrame.new())
	set(r.j.Neck, CFrame.Angles(p.headPitch or 0, p.headYaw or 0, p.headRoll or 0))
	set(r.j.JawHinge, CFrame.Angles(-(p.jaw or 0) * 1.0, 0, 0))
	for _, side in ipairs({ "L", "R" }) do
		local a = (side == "L" and p.armL or p.armR) or {}
		local sx = side == "L" and -1 or 1
		set(r.j["Shoulder" .. side], CFrame.Angles((a.raise or 0.6) - 0.6, 0, ((a.out or 0.3) - 0.3) * sx))
		set(r.j["Elbow" .. side], CFrame.Angles((a.elbow or -0.5) + 0.5, 0, 0))
		set(r.j["Wrist" .. side], CFrame.Angles((a.wrist or 0) * 0.8, 0, 0))
	end

	-- the star of feelers on its nose twitches as it sniffs
	local feel = p.feel or 0
	for i, f in ipairs(r.feelers) do
		f.beam.CurveSize0 = f.c0 + math.sin(feel * 9 + i * 1.7) * 0.22
		f.beam.CurveSize1 = f.c1 + math.cos(feel * 7 + i * 2.3) * 0.18
	end

	local open = (p.jaw or 0) > 0.06
	for _, m in ipairs(r.mouth) do
		m.Transparency = open and 0 or 1
	end

	-- (the joints only move the parts on the next frame, so work the head out here)
	local torso = r.j.Waist and through(rootAt, r.j.Waist)
	local head = torso and r.j.Neck and through(torso, r.j.Neck)
	return { head = head, mouth = head and (head * r.mouthOff).Position }
end

--// ANIMATION (what each State looks like) ---------------------------
local function ease(u)
	return 1 - (1 - math.clamp(u, 0, 1)) ^ 3
end

-- a value that jumps to a new random spot `rate` times a second (the jerky look)
local function steps(seed, t, rate, k)
	return math.noise(seed, math.floor(t * rate) + k * 17.3, k)
end

-- `now`: workspace:GetServerTimeNow(); `look`: where its head should turn (the camera)
function DigModel.animate(model, now, look)
	local root = model:GetAttribute("Root")
	if typeof(root) ~= "CFrame" then
		return nil
	end
	local H = model:GetAttribute("Height") or 14
	local state = model:GetAttribute("State")
	local t = now - (model:GetAttribute("T0") or now)
	local seed = model:GetAttribute("Seed") or 0
	local T = DigModel.TIMING

	-- in the jumpscare it turns square onto its victim and lunges at them
	if state == "Scare" then
		local victim = model:GetAttribute("Victim")
		if typeof(victim) == "Vector3" then
			local to = Vector3.new(victim.X - root.X, 0, victim.Z - root.Z)
			if to.Magnitude > 0.1 then
				local u = math.clamp(t / (T.snap + T.lunge), 0, 1)
				root = CFrame.lookAt(root.Position, root.Position + to) + to.Unit * math.max(0, to.Magnitude - 0.3 * H) * ease(u)
			end
		end
	end

	-- turn the head toward `look`, with a jittery wander on top
	local yaw, pitch = 0, 0
	if look then
		local tq = math.floor(t * 7) / 7
		local rel = root:PointToObjectSpace(look)
		local flat = math.max(1, math.sqrt(rel.X * rel.X + rel.Z * rel.Z))
		yaw = math.clamp(math.atan2(-rel.X, -rel.Z), -1.3, 1.3)
		pitch = math.clamp(math.atan2(rel.Y - 0.82 * H, flat), -0.9, 0.5)
		yaw += math.noise(seed, tq * 3) * 0.15
	end

	local p = { feel = t }
	if state == "Burst" then
		local u = t / T.burst
		p.rise = math.min(1.04, ease(u) * 1.04)
		p.lean = -0.25 + 0.5 * ease(u)
		p.headPitch = 0.5 * (1 - u) + pitch * u
		p.headYaw = yaw * u
		-- claws thrust up out of the dirt first, then come down
		local raise = 3 - 2.2 * ease(u)
		p.armL = { raise = raise, out = 0.45, elbow = -0.3 }
		p.armR = { raise = raise + 0.15, out = 0.45, elbow = -0.3 }
	elseif state == "Watch" then
		p.rise = 1
		p.bob = math.sin(t * 2.3) * 0.006 * H
		local twitch = steps(seed, t, 3, 1) > 0.3 and 1 or 0 -- now and then the whole body jerks
		p.lean = 0.28 + math.sin(t * 2.3) * 0.03 + twitch * steps(seed, t, 12, 2) * 0.12
		p.roll = steps(seed, t, 1.6, 3) * 0.12
		p.headYaw = yaw
		p.headPitch = pitch + steps(seed, t, 2.2, 4) * 0.2
		p.headRoll = steps(seed, t, 1.4, 5) * 0.9 -- that tilted, curious stare
		p.feel = t * 1.6
		-- claws flexing, each arm on its own jerky rhythm
		p.armL = { raise = 0.95 + steps(seed, t, 5, 6) * 0.2, out = 0.35, elbow = -0.7 + steps(seed, t, 6, 7) * 0.35, wrist = steps(seed, t, 4, 8) * 0.4 }
		p.armR = { raise = 1.0 + steps(seed, t, 5, 9) * 0.2, out = 0.35, elbow = -0.7 + steps(seed, t, 6, 10) * 0.35, wrist = steps(seed, t, 4, 11) * 0.4 }
	elseif state == "Burrow" then
		local u = math.clamp(t / T.burrow, 0, 1)
		p.rise = 1 - u ^ 1.5
		p.lean = 0.3 + 0.6 * u
		p.headPitch = -0.7 * u
		-- digging: paws clawing down in turns
		p.armL = { raise = 1.4 + math.sin(t * 24) * 0.7, out = 0.4, elbow = -0.6 }
		p.armR = { raise = 1.4 + math.sin(t * 24 + math.pi) * 0.7, out = 0.4, elbow = -0.6 }
	elseif state == "Scare" then
		p.rise = 1
		local u = math.clamp(t / (T.snap + T.lunge), 0, 1)
		p.lean = 0.35 + 0.45 * ease(u) + math.noise(t * 30, seed) * 0.05
		p.headYaw = yaw + math.noise(t * 40, 1) * 0.06
		p.headPitch = pitch + math.noise(t * 40, 2) * 0.06
		p.headRoll = math.noise(t * 25, 3) * 0.15
		p.jaw = math.clamp(t / 0.15, 0, 1) * (0.9 + 0.1 * math.sin(t * 70))
		p.feel = t * 5
		p.armL = { raise = 1.6, out = 0.2, elbow = -0.3 + math.noise(t * 20, 4) * 0.3 }
		local s = math.clamp((t - T.windup - T.snap) / T.slash, 0, 1)
		p.armR = { raise = 2.9 - 2.4 * s, out = 0.55 - 1.3 * s, elbow = -1.3 + 1.1 * s, wrist = 0.4 - 0.6 * s }
	else
		p.rise = 0
	end
	return DigModel.pose(model, root, p)
end

return DigModel
