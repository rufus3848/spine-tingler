--[[
	SPINETINGLER - Monster animation + camera effects
	------------------------------------------------------------
	SETUP:
	Insert a LocalScript into StarterPlayer > StarterPlayerScripts and paste
	this in. Replace the old contents completely.

	This animates the monster's joints on each player's own screen, so it is
	perfectly smooth. It reads the monster's "State", "FlashCount",
	"AttackCount" and "BreakCount" attributes set by the MonsterAI script.

	Poses:
	- Idle:    uneven stance, slow breathing, jaw hanging open, head slowly
	           following you, fingers twitching, tendrils drifting.
	- Stare:   crouches, head cocked, jaw stretched wide and trembling, claws
	           splayed, eyes widening. Its head locks onto YOUR camera.
	- Chase:   hunched sprint, head cocked sideways, arms trailing behind with
	           the claws spread, jaw chattering, tendrils streaming back.
	- Break:   braced stance, alternating swipes at the planks, one per plank.
	- Blinded: staggers with its claws over its face, screaming.
	- Attack:  a fast lunging swipe with its right arm, jaw snapping wide.
	- Random twitches: head snaps, finger flicks, jaw snaps, eye flickers.

	CAMERA:
	Whenever the monster is in your view the camera slowly pulls and zooms
	towards its face, with a creeping tremble and a heartbeat. It is strongest
	when it stares at you, is close, or is in the middle of your screen.
]]

local RunService = game:GetService("RunService")
if not RunService:IsClient() then
	warn("[MonsterAnimator] This must be a LocalScript in StarterPlayerScripts.")
	return
end

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local Lighting = game:GetService("Lighting")

--// CONFIG ------------------------------------------------------
local TAG = "Monster"
local STRIDE = 10 -- studs travelled per full stride cycle
local CRAWL_STRIDE = 6 -- studs per full cycle when crawling (quick, scuttling steps)
local STOP_MOTION = true -- standing / staring it moves in jerky snaps instead of smoothly
local HAIR_COUNT = 10
local JOINT_SMOOTHING = 22 -- higher = snappier joints

-- Camera effect (set CAMERA_EFFECT = false to turn it off)
local CAMERA_EFFECT = true
local ZOOM = 0.38 -- how much the field of view narrows at full strength (0.38 = 38%)
local PULL = 0.45 -- how far the view is dragged towards its face (0 = not at all, 1 = fully)
local TREMBLE = 0.005 -- camera shake (radians)
local DESATURATE = 0.55 -- how much colour drains from the screen
local IN_SPEED = 1.6 -- how quickly the effect builds up
local OUT_SPEED = 3.5 -- how quickly it lets go
local VIEW_RANGE = 120 -- studs; further than this it has no effect
local VIEW_ANGLE = 60 -- degrees from the centre of your view that count as "in view"

-- Effect strength per state (1 = full)
local STATE_STRENGTH = {
	Stare = 1.0,
	Break = 0.8,
	Grace = 0.7,
	Idle = 0.7,
	Chase = 0.55,
	Blinded = 0.35,
}
--// END CONFIG --------------------------------------------------

local TWO_PI = math.pi * 2
local player = Players.LocalPlayer
local rng = Random.new()

local monsters = {}

local function damp(current, target, rate, dt)
	return current + (target - current) * (1 - math.exp(-rate * dt))
end

local function J(rx, ry, rz, oy)
	return { rx or 0, ry or 0, rz or 0, oy or 0 }
end

local ZERO = { 0, 0, 0, 0 }

local function lerp4(a, b, k)
	return {
		a[1] + (b[1] - a[1]) * k,
		a[2] + (b[2] - a[2]) * k,
		a[3] + (b[3] - a[3]) * k,
		a[4] + (b[4] - a[4]) * k,
	}
end

local BASE_JOINTS = {
	"RootJoint", "Waist", "Spine", "Neck", "HeadJoint", "Jaw",
	"RShoulder", "RElbow", "RWrist", "LShoulder", "LElbow", "LWrist",
	"RHip", "RKnee", "RAnkle", "LHip", "LKnee", "LAnkle",
	"RMiniShoulder", "RMiniElbow", "LMiniShoulder", "LMiniElbow",
}

-- The realistic mesh creature (ServerStorage.MonsterRig) has the standard R15
-- joints (AnimationConstraints) instead of the block monster's joints.
-- Each of its joints is driven by one or more of the poses' joints, scaled.
local MESH_RIG_JOINTS = {
	Root = { { "RootJoint", 1 } },
	Waist = { { "Waist", 0.9 }, { "Spine", 0.9 } },
	Neck = { { "Neck", 0.6 }, { "HeadJoint", 1 } },
	RightShoulder = { { "RShoulder", 1 } },
	LeftShoulder = { { "LShoulder", 1 } },
	RightElbow = { { "RElbow", 1 } },
	LeftElbow = { { "LElbow", 1 } },
	RightWrist = { { "RWrist", 1 } },
	LeftWrist = { { "LWrist", 1 } },
	RightHip = { { "RHip", 1 } },
	LeftHip = { { "LHip", 1 } },
	RightKnee = { { "RKnee", 1 } },
	LeftKnee = { { "LKnee", 1 } },
	RightAnkle = { { "RAnkle", 1 } },
	LeftAnkle = { { "LAnkle", 1 } },
}
-- finger bones of the mesh creature, curled by the "curl" value
local FINGER_BONES = { "Index", "Middle", "Thumb" }
local FINGER_CURL_AXIS = Vector3.new(1, 0, 0) -- which way its finger bones bend
local FINGER_CURL_SIGN = -1

local SCALAR_KEYS = { "jaw", "curl", "spread", "flow", "whip", "eyeW", "track" }

local function lerpScalars(a, b, k)
	local out = {}
	for _, key in ipairs(SCALAR_KEYS) do
		out[key] = a[key] + (b[key] - a[key]) * k
	end
	return out
end

