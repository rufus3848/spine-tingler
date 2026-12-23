--[[
	AsperObservers: your own observer. Where it could really be standing, what it does there, and how it leaves.
	------------------------------------------------------------
	ModuleScript in ReplicatedStorage, client only, used by AsperClient. The server says when (and which kind to try); this finds a place
	for it, plays it, and says when you truly saw it. It never touches you: the ones that come at you go through you.

	Observers.start(E)     E = what AsperClient lends: { event, rng, fx, cam, blocked, sees, onScreen, blink, lamp, startle(0-1), quiet() }
	                       (quiet = nothing else is on that shows him or stops you looking)
	Observers.observe(id, kind, window, alone)      Observers.stop()      Observers.watching

	A KIND is an entry in KIND: { spot(E, inFront) > a place, clips, look = "you" | "away", act(me, dt, t) > true when it's time to go, leave }
	  me = { rig, cf, p, kind, seenAt, seenFor, visible, d (studs), t0, stared, light, at (its feet, for the server) }
	  leave: "Retreat" (back round its edge), "Into" (whatever its feet are on), "None" (it's already gone), or nil: one of the ways through the floor
	To add one: an entry here, its weight and hold in AsperConfig.OBSERVER, and a clip in assets/Asper/source/observer_anim.py if it needs one.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local C = require(script.Parent:WaitForChild("AsperConfig"))
local A = require(script.Parent:WaitForChild("AsperSound"))
local CreatureRig = require(script.Parent:WaitForChild("CreatureRig"))
local DeepLayout = require(script.Parent:WaitForChild("DeepLayout"))
local DeepPath = require(script.Parent:WaitForChild("DeepPath"))

local O = C.OBSERVER
local TALL = O.SIZE
local UP = Vector3.yAxis
local Observers = {}
local E, rng -- (AsperClient's)

local function flat(v)
	return Vector3.new(v.X, 0, v.Z)
end
local function smooth(t)
	t = math.clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end
local function unit(v, other)
	return v.Magnitude > 0.05 and v.Unit or other or Vector3.zAxis
end

local solids = RaycastParams.new()
solids.FilterType = Enum.RaycastFilterType.Include
local room = OverlapParams.new()
room.FilterType = Enum.RaycastFilterType.Include

-- standing still or walking (not sprinting, not sliding)
local function unhurried()
	local char = Players.LocalPlayer.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	return root ~= nil and flat(root.AssemblyLinearVelocity).Magnitude < O.CALM_SPEED
end

--// WHERE ----------------------------------------------------------------
-- one of these places. inFront = only one before your eyes will do; else out of your sight, if there is such a place
local function choose(out, inFront)
	local front, rest = {}, {}
	for _, p in out do
		table.insert(p.ahead and front or rest, p)
	end
	local from = (inFront or #rest == 0) and front or rest
	return from[rng:NextInteger(1, math.max(1, #from))]
end

-- the places in the tunnels round you, in the world: test(s, pos, d, toYou, eye) > the place, or nil
local function among(range, test)
	local layout, origin = DeepLayout.current()
	local out = {}
	if layout then
		local eye = E.cam().CFrame.Position
		for _, s in DeepPath.samples(layout, eye - origin, range) do
			if s.pos.Y > -6.5 then -- (not standing under water)
				local pos = origin + s.pos
				local p = test(s, pos, (pos - eye).Magnitude, unit(flat(eye - pos)), eye)
				if p then
					p.s = s
					p.head = p.head or p.at + Vector3.new(0, 2.6, 0) * TALL
					p.look = p.look or unit(flat(eye - p.at))
					if p.ahead == nil then
						p.ahead = E.onScreen(p.head)
					end
					table.insert(out, p)
				end
			end
		end
	end
	return out
end

-- plainly in the open, from `near` to `far` studs off. (Before your eyes it comes up out of the dark, never close to)
local function open(near, far, arm)
	return function(inFront)
		return choose(among(far, function(s, pos, d, _, eye)
			local head = pos + Vector3.new(0, 2.6, 0) * TALL
			if d > near and (arm == nil or (s.arm ~= nil) == arm) and not E.blocked(eye, head) then
				local side = not s.arm and unit(flat(eye - pos)):Cross(UP) * rng:NextNumber(-1, 1) * math.min(3, s.half * 0.35) or Vector3.zero
				if side.Magnitude > 0.1 and E.blocked(eye, head + side) then
					side = Vector3.zero
				end
				return { at = pos + side }
			end
			return nil
		end), inFront)
	end
end

-- behind something in a chamber (a pillar, a heap, a block): its body hidden, its face not
local function hiding(layout, origin, eye, out)
	room.FilterDescendantsInstances = { workspace:FindFirstChild("TombRooms") }
	for _, c in layout:near(eye - origin, 40) do
		local node = layout:node(c[1], c[2])
		if node.radius > 6 and node.poi ~= "Root" then
			for k = 0, 9 do
				local a = k * math.pi / 5 + rng:NextNumber(0, 0.6)
				local pos = origin + node.pos + Vector3.new(math.cos(a), 0, math.sin(a)) * node.radius * rng:NextNumber(0.35, 0.82)
				local d = (pos - eye).Magnitude
				if d > C.OBSERVER.APPROACH + 1 and d < 34 and pos.Y > origin.Y - 6.5 and E.blocked(eye, pos + Vector3.new(0, 1, 0) * TALL) then
					local toYou = flat(eye - pos).Unit
					local side = toYou:Cross(Vector3.yAxis) * 0.42 * TALL
					local head = pos + Vector3.new(0, 2.6, 0) * TALL
					local shows = not E.blocked(eye, head) or not E.blocked(eye, head + side) or not E.blocked(eye, head - side)
					if shows and (d > 16 or not E.onScreen(head)) and #workspace:GetPartBoundsInRadius(pos + Vector3.new(0, 1.7, 0) * TALL, 0.65 * TALL, room) == 0 then
						table.insert(out, { at = pos, look = toYou, head = head, ahead = E.onScreen(head) })
					end
				end
			end
		end
	end
end

local function behind(inFront)
	local layout, origin = DeepLayout.current()
	local out = {}
	if layout then
		hiding(layout, origin, E.cam().CFrame.Position, out)
	end
	return choose(out, inFront)
end

-- half behind the edge of a passage: its left side showing, its right side in the rock's shadow
local function edge(kind)
	return function(inFront)
		return choose(among(34, function(s, pos, d, toYou, eye)
			if not s.arm or d < O.APPROACH + 1 or s.d > s.node.radius + 5.5 then
				return nil
			end
			local left = toYou:Cross(UP) * -1
			for _, k in { 0.75, 0.45, 0.1, -0.2, -0.5, -0.8 } do
				local at = pos + Vector3.new(-s.dir.Z, 0, s.dir.X) * k * (s.half - 0.5)
				local h = at + Vector3.new(0, 1.9, 0) * TALL
				if E.blocked(eye, h - left * 0.45 * TALL) and not E.blocked(eye, h + left * 0.42 * TALL) then
					-- (it leans out from behind the rock, if there's rock enough to have been behind)
					local leans = kind == "Peek" and E.blocked(eye, at + (Vector3.new(0, 1.9, 0) - left * 1.3) * TALL)
					local ahead = E.onScreen(at + Vector3.new(0, 2, 0) * TALL)
					return (leans or d > 16 or not ahead) and { at = at, look = toYou, head = at + Vector3.new(0, 2.4, 0) * TALL, ahead = ahead, leans = leans } or nil
				end
			end
			return nil
		end), inFront)
	end
end

local function wedged(inFront)
	return choose(among(34, function(s, pos, d, toYou, eye)
		if s.arm and d > 15 and s.half < 4 and not E.blocked(eye, pos + Vector3.new(0, s.height - 1.6, 0)) then
			local at = pos + Vector3.new(0, s.height - 2.35 * TALL, 0) + Vector3.new(-s.dir.Z, 0, s.dir.X) * math.max(0, s.half - 1.3) * (rng:NextNumber() < 0.5 and 1 or -1)
			return { at = at, look = toYou, floor = pos, head = at + Vector3.new(0, 0.6, 0) * TALL }
		end
		return nil
	end), inFront)
end

-- upside down from the roof of a passage, its face as high as yours
local function hung(inFront)
	return choose(among(34, function(s, pos, d, toYou, eye)
		local head = pos + Vector3.new(0, s.height - 2.7 * TALL, 0)
		if s.arm and d > 14 and s.height < 9.2 and not E.blocked(eye, head) then
			return { at = pos + Vector3.new(0, s.height - 0.1, 0), look = toYou, up = -UP, floor = pos, head = head }
		end
		return nil
	end), inFront)
end

-- facing the wall of a passage, a forehead's reach from it
local function atWall(inFront)
	return choose(among(32, function(s, pos, d, _, eye)
		if not s.arm or d < 16 then
			return nil
		end
		local side = Vector3.new(-s.dir.Z, 0, s.dir.X) * (rng:NextNumber() < 0.5 and 1 or -1)
		local at = pos + side * math.max(0, s.half - 0.72 * TALL)
		return not E.blocked(eye, at + Vector3.new(0, 2.2, 0) * TALL) and { at = at, look = side } or nil
	end), inFront)
end

-- along the roof of a passage, from ahead of you to over your head and on
local function above(inFront)
	local layout, origin = DeepLayout.current()
	return choose(among(30, function(s, pos, d, _, eye)
		if not s.arm or d < 12 or E.blocked(eye, pos + Vector3.new(0, s.height - 1.4, 0)) then
			return nil
		end
		local toward = s.dir:Dot(eye - pos) > 0 and 1 or -1
		local last = toward > 0 and s.arm.len or s.node.radius + 0.5
		if math.abs(last - s.d) < 9 then
			return nil -- (hardly any roof left to crawl along)
		end
		local base = origin + Vector3.new(s.node.pos.X, 0, s.node.pos.Z)
		local function on(k) -- (k studs further on)
			local along = s.d + toward * k
			return base + s.dir * along + UP * (DeepLayout.floorAlong(s.node, s.arm, along) + s.height - 0.12)
		end
		return { at = on(0), look = s.dir * toward, up = -UP, floor = pos, head = pos + Vector3.new(0, s.height - 1.2, 0), on = on, run = math.abs(last - s.d) - 0.5 }
	end), inFront)
end

-- the rock its feet are braced on, whichever foot is nearer to some: which way into it (a wall, the roof or the floor), how far from its hips
local function footing(rig, cf)
	solids.FilterDescendantsInstances = { workspace:FindFirstChild("TombRooms") }
	local hips = rig:point("Hips")
	local best, into, far = math.huge, -Vector3.yAxis, 0
	for _, dir in { cf.RightVector, -cf.RightVector, Vector3.yAxis, -Vector3.yAxis } do
		local hit = workspace:Raycast(hips, dir * 9, solids)
		for _, foot in { "FootL", "FootR" } do
			local short = hit and hit.Distance - (rig:point(foot) - hips):Dot(dir)
			if short and short < best then
				best, into, far = short, dir, hit.Distance
			end
		end
	end
	return into, far
end

--// WHAT THEY DO -----------------------------------------------------------------
-- turned to you: at once, or not until it has you
local function face(me)
	local to = unit(flat(me.eye - me.cf.Position), me.p.look)
	me.cf = CFrame.lookAlong(me.cf.Position, to)
end
local function sting(me, kind, volume)
	A.play(kind or "Sting", nil, { volume = volume or 1 })
	E.startle(math.min(1, volume or 1))
end

local KIND = {
	End = { spot = open(24, O.RANGE, true), clips = { "Watch", "Watch", "Shift", "Tilt", "Wrong" }, rises = true },
	Distant = { spot = open(18, O.RANGE, false), clips = { "Watch", "Tilt", "Wrong", "Shift" }, rises = true },
	Corner = { spot = edge("Corner"), clips = { "Cower" }, leave = "Retreat" },
	Cower = { spot = edge("Cower"), clips = { "Cower" }, leave = "Retreat" },
	Peek = { spot = edge("Peek"), clips = { "Tilt", "Watch" }, leave = "Retreat", shy = true },
	Behind = { spot = behind, clips = { "Watch", "Tilt", "Wrong" }, shy = true },
	Wedge = { spot = wedged, clips = { "Wedge" }, leave = "Into" },
	Beckon = { spot = open(19, 36), clips = { "Beckon" }, rises = true },
	Dance = { spot = open(20, 38), clips = { "Dance" }, rises = true, neck = 0.4 },
}

-- by its feet from the roof: it lets itself down, turns a little this way and that, and goes back up into the stone
KIND.Hang = {
	spot = hung, clips = { "Hang" }, leave = "Into",
	act = function(me, _, t)
		local down = smooth((t - me.t0) / 1.6)
		me.shift = UP * 3.1 * TALL * (1 - down)
		if not me.creaked or t > me.creaked then
			me.creaked = t + rng:NextNumber(1.3, 2.2)
			A.play("Creak", me.head)
		end
	end,
}

-- it isn't pointing at you
KIND.Point = {
	spot = open(18, 34), clips = { "Point" }, rises = true,
	act = function(me, _, t)
		if me.seenAt and not me.pointed and t > me.seenAt + 0.8 then
			me.pointed = true
			local back = me.eye - unit(flat(E.cam().CFrame.LookVector)) * 7 - Vector3.new(0, 3, 0)
			A.play(rng:NextNumber() < 0.5 and "Skitter" or "Laugh", back, { volume = 1.3 })
			A.play("Whisper", back + Vector3.new(0, 3, 0), { volume = 0.9 })
		end
	end,
}

-- its forehead on the wall. Until it notices you
KIND.Knock = {
	spot = atWall, clips = { "Knock" }, away = true,
	act = function(me, _, t)
		if me.turned then
			return
		end
		local beat = math.floor((me.rig.t - 0.62) / 1.6)
		if beat ~= me.beat then
			me.beat = beat
			A.play("KnockHit", me.head, { volume = 0.9 })
		end
		if me.d < 17 or (me.seenAt and t > me.seenAt + 1.5) then
			me.turned = true
			face(me)
			me.rig.gaze, me.rig.quick = me.eye, 14
			me.rig:play("Watch", { fade = 0.09 })
			A.play("Bones", me.head, { volume = 2 })
			sting(me)
			me.leaveAt = t + rng:NextNumber(0.8, 1.4)
		end
	end,
}

-- somebody sat on the floor, crying. The head comes round by itself
KIND.Rock = {
	spot = open(17, 32), clips = { "Rock" }, away = true,
	act = function(me, _, t)
		if me.turned then
			return
		end
		if t > (me.criedAt or 0) then
			me.criedAt = t + rng:NextNumber(2.2, 3.6)
			A.play("Whimper", me.head)
		end
		if me.d < 15 or (me.seenAt and t > me.seenAt + 1.8) then
			me.turned = true
			me.rig:play("Snap", { at = 0.28, fade = 0.03 })
			A.play("Bones", me.head, { volume = 2.4 })
			sting(me, nil, 1.1)
			me.leaveAt = t + 1.2
		end
	end,
}

-- over the roof towards you, taking its time. When it knows you've seen it, it doesn't any more
KIND.Overhead = {
	spot = above, clips = { "Crawl" }, leave = "Into", bold = true, neck = 1.4,
	act = function(me, dt, t)
		local p = me.p
		local bolt = me.seenAt and t > me.seenAt + 1.1
		if bolt and not me.bolted then
			me.bolted = true
			me.rig:play("Scurry", { fade = 0.12 })
			A.play("Skitter", me.head, { volume = 1.6 })
			sting(me, nil, 0.8)
		end
		local speed = bolt and 25 or (me.seenAt and 0.5 or 3)
		me.gone = (me.gone or 0) + speed * dt
		me.phase = me.gone / (bolt and 9.4 or 1.3) % 1
		me.cf = CFrame.lookAlong(p.on(math.min(me.gone, p.run)), p.look, -UP)
		if t > (me.gritAt or 0) then
			me.gritAt = t + (bolt and 0.12 or 0.6)
			A.play(bolt and "Slap" or "Scrape", me.head, { volume = bolt and 1.6 or 0.6 })
		end
		return me.gone >= p.run
	end,
}

-- it only moves when you aren't looking. Stare, and it's your light that gives up
KIND.Creep = {
	spot = open(24, 38, true), clips = { "Creep" }, bold = true, neck = 0.5, leave = "None",
	start = function(me)
		me.step, me.unseen, me.phase = 0, 0, 0
	end,
	act = function(me, dt, t)
		me.unseen = me.visible and 0 or me.unseen + dt
		me.phase = me.step / 5
		local function nearer()
			me.unseen, me.movedAt, me.stared = 0, t, 0
			local best, off = nil, math.huge
			for _, q in among(me.d + 4, function(_, pos, d, _, eye)
				return d < me.d - 2.5 and not E.blocked(eye, pos + Vector3.new(0, 2.6, 0) * TALL) and { at = pos, d = d, ahead = false } or nil
			end) do
				local x = math.abs(q.d - math.max(7.5, me.d * 0.62))
				if x < off then
					best, off = q, x
				end
			end
			me.step = math.min(4, me.step + 1)
			if best then
				me.cf = CFrame.lookAlong(best.at, best.look)
				me.p.at = best.at
			end
			A.play("Scrape", me.cf.Position + UP, { volume = 1.1 })
			A.play("Bones", me.cf.Position + UP * 3, { volume = 0.9 })
		end
		if me.dark then
			if t > me.dark then
				me.dark = nil
				E.fx.torch = 1
				sting(me, me.step >= 3 and "Sting" or "Tingle", 0.7 + 0.1 * me.step)
			end
		elseif me.seenAt and me.unseen > 0.3 and me.step < 4 and t > (me.movedAt or 0) + 0.8 then
			nearer()
			me.stung = false
		elseif me.visible and me.step > 0 and not me.stung then
			me.stung = true
			sting(me, me.step >= 3 and "Sting" or "Tingle", 0.7 + 0.1 * me.step)
		elseif me.seenAt and me.step < 4 and t > (me.movedAt or me.seenAt) + 4 then
			me.dark = t + 0.42 -- (you stared it out: so there's no light to do it by)
			E.fx.torch = 0
			A.play("Mask", nil, { volume = 0.7 })
			nearer()
		end
		-- near enough
		if me.step >= 4 or me.d < 9.5 then
			me.lastAt = me.lastAt or t + 0.9
			if me.visible and t > me.lastAt or t > me.lastAt + 6 then
				E.fx.torch = 1
				Observers.pounce(me)
				return true
			end
		end
		return t > me.t0 + 38
	end,
}

-- it stands there. Then it doesn't
KIND.Rush = {
	spot = open(21, 36, true), clips = { "Watch", "Wrong" }, rises = true, bold = true, leave = "None",
	act = function(me, dt, t)
		if not me.seenAt then
			return false
		end
		if not me.running then
			if t > me.seenAt + 0.9 then
				me.running = t
				me.rig.gaze = nil
				me.rig:play("Scurry", { fade = 0.12 })
				A.play("Growl", me.head, { volume = 1.6, speed = 1.7 })
				E.fx.torch = 0.55
			end
			return false
		end
		local at = me.cf.Position
		local to = flat(me.eye - at)
		local dir = unit(to, me.p.look)
		local step = math.min(to.Magnitude, 27 * dt)
		local floor = me.eye.Y - 4.9
		me.cf = CFrame.lookAlong(Vector3.new(at.X, at.Y + (floor - at.Y) * math.min(1, 3 * step / math.max(1, to.Magnitude)), at.Z) + dir * step, dir)
		if t > (me.slapAt or 0) then
			me.slapAt = t + 0.1
			A.play("Slap", me.cf.Position + UP, { volume = 2.2, speed = 1.3 })
		end
		if to.Magnitude < 8 then
			E.fx.torch = 1
			Observers.pounce(me)
			return true
		end
		if t > me.running + 2.6 then
			E.fx.torch = 1
			return true
		end
		return false
	end,
}

-- one. And another, and another
KIND.Crowd = {
	spot = open(18, 34), clips = { "Watch", "Wrong", "Tilt" }, rises = true,
	start = function(me)
		me.extra = {}
		local taken = { me.p.at }
		local list = among(38, function(_, pos, d, _, eye)
			return d > 14 and not E.blocked(eye, pos + Vector3.new(0, 2.6, 0) * TALL) and { at = pos } or nil
		end)
		for _ = 1, 40 do
			local q = list[rng:NextInteger(1, math.max(1, #list))]
			if not q or #me.extra >= 4 then
				break
			end
			local free = true
			for _, at in taken do
				free = free and (at - q.at).Magnitude > 3.4
			end
			if free then
				table.insert(taken, q.at)
				table.insert(me.extra, { q = q, at = 0.7 + 0.45 * #me.extra })
			end
		end
	end,
	act = function(me, dt, t)
		for _, x in me.extra do
			if not x.rig and me.seenAt and t > me.seenAt + x.at then
				x.rig = CreatureRig.new("Observer", workspace)
				x.rig:play("Rise", { at = 0.7 })
				x.cf = CFrame.lookAlong(x.q.at, x.q.look)
				x.t0 = t
				A.play("Bones", x.q.head, { volume = 1.2 })
				A.play("Mask", x.q.head, { volume = 1.4 })
				me.leaveAt = math.max(me.leaveAt or 0, t + 1.5)
			end
			if x.rig then
				x.rig.gaze = me.eye
				if x.rig:done() then
					x.rig:play(rng:NextNumber() < 0.5 and "Watch" or "Tilt", { fade = 0.4 })
				end
				x.rig:step(dt, x.cf - UP * 1.4 * TALL * (1 - smooth((t - x.t0) / 0.9)))
			end
		end
	end,
}

--// GOING ----------------------------------------------------------------------
-- at your face, all of it at once; and before it touches you there is nothing there
function Observers.pounce(me)
	local rig, from = me.rig, me.cf
	rig.gaze = nil
	rig:play("Leap", { fade = 0.05 })
	A.play("Shriek")
	E.startle(1)
	local t0 = os.clock()
	while os.clock() - t0 < 0.3 and not me.stop do
		local dt = math.min(0.1, RunService.RenderStepped:Wait())
		local look = E.cam().CFrame
		local k = ((os.clock() - t0) / 0.3) ^ 1.6
		-- (its face ends up where yours is, whatever the ground does)
		local want = CFrame.lookAlong(look.Position + flat(look.LookVector).Unit * 2.1 - UP * 2.75 * TALL, -unit(flat(look.LookVector)))
		rig:step(dt, from:Lerp(want, k))
		if me.light then
			me.lightAt.WorldPosition = look.Position + look.LookVector * 0.6
			me.light.Brightness = 1.5
		end
	end
	E.blink(0.22)
	rig:fadeTo(1)
end

-- back round the edge, into the rock its feet are on, or through the floor: dropped, dragged, or off along the passage on all fours
local function leave(rig, cf, how, p, me)
	local stopped = function()
		return me and me.stop
	end
	local ways = { "Drop", "Drop", "Sink", "Sink", "Scuttle" }
	how = how or ways[rng:NextInteger(1, #ways)]
	if how == "Scuttle" and not (p.s and p.s.arm) then
		how = "Drop"
	end
	if how == "None" then
		return
	end
	local right = cf.RightVector
	local clip = ({ Retreat = "Retreat", Drop = "Vanish", Sink = "Sink", Scuttle = "Scurry" })[how]
	local length = ({ Retreat = 0.6, Into = 0.75, Drop = 0.62, Sink = 2.1, Scuttle = 1.3 })[how]
	local into, far = Vector3.zero, 0
	if how == "Into" then
		into, far = footing(rig, cf)
		far += 2.4 * TALL -- (until its head has followed)
		A.play("Scrape", cf.Position, { volume = 1.2 })
	elseif how == "Sink" then
		A.play("Scrape", cf.Position + UP, { volume = 1.4 })
		A.play("Throat", cf.Position + UP * 3, { volume = 1.4 })
	elseif how == "Drop" then
		A.play("Slap", cf.Position + UP, { volume = 1.6, speed = 0.8 })
	end
	A.play(how == "Sink" and "Bones" or "Skitter", cf.Position + Vector3.new(0, 0.5, 0), { volume = 1.4 })
	if clip then
		rig:play(clip, { fade = 0.08 })
	end
	local away = Vector3.zero
	if how == "Scuttle" then
		rig.gaze = nil
		away = p.s.dir * (p.s.dir:Dot(cf.Position - E.cam().CFrame.Position) > 0 and 1 or -1)
	end
	local t0 = os.clock()
	while os.clock() - t0 < length and not stopped() do
		local dt = math.min(0.1, RunService.RenderStepped:Wait())
		local t = os.clock() - t0
		local k = smooth(t / length)
		if how == "Retreat" then
			rig:step(dt, cf + right * (2.4 * TALL * k))
		elseif how == "Into" then
			rig:step(dt, cf + into * (far * k))
		elseif how == "Drop" then
			rig:step(dt, cf - UP * 2.6 * TALL * smooth((t - 0.26) / 0.34))
		elseif how == "Sink" then -- (in jerks: something has it by the feet)
			local u = math.clamp((t - 0.35) / (length - 0.35), 0, 1)
			rig:step(dt, cf - UP * 4.6 * TALL * (0.75 * u * u + 0.25 * math.floor(u * 4) / 4))
		else
			rig:step(dt, CFrame.lookAlong(cf.Position + away * 24 * math.max(0, t - 0.12), cf.LookVector:Lerp(away, math.min(1, t * 7)) + right * 0.01))
			rig:fadeTo(smooth((t - 0.75) / 0.5))
		end
		if me and me.light then
			me.light.Brightness = 0.35 * (1 - k)
		end
	end
end

--// ONE OF THEM, FROM BEGINNING TO END -----------------------------------------------
function Observers.stop()
	if Observers.watching then
		Observers.watching.stop = true
		Observers.watching = nil
	end
end

local names = {}
for k in KIND do
	table.insert(names, k)
end
table.sort(names)

function Observers.observe(id, kind, window, alone)
	Observers.stop()
	local me = { id = id }
	Observers.watching = me
	local _, origin = DeepLayout.current()
	local ends = os.clock() + window
	local p
	local inFront = rng:NextNumber() < (alone and O.SOLO_AHEAD or O.AHEAD)
	local tried, last, calm = 0, os.clock(), 0 -- (how long it has looked for a place: only while you're in no hurry)
	while not me.stop and os.clock() < ends and not p do
		local dt = os.clock() - last
		last += dt
		calm = unhurried() and calm + dt or 0
		if calm < O.CALM_TIME then
			task.wait(0.1)
			continue
		end
		tried += dt
		if tried > (inFront and 1.6 or 4) then
			kind = names[rng:NextInteger(1, #names)] -- (nowhere here for that: any other way of being seen will do, but those that go for you)
			if O.EARLY[kind] then
				kind = "End"
			end
		end
		p = E.quiet() and KIND[kind].spot(inFront and tried < 10)
		if not p then
			task.wait(0.4)
		end
	end
	if not p or me.stop then
		if not me.stop then
			E.event:FireServer("missed", id)
			Observers.watching = nil
		end
		return
	end

	local K = KIND[kind]
	local rig = CreatureRig.new("Observer", workspace)
	me.rig, me.kind, me.p, me.t0 = rig, kind, p, os.clock()
	me.lightAt, me.light = E.lamp(rig, 0, 9)
	me.light.Color = Color3.fromRGB(214, 196, 168)
	me.eye, me.d, me.head, me.shift = E.cam().CFrame.Position, (E.cam().CFrame.Position - p.head).Magnitude, p.head, Vector3.zero
	me.cf = CFrame.lookAlong(p.at, kind == "Rock" and -p.look or p.look, p.up or UP)
	rig.neck = K.neck or 0.9
	local rising = K.rises and p.ahead and rng:NextNumber() < O.RISE
	rig:play(rising and "Rise" or K.clips[rng:NextInteger(1, #K.clips)])
	if rising then
		A.play("Scrape", p.at + UP, { volume = 1.2 })
		A.play("Bones", p.at + UP * 2, { volume = 1.2 })
	elseif rng:NextNumber() < 0.5 then
		A.play("Mask", p.head, { volume = 0.8 }) -- (stone on stone, once. It might be anything)
	end
	local shown = p.ahead and not p.leans and not rising and kind ~= "Hang" and 0 or 1 -- (0 = still the dark, 1 = there)
	local lean = p.leans and 0 or 1 -- (how far out it has leaned)
	local right = p.look:Cross(UP)
	me.seenFor, me.stared = 0, 0
	local first = me.d
	local calls = os.clock() + rng:NextNumber(O.CALLS[1], O.CALLS[2])
	local dies = ends + 12 -- (stood somewhere good: a little longer to be found)
	if K.start then
		K.start(me)
	end
	local ok, err = pcall(function()
		while not me.stop do
			local dt = math.min(0.1, RunService.RenderStepped:Wait())
			local t = os.clock()
			if rig:done() then
				local clip = kind == "Beckon" and "Watch" or K.clips[rng:NextInteger(1, #K.clips)]
				if not (me.turned or kind == "Point" and me.pointed) then
					rig:play(clip, { fade = 0.3 })
				end
			end
			lean = math.min(1, lean + dt / 2.6)
			me.eye = E.cam().CFrame.Position
			if not (K.away and not me.turned) and not me.running and kind ~= "Rock" then
				rig.gaze = me.eye -- (its head is always turned to you)
			end
			local finished = K.act and K.act(me, dt, t)
			if finished then
				break
			end
			local up = rising and UP * -1.5 * TALL * (1 - smooth((t - me.t0) / 1)) or Vector3.zero
			local cf = me.cf + me.shift + up + right * (1.7 * TALL * (1 - smooth(lean)))
			rig:step(dt, cf, me.phase)
			me.head = rig:point("Head")
			me.d = (flat(me.eye) - flat(me.head)).Magnitude
			me.lightAt.WorldPosition = me.head + unit(me.eye - me.head) * 1.3
			shown = math.min(1, shown + dt / O.FADE)
			rig:fadeTo(1 - smooth(shown))
			me.light.Brightness = (0.45 + 1.2 * smooth((me.d - 12) / 26)) * shown
			local visible = me.d < O.RANGE and E.onScreen(me.head) and not E.blocked(me.eye, me.head)
			if not visible and (K.leave == "Retreat" or kind == "Behind") then
				local side = me.head + right * -0.42 * TALL
				visible = me.d < O.RANGE and E.onScreen(side) and not E.blocked(me.eye, side - Vector3.new(0, 0.5, 0))
			end
			if visible and (lean < 0.55 or shown < 0.7 or (rising and t < me.t0 + 0.8)) then
				visible = false -- (hardly any of it has come round the edge, or out of the dark, yet)
			end
			me.visible = visible
			-- caught out: look straight at one that's hiding and it goes sooner
			me.stared = visible and (E.sees(me.head) or 0) > 0.985 and me.stared + dt or 0
			if me.seenAt and me.stared > 0.45 and K.shy then
				me.leaveAt = math.min(me.leaveAt, t + rng:NextNumber(0.1, 0.5))
			end
			me.seenFor = visible and me.seenFor + dt or math.max(0, me.seenFor - dt)
			if not me.seenAt and me.seenFor >= O.SEEN_TIME then
				me.seenAt = t
				E.event:FireServer("seen", id, (p.floor or p.at) - origin)
				local hold = O.HOLD[kind]
				me.leaveAt = t + rng:NextNumber(hold[1], hold[2])
				-- the sight of it
				if not K.away and rng:NextNumber() < O.STING then
					sting(me, me.d < 27 and "Sting" or "Tingle", 0.85 + 0.35 * smooth((34 - me.d) / 18))
				else
					E.startle(0.4)
				end
				if rng:NextNumber() < O.WHISPER then
					task.delay(0.5, A.play, "Whisper", me.head, { volume = rng:NextNumber(1, 1.4), speed = rng:NextNumber(0.88, 1.06) })
				end
			end
			if not me.seenAt and t > calls then -- (you haven't looked its way: it clears its throat)
				calls = math.huge
				A.play("Notice", me.head)
			end
			if (me.leaveAt and t > me.leaveAt and (visible or t > me.leaveAt + 3)) or t > dies or (not K.bold and (me.d < O.APPROACH or me.d < first - 9) and not me.turned) then
				if K.away and not me.turned and t < dies then
					continue -- (never without having looked round)
				end
				break
			end
		end
		if not me.stop then
			if not me.seenAt then
				E.event:FireServer("missed", id)
			end
			for i, x in me.extra or {} do -- (the others go too, one after another)
				if x.rig then
					task.delay(i * 0.24, function()
						local fine, why = pcall(leave, x.rig, x.cf, i % 2 == 0 and "Sink" or "Drop", x.q, me)
						x.rig:destroy()
						if not fine then
							warn("[Asper] observer: " .. tostring(why))
						end
					end)
					x.left = true
				end
			end
			if K.leave ~= "None" and rng:NextNumber() < 0.35 and me.seenAt then
				A.play("Whisper", me.head, { volume = 1 })
			end
			leave(rig, me.cf + me.shift, K.leave, p, me)
		end
	end)
	if not ok then
		warn("[Asper] observer " .. kind .. ": " .. tostring(err))
	end
	rig:destroy()
	for _, x in me.extra or {} do
		if x.rig and not x.left then
			x.rig:destroy()
		end
	end
	if kind == "Creep" or kind == "Rush" then
		E.fx.torch = E.fx.torch < 1 and E.quiet() and 1 or E.fx.torch
	end
	if Observers.watching == me then
		Observers.watching = nil
	end
end

function Observers.start(lent)
	E, rng = lent, lent.rng
end

return Observers
