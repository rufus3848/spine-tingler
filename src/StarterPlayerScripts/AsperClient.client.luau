--[[
	ASPER, THE WATCHER OF THE DEEP CATACOMBS (this player's screen)
	------------------------------------------------------------
	LocalScript in StarterPlayerScripts. AsperAI (server) says what happens to this player; this draws it. Nothing here is ever seen
	by anybody else, and nothing here decides anything.

	  OBSERVERS   (AsperObservers) finds a place your own observer could really be, and tells the server when you've truly seen it
	  HIM         draws Asper from ten positions a second (only sent to those who can see him), walking by the distance he covers
	  THE FIRST TIME, THE VISIONS (AsperVisions), the thoughts that aren't yours, INSANITY, THE GRABS
	  TRICKS      (AsperTricks) the small things in between
	  HIS ANGER   from the fifth face on: the rock moving under everything, his fists on the walls, your heart
	  THE STATIC  an old set left on in another room, only while a vision lasts (AsperSound.static)
	  THE SCREEN  one place (`fx` step) adds up everything he does to your colours, your view and the air, and takes it off again

	With Reduced Motion on (Roblox settings) the camera moves a quarter as much. Numbers and sounds: ReplicatedStorage.AsperConfig.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Lighting = game:GetService("Lighting")
local GuiService = game:GetService("GuiService")

local C = require(ReplicatedStorage:WaitForChild("AsperConfig"))
local A = require(ReplicatedStorage:WaitForChild("AsperSound"))
local DeepSound = require(ReplicatedStorage:WaitForChild("DeepSound"))
local DeepNote = require(ReplicatedStorage:WaitForChild("DeepNote"))
local V = require(ReplicatedStorage:WaitForChild("AsperVisions"))
local T = require(ReplicatedStorage:WaitForChild("AsperTricks"))
local Observers = require(ReplicatedStorage:WaitForChild("AsperObservers"))
local fallingDust = require(ReplicatedStorage:WaitForChild("DeepDust"))
local CreatureRig = require(ReplicatedStorage:WaitForChild("CreatureRig"))
local DeepConfig = require(ReplicatedStorage:WaitForChild("DeepConfig"))
local DeepLayout = require(ReplicatedStorage:WaitForChild("DeepLayout"))
local DeepPath = require(ReplicatedStorage:WaitForChild("DeepPath"))
local HorrorUI = require(ReplicatedStorage:WaitForChild("HorrorUI"))
local UIState = require(ReplicatedStorage:WaitForChild("UIState"))
local make = HorrorUI.make

local player = Players.LocalPlayer
local event = ReplicatedStorage:WaitForChild("Asper")
local where = ReplicatedStorage:WaitForChild("AsperAt")
local rng = Random.new()
local FACE = Vector3.new(0, 6.08, -0.42) -- the middle of his face at rest (model space)

local function now()
	return workspace:GetServerTimeNow()
end
local function smooth(t)
	t = math.clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end
local function cam()
	return workspace.CurrentCamera
end
local function flat(v)
	return Vector3.new(v.X, 0, v.Z)
end

--// SEEING ----------------------------------------------------------------
local solids = RaycastParams.new()
solids.FilterType = Enum.RaycastFilterType.Include
local function blocked(a, b)
	solids.FilterDescendantsInstances = { workspace:FindFirstChild("TombRooms") }
	return workspace:Raycast(a, b - a, solids) ~= nil
end
-- how squarely you're looking at a place (1 = dead centre), or nil if there's rock in the way
local function sees(pos)
	local cf = cam().CFrame
	if blocked(cf.Position, pos) then
		return nil
	end
	return cf.LookVector:Dot((pos - cf.Position).Unit)
end
local function onScreen(pos)
	local p, on = cam():WorldToViewportPoint(pos)
	local size = cam().ViewportSize
	return on and p.X > size.X * 0.04 and p.X < size.X * 0.96 and p.Y > 0 and p.Y < size.Y
end

-- a place between near and far studs you could see him (or anything) standing, within `angle` degrees of where you look
local function spot(near, far, angle)
	local layout, origin = DeepLayout.current()
	if not layout then
		return nil
	end
	local cf = cam().CFrame
	local rel = cf.Position - origin
	local want = math.cos(math.rad(angle or 40))
	local good, any = {}, nil
	for _, s in DeepPath.samples(layout, rel, far) do
		local d = (s.pos - rel).Magnitude
		if d > 6 then
			local pos = origin + s.pos
			local dot = sees(pos + Vector3.new(0, 4, 0))
			if dot then
				s.pos = pos
				if d >= near and dot > want then
					table.insert(good, s)
				elseif not any or dot > any.dot then
					s.dot = dot
					any = s
				end
			end
		end
	end
	return good[rng:NextInteger(1, math.max(1, #good))] or any
end

--// WHAT HE DOES TO YOUR SCREEN ---------------------------------------------
-- fx.<name> is what the vision or the moment that's on asks for; everything else is worked out from where he is and how far gone you are
-- (static: how loud the old set is; torch: what is left of your light)
local fx = { fov = 0, sway = 0, dark = 0, drain = 0, down = 0, static = 0, torch = 1, turn = 0, kick = 0 }
local startled = 0 -- (your heart: jumps up with every fright, and takes its time going down)
local function startle(x)
	startled = math.max(startled, x)
	fx.kick = math.max(fx.kick, x)
end
local mad, near, haunted, faces, rage = 0, 0, 0, 0, 0 -- (eased, 0-1)
local grade = make("ColorCorrectionEffect", { Name = "AsperGrade", Enabled = false }, Lighting)
local blur = make("BlurEffect", { Name = "AsperBlur", Size = 0, Enabled = false }, Lighting)
local gui = make("ScreenGui", { Name = "AsperUI", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 13, ZIndexBehavior = Enum.ZIndexBehavior.Sibling }, player:WaitForChild("PlayerGui"))
local black = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 9 }, gui)
-- the dark coming in from the sides
local edges = {}
for i, e in { { UDim2.fromScale(0.42, 1), UDim2.fromScale(0, 0), 0 }, { UDim2.fromScale(0.42, 1), UDim2.fromScale(0.58, 0), 180 }, { UDim2.fromScale(1, 0.4), UDim2.fromScale(0, 0), 90 }, { UDim2.fromScale(1, 0.4), UDim2.fromScale(0, 0.6), 270 } } do
	edges[i] = make("Frame", { Size = e[1], Position = e[2], BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 1, BorderSizePixel = 0 }, gui)
	make("UIGradient", { Rotation = e[3], Transparency = NumberSequence.new(0, 1) }, edges[i])
end

local blackUntil = 0
local function blink(seconds)
	blackUntil = os.clock() + seconds
	black.BackgroundTransparency = 0
end

-- a thought that isn't yours, somewhere on the edge of seeing
local function thought(strength)
	local l = HorrorUI.label(gui, C.THOUGHTS[rng:NextInteger(1, #C.THOUGHTS)], HorrorUI.Fonts.body, rng:NextInteger(17, 27), Color3.fromRGB(196, 190, 178), {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(rng:NextNumber(0.24, 0.76), rng:NextNumber(0.18, 0.8)), Size = UDim2.fromOffset(620, 40), TextXAlignment = Enum.TextXAlignment.Center, TextTransparency = 1, Rotation = rng:NextNumber(-3.5, 3.5),
	})
	HorrorUI.autoScale(l, 1080, 0.5, 1.4)
	local home, t0, life, seed = l.Position, os.clock(), rng:NextNumber(2.4, 4.2), rng:NextNumber(0, 99)
	local best = 0.3 * (strength or 1)
	task.spawn(function()
		while l.Parent do
			local t = os.clock() - t0
			if t > life then
				break
			end
			local a = smooth(t / 0.9) * (1 - smooth((t - life + 1.1) / 1.1)) * best
			local f = math.noise(t * 9, seed)
			l.TextTransparency = 1 - (f > 0.42 and 0 or a * (0.8 + 0.4 * f)) -- (now and then it isn't there at all)
			l.Position = home + UDim2.fromOffset(math.noise(t * 2, seed) * 7, math.noise(t * 1.7, seed + 9) * 5 - t * 1.5)
			l.TextStrokeTransparency = 1
			RunService.RenderStepped:Wait()
		end
		l:Destroy()
	end)
end

--// HIM -------------------------------------------------------------------------
local him -- { rig, light, cf, phase, clip, clipAt }
local told -- the last the server said: { pos, up, look, clip, clipAt, at }
local hidden = false -- (a vision or a grab is showing him instead)
local LOOPS = C.STRIDE

local function lamp(rig, brightness, range)
	local a = make("Attachment", {}, rig.mesh)
	local l = make("PointLight", { Color = Color3.fromRGB(198, 206, 214), Brightness = brightness, Range = range, Shadows = false }, a)
	return a, l
end
local function facePoint(rig)
	return rig:frame("Head") * (rig.c.rest.Head:PointToObjectSpace(FACE))
end

where.OnClientEvent:Connect(function(pos, up, look, clip, clipAt)
	told = { pos = pos, up = up, look = look, clip = clip, clipAt = clipAt, at = os.clock() }
end)

local function dropHim()
	if him then
		him.rig:destroy()
		him = nil
	end
end

local breathAt, himSeenAt = 0, -math.huge
local WATCHES = { Idle = true, Walk = true, Slow = true, Near = true, Follow = true, Still = true, Corner = true, Ceiling = true, Climb = true } -- (in these his face stays on you, whichever way he's going)
local function stepHim(dt)
	local t = os.clock()
	if not told or t - told.at > 1.2 then
		dropHim()
		return nil
	end
	local want = CFrame.lookAlong(told.pos, told.look, told.up)
	if not him then
		local rig = CreatureRig.new("Asper", workspace)
		him = { rig = rig, cf = want, phase = 0, beat = 0 }
		him.lampAt, him.light = lamp(rig, 0, 9)
		rig.model:AddTag("Asper") -- (WarningClient: only the real one, never a vision)
	end
	local rig = him.rig
	local jump = (want.Position - him.cf.Position).Magnitude > 22
	local cf = jump and want or him.cf:Lerp(want, 1 - math.exp(-11 * dt))
	local moved = jump and 0 or (cf.Position - him.cf.Position).Magnitude
	him.cf = cf
	if him.clip ~= told.clip or him.clipAt ~= told.clipAt then
		him.clip, him.clipAt = told.clip, told.clipAt
		rig.model:SetAttribute("Clip", told.clip)
		rig:play(told.clip, { fade = jump and 0 or 0.22, at = math.max(0, now() - told.clipAt), restart = true })
	end
	rig.gaze = WATCHES[told.clip] and cam().CFrame.Position or nil
	local stride = LOOPS[told.clip]
	if stride then
		him.phase = (him.phase + moved / stride) % 1
	end
	rig:step(dt, cf, stride and him.phase or nil)
	rig:fadeTo(hidden and 1 or 0)
	local face = facePoint(rig)
	him.face = face
	him.lampAt.WorldPosition = face + cf.LookVector * 1.8
	local d = (face - cam().CFrame.Position).Magnitude
	-- (just enough on his face that a glimpse is enough to know him by)
	him.light.Brightness = hidden and 0 or 0.35 * (1 - smooth((d - 20) / 40))
	-- the sight of him: a blow, if you hadn't seen him for a while
	if not hidden and d < 46 and onScreen(face) and not blocked(cam().CFrame.Position, face) then
		if t > himSeenAt + 11 and told.clip ~= "Reveal" and told.clip ~= "Lunge" then
			A.play(d < 30 and "Appear" or "Sting", nil, { volume = 0.6 + 0.5 * (1 - smooth((d - 10) / 32)) })
			startle(1 - 0.5 * smooth((d - 10) / 32))
		end
		himSeenAt = t
	end
	-- what he sounds like, moving
	if not hidden and stride and told.clip ~= "Follow" then
		local beat = math.floor(him.phase * 2)
		if beat ~= him.beat then
			him.beat = beat
			local loud = (told.clip == "CrawlFast" and 1.7) or (told.clip == "Walk" and 0.55) or ((told.clip == "Slow" or told.clip == "Near") and 0.35) or 1
			A.play("Slap", rig.mesh, { volume = loud, speed = rng:NextNumber(0.85, 1.1), muffled = blocked(cam().CFrame.Position, face) and 0.6 or 0 })
			if (told.clip == "Climb" or told.clip == "Ceiling") and rng:NextNumber() < 0.4 then
				A.play("Scrape", rig.mesh, { volume = 0.8 })
				if rng:NextNumber() < 0.4 then -- (his weight on old stone: the same small falls the place makes by itself)
					local list = DeepConfig.SOUNDS.pebble
					DeepSound.play(list[rng:NextInteger(1, #list)], face - Vector3.new(0, 3, 0), { volume = 0.6, near = 5, far = 80 })
				end
			end
		end
	end
	if not hidden and t > breathAt and d < 62 then
		-- nearer: clearer, not just louder
		local close = 1 - smooth((d - 5) / 50)
		local quiet = told.clip == "Follow" and 0.35 or 1
		local s = A.play("Breath", rig.mesh, { volume = (0.25 + 0.95 * close) * quiet, speed = rng:NextNumber(0.86, 1), muffled = math.clamp(0.85 - close + (blocked(cam().CFrame.Position, face) and 0.35 or 0), 0, 1) })
		breathAt = t + s.length + rng:NextNumber(0.3, 3.6) -- (sometimes he just doesn't)
		if close > 0.35 and rng:NextNumber() < 0.34 then
			A.play(rng:NextNumber() < 0.5 and "Throat" or "Growl", rig.mesh, { volume = 1.1 * quiet })
		end
	end
	return d
end

local trick
--// THE FIRST TIME, AND THE VISIONS -------------------------------------------------------
local moment = 0 -- (each one's number: a new one, "calm" or "reset" ends the one that's on)
local boxes = {}
local function endMoment()
	moment += 1
	hidden = false
	for _, b in boxes do
		if b.undo then
			b.undo()
		end
		b.box:Destroy()
	end
	table.clear(boxes)
	fx.fov, fx.sway, fx.dark, fx.drain, fx.down, fx.hush, fx.static, fx.torch, fx.turn = 0, 0, 0, 0, 0, nil, 0, 1, 0
end

local function begin()
	endMoment()
	Observers.stop()
	local mine = moment
	local v = { box = make("Folder", { Name = "AsperVision" }, workspace), fx = fx, rng = rng, spot = spot, sees = sees, blink = blink, lamp = lamp, startle = startle, t0 = os.clock() }
	table.insert(boxes, v)
	function v.on()
		return moment == mine
	end
	function v.sleep(seconds)
		local t = os.clock() + seconds
		repeat
			RunService.RenderStepped:Wait()
		until os.clock() >= t or moment ~= mine
		return moment == mine and os.clock() - v.t0 < (v.length or math.huge)
	end
	function v.eye()
		return cam().CFrame.Position
	end
	function v.behind(studs)
		return cam().CFrame.Position - flat(cam().CFrame.LookVector).Unit * studs - Vector3.new(0, 4.7, 0)
	end
	return v
end

-- he stands in front of you, for `seconds`, doing `clip`. how = how he gets there (AsperConfig.VISION.ARRIVALS; nil: he unfolds, by the clip itself)
local COMES = {}
local function appear(v, clip, seconds, nearest, farthest, light, how)
	local s = spot(nearest, farthest, 34)
	if not s then
		return
	end
	local rig = CreatureRig.new("Asper", v.box)
	local me = { rig = rig, pos = s.pos, s = s, beat = 0 }
	me.lampAt, me.lamp = lamp(rig, light or 1.2, 12)
	local function toYou(pos)
		local d = flat(v.eye() - pos)
		return d.Magnitude > 0.1 and d.Unit or Vector3.zAxis
	end
	me.toYou = toYou
	-- one frame of him: where, which way he's looking, which way up
	function me.step(cf, phase)
		local dt = math.min(0.1, RunService.RenderStepped:Wait())
		if not v.on() then
			return false, dt -- (cut short while we waited: he's gone already)
		end
		rig:step(dt, cf, phase)
		local face = facePoint(rig)
		me.lampAt.WorldPosition = face + toYou(face) * 1.8
		return true, dt
	end
	if how and COMES[how] then
		COMES[how](v, me)
	end
	if not v.on() then
		rig:destroy()
		return
	end
	local d = toYou(me.pos)
	rig:play(clip, { fade = how and how ~= "Behind" and 0.12 or 0 })
	local cf = CFrame.lookAlong(me.pos, C.VISION.BACK_TO_YOU[clip] and -d or d)
	if how then
		A.play("Appear", nil, { volume = 1.05 })
		startle(1)
		rig.neck = 0.35
	end
	local t0 = os.clock()
	local cracked, growled = false, false
	while v.on() and os.clock() - t0 < seconds do
		if how and not C.VISION.BACK_TO_YOU[clip] then
			rig.gaze = v.eye()
		end
		if not me.step(cf) then
			break
		end
		if not cracked and os.clock() - t0 > 0.9 then
			cracked = true
			A.play("Bones", rig.mesh, { i = rng:NextInteger(3, 5), volume = 2.2 })
		end
		if how and not growled and os.clock() - t0 > 1.8 then
			growled = true
			A.play("Growl", rig.mesh, { volume = 1.8 })
		end
		if (v.eye() - me.pos).Magnitude < 5 then
			break -- (walked into him: there's nobody there)
		end
	end
	rig:destroy()
end

-- out of the floor, all the arms and legs of him, one after another
function COMES.Rise(v, me)
	me.rig:play("Emerge", { at = 1.5 })
	A.play("Scrape", me.pos + Vector3.new(0, 1, 0), { volume = 2 })
	A.play("Bones", me.pos + Vector3.new(0, 2, 0), { volume = 2 })
	local t0 = os.clock()
	while os.clock() - t0 < 2.5 and me.step(CFrame.lookAlong(me.pos, me.toYou(me.pos))) do
	end
end

-- he's up there already. Then he lets go
function COMES.Drop(v, me)
	local up = Vector3.new(0, me.s.height - 0.15, 0)
	me.rig:play("Ceiling")
	A.play("Scrape", me.pos + up, { volume = 1.8 })
	fallingDust(me.pos + up, 1.4)
	local t0, gone = os.clock(), 0
	local d = me.toYou(me.pos)
	while os.clock() - t0 < 1.3 do
		gone += 0.02
		me.rig.gaze = v.eye()
		if not me.step(CFrame.lookAlong(me.pos + up, d, -Vector3.yAxis), gone % 1) then
			return
		end
	end
	me.rig.gaze = nil
	me.rig:play("Lunge", { fade = 0.12 })
	t0 = os.clock()
	while os.clock() - t0 < 0.3 do
		local k = (os.clock() - t0) / 0.3
		if not me.step(CFrame.lookAlong(me.pos + up * (1 - k * k), d, Vector3.yAxis:Lerp(-Vector3.yAxis + d * 0.3, 1 - k).Unit)) then
			return
		end
	end
	A.play("Impact", nil, { volume = 0.5 })
	fx.rumble = 0.5
end

-- your light goes. He's nearer when it's back. Twice
function COMES.Stages(v, me)
	local d = me.toYou(me.pos)
	me.rig:play("Wrong")
	for i, back in { 16, 7 } do
		fx.torch = 0
		me.rig:fadeTo(1)
		A.play("Mask", nil, { volume = 0.7 })
		if not v.sleep(0.42) then
			return
		end
		local at = me.pos - d * back
		fx.torch = 1
		if sees(at + Vector3.new(0, 4, 0)) then -- (never inside the rock)
			me.rig:fadeTo(0)
			A.play(i == 1 and "Tingle" or "Sting", nil, { volume = 0.8 })
			startle(0.4)
		end
		local t0 = os.clock()
		while os.clock() - t0 < 0.65 do
			me.rig.gaze = v.eye()
			if not me.step(CFrame.lookAlong(at, d)) then
				return
			end
		end
	end
	fx.torch = 0
	me.rig:fadeTo(1)
	v.sleep(0.5)
	fx.torch = 1
	me.rig:fadeTo(0)
end

-- at you on all fours; and stops dead
function COMES.Rush(v, me)
	local far = spot(26, 44, 32)
	local pos = far and (far.pos - v.eye()).Magnitude > (me.pos - v.eye()).Magnitude + 5 and far.pos
	if not pos then
		return
	end
	me.rig:play("CrawlFast")
	A.play("Growl", me.rig.mesh, { volume = 2.4, speed = 1.5 })
	local run = 0
	local t0 = os.clock()
	while os.clock() - t0 < 2.4 do
		local to = me.pos - pos
		if to.Magnitude < 1 then
			break
		end
		local on, dt = me.step(CFrame.lookAlong(pos, flat(to).Magnitude > 0.1 and flat(to).Unit or me.toYou(pos)), run / 7.4 % 1)
		if not on then
			return
		end
		pos += to.Unit * math.min(to.Magnitude, 30 * dt)
		run += 30 * dt
		if math.floor(run / 3.7) ~= me.beat then
			me.beat = math.floor(run / 3.7)
			A.play("Slap", pos + Vector3.new(0, 1, 0), { volume = 2.4 })
		end
	end
end

-- somebody breathing behind you. He's wherever you turn to look
function COMES.Behind(v, me)
	me.rig:fadeTo(1)
	local from, t0, breath = flat(cam().CFrame.LookVector).Unit, os.clock(), 0
	while os.clock() - t0 < 2.9 do
		if os.clock() > breath then
			breath = os.clock() + 1.2
			A.play("Breath", v.behind(1.6) + Vector3.new(0, 4.6, 0), { volume = 1.5 })
		end
		if not v.sleep(0.03) then
			return
		end
		if flat(cam().CFrame.LookVector).Unit:Dot(from) < 0 then
			break
		end
	end
	local s = spot(5.5, 13, 28)
	me.pos = s and s.pos or me.pos
	me.rig:fadeTo(0)
end

local function manifest()
	local v = begin()
	local M = C.MANIFEST
	hidden = true
	A.play("Manifest")
	local t0 = v.t0
	task.spawn(function()
		while v.sleep(rng:NextNumber(1.1, 2.1)) and os.clock() - t0 < M.LENGTH - 2 do
			if os.clock() - t0 > 2.5 then
				thought(1)
			end
		end
	end)
	local shown = false
	while v.sleep(0) do
		local t = os.clock() - t0
		if t > M.LENGTH then
			break
		end
		local k = smooth(t / 6) * (1 - smooth((t - M.LENGTH + 2.5) / 2.5))
		fx.dark, fx.drain, fx.sway, fx.hush = 0.72 * k, k, 1.3 * k, 1 - 0.85 * k
		fx.static, fx.depth, fx.torch = C.STATIC.LEVEL[1] * k, 1, 1 - 0.45 * k * (0.75 + 0.5 * math.noise(t * 2.3, 4))
		-- your head goes down. You didn't do that
		fx.down = smooth((t - 6.4) / 0.7) * (1 - smooth((t - 6.4 - M.LOOK_DOWN) / 0.9))
		if not shown and t > M.EMERGE - 0.3 then
			shown = true
			task.spawn(function()
				blink(0.12)
				startle(1)
				A.play("Appear", nil, { volume = 0.9 })
				appear(v, "Emerge", 4.3, 13, 30, 1.2)
				if v.on() then
					blink(0.2)
					A.play("VisionOut")
				end
			end)
		end
	end
	if v.on() then
		endMoment()
	end
end

local lastWay
local function vision(n, kind, pose, length, seed)
	local v = begin()
	v.level, v.rng = n, Random.new(seed)
	hidden = true
	fx.drain = 0.35 + 0.1 * n
	fx.static, fx.depth = C.STATIC.LEVEL[n], n -- (the set comes on before he does, and goes off after everything else has stopped)
	blink(0.09)
	local ways = table.clone(C.VISION.ARRIVALS)
	if lastWay then
		table.remove(ways, table.find(ways, lastWay)) -- (never the way he came the last time)
	end
	lastWay = ways[v.rng:NextInteger(1, #ways)]
	appear(v, pose, C.VISION.POSE, 8, 17, nil, lastWay)
	if not v.on() then
		return
	end
	blink(0.14)
	A.play("VisionIn", nil, { volume = 0.7 + 0.1 * n })
	v.t0, v.length = os.clock(), length
	fx.drain, fx.sway, fx.dark, fx.torch = 0.4 + 0.12 * n, 0.25 * n, 0.06 * n, 1 - 0.07 * n
	if n >= 2 then
		thought(0.6 + 0.1 * n)
	end
	local ok, err = pcall(V[kind], v)
	if not ok then
		warn("[Asper] vision " .. kind .. ": " .. tostring(err))
	end
	if v.on() then
		-- (whatever is left of the time, it's quiet: it isn't over just because it's gone)
		while v.sleep(0.05) do
		end
		if v.on() then
			A.play("VisionOut", nil, { volume = 0.8 })
			endMoment()
		end
	end
end

-- one of the small things. (Not a vision: nothing announces it, and he stays where he is)
function trick(kind, seed)
	if #boxes > 0 or not UIState.gameplay() then
		return
	end
	local v = begin()
	v.level, v.rng, v.length = 1, Random.new(seed), C.TRICK.LENGTH
	local ok, err = pcall(T[kind], v)
	if not ok then
		warn("[Asper] trick " .. tostring(kind) .. ": " .. tostring(err))
	end
	if v.on() then
		endMoment()
	end
end

--// CAUGHT ----------------------------------------------------------------------------------
-- root = where he stands (world), t0 = when it began (server). You are held; your eyes go where the clip was made for
local function caught(which, root, t0)
	local G = C[which]
	local v = begin()
	hidden = true
	local rig = CreatureRig.new("Asper", v.box)
	local a = lamp(rig, 1.7, 8)
	rig:play(G.clip, { at = math.max(0, now() - t0) })
	-- the tunnel goes out round the two of you: only the face is left
	local void = {}
	for i, w in { { 0, 0, 3.2, 9, 9, 0.2 }, { -3.4, 0, -1.5, 0.2, 9, 10 }, { 3.4, 0, -1.5, 0.2, 9, 10 }, { 0, 4.2, -1.5, 9, 0.2, 10 }, { 0, -4.2, -1.5, 9, 0.2, 10 } } do
		void[i] = make("Part", {
			Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false, Color = Color3.new(0, 0, 0), Material = Enum.Material.SmoothPlastic, Transparency = 1,
			Size = Vector3.new(w[4], w[5], w[6]), CFrame = root * CFrame.new(w[1], 5 + w[2], w[3]),
		}, v.box)
	end
	A.play(which == "DEAD_END" and "DeadEnd" or "Reveal", nil, { volume = which == "DEAD_END" and 1 or 0.7 })
	local c = cam()
	local start = root:ToObjectSpace(c.CFrame)
	c.CameraType = Enum.CameraType.Scriptable
	local struck = false
	RunService:BindToRenderStep("AsperCaught", Enum.RenderPriority.Camera.Value + 2, function(dt)
		local t = now() - t0
		rig:step(math.min(dt, 0.1), root)
		local face = facePoint(rig)
		a.WorldPosition = c.CFrame.Position + Vector3.new(0, 0.35, 0)
		for _, w in void do
			w.Transparency = 1 - smooth((t - 0.15) / (0.35 * G.move[2]))
		end
		local eye = root * G.from:Lerp(G.to, smooth((t - G.move[1]) / (G.move[2] - G.move[1])))
		local shake = 0.012 + 0.05 * smooth((t - G.hit + 1.4) / 1.4)
		local n = os.clock() * 9
		local want = CFrame.lookAt(eye, face:Lerp(root * Vector3.new(0, 5, 0), 0.25)) * CFrame.Angles(math.noise(n, 1) * shake, math.noise(n, 2) * shake, math.noise(n, 3) * shake * 2)
		c.CFrame = (root * start):Lerp(want, smooth(t / 0.3))
		if t >= G.hit and not struck then
			struck = true
			if which ~= "DEAD_END" then -- (that one has it in the recording, in time with the clip)
				A.play("Impact")
			end
			blink(1.3)
		end
	end)
	while v.on() and now() - t0 < G.length + 0.5 do
		task.wait()
	end
	RunService:UnbindFromRenderStep("AsperCaught")
	rig:destroy()
	-- (HorrorDeathScreen leaves the camera of anyone another creature killed to that creature)
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum and not char:GetAttribute("AllowDeath") and not player:GetAttribute("PermaDead") then
		c.CameraType, c.CameraSubject = Enum.CameraType.Custom, hum
	end
	if v.on() then
		endMoment()
	end
end

--// FROM THE SERVER -----------------------------------------------------------------------------
local isMad = false
event.OnClientEvent:Connect(function(what, a, b, c, d, e)
	if what == "observe" then
		Observers.observe(a, b, c, d)
	elseif what == "trick" then
		trick(a, b)
	elseif what == "manifest" then
		haunted = 1
		manifest()
	elseif what == "vision" then
		haunted = 1
		vision(a, b, c, d, e)
	elseif what == "mad" then
		isMad = true
		A.play("VisionIn", nil, { speed = 0.7, volume = 1 })
	elseif what == "calm" or what == "reset" then
		isMad = false
		Observers.stop()
		endMoment()
		if what == "reset" then
			haunted, told = 0, nil
		end
	elseif what == "note" then
		DeepNote.show()
	elseif what == "kill" then
		DeepNote.close()
		caught(a, b, c)
	elseif what == "reveal" then
		-- he's shown himself: two seconds
		A.play("Reveal", b)
		startle(1)
		blink(0.06)
		fx.sway, fx.drain = a and 1.6 or 0.6, a and 0.8 or 0.3
		task.delay(C.RAGE.WINDOW, function()
			if #boxes == 0 then
				fx.sway, fx.drain = 0, 0
			end
		end)
	end
end)

--// HIS ANGER ------------------------------------------------------------------------------------------
local G = C.ANGER
local angry -- { loops, nextAt } while he is
local danger = 0 -- (eased: 1 = he's coming, or as good as here)
local function angerStep(dt, t, raging, up)
	if raging and not angry then
		angry = { loops = {}, nextAt = {} }
		for i, b in G.BEDS do
			angry.loops[i] = DeepSound.loop(b.take, nil, { from = b.from, to = b.to })
		end
		for kind, e in G.EVENTS do
			angry.nextAt[kind] = t + 9 + rng:NextNumber(e.gap[1], e.gap[2]) * 0.5
		end
	elseif not raging and angry and rage < 0.02 then
		for _, l in angry.loops do
			l.stop()
		end
		angry = nil
	end
	local coming = raging and told and t - told.at < 1.2 and (told.clip == "CrawlFast" or told.clip == "Lunge" or told.clip == "Reveal") and 1 or 0
	danger += ((up and math.max(coming, 0.8 * near) or 0) - danger) * (1 - math.exp(-(coming > danger and 2.4 or 0.5) * dt))
	if not angry then
		return
	end
	for i, l in angry.loops do
		local b = G.BEDS[i]
		-- (never even: it comes in slow swells, and closes in when he does)
		l.level(rage * (b.level + (b.near - b.level) * danger) * (0.72 + 0.6 * math.noise(t * 0.17, i * 13) + 0.2 * math.noise(t * 1.1, i * 7)))
		l.player.PlaybackSpeed = b.take[3] * (1 + 0.16 * danger)
	end
	for kind, e in G.EVENTS do
		if raging and t > angry.nextAt[kind] then
			angry.nextAt[kind] = t + rng:NextNumber(e.gap[1], e.gap[2]) * (1 - 0.4 * danger)
			local layout, origin = DeepLayout.current()
			local eye, places = cam().CFrame.Position, {}
			for _, s in layout and DeepPath.samples(layout, eye - origin, e.range[2]) or {} do
				if (origin + s.pos - eye).Magnitude > e.range[1] then
					table.insert(places, s)
				end
			end
			local s = places[rng:NextInteger(1, math.max(1, #places))]
			if s then
				DeepSound.play(e.takes[rng:NextInteger(1, #e.takes)], origin + s.pos + Vector3.new(0, 3, 0), { near = 16, far = 260 })
				fx.rumble = math.max(fx.rumble or 0, (e.shake or 0) * (up and 1 or 0))
				for i = 1, e.dust or 0 do -- (and it comes down all round you)
					local near_ = DeepPath.samples(layout, eye - origin, 24)
					local q = near_[rng:NextInteger(1, math.max(1, #near_))]
					if q then
						task.delay(i * 0.35, fallingDust, origin + q.pos + Vector3.new(0, q.height - 0.5, 0), 1.6)
					end
				end
			end
		end
	end
end

--// EVERY FRAME --------------------------------------------------------------------------------------
local undo, undoFov
RunService:BindToRenderStep("AsperPre", Enum.RenderPriority.Camera.Value - 7, function()
	if undo then
		cam().CFrame *= undo:Inverse()
		cam().FieldOfView -= undoFov
		undo = nil
	end
end)

local heart
local loop, thoughtAt, glitchAt, glitchUntil, seenRage = nil, 0, 0, 0, nil
local stirAt, torch, hush = 0, 1, 1
local function ease(x, want, rate, dt)
	return x + (want - x) * (1 - math.exp(-rate * dt))
end
local ready = false
RunService:BindToRenderStep("Asper", Enum.RenderPriority.Last.Value + 2, function(dt)
	dt = math.min(dt, 0.1)
	local t = os.clock()
	local inside = player:GetAttribute("Biome") == "Catacombs"
	if not inside then
		if ready then
			ready = false
			endMoment()
			dropHim()
			grade.Enabled, blur.Enabled, gui.Enabled = false, false, false
			if loop then
				loop.stop()
				heart.stop()
				loop, heart = nil, nil
			end
			if angry then
				for _, l in angry.loops do
					l.stop()
				end
				angry = nil
			end
			startled, danger = 0, 0
			A.stopStatic()
			DeepNote.close()
			torch = 1
			player:SetAttribute("TorchShare", nil)
			mad, near, rage, faces, isMad = 0, 0, 0, 0, false
		end
		return
	end
	if not ready then
		ready = true
		gui.Enabled = true
		task.spawn(A.preload)
		task.spawn(function()
			CreatureRig.preload("Observer")
			CreatureRig.preload("Asper")
			-- a texture only comes once it's drawn, and until then they're plain white: so each stands before you for a moment as you
			-- arrive, all but see-through
			for _, name in { "Observer", "Asper" } do
				local rig = CreatureRig.new(name, workspace)
				rig.model.Name = "Warming"
				rig:fadeTo(0.985)
				local ends = os.clock() + 5
				while ready and os.clock() < ends do
					rig:step(RunService.RenderStepped:Wait(), cam().CFrame * CFrame.new(0, -3.5, -9) * CFrame.Angles(0, math.pi, 0))
				end
				rig:destroy()
			end
		end)
		loop = DeepSound.loop(C.LOOP)
		heart = DeepSound.loop(C.HEART.take, nil, { from = 0, to = 1.64 })
		stirAt = t + rng:NextNumber(20, 40)
	end
	local d = stepHim(dt)
	local char = player.Character
	local up = char and not char:GetAttribute("Downed") and UIState.gameplay()
	local raging = ReplicatedStorage:GetAttribute("AsperRage")
	if raging ~= seenRage then
		seenRage = raging
		if raging then
			endMoment() -- (whatever only you were seeing is over: from here on there's one of him, and it's everybody's)
		end
		if raging and now() - raging < 4 then
			A.play("Rage")
			fx.rumble = 1
		end
	end
	fx.rumble = math.max(0, (fx.rumble or 0) - dt / 5)
	mad = ease(mad, isMad and up and 1 or 0, 0.8, dt)
	near = ease(near, d and up and not hidden and 1 - smooth((d - 6) / 44) or 0, 1.4, dt)
	rage = ease(rage, raging and 1 or 0, 0.4, dt)
	angerStep(dt, t, raging, up)
	startled = math.max(0, startled - dt / 9)
	fx.kick *= math.exp(-7 * dt)
	faces = ease(faces, select(2, (ReplicatedStorage:GetAttribute("DeepFaces") or ""):gsub("1", "")) / 5, 0.3, dt)
	-- insane: every so often it all slips for a moment
	if mad > 0.5 and t > glitchAt then
		glitchAt = t + rng:NextNumber(5, 15)
		glitchUntil = t + rng:NextNumber(0.09, 0.3)
		if rng:NextNumber() < 0.35 then
			A.play("Whisper", nil, { volume = 0.35, speed = rng:NextNumber(0.7, 0.95) })
		end
	end
	local slip = t < glitchUntil and 1 or 0
	if (near > 0.55 or mad > 0.5) and up and #boxes == 0 and t > thoughtAt then
		thoughtAt = t + rng:NextNumber(16, 42)
		thought(0.7)
	end

	-- one of them, somewhere you aren't looking. Nothing to see
	if up and #boxes == 0 and t > stirAt then
		stirAt = t + rng:NextNumber(C.OBSERVER.STIR[1], C.OBSERVER.STIR[2])
		local layout, origin = DeepLayout.current()
		local eye, places = cam().CFrame.Position, {}
		for _, s in layout and not Observers.watching and DeepPath.samples(layout, eye - origin, 36) or {} do
			local pos = origin + s.pos + Vector3.new(0, 1.2, 0)
			if (pos - eye).Magnitude > 11 and (sees(pos) or -1) < 0.3 then
				table.insert(places, pos)
			end
		end
		if #places > 0 then
			local r = rng:NextNumber()
			A.play(r < 0.35 and "Skitter" or r < 0.55 and "Mask" or r < 0.75 and "Whisper" or r < 0.88 and "Creak" or "Bones", places[rng:NextInteger(1, #places)], { volume = rng:NextNumber(0.7, 1.3) })
		end
	end

	-- colour and light: added up once, here
	local breathe = math.sin(t * 0.7) * 0.5 + 0.5
	grade.Brightness = -0.03 * faces - 0.05 * near - 0.03 * mad - 0.3 * fx.dark - 0.02 * danger
	grade.Contrast = 0.05 * faces + 0.12 * near + 0.1 * mad * (0.7 + 0.3 * breathe) + 0.25 * fx.drain + 0.5 * slip + 0.08 * rage + 0.14 * danger * rage + 0.12 * fx.kick
	grade.Saturation = -0.12 * faces - 0.35 * near - 0.32 * mad - 0.65 * fx.drain - 0.6 * slip
	grade.TintColor = Color3.new(1, 1, 1):Lerp(Color3.fromRGB(206, 220, 198), math.clamp(0.7 * mad + 0.2 * near, 0, 1)):Lerp(Color3.fromRGB(230, 178, 164), rage * (0.45 + 0.4 * danger))
	grade.Enabled = true
	blur.Size = 9 * slip * mad + 3 * fx.dark * breathe
	blur.Enabled = blur.Size > 0.1
	local edge = math.clamp(0.18 * faces + 0.35 * near + 0.4 * mad + 0.9 * fx.dark + 0.4 * fx.drain + 0.14 * rage + 0.3 * danger * rage, 0, 1)
	for _, e in edges do
		e.BackgroundTransparency = 1 - edge * 0.85
	end
	black.BackgroundTransparency = t < blackUntil and 0 or math.min(1, black.BackgroundTransparency + dt * 9)

	-- the view: never fixed for long, never enough to lose your way
	local motion = GuiService.ReducedMotionEnabled and 0.25 or 1
	local s = (fx.sway + 0.75 * mad + 0.4 * near + 3 * fx.rumble) * motion
	local n = t * 0.45
	if s > 0.01 or fx.down > 0 or fx.fov ~= 0 or fx.turn ~= 0 or fx.kick > 0.01 then
		local pitch = math.asin(math.clamp(cam().CFrame.LookVector.Y, -1, 1))
		undo = CFrame.Angles(-pitch, 0, 0) * CFrame.Angles(0, fx.turn * (motion < 1 and 0.4 or 1), 0) * CFrame.Angles(pitch, 0, 0)
			* CFrame.Angles((-1.15 - pitch) * fx.down + 0.05 * fx.kick * motion, 0, 0.03 * fx.kick * motion)
			* CFrame.Angles(math.rad(1.1 * s * math.noise(n, 3)), math.rad(1.3 * s * math.noise(n, 7)), math.rad(2.6 * s * math.noise(n * 0.8, 11)))
			* CFrame.Angles(math.noise(t * 14, 1) * 0.008 * fx.rumble * motion, math.noise(t * 14, 5) * 0.008 * fx.rumble * motion, 0)
		undoFov = math.clamp(fx.fov * motion + 2.5 * mad * math.sin(t * 0.5) + 6 * slip * mad * motion - 13 * fx.kick * motion, -45, 42)
		if player:GetAttribute("DeathScare") or cam().CameraType == Enum.CameraType.Scriptable then
			undo = nil -- (somebody else has the camera)
		else
			cam().CFrame *= undo
			cam().FieldOfView += undoFov
		end
	end

	-- the air: the pipe comes up under everything, and the place goes further away. While a vision's on, the static
	loop.level((0.3 * near + 0.1 * mad + 0.05 * faces + 0.08 * rage) * (0.85 + 0.3 * math.noise(t * 0.3, 2)))
	loop.player.PlaybackSpeed = C.LOOP[3] * (1 - 0.14 * near)
	local beat = math.clamp(math.max(startled, 0.75 * near, rage * (0.3 + 0.7 * danger), 0.35 * mad), 0, 1)
	heart.level(up and C.HEART.level * beat * beat or 0)
	heart.player.PlaybackSpeed = C.HEART.take[3] * (1 + C.HEART.faster * beat)
	hush = ease(hush, fx.hush or 1, 2, dt)
	DeepSound.ear(-16 * near - 9 * mad - 14 * fx.drain, -5 * near + 3 * mad * math.sin(t * 0.9), 3 * near + 2 * mad, hush)
	A.static(up and fx.static or 0, fx.depth or 1, dt)
	-- (your light: SpinetinglerFlashlight reads this)
	local want = (up and fx.torch or 1) * (1 - 0.12 * near) * (slip > 0 and 0.35 or 1) * (1 - 0.55 * math.min(1, fx.rumble) * math.max(0, math.noise(t * 11, 2) * 2))
	torch = ease(torch, want, 9, dt)
	if math.abs((player:GetAttribute("TorchShare") or 1) - torch) > 0.01 then
		player:SetAttribute("TorchShare", torch)
	end
end)

Observers.start({
	event = event, rng = rng, fx = fx, cam = cam, blocked = blocked, sees = sees, onScreen = onScreen, blink = blink, lamp = lamp, startle = startle,
	quiet = function()
		return not hidden and #boxes == 0 and UIState.gameplay()
	end,
})
