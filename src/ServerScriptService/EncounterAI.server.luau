--[[
	SPINETINGLER - The Watcher and the Demon (server)
	------------------------------------------------------------
	SETUP: Script in ServerScriptService. Needs ReplicatedStorage > EncounterConfig (every number), ServerScriptService >
	CaveNav, and StarterPlayerScripts > WatcherClient + DemonClient, which do all the showing. Replaced DigAI and DemonAI.

	One encounter at a time for the whole server, run by one state machine:
	  Idle > Warning > Observe > Released            (everyone kept still)
	                           > Scare > Grace > Chase <> Kill > Leaving > Idle
	The server decides everything: when, who is in it, who moved, where the Demon is, who it caught.

	The Watcher is drawn by each player's own screen, down the tunnel from their own eyes (two people standing back to
	back both see him). The Demon is one thing in one place: this script moves an invisible part, `Demon`, and
	every screen draws the creature there.

	The Demon (tag "Demon") carries, for the clients and the creature tracker:
	  State  "Grace" | "Chase" | "Kill" | "Leaving"    T0  when that began (server time)
	  Target UserId of who it's after (0 = nobody)      Victim  UserId it's killing (Kill only)
	Remote (made here, in ReplicatedStorage; server -> client only):
	  Encounter (what, id, t0, ...)  "warning" | "here" (places to stand down the tunnel, both ways) | "pass" |
	  "scare" (t0 = when he moves, onward = which way is out) | "kill" | "end"
	Player attribute: Adrenaline = server time until which their stamina doesn't drain (SpinetinglerSprint)

	Testing in Studio: ServerStorage.EncounterDebug:Invoke("start", player) | ("state") | ("stop")
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")

local C = require(ReplicatedStorage:WaitForChild("EncounterConfig"))
local Biomes = require(ReplicatedStorage:WaitForChild("Biomes"))
local Difficulty = require(ReplicatedStorage:WaitForChild("DifficultyConfig"))
local CaveNav = require(ServerScriptService:WaitForChild("CaveNav"))
local EntityIndex = require(ServerScriptService:WaitForChild("EntityIndex"))

local remote = ReplicatedStorage:FindFirstChild("Encounter") or Instance.new("RemoteEvent")
remote.Name = "Encounter"
remote.Parent = ReplicatedStorage

local rooms = workspace:WaitForChild("TombRooms")
local E = nil -- the encounter going on (or nil)
local lastId = 0
local restUntil = 0 -- no new encounter before this (os.clock)
local done = {} -- [room number] = its encounter has happened this run
local waiting = {} -- [room number] = someone walked in while another encounter was going on
local appearances = 0 -- times he has come this run (each one gives less warning: C.watcherTiming)

local function log(...)
	print("[Encounter]", ...)
end
local function flat(v)
	return Vector3.new(v.X, 0, v.Z)
end

-- someone who can be in an encounter: on their feet, playing, not already in something else's hands
local function alive(plr)
	local char = plr.Parent and plr.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if hum and hrp and hum.Health > 0 and not (char:GetAttribute("Downed") or char:GetAttribute("KilledBy") or char:GetAttribute("Hiding"))
		and not (plr:GetAttribute("Spectating") or plr:GetAttribute("InIntro")) then
		return hrp, hum, char
	end
	return nil
end

local function tell(what, ...)
	for plr in pairs(E.who) do
		if plr.Parent then
			remote:FireClient(plr, what, E.id, ...)
		end
	end
end

local function enter(state)
	E.state, E.t0, E.clock = state, workspace:GetServerTimeNow(), os.clock()
	if E.demon then
		E.demon:SetAttribute("T0", E.t0)
		E.demon:SetAttribute("State", state)
	end
end

local function release(plr, info)
	if info.frozen then
		if info.frozen.Parent then
			info.frozen.Anchored = false
		end
		info.frozen = nil
	end
	if plr.Parent then
		plr:SetAttribute("Adrenaline", nil)
	end
end

local function finish(why)
	log(("over in room %d (%s)"):format(E.room, why))
	tell("end")
	for plr, info in pairs(E.who) do
		release(plr, info)
	end
	if E.demon then
		E.demon:Destroy()
	end
	E = nil
	restUntil = os.clock() + C.REST
end

--// THE DEMON ---------------------------------------------------
local function place(pos, face)
	E.pos = pos
	face = flat(face)
	E.demon.Root.CFrame = face.Magnitude > 0.05 and CFrame.lookAt(pos, pos + face) or E.demon.Root.CFrame.Rotation + pos
end

-- where everyone is along the tunnel: the rearmost and who's still in this at all
local function rearmost()
	local rear
	for plr, info in pairs(E.who) do
		local hrp = alive(plr)
		local s = hrp and E.nav:locate(hrp.Position)
		info.s = s or info.s
		if s and (not rear or s < rear) then
			rear = s
		end
	end
	return rear
end

local function summon()
	local rear = rearmost()
	if not rear then
		return false
	end
	local _, _, room = E.nav:at(rear)
	for i = 1, 2 do -- (the path may not reach that far back yet; it can't before the first cave room)
		if rear - C.BEHIND < E.nav.lo then
			E.nav:cover(E.nav.first - 1)
		end
	end
	local s = math.max(rear - C.BEHIND, E.nav.lo + 2)
	local pos, onward = E.nav:at(s)
	pos = E.nav:floor(pos, pos.Y) or pos
	local demon = Instance.new("Model")
	demon.Name = "Demon"
	local root = Instance.new("Part")
	root.Name = "Root"
	root.Size = Vector3.new(1.5, 0.2, 1.5)
	root.Transparency = 1
	root.Anchored, root.CanCollide, root.CanQuery, root.CanTouch = true, false, false, false
	root.Parent = demon
	demon.PrimaryPart = root
	demon:SetAttribute("Target", 0)
	demon:SetAttribute("Victim", 0)
	demon.ModelStreamingMode = Enum.ModelStreamingMode.Persistent -- (it's one part: everyone always knows where it is)
	E.demon, E.speed = demon, 0
	place(pos, onward)
	local now = workspace:GetServerTimeNow()
	for plr in pairs(E.who) do
		if alive(plr) then
			plr:SetAttribute("Adrenaline", now + C.GRACE + C.ADRENALINE)
			EntityIndex.discover(plr, "Demon")
		end
	end
	enter("Grace")
	CollectionService:AddTag(demon, "Demon")
	demon.Parent = workspace
	log(("the Demon gets up in room %d, %d studs behind them"):format(room, rear - s))
	return true
end

-- the grace is over: how far did each of them get? That decides how long it hunts them
local function beginChase()
	local mult = Difficulty.mult("speed")
	local mine = E.nav:locate(E.pos) or 0
	rearmost()
	for plr, info in pairs(E.who) do
		if alive(plr) and info.s then
			local gap = math.abs(info.s - mine)
			info.long, info.endGap, info.floor = C.chasePlan(gap, mult)
			info.pace = C.SPRINT
			info.hunted = true
			log(("%s got %d studs away: it hunts them for %.1f s"):format(plr.Name, gap, info.long))
		end
	end
	enter("Chase")
end

-- who it goes for: the nearest along the tunnel of those still hunted. Everyone who has lasted their time, or got
-- out of the caves, is let go
local function pickTarget(dt)
	local best, bestGap
	local t = os.clock() - E.hunting
	local mine = E.nav:locate(E.pos)
	for plr, info in pairs(E.who) do
		if info.hunted then
			local hrp = alive(plr)
			local s = hrp and E.nav:locate(hrp.Position)
			if not hrp then
				info.hunted = false
			elseif not s then
				info.lost = (info.lost or 0) + dt
				if info.lost > 0.4 then
					info.hunted = false
					log(plr.Name .. " got out of the caves")
				end
			else
				info.lost = 0
				local moved = info.s and math.abs(s - info.s) / math.max(dt, 1 / 240) or 0
				info.pace += (math.min(moved, C.SPRINT * 1.05) - info.pace) * math.min(1, dt * 3) -- (how fast they're really getting away)
				info.s = s
				local gap = math.abs(s - mine)
				if t >= info.long then
					info.hunted = false
					log(("%s made it: %d studs to spare"):format(plr.Name, gap))
				elseif not bestGap or gap < bestGap then
					best, bestGap = plr, gap
				end
			end
		end
	end
	return best, bestGap
end

local function kill(plr, hrp)
	local info = E.who[plr]
	E.victim = plr
	hrp.Anchored = true -- held where they stand
	hrp.AssemblyLinearVelocity = Vector3.zero
	info.frozen = hrp
	E.demon:SetAttribute("Victim", plr.UserId)
	-- everyone else sees it bring the blade down on them, from the side it came
	local toward = flat(hrp.Position - E.pos)
	local dir = toward.Magnitude > 0.1 and toward.Unit or E.demon.Root.CFrame.LookVector
	local at = E.nav:floor(hrp.Position - dir * 3, E.pos.Y)
	place(at and E.nav:clear(E.pos, at) and at or E.pos, dir)
	enter("Kill")
	E.struck = false
	remote:FireClient(plr, "kill", E.id, E.t0)
	log("caught " .. plr.Name)
end

--// THE STATES ---------------------------------------------------
local STEP = {}

-- someone who leaves, dies or is taken by something else is out of it. False if that leaves nobody
local function anyoneLeft()
	for plr in pairs(E.who) do
		if alive(plr) then
			return true
		end
	end
	return false
end

-- places on the floor every 3 studs down the tunnel from `s` (dir 1 = onward, -1 = back), as far as he ever stands
local function down(s, dir)
	local list = {}
	for d = 3, C.WATCHER_FAR, 3 do
		local at = s + d * dir
		if at < E.nav.lo or at > E.nav.hi then
			break
		end
		local pos = E.nav:at(at)
		table.insert(list, E.nav:floor(pos, pos.Y) or pos)
	end
	return list
end

function STEP.Warning(t)
	if not anyoneLeft() then
		finish("nobody left in it")
	elseif t >= E.cough + C.DRONE then
		enter("Observe")
		for plr in pairs(E.who) do
			local hrp = alive(plr)
			local s = hrp and E.nav:locate(hrp.Position)
			if s then
				EntityIndex.discover(plr, "Watcher")
				remote:FireClient(plr, "here", E.id, E.t0, down(s, 1), down(s, -1))
			end
		end
	end
end

-- did they move? (the server's own measure. Standing, crouching, looking round: all fine)
local function broke(plr, info)
	local hrp = alive(plr)
	if not hrp then
		return nil
	end
	info.mark = info.mark or hrp.Position
	if (hrp.Position - info.mark).Magnitude > C.MOVE_LIMIT or hrp.AssemblyLinearVelocity.Magnitude > C.SPEED_LIMIT then
		return "moved"
	end
	return nil
end

function STEP.Observe(t)
	if not anyoneLeft() then
		finish("nobody left in it")
		return
	end
	if t >= E.settle then
		for plr, info in pairs(E.who) do
			local why = broke(plr, info)
			if why then
				log(("%s %s at %.2f s: it goes for everyone"):format(plr.Name, why, t))
				E.why = why
				enter("Scare")
				for p in pairs(E.who) do
					local hrp = alive(p)
					local s = hrp and E.nav:locate(hrp.Position)
					if s then
						local _, onward = E.nav:at(s)
						remote:FireClient(p, "scare", E.id, E.t0 + C.SNAP, onward)
					end
				end
				return
			end
		end
	end
	if t >= C.OBSERVE then
		log("everyone kept still")
		tell("pass", workspace:GetServerTimeNow())
		enter("Released")
	end
end

function STEP.Released(t)
	if t >= C.RELEASE then
		finish("passed")
	end
end

function STEP.Scare(t)
	if t >= C.SNAP + C.WATCHER_SCARE + C.HUSH and not summon() then
		finish("nobody left in it")
	end
end

function STEP.Grace(t, dt)
	if not anyoneLeft() then
		enter("Leaving")
	elseif t >= C.GRACE then
		E.hunting = os.clock()
		beginChase()
	end
end

function STEP.Chase(t, dt)
	local plr, gap = pickTarget(dt)
	if not plr or os.clock() - E.hunting > C.CHASE_LIMIT then
		enter("Leaving")
		return
	end
	if plr ~= E.target then
		E.target = plr
		E.demon:SetAttribute("Target", plr.UserId)
	end
	local info = E.who[plr]
	local hrp = plr.Character.HumanoidRootPart
	local feet = E.nav:floor(hrp.Position, E.pos.Y) or hrp.Position - Vector3.new(0, 3, 0)
	if flat(hrp.Position - E.pos).Magnitude < C.CATCH and math.abs(hrp.Position.Y - E.pos.Y) < 9 and E.nav:clear(E.pos, feet) then
		kill(plr, hrp)
		return
	end
	local want = C.chaseSpeed(gap, info.pace, info.long - (os.clock() - E.hunting), info.endGap, info.floor)
	E.speed += math.clamp(want - E.speed, -C.ACCEL * dt, C.ACCEL * dt)
	local to = E.nav:step(E.pos, feet, E.speed * dt)
	place(to, to - E.pos)
	EntityIndex.near("Demon", E.pos + Vector3.new(0, 5, 0), E.demon)
end

function STEP.Kill(t)
	local plr = E.victim
	local info = E.who[plr]
	local char = plr.Parent and plr.Character
	local held = char and char:FindFirstChild("HumanoidRootPart") == info.frozen
	if not held then
		if plr.Parent then
			remote:FireClient(plr, "end", E.id)
		end
	elseif not E.struck and t >= C.KILL.strike then
		E.struck = true
		local hum = char:FindFirstChildOfClass("Humanoid")
		if hum and hum.Health > 0 and not char:GetAttribute("KilledBy") then
			char:SetAttribute("KilledBy", "Demon") -- (through the game's own death: downed, revive, spectating)
			hum.Health = 0
			log("killed " .. plr.Name)
		end
	end
	if not held or t >= C.KILL.length then
		info.hunted = false
		release(plr, info)
		E.victim, E.target, E.speed = nil, nil, 0
		E.demon:SetAttribute("Victim", 0)
		E.demon:SetAttribute("Target", 0)
		enter("Chase") -- (for whoever is still running; nobody = it leaves on the next step)
	end
end

function STEP.Leaving(t)
	if E.demon:GetAttribute("Target") ~= 0 then
		E.demon:SetAttribute("Target", 0)
	end
	if t >= C.LEAVING then
		finish("it's gone")
	end
end

--// STARTING ONE -------------------------------------------------
local function start(plr, idx, force)
	local nav = CaveNav.new(idx)
	local hrp = alive(plr)
	local s = hrp and nav:locate(hrp.Position)
	if not s then
		return false
	end
	-- the Demon needs tunnel behind them: at the very start of the caves, wait until they're a little way in
	nav:cover(idx - 1)
	nav:cover(idx + 1)
	if s - nav.lo < C.BEHIND_MIN + 2 and not force then
		return false
	end
	lastId += 1
	E = { id = lastId, room = idx, nav = nav, who = {} }
	local n = 0
	for _, p in ipairs(Players:GetPlayers()) do
		local h = alive(p)
		local r = h and CaveNav.roomAt(h.Position)
		if r and math.abs(r - idx) <= C.TOGETHER then
			E.who[p] = {}
			n += 1
		end
	end
	done[idx], waiting[idx] = true, nil
	appearances += 1
	E.cough, E.settle = C.watcherTiming(appearances)
	enter("Warning")
	log(("room %d: the Watcher comes for %d player(s) (appearance %d: %.2f s to stop)"):format(idx, n, appearances, E.cough + C.DRONE + E.settle))
	tell("warning", E.t0, E.cough)
	return true
end

local function look()
	for _, plr in ipairs(Players:GetPlayers()) do
		local hrp = alive(plr)
		local idx = hrp and CaveNav.roomAt(hrp.Position)
		if idx then
			if C.isEncounterRoom(idx) and Biomes.isCave(idx) and not done[idx] then
				waiting[idx] = waiting[idx] or os.clock()
			end
			-- their turn now, or one they ran through while the last was still going on (so none is ever skipped)
			for due in pairs(waiting) do
				if not E and os.clock() >= restUntil and idx >= due and idx - due < C.EVERY and start(plr, idx) then
					done[due], waiting[due] = true, nil
					return
				end
			end
		end
	end
end

local lookAgain = 0
RunService.Heartbeat:Connect(function(dt)
	if E then
		local ok, err = pcall(STEP[E.state], os.clock() - E.clock, dt)
		if not ok then
			-- never leave anyone held, deafened or in the dark because of a mistake here
			warn("[Encounter] " .. tostring(err))
			finish("error")
		end
	end
	lookAgain -= dt
	if lookAgain <= 0 then
		lookAgain = 0.15
		if ReplicatedStorage:GetAttribute("GameRunning") then
			look()
		end
	end
end)

Players.PlayerRemoving:Connect(function(plr)
	if E and E.who[plr] and plr ~= E.victim then
		E.who[plr] = nil
	end
end)

-- a new run wipes the rooms: every encounter can happen again
rooms.ChildRemoved:Connect(function()
	if #rooms:GetChildren() == 0 then
		if E then
			finish("new run")
		end
		table.clear(done)
		table.clear(waiting)
		appearances = 0
	end
end)

--// TESTING (Studio only: never made in a live server) --------------
if RunService:IsStudio() then
	local dbg = Instance.new("BindableFunction")
	dbg.Name = "EncounterDebug"
	dbg.OnInvoke = function(what, plr)
		if what == "start" then
			local hrp = not E and alive(plr)
			local idx = hrp and CaveNav.roomAt(hrp.Position)
			return idx and start(plr, idx, true) or false
		elseif what == "stop" then
			if E then
				finish("stopped by a test")
			end
		elseif what == "state" then
			return E and E.state or "Idle", E and E.pos and E.nav:valid(E.pos), E and E.speed, E and E.pos
		end
		return true
	end
	dbg.Parent = game:GetService("ServerStorage")
end
