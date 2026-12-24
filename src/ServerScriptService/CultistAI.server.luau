--[[
	SPINETINGLER - The Singing Cultist
	------------------------------------------------------------
	SETUP: Script in ServerScriptService. Needs ReplicatedStorage > CultistModel (ModuleScript),
	StarterPlayerScripts > CultistClient (LocalScript), which draws it (ReplicatedStorage.CreatureRigs.Cultist).

	In every stretch of catacombs from room 110 on (110-149, 210-249, ...) one room holds a stone
	statue of a tall cloaked cultist, head bowed. Once a player has gone past its room it wakes,
	and after a short grace it hunts. It never moves while anyone can see it: look at it and it is
	stone-still in some new, horrible pose, breathing quietly. Look away and it runs at you,
	with a sickening wet patter of feet, singing a cult hymn as it comes.

	When it reaches you it doesn't strike. It slips round behind your back and stays there,
	silent but for the faintest breath, following you. Turn round and it's in your face: the
	jumpscare (CultistClient), and you're left on half your health. Then it's gone, and a while
	later it's a statue again somewhere behind you, waiting to hunt again. When everyone has
	reached the caves, it's gone for good.

	Remote (made here, in ReplicatedStorage):
	  CultistScare (server -> client) "you've turned round: it's on you" (the model)
	While one is hunting, ServerStorage has the attribute CultistActive = true (BruteAI reads it).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Biomes = require(ReplicatedStorage:WaitForChild("Biomes"))
local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")
local PathfindingService = game:GetService("PathfindingService")
local ServerStorage = game:GetService("ServerStorage")

local CultistModel = require(ReplicatedStorage:WaitForChild("CultistModel"))
local EntityIndex = require(game:GetService("ServerScriptService"):WaitForChild("EntityIndex"))
-- DIFFICULTY (ReplicatedStorage.DifficultyConfig): its run speed (speed), the straight-at-you range
-- (detection), how soon it hunts / comes back (spawn) and the health a scare takes (damage).
-- Still one statue per stretch on every tier. Read each time, never stored.
local Difficulty = require(ReplicatedStorage:WaitForChild("DifficultyConfig"))
local S = CultistModel.SCARE

--// CONFIG ------------------------------------------------------
local FIRST_STRETCH = 1 -- the first stretch of catacombs with a statue (1 = rooms 100-149)
local STATUE_ROOMS = { 10, 40 } -- which room of each stretch holds it: 110-140, 210-240, ...
local GRACE = 6 -- seconds after it wakes before it starts hunting you
local SPEED = 24 -- studs a second it runs while nobody is looking (was 80; your walk is 12, sprint 38)
local VIEW_ANGLE = 62 -- degrees either side of where you face that count as "looking at it"
local VIEW_RANGE = 220 -- studs; further than this it can't be seen in the dark anyway
local REACH = 3.2 -- studs; this close and it's on you (it slips behind your back)
local BEHIND = 2.4 -- how far behind your back it stands
local HEALTH_LEFT = 0.5 -- the jumpscare leaves you on this share of your max health
local RETURN_AFTER = 30 -- seconds after a scare before it's a statue again, behind you
local CHANT_SOUND = "rbxassetid://1845929166" -- the hymn it sings as it runs (Monks' Chant)
local CHANT_VOLUME = 1.6
local RUN_SOUNDS = { -- its feet: a fleshy patter, and something wet underneath (pitched to its slower run)
	{ "rbxassetid://9113124912", 2.2, 1.3 },
	{ "rbxassetid://9113536503", 1.4, 1.15 },
}
local BREATH_SOUND = "rbxassetid://9120494643" -- slow wet breathing while you look at it
local BREATH_VOLUME = 0.35
local BEHIND_BREATH_VOLUME = 0.12 -- the faint breath at your back

-- How it finds you (the same way the brute does): straight at you when it has a clear line,
-- otherwise a route round the walls and through the doorways into your room.
local DIRECT_RANGE = 90 -- studs: closer than this with a clear line, it runs straight at you
local PATH_REFRESH = 0.5 -- seconds between route updates
-- Stuck checking: while it's free to move (nobody looking), it must keep closing in on you.
local STUCK_CHECK = 0.5 -- how often its progress is checked (seconds)
local STUCK_PROGRESS = 3 -- studs closer it must get per check
local STUCK_REROUTE = 1 -- this long without progress: it works out a new route
local STUCK_SKIP = 3 -- this long: it slips through to the doorway of your room instead (only if nobody can see that doorway)
--// END CONFIG --------------------------------------------------

local scareRemote = ReplicatedStorage:FindFirstChild("CultistScare") or Instance.new("RemoteEvent")
scareRemote.Name = "CultistScare"
scareRemote.Parent = ReplicatedStorage

local rooms = workspace:WaitForChild("TombRooms")
local rng = Random.new()

local function flat(v)
	return Vector3.new(v.X, 0, v.Z)
end
local function alive(plr)
	local char = plr.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	local head = char and char:FindFirstChild("Head")
	if hum and hum.Health > 0 and hrp and head and not plr:GetAttribute("Spectating") then
		return char, hum, hrp, head
	end
	return nil
end
local function dprint(...)
	print("[Cultist]", ...)
end
local function room(i)
	return rooms:FindFirstChild("Room_" .. i)
end
-- rooms it never goes in: the caves, and the Stone Maze (only the Wall Crawler hunts there)
local function isCave(i)
	return math.floor(i / 50) % 2 == 1 or not Biomes.allows("Cultist", i)
end
local function stretchOf(i)
	return math.floor(i / 100)
end

local function sound(id, parent, volume, speed, looped)
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = volume
	s.PlaybackSpeed = speed or 1
	s.Looped = looped ~= false
	s.RollOffMode = Enum.RollOffMode.InverseTapered
	s.RollOffMinDistance = 8
	s.RollOffMaxDistance = 160
	s.Parent = parent
	return s
end

-- can any living player see a point? (in front of them, near enough, nothing in the way)
local sightParams = RaycastParams.new()
sightParams.FilterType = Enum.RaycastFilterType.Exclude
local function seenAt(cf, model)
	local ignore = { model }
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr.Character then
			table.insert(ignore, plr.Character)
		end
	end
	sightParams.FilterDescendantsInstances = ignore
	local points = { cf.Position + Vector3.new(0, CultistModel.HEIGHT * 0.85, 0), cf.Position + Vector3.new(0, CultistModel.HEIGHT * 0.4, 0) }
	for _, plr in ipairs(Players:GetPlayers()) do
		local _, _, hrp, head = alive(plr)
		if hrp then
			local look = flat(hrp.CFrame.LookVector).Unit
			for _, p in ipairs(points) do
				local to = p - head.Position
				local f = flat(to)
				if to.Magnitude < VIEW_RANGE and (f.Magnitude < 1 or math.deg(math.acos(math.clamp(look:Dot(f.Unit), -1, 1))) < VIEW_ANGLE) then
					if not workspace:Raycast(head.Position, to, sightParams) then
						return true
					end
				end
			end
		end
	end
	return false
end

-- where to stand a statue in room `r`: on the floor, clear of props, off the path
local function statueSpot(r)
	local C = r:GetAttribute("Center")
	local entry = r:GetAttribute("SafeSpot")
	if typeof(C) ~= "Vector3" then
		return nil
	end
	local box = OverlapParams.new()
	box.FilterType = Enum.RaycastFilterType.Exclude
	for _ = 1, 30 do
		local p = C + Vector3.new(rng:NextNumber(-26, 26), 0, rng:NextNumber(-26, 26))
		local inPath = typeof(entry) == "Vector3" and flat(p - entry).Magnitude < 12
		if not inPath and flat(p - C).Magnitude > 9 then
			local floor = workspace:Raycast(p + Vector3.new(0, 5, 0), Vector3.new(0, -10, 0))
			if floor and floor.Normal.Y > 0.8 then
				local clear = workspace:GetPartBoundsInBox(CFrame.new(floor.Position + Vector3.new(0, CultistModel.HEIGHT / 2 + 0.3, 0)), Vector3.new(3, CultistModel.HEIGHT, 3), box)
				if #clear == 0 then
					local face = flat((typeof(entry) == "Vector3" and entry or C) - floor.Position)
					return CFrame.lookAt(floor.Position, floor.Position + (face.Magnitude > 0.1 and face or Vector3.new(0, 0, -1)))
				end
			end
		end
	end
	return nil
end

-- is there a clear line between two points? (walls block it; people and the cultist don't)
local lineParams = RaycastParams.new()
lineParams.FilterType = Enum.RaycastFilterType.Exclude
lineParams.RespectCanCollide = true
local function clearLine(from, to, model, char)
	lineParams.FilterDescendantsInstances = { model, char }
	return workspace:Raycast(from, to - from, lineParams) == nil
end

-- works out a route to `goal` in the background (the same pathfinding as the brute)
local function plan(c, goal)
	if c.planning then
		return
	end
	c.planning = true
	local from = c.cf.Position
	task.spawn(function()
		local ok = pcall(function()
			c.path:ComputeAsync(from, goal)
		end)
		c.waypoints = ok and c.path.Status == Enum.PathStatus.Success and c.path:GetWaypoints() or nil
		c.wpIndex = 2
		c.lastPlan = os.clock()
		c.planning = false
	end)
end

-- the route may go through plank barricades (it squeezes through the gaps); the same marker
-- BruteAI puts on them, added here too so this works without the brute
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

-- the doorway into room `idx` (the exit of the room before it)
local function doorInto(idx)
	local r = room(idx - 1)
	local door = r and r:GetAttribute("ExitPos")
	return typeof(door) == "Vector3" and door or nil
end

local cultists = {} -- [stretch] = its cultist (or false once it's done)
local picks = {} -- [stretch] = the room its statue stands in

local function setSounds(c, mode) -- "hunt": singing + running; "seen": breathing; "behind": the faint breath; nil: silence
	local s = c.sounds
	local run = mode == "hunt"
	for _, k in ipairs({ "chant", "run1", "run2" }) do
		if run and not s[k].IsPlaying then
			s[k]:Play()
		elseif not run and s[k].IsPlaying then
			s[k]:Stop() -- (abruptly: it has frozen)
		end
	end
	s.breath.Volume = mode == "behind" and BEHIND_BREATH_VOLUME or BREATH_VOLUME
	if (mode == "seen" or mode == "behind") ~= s.breath.IsPlaying then
		if mode == "seen" or mode == "behind" then
			s.breath:Play()
		else
			s.breath:Stop()
		end
	end
end

local function place(c, cf)
	c.cf = cf
	c.model:PivotTo(cf)
end

local function makeStatue(stretch, idx, cf)
	local model = CultistModel.build()
	if not model then
		return nil
	end
	local c = {
		model = model,
		stretch = stretch,
		room = idx,
		state = "Statue",
		sounds = {},
		path = PathfindingService:CreatePath({ AgentRadius = 2, AgentHeight = 9.5, AgentCanJump = false, AgentCanClimb = false, WaypointSpacing = 8 }),
		lastPlan = 0,
	}
	CultistModel.setStone(model, true)
	model:SetAttribute("Pose", "Statue")
	model:SetAttribute("State", "Statue")
	local root = model.PrimaryPart
	c.sounds.chant = sound(CHANT_SOUND, root, CHANT_VOLUME, 0.92)
	c.sounds.chant.Name = "Chant" -- (its jaw follows this on every screen: CultistClient)
	c.sounds.run1 = sound(RUN_SOUNDS[1][1], root, RUN_SOUNDS[1][2], RUN_SOUNDS[1][3])
	c.sounds.run2 = sound(RUN_SOUNDS[2][1], root, RUN_SOUNDS[2][2], RUN_SOUNDS[2][3])
	c.sounds.breath = sound(BREATH_SOUND, root, BREATH_VOLUME, 0.8)
	c.sounds.breath.RollOffMaxDistance = 40
	CollectionService:AddTag(model, "Cultist")
	model.Parent = workspace
	place(c, cf)
	dprint(("a statue stands in Room_%d"):format(idx))
	return c
end

local function remove(c)
	if c.model then
		c.model:Destroy()
	end
	cultists[c.stretch] = false
end

-- the player it goes for: the nearest living one still in its stretch of catacombs
local function pickTarget(c)
	local best, bestD
	for _, plr in ipairs(Players:GetPlayers()) do
		local _, _, hrp = alive(plr)
		local idx = plr:GetAttribute("TombRoom")
		if hrp and typeof(idx) == "number" and stretchOf(idx) == c.stretch and not isCave(idx) then
			local d = (hrp.Position - c.cf.Position).Magnitude
			if not bestD or d < bestD then
				best, bestD = plr, d
			end
		end
	end
	return best
end

local function scare(c, plr)
	c.state = "Scare"
	dprint("jumpscare on " .. plr.Name)
	setSounds(c, nil)
	local t0 = workspace:GetServerTimeNow()
	c.model:SetAttribute("State", "Scare")
	c.model:SetAttribute("T0", t0)
	scareRemote:FireClient(plr, c.model)
	EntityIndex.discover(plr, "Cultist") -- (the Entity Index: it got you)
	task.delay(S.strike, function()
		local _, hum = alive(plr)
		if hum then
			local half = hum.MaxHealth * HEALTH_LEFT
			local after = hum.Health > half and half or hum.Health * HEALTH_LEFT
			hum.Health = math.max(1, hum.Health - Difficulty.damage(hum.Health - after)) -- (never downs you)
		end
	end)
	task.delay(S.vanish, function()
		if c.model then
			c.model.Parent = nil -- (gone)
		end
		task.delay(Difficulty.wait(RETURN_AFTER), function()
			if cultists[c.stretch] ~= c then
				return
			end
			-- a statue again, a couple of rooms behind the rearmost player in its stretch
			local rear
			for _, p in ipairs(Players:GetPlayers()) do
				local idx = p:GetAttribute("TombRoom")
				if alive(p) and typeof(idx) == "number" and stretchOf(idx) == c.stretch and not isCave(idx) then
					rear = math.min(rear or idx, idx)
				end
			end
			local r = rear and room(math.max(rear - 2, c.stretch * 100))
			local cf = r and statueSpot(r)
			if not cf then
				remove(c)
				return
			end
			c.room = tonumber(r.Name:match("%d+"))
			c.state, c.woke = "Waking", os.clock()
			dprint(("a statue again in Room_%d"):format(c.room))
			CultistModel.setStone(c.model, true)
			c.model:SetAttribute("Pose", "Statue")
			c.model:SetAttribute("State", "Statue")
			place(c, cf)
			c.model.Parent = workspace
		end)
	end)
end

local function step(c, dt)
	local model = c.model
	if not model.Parent then
		return
	end
	-- the Entity Index: anyone close who can see it (statue or not)
	EntityIndex.near("Cultist", model:GetPivot().Position + Vector3.new(0, CultistModel.HEIGHT * 0.6, 0), model)
	-- everyone has left its stretch (reached the caves, or died): it's gone for good
	if c.state ~= "Statue" and not pickTarget(c) and c.state ~= "Scare" and c.state ~= "Behind" then
		dprint("nobody left in its stretch: gone")
		remove(c)
		return
	end

	if c.state == "Statue" then
		if not room(c.room) then
			remove(c) -- (its room has been cleared away behind everyone: nobody woke it)
			return
		end
		-- wakes once a player has gone past its room
		for _, plr in ipairs(Players:GetPlayers()) do
			local idx = plr:GetAttribute("TombRoom")
			if alive(plr) and typeof(idx) == "number" and idx > c.room and stretchOf(idx) == c.stretch and not isCave(idx) then
				c.state, c.woke = "Waking", os.clock()
				dprint(plr.Name .. " went past it: awake, hunting in " .. GRACE .. " seconds")
				break
			end
		end
	elseif c.state == "Waking" then
		-- the grace: still stone; then, the first moment nobody is looking, it's alive
		local ready = os.clock() - c.woke >= Difficulty.wait(GRACE)
		model:SetAttribute("Waking", not ready) -- (WarningClient)
		if ready and not seenAt(c.cf, model) then
			CultistModel.setStone(model, false)
			model:SetAttribute("Pose", CultistModel.HUNT_POSES[rng:NextInteger(1, #CultistModel.HUNT_POSES)])
			c.state = "Hunt"
			c.waypoints, c.stuckFor, c.lastCheck, c.lastDist = nil, 0, os.clock(), nil
			model:SetAttribute("State", "Hunt")
			dprint("hunting")
		end
	elseif c.state == "Hunt" then
		local target = pickTarget(c)
		local hrp = target and target.Character and target.Character:FindFirstChild("HumanoidRootPart") -- (pickTarget only returns living players)
		if not hrp then
			setSounds(c, nil)
			return
		end
		if seenAt(c.cf, model) then
			setSounds(c, "seen")
			c.moving = false
			model:SetAttribute("Moving", false)
			c.lastDist = nil -- (frozen in someone's sight isn't being stuck)
			return
		end
		-- unseen: on the move. A new pose to be caught in next time (set now, while unseen).
		if not c.moving then
			c.moving = true
			model:SetAttribute("Moving", true)
			model:SetAttribute("Pose", CultistModel.HUNT_POSES[rng:NextInteger(1, #CultistModel.HUNT_POSES)])
		end
		setSounds(c, "hunt")
		local now = os.clock()
		local at = c.cf.Position
		local targetIdx = target:GetAttribute("TombRoom")
		local feet = hrp.Position - Vector3.new(0, hrp.Size.Y / 2 + 2, 0)
		local dist = flat(feet - at).Magnitude
		local direct = dist < Difficulty.range(DIRECT_RANGE) and clearLine(at + Vector3.new(0, 3, 0), hrp.Position, model, target.Character)

		-- stuck checking: free to move, but not getting any closer
		if now - c.lastCheck >= STUCK_CHECK then
			if c.lastDist and c.lastDist - dist < STUCK_PROGRESS and dist > REACH * 2 then
				c.stuckFor += now - c.lastCheck
			else
				c.stuckFor = 0
			end
			c.lastDist, c.lastCheck = dist, now
			if c.stuckFor >= STUCK_SKIP then
				local door = doorInto(targetIdx)
				local cf = door and CFrame.lookAt(door, door + flat(feet - door))
				if cf and flat(door - at).Magnitude > 4 and not seenAt(cf, model) then
					dprint("stuck: slipping through to the doorway of Room_" .. targetIdx)
					place(c, cf)
				end
				c.stuckFor, c.waypoints, c.lastPlan = 0, nil, 0
			elseif c.stuckFor >= STUCK_REROUTE and c.waypoints then
				dprint("stuck: a new route")
				c.waypoints, c.lastPlan = nil, 0
			end
		end

		local goal
		if direct then
			c.waypoints = nil
			goal = feet
		else
			if now - c.lastPlan > PATH_REFRESH then
				plan(c, feet)
			end
			if c.waypoints then
				while c.wpIndex < #c.waypoints and flat(c.waypoints[c.wpIndex].Position - at).Magnitude < 2 do
					c.wpIndex += 1
				end
				goal = c.waypoints[math.min(c.wpIndex, #c.waypoints)].Position
			elseif not c.planning then
				goal = doorInto(targetIdx) or feet -- (no route: straight for the doorway of your room)
				if flat(goal - at).Magnitude < 2 then
					goal = feet
				end
			end
		end
		if not goal then
			return -- (still working out the first route)
		end
		local to = goal - at
		local move = math.min(to.Magnitude, Difficulty.speed(SPEED) * dt)
		local nextPos = to.Magnitude > 0.01 and at + to.Unit * move or at
		local face = flat(hrp.Position - nextPos)
		local nextCF = CFrame.lookAt(nextPos, nextPos + (face.Magnitude > 0.1 and face or flat(c.cf.LookVector)))
		-- never steps into anyone's sight: it stops just out of view instead (that isn't being stuck)
		if seenAt(nextCF, model) then
			c.lastDist, c.lastCheck = nil, now
		else
			place(c, nextCF)
		end
		if dist < REACH and direct then
			-- it's on you: behind your back it goes, where you can't see it
			c.state, c.victim = "Behind", target
			c.back = -flat(hrp.CFrame.LookVector).Unit
			c.moving = false
			model:SetAttribute("Moving", false)
			model:SetAttribute("State", "Behind")
			model:SetAttribute("Pose", "Reach")
			dprint("behind " .. target.Name .. "'s back")
		end
	elseif c.state == "Behind" then
		local _, _, hrp = alive(c.victim)
		if not hrp then
			c.state = "Hunt"
			return
		end
		setSounds(c, "behind")
		local feet = hrp.Position - Vector3.new(0, hrp.Size.Y / 2 + 2, 0)
		local pos = feet + c.back * BEHIND
		place(c, CFrame.lookAt(pos, pos - c.back))
		-- you turned round
		local look = flat(hrp.CFrame.LookVector).Unit
		if look:Dot(c.back) > math.cos(math.rad(VIEW_ANGLE)) then
			scare(c, c.victim)
		end
	end
end

-- statues for each stretch of catacombs, as its rooms are built (if the picked room has no
-- clear spot, a narrow passage say, it goes in the next room that does)
local placing = {}
rooms.ChildAdded:Connect(function(r)
	local idx = tonumber(r.Name:match("^Room_(%d+)$"))
	if not idx or isCave(idx) then
		return
	end
	local stretch = stretchOf(idx)
	if stretch < FIRST_STRETCH or cultists[stretch] ~= nil or placing[stretch] then
		return
	end
	picks[stretch] = picks[stretch] or stretch * 100 + rng:NextInteger(STATUE_ROOMS[1], STATUE_ROOMS[2])
	if idx < picks[stretch] then
		return
	end
	placing[stretch] = true
	task.wait(0.5) -- (let the room finish building)
	local cf = r.Parent and statueSpot(r)
	if cf then
		cultists[stretch] = makeStatue(stretch, idx, cf) or false
	else
		dprint(("no room for a statue in Room_%d, trying the next room"):format(idx))
	end
	placing[stretch] = nil
end)

-- Admin (SpinetinglerAdmin "Cultist"): the cultist standing now (still a statue, or hunting), or failing
-- that the room the next statue will stand in, from the room `fromRoom` on.
local adminFind = Instance.new("BindableFunction")
adminFind.Name = "AdminCultist"
adminFind.OnInvoke = function(fromRoom)
	for _, c in pairs(cultists) do
		if type(c) == "table" and c.model.Parent and c.state ~= "Scare" then
			return c.model
		end
	end
	local stretch = math.max(stretchOf(tonumber(fromRoom) or 0), FIRST_STRETCH)
	while cultists[stretch] ~= nil do -- (that stretch's statue is done with)
		stretch += 1
	end
	picks[stretch] = picks[stretch] or stretch * 100 + rng:NextInteger(STATUE_ROOMS[1], STATUE_ROOMS[2])
	return picks[stretch]
end
adminFind.Parent = ServerStorage

-- a new game wipes the rooms: start again
rooms.ChildRemoved:Connect(function()
	if #rooms:GetChildren() == 0 then
		for k, c in pairs(cultists) do
			if type(c) == "table" then
				c.model:Destroy()
			end
			cultists[k] = nil
		end
		table.clear(picks)
			table.clear(placing)
	end
end)

RunService.Heartbeat:Connect(function(dt)
	local active = false
	for _, c in pairs(cultists) do
		if type(c) == "table" then
			if c.state ~= "Scare" then
				step(c, dt)
			end
			active = active or c.state == "Hunt" or c.state == "Behind" or c.state == "Scare"
		end
	end
	-- BruteAI slows the brute down while a cultist is hunting
	if ServerStorage:GetAttribute("CultistActive") ~= active then
		ServerStorage:SetAttribute("CultistActive", active)
	end
end)
