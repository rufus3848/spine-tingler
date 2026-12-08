--[[
	THE MIMIC - what each player sees and hears of it (ServerScriptService > MimicAI runs it)

	- Disguised: a player's ordinary footsteps, as loud as a walking player's.
	- The reveal: something splitting open, a scream, scraps flying off it, dust, and a shake of
	  the camera (hardest for the one it chose).
	- Its true form (ReplicatedStorage > MimicModel) is animated here, on every screen: a hunched,
	  loping walk with its long arms swinging, its head twitching; once a leg is gone it drags
	  itself along the floor. Bone footsteps, a rattle while it moves, slow breathing.
	- Each throw: the wind-up (the limb pulled back and trembling, a joint wrenching, a hiss), then
	  the limb tumbling through the air, hitting someone or clattering off the stone, lying on the
	  floor a few seconds and fading.
	- Falling apart: collapsing in a heap with a crunch, then fading away.

	Only draws and plays: it never sends anything to the server.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")

local MimicModel = require(ReplicatedStorage:WaitForChild("MimicModel"))
local event = ReplicatedStorage:WaitForChild("MimicEvent")

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera
local rng = Random.new()

--// CONFIG ------------------------------------------------------
-- { sound id, volume, playback speed }. All of these are already used elsewhere in the game.
local SOUNDS = {
	step = { "rbxassetid://84939363835764", 1.3, 1 }, -- disguised: a player's footstep
	step2 = { "rbxassetid://83706359800356", 1.3, 1 },
	boneStep = { "rbxassetid://84939363835764", 1.5, 1.75 }, -- true form: the same step, pitched up into a hard bone click
	boneKnock = { "rbxassetid://9118689425", 0.45, 1.9 }, -- with a knock of bone on stone under it
	drag = { "rbxassetid://9116327919", 0.7, 1.3 }, -- dragging itself along the floor
	rattle = { "rbxassetid://9120634046", 0.55, 1.7 }, -- looped: its bones scraping and rattling as it moves
	breath = { "rbxassetid://9120494643", 1.0, 0.72 }, -- looped: slow, wet breathing
	crack = { "rbxassetid://9126171951", 2.4, 1.25 }, -- the reveal: something splitting open
	crack2 = { "rbxassetid://9118689425", 1.6, 1.4 },
	sting = { "rbxassetid://85438846694496", 2.2, 0.9 }, -- its scream as it shows itself
	warn = { "rbxassetid://9126171951", 1.7, 1.75 }, -- the wind-up: a joint wrenching loose
	warn2 = { "rbxassetid://80904932277803", 1.5, 0.8 }, -- and a hiss
	whoosh = { "rbxassetid://9118770347", 1.3, 1.7 }, -- a limb flying past
	hit = { "rbxassetid://7385343500", 2, 0.95 }, -- a limb hitting someone
	hit2 = { "rbxassetid://94263689957700", 1.4, 1.15 },
	clatter = { "rbxassetid://9118690959", 1.1, 1.6 }, -- a limb hitting the stone and falling
	collapse = { "rbxassetid://9113218938", 1.8, 1.2 }, -- falling to pieces
	thud = { "rbxassetid://9120950231", 1.4, 0.9 },
}
local STEP_HEARING = 70 -- studs: how far its footsteps carry (same as a player's)
local HEARING = 120 -- studs: everything else
local DISGUISE_STEP = 3.5 -- studs between its footsteps when it walks (a walking player's)
local DISGUISE_STEP_RUN = 7.5 -- ...and when it runs
local LIMB_SPIN = 11 -- radians/s a thrown limb tumbles
local LIMB_LINGER = 4 -- seconds a thrown limb lies on the floor before it fades
local REVEAL_SHAKE = 1.4 -- degrees of camera shake at the reveal (for the one it picked; half for others)
local REVEAL_SHAKE_RANGE = 45 -- studs
local HIT_SHAKE = 1.6 -- degrees of camera jolt when a limb hits you
local SCRAP_COLORS = { Color3.fromRGB(112, 38, 34), Color3.fromRGB(86, 66, 56), Color3.fromRGB(60, 20, 18) }
local REVEAL_TIME = 1.3 -- keep equal to MimicAI's REVEAL_TIME
local FADE_TIME = 1.2 -- keep equal to MimicAI's FADE_TIME
--// END CONFIG --------------------------------------------------

local function R(a, b)
	return rng:NextNumber(a, b)
end
local function flat(v)
	return Vector3.new(v.X, 0, v.Z)
end
local function ease(k)
	k = math.clamp(k, 0, 1)
	return k * k * (3 - 2 * k)
end

local function sound(def, parent, vol, looped, hearing)
	local s = Instance.new("Sound")
	s.SoundId = def[1]
	s.Volume = def[2] * (vol or 1)
	s.PlaybackSpeed = def[3] * (looped and 1 or R(0.95, 1.05))
	s.RollOffMode = Enum.RollOffMode.InverseTapered
	s.RollOffMinDistance = 6
	s.RollOffMaxDistance = hearing or HEARING
	s.Looped = looped == true
	s.Parent = parent
	if not looped then
		s:Play()
		Debris:AddItem(s, 8)
	end
	return s
end

local function soundAt(def, pos, vol, hearing)
	local a = Instance.new("Attachment")
	a.WorldPosition = pos
	a.Parent = workspace.Terrain
	sound(def, a, vol, false, hearing)
	Debris:AddItem(a, 8)
end

-- a short camera shake (degrees, seconds)
local shakeN = 0
local function shake(amount, time)
	shakeN += 1
	local name = "MimicShake" .. shakeN
	local t0 = os.clock()
	RunService:BindToRenderStep(name, Enum.RenderPriority.Camera.Value + 1, function()
		local k = (os.clock() - t0) / time
		if k >= 1 then
			RunService:UnbindFromRenderStep(name)
			return
		end
		local a = math.rad(amount) * (1 - k)
		camera.CFrame *= CFrame.Angles(R(-a, a), R(-a, a), R(-a, a) * 0.5)
	end)
end

local function findMimic()
	for _, m in ipairs(CollectionService:GetTagged("Mimic")) do
		if m:IsDescendantOf(workspace) then
			return m
		end
	end
	return nil
end

-- every part of something, fading to invisible over `time`
local function fadeOut(parts, time)
	local t0 = os.clock()
	local conn
	conn = RunService.RenderStepped:Connect(function()
		local k = math.clamp((os.clock() - t0) / time, 0, 1)
		for _, p in ipairs(parts) do
			if p.Parent then
				p.LocalTransparencyModifier = k
			end
		end
		if k >= 1 then
			conn:Disconnect()
		end
	end)
end

--// THE TRUE FORM: POSES ----------------------------------------
-- joint angles { pitch, yaw, roll }. On joints that point DOWN (arms, legs) a positive pitch
-- swings them forward; on ones that point UP (Waist, Chest, Neck) a negative pitch bends forward.
local JOINTS = { "Root", "Waist", "Chest", "Neck", "Jaw", "ShoulderL", "ShoulderR", "ElbowL", "ElbowR", "WristL", "WristR", "HipL", "HipR", "KneeL", "KneeR", "AnkleL", "AnkleR" }
local SIDE = { L = -1, R = 1 }

local function targetPose(m, st, dt)
	local P = {}
	for _, n in ipairs(JOINTS) do
		P[n] = { 0, 0, 0 }
	end
	local rootY = 0
	local T = os.clock()
	local action = m:GetAttribute("Action")
	local since = workspace:GetServerTimeNow() - (m:GetAttribute("T0") or 0)
	local have = MimicModel.limbSet(m:GetAttribute("Limbs"))
	local legs = (have.LegL and 1 or 0) + (have.LegR and 1 or 0)
	local crawl = legs < 2
	local moving = math.clamp(st.speed / 8, 0, 1)
	st.phase += dt * st.speed * (crawl and 0.85 or 0.5)
	local ph = st.phase
	local sw = math.sin(ph)

	-- always: slow breathing, the jaw working, the head twitching now and then
	P.Chest = { math.sin(T * 1.7) * 0.04, 0, 0 }
	if T > st.nextTwitch then
		st.nextTwitch = T + R(1.2, 3.5)
		st.twitch = { R(-0.35, 0.35), R(-0.6, 0.6), R(-0.5, 0.5) }
		st.twitchEnd = T + R(0.1, 0.25)
	end
	local tw = T < st.twitchEnd and st.twitch or { 0, 0, 0 }
	P.Neck = { -0.05 + math.sin(T * 0.9) * 0.05 + tw[1], math.sin(T * 0.6) * 0.2 + tw[2], 0.2 + tw[3] }
	P.Jaw = { 0.08 + math.max(0, math.sin(T * 2.3)) * 0.15, 0, 0 }

	if not crawl then
		-- the loping, hunched walk: long strides, arms swinging and hanging
		P.HipL = { sw * 0.6 * moving, 0, 0 }
		P.HipR = { -sw * 0.6 * moving, 0, 0 }
		P.KneeL = { -0.12 - math.max(0, -math.cos(ph)) * 0.9 * moving, 0, 0 }
		P.KneeR = { -0.12 - math.max(0, math.cos(ph)) * 0.9 * moving, 0, 0 }
		P.AnkleL = { 0.1 * sw * moving, 0, 0 }
		P.AnkleR = { -0.1 * sw * moving, 0, 0 }
		P.Waist = { -0.06 * moving - math.abs(sw) * 0.06, sw * 0.14 * moving, 0 }
		P.ShoulderL = { -sw * 0.35 * moving + 0.05, 0, -0.08 }
		P.ShoulderR = { sw * 0.35 * moving + 0.05, 0, 0.08 }
		P.ElbowL = { 0.15 + math.max(0, -sw) * 0.25 * moving, 0, 0 }
		P.ElbowR = { 0.15 + math.max(0, sw) * 0.25 * moving, 0, 0 }
		P.WristL = { 0.1 + math.sin(T * 3 + 1) * 0.08, 0, 0 }
		P.WristR = { 0.1 + math.sin(T * 3) * 0.08, 0, 0 }
		rootY = -math.abs(math.cos(ph)) * 0.25 * moving
	else
		-- on the floor: torso flat, head up, dragging itself with an arm, kicking with what's left
		P.Waist = { -1.0 + math.sin(ph) * 0.08, math.sin(ph) * 0.12, math.sin(ph * 0.5) * 0.1 }
		P.Neck = { 0.9 + tw[1], P.Neck[2], P.Neck[3] }
		for n, s in pairs(SIDE) do
			local off = n == "L" and 0 or math.pi
			P["Shoulder" .. n] = { 2.3 + math.sin(ph + off) * 0.45 * math.max(moving, 0.3), 0, s * 0.35 }
			P["Elbow" .. n] = { 0.3 + math.max(0, -math.sin(ph + off)) * 0.9, 0, 0 }
			P["Wrist" .. n] = { 0.5, 0, 0 }
			P["Hip" .. n] = { -1.45 + math.sin(ph * 1.3 + off) * 0.25 * moving, 0, s * 0.15 }
			P["Knee" .. n] = { -0.3 - math.max(0, math.sin(ph * 1.3 + off)) * 0.5, 0, 0 }
		end
	end

	if action == "Reveal" then
		-- unfolding out of the body it wore: up from a crouch, arms flung wide, jaw gaping
		local k = ease(since / REVEAL_TIME)
		P.Waist = { -1.3 * (1 - k), 0, math.sin(T * 25) * 0.15 * (1 - k) }
		P.Neck = { -0.3 * (1 - k) + math.sin(T * 31) * 0.3 * (1 - k), math.sin(T * 17) * 0.4 * (1 - k), 0.3 }
		P.Jaw = { 0.9, 0, 0 }
		for n, s in pairs(SIDE) do
			P["Shoulder" .. n] = { 1.2 * (1 - k) + 0.3, 0, s * (1.4 - k * 1.2) }
			P["Elbow" .. n] = { 1.4 * (1 - k), 0, 0 }
			P["Hip" .. n] = { 0.9 * (1 - k), 0, 0 }
			P["Knee" .. n] = { -1.6 * (1 - k), 0, 0 }
		end
		rootY = -3.2 * (1 - k)
	elseif action == "WindUp" then
		local limb = m:GetAttribute("WindLimb") or ""
		local k = ease(since / math.max(m:GetAttribute("WindTime") or 1, 0.1))
		local trem = math.sin(T * 45) * 0.08 * k
		local n = limb:sub(-1)
		local s = SIDE[n] or 1
		P.Jaw = { 0.15 + 0.55 * k, 0, 0 }
		if limb:sub(1, 3) == "Arm" then
			-- the arm hauled back over its shoulder, shaking
			P["Shoulder" .. n] = { -1.9 * k + trem, 0, s * 0.45 * k }
			P["Elbow" .. n] = { 1.3 * k, 0, 0 }
			P["Wrist" .. n] = { trem * 3, 0, 0 }
			P.Waist = { P.Waist[1], -s * 0.45 * k, P.Waist[3] }
			P.Neck = { P.Neck[1], P.Neck[2] + s * 0.45 * k, P.Neck[3] }
		else
			-- the leg wrenched up and twisted by the arm it has left
			P["Hip" .. n] = { P["Hip" .. n][1] + 1.0 * k + trem, s * 0.3 * k, s * 0.3 * k }
			P["Knee" .. n] = { -1.1 * k, 0, 0 }
			for an, as in pairs(SIDE) do
				if have["Arm" .. an] then
					P["Shoulder" .. an] = { crawl and 1.2 or 0.5 * k + 0.05, 0, (an == n and 0 or -as * 0.45) * k }
					P["Elbow" .. an] = { 0.7 * k, 0, 0 }
				end
			end
			P.Waist = { P.Waist[1] - 0.25 * k, s * 0.25 * k, 0 }
		end
	elseif action == "Throw" then
		-- the follow-through
		local k = 1 - math.clamp(since / 0.4, 0, 1)
		P.Waist = { P.Waist[1] - 0.2 * k, P.Waist[2] + 0.3 * k, P.Waist[3] }
		P.Jaw = { 0.6 * k + 0.1, 0, 0 }
		for an in pairs(SIDE) do
			if have["Arm" .. an] then
				P["Shoulder" .. an] = { P["Shoulder" .. an][1] + 1.2 * k, 0, P["Shoulder" .. an][3] }
			end
		end
	elseif action == "Lost" then
		-- searching about for who it lost
		P.Neck = { P.Neck[1], math.sin(T * 2.2) * 1.0, P.Neck[3] }
	elseif action == "Stumble" then
		-- writhing, heaving itself forward
		P.Waist = { -1.05 + math.sin(T * 9) * 0.12, math.sin(T * 6) * 0.25, math.sin(T * 7) * 0.35 }
		P.Jaw = { 0.5 + math.sin(T * 13) * 0.3, 0, 0 }
		rootY = math.abs(math.sin(T * 5)) * 0.4
	elseif action == "Collapse" or action == "Dead" or action == "Fade" then
		-- in a heap: everything limp, the skull on the stone, jaw hanging
		for _, n in ipairs(JOINTS) do
			P[n] = { 0, 0, 0 }
		end
		P.Neck = { -0.5, 0.4, 0.3 }
		P.Jaw = { 0.55, 0, 0 }
		P.ShoulderL = { 0.6, 0, -0.5 }
		P.ShoulderR = { 0.4, 0, 0.6 }
	end
	return P, rootY
end

--// THE TRUE FORM: EACH FRAME -----------------------------------
local tracked = {} -- [model] = state

local function track(m)
	if tracked[m] then
		return
	end
	local r = m:WaitForChild("HumanoidRootPart", 5)
	if not r or not m.Parent then
		return
	end
	local st = {
		root = r,
		lastPos = r.Position,
		speed = 0,
		phase = 0,
		stepAcc = 0,
		nextTwitch = 0,
		twitchEnd = 0,
		twitch = { 0, 0, 0 },
		cur = {},
		curY = 0,
		motors = {},
		lastStepSign = 0,
	}
	tracked[m] = st
	-- one-off sounds when it changes what it's doing
	st.conn = m:GetAttributeChangedSignal("Action"):Connect(function()
		local a = m:GetAttribute("Action")
		if a == "Collapse" then
			sound(SOUNDS.collapse, r)
			sound(SOUNDS.thud, r)
		elseif a == "Fade" then
			local parts = {}
			for _, p in ipairs(m:GetDescendants()) do
				if p:IsA("BasePart") then
					table.insert(parts, p)
				end
			end
			fadeOut(parts, FADE_TIME)
		end
	end)
end

local function untrack(m)
	local st = tracked[m]
	if not st then
		return
	end
	tracked[m] = nil
	if st.conn then
		st.conn:Disconnect()
	end
	for _, s in ipairs({ st.rattle, st.breath }) do
		if s then
			s:Destroy()
		end
	end
end

local function stepTrueForm(m, st, dt)
	local r = st.root
	if not st.rattle then
		st.rattle = sound(SOUNDS.rattle, r, 1, true)
		st.breath = sound(SOUNDS.breath, r, 1, true)
		st.rattle:Play()
		st.breath:Play()
		for _, j in ipairs(m:GetDescendants()) do
			if j:IsA("Motor6D") then
				st.motors[j.Name] = j
			end
		end
	end
	local action = m:GetAttribute("Action")
	local dead = action == "Collapse" or action == "Dead" or action == "Fade"
	st.rattle.Volume = dead and 0 or SOUNDS.rattle[2] * (0.25 + math.clamp(st.speed / 10, 0, 1))
	st.breath.Volume = dead and 0 or SOUNDS.breath[2]

	local P, rootY = targetPose(m, st, dt)
	local k = 1 - math.exp(-dt * 14)
	for name, want in pairs(P) do
		local c = st.cur[name] or { 0, 0, 0 }
		c = { c[1] + (want[1] - c[1]) * k, c[2] + (want[2] - c[2]) * k, c[3] + (want[3] - c[3]) * k }
		st.cur[name] = c
		local j = st.motors[name]
		if j then
			if name == "Root" then
				st.curY += (rootY - st.curY) * k
				j.Transform = CFrame.new(0, st.curY, 0) * CFrame.Angles(c[1], c[2], c[3])
			else
				j.Transform = CFrame.Angles(c[1], c[2], c[3])
			end
		end
	end

	-- bone footsteps on each stride (or the drag of it hauling itself along)
	if not dead and st.speed > 1 then
		local sign = math.sin(st.phase) >= 0 and 1 or -1
		if sign ~= st.lastStepSign then
			st.lastStepSign = sign
			local have = MimicModel.limbSet(m:GetAttribute("Limbs"))
			local legs = (have.LegL and 1 or 0) + (have.LegR and 1 or 0)
			if legs == 2 then
				sound(SOUNDS.boneStep, r, 1, false, STEP_HEARING + 20)
				sound(SOUNDS.boneKnock, r, 1, false, STEP_HEARING)
			else
				sound(SOUNDS.drag, r, 1, false, STEP_HEARING)
				sound(SOUNDS.boneKnock, r, 1.3, false, STEP_HEARING)
			end
		end
	end
end

local function stepDisguise(m, st, moved)
	-- an ordinary player's footsteps
	st.stepAcc += moved
	local stride = st.speed > 15 and DISGUISE_STEP_RUN or DISGUISE_STEP
	if st.speed > 1 and st.stepAcc >= stride then
		st.stepAcc = 0
		local run = st.speed > 15
		sound(rng:NextNumber() < 0.5 and SOUNDS.step or SOUNDS.step2, st.root, run and 1.7 or 1, false, STEP_HEARING)
	end
end

RunService.Stepped:Connect(function(_, dt)
	for m, st in pairs(tracked) do
		if not m.Parent or not st.root.Parent then
			untrack(m)
			continue
		end
		local pos = st.root.Position
		local moved = flat(pos - st.lastPos).Magnitude
		st.lastPos = pos
		if moved > 6 then
			moved = 0 -- (it was moved somewhere, not walked)
		end
		st.speed += (moved / math.max(dt, 1 / 240) - st.speed) * math.min(1, dt * 8)
		if m:GetAttribute("Form") == "True" then
			stepTrueForm(m, st, dt)
		else
			stepDisguise(m, st, moved)
		end
	end
end)

CollectionService:GetInstanceAddedSignal("Mimic"):Connect(function(m)
	task.spawn(track, m)
end)
CollectionService:GetInstanceRemovedSignal("Mimic"):Connect(untrack)
for _, m in ipairs(CollectionService:GetTagged("Mimic")) do
	task.spawn(track, m)
end

--// EVENTS FROM THE SERVER --------------------------------------
local flying = {} -- [id] = thrown limb

local function reveal(msg)
	local pos = msg.pos
	soundAt(SOUNDS.crack, pos)
	soundAt(SOUNDS.crack2, pos)
	soundAt(SOUNDS.sting, pos + Vector3.new(0, 4, 0))
	-- scraps of the body it wore, flung off it
	local scraps = {}
	for _ = 1, 18 do
		local s = R(0.25, 0.7)
		local p = Instance.new("Part")
		p.Name = "MimicScrap"
		p.Size = Vector3.new(s, s * R(0.3, 0.8), s * R(0.6, 1.2))
		p.Color = SCRAP_COLORS[rng:NextInteger(1, #SCRAP_COLORS)]
		p.Material = Enum.Material.SmoothPlastic
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CFrame = CFrame.new(pos + Vector3.new(R(-1, 1), R(1, 5), R(-1, 1)))
		p.Parent = workspace
		table.insert(scraps, { p = p, v = Vector3.new(R(-1, 1), R(0.4, 1.2), R(-1, 1)).Unit * R(14, 30), spin = Vector3.new(R(-9, 9), R(-9, 9), R(-9, 9)) })
		Debris:AddItem(p, 4)
	end
	local floorY = pos.Y - 3
	local t0 = os.clock()
	local conn
	conn = RunService.RenderStepped:Connect(function(dt)
		local k = os.clock() - t0
		for _, s in ipairs(scraps) do
			if s.p.Parent then
				s.v += Vector3.new(0, -workspace.Gravity * 0.5 * dt, 0)
				local nxt = s.p.Position + s.v * dt
				if nxt.Y < floorY + 0.15 then
					nxt = Vector3.new(nxt.X, floorY + 0.15, nxt.Z)
					s.v = Vector3.zero
				end
				local turn = s.v.Magnitude > 0 and CFrame.Angles(s.spin.X * dt, s.spin.Y * dt, s.spin.Z * dt) or CFrame.new()
				s.p.CFrame = CFrame.new(nxt) * s.p.CFrame.Rotation * turn
				if k > 2.5 then
					s.p.Transparency = math.clamp((k - 2.5) / 1.2, 0, 1)
				end
			end
		end
		if k > 4 then
			conn:Disconnect()
		end
	end)
	-- a puff of bone dust
	local a = Instance.new("Attachment")
	a.WorldPosition = pos + Vector3.new(0, 4, 0)
	a.Parent = workspace.Terrain
	local e = Instance.new("ParticleEmitter")
	e.Texture = "rbxasset://textures/particles/smoke_main.dds"
	e.Color = ColorSequence.new(Color3.fromRGB(200, 192, 172))
	e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.55), NumberSequenceKeypoint.new(1, 1) })
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 2), NumberSequenceKeypoint.new(1, 6) })
	e.Lifetime = NumberRange.new(1, 2)
	e.Speed = NumberRange.new(4, 10)
	e.SpreadAngle = Vector2.new(180, 180)
	e.Drag = 3
	e.LightInfluence = 1
	e.Enabled = false
	e.Parent = a
	e:Emit(26)
	Debris:AddItem(a, 3)
	-- the shake (hardest for the one it picked)
	local me = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	if me then
		local d = (me.Position - pos).Magnitude
		if msg.userId == player.UserId then
			shake(REVEAL_SHAKE, 0.6)
		elseif d < REVEAL_SHAKE_RANGE then
			shake(REVEAL_SHAKE * 0.5 * (1 - d / REVEAL_SHAKE_RANGE), 0.5)
		end
	end
