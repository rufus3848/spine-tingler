--[[
	SPINETINGLER - The Sakasama (its body and how it moves)
	------------------------------------------------------------
	SETUP: ModuleScript in ReplicatedStorage, named SakasamaModel. MansionClient builds one copy on
	every player's screen and poses it every frame; the server never has the body (MansionAI only
	moves an invisible root part, "SakasamaRoot", and sets attributes on it).

	THE LOOK: a gaunt, too-long woman's body, skin the grey-white of something kept out of the sun,
	ribs and spine showing. The arms are far longer than the legs and end in long, thin fingers.
	A face that is almost human: hollow black eyes with pin-prick pupils, and a mouth that runs
	most of the way across the face. Long black hair that always hangs down (on the ceiling it
	falls straight at you).

	THE MOVEMENT (all procedural, nothing to animate by hand):
	  The root frame is the surface it is on: +Y away from the floor / wall / ceiling, -Z the way it
	  is facing. The body crawls low on all fours like an insect, each hand and foot planted on the
	  surface and stepping in diagonal pairs when it has drifted too far (two-bone IK, elbows and
	  knees jutting up and out). Posture 1 stands it up, hunched, the arms hanging to its shins.
	  The head turns to watch its target and keeps itself upright to the world, so on the ceiling
	  the face turns right round to look at you the right way up. Every few seconds it twitches.
	  Inspecting a hiding place, the neck stretches out to put the face against the doors and the
	  head slowly tips sideways; "Found" opens the jaw and lunges.

	Sakasama.build() -> rig        a Model (anchored parts, no scripts) + the state the poser needs
	Sakasama.pose(rig, cf, dt, s)   moves every part. s = { posture, speed, look (Vector3?),
	                                inspect (0..1), inspectAt (Vector3?), mouth (0..1), lunge (0..1),
	                                twitch (bool), surface ("Floor"/"Wall"/"Ceiling") }
]]

local Sakasama = {}

--// CONFIG ------------------------------------------------------
Sakasama.SCALE = 1 -- size of the whole body
local SKIN = Color3.fromRGB(196, 192, 184)
local SKIN_DARK = Color3.fromRGB(150, 146, 140)
local HAIR = Color3.fromRGB(8, 8, 9)
local ARM_UPPER, ARM_FORE = 3.4, 3.8 -- arm lengths (studs)
local LEG_UPPER, LEG_LOWER = 2.8, 3.0
local NECK_MAX = 7 -- how far the neck can stretch to look into a hiding place
local STEP_TIME = { 0.3, 0.1 } -- seconds one step takes (slow, fast)
local STRIDE = { 1.8, 4.5 } -- how far a hand or foot may drift before it steps (slow, fast)
--// END CONFIG --------------------------------------------------

local function newPart(model, name, size, color, material, ball)
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if ball then
		local m = Instance.new("SpecialMesh")
		m.MeshType = Enum.MeshType.Sphere
		m.Parent = p
	end
	p.Parent = model
	return p
end
-- a limb segment: a stretched sphere running along its Z axis
local function seg(model, name, thick, len, color)
	return newPart(model, name, Vector3.new(thick, thick, len), color or SKIN, Enum.Material.SmoothPlastic, true)
end

