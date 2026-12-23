--[[
	SPINETINGLER - LAYER 2: THE DEEP CATACOMBS (this player's screen)
	------------------------------------------------------------
	LocalScript in StarterPlayerScripts. Draws the stone round the camera from the same seed the server uses (DeepLayout,
	DeepDress; the meshes are ReplicatedStorage.DeepKit), and everything that makes it a place:

	  STONE    pieces are placed DRAW_PER_FRAME at a time and pooled: walking on reuses the ones left behind
	  FACES    the eyes light slowly (an emissive mask in the stone itself, and a small warm light), for everyone
	  THE WELL the capstone breaking and falling in when the countdown ends
	  WATER    one sheet at the water table that follows you: rock hides it wherever the floor is higher
	  AIR      motes that only show in a torch beam, mist over water, grit falling when the roof settles
	  SOUND    no music and nothing made up: real recordings (DeepConfig.SOUNDS) from real places in the tunnels, bent and echoed
	           by the rock itself (DeepSound). One thing sets off another, and now and then all of it stops
	  SCREEN   the title as the lift goes down, the five marks, the countdown, the fade on the ladder

	Every number and sound is in ReplicatedStorage.DeepConfig. State comes from ReplicatedStorage attributes (DeepCatacombs).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")

local DeepConfig = require(ReplicatedStorage:WaitForChild("DeepConfig"))
local DeepLayout = require(ReplicatedStorage:WaitForChild("DeepLayout"))
local DeepDress = require(ReplicatedStorage:WaitForChild("DeepDress"))
local DeepSound = require(ReplicatedStorage:WaitForChild("DeepSound"))
local fallingDust = require(ReplicatedStorage:WaitForChild("DeepDust"))
local ANGER = require(ReplicatedStorage:WaitForChild("AsperConfig")).ANGER
local HorrorUI = require(ReplicatedStorage:WaitForChild("HorrorUI"))
local UIState = require(ReplicatedStorage:WaitForChild("UIState"))
local C, F = HorrorUI.Colors, HorrorUI.Fonts
local make, tween = HorrorUI.make, HorrorUI.tween

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local kit = ReplicatedStorage:WaitForChild("DeepKit")
local rng = Random.new()
local EYE = Color3.fromRGB(255, 176, 92)

local function now()
	return workspace:GetServerTimeNow()
end
local function state(name)
	return ReplicatedStorage:GetAttribute(name)
end
local function smooth(t)
	t = math.clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

local world -- { layout, origin, cells, queue, folder, faces... } while the catacombs are near

--// STONE ------------------------------------------------------------
local base = {} -- [piece] = { size, offset from the piece's origin, spare parts }
local function info(piece)
	local b = base[piece]
	if not b then
		local t = kit:FindFirstChild(piece) or kit:WaitForChild(piece, 5)
		if not t then
			return nil
		end
		b = { template = t, size = t.Size, off = -t.PivotOffset.Position, spare = {} }
		base[piece] = b
	end
	return b
end

local function place(piece, cf, scale)
	local b = info(piece)
	if not b then
		return nil
	end
	local p = table.remove(b.spare) or b.template:Clone()
	p.Size = b.size * scale
	p.CFrame = cf * CFrame.new(b.off * scale)
	p.Parent = world.folder
	return p
end

local function dropCell(w, key)
	local cell = w.cells[key]
	w.cells[key] = nil
	cell.dead = true
	for _, e in cell.parts do
		e[2].Parent = nil
		local spare = info(e[1]).spare
		if #spare < 60 then
			table.insert(spare, e[2])
		else
			e[2]:Destroy()
		end
	end
	if cell.face then
		cell.face.part:Destroy()
	end
end

local function drawFace(w, cell, d)
	local k = cell.node.face
	local piece, cf, normal = d.face[1], w.at * d.face[2], d.face[3]
	local b = info(piece)
	if not b then
		return
	end
	local p = b.template:Clone()
	p.CFrame = cf * CFrame.new(b.off)
	local eyes = make("Attachment", { WorldPosition = cf.Position + normal * 2.4 + Vector3.new(0, 4.7, 0) }, p)
	local light = make("PointLight", { Color = EYE, Range = 11, Brightness = 0, Shadows = true, Enabled = false }, eyes)
	-- (motes of stone dust drifting off the lids)
	local dust = make("ParticleEmitter", {
		Texture = "rbxasset://textures/particles/smoke_main.dds", Rate = 0, Lifetime = NumberRange.new(2.5, 4.5), Speed = NumberRange.new(0.1, 0.5), SpreadAngle = Vector2.new(180, 180),
		Size = NumberSequence.new(0.05, 0.02), Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.2, 0.35), NumberSequenceKeypoint.new(1, 1) }),
		Color = ColorSequence.new(EYE), LightEmission = 0.7, LightInfluence = 0, Acceleration = Vector3.new(0, 0.12, 0),
	}, eyes)
	p.Parent = w.folder
	cell.face = { k = k, part = p, skin = p:FindFirstChildOfClass("SurfaceAppearance"), light = light, dust = dust, glow = -1 }
end

local function drawCell(w, x, y)
	local key = DeepLayout.key(x, y)
	local node = w.layout:node(x, y)
	local d = DeepDress.build(w.layout, node)
	local cell = { node = node, parts = {}, drips = d.drips }
	w.cells[key] = cell
	for _, e in d.draw do
		table.insert(w.queue, { cell, e[1], w.at * e[2], e[3] })
	end
	if d.face then
		drawFace(w, cell, d)
	end
end

-- the well: its shaft, ladder and cap (or no cap)
local function drawWell(w)
	local at = w.at * CFrame.new(w.layout:node(0, 0).pos)
	w.wellAt = at
	w.well = {
		place("Shaft", at * CFrame.new(0, 0.1, 0), Vector3.one),
		place("Ladder", at * CFrame.new(0, -1.62, -2.95) * CFrame.Angles(0, math.pi, 0), Vector3.one),
	}
	w.lids = { place("LidA", at * CFrame.new(0, 2.42, 0), Vector3.one), place("LidB", at * CFrame.new(0, 2.42, 0), Vector3.one) }
end

local function closeWorld()
	local w = world
	if not w then
		return
	end
	for key in w.cells do
		dropCell(w, key)
	end
	for _, b in base do
		for _, p in b.spare do
			p:Destroy()
		end
		b.spare = {}
	end
	w.folder:Destroy()
	w.water:Destroy()
	w.air:Destroy()
	world = nil
end

local function openWorld(layout, origin)
	local w = { layout = layout, origin = origin, at = CFrame.new(origin), cells = {}, queue = {}, head = 1, near = {}, seen = nil }
	w.folder = make("Folder", { Name = "DeepDraw" }, workspace)
	w.water = make("Part", {
		Name = "DeepWaterSheet", Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false, Size = Vector3.new(280, 0.1, 280), Transparency = 0.24,
		Color = Color3.fromRGB(17, 23, 20), Material = Enum.Material.SmoothPlastic, MaterialVariant = "DeepWater",
	})
	-- what hangs in the air round you (LightInfluence 1: it only shows where a torch falls on it)
	w.air = make("Part", { Name = "DeepAir", Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, Transparency = 1, Size = Vector3.new(26, 9, 26) }, workspace)
	w.motes = make("ParticleEmitter", { -- (dust: more of it where something has just moved)
		Texture = "rbxasset://textures/particles/smoke_main.dds", Rate = 26, Lifetime = NumberRange.new(5, 9), Speed = NumberRange.new(0.05, 0.3), SpreadAngle = Vector2.new(180, 180), Shape = Enum.ParticleEmitterShape.Box,
		ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume, Size = NumberSequence.new(0.045), Color = ColorSequence.new(Color3.fromRGB(214, 200, 176)), LightInfluence = 1, LightEmission = 0,
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.3, 0.45), NumberSequenceKeypoint.new(0.7, 0.45), NumberSequenceKeypoint.new(1, 1) }),
	}, w.air)
	w.mist = make("ParticleEmitter", {
		Texture = "rbxasset://textures/particles/smoke_main.dds", Rate = 0, Lifetime = NumberRange.new(6, 10), Speed = NumberRange.new(0.1, 0.4), SpreadAngle = Vector2.new(180, 180), Shape = Enum.ParticleEmitterShape.Box,
		ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume, Size = NumberSequence.new(3, 6), Color = ColorSequence.new(Color3.fromRGB(150, 156, 150)), LightInfluence = 1, LightEmission = 0, RotSpeed = NumberRange.new(-6, 6), Rotation = NumberRange.new(0, 360),
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.4, 0.955), NumberSequenceKeypoint.new(1, 1) }),
	}, w.air)
	world = w
	drawWell(w)
	w.facesAt = {}
	for k, c in layout:faceCells() do
		local d = DeepDress.build(layout, layout:node(c[1], c[2]))
		w.facesAt[k] = origin + d.face[2].Position + d.face[3] * 2 + Vector3.new(0, 4.5, 0)
	end
	return w
