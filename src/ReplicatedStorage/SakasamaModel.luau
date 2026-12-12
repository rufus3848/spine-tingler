--[[
	SPINETINGLER - The Sakasama (its body and how it moves)
	------------------------------------------------------------
	SETUP: ModuleScript in ReplicatedStorage, named SakasamaModel. MansionClient builds one copy on
	every player's screen and poses it every frame; the server never has the body (MansionAI only
	moves an invisible root part, "SakasamaRoot", and sets attributes on it).

	THE LOOK: a ghost. A tall, thin woman in a dirty white burial kimono with long hanging sleeves,
	grey-white bare feet and hands, and black hair down to her waist that hangs in front of her face.
	When the hair parts (looking into your hiding place, catching you, eating you) there is a face
	under it: one wide black eye with a pin-prick of light, and a mouth that opens far too wide.

	THE MOVEMENT (all procedural, nothing to animate by hand):
	  The root frame is the surface it is on: +Y away from the floor / wall / ceiling, -Z the way it
	  is facing. Posture 1 (most of the time) it stands: a slow, stiff walk, arms hanging, the head
	  hung forward so the hair covers the face, and a sway as if it isn't quite touching the floor.
	  Posture 0 it drops onto all fours and crawls, fast and wrong, elbows and knees jutting up
	  (MansionAI uses that for the scares: on the ceiling, coming down a wall, now and then in a chase).
	  The head keeps itself upright to the world and turns to watch its target; every few seconds it
	  jerks sideways. Inspecting a hiding place, the neck stretches to put the face against the doors.

	Sakasama.build() -> rig        a Model (anchored parts, no scripts) + the state the poser needs
	Sakasama.pose(rig, cf, dt, s)   moves every part. s = { posture, look (Vector3?), inspect (0..1),
	                                inspectAt (Vector3?), mouth (0..1), lunge (0..1), reveal (0..1),
	                                twitch (bool), surface ("Floor"/"Wall"/"Ceiling") }
]]

local Sakasama = {}

--// CONFIG ------------------------------------------------------
Sakasama.SCALE = 0.9 -- size of the whole body (1 = about 9 studs standing)
local SKIN = Color3.fromRGB(190, 188, 182) -- grey-white, like something kept out of the sun
local SKIN_DARK = Color3.fromRGB(140, 138, 134)
local ROBE = Color3.fromRGB(206, 202, 190) -- the burial kimono, once white
local ROBE_DIRTY = Color3.fromRGB(150, 140, 120)
local HAIR = Color3.fromRGB(6, 6, 7)
local ARM_UPPER, ARM_FORE = 3.2, 3.6 -- arm lengths (studs, before SCALE)
local LEG_UPPER, LEG_LOWER = 3.0, 3.2
local NECK_MAX = 6 -- how far the neck can stretch to look into a hiding place
local STEP_TIME = { 0.55, 0.12 } -- seconds one step takes (slowest walk, fastest crawl)
local STRIDE = { 1.6, 4.5 } -- how far a hand or foot may drift before it steps (slow, fast)
local WALK_STEP = 0.5 -- seconds a step takes walking upright (it never hurries on its feet)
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
local function cloth(model, name, size, color)
	return newPart(model, name, size, color or ROBE, Enum.Material.Fabric, false)
end