function Sakasama.build()
	local k = Sakasama.SCALE
	local m = Instance.new("Model")
	m.Name = "Sakasama"
	local P = {}
	P.Pelvis = newPart(m, "Pelvis", Vector3.new(1.7, 1.2, 1.6) * k, SKIN_DARK, nil, true)
	P.Belly = newPart(m, "Belly", Vector3.new(1.2, 1.0, 2.2) * k, SKIN_DARK, nil, true)
	P.Chest = newPart(m, "Chest", Vector3.new(2.3, 1.5, 2.5) * k, SKIN, nil, true)
	-- ribs and a spine ridge, so it reads as starved
	P.Ribs = {}
	for i = 1, 4 do
		P.Ribs[i] = newPart(m, "Rib", Vector3.new(2.1, 0.16, 0.22) * k, SKIN_DARK, nil, true)
	end
	P.Spine = {}
	for i = 1, 5 do
		P.Spine[i] = newPart(m, "Vertebra", Vector3.new(0.35, 0.35, 0.4) * k, SKIN_DARK, nil, true)
	end
	P.Neck = { seg(m, "Neck1", 0.45 * k, 1), seg(m, "Neck2", 0.4 * k, 1) }
	-- the head and face (all child parts are placed relative to Head every frame)
	P.Head = newPart(m, "Head", Vector3.new(1.25, 1.6, 1.35) * k, SKIN, nil, true)
	P.Face = {
		{ newPart(m, "EyeL", Vector3.new(0.42, 0.5, 0.2) * k, Color3.new(0, 0, 0), nil, true), CFrame.new(-0.28, 0.18, -0.56) },
		{ newPart(m, "EyeR", Vector3.new(0.42, 0.5, 0.2) * k, Color3.new(0, 0, 0), nil, true), CFrame.new(0.28, 0.18, -0.56) },
		{ newPart(m, "CheekL", Vector3.new(0.05, 0.5, 0.05) * k, SKIN_DARK, nil, false), CFrame.new(-0.42, -0.2, -0.56) * CFrame.Angles(0, 0, 0.3) },
		{ newPart(m, "CheekR", Vector3.new(0.05, 0.5, 0.05) * k, SKIN_DARK, nil, false), CFrame.new(0.42, -0.2, -0.56) * CFrame.Angles(0, 0, -0.3) },
		{ newPart(m, "PupilL", Vector3.new(0.07, 0.07, 0.05) * k, Color3.fromRGB(236, 232, 220), Enum.Material.Neon, true), CFrame.new(-0.26, 0.2, -0.66) },
		{ newPart(m, "PupilR", Vector3.new(0.07, 0.07, 0.05) * k, Color3.fromRGB(236, 232, 220), Enum.Material.Neon, true), CFrame.new(0.3, 0.21, -0.66) },
		{ newPart(m, "Brow", Vector3.new(1.0, 0.12, 0.2) * k, SKIN_DARK, nil, true), CFrame.new(0, 0.42, -0.55) },
		{ newPart(m, "Nose", Vector3.new(0.16, 0.3, 0.14) * k, SKIN_DARK, nil, true), CFrame.new(0, -0.02, -0.66) },
		{ newPart(m, "Mouth", Vector3.new(1.18, 0.16, 0.16) * k, Color3.fromRGB(10, 4, 4), nil, true), CFrame.new(0, -0.38, -0.55) },
		{ newPart(m, "TeethTop", Vector3.new(1.0, 0.06, 0.08) * k, Color3.fromRGB(214, 206, 180), nil, false), CFrame.new(0, -0.34, -0.62) },
	}
	-- the lower jaw drops open (wide, too wide)
	P.Jaw = newPart(m, "Jaw", Vector3.new(1.1, 0.4, 1.1) * k, SKIN, nil, true)
	P.JawTeeth = newPart(m, "TeethBottom", Vector3.new(0.95, 0.06, 0.08) * k, Color3.fromRGB(214, 206, 180), nil, false)
	P.Throat = newPart(m, "Throat", Vector3.new(1.0, 0.1, 0.9) * k, Color3.fromRGB(26, 4, 6), nil, true)
	-- hair: long black strands from the crown, hanging with gravity
	P.Hair = {}
	for i = 1, 18 do
		local len = (3.6 + ((i * 7) % 5) * 0.55) * k
		local strand = newPart(m, "Hair", Vector3.new(0.13 * k, 0.06 * k, len), HAIR, Enum.Material.SmoothPlastic, false)
		strand.CastShadow = false
		-- roots round the crown, from one temple over the back to the other (the face stays clear)
		local a = (i - 1) / 17 * math.pi * 1.25 - math.pi * 0.625
		P.Hair[i] = { part = strand, len = len, root = CFrame.new(math.sin(a) * 0.58, 0.5 - math.abs(math.sin(a)) * 0.25, math.cos(a) * 0.5 - 0.05), dir = nil }
	end
	-- arms: shoulder -> elbow -> wrist, a narrow hand and four long fingers
	P.Arms = {}
	for _, side in ipairs({ -1, 1 }) do
		local arm = {
			side = side,
			upper = seg(m, "UpperArm", 0.42 * k, ARM_UPPER * k),
			fore = seg(m, "Forearm", 0.34 * k, ARM_FORE * k),
			hand = newPart(m, "Hand", Vector3.new(0.5, 0.16, 0.8) * k, SKIN, nil, true),
			fingers = {},
		}
		for f = 1, 4 do
			arm.fingers[f] = newPart(m, "Finger", Vector3.new(0.09, 0.09, 1.3 + (f == 2 and 0.3 or 0)) * k, SKIN_DARK, nil, true)
		end
		table.insert(P.Arms, arm)
	end
	P.Legs = {}
	for _, side in ipairs({ -1, 1 }) do
		table.insert(P.Legs, {
			side = side,
			upper = seg(m, "Thigh", 0.5 * k, LEG_UPPER * k),
			lower = seg(m, "Shin", 0.38 * k, LEG_LOWER * k),
			foot = newPart(m, "Foot", Vector3.new(0.45, 0.25, 1.2) * k, SKIN_DARK, nil, true),
		})
	end
	m.PrimaryPart = P.Pelvis
	return {
		model = m,
		P = P,
		-- stepping: where each hand/foot is planted (world), and its step in progress
		feet = {},
		t = 0,
		lastCF = nil,
		vel = Vector3.zero,
		posture = 0,
		inspect = 0,
		mouth = 0,
		lunge = 0,
		roll = 0,
		twitchAt = 0,
		twitchRoll = 0,
		twitchYaw = 0,
		gait = 0,
	}
