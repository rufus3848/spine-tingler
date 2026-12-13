--[[
	SPINETINGLER - Dig (model + rig)
	------------------------------------------------------------
	SETUP: ModuleScript named "DigModel" in ReplicatedStorage (the game).
	Needs ReplicatedStorage > DigRig (the creature), DigClaw (one claw) and DigAnimator.
	DigAI (server) builds it; DigClient animates it on every player's screen.

	A huge, hunched, mole-like thing that stands as tall as the tunnel: shaggy matted
	fur, a raw red snout ending in a star of feelers, sunken eyes, oversized digging
	forearms and long crooked claws. Its mouth stays shut until it goes for you.

	THE RIG
	DigRig holds the meshes and the basic joints. The first time the server builds a
	Dig, it upgrades a copy of that rig (see upgradeRig) with:
	  - a Pelvis between the root and the torso, so the spine bends and arches on
	    its own while the legs stay planted (Waist: Root->Pelvis, Spine: Pelvis->Torso,
	    HipL/R: Pelvis->Thigh)
	  - a two-joint neck (NeckLower: Torso->NeckBase, NeckUpper: NeckBase->Head) for
	    the unnaturally flexible neck
	  - oversized forearms and paws (FOREARM_SCALE, PAW_SCALE)
	  - four long crooked claws on each paw, each on its own joint (ClawL1..4, ClawR1..4)
	  - an AnimationController + Animator, so uploaded animations can drive it
	Root is the only anchored part, so the creature costs no physics.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Anim = require(ReplicatedStorage:WaitForChild("DigAnimator"))

local DigModel = {}

--// CONFIG ------------------------------------------------------
local FOREARM_SCALE = 1.25 -- how much bigger the forearms are than the sculpted ones
local PAW_SCALE = 1.4 -- ...and the digging paws
local CLAW_LENGTH = 0.68 -- claw length, as a fraction of the paw's height
local CLAWS_PER_PAW = 4
--// END CONFIG --------------------------------------------------

-- seconds (DigAI and DigClient use these)
DigModel.TIMING = {
	approach = 1, -- you hear (and feel) it tunnelling toward you this long before it breaks out
	burst = Anim.length("DigOut"), -- clawing its way out of the floor (DigAnimator's DigOut clip)
	watch = 5, -- stands watching you this long, then burrows away
	burrow = Anim.length("DigIn"), -- digging back down into the floor (DigAnimator's DigIn clip)
}
-- ...plus the beats of the jumpscare (appear, close, recoil, strike, kill, hold): those live in
-- DigAnimator (Anim.SCARE), so its body, the camera, the sounds and the kill share one clock
for k, v in pairs(Anim.SCARE) do
	DigModel.TIMING[k] = v
end

--// THE JUMPSCARE: CAMERA AND SOUND (DigClient plays these) -----------
-- Distances and shakes are in creature heights, so a bigger Dig fills the screen the same way.
DigModel.SCARE = {
	camera = {
		swing = 0.07, -- seconds for your view to be torn round onto it (a fast swing, not a cut)
		distStart = 0.85, -- how far in front of its mouth the camera is when it comes for you...
		distClose = 0.42, -- ...once it has surged at you...
		distNear = 0.36, -- ...as it gathers itself...
		distStrike = 0.24, -- ...and when it strikes: right in your face (any closer and you only see its throat)
		fov = 70, -- field of view at the start...
		fovClose = 60, -- ...narrowing as it closes in...
		fovPunch = 9, -- ...and kicking this much wider for an instant on the strike
		tremor = 0.004, -- the small constant shake the whole time it's on you
		shakeAppear = 0.05, -- the jolt as it appears
		shakeStrike = 0.07, -- ...as it strikes
		shakeHit = 0.12, -- ...as the claw lands
		shakeDecay = 9, -- how fast each jolt dies away (bigger = shorter)
		faceLight = 3, -- brightness of the cold light under its face, so it can be seen in the dark
		darkFade = 0.35, -- seconds the screen takes to go black at the end
	},
	-- { sound id, volume, playback speed, beat ("start" or a TIMING name), seconds after it }
	sounds = {
		{ "rbxassetid://6929727004", 3, 0.72, "start", 0 }, -- the screech as it comes for you
		{ "rbxassetid://9118770347", 1.5, 1.3, "start", 0 }, -- dirt thrown up as it moves
		{ "rbxassetid://85438846694496", 2.2, 1.15, "strike", -0.04 }, -- its scream, right in your face
		{ "rbxassetid://9120950231", 2, 0.6, "strike", 0 }, -- the weight of the lunge
		{ "rbxassetid://7385343500", 2.5, 0.8, "kill", 0 }, -- the claw landing
		{ "rbxassetid://9120494643", 1.2, 0.8, "kill", 0.3 }, -- breathing on you as it holds
	},
}

local TEMPLATE = ReplicatedStorage:WaitForChild("DigRig")
local CLAW = ReplicatedStorage:WaitForChild("DigClaw")

--// RIG UPGRADE -------------------------------------------------------
local function findJoint(model, name)
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("Motor6D") and d.Name == name then
			return d
		end
	end
	error("[DigModel] DigRig has no joint called " .. name)
end

local function hidden(model, name, cf)
	local p = Instance.new("Part")
	p.Name = name
	p.Size = Vector3.new(0.4, 0.4, 0.4)
	p.Transparency = 1
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Massless = true
	p.CastShadow = false
	p.CFrame = cf
	p.Parent = model
	return p
end

local function joint(name, p0, p1, pivot)
	local m = Instance.new("Motor6D")
	m.Name = name
	m.Part0 = p0
	m.Part1 = p1
	m.C0 = p0.CFrame:Inverse() * pivot
	m.C1 = p1.CFrame:Inverse() * pivot
	m.Parent = p0
	return m
end

-- grows `part` by `s` about its own joints (everything hanging off it follows)
local function grow(model, part, s)
	part.Size *= s
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("Motor6D") then
			if d.Part1 == part then
				d.C1 = CFrame.new(d.C1.Position * s) * d.C1.Rotation
			end
			if d.Part0 == part then
				d.C0 = CFrame.new(d.C0.Position * s) * d.C0.Rotation
			end
		end
	end
	for _, a in ipairs(part:GetChildren()) do
		if a:IsA("Attachment") then
			a.Position *= s
		end
	end
end

-- where Part1 of joint `j` sits at rest
local function restOf(j)
	return j.Part0.CFrame * j.C0 * j.C1:Inverse()
end

-- Rojo syncing DigRig.rbxm can drop every joint's Part0/Part1 (and PrimaryPart), or leave one
-- pointing at a part outside the rig: Dig then crashed here and never came out. Each joint sits
-- inside its Part0, and Part1 is fixed by name.
local JOINT_PART1 = {
	Waist = "Torso", Neck = "Head", JawHinge = "Jaw",
	ShoulderL = "UpperArmL", ShoulderR = "UpperArmR", ElbowL = "ForearmL", ElbowR = "ForearmR",
	WristL = "PawL", WristR = "PawR", HipL = "ThighL", HipR = "ThighR", KneeL = "ShinL", KneeR = "ShinR",
}
local function repairJoints(t)
	local fixed = 0
	for _, j in ipairs(t:GetDescendants()) do
		if j:IsA("Motor6D") then
			if not (j.Part0 and j.Part0:IsDescendantOf(t)) and j.Parent:IsA("BasePart") then
				j.Part0 = j.Parent
				fixed += 1
			end
			local want = JOINT_PART1[j.Name]
			if not (j.Part1 and j.Part1:IsDescendantOf(t)) and want then
				j.Part1 = t:FindFirstChild(want, true)
				fixed += 1
			end
		end
	end
	if not t.PrimaryPart then
		t.PrimaryPart = t:FindFirstChild("Root")
	end
	if fixed > 0 then
		warn(("[DigModel] DigRig had %d broken joint links (Rojo sync?): repaired in code"):format(fixed))
	end
end

local function upgradeRig(t)
	repairJoints(t)
	local root, torso, head = t.Root, t.Torso, t.Head

	-- DigRig's fur strands were saved with world positions in their local Position
	-- (so they floated off the body); move each one back onto its part
	for _, b in ipairs(t:GetDescendants()) do
		if b:IsA("Beam") and b.Name == "Hair" then
			for _, a in ipairs({ b.Attachment0, b.Attachment1 }) do
				a.Position = a.Parent.CFrame:PointToObjectSpace(a.Position)
			end
		end
	end

	-- pelvis: the spine bends on its own, the legs hang from here
	local waist = findJoint(t, "Waist")
	local hipPivot = root.CFrame * waist.C0
	local pelvis = hidden(t, "Pelvis", hipPivot)
	waist.Part1 = pelvis
	waist.C1 = pelvis.CFrame:Inverse() * hipPivot
	joint("Spine", pelvis, torso, hipPivot)
	for _, name in ipairs({ "HipL", "HipR" }) do
		local hip = findJoint(t, name)
		local pivot = torso.CFrame * hip.C0
		hip.Part0 = pelvis
		hip.C0 = pelvis.CFrame:Inverse() * pivot
		hip.Parent = pelvis
	end

	-- a two-joint neck
	local neck = findJoint(t, "Neck")
	local lower = torso.CFrame * neck.C0
	local upper = CFrame.new(lower.Position:Lerp(head.Position, 0.55))
	local neckBase = hidden(t, "NeckBase", lower)
	neck.Name = "NeckLower"
	neck.Part1 = neckBase
	neck.C1 = neckBase.CFrame:Inverse() * lower
	joint("NeckUpper", neckBase, head, upper)

	-- oversized digging arms, and long crooked claws on their own joints
	for _, side in ipairs({ "L", "R" }) do
		local elbow, wrist = findJoint(t, "Elbow" .. side), findJoint(t, "Wrist" .. side)
		local fore, paw = elbow.Part1, wrist.Part1
		grow(t, fore, FOREARM_SCALE)
		fore.CFrame = restOf(elbow)
		grow(t, paw, PAW_SCALE)
		paw.CFrame = restOf(wrist)
		local s = paw.Size
		local L = s.Y * CLAW_LENGTH
		for i = 1, CLAWS_PER_PAW do
			local across = ((i - 1) / (CLAWS_PER_PAW - 1) - 0.5) * s.X * 0.62
			local base = paw.CFrame * CFrame.new(across, -s.Y * 0.38, -s.Z * 0.22)
			local claw = CLAW:Clone()
			claw.Name = "Claw" .. side .. i
			claw.Size = Vector3.new(0.24, L, L * 0.6)
			-- hanging from the fingertip, splayed a little, its hook curving forward
			claw.CFrame = base * CFrame.Angles(0.18, 0, (i - (CLAWS_PER_PAW + 1) / 2) * -0.1) * CFrame.new(0, -L / 2, -L * 0.08)
			claw.Parent = t
			joint("Claw" .. side .. i, paw, claw, base)
		end
	end

	-- so uploaded animations can play on it (DigAnimator.ANIMATION_IDS)
	local controller = Instance.new("AnimationController")
	controller.Parent = t
	Instance.new("Animator").Parent = controller
	t:SetAttribute("RigVersion", 2)
end

local prepared
local function preparedRig()
	if not prepared then
		prepared = TEMPLATE:Clone()
		upgradeRig(prepared)
		-- self-check: every joint the animator drives exists
		for _, name in ipairs({ "Waist", "Spine", "NeckLower", "NeckUpper", "JawHinge", "ShoulderL", "ShoulderR", "ElbowL", "ElbowR", "WristL", "WristR", "HipL", "HipR", "KneeL", "KneeR", "ClawL1", "ClawR4" }) do
			findJoint(prepared, name)
		end
	end
	return prepared
end

function DigModel.build(H)
	local model = preparedRig():Clone()
	model.Name = "Dig"
	model:ScaleTo(H / TEMPLATE:GetAttribute("BaseHeight"))
	model:SetAttribute("Height", H)
	return model
end

--// POSING AND ANIMATION ------------------------------------------------
-- Pose it directly (used by the server to put a new Dig underground before it bursts out).
-- p: any DigAnimator pose keys, e.g. { rise = 0 }
function DigModel.pose(model, rootCF, p)
	return Anim.apply(model, rootCF, p)
end

-- What each of DigAI's states plays (until the new AI sets "Clip" itself)
local STATE_CLIPS = { Burst = "DigOut", Watch = "Stare", Burrow = "DigIn", Scare = "Attack" }

local function ease(u)
	return 1 - (1 - math.clamp(u, 0, 1)) ^ 3
end

local function smooth(u)
	u = math.clamp(u, 0, 1)
	return u * u * (3 - 2 * u)
end

-- Animates it for this frame. `now`: workspace:GetServerTimeNow(); `look`: what its
-- head should turn toward (the camera). Returns { head, mouth } for the jumpscare camera.
function DigModel.animate(model, now, look)
	local root = model:GetAttribute("Root")
	if typeof(root) ~= "CFrame" then
		return nil
	end
	local H = model:GetAttribute("Height") or 14
	local clip = model:GetAttribute("Clip")
	local t0 = model:GetAttribute("ClipT0")
	if not clip then
		local state = model:GetAttribute("State")
		clip = STATE_CLIPS[state] or "UndergroundCrawl"
		t0 = model:GetAttribute("T0") or now
	end

	-- in the jumpscare it turns square onto its victim and comes at them in the same beats as the
	-- animation: a surge, a creep, a fraction back, the last lunge. It ends 0.3 heights away
	-- (DigAI puts it there afterwards, to burrow).
	if clip == "Attack" then
		local victim = model:GetAttribute("Victim")
		if typeof(victim) == "Vector3" then
			local to = Vector3.new(victim.X - root.X, 0, victim.Z - root.Z)
			if to.Magnitude > 0.1 then
				local T = DigModel.TIMING
				local D = to.Magnitude
				local g1, g2, g4 = math.min(D, 0.45 * H), math.min(D, 0.36 * H), math.min(D, 0.3 * H)
				local g3 = math.min(D, g2 + 0.06 * H)
				local t = now - t0
				local gap
				if t < T.appear then
					gap = D + (g1 - D) * ease(t / T.appear)
				elseif t < T.close then
					gap = g1 + (g2 - g1) * smooth((t - T.appear) / (T.close - T.appear))
				elseif t < T.recoil then
					gap = g2 + (g3 - g2) * smooth((t - T.close) / (T.recoil - T.close))
				elseif t < T.strike then
					gap = g3 + (g4 - g3) * (1 - (1 - (t - T.recoil) / (T.strike - T.recoil)) ^ 4)
				else
					gap = g4
				end
				root = CFrame.lookAt(root.Position, root.Position + to) + to.Unit * (D - gap)
			end
		end
	end
	return Anim.update(model, clip, t0, now, root, model:GetAttribute("Look") or look)
end

return DigModel
