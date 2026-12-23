--[[
	AsperVisions: the things that aren't there. One function each; AsperClient runs them after he has shown himself.
	------------------------------------------------------------
	ModuleScript in ReplicatedStorage, client only: everything made here exists on one screen, can't be touched, and is gone when
	the vision ends or is cut short (`v.box` is destroyed). To add one: a function here and its name in AsperConfig.VISION.TIERS.

	v (made by AsperClient): level 1-5, length (seconds), rng, box (Folder), fx (table of what the screen should do: fov, sway, dark, drain, torch 1-0),
	  on() is it still going, sleep(seconds) > on(), spot(near, far, angle) > a place in sight { pos, dir, half, height },
	  sees(position) > dot of where you look (nil: rock in the way), eye() > camera position, blink(seconds) black for a moment,
	  startle(0-1) your heart and your eyes jump, lamp(rig, brightness, range) > attachment, light (so his face can be read)

	WHO IS IN THEM. Nobody real is ever shown hurt. "Teammate" is a copy of a body already in this game, only standing where it can't be; the
	others are figures with no face, and nobody's.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local A = require(script.Parent:WaitForChild("AsperSound"))
local CreatureRig = require(script.Parent:WaitForChild("CreatureRig"))
local player = Players.LocalPlayer
local kit = ReplicatedStorage:WaitForChild("DeepKit")

local V = {}
local RunService = game:GetService("RunService")
local UP = Vector3.yAxis
local function flat(d)
	return Vector3.new(d.X, 0, d.Z)
end
local function ahead()
	return flat(workspace.CurrentCamera.CFrame.LookVector).Unit
end

-- somebody: a black shape with no face (AsperKit, assets/Asper/source/nobody.py), or given a character a copy of that body as it stood just now
local function figure(v, char)
	local m, root, height
	if char then
		char.Archivable = true
		m = char:Clone()
		local hum = m and m:FindFirstChildOfClass("Humanoid")
		root = m and m:FindFirstChild("HumanoidRootPart")
		if not hum or not root then
			return nil
		end
		height = hum.RigType == Enum.HumanoidRigType.R6 and 3 or hum.HipHeight + root.Size.Y / 2
		hum.DisplayDistanceType, hum.HealthDisplayType, hum.EvaluateStateMachine = Enum.HumanoidDisplayDistanceType.None, Enum.HumanoidHealthDisplayType.AlwaysOff, false
		for _, d in m:GetDescendants() do
			if d:IsA("LuaSourceContainer") or d:IsA("Sound") or d:IsA("Tool") or d:IsA("BillboardGui") or d:IsA("Light") or d:IsA("ParticleEmitter") or d:IsA("ProximityPrompt") then
				d:Destroy()
			elseif d:IsA("BasePart") then
				d.Anchored, d.CanCollide, d.CanQuery, d.CanTouch, d.LocalTransparencyModifier = true, false, false, false, 0
			end
		end
		for _, t in root:GetTags() do
			root:RemoveTag(t)
		end
	else
		m = Instance.new("Model")
		root = ReplicatedStorage.AsperKit[v.rng:NextNumber() < 0.55 and "NobodyA" or "NobodyB"]:Clone()
		root.Size *= v.rng:NextNumber(0.93, 1.04)
		root.Parent = m
		height = root.Size.Y / 2
	end
	m.Name = "Nobody"
	m.PrimaryPart = root
	m.Parent = v.box
	return { model = m, height = height, root = root }
end

-- feet on `pos`, facing `at` (turn = degrees away from it)
local function stand(f, pos, at, turn)
	local d = Vector3.new(at.X - pos.X, 0, at.Z - pos.Z)
	f.cf = CFrame.lookAlong(pos + Vector3.new(0, f.height, 0), d.Magnitude > 0.1 and d or Vector3.zAxis) * CFrame.Angles(0, math.rad(turn or 0), 0)
	f.model:PivotTo(f.cf)
end

local function gone(f)
	f.model:Destroy()
	f.dead = true
end

-- A. somebody at the end of the passage. Not when you get there
function V.Silhouette(v)
	local list = {}
	for i = 1, v.level >= 2 and 2 or 1 do
		local s, f = v.spot(18 + 6 * i, 44, 60), figure(v)
		if s and f then
			stand(f, s.pos, v.eye())
			table.insert(list, { f, s.pos })
		end
	end
	if list[1] then
		A.play("Tingle")
		v.startle(0.4)
		A.play("Voice", list[1][1].root, { volume = 0.6, muffled = 0.5 })
	end
	while v.sleep(0.05) do
		for _, e in list do
			if not e[1].dead and (e[2] - v.eye()).Magnitude < 15 then
				v.blink(0.06)
				gone(e[1])
				A.play("Sting", nil, { volume = 0.9 })
				v.startle(0.8)
			end
		end
	end
end

-- D. something crosses the corner of your eye
function V.Movement(v)
	while v.on() do
		local look = workspace.CurrentCamera.CFrame.LookVector
		local best
		for _ = 1, 20 do
			local s = v.spot(8, 26, 180)
			local d = s and v.sees(s.pos + Vector3.new(0, 2, 0))
			if d and d < 0.8 and d > 0.35 then
				best = s
				break
			end
		end
		if best then
			local rig = CreatureRig.new("Observer", v.box)
			rig:play("Scurry")
			A.play("Slap", best.pos + Vector3.new(0, 1, 0), { volume = 2 })
			A.play("Skitter", best.pos, { volume = 1.8 })
			v.startle(0.3)
			local dir = Vector3.new(look.Z, 0, -look.X).Unit * (v.rng:NextNumber() < 0.5 and 1 or -1)
			local t0 = os.clock()
			while os.clock() - t0 < 0.42 and v.on() do
				local dt = game:GetService("RunService").RenderStepped:Wait()
				rig:step(dt, CFrame.lookAlong(best.pos + dir * ((os.clock() - t0) * 17 - 3.5), dir))
				if (v.sees(best.pos + Vector3.new(0, 1.5, 0)) or 1) > 0.93 then
					break -- (looked straight at it: there is nothing)
				end
			end
			rig:destroy()
		end
		if not v.sleep(v.rng:NextNumber(0.7, 1.7)) then
			break
		end
	end
end

-- H. somebody you know calls you. It isn't quite a voice
function V.Voice(v)
	for i = 1, v.level >= 2 and 3 or 2 do
		local back = -workspace.CurrentCamera.CFrame.LookVector
		A.play("Voice", v.eye() + Vector3.new(back.X, 0, back.Z).Unit * (15 - 4 * i) + Vector3.new(v.rng:NextNumber(-5, 5), 0, v.rng:NextNumber(-5, 5)), { muffled = 0.75 - 0.25 * i, speed = 1 - 0.05 * i })
		if not v.sleep(v.length / 3) then
			return
		end
	end
	A.play("Whisper", v.eye() - workspace.CurrentCamera.CFrame.LookVector * 1.5, { volume = 1.1 })
	v.sleep(v.length / 3)
end

-- J. bare feet behind you, at your pace. They stop when they've caught up
function V.Steps(v)
	local n = 5 + v.level
	for i = 1, n do
		local look = workspace.CurrentCamera.CFrame.LookVector
		local back = -Vector3.new(look.X, 0, look.Z).Unit
		local side = Vector3.new(-back.Z, 0, back.X) * (i % 2 == 0 and 0.5 or -0.5)
		A.play("Slap", v.eye() + back * math.max(1.6, 15 * (1 - i / n)) + side - Vector3.new(0, 4.4, 0), { volume = 0.9 + 0.5 * i / n })
		if not v.sleep(v.length * 0.62 / n * v.rng:NextNumber(0.85, 1.15)) then
			return
		end
	end
	v.fx.sway = 0
	if v.sleep(0.9) then
		local look = workspace.CurrentCamera.CFrame.LookVector
		A.play("Breath", v.eye() - look * 1.2, { volume = 1.2 })
		if v.sleep(1.3) then
			A.play("Gasp", v.eye() - look * 0.8, { volume = 1.8 })
			v.startle(0.8)
			v.sleep(0.8)
		end
	end
end

-- K. your light gutters. Every time it catches again there is somebody there, and they're nearer
function V.Gutter(v)
	local s = v.spot(16, 30, 40)
	local f = s and figure(v)
	if not f then
		return
	end
	f.model.Parent = nil
	local times = 3
	for i = 1, times do
		v.fx.torch, v.fx.dark = 0, 1
		A.play("Skitter", s.pos + Vector3.new(0, 0.5, 0), { volume = 0.9 })
		if not v.sleep(v.length * 0.16) then
			break
		end
		local toYou = Vector3.new(v.eye().X - s.pos.X, 0, v.eye().Z - s.pos.Z)
		local at = s.pos + toYou * ({ 0, 0.4, 0.72 })[i]
		if v.sees(at + Vector3.new(0, 4, 0)) then -- (never inside the rock)
			f.model.Parent = v.box
			stand(f, at, v.eye())
		end
		A.play("Bones", f.root, { volume = 0.9 + 0.3 * i })
		A.play(i == times and "Appear" or "Tingle", nil, { volume = 0.6 + 0.15 * i })
		v.startle(0.3 * i)
		v.fx.torch, v.fx.dark = 0.75, 0.15
		if not v.sleep(v.length * (i == times and 0.1 or 0.14)) then
			break
		end
		f.model.Parent = nil
	end
	v.fx.torch, v.fx.dark = 0, 1
	v.sleep(0.5)
	gone(f)
	v.fx.torch, v.fx.dark = 0.9, 0.1
end

-- F. a teammate, where they can't be, looking at the wall. Alone down here, it's you
function V.Teammate(v)
	local chars = {}
	for _, p in Players:GetPlayers() do
		if p ~= player and p.Character and not p.Character:GetAttribute("Downed") then
			table.insert(chars, p.Character)
		end
	end
	local f, s = figure(v, chars[v.rng:NextInteger(1, math.max(1, #chars))] or player.Character), v.spot(13, 30, 50)
	if not f or not s then
		return
	end
	stand(f, s.pos, v.eye(), v.rng:NextNumber() < 0.5 and 180 or 95)
	if v.level >= 2 then
		A.play("Voice", f.root, { volume = 0.7, muffled = 0.4 })
	end
	local turned = false
	while v.sleep(0.05) do
		local d = (s.pos - v.eye()).Magnitude
		if not turned and (d < 14 or os.clock() - v.t0 > v.length * 0.7) then
			turned = true
			stand(f, s.pos, v.eye()) -- (it doesn't turn. It is facing you)
			A.play("Bones", f.root, { volume = 1.6 })
			A.play("Sting", nil, { volume = 0.8 })
			v.startle(0.7)
		elseif turned and d < 9 then
			break
		end
	end
	v.blink(0.08)
end

-- E. a body where bodies don't go: upside down against the roof
function V.Hanging(v)
	local s, f = v.spot(11, 26, 45), figure(v)
	if not s or not f then
		return
	end
	local d = Vector3.new(v.eye().X - s.pos.X, 0, v.eye().Z - s.pos.Z)
	local base = CFrame.lookAlong(s.pos + Vector3.new(0, s.height - f.height + 0.4, 0), d) * CFrame.Angles(0, 0, math.pi)
	A.play("Sting", nil, { volume = 0.7 })
	v.startle(0.6)
	local creak = 0
	while v.sleep(0.03) do
		local t = os.clock() - v.t0
		if t > creak then
			creak = t + v.rng:NextNumber(1.2, 2)
			A.play("Creak", f.root, { volume = 1.3 })
		end
		f.model:PivotTo(base * CFrame.Angles(0, math.rad(4) * math.sin(t * 1.3), math.rad(3) * math.sin(t * 0.9)))
		if (s.pos - v.eye()).Magnitude < 8 then
			break
		end
	end
	A.play("Bones", s.pos + Vector3.new(0, 4, 0), { volume = 2 })
	A.play("Sting", nil, { volume = 0.9 })
	v.blink(0.1)
end

local function stone(v, piece, cf)
	local p = kit[piece]:Clone()
	p.CFrame = cf * CFrame.new(-p.PivotOffset.Position)
	p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch = true, false, false, false
	p.Parent = v.box
	return p
end

-- B. the way you were going has been a wall for two hundred years. And there is a face in it
function V.WrongWalls(v)
	local s = v.spot(12, 30, 40)
	if not s then
		return
	end
	local toward = v.eye() - s.pos
	local n = s.dir * (s.dir:Dot(toward) > 0 and 1 or -1)
	local face = CFrame.lookAlong(s.pos, n)
	local wall = {}
	for i = -1, 1 do
		table.insert(wall, stone(v, i % 2 == 0 and "WallCut1" or "WallCut2", face * CFrame.new(i * 7.4, -1, 0)))
	end
	table.insert(wall, stone(v, ({ "FaceA", "FaceB", "FaceC", "FaceD", "FaceE" })[v.rng:NextInteger(1, 5)], face * CFrame.new(0, -0.4, -0.9)))
	A.play("Scrape", s.pos + Vector3.new(0, 3, 0), { volume = 0.8, speed = 0.7 })
	while v.sleep(0.05) do
		local d = v.sees(s.pos + Vector3.new(0, 3, 0))
		if (s.pos - v.eye()).Magnitude < 9 or (os.clock() - v.t0 > 1.5 and (d or 1) < 0.2) then
			break -- (looked away, or put out a hand)
		end
	end
	A.play("Scrape", s.pos + Vector3.new(0, 3, 0), { volume = 0.5, speed = 0.55 })
end

-- C. the tunnel draws out, and out; then it closes on you
function V.Stretch(v)
	local t0, L = os.clock(), v.length
	A.play("Scrape", v.eye(), { volume = 0.5, speed = 0.42 })
	while v.sleep(0) do
		local u = (os.clock() - t0) / L
		if u < 0.55 then
			local k = u / 0.55
			v.fx.fov = (28 + 5 * v.level) * k * k
		elseif u < 0.62 then
			v.fx.fov = (28 + 5 * v.level) * (1 - (u - 0.55) / 0.07) - 34 * (u - 0.55) / 0.07
		else
			v.fx.fov = -34 * (1 - (u - 0.62) / 0.38)
		end
		v.fx.sway = 1.2 * math.min(1, u * 3)
	end
end

-- I. people down the passage, waiting, their backs to you. One after another something takes them, straight down into the floor
function V.Taken(v)
	local list = {}
	for i = 1, 2 + math.min(3, v.level - 1) do
		local s, f = v.spot(11 + 3 * i, 20 + 5 * i, 50), figure(v)
		if s and f then
			local side = Vector3.new(-s.dir.Z, 0, s.dir.X) * v.rng:NextNumber(-0.5, 0.5) * s.half
			stand(f, s.pos + side, v.eye(), 180)
			table.insert(list, f)
		elseif f then
			gone(f)
		end
	end
	if not v.sleep(v.length * 0.3) then
		return
	end
	for i, f in list do
		if i == #list then
			stand(f, f.cf.Position - Vector3.new(0, f.height, 0), v.eye()) -- (the last one knows you're there)
			A.play("Voice", f.root, { muffled = 0.2 })
			if not v.sleep(0.9) then
				return
			end
		end
		A.play("Bones", f.root, { volume = 0.9 })
		A.play("Slap", f.root, { volume = 2.2, speed = 0.7 })
		A.play("Sting", nil, { volume = i == #list and 1.1 or 0.55 })
		v.startle(i == #list and 1 or 0.4)
		local from = f.cf
		local t0 = os.clock()
		while os.clock() - t0 < 0.32 do
			if not v.sleep(0) then
				return
			end
			local k = ((os.clock() - t0) / 0.32) ^ 2
			f.model:PivotTo(from * CFrame.new(math.sin(k * 30) * 0.15, -7 * k, 0) * CFrame.Angles(0.5 * k, 0, 0.3 * k))
		end
		gone(f)
		if not v.sleep(math.max(0.35, v.length * 0.55 / #list - 0.4)) then
			return
		end
	end
end

-- G. there is no tunnel. There never was: only pillars, going on for ever, and everyone who ever came down here standing between them
function V.Hall(v)
	local draw = workspace:FindFirstChild("DeepDraw")
	if not draw then
		return
	end
	local origin = ReplicatedStorage:GetAttribute("DeepOrigin")
	local eye = v.eye()
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local floor = root and root.Position.Y - 3 or eye.Y - 4.9
	v.blink(0.16)
	draw.Parent = nil -- (DeepClient goes on filling it meanwhile: nothing is lost)
	v.undo = function()
		if draw and ReplicatedStorage:GetAttribute("DeepOrigin") == origin then
			draw.Parent = workspace
		end
	end
	local ground = Instance.new("Part")
	ground.Anchored, ground.CanCollide, ground.CanQuery, ground.CanTouch, ground.CastShadow = true, false, false, false, false
	ground.Size, ground.Position = Vector3.new(400, 0.4, 400), Vector3.new(eye.X, floor - 0.2, eye.Z)
	ground.Color, ground.Material, ground.MaterialVariant = Color3.fromRGB(17, 20, 19), Enum.Material.SmoothPlastic, "DeepWater"
	ground.Parent = v.box
	local n = 0
	for x = -4, 4 do
		for z = -4, 4 do
			if x ~= 0 or z ~= 0 then
				local p = kit[(x + z) % 2 == 0 and "PillarA" or "PillarB"]:Clone()
				p.Size *= Vector3.new(0.8, 3.2, 0.8)
				p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
				p.CFrame = CFrame.new(eye.X + x * 13, floor + p.Size.Y / 2 - 1, eye.Z + z * 13) * CFrame.Angles(0, (x * 7 + z * 3) % 4 * math.pi / 2, 0)
				p.Parent = v.box
				n += 1
			end
		end
	end
	local crowd = {}
	for i = 1, 6 + 2 * v.level do
		local f = figure(v)
		if f then
			local a = i * 2.4
			table.insert(crowd, { f, a, 20 + (i % 4) * 6 })
			stand(f, Vector3.new(eye.X + math.cos(a) * crowd[i][3], floor, eye.Z + math.sin(a) * crowd[i][3]), eye)
		end
	end
	local steps = 3
	for k = 1, steps do
		if not v.sleep(v.length / (steps + 1)) then
			return
		end
		v.blink(0.12)
		A.play(k == steps and "Appear" or "Sting", nil, { volume = 0.5 + 0.15 * k })
		v.startle(0.3 * k)
		eye = v.eye()
		for _, e in crowd do -- (nearer every time it's dark)
			local r = math.max(5.5, e[3] * (1 - 0.26 * k))
			stand(e[1], Vector3.new(eye.X + math.cos(e[2]) * r, floor, eye.Z + math.sin(e[2]) * r), eye)
		end
	end
	v.sleep(v.length / (steps + 1))
	v.blink(0.2)
end

-- L. he comes. All the way, on all fours, and he doesn't stop: he goes through you and on
function V.Charge(v)
	local s = v.spot(26, 44, 35)
	if not s then
		return
	end
	local rig = CreatureRig.new("Asper", v.box)
	local at = v.lamp(rig, 1, 11)
	rig:play("Still")
	A.play("Appear", s.pos + UP * 4, { volume = 1.2 })
	v.startle(0.8)
	local pos, dir = s.pos, flat(v.eye() - s.pos).Unit
	local t0, run, beat = os.clock(), 0, 0
	while v.sleep(0) and os.clock() - t0 < 5 do
		local dt = math.min(0.1, RunService.RenderStepped:Wait())
		local to = flat(v.eye() - pos)
		dir = to.Magnitude > 0.5 and to.Unit or dir
		if os.clock() - t0 > 1.3 then
			if run == 0 then
				rig:play("CrawlFast", { fade = 0.15 })
				A.play("Growl", rig.mesh, { volume = 2.2, speed = 1.5 })
				v.fx.torch = 0.6
			end
			local move = 31 * dt
			run += move
			local floor = v.eye().Y - 4.9
			pos = Vector3.new(pos.X, pos.Y + (floor - pos.Y) * math.min(1, 3 * move / math.max(1, to.Magnitude)), pos.Z) + dir * math.min(move, to.Magnitude)
			if math.floor(run / 3.7) ~= beat then
				beat = math.floor(run / 3.7)
				A.play("Slap", pos + UP, { volume = 2.4 })
			end
			if to.Magnitude < 7 then
				break
			end
		end
		rig:step(dt, CFrame.lookAlong(pos, dir), run > 0 and run / 7.4 % 1 or nil)
		at.WorldPosition = rig:point("Head") + dir * 1.8
	end
	rig:destroy()
	if not v.on() then
		return
	end
	A.play("Reveal", nil, { volume = 0.9 })
	v.startle(1)
	v.blink(0.3)
	v.fx.torch = 0
	for i = 1, 5 do -- (and away, behind you)
		if not v.sleep(0.13) then
			return
		end
		A.play("Slap", v.eye() + dir * (3 + i * 5) - UP * 4, { volume = 1.9 - 0.3 * i })
	end
	v.sleep(0.7)
	v.fx.torch = 0.9
end

-- M. there's breath on the back of your neck. Whenever you turn round
function V.Shoulder(v)
	local from = ahead()
	local waited, breath = 0, 0
	while v.sleep(0.05) do
		waited += 0.05
		if waited > breath then
			breath = waited + 1.5
			A.play("Breath", v.eye() - ahead() * 1.4, { volume = 1.3 + 0.12 * waited })
		end
		v.fx.dark = math.min(0.3, 0.06 * waited)
		if ahead():Dot(from) < -0.2 or waited > v.length * 0.7 then
			break
		end
	end
	if not v.on() then
		return
	end
	local d = ahead()
	local feet = v.eye() + d * 5 - UP * 4.9
	if v.sees(v.eye() + d * 5.6) then
		local rig = CreatureRig.new("Asper", v.box)
		local at = v.lamp(rig, 1.9, 9)
		rig:play("PoseStill", { at = 0.4 })
		rig.gaze, rig.quick, rig.neck = v.eye(), 30, 1.2
		v.fx.dark = 0
		A.play("Reveal", nil, { volume = 0.95 })
		v.startle(1)
		local t0 = os.clock()
		while os.clock() - t0 < 0.7 and v.on() do
			local k = (os.clock() - t0) / 0.7
			rig:step(math.min(0.1, RunService.RenderStepped:Wait()), CFrame.lookAlong(feet - d * 1.8 * k * k, -d))
			at.WorldPosition = rig:point("Head") - d * 1.6
		end
		rig:destroy()
		v.blink(0.35)
	else
		A.play("Sting") -- (a wall there: nothing at all)
		v.startle(0.7)
	end
end

-- N. your light's gone, and there are eyes. More of them. They're all looking the same way
function V.Eyes(v)
	v.fx.torch, v.fx.sway = 0, 0.2
	local pairs_ = {}
	for i = 1, 5 + 2 * v.level do
		if not v.sleep(v.length * 0.42 / (5 + 2 * v.level)) then
			return
		end
		local s = v.spot(7, 26, 75)
		if s then
			local pos = s.pos + Vector3.new(v.rng:NextNumber(-1.5, 1.5), v.rng:NextNumber(1.2, 6), v.rng:NextNumber(-1.5, 1.5))
			if v.sees(pos) then
				local two = {}
				for k = -1, 1, 2 do
					local e = Instance.new("Part")
					e.Shape, e.Material, e.Color = Enum.PartType.Ball, Enum.Material.Neon, Color3.fromRGB(240, 236, 222)
					e.Size = Vector3.one * 0.13
					e.Anchored, e.CanCollide, e.CanQuery, e.CanTouch, e.CastShadow = true, false, false, false, false
					e.Parent = v.box
					two[k] = e
				end
				table.insert(pairs_, { two, pos })
				A.play(i % 3 == 0 and "Whisper" or "Mask", pos, { volume = 1.1 })
			end
		end
		for _, p in pairs_ do
			local r = CFrame.lookAt(p[2], v.eye()).RightVector * 0.3
			p[1][-1].Position, p[1][1].Position = p[2] - r, p[2] + r
		end
	end
	for step = 1, 3 do
		if not v.sleep(v.length * 0.12) then
			return
		end
		A.play("Skitter", v.eye() + ahead() * 7, { volume = 1.1 + 0.3 * step })
		for _, p in pairs_ do
			p[2] = p[2]:Lerp(v.eye() + (p[2] - v.eye()).Unit * 4, 0.36)
			local r = CFrame.lookAt(p[2], v.eye()).RightVector * 0.3
			p[1][-1].Position, p[1][1].Position = p[2] - r, p[2] + r
		end
	end
	if not v.sleep(0.6) then
		return
	end
	v.box:ClearAllChildren()
	if v.sleep(0.9) then -- (nothing. And then the light)
		A.play("Shriek", nil, { volume = 0.8 })
		v.startle(1)
		v.fx.torch = 0.9
		v.sleep(0.8)
	end
end

-- O. he has them round him in a ring, like children being read to. They hear you
function V.Choir(v)
	local s = v.spot(14, 26, 35)
	if not s then
		return
	end
	local dir = flat(v.eye() - s.pos).Unit
	local him = CreatureRig.new("Asper", v.box)
	local at = v.lamp(him, 1.1, 13)
	him:play("Idle")
	local ring = {}
	local n, r = 5, math.min(3.6, s.half * 0.75)
	for i = 1, n do
		local a = math.rad(-80 + 160 * (i - 1) / (n - 1))
		local out = CFrame.Angles(0, a, 0):VectorToWorldSpace(dir)
		local rig = CreatureRig.new("Observer", v.box)
		rig:play("Rock", { at = i * 0.31 })
		rig.neck = 1.5
		table.insert(ring, { rig, CFrame.lookAlong(s.pos + out * r, -out), v.rng:NextNumber(0, 0.25) })
	end
	A.play("Whisper", s.pos + UP * 4, { volume = 1.6 })
	A.play("Whimper", s.pos + UP * 2, { volume = 1.2 })
	local t0, heard = os.clock(), nil
	while v.on() do
		local dt = math.min(0.1, RunService.RenderStepped:Wait())
		local t = os.clock() - t0
		if not heard and (t > v.length * 0.5 or flat(v.eye() - s.pos).Magnitude < 11) then
			heard = t
			A.play("Appear", nil, { volume = 1 })
			v.startle(1)
			him.gaze, him.quick, him.neck = v.eye(), 22, 1.2
		end
		for _, x in ring do
			if heard and not x[4] and t > heard + x[3] then
				x[4] = true
				x[1]:play("Snap", { at = 0.29, fade = 0.03 })
				A.play("Bones", x[1].mesh, { volume = 1.3 })
			end
			x[1]:step(dt, x[2])
		end
		him:step(dt, CFrame.lookAlong(s.pos, dir))
		at.WorldPosition = him:point("Head") + dir * 1.8
		if t > v.length or (heard and t > heard + 1.7) then
			break
		end
	end
	v.blink(0.25)
	him:destroy()
	for _, x in ring do
		x[1]:destroy()
	end
	A.play("Skitter", s.pos, { volume = 2 })
end

-- P. on the roof, over you, and he's in no hurry
function V.Overhead(v)
	local s = v.spot(14, 28, 40)
	if not s then
		return
	end
	local rig = CreatureRig.new("Asper", v.box)
	local at, light = v.lamp(rig, 0.9, 11)
	rig:play("Ceiling")
	rig.neck = 1.3
	local pos, gone, beat = s.pos + UP * (s.height - 0.15), 0, 0
	local t0 = os.clock()
	while v.sleep(0) and os.clock() - t0 < v.length + 2 do
		local dt = math.min(0.1, RunService.RenderStepped:Wait())
		local to = flat(v.eye() - pos)
		local move = math.min(6.5 * dt, to.Magnitude)
		pos += to.Magnitude > 0.1 and to.Unit * move or Vector3.zero
		pos += UP * (math.max(v.eye().Y + 1.7, pos.Y - 4 * dt) - pos.Y) * (to.Magnitude < 8 and 1 or 0)
		gone += move
		rig.gaze = v.eye()
		rig:step(dt, CFrame.lookAlong(pos, to.Magnitude > 1 and to.Unit or ahead(), -UP), gone / 3 % 1)
		at.WorldPosition = rig:point("Head") - UP * 0.8
		if math.floor(gone / 1.5) ~= beat then
			beat = math.floor(gone / 1.5)
			A.play("Slap", pos, { volume = 1.4 })
			A.play(beat % 2 == 0 and "Scrape" or "Bones", pos, { volume = 0.9 })
		end
		if to.Magnitude < 2.5 then
			break
		end
	end
	if not v.on() then
		rig:destroy()
		return
	end
	A.play("Breath", v.eye() + UP * 1.6, { volume = 2 })
	light.Enabled = false
	v.fx.torch = 0
	v.sleep(1.1)
	rig:destroy()
	A.play("Slap", v.behind and v.behind(4) or v.eye() - ahead() * 4 - UP * 4, { volume = 2.6, speed = 0.7 }) -- (down. Behind you)
	v.sleep(0.6)
	v.fx.torch = 0.9
	v.startle(0.6)
end

return V
