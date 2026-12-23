--[[
	ASPER, THE WATCHER OF THE DEEP CATACOMBS (this player's screen)
	------------------------------------------------------------
	LocalScript in StarterPlayerScripts. AsperAI (server) says what happens to this player; this draws it. Nothing here is ever seen
	by anybody else, and nothing here decides anything.

	  OBSERVERS   finds a place your own observer could really be, stands it there, and tells the server when you've truly seen it
	  HIM         draws Asper from ten positions a second (only sent to those who can see him), walking by the distance he covers
	  THE FIRST TIME, THE VISIONS (AsperVisions), the thoughts that aren't yours, INSANITY, THE GRABS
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
local fx = { fov = 0, sway = 0, dark = 0, drain = 0, down = 0, static = 0, torch = 1 }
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

local breathAt = 0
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
	end
	local rig = him.rig
	local jump = (want.Position - him.cf.Position).Magnitude > 22
	local cf = jump and want or him.cf:Lerp(want, 1 - math.exp(-11 * dt))
	local moved = jump and 0 or (cf.Position - him.cf.Position).Magnitude
	him.cf = cf
	if him.clip ~= told.clip or him.clipAt ~= told.clipAt then
		him.clip, him.clipAt = told.clip, told.clipAt
		rig:play(told.clip, { fade = jump and 0 or 0.22, at = math.max(0, now() - told.clipAt), restart = true })
	end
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
		if close > 0.45 and rng:NextNumber() < 0.16 then
			A.play("Throat", rig.mesh, { volume = 0.8 * quiet })
		end
	end
	return d
end

--// YOUR OBSERVER -------------------------------------------------------------------
local watching -- the one that's out: { id, stop }
local room = OverlapParams.new()
room.FilterType = Enum.RaycastFilterType.Include

local TALL = C.OBSERVER.SIZE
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
				if d > C.OBSERVER.APPROACH + 1 and d < 34 and pos.Y > origin.Y - 6.5 and blocked(eye, pos + Vector3.new(0, 1, 0) * TALL) then
					local toYou = flat(eye - pos).Unit
					local side = toYou:Cross(Vector3.yAxis) * 0.42 * TALL
					local head = pos + Vector3.new(0, 2.6, 0) * TALL
					local shows = not blocked(eye, head) or not blocked(eye, head + side) or not blocked(eye, head - side)
					if shows and (d > 16 or not onScreen(head)) and #workspace:GetPartBoundsInRadius(pos + Vector3.new(0, 1.7, 0) * TALL, 0.65 * TALL, room) == 0 then
						table.insert(out, { at = pos, look = toYou, head = head, ahead = onScreen(head) })
					end
				end
			end
		end
	end
end

-- one of these places. inFront = only one before your eyes will do; else out of your sight, if there is such a place
local function choose(out, inFront)
	local front, rest = {}, {}
	for _, p in out do
		table.insert(p.ahead and front or rest, p)
	end
	local from = (inFront or #rest == 0) and front or rest
	return from[rng:NextInteger(1, math.max(1, #from))]
end

-- where one could stand for this kind of sighting right now, or nil
local function perch(kind, inFront)
	local layout, origin = DeepLayout.current()
	if not layout then
		return nil
	end
	local eye = cam().CFrame.Position
	local rel = eye - origin
	local out = {}
	if kind == "Behind" then
		hiding(layout, origin, eye, out)
		return choose(out, inFront)
	end
	for _, s in DeepPath.samples(layout, rel, (kind == "End" or kind == "Distant") and C.OBSERVER.RANGE or 34) do
		local pos = origin + s.pos
		local d = (pos - eye).Magnitude
		local head = pos + Vector3.new(0, 2.6, 0) * TALL
		local toYou = flat(eye - pos)
		toYou = toYou.Magnitude > 0.1 and toYou.Unit or Vector3.zAxis
		local ok, at, up
		if (s.pos.Y + origin.Y) < origin.Y - 6.5 then
			ok = false -- (not standing under water)
		elseif kind == "End" then
			ok = s.arm and d > 24 and not blocked(eye, head)
		elseif kind == "Distant" then
			ok = not s.arm and d > 18 and not blocked(eye, head + s.dir * 2)
			at = pos + s.dir * math.min(3, s.half * 0.4)
		elseif kind == "Wedge" then
			ok = s.arm and d > 13 and s.half < 4 and not blocked(eye, pos + Vector3.new(0, s.height - 1.6, 0))
			at = pos + Vector3.new(0, s.height - 2.35 * TALL, 0) + Vector3.new(-s.dir.Z, 0, s.dir.X) * math.max(0, s.half - 1.3) * (rng:NextNumber() < 0.5 and 1 or -1)
		elseif s.arm and d > C.OBSERVER.APPROACH + 1 and s.d < s.node.radius + 5.5 then
			-- half behind the edge: its left side showing, its right side in the rock's shadow
			local left = toYou:Cross(Vector3.yAxis) * -1
			for _, k in { 0.75, 0.45, 0.1, -0.2, -0.5, -0.8 } do
				local p = pos + Vector3.new(-s.dir.Z, 0, s.dir.X) * k * (s.half - 0.5)
				local h = p + Vector3.new(0, 1.9, 0) * TALL
				if blocked(eye, h - left * 0.45 * TALL) and not blocked(eye, h + left * 0.42 * TALL) then
					ok, at = true, p
					break
				end
			end
		end
		at = at or pos
		-- out of view, or before your eyes: then it comes up out of the dark (never close to), or leans out from behind the rock
		local out0 = kind == "Peek" and ok and blocked(eye, at + (Vector3.new(0, 1.9, 0) + toYou:Cross(Vector3.yAxis) * 1.3) * TALL)
		local ahead = onScreen(at + Vector3.new(0, 2, 0) * TALL)
		if ok and (out0 or d > 16 or not ahead) then
			table.insert(out, { at = at, look = toYou, head = at + Vector3.new(0, kind == "Wedge" and 0.6 or 2.4, 0) * TALL, ahead = ahead, leans = out0 })
		end
	end
	return choose(out, inFront)
end

-- the rock its feet are braced on, whichever foot is nearer to some: which way into it (a wall, the roof or the floor), how far from its hips
local function footing(rig, cf)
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

local STAND = { End = { "Watch", "Watch", "Shift", "Tilt", "Wrong" }, Distant = { "Watch", "Tilt", "Wrong", "Shift" }, Corner = { "Cower" }, Cower = { "Cower" }, Wedge = { "Wedge" }, Peek = { "Tilt", "Watch" }, Behind = { "Watch", "Tilt", "Wrong" } }
local KINDS = {}
for k in STAND do
	table.insert(KINDS, k)
end
-- standing still or walking (not sprinting, not sliding)
local function unhurried()
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	return root ~= nil and flat(root.AssemblyLinearVelocity).Magnitude < C.OBSERVER.CALM_SPEED
end

local function observe(id, kind, window, alone)
	if watching then
		watching.stop = true
	end
	local me = { id = id }
	watching = me
	local _, origin = DeepLayout.current()
	local ends = os.clock() + window
	local rig, light, lightAt, p
	local inFront = rng:NextNumber() < (alone and C.OBSERVER.SOLO_AHEAD or C.OBSERVER.AHEAD)
	local function clear()
		if rig then
			rig:destroy()
			rig = nil
		end
	end
	local tried, last = 0, os.clock() -- (how long it has looked for a place: only while you're in no hurry)
	local calm = 0
	while not me.stop and os.clock() < ends and not rig do
		local dt = os.clock() - last
		last += dt
		calm = unhurried() and calm + dt or 0
		if calm < C.OBSERVER.CALM_TIME then
			task.wait(0.1)
			continue
		end
		tried += dt
		if tried > (inFront and 0.7 or 4) then
			kind = KINDS[rng:NextInteger(1, #KINDS)] -- (nowhere here for that: any other way of being seen will do)
		end
		p = not hidden and UIState.gameplay() and perch(kind, inFront and tried < 10)
		if p then
			rig = CreatureRig.new("Observer", workspace)
			lightAt, light = lamp(rig, 0, 9)
			light.Color = Color3.fromRGB(214, 196, 168)
		else
			task.wait(0.4)
		end
	end
	if not rig then
		if not me.stop then
			event:FireServer("missed", id)
			watching = nil
		end
		return
	end
	local clips = STAND[kind]
	rig:play(clips[rng:NextInteger(1, #clips)])
	local cf = CFrame.lookAlong(p.at, p.look)
	local seenFor, seenAt, leaveAt = 0, nil, nil
	local right = p.look:Cross(Vector3.yAxis)
	local shown = p.ahead and not p.leans and 0 or 1 -- (0 = still the dark, 1 = there)
	local lean, stared = kind == "Peek" and 0 or 1, 0 -- (how far out it has leaned; how long you've looked straight at it)
	if rng:NextNumber() < 0.5 then
		A.play("Mask", p.head, { volume = 0.8 }) -- (stone on stone, once. It might be anything)
	end
	local first = (cam().CFrame.Position - p.at).Magnitude
	local calls = os.clock() + rng:NextNumber(C.OBSERVER.CALLS[1], C.OBSERVER.CALLS[2])
	local dies = ends + 12 -- (stood somewhere good: a little longer to be found)
	while not me.stop do
		local dt = math.min(0.1, RunService.RenderStepped:Wait())
		if rig:done() then
			rig:play("Watch", { fade = 0.4 })
		end
		if lean < 1 then
			lean = math.min(1, lean + dt / 2.6)
		end
		rig:step(dt, cf + right * (1.7 * TALL * (1 - smooth(lean))))
		-- its head is always turned to you
		local eye = cam().CFrame.Position
		local d = (eye - p.at).Magnitude
		lightAt.WorldPosition = p.head + p.look * 1.3
		shown = math.min(1, shown + dt / C.OBSERVER.FADE)
		rig:fadeTo(1 - smooth(shown))
		light.Brightness = (0.45 + 1.2 * smooth((d - 12) / 26)) * shown
		local visible = d < C.OBSERVER.RANGE and onScreen(p.head) and not blocked(eye, p.head)
		if not visible and (kind == "Corner" or kind == "Cower" or kind == "Peek" or kind == "Behind") then
			local side = p.look:Cross(Vector3.yAxis) * -0.42 * TALL
			visible = d < C.OBSERVER.RANGE and onScreen(p.head + side) and not blocked(eye, p.head + side - Vector3.new(0, 0.5, 0))
		end
		if visible and (lean < 0.55 or shown < 0.7) then
			visible = false -- (hardly any of it has come round the edge, or out of the dark, yet)
		end
		-- caught out: look straight at one that's hiding and it goes sooner
		stared = visible and (sees(p.head) or 0) > 0.985 and stared + dt or 0
		if seenAt and stared > 0.45 and (kind == "Peek" or kind == "Behind") then
			leaveAt = math.min(leaveAt, os.clock() + rng:NextNumber(0.1, 0.5))
		end
		seenFor = visible and seenFor + dt or math.max(0, seenFor - dt)
		if not seenAt and seenFor >= C.OBSERVER.SEEN_TIME then
			seenAt = os.clock()
			event:FireServer("seen", id, p.at - origin)
			local hold = C.OBSERVER.HOLD[kind]
			leaveAt = seenAt + rng:NextNumber(hold[1], hold[2])
			if rng:NextNumber() < C.OBSERVER.WHISPER then
				A.play("Whisper", p.head, { volume = rng:NextNumber(0.75, 1.1), speed = rng:NextNumber(0.88, 1.06) })
			end
		end
		local t = os.clock()
		if not seenAt and t > calls then -- (you haven't looked its way: it clears its throat)
			calls = math.huge
			A.play("Notice", p.head)
		end
		if (leaveAt and t > leaveAt and (visible or t > leaveAt + 3)) or t > dies or d < C.OBSERVER.APPROACH or d < first - 9 then
			break
		end
	end
	-- gone: snatched back behind the wall, or folded down into the dark
	if not me.stop then
		if seenAt == nil then
			event:FireServer("missed", id)
		end
		local back = kind == "Corner" or kind == "Cower" or kind == "Peek"
		local wedged = kind == "Wedge" -- (off the ground: it goes into whatever its feet are on, feet first, as the others go into the floor)
		local clip = back and "Retreat" or "Vanish"
		local length = wedged and 0.75 or CreatureRig.length("Observer", clip)
		local into, far = Vector3.zero, 0
		if wedged then
			into, far = footing(rig, cf)
			far += 2.2 * TALL -- (until its head has followed)
		end
		if seenAt and rng:NextNumber() < 0.7 then
			A.play("Skitter", p.at + Vector3.new(0, 0.5, 0) + right * (back and 1.5 or 0))
		end
		if not wedged then
			rig:play(clip, { fade = 0.06 })
		end
		local t0 = os.clock()
		while os.clock() - t0 < length and not me.stop do
			local dt = math.min(0.1, RunService.RenderStepped:Wait())
			local k = smooth((os.clock() - t0) / length)
			rig:step(dt, cf + (back and right * (2.4 * TALL * k) or into * (far * k)))
			light.Brightness = 0.2 * (1 - k)
		end
	end
	clear()
	if watching == me then
		watching = nil
	end
end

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
	fx.fov, fx.sway, fx.dark, fx.drain, fx.down, fx.hush, fx.static, fx.torch = 0, 0, 0, 0, 0, nil, 0, 1
end

local function begin()
	endMoment()
	if watching then
		watching.stop = true
		watching = nil
	end
	local mine = moment
	local v = { box = make("Folder", { Name = "AsperVision" }, workspace), fx = fx, rng = rng, spot = spot, sees = sees, blink = blink, t0 = os.clock() }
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
	return v
end

-- he stands in front of you, for `seconds`, doing `clip`
local function appear(v, clip, seconds, nearest, farthest, light)
	local s = spot(nearest, farthest, 34)
	if not s then
		return
	end
	local rig = CreatureRig.new("Asper", v.box)
	local a, l = lamp(rig, light or 1.2, 12)
	rig:play(clip)
	local d = flat(v.eye() - s.pos)
	d = d.Magnitude > 0.1 and d.Unit or Vector3.zAxis
	local cf = CFrame.lookAlong(s.pos, C.VISION.BACK_TO_YOU[clip] and -d or d)
	local t0 = os.clock()
	local cracked = false
	while v.on() and os.clock() - t0 < seconds do
		local dt = math.min(0.1, RunService.RenderStepped:Wait())
		rig:step(dt, cf)
		a.WorldPosition = facePoint(rig) + d * 1.8
		if not cracked and os.clock() - t0 > 0.9 then
			cracked = true
			A.play("Bones", rig.mesh, { i = rng:NextInteger(3, 5), volume = 1.5 })
		end
		if (v.eye() - s.pos).Magnitude < 5 then
			break -- (walked into him: there's nobody there)
		end
	end
	rig:destroy()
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

local function vision(n, kind, pose, length, seed)
	local v = begin()
	v.level, v.rng = n, Random.new(seed)
	hidden = true
	fx.drain = 0.35 + 0.1 * n
	fx.static, fx.depth = C.STATIC.LEVEL[n], n -- (the set comes on before he does, and goes off after everything else has stopped)
	blink(0.09)
	appear(v, pose, C.VISION.POSE, 8, 17)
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
		observe(a, b, c, d)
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
		if watching then
			watching.stop = true
			watching = nil
		end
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
		blink(0.06)
		fx.sway, fx.drain = a and 1.6 or 0.6, a and 0.8 or 0.3
		task.delay(C.RAGE.WINDOW, function()
			if #boxes == 0 then
				fx.sway, fx.drain = 0, 0
			end
		end)
	end
end)

--// EVERY FRAME --------------------------------------------------------------------------------------
local undo, undoFov
RunService:BindToRenderStep("AsperPre", Enum.RenderPriority.Camera.Value - 7, function()
	if undo then
		cam().CFrame *= undo:Inverse()
		cam().FieldOfView -= undoFov
		undo = nil
	end
end)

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
				loop = nil
			end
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
		stirAt = t + rng:NextNumber(20, 40)
	end
	local d = stepHim(dt)
	local char = player.Character
	local up = char and not char:GetAttribute("Downed") and UIState.gameplay()
	local raging = ReplicatedStorage:GetAttribute("AsperRage")
	if raging ~= seenRage then
		seenRage = raging
		if raging and now() - raging < 4 then
			A.play("Rage")
			fx.rumble = 1
		end
	end
	fx.rumble = math.max(0, (fx.rumble or 0) - dt / 5)
	mad = ease(mad, isMad and up and 1 or 0, 0.8, dt)
	near = ease(near, d and up and not hidden and 1 - smooth((d - 6) / 44) or 0, 1.4, dt)
	rage = ease(rage, raging and 1 or 0, 0.4, dt)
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
		for _, s in layout and not watching and DeepPath.samples(layout, eye - origin, 36) or {} do
			local pos = origin + s.pos + Vector3.new(0, 1.2, 0)
			if (pos - eye).Magnitude > 11 and (sees(pos) or -1) < 0.3 then
				table.insert(places, pos)
			end
		end
		if #places > 0 then
			local r = rng:NextNumber()
			A.play(r < 0.45 and "Skitter" or r < 0.75 and "Mask" or "Whisper", places[rng:NextInteger(1, #places)], { volume = rng:NextNumber(0.5, 0.95) })
		end
	end

	-- colour and light: added up once, here
	local breathe = math.sin(t * 0.7) * 0.5 + 0.5
	grade.Brightness = -0.03 * faces - 0.05 * near - 0.03 * mad - 0.3 * fx.dark
	grade.Contrast = 0.05 * faces + 0.12 * near + 0.1 * mad * (0.7 + 0.3 * breathe) + 0.25 * fx.drain + 0.5 * slip
	grade.Saturation = -0.12 * faces - 0.35 * near - 0.32 * mad - 0.65 * fx.drain - 0.6 * slip
	grade.TintColor = Color3.new(1, 1, 1):Lerp(Color3.fromRGB(206, 220, 198), math.clamp(0.7 * mad + 0.2 * near, 0, 1)):Lerp(Color3.fromRGB(226, 196, 186), 0.45 * rage)
	grade.Enabled = true
	blur.Size = 9 * slip * mad + 3 * fx.dark * breathe
	blur.Enabled = blur.Size > 0.1
	local edge = math.clamp(0.18 * faces + 0.35 * near + 0.4 * mad + 0.9 * fx.dark + 0.4 * fx.drain, 0, 1)
	for _, e in edges do
		e.BackgroundTransparency = 1 - edge * 0.85
	end
	black.BackgroundTransparency = t < blackUntil and 0 or math.min(1, black.BackgroundTransparency + dt * 9)

	-- the view: never fixed for long, never enough to lose your way
	local motion = GuiService.ReducedMotionEnabled and 0.25 or 1
	local s = (fx.sway + 0.75 * mad + 0.4 * near + 3 * fx.rumble) * motion
	local n = t * 0.45
	if s > 0.01 or fx.down > 0 or fx.fov ~= 0 then
		local pitch = math.asin(math.clamp(cam().CFrame.LookVector.Y, -1, 1))
		undo = CFrame.Angles((-1.15 - pitch) * fx.down, 0, 0)
			* CFrame.Angles(math.rad(1.1 * s * math.noise(n, 3)), math.rad(1.3 * s * math.noise(n, 7)), math.rad(2.6 * s * math.noise(n * 0.8, 11)))
			* CFrame.Angles(math.noise(t * 14, 1) * 0.008 * fx.rumble * motion, math.noise(t * 14, 5) * 0.008 * fx.rumble * motion, 0)
		undoFov = math.clamp(fx.fov * motion + 2.5 * mad * math.sin(t * 0.5) + 6 * slip * mad * motion, -45, 42)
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
	hush = ease(hush, fx.hush or 1, 2, dt)
	DeepSound.ear(-16 * near - 9 * mad - 14 * fx.drain, -5 * near + 3 * mad * math.sin(t * 0.9), 3 * near + 2 * mad, hush)
	A.static(up and fx.static or 0, fx.depth or 1, dt)
	-- (your light: SpinetinglerFlashlight reads this)
	local want = (up and fx.torch or 1) * (1 - 0.12 * near) * (slip > 0 and 0.35 or 1)
	torch = ease(torch, want, 9, dt)
	if math.abs((player:GetAttribute("TorchShare") or 1) - torch) > 0.01 then
		player:SetAttribute("TorchShare", torch)
	end
end)
