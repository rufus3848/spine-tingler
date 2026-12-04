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
	burst = 0.55, -- bursting out of the dirt
	watch = 5, -- stands watching you this long, then burrows away
	burrow = 0.9, -- sinking back into the soil
	snap = 0.12, -- the jumpscare: your view snaps onto its face...
	lunge = 0.3, -- ...it lunges, mouth opening...
	windup = 0.35, -- ...claw drawn back...
	slash = 0.2, -- ...and the slash
	kill = 0.62, -- when the slash lands (you die)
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

local function upgradeRig(t)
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
local STATE_CLIPS = { Burst = "EmergeFast", Watch = "Stare", Burrow = "Retreat", Scare = "Attack" }

local function ease(u)
	return 1 - (1 - math.clamp(u, 0, 1)) ^ 3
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

	-- in the kill it turns square onto its victim and lunges at them
	if clip == "Attack" then
		local victim = model:GetAttribute("Victim")
		if typeof(victim) == "Vector3" then
			local to = Vector3.new(victim.X - root.X, 0, victim.Z - root.Z)
			if to.Magnitude > 0.1 then
				local T = DigModel.TIMING
				local u = math.clamp((now - t0) / (T.snap + T.lunge), 0, 1)
				root = CFrame.lookAt(root.Position, root.Position + to) + to.Unit * math.max(0, to.Magnitude - 0.3 * H) * ease(u)
			end
		end
	end
	return Anim.update(model, clip, t0, now, root, model:GetAttribute("Look") or look)
end

return DigModel
