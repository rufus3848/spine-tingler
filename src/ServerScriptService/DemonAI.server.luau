--[[
	SPINETINGLER - The Angered Demon
	------------------------------------------------------------
	SETUP: Script in ServerScriptService. Needs ReplicatedStorage > DemonModel (ModuleScript) and
	StarterPlayerScripts > DemonClient (LocalScript). Its meshes are ServerStorage.DemonRig
	(optional: without it a plainer demon is built from parts).

	It lives only in the second stretch of caves (rooms 150-199). Once every living player is
	past the fifth room of it (room 155 on), it appears out of sight a few rooms behind the
	rearmost of them and hunts, through the tunnels, at your walking pace (speeding up to a little
	under your sprint when you've got a long way ahead of it).
	Get close and it snaps: it stands there screaming for two seconds, then charges (26, slower
	than your sprint, but it speeds up again if you get a long way off), and your screen
	bleeds red (DemonClient). If it catches you, it is suddenly in front of you, wherever you're
	looking, shrieking in your face, and drives its blade down through you: you're down, and
	your team can revive you (SpinetinglerRevive). Then it slinks back about five rooms
	and starts hunting again. When everyone has left the stretch, it's gone.

	It is one demon at a time, and the server decides everything (where it is, who it's after,
	the kill). Clients only animate it and show the effects.

	The model carries, for the clients:
	  State   "Hunt" | "Angered" | "Kill" | "Retreat"     T0   when that state began (server time)
	  Target  UserId of who it's after (0 = nobody)       Victim  UserId it's killing (Kill only)
	Remote (made here, in ReplicatedStorage):
	  DemonKill (server -> client) (model, true) "it caught you: play the kill", (model, false) "stop"
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")
local PathfindingService = game:GetService("PathfindingService")

local DemonModel = require(ReplicatedStorage:WaitForChild("DemonModel"))
local EntityIndex = require(game:GetService("ServerScriptService"):WaitForChild("EntityIndex"))
-- DIFFICULTY (ReplicatedStorage.DifficultyConfig): its speeds (speed, never past a sprinting player),
-- how far it sees / snaps / calms (detection) and how far it slinks off after a kill (spawn: fewer rooms
-- on harder tiers). Still spawns once per cave stage; its kill still kills. Read each time, never stored.
local Difficulty = require(ReplicatedStorage:WaitForChild("DifficultyConfig"))
local KILL = DemonModel.KILL

--// CONFIG ------------------------------------------------------
-- Where and when (the rooms are TombGenerator's: 50-99 and 150-199 are caves)
local STAGE_FROM, STAGE_TO = 150, 199 -- the second cave stage
local ELIGIBLE_FROM = 155 -- every living player must have reached this room (past room 5 of the stage)
local SPAWN_BEHIND = 3 -- it appears this many rooms behind the rearmost player (out of everyone's sight)

-- Speeds (a player walks at 12 and sprints at 38: SpinetinglerSprint's WALK_SPEED / SPRINT_SPEED)
local HUNT_SPEED = 12 -- not angered: exactly your walk (keep equal to SpinetinglerSprint's WALK_SPEED)
local ANGER_SPEED = 26 -- angered: a charge, but you can still out-sprint it
local RETREAT_SPEED = HUNT_SPEED -- slinking back after a kill
-- Catching up: the further you get from it, the faster it goes, up to a little under your sprint
local CATCHUP_SPEED = 34 -- studs a second when you're far away (your sprint is 38)
local CATCHUP_FROM = 110 -- studs: further than this it starts speeding up...
local CATCHUP_TO = 200 -- ...and by this far it's at CATCHUP_SPEED

-- Getting angry
local ANGER_RANGE = 26 -- studs: this close, with a clear line to you, it snaps
local ANGER_MIN = 4 -- seconds it stays angered at least (the pause included)
local ANGER_PAUSE = 2 -- seconds it stands still, screaming, when it snaps, before it charges
local CALM_RANGE = 70 -- further away than this (or out of its sight for CALM_AFTER) it calms down
local CALM_AFTER = 3

-- The kill (timings in DemonModel.KILL)
local CATCH_RANGE = 4.5 -- studs: this close and it has you
local KILL_DISTANCE = 3.6 -- how far in front of you it stands for the kill (where you face, not where it came from)
local RETREAT_ROOMS = 5 -- how far back it slinks off afterwards
local RETREAT_TIMEOUT = 30 -- seconds; if it hasn't got there by then it starts hunting from wherever it is

-- Finding you (the same way the brute does)
local DIRECT_RANGE = 70 -- studs: closer than this with a clear line, it goes straight for you
local PATH_REFRESH = 0.4 -- seconds between route updates
local STUCK_CHECK = 0.5 -- how often its progress is checked
local STUCK_PROGRESS = 2.5 -- studs closer to its goal it must get per check
local STUCK_REROUTE = 1 -- this long without progress: a new route
local STUCK_SKIP = 3.5 -- this long: it slips to the next doorway on its way (only where nobody can see)

-- Sounds (on the demon, so everyone near hears them from where it is)
local SCREAM_SOUNDS = { -- all at once, the moment it snaps (a deep roar under a shriek)
	{ "rbxassetid://136542763428450", 3, 0.62 },
	{ "rbxassetid://6929727004", 2.2, 0.55 },
}
local SCREAM_COOLDOWN = 8 -- seconds before it can scream again (no stacking screams)
local GROWL_SOUND = { "rbxassetid://76863516153951", 1.6, 0.55 } -- looped while it's angered
local BREATH_SOUND = { "rbxassetid://76863516153951", 0.5, 0.42 } -- looped while it hunts: low and slow
-- The moment it appears, every player in its stretch coughs like a dying old man (from their own
-- head, so anyone near them hears it too): a deep hacking cough, then a slow wet wheeze.
local COUGH_SOUND = { "rbxassetid://9116461348", 1.5, 0.78 }
local COUGH_LENGTH = 2.4 -- seconds of the cough clip used (it goes on to other coughs after that)
local WHEEZE_SOUND = { "rbxassetid://9120494643", 0.9, 0.68 }
local WHEEZE_LENGTH = 2.6
--// END CONFIG --------------------------------------------------

local killRemote = ReplicatedStorage:FindFirstChild("DemonKill") or Instance.new("RemoteEvent")
killRemote.Name = "DemonKill"
killRemote.Parent = ReplicatedStorage

local rooms = workspace:WaitForChild("TombRooms")

local function dprint(...)
	print("[Demon]", ...)
end
local function flat(v)
	return Vector3.new(v.X, 0, v.Z)
end
local function inStage(idx)
	return typeof(idx) == "number" and idx >= STAGE_FROM and idx <= STAGE_TO
end
local function room(i)
	return rooms:FindFirstChild("Room_" .. i)
end

-- a player it can hunt: alive, playing (not spectating), not already being killed by Dig
local function alive(plr)
	local char = plr.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	local head = char and char:FindFirstChild("Head")
	if hum and hum.Health > 0 and hrp and head and not plr:GetAttribute("Spectating") and not char:GetAttribute("KilledBy") then
		return hrp, hum, head
	end
	return nil
end

-- the room a point is in: the nearest room centre (rooms are one cell each)
local function roomAt(pos)
	local best, bestD
	for _, r in ipairs(rooms:GetChildren()) do
		local C = r:GetAttribute("Center")
		local idx = tonumber(r.Name:match("^Room_(%d+)$"))
		if idx and typeof(C) == "Vector3" then
			local d = flat(C - pos).Magnitude
			if not bestD or d < bestD then
				best, bestD = idx, d
			end
		end
	end
	return best
end

-- the floor under a point (terrain or parts), ignoring people and demons
local floorParams = RaycastParams.new()
floorParams.FilterType = Enum.RaycastFilterType.Exclude
local function floorAt(pos, ignore)
	floorParams.FilterDescendantsInstances = ignore
	local hit = workspace:Raycast(pos + Vector3.new(0, 4, 0), Vector3.new(0, -14, 0), floorParams)
	return hit and hit.Position
end

local function everyoneIgnore(model)
	local list = { model }
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr.Character then
			table.insert(list, plr.Character)
		end
	end
	return list
end

-- can any living player see a spot? (facing it, near enough, nothing in the way)
local sightParams = RaycastParams.new()
sightParams.FilterType = Enum.RaycastFilterType.Exclude
local function seen(pos, model)
	sightParams.FilterDescendantsInstances = everyoneIgnore(model)
	local point = pos + Vector3.new(0, DemonModel.HEIGHT * 0.6, 0)
	for _, plr in ipairs(Players:GetPlayers()) do
		local hrp, _, head = alive(plr)
		if hrp then
			local to = point - head.Position
			local look = flat(hrp.CFrame.LookVector).Unit
			if to.Magnitude < 220 and (flat(to).Magnitude < 2 or look:Dot(flat(to).Unit) > math.cos(math.rad(75))) then
				if not workspace:Raycast(head.Position, to, sightParams) then
					return true
				end
			end
		end
	end
	return false
end

-- a clear line between two points (walls and earth block it)
local lineParams = RaycastParams.new()
lineParams.FilterType = Enum.RaycastFilterType.Exclude
lineParams.RespectCanCollide = true
local function clearLine(from, to, model, char)
	lineParams.FilterDescendantsInstances = { model, char }
	return workspace:Raycast(from, to - from, lineParams) == nil
end

local function sound(spec, parent, looped)
	local s = Instance.new("Sound")
	s.SoundId = spec[1]
	s.Volume = spec[2]
	s.PlaybackSpeed = spec[3]
	s.Looped = looped == true
	s.RollOffMode = Enum.RollOffMode.InverseTapered
	s.RollOffMinDistance = 12
	s.RollOffMaxDistance = 260
	s.Parent = parent
	return s
end

-- the route may go through plank barricades (BruteAI marks them the same way)
local function passPlanks(hb)
	for _, p in ipairs(hb.Parent and hb.Parent:GetChildren() or {}) do
		if p.Name == "Plank" and not p:FindFirstChildOfClass("PathfindingModifier") then
			local mod = Instance.new("PathfindingModifier")
			mod.PassThrough = true
			mod.Parent = p
		end
	end
end
for _, hb in ipairs(CollectionService:GetTagged("PlankBarrier")) do
	passPlanks(hb)
end
CollectionService:GetInstanceAddedSignal("PlankBarrier"):Connect(function(hb)
	task.defer(passPlanks, hb)
end)

--// THE DEMON ---------------------------------------------------
local D = nil -- the one demon (or nil)
local finished = false -- everyone has left its stretch: it doesn't come back this run

local function setState(state)
	D.state = state
	D.since = os.clock()
	D.model:SetAttribute("State", state)
	D.model:SetAttribute("T0", workspace:GetServerTimeNow())
	D.waypoints, D.lastPlan, D.stuckFor, D.lastDist = nil, 0, 0, nil
end

local function setTarget(plr)
	D.target = plr
	D.model:SetAttribute("Target", plr and plr.UserId or 0)
end

local function place(cf)
	D.cf = cf
	D.model:PivotTo(cf)
end

local function remove(why)
	if D then
		dprint("gone (" .. why .. ")")
		D.model:Destroy()
		D = nil
	end
end

local function plan(goal)
	if D.planning then
		return
	end
	D.planning = true
	local c, from = D, D.cf.Position
	task.spawn(function()
		local ok = pcall(function()
			c.path:ComputeAsync(from + Vector3.new(0, 1, 0), goal)
		end)
		c.waypoints = ok and c.path.Status == Enum.PathStatus.Success and c.path:GetWaypoints() or nil
		c.wpIndex = 2
		c.lastPlan = os.clock()
		c.planning = false
	end)
end

-- one clip, played once from `parent` for `length` seconds, then cleaned up
local function playFor(spec, parent, length, delay)
	task.delay(delay or 0, function()
		if not parent.Parent then
			return
		end
		local s = sound(spec, parent)
		s.RollOffMinDistance = 6
		s.RollOffMaxDistance = 70
		s:Play()
		task.delay(length, function()
			s:Destroy()
		end)
	end)
end

local function spawnDemon(at)
	local model = DemonModel.build()
	local path = PathfindingService:CreatePath({ AgentRadius = 1.6, AgentHeight = 6.5, AgentCanJump = false, AgentCanClimb = false, WaypointSpacing = 6 })
	D = { model = model, path = path, lastPlan = 0, stuckFor = 0, lastCheck = os.clock(), angeredAt = 0, lastScream = -math.huge, lastSeenTarget = os.clock() }
	local root = model.PrimaryPart
	D.growl = sound(GROWL_SOUND, root, true)
	D.breath = sound(BREATH_SOUND, root, true)
	D.breath:Play()
	CollectionService:AddTag(model, "Demon")
	setTarget(nil)
	setState("Hunt")
	model.Parent = workspace
	place(at)
	dprint(("appeared in Room_%d"):format(roomAt(at.Position) or -1))
	for _, plr in ipairs(Players:GetPlayers()) do
		local hrp, _, head = alive(plr)
		if hrp and inStage(plr:GetAttribute("TombRoom")) then
			playFor(COUGH_SOUND, head, COUGH_LENGTH, math.random() * 0.4)
			playFor(WHEEZE_SOUND, head, WHEEZE_LENGTH, COUGH_LENGTH - 0.3)
		end
	end
end

-- which player to go for: the nearest living one in the stretch (sticks with its current one
-- unless someone else is much nearer)
local function pickTarget()
	local best, bestD
	for _, plr in ipairs(Players:GetPlayers()) do
		local hrp = alive(plr)
		if hrp and inStage(plr:GetAttribute("TombRoom")) then
			local d = (hrp.Position - D.cf.Position).Magnitude * (plr == D.target and 0.7 or 1)
			if not bestD or d < bestD then
				best, bestD = plr, d
			end
		end
	end
	return best
end

-- one step toward `goal` along a route (straight there if `direct`); stuck checks included
local function travel(goal, speed, direct, dt, faceAt)
	local at = D.cf.Position
	local now = os.clock()
	local dist = flat(goal - at).Magnitude

	if now - D.lastCheck >= STUCK_CHECK then
		if D.lastDist and D.lastDist - dist < STUCK_PROGRESS and dist > CATCH_RANGE * 2 then
			D.stuckFor += now - D.lastCheck
		else
			D.stuckFor = 0
		end
		D.lastDist, D.lastCheck = dist, now
		if D.stuckFor >= STUCK_SKIP then
			-- slip ahead to a point further along its route, but only out of everyone's sight
			local wp = D.waypoints and D.waypoints[math.min(#D.waypoints, (D.wpIndex or 2) + 3)]
			local to = wp and wp.Position
			if to and not seen(at, D.model) and not seen(to, D.model) then
				dprint("stuck: slipped ahead along its route")
				place(CFrame.lookAt(to, to + flat(goal - to) + Vector3.new(0, 0, 0.001)))
			end
			D.stuckFor, D.waypoints, D.lastPlan = 0, nil, 0
			return
		elseif D.stuckFor >= STUCK_REROUTE and D.waypoints then
			D.waypoints, D.lastPlan = nil, 0
		end
	end

	local step
	if direct then
		D.waypoints = nil
		step = goal
	else
		if now - D.lastPlan > PATH_REFRESH then
			plan(goal)
		end
		if D.waypoints then
			while D.wpIndex < #D.waypoints and flat(D.waypoints[D.wpIndex].Position - at).Magnitude < 2.5 do
				D.wpIndex += 1
			end
			step = D.waypoints[math.min(D.wpIndex, #D.waypoints)].Position
		elseif not D.planning then
			step = goal -- (no route at all: straight for it, the stuck check catches walls)
		end
	end
	if not step then
		return -- (working out its first route)
	end
	local to = flat(step - at)
	local move = math.min(to.Magnitude, speed * dt)
	local nextPos = to.Magnitude > 0.01 and at + to.Unit * move or at
	-- feet on the floor (the caves go up and down)
	local floor = floorAt(nextPos, everyoneIgnore(D.model))
	if floor and math.abs(floor.Y - nextPos.Y) < 6 then
		nextPos = Vector3.new(nextPos.X, nextPos.Y + (floor.Y - nextPos.Y) * math.min(1, dt * 14), nextPos.Z)
	end
	local face = flat((faceAt or step) - nextPos)
	place(CFrame.lookAt(nextPos, nextPos + (face.Magnitude > 0.1 and face or flat(D.cf.LookVector))))
end

local function retreat()
	if not D then
		return
	end
	local here = roomAt(D.cf.Position) or STAGE_FROM
	-- five rooms back, but never into a room that has already been cleared away (TombGenerator
	-- keeps five behind the rearmost player) or out of its stretch
	local goalIdx = math.max(here - Difficulty.rooms(RETREAT_ROOMS), STAGE_FROM)
	while goalIdx < here and not room(goalIdx) do
		goalIdx += 1
	end
	local r = room(goalIdx)
	local C = r and r:GetAttribute("Center")
	D.retreatTo = typeof(C) == "Vector3" and (floorAt(C, everyoneIgnore(D.model)) or C) or nil
	D.victim = nil
	D.model:SetAttribute("Victim", 0)
	setTarget(nil)
	setState("Retreat")
	D.breath:Play()
	dprint(("retreating from Room_%d to Room_%d"):format(here, goalIdx))
end

local function abortKill(why)
	local plr = D.victim
	dprint("kill stopped: " .. why)
	if plr and plr.Parent then
		killRemote:FireClient(plr, D.model, false)
		local char = plr.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		if hrp and D.frozen == hrp then
			hrp.Anchored = false
		end
	end
	D.frozen = nil
	retreat()
end

local function kill(plr)
	local hrp, hum = alive(plr)
	if not hrp then
		return
	end
	D.victim = plr
	D.killToken = (D.killToken or 0) + 1
	local token, me = D.killToken, D
	D.growl:Stop()
	D.breath:Stop()
	DemonModel.setAngered(D.model, true)
	-- you're held where you stand; it's suddenly right in front of you, wherever you're facing (the
	-- victim's own screen puts it exactly in front of their camera: DemonClient)
	hrp.Anchored = true
	D.frozen = hrp
	local look = flat(hrp.CFrame.LookVector)
	local dir = look.Magnitude > 0.1 and look.Unit or Vector3.new(0, 0, -1)
	local feet = floorAt(hrp.Position, everyoneIgnore(D.model)) or (hrp.Position - Vector3.new(0, 3, 0))
	local spot = feet + dir * KILL_DISTANCE
	place(CFrame.lookAt(spot, spot - dir))
	-- its shriek, from where it stands, for everyone near (the victim hears it in their face)
	D.lastScream = os.clock()
	for _, spec in ipairs(SCREAM_SOUNDS) do
		local s = sound(spec, D.model.PrimaryPart)
		s:Play()
		s.Ended:Once(function()
			s:Destroy()
		end)
	end
	D.model:SetAttribute("Victim", plr.UserId)
	setState("Kill")
	killRemote:FireClient(plr, D.model, true)
	EntityIndex.discover(plr, "Demon") -- (the Entity Index: it caught you)
	dprint("caught " .. plr.Name)

	task.delay(KILL.strike, function()
		if D ~= me or me.killToken ~= token or me.state ~= "Kill" then
			return
		end
		local h, hm = alive(plr)
		if not h then
			abortKill("victim already gone")
			return
		end
		-- one blow, once: through the game's own death (the revive marker and spectating follow)
		plr.Character:SetAttribute("KilledBy", "Demon")
		hm.Health = 0
		dprint("killed " .. plr.Name)
	end)
	task.delay(KILL.length, function()
		if D == me and me.killToken == token and me.state == "Kill" then
			-- you're down, not dead (SpinetinglerRevive): let go of you so you can crawl
			if me.frozen and me.frozen.Parent then
				me.frozen.Anchored = false
			end
			me.frozen = nil
			retreat()
		end
	end)
end

local function step(dt)
	local now = os.clock()
	if D.model and D.model.Parent then -- (the Entity Index: anyone close who can see it)
		EntityIndex.near("Demon", D.model:GetPivot().Position + Vector3.new(0, DemonModel.HEIGHT * 0.6, 0), D.model)
	end
	if D.state == "Kill" then
		-- the victim left the game or was taken by something else before the blow
		local plr = D.victim
		if not plr or not plr.Parent then
			abortKill("victim left")
		elseif not plr.Character or plr.Character:FindFirstChild("HumanoidRootPart") ~= D.frozen then
			abortKill("victim respawned")
		end
		return
	end

	if D.state == "Retreat" then
		local goal = D.retreatTo
		if not goal or flat(goal - D.cf.Position).Magnitude < 4 or now - D.since > RETREAT_TIMEOUT then
			setState("Hunt")
			D.breath:Play()
			dprint("hunting again")
			return
		end
		travel(goal, Difficulty.speed(RETREAT_SPEED), false, dt)
		return
	end

	local target = pickTarget()
	if target ~= D.target then
		setTarget(target)
	end
	if not target then
		if D.state == "Angered" then
			setState("Hunt")
			D.growl:Stop()
			DemonModel.setAngered(D.model, false)
		end
		return
	end
	local hrp = alive(target)
	local feet = floorAt(hrp.Position, everyoneIgnore(D.model)) or hrp.Position - Vector3.new(0, 3, 0)
	local dist = flat(hrp.Position - D.cf.Position).Magnitude
	local sees = dist < Difficulty.range(DIRECT_RANGE) and clearLine(D.cf.Position + Vector3.new(0, 4, 0), hrp.Position, D.model, target.Character)
	if sees then
		D.lastSeenTarget = now
	end

	if D.state == "Hunt" then
		if sees and dist < Difficulty.range(ANGER_RANGE) then
			-- it snaps
			setState("Angered")
			D.angeredAt = now
			D.breath:Stop()
			D.growl:Play()
			DemonModel.setAngered(D.model, true)
			if now - D.lastScream > SCREAM_COOLDOWN then
				D.lastScream = now
				for _, spec in ipairs(SCREAM_SOUNDS) do
					local s = sound(spec, D.model.PrimaryPart)
					s:Play()
					s.Ended:Once(function()
						s:Destroy()
					end)
				end
			end
			dprint("ANGERED at " .. target.Name)
		end
	elseif D.state == "Angered" then
		if now - D.angeredAt > ANGER_MIN and (dist > Difficulty.range(CALM_RANGE) or now - D.lastSeenTarget > CALM_AFTER) then
			setState("Hunt")
			D.growl:Stop()
			D.breath:Play()
			DemonModel.setAngered(D.model, false)
			dprint("calmed")
			return
		end
		if dist < CATCH_RANGE and sees then
			kill(target)
			return
		end
	end
	if D.state == "Angered" and now - D.angeredAt < ANGER_PAUSE then
		-- it has just snapped: it stands its ground, screaming at you, before it comes
		local face = flat(hrp.Position - D.cf.Position)
		if face.Magnitude > 0.1 then
			place(CFrame.lookAt(D.cf.Position, D.cf.Position + face))
		end
		return
	end
	-- its own pace, but the further away you are the faster it comes, up to CATCHUP_SPEED
	local speed = Difficulty.speed(D.state == "Angered" and ANGER_SPEED or HUNT_SPEED)
	local far = math.clamp((dist - CATCHUP_FROM) / (CATCHUP_TO - CATCHUP_FROM), 0, 1)
	speed += (math.max(speed, CATCHUP_SPEED) - speed) * far
	travel(feet, speed, sees, dt, hrp.Position)
end

--// SPAWNING / DESPAWNING (checked once a second) --------------
local function livingRooms()
	local list = {}
	for _, plr in ipairs(Players:GetPlayers()) do
		local idx = plr:GetAttribute("TombRoom")
		if alive(plr) and typeof(idx) == "number" then
			table.insert(list, idx)
		end
	end
	return list
end

local function trySpawn()
	local list = livingRooms()
	if #list == 0 then
		return
	end
	local rear = math.huge
	for _, idx in ipairs(list) do
		if idx < ELIGIBLE_FROM or idx > STAGE_TO then
			return -- someone living isn't far enough in yet (or is past the stretch)
		end
		rear = math.min(rear, idx)
	end
	-- a few rooms behind everyone, somewhere nobody can see
	for idx = math.max(rear - SPAWN_BEHIND, STAGE_FROM), rear - 1 do
		local r = room(idx)
		local C = r and r:GetAttribute("Center")
		local floor = typeof(C) == "Vector3" and floorAt(C, everyoneIgnore(nil))
		if floor and not seen(floor, nil) then
			local exit = r:GetAttribute("ExitPos")
			local face = typeof(exit) == "Vector3" and flat(exit - floor) or Vector3.new(0, 0, -1)
			spawnDemon(CFrame.lookAt(floor, floor + (face.Magnitude > 0.1 and face or Vector3.new(0, 0, -1))))
			return
		end
	end
end

task.spawn(function()
	while true do
		task.wait(1)
		if D then
			-- everyone living has left the stretch (or died): it's done
			local anyone = false
			for _, idx in ipairs(livingRooms()) do
				anyone = anyone or inStage(idx)
			end
			if not anyone and D.state ~= "Kill" then
				remove("nobody left in its stretch")
				finished = true
			end
		elseif not finished then
			trySpawn()
		end
	end
end)

-- a new run wipes the rooms: start again
rooms.ChildRemoved:Connect(function()
	if #rooms:GetChildren() == 0 then
		remove("new run")
		finished = false
	end
end)

Players.PlayerRemoving:Connect(function(plr)
	if D and D.target == plr then
		setTarget(nil)
	end
end)

RunService.Heartbeat:Connect(function(dt)
	if D then
		step(dt)
	end
end)
