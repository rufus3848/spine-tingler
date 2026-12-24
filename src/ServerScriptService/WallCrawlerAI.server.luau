--[[
	WALL CRAWLER - the thing in the walls of the Stone Maze (room 200, see ReplicatedStorage > Biomes)

	It is never seen: only one long, pale, decayed arm with sharp, too-long fingers, bursting
	out of a maze wall to grab someone, then dragging itself back in.

	How it hunts (all of this runs here, on the server):
	- It lurks inside the walls at a hidden point ("Lurk") that creeps toward the nearest valid
	  player (alive, not spectating, in the maze, not on their own cooldown).
	- Once that player is within DETECT_DISTANCE and the cooldowns are over, it looks for a
	  wall to come out of. Spots are picked fresh every time from the walls around the player,
	  mostly AHEAD of them (where they're walking, or round the next corner) so they see it
	  coming, sometimes beside or behind, low, chest or head height. There are no fixed attack points. Spots used recently are skipped. Every spot is checked: a real maze
	  wall, close enough to reach, clear in front, a clear line to the player, not too near
	  anyone else.
	- Warning first: scraping inside the wall, cracks and dust (longer when it's behind you).
	- Then the arm bursts out toward where you are about to be. Anyone the hand touches on
	  the way out is caught. Get out of the way and it closes on nothing (a miss). If it gets
	  you: it drags you across to the wall (your camera locked on the arm), then only YOU get
	  the jumpscare (a pale face comes out of the hole and screams at you),
	  you take exactly DAMAGE, and it lets go and pulls back into the wall.
	- One damaging hit per attack, ever. Then a cooldown (with now and then a long silence).

	Clients only draw it: WallCrawlerEvent (to everyone) and WallCrawlerScare (to the victim)
	go from the server to clients. Nothing is ever read from a client, so there is nothing
	for an exploiter to fire.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")

local Biomes = require(ReplicatedStorage:WaitForChild("Biomes"))
local EntityIndex = require(game:GetService("ServerScriptService"):WaitForChild("EntityIndex"))
-- DIFFICULTY (ReplicatedStorage.DifficultyConfig): the gaps between attacks and per player (spawn),
-- how close it notices you (detection), how fast it moves through the walls (speed) and the grab
-- (damage, still exactly once). Read each time, never stored.
local Difficulty = require(ReplicatedStorage:WaitForChild("DifficultyConfig"))

--// CONFIG ------------------------------------------------------
local DAMAGE = 45 -- health taken by one grab (exactly)
local DETECT_DISTANCE = 55 -- studs from where it lurks to a player before it will attack them
local LURK_SPEED = 20 -- studs/s it moves through the walls toward its target (walking is 16)

local MIN_ATTACK_DISTANCE = 4 -- studs from the player to the wall it comes out of
local MAX_ATTACK_DISTANCE = 14 -- (the arm can't reach further than MAX_REACH anyway)
local MAX_REACH = 17 -- longest the arm can stretch out of a wall (studs)
local EXTEND_SPEED = 70 -- studs/s the arm shoots out (higher = harder to dodge)
local RETRACT_TIME = 0.55 -- seconds to drag itself back into the wall
local GRAB_RADIUS = 3 -- how close the hand has to get to your body to catch you (the grab hitbox)
local GRAB_HOLD = 2.4 -- seconds it holds on (the victim's jumpscare lasts this long)
local PULL_TIME = 0.7 -- seconds it takes to drag the victim across to the wall it came out of
local PULL_STOP = 2.6 -- they end up this many studs from the wall, face to face with the hole
local MISS_LINGER = 0.6 -- seconds a missed hand stays out, clawing at the air

local WARN_TIME = { 1.0, 1.5 } -- seconds of scraping and cracking before it bursts out (random in between)
local BEHIND_WARN_TIME = { 1.8, 2.3 } -- longer when the wall is behind the player, so it's fair
local AIM_LOCK = 0.25 -- it decides where to grab this long before bursting out
local AIM_LEAD = 0.7 -- how much it leads a moving player (0 = where they were, 1 = where they'll be)

local ATTACK_EVERY = { 10, 16 } -- seconds between attacks in the maze (random in between)
local SILENCE_CHANCE = 0.3 -- chance of a long silence after an attack...
local SILENCE_TIME = { 10, 18 } -- ...this many extra seconds of nothing
local PLAYER_COOLDOWN = 22 -- seconds before the same player can be attacked again
local FIRST_ATTACK_DELAY = 6 -- seconds after someone first walks into the maze

local SAMPLE_RAYS = 24 -- wall points tried around the player for each attack
local RECENT_SPOTS = 8 -- how many past spots it remembers...
local RECENT_SPACING = 12 -- ...and won't come out within this many studs of
local AHEAD_WEIGHT = 4 -- walls ahead of the player (where they're going) are this much likelier
local BEHIND_WEIGHT = 0.15 -- attacks from behind are this much less likely
local HEIGHTS = { -- height above the floor the arm comes out at, and how often
	{ 1.3, 0.3 }, -- low: grabs at the legs
	{ 3.0, 0.45 }, -- chest
	{ 5.2, 0.25 }, -- high: comes down at the head
}
--// END CONFIG --------------------------------------------------

local rng = Random.new()

local function remote(name)
	local r = ReplicatedStorage:FindFirstChild(name)
	if not r then
		r = Instance.new("RemoteEvent")
		r.Name = name
		r.Parent = ReplicatedStorage
	end
	return r
end
local event = remote("WallCrawlerEvent") -- server -> every client: draw the arm
local scareRemote = remote("WallCrawlerScare") -- server -> the victim only: their jumpscare

-- a marker so clients can play its scratching in the walls (and anything can see its state)
local marker = Instance.new("Folder")
marker.Name = "WallCrawler"
marker:SetAttribute("State", "Dormant")
marker:AddTag("WallCrawler") -- (WarningClient)
marker.Parent = workspace

local function R(a, b)
	return rng:NextNumber(a, b)
end
local function flat(v)
	return Vector3.new(v.X, 0, v.Z)
end
local function dprint(...)
	print("[WallCrawler]", ...)
end

-- a player it may attack right now: alive, really in the maze, and not in a cutscene/spectating
local function validTarget(plr)
	if not plr or plr.Parent ~= Players then
		return nil
	end
	local char = plr.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not (hum and hrp) or hum.Health <= 0 or char:GetAttribute("KilledBy") then
		return nil
	end
	if plr:GetAttribute("Spectating") or plr:GetAttribute("InIntro") or char:FindFirstChildOfClass("ForceField") then
		return nil
	end
	if not Biomes.playerInMaze(plr) or not Biomes.mazeRoomAt(hrp.Position) then
		return nil
	end
	return char, hum, hrp
end

local function characters()
	local list = {}
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr.Character then
			table.insert(list, plr.Character)
		end
	end
	return list
end

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
local function cast(from, to)
	rayParams.FilterDescendantsInstances = characters()
	return workspace:Raycast(from, to - from, rayParams)
end

-- the floor height at a player (their room's floor)
local function floorY(hrp, hum)
	return hrp.Position.Y - hum.HipHeight - hrp.Size.Y / 2
end

--// CHOOSING A WALL ---------------------------------------------
local recent = {} -- last few spots used
local function nearRecent(p)
	for _, q in ipairs(recent) do
		if (q - p).Magnitude < RECENT_SPACING then
			return true
		end
	end
	return false
end

local overlap = OverlapParams.new()
overlap.FilterType = Enum.RaycastFilterType.Exclude

-- is the wall face at `p` (facing out along `n`) a fair place for the arm to come out of?
local function goodFace(part, p, n)
	if not CollectionService:HasTag(part, "MazeWall") or math.abs(n.Y) > 0.2 then
		return false
	end
	-- on a long face of the wall, not its narrow end, and not right at its edge
	local long = part.Size.X >= part.Size.Z and part.CFrame.RightVector or part.CFrame.LookVector
	local halfLong = math.max(part.Size.X, part.Size.Z) / 2
	if math.abs(n:Dot(long)) > 0.15 then
		return false
	end
	local along = (p - part.Position):Dot(long)
	if math.abs(along) > halfLong - 1.7 then
		return false
	end
	-- room in front for the hand: nothing solid and nobody standing there
	overlap.FilterDescendantsInstances = { part }
	for _, hit in ipairs(workspace:GetPartBoundsInBox(CFrame.new(p + n * 1.4), Vector3.new(2.4, 2.4, 2.4), overlap)) do
		if hit.CanCollide or hit.Parent:FindFirstChildOfClass("Humanoid") or (hit.Parent.Parent and hit.Parent.Parent:FindFirstChildOfClass("Humanoid")) then
			return false
		end
	end
	return Biomes.mazeRoomAt(p) ~= nil
end

local function pickHeight()
	local total = 0
	for _, h in ipairs(HEIGHTS) do
		total += h[2]
	end
	local r = rng:NextNumber() * total
	for _, h in ipairs(HEIGHTS) do
		r -= h[2]
		if r <= 0 then
			return h[1]
		end
	end
	return HEIGHTS[1][1]
end

-- looks around the target for a wall it can come out of. Returns a spot or nil.
local function findSpot(plr, char, hum, hrp)
	local fy = floorY(hrp, hum)
	local here = Vector3.new(hrp.Position.X, fy, hrp.Position.Z)
	local vel = flat(hrp.AssemblyLinearVelocity)
	local look = flat(hrp.CFrame.LookVector).Unit
	local heading = vel.Magnitude > 2 and vel.Unit or look -- the way they're going
	-- search from where they are, where they're heading, and further ahead (round the next corner)
	local origins = { here, here + heading * 5, here + heading * 9 }
	if vel.Magnitude > 2 then
		table.insert(origins, here + vel * 0.7)
	end

	local candidates = {}
	for n = 1, SAMPLE_RAYS do
		local origin = origins[(n - 1) % #origins + 1]
		local h = pickHeight()
		local o = origin + Vector3.new(0, h, 0)
		-- (the search point must be in the same open corridor as the player)
		if origin == here or not cast(here + Vector3.new(0, h, 0), o) then
			local a = R(0, math.pi * 2)
			local dir = Vector3.new(math.cos(a), 0, math.sin(a))
			local hit = cast(o, o + dir * (MAX_ATTACK_DISTANCE + 6))
			if hit and hit.Instance:IsA("BasePart") then
				local p, nrm = hit.Position, flat(hit.Normal).Unit
				-- the point on the player it would go for (legs, chest or head)
				local bodyPoint = Vector3.new(hrp.Position.X, fy + math.clamp(h, 1.2, 4.6), hrp.Position.Z)
				local d = (flat(p) - flat(here)).Magnitude
				if d >= MIN_ATTACK_DISTANCE and d <= MAX_ATTACK_DISTANCE and not nearRecent(p) and goodFace(hit.Instance, p, nrm) then
					local toBody = bodyPoint - p
					-- it must come OUT of the wall toward them, with nothing in between
					if toBody.Magnitude <= MAX_REACH and toBody.Unit:Dot(nrm) > 0.35 and not cast(p + nrm * 0.3, bodyPoint) then
						-- nobody else standing right by it
						local crowded = false
						for _, other in ipairs(Players:GetPlayers()) do
							local oc = other.Character
							local ohrp = oc and oc:FindFirstChild("HumanoidRootPart")
							if other ~= plr and ohrp and (flat(ohrp.Position) - flat(p)).Magnitude < 2.5 then
								crowded = true
							end
						end
						if not crowded then
							local facing = flat(p - here).Unit:Dot(heading)
							local behind = facing < -0.4
							local w = (1 - 0.6 * (d - MIN_ATTACK_DISTANCE) / (MAX_ATTACK_DISTANCE - MIN_ATTACK_DISTANCE)) * R(0.6, 1.4)
							if facing > 0.35 then
								w *= AHEAD_WEIGHT -- in front of them, where they'll see it coming at them
							elseif behind then
								w *= BEHIND_WEIGHT
							end
							table.insert(candidates, { pos = p, normal = nrm, height = h, behind = behind, weight = w, part = hit.Instance })
						end
					end
				end
			end
		end
	end
	if #candidates == 0 then
		return nil
	end
	-- weighted random pick: nearer walls are likelier, but it isn't always the closest one
	local total = 0
	for _, c in ipairs(candidates) do
		total += c.weight
	end
	local r = rng:NextNumber() * total
	for _, c in ipairs(candidates) do
		r -= c.weight
		if r <= 0 then
			return c
		end
	end
	return candidates[#candidates]
end

--// THE ATTACK --------------------------------------------------
local busy = false
local attackId = 0
local nextAttackAt = 0
local lastAttacked = {} -- [player] = os.clock() of their last attack
local lurk = nil -- where it is inside the walls (Vector3) or nil while dormant

local function bodyDistance(char, point)
	-- distance from `point` to the player's body (a line from the feet to the head)
	local hrp = char:FindFirstChild("HumanoidRootPart")
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not (hrp and hum) then
		return math.huge
	end
	local fy = floorY(hrp, hum)
	local y = math.clamp(point.Y, fy + 0.5, fy + 5)
	local closest = Vector3.new(hrp.Position.X, y, hrp.Position.Z)
	return (closest - point).Magnitude
end

local function endAttack(target, now)
	lastAttacked[target] = now
	local wait = R(ATTACK_EVERY[1], ATTACK_EVERY[2])
	if rng:NextNumber() < SILENCE_CHANCE then
		wait += R(SILENCE_TIME[1], SILENCE_TIME[2])
	end
	nextAttackAt = os.clock() + Difficulty.wait(wait)
	marker:SetAttribute("State", "Lurking")
	busy = false
end

local function runAttack(target, spot)
	attackId += 1
	local id = attackId
	local P, N = spot.pos, spot.normal
	table.insert(recent, P)
	if #recent > RECENT_SPOTS then
		table.remove(recent, 1)
	end

	-- 1. WARNING: scraping and cracking in the wall
	local range = spot.behind and BEHIND_WARN_TIME or WARN_TIME
	local warnTime = R(range[1], range[2])
	marker:SetAttribute("WarnAt", P + N * 0.5)
	marker:SetAttribute("State", "Warn")
	event:FireAllClients({ kind = "Warn", id = id, pos = P, normal = N, time = warnTime, behind = spot.behind })
	task.wait(math.max(0, warnTime - AIM_LOCK))

	-- 2. AIM: where it will grab (it leads a moving player a little)
	local char, hum, hrp = validTarget(target)
	if not char then
		dprint(target.Name .. " left the maze or died before it came out: it gives up")
		event:FireAllClients({ kind = "Cancel", id = id })
		endAttack(target, os.clock())
		return
	end
	local fy = floorY(hrp, hum)
	local now = Vector3.new(hrp.Position.X, fy + math.clamp(spot.height, 1.2, 4.6), hrp.Position.Z)
	local lead = flat(hrp.AssemblyLinearVelocity) * (AIM_LOCK + (now - P).Magnitude / EXTEND_SPEED) * AIM_LEAD
	local aim = now + lead
	if cast(P + N * 0.3, aim) then
		aim = now -- (leading them would go through a wall)
	end
	local toAim = aim - P
	if toAim.Magnitude > MAX_REACH + 3 or toAim.Unit:Dot(N) < 0.2 or cast(P + N * 0.3, aim) then
		-- they got away before it came out: it gives up quietly
		dprint(target.Name .. " moved out of reach before it came out: it gives up")
		event:FireAllClients({ kind = "Cancel", id = id })
		endAttack(target, os.clock())
		return
	end
	task.wait(AIM_LOCK)

	-- 3. BURST: the arm shoots out toward the aim
	local dir = toAim.Unit
	local length = math.clamp(toAim.Magnitude + 1, 3, MAX_REACH)
	local extendTime = length / EXTEND_SPEED
	marker:SetAttribute("State", "Burst")
	event:FireAllClients({
		kind = "Burst",
		id = id,
		pos = P,
		normal = N,
		dir = dir,
		length = length,
		time = extendTime,
		t0 = workspace:GetServerTimeNow(),
	})

	-- 4. HIT OR MISS: the hand sweeps out; the first player it touches is caught (only one, only once)
	local victim
	local start = os.clock()
	while true do
		local k = math.clamp((os.clock() - start) / extendTime, 0, 1)
		local hand = P + dir * (length * (1 - (1 - k) * (1 - k))) -- (the same easing the clients draw)
		EntityIndex.near("WallCrawler", hand) -- (the Entity Index: anyone close who can see the arm)
		local best = GRAB_RADIUS
		for _, plr in ipairs(Players:GetPlayers()) do
			local vc, _, vhrp = validTarget(plr)
			if vc then
				local d = bodyDistance(vc, hand)
				if d <= best and not cast(P + N * 0.3, vhrp.Position) then
					victim, best = plr, d
				end
			end
		end
		if victim or k >= 1 then
			break
		end
		RunService.Heartbeat:Wait()
	end

	if victim then
		local vc, vhum, vhrp = validTarget(victim)
		if vc then
			marker:SetAttribute("State", "Grab")
			-- exactly DAMAGE (x difficulty), once (a killing grab is marked first, so the death screen knows)
			local dmg = Difficulty.damage(DAMAGE)
			if vhum.Health - dmg <= 0 then
				vc:SetAttribute("KilledBy", "WallCrawler")
			end
			vhum.Health = math.max(0, vhum.Health - dmg)
			dprint(("grabbed %s for %d"):format(victim.Name, dmg))
			event:FireAllClients({ kind = "Grab", id = id, userId = victim.UserId, hold = GRAB_HOLD })
			EntityIndex.discover(victim, "WallCrawler") -- (the Entity Index: it caught you)
			scareRemote:FireClient(victim, { id = id, pos = P, normal = N, hold = GRAB_HOLD, pull = PULL_TIME })
			-- held while it has them, and dragged across to the wall it came out of
			-- (let go is scheduled first, so they can never be left stuck)
			if not vhrp.Anchored then
				vhrp.Anchored = true
				task.delay(GRAB_HOLD, function()
					if vhrp.Parent then
						vhrp.Anchored = false
					end
				end)
				local from = vhrp.CFrame
				local flatN = Vector3.new(N.X, 0, N.Z)
				local stop = P + N * PULL_STOP
				local to = Vector3.new(stop.X, from.Position.Y, stop.Z)
				-- (only along a clear line, so nobody is ever pulled into a wall)
				if flatN.Magnitude > 0.5 and (to - from.Position).Magnitude > 0.5 and not cast(from.Position, to) then
					local goal = CFrame.lookAt(to, to - flatN)
					task.spawn(function()
						local start = os.clock()
						while vhrp.Parent and vhrp.Anchored do
							local k = math.clamp((os.clock() - start) / PULL_TIME, 0, 1)
							vhrp.CFrame = from:Lerp(goal, 1 - (1 - k) * (1 - k))
							if k >= 1 then
								break
							end
							RunService.Heartbeat:Wait()
						end
					end)
				end
			end
			task.wait(GRAB_HOLD)
			lastAttacked[victim] = os.clock()
		end
	else
		dprint(target.Name .. " dodged it: a miss")
		marker:SetAttribute("State", "Miss")
		event:FireAllClients({ kind = "Miss", id = id })
		task.wait(MISS_LINGER)
	end

	-- 5. RETRACT
	marker:SetAttribute("State", "Retract")
	event:FireAllClients({ kind = "Retract", id = id, time = RETRACT_TIME })
	task.wait(RETRACT_TIME)
	endAttack(target, os.clock())
end

--// MAIN LOOP ---------------------------------------------------
local wasEmpty = true
task.spawn(function()
	while true do
		task.wait(0.2)
		local now = os.clock()

		-- who is in the maze?
		local inMaze = {}
		for _, plr in ipairs(Players:GetPlayers()) do
			local char, hum, hrp = validTarget(plr)
			if char then
				table.insert(inMaze, { plr = plr, hrp = hrp, hum = hum, char = char })
			end
		end

		if #inMaze == 0 then
			if not wasEmpty then
				wasEmpty = true
				lurk = nil
				marker:SetAttribute("Lurk", nil)
				if not busy then
					marker:SetAttribute("State", "Dormant")
				end
			end
		else
			if wasEmpty then
				wasEmpty = false
				nextAttackAt = math.max(nextAttackAt, now + Difficulty.wait(FIRST_ATTACK_DELAY))
				-- it starts somewhere in the walls a little way off
				local first = inMaze[1].hrp.Position
				lurk = first + Vector3.new(R(-1, 1), 0, R(-1, 1)).Unit * DETECT_DISTANCE * 0.8
				if not busy then
					marker:SetAttribute("State", "Lurking")
				end
				dprint("someone walked into the maze")
			end

			-- the nearest player it may go after (off their own cooldown); the others still lure it
			local target, targetDist = nil, math.huge
			local fallback, fallbackDist = nil, math.huge
			for _, e in ipairs(inMaze) do
				local d = (flat(e.hrp.Position) - flat(lurk)).Magnitude
				local ready = now - (lastAttacked[e.plr] or -math.huge) >= Difficulty.wait(PLAYER_COOLDOWN)
				if ready and d < targetDist then
					target, targetDist = e, d
				end
				if d < fallbackDist then
					fallback, fallbackDist = e, d
				end
			end

			-- creep through the walls toward them
			local follow = target or fallback
			if follow and not busy then
				local to = flat(follow.hrp.Position) - flat(lurk)
				local step = math.min(to.Magnitude, Difficulty.speed(LURK_SPEED) * 0.2)
				if to.Magnitude > 0.01 then
					lurk += to.Unit * step
				end
				lurk = Vector3.new(lurk.X, follow.hrp.Position.Y, lurk.Z)
				marker:SetAttribute("Lurk", lurk)
			end

			if target and not busy and now >= nextAttackAt and targetDist <= Difficulty.range(DETECT_DISTANCE) then
				local spot = findSpot(target.plr, target.char, target.hum, target.hrp)
				if spot then
					busy = true
					task.spawn(function()
						local ok, err = pcall(runAttack, target.plr, spot)
						if not ok then
							warn("[WallCrawler] attack failed: " .. tostring(err))
							event:FireAllClients({ kind = "Cancel", id = attackId })
							endAttack(target.plr, os.clock())
						end
					end)
				else
					nextAttackAt = now + 0.6 -- no good wall right now: look again in a moment
				end
			end
		end
	end
end)

Players.PlayerRemoving:Connect(function(plr)
	lastAttacked[plr] = nil
end)
