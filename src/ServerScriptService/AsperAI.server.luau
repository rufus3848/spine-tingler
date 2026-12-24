--[[
	ASPER, THE WATCHER OF THE DEEP CATACOMBS (server): who is being watched, who can see him, and what he does about it
	------------------------------------------------------------
	Script in ServerScriptService. Runs only while Layer 2 exists. Parts:
	  AsperStalk   the rules: how many sightings, how many visions, who's alone (no Roblox in it, self-testing)
	  AsperBody    where he is and how he moves           AsperHunt   what he does once he's enraged
	  AsperConfig  every number, line and sound           AsperClient + AsperVisions   everything anybody sees or hears

	PRIVATE. An observer, a vision, the first manifestation: each is told to one player's screen and no other.
	ONE ASPER. S.body is him: one place, one pose. It's sent to the insane, and once he's enraged to every screen in the game (those who only
	watch, too), so whoever sees him sees the same thing in the same place.
	SHARED. The five faces (DeepFaces, DeepCatacombs' own objective: only read here) and his rage (ReplicatedStorage AsperRage).

	A SIGHTING. The server decides when an observer may show itself and gives it a number; that player's screen finds the place
	and says when it was really seen. Believed only for the number that's out, once, not too soon, at a place that is in the
	tunnels, in range and not behind rock.

	HANDS OFF. Until five faces are awake he can only be seen and heard: nothing in this script harms anybody, and AsperHunt (which does) is
	only ever started by enrage(), which only the fifth face calls (or an admin). Insanity doesn't: it just goes on (owner's rule, 23 Dec 2026).

	Remote `Asper`, server > one client: "observe" id kind seconds | "manifest" | "vision" n kind pose seconds seed | "trick" kind seed | "mad" | "calm" (stop
	  whatever is on: they went down) | "reset" (out of Layer 2) | "kill" ... | "cue" ... (AsperHunt) | "note" (they've picked up the paper).    Client > server: "seen" id place | "missed" id
	Remote `AsperAt` (unreliable, 10 a second): where he is. Player attribute `AsperMad`: insane (SpinetinglerSprint slows you).
	Testing (Studio, or an admin): ServerStorage.AsperDebug:Invoke(player, "state" | "observe" | "sight" | "haunt" | "vision" | "trick" kind | "calm" way | "mad" | "rage" | "note" | "here" | ...)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")
local RunService = game:GetService("RunService")

local C = require(ReplicatedStorage:WaitForChild("AsperConfig"))
local DeepConfig = require(ReplicatedStorage:WaitForChild("DeepConfig"))
local DeepLayout = require(ReplicatedStorage:WaitForChild("DeepLayout"))
local DeepPath = require(ReplicatedStorage:WaitForChild("DeepPath"))
local AsperStalk = require(ServerScriptService:WaitForChild("AsperStalk"))
local AsperBody = require(ServerScriptService:WaitForChild("AsperBody"))
local AsperHunt = require(ServerScriptService:WaitForChild("AsperHunt"))
local EntityIndex = require(ServerScriptService:WaitForChild("EntityIndex"))

if RunService:IsStudio() then
	AsperStalk.selfTest(C.STALK)
end

local function remote(class, name)
	local r = Instance.new(class)
	r.Name = name
	r.Parent = ReplicatedStorage
	return r
end
local event, where = remote("RemoteEvent", "Asper"), remote("UnreliableRemoteEvent", "AsperAt")

local rng = Random.new()
local function between(range, scale)
	return rng:NextNumber(range[1], range[2]) * (scale or 1)
end

local S -- the run's Asper while Layer 2 exists: { layout, origin, stalk, body, who, rage... }

local function log(...)
	print("[Asper]", ...)
end

-- on their feet, in Layer 2, in nothing else's hands
local function standing(plr)
	local char = plr.Parent and plr.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if hum and hrp and hum.Health > 0 and plr:GetAttribute("Biome") == "Catacombs"
		and not (char:GetAttribute("Downed") or char:GetAttribute("KilledBy") or plr:GetAttribute("Spectating") or plr:GetAttribute("InIntro") or plr:GetAttribute("DeepLeaving")) then
		return hrp, hum, char
	end
	return nil
end

local function facesAwake()
	local s = ReplicatedStorage:GetAttribute("DeepFaces") or ""
	local n = select(2, s:gsub("1", ""))
	return n, n >= DeepConfig.FACES
end

local function gapScale()
	return 1 - C.OBSERVER.FACE_FASTER * facesAwake()
end

--// WHO IS IN IT ---------------------------------------------------------
local function newRun(layout, origin)
	S = { layout = layout, origin = origin, stalk = AsperStalk.new(C.STALK), who = {}, body = AsperBody.new(layout, origin), out = false, event = event, standing = standing, log = log, rng = rng, between = between, kills = 0 }
	log("something is down here")
end

local function endRun()
	for plr in S.who do
		plr:SetAttribute("AsperMad", nil)
		event:FireClient(plr, "reset")
	end
	AsperHunt.stop(S)
	S = nil
	ReplicatedStorage:SetAttribute("AsperRage", nil)
end

local function record(plr)
	local info = S.who[plr]
	if not info then
		local r = S.stalk:add(plr.UserId)
		info = { r = r, nextObserve = os.clock() + between(C.OBSERVER.FIRST), visionAt = math.huge, trickAt = os.clock() + between(C.TRICK.GAP.Watched), used = {}, kinds = {}, tricks = {}, lately = {}, id = 0 }
		S.who[plr] = info
		info.breaks = r.state == "Insane" -- (back after losing connection)
	end
	return info
end

local function drop(plr)
	S.who[plr] = nil
	if plr.Parent then
		plr:SetAttribute("AsperMad", nil)
		event:FireClient(plr, "reset")
	end
end

--// THE FIRST TIME, AND EVERY TIME AFTER THAT --------------------------------
-- a place in the tunnels between near and far studs from `rel` that none of those who can see him is looking down at
local function hidden(rel, near, far)
	local best
	for _, s in DeepPath.samples(S.layout, rel, far) do
		local d = (s.pos - rel).Magnitude
		if d >= near then
			local seen = false
			for plr, info in S.who do
				local hrp = info.r.state ~= "Watched" and standing(plr)
				if hrp and (hrp.Position - S.origin - s.pos).Magnitude < 75 and not AsperBody.blocked(hrp.Position + Vector3.new(0, 1.5, 0), S.origin + s.pos + Vector3.new(0, 4, 0)) then
					seen = true
				end
			end
			if not seen and (not best or rng:NextNumber() < 0.3) then
				best = s
			end
		end
	end
	return best
end

local function haunt(plr)
	local info = S.who[plr]
	local first = info.visionAt == math.huge
	log(plr.Name .. ": he has noticed")
	if first then
		info.breaks = true -- (madden: as soon as he has shown himself. Enraged he already has)
		info.visionAt = os.clock() + between(C.VISION.FIRST)
	end
	if S.rage then
		AsperHunt.provoke(S, plr)
		return
	end
	S.target, S.targetUntil = plr, os.clock() + rng:NextNumber(60, 110)
	if first then
		info.busyUntil = os.clock() + C.MANIFEST.LENGTH
		event:FireClient(plr, "manifest")
		task.delay(C.MANIFEST.LENGTH, EntityIndex.discover, plr, "Asper") -- (the Entity Index: once he has shown himself, not before)
	end
	local hrp = standing(plr)
	if hrp and not S.out then
		local s = hidden(hrp.Position - S.origin, 45, 80)
		S.body:put(s and s.pos or S.layout:node(0, 1).pos)
		S.out, S.decideAt = true, os.clock() + C.MANIFEST.LENGTH
	end
end

--// THE NOTE ----------------------------------------------------------------------
-- Now and then, where one of them stood, there is a scrap of paper. A real thing in the world, the same for everybody: one player picks it up,
-- it is gone, and only they read it. (It gives nothing, so there is nothing to duplicate)
local solids = RaycastParams.new()
solids.FilterType = Enum.RaycastFilterType.Include
local function dropNote(run, place)
	local rooms = workspace:FindFirstChild("TombRooms")
	local kit = ReplicatedStorage:FindFirstChild("DeepKit")
	local paper = kit and kit:FindFirstChild("Note")
	if S ~= run or not rooms or not paper then
		return false
	end
	solids.FilterDescendantsInstances = { rooms }
	local floor = workspace:Raycast(place + Vector3.new(0, 2.5, 0), Vector3.new(0, -7, 0), solids)
	if not floor or floor.Position.Y < S.origin.Y - 4.6 then
		return false -- (nothing to lie on, or it would be under water)
	end
	local note = paper:Clone()
	note.Anchored, note.CanCollide, note.CanQuery, note.CanTouch = true, false, false, false
	note.CFrame = CFrame.new(floor.Position + Vector3.new(0, 0.12, 0)) * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0) * CFrame.Angles(math.rad(86), 0, 0)
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText, prompt.ObjectText = "Pick up", "Scrap of paper"
	prompt.HoldDuration, prompt.MaxActivationDistance, prompt.RequiresLineOfSight = 0.3, C.NOTE.REACH, false
	prompt.Parent = note
	local taken = false
	prompt.Triggered:Connect(function(plr)
		local hrp = standing(plr)
		if taken or not hrp or (hrp.Position - note.Position).Magnitude > C.NOTE.REACH + 5 then
			return
		end
		taken = true -- (two hands at once: the first has it)
		note:Destroy()
		event:FireClient(plr, "note")
		log(plr.Name .. " picked up the note")
	end)
	local _, room = next(rooms:GetChildren())
	for _, r in rooms:GetChildren() do
		room = r:GetAttribute("Biome") == "Catacombs" and r or room
	end
	note.Parent = room -- (goes when the catacombs go)
	log("a note is lying at " .. tostring(floor.Position))
	return true
end
local function maybeNote(info, place)
	local N, t = C.NOTE, os.clock()
	if (S.notes or 0) >= N.MOST or t < (S.noteAt or 0) or info.r.seen < N.FROM or rng:NextNumber() > N.CHANCE then
		return
	end
	S.notes, S.noteAt = (S.notes or 0) + 1, t + N.GAP
	local run = S
	task.delay(N.AFTER, function()
		if not dropNote(run, place) then
			run.notes -= 1
		end
	end)
end

local function sighting(plr)
	local info = S.who[plr]
	local comes = S.stalk:sighting(plr.UserId)
	EntityIndex.discover(plr, "Observer")
	log(("%s saw theirs (%d, %s)"):format(plr.Name, info.r.seen, comes and "that was enough" or S.stalk:need(plr.UserId) .. " to go"))
	if comes then
		haunt(plr)
	end
end

--// THE OBSERVERS ------------------------------------------------------------
local function pickKind(info)
	local list, total = {}, 0
	for kind, w in C.OBSERVER.KINDS do
		if not table.find(info.kinds, kind) and info.r.seen >= (C.OBSERVER.EARLY[kind] or 0) then
			total += w
			table.insert(list, { kind, w })
		end
	end
	local r = rng:NextNumber() * total
	for _, k in list do
		r -= k[2]
		if r <= 0 then
			return k[1]
		end
	end
	return "End"
end

-- the last few of anything are left out of the next pick
local function remember(list, what, most)
	table.insert(list, what)
	while #list > most do
		table.remove(list, 1)
	end
end

local function nextGap(info, missed)
	info.nextObserve = os.clock() + between(missed and C.OBSERVER.MISS_GAP or (info.r.alone and C.OBSERVER.ALONE_GAP or C.OBSERVER.GAP), gapScale())
end

local function observe(plr, info, kind)
	info.id += 1
	info.lastKind = kind or pickKind(info)
	remember(info.kinds, info.lastKind, C.OBSERVER.FRESH)
	info.out, info.outAt = info.id, os.clock()
	event:FireClient(plr, "observe", info.id, info.lastKind, C.OBSERVER.WINDOW, info.r.alone or S.stalk.solo)
end

event.OnServerEvent:Connect(function(plr, what, id, pos)
	local info = S and S.who[plr]
	if not info or type(id) ~= "number" or id ~= info.out then
		return
	end
	if what == "missed" then
		info.out = nil
		nextGap(info, true)
	elseif what == "seen" and typeof(pos) == "Vector3" and pos == pos and pos.Magnitude < 1e6 then
		local hrp = standing(plr)
		local at = hrp and DeepPath.locate(S.layout, pos)
		local t = os.clock() - info.outAt
		-- (a little slack everywhere: they've moved since)
		if not at or at.out > 2 or t < C.OBSERVER.SEEN_TIME * 0.8 or t > C.OBSERVER.WINDOW + 18 then
			return
		end
		local head, there = hrp.Position + Vector3.new(0, 1.5, 0), S.origin + pos
		if (there - head).Magnitude > C.OBSERVER.RANGE + 12 then
			return
		end
		-- (only part of it has to show: any of these in sight will do)
		local clear = false
		local side = (there - head):Cross(Vector3.yAxis).Unit
		for _, o in { Vector3.new(0, 2.4, 0), side * 1.4 + Vector3.new(0, 2, 0), side * -1.4 + Vector3.new(0, 2, 0), Vector3.new(0, 4.5, 0) } do
			clear = clear or not AsperBody.blocked(head, there + o)
		end
		if clear then
			info.out = nil
			nextGap(info)
			sighting(plr)
			maybeNote(info, there)
		end
	end
end)

--// VISIONS -------------------------------------------------------------------
local function vision(plr, info, kind)
	local n = S.stalk:vision(plr.UserId, C.VISION.MAX)
	local again = not n -- (they've had the five: any of them now, but the last few)
	n = n or C.VISION.MAX
	local left = {}
	for tier, kinds in C.VISION.TIERS do
		for _, k in kinds do
			if again and not table.find(info.lately, k) and not table.find(left, k) or (not again and tier == n and not info.used[k]) then
				table.insert(left, k)
			end
		end
	end
	kind = kind or left[rng:NextInteger(1, #left)]
	info.used[kind] = true
	remember(info.lately, kind, 6)
	local poses = C.VISION.POSES
	info.pose = ((info.pose or rng:NextInteger(1, #poses)) + rng:NextInteger(0, #poses - 2)) % #poses + 1 -- (never the last one again)
	local length = C.VISION.LENGTH[n]
	info.busyUntil = os.clock() + C.VISION.ARRIVE + C.VISION.POSE + length + 1.5
	info.visionAt = info.busyUntil + between(again and C.VISION.AFTER or C.VISION.GAP)
	info.trickAt = math.max(info.trickAt, info.busyUntil + 12)
	log(("%s: vision %d, %s"):format(plr.Name, n, kind))
	event:FireClient(plr, "vision", n, kind, poses[info.pose], length, rng:NextInteger(1, 2 ^ 30))
end

-- one of the small things in between (AsperTricks)
local function trick(plr, info, kind)
	local state = info.r.state
	if not kind then
		local left = {}
		for _, k in C.TRICK[state] do
			if not table.find(info.tricks, k) then
				table.insert(left, k)
			end
		end
		kind = left[rng:NextInteger(1, #left)]
	end
	remember(info.tricks, kind, 3)
	info.trickAt = os.clock() + between(C.TRICK.GAP[state])
	info.trickUntil = os.clock() + C.TRICK.LENGTH
	log(("%s: trick, %s"):format(plr.Name, kind))
	event:FireClient(plr, "trick", kind, rng:NextInteger(1, 2 ^ 30))
end

local function madden(plr, info)
	info.breaks = false
	info.visionAt = os.clock() + between(C.VISION.FIRST)
	plr:SetAttribute("AsperMad", true)
	event:FireClient(plr, "mad")
	log(plr.Name .. " is insane")
end

--// CALM: HE IS JUST THERE ------------------------------------------------------
local function chooseTarget()
	local list = {}
	for plr, info in S.who do
		if info.r.state ~= "Watched" and standing(plr) then
			table.insert(list, plr)
		end
	end
	if #list > 1 then
		local i = table.find(list, S.target)
		if i then
			table.remove(list, i) -- (not the same one again while there's another)
		end
	end
	S.target, S.targetUntil = list[rng:NextInteger(1, math.max(1, #list))], os.clock() + rng:NextNumber(40, 90)
end

local STANDING = { "Idle", "Idle", "Wrong", "Tilt", "Still" }

-- what he does with himself while he only watches. One of these at a time, never the same twice running (S.way):
--   Stand   a few steps nearer, and stands     Edge   half of him round a corner      Roof, Wall   past them over the roof or along a wall
--   Back    right behind them, at their pace, until they turn round: then he isn't there any more
local WAYS = { "Stand", "Stand", "Edge", "Roof", "Wall", "Back" }
local function nextWay()
	local list = {}
	for _, w in WAYS do
		if w ~= S.way then
			table.insert(list, w)
		end
	end
	S.way = list[rng:NextInteger(1, #list)]
	return S.way
end
local function facing(hrp, at)
	local d = (at - hrp.Position) * Vector3.new(1, 0, 1)
	return d.Magnitude > 0.5 and hrp.CFrame.LookVector:Dot(d.Unit) or 1
end
local function calm(dt)
	local body, t = S.body, os.clock()
	if not S.target or not standing(S.target) or t > S.targetUntil then
		chooseTarget()
	end
	local hrp = S.target and standing(S.target)
	local arrived = not S.back and body:step(dt)
	if not hrp then
		S.back = nil
		return
	end
	local rel = hrp.Position - S.origin
	-- walked up to: he is not there any more
	for plr, info in S.who do
		local h = info.r.state ~= "Watched" and standing(plr)
		if h and (h.Position - S.origin - body.at).Magnitude < (S.back and 4.5 or 8) and body.surface == "Floor" and body.clip ~= "Vanish" then
			body:act("Vanish", true)
			S.decideAt, S.gone, S.back = t + 1, true, nil
		end
	end
	if S.gone or (body.at - rel).Magnitude > 120 then
		if t >= (S.decideAt or 0) then
			local s = hidden(rel, 34, 70)
			if s then
				body:put(s.pos)
				body:play("Idle")
				S.gone, S.decideAt = false, t + rng:NextNumber(3, 8)
			else
				S.decideAt = t + 2
			end
		end
		return
	end
	if S.back then
		-- behind them, silent, as near as he likes. Nothing comes of it but what they see when they turn round
		if t >= (S.pathAt or 0) then
			S.pathAt = t + 0.4
			body:go(rel, "Follow", "Floor")
		end
		local left = body:left()
		if left > 7 then
			body:step(dt, math.clamp((hrp.AssemblyLinearVelocity * Vector3.new(1, 0, 1)).Magnitude + (left - 6.5) * 0.8, 3, 30))
		else
			body:step(0)
			body:turnTo(hrp.Position)
			body:play("Follow")
		end
		local at = S.origin + body.at
		local seen = left < 26 and facing(hrp, at) > 0.6 and not AsperBody.blocked(hrp.Position + Vector3.new(0, 1.5, 0), at + Vector3.new(0, 4, 0))
		S.seenFor = seen and (S.seenFor or 0) + dt or 0
		if S.seenFor > 0.55 or t > S.back then
			S.back, S.seenFor = nil, nil
			body:act("Vanish", true)
			S.gone, S.decideAt = true, t + rng:NextNumber(5, 11)
		end
		return
	end
	if arrived and body.gait then
		body.gait = nil
		if body.surface ~= "Floor" then -- (as far as he was going, up there: down again)
			body.surface = "Floor"
			body:play("Still")
			S.decideAt = t + rng:NextNumber(1, 4)
		else
			body:act(S.way == "Edge" and "Corner" or STANDING[rng:NextInteger(1, #STANDING)], true)
			S.decideAt = t + rng:NextNumber(4, 10)
		end
	end
	if not body.path then
		body:turnTo(hrp.Position)
		if t >= (S.decideAt or 0) then
			local way = nextWay()
			if way == "Back" then
				S.back, S.seenFor = t + rng:NextNumber(16, 30), nil
				return
			end
			-- nearer to them the further gone they are
			local depth = S.who[S.target].r.visions
			local spots, near, far = {}, math.max(11, 24 - 2.5 * depth), math.max(24, 46 - 4 * depth)
			for _, s in DeepPath.samples(S.layout, rel, far) do
				local d = (s.pos - rel).Magnitude
				if way == "Edge" then
					if s.arm and d > 12 and s.d < s.node.radius + 5 and AsperBody.blocked(hrp.Position + Vector3.new(0, 1.5, 0), S.origin + s.pos + Vector3.new(0, 3, 0)) then
						table.insert(spots, s)
					end
				elseif d > near and (way == "Stand" or s.arm) then
					table.insert(spots, s)
				end
			end
			local s = spots[rng:NextInteger(1, math.max(1, #spots))]
			if s then
				local d = (body.at - rel).Magnitude
				if way == "Roof" then
					body:go(s.pos, "Ceiling", "Ceil")
				elseif way == "Wall" then
					body:go(s.pos, "Climb", rng:NextNumber() < 0.5 and "WallL" or "WallR")
				else
					body:go(s.pos, d < 16 and "Near" or (rng:NextNumber() < 0.35 and "Slow" or "Walk"))
				end
			end
			S.decideAt = t + 3
		end
	end
end

--// THE CLOCK ----------------------------------------------------------------------
local function enrage(why)
	if S.rage then
		return
	end
	S.rage = os.clock()
	ReplicatedStorage:SetAttribute("AsperRage", workspace:GetServerTimeNow())
	log("ENRAGED: " .. why)
	S.out, S.back = true, nil
	AsperHunt.start(S, hidden)
end

local function groups(list)
	local out, taken = {}, {}
	for _, a in list do
		if not taken[a] then
			local g, i = { a }, 1
			taken[a] = true
			while g[i] do
				for _, b in list do
					if not taken[b] and (g[i].at - b.at).Magnitude <= C.STALK.GROUP_RANGE then
						taken[b] = true
						table.insert(g, b)
					end
				end
				i += 1
			end
			for j, m in g do
				g[j] = m.id
			end
			table.insert(out, g)
		end
	end
	return out
end

local function step(dt)
	local t = os.clock()
	local up, here = {}, {}
	for _, plr in Players:GetPlayers() do
		local inside = plr:GetAttribute("Biome") == "Catacombs" and not plr:GetAttribute("InIntro")
		if inside and not plr:GetAttribute("PermaDead") then
			record(plr)
			table.insert(here, plr.UserId)
			local hrp = standing(plr)
			if hrp then
				table.insert(up, { id = plr.UserId, at = hrp.Position })
			end
		elseif S.who[plr] then
			drop(plr)
		end
	end
	S.stalk:update(dt, groups(up))
	local cramped = S.rage and 1.6 or 1 -- (they keep their distance once he's loose)
	for plr, info in S.who do
		if not plr.Parent then
			S.who[plr] = nil
			continue
		end
		local on = standing(plr) ~= nil
		if info.on and not on then -- down (or worse): whatever was in their head stops, and so does what it did to them
			event:FireClient(plr, "calm")
			plr:SetAttribute("AsperMad", nil)
			info.out, info.busyUntil = nil, nil
			info.revivedAt, info.breaks = nil, false
		elseif on and info.on == false then
			info.revivedAt = t
			nextGap(info)
		end
		info.on = on
		if on then
			if info.r.alone and not info.alone then -- (they've just walked off by themselves: it doesn't wait for the slower clock)
				info.nextObserve = math.min(info.nextObserve, t + between(C.OBSERVER.ALONE_GAP, gapScale()))
			end
			info.alone = info.r.alone
			local busy = info.busyUntil and t < info.busyUntil
			if not busy and info.breaks then
				madden(plr, info)
			end
			if info.out and t > info.outAt + C.OBSERVER.WINDOW + 20 then
				info.out = nil -- (their screen never answered)
				nextGap(info, true)
			elseif not info.out and not busy and t >= info.nextObserve and not (S.victim == plr) then
				if S.rage and rng:NextNumber() > 1 / cramped then
					nextGap(info)
				else
					observe(plr, info)
				end
			end
			-- (never on top of anything else, and never once he's loose: then what you hear has to be true)
			if not S.rage and not busy and not info.out and t >= info.trickAt and info.r.seen >= C.TRICK.FROM then
				trick(plr, info)
			end
			if not S.rage and S.out and not busy and t >= info.visionAt and t >= (info.trickUntil or 0) and info.r.state ~= "Watched" and rng:NextNumber() < C.VISION.CHANCE * dt then
				local at = S.origin + S.body.at + Vector3.new(0, 4, 0)
				local head = standing(plr).Position + Vector3.new(0, 1.5, 0)
				local d = (at - head).Magnitude
				if d < C.VISION.BLIND_RANGE or (d < C.VISION.RANGE and not AsperBody.blocked(head, at)) then
					vision(plr, info)
				end
			end
		end
	end
	local _, all = facesAwake()
	if not S.rage and #here > 0 and all then
		enrage("five faces are awake")
	end
	if S.rage then
		AsperHunt.step(S, dt)
	elseif S.out then
		calm(dt)
	end
	if S.out then
		local pos, face, look = S.body:frame()
		if S.rage then
			where:FireAllClients(pos, face, look, S.body.clip, S.body.clipAt)
			return
		end
		for plr, info in S.who do
			local hrp = info.r.state == "Insane" and standing(plr)
			if hrp and (hrp.Position - pos).Magnitude < C.PERCEIVE then
				where:FireClient(plr, pos, face, look, S.body.clip, S.body.clipAt)
			end
		end
	end
end

task.spawn(function()
	local last = os.clock()
	while true do
		task.wait(0.1)
		local t = os.clock()
		local dt = math.min(0.5, t - last)
		last = t
		local layout, origin = DeepLayout.current()
		if S and S.layout ~= layout then
			endRun()
		end
		if layout and not S then
			for _, plr in Players:GetPlayers() do
				if plr:GetAttribute("Biome") == "Catacombs" then
					newRun(layout, origin)
					break
				end
			end
		end
		if S then
			local ok, err = pcall(step, dt)
			if not ok then
				warn("[Asper] " .. tostring(err))
			end
		end
	end
end)

--// TESTING ----------------------------------------------------------------------------
local debugging = Instance.new("BindableFunction")
debugging.Name = "AsperDebug"
debugging.OnInvoke = function(plr, what, arg)
	local info = S and S.who[plr]
	if not info then
		return false
	end
	local id = plr.UserId
	if what == "state" then
		local r = info.r
		return { state = r.state, seen = r.seen, since = r.since, visions = r.visions, need = S.stalk:need(id), alone = r.alone, solo = S.stalk.solo, mad = plr:GetAttribute("AsperMad"), nextObserve = info.nextObserve - os.clock(), out = S.out, rage = S.rage ~= nil,
			clip = S.body.clip, surface = S.body.surface, mode = S.mode, target = S.target and S.target.Name, at = S.origin + S.body.at, observing = info.out, busy = info.busyUntil and info.busyUntil - os.clock() }
	elseif what == "observe" then
		observe(plr, info, arg)
	elseif what == "sight" then
		sighting(plr)
	elseif what == "haunt" then
		S.stalk:madden(id)
		haunt(plr)
	elseif what == "vision" then
		if info.r.state == "Watched" then
			S.stalk:madden(id)
		end
		vision(plr, info, arg)
	elseif what == "trick" then
		trick(plr, info, arg)
	elseif what == "calm" then -- ("Back": now. Anything else: his own choice, now)
		S.target, S.targetUntil, S.gone, S.seenFor = plr, os.clock() + 60, false, nil
		S.back, S.decideAt = arg == "Back" and os.clock() + 30 or nil, 0
		S.body.path = nil
	elseif what == "mad" then
		S.stalk:madden(id)
		madden(plr, info)
	elseif what == "note" then
		local hrp = standing(plr)
		return hrp ~= nil and dropNote(S, hrp.Position + hrp.CFrame.LookVector * (arg or 4))
	elseif what == "rage" then
		enrage("admin")
	elseif what == "clock" then
		info.nextObserve -= arg
	else
		return AsperHunt.debug(S, plr, what, arg)
	end
	return true
end
debugging.Parent = ServerStorage