end

local function windUp()
	local m = findMimic()
	local r = m and m:FindFirstChild("HumanoidRootPart")
	if r then
		sound(SOUNDS.warn, r)
		sound(SOUNDS.warn2, r)
	end
end

local function throw(msg)
	local m = findMimic()
	if not m then
		return
	end
	-- a copy of the limb, from where it is on the body right now, flying along the server's line
	local parts = {}
	for _, p in ipairs(MimicModel.limbParts(m, msg.limb)) do
		local c = p:Clone()
		for _, d in ipairs(c:GetDescendants()) do
			if d:IsA("JointInstance") or d:IsA("WeldConstraint") then
				d:Destroy()
			end
		end
		c.Anchored = true
		c.CanCollide = false
		c.CanQuery = false
		c.CanTouch = false
		c.Transparency = 0
		c.LocalTransparencyModifier = 0
		table.insert(parts, c)
	end
	if #parts == 0 then
		return
	end
	local centre = MimicModel.centre(parts)
	local rel = {}
	for i, c in ipairs(parts) do
		rel[i] = CFrame.new(centre):Inverse() * c.CFrame
		c.Parent = workspace
	end
	local axis = msg.dir:Cross(Vector3.yAxis)
	axis = axis.Magnitude > 0.01 and axis.Unit or Vector3.xAxis
	local f = { parts = parts, rel = rel, msg = msg, axis = axis, landed = false }
	flying[msg.id] = f
	sound(SOUNDS.whoosh, parts[1])
	f.conn = RunService.RenderStepped:Connect(function()
		if f.landed then
			return
		end
		local t = workspace:GetServerTimeNow() - msg.t0
		local d = math.min(t * msg.speed, msg.dist)
		local spin = CFrame.fromAxisAngle(axis, t * LIMB_SPIN)
		local at = CFrame.new(msg.from + msg.dir * d) * spin
		for i, c in ipairs(parts) do
			c.CFrame = at * rel[i]
		end
		if t > msg.dist / msg.speed + 2 then
			f.conn:Disconnect() -- (never heard where it landed: just leave it)
		end
	end)
	-- (it's gone whatever happens)
	task.delay(msg.dist / msg.speed + 2 + LIMB_LINGER + 1.5, function()
		for _, c in ipairs(parts) do
			c:Destroy()
		end
		flying[msg.id] = nil
	end)
end

local fallParams = RaycastParams.new()
fallParams.FilterType = Enum.RaycastFilterType.Exclude
fallParams.RespectCanCollide = true

local function land(msg)
	local f = flying[msg.id]
	if msg.userId then
		soundAt(SOUNDS.hit, msg.pos)
		soundAt(SOUNDS.hit2, msg.pos)
		if msg.userId == player.UserId then
			shake(HIT_SHAKE, 0.35)
		end
	else
		soundAt(SOUNDS.clatter, msg.pos)
		soundAt(SOUNDS.crack2, msg.pos, 0.5)
	end
	if not f then
		return
	end
	f.landed = true
	if f.conn then
		f.conn:Disconnect()
	end
	-- drops to the floor and lies there, then fades
	local skip = { findMimic() }
	for _, plr in ipairs(Players:GetPlayers()) do
		table.insert(skip, plr.Character)
	end
	for _, c in ipairs(f.parts) do
		table.insert(skip, c)
	end
	fallParams.FilterDescendantsInstances = skip
	local hit = workspace:Raycast(msg.pos, Vector3.new(0, -30, 0), fallParams)
	local floor = hit and hit.Position or (msg.pos - Vector3.new(0, 3, 0))
	local from = CFrame.new(msg.pos) * CFrame.fromAxisAngle(f.axis, R(0, 6.28))
	local to = CFrame.new(floor + Vector3.new(0, 0.5, 0)) * CFrame.Angles(0, R(0, 6.28), 0) * CFrame.Angles(math.pi / 2, 0, 0)
	local t0 = os.clock()
	local conn
	conn = RunService.RenderStepped:Connect(function()
		local k = math.clamp((os.clock() - t0) / 0.35, 0, 1)
		local at = from:Lerp(to, k * k)
		for i, c in ipairs(f.parts) do
			if c.Parent then
				c.CFrame = at * f.rel[i]
			end
		end
		if k >= 1 then
			conn:Disconnect()
		end
	end)
	task.delay(LIMB_LINGER, function()
		fadeOut(f.parts, 1)
	end)
end

event.OnClientEvent:Connect(function(msg)
	if typeof(msg) ~= "table" then
		return
	end
	if msg.kind == "Reveal" and typeof(msg.pos) == "Vector3" then
		reveal(msg)
	elseif msg.kind == "WindUp" then
		windUp()
	elseif msg.kind == "Throw" and typeof(msg.from) == "Vector3" and typeof(msg.dir) == "Vector3" then
		throw(msg)
	elseif msg.kind == "Land" and typeof(msg.pos) == "Vector3" then
		land(msg)
	end
end)