--// REGISTER MONSTERS -------------------------------------------
local function register(model)
	if monsters[model] ~= nil then
		return
	end
	monsters[model] = false -- reserve while we wait for the model to arrive

	task.spawn(function()
		local root = model:WaitForChild("HumanoidRootPart", 10)
		local joints = {}
		local rigJoints, fingerBones = nil, nil
		if model:GetAttribute("MeshRig") then
			rigJoints, fingerBones = {}, {}
			for _ = 1, 80 do
				fingerBones = {}
				for _, d in ipairs(model:GetDescendants()) do
					if d:IsA("AnimationConstraint") and MESH_RIG_JOINTS[d.Name] then
						rigJoints[d.Name] = d
					elseif d:IsA("Motor6D") then
						joints[d.Name] = d
					elseif d:IsA("Bone") then
						for _, f in ipairs(FINGER_BONES) do
							if d.Name:find("Hand" .. f) then
								table.insert(fingerBones, d)
							end
						end
					end
				end
				if rigJoints.Root and rigJoints.RightHip and rigJoints.LeftAnkle and rigJoints.Neck and (joints.EyeIrisJointR or not model:GetAttribute("HasEyes")) then
					break
				end
				task.wait(0.1)
			end
			if not root or not rigJoints.Root then
				monsters[model] = nil
				return
			end
			-- every pose joint gets computed even though the rig has none of them
			for _, n in ipairs(BASE_JOINTS) do
				joints[n] = joints[n] or false
			end
		end
		-- thigh and shin lengths, so bent knees can lower its body onto the floor
		local thigh, shin = 0, 0
		if rigJoints and rigJoints.RightHip and rigJoints.RightKnee and rigJoints.RightAnkle then
			local hip = rigJoints.RightHip.Attachment1.WorldPosition
			local knee = rigJoints.RightKnee.Attachment0.WorldPosition
			local ankle = rigJoints.RightAnkle.Attachment0.WorldPosition
			thigh = (knee - hip).Magnitude
			shin = (ankle - knee).Magnitude
		end
		for _ = 1, (rigJoints and 0 or 80) do
			for _, d in ipairs(model:GetDescendants()) do
				if d:IsA("Motor6D") then
					joints[d.Name] = d
				end
			end
			if joints.RHip and joints.LKnee and joints.HeadJoint and joints.LElbow and joints.Jaw and joints.LTipJoint3 and joints.TendrilTipJoint5 then
				break
			end
			task.wait(0.1)
		end
		if not rigJoints and (not root or not joints.RHip or not joints.HeadJoint) then
			monsters[model] = nil
			return
		end

		-- everything that gets animated
		local names = {}
		for _, n in ipairs(BASE_JOINTS) do
			if joints[n] ~= nil then
				table.insert(names, n)
			end
		end
		for _, side in ipairs({ "R", "L" }) do
			for i = 1, 4 do
				for _, n in ipairs({ side .. "FingerJoint" .. i, side .. "TipJoint" .. i }) do
					if joints[n] then
						table.insert(names, n)
					end
				end
			end
		end
		for i = 1, 5 do
			for _, n in ipairs({ "TendrilJoint" .. i, "TendrilTipJoint" .. i }) do
				if joints[n] then
					table.insert(names, n)
				end
			end
		end
		for i = 1, HAIR_COUNT do
			for _, n in ipairs({ "HairJoint" .. i, "HairTipJoint" .. i }) do
				if joints[n] then
					table.insert(names, n)
				end
			end
		end

		-- extra eyes and the heart
		local extraEyes = {}
		for _, d in ipairs(model:GetDescendants()) do
			if d:IsA("BasePart") and d.Name == "ExtraEye" then
				local pupil
				for _, c in ipairs(model:GetDescendants()) do
					if c:IsA("Motor6D") and c.Part0 == d and c.Part1 then
						pupil = c.Part1
					end
				end
				table.insert(extraEyes, { part = d, pupil = pupil, next = rng:NextNumber(0.5, 3), closed = false })
			end
		end
		local heart = model:FindFirstChild("MonsterHeart", true)

		-- eyes (one entry per side): iris/pupil/lid joints found by name
		local eyes = {}
		for _, side in ipairs({ "L", "R" }) do
			local function find(name)
				return model:FindFirstChild(name, true)
			end
			local irisJ = find("EyeIrisJoint" .. side)
			local pupil = find("EyePupil" .. side)
			local topJ = find("EyelidTopJoint" .. side)
			local botJ = find("EyelidBottomJoint" .. side)
			if irisJ then
				table.insert(eyes, {
					irisJ = irisJ,
					pupil = pupil,
					pupilSize = pupil and pupil.Size,
					topJ = topJ,
					botJ = botJ,
					yaw = 0,
					pitch = 0,
					drift = rng:NextNumber() * 100,
				})
			end
		end

		local m = {
			model = model,
			root = root,
			joints = joints,
			names = names,
			head = model:FindFirstChild("MonsterSkull") or model:FindFirstChild("Head"),
			rigJoints = rigJoints,
			fingerBones = fingerBones,
			thigh = thigh,
			shin = shin,
			eyes = eyes,
			eyeLight = model:FindFirstChild("EyeLight", true),
			heart = heart,
			heartSize = heart and heart.Size,
			heartLight = heart and heart:FindFirstChild("HeartLight"),
			beat = 0,
			extraEyes = extraEyes,
			stareTime = 0,
			crawlAmt = 0,
			crawlGo = 0,
			twRoll = 0,
			shudder = 0,
			holdT = 0,
			held = nil,
			cur = {},
			t = rng:NextNumber() * 10,
			life = 0,
			phase = 0,
			moveAmt = 0,
			stareAmt = 0,
			graceAmt = 0,
			breakAmt = 0,
			blindAmt = 0,
			scareAmt = 0,
			flinch = 0,
			blink = 0,
			blinkIn = rng:NextNumber(1.5, 4),
			eyeOpen = 1,
			attackT = 9,
			breakT = 9,
			breakSide = 1,
			trackYaw = 0,
			trackPitch = 0,
			tw = 0, twYaw = 0, twPitch = 0, ff = 0, jsnap = 0,
			nextTw = rng:NextNumber(0.5, 2),
			flick = 0,
			-- camera effect bookkeeping
			vis = false, visDist = 0, visAngle = 0, nextVis = 0,
		}
		monsters[model] = m

		model:GetAttributeChangedSignal("FlashCount"):Connect(function()
			if (model:GetAttribute("FlashCount") or 0) > 0 then
				m.flinch = 1
			end
		end)
		model:GetAttributeChangedSignal("AttackCount"):Connect(function()
			m.attackT = 0
		end)
		model:GetAttributeChangedSignal("BreakCount"):Connect(function()
			m.breakT = 0
			m.breakSide = -m.breakSide
		end)
	end)
