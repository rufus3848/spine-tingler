--[[
	AsperHunt: what Asper does once he's enraged. One of him, one quarry at a time, one grab at a time, all of it decided here.
	------------------------------------------------------------
	ModuleScript in ServerScriptService, run by AsperAI ten times a second. S.mode, and what comes after it:

	  Lurk      somewhere near the quarry and out of sight: along the floor, a wall or the roof    > Corner, Still, Follow or Close
	  Corner    half of him round an edge, until he's been seen or it's got dull                       > Lurk or Close
	  Still     on all fours in plain sight, not moving at all                                         > Lurk or Close
	  Follow    a few steps behind them, upright, silent. Turn round, or run out of tunnel...        > Reveal
	  Close     the last stretch, fast, on all fours (REVEAL_AT studs)                               > Reveal
	  Reveal    he shows himself and does not move: WINDOW seconds, always the same                  > away, or Lunge
	  Lunge     straight at them, no further than LUNGE seconds takes him: no blink, no teleport     > Kill, or away
	  Kill      held, lifted, dead (through the game's own death)                                    > Leave
	  Leave     up on the roof and off. REST: he only stalks. Then somebody else, if there is anybody > Lurk

	AWAY = more than ESCAPE studs from where he stands when the two seconds are up (or 2/3 of that with rock between).
	THE DEAD END. If he was following and they walked into a place with one way in, he stands in it and waits for them to turn round.
	A grab from there is the other one (DEAD_END).
	Whoever brings him back (their observers again: AsperStalk) is the quarry from that moment, unless he's in the middle of somebody.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local ServerScriptService = game:GetService("ServerScriptService")

local C = require(ReplicatedStorage:WaitForChild("AsperConfig"))
local DeepPath = require(ReplicatedStorage:WaitForChild("DeepPath"))
local Body = require(ServerScriptService:WaitForChild("AsperBody"))
local EntityIndex = require(ServerScriptService:WaitForChild("EntityIndex"))

local R = C.RAGE
local Hunt = {}
local hiddenFrom -- AsperAI's: a place nobody who can see him is looking at

local BUSY = { Reveal = true, Lunge = true, Kill = true }

local function enter(S, mode, seconds)
	S.mode, S.modeAt, S.modeUntil = mode, os.clock(), seconds and os.clock() + seconds or math.huge
end

local function eyes(hrp)
	return hrp.Position + Vector3.new(0, 1.5, 0)
end
local function him(S)
	return S.origin + S.body.at + Vector3.new(0, 3, 0)
end
-- how squarely `hrp` faces him (first person: a body looks where its eyes do), nil with rock in the way
local function facing(S, hrp)
	local d = him(S) - eyes(hrp)
	if Body.blocked(eyes(hrp), him(S)) then
		return nil
	end
	d = Vector3.new(d.X, 0, d.Z)
	return d.Magnitude < 0.5 and 1 or hrp.CFrame.LookVector:Dot(d.Unit)
end

local function fair(S, plr)
	local info = S.who[plr]
	return info and S.standing(plr) and not (info.revivedAt and os.clock() - info.revivedAt < R.REVIVED)
end

-- anybody but the last one, if there's anybody
local function choose(S)
	local list = {}
	for plr in S.who do
		if fair(S, plr) then
			table.insert(list, plr)
		end
	end
	if #list > 1 then
		local i = table.find(list, S.last)
		if i then
			table.remove(list, i)
		end
	end
	S.target = list[S.rng:NextInteger(1, math.max(1, #list))]
	S.targetUntil = os.clock() + S.rng:NextNumber(70, 130)
	return S.target
end

local SURFACES = { "Floor", "Floor", "WallL", "WallR", "Ceil", "Ceil" }
local GAIT = { Floor = "Crawl", WallL = "Climb", WallR = "Climb", Ceil = "Ceiling" }

-- off to somewhere between near and far studs from the quarry; out of their sight if there's such a place
local function lurk(S, near, far)
	local hrp = S.target and S.standing(S.target)
	if not hrp then
		return
	end
	local rel = hrp.Position - S.origin
	local good, any = {}, {}
	for _, s in DeepPath.samples(S.layout, rel, far) do
		if (s.pos - rel).Magnitude > near then
			table.insert(any, s)
			if Body.blocked(eyes(hrp), S.origin + s.pos + Vector3.new(0, 3, 0)) then
				table.insert(good, s)
			end
		end
	end
	local list = #good > 0 and good or any
	local s = list[S.rng:NextInteger(1, math.max(1, #list))]
	local on = SURFACES[S.rng:NextInteger(1, #SURFACES)]
	if s then
		S.body:go(s.pos, GAIT[on], on)
	end
	enter(S, "Lurk", S.rng:NextNumber(7, 14))
end

local function leave(S, rest)
	S.last = S.target
	EntityIndex.discover(S.last, "Asper") -- (only now it's over: a note on screen would give him away)
	S.restUntil = os.clock() + S.between(rest)
	if S.victim then
		S.victim = nil
	end
	local rel = S.body.at
	local hrp = S.target and S.standing(S.target)
	local best, far = nil, 0
	for _, s in DeepPath.samples(S.layout, rel, 95) do
		local d = (s.pos - (hrp and hrp.Position - S.origin or rel)).Magnitude * S.rng:NextNumber(0.75, 1)
		if d > far then
			best, far = s, d
		end
	end
	if best then
		S.body:go(best.pos, "Ceiling", "Ceil")
	end
	enter(S, "Leave", 9)
	choose(S)
end

local function reveal(S, deadEnd)
	local hrp = S.standing(S.target)
	if not hrp then
		return
	end
	S.body.surface = "Floor"
	S.body:turnTo(hrp.Position)
	S.body:act("Reveal", true)
	S.deadEnd = deadEnd
	enter(S, "Reveal", R.WINDOW)
	S.log(("shows himself to %s%s"):format(S.target.Name, deadEnd and " (dead end)" or ""))
	for plr in S.who do
		S.event:FireClient(plr, "reveal", plr == S.target, him(S))
	end
end

-- held where they stand, him in front of them; dead at the hit; let go at the end whatever happens
local function kill(S, plr)
	local hrp, hum, char = S.standing(plr)
	if not hrp or S.victim then
		return
	end
	S.victim = plr
	local G = S.deadEnd and C.DEAD_END or C.GRAB
	local at = S.origin + S.body.at
	local flat = Vector3.new(at.X - hrp.Position.X, 0, at.Z - hrp.Position.Z)
	local toHim = flat.Magnitude > 0.2 and flat.Unit or hrp.CFrame.LookVector
	hrp.Anchored = true -- (the game's own way of holding somebody: EncounterAI does the same)
	local height = hrp.Position.Y - at.Y
	local feet = Vector3.new(hrp.Position.X, at.Y, hrp.Position.Z) + toHim * -G.from.Z
	local root = CFrame.lookAlong(feet, -toHim)
	S.body:put(feet - S.origin, -toHim)
	S.body:act(G.clip, true)
	hrp.CFrame = CFrame.lookAlong(hrp.Position, toHim)
	S.grab = { plr = plr, hrp = hrp, hum = hum, char = char, G = G, struck = false }
	enter(S, "Kill", G.length)
	S.log(("has %s (%s)"):format(plr.Name, G.clip))
	S.event:FireClient(plr, "kill", S.deadEnd and "DEAD_END" or "GRAB", root, workspace:GetServerTimeNow())
	-- (their body goes up to his face too, for anybody who has to watch)
	local to = root * CFrame.new(0, height + G.to.Y - G.from.Y, G.to.Z) * CFrame.Angles(0, math.pi, 0)
	task.delay(G.move[1], function()
		if S.grab and S.grab.hrp == hrp and hrp.Parent then
			TweenService:Create(hrp, TweenInfo.new(G.move[2] - G.move[1], Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), { CFrame = to }):Play()
		end
	end)
end

local function endKill(S)
	local g = S.grab
	S.grab, S.victim = nil, nil
	if g and g.hrp.Parent then
		g.hrp.Anchored = false
	end
end

--// THE MODES --------------------------------------------------------------------
local STEP = {}

-- what next, from the shadows
local function decide(S, hrp)
	local t, rng = os.clock(), S.rng
	local body = S.body
	local d = (S.origin + body.at - hrp.Position).Magnitude
	if t >= S.targetUntil then
		choose(S)
	end
	if d > 100 then
		-- lost touch: come up again somewhere they aren't looking
		local s = hiddenFrom(hrp.Position - S.origin, 36, 72)
		if s then
			body:put(s.pos)
		end
	end
	local r = rng:NextNumber()
	if t >= (S.restUntil or 0) then
		if r < 0.42 then
			S.followFrom = nil
			enter(S, "Follow", R.FOLLOW[2])
			return
		elseif r < 0.62 then
			enter(S, "Close", 12)
			return
		end
	end
	if r < 0.8 then
		-- an edge near them that he can lean out past
		local rel, best = hrp.Position - S.origin, nil
		for _, s in DeepPath.samples(S.layout, rel, 40) do
			local away = (s.pos - rel).Magnitude
			if s.arm and away > 12 and s.d < s.node.radius + 5 and Body.blocked(eyes(hrp), S.origin + s.pos + Vector3.new(0, 3, 0)) and (not best or rng:NextNumber() < 0.4) then
				best = s
			end
		end
		if best and body:go(best.pos, "Crawl", "Floor") then
			enter(S, "Corner", 22)
			return
		end
	end
	if r < 0.93 and d < 60 then
		S.body.surface = "Floor"
		body:act("Still", true)
		enter(S, "Still", rng:NextNumber(6, 16))
		return
	end
	lurk(S, 18, 52)
end

function STEP.Lurk(S, dt, hrp)
	if S.body:step(dt) or os.clock() > S.modeUntil then
		decide(S, hrp)
	end
end

function STEP.Corner(S, dt, hrp)
	if S.body:step(dt) and S.body.clip ~= "Corner" then
		S.body:turnTo(hrp.Position)
		S.body:act("Corner", true)
	end
	local f = S.body.clip == "Corner" and facing(S, hrp)
	if f and f > 0.8 then -- seen, for a fraction of a second
		S.seenFor = (S.seenFor or 0) + dt
	end
	if (S.seenFor or 0) > 0.35 or os.clock() > S.modeUntil then
		S.seenFor = nil
		lurk(S, 22, 55)
	end
end

function STEP.Still(S, dt, hrp)
	S.body:step(dt)
	local d = (him(S) - hrp.Position).Magnitude
	if d < 11 and os.clock() >= (S.restUntil or 0) then
		reveal(S) -- (you walked up to it)
	elseif os.clock() > S.modeUntil then
		lurk(S, 20, 52)
	end
end

function STEP.Follow(S, dt, hrp)
	local body, t = S.body, os.clock()
	local rel = hrp.Position - S.origin
	if t >= (S.pathAt or 0) then
		S.pathAt = t + 0.4
		body:go(Vector3.new(rel.X, rel.Y, rel.Z), "Follow", "Floor")
	end
	local left = body:left()
	local here = DeepPath.locate(S.layout, rel)
	local trapped = here and here.node.exits == 1 and here.node.poi ~= "Root" and (not here.arm or here.arm.blocked or here.d < here.node.radius + 6)
	local mouth = trapped and here.node.radius + 5 or 0
	local keep = math.max(R.FOLLOW[1], mouth)
	if left > keep + 1 then
		-- their pace, and a bit: catching up out of sight, then just behind
		local v = Vector3.new(hrp.AssemblyLinearVelocity.X, 0, hrp.AssemblyLinearVelocity.Z).Magnitude
		body:step(dt, math.clamp(v + (left - keep) * 0.8, 3, 33))
	else
		body:turnTo(hrp.Position)
		body:step(0)
		body:play("Follow")
		S.followFrom = S.followFrom or t
	end
	local f = facing(S, hrp)
	if f and f > R.SPOT and left < 24 then
		reveal(S, trapped) -- they turned round
	elseif t > S.modeUntil or left > 95 then
		S.last = nil
		lurk(S, 24, 55)
	end
end

function STEP.Close(S, dt, hrp)
	local t = os.clock()
	if t >= (S.pathAt or 0) then
		S.pathAt = t + 0.35
		S.body:go(hrp.Position - S.origin, "CrawlFast", "Floor")
	end
	S.body:step(dt)
	local d = S.body:left()
	if d < R.REVEAL_AT and not Body.blocked(eyes(hrp), him(S)) then
		reveal(S)
	elseif t > S.modeUntil then
		lurk(S, 24, 55)
	end
end

local function away(S, hrp)
	local d = (S.origin + S.body.at - hrp.Position).Magnitude
	return d >= R.ESCAPE or (d >= R.ESCAPE * 2 / 3 and Body.blocked(eyes(hrp), him(S))), d
end

function STEP.Reveal(S, dt, hrp)
	S.body:step(0) -- (rooted to the spot. The two seconds are theirs)
	S.body:turnTo(hrp.Position)
	if os.clock() >= S.modeUntil then
		local gone, d = away(S, hrp)
		if gone then
			S.log(("%s got away (%.0f studs)"):format(S.target.Name, d))
			leave(S, R.REST)
		else
			S.body:play("Lunge", true)
			enter(S, "Lunge", R.LUNGE)
		end
	end
end

function STEP.Lunge(S, dt, hrp)
	local d = (S.origin + S.body.at - hrp.Position) * Vector3.new(1, 0, 1)
	if d.Magnitude > R.GRAB then
		if S.body:go(hrp.Position - S.origin, "Lunge", "Floor") then
			S.body.clipAt = math.max(S.body.clipAt, workspace:GetServerTimeNow() - 0.4) -- (held at full stretch however long it takes)
			S.body:step(dt, C.SPEED.Lunge)
		end
		d = (S.origin + S.body.at - hrp.Position) * Vector3.new(1, 0, 1)
	end
	if d.Magnitude <= R.GRAB and not Body.blocked(eyes(hrp), him(S)) then
		kill(S, S.target)
	elseif os.clock() >= S.modeUntil then
		S.log(S.target.Name .. " was quicker")
		leave(S, R.REST)
	end
end

function STEP.Kill(S)
	local g = S.grab
	local held = g and g.plr.Parent and g.plr.Character == g.char and g.hrp.Parent
	if held and not g.struck and os.clock() - S.modeAt >= g.G.hit then
		g.struck = true
		if g.hum.Health > 0 and not g.char:GetAttribute("KilledBy") then
			g.char:SetAttribute("KilledBy", "Asper") -- (health 0 = downed: SpinetinglerRevive takes it from here)
			g.hum.Health = 0
			S.kills += 1
			S.log("killed " .. g.plr.Name)
		end
	end
	if not held or os.clock() >= S.modeUntil then
		endKill(S)
		leave(S, R.KILL_REST)
	end
end

function STEP.Leave(S, dt)
	if S.body:step(dt) or os.clock() > S.modeUntil then
		enter(S, "Lurk", 0)
	end
end

--// FOR AsperAI ----------------------------------------------------------------------
function Hunt.start(S, hidden)
	hiddenFrom = hidden
	S.restUntil = os.clock() + R.GRACE
	S.targetUntil = 0
	local plr = choose(S)
	local hrp = plr and S.standing(plr)
	local s = hrp and hidden(hrp.Position - S.origin, 40, 80)
	if s then
		S.body:put(s.pos)
	end
	enter(S, "Lurk", 2)
end

function Hunt.step(S, dt)
	if S.mode == "Kill" then
		STEP.Kill(S, dt) -- (whatever has become of anybody: it ends, and lets go)
		return
	end
	local hrp = S.target and fair(S, S.target) and S.standing(S.target)
	if not hrp then
		if S.mode ~= "Leave" and S.target then
			S.last = S.target
		end
		local plr = choose(S)
		if plr then
			enter(S, "Lurk", 1)
		else
			S.body:step(dt) -- (nobody on their feet)
		end
		return
	end
	STEP[S.mode](S, dt, hrp)
end

-- somebody's observers have brought him back: they're the one now
function Hunt.provoke(S, plr)
	if not BUSY[S.mode] and fair(S, plr) then
		S.target, S.targetUntil, S.restUntil = plr, os.clock() + 90, os.clock() + 4
		S.log("turns to " .. plr.Name)
		lurk(S, 20, 50)
	end
end

function Hunt.stop(S)
	if S.grab then
		endKill(S)
	end
end

-- testing: "mode" <name>, "reveal" [dead end?], "near" (puts him 14 studs behind you)
function Hunt.debug(S, plr, what, arg)
	local hrp = S.rage and S.standing(plr)
	if not hrp then
		return false
	end
	S.target, S.targetUntil, S.restUntil = plr, os.clock() + 200, 0
	if what == "mode" then
		enter(S, arg, 40)
	elseif what == "reveal" then
		reveal(S, arg)
	elseif what == "surface" then
		S.restUntil = os.clock() + 60
		lurk(S, 10, 60)
		S.body.surface = "Floor"
		for _, s in DeepPath.samples(S.layout, hrp.Position - S.origin, 60) do
			if (s.pos - S.body.at).Magnitude > 40 then
				S.body:go(s.pos, GAIT[arg], arg)
				break
			end
		end
	elseif what == "near" then
		local rel = hrp.Position - S.origin
		local best, bd = nil, math.huge
		for _, s in DeepPath.samples(S.layout, rel, 26) do
			local d = math.abs((s.pos - rel).Magnitude - 14) + (hrp.CFrame.LookVector:Dot(s.pos - rel) > 0 and 20 or 0)
			if d < bd then
				best, bd = s, d
			end
		end
		S.body:put(best and best.pos or rel)
	else
		return false
	end
	return true
end

return Hunt
