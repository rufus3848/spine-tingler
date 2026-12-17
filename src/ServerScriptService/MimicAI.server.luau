--[[
	THE MIMIC - something in the Stone Maze that looks exactly like one of you
	(room 200, see ReplicatedStorage > Biomes; only the Wall Crawler and the Mimic hunt there)

	What it does (all of this runs here, on the server):
	- DISGUISED: a while after someone walks into the maze it appears far off, out of sight,
	  wearing the face and clothes of a random player in the game (their avatar, copied with a
	  HumanoidDescription). No name over its head, no health bar, nothing in its hands, never on
	  the player list: it doesn't look like someone joined twice, it looks like one of your team.
	  It walks the corridors on its own (pathfinding), stops and looks about, sometimes breaks
	  into a short run. It never heads for the player it copies and never leaves the maze.
	- REVEAL: the first living player to come within REVEAL_RANGE in plain sight (no wall in the
	  way) sets it off. It stops, turns to face them, then splits open into its true form: a tall,
	  thin, hunched, bone-white skeleton (ReplicatedStorage > MimicModel). That player is its only
	  target from then on. (Two people at once: it locks onto the nearer one, once.)
	- CHASE: it comes after them, quite slowly, by pathfinding. Every few seconds it winds up
	  (a visible pull-back and a warning sound) and THROWS ONE OF ITS OWN LIMBS at them: the limb
	  comes off its body and flies straight at where they are. It can be dodged, stops at walls,
	  has a maximum range, and hurts each player at most once (the first one it touches).
	  Order: LIMB_ORDER in MimicModel (right arm, left leg, right leg, left arm). Once a leg is
	  gone it drops to the floor and drags itself along on what it has left.
	- DEATH: with nothing left to throw it keeps coming, stumbles, and collapses on the floor.
	  It lies there a few seconds, then fades away. Nothing it does hurts anyone after that.
	- If its target dies, goes down, leaves, or gets out of the maze, it stops, looks about, and
	  falls apart the same way. Nobody alive in the maze: a disguised Mimic just goes away.
	- One Mimic at a time, and it only reveals itself MAX_REVEALS times per maze.

	Damage follows the game's rules: health 0 means DOWNED (SpinetinglerRevive takes over), the
	player's "DamageTaken" attribute (perks) scales every hit, and a hit that downs someone marks
	the character KilledBy = "Mimic".

	Clients only draw it: MimicEvent goes from here to every client (reveal, wind-up, throws,
	landings). Nothing is read from a client. The model in workspace is called "Mimic" (tag
	"Mimic") and carries Form ("Disguise"/"True"), Action, T0 (server time the action began),
	Limbs (what it still has, e.g. "LegR,ArmL"), WindLimb/WindTime and TargetUserId.

	Admin menu (P): "Spawn the Mimic" puts a fresh disguised one near you in the maze.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local PathfindingService = game:GetService("PathfindingService")
local CollectionService = game:GetService("CollectionService")

local Biomes = require(ReplicatedStorage:WaitForChild("Biomes"))
local MimicModel = require(ReplicatedStorage:WaitForChild("MimicModel"))
local EntityIndex = require(game:GetService("ServerScriptService"):WaitForChild("EntityIndex"))
-- DIFFICULTY (ReplicatedStorage.DifficultyConfig): how soon it turns up and throws (spawn; still one
-- at a time and MAX_REVEALS per maze), how close sets it off (detection), its chase speeds (speed)
-- and every limb that hits (damage). Read each time, never stored.
local Difficulty = require(ReplicatedStorage:WaitForChild("DifficultyConfig"))

--// CONFIG ------------------------------------------------------
-- appearing
local SPAWN_DELAY = { 8, 16 } -- seconds after someone first walks into the maze before it turns up (random in between)
local SPAWN_MIN_DISTANCE = 60 -- studs: it appears at least this far from everyone (and out of their sight)
local MAX_REVEALS = 1 -- how many times it can reveal itself in one maze (after that no more Mimics there)
local EMPTY_DESPAWN = 20 -- seconds with nobody alive in the maze before a disguised Mimic goes away

-- disguised (players walk at 9 and sprint at 33)
local WANDER_SPEED = 9 -- same as a walking player
local RUN_SPEED = 21 -- now and then it breaks into a run...
local RUN_CHANCE = 0.2 -- ...this often (per stroll)...
local RUN_TIME = { 1.2, 2.5 } -- ...for this many seconds
local WANDER_CELLS = { 3, 8 } -- each stroll ends this many corridors away (as the crow flies)
local PAUSE_CHANCE = 0.6 -- chance it stops and looks about after a stroll...
local PAUSE_TIME = { 1, 3.5 } -- ...for this many seconds
local AVOID_SOURCE = 35 -- studs: it never walks to within this distance of the player it copies

-- the reveal
local REVEAL_RANGE = 16 -- studs: a living player this close, with no wall in between, sets it off
local NOTICE_TIME = 1.0 -- seconds it stands still and turns to face them before it changes
local REVEAL_TIME = 1.3 -- seconds the change takes (it can't move or hurt anyone meanwhile)

-- the chase
local CHASE_SPEED = 13 -- with both legs (faster than walking, much slower than sprinting)
local LIMP_SPEED = 10 -- on the floor, dragging itself with an arm and kicking with its last leg
local CRAWL_SPEED = 7 -- on the floor with no legs left
local DIRECT_RANGE = 24 -- studs: closer than this with nothing in the way, it walks straight at you
local KEEP_DISTANCE = 9 -- studs: while it still has limbs to throw it stops this close and throws (no closer)

-- the throws
local FIRST_THROW = { 2.5, 4 } -- seconds after the reveal before the first throw
local THROW_EVERY = { 3.5, 6.5 } -- seconds between throws (random in between)
local WIND_UP = { 0.9, 1.3 } -- seconds of wind-up (pulling the limb back, the warning sound)
local WIND_SPEED = 3 -- it barely moves while winding up
local THROW_SPEED = 50 -- studs/s the limb flies (lower = easier to dodge)
local THROW_RANGE = 70 -- studs: the furthest a limb flies, and the furthest it throws from
local THROW_MIN = 4 -- studs: it won't throw from closer than this
local AIM_LEAD = 0.35 -- how much it aims ahead of a moving target (0 = where you are, 1 = where you'll be)
local HIT_RADIUS = 1.7 -- studs from the limb to a body part that counts as a hit (the hitbox)
local DAMAGE = { ArmR = 22, ArmL = 22, LegL = 28, LegR = 28 } -- per limb (all four = 100), scaled by DamageTaken

-- falling apart
local STUMBLE_TIME = 2.2 -- seconds it keeps lurching after its last limb is gone
local STUMBLE_SPEED = 5
local LOST_TIME = 2 -- seconds it looks about after losing its target before it falls apart
local COLLAPSE_TIME = 0.7 -- seconds to hit the floor
local LIE_TIME = 6 -- seconds it lies there
local FADE_TIME = 1.2 -- seconds it takes to fade away (clients fade it; keep equal to MimicClient's)

local REPATH = 0.5 -- seconds between path updates while chasing
local STUCK_TIME = 2.5 -- seconds without getting anywhere before it finds another way
local DEBUG = true -- prints what it does to the Output window
--// END CONFIG --------------------------------------------------

local rng = Random.new()
local function R(a, b)
	return rng:NextNumber(a, b)
end
local function RR(t)
	return R(t[1], t[2])
end
local function flat(v)
	return Vector3.new(v.X, 0, v.Z)
end
local function dprint(...)
	if DEBUG then
		print("[Mimic]", ...)
	end
end

local event = ReplicatedStorage:FindFirstChild("MimicEvent")
if not event then
	event = Instance.new("RemoteEvent")
	event.Name = "MimicEvent" -- server -> every client: what to draw and play
	event.Parent = ReplicatedStorage
end

-- default R15 animations (the same ones players use)
local ANIMS = {
	idle = "rbxassetid://507766666",
	walk = "rbxassetid://507777826",
	run = "rbxassetid://507767714",
}

--// STATE -------------------------------------------------------
local mimic -- the model in workspace (disguise or true form), or nil
local hum, root
local form -- "Disguise" or "True"
local maze -- the maze room it belongs to
local source -- the player it copied
local target -- the player it hunts (true form)
local remaining = {} -- limbs it still has to throw, in order
local alive = false -- can its limbs still hurt anyone (false once it starts falling apart)
local revealing = false
local generation = 0 -- bumped on every spawn and removal, so old threads know to stop
local projectiles = 0

local reveals = {} -- [maze room] = times revealed there
local firstSeenAt = {} -- [maze room] = when someone first walked in
local spawnAfter = {} -- [maze room] = seconds after that before it appears
local emptySince

local function setAction(a)
	if mimic then
		mimic:SetAttribute("Action", a)
		mimic:SetAttribute("T0", workspace:GetServerTimeNow())
	end
end

--// PLAYERS -----------------------------------------------------
-- a player it may see, hunt or hit right now: alive (not downed), really in the maze
local function valid(plr)
	if not plr or plr.Parent ~= Players then
		return nil
	end
	local char = plr.Character
	local h = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not (h and hrp) or h.Health <= 0 or char:GetAttribute("Downed") or char:GetAttribute("KilledBy") then
		return nil
	end
	if plr:GetAttribute("Spectating") or plr:GetAttribute("InIntro") then
		return nil
	end
	if not Biomes.playerInMaze(plr) or not Biomes.mazeRoomAt(hrp.Position) then
		return nil
	end
	return char, h, hrp
end

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.RespectCanCollide = true
local function cast(a, b)
	local skip = {}
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr.Character then
			table.insert(skip, plr.Character)
		end
	end
	if mimic then
		table.insert(skip, mimic)
	end
	rayParams.FilterDescendantsInstances = skip
	return workspace:Raycast(a, b - a, rayParams)
end

-- where it looks from (its head, or its skull)
local function eyePos()
	local head = mimic and (mimic:FindFirstChild("Head") or mimic:FindFirstChild("Skull"))
	return head and head.Position or (root.Position + Vector3.new(0, 2, 0))
end

-- can it see this player? (nothing solid between its eyes and their head or body)
local function sees(char, hrp)
	local head = char:FindFirstChild("Head")
	local e = eyePos()
	return not cast(e, head and head.Position or hrp.Position) or not cast(root.Position, hrp.Position)
end

--// THE MAZE ----------------------------------------------------
local function mazeRoom()
	local folder = workspace:FindFirstChild("TombRooms")
	if not folder then
		return nil
	end
	for _, room in ipairs(folder:GetChildren()) do
		if room:GetAttribute("Biome") == "Maze" and typeof(room:GetAttribute("Center")) == "Vector3" then
			local idx = tonumber(room.Name:match("^Room_(%d+)$"))
			if idx and Biomes.allows("Mimic", idx) then
				return room, idx
			end
		end
	end
	return nil
end

-- the middle of every corridor cell people can walk in (floor level)
local cellCache = setmetatable({}, { __mode = "k" })
local function cells(room)
	if cellCache[room] then
		return cellCache[room]
	end
	local C = room:GetAttribute("Center")
	local G = room:GetAttribute("MazeCells")
	local P = room:GetAttribute("MazePitch")
	local open = room:GetAttribute("MazeOpen")
	local list = {}
	if typeof(C) == "Vector3" and G and P then
		local half = G * P / 2
		for j = 1, G do
			for i = 1, G do
				local k = (j - 1) * G + i
				if typeof(open) ~= "string" or open:sub(k, k) == "1" then
					table.insert(list, C + Vector3.new(-half + (i - 0.5) * P, 0, -half + (j - 0.5) * P))
				end
			end
		end
	end
	cellCache[room] = list
	return list
end

-- a corridor cell between minD and maxD studs from `from` (nil = anywhere), well away from every
-- player and out of their sight if `hidden`, and not near `avoid`
local function pickCell(room, opts)
	local list = cells(room)
	if #list == 0 then
		return nil
	end
	local others = {}
	for _, plr in ipairs(Players:GetPlayers()) do
		local hrp = plr.Character and plr.Character:FindFirstChild("HumanoidRootPart")
		if hrp then
			table.insert(others, hrp.Position)
		end
	end
	local best, bestScore
	for _ = 1, 40 do
		local c = list[rng:NextInteger(1, #list)]
		local ok, score = true, 0
		if opts.from then
			local d = flat(c - opts.from).Magnitude
			ok = d >= (opts.minD or 0) and d <= (opts.maxD or math.huge)
			score -= math.abs(d - ((opts.minD or 0) + (opts.maxD or 0)) / 2) * 0.1
		end
		if opts.awayFromAll then
			for _, p in ipairs(others) do
				local d = flat(c - p).Magnitude
				if d < opts.awayFromAll then
					ok = false
				end
				score += math.min(d, 200) * 0.01
			end
		end
		if opts.avoid and flat(c - opts.avoid).Magnitude < AVOID_SOURCE then
			ok = false
		end
		if ok and opts.hidden then
			for _, p in ipairs(others) do
				if not cast(p, c + Vector3.new(0, 3, 0)) then
					ok = false
					break
				end
			end
		end
		if ok then
			return c
		end
		if not best or score > bestScore then
			best, bestScore = c, score
		end
	end
	return opts.strict and nil or best
end

--// MOVING ------------------------------------------------------
local function newMover(height)
	return {
		path = PathfindingService:CreatePath({ AgentRadius = 2, AgentHeight = height, AgentCanJump = false, WaypointSpacing = 4 }),
		lastProgressAt = os.clock(),
		stuck = 0,
	}
end

-- walks one step along a path to `goal`. Returns "arrived", "nopath", "stuck" or nil (still going)
local function steer(mv, goal, repath)
	local now = os.clock()
	local pos = root.Position
	if not mv.wps or (repath and now - (mv.pathAt or 0) > REPATH) then
		mv.pathAt = now
		local ok = pcall(function()
			mv.path:ComputeAsync(pos, goal)
		end)
		if not (ok and mv.path.Status == Enum.PathStatus.Success) then
			mv.wps = nil
			return "nopath"
		end
		mv.wps = mv.path:GetWaypoints()
		mv.idx = 2
	end
	while mv.idx <= #mv.wps and flat(mv.wps[mv.idx].Position - pos).Magnitude < 2.5 do
		mv.idx += 1
	end
	if mv.idx > #mv.wps then
		mv.wps = nil
		return "arrived"
	end
	hum:MoveTo(mv.wps[mv.idx].Position)
	-- not getting anywhere? find another way (and after a few tries, give up on this one)
	if not mv.lastPos or (pos - mv.lastPos).Magnitude > 1 then
		mv.lastPos, mv.lastProgressAt = pos, now
	elseif now - mv.lastProgressAt > STUCK_TIME then
		mv.stuck += 1
		mv.wps = nil
		mv.lastProgressAt = now
		if mv.stuck >= 3 then
			mv.stuck = 0
			return "stuck"
		end
	end
	return nil
end

-- moves it (instantly) to a corridor nobody can see
local function relocate(why)
	if not (mimic and maze and maze.Parent) then
		return
	end
	local c = pickCell(maze, { awayFromAll = 30, hidden = true })
	if c then
		local floorY = root.Position.Y - hum.HipHeight - root.Size.Y / 2
		mimic:PivotTo(CFrame.new(c + Vector3.new(0, root.Position.Y - floorY, 0)) * CFrame.Angles(0, R(0, 6.28), 0))
		dprint("moved somewhere out of sight (" .. why .. ")")
	end
end

local function noTumbling(h)
	for _, st in ipairs({
		Enum.HumanoidStateType.FallingDown,
		Enum.HumanoidStateType.Ragdoll,
		Enum.HumanoidStateType.PlatformStanding,
		Enum.HumanoidStateType.Seated,
		Enum.HumanoidStateType.Swimming,
		Enum.HumanoidStateType.Climbing,
		Enum.HumanoidStateType.Flying,
		Enum.HumanoidStateType.Dead,
	}) do
		h:SetStateEnabled(st, false)
	end
	h.BreakJointsOnDeath = false
	h.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	h.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	h.NameDisplayDistance = 0
end

--// REMOVING ----------------------------------------------------
local function remove(why)
	generation += 1
	if mimic then
		dprint("removed (" .. why .. ")")
		mimic:Destroy()
	end
	mimic, hum, root, form, target, source = nil, nil, nil, nil, nil, nil
	alive, revealing = false, false
	table.clear(remaining)
end

--// THE DISGUISE ------------------------------------------------
local function describe(plr)
	local desc
	if plr.UserId > 0 then
		local ok, d = pcall(function()
			return Players:GetHumanoidDescriptionFromUserId(plr.UserId)
		end)
		if ok then
			desc = d
		end
	end
	if not desc then
		-- (Studio's test players have no real account: copy what they're wearing instead)
		local h = plr.Character and plr.Character:FindFirstChildOfClass("Humanoid")
		if h then
			local ok, d = pcall(function()
				return h:GetAppliedDescription()
			end)
			if ok then
				desc = d
			end
		end
	end
	return desc or Instance.new("HumanoidDescription")
end

local function makeDisguise(plr)
	local ok, model = pcall(function()
		return Players:CreateHumanoidModelFromDescription(describe(plr), Enum.HumanoidRigType.R15)
	end)
	if not ok or not model then
		warn("[Mimic] couldn't copy " .. plr.Name .. ": " .. tostring(model))
		return nil
	end
	-- no Animate script, no tools, nothing that runs
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("BaseScript") or d:IsA("Tool") or d:IsA("ForceField") then
			d:Destroy()
		end
	end
	local h = model:FindFirstChildOfClass("Humanoid")
	if not h or not model:FindFirstChild("HumanoidRootPart") then
		model:Destroy()
		return nil
	end
	noTumbling(h)
	h.WalkSpeed = WANDER_SPEED
	if not h:FindFirstChildOfClass("Animator") then
		Instance.new("Animator").Parent = h
	end
	model.Name = "Mimic"
	return model, h
end

-- plays the default walk/run/idle animations to match how fast it's moving
local function animateDisguise(gen, h, r)
	local animator = h:FindFirstChildOfClass("Animator")
	local tracks = {}
	for name, id in pairs(ANIMS) do
		local a = Instance.new("Animation")
		a.AnimationId = id
		local ok, t = pcall(function()
			return animator:LoadAnimation(a)
		end)
		if ok and t then
			t.Looped = true
			t.Priority = name == "idle" and Enum.AnimationPriority.Idle or Enum.AnimationPriority.Movement
			tracks[name] = t
		end
	end
	local current
	task.spawn(function()
		while gen == generation and r.Parent do
			local speed = flat(r.AssemblyLinearVelocity).Magnitude
			local name, rate = "idle", 1
			if speed > 15 then
				name, rate = "run", speed / 18
			elseif speed > 0.6 then
				name, rate = "walk", math.max(speed / 10, 0.4)
			end
			if name ~= current then
				if current and tracks[current] then
					tracks[current]:Stop(0.2)
				end
				current = name
				if tracks[name] then
					tracks[name]:Play(0.2)
				end
			end
			if tracks[name] then
				tracks[name]:AdjustSpeed(rate)
			end
			task.wait(0.1)
		end
		for _, t in pairs(tracks) do
			t:Stop(0)
		end
	end)
end

-- a stroll's end: a few corridors away, never close to the player it copies
local function wanderGoal()
	local P = maze:GetAttribute("MazePitch") or 13
	local avoid = source and source.Character and source.Character:FindFirstChild("HumanoidRootPart")
	return pickCell(maze, {
		from = root.Position,
		minD = WANDER_CELLS[1] * P,
		maxD = WANDER_CELLS[2] * P,
		avoid = avoid and avoid.Position,
	})
end

local function wander(gen)
	local mv = newMover(5.5)
	while gen == generation and not revealing do
		if not Biomes.mazeRoomAt(root.Position) then
			relocate("it wandered out of the maze")
		end
		local goal = wanderGoal()
		if not goal then
			task.wait(1)
			continue
		end
		local runUntil = rng:NextNumber() < RUN_CHANCE and os.clock() + RR(RUN_TIME) or 0
		local started = os.clock()
		mv.wps = nil
		while gen == generation and not revealing do
			hum.WalkSpeed = os.clock() < runUntil and RUN_SPEED or WANDER_SPEED
			-- (the player it copies is up ahead: it turns off somewhere else)
			local avoid = source and source.Character and source.Character:FindFirstChild("HumanoidRootPart")
			if avoid and flat(avoid.Position - goal).Magnitude < AVOID_SOURCE then
				break
			end
			local r = steer(mv, goal, false)
			if r == "arrived" or r == "nopath" or os.clock() - started > 30 then
				break
			elseif r == "stuck" then
				relocate("stuck")
				break
			end
			task.wait(0.15)
		end
		if gen ~= generation or revealing then
			return
		end
		hum:MoveTo(root.Position)
		hum.WalkSpeed = WANDER_SPEED
		-- stops and looks down another corridor
		if rng:NextNumber() < PAUSE_CHANCE then
			local untilT = os.clock() + RR(PAUSE_TIME)
			task.wait(R(0.2, 0.6))
			if gen ~= generation or revealing then
				return
			end
			hum.AutoRotate = false
			local from = root.CFrame
			local to = from * CFrame.Angles(0, R(-1.8, 1.8), 0)
			for k = 1, 12 do
				if gen ~= generation or revealing then
					return
				end
				root.CFrame = from:Lerp(to, k / 12)
				task.wait(0.05)
			end
			hum.AutoRotate = true
			while os.clock() < untilT and gen == generation and not revealing do
				task.wait(0.1)
			end
		end
	end
end

local function spawnMimic(room, near)
	local everyone = {}
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr.Character then
			table.insert(everyone, plr)
		end
	end
	if #everyone == 0 then
		return false
	end
	local copy = everyone[rng:NextInteger(1, #everyone)]
	local nearRoot = near and near.Character and near.Character:FindFirstChild("HumanoidRootPart")
	local spot
	if nearRoot then
		spot = pickCell(room, { from = nearRoot.Position, minD = 24, maxD = 48, hidden = true })
	else
		spot = pickCell(room, { awayFromAll = SPAWN_MIN_DISTANCE, hidden = true })
	end
	if not spot then
		return false
	end
	local model, h = makeDisguise(copy)
	if not model then
		return false
	end
	local r = model:FindFirstChild("HumanoidRootPart")
	model:PivotTo(CFrame.new(spot + Vector3.new(0, h.HipHeight + r.Size.Y / 2 + 0.1, 0)) * CFrame.Angles(0, R(0, 6.28), 0))
	remove("making a new one")
	generation += 1
	local gen = generation
	mimic, hum, root, form, maze, source = model, h, r, "Disguise", room, copy
	model:SetAttribute("Form", "Disguise")
	setAction("Wander")
	CollectionService:AddTag(model, "Mimic")
	model.Parent = workspace
	pcall(function()
		r:SetNetworkOwner(nil)
	end)
	animateDisguise(gen, h, r)
	task.spawn(wander, gen)
	dprint(("appeared in %s, looking like %s"):format(room.Name, copy.Name))
	return true
end

--// FALLING APART -----------------------------------------------
local function collapse(gen, why)
	if gen ~= generation or not mimic then
		return
	end
	alive = false -- (its limbs can't hurt anyone from here on)
	dprint("falls apart (" .. why .. ")")
	setAction("Collapse")
	hum.WalkSpeed = 0
	hum:MoveTo(root.Position)
	local floorY = root.Position.Y - hum.HipHeight - root.Size.Y / 2
	root.Anchored = true
	local from = root.CFrame
	local look = flat(from.LookVector)
	look = look.Magnitude > 0.1 and look.Unit or Vector3.new(0, 0, -1)
	local base = Vector3.new(from.X, floorY + 1.3, from.Z)
	-- face down on the floor, its spine flat
	local to = CFrame.lookAt(base, base + look) * CFrame.Angles(-(math.pi / 2 - MimicModel.HUNCH), 0, 0)
	local t0 = os.clock()
	while os.clock() - t0 < COLLAPSE_TIME do
		if gen ~= generation then
			return
		end
		local k = (os.clock() - t0) / COLLAPSE_TIME
		root.CFrame = from:Lerp(to, k * k)
		RunService.Heartbeat:Wait()
	end
	root.CFrame = to
	setAction("Dead")
	task.wait(LIE_TIME)
	if gen ~= generation then
		return
	end
	setAction("Fade")
	task.wait(FADE_TIME)
	if gen == generation then
		remove("it fell apart")
	end
end

local function lose(gen, why)
	if gen ~= generation then
		return
	end
	dprint("lost its target (" .. why .. ")")
	setAction("Lost")
	hum.WalkSpeed = 0
	hum:MoveTo(root.Position)
	task.wait(LOST_TIME)
	collapse(gen, "nobody left to chase")
end

--// THROWING ----------------------------------------------------
local function segDist(p, a, b)
	local ab = b - a
	local l2 = ab:Dot(ab)
	local t = l2 > 1e-6 and math.clamp((p - a):Dot(ab) / l2, 0, 1) or 0
	return (a + ab * t - p).Magnitude
end

-- how close the stretch a..b passes to this character's body
local function bodyDist(char, a, b)
	local best = math.huge
	for _, p in ipairs(char:GetChildren()) do
		if p:IsA("BasePart") then
			best = math.min(best, segDist(p.Position, a, b))
		end
	end
	return best
end

local function hurt(plr, limb)
	local char, h = valid(plr)
	if not char or char:FindFirstChildOfClass("ForceField") then
		return
	end
	local dmg = Difficulty.damage((DAMAGE[limb] or 20) * (plr:GetAttribute("DamageTaken") or 1)) -- (perks lower it)
	if h.Health - dmg <= 0 then
		char:SetAttribute("KilledBy", "Mimic") -- (health 0 = downed: SpinetinglerRevive takes it from here)
	end
	h:TakeDamage(dmg)
	EntityIndex.discover(plr, "Mimic") -- (the Entity Index: a limb hit you)
	dprint(("its %s hit %s for %.0f"):format(limb, plr.Name, dmg))
end

-- the limb in flight: steps along its line, stops at walls, hits the first player it touches
local function flyLimb(gen, id, limb, from, dir, maxD)
	local start = os.clock()
	local prev = from
	local victim, landAt
	while true do
		local d = math.min((os.clock() - start) * THROW_SPEED, maxD)
		local pos = from + dir * d
		local wall = (pos - prev).Magnitude > 0.01 and cast(prev, pos)
		if wall then
			pos = wall.Position - dir * 0.3
		end
		if alive and gen == generation then
			for _, plr in ipairs(Players:GetPlayers()) do
				local char, _, hrp = valid(plr)
				if char and bodyDist(char, prev, pos) <= HIT_RADIUS and not cast(pos, hrp.Position) then
					victim = plr
					break
				end
			end
		end
		if victim or wall or d >= maxD then
			landAt = pos
			break
		end
		prev = pos
		RunService.Heartbeat:Wait()
	end
	if victim then
		hurt(victim, limb)
	end
	event:FireAllClients({ kind = "Land", id = id, pos = landAt, dir = dir, userId = victim and victim.UserId or nil })
end

-- winds up and throws the next limb. Returns true if it threw one.
local function throw(gen, limb)
	local wind = RR(WIND_UP)
	mimic:SetAttribute("WindLimb", limb)
	mimic:SetAttribute("WindTime", wind)
	setAction("WindUp")
	event:FireAllClients({ kind = "WindUp", limb = limb, time = wind })
	hum.WalkSpeed = WIND_SPEED
	local t0 = os.clock()
	while os.clock() - t0 < wind do
		if gen ~= generation then
			return false
		end
		local char, _, thrp = valid(target)
		if not char then
			break
		end
		hum:MoveTo(thrp.Position)
		task.wait(0.05)
	end
	mimic:SetAttribute("WindLimb", nil)
	local char, _, thrp = valid(target)
	if not char or not sees(char, thrp) then
		setAction("Chase") -- (they ducked out of sight: it keeps the limb for later)
		return false
	end

	-- where it comes off: the shoulder or the hip, never below the floor or inside a wall
	local floorY = root.Position.Y - hum.HipHeight - root.Size.Y / 2
	local parts = MimicModel.limbParts(mimic, limb)
	local n = limb:sub(-1)
	local joint = mimic:FindFirstChild((limb:sub(1, 3) == "Arm" and "ShoulderKnob" or "HipKnob") .. n, true)
	local from = joint and joint.Position or MimicModel.centre(parts) or root.Position
	from = Vector3.new(from.X, math.max(from.Y, floorY + 2.5), from.Z)
	if cast(root.Position, from) then
		from = root.Position + Vector3.new(0, math.max(2.5, floorY + 2.5 - root.Position.Y), 0)
	end
	local aim = thrp.Position + flat(thrp.AssemblyLinearVelocity) * ((thrp.Position - from).Magnitude / THROW_SPEED) * AIM_LEAD
	if cast(from, aim) then
		aim = thrp.Position
	end
	local dir = (aim - from).Unit
	local wall = cast(from, from + dir * THROW_RANGE)
	local maxD = wall and math.max(0, (wall.Position - from).Magnitude - 0.4) or THROW_RANGE

	-- the limb comes off its body
	for _, p in ipairs(parts) do
		p.Transparency = 1
	end
	table.remove(remaining, table.find(remaining, limb) or 1)
	mimic:SetAttribute("Limbs", table.concat(remaining, ","))
	setAction("Throw")
	projectiles += 1
	local id = projectiles
	event:FireAllClients({
		kind = "Throw",
		id = id,
		limb = limb,
		from = from,
		dir = dir,
		speed = THROW_SPEED,
		dist = maxD,
		t0 = workspace:GetServerTimeNow(),
	})
	dprint(("threw its %s at %s"):format(limb, target.Name))
	task.spawn(flyLimb, gen, id, limb, from, dir, maxD)
	task.delay(0.4, function()
		if gen == generation and mimic and mimic:GetAttribute("Action") == "Throw" then
			setAction("Chase")
		end
	end)
	return true
end

--// THE CHASE ---------------------------------------------------
local function stumble(gen)
	setAction("Stumble")
	local t0 = os.clock()
	while os.clock() - t0 < STUMBLE_TIME do
		if gen ~= generation then
			return
		end
		local char, _, thrp = valid(target)
		-- lurches forward, stops, lurches again
		hum.WalkSpeed = (math.floor((os.clock() - t0) / 0.35) % 2 == 0) and STUMBLE_SPEED or 0.5
		if char then
			hum:MoveTo(thrp.Position)
		end
		task.wait(0.1)
	end
	collapse(gen, "nothing left to throw")
end

local function chase(gen)
	setAction("Chase")
	hum.AutoRotate = true
	local mv = newMover(12)
	local nextThrow = os.clock() + Difficulty.wait(RR(FIRST_THROW))
	while gen == generation do
		local char, _, thrp = valid(target)
		if not char then
			return lose(gen, target and target.Parent and "they went down or got out of the maze" or "they left")
		end
		if not Biomes.mazeRoomAt(root.Position) then
			return collapse(gen, "it got out of the maze")
		end
		-- the Entity Index: anyone close who can see its true form
		EntityIndex.near("Mimic", root.Position, mimic)
		local have = MimicModel.limbSet(mimic:GetAttribute("Limbs"))
		local legs = (have.LegL and 1 or 0) + (have.LegR and 1 or 0)
		hum.WalkSpeed = Difficulty.speed((legs == 2 and CHASE_SPEED) or (legs == 1 and LIMP_SPEED) or CRAWL_SPEED)
		hum.HipHeight = legs < 2 and MimicModel.CRAWL_HIP_HEIGHT or MimicModel.HIP_HEIGHT

		local d = (thrp.Position - root.Position).Magnitude
		local inSight = sees(char, thrp)
		local gap = flat(thrp.Position - root.Position)
		if inSight and #remaining > 0 and gap.Magnitude < KEEP_DISTANCE then
			-- close enough: it stands its ground and faces them (it throws, it doesn't grab)
			mv.wps = nil
			hum:MoveTo(root.Position)
			if gap.Magnitude > 0.5 then
				root.CFrame = root.CFrame:Lerp(CFrame.lookAt(root.Position, root.Position + gap), 0.3)
			end
		elseif inSight and d < Difficulty.range(DIRECT_RANGE) then
			mv.wps = nil
			hum:MoveTo(thrp.Position)
		else
			local r = steer(mv, thrp.Position, true)
			if r == "stuck" then
				relocate("stuck while chasing")
				mv = newMover(12)
			end
		end

		if #remaining > 0 and os.clock() >= nextThrow and inSight and d <= THROW_RANGE and d >= THROW_MIN then
			if throw(gen, remaining[1]) then
				if #remaining == 0 then
					return stumble(gen)
				end
				nextThrow = os.clock() + Difficulty.wait(RR(THROW_EVERY))
			else
				nextThrow = os.clock() + 1
			end
		end
		task.wait(0.12)
	end
end

--// THE REVEAL --------------------------------------------------
local function reveal(gen)
	reveals[maze] = (reveals[maze] or 0) + 1
	dprint(target.Name .. " got too close: it shows itself")
	mimic:SetAttribute("TargetUserId", target.UserId)
	setAction("Notice")
	hum.WalkSpeed = 0
	hum:MoveTo(root.Position)
	hum.AutoRotate = false
	-- stops dead and turns to face them
	local t0 = os.clock()
	while os.clock() - t0 < NOTICE_TIME do
		if gen ~= generation then
			return
		end
		local char, _, thrp = valid(target)
		if char then
			local look = flat(thrp.Position - root.Position)
			if look.Magnitude > 0.1 then
				root.CFrame = root.CFrame:Lerp(CFrame.lookAt(root.Position, root.Position + look), 0.2)
			end
		end
		RunService.Heartbeat:Wait()
	end
	if gen ~= generation then
		return
	end

	-- splits open: the disguise is swapped for the skeleton, standing where it stood
	local cf = root.CFrame
	local floorY = cf.Position.Y - hum.HipHeight - root.Size.Y / 2
	local look = flat(cf.LookVector)
	look = look.Magnitude > 0.1 and look.Unit or Vector3.new(0, 0, -1)
	local at = Vector3.new(cf.X, floorY + MimicModel.ROOT_HEIGHT, cf.Z)
	local skel = MimicModel.build()
	local shum = skel:FindFirstChildOfClass("Humanoid")
	local sroot = skel.PrimaryPart
	noTumbling(shum)
	shum.WalkSpeed = 0
	skel:PivotTo(CFrame.lookAt(at, at + look))
	sroot.Anchored = true
	local upAttach = Instance.new("Attachment")
	upAttach.Name = "UprightAttachment"
	upAttach.Axis = Vector3.yAxis
	upAttach.SecondaryAxis = Vector3.xAxis
	upAttach.Parent = sroot
	local upright = Instance.new("AlignOrientation")
	upright.Name = "KeepUpright"
	upright.Mode = Enum.OrientationAlignmentMode.OneAttachment
	upright.Attachment0 = upAttach
	upright.AlignType = Enum.AlignType.PrimaryAxisParallel
	upright.PrimaryAxis = Vector3.yAxis
	upright.MaxTorque = 1e7
	upright.Responsiveness = 60
	upright.Parent = sroot
	table.clear(remaining)
	for _, l in ipairs(MimicModel.LIMB_ORDER) do
		table.insert(remaining, l)
	end
	skel:SetAttribute("Form", "True")
	skel:SetAttribute("Limbs", table.concat(remaining, ","))
	skel:SetAttribute("TargetUserId", target.UserId)
	CollectionService:AddTag(skel, "Mimic")
	local old = mimic
	mimic, hum, root, form = skel, shum, sroot, "True"
	setAction("Reveal")
	skel.Parent = workspace
	old:Destroy()
	alive = true
	event:FireAllClients({ kind = "Reveal", pos = cf.Position, look = look, userId = target.UserId })
	EntityIndex.discover(target, "Mimic") -- (the Entity Index: it showed itself to you)
	task.wait(REVEAL_TIME)
	if gen ~= generation then
		return
	end
	sroot.Anchored = false
	pcall(function()
		sroot:SetNetworkOwner(nil)
	end)
	chase(gen)
end

--// ADMIN -------------------------------------------------------
-- ServerStorage.AdminSpawnMimic:Invoke(player): a fresh disguised Mimic near them (they must be in the maze)
local adminSpawn = Instance.new("BindableFunction")
adminSpawn.Name = "AdminSpawnMimic"
adminSpawn.OnInvoke = function(plr)
	local t0 = os.clock()
	while not valid(plr) and os.clock() - t0 < 8 do
		task.wait(0.25)
	end
	local room = mazeRoom()
	if not room or not valid(plr) then
		return false
	end
	reveals[room] = 0
	return spawnMimic(room, plr)
end
adminSpawn.Parent = ServerStorage

--// MAIN LOOP ---------------------------------------------------
task.spawn(function()
	while true do
		task.wait(0.1)
		local room = mazeRoom()

		-- the maze it lived in was deleted (everyone moved on): it goes with it
		if mimic and (not maze or not maze.Parent or not mimic.Parent) then
			remove("its maze is gone")
		end
		for r in pairs(firstSeenAt) do
			if not r.Parent then
				firstSeenAt[r], reveals[r], spawnAfter[r] = nil, nil, nil
			end
		end

		local inMaze = {}
		for _, plr in ipairs(Players:GetPlayers()) do
			if valid(plr) then
				table.insert(inMaze, plr)
			end
		end

		if room and #inMaze > 0 then
			emptySince = nil
			firstSeenAt[room] = firstSeenAt[room] or os.clock()
			spawnAfter[room] = spawnAfter[room] or Difficulty.wait(RR(SPAWN_DELAY))
			if not mimic and (reveals[room] or 0) < MAX_REVEALS and os.clock() - firstSeenAt[room] >= spawnAfter[room] then
				if not spawnMimic(room) then
					spawnAfter[room] += 3 -- (no good spot or couldn't copy anyone: try again shortly)
				end
			end
		elseif mimic and form == "Disguise" then
			emptySince = emptySince or os.clock()
			if os.clock() - emptySince >= EMPTY_DESPAWN then
				remove("nobody alive in the maze")
			end
		end

		-- the reveal: the first living player close by, in plain sight (the nearest, if two at once)
		if mimic and form == "Disguise" and not revealing and root and root.Parent then
			local best, bestD
			for _, plr in ipairs(inMaze) do
				local char, _, hrp = valid(plr)
				if char then
					local d = (hrp.Position - root.Position).Magnitude
					if d <= Difficulty.range(REVEAL_RANGE) and (not best or d < bestD) and sees(char, hrp) then
						best, bestD = plr, d
					end
				end
			end
			if best then
				revealing = true
				target = best
				local gen = generation
				task.spawn(function()
					local ok, err = pcall(reveal, gen)
					if not ok then
						warn("[Mimic] " .. tostring(err))
						if gen == generation then
							remove("something went wrong")
						end
					end
				end)
			end
		end
	end
end)

Players.PlayerRemoving:Connect(function(plr)
	if plr == source and mimic and form == "Disguise" and not revealing then
		-- (nobody should run into a copy of someone who has gone)
		remove(plr.Name .. " left")
	end
end)
