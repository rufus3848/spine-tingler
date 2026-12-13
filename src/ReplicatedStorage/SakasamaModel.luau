--[[
	SPINETINGLER - The Sakasama (its body and how it moves)
	------------------------------------------------------------
	SETUP: ModuleScript in ReplicatedStorage, named SakasamaModel. Needs ReplicatedStorage >
	SakasamaRig (the skinned mesh from assets/SakasamaRedesign: one MeshPart "SakasamaBody" with
	its Bones inside). MansionClient builds one copy on every player's screen and poses it every
	frame; the server never has the body (MansionAI only moves an invisible root part,
	"SakasamaRoot", and sets attributes on it).

	THE LOOK: a drowned ghost. A tall, starved woman in a long, filthy white burial gown, grey
	skin, long grey fingers stained dark at the tips, bare feet, and a curtain of wet black hair
	down to her hips that hangs over her face. When the hair parts (staring into your hiding place,
	catching you, eating you) there is a face under it: one huge bloodshot eye with a pin-prick
	pupil (it glows faintly in the dark), the other sunk away to nothing, and a mouth that opens
	far too wide.

	THE MOVEMENT (all procedural: the bones are posed in code every frame):
	  The root frame is the surface it is on: +Y away from the floor / wall / ceiling, -Z the way it
	  is facing. Posture 1 (most of the time) it stands: a slow, stiff walk, arms hanging, the head
	  hung forward so the hair covers the face, and a sway as if it isn't quite touching the floor.
	  Posture 0 it drops onto all fours and crawls, fast and wrong, elbows and knees jutting up
	  (MansionAI uses that for the scares: on the ceiling, coming down a wall, now and then in a chase).
	  The head keeps itself upright to the world and turns to watch its target; every few seconds it
	  jerks sideways. Inspecting a hiding place, the neck stretches to put the face against the doors.
	  Every so often the whole body freezes for a split second and jumps on (STUTTER), like a
	  film missing frames.

	Sakasama.build() -> rig        a Model (anchored, no scripts) + the state the poser needs
	Sakasama.pose(rig, cf, dt, s)   poses it. s = { posture, look (Vector3?), inspect (0..1),
	                                inspectAt (Vector3?), mouth (0..1), lunge (0..1), reveal (0..1),
	                                twitch (bool), surface ("Floor"/"Wall"/"Ceiling") }
	Sakasama.face(rig) -> CFrame    its face (for the jumpscare camera)
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Sakasama = {}

--// CONFIG ------------------------------------------------------
local NECK_MAX = 5.4 -- how far (studs) the neck can stretch to look into a hiding place
local STEP_TIME = { 0.5, 0.11 } -- seconds one crawling step takes (slowest, fastest)
local STRIDE = { 1.6, 4.6 } -- how far a hand or foot may drift before it steps (slow, fast)
local WALK_STEP = 0.55 -- seconds a step takes walking upright (it never hurries on its feet)
local STUTTER = { 0.35, 1.4 } -- freezes per second: standing / crawling (0 = never)
local STUTTER_HOLD = { 0.05, 0.16 } -- how long each freeze lasts (seconds, shortest / longest)
local EYE_GLOW = 1.6 -- how brightly its open eye glows in the dark (SurfaceAppearance emissive)
--// END CONFIG --------------------------------------------------

-- where each bone's tail is at rest (model space: feet on the origin, facing -Z, its left is -X).
-- Generated from assets/SakasamaRedesign/skeleton.json into ReplicatedStorage.SakasamaTails.
local TAILS = require(ReplicatedStorage:WaitForChild("SakasamaTails"))

-- which way each bone's "up" points at rest (for the twist): the spine and head face forward,
-- elbows point back, knees forward, the soles down, the hair forward
local REST_UP = {}
local FWD, BACK, UP = Vector3.new(0, 0, -1), Vector3.new(0, 0, 1), Vector3.new(0, 1, 0)
for name in pairs(TAILS) do
	if name:match("^UpperArm") or name:match("^Forearm") or name:match("^Hand") then
		REST_UP[name] = BACK
	elseif name:match("^Foot") then
		REST_UP[name] = UP
	else
		REST_UP[name] = FWD
	end
end

-- a rotation frame from an "along" direction and an "up" hint (the same rule at rest and posed)
local function frame(a, u)
	a = a.Unit
	u = u - a * a:Dot(u)
	if u.Magnitude < 1e-4 then
		u = math.abs(a.Y) < 0.9 and Vector3.yAxis or Vector3.zAxis
		u = u - a * a:Dot(u)
	end
	u = u.Unit
	return CFrame.fromMatrix(Vector3.zero, a:Cross(u), a, u)
end

local function lerp(a, b, t)
	return a + (b - a) * t
end
local function approach(cur, want, rate, dt)
	return cur + (want - cur) * (1 - math.exp(-rate * dt))
end

-- two-bone IK: from root toward target, bending toward `hint`; returns the joint, the end and the bend direction
local function ik(root, target, a, b, hint)
	local d = target - root
	local dist = math.clamp(d.Magnitude, math.abs(a - b) + 0.05, a + b - 0.02)
	local dir = d.Magnitude > 1e-4 and d.Unit or Vector3.yAxis
	local cosA = math.clamp((a * a + dist * dist - b * b) / (2 * a * dist), -1, 1)
	local sinA = math.sqrt(1 - cosA * cosA)
	local perp = hint - dir * hint:Dot(dir)
	perp = perp.Magnitude > 1e-4 and perp.Unit or Vector3.yAxis
	return root + dir * a * cosA + perp * a * sinA, root + dir * dist, perp
end

local FINGERS = { "Index", "Middle", "Ring", "Pinky" }

function Sakasama.build()
	local template = ReplicatedStorage:FindFirstChild("SakasamaRig")
	assert(template, "SakasamaModel: ReplicatedStorage.SakasamaRig is missing")
	local m = template:Clone()
	m.Name = "Sakasama"
	local body = m:FindFirstChild("SakasamaBody", true)
	assert(body and body:IsA("MeshPart"), "SakasamaModel: SakasamaRig has no SakasamaBody MeshPart")
	for _, d in ipairs(m:GetDescendants()) do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
		end
	end
	local sa = body:FindFirstChildOfClass("SurfaceAppearance")
	if sa then
		pcall(function()
			sa.EmissiveStrength = EYE_GLOW
		end)
	end

	-- the bones and where each one sits at rest, relative to the feet
	local bones = {}
	for _, d in ipairs(body:GetDescendants()) do
		if d:IsA("Bone") then
			bones[d.Name] = d
			d.Transform = CFrame.identity
		end
	end
	local rootBone = bones.Root
	assert(rootBone, "SakasamaModel: no Root bone")
	-- (model space = the Root bone's spot, turned to the world axes: the rig is imported facing -Z)
	local origin = CFrame.new(rootBone.WorldPosition)
	local rest = {}
	for name, b in pairs(bones) do
		local w = origin:ToObjectSpace(b.WorldCFrame)
		local tail = TAILS[name] or (w.Position + Vector3.yAxis * 0.2)
		rest[name] = {
			cf = w,
			rot = w.Rotation,
			len = (tail - w.Position).Magnitude,
			frame = frame(tail - w.Position, REST_UP[name] or FWD),
		}
	end
	local function len(a, b)
		return (bones[b].WorldPosition - bones[a].WorldPosition).Magnitude
	end
	local dims = {
		armUpper = len("UpperArmL", "ForearmL"),
		armFore = len("ForearmL", "HandL"),
		legUpper = len("ThighL", "ShinL"),
		legLower = len("ShinL", "FootL"),
		hipX = math.abs(rest.ThighL.cf.Position.X),
		hipH = rest.ThighL.cf.Position.Y,
		shoulderX = math.abs(rest.UpperArmL.cf.Position.X),
		ankleH = rest.FootL.cf.Position.Y,
		headLen = rest.Head.len,
	}
	return {
		model = m,
		body = body,
		bones = bones,
		rest = rest,
		bodyOffset = origin:ToObjectSpace(body.CFrame),
		dims = dims,
		W = {}, -- this frame's world CFrame of every bone
		Q = {}, -- this frame's world rotation of every bone relative to its rest frame
		feet = {}, -- where each hand/foot is planted (world), and its step in progress
		hair = {}, -- each hair chain's direction (it lags behind the head)
		t = 0,
		lastCF = nil,
		vel = Vector3.zero,
		posture = 1,
		inspect = 0,
		mouth = 0,
		lunge = 0,
		reveal = 0,
		twitchAt = 0,
		twitchRoll = 0,
		twitchYaw = 0,
		gait = 0,
		holdUntil = 0,
		headCF = CFrame.identity,
	}
end

-- poses one bone: at `pos` (or where its parent puts it), its rest "along" turned to `along`,
-- its rest "up" turned toward `up`
local function aim(rig, name, along, up, pos)
	local b = rig.bones[name]
	if not b then
		return
	end
	local parentW = rig.W[b.Parent.Name] or rig.partCF
	local base = parentW * b.CFrame
	local r = rig.rest[name]
	local Q = frame(along, up) * r.frame:Inverse()
	rig.Q[name] = Q
	local want = CFrame.new(pos or base.Position) * (Q * r.rot)
	b.Transform = base:Inverse() * want
	rig.W[name] = want
end

-- poses one bone by turning it about a world axis from its parent's pose (fingers, jaw)
local function bend(rig, name, axis, angle)
	local b = rig.bones[name]
	if not b then
		return
	end
	local parentW = rig.W[b.Parent.Name] or rig.partCF
	local base = parentW * b.CFrame
	local want = CFrame.new(base.Position) * CFrame.fromAxisAngle(axis, angle) * base.Rotation
	b.Transform = base:Inverse() * want
	rig.W[name] = want
	rig.Q[name] = rig.Q[b.Parent.Name]
end

-- the rest spot (in the root frame) of each limb: crawling vs standing
local REST_SPOT = {
	arm = { crawl = Vector3.new(2.7, 0, -3.9), stand = Vector3.new(1.1, 0, -0.6) },
	leg = { crawl = Vector3.new(0.55, 0, 5.6), stand = Vector3.new(0.45, 0, 0.1) },
}

function Sakasama.pose(rig, cf, dt, s)
	dt = math.min(dt, 0.1)
	rig.t += dt
	local t = rig.t
	local D = rig.dims

	-- the body follows the root every frame; the pose may hold still for a moment (the stutter)
	rig.partCF = cf * rig.bodyOffset
	rig.body.CFrame = rig.partCF
	rig.W.Root = rig.partCF * rig.bones.Root.CFrame

	-- how fast the body is going (for the gait)
	if rig.lastCF then
		local v = (cf.Position - rig.lastCF.Position) / math.max(dt, 1e-3)
		rig.vel = rig.vel:Lerp(v, math.min(1, dt * 8))
	end
	rig.lastCF = cf
	local speed = rig.vel.Magnitude
	local fast = math.clamp(speed / 24, 0, 1)

	rig.posture = approach(rig.posture, s.posture or 1, 3.5, dt)
	rig.inspect = approach(rig.inspect, s.inspect or 0, (s.inspect or 0) > rig.inspect and 1.2 or 3, dt)
	rig.mouth = approach(rig.mouth, s.mouth or 0, 9, dt)
	rig.lunge = approach(rig.lunge, s.lunge or 0, 10, dt)
	rig.reveal = approach(rig.reveal, math.max(s.reveal or 0, rig.mouth, rig.lunge), 4, dt)
	local p = rig.posture

	-- the stutter: now and then the pose freezes for a split second (never while it inspects)
	if t < rig.holdUntil then
		return
	end
	local rate = lerp(STUTTER[2], STUTTER[1], p) * (0.4 + fast)
	if rig.inspect < 0.05 and math.random() < rate * dt then
		rig.holdUntil = t + lerp(STUTTER_HOLD[1], STUTTER_HOLD[2], math.random())
	end

	local up, fwd, right = cf.UpVector, cf.LookVector, cf.RightVector
	local function at(x, y, z)
		return cf.Position + right * x + up * y - fwd * z
	end

	-- breathing, and a slow sway (standing, it drifts as if it isn't quite touching the floor)
	local breathe = math.sin(t * 1.6) * 0.06
	local sway = math.sin(t * 0.7) * 0.15
	local drift = math.sin(t * 0.9) * 0.12 * p

	-- the body: crawling it lies low along the surface; standing it is upright, the shoulders hunched
	local pelvisC = at(sway * 0.3, 1.5 + breathe, 1.9)
	local pelvisS = at(drift, D.hipH + 0.05 + breathe * 0.5, 0.05)
	local chestC = at(-sway * 0.2, 2.1 + breathe * 1.5, -1.5)
	local chestS = at(drift * 1.4, D.hipH + 2.05 + breathe, -0.5)
	local pelvis = pelvisC:Lerp(pelvisS, p)
	local chest = chestC:Lerp(chestS, p)
	local spineDir = (chest - pelvis).Unit
	local bodyFront = (-up):Lerp(fwd, p)
	if bodyFront.Magnitude < 0.1 then
		bodyFront = fwd
	end
	bodyFront = bodyFront.Unit
	local chestRight = spineDir:Cross(-bodyFront)
	chestRight = chestRight.Magnitude > 0.1 and chestRight.Unit or right
	-- (a slight S-curve: the waist hangs back, the shoulders roll forward)
	local mid = pelvis:Lerp(chest, 0.5) - bodyFront * 0.12
	aim(rig, "Pelvis", mid - pelvis, bodyFront, pelvis)
	aim(rig, "Spine", chest - mid, bodyFront, mid)
	local neckBase = chest + spineDir * 0.85 + bodyFront * 0.12
	aim(rig, "Chest", neckBase - chest, bodyFront, chest)

	-- the head: watch the target (upright to the world), hung forward when it isn't looking at anything
	local lookDir
	local watching = typeof(s.look) == "Vector3" and (s.look - neckBase).Magnitude > 0.5
	if watching then
		lookDir = (s.look - neckBase).Unit
	else
		lookDir = (fwd * (1 - p) + (fwd - Vector3.yAxis * 0.9) * p).Unit
	end
	if s.twitch ~= false and t > rig.twitchAt then
		rig.twitchAt = t + 1.5 + math.random() * 4
		rig.twitchRoll = (math.random() < 0.5 and -1 or 1) * math.rad(25 + math.random() * 50)
		rig.twitchYaw = (math.random() - 0.5) * 0.8
	end
	rig.twitchRoll = approach(rig.twitchRoll, 0, 1.2, dt)
	rig.twitchYaw = approach(rig.twitchYaw, 0, 2.5, dt)
	local reach = 0.75 + rig.inspect * NECK_MAX + rig.lunge * 2.2
	local headBase = neckBase + (lookDir * 0.35 + Vector3.yAxis * 0.9 * p + bodyFront * 0.2 * (1 - p)).Unit * reach
	if typeof(s.inspectAt) == "Vector3" and rig.inspect > 0.02 then
		-- the face slides right up to the doors' seam
		local want = s.inspectAt - lookDir * 0.4 - Vector3.yAxis * 0.5
		local max = (want - neckBase).Magnitude
		local inspectPos = neckBase + (want - neckBase).Unit * math.min(max, reach)
		headBase = headBase:Lerp(inspectPos, math.min(1, rig.inspect * 1.5))
		lookDir = (s.inspectAt - headBase).Magnitude > 0.1 and (s.inspectAt - headBase).Unit or lookDir
	end
	local worldUp = Vector3.yAxis
	if math.abs(lookDir:Dot(worldUp)) > 0.95 then
		worldUp = fwd
	end
	-- the head lolls to one side as it walks, and tips right over when it looks into a hiding place
	local roll = rig.twitchRoll + math.rad(16) * p + rig.inspect * math.rad(70) * math.sin(math.min(1, rig.inspect) * math.pi / 2)
	local headRot = CFrame.lookAt(Vector3.zero, lookDir, worldUp) * CFrame.Angles(0, rig.twitchYaw, roll)
	-- (the head bone sits at the base of the skull; its face looks along lookDir)
	local headUp = headRot.UpVector
	local neckMid = neckBase:Lerp(headBase, 0.5) + bodyFront * 0.15 * (1 - rig.inspect)
	aim(rig, "Neck1", neckMid - neckBase, bodyFront, neckBase)
	aim(rig, "Neck2", headBase - neckMid, headRot.LookVector, neckMid)
	aim(rig, "Head", headUp, headRot.LookVector, headBase)
	rig.headCF = CFrame.new(headBase + headUp * D.headLen * 0.5 + headRot.LookVector * 0.3) * headRot
	local o = math.max(rig.mouth, rig.lunge * 0.85)
	bend(rig, "Jaw", headRot.RightVector, -o * 0.75)

	-- hair: hanging toward the ground and trailing as it moves. The front curtain covers the face,
	-- until it parts (`reveal`): then it swings out to the sides
	local rv = rig.reveal
	local look = headRot.LookVector
	local headRight = headRot.RightVector
	local down = -Vector3.yAxis
	for _, chain in ipairs({ "HairFL", "HairFR", "HairBL", "HairBC", "HairBR" }) do
		local front = chain:sub(5, 5) == "F"
		local sideSign = chain:sub(6, 6) == "L" and -1 or (chain:sub(6, 6) == "R" and 1 or 0) -- (its left is -X)
		local st = rig.hair[chain]
		if not st then
			st = {}
			rig.hair[chain] = st
		end
		for i = 1, 3 do
			local want
			if front then
				if i == 1 then
					-- over the brow and down past the face
					want = -headUp * 0.55 + down * 0.45 + look * 0.22 * (1 - rv) + headRight * sideSign * rv * 1.1
				else
					want = down + look * 0.12 * (1 - rv) + headRight * sideSign * rv * (i == 2 and 0.45 or 0.15)
				end
			else
				if i == 1 then
					want = -headUp * 0.5 + down * 0.5 - look * 0.45 + headRight * sideSign * 0.15
				else
					want = down - look * 0.18 + headRight * sideSign * 0.05
				end
			end
			want = (want - rig.vel * 0.02 * i).Unit
			st[i] = st[i] and st[i]:Lerp(want, math.min(1, dt * (9 - i * 2))) or want
			local d = st[i]
			-- (a slow sway, as if it were under water)
			d = (d + Vector3.new(math.sin(t * 1.3 + i + sideSign), 0, math.cos(t * 1.1 + i)) * 0.06 * i).Unit
			aim(rig, chain .. i, d, look)
		end
	end

	-- hands and feet: planted on the surface, stepping when they've drifted too far
	local stepTime = p > 0.5 and WALK_STEP or lerp(STEP_TIME[1], STEP_TIME[2], fast)
	local stride = p > 0.5 and lerp(1.2, 3.2, fast) or lerp(STRIDE[1], STRIDE[2], fast)
	rig.gait += dt
	local function limb(key, restAt, pairIndex)
		local f = rig.feet[key]
		local lead = rig.vel * stepTime * 1.1
		local home = restAt + lead
		if not f then
			f = { at = home, from = home, to = home, t = 1 }
			rig.feet[key] = f
		end
		local off = (f.at - cf.Position)
		if math.abs(off:Dot(up)) > 3 or off.Magnitude > 14 then
			f.at, f.from, f.to, f.t = home, home, home, 1
		end
		if f.t >= 1 then
			local drift2 = (f.at - home).Magnitude
			local myTurn = (math.floor(rig.gait / stepTime) % 2) == pairIndex
			if (drift2 > stride or (drift2 > 0.4 and speed < 0.5)) and (myTurn or drift2 > stride * 2) then
				f.from, f.to, f.t = f.at, home, 0
			end
		end
		if f.t < 1 then
			f.t = math.min(1, f.t + dt / stepTime)
			local e = f.t * f.t * (3 - 2 * f.t)
			-- (upright it barely lifts its feet: a shuffle)
			f.at = f.from:Lerp(f.to, e) + up * math.sin(f.t * math.pi) * lerp(0.7 + fast * 0.8, 0.3, p)
		end
		return f.at
	end

	for i, side in ipairs({ "L", "R" }) do
		local sx = side == "L" and -1 or 1 -- (its left is -X in the root frame)
		local shoulder = chest + chestRight * sx * D.shoulderX + spineDir * 0.6 - bodyFront * 0.05
		local restSpot = REST_SPOT.arm.crawl:Lerp(REST_SPOT.arm.stand, p)
		local target
		if p > 0.6 then
			-- standing: the arms hang limp at its sides, swinging a little
			target = shoulder - Vector3.yAxis * (D.armUpper + D.armFore - 0.35) + fwd * 0.35 + right * sx * 0.3
				+ Vector3.new(math.sin(t * 1.1 + i) * 0.15, 0, math.cos(t * 0.9 + i) * 0.15)
			-- (in a chase it reaches for you)
			if rig.lunge > 0.05 or fast > 0.5 then
				target = target:Lerp(shoulder + fwd * (D.armUpper + D.armFore - 0.5) + Vector3.yAxis * 0.4, math.max(rig.lunge, fast - 0.4))
			end
			rig.feet["a" .. i] = nil
		else
			target = limb("a" .. i, at(restSpot.X * sx, 0.15, restSpot.Z), i % 2)
		end
		if typeof(s.inspectAt) == "Vector3" and rig.inspect > 0.3 then
			-- its fingers curl round the edge of the door
			target = target:Lerp(s.inspectAt + right * sx * 1.4 - Vector3.yAxis * 0.6, math.min(1, (rig.inspect - 0.3) * 1.5))
		end
		local hint = (up * 1.2 + right * sx * 0.9 + fwd * 0.3).Unit
		if p > 0.6 then
			hint = (-fwd + right * sx * 0.4).Unit
		end
		local elbow, wrist, bendDir = ik(shoulder, target, D.armUpper, D.armFore, hint)
		aim(rig, "UpperArm" .. side, elbow - shoulder, bendDir, shoulder)
		aim(rig, "Forearm" .. side, wrist - elbow, bendDir)
		-- the hand carries on along the forearm, drooping at the wrist
		local foreDir = (wrist - elbow).Unit
		local handDir = (foreDir + (p > 0.6 and down * 0.2 or up * -0.35)).Unit
		aim(rig, "Hand" .. side, handDir, bendDir)
		-- the fingers: half curled, twitching; curled hard round the door or when it grabs
		local Q = rig.Q["Hand" .. side]
		local restAlong = (TAILS["Hand" .. side] - rig.rest["Hand" .. side].cf.Position).Unit
		local palm = Vector3.new(-sx, 0, 0) -- (at rest the palm faces the leg)
		local curlAxis = Q and Q * restAlong:Cross(palm).Unit or right
		local grip = math.max(rig.lunge * 0.8, rig.inspect > 0.6 and 0.9 or 0)
		for f, fname in ipairs(FINGERS) do
			local curl = 0.25 + math.sin(t * 3 + f * 1.7) * 0.1 + grip
			bend(rig, fname .. "1" .. side, curlAxis, curl)
			bend(rig, fname .. "2" .. side, curlAxis, curl * 1.3)
		end
		bend(rig, "Thumb" .. side, curlAxis, 0.15 + grip * 0.5)
	end

	for i, side in ipairs({ "L", "R" }) do
		local sx = side == "L" and -1 or 1
		local hip = pelvis + chestRight * sx * D.hipX - spineDir * 0.2
		local restSpot = REST_SPOT.leg.crawl:Lerp(REST_SPOT.leg.stand, p)
		local target
		if p > 0.5 then
			target = limb("l" .. i, at(restSpot.X * sx, D.ankleH, restSpot.Z), (i + 1) % 2)
		else
			-- crawling, the legs don't walk: they drag behind it, the gown over them, twitching
			rig.feet["l" .. i] = nil
			target = at(restSpot.X * sx + math.sin(t * 2.3 + i * 2) * 0.15, 0.25, restSpot.Z + math.sin(t * 1.7 + i) * 0.25)
			target = target:Lerp(at(restSpot.X * sx, D.ankleH, restSpot.Z * 0.15), p * 2)
		end
		local hint = (-up * 1.0 - fwd * 0.4 + right * sx * 0.2).Unit
		if p > 0.5 then
			hint = (fwd + right * sx * 0.1).Unit -- (standing: the knees bend forward)
		end
		local knee, ankle, bendDir = ik(hip, target, D.legUpper, D.legLower, hint)
		aim(rig, "Thigh" .. side, knee - hip, bendDir, hip)
		aim(rig, "Shin" .. side, ankle - knee, bendDir)
		-- the foot lies along the surface, toes forward (dragged behind when crawling)
		local footDir = (fwd * p - fwd * (1 - p) * 0.6 - up * 0.25)
		footDir = footDir.Magnitude > 0.1 and footDir.Unit or fwd
		aim(rig, "Foot" .. side, footDir, up)
	end
end

-- where its face is right now (for the jumpscare camera): looking out of the face
function Sakasama.face(rig)
	return rig.headCF
end

return Sakasama
