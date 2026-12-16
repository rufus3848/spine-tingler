--[[
	SPINETINGLER - The Host (puzzle encounter)
	------------------------------------------------------------
	SETUP: Script in ServerScriptService. Needs ReplicatedStorage > HostModel, ServerScriptService >
	HostPuzzles, and StarterPlayerScripts > HostClient + HostPuzzleUI. BruteAI reads what this sets.

	Now and then (HOST_CHANCE of the rooms that suit it, never two encounters close together) a
	normal catacomb room is built with the Host already waiting in it: an absurdly tall figure in a
	rotten tailcoat and top hat, standing in front of the way out. The doorway behind it is sealed
	by something you can't see, and the planks can't be chopped while it's there.

	When the first player walks in, it bows, tips its hat and sets everyone in the room a puzzle
	(a riddle, a bit of logic, a sequence, or a checkmate-in-one), with a time limit. Everyone in
	the room sees the same puzzle and can see what everyone else is pointing at. ONE player in
	the room is picked at random to answer (only they can LOCK IN); if RIGGED_ANSWERER is in the
	room it's always them. A new answerer is picked each round, or if the answerer leaves / goes down.
	  RIGHT: it sulks, stamps, gives a slow sarcastic clap, tips its hat and vanishes. The door opens.
	  WRONG: it does a delighted little dance, vanishes, and appears right behind a RANDOM player
	         in the room (not necessarily the answerer), rears up over them and eats them, then spits them out DOWN (a teammate can revive them
	         as usual; the last one standing dies). Then it's
	         back at the door, laughing, and the game goes on (that answer struck off) for whoever
	         is left.
	  TIME UP: it eats somebody at random, and the game goes on with a fresh clock.
	Only one person is ever eaten per mistake. Only one encounter runs at a time.

	THE BRUTE: while an encounter is running, the Brute can't come out in, walk into, or hurt
	anyone in that room, and players in it are invisible to it (each one has the attribute
	InPuzzle = true, and ServerStorage has HostPuzzleRoom = <room number>). If it was chasing
	them in, it sinks away and comes back out after the encounter with its chase as it was.

	FAILSAFES: answers are only ever checked here (the client never has them); every step has a
	time limit and anything that goes wrong (an error, a stuck step, everyone leaving for too long)
	ends with the Host leaving and the door opening, so nobody is ever stuck. Anyone who slips past
	the Host before the puzzle is solved is put back in front of it.

	Remotes (made here, in ReplicatedStorage):
	  HostEvent  (server -> client) "State" snapshot / "Close" / "Select" / "Eaten" / "Fx"
	  HostAction (client -> server) "Select" (pointing at an answer) / "Submit" (locking it in)
	Testing: ServerStorage > HostForceNext (BindableFunction): the next room that suits it gets
	the Host for certain.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")
local RunService = game:GetService("RunService")

local Biomes = require(ReplicatedStorage:WaitForChild("Biomes"))
local HostModel = require(ReplicatedStorage:WaitForChild("HostModel"))
local Puzzles = require(ServerScriptService:WaitForChild("HostPuzzles"))
local EntityIndex = require(ServerScriptService:WaitForChild("EntityIndex"))
local T = HostModel.TIMING

--// CONFIG ------------------------------------------------------
local HOST_CHANCE = 0.12 -- chance (0-1) that a room which suits it gets the Host
local FIRST_ROOM = 8 -- never before this room
local MIN_GAP = 6 -- at least this many rooms between two encounters (so never in consecutive rooms)
local PUZZLE_SHARES = { riddle = 6, chess = 4 } -- how often each kind of puzzle comes up
local QUESTION_TIME = 150 -- seconds to answer (only counts down while someone is in the room)
local AFTER_MEAL_TIME = 45 -- after someone is eaten there's always at least this long left
local HURRY_AT = 25 -- seconds left when it starts tapping its foot (and the clock ticks)
local MAX_ENCOUNTER = 600 -- seconds: it gets bored and leaves (nobody can be stuck forever)
local EMPTY_GIVE_UP = 180 -- seconds with nobody in the room after it started: it leaves
local SUBMIT_COOLDOWN = 1.5 -- seconds between lock-ins from one player
local STEP_TIMEOUT = 20 -- seconds any one step may take before the failsafe steps in
local RIGGED_ANSWERER = "Will_plays1942" -- if this player (username) is in the room, they're always the one asked

local STAND_BACK = 5.5 -- studs in front of the doorway it stands
local CELL_HALF = 45 -- half a room's size (TombGenerator CELL / 2)
local INNER = 41 -- room centre to the inside face of its walls (CELL / 2 - WALL_T)
local DOOR_W, DOOR_H = 12, 14 -- the doorway (TombGenerator DW, DH)

local SOUNDS = {
	music = { "rbxassetid://139053896078359", 0.32, true, 0.92 }, -- eerie music box while it waits for an answer
	tick = { "rbxassetid://4940109913", 0.5, true, 1 }, -- the clock, when time is short
	laugh = { "rbxassetid://120621363602907", 1.1, false, 0.85 }, -- its laugh
	buzzer = { "rbxassetid://94135799095134", 0.9, false, 0.8 }, -- WRONG
	whoosh = { "rbxassetid://9120718279", 1.3, false, 1.1 }, -- vanishing / appearing
	bite = { "rbxassetid://9125467298", 1.8, false, 0.7 }, -- the bite
	bite2 = { "rbxassetid://9125466463", 1.6, false, 0.6 },
	gulp = { "rbxassetid://9113859745", 1.6, false, 0.75 }, -- the swallow
	sulk = { "rbxassetid://120621363602907", 0.9, false, 0.45 }, -- a sour, slowed-down grumble of a laugh
}

local LINES = {
	intro = {
		"Ah-ah-ah. Not so fast.",
		"Contestants! How DELIGHTFUL.",
		"Nobody leaves until we play a little game.",
		"Welcome, welcome! Do mind the door.",
	},
	chess = { "Do you play? Ha. You will now.", "One move. Make it a good one." },
	riddle = { "Answer me this...", "A little riddle, for the road.", "Think carefully. I'm hungry." },
	wrong = { "Wrooong!", "Oh, that's a SHAME.", "Dinner is served!", "Ooh. So close. Not really." },
	back = { "Delicious. Next contestant?", "Where were we?", "Anyone else feeling clever?", "Mmm. Again?" },
	timeout = { "Tick tock. Too slow!", "Time's UP!" },
	right = { "...Fine. FINE.", "Ugh. Clever little things.", "You may pass. I'm not happy about it.", "Hmph. Lucky guess." },
	bored = { "You BORE me.", "I've lost my appetite. Go." },
	hurry = { "Hurry up...", "I'm getting peckish." },
}
--// END CONFIG --------------------------------------------------

local function remote(name)
	local r = ReplicatedStorage:FindFirstChild(name)
	if r then
		r:Destroy()
	end
	r = Instance.new("RemoteEvent")
	r.Name = name
	r.Parent = ReplicatedStorage
	return r
end
local eventRemote = remote("HostEvent")
local actionRemote = remote("HostAction")

local rng = Random.new()
local rooms = workspace:WaitForChild("TombRooms")
local encounters = {} -- [room number] = encounter
local lastHostRoom = -math.huge
local forceNext = false
local nextId = 0

local function dprint(...)
	print("[Host]", ...)
end
local function now()
	return workspace:GetServerTimeNow()
end
local function flat(v)
	return Vector3.new(v.X, 0, v.Z)
end
local function line(kind)
	local list = LINES[kind]
	return list[rng:NextInteger(1, #list)]
end

-- alive, on their feet and playing
local function standing(plr)
	local char = plr.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if hum and hrp and hum.Health > 0 and not char:GetAttribute("Downed") and not char:GetAttribute("AllowDeath") and not plr:GetAttribute("Spectating") then
		return char, hum, hrp
	end
	return nil
end
-- alive at all (on their feet or down)
local function living(plr)
	local char = plr.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	return hum and hrp and not char:GetAttribute("AllowDeath") and not plr:GetAttribute("Spectating") and (hum.Health > 0 or char:GetAttribute("Downed")) and true or false
end
local function inRoom(plr, E)
	if plr:GetAttribute("TombRoom") ~= E.idx then
		return false
	end
	local hrp = plr.Character and plr.Character:FindFirstChild("HumanoidRootPart")
	if not hrp then
		return false
	end
	local off = hrp.Position - E.center
	return math.abs(off.X) <= CELL_HALF and math.abs(off.Z) <= CELL_HALF and off.Y > -10 and off.Y < 34
end

--// SOUND, SPEECH, EFFECTS --------------------------------------------------
local function makeSounds(E)
	local skull = E.model:FindFirstChild("Skull")
	E.sounds = {}
	for key, s in pairs(SOUNDS) do
		local snd = Instance.new("Sound")
		snd.Name = "Host_" .. key
		snd.SoundId = s[1]
		snd.Volume = s[2]
		snd.Looped = s[3]
		snd.PlaybackSpeed = s[4]
		snd.RollOffMode = Enum.RollOffMode.InverseTapered
		snd.RollOffMinDistance = 10
		snd.RollOffMaxDistance = key == "music" and 80 or 120
		snd.Parent = skull
		E.sounds[key] = snd
	end
end
local function play(E, key)
	local s = E.sounds and E.sounds[key]
	if s then
		s.TimePosition = 0
		s:Play()
	end
end
local function stop(E, key)
	local s = E.sounds and E.sounds[key]
	if s and s.IsPlaying then
		s:Stop()
	end
end

local function say(E, text)
	E.line = text
	E.model:SetAttribute("Speech", text)
	E.model:SetAttribute("SpeechT", now())
end

local function setAnim(E, anim)
	E.model:SetAttribute("Anim", anim)
	E.model:SetAttribute("AnimT0", now())
end

-- moves it (every client poses it from Base; the server copy is posed too, for anyone who joins)
local function setBase(E, cf)
	E.base = cf
	E.model:SetAttribute("Base", cf)
	HostModel.apply(E.model, cf, HostModel.animate("Idle", 0))
end

local function setHidden(E, hidden)
	E.model:SetAttribute("Hidden", hidden)
end

local function fx(kind, pos)
	eventRemote:FireAllClients("Fx", kind, pos)
end

--// THE STATE EVERYONE IN THE ROOM SEES -----------------------------------
local function snapshot(E)
	local sel = {}
	for plr, key in pairs(E.selections) do
		if plr.Parent and E.members[plr] then
			sel[tostring(plr.UserId)] = { name = plr.DisplayName, key = key }
		end
	end
	local wrong = {}
	for key, who in pairs(E.wrong) do
		wrong[key] = who
	end
	return {
		id = E.id,
		room = E.idx,
		phase = E.phase,
		puzzle = E.puzzle and E.puzzle.public,
		wrong = wrong,
		selections = sel,
		deadline = E.running and (now() + E.remaining) or nil,
		remaining = E.remaining,
		line = E.line,
		note = E.note,
		solvedBy = E.solvedBy,
		solvedAnswer = E.solvedAnswer,
		victim = E.victimName,
		members = E.memberCount,
		answerer = E.answerer and E.answerer.DisplayName or nil,
		answererId = E.answerer and tostring(E.answerer.UserId) or nil,
	}
end

local function broadcast(E)
	if E.closed then
		return
	end
	local snap = snapshot(E)
	for plr in pairs(E.members) do
		if plr.Parent then
			eventRemote:FireClient(plr, "State", snap)
		end
	end
end

local function setPhase(E, phase, note)
	E.phase = phase
	E.phaseAt = os.clock()
	E.note = note
	E.model:SetAttribute("Phase", phase)
	broadcast(E)
end

--// THE BRUTE AND THE ROOM ------------------------------------------------
local function refreshActiveRoom()
	local active
	for idx, E in pairs(encounters) do
		if E.active and not E.closed then
			active = idx
		end
	end
	if ServerStorage:GetAttribute("HostPuzzleRoom") ~= active then
		ServerStorage:SetAttribute("HostPuzzleRoom", active)
	end
end

local function setMember(E, plr, on)
	if on then
		if not E.members[plr] then
			E.members[plr] = true
			plr:SetAttribute("InPuzzle", true)
			EntityIndex.discover(plr, "Host") -- (the Entity Index: it made you play)
			eventRemote:FireClient(plr, "State", snapshot(E))
		end
	elseif E.members[plr] then
		E.members[plr] = nil
		E.selections[plr] = nil
		if plr.Parent then
			plr:SetAttribute("InPuzzle", nil)
			eventRemote:FireClient(plr, "Close", E.id)
		end
	end
end

-- everyone living in the room takes part; anyone who leaves (or dies) stops
local function updateMembers(E)
	local changed = false
	local count, standingCount = 0, 0
	for _, plr in ipairs(Players:GetPlayers()) do
		local want = E.active and not E.closed and living(plr) and inRoom(plr, E)
		if want ~= (E.members[plr] == true) then
			setMember(E, plr, want)
			changed = true
		end
		if want then
			count += 1
			if standing(plr) then
				standingCount += 1
			end
		end
	end
	for plr in pairs(E.members) do
		if not plr.Parent then
			E.members[plr] = nil
			E.selections[plr] = nil
			changed = true
		end
	end
	E.memberCount = count
	E.standingCount = standingCount
	return changed
end

local function setPlanksEnabled(E, on)
	local planks = E.room:FindFirstChild("Planks")
	local hitbox = planks and planks:FindFirstChild("PlankHitbox")
	local prompt = hitbox and hitbox:FindFirstChildOfClass("ProximityPrompt")
	if prompt then
		prompt.Enabled = on
	end
end

--// THE END OF AN ENCOUNTER -----------------------------------------------
-- The Host leaves (it was solved, it gave up, or something went wrong): the door opens and
-- everything it changed is put back.
local function close(E, why)
	if E.closed then
		return
	end
	E.closed = true
	E.active = false
	E.running = false
	dprint(("Room_%d: encounter over (%s)"):format(E.idx, why))
	for plr in pairs(E.members) do
		if plr.Parent then
			plr:SetAttribute("InPuzzle", nil)
			eventRemote:FireClient(plr, "Close", E.id)
		end
	end
	table.clear(E.members)
	if E.barrier then
		E.barrier:Destroy()
		E.barrier = nil
	end
	if E.room.Parent then
		setPlanksEnabled(E, true)
	end
	if E.model and E.model.Parent then
		for _, s in pairs(E.sounds or {}) do
			s:Stop()
		end
		local m = E.model
		task.delay(0.1, function()
			m:Destroy()
		end)
	end
	E.room:SetAttribute("HostEncounter", "Done")
	refreshActiveRoom()
end

-- it vanishes in a puff of smoke, and the encounter is over
local function leave(E, why)
	if E.closed then
		return
	end
	if E.base then
		fx("poof", E.base.Position + Vector3.new(0, 8, 0))
	end
	play(E, "whoosh")
	setHidden(E, true)
	task.wait(0.25)
	close(E, why)
end

--// SEQUENCES -------------------------------------------------------------
-- Every sequence runs protected: if anything in it errors, the Host goes back to its door and the
-- game carries on, and after repeated trouble it just leaves (the door opens).
local backToDoor
local function run(E, name, fn)
	E.seq = (E.seq or 0) + 1
	local token = E.seq
	task.spawn(function()
		local ok, err = pcall(fn, token)
		if not ok and not E.closed then
			warn(("[Host] %s failed in Room_%d: %s"):format(name, E.idx, tostring(err)))
			E.errors = (E.errors or 0) + 1
			if E.errors >= 3 or not E.puzzle then
				pcall(leave, E, "too many errors")
				close(E, "too many errors")
			else
				pcall(backToDoor, E)
			end
		end
	end)
end

-- THE ANSWERER: one player in the room who has to give the answer
local function answererOk(E, plr)
	return plr ~= nil and plr.Parent ~= nil and E.members[plr] == true and standing(plr) ~= nil and inRoom(plr, E)
end
local function isRigged(plr)
	return string.lower(plr.Name) == string.lower(RIGGED_ANSWERER)
end
local function chooseAnswerer(E)
	local list = {}
	for plr in pairs(E.members) do
		if answererOk(E, plr) then
			if isRigged(plr) then
				E.answerer = plr
				return plr
			end
			table.insert(list, plr)
		end
	end
	E.answerer = #list > 0 and list[rng:NextInteger(1, #list)] or nil
	if E.answerer then
		dprint(("Room_%d: %s has to answer"):format(E.idx, E.answerer.Name))
	end
	return E.answerer
end
-- the answerer left / went down, or the rigged player is here and isn't the answerer yet
local function needsNewAnswerer(E)
	if not answererOk(E, E.answerer) then
		return true
	end
	if isRigged(E.answerer) then
		return false
	end
	for plr in pairs(E.members) do
		if isRigged(plr) and answererOk(E, plr) then
			return true
		end
	end
	return false
end

local function startAsking(E)
	E.running = true
	chooseAnswerer(E)
	setAnim(E, "Asking")
	setHidden(E, false)
	if not E.sounds.music.IsPlaying then
		E.sounds.music:Play()
	end
	E.victimName = nil
	setPhase(E, "Asking")
end

-- (recovery) straight back to the door, the puzzle as it was
backToDoor = function(E)
	if E.closed then
		return
	end
	E.seq = (E.seq or 0) + 1 -- (whatever was running is abandoned)
	setBase(E, E.doorCF)
	E.model:SetAttribute("LookAt", nil)
	E.remaining = math.max(E.remaining or 0, AFTER_MEAL_TIME)
	startAsking(E)
end

local function activate(E)
	E.active = true
	E.activeAt = os.clock()
	E.emptyFor = 0
	refreshActiveRoom()
	setPlanksEnabled(E, false)
	E.puzzle = Puzzles.generate(rng, PUZZLE_SHARES)
	E.remaining = QUESTION_TIME
	dprint(("Room_%d: the game begins (%s %s)"):format(E.idx, E.puzzle.type, E.puzzle.id))
	updateMembers(E)
	run(E, "intro", function(token)
		setAnim(E, "Intro")
		say(E, line("intro"))
		play(E, "laugh")
		setPhase(E, "Intro")
		task.wait(T.intro * 0.55)
		if token ~= E.seq or E.closed then
			return
		end
		say(E, line(E.puzzle.type == "chess" and "chess" or "riddle"))
		task.wait(T.intro * 0.45)
		if token ~= E.seq or E.closed then
			return
		end
		startAsking(E)
	end)
end

-- right answer
local function solved(E, plr, key)
	E.running = false
	E.ending = true
	E.solvedBy = plr.DisplayName
	E.solvedAnswer = Puzzles.describe(E.puzzle, key)
	dprint(("Room_%d: %s got it right (%s)"):format(E.idx, plr.Name, E.solvedAnswer))
	run(E, "solved", function(token)
		stop(E, "music")
		stop(E, "tick")
		setAnim(E, "Sulk")
		say(E, line("right"))
		play(E, "sulk")
		setPhase(E, "Solved")
		task.wait(T.sulk)
		if token ~= E.seq then
			return
		end
		leave(E, "solved")
	end)
end

-- where to appear behind `hrp` (falls back to its sides, then in front, if a wall is in the way)
local function spotBehind(E, char, hrp)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignore = { E.model }
	for _, p in ipairs(Players:GetPlayers()) do
		if p.Character then
			table.insert(ignore, p.Character)
		end
	end
	params.FilterDescendantsInstances = ignore
	params.RespectCanCollide = true
	local look = flat(hrp.CFrame.LookVector)
	look = look.Magnitude > 0.1 and look.Unit or Vector3.zAxis
	local feet = hrp.Position - Vector3.new(0, 3, 0)
	local floorHit = workspace:Raycast(hrp.Position, Vector3.new(0, -12, 0), params)
	local floorY = floorHit and floorHit.Position.Y or feet.Y
	for _, deg in ipairs({ 180, 150, 210, 120, 240, 90, 270, 0 }) do
		local dir = (CFrame.fromAxisAngle(Vector3.yAxis, math.rad(deg)) * look)
		local from = Vector3.new(hrp.Position.X, floorY + 2, hrp.Position.Z)
		if not workspace:Raycast(from, dir * (HostModel.EAT_DISTANCE + 1.5), params) then
			local at = from + dir * HostModel.EAT_DISTANCE
			local f = workspace:Raycast(at + Vector3.new(0, 2, 0), Vector3.new(0, -8, 0), params)
			if f then
				local stand = f.Position
				return CFrame.lookAt(stand, stand - Vector3.new(dir.X, 0, dir.Z))
			end
		end
	end
	local stand = Vector3.new(hrp.Position.X, floorY, hrp.Position.Z) - look * HostModel.EAT_DISTANCE
	return CFrame.lookAt(stand, stand + look)
end

-- swallowed whole: the body vanishes for a moment (spitOut brings it back). Returns what it hid.
local function swallow(plr, char)
	char:SetAttribute("KilledBy", "Host")
	local hidden = {}
	for _, d in ipairs(char:GetDescendants()) do
		if d:IsA("BasePart") or d:IsA("Decal") then
			hidden[d] = d.Transparency
			d.Transparency = 1
		elseif d:IsA("ParticleEmitter") or d:IsA("Light") or d:IsA("BillboardGui") then
			if d.Enabled then
				hidden[d] = true
				d.Enabled = false
			end
		end
	end
	for _, tool in ipairs(char:GetChildren()) do
		if tool:IsA("Tool") then
			tool.Parent = plr:FindFirstChildOfClass("Backpack")
		end
	end
	return hidden
end
-- the bite puts them DOWN, not dead: SpinetinglerRevive takes it from Health 0 (a teammate can
-- revive them; if nobody else is standing they die there, as with any other monster)
local function kill(plr, char)
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not hum or char:GetAttribute("AllowDeath") then
		return
	end
	char:SetAttribute("KilledBy", "Host")
	hum.Health = 0
end
-- ...and spat back out on the floor, in view again, free to crawl
local function spitOut(char, hrp, hidden, awayFrom)
	if not char.Parent then
		return
	end
	for d, v in pairs(hidden) do
		if d.Parent then
			if v == true then
				d.Enabled = true
			else
				d.Transparency = v
			end
		end
	end
	char:SetAttribute("HostEaten", nil) -- (back on their feet later, they can be eaten again)
	if hrp.Parent then
		hrp.Anchored = false
		local away = Vector3.new(hrp.Position.X - awayFrom.X, 0, hrp.Position.Z - awayFrom.Z)
		away = away.Magnitude > 0.1 and away.Unit or Vector3.zero
		hrp.AssemblyLinearVelocity = away * 18 + Vector3.new(0, 12, 0)
	end
end

-- spits a few bones out after the meal
local BONE = Color3.fromRGB(215, 205, 185)
local function spitBones(at, dir)
	for i = 1, 4 do
		local b = Instance.new("Part")
		b.Name = "SpatBone"
		b.Color = BONE
		b.Material = Enum.Material.Slate
		if i == 1 then
			b.Shape = Enum.PartType.Ball
			b.Size = Vector3.new(0.9, 0.9, 0.9)
		else
			b.Size = Vector3.new(0.25, 1.6, 0.25)
		end
		b.CFrame = CFrame.new(at) * CFrame.Angles(rng:NextNumber(0, 6), rng:NextNumber(0, 6), 0)
		b.CanCollide = true
		b.CanQuery = false
		b.CanTouch = false
		b.CollisionGroup = "BoneWall"
		b.Parent = workspace
		b.AssemblyLinearVelocity = dir * rng:NextNumber(14, 24) + Vector3.new(rng:NextNumber(-5, 5), rng:NextNumber(10, 18), rng:NextNumber(-5, 5))
		b.AssemblyAngularVelocity = Vector3.new(rng:NextNumber(-12, 12), rng:NextNumber(-12, 12), rng:NextNumber(-12, 12))
		Debris:AddItem(b, 8)
	end
end

-- living players in the room on their feet (who could be eaten)
local function edible(E)
	local list = {}
	for plr in pairs(E.members) do
		if standing(plr) and inRoom(plr, E) and not plr.Character:GetAttribute("HostEaten") then
			table.insert(list, plr)
		end
	end
	return list
end

-- A wrong answer (or time ran out: `submitter` nil). Exactly ONE player is eaten: someone at
-- random from everyone standing in the room.
local function punish(E, submitter, key)
	E.running = false
	if key then
		E.wrong[key] = "?"
	end
	run(E, "punish", function(token)
		local function live()
			return token == E.seq and not E.closed
		end
		-- 1. it can hardly contain itself
		stop(E, "tick")
		setAnim(E, "Gleeful")
		say(E, line(key and "wrong" or "timeout"))
		play(E, "buzzer")
		setPhase(E, "Punish", key and "wrong" or "timeout")
		task.wait(T.react)
		if not live() then
			return
		end

		-- 2. who's for dinner
		local list = edible(E)
		local victim = #list > 0 and list[rng:NextInteger(1, #list)] or nil
		if victim and key then
			E.wrong[key] = victim.DisplayName
		end
		if not victim then
			backToDoor(E) -- (nobody left on their feet to eat)
			return
		end
		local char, _, hrp = standing(victim)
		char:SetAttribute("HostEaten", true)
		E.victimName = victim.DisplayName
		broadcast(E)

		-- 3. gone from the door...
		stop(E, "music")
		fx("poof", E.base.Position + Vector3.new(0, 8, 0))
		play(E, "whoosh")
		setHidden(E, true)
		hrp.Anchored = true -- (frozen to the spot: it has you)
		task.wait(T.blink)
		if not live() then
			if hrp.Parent then
				hrp.Anchored = false
			end
			return
		end

		-- 4. ...and right behind you
		local at = spotBehind(E, char, hrp)
		setBase(E, at)
		E.model:SetAttribute("LookAt", hrp.Position + Vector3.new(0, 1.5, 0))
		setAnim(E, "Eat")
		setHidden(E, false)
		fx("appear", at.Position + Vector3.new(0, 6, 0))
		play(E, "whoosh")
		play(E, "laugh")
		eventRemote:FireClient(victim, "Eaten", E.model, at)
		EntityIndex.discover(victim, "Host")
		dprint(("Room_%d: eating %s"):format(E.idx, victim.Name))

		-- 5. the bite
		task.wait(T.chomp)
		play(E, "bite")
		local hidden = {}
		if char.Parent then
			hidden = swallow(victim, char)
		end
		task.wait(0.18)
		play(E, "bite2")
		if char.Parent then
			kill(victim, char)
		end
		-- spat out with the bones, whatever happens to the encounter in the meantime
		task.delay(math.max(0, T.gulp - T.chomp - 0.18) + 0.25, spitOut, char, hrp, hidden, at.Position)

		-- 6. chewing, the gulp, the bones
		task.wait(math.max(0, T.gulp - T.chomp - 0.18))
		play(E, "gulp")
		task.wait(0.25)
		local head = HostModel.headPosition(at, HostModel.animate("Eat", T.gulp + 0.25))
		spitBones(head + at.LookVector * 1.2, (at.LookVector + Vector3.new(0, 0.3, 0)).Unit)
		task.wait(math.max(0, T.eat - T.gulp - 0.25))
		if not live() then
			return
		end

		-- 7. back to the door, laughing
		fx("poof", at.Position + Vector3.new(0, 7, 0))
		play(E, "whoosh")
		setHidden(E, true)
		task.wait(T.blink)
		if not live() then
			return
		end
		setBase(E, E.doorCF)
		E.model:SetAttribute("LookAt", nil)
		setAnim(E, "Laugh")
		setHidden(E, false)
		fx("appear", E.doorCF.Position + Vector3.new(0, 8, 0))
		play(E, "laugh")
		say(E, line("back"))
		setPhase(E, "Return")
		task.wait(T.laugh)
		if not live() then
			return
		end
		-- 8. the game goes on for whoever is left
		E.remaining = key and math.max(E.remaining, AFTER_MEAL_TIME) or QUESTION_TIME
		startAsking(E)
	end)
end

--// SETTING UP A ROOM -----------------------------------------------------
local function roomNumber(room)
	return tonumber(string.match(room.Name, "^Room_(%d+)$"))
end

local function isCave(idx)
	return math.floor(idx / 50) % 2 == 1
end

-- does this room suit it? (an ordinary closed catacomb room, nothing else going on in it)
local function suits(room, idx)
	if idx < FIRST_ROOM or isCave(idx) or Biomes.isMaze(idx) or not Biomes.allows("Host", idx) then
		return false, "wrong part of the tomb"
	end
	local kind = room:GetAttribute("RoomType")
	if typeof(kind) ~= "string" or kind == "Narrow Passage" or kind == "Dirt Tunnel" or kind == "Stone Maze" or kind:find("Hall %-") then
		return false, "room type"
	end
	if room:GetAttribute("OpenExit") or typeof(room:GetAttribute("ExitPos")) ~= "Vector3" or typeof(room:GetAttribute("Center")) ~= "Vector3" then
		return false, "no proper doorway"
	end
	if not room:FindFirstChild("Planks") then
		return false, "no door"
	end
	-- other things happening here: a Fright on the ceiling, a cultist statue, a hunting cultist
	for _, d in ipairs(room:GetChildren()) do
		if CollectionService:HasTag(d, "Fright") then
			return false, "a Fright is here"
		end
	end
	local C = room:GetAttribute("Center")
	for _, c in ipairs(CollectionService:GetTagged("Cultist")) do
		if c:IsA("Model") and c.Parent then
			local off = c:GetPivot().Position - C
			if math.abs(off.X) <= CELL_HALF and math.abs(off.Z) <= CELL_HALF then
				return false, "a cultist statue is here"
			end
		end
	end
	if ServerStorage:GetAttribute("CultistActive") then
		return false, "a cultist is hunting"
	end
	return true
end

local function setup(room, idx)
	local C = room:GetAttribute("Center")
	local d = flat(room:GetAttribute("ExitPos") - C)
	if d.Magnitude < 1 then
		return false
	end
	d = d.Unit
	-- the floor in front of the doorway
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { room }
	local stand = C + d * (INNER - STAND_BACK)
	local hit = workspace:Raycast(stand + Vector3.new(0, 8, 0), Vector3.new(0, -20, 0), params)
	if not hit or hit.Normal.Y < 0.7 then
		return false
	end
	stand = hit.Position
	local doorCF = CFrame.lookAt(stand, stand - d)

	-- the doorway is sealed (nothing you can see: the Host is the door now)
	local barrier = Instance.new("Part")
	barrier.Name = "HostBarrier"
	barrier.Anchored = true
	barrier.CanCollide = true
	barrier.CanQuery = false
	barrier.CanTouch = false
	barrier.Transparency = 1
	local across = (math.abs(d.X) > 0.5) and Vector3.new(2, DOOR_H + 4, DOOR_W + 4) or Vector3.new(DOOR_W + 4, DOOR_H + 4, 2)
	barrier.Size = across
	barrier.CFrame = CFrame.new(C + d * (INNER - 1.6) + Vector3.new(0, stand.Y - C.Y + (DOOR_H + 4) / 2, 0))
	barrier.Parent = room

	local model = HostModel.build()
	model:SetAttribute("Anim", "Waiting")
	model:SetAttribute("AnimT0", now())
	model:SetAttribute("Hidden", false)
	model:SetAttribute("Room", idx)
	CollectionService:AddTag(model, "TheHost")

	nextId += 1
	local E = {
		id = nextId,
		idx = idx,
		room = room,
		center = C,
		doorDir = d,
		model = model,
		barrier = barrier,
		doorCF = doorCF,
		members = {},
		selections = {},
		wrong = {},
		lastSubmit = {},
		lastSelect = {},
		phase = "Waiting",
		phaseAt = os.clock(),
		memberCount = 0,
		standingCount = 0,
	}
	setBase(E, doorCF)
	model.Parent = room
	makeSounds(E)
	encounters[idx] = E
	room:SetAttribute("HostEncounter", "Waiting")
	room.Destroying:Connect(function()
		close(E, "room removed")
		encounters[idx] = nil
	end)
	dprint(("the Host is waiting in Room_%d (%s)"):format(idx, room:GetAttribute("RoomType")))
	return true
end

rooms.ChildAdded:Connect(function(room)
	local idx = roomNumber(room)
	if not idx then
		return
	end
	task.wait(0.6) -- (let the room, and anything else that lives in it, finish arriving)
	if not room.Parent or encounters[idx] then
		return
	end
	if idx - lastHostRoom < MIN_GAP then
		return
	end
	local ok = suits(room, idx)
	if not ok then
		return
	end
	if forceNext or rng:NextNumber() < HOST_CHANCE then
		if setup(room, idx) then
			forceNext = false
			lastHostRoom = idx
		end
	end
end)

-- a new game wipes the rooms: start again
rooms.ChildRemoved:Connect(function()
	if #rooms:GetChildren() == 0 then
		lastHostRoom = -math.huge
		for idx, E in pairs(encounters) do
			close(E, "new game")
			encounters[idx] = nil
		end
	end
end)

--// PLAYERS' INPUT (trust nothing) ----------------------------------------
actionRemote.OnServerEvent:Connect(function(plr, kind, id, key)
	if typeof(kind) ~= "string" or typeof(id) ~= "number" then
		return
	end
	local E
	for _, e in pairs(encounters) do
		if e.id == id then
			E = e
		end
	end
	if not E or E.closed or not E.active or not E.members[plr] or not E.puzzle then
		return
	end
	local t = os.clock()
	if kind == "Select" then
		if t - (E.lastSelect[plr] or 0) < 0.08 then
			return
		end
		E.lastSelect[plr] = t
		if key == nil or key == "" then
			E.selections[plr] = nil
		elseif Puzzles.validKey(E.puzzle, key) then
			E.selections[plr] = key
		else
			return
		end
		local snap = snapshot(E)
		for p in pairs(E.members) do
			eventRemote:FireClient(p, "Select", E.id, snap.selections)
		end
	elseif kind == "Submit" then
		if E.phase ~= "Asking" or not E.running or E.ending then
			return
		end
		if t - (E.lastSubmit[plr] or 0) < SUBMIT_COOLDOWN then
			return
		end
		E.lastSubmit[plr] = t
		if plr ~= E.answerer or not standing(plr) or not inRoom(plr, E) or not Puzzles.validKey(E.puzzle, key) or E.wrong[key] then
			return
		end
		E.selections = {}
		if Puzzles.check(E.puzzle, key) then
			solved(E, plr, key)
		else
			dprint(("Room_%d: %s answered %s (wrong)"):format(E.idx, plr.Name, Puzzles.describe(E.puzzle, key)))
			punish(E, plr, key)
		end
	end
end)

Players.PlayerRemoving:Connect(function(plr)
	for _, E in pairs(encounters) do
		E.members[plr] = nil
		E.selections[plr] = nil
		E.lastSubmit[plr] = nil
		E.lastSelect[plr] = nil
	end
end)

--// THE LOOP: starting, timing, minding the door, failsafes ---------------
local function anyOtherActive(E)
	for _, e in pairs(encounters) do
		if e ~= E and e.active and not e.closed then
			return true
		end
	end
	return false
end

local STEP = 0.2
local acc = 0
RunService.Heartbeat:Connect(function(dt)
	acc += dt
	if acc < STEP then
		return
	end
	local step = acc
	acc = 0
	for idx, E in pairs(encounters) do
		if E.closed then
			continue
		end
		if not E.room.Parent or not E.model.Parent then
			close(E, "room or Host gone")
			encounters[idx] = nil
			continue
		end

		if not E.active then
			-- waiting at the door: the game starts when someone walks in
			for _, plr in ipairs(Players:GetPlayers()) do
				if standing(plr) and inRoom(plr, E) and not anyOtherActive(E) then
					activate(E)
					break
				end
			end
			continue
		end

		local changed = updateMembers(E)
		local t = os.clock()

		-- keep a valid answerer (and switch to the rigged player if they're here)
		if E.phase == "Asking" and needsNewAnswerer(E) then
			local before = E.answerer
			chooseAnswerer(E)
			if E.answerer ~= before then
				changed = true
			end
		end

		-- the clock only runs while somebody is in the room to play
		if E.phase == "Asking" then
			local wasRunning = E.running
			E.running = E.standingCount > 0
			if E.running then
				E.remaining -= step
				local hurry = E.remaining <= HURRY_AT
				if hurry ~= (E.model:GetAttribute("Hurry") == true) then
					E.model:SetAttribute("Hurry", hurry)
					if hurry then
						play(E, "tick")
						say(E, line("hurry"))
						changed = true
					else
						stop(E, "tick")
					end
				end
				if E.remaining <= 0 then
					E.remaining = 0
					E.model:SetAttribute("Hurry", false)
					dprint(("Room_%d: time's up"):format(E.idx))
					punish(E, nil, nil)
					continue
				end
			end
			if wasRunning ~= E.running then
				changed = true
			end
		end
		if changed then
			broadcast(E)
		end

		-- nobody slips past before it's solved (the barrier stops honest players; this stops the rest)
		if not E.closed then
			for _, plr in ipairs(Players:GetPlayers()) do
				if plr:GetAttribute("TombRoom") == E.idx + 1 then
					local char, _, hrp = standing(plr)
					if char and hrp and not hrp.Anchored then
						local spot = E.doorCF.Position - E.doorDir * 7 + Vector3.new(0, 3.5, 0)
						char:PivotTo(CFrame.lookAt(spot, spot + E.doorDir))
						dprint(plr.Name .. " got past the Host without solving it: put back")
					end
				end
			end
		end

		-- failsafes
		if E.memberCount == 0 then
			E.emptyFor += step
		else
			E.emptyFor = 0
		end
		if E.ending then
			-- (already on its way out)
		elseif E.emptyFor > EMPTY_GIVE_UP then
			E.ending = true
			run(E, "leave", function()
				leave(E, "everyone left")
			end)
		elseif t - E.activeAt > MAX_ENCOUNTER and E.phase == "Asking" then
			E.ending = true
			run(E, "bored", function()
				E.running = false
				stop(E, "music")
				stop(E, "tick")
				setAnim(E, "Sulk")
				say(E, line("bored"))
				setPhase(E, "Solved", "bored")
				task.wait(T.sulk)
				leave(E, "bored")
			end)
		elseif E.phase ~= "Asking" and t - E.phaseAt > STEP_TIMEOUT then
			warn(("[Host] Room_%d stuck in %s: back to the door"):format(E.idx, E.phase))
			E.errors = (E.errors or 0) + 1
			if E.errors >= 3 or E.phase == "Solved" then
				close(E, "stuck")
			else
				backToDoor(E)
			end
		end
	end

	-- anyone the Host is stood in front of has met it (the Entity Index)
	for _, E in pairs(encounters) do
		if not E.closed and E.base and not E.model:GetAttribute("Hidden") then
			EntityIndex.near("Host", E.base.Position + Vector3.new(0, 12, 0), E.model)
		end
	end
end)

-- anyone already marked as in a puzzle (e.g. after a script reload) is cleared
for _, plr in ipairs(Players:GetPlayers()) do
	plr:SetAttribute("InPuzzle", nil)
end
ServerStorage:SetAttribute("HostPuzzleRoom", nil)

-- TESTING (server only): HostForceNext:Invoke() - the next room that suits it gets the Host for
-- certain. HostForceNext:Invoke(n) - put it in Room_n right now (any room with a planked door,
-- even before room 8). Returns true, or false and why not.
local force = ServerStorage:FindFirstChild("HostForceNext") or Instance.new("BindableFunction")
force.Name = "HostForceNext"
force.OnInvoke = function(idx)
	if typeof(idx) == "number" then
		local room = rooms:FindFirstChild("Room_" .. idx)
		if not room then
			return false, "no such room"
		end
		if encounters[idx] then
			return false, "already there"
		end
		local ok, why = suits(room, math.max(idx, FIRST_ROOM))
		if not ok and why ~= "wrong part of the tomb" then
			return false, why
		end
		local placed = setup(room, idx)
		if placed then
			lastHostRoom = idx
		end
		return placed, placed and "placed" or "setup failed"
	end
	forceNext = true
	lastHostRoom = -math.huge
	return true
end
force.Parent = ServerStorage