end

CollectionService:GetInstanceAddedSignal(TAG):Connect(register)
for _, model in ipairs(CollectionService:GetTagged(TAG)) do
	register(model)
end

--// POSES -------------------------------------------------------
-- Joint angle conventions (radians): Waist/Spine negative X = bends forward,
-- Neck/HeadJoint positive X = tips back, Shoulder positive X = arm forward / up,
-- Shoulder Z = out to the side (R positive, L negative), Hip positive X = thigh forward.

local function legs(hip, knee, ankle, sideR, sideL)
	return {
		RHip = J(hip[1], 0, sideR or 0.06),
		LHip = J(hip[2], 0, -(sideL or 0.06)),
		RKnee = J(knee[1]),
		LKnee = J(knee[2]),
		RAnkle = J(ankle[1]),
		LAnkle = J(ankle[2]),
	}
end

local function merge(a, b)
	for k, v in pairs(b) do
		a[k] = v
	end
	return a
end

-- Hunched, swaying, head hanging to one side at a broken angle
local function idlePose(t)
	local br = math.sin(t * 1.1)
	local p = merge({
		RootJoint = J(0, 0, 0, br * 0.03),
		Waist = J(-0.32 + br * 0.03, math.sin(t * 0.37) * 0.1, math.sin(t * 0.5) * 0.06),
		Spine = J(-0.28 + br * 0.03, -math.sin(t * 0.37) * 0.06, 0.08),
		Neck = J(0.5 + math.sin(t * 0.9) * 0.04, 0, 0),
		HeadJoint = J(0.1, math.sin(t * 0.4) * 0.25, 0.55 + math.sin(t * 0.7) * 0.1),
		RShoulder = J(0.12, 0, 0.18 + br * 0.02),
		LShoulder = J(0.3 + math.sin(t * 0.6) * 0.06, 0, -0.12),
		RElbow = J(0.25),
		LElbow = J(0.5 + math.sin(t * 0.8) * 0.08),
		RWrist = J(0.2 + math.sin(t * 1.6) * 0.08, 0, 0.1),
		LWrist = J(0.35, 0, -0.15),
	}, legs({ 0.5, 0.42 }, { -1.2, -1.1 }, { 0.9, 0.82 }))
	local s = { jaw = 0.35 + math.sin(t * 0.8) * 0.08, curl = 0.35, spread = 0.25, flow = 0, whip = 0.1, eyeW = 0, track = 0.6 }
	return p, s
end

-- A lurching, too-fast sprint: body thrown forward, head dead level, claws reaching for you
local function runPose(t, ph)
	local s, c = math.sin(ph), math.cos(ph)
	local p = merge({
		RootJoint = J(0, 0, c * 0.05, math.abs(s) * 0.35),
		Waist = J(-0.62, s * 0.25, c * 0.1),
		Spine = J(-0.38, -s * 0.3, -c * 0.06),
		Neck = J(0.95),
		HeadJoint = J(math.sin(t * 19) * 0.06, math.sin(t * 13) * 0.12, 0.35 + math.sin(t * 7) * 0.12),
		RShoulder = J(1.15 + s * 0.85, 0, 0.45 + math.abs(s) * 0.3),
		LShoulder = J(1.15 - s * 0.85, 0, -0.45 - math.abs(s) * 0.3),
		RElbow = J(0.2 + math.max(0, -s) * 0.7),
		LElbow = J(0.2 + math.max(0, s) * 0.7),
		RWrist = J(-0.3, 0, 0.2),
		LWrist = J(-0.3, 0, -0.2),
	}, legs(
		{ 0.55 + s * 0.95, 0.55 - s * 0.95 },
		{ -1.25 - math.max(0, c) * 0.9, -1.25 - math.max(0, -c) * 0.9 },
		{ 0.95 + math.max(0, c) * 0.45, 0.95 + math.max(0, -c) * 0.45 }
	))
	local sc = { jaw = 0.55 + math.abs(math.sin(t * 17)) * 0.35, curl = 0.2, spread = 1.1, flow = 1, whip = 0.7, eyeW = 0.2, track = 0.45 }
	return p, sc
end

-- Frozen in a crouch, head slowly tipping sideways, jaw unhinging, claws spread
local function stancePose(t, stareTime)
	local tremor = math.sin(t * 33) * 0.012
	local tilt = math.min(1.25, stareTime * 0.45) -- the head keeps tipping the longer it stares
	local p = merge({
		RootJoint = J(0, 0, 0, -0.45),
		Waist = J(-0.35, math.sin(t * 0.5) * 0.03, 0),
		Spine = J(-0.25, 0, 0.12),
		Neck = J(0.55),
		HeadJoint = J(0.15 + math.sin(t * 31) * 0.01, 0, 0.25 + tilt),
		RShoulder = J(0.55, 0, 0.75 + tremor),
		LShoulder = J(0.55, 0, -0.75 - tremor),
		RElbow = J(0.75),
		LElbow = J(0.75),
		RWrist = J(-0.45, 0, 0.25),
		LWrist = J(-0.45, 0, -0.25),
	}, legs({ 0.85, 0.78 }, { -1.75, -1.65 }, { 1.15, 1.1 }, 0.18, 0.18))
	local s = { jaw = math.min(1.25, 0.6 + stareTime * 0.35) + math.sin(t * 40) * 0.05, curl = 0.1, spread = 1.4, flow = 0.1, whip = 0.25, eyeW = 0.5, track = 1 }
	return p, s
