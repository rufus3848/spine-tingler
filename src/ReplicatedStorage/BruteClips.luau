--[[
	SPINETINGLER - The redesigned Brute's animation clips (client)
	------------------------------------------------------------
	The redesigned Brute (ServerStorage.BruteRig with the ClipRig attribute) is animated with
	clips authored in Blender for its own skeleton (assets/BruteRedesign: BruteRedesign_Animated.blend,
	source/anim_clips.py). They are exported to ReplicatedStorage.BruteClipData as joint data.
	BruteAnimation calls BruteClips.update every frame for that brute instead of its old
	procedural poses (which were made for the old skeleton and twist this one's limbs).

	What plays when (from the model's Action and the amounts BruteAnimation already tracks):
	- Idle / Grace / Step / Chase: Idle, Walk and Run, by how fast it moves. The walk and run
	  cycles advance by the DISTANCE its body moves on your screen (one cycle = the clip's
	  stride), so its planted feet stay put on the ground: no sliding at any speed, and when
	  something blocks it the legs stop too.
	- Stare, Break (braced, plus a swipe per plank: BreakCount), Blinded, Emerge, Despawn,
	  Crawl (cycle also by distance), the death-screen face (Jumpscare, ScarePunch 1/2).
	- One-shots on top of the legs: Attack1-3 (AttackKind, AttackCount), Flinch (FlashCount).
	- Layered on everything: its head follows your camera, and now and then (standing or
	  staring only) it cocks its head over at a broken angle, eased in, held, eased out.
	- Frames are joined with Catmull-Rom curves (no corners at the keys), so even the
	  8-key run cycle moves fluidly. BruteClips.puppet / posePuppet pose the death
	  screen's local copy of the brute (HorrorDeathScreen).
]]

local Data = require(script.Parent:WaitForChild("BruteClipData"))

local BruteClips = {}

--// CONFIG ------------------------------------------------------
local RUN_ABOVE = 13 -- studs/s: faster than this it breaks into the run...
local WALK_BELOW = 10 -- ...and slower than this it drops back to the walk
local GAIT_SWITCH = 8 -- how quickly it switches between walk and run (higher = quicker)
local MOVE_FULL = 3 -- studs/s: at this speed the walk has fully replaced the idle
local HEAD_TRACK = 0.7 -- how much its head turns to follow you (0 = not at all)
local STOP_MOTION = false -- true = standing / staring it snaps between held poses (read as janky, so off)
local SPEED_RESPONSE = 20 -- how quickly the gait follows its real speed (higher = no lag into the run)
-- The attack / swipe / flinch clips jump up to ~1.8 rad between two keys 50 ms apart, which
-- read as the arm glitching. No joint may turn faster than this (rad/s); the strike still
-- lands on time, just as a whip instead of a teleport. (The death-screen puppet is uncapped.)
local MAX_JOINT_SPEED = 20
local STARE_JAW_GROWTH = 0.12 -- radians per second its jaw keeps stretching while it stares (max 0.45)
--// END CONFIG --------------------------------------------------

-- Where the clips expect its root part: its centre 6.367 studs above the soles standing, 3 lower
-- crawling (fixed by the Blender skeleton). BruteAI keeps the old brute's taller root (the rig's
-- RootToSole / CrawlHipHeight) so it moves, collides and crawls exactly as before; the body is
-- shifted down by the difference so the feet still meet the floor.
local CLIP_ROOT_HEIGHT = 6.367
local CLIP_CRAWL_DROP = 3.0

local rng = Random.new()
local NJ = #Data.joints
local ROOT_AT = NJ * 3 + 1 -- index of the Root offset in a frame
local JAW_AT = ROOT_AT + 3
local FINGER_AT = JAW_AT + 1
local IS_LEG = {}
for _, n in ipairs({ "Root", "LeftHip", "LeftKnee", "LeftAnkle", "RightHip", "RightKnee", "RightAnkle" }) do
	IS_LEG[n] = true
end

local function damp(current, target, rate, dt)
	return current + (target - current) * (1 - math.exp(-rate * dt))
end

-- unpack one frame (2 characters per value, 12 bits over the value's range) into
-- { CFrame per joint, jaw, fingers }
local B64 = {}
for i, ch in ipairs(string.split("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/", "")) do
	B64[string.byte(ch)] = i - 1
end
local function value(s, i, range)
	local q = B64[string.byte(s, 2 * i - 1)] * 64 + B64[string.byte(s, 2 * i)]
	return (q / 4095 * 2 - 1) * range
end
local R = Data.ranges
local function decode(s)
	local cf = table.create(NJ)
	local q = table.create(NJ)
	local rp = Vector3.new(value(s, ROOT_AT, R.root), value(s, ROOT_AT + 1, R.root), value(s, ROOT_AT + 2, R.root))
	for i = 1, NJ do
		local x, y, z = value(s, 3 * i - 2, R.quat), value(s, 3 * i - 1, R.quat), value(s, 3 * i, R.quat)
		local w = math.sqrt(math.max(0, 1 - x * x - y * y - z * z))
		q[i] = { x, y, z, w }
		if i == 1 then
			cf[i] = CFrame.new(rp.X, rp.Y, rp.Z, x, y, z, w)
		else
			cf[i] = CFrame.new(0, 0, 0, x, y, z, w)
		end
	end
	local fingers = table.create(#Data.fingers)
	for i = 1, #Data.fingers do
		fingers[i] = value(s, FINGER_AT + i - 1, R.finger)
	end
	return { cf = cf, q = q, rp = rp, jaw = value(s, JAW_AT, R.jaw), fingers = fingers }
end

-- decode every frame once (shared by every brute)
local CLIPS = {}
for name, c in pairs(Data.clips) do
	local frames = table.create(#c.frames)
	for i, fr in ipairs(c.frames) do
		frames[i] = decode(fr)
	end
	CLIPS[name] = { len = c.len, loop = c.loop, stride = c.stride, fps = c.fps, frames = frames }
end

local function blend(a, b, k, upperOnly)
	if k <= 0.001 then
		return a
	end
	local cf = table.create(NJ)
	for i = 1, NJ do
		if upperOnly and IS_LEG[Data.joints[i]] then
			cf[i] = a.cf[i]
		else
			cf[i] = a.cf[i]:Lerp(b.cf[i], k)
		end
	end
	local fingers = table.create(#a.fingers)
	for i, v in ipairs(a.fingers) do
		fingers[i] = v + (b.fingers[i] - v) * k
	end
	return { cf = cf, jaw = a.jaw + (b.jaw - a.jaw) * k, fingers = fingers }
end

-- Catmull-Rom through four keys: the curve passes through every key with no corner at it.
-- (Straight lines between keys made every joint change speed abruptly at each key, which is
-- what read as robotic and janky, worst in the 8-key run cycle.)
local function cr(a, b, c, d, k)
	return 0.5 * (2 * b + (c - a) * k + (2 * a - 5 * b + 4 * c - d) * k * k + (3 * b - a - 3 * c + d) * k * k * k)
end

-- the pose of a clip at a time (seconds); loops wrap, one-shots hold their last frame
local function sample(name, t)
	local c = CLIPS[name]
	local frames = c.frames
	local n = #frames
	if n == 1 then
		return frames[1]
	end
	local f = t * c.fps
	if c.loop then
		f = f % n
	else
		f = math.clamp(f, 0, n - 1)
	end
	local i = math.floor(f)
	local k = f - i
	local function at(j)
		if c.loop then
			return frames[j % n + 1]
		end
		return frames[math.clamp(j, 0, n - 1) + 1]
	end
	local A, B, C, D = at(i - 1), at(i), at(i + 1), at(i + 2)
	local cf = table.create(NJ)
	for j = 1, NJ do
		local qa, qb, qc, qd = A.q[j], B.q[j], C.q[j], D.q[j]
		-- keep the neighbours in the same hemisphere so the curve takes the short way round
		local sa = (qa[1] * qb[1] + qa[2] * qb[2] + qa[3] * qb[3] + qa[4] * qb[4]) < 0 and -1 or 1
		local sc = (qc[1] * qb[1] + qc[2] * qb[2] + qc[3] * qb[3] + qc[4] * qb[4]) < 0 and -1 or 1
		local sd = (qd[1] * qc[1] + qd[2] * qc[2] + qd[3] * qc[3] + qd[4] * qc[4]) < 0 and -sc or sc
		local x = cr(qa[1] * sa, qb[1], qc[1] * sc, qd[1] * sd, k)
		local y = cr(qa[2] * sa, qb[2], qc[2] * sc, qd[2] * sd, k)
		local z = cr(qa[3] * sa, qb[3], qc[3] * sc, qd[3] * sd, k)
		local w = cr(qa[4] * sa, qb[4], qc[4] * sc, qd[4] * sd, k)
		local len = math.sqrt(x * x + y * y + z * z + w * w)
		if len < 1e-6 then
			cf[j] = B.cf[j]
		else
			x, y, z, w = x / len, y / len, z / len, w / len
			if j == 1 then
				cf[j] = CFrame.new(
					cr(A.rp.X, B.rp.X, C.rp.X, D.rp.X, k),
					cr(A.rp.Y, B.rp.Y, C.rp.Y, D.rp.Y, k),
					cr(A.rp.Z, B.rp.Z, C.rp.Z, D.rp.Z, k),
					x, y, z, w
				)
			else
				cf[j] = CFrame.new(0, 0, 0, x, y, z, w)
			end
		end
	end
	local fingers = table.create(#B.fingers)
	for j = 1, #B.fingers do
		fingers[j] = cr(A.fingers[j], B.fingers[j], C.fingers[j], D.fingers[j], k)
	end
	return { cf = cf, jaw = cr(A.jaw, B.jaw, C.jaw, D.jaw, k), fingers = fingers }
end
BruteClips.sample = sample

-- weight of a one-shot that started `t` seconds ago: quick in, held, eased out at the end
local function shotWeight(t, len, fadeIn, fadeOut)
	if t < 0 or t > len then
		return 0
	end
	local w = math.min(1, t / fadeIn)
	if t > len - fadeOut then
		w = math.min(w, (len - t) / fadeOut)
	end
	return w
end

-- Puts a pose on the joints: AnimationConstraints, then the jaw and finger bones.
-- neck goes in front of the clip's neck rotation (head tracking, twitches).
local function apply(c, pose, rootShift, neck, jawExtra, dt)
	for i, joint in ipairs(c.joints) do
		if joint and joint.Parent then
			local cf = pose.cf[i]
			if i == 1 then -- Root: down to where the clips expect it
				cf = CFrame.new(0, rootShift, 0) * cf
			elseif i == 3 then -- Neck
				cf = neck * cf
			end
			-- speed cap (only for brutes bound with c.last: see MAX_JOINT_SPEED)
			local last = c.last and c.last[i]
			if last and dt then
				local _, a = (last:Inverse() * cf):ToAxisAngle()
				a = math.abs(a)
				a = math.min(a, math.pi * 2 - a)
				local maxStep = MAX_JOINT_SPEED * dt
				if a > maxStep then
					cf = last:Lerp(cf, maxStep / a)
				end
			end
			if c.last then
				c.last[i] = cf
			end
			joint.Transform = cf
		end
	end
	if c.jaw and c.jaw.Parent then
		c.jaw.Transform = CFrame.fromAxisAngle(c.jawAxis, pose.jaw + jawExtra)
	end
	for i, segs in ipairs(c.fingerBones) do
		local a = pose.fingers[i]
		for _, s in ipairs(segs) do
			if s.bone.Parent then
				s.bone.Transform = CFrame.fromAxisAngle(s.axis, a * s.w)
			end
		end
	end
end

-- Bind the clips to one brute model (BruteAnimation's per-brute table `m`, with rigJoints found)
local function rayParams(model)
	local p = RaycastParams.new()
	p.FilterType = Enum.RaycastFilterType.Exclude
	p.FilterDescendantsInstances = { model }
	p.IgnoreWater = true
	return p
end

function BruteClips.bind(m)
	local model = m.model
	local joints = {}
	for i, name in ipairs(Data.joints) do
		joints[i] = m.rigJoints[name]
	end
	local fingerBones = {}
	for i, key in ipairs(Data.fingers) do
		fingerBones[i] = {}
		for seg = 1, 3 do
			local b = model:FindFirstChild(key .. seg, true)
			local ax = Data.fingerAxes[key .. seg]
			if b and ax then
				table.insert(fingerBones[i], { bone = b, axis = Vector3.new(ax[1], ax[2], ax[3]), w = ax[4] })
			end
		end
	end
	local jaw = model:FindFirstChild("Jaw", true)
	return {
		joints = joints,
		fingerBones = fingerBones,
		jaw = jaw and jaw:IsA("Bone") and jaw or nil,
		jawAxis = Vector3.new(Data.jawAxis[1], Data.jawAxis[2], Data.jawAxis[3]),
		locoPhase = 0,
		crawlPhase = 0,
		moveSpeed = 0,
		running = false,
		runW = 0,
		lastPos = nil,
		crawlW = 0,
		-- how high BruteAI holds its root part standing, and how much lower crawling (from the rig)
		standH = m.model:GetAttribute("RootToSole") or 6.4,
		crawlDrop = (m.model:GetAttribute("RootToSole") or 6.4) - (m.model:GetAttribute("CrawlHipHeight") or 1.5) - m.root.Size.Y / 2,
		rayParams = rayParams(m.model),
		despawnAmt = 0,
		flinchT = 9,
		lastFlinch = 0,
		holdT = 0,
		heldT = 0,
		snap = 0,
		snapHold = 0,
		snapCF = CFrame.identity,
		nextSnap = rng:NextNumber(2, 4),
		yaw = 0,
		pitch = 0,
		punchW = 0,
		punchS = 0,
		last = {}, -- each joint's last Transform (for the speed cap)
	}
end

-- m: BruteAnimation's per-brute state (its damped amounts are already updated this frame)
function BruteClips.update(m, dt, state)
	local c = m.clips
	local t = m.t

	-- locomotion: each gait cycle advances by how far its body really moved on this screen
	-- (not its reported velocity: that drifts from the smoothed position you see, and stays
	-- up while it shoves against something), so the planted feet never slide
	local pos = m.root.Position
	local d = c.lastPos and ((pos - c.lastPos) * Vector3.new(1, 0, 1)).Magnitude or 0
	c.lastPos = pos
	if d > 6 then
		d = 0 -- snapped or teleported, not walked
	end
	c.moveSpeed = damp(c.moveSpeed, d / math.max(dt, 1e-3), SPEED_RESPONSE, dt)
	if c.running then
		c.running = c.moveSpeed > WALK_BELOW
	else
		c.running = c.moveSpeed > RUN_ABOVE
	end
	c.runW = damp(c.runW, c.running and 1 or 0, GAIT_SWITCH, dt)
	-- walk and run share one cycle (both start on the same foot), so blending them keeps the feet together
	c.locoPhase = (c.locoPhase + d / (CLIPS.Walk.stride + (CLIPS.Run.stride - CLIPS.Walk.stride) * c.runW)) % 1
	c.crawlPhase = (c.crawlPhase + d / CLIPS.Crawl.stride) % 1
	-- crawl: blend by how low its body ACTUALLY is above the floor, not by a timer, so the
	-- feet stay on the ground while the server drops it into the crawl or lifts it back out
	local crawlTo = 0
	if m.model:GetAttribute("Crawl") or c.crawlW > 0.01 then
		local hit = workspace:Raycast(pos, Vector3.new(0, -(c.standH + 4), 0), c.rayParams)
		crawlTo = hit and math.clamp((c.standH - (pos.Y - hit.Position.Y)) / c.crawlDrop, 0, 1) or c.crawlW
	end
	c.crawlW = damp(c.crawlW, crawlTo, 20, dt)
	local crawlW = c.crawlW
	local rootShift = (CLIP_ROOT_HEIGHT - CLIP_CRAWL_DROP * crawlW) - (c.standH - c.crawlDrop * crawlW)
	local moveK = math.clamp(c.moveSpeed / MOVE_FULL, 0, 1) * (1 - crawlW)
	c.despawnAmt = damp(c.despawnAmt, state == "Despawn" and 1 or 0, 4, dt)

	-- stop-motion: standing still it holds a pose, then snaps to where it should be now
	local busy = m.blindAmt > 0.3 or m.scareAmt > 0.3 or m.attackT < 0.9 or m.breakT < 0.6
	local poseT = t
	if STOP_MOTION and moveK < 0.3 and m.crawlGo < 0.3 and not busy then
		c.holdT -= dt
		if c.holdT <= 0 then
			c.heldT = t
			c.holdT = rng:NextNumber(0.05, m.stareAmt > 0.5 and 0.3 or 0.15)
		end
		poseT = c.heldT
	end

	-- base layers, like the old blend order
	local pose = sample("Idle", poseT)
	local loco = blend(sample("Walk", c.locoPhase * CLIPS.Walk.len), sample("Run", c.locoPhase * CLIPS.Run.len), c.runW, false)
	pose = blend(pose, loco, moveK, false)
	pose = blend(pose, sample("Stare", poseT), math.max(m.stareAmt, m.graceAmt * 0.35), false)
	pose = blend(pose, sample("BreakStance", poseT), m.breakAmt, false)
	pose = blend(pose, sample("Crawl", c.crawlPhase * CLIPS.Crawl.len), crawlW, false)
	pose = blend(pose, sample("Emerge", t), m.emergeAmt, false)
	pose = blend(pose, sample("Despawn", t), c.despawnAmt, false)
	pose = blend(pose, sample("Blinded", t), m.blindAmt, false)
	pose = blend(pose, sample("Scare", t), m.scareAmt, false)

	-- one-shots over the upper body (the legs keep walking / standing underneath)
	if m.breakT < CLIPS.SwipeR.len then
		local name = m.breakSide == 1 and "SwipeR" or "SwipeL"
		pose = blend(pose, sample(name, m.breakT), shotWeight(m.breakT, CLIPS[name].len, 0.08, 0.2), true)
	end
	if m.attackT < CLIPS.Attack1.len then
		local kind = math.clamp(m.model:GetAttribute("AttackKind") or 1, 1, 3)
		local name = "Attack" .. kind
		pose = blend(pose, sample(name, m.attackT), shotWeight(m.attackT, CLIPS[name].len, 0.1, 0.3), true)
	end
	if m.flinch > c.lastFlinch + 0.3 then
		c.flinchT = 0 -- a new flash in its face
	end
	c.lastFlinch = m.flinch
	c.flinchT += dt
	if c.flinchT < CLIPS.Flinch.len then
		pose = blend(pose, sample("Flinch", c.flinchT), shotWeight(c.flinchT, CLIPS.Flinch.len, 0.08, 0.3), true)
	end
	-- death-screen punch (HorrorDeathScreen sets ScarePunch: 1 = wind up, 2 = strike)
	local punch = m.model:GetAttribute("ScarePunch") or 0
	c.punchW = damp(c.punchW, punch == 1 and 1 or 0, 12, dt)
	c.punchS = damp(c.punchS, punch == 2 and 1 or 0, 32, dt)
	pose = blend(pose, sample("ScareWind", 0), c.punchW, true)
	pose = blend(pose, sample("ScareStrike", 0), c.punchS, true)

	-- its head follows your camera (and snaps round at broken angles now and then)
	local yawT, pitchT = 0, 0
	local cam = workspace.CurrentCamera
	if cam and m.head and m.head.Parent then
		local toCam = m.root.CFrame:VectorToObjectSpace(cam.CFrame.Position - m.head.Position)
		local flat = math.sqrt(toCam.X * toCam.X + toCam.Z * toCam.Z)
		if toCam.Magnitude < 150 and toCam.Magnitude > 1 then
			yawT = math.clamp(math.atan2(-toCam.X, -toCam.Z), -1.2, 1.2)
			pitchT = math.clamp(math.atan2(toCam.Y, flat), -0.5, 0.6)
		end
	end
	local track = HEAD_TRACK * (1 - m.blindAmt) * (1 - c.despawnAmt) * (1 - crawlW * 0.5)
	c.yaw = damp(c.yaw, yawT * track, 6, dt)
	c.pitch = damp(c.pitch, pitchT * track, 6, dt)
	-- a twitch: the head cocks over fast (but eased, never a one-frame pop), holds, and slowly
	-- comes back. Only while it stands or stares: mid-sprint it read as the animation glitching.
	c.nextSnap -= dt
	if c.nextSnap <= 0 and not busy and moveK < 0.3 then
		c.snapHold = rng:NextNumber(0.3, 0.7)
		c.snapCF = CFrame.Angles(rng:NextNumber(-0.2, 0.25), rng:NextNumber(-0.6, 0.6), (rng:NextInteger(0, 1) * 2 - 1) * rng:NextNumber(0.35, 0.8))
		c.nextSnap = m.stareAmt > 0.5 and rng:NextNumber(1.2, 2.4) or rng:NextNumber(2.5, 5)
	end
	c.snapHold -= dt
	if moveK > 0.5 then
		c.snapHold = math.min(c.snapHold, 0)
	end
	c.snap = damp(c.snap, c.snapHold > 0 and 1 or 0, c.snapHold > 0 and 18 or 4, dt)

	apply(c, pose, rootShift, CFrame.Angles(c.pitch, c.yaw, 0) * CFrame.identity:Lerp(c.snapCF, c.snap), math.min(0.45, m.stareTime * STARE_JAW_GROWTH) * m.stareAmt, dt)
end

--// THE DEATH-SCREEN PUPPET ---------------------------------------
-- HorrorDeathScreen poses its own local copy of the rig (ReplicatedStorage.BrutePuppet) straight
-- from these clips, so the jumpscare is choreographed frame by frame on your screen.
function BruteClips.puppet(model)
	local found = {}
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("AnimationConstraint") then
			found[d.Name] = d
		end
	end
	local joints = {}
	for i, name in ipairs(Data.joints) do
		joints[i] = found[name]
	end
	local fingerBones = {}
	for i, key in ipairs(Data.fingers) do
		fingerBones[i] = {}
		for seg = 1, 3 do
			local b = model:FindFirstChild(key .. seg, true)
			local ax = Data.fingerAxes[key .. seg]
			if b and ax then
				table.insert(fingerBones[i], { bone = b, axis = Vector3.new(ax[1], ax[2], ax[3]), w = ax[4] })
			end
		end
	end
	local jaw = model:FindFirstChild("Jaw", true)
	local standH = model:GetAttribute("RootToSole") or CLIP_ROOT_HEIGHT
	return {
		joints = joints,
		fingerBones = fingerBones,
		jaw = jaw and jaw:IsA("Bone") and jaw or nil,
		jawAxis = Vector3.new(Data.jawAxis[1], Data.jawAxis[2], Data.jawAxis[3]),
		standH = standH, -- its root part goes this far above the floor, like the real one
		rootShift = CLIP_ROOT_HEIGHT - standH,
	}
end

-- layers: { { clip, seconds, weight, upperBodyOnly }, ... } blended in order (the first is the
-- base). neck: extra rotation on the neck. jaw: extra jaw opening (radians).
function BruteClips.posePuppet(p, layers, neck, jaw)
	local pose = sample(layers[1][1], layers[1][2])
	for i = 2, #layers do
		local L = layers[i]
		if L[3] > 0.001 then
			pose = blend(pose, sample(L[1], L[2]), math.min(L[3], 1), L[4] == true)
		end
	end
	apply(p, pose, p.rootShift, neck or CFrame.identity, jaw or 0)
end

function BruteClips.clipLength(name)
	return CLIPS[name] and CLIPS[name].len or 0
end

return BruteClips