end

-- which junctions to draw (a few times a second)
local function chooseCells(w, rel)
	local want = {}
	local list = w.layout:near(rel, DeepConfig.DRAW_OUT)
	table.sort(list, function(a, b)
		return a[3] < b[3]
	end)
	for _, c in list do
		local key = c[1] .. "," .. c[2]
		want[key] = true
		if c[3] <= DeepConfig.DRAW_IN and not w.cells[key] then
			drawCell(w, c[1], c[2])
		end
	end
	if rel.Z > DeepLayout.START_Z - 20 and rel.Z < 80 then
		want["0,0"] = true
		if not w.cells["0,0"] then
			drawCell(w, 0, 0)
		end
	end
	for key in w.cells do
		if not want[key] then
			dropCell(w, key)
		end
	end
end

--// SOUND --------------------------------------------------------------
local solidOnly = RaycastParams.new()
solidOnly.FilterType = Enum.RaycastFilterType.Include
local lastTake = {}

-- one of the takes of `kind` at `pos` (world). (What the rock does to it on its way to you is DeepSound's business)
local function emit(kind, pos, loud, range)
	local list = DeepConfig.SOUNDS[kind]
	local i = rng:NextInteger(1, #list)
	if i == lastTake[kind] and #list > 1 then
		i = i % #list + 1
	end
	lastTake[kind] = i
	return DeepSound.play(list[i], pos, { volume = (loud or 1) * rng:NextNumber(0.75, 1.1), near = 9, far = range or 150 })
end

-- somewhere in the hollow of the tunnels, between `near` and `far` studs from you
local function somewhere(w, near, far, wetOnly)
	local rel = workspace.CurrentCamera.CFrame.Position - w.origin
	local cells = w.layout:near(rel, far + 26)
	for _ = 1, 14 do
		local c = cells[rng:NextInteger(1, math.max(1, #cells))]
		if c then
			local node = w.layout:node(c[1], c[2])
			local arm = node.arms[rng:NextInteger(1, #node.arms)]
			local d = rng:NextNumber(0, arm.len)
			local p = node.pos + arm.dir * d
			p = Vector3.new(p.X, DeepLayout.floorAlong(node, arm, d) + rng:NextNumber(0.5, arm.height - 0.5), p.Z)
			local dist = (p - rel).Magnitude
			if dist >= near and dist <= far and (not wetOnly or node.wet) then
				return w.origin + p, node
			end
		end
	end
	return nil
end

-- a drop from the roof: seen, then heard when it lands
local function drip(w)
	local cam = workspace.CurrentCamera.CFrame.Position
	local list = {}
	for _, cell in w.cells do
		for _, p in cell.drips do
			if (w.origin + p - cam).Magnitude < 60 then
				table.insert(list, p)
			end
		end
	end
	local best = list[rng:NextInteger(1, math.max(1, #list))]
	if not best then
		local p = somewhere(w, 10, 55)
		if p then
			emit("drip", p, 0.7, 90)
		end
		return
	end
	local from = w.origin + best
	local room = workspace:FindFirstChild("TombRooms")
	solidOnly.FilterDescendantsInstances = { room }
	local hit = room and workspace:Raycast(from - Vector3.new(0, 1.2, 0), Vector3.new(0, -40, 0), solidOnly)
	local y = hit and hit.Position.Y or from.Y - 8
	y = math.max(y, w.origin.Y + DeepConfig.WATER_LEVEL)
	local fall = math.sqrt(math.max(0.5, from.Y - y) * 2 / 60)
	if (from - cam).Magnitude < 34 then
		local drop = make("Part", { Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false, Size = Vector3.new(0.05, 0.3, 0.05), Color = Color3.fromRGB(190, 200, 200), Material = Enum.Material.SmoothPlastic, Transparency = 0.45, Position = from }, w.folder)
		tween(drop, fall, { Position = Vector3.new(from.X, y, from.Z) }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		Debris:AddItem(drop, fall)
	end
	task.delay(fall, function()
		if world == w then
			emit("drip", Vector3.new(from.X, y, from.Z), 1, 90)
		end
	end)
end

local beds, trickles, hum
local nextAt = {}
local hushAt, hushUntil = 0, 0
local function startSound()
	if beds then
		return
	end
	DeepSound.start()
	beds = {}
	for _, b in DeepConfig.BEDS do
		table.insert(beds, { s = DeepSound.loop(b.take), def = b, v = 0 })
	end
	trickles = {}
	for i, take in DeepConfig.TRICKLES do
		trickles[i] = { s = DeepSound.loop(take, Vector3.zero, { near = 6, far = DeepConfig.TRICKLE_RANGE }), take = take, v = 0 }
	end
	hum = { s = DeepSound.loop(DeepConfig.FACE_HUM.take, Vector3.zero, { near = 5, far = DeepConfig.FACE_HUM.range }), v = 0 }
	for kind, e in DeepConfig.EVENTS do
		nextAt[kind] = os.clock() + rng:NextNumber(e.gap[1], e.gap[2]) * 0.6
	end
	hushAt = os.clock() + rng:NextNumber(DeepConfig.HUSH.every[1], DeepConfig.HUSH.every[2])
end
local function stopSound()
	if beds then
		beds, trickles, hum = nil, nil, nil
		DeepSound.stop() -- (takes everything with it)
	end
end

-- something happens at `pos`, and what comes of it
local function happen(w, kind, e, pos, loud)
	emit(e.use or kind, pos, loud, e.range[2] * 1.9)
	if e.dust or kind == "pebble" then
		fallingDust(pos, e.dust or 0.35)
	end
	local function later(wait, what, spread, share)
		task.delay(wait, function()
			if world == w then
				emit(what, pos + Vector3.new(rng:NextNumber(-spread, spread), -1, rng:NextNumber(-spread, spread)), loud * share, 100)
			end
		end)
	end
	-- (a fall is rarely one stone: a few more let go after it)
	if kind == "crumble" or kind == "crumbleNear" then
		for i = 1, rng:NextInteger(1, 3) do
			later(0.6 + i * rng:NextNumber(0.4, 1.1), "pebble", 3, 0.6)
		end
	elseif e.after and rng:NextNumber() < e.after then
		later(rng:NextNumber(1.2, 3.4), rng:NextNumber() < 0.5 and "grit" or "crumble", 5, 0.6)
	end
end

local open = 0 -- how open the place you're in is: 0 a squeeze .. 1 a great chamber (eased)
local function soundStep(w, rel, dt, inside)
	startSound()
	-- the space round you: the chamber you're in, or the passage
	local want, wet = 0.2, {}
	for _, cell in w.cells do
		local n = cell.node
		local off = Vector3.new(rel.X - n.pos.X, 0, rel.Z - n.pos.Z)
		local d = off.Magnitude
		if d < n.radius then
			want = math.clamp((n.radius * n.height - 25) / 190, 0.12, 1)
		else
			for _, a in n.arms do
				local along = off:Dot(a.dir)
				if along > 0 and along < a.len and (off - a.dir * along).Magnitude < a.half + 0.6 then
					want = math.max(want == 0.2 and 0 or want, math.clamp((a.half - 1.8) / 9, 0, 0.35))
				end
			end
		end
		if n.wet then
			table.insert(wet, { n.pos, d })
		end
	end
	table.sort(wet, function(a, b)
		return a[2] < b[2]
	end)
	open += (want - open) * (1 - math.exp(-1.6 * dt))
	local t = os.clock()
	-- the place holds its breath
	local H = DeepConfig.HUSH
	if t >= hushAt then
		hushUntil = t + rng:NextNumber(H.length[1], H.length[2])
		hushAt = hushUntil + rng:NextNumber(H.every[1], H.every[2])
		task.delay(hushUntil - t - 1, function() -- (and what ends it is small, and far off)
			local pos = world == w and somewhere(w, 22, 60)
			if pos then
				emit(rng:NextNumber() < 0.5 and "unknown" or "pebble", pos, 0.7, 130)
			end
		end)
	end
	local hushed = t < hushUntil
	local on = inside and 1 or 0
	for _, b in beds do
		b.v += ((b.def.tight + (b.def.wide - b.def.tight) * open) * on * (hushed and H.beds or 1) - b.v) * (1 - math.exp(-0.6 * dt))
		-- (the draught never blows evenly)
		b.s.level(b.v * (0.75 + 0.5 * math.noise(t * 0.13, b.def.take[1] % 97)))
	end
	for i, x in trickles do
		local at = wet[i]
		if at and x.at ~= at[1] and x.v < 0.02 then
			x.at = at[1]
			x.s.move(w.origin + Vector3.new(at[1].X, DeepConfig.WATER_LEVEL, at[1].Z))
		end
		-- (it fades before it moves: water doesn't jump)
		x.v += ((at and x.at == at[1] and on or 0) - x.v) * (1 - math.exp(-1.6 * dt))
		x.s.level(x.take[2] * x.v)
	end
	-- the nearest face still asleep
	local cam = workspace.CurrentCamera.CFrame.Position
	local awake, best, dist = state("DeepFaces") or "", nil, math.huge
	local asleep = not state("DeepEndsAt") -- (once five are awake the others have nothing more to say)
	for k, at in w.facesAt do
		if asleep and awake:sub(k, k) == "0" and (at - cam).Magnitude < dist then
			best, dist = at, (at - cam).Magnitude
		end
	end
	local heard = best and dist < DeepConfig.FACE_HUM.range and on or 0
	if heard == 1 then
		hum.s.move(best)
	end
	hum.v += (heard - hum.v) * (1 - math.exp(-0.7 * dt))
	hum.s.level(DeepConfig.FACE_HUM.take[2] * hum.v)

	if not inside then
		return
	end
	for kind, e in DeepConfig.EVENTS do
		if t >= nextAt[kind] then
			nextAt[kind] = t + rng:NextNumber(e.gap[1], e.gap[2])
			if hushed then
				nextAt[kind] = math.max(nextAt[kind], hushUntil + rng:NextNumber(1, 8))
			elseif kind == "drip" then
				drip(w)
			else
				local pos = somewhere(w, e.range[1], e.range[2], e.wetOnly)
				if pos then
					happen(w, kind, e, pos, rng:NextNumber() < DeepConfig.FAINT and rng:NextNumber(0.18, 0.4) or 1)
				end
			end
		end
	end
end

--// THE SCREEN -----------------------------------------------------------
local gui = make("ScreenGui", { Name = "DeepUI", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 14, ZIndexBehavior = Enum.ZIndexBehavior.Sibling }, playerGui)
local box = make("Frame", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 70), Size = UDim2.fromOffset(620, 120), BackgroundTransparency = 1, Visible = false }, gui)
HorrorUI.autoScale(box, 1080, 0.62, 1.4)
-- five eyes cut in a row: shut until one wakes
local marks = {}
for i = 1, DeepConfig.FACES do
	local m = make("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, (i - 3) * 38, 0, 16), Size = UDim2.fromOffset(15, 15), Rotation = 45, BackgroundColor3 = EYE, BackgroundTransparency = 1, BorderSizePixel = 0 }, box)
	local s = HorrorUI.stroke(m, C.muted, 1.5, 1)
	marks[i] = { fill = m, stroke = s }
end
local head = HorrorUI.label(box, "", F.title, 30, C.text, { Position = UDim2.fromOffset(0, 38), Size = UDim2.new(1, 0, 0, 34), TextXAlignment = Enum.TextXAlignment.Center, TextTransparency = 1 })
local sub = HorrorUI.label(box, "", F.body, 17, C.muted, { Position = UDim2.fromOffset(0, 74), Size = UDim2.new(1, 0, 0, 22), TextXAlignment = Enum.TextXAlignment.Center, TextTransparency = 1 })
for _, l in { head, sub } do
	make("UIStroke", { Color = Color3.new(0, 0, 0), Thickness = 1.5, Transparency = 1 }, l)
end
local clock = HorrorUI.label(gui, "", F.techBold, 22, C.text, { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 40), Size = UDim2.fromOffset(200, 26), TextXAlignment = Enum.TextXAlignment.Center, TextTransparency = 0.35, Visible = false })
make("UIStroke", { Color = Color3.new(0, 0, 0), Thickness = 1.5, Transparency = 0.4 }, clock)
HorrorUI.autoScale(clock, 1080, 0.75, 1.4)

local shownUntil, shownAlpha = 0, 0
local function say(title, line, seconds)
	head.Text, sub.Text = title, line or ""
	shownUntil = os.clock() + (seconds or 7)
end
local function screenStep(dt, inside)
	local showing = inside and UIState.gameplay()
	shownAlpha += ((showing and os.clock() < shownUntil and 1 or 0) - shownAlpha) * (1 - math.exp(-2.2 * dt))
	box.Visible = shownAlpha > 0.01
	if box.Visible then
		local awake = select(2, (state("DeepFaces") or ""):gsub("1", ""))
		for i, m in marks do
			local on = i <= awake
			m.fill.BackgroundTransparency = 1 - shownAlpha * (on and 0.75 + 0.2 * math.sin(os.clock() * 1.7 + i) or 0)
			m.stroke.Transparency = 1 - shownAlpha * 0.8
			m.stroke.Color = on and EYE or C.muted
		end
		head.TextTransparency = 1 - shownAlpha
		sub.TextTransparency = 1 - shownAlpha * 0.9
		head.UIStroke.Transparency = 1 - shownAlpha * 0.7
		sub.UIStroke.Transparency = 1 - shownAlpha * 0.6
	end
	local ends = state("DeepEndsAt")
	local left = ends and not state("DeepOpenAt") and ends - now()
	clock.Visible = showing and left ~= nil and left ~= false and left > 0 and shownAlpha < 0.4
	if clock.Visible then
		clock.Text = ("%d:%02d"):format(math.floor(left / 60), math.floor(left % 60))
		clock.TextColor3 = left < 30 and C.bloodBright or C.text
	end
end

--// THE FACES --------------------------------------------------------------
local seenFaces, wokeAt = nil, {}
local shake = 0
local function playAt(kind, pos, flatToo)
	local take = DeepConfig.SOUNDS[kind][1]
	DeepSound.play(take, pos, { near = 14, far = 260 })
	if flatToo then -- (and in the rock itself, wherever you are)
		DeepSound.play(take, nil, { volume = flatToo, muffled = 0.75 })
	end
end

-- the faces given away (DeepShown): a mark over each on everybody's screen, through the rock, until it wakes
local marked, markers = "", {}
local function markStep(w)
	local shown, awake = state("DeepShown") or "", state("DeepFaces") or ""
	if shown ~= marked then
		for k = 1, #shown do
			if shown:sub(k, k) == "1" and marked:sub(k, k) ~= "1" and UIState.gameplay() then
				local far = (w.facesAt[k] - workspace.CurrentCamera.CFrame.Position).Magnitude
				say("THE STONE GIVES ONE UP", ("A sleeping face is marked. %d m"):format(math.floor(far / 3.57 + 0.5)), 9)
				DeepSound.play(DeepConfig.SOUNDS.faceWake[1], w.facesAt[k], { near = 30, far = 700 })
			end
		end
		marked = shown
	end
	local t = os.clock()
	for k, at in w.facesAt do
		local on = shown:sub(k, k) == "1" and awake:sub(k, k) == "0" and not state("DeepEndsAt") and UIState.gameplay()
		local m = markers[k]
		if on and not m then
			m = { at = make("Attachment", { Name = "DeepFaceMark", WorldPosition = at + Vector3.new(0, 1.5, 0) }, workspace.Terrain), v = 0 }
			m.gui = make("BillboardGui", { Size = UDim2.fromOffset(150, 84), AlwaysOnTop = true, LightInfluence = 0, MaxDistance = 5000, Adornee = m.at, ResetOnSpawn = false }, playerGui)
			m.name = HorrorUI.label(m.gui, "STONE FACE", F.title, 16, C.text, { Size = UDim2.new(1, 0, 0, 18), TextXAlignment = Enum.TextXAlignment.Center })
			m.eye = make("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0, 36), Size = UDim2.fromOffset(13, 13), Rotation = 45, BackgroundColor3 = EYE, BorderSizePixel = 0 }, m.gui)
			m.dist = HorrorUI.label(m.gui, "", F.tech, 14, C.text, { Position = UDim2.fromOffset(0, 52), Size = UDim2.new(1, 0, 0, 18), TextXAlignment = Enum.TextXAlignment.Center })
			for _, l in { m.name, m.dist } do
				make("UIStroke", { Color = Color3.new(0, 0, 0), Thickness = 1.5 }, l)
			end
			markers[k] = m
		end
		if m then
			m.v = math.clamp(m.v + (on and 0.02 or -0.03), 0, 1)
			local gone = 1 - m.v
			m.eye.BackgroundTransparency = gone + m.v * (0.25 + 0.25 * math.sin(t * 2.2))
			for _, l in { m.name, m.dist } do
				l.TextTransparency, l.UIStroke.Transparency = gone + m.v * 0.1, gone
			end
			m.dist.Text = ("%d m"):format(math.floor((at - workspace.CurrentCamera.CFrame.Position).Magnitude / 3.57 + 0.5))
			if not on and m.v <= 0 then
				m.gui:Destroy()
				m.at:Destroy()
				markers[k] = nil
			end
		end
	end
end
local function clearMarks()
	for _, m in markers do
		m.gui:Destroy()
		m.at:Destroy()
	end
	table.clear(markers)
	marked = ""
end

local WORDS = { "ONE", "TWO", "THREE", "FOUR", "FIVE" }
local function facesChanged(w)
	local s = state("DeepFaces") or ""
	local first = seenFaces == nil
	local before = seenFaces or s
	seenFaces = s
	local count = select(2, s:gsub("1", ""))
	for k = 1, #s do
		if s:sub(k, k) == "1" and (first or before:sub(k, k) ~= "1") then
			wokeAt[k] = first and -math.huge or os.clock()
			if not first then
				local last = count >= DeepConfig.FACES
				playAt(last and "faceLast" or "faceWake", w.facesAt[k], last and 0.6 or 0.2)
				if last then
					wokeAt.all = os.clock()
					say("THE STONE HAS HEARD YOU", "It will take a little while to answer.", 11)
					task.delay(ANGER.WARN_AFTER, function()
						if world == w then
							say(ANGER.WARNING, nil, ANGER.WARN_FOR)
						end
					end)
					-- the whole place answers: a long settling, grit from the roof, everywhere
					task.delay(2.2, function()
						shake = 1
						for i = 0, 7 do
							task.delay(i * 0.45, function()
								local p = world == w and somewhere(w, 3, 30)
								if p then
									fallingDust(p + Vector3.new(0, 2, 0), 1.2)
									emit(i % 2 == 0 and "crumble" or "slide", p, 0.9, 120)
								end
							end)
						end
					end)
				else
					say(WORDS[count] .. " OF FIVE IS AWAKE", nil, 7)
					if count > 1 then
						head.Text = WORDS[count] .. " OF FIVE ARE AWAKE"
					end
				end
			end
		end
	end
end

local function faceStep(w)
	local calling = wokeAt.all and os.clock() - wokeAt.all < 8
	for _, cell in w.cells do
		local f = cell.face
		if f then
			local since = wokeAt[f.k] and os.clock() - wokeAt[f.k] or -1
			local g = 0
			if since >= 0 then
				-- a glimmer deep in the lids, a falter, then a slow opening that never quite settles
				g = since > 60 and 1 or smooth((since - 1.1) / 4.4) * (since < 2.4 and 0.55 + 0.45 * math.noise(since * 7, f.k) or 1)
				g *= 0.86 + 0.14 * math.sin(os.clock() * 0.9 + f.k) + 0.05 * math.noise(os.clock() * 3, f.k)
				g += 0.9 * math.exp(-((since - 4.8) / 0.9) ^ 2)
			end
			if calling then
				g *= 1.35
			end
			if math.abs(g - f.glow) > 0.004 then
				f.glow = g
				if f.skin then
					f.skin.EmissiveStrength = g * 15
				end
				f.light.Enabled = g > 0.01
				f.light.Brightness = g * 0.75
				f.dust.Rate = g > 0.05 and 3 + 5 * math.max(0, 1 - since / 9) or 0
			end
		end
	end
end

--// THE WELL OPENS ------------------------------------------------------------
local openHandled = false
local function wellStep(w)
	local at = state("DeepOpenAt")
	if not at then
		openHandled = false
		return
	end
	local t = now() - at
	if not openHandled then
		openHandled = true
		if t < 5 then
			say("THE WELL IS OPEN", "Where you first came in.", 10)
			emit("grind", w.wellAt.Position + Vector3.new(0, 3, 0), 1.2, 320)
			shake = math.max(shake, 0.7)
			task.delay(2.1, function()
				for i = 0, 5 do
					task.delay(i * 0.16, emit, "fall", w.wellAt.Position + Vector3.new(0, -i * 3, 0), 1.2 - i * 0.12, 300)
				end
				fallingDust(w.wellAt.Position + Vector3.new(0, 4, 0), 3)
				emit("slide", w.wellAt.Position, 1.3, 320)
			end)
		end
	end
	if w.lids then
		if t > 5 then
			for _, p in w.lids do
				p:Destroy()
			end
			w.lids = nil
			return
		end
		for i, p in w.lids do
			local s = i == 1 and 1 or -1
			local b = info(i == 1 and "LidA" or "LidB")
			local cf = w.wellAt * CFrame.new(0, 2.42, 0)
			if t < 2.2 then
				local k = 0.03 + 0.05 * t
				cf *= CFrame.new(math.noise(t * 19, i) * k, math.abs(math.noise(t * 23, i + 5)) * k, -s * 0.03 * t) * CFrame.Angles(math.noise(t * 17, i + 9) * k * 0.2, 0, 0)
			else
				local f = t - 2.2
				cf *= CFrame.new(0, -26 * f * f, 0) * CFrame.Angles(s * math.min(1.35, f * 3.2), 0, math.sin(f * 2) * 0.2 * s)
			end
			p.CFrame = cf * CFrame.new(b.off)
		end
	end
end

--// THE LIFT GOES DOWN: THE TITLE ------------------------------------------------
local titleOn = false
local function title(seconds)
	if titleOn then
		return
	end
	titleOn = true
	local t = make("ScreenGui", { Name = "DeepTitle", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 45, ZIndexBehavior = Enum.ZIndexBehavior.Sibling }, playerGui)
	-- the dark closes in from the edges
	local dark = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 1, BorderSizePixel = 0 }, t)
	local holder = make("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.46), Size = UDim2.fromOffset(1100, 210), BackgroundTransparency = 1 }, t)
	HorrorUI.autoScale(holder, 1080, 0.42, 1.5)
	local letters = {}
	local function row(text, y, size, gap, color, font)
		local r = make("Frame", { Position = UDim2.fromOffset(0, y), Size = UDim2.new(1, 0, 0, size + 14), BackgroundTransparency = 1 }, holder)
		make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Center, VerticalAlignment = Enum.VerticalAlignment.Center, Padding = UDim.new(0, gap), SortOrder = Enum.SortOrder.LayoutOrder }, r)
		for i = 1, #text do
			local ch = text:sub(i, i)
			local cell = make("Frame", { LayoutOrder = i, BackgroundTransparency = 1, Size = UDim2.fromOffset(ch == " " and size * 0.26 or 0, size + 14), AutomaticSize = ch ~= " " and Enum.AutomaticSize.X or Enum.AutomaticSize.None }, r)
			if ch ~= " " then
				local l = HorrorUI.label(cell, ch, font, size, color, { AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.new(0, 0, 1, 0), TextTransparency = 1 })
				local s = make("UIStroke", { Color = Color3.new(0, 0, 0), Thickness = 2, Transparency = 1 }, l)
				table.insert(letters, { l = l, s = s, at = rng:NextNumber(0, 1.5), y = rng:NextNumber(-5, 5) })
			end
		end
	end
	row("LAYER 2:", 0, 34, 12, C.muted, F.heading)
	local rule = make("Frame", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 62), Size = UDim2.fromOffset(0, 1), BackgroundColor3 = C.blood, BorderSizePixel = 0 }, holder)
	make("UIGradient", { Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.5, 0), NumberSequenceKeypoint.new(1, 1) }) }, rule)
	row("THE DEEP CATACOMBS", 76, 92, 7, C.text, F.title)
	local begin, out = seconds * 0.36, seconds * 0.84
	startSound()
	local rumble = DeepSound.loop({ DeepConfig.BEDS[1].take[1], 1, 0.5 })
	local t0 = os.clock()
	local rang = false
	task.delay(seconds * 0.2, function() -- the sounds of the place come up the shaft to meet you
		for i = 0, 5 do
			task.delay(i * rng:NextNumber(1.2, 2), function()
				local cam = workspace.CurrentCamera.CFrame.Position
				local kinds = { "drip", "crumble", "groan", "drip", "slide", "pebble" }
				emit(kinds[i + 1], cam + Vector3.new(rng:NextNumber(-14, 14), -18, rng:NextNumber(-14, 14)), 0.8, 120)
			end)
		end
	end)
	while true do
		local dt = RunService.RenderStepped:Wait()
		local e = os.clock() - t0
		if e > seconds + 0.5 then
			break
		end
		dark.BackgroundTransparency = 1 - 0.62 * smooth((e - 1) / (begin - 1)) * (1 - smooth((e - out) / (seconds - out)))
		rumble.level(0.45 * smooth(e / begin) * (1 - smooth((e - out) / (seconds - out))))
		if e > begin and not rang then
			rang = true
			emit("groan", workspace.CurrentCamera.CFrame.Position - Vector3.new(0, 16, 0), 1.2, 120)
		end
		local gone = smooth((e - out) / 2)
		for _, x in letters do
			local k = smooth((e - begin - x.at) / 1.9)
			local waver = 0.06 * math.noise(e * 5, x.at * 9) * k
			x.l.TextTransparency = 1 - math.clamp(k - gone - math.abs(waver), 0, 1)
			x.s.Transparency = 1 - 0.7 * math.clamp(k - gone, 0, 1)
			x.l.Position = UDim2.fromOffset(0, x.y * (1 - k) - gone * 4)
		end
		rule.Size = UDim2.fromOffset(780 * smooth((e - begin) / 2.6), 1)
		rule.BackgroundTransparency = gone
	end
	rumble.stop()
	t:Destroy()
	titleOn = false
end

local function watchLift(m)
	m:GetAttributeChangedSignal("State"):Connect(function()
		local root = m.PrimaryPart
		if m:GetAttribute("State") == "Descending" and root and (workspace.CurrentCamera.CFrame.Position - root.Position).Magnitude < 30 then
			task.spawn(title, require(ReplicatedStorage.QuotaConfig).LIFT.deep)
		end
	end)
end
CollectionService:GetInstanceAddedSignal("ExtractionLift"):Connect(watchLift)
for _, m in CollectionService:GetTagged("ExtractionLift") do
	watchLift(m)
end

--// DOWN THE LADDER ----------------------------------------------------------------
player:GetAttributeChangedSignal("DeepLeaving"):Connect(function()
	local g = make("ScreenGui", { Name = "DeepFade", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 60 }, playerGui)
	local f = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 1, BorderSizePixel = 0 }, g)
	tween(f, 0.5, { BackgroundTransparency = 0 })
	local t0 = os.clock()
	while player:GetAttribute("Biome") == "Catacombs" and not player:GetAttribute("DeepWaiting") and os.clock() - t0 < 6 do
		task.wait(0.1)
	end
	task.wait(1)
	tween(f, 2, { BackgroundTransparency = 1 })
	Debris:AddItem(g, 2.2)
end)

--// EVERY FRAME ----------------------------------------------------------------------
-- the sounds are fetched as soon as there's a Layer 2 to hear them in, so none comes late
local fetched = false
local function fetch()
	if fetched then
		return
	end
	fetched = true
	local list = {}
	local function add(take)
		for _, x in type(take[1]) == "number" and { take } or take do
			table.insert(list, x[1])
		end
	end
	for _, set in { DeepConfig.SOUNDS, DeepConfig.STEPS } do
		for _, takes in set do
			for _, take in takes do
				add(take)
			end
		end
	end
	for _, b in DeepConfig.BEDS do
		add(b.take)
	end
	add(DeepConfig.FACE_HUM.take)
	for _, take in DeepConfig.TRICKLES do
		add(take)
	end
	DeepSound.hold(list)
end

local chooseAt, welcomed = 0, false
local lastShake
RunService:BindToRenderStep("DeepPre", Enum.RenderPriority.Camera.Value - 6, function()
	if lastShake then
		workspace.CurrentCamera.CFrame *= lastShake:Inverse()
		lastShake = nil
	end
end)
RunService:BindToRenderStep("Deep", Enum.RenderPriority.Last.Value + 1, function(dt)
	local layout, origin = DeepLayout.current()
	local cam = workspace.CurrentCamera.CFrame.Position
	local rel = origin and cam - origin
	local here = rel and rel.Y > -45 and rel.Y < 70 and rel.Z < 110
	if world and (not here or world.layout ~= layout) then
		closeWorld()
		if not titleOn then
			stopSound()
		end
		seenFaces, wokeAt, welcomed = nil, {}, false
		clearMarks()
	end
	if not here then
		box.Visible, clock.Visible = false, false
		return
	end
	local w = world or openWorld(layout, origin)
	fetch()
	dt = math.min(dt, 0.1)
	local inside = player:GetAttribute("Biome") == "Catacombs"

	if os.clock() >= chooseAt then
		chooseAt = os.clock() + 0.2
		chooseCells(w, rel)
		-- the water: only where some of what's drawn is flooded, never under the well
		local wet = false
		for _, cell in w.cells do
			wet = wet or cell.node.wet or cell.node.pos.Y < DeepConfig.WATER_LEVEL + 1.5
		end
		local root = layout:node(0, 0).pos
		if wet and (Vector3.new(rel.X, 0, rel.Z) - Vector3.new(root.X, 0, root.Z)).Magnitude > 62 then
			w.water.CFrame = CFrame.new(math.floor(cam.X / 14) * 14, origin.Y + DeepConfig.WATER_LEVEL - 0.05, math.floor(cam.Z / 14) * 14)
			w.water.Parent = workspace
		else
			w.water.Parent = nil
		end
		w.mist.Rate = (wet and rel.Y < DeepConfig.WATER_LEVEL + 9) and 5 or 0
	end
	-- (nearest first; the queue is compacted when it runs dry)
	local n = 0
	while w.head <= #w.queue and n < DeepConfig.DRAW_PER_FRAME do
		local e = w.queue[w.head]
		w.head += 1
		if not e[1].dead then
			local p = place(e[2], e[3], e[4])
			if p then
				table.insert(e[1].parts, { e[2], p })
			end
			n += 1
		end
	end
	if w.head > #w.queue and w.head > 1 then
		table.clear(w.queue)
		w.head = 1
	end
	if state("DeepSealed") and not w.sealed then
		w.sealed = true
		for i = -1, 1, 2 do
			place(i < 0 and "WallMason1" or "WallMason2", CFrame.lookAt(origin + Vector3.new(i * 3.6, -1, -0.8), origin + Vector3.new(i * 3.6, -1, -9)), Vector3.new(0.95, 1.1, 0.6))
		end
	end

	w.air.CFrame = CFrame.new(cam)
	if state("DeepFaces") ~= seenFaces then
		facesChanged(w)
	end
	faceStep(w)
	markStep(w)
	wellStep(w)
	soundStep(w, rel, dt, inside)
	screenStep(dt, inside)
	if inside and not welcomed and UIState.gameplay() then
		welcomed = true
		task.delay(3, function()
			if world == w and (state("DeepFaces") or ""):find("0") and not (state("DeepFaces") or ""):find("1") then
				say("FACES SLEEP IN THE STONE", "Find five. Lay a hand on each.", 9)
			end
		end)
	end
	if shake > 0.01 then
		shake *= math.exp(-dt * 0.55)
		if inside then
			local t = os.clock() * 13
			local s = shake * 0.006
			lastShake = CFrame.Angles(math.noise(t, 1) * s, math.noise(t, 2) * s, math.noise(t, 3) * s)
			workspace.CurrentCamera.CFrame *= lastShake
		end
	end
end)