end

-- Hammering at the planks with both arms, whole body slamming into it
local function breakPose(t, rs, ls)
	local twist = rs - ls
	local hit = math.max(rs, ls)
	local p = merge({
		RootJoint = J(0, 0, 0, -0.2 - hit * 0.15),
		Waist = J(-0.4 - hit * 0.25, twist * -0.55, 0),
		Spine = J(-0.3 - hit * 0.15, twist * -0.35, 0),
		Neck = J(0.55),
		HeadJoint = J(0.2 + hit * 0.2, 0, 0.15),
		RShoulder = J(0.7 + rs * 2.2, 0, 0.35 - rs * 0.3),
		LShoulder = J(0.7 + ls * 2.2, 0, -0.35 + ls * 0.3),
		RElbow = J(0.9 + rs * 0.6),
		LElbow = J(0.9 + ls * 0.6),
		RWrist = J(0.3 - rs * 0.6),
		LWrist = J(0.3 - ls * 0.6),
	}, legs({ 0.75, 0.5 }, { -1.5, -1.3 }, { 1.0, 0.9 }, 0.15, 0.15))
	local s = { jaw = 0.6 + math.abs(math.sin(t * 10)) * 0.3, curl = 0.95, spread = 0.5, flow = 0.2, whip = 0.5, eyeW = 0.2, track = 0.5 }
	return p, s
end

-- Reeling from the light: claws clamped over its face, thrashing, screaming
local function blindPose(t)
	local p = merge({
		RootJoint = J(0, 0, math.sin(t * 6) * 0.08, -0.15),
		Waist = J(0.2 + math.sin(t * 9) * 0.15, math.sin(t * 7) * 0.25, math.sin(t * 5) * 0.12),
		Spine = J(0.1, math.sin(t * 11) * 0.12, 0),
		Neck = J(0.6),
		HeadJoint = J(0.5, math.sin(t * 38) * 0.4, math.sin(t * 29) * 0.25),
		RShoulder = J(1.45, 0, 0.15),
		LShoulder = J(1.45, 0, -0.15),
		RElbow = J(2.2),
		LElbow = J(2.2),
		RWrist = J(0.6),
		LWrist = J(0.6),
	}, legs({ 0.3, 0.7 }, { -0.9, -1.5 }, { 0.7, 1.0 }))
	local s = { jaw = 1.2 + math.sin(t * 25) * 0.1, curl = 0.6, spread = 1.4, flow = 0.3, whip = 1, eyeW = -0.5, track = 0 }
	return p, s
end

-- The death screen: lunging into the camera, arms wide
local function scarePose(t)
	local p = merge({
		RootJoint = J(0, 0, 0, -0.1),
		Waist = J(-0.45, 0, math.sin(t * 20) * 0.04),
		Spine = J(-0.35),
		Neck = J(0.45),
		HeadJoint = J(0.25, math.sin(t * 40) * 0.05, 0.35),
		RShoulder = J(1.2, 0, 0.8),
		LShoulder = J(1.2, 0, -0.8),
		RElbow = J(0.3),
		LElbow = J(0.3),
		RWrist = J(-0.5, 0, 0.3),
		LWrist = J(-0.5, 0, -0.3),
	}, legs({ 0.85, 0.78 }, { -1.75, -1.65 }, { 1.15, 1.1 }, 0.18, 0.18))
	local s = { jaw = 1.45, curl = 0.05, spread = 1.6, flow = 0.3, whip = 1, eyeW = 0.6, track = 1 }
	return p, s
end

-- On all fours in the tight passages: body flat, head craned up, limbs splayed like an insect.
-- `go` (0..1) is how fast it is crawling; `ph` the gait phase.
local function crawlPose(t, ph, go)
	local s, c = math.sin(ph), math.cos(ph)
	local sg, cg = s * go, c * go
	local p = merge({
		RootJoint = J(-1.25 + cg * 0.05, sg * 0.08, 0, 0.3 + math.abs(sg) * 0.15),
		Waist = J(-0.12, sg * 0.18, cg * 0.1),
		Spine = J(-0.08, -sg * 0.15, -cg * 0.06),
		Neck = J(1.25),
		HeadJoint = J(0.35 + math.sin(t * 17) * 0.05 * go, math.sin(t * 9) * 0.1, 0.3 + math.sin(t * 3) * 0.15),
		RShoulder = J(1.7 + sg * 0.55, 0, 0.65),
		LShoulder = J(1.7 - sg * 0.55, 0, -0.65),
		RElbow = J(-0.95 - math.max(0, cg) * 0.6),
		LElbow = J(-0.95 - math.max(0, -cg) * 0.6),
		RWrist = J(0.7, 0, 0.15),
		LWrist = J(0.7, 0, -0.15),
	}, legs(
		{ 1.5 - sg * 0.4, 1.5 + sg * 0.4 },
		{ -2.7 - math.max(0, -cg) * 0.3, -2.7 - math.max(0, cg) * 0.3 },
		{ 0.6, 0.6 },
		0.45,
		0.45
	))
	local sc = { jaw = 0.6 + math.abs(math.sin(t * 14)) * 0.3 * go, curl = 0.85, spread = 0.7, flow = 0.4, whip = 0.4, eyeW = 0.25, track = 0.8 }
	return p, sc
end

local function copyPose(p)
	local out = {}
	for k, v in pairs(p) do
		out[k] = { v[1], v[2], v[3], v[4] }
	end
	return out
end

