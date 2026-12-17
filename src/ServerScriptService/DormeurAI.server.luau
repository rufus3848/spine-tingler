--[[
	SPINETINGLER - Le Dormeur (server)
	------------------------------------------------------------
	Script in ServerScriptService (the game). Something sleeps inside the bone walls TombGenerator
	builds in some catacomb rooms (tag "DormeurNest"). Noise near a wall fills its STIR (0..1):
	  sprinting (and a little for walking; crouching is silent), chopping and mining, loud loot and
	  toys (ServerStorage.CreatureNoise), and voice chat (remote DormeurVoice: each player's own mic level).
	Stir drains away when it's quiet. At 1 the wall bursts: it crawls out and hunts whoever made the
	most noise for HUNT_TIME seconds, never further than LEASH from its wall, then crawls back in.
	Catching you downs you (KilledBy "Dormeur").

	The server only moves an invisible anchored root (workspace "DormeurRoot", tag "Dormeur") and sets
	attributes; DormeurClient draws the body (DormeurModel), the breathing walls and the sounds.
	  nest   State (Sleeping / Awake / Resting), Stir (0..1)
	  root   State (Emerging / Hunting / Returning / Retreating), T0 (server time), TargetUserId
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local CollectionService = game:GetService("CollectionService")
local PathfindingService = game:GetService("PathfindingService")
local RunService = game:GetService("RunService")

local Difficulty = require(ReplicatedStorage:WaitForChild("DifficultyConfig"))
local Biomes = require(ReplicatedStorage:WaitForChild("Biomes"))
local EntityIndex = require(ServerScriptService:WaitForChild("EntityIndex"))
local QuotaService = require(ServerScriptService:WaitForChild("QuotaService"))

--// CONFIG ------------------------------------------------------
local HEAR_RANGE = 70 -- studs from a wall it hears you (x the difficulty's detection)
local DECAY = 0.07 -- stir lost per second when it's quiet
local SPRINT_RATE = 0.16 -- stir per second for each player running near it
local WALK_RATE = 0.012 -- ...walking (crouching adds nothing)
local RUN_SPEED = 22 -- studs/s: faster than this counts as running
local WALK_MIN = 6
local NOISE_GAIN = 0.35 -- stir from one loud noise (a chop) right next to it; louder noises give more
local VOICE_RATE = 0.45 -- stir per second of shouting into your mic near it
local VOICE_FLOOR = 0.12 -- mic levels under this (breathing, quiet talk) count for nothing
local VOICE_MAX_RATE = 6 -- voice reports a player may send a second (the rest are ignored)
local VOICE_EVERY = 0.25 -- seconds between a client's reports (DormeurClient)
local EMERGE_TIME = 1.8 -- seconds to crawl out of the wall
local RETREAT_TIME = 1.6
local HUNT_TIME = 20 -- seconds it hunts before going back
local HUNT_SPEED = 21 -- studs/s (sprinting is 38: you can outrun it, not out-hide it)
local LEASH = 140 -- studs from its wall it will go
local CATCH_RANGE = 4.5
local REST_TIME = 45 -- seconds before the same wall can wake again
local REPATH = 0.4
--// END CONFIG --------------------------------------------------

local nests = {} -- [nest model] = { stir, blame = {[player] = amount}, resting = until }
local creature -- the one awake (only one at a time)

local voiceRemote = Instance.new("RemoteEvent")
voiceRemote.Name = "DormeurVoice"
voiceRemote.Parent = ReplicatedStorage

local function now()
	return workspace:GetServerTimeNow()
end

local function nestPos(nest)
	local hole = nest:FindFirstChild("Hole")
	return hole and hole.Position or nest:GetPivot().Position
end

-- a player who can be heard / hunted: alive, on their feet, in the tomb
local function standing(plr)
	local char = plr.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not (hum and hrp) or hum.Health <= 0 or char:GetAttribute("Downed") or plr:GetAttribute("InIntro")
		or plr:GetAttribute("Extracted") or char:GetAttribute("Hiding") then
		return nil
	end
	return char, hum, hrp
end

local function stir(nest, plr, amount)
	local n = nests[nest]
	if not n or amount <= 0 or (n.resting and os.clock() < n.resting) or creature then
		return
	end
	n.stir += amount
	if plr then
		n.blame[plr] = (n.blame[plr] or 0) + amount
	end
end

-- a noise at `pos` heard `radius` studs away (ServerStorage.CreatureNoise: ModService, TombGenerator, LootTools)
local function onNoise(plr, pos, radius)
	if typeof(pos) ~= "Vector3" or type(radius) ~= "number" then
		return
	end
	for nest in pairs(nests) do
		local reach = radius + 20
		local d = (nestPos(nest) - pos).Magnitude
		if d < reach then
			stir(nest, plr, NOISE_GAIN * (radius / 45) * (1 - d / reach))
		end
	end
end
task.spawn(function()
	local ev = ServerStorage:WaitForChild("CreatureNoise", 60) -- (made by ModService)
	if ev then
		ev.Event:Connect(onNoise)
	end
end)

-- voice chat: each client reports its OWN mic level (0..1) a few times a second near a wall
-- shortcut: the client could report silence to stay hidden (only helps the cheater, never hurts others); a server-side analyser would close that
local voiceCount = {}
voiceRemote.OnServerEvent:Connect(function(plr, level)
	if type(level) ~= "number" or level ~= level or level < 0 or level > 1 then
		return
	end
	local c = voiceCount[plr]
	local t = os.clock()
	if not c or t - c.t > 1 then
		c = { t = t, n = 0 }
		voiceCount[plr] = c
	end
	c.n += 1
	if c.n > VOICE_MAX_RATE or level < VOICE_FLOOR then
		return
	end
	local _, _, hrp = standing(plr)
	if not hrp then
		return
	end
	local range = Difficulty.range(HEAR_RANGE)
	for nest in pairs(nests) do
		local d = (nestPos(nest) - hrp.Position).Magnitude
		if d < range then
			stir(nest, plr, VOICE_RATE * level * VOICE_EVERY * (1 - d / range))
		end
	end
end)
Players.PlayerRemoving:Connect(function(plr)
	voiceCount[plr] = nil
	for _, n in pairs(nests) do
		n.blame[plr] = nil
	end
end)

--// THE CREATURE ---------------------------------------------------
local function floorBelow(pos)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignore = {}
	for _, p in ipairs(Players:GetPlayers()) do
		if p.Character then
			table.insert(ignore, p.Character)
		end
	end
	if creature then
		table.insert(ignore, creature.root)
	end
	params.FilterDescendantsInstances = ignore
	params.RespectCanCollide = true
	local hit = workspace:Raycast(pos + Vector3.new(0, 3, 0), Vector3.new(0, -20, 0), params)
	return hit and hit.Position.Y or nil
end

local function pickTarget(nest, blame)
	local best, bestV
	for plr, v in pairs(blame) do
		if plr.Parent == Players and standing(plr) and (not bestV or v > bestV) then
			best, bestV = plr, v
		end
	end
	if best then
		return best
	end
	local home = nestPos(nest)
	local nearest, nd = nil, LEASH
	for _, plr in ipairs(Players:GetPlayers()) do
		local _, _, hrp = standing(plr)
		if hrp and (hrp.Position - home).Magnitude < nd then
			nearest, nd = plr, (hrp.Position - home).Magnitude
		end
	end
	return nearest
end

local function setState(state)
	creature.state = state
	creature.root:SetAttribute("State", state)
	creature.root:SetAttribute("T0", now())
	creature.t0 = os.clock()
end

local function wake(nest)
	local n = nests[nest]
	local front = nest:GetAttribute("Front") or Vector3.new(0, 0, -1)
	local hole = nestPos(nest)
	local target = pickTarget(nest, n.blame)
	local waker = target
	nest:SetAttribute("State", "Awake")
	nest:SetAttribute("Stir", 1)
	local root = Instance.new("Part")
	root.Name = "DormeurRoot"
	root.Size = Vector3.new(2, 2, 2)
	root.Transparency = 1
	root.Anchored = true
	root.CanCollide = false
	root.CanQuery = false
	root.CanTouch = false
	root.CFrame = CFrame.lookAt(hole - front * 1, hole + front)
	CollectionService:AddTag(root, "Dormeur")
	root:SetAttribute("Nest", nest:GetAttribute("Room"))
	root:SetAttribute("NestPos", hole)
	root:SetAttribute("Front", front)
	root.Parent = workspace
	creature = {
		nest = nest, root = root, target = target, front = front, home = hole,
		path = PathfindingService:CreatePath({ AgentRadius = 2, AgentHeight = 3, AgentCanJump = false, AgentCanClimb = false, WaypointSpacing = 6 }),
		waypoints = nil, wp = 2, lastPlan = 0, huntUntil = math.huge,
	}
	root:SetAttribute("TargetUserId", target and target.UserId or nil)
	setState("Emerging")
	if waker then
		QuotaService.note(waker, "wake") -- (the ALARM CLOCK award)
	end
	print(("[Dormeur] the wall in room %s woke up (%s made the noise)"):format(tostring(nest:GetAttribute("Room")), waker and waker.Name or "nobody"))
end

local function goToSleep()
	local c = creature
	creature = nil
	c.root:Destroy()
	local n = nests[c.nest]
	if n then
		n.stir = 0
		table.clear(n.blame)
		n.resting = os.clock() + REST_TIME
		c.nest:SetAttribute("State", "Resting")
		c.nest:SetAttribute("Stir", 0)
	end
end

local function plan(goal)
	local c = creature
	if c.planning or os.clock() - c.lastPlan < REPATH then
		return
	end
	c.planning = true
	local from = c.root.Position
	task.spawn(function()
		local ok = pcall(function()
			c.path:ComputeAsync(from, goal)
		end)
		if creature == c then
			c.waypoints = ok and c.path.Status == Enum.PathStatus.Success and c.path:GetWaypoints() or nil
			c.wp = 2
			c.lastPlan = os.clock()
		end
		c.planning = false
	end)
end

-- moves the root `step` studs toward `goal` along the planned path (straight at it if there's none)
local function crawl(goal, step)
	local c = creature
	local pos = c.root.Position
	local aim = goal
	if c.waypoints and c.waypoints[c.wp] then
		aim = c.waypoints[c.wp].Position
		if (Vector3.new(aim.X, pos.Y, aim.Z) - pos).Magnitude < 2 then
			c.wp += 1
			aim = c.waypoints[c.wp] and c.waypoints[c.wp].Position or goal
		end
	end
	local flat = Vector3.new(aim.X - pos.X, 0, aim.Z - pos.Z)
	if flat.Magnitude < 0.05 then
		return
	end
	local move = flat.Unit * math.min(step, flat.Magnitude)
	local nextPos = pos + move
	local floor = floorBelow(nextPos)
	if floor then
		nextPos = Vector3.new(nextPos.X, floor + 1.3, nextPos.Z)
	end
	c.root.CFrame = CFrame.lookAt(nextPos, nextPos + flat.Unit)
end

local function catch(plr)
	local char, hum = standing(plr)
	if not char then
		return
	end
	char:SetAttribute("KilledBy", "Dormeur")
	EntityIndex.discover(plr, "Dormeur")
	hum.Health = 0 -- (downed, not dead: SpinetinglerRevive)
	print("[Dormeur] caught " .. plr.Name)
end

local function step(dt)
	local c = creature
	local t = os.clock() - c.t0
	if c.state == "Emerging" then
		local a = math.min(1, t / EMERGE_TIME)
		local p = c.home + c.front * (a * 5 - 1)
		local floor = floorBelow(p)
		c.root.CFrame = CFrame.lookAt(Vector3.new(p.X, (floor or p.Y) + 1.3, p.Z), Vector3.new(p.X, (floor or p.Y) + 1.3, p.Z) + c.front)
		if a >= 1 then
			c.huntUntil = os.clock() + HUNT_TIME * Difficulty.mult("spawn") -- (longer on harder tiers)
			setState("Hunting")
		end
	elseif c.state == "Hunting" then
		EntityIndex.near("Dormeur", c.root.Position, c.root)
		if not (c.target and standing(c.target)) then
			c.target = pickTarget(c.nest, {})
			c.root:SetAttribute("TargetUserId", c.target and c.target.UserId or nil)
		end
		local hrp = c.target and select(3, standing(c.target)) -- (select: `a and f()` would keep only f's first value)
		if not hrp or os.clock() > c.huntUntil or (hrp.Position - c.home).Magnitude > LEASH then
			c.waypoints = nil
			setState("Returning")
			return
		end
		plan(hrp.Position)
		crawl(hrp.Position, Difficulty.speed(HUNT_SPEED) * dt)
		if (hrp.Position - c.root.Position).Magnitude < CATCH_RANGE then
			catch(c.target)
			c.waypoints = nil
			setState("Returning")
		end
	elseif c.state == "Returning" then
		local door = c.home + c.front * 4
		plan(door)
		crawl(door, Difficulty.speed(HUNT_SPEED) * 0.8 * dt)
		if (Vector3.new(door.X, c.root.Position.Y, door.Z) - c.root.Position).Magnitude < 2 or t > 25 then
			setState("Retreating")
		end
	elseif c.state == "Retreating" then
		local a = math.min(1, t / RETREAT_TIME)
		local p = c.home + c.front * (4 - a * 5)
		c.root.CFrame = CFrame.lookAt(p, p - c.front)
		if a >= 1 then
			goToSleep()
		end
	end
end

--// THE WALLS ------------------------------------------------------
local function addNest(nest)
	if nests[nest] or not nest:IsDescendantOf(workspace) then
		return
	end
	nests[nest] = { stir = 0, blame = {} }
end
CollectionService:GetInstanceAddedSignal("DormeurNest"):Connect(addNest)
CollectionService:GetInstanceRemovedSignal("DormeurNest"):Connect(function(nest)
	nests[nest] = nil
	if creature and creature.nest == nest then
		goToSleep()
	end
end)
for _, n in ipairs(CollectionService:GetTagged("DormeurNest")) do
	addNest(n)
end

-- footsteps near the walls, the drain, and waking (4 times a second)
task.spawn(function()
	local TICK = 0.25
	while true do
		task.wait(TICK)
		local range = Difficulty.range(HEAR_RANGE)
		for nest, n in pairs(nests) do
			local home = nestPos(nest)
			for _, plr in ipairs(Players:GetPlayers()) do
				local char, _, hrp = standing(plr)
				if hrp then
					local d = (hrp.Position - home).Magnitude
					if d < range then
						local v = hrp.AssemblyLinearVelocity
						local speed = Vector3.new(v.X, 0, v.Z).Magnitude
						local rate = (char:GetAttribute("Crouching") and 0) or (speed > RUN_SPEED and SPRINT_RATE) or (speed > WALK_MIN and WALK_RATE) or 0
						stir(nest, plr, rate * TICK * (1 - d / range))
					end
				end
			end
			n.stir = math.max(0, n.stir - DECAY * TICK)
			if not creature and n.stir >= 1 and Biomes.allows("Dormeur", nest:GetAttribute("Room")) then
				wake(nest)
			elseif nest:GetAttribute("State") ~= "Awake" then
				nest:SetAttribute("Stir", math.floor(math.min(1, n.stir) * 20 + 0.5) / 20)
				if n.resting and os.clock() >= n.resting then
					n.resting = nil
					nest:SetAttribute("State", "Sleeping")
				end
			end
		end
	end
end)

RunService.Heartbeat:Connect(function(dt)
	if creature then
		local ok, err = pcall(step, dt)
		if not ok then
			warn("[Dormeur] " .. tostring(err))
			if creature then
				goToSleep()
			end
		end
	end
end)

-- the round is over: back to sleep
ReplicatedStorage:GetAttributeChangedSignal("AllDeadCountdown"):Connect(function()
	if creature and ReplicatedStorage:GetAttribute("AllDeadCountdown") then
		goToSleep()
	end
end)