end

-- a segment from a to b (its Z runs along it), stretched to fit if `stretch`
local function place(p, a, b, up, stretch)
	local d = b - a
	local len = d.Magnitude
	if len < 1e-3 then
		p.CFrame = CFrame.new(a)
		return
	end
	if stretch then
		local s = p.Size
		if math.abs(s.Z - len) > 0.02 then
			p.Size = Vector3.new(s.X, s.Y, len)
		end
	end
	local u = up or Vector3.yAxis
	if math.abs(d.Unit:Dot(u)) > 0.98 then
		u = Vector3.xAxis
	end
	p.CFrame = CFrame.lookAt((a + b) / 2, b, u)
end

-- two-bone IK: from root toward target, bending toward `hint`; returns the joint (elbow/knee)
local function ik(root, target, a, b, hint)
	local d = target - root
	local dist = math.clamp(d.Magnitude, math.abs(a - b) + 0.05, a + b - 0.02)
	local dir = d.Magnitude > 1e-4 and d.Unit or Vector3.yAxis
	local cosA = math.clamp((a * a + dist * dist - b * b) / (2 * a * dist), -1, 1)
	local sinA = math.sqrt(1 - cosA * cosA)
	local perp = hint - dir * hint:Dot(dir)
	perp = perp.Magnitude > 1e-4 and perp.Unit or Vector3.yAxis
	return root + dir * a * cosA + perp * a * sinA, root + dir * dist
end

local function lerp(a, b, t)
	return a + (b - a) * t
end
local function approach(cur, want, rate, dt)
	return cur + (want - cur) * (1 - math.exp(-rate * dt))
end

-- the rest spot (in the root frame) of each limb: crawling vs standing
local REST = {
	arm = { crawl = Vector3.new(2.7, 0, -3.9), stand = Vector3.new(1.3, 0, -0.9) },
	leg = { crawl = Vector3.new(2.2, 0, 3.4), stand = Vector3.new(0.75, 0, 0.3) },
}