--// ANIMATE -----------------------------------------------------
local function animate(m, dt)
	local model = m.model
	local vel = m.root.AssemblyLinearVelocity
	local speed = Vector3.new(vel.X, 0, vel.Z).Magnitude
	local state = model:GetAttribute("State") or "Idle"
	local scared = model:GetAttribute("Jumpscare") == true
	local crawling = model:GetAttribute("Crawl") == true

	m.t += dt
	m.life += dt
	m.attackT += dt
	m.breakT += dt
	if state == "Stare" then
		m.stareTime += dt
	else
		m.stareTime = 0
	end

	local runTarget = 0
	if state == "Chase" or state == "Grace" then
		runTarget = math.clamp(speed / 8, 0, 1)
	end
	m.moveAmt = damp(m.moveAmt, crawling and 0 or runTarget, 10, dt)
	m.crawlAmt = damp(m.crawlAmt, crawling and 1 or 0, 5, dt)
	m.crawlGo = damp(m.crawlGo, math.clamp(speed / 8, 0, 1), 8, dt)
	m.stareAmt = damp(m.stareAmt, state == "Stare" and 1 or 0, 8, dt)
	m.graceAmt = damp(m.graceAmt, state == "Grace" and 1 or 0, 4, dt)
	m.breakAmt = damp(m.breakAmt, state == "Break" and 1 or 0, 9, dt)
	m.blindAmt = damp(m.blindAmt, state == "Blinded" and 1 or 0, 12, dt)
	m.scareAmt = damp(m.scareAmt, scared and 1 or 0, 14, dt)
	m.flinch = damp(m.flinch, 0, 7, dt)
	local stride = crawling and CRAWL_STRIDE or STRIDE
	m.phase = (m.phase + speed * dt / stride * TWO_PI) % TWO_PI

	local t = m.t
	local mv, st, br, bl, js, cr = m.moveAmt, m.stareAmt, m.breakAmt, m.blindAmt, m.scareAmt, m.crawlAmt
	st = math.max(st, m.graceAmt * 0.35)

	-- swipe amounts
	local rs, ls = 0, 0
	if m.breakT < 0.3 then
		local sw = math.sin(m.breakT / 0.3 * math.pi)
		if m.breakSide == 1 then
			rs = sw
		else
			ls = sw
		end
	end
	local swing = 0
	if m.attackT < 0.4 then
		swing = math.sin(m.attackT / 0.4 * math.pi)
	end

	-- build and blend the poses
	local pIdle, sIdle = idlePose(t)
	local pRun, sRun = runPose(t, m.phase)
	local pStare, sStare = stancePose(t, m.stareTime)
	local pBreak, sBreak = breakPose(t, rs, ls)
	local pBlind, sBlind = blindPose(t)
	local pScare, sScare = scarePose(t)
	local pCrawl, sCrawl = crawlPose(t, m.phase, m.crawlGo)

	local pose = {}
	for _, name in ipairs(BASE_JOINTS) do
		local p = pIdle[name] or ZERO
		p = lerp4(p, pRun[name] or ZERO, mv)
		p = lerp4(p, pStare[name] or ZERO, st)
		p = lerp4(p, pBreak[name] or ZERO, br)
		p = lerp4(p, pCrawl[name] or ZERO, cr)
		p = lerp4(p, pBlind[name] or ZERO, bl)
		p = lerp4(p, pScare[name] or ZERO, js)
		pose[name] = p
	end
	local sc = lerpScalars(sIdle, sRun, mv)
	sc = lerpScalars(sc, sStare, st)
	sc = lerpScalars(sc, sBreak, br)
	sc = lerpScalars(sc, sCrawl, cr)
	sc = lerpScalars(sc, sBlind, bl)
	sc = lerpScalars(sc, sScare, js)

	-- flinch from the light (additive)
	local fl = m.flinch
	if fl > 0.01 then
		pose.HeadJoint[1] += 0.7 * fl
		pose.Neck[1] += 0.3 * fl
		pose.Waist[1] += 0.4 * fl
		pose.RShoulder[1] += 1.2 * fl
		pose.LShoulder[1] += 1.2 * fl
		sc.jaw += 0.4 * fl
	end

	-- attack: a lunge with both claws (additive)
	if swing > 0 then
		pose.RShoulder[1] += 2.2 * swing
		pose.LShoulder[1] += 1.6 * swing
		pose.RElbow[1] += -0.3 * swing
		pose.Waist[1] += -0.35 * swing
		pose.Waist[2] += -0.4 * swing
		pose.HeadJoint[1] += 0.3 * swing
		sc.jaw += 0.6 * swing
	end

	-- random twitches: a head snapping round at a broken angle, a full-body shudder,
	-- finger flicks, jaw snaps
	m.nextTw -= dt
	if m.nextTw <= 0 and bl < 0.3 and js < 0.3 then
		local kind = rng:NextInteger(1, 5)
		if kind <= 2 then
			m.tw = 1
			m.twYaw = (rng:NextInteger(0, 1) == 0 and -1 or 1) * rng:NextNumber(0.4, 0.9)
			m.twPitch = rng:NextNumber(-0.25, 0.3)
			m.twRoll = (rng:NextInteger(0, 1) == 0 and -1 or 1) * rng:NextNumber(0.3, 1.3)
		elseif kind == 3 then
			m.ff = 1
		elseif kind == 4 then
			m.jsnap = 1
		else
			m.shudder = 1
		end
		m.nextTw = rng:NextNumber(0.5, st > 0.5 and 1.4 or 2.8)
	end
	m.tw = damp(m.tw, 0, 3.5, dt)
	m.ff = damp(m.ff, 0, 6, dt)
	m.jsnap = damp(m.jsnap, 0, 9, dt)
	m.shudder = damp(m.shudder, 0, 4, dt)
	pose.HeadJoint[2] += m.twYaw * m.tw
	pose.HeadJoint[1] += m.twPitch * m.tw
	pose.HeadJoint[3] += m.twRoll * m.tw
	sc.jaw += 0.5 * m.jsnap
	if m.shudder > 0.02 then
		local a = m.shudder * 0.12
		for _, name in ipairs({ "Waist", "Spine", "Neck", "RShoulder", "LShoulder", "HeadJoint" }) do
			local p = pose[name]
			p[1] += rng:NextNumber(-a, a)
			p[2] += rng:NextNumber(-a, a)
			p[3] += rng:NextNumber(-a, a)
		end
	end

	-- head follows the local camera
	local cam = workspace.CurrentCamera
	local yawTarget, pitchTarget = 0, 0
	if cam and m.head and m.head.Parent then
		local toCam = cam.CFrame.Position - m.head.Position
		if toCam.Magnitude < 150 and toCam.Magnitude > 1 then
			local local3 = m.root.CFrame:VectorToObjectSpace(toCam)
			local flat = math.sqrt(local3.X * local3.X + local3.Z * local3.Z)
			yawTarget = math.clamp(math.atan2(-local3.X, -local3.Z), -1.3, 1.3)
			pitchTarget = math.clamp(math.atan2(local3.Y, flat), -0.5, 0.6)
		end
	end
	m.trackYaw = damp(m.trackYaw, yawTarget, 6, dt)
	m.trackPitch = damp(m.trackPitch, pitchTarget, 6, dt)
	local tw = sc.track
	pose.HeadJoint[2] += m.trackYaw * 0.65 * tw
	pose.Neck[2] += m.trackYaw * 0.35 * tw
	pose.HeadJoint[1] += m.trackPitch * tw

	-- jaw (negative X opens it)
	pose.Jaw = J(-sc.jaw)

	-- fingers (four long claws per hand)
	for si, side in ipairs({ "R", "L" }) do
		for i = 1, 4 do
			local wobble = math.sin(t * 1.9 + i * 1.7 + si * 2.3) * 0.12
			local flick = m.ff * ((i + si) % 2 == 0 and 0.7 or 0.25)
			local curl = sc.curl + wobble + flick
			pose[side .. "FingerJoint" .. i] = J(curl, 0, sc.spread * (i - 2.5) * 0.24)
			pose[side .. "TipJoint" .. i] = J(curl * 1.3)
		end
		-- the little arms under its ribs never stop grasping, and reach for you when it stares
		local sgn = side == "R" and 1 or -1
		local grab = math.sin(t * (6 + si) + si) * 0.35
		pose[side .. "MiniShoulder"] = J(0.35 + grab * 0.5 + st * 0.9 + mv * 0.5, 0, sgn * (0.25 + math.sin(t * 4 + si) * 0.12))
		pose[side .. "MiniElbow"] = J(0.9 + math.sin(t * 9 + si * 2) * 0.45 - st * 0.4)
	end

	-- tendrils and hair
	for i = 1, 5 do
		local w = 1 + sc.whip
		pose["TendrilJoint" .. i] = J(-(0.1 + sc.flow * 0.9) + math.sin(t * 1.3 + i) * 0.12 * w, 0, math.sin(t * 1.7 + i * 2) * 0.2 * w)
		pose["TendrilTipJoint" .. i] = J(-sc.flow * 0.4 + math.sin(t * 2.1 + i * 1.3 + 1) * 0.25 * w, 0, math.sin(t * 2.3 + i) * 0.25 * w)
	end
	for i = 1, HAIR_COUNT do
		local w = 0.6 + sc.whip
		local streamBack = (sc.flow * 0.7) + cr * 0.3
		pose["HairJoint" .. i] = J(streamBack + math.sin(t * 1.1 + i * 0.9) * 0.08 * w, 0, math.sin(t * 1.4 + i * 1.7) * 0.1 * w)
		pose["HairTipJoint" .. i] = J(streamBack * 0.5 + math.sin(t * 1.9 + i) * 0.15 * w, 0, math.sin(t * 2.2 + i * 0.6) * 0.12 * w)
	end

	-- Stop-motion: when it is standing, staring or stalking it doesn't move smoothly. It holds
	-- each pose for a fraction of a second, then snaps to the next. Running and crawling are fluid.
	local jerky = STOP_MOTION and mv < 0.4 and bl < 0.3 and js < 0.3 and (cr < 0.5 or m.crawlGo < 0.3)
	local smoothing = JOINT_SMOOTHING
	if jerky then
		m.holdT -= dt
		if m.holdT <= 0 or not m.held then
			m.held = copyPose(pose)
			m.holdT = rng:NextNumber(0.05, st > 0.5 and 0.22 or 0.14)
		end
		pose = m.held
		smoothing = 55
	else
		m.held = nil
	end

	-- smooth towards the target pose and apply it
	local a = 1 - math.exp(-smoothing * dt)
	for _, name in ipairs(m.names) do
		local joint = m.joints[name]
		local tg = pose[name]
		if tg and joint ~= nil then
			local cur = m.cur[name]
			if not cur then
				cur = { tg[1], tg[2], tg[3], tg[4] }
				m.cur[name] = cur
			end
			for i = 1, 4 do
				cur[i] += (tg[i] - cur[i]) * a
			end
			if joint then
				joint.Transform = CFrame.new(0, cur[4], 0) * CFrame.Angles(cur[1], cur[2], cur[3])
			end
		end
	end

	-- the mesh creature: its R15 joints are driven from the pose joints above
	if m.rigJoints then
		-- bent legs are shorter: drop the body so the standing foot stays on the floor
		local drop = 0
		if m.thigh > 0 and m.cur.RHip and m.cur.LHip and m.cur.RKnee and m.cur.LKnee then
			local function legHeight(h, k)
				return m.thigh * math.cos(h) + m.shin * math.cos(h + k)
			end
			local tallest = math.max(legHeight(m.cur.RHip[1], m.cur.RKnee[1]), legHeight(m.cur.LHip[1], m.cur.LKnee[1]))
			drop = math.max(0, m.thigh + m.shin - tallest) * (1 - cr)
		end
		for rigName, sources in pairs(MESH_RIG_JOINTS) do
			local c = m.rigJoints[rigName]
			if c and c.Parent then
				local rx, ry, rz, oy = 0, 0, 0, 0
				for _, src in ipairs(sources) do
					local v = m.cur[src[1]]
					if v then
						rx += v[1] * src[2]
						ry += v[2] * src[2]
						rz += v[3] * src[2]
						oy += v[4]
					end
				end
				if rigName == "Root" then
					oy -= drop + 0.6 * (1 - cr)
				elseif rigName == "RightAnkle" or rigName == "LeftAnkle" then
					-- keep the soles flat on the floor (plantigrade feet) unless it crawls
					local side = rigName == "RightAnkle" and "R" or "L"
					local h, k = m.cur[side .. "Hip"], m.cur[side .. "Knee"]
					if h and k then
						rx += ((-(h[1] + k[1]) + 0.1) - rx) * (1 - cr)
					end
				end
				c.Transform = CFrame.new(0, oy, 0) * CFrame.Angles(rx, ry, rz)
			end
		end
		-- its hair hangs with gravity whichever way its head is turned (and streams back when it runs)
		local flatRoot = CFrame.lookAt(Vector3.zero, m.root.CFrame.LookVector * Vector3.new(1, 0, 1) + Vector3.new(0, 0, 1e-4))
		for i = 1, HAIR_COUNT do
			local j = m.joints["HairJoint" .. i]
			local v = m.cur["HairJoint" .. i]
			if j and v and j.Part0 then
				local base = (j.Part0.CFrame * j.C0).Rotation
				j.Transform = base:Inverse() * flatRoot * CFrame.Angles(-v[1], 0, v[3])
			end
		end
		-- its long fingers curl and twitch
		local curl = math.clamp(sc.curl, -0.2, 1.4)
		for i, b in ipairs(m.fingerBones) do
			if b.Parent then
				local amt = (curl * 0.55 + math.sin(t * 2.3 + i) * 0.06 + m.ff * 0.3) * FINGER_CURL_SIGN
				b.Transform = CFrame.fromAxisAngle(FINGER_CURL_AXIS, amt)
			end
		end
	end

	-- the heart in its chest beats faster the more excited it is
	if m.heart and m.heart.Parent then
		local rate = 1.1 + mv * 2.2 + st * 1.4 + cr * 1.2 + bl * 2
		m.beat = (m.beat + dt * rate) % 1
		local pulse = math.exp(-((m.beat - 0.1) ^ 2) / 0.003) + 0.6 * math.exp(-((m.beat - 0.3) ^ 2) / 0.003)
		m.heart.Size = m.heartSize * (1 + 0.22 * pulse)
		if m.heartLight then
			m.heartLight.Brightness = 0.35 + 0.9 * pulse
		end
	end

	-- the extra eyes blink out of sync with each other, and all snap open when it stares
	for _, e in ipairs(m.extraEyes) do
		e.next -= dt
		if e.next <= 0 then
			e.closed = not e.closed and rng:NextNumber() < 0.5
			e.next = e.closed and rng:NextNumber(0.08, 0.2) or rng:NextNumber(0.6, 4)
		end
		local shut = e.closed and st < 0.5
		e.part.Transparency = (shut or bl > 0.5) and 1 or 0
		if e.pupil then
			e.pupil.Transparency = e.part.Transparency
		end
	end

	-- eyes: they find YOUR camera and stare at it, pupils swell as it gets scared,
	-- lids blink at odd moments, stretch wide when it stares, squeeze shut when blinded
	m.blinkIn -= dt
	if m.blinkIn <= 0 then
		m.blink = 0.16
		-- sometimes a double blink
		m.blinkIn = rng:NextNumber() < 0.25 and 0.22 or rng:NextNumber(1.8, 6)
	end
	local blinking = m.blink > 0
	if blinking then
		m.blink -= dt
	end
	local flickering = m.life < 1.2 and rng:NextNumber() > 0.6
	local closeTarget = math.clamp(bl * 1 + ((blinking or flickering) and 1 or 0), 0, 1)
	m.eyeOpen = damp(m.eyeOpen, 1 - closeTarget, blinking and 40 or 14, dt)
	local open = m.eyeOpen
	local wide = sc.eyeW -- -0.5 .. 0.5
	local lidScale = m.rigJoints and 0.6 or 1 -- the mesh creature's eyes are smaller

	local camPos = workspace.CurrentCamera and workspace.CurrentCamera.CFrame.Position
	local headCF = m.head and m.head.CFrame
	for _, e in ipairs(m.eyes) do
		-- where to look, in head space
		local yawT, pitchT = 0, 0
		if camPos and headCF then
			local d = headCF:PointToObjectSpace(camPos)
			if d.Magnitude > 0.1 then
				d = d.Unit
				if d.Z < 0.2 then -- the player is in front of its face
					yawT = -math.atan2(d.X, -d.Z)
					pitchT = math.atan2(d.Y, -d.Z)
				end
			end
		end
		local drift = e.drift + m.life
		local look = 0.35 + 0.65 * math.clamp(m.stareAmt + m.moveAmt + m.graceAmt * 0.5, 0, 1)
		yawT = math.clamp(yawT * look + math.noise(drift * 0.9, 1.1) * 0.35 * (1 - look), -0.65, 0.65)
		pitchT = math.clamp(pitchT * look + math.noise(drift * 0.9, 7.3) * 0.3 * (1 - look), -0.5, 0.5)
		-- tiny darting twitches
		yawT += math.noise(m.life * 9, e.drift) * 0.03 * (0.5 + st)
		e.yaw = damp(e.yaw, yawT, 16, dt)
		e.pitch = damp(e.pitch, pitchT, 16, dt)
		if e.irisJ.Parent then
			e.irisJ.Transform = CFrame.Angles(0, e.yaw, 0) * CFrame.Angles(e.pitch, 0, 0)
		end

		-- pupil: tiny pinpricks when calm, huge when it is staring or chasing
		if e.pupil and e.pupil.Parent then
			local dil = 0.7 + 0.9 * math.clamp(st + mv * 0.6, 0, 1) - 0.35 * bl
			e.pupil.Size = e.pupilSize * dil
		end

		-- lids
		local widen = math.clamp(wide, -0.5, 0.6)
		if e.topJ and e.topJ.Parent then
			e.topJ.Transform = CFrame.new(0, (-0.2 * (1 - open) - 0.05 * (1 - widen * 1.5) + 0.05 + widen * 0.1) * lidScale, 0)
		end
		if e.botJ and e.botJ.Parent then
			e.botJ.Transform = CFrame.new(0, (0.17 * (1 - open) - widen * 0.05) * lidScale, 0)
		end
	end
	if m.eyeLight then
		m.eyeLight.Brightness = (0.35 + 0.6 * st) * (1 - bl * 0.9) * (open > 0.5 and 1 or 0.2)
	end