function Sakasama.build()
	local k = Sakasama.SCALE
	local m = Instance.new("Model")
	m.Name = "Sakasama"
	local P = {}
	-- the body, all under the kimono
	P.Pelvis = newPart(m, "Pelvis", Vector3.new(1.6, 1.1, 1.3) * k, ROBE, Enum.Material.Fabric, true)
	P.Torso = cloth(m, "Torso", Vector3.new(1.75, 1.0, 3) * k) -- (the kimono over the body: one block, stretched hips to shoulders)
	P.Chest = newPart(m, "Shoulders", Vector3.new(2.1, 1.0, 1.1) * k, ROBE, Enum.Material.Fabric, true)
	-- the crossed collar (left over right, as the dead wear it) and a sash
	P.Collar = { cloth(m, "Collar", Vector3.new(0.18, 0.06, 2.2) * k, ROBE_DIRTY), cloth(m, "Collar", Vector3.new(0.18, 0.06, 2.2) * k, ROBE_DIRTY) }
	P.Sash = cloth(m, "Obi", Vector3.new(1.75, 1.2, 0.7) * k, Color3.fromRGB(170, 164, 150))
	-- the skirt of the kimono: panels hanging from the hips to just above the feet
	P.Skirt = { cloth(m, "Skirt", Vector3.new(1, 1, 1) * k, ROBE), cloth(m, "Skirt", Vector3.new(1, 1, 1) * k, ROBE:Lerp(ROBE_DIRTY, 0.35)) }
	P.Hem = { cloth(m, "Hem", Vector3.new(1, 0.14, 0.4) * k, Color3.fromRGB(96, 80, 66)), cloth(m, "Hem", Vector3.new(1, 0.14, 0.4) * k, Color3.fromRGB(96, 80, 66)) }
	-- a dark stain down the front
	P.Stain = cloth(m, "Stain", Vector3.new(0.7, 0.13, 1.6) * k, Color3.fromRGB(70, 22, 18))
	P.Neck = { seg(m, "Neck1", 0.42 * k, 1), seg(m, "Neck2", 0.38 * k, 1) }
	-- the head and its face (hidden behind the hair until it parts)
	P.Head = newPart(m, "Head", Vector3.new(1.15, 1.5, 1.25) * k, SKIN, nil, true)
	P.Face = {
		{ newPart(m, "EyeL", Vector3.new(0.4, 0.46, 0.2) * k, Color3.new(0, 0, 0), nil, true), CFrame.new(-0.26, 0.16, -0.52) },
		{ newPart(m, "EyeR", Vector3.new(0.34, 0.3, 0.2) * k, Color3.new(0, 0, 0), nil, true), CFrame.new(0.27, 0.12, -0.52) },
		{ newPart(m, "PupilL", Vector3.new(0.07, 0.07, 0.05) * k, Color3.fromRGB(236, 232, 220), Enum.Material.Neon, true), CFrame.new(-0.24, 0.18, -0.62) },
		{ newPart(m, "CheekL", Vector3.new(0.05, 0.5, 0.05) * k, SKIN_DARK, nil, false), CFrame.new(-0.4, -0.2, -0.52) * CFrame.Angles(0, 0, 0.3) },
		{ newPart(m, "CheekR", Vector3.new(0.05, 0.5, 0.05) * k, SKIN_DARK, nil, false), CFrame.new(0.4, -0.2, -0.52) * CFrame.Angles(0, 0, -0.3) },
		{ newPart(m, "Nose", Vector3.new(0.14, 0.26, 0.12) * k, SKIN_DARK, nil, true), CFrame.new(0, -0.04, -0.62) },
		{ newPart(m, "Mouth", Vector3.new(1.1, 0.14, 0.16) * k, Color3.fromRGB(10, 4, 4), nil, true), CFrame.new(0, -0.36, -0.52) },
		{ newPart(m, "TeethTop", Vector3.new(0.95, 0.06, 0.08) * k, Color3.fromRGB(200, 192, 168), nil, false), CFrame.new(0, -0.32, -0.58) },
	}
	P.Jaw = newPart(m, "Jaw", Vector3.new(1.0, 0.38, 1.0) * k, SKIN, nil, true)
	P.JawTeeth = newPart(m, "TeethBottom", Vector3.new(0.9, 0.06, 0.08) * k, Color3.fromRGB(200, 192, 168), nil, false)
	P.Throat = newPart(m, "Throat", Vector3.new(0.95, 0.1, 0.85) * k, Color3.fromRGB(24, 4, 6), nil, true)
	-- hair: a thick black curtain. Back strands to the waist; front strands fall over the face
	P.Hair = {}
	for i = 1, 20 do
		local len = (5.2 + ((i * 7) % 5) * 0.5) * k
		local strand = newPart(m, "Hair", Vector3.new(0.2 * k, 0.07 * k, len), HAIR, Enum.Material.Fabric, false)
		strand.CastShadow = false
		local a = (i - 1) / 19 * math.pi * 1.3 - math.pi * 0.65 -- (round the back, temple to temple)
		table.insert(P.Hair, { part = strand, len = len, root = Vector3.new(math.sin(a) * 0.56, 0.52 - math.abs(math.sin(a)) * 0.2, math.cos(a) * 0.5), front = false })
	end
	for i = 1, 11 do
		local len = (4.4 + ((i * 5) % 4) * 0.45) * k
		local strand = newPart(m, "Hair", Vector3.new(0.22 * k, 0.07 * k, len), HAIR, Enum.Material.Fabric, false)
		strand.CastShadow = false
		local x = (i - 6) / 5 -- (-1 .. 1 across the face)
		table.insert(P.Hair, { part = strand, len = len, root = Vector3.new(x * 0.5, 0.66 - math.abs(x) * 0.12, -0.42 + math.abs(x) * 0.12), front = true, x = x })
	end
	-- arms: in long hanging sleeves; thin grey hands with long fingers
	P.Arms = {}
	for _, side in ipairs({ -1, 1 }) do
		local arm = {
			side = side,
			upper = seg(m, "UpperArm", 0.55 * k, ARM_UPPER * k, ROBE),
			fore = seg(m, "Forearm", 0.32 * k, ARM_FORE * k),
			sleeve = cloth(m, "Sleeve", Vector3.new(0.35, 1.1, 2.0) * k),
			hand = newPart(m, "Hand", Vector3.new(0.45, 0.14, 0.75) * k, SKIN, nil, true),
			fingers = {},
		}
		arm.upper.Material = Enum.Material.Fabric
		for f = 1, 4 do
			arm.fingers[f] = newPart(m, "Finger", Vector3.new(0.08, 0.08, 1.15 + (f == 2 and 0.25 or 0)) * k, SKIN_DARK, nil, true)
		end
		table.insert(P.Arms, arm)
	end
	P.Legs = {}
	for _, side in ipairs({ -1, 1 }) do
		table.insert(P.Legs, {
			side = side,
			upper = seg(m, "Thigh", 0.5 * k, LEG_UPPER * k, ROBE),
			lower = seg(m, "Shin", 0.3 * k, LEG_LOWER * k),
			foot = newPart(m, "Foot", Vector3.new(0.4, 0.22, 1.1) * k, SKIN, nil, true),
		})
	end
	m.PrimaryPart = P.Pelvis
	return {
		model = m,
		P = P,
		feet = {}, -- where each hand/foot is planted (world), and its step in progress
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
	arm = { crawl = Vector3.new(2.6, 0, -3.8), stand = Vector3.new(1.1, 0, -0.6) },
	leg = { crawl = Vector3.new(2.1, 0, 3.4), stand = Vector3.new(0.45, 0, 0.1) },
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

	rig.posture = approach(rig.posture, s.posture or 1, 3.5, dt)
	rig.inspect = approach(rig.inspect, s.inspect or 0, (s.inspect or 0) > rig.inspect and 1.2 or 3, dt)
	rig.mouth = approach(rig.mouth, s.mouth or 0, 9, dt)
	rig.lunge = approach(rig.lunge, s.lunge or 0, 10, dt)
	rig.reveal = approach(rig.reveal, math.max(s.reveal or 0, rig.mouth, rig.lunge), 4, dt)
	local p = rig.posture
	local up, fwd, right = cf.UpVector, cf.LookVector, cf.RightVector
	local function at(x, y, z)
		return cf.Position + right * x * k + up * y * k - fwd * z * k
	end

	-- breathing, and a slow sway (standing, it drifts as if it isn't quite touching the floor)
	local breathe = math.sin(t * 1.6) * 0.06
	local sway = math.sin(t * 0.7) * 0.15
	local drift = math.sin(t * 0.9) * 0.12 * p

	-- the body: crawling it lies low along the surface; standing it is upright, the shoulders hunched
	local pelvisC = at(sway * 0.3, 2.0 + breathe, 1.6)
	local pelvisS = at(drift, 5.85 + breathe * 0.5, 0.1)
	local chestC = at(-sway * 0.2, 2.5 + breathe * 1.5, -1.6)
	local chestS = at(drift * 1.4, 8.5 + breathe, -0.35)
	local pelvis = pelvisC:Lerp(pelvisS, p)
	local chest = chestC:Lerp(chestS, p)
	local spineDir = (chest - pelvis).Unit
	local bodyUp = up:Lerp(fwd, p).Unit -- (the chest's "up": the back when crawling, the front when standing)
	P.Pelvis.CFrame = CFrame.lookAt(pelvis, chest, bodyUp)
	P.Chest.CFrame = CFrame.lookAt(chest, chest + spineDir, bodyUp)
	local torsoLen = (chest - pelvis).Magnitude + 0.6 * k
	P.Torso.Size = Vector3.new(1.75 * k, 1.05 * k, torsoLen)
	P.Torso.CFrame = CFrame.lookAt(pelvis:Lerp(chest, 0.5) + spineDir * 0.1 * k, chest + spineDir, bodyUp)
	P.Sash.CFrame = CFrame.lookAt(pelvis:Lerp(chest, 0.42), chest, bodyUp) * CFrame.Angles(math.pi / 2, 0, 0)
	-- the collar crosses over the chest
	local chestRight = spineDir:Cross(bodyUp).Unit
	for i, c in ipairs(P.Collar) do
		local sx = i == 1 and 1 or -1
		local a = chest + spineDir * 0.85 * k + chestRight * sx * 0.45 * k + bodyUp * 0.55 * k
		local b = chest - spineDir * 0.6 * k - chestRight * sx * 0.35 * k + bodyUp * 0.6 * k
		place(c, a, b, bodyUp, false)
	end

	-- the head: watch the target (upright to the world), hung forward when it isn't looking at anything
	local neckBase = chest + spineDir * 1.0 * k + bodyUp * 0.15 * k
	local lookDir
	local watching = typeof(s.look) == "Vector3" and (s.look - neckBase).Magnitude > 0.5
	if watching then
		lookDir = (s.look - neckBase).Unit
	else
		-- head hung down, the hair over the face
		lookDir = (fwd * (1 - p) + (fwd - Vector3.yAxis * 0.9) * p).Unit
	end
	if s.twitch ~= false and t > rig.twitchAt then
		rig.twitchAt = t + 1.5 + math.random() * 4
		rig.twitchRoll = (math.random() < 0.5 and -1 or 1) * math.rad(25 + math.random() * 50)
		rig.twitchYaw = (math.random() - 0.5) * 0.8
	end
	rig.twitchRoll = approach(rig.twitchRoll, 0, 1.2, dt)
	rig.twitchYaw = approach(rig.twitchYaw, 0, 2.5, dt)
	local reach = 1.3 + rig.inspect * NECK_MAX + rig.lunge * 2.4
	local headPos = neckBase + (lookDir * 0.5 + Vector3.yAxis * 0.85 * p + bodyUp * 0.4 * (1 - p)).Unit * reach * k
	if typeof(s.inspectAt) == "Vector3" and rig.inspect > 0.02 then
		-- the face slides right up to the doors' seam
		local want = s.inspectAt
		local max = (want - neckBase).Magnitude
		local inspectPos = neckBase + (want - neckBase).Unit * math.min(max, reach * k)
		headPos = headPos:Lerp(inspectPos, math.min(1, rig.inspect * 1.5))
		lookDir = (want - headPos).Magnitude > 0.1 and (want - headPos).Unit or lookDir
	end
	local worldUp = Vector3.yAxis
	if math.abs(lookDir:Dot(worldUp)) > 0.95 then
		worldUp = fwd
	end
	-- the head lolls to one side as it walks, and tips right over when it looks into a hiding place
	local roll = rig.twitchRoll + math.rad(14) * p + rig.inspect * math.rad(70) * math.sin(math.min(1, rig.inspect) * math.pi / 2)
	local headCF = CFrame.lookAt(headPos, headPos + lookDir, worldUp) * CFrame.Angles(0, rig.twitchYaw, roll)
	P.Head.CFrame = headCF
	for _, f in ipairs(P.Face) do
		f[1].CFrame = headCF * CFrame.new(f[2].Position * k) * f[2].Rotation
	end
	local o = math.max(rig.mouth, rig.lunge * 0.8)
	local jawCF = headCF * CFrame.new(0, (-0.5 - o * 1.0) * k, (-0.06 - o * 0.1) * k) * CFrame.Angles(o * 0.5, 0, 0)
	P.Jaw.CFrame = jawCF
	P.Jaw.Size = Vector3.new((1.0 + o * 0.35) * k, 0.38 * k, 1.0 * k)
	P.JawTeeth.CFrame = jawCF * CFrame.new(0, 0.17 * k, -0.47 * k)
	P.Throat.CFrame = headCF * CFrame.new(0, (-0.42 - o * 0.5) * k, -0.38 * k)
	P.Throat.Size = Vector3.new(0.95 * k, (0.1 + o * 0.95) * k, 0.85 * k)
	local neckMid = neckBase:Lerp(headPos, 0.5) + bodyUp * 0.2 * (1 - rig.inspect) * k
	place(P.Neck[1], neckBase, neckMid, bodyUp, true)
	place(P.Neck[2], neckMid, headPos - lookDir * 0.35 * k, bodyUp, true)

	-- hair: hanging toward the ground and trailing as it moves. The front curtain covers the face,
	-- until it parts (`reveal`): then the strands swing out to the sides
	local rv = rig.reveal
	local headRight = headCF.RightVector
	for _, h in ipairs(P.Hair) do
		local rootLocal = h.root
		if h.front then
			rootLocal = rootLocal + Vector3.new((h.x >= 0 and 1 or -1) * rv * (0.42 - math.abs(h.x) * 0.2), 0, 0.08 * rv)
		end
		local root = (headCF * CFrame.new(rootLocal * k)).Position
		local want = Vector3.new(0, -1, 0) - rig.vel * 0.025
		if h.front then
			-- in front of the face: pushed a little forward so it hangs clear of it, or swept aside
			want += headCF.LookVector * 0.3 * (1 - rv) + headRight * (h.x >= 0 and 1 or -1) * rv * 0.22
		else
			want += headCF.LookVector * -0.3
		end
		want = want.Unit
		h.dir = h.dir and h.dir:Lerp(want, math.min(1, dt * 5)).Unit or want
		local tip = root + h.dir * h.len + Vector3.new(math.sin(t * 1.3 + h.len) * 0.12, 0, math.cos(t * 1.1 + h.len) * 0.12)
		place(h.part, root, tip, headCF.LookVector, false)
	end

	-- hands and feet: planted on the surface, stepping when they've drifted too far
	local stepTime = p > 0.5 and WALK_STEP or lerp(STEP_TIME[1], STEP_TIME[2], fast)
	local stride = p > 0.5 and lerp(1.2, 3.2, fast) or lerp(STRIDE[1], STRIDE[2], fast)
	rig.gait += dt
	local function limb(key, rest, pairIndex)
		local f = rig.feet[key]
		local lead = rig.vel * stepTime * 1.1
		local home = rest + lead
		if not f then
			f = { at = home, from = home, to = home, t = 1 }
			rig.feet[key] = f
		end
		local off = (f.at - cf.Position)
		if math.abs(off:Dot(up)) > 3 or off.Magnitude > 14 then
			f.at, f.from, f.to, f.t = home, home, home, 1
		end
		if f.t >= 1 then
			local drift = (f.at - home).Magnitude
			local myTurn = (math.floor(rig.gait / stepTime) % 2) == pairIndex
			if (drift > stride or (drift > 0.4 and speed < 0.5)) and (myTurn or drift > stride * 2) then
				f.from, f.to, f.t = f.at, home, 0
			end
		end
		if f.t < 1 then
			f.t = math.min(1, f.t + dt / stepTime)
			local e = f.t * f.t * (3 - 2 * f.t)
			-- (upright it barely lifts its feet: a shuffle)
			f.at = f.from:Lerp(f.to, e) + up * math.sin(f.t * math.pi) * lerp(0.7 + fast * 0.8, 0.35, p) * k
		end
		return f.at
	end

	for i, arm in ipairs(P.Arms) do
		local side = arm.side
		local shoulder = chest + right * side * 0.95 * k + spineDir * 0.55 * k + bodyUp * 0.1 * k
		local rest = REST.arm.crawl:Lerp(REST.arm.stand, p)
		local target
		if p > 0.6 then
			-- standing: the arms hang straight down at its sides, swaying a little
			target = shoulder - Vector3.yAxis * (ARM_UPPER + ARM_FORE - 0.4) * k + fwd * 0.3 * k + right * side * 0.25 * k + Vector3.new(math.sin(t * 1.1 + i) * 0.15, 0, math.cos(t * 0.9 + i) * 0.15)
			-- (in a chase it reaches for you)
			if rig.lunge > 0.05 or fast > 0.5 then
				target = target:Lerp(shoulder + fwd * (ARM_UPPER + ARM_FORE - 0.6) * k + Vector3.yAxis * 0.4, math.max(rig.lunge, fast - 0.4))
			end
			rig.feet["a" .. i] = nil
		else
			target = limb("a" .. i, at(rest.X * side, 0.15, rest.Z), i % 2)
		end
		if typeof(s.inspectAt) == "Vector3" and rig.inspect > 0.3 then
			-- its fingers curl round the edge of the door
			target = target:Lerp(s.inspectAt + right * side * 1.5 * k - Vector3.yAxis * 0.4, math.min(1, (rig.inspect - 0.3) * 1.5))
		end
		local hint = (up * 1.2 + right * side * 0.9 + fwd * 0.3).Unit
		if p > 0.6 then
			hint = (-fwd + right * side * 0.4).Unit
		end
		local elbow, wrist = ik(shoulder, target, ARM_UPPER * k, ARM_FORE * k, hint)
		place(arm.upper, shoulder, elbow, up)
		place(arm.fore, elbow, wrist, up)
		-- the sleeve hangs from the forearm, its bottom edge falling toward the ground
		local mid = elbow:Lerp(wrist, 0.45)
		local along = (wrist - elbow).Unit
		local hang = Vector3.new(0, -1, 0) - along * along:Dot(Vector3.new(0, -1, 0))
		if hang.Magnitude < 0.35 then
			-- (an arm hanging straight down: the sleeve falls just behind it)
			hang = hang - fwd * 0.6 + right * side * 0.15
		end
		hang = hang.Unit
		arm.sleeve.CFrame = CFrame.lookAt(mid + hang * 0.5 * k, mid + hang * 0.5 * k + along, -hang)
		local handDir = (wrist - elbow).Unit
		arm.hand.CFrame = CFrame.lookAt(wrist + handDir * 0.32 * k, wrist + handDir, up)
		for f, finger in ipairs(arm.fingers) do
			local spread = (f - 2.5) * 0.2
			local curl = 0.3 + math.sin(t * 3 + f) * 0.08 + rig.lunge * 0.6
			local base = arm.hand.CFrame * CFrame.new((f - 2.5) * 0.11 * k, 0, -0.32 * k)
			finger.CFrame = base * CFrame.Angles(-curl, spread, 0) * CFrame.new(0, 0, -finger.Size.Z / 2)
		end
	end
	local ankles = {}
	for i, leg in ipairs(P.Legs) do
		local side = leg.side
		local hip = pelvis + right * side * 0.55 * k - spineDir * 0.25 * k
		local rest = REST.leg.crawl:Lerp(REST.leg.stand, p)
		local target = limb("l" .. i, at(rest.X * side, 0.25, rest.Z), (i + 1) % 2)
		local hint = (up * 1.3 + right * side * 0.6 - fwd * 0.2).Unit
		if p > 0.5 then
			hint = (fwd + right * side * 0.1).Unit -- (standing: the knees bend forward)
		end
		local knee, ankle = ik(hip, target, LEG_UPPER * k, LEG_LOWER * k, hint)
		place(leg.upper, hip, knee, up)
		place(leg.lower, knee, ankle, up)
		leg.foot.CFrame = CFrame.lookAt(ankle + up * 0.1 * k, ankle + up * 0.1 * k + (fwd - up * 0.15).Unit, up)
		ankles[i] = ankle
	end

	-- the kimono's skirt: from the hips down to just above the ankles (trailing behind when it crawls)
	local hemCentre = (ankles[1] + ankles[2]) / 2 + up * 0.9 * k
	local top = pelvis + spineDir * 0.2 * k
	local skirtDir = hemCentre - top
	local skirtLen = math.max(skirtDir.Magnitude, 1)
	local sd = skirtDir.Unit
	local width = math.max(1.9 * k, (ankles[1] - ankles[2]).Magnitude + 0.7 * k)
	local front = fwd - sd * fwd:Dot(sd)
	front = front.Magnitude > 0.05 and front.Unit or bodyUp
	-- two blocks down the body: the upper one hip-width, the lower flaring out to the hem
	local midPoint = top:Lerp(hemCentre, 0.5)
	local upper, lower = P.Skirt[1], P.Skirt[2]
	upper.Size = Vector3.new(1.85 * k, 1.25 * k, skirtLen * 0.55)
	upper.CFrame = CFrame.lookAt(top:Lerp(midPoint, 0.55), midPoint, front)
	lower.Size = Vector3.new(width * 1.1, 1.55 * k, skirtLen * 0.55)
	lower.CFrame = CFrame.lookAt(midPoint:Lerp(hemCentre, 0.5), hemCentre, front)
	for i, hm in ipairs(P.Hem) do
		local out = i == 1 and front or -front
		hm.Size = Vector3.new(width * 1.05, 0.14 * k, 0.4 * k)
		hm.CFrame = CFrame.lookAt(hemCentre - sd * 0.15 * k + out * 0.8 * k, hemCentre + out * 0.8 * k + sd, out)
	end
	local stainAt = top:Lerp(hemCentre, 0.35) + front * 0.7 * k
	P.Stain.CFrame = CFrame.lookAt(stainAt, stainAt + sd, front)
end

-- where its face is right now (for the jumpscare camera)
function Sakasama.face(rig)
	return rig.P.Head.CFrame
end

return Sakasama