function Sakasama.pose(rig, cf, dt, s)
	local P = rig.P
	local k = Sakasama.SCALE
	dt = math.min(dt, 0.1)
	rig.t += dt
	local t = rig.t

	-- how fast the body is going (for the gait)
	if rig.lastCF then
		local v = (cf.Position - rig.lastCF.Position) / math.max(dt, 1e-3)
		rig.vel = rig.vel:Lerp(v, math.min(1, dt * 8))
	end
	rig.lastCF = cf
	local speed = rig.vel.Magnitude
	local fast = math.clamp(speed / 24, 0, 1)

	rig.posture = approach(rig.posture, s.posture or 0, 3, dt)
	rig.inspect = approach(rig.inspect, s.inspect or 0, (s.inspect or 0) > rig.inspect and 1.2 or 3, dt)
	rig.mouth = approach(rig.mouth, s.mouth or 0, 9, dt)
	rig.lunge = approach(rig.lunge, s.lunge or 0, 10, dt)
	local p = rig.posture
	local up, fwd, right = cf.UpVector, cf.LookVector, cf.RightVector
	local function at(x, y, z)
		return cf.Position + right * x * k + up * y * k - fwd * z * k
	end

	-- breathing and a slow sway
	local breathe = math.sin(t * 2.1) * 0.08
	local sway = math.sin(t * 0.7) * 0.15

	-- the body: crawling it lies low along the surface; standing it rises, hunched forward
	local pelvisC = at(sway * 0.3, 2.0 + breathe, 1.6)
	local pelvisS = at(0, 4.4, 0.2)
	local chestC = at(-sway * 0.2, 2.5 + breathe * 1.5, -1.6)
	local chestS = at(0, 6.9 + breathe, -0.6)
	local pelvis = pelvisC:Lerp(pelvisS, p)
	local chest = chestC:Lerp(chestS, p)
	local spineDir = (chest - pelvis).Unit
	local bodyUp = up:Lerp(fwd, p).Unit -- (the chest's "up": the back when crawling, forward when standing)
	P.Pelvis.CFrame = CFrame.lookAt(pelvis, chest, bodyUp)
	P.Chest.CFrame = CFrame.lookAt(chest, chest + spineDir, bodyUp)
	P.Belly.CFrame = CFrame.lookAt(pelvis:Lerp(chest, 0.5) - bodyUp * 0.1, chest, bodyUp)
	for i, r in ipairs(P.Ribs) do
		local c = chest - spineDir * (0.4 + i * 0.28) + bodyUp * (0.08 - i * 0.03)
		r.CFrame = CFrame.lookAt(c, c + spineDir, bodyUp) * CFrame.Angles(0, 0, 0)
		r.Size = Vector3.new((2.0 - i * 0.15) * k, 0.14 * k, 0.2 * k)
	end
	for i, v in ipairs(P.Spine) do
		local c = pelvis:Lerp(chest, (i - 0.5) / #P.Spine) + bodyUp * 0.55 * k
		v.CFrame = CFrame.lookAt(c, c + spineDir, bodyUp)
	end

	-- the head: watch the target (upright to the world), twitch now and then, stretch to inspect
	local neckBase = chest + spineDir * 1.1 * k + bodyUp * 0.3 * k
	local lookDir
	if typeof(s.look) == "Vector3" and (s.look - neckBase).Magnitude > 0.5 then
		lookDir = (s.look - neckBase).Unit
	else
		lookDir = (fwd * (1 - p) + (fwd - up * 0.2) * p).Unit
	end
	if s.twitch ~= false and t > rig.twitchAt then
		rig.twitchAt = t + 1.5 + math.random() * 4
		rig.twitchRoll = (math.random() < 0.5 and -1 or 1) * math.rad(20 + math.random() * 45)
		rig.twitchYaw = (math.random() - 0.5) * 0.8
	end
	rig.twitchRoll = approach(rig.twitchRoll, 0, 1.4, dt)
	rig.twitchYaw = approach(rig.twitchYaw, 0, 2.5, dt)
	local reach = 1.5 + rig.inspect * NECK_MAX + rig.lunge * 2.4
	local headPos = neckBase + lookDir * reach * k + Vector3.yAxis * 0.25 * (1 - rig.inspect) * k
	if typeof(s.inspectAt) == "Vector3" and rig.inspect > 0.02 then
		-- the face slides right up to the doors' seam
		local want = s.inspectAt
		local max = (want - neckBase).Magnitude
		headPos = neckBase + (want - neckBase).Unit * math.min(max, reach * k)
		lookDir = (want - neckBase).Unit
	end
	-- the head keeps itself upright to the world (on the ceiling the face turns round to you)
	local worldUp = Vector3.yAxis
	if math.abs(lookDir:Dot(worldUp)) > 0.95 then
		worldUp = fwd
	end
	local roll = rig.twitchRoll + rig.inspect * math.rad(80) * math.sin(math.min(1, rig.inspect) * math.pi / 2)
	local headCF = CFrame.lookAt(headPos, headPos + lookDir, worldUp) * CFrame.Angles(0, rig.twitchYaw, roll)
	P.Head.CFrame = headCF
	for _, f in ipairs(P.Face) do
		f[1].CFrame = headCF * CFrame.new(f[2].Position * k) * f[2].Rotation
	end
	-- the jaw drops (the mouth widens as it opens)
	local o = math.max(rig.mouth, rig.lunge * 0.8)
	local jawCF = headCF * CFrame.new(0, (-0.55 - o * 0.9) * k, (-0.08 - o * 0.1) * k) * CFrame.Angles(o * 0.5, 0, 0)
	P.Jaw.CFrame = jawCF
	P.Jaw.Size = Vector3.new((1.05 + o * 0.35) * k, 0.4 * k, 1.05 * k)
	P.JawTeeth.CFrame = jawCF * CFrame.new(0, 0.18 * k, -0.5 * k)
	P.Throat.CFrame = headCF * CFrame.new(0, (-0.45 - o * 0.45) * k, -0.4 * k)
	P.Throat.Size = Vector3.new(1.0 * k, (0.1 + o * 0.9) * k, 0.9 * k)
	-- the neck: two segments, stretching to wherever the head went
	local neckMid = neckBase:Lerp(headPos, 0.5) + bodyUp * 0.3 * (1 - rig.inspect) * k
	place(P.Neck[1], neckBase, neckMid, bodyUp, true)
	place(P.Neck[2], neckMid, headPos - lookDir * 0.4 * k, bodyUp, true)

	-- hair: from the crown, hanging toward the ground, trailing behind as it moves
	for _, h in ipairs(P.Hair) do
		local root = (headCF * CFrame.new(h.root.Position * k)).Position
		local want = (Vector3.new(0, -1, 0) * 1.0 - rig.vel * 0.03 + headCF.LookVector * -0.25).Unit
		h.dir = h.dir and h.dir:Lerp(want, math.min(1, dt * 5)).Unit or want
		local tip = root + h.dir * h.len + Vector3.new(math.sin(t * 1.3 + h.len) * 0.15, 0, math.cos(t * 1.1 + h.len) * 0.15)
		place(h.part, root, tip, headCF.LookVector, false)
	end

	-- hands and feet: planted on the surface, stepping in diagonal pairs when they've drifted
	local stride = lerp(STRIDE[1], STRIDE[2], fast)
	local stepTime = lerp(STEP_TIME[1], STEP_TIME[2], fast)
	rig.gait += dt
	local function limb(key, rest, pairIndex)
		local f = rig.feet[key]
		local lead = rig.vel * stepTime * 1.2
		local home = rest + lead
		if not f then
			f = { at = home, from = home, to = home, t = 1 }
			rig.feet[key] = f
		end
		-- pinned to the surface the body is on: keep the planted point on that plane
		local off = (f.at - cf.Position)
		local h = off:Dot(up)
		if math.abs(h) > 3 then
			f.at, f.from, f.to, f.t = home, home, home, 1
		end
		if f.t >= 1 then
			local drift = (f.at - home).Magnitude
			local myTurn = (math.floor(rig.gait / stepTime) % 2) == pairIndex
			if drift > stride or (drift > 0.4 and speed < 0.5 and myTurn) or drift > stride * 2.5 then
				if myTurn or drift > stride * 2 then
					f.from, f.to, f.t = f.at, home, 0
				end
			end
		end
		if f.t < 1 then
			f.t = math.min(1, f.t + dt / stepTime)
			local e = f.t * f.t * (3 - 2 * f.t)
			f.at = f.from:Lerp(f.to, e) + up * math.sin(f.t * math.pi) * (0.7 + fast * 0.8) * k
		end
		return f.at
	end

	for i, arm in ipairs(P.Arms) do
		local side = arm.side
		local shoulder = chest + right * side * 1.05 * k + spineDir * 0.6 * k + bodyUp * 0.15 * k
		local rest = REST.arm.crawl:Lerp(REST.arm.stand, p)
		local target
		if p > 0.6 then
			-- standing: the arms hang down, swaying, past the knees
			target = shoulder - Vector3.yAxis * (ARM_UPPER + ARM_FORE - 0.5) * k + fwd * 0.6 * k + right * side * 0.3 * k + Vector3.new(math.sin(t * 1.2 + i) * 0.2, 0, 0)
			rig.feet["a" .. i] = nil
		else
			target = limb("a" .. i, at(rest.X * side, 0.15, rest.Z), i % 2)
		end
		-- reaching into a hiding place: the near hand comes up and grips the door's edge
		if typeof(s.inspectAt) == "Vector3" and rig.inspect > 0.3 then
			target = target:Lerp(s.inspectAt + right * side * 1.6 * k - Vector3.yAxis * 0.6, math.min(1, (rig.inspect - 0.3) * 1.5))
		end
		local hint = (up * 1.2 + right * side * 0.9 + fwd * 0.3).Unit
		if p > 0.6 then
			hint = (-fwd + right * side * 0.4).Unit
		end
		local elbow, wrist = ik(shoulder, target, ARM_UPPER * k, ARM_FORE * k, hint)
		place(arm.upper, shoulder, elbow, up)
		place(arm.fore, elbow, wrist, up)
		local handDir = (wrist - elbow).Unit
		local handUp = up
		arm.hand.CFrame = CFrame.lookAt(wrist + handDir * 0.35 * k, wrist + handDir, handUp)
		for f, finger in ipairs(arm.fingers) do
			local spread = (f - 2.5) * 0.22
			local curl = 0.25 + math.sin(t * 3 + f) * 0.08 + rig.lunge * 0.6
			local base = arm.hand.CFrame * CFrame.new((f - 2.5) * 0.12 * k, 0, -0.35 * k)
			finger.CFrame = base * CFrame.Angles(-curl, spread, 0) * CFrame.new(0, 0, -finger.Size.Z / 2)
		end
	end
	for i, leg in ipairs(P.Legs) do
		local side = leg.side
		local hip = pelvis + right * side * 0.7 * k - spineDir * 0.3 * k
		local rest = REST.leg.crawl:Lerp(REST.leg.stand, p)
		local target = limb("l" .. i, at(rest.X * side, 0.25, rest.Z), (i + 1) % 2)
		local hint = (up * 1.3 + right * side * 0.6 - fwd * 0.2).Unit
		if p > 0.5 then
			hint = (fwd + right * side * 0.2).Unit -- (standing: the knees bend forward)
		end
		local knee, ankle = ik(hip, target, LEG_UPPER * k, LEG_LOWER * k, hint)
		place(leg.upper, hip, knee, up)
		place(leg.lower, knee, ankle, up)
		leg.foot.CFrame = CFrame.lookAt(ankle + up * 0.1 * k, ankle + up * 0.1 * k + (fwd - up * 0.2).Unit, up)
	end
end

-- where its face is right now (for the jumpscare camera)
function Sakasama.face(rig)
	return rig.P.Head.CFrame
end

return Sakasama