end

--// CAMERA EFFECT -----------------------------------------------
local fx = Instance.new("ColorCorrectionEffect")
fx.Name = "MonsterStareFx"
fx.Enabled = false
fx.Parent = Lighting

local camAlpha = 0
local camT = 0
local lastDelta = CFrame.new()
local deltaApplied = false
local visParams = RaycastParams.new()
visParams.FilterType = Enum.RaycastFilterType.Exclude
visParams.RespectCanCollide = true

-- Strength 0..1 of the effect for one monster, or 0 if it can't be seen
local function monsterStrength(m, cam, now)
	if not (m.head and m.head.Parent) then
		return 0
	end
	local camPos = cam.CFrame.Position
	local toHead = m.head.Position - camPos
	local dist = toHead.Magnitude
	if dist > VIEW_RANGE or dist < 0.5 then
		return 0
	end

	-- visibility is re-checked ten times a second
	if now >= m.nextVis then
		m.nextVis = now + 0.1
		local angle = math.deg(math.acos(math.clamp(cam.CFrame.LookVector:Dot(toHead.Unit), -1, 1)))
		m.visAngle = angle
		m.vis = false
		if angle <= VIEW_ANGLE then
			local ignore = { m.model }
			if player.Character then
				table.insert(ignore, player.Character)
			end
			visParams.FilterDescendantsInstances = ignore
			m.vis = workspace:Raycast(camPos, toHead, visParams) == nil
		end
	end
	if not m.vis then
		return 0
	end

	local state = m.model:GetAttribute("State") or "Idle"
	local strength = STATE_STRENGTH[state] or 0.5
	if state == "Stare" then
		local target = m.model:GetAttribute("TargetUserId")
		if target ~= nil and target ~= player.UserId then
			strength *= 0.7
		end
	end
	local distFactor = math.max(0.35, 1 - (dist / VIEW_RANGE) * 0.65)
	local centreFactor = 1 - (m.visAngle / VIEW_ANGLE) * 0.5
	return strength * distFactor * centreFactor
end

local function relaxCameraFx(dt)
	camAlpha = damp(camAlpha, 0, OUT_SPEED, dt)
	if camAlpha < 0.01 then
		fx.Enabled = false
	else
		fx.Saturation = -DESATURATE * camAlpha
	end
end

-- Runs just BEFORE the camera: take off last frame's pull so it can't build up
pcall(function()
	RunService:UnbindFromRenderStep("MonsterStarePre")
end)
RunService:BindToRenderStep("MonsterStarePre", Enum.RenderPriority.Camera.Value - 2, function()
	if deltaApplied then
		deltaApplied = false
		local cam = workspace.CurrentCamera
		cam.CFrame = cam.CFrame * lastDelta:Inverse()
	end
end)

-- Runs AFTER the camera and the sprint effects
pcall(function()
	RunService:UnbindFromRenderStep("MonsterStare")
end)
RunService:BindToRenderStep("MonsterStare", Enum.RenderPriority.Camera.Value + 3, function(dt)
	dt = math.min(dt, 0.05)
	local cam = workspace.CurrentCamera
	local menuOpen = player:FindFirstChildOfClass("PlayerGui") and player.PlayerGui:FindFirstChild("SpinetinglerMenu") ~= nil
	if not CAMERA_EFFECT or menuOpen or not cam or cam.CameraType ~= Enum.CameraType.Custom then
		relaxCameraFx(dt)
		return
	end

	local now = os.clock()
	local best, bestStrength = nil, 0
	for _, m in pairs(monsters) do
		if m and m.model.Parent then
			local s = monsterStrength(m, cam, now)
			if s > bestStrength then
				best, bestStrength = m, s
			end
		end
	end

	if best and bestStrength > 0.02 then
		camAlpha = damp(camAlpha, bestStrength, IN_SPEED, dt)
		camT += dt * (1.6 + 4 * camAlpha)

		local pulse = math.sin(camT * TWO_PI) * 0.5 + 0.5
		local a = camAlpha

		-- drag the view towards its face
		local camPos = cam.CFrame.Position
		local head = best.head.Position
		local toward = CFrame.lookAt(camPos, head).Rotation
		local blended = cam.CFrame.Rotation:Lerp(toward, math.clamp(PULL * a, 0, 1))
		local delta = cam.CFrame.Rotation:Inverse() * blended

		-- creeping tremble
		local n = camT * 3.1
		delta = delta * CFrame.Angles(
			math.noise(n, 1.3) * TREMBLE * a * 2,
			math.noise(n, 5.7) * TREMBLE * a * 2,
			math.noise(n, 9.1) * TREMBLE * a * 1.5
		)

		lastDelta = delta
		deltaApplied = true
		cam.CFrame = cam.CFrame * delta

		-- zoom, with a heartbeat
		cam.FieldOfView = cam.FieldOfView * (1 - ZOOM * a * (1 + 0.08 * pulse))

		fx.Enabled = true
		fx.Saturation = -DESATURATE * a
		fx.Contrast = 0.12 * a
	else
		relaxCameraFx(dt)
	end
end)

--// MAIN LOOP ---------------------------------------------------
RunService.RenderStepped:Connect(function(dt)
	dt = math.min(dt, 0.05)
	for model, m in pairs(monsters) do
		if m then
			if model.Parent then
				animate(m, dt)
			else
				monsters[model] = nil
			end
		end
	end
end)
