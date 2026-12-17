--[[
	SPINETINGLER - The Abandoned Mansion: the Sakasama, hiding places, the 5 papers and the seal
	------------------------------------------------------------
	SETUP: Script in ServerScriptService. Needs ReplicatedStorage > Biomes, ServerScriptService >
	EntityIndex, and StarterPlayerScripts > MansionClient (which draws everything). The mansion
	itself is built by TombGenerator / MansionBuilder (room 201, right after the Stone Maze).

	THE OBJECTIVE: 5 old papers lie scattered through the house. Anyone can pick one up (hold E);
	it counts for the whole team. Each one burns a talisman off the sealed door in the Ritual Hall;
	when the last goes, the seal breaks, the doors slide open and the way on (room 202, back into
	the catacombs) is open. The count is the room model's PapersFound / PapersNeeded attributes.

	THE SAKASAMA ("upside down"): it turns up once someone has been in the house a little while
	(SPAWN_DELAY). It is only an invisible root part here ("SakasamaRoot", tag "Sakasama"): every
	client builds and animates the body (SakasamaModel). It walks the floor, climbs the walls and
	crawls along the ceilings (TombGenerator's paths are worked out on the floor and followed on
	the ceiling where there is one), and drops down when it wants you.
	  Roam    walks upright, slowly, room to room (mostly the rooms, mostly near you), stopping
	          to look around; when it stops in a room it often goes and opens a hiding place there
	          (ROOM_HIDE_CHECK_CHANCE), and it checks ones it passes (ROAM_INSPECT_CHANCE). Now and
	          then it crawls along the ceiling instead (CEILING_CHANCE): that's the scare.
	  Stalk   sometimes, when it sees you from a distance, it doesn't come: it watches, perfectly
	          still. Look straight at it and it scuttles away. Get close and it comes for you.
	  Chase   it saw you: it comes fast (faster than walking, slower than sprinting), drops off
	          the ceiling onto you, and every few seconds may drop to all fours and scuttle at you
	          even faster (CRAWL_BURST_CHANCE, CRAWL_SPEED), and a catch takes HIT_DAMAGE (heavy, not always fatal).
	          Break line of sight for LOSE_TIME and it has lost you.
	  Search  it goes where it last saw (or heard) you and looks around, then picks hiding places
	          near there and, each with INSPECT_CHANCE, looks inside. It never just knows which
	          one you're in (unless it watched you climb in: SEEN_HIDE_INSPECT_CHANCE).
	  Inspect it puts its face up to the doors and stares in. Empty: it moves on. You: it pulls you
	          out and eats you. Dead for real (no going down, no revive), like the Host's meal.
	Sprinting near it makes noise: it comes to look (HEAR_RANGE).

	HIDING: every MansionHide model gets a "Hide" prompt. Inside, you're anchored in place, it
	can't see you, and you leave with the Unhide request (MansionClient: Space / E / the button),
	except while it is looking into that very hiding place. One person per hiding place.

	Remotes (made here, in ReplicatedStorage):
	  MansionEvent  (server -> clients) "Spotted" / "Hit" / "Found" / "Paper" / "Unlocked" / "Drop"
	  MansionAction (client -> server) "Unhide" (nothing else is ever read from a client)
	Testing: ServerStorage > AdminMansion (BindableFunction) - Invoke(player, "papers") collects
	every paper; Invoke(player, "spawn") brings the Sakasama out at once; Invoke(player, "inspect")
	sends it to look inside the hiding place that player is in.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local CollectionService = game:GetService("CollectionService")
local PathfindingService = game:GetService("PathfindingService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")

local Biomes = require(ReplicatedStorage:WaitForChild("Biomes"))
local EntityIndex = require(ServerScriptService:WaitForChild("EntityIndex"))
-- DIFFICULTY (ReplicatedStorage.DifficultyConfig): how soon it comes out and stalks again (spawn),
-- its roam / search / chase / crawl speeds (speed), how far it sees and hears (detection) and a catch
-- (damage). Being found in a hiding place still kills on every tier. Read each time, never stored.
local Difficulty = require(ReplicatedStorage:WaitForChild("DifficultyConfig"))

--// CONFIG ------------------------------------------------------
local SPAWN_DELAY = 14 -- seconds after the first player walks in before it comes out
local ROAM_SPEED = 9 -- studs/s wandering (players walk at 12, sprint at 38)
local STALK_SPEED = 4.5 -- creeping closer while it stalks
local SEARCH_SPEED = 13
local CHASE_SPEED = 23 -- hunting someone down
local RETREAT_SPEED = 28 -- scuttling away when stared at
local CLIMB_SPEED = 14 -- up a wall

local VISION_RANGE = 105 -- studs it can see
local VISION_ANGLE = 80 -- half of its field of view (degrees); closer than CLOSE_SENSE it always notices
local CLOSE_SENSE = 9
local HEAR_RANGE = 34 -- someone sprinting this close is heard (it comes to look, it doesn't know who)
local LOSE_TIME = 4 -- seconds out of sight before it gives up the chase and searches instead

local STALK_CHANCE = 0.45 -- chance a sighting from further than STALK_MIN_DISTANCE becomes a stalk
local STALK_MIN_DISTANCE = 24
local STALK_COOLDOWN = 25 -- seconds between stalks
local STALK_WATCH = { 3, 6 } -- seconds it watches, perfectly still
local STALK_STARE_TIME = 0.7 -- seconds of being looked at before it scuttles off
local STALK_CHARGE_DISTANCE = 15 -- closer than this and the stalk becomes a chase

local CATCH_RANGE = 4.6 -- studs: close enough to grab you
local HIT_DAMAGE = 55 -- a catch during a chase (scaled by the player's DamageTaken perk)
local HIT_COOLDOWN = 2.4 -- seconds it stays on the spot afterwards (your chance to run)
local DROP_RANGE = 16 -- on the ceiling, it drops when its target is this close
local CEILING_CHANCE = 0.25 -- chance a long roam goes along the ceiling (it crawls up there)
local CRAWL_BURST_CHANCE = 0.3 -- every few seconds of a chase, the chance it drops to all fours for a burst
local CRAWL_SPEED = 29 -- how fast it scuttles on all fours (players sprint at 38)
local ROOM_CHANCE = 0.85 -- chance a wander goes to a room rather than somewhere along a corridor
local STAY_IN_ROOM_CHANCE = 0.65 -- after stopping in a room, the chance its next wander stays in that same room

local INSPECT_CHANCE = 0.6 -- chance (0-1) it looks inside a hiding place it is searching
local SEEN_HIDE_INSPECT_CHANCE = 0.65 -- ...a hiding place it saw its target climb into
local ROAM_INSPECT_CHANCE = 0.3 -- ...one it happens to pass while wandering
local ROOM_HIDE_CHECK_CHANCE = 0.6 -- each time it stops in a room, the chance it goes and checks a hiding place there
local RECHECK_TIME = 35 -- seconds before it will open the same hiding place again (unless it saw you get in)
local SEARCH_RADIUS = 30 -- hiding places this close to where it lost you are checked
local SEARCH_CHECKS = 5 -- at most this many per search
local SEARCH_TIME = 26 -- seconds before it gives up searching
local INSPECT_APPROACH = 1.8 -- seconds bringing its face to the doors
local INSPECT_LOOK = 2.4 -- seconds staring in
local LINGER_TIME = 1.6 -- the fake-out: it stops right outside, doesn't open it, moves on
local FOUND_TIME = 1.5 -- seconds from being found to being eaten (the jumpscare)

local MAX_HIDE_USE_DISTANCE = 8 -- studs from a hiding place's prompt to get in
local UNHIDE_COOLDOWN = 0.6 -- seconds between a player's hide/unhide requests
--// END CONFIG --------------------------------------------------

local rng = Random.new()
local function R(a, b)
	return rng:NextNumber(a, b)
end
local function now()
	return workspace:GetServerTimeNow()
end
local function flat(v)
	return Vector3.new(v.X, 0, v.Z)
end
local function dprint(...)
	print("[Sakasama]", ...)
end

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
local eventRemote = remote("MansionEvent")
local actionRemote = remote("MansionAction")

local roomsFolder = workspace:WaitForChild("TombRooms")

-- the one mansion being played (nil when there's none)
local M = nil
-- the creature (nil until it comes out)
local E = nil

--// PLAYERS ------------------------------------------------------
local function charOf(plr)
	local char = plr.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	return char, hum, hrp
end
-- alive, standing, in the mansion and playing
local function inMansion(plr)
	local char, hum, hrp = charOf(plr)
	if not (char and hum and hrp) or hum.Health <= 0 or char:GetAttribute("Downed") or char:GetAttribute("AllowDeath") then
		return nil
	end
	if plr:GetAttribute("Spectating") or plr:GetAttribute("InIntro") then
		return nil
	end
	if not M or not Biomes.playerInMansion(plr) then
		return nil
	end
	local off = hrp.Position - M.center
	if math.abs(off.X) > M.half or math.abs(off.Z) > M.half or off.Y < -10 or off.Y > 40 then
		return nil
	end
	return char, hum, hrp
end
-- someone it may see and hunt (not hiding)
local function huntable(plr)
	local char, hum, hrp = inMansion(plr)
	if char and not char:GetAttribute("Hiding") and not char:FindFirstChildOfClass("ForceField") then
		return char, hum, hrp
	end
	return nil
end

--// HIDING ---------------------------------------------------------
local hideBusy = {} -- [player] = os.clock() of their last request
local function hideById(id)
	return M and M.hides[id]
end
local function hipHeight(char)
	local hum = char:FindFirstChildOfClass("Humanoid")
	local hrp = char:FindFirstChild("HumanoidRootPart")
	if hum and hrp then
		return hum.HipHeight + hrp.Size.Y / 2
	end
	return 3
end

local function setOccupant(h, plr)
	h.model:SetAttribute("Occupant", plr and plr.UserId or 0)
	h.prompt.Enabled = plr == nil and not h.model:GetAttribute("Inspecting")
	h.occupant = plr
end

local function leaveHide(plr, force)
	local char, _, hrp = charOf(plr)
	local id = char and char:GetAttribute("Hiding")
	if not id then
		return false
	end
	local h = hideById(id)
	if h and h.model:GetAttribute("Inspecting") and not force then
		return false -- (it's looking in right now: you can't open the doors)
	end
	char:SetAttribute("Hiding", nil)
	if h then
		setOccupant(h, nil)
		if hrp and hrp.Parent then
			local out = h.model.Out.CFrame
			char:PivotTo(out + Vector3.new(0, hipHeight(char), 0))
		end
	end
	if hrp then
		hrp.Anchored = false
	end
	return true
end

local function enterHide(plr, h)
	local char, hum, hrp = inMansion(plr)
	if not char or char:GetAttribute("Hiding") or h.occupant or h.model:GetAttribute("Inspecting") then
		return
	end
	if (hrp.Position - h.model.PromptPart.Position).Magnitude > MAX_HIDE_USE_DISTANCE then
		return
	end
	local t = os.clock()
	if t - (hideBusy[plr] or 0) < UNHIDE_COOLDOWN then
		return
	end
	hideBusy[plr] = t
	-- (did it see you climb in? then it may well check this one first)
	if E and E.target == plr and E.state == "Chase" and now() - E.lastSeen < 1.2 then
		E.sawHide = h.id
	end
	setOccupant(h, plr)
	char:SetAttribute("Hiding", h.id)
	char:SetAttribute("Crouching", nil)
	hrp.Anchored = true
	hrp.AssemblyLinearVelocity = Vector3.zero
	char:PivotTo(h.model.Inside.CFrame + Vector3.new(0, hipHeight(char), 0))
	hum:ChangeState(Enum.HumanoidStateType.Running)
end

actionRemote.OnServerEvent:Connect(function(plr, what)
	if what ~= "Unhide" then
		return
	end
	local t = os.clock()
	if t - (hideBusy[plr] or 0) < UNHIDE_COOLDOWN then
		return
	end
	hideBusy[plr] = t
	leaveHide(plr, false)
end)

-- anyone who died, left, or wandered out of their hiding place (a lagging or cheating client)
-- is taken out of it
task.spawn(function()
	while true do
		task.wait(0.5)
		if M then
			for _, h in pairs(M.hides) do
				local plr = h.occupant
				if plr then
					local char, hum, hrp = charOf(plr)
					local bad = plr.Parent ~= Players or not (char and hum and hrp) or hum.Health <= 0 or char:GetAttribute("Hiding") ~= h.id
						or (hrp.Position - h.model.Inside.Position).Magnitude > 4
					if bad and not h.eating then
						if char and char:GetAttribute("Hiding") == h.id then
							char:SetAttribute("Hiding", nil)
							if hrp then
								hrp.Anchored = false
							end
						end
						setOccupant(h, nil)
					end
				end
			end
		end
	end
end)
Players.PlayerRemoving:Connect(function(plr)
	hideBusy[plr] = nil
end)

--// THE PAPERS AND THE SEAL ------------------------------------------
local function breakSeal()
	if not M or M.sealBroken then
		return
	end
	M.sealBroken = true
	M.model:SetAttribute("SealBroken", true)
	dprint("all the papers found: the seal is broken")
	eventRemote:FireAllClients("Unlocked", M.model.Name)
	local seal = M.model:FindFirstChild("MansionSeal")
	if seal then
		task.delay(1.6, function()
			for _, name in ipairs({ "DoorL", "DoorR" }) do
				local d = seal:FindFirstChild(name)
				if d then
					local side = d:GetAttribute("Side") or 1
					local goal = d.CFrame * CFrame.new(side * (d.Size.X - 0.4), 0, 0)
					TweenService:Create(d, TweenInfo.new(3.2, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut), { CFrame = goal }):Play()
					for _, b in ipairs(seal:GetChildren()) do
						if b.Name == "Band" .. (name == "DoorL" and 1 or 2) then
							TweenService:Create(b, TweenInfo.new(3.2, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut), { CFrame = b.CFrame * CFrame.new(side * (d.Size.X - 0.4), 0, 0) }):Play()
						end
					end
					task.delay(3.3, function()
						d.CanCollide = false
					end)
				end
			end
			-- the rope and its paper strips fall
			for _, p in ipairs(seal:GetChildren()) do
				if p.Name == "Rope" or p.Name == "SealShide" then
					TweenService:Create(p, TweenInfo.new(0.8, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { CFrame = p.CFrame - Vector3.new(0, p.Position.Y - M.center.Y - 0.4, 0) * 1 }):Play()
				end
				if p.Name == "SealGlow" then
					local l = p:FindFirstChildOfClass("PointLight")
					if l then
						l.Color = Color3.fromRGB(150, 170, 210)
					end
				end
			end
		end)
	end
	-- the exit marker can show the way now
	M.model:SetAttribute("ExitPos", M.model:GetAttribute("SealedExitPos"))
end

local function burnOfuda(k)
	local seal = M and M.model:FindFirstChild("MansionSeal")
	local o = seal and seal:FindFirstChild("Ofuda" .. k)
	if not o then
		return
	end
	local fire = Instance.new("ParticleEmitter")
	fire.Texture = "rbxasset://textures/particles/fire_main.dds"
	fire.Color = ColorSequence.new(Color3.fromRGB(255, 120, 50), Color3.fromRGB(120, 20, 10))
	fire.LightEmission = 0.8
	fire.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 0) })
	fire.Lifetime = NumberRange.new(0.4, 0.8)
	fire.Rate = 60
	fire.Speed = NumberRange.new(1, 3)
	fire.Acceleration = Vector3.new(0, 4, 0)
	fire.Parent = o
	local l = o:FindFirstChildOfClass("PointLight")
	if l then
		l.Brightness = 2
		l.Range = 9
	end
	TweenService:Create(o, TweenInfo.new(1.6), { Transparency = 1, Color = Color3.fromRGB(30, 20, 15) }):Play()
	for _, g in ipairs(o:GetChildren()) do
		if g:IsA("SurfaceGui") then
			g.Enabled = false
		end
	end
	task.delay(1.4, function()
		fire.Enabled = false
		if l then
			l.Enabled = false
		end
	end)
	Debris:AddItem(fire, 3)
end

local function collectPaper(plr, paper)
	if not M or paper:GetAttribute("Collected") or not paper.Parent then
		return
	end
	local char, _, hrp = inMansion(plr)
	if not char or char:GetAttribute("Hiding") then
		return
	end
	local sheet = paper.PrimaryPart
	if not sheet or (hrp.Position - sheet.Position).Magnitude > 12 then
		return
	end
	paper:SetAttribute("Collected", true) -- (first come, first served: nobody else can take it now)
	local found = (M.model:GetAttribute("PapersFound") or 0) + 1
	local need = M.model:GetAttribute("PapersNeeded") or 5
	M.model:SetAttribute("PapersFound", found)
	dprint(("%s found a paper (%d/%d)"):format(plr.Name, found, need))
	eventRemote:FireAllClients("Paper", found, need, plr.DisplayName, sheet.Position)
	paper:Destroy()
	burnOfuda(found)
	if found >= need then
		breakSeal()
	end
end

--// THE CREATURE: MOVING -----------------------------------------------
local structureParams = RaycastParams.new()
structureParams.FilterType = Enum.RaycastFilterType.Include

-- the ceiling height (world Y of its underside) over a point, or nil where it's open to the sky
local ceilCache = {}
local function ceilingAt(p)
	local key = math.floor(p.X / 1.5) .. ":" .. math.floor(p.Z / 1.5)
	local c = ceilCache[key]
	if c == nil then
		local hit = workspace:Raycast(Vector3.new(p.X, M.floorY + 3, p.Z), Vector3.new(0, 20, 0), structureParams)
		c = hit and hit.Position.Y or false
		ceilCache[key] = c
	end
	return c or nil
end

local function floorFrame(pos, dir)
	dir = flat(dir)
	if dir.Magnitude < 0.01 then
		dir = Vector3.new(0, 0, -1)
	end
	local p = Vector3.new(pos.X, M.floorY, pos.Z)
	return CFrame.lookAt(p, p + dir.Unit)
end
local function ceilingFrame(pos, dir, y)
	dir = flat(dir)
	if dir.Magnitude < 0.01 then
		dir = Vector3.new(0, 0, -1)
	end
	local p = Vector3.new(pos.X, y, pos.Z)
	return CFrame.lookAt(p, p + dir.Unit, Vector3.new(0, -1, 0))
end

local function setAttr(name, value)
	if E and E.root:GetAttribute(name) ~= value then
		E.root:SetAttribute(name, value)
	end
end
local function setState(s)
	if E.state ~= s then
		E.state = s
		E.stateT0 = os.clock()
		setAttr("State", s)
	end
end

-- keyframed moves (climbing a wall, dropping off the ceiling): { {cf, seconds}, ... }
local function playKeys(keys, after)
	E.keys = keys
	E.keyI = 1
	E.keyT = 0
	E.keyFrom = E.cf
	E.afterKeys = after
end

local function stopPath()
	E.path = nil
	E.wp = nil
end

-- turn it to look along `dir` (on whatever surface it's on)
local function face(dir)
	if E.surface == "Ceiling" then
		E.cf = ceilingFrame(E.cf.Position, dir, E.cf.Position.Y)
	else
		E.cf = floorFrame(E.cf.Position, dir)
	end
end

-- climb the nearest wall up onto the ceiling (returns false if there's no wall close by)
local function climbUp()
	if E.surface ~= "Floor" or E.keys then
		return false
	end
	local here = E.cf.Position + Vector3.new(0, 3, 0)
	local best
	for i = 0, 7 do
		local a = i / 8 * math.pi * 2
		local d = Vector3.new(math.cos(a), 0, math.sin(a))
		local hit = workspace:Raycast(here, d * 9, structureParams)
		if hit and math.abs(hit.Normal.Y) < 0.2 and (not best or hit.Distance < best.Distance) then
			best = hit
		end
	end
	if not best then
		return false
	end
	local n = flat(best.Normal).Unit
	local base = Vector3.new(best.Position.X, M.floorY, best.Position.Z)
	local top = ceilingAt(base + n * 1.6)
	if not top or top - M.floorY < 8 then
		return false
	end
	local wallAt = base + n * 0.25
	local keys = {
		{ floorFrame(base + n * 1.6, -n), math.max(0.15, (flat(E.cf.Position - base)).Magnitude / CLIMB_SPEED) },
		{ CFrame.lookAt(wallAt + Vector3.new(0, 1.2, 0), wallAt + Vector3.new(0, 5, 0), n), 0.3 },
		{ CFrame.lookAt(wallAt + Vector3.new(0, top - M.floorY - 1.4, 0), wallAt + Vector3.new(0, 30, 0), n), (top - M.floorY - 2.6) / CLIMB_SPEED },
		{ ceilingFrame(base + n * 1.8, n, top), 0.3 },
	}
	setAttr("Surface", "Wall")
	playKeys(keys, function()
		E.surface = "Ceiling"
		setAttr("Surface", "Ceiling")
	end)
	return true
end

-- drop off the ceiling, twisting round to land on its feet
local function drop(dir)
	if E.surface ~= "Ceiling" or E.keys then
		return
	end
	local p = E.cf.Position
	setAttr("Surface", "Wall")
	eventRemote:FireAllClients("Drop", Vector3.new(p.X, M.floorY, p.Z))
	playKeys({ { floorFrame(p, dir or E.cf.LookVector), 0.38 } }, function()
		E.surface = "Floor"
		setAttr("Surface", "Floor")
	end)
end

-- work out a path along the floor to `goal` (in the background); calls back with success
local pathParams = { AgentRadius = 2, AgentHeight = 4.5, AgentCanJump = false, AgentCanClimb = false, WaypointSpacing = 3 }
local function pathTo(goal, speed, onDone)
	if E.pathing then
		return
	end
	E.pathing = true
	local from = Vector3.new(E.cf.Position.X, M.floorY + 1, E.cf.Position.Z)
	local to = Vector3.new(goal.X, M.floorY + 1, goal.Z)
	task.spawn(function()
		local path = PathfindingService:CreatePath(pathParams)
		local ok = pcall(function()
			path:ComputeAsync(from, to)
		end)
		E.pathing = false
		if not E or not E.root.Parent then
			return
		end
		if ok and path.Status == Enum.PathStatus.Success then
			local wps = {}
			for _, w in ipairs(path:GetWaypoints()) do
				table.insert(wps, w.Position)
			end
			E.path = wps
			E.wp = 2
			E.speed = speed
			E.goal = to
			E.fails = 0
			if onDone then
				onDone(true)
			end
		else
			E.fails = (E.fails or 0) + 1
			if onDone then
				onDone(false)
			end
		end
	end)
end

local function atGoal(range)
	return E.goal and flat(E.cf.Position - E.goal).Magnitude <= (range or 1.5) and not E.path
end

-- moves along the path (called every frame)
local function stepMove(dt)
	if E.keys then
		local k = E.keys[E.keyI]
		E.keyT += dt
		local a = math.clamp(E.keyT / math.max(k[2], 0.01), 0, 1)
		local e = a * a * (3 - 2 * a)
		E.cf = E.keyFrom:Lerp(k[1], e)
		if a >= 1 then
			E.keyFrom = k[1]
			E.keyI += 1
			E.keyT = 0
			if E.keyI > #E.keys then
				E.keys = nil
				local after = E.afterKeys
				E.afterKeys = nil
				if after then
					after()
				end
			end
		end
		return
	end
	if not E.path then
		return
	end
	local target = E.path[E.wp]
	if not target then
		stopPath()
		return
	end
	local pos = E.cf.Position
	local flatPos = Vector3.new(pos.X, M.floorY, pos.Z)
	local to = Vector3.new(target.X, M.floorY, target.Z) - flatPos
	local dist = to.Magnitude
	local step = E.speed * dt
	local dir = dist > 0.01 and to.Unit or E.cf.LookVector
	local newFlat
	if step >= dist then
		newFlat = Vector3.new(target.X, M.floorY, target.Z)
		E.wp += 1
		if E.wp > #E.path then
			stopPath()
		end
	else
		newFlat = flatPos + dir * step
	end
	-- turn smoothly toward where it's going
	local look = flat(E.cf.LookVector)
	look = look.Magnitude > 0.01 and look.Unit or dir
	local turned = look:Lerp(dir, math.min(1, dt * 10))
	if E.surface == "Ceiling" then
		-- follows the ceiling's height (lower under the door lintels); no ceiling ahead: drop
		local ahead = ceilingAt(newFlat + dir * 3)
		local here = ceilingAt(newFlat)
		if not here or not ahead then
			drop(dir)
			return
		end
		local y = pos.Y + (here - pos.Y) * math.min(1, dt * 12)
		E.cf = ceilingFrame(newFlat, turned, y)
	else
		E.cf = floorFrame(newFlat, turned)
	end
end

RunService.Heartbeat:Connect(function(dt)
	if E and E.root.Parent then
		stepMove(dt)
		E.root.CFrame = E.cf
	end
end)

--// THE CREATURE: SEEING AND HEARING ------------------------------------
local sightParams = RaycastParams.new()
sightParams.FilterType = Enum.RaycastFilterType.Exclude
sightParams.RespectCanCollide = false

local function eyePos()
	local up = E.cf.UpVector
	return E.cf.Position + up * 2.6
end

local function canSee(plr)
	local char, _, hrp = huntable(plr)
	if not char then
		return false
	end
	local eye = eyePos()
	local head = char:FindFirstChild("Head")
	local to = hrp.Position - eye
	local dist = to.Magnitude
	if dist > Difficulty.range(VISION_RANGE) then
		return false
	end
	if dist > Difficulty.range(CLOSE_SENSE) then
		local fwd = flat(E.cf.LookVector)
		if fwd.Magnitude > 0.01 and flat(to).Magnitude > 0.01 then
			local ang = math.deg(math.acos(math.clamp(fwd.Unit:Dot(flat(to).Unit), -1, 1)))
			if ang > VISION_ANGLE then
				return false
			end
		end
	end
	local ignore = { E.root }
	for _, p in ipairs(Players:GetPlayers()) do
		if p.Character then
			table.insert(ignore, p.Character)
		end
	end
	sightParams.FilterDescendantsInstances = ignore
	for _, target in ipairs({ head and head.Position or hrp.Position + Vector3.new(0, 1.5, 0), hrp.Position }) do
		if not workspace:Raycast(eye, target - eye, sightParams) then
			return true, hrp.Position, dist
		end
	end
	return false
end

-- the closest player it can see
local function lookForPlayers()
	local best, bestPos, bestDist
	for _, plr in ipairs(Players:GetPlayers()) do
		local ok, pos, dist = canSee(plr)
		if ok and (not bestDist or dist < bestDist) then
			best, bestPos, bestDist = plr, pos, dist
		end
	end
	return best, bestPos, bestDist
end

-- is `plr` looking straight at it (and could see it)?
local function staredAt(plr)
	local char, _, hrp = huntable(plr)
	local head = char and char:FindFirstChild("Head")
	if not head then
		return false
	end
	local to = (eyePos() - head.Position)
	local look = head.CFrame.LookVector
	-- (the camera isn't known on the server: the way the body faces is close enough)
	local body = hrp.CFrame.LookVector
	local d = to.Unit
	return math.max(look:Dot(d), body:Dot(flat(d).Magnitude > 0 and flat(d).Unit or d)) > math.cos(math.rad(22))
end

-- someone sprinting nearby (a noise to go and look at)
local function hearSomething()
	for _, plr in ipairs(Players:GetPlayers()) do
		local char, hum, hrp = huntable(plr)
		if char then
			local v = flat(hrp.AssemblyLinearVelocity).Magnitude
			if v > 22 and (hrp.Position - E.cf.Position).Magnitude < Difficulty.range(HEAR_RANGE) and hum.FloorMaterial ~= Enum.Material.Air then
				return hrp.Position
			end
		end
	end
	return nil
end

--// THE CREATURE: WHAT IT DOES ----------------------------------------
local nodes = {}
local roomNodes = {} -- (the ones inside rooms, not along the corridors: where it mostly goes)
local nodeArea = {} -- [position] = the room it's in
local function areaAt(point) -- (the room of the room node nearest `point`, if one is close)
	local best, bd = nil, 4
	for _, n in ipairs(roomNodes) do
		local d = flat(n - point).Magnitude
		if d < bd then
			best, bd = n, d
		end
	end
	return best and nodeArea[best]
end
local function randomNode(nearPlayer)
	if #nodes == 0 then
		return nil
	end
	-- often it just moves to another spot in the room it is already in
	if E.area and rng:NextNumber() < STAY_IN_ROOM_CHANCE then
		local same = {}
		for _, n in ipairs(roomNodes) do
			if nodeArea[n] == E.area and flat(n - E.cf.Position).Magnitude > 6 then
				table.insert(same, n)
			end
		end
		E.area = nil
		if #same > 0 then
			return same[rng:NextInteger(1, #same)]
		end
	end
	local pool = (#roomNodes > 0 and rng:NextNumber() < ROOM_CHANCE) and roomNodes or nodes
	if nearPlayer then
		local list = {}
		for _, plr in ipairs(Players:GetPlayers()) do
			local char, _, hrp = inMansion(plr)
			if char then
				table.insert(list, hrp.Position)
			end
		end
		if #list > 0 then
			local p = list[rng:NextInteger(1, #list)]
			local near = {}
			for _, n in ipairs(pool) do
				local d = flat(n - p).Magnitude
				if d > 16 and d < 70 then
					table.insert(near, n)
				end
			end
			if #near > 0 then
				return near[rng:NextInteger(1, #near)]
			end
		end
	end
	return pool[rng:NextInteger(1, #pool)]
end

local function anyoneSees(point)
	local ignore = { E and E.root }
	for _, p in ipairs(Players:GetPlayers()) do
		if p.Character then
			table.insert(ignore, p.Character)
		end
	end
	sightParams.FilterDescendantsInstances = ignore
	for _, plr in ipairs(Players:GetPlayers()) do
		local char = inMansion(plr)
		local head = char and char:FindFirstChild("Head")
		if head and (head.Position - point).Magnitude < 90 and not workspace:Raycast(head.Position, point - head.Position, sightParams) then
			return true
		end
	end
	return false
end

-- somewhere out of everyone's sight, as far from them as possible
local function hiddenNode(minDist)
	local best, bestScore
	for _, n in ipairs(nodes) do
		local near = math.huge
		for _, plr in ipairs(Players:GetPlayers()) do
			local char, _, hrp = inMansion(plr)
			if char then
				near = math.min(near, (hrp.Position - n).Magnitude)
			end
		end
		if near > (minDist or 40) and not anyoneSees(n + Vector3.new(0, 3, 0)) then
			local score = near + R(0, 30)
			if not bestScore or score > bestScore then
				best, bestScore = n, score
			end
		end
	end
	return best or nodes[rng:NextInteger(1, #nodes)]
end

local function startRoam()
	setState("Roam")
	E.target = nil
	setAttr("TargetUserId", 0)
	setAttr("Posture", 1)
	E.roamWait = nil
	E.passed = {}
	stopPath()
end

local function startChase(plr, pos)
	if E.state ~= "Chase" then
		eventRemote:FireAllClients("Spotted", plr.UserId)
		EntityIndex.discover(plr, "Sakasama")
	end
	if E.state ~= "Chase" and rng:NextNumber() < 0.4 then
		E.crawlUntil = os.clock() + R(1.2, 2) -- (sometimes it comes for you on all fours straight away)
		E.crawlRoll = os.clock() + 3
	end
	setState("Chase")
	E.target = plr
	E.lastSeen = now()
	E.lastSeenPos = pos
	E.sawHide = nil
	E.repathAt = 0
	setAttr("TargetUserId", plr.UserId)
	setAttr("Posture", 1)
end

local function startStalk(plr, pos)
	setState("Stalk")
	E.target = plr
	E.lastSeenPos = pos
	E.lastStalk = os.clock()
	E.stalkUntil = os.clock() + R(STALK_WATCH[1], STALK_WATCH[2])
	E.staredFor = 0
	E.creeping = false
	stopPath()
	setAttr("TargetUserId", plr.UserId)
	setAttr("Posture", 1)
end

local function startRetreat()
	setState("Retreat")
	setAttr("Posture", 1)
	setAttr("TargetUserId", 0)
	E.target = nil
	stopPath()
	local n = hiddenNode(45)
	pathTo(n, RETREAT_SPEED)
end

local function startSearch(point, suspect)
	setState("Search")
	setAttr("Posture", 1)
	setAttr("TargetUserId", 0)
	E.target = nil
	E.searchAt = point
	E.searchUntil = os.clock() + SEARCH_TIME
	E.searchStage = "goto"
	E.searchList = nil
	E.suspect = suspect
	stopPath()
end

local function nearbyHides(point, radius)
	local list = {}
	for _, h in pairs(M.hides) do
		local d = flat(h.model.Peek.Position - point).Magnitude
		if d <= radius then
			table.insert(list, { h = h, d = d })
		end
	end
	table.sort(list, function(a, b)
		return a.d < b.d
	end)
	return list
end

-- go and look into hiding place h (or, if not `really`, just stop outside it for a moment)
local function startInspect(h, really, back)
	E.checked[h.id] = os.clock()
	setState(really and "InspectGo" or "LingerGo")
	E.inspect = h
	E.inspectBack = back
	setAttr("Posture", 1)
	stopPath()
	if E.surface == "Ceiling" then
		drop()
	end
end

-- it finds someone in a hiding place: pulls them out and eats them
local function eat(h, plr)
	local char, hum, hrp = charOf(plr)
	if not (char and hum and hrp) then
		return
	end
	h.eating = true
	setState("Found")
	setAttr("Victim", plr.UserId)
	char:SetAttribute("KilledBy", "Sakasama")
	EntityIndex.discover(plr, "Sakasama")
	eventRemote:FireAllClients("Found", h.id, plr.UserId)
	dprint("found " .. plr.Name .. " hiding in " .. h.model.Name)
	task.delay(0.45, function()
		-- dragged out of the cupboard and held up in front of its face
		if hrp.Parent then
			hrp.Anchored = true
			local face = E.cf.Position + Vector3.new(0, 3.2, 0) + flat(E.cf.LookVector).Unit * 2.4
			char:PivotTo(CFrame.lookAt(face, E.cf.Position + Vector3.new(0, 3.2, 0)))
		end
		char:SetAttribute("Hiding", nil)
		setOccupant(h, nil)
	end)
	task.delay(FOUND_TIME, function()
		h.eating = false
		h.model:SetAttribute("Inspecting", false)
		h.prompt.Enabled = h.occupant == nil
		if hum.Parent and not char:GetAttribute("AllowDeath") then
			-- swallowed whole: nothing left (dead for real, like the Host's meal)
			for _, d in ipairs(char:GetDescendants()) do
				if d:IsA("BasePart") or d:IsA("Decal") then
					d.Transparency = 1
				elseif d:IsA("ParticleEmitter") or d:IsA("Light") or d:IsA("BillboardGui") then
					d.Enabled = false
				end
			end
			for _, tool in ipairs(char:GetChildren()) do
				if tool:IsA("Tool") then
					tool.Parent = plr:FindFirstChildOfClass("Backpack")
				end
			end
			char:SetAttribute("AllowDeath", true)
			hum:SetStateEnabled(Enum.HumanoidStateType.Dead, true)
			hum.Health = 0
			hum:ChangeState(Enum.HumanoidStateType.Dead)
		end
		setAttr("Victim", 0)
		if E then
			startRoam()
			E.roamWait = os.clock() + 2.5
		end
	end)
end

local function hit(plr)
	local char, hum = charOf(plr)
	if not (char and hum) then
		return
	end
	local dmg = Difficulty.damage(HIT_DAMAGE * (plr:GetAttribute("DamageTaken") or 1))
	local lethal = hum.Health - dmg <= 0
	if lethal then
		char:SetAttribute("KilledBy", "Sakasama") -- (health 0 = downed: SpinetinglerRevive takes it from there)
	end
	EntityIndex.discover(plr, "Sakasama")
	eventRemote:FireAllClients("Hit", plr.UserId, lethal)
	hum:TakeDamage(dmg)
	dprint(("caught %s (%d damage%s)"):format(plr.Name, dmg, lethal and ", down" or ""))
	setState("Attack")
	E.attackUntil = os.clock() + HIT_COOLDOWN
	stopPath()
end

-- the decisions, a few times a second
local function think()
	local t = os.clock()
	local seen, seenPos, seenDist = lookForPlayers()
	EntityIndex.near("Sakasama", eyePos(), E.root)

	if E.state == "Found" or E.keys then
		return
	end
	if E.state == "Attack" then
		if t >= E.attackUntil then
			if seen then
				startChase(seen, seenPos)
			else
				startSearch(E.lastSeenPos or E.cf.Position)
			end
		end
		return
	end

	-- anything in sight while it isn't busy with someone: stalk or chase
	if seen and E.state ~= "Chase" and E.state ~= "Stalk" and E.state ~= "Inspect" then
		if seenDist > STALK_MIN_DISTANCE and t - (E.lastStalk or -999) > Difficulty.wait(STALK_COOLDOWN) and E.state ~= "Search" and rng:NextNumber() < STALK_CHANCE then
			startStalk(seen, seenPos)
		else
			startChase(seen, seenPos)
		end
		return
	end

	if E.state == "Roam" then
		local heard = hearSomething()
		if heard then
			startSearch(heard)
			return
		end
		if E.roamWait then
			if t < E.roamWait then
				return
			end
			E.roamWait = nil
			setAttr("Posture", 1)
		end
		if not E.path and not E.pathing then
			if E.goal and atGoal(3) then
				-- arrived along the ceiling: it drops down into the room first (then stops, as below)
				if E.surface == "Ceiling" then
					drop()
					return
				elseif E.surface ~= "Floor" or E.keys then
					return
				end
				-- arrived: stop and look about
				E.area = areaAt(E.goal)
				E.goal = nil
				setState("Watch")
				E.watchUntil = t + R(2.5, 6)
				-- now and then it goes and opens a hiding place in the room it has stopped in
				if E.surface == "Floor" and rng:NextNumber() < ROOM_HIDE_CHECK_CHANCE then
					local list = nearbyHides(E.cf.Position, 24)
					for _, item in ipairs(list) do
						if t - (E.checked[item.h.id] or -999) > RECHECK_TIME then
							startInspect(item.h, rng:NextNumber() < 0.75, "Roam")
							break
						end
					end
				end
				return
			end
			local n = randomNode(rng:NextNumber() < 0.65)
			if n then
				pathTo(n, Difficulty.speed(ROAM_SPEED), function(ok)
					-- a long way to go: now and then it goes up the first wall it passes and along the ceiling
					E.wantCeiling = ok and E.surface == "Floor" and #E.path > 8 and rng:NextNumber() < CEILING_CHANCE
				end)
			end
		end
		if E.wantCeiling and E.path and E.wp and E.wp < #E.path - 4 and climbUp() then
			E.wantCeiling = false
		end
		-- passing a hiding place: now and then it looks in, or stops outside it
		if E.surface == "Floor" and E.path then
			for _, h in pairs(M.hides) do
				if not E.passed[h.id] and flat(h.model.Peek.Position - E.cf.Position).Magnitude < 8 and t - (E.checked[h.id] or -999) > RECHECK_TIME then
					E.passed[h.id] = true
					local r = rng:NextNumber()
					if r < ROAM_INSPECT_CHANCE then
						startInspect(h, true, "Roam")
					elseif r < ROAM_INSPECT_CHANCE * 1.8 then
						startInspect(h, false, "Roam")
					end
					break
				end
			end
		end
		if E.fails and E.fails > 4 then
			-- something's wrong with where it is: put it somewhere out of sight
			E.fails = 0
			local n = hiddenNode(40)
			E.surface = "Floor"
			setAttr("Surface", "Floor")
			E.cf = floorFrame(n, E.cf.LookVector)
			dprint("couldn't find a way anywhere: moved out of sight")
		end
	elseif E.state == "Watch" then
		if t > E.watchUntil then
			startRoam()
		end
	elseif E.state == "Stalk" then
		local plr = E.target
		local char, _, hrp
		if plr then
			char, _, hrp = huntable(plr)
		end
		if not char then
			startRoam()
			return
		end
		local d = (hrp.Position - E.cf.Position).Magnitude
		local visible = seen == plr or canSee(plr)
		face(hrp.Position - E.cf.Position)
		setAttr("LookAt", hrp.Position + Vector3.new(0, 1.5, 0))
		if d < STALK_CHARGE_DISTANCE then
			startChase(plr, hrp.Position)
			return
		end
		if visible and staredAt(plr) then
			E.staredFor += 0.15
			if E.staredFor >= STALK_STARE_TIME then
				startRetreat()
				return
			end
		end
		if not visible and t > E.stalkUntil - 1 then
			startRoam()
			return
		end
		if t > E.stalkUntil then
			if not E.creeping then
				E.creeping = true
				E.stalkUntil = t + 3
				setAttr("Posture", 1)
				pathTo(hrp.Position, STALK_SPEED)
			elseif rng:NextNumber() < 0.5 then
				startChase(plr, hrp.Position)
			else
				startRetreat()
			end
		end
	elseif E.state == "Retreat" then
		if not E.path and not E.pathing then
			startRoam()
		end
	elseif E.state == "Chase" then
		local plr = E.target
		local char, _, hrp
		if plr then
			char, _, hrp = huntable(plr)
		end
		local visible = false
		if char then
			if seen == plr then
				visible = true
			else
				visible = canSee(plr)
			end
		end
		-- someone else much closer and in plain sight: go for them instead
		if seen and seen ~= plr and (not char or seenDist < 0.6 * (hrp.Position - E.cf.Position).Magnitude) then
			startChase(seen, seenPos)
			return
		end
		if visible then
			E.lastSeen = now()
			E.lastSeenPos = hrp.Position
			setAttr("LookAt", hrp.Position + Vector3.new(0, 1.5, 0))
		end
		if not char or now() - E.lastSeen > LOSE_TIME then
			-- lost them: go and search where they were last seen
			local suspect = E.sawHide
			startSearch(E.lastSeenPos or E.cf.Position, suspect)
			return
		end
		local dist = (E.lastSeenPos - E.cf.Position)
		if E.surface == "Ceiling" and flat(dist).Magnitude < DROP_RANGE then
			drop(dist)
			return
		end
		if E.surface == "Floor" and visible and (hrp.Position - E.cf.Position).Magnitude < CATCH_RANGE + 1.5 then
			hit(plr)
			return
		end
		-- every few seconds it may drop to all fours and scuttle at you, then stand again
		if E.surface == "Floor" and t >= (E.crawlRoll or 0) then
			E.crawlRoll = t + R(3, 5)
			if rng:NextNumber() < CRAWL_BURST_CHANCE then
				E.crawlUntil = t + R(1.5, 2.6)
			end
		end
		local crawling = E.surface == "Floor" and t < (E.crawlUntil or 0)
		setAttr("Posture", crawling and 0 or 1)
		local speed = Difficulty.speed(crawling and CRAWL_SPEED or CHASE_SPEED)
		if E.path then
			E.speed = speed
		end
		if t >= (E.repathAt or 0) then
			E.repathAt = t + 0.35
			pathTo(E.lastSeenPos, speed)
		end
	elseif E.state == "Search" then
		local heard = hearSomething()
		if heard and E.searchStage ~= "goto" then
			E.searchAt = heard
			E.searchStage = "goto"
			stopPath()
		end
		if t > E.searchUntil then
			startRoam()
			return
		end
		if E.searchStage == "goto" then
			if not E.path and not E.pathing then
				if E.goal and atGoal(4) then
					E.goal = nil
					E.searchStage = "look"
					E.lookUntil = t + R(1.2, 2.4)
					if E.surface == "Ceiling" then
						drop()
					end
				else
					pathTo(E.searchAt, Difficulty.speed(SEARCH_SPEED), function(ok)
						if not ok then
							E.searchStage = "look"
							E.lookUntil = os.clock() + 1
						end
					end)
				end
			end
		elseif E.searchStage == "look" then
			if t > E.lookUntil then
				E.searchStage = "hides"
				E.searchList = nearbyHides(E.searchAt, SEARCH_RADIUS)
				E.checks = 0
				-- the one it saw them climb into goes first
				if E.suspect then
					for i, item in ipairs(E.searchList) do
						if item.h.id == E.suspect then
							table.remove(E.searchList, i)
							table.insert(E.searchList, 1, item)
							break
						end
					end
				end
			end
		elseif E.searchStage == "hides" then
			local item = table.remove(E.searchList, 1)
			if not item or E.checks >= SEARCH_CHECKS then
				startRoam()
				return
			end
			if item.h.id ~= E.suspect and t - (E.checked[item.h.id] or -999) < RECHECK_TIME * 0.5 then
				return -- (it only just looked in that one)
			end
			E.checks += 1
			local chance = (item.h.id == E.suspect) and SEEN_HIDE_INSPECT_CHANCE or INSPECT_CHANCE
			local r = rng:NextNumber()
			if r < chance then
				startInspect(item.h, true, "Search")
			elseif r < chance + 0.3 then
				startInspect(item.h, false, "Search")
			end
		end
	elseif E.state == "InspectGo" or E.state == "LingerGo" then
		local h = E.inspect
		if E.keys then
			return
		end
		if E.surface == "Ceiling" then
			drop()
			return
		end
		local peek = h.model.Peek.Position
		if flat(peek - E.cf.Position).Magnitude < 1.6 and not E.path then
			-- right outside: turn to face the doors
			face(h.model.PromptPart.Position - E.cf.Position)
			if E.state == "InspectGo" then
				if h.model:GetAttribute("Inspecting") then
					startRoam()
					return
				end
				h.model:SetAttribute("Inspecting", true)
				h.prompt.Enabled = false
				setState("Inspect")
				setAttr("Inspect", h.id)
				setAttr("InspectT0", now())
				E.inspectEnd = t + INSPECT_APPROACH + INSPECT_LOOK
			else
				setState("Linger")
				setAttr("LookAt", h.model.PromptPart.Position)
				E.inspectEnd = t + LINGER_TIME
			end
		elseif not E.path and not E.pathing then
			pathTo(peek, Difficulty.speed(E.inspectBack == "Search" and SEARCH_SPEED or ROAM_SPEED), function(ok)
				if not ok then
					startRoam()
				end
			end)
		end
	elseif E.state == "Inspect" then
		if t >= E.inspectEnd then
			local h = E.inspect
			setAttr("Inspect", 0)
			local plr = h.occupant
			local char = plr and plr.Character
			if plr and char and char:GetAttribute("Hiding") == h.id then
				eat(h, plr)
				return
			end
			h.model:SetAttribute("Inspecting", false)
			h.prompt.Enabled = h.occupant == nil
			if E.inspectBack == "Search" then
				setState("Search")
				E.searchStage = "hides"
			else
				startRoam()
			end
		end
	elseif E.state == "Linger" then
		if t >= E.inspectEnd then
			setAttr("LookAt", nil)
			if E.inspectBack == "Search" then
				setState("Search")
				E.searchStage = "hides"
			else
				startRoam()
			end
		end
	end
	if E.state ~= "Stalk" and E.state ~= "Chase" and E.state ~= "Linger" then
		setAttr("LookAt", nil)
	end
	setAttr("Speed", E.path and E.speed or 0)
end

local function despawn()
	if E then
		if E.inspect then
			E.inspect.model:SetAttribute("Inspecting", false)
		end
		E.root:Destroy()
		E = nil
		dprint("gone")
	end
end

local function spawnCreature(at)
	if E or not M then
		return
	end
	local root = Instance.new("Part")
	root.Name = "SakasamaRoot"
	root.Size = Vector3.new(2, 2, 2)
	root.Transparency = 1
	root.Anchored = true
	root.CanCollide = false
	root.CanQuery = false
	root.CanTouch = false
	root.CastShadow = false
	E = {
		root = root,
		surface = "Floor",
		cf = floorFrame(at, Vector3.new(0, 0, -1)),
		state = nil,
		passed = {},
		checked = {}, -- [hide id] = when it last opened (or stopped at) it
		fails = 0,
	}
	root.CFrame = E.cf
	root:SetAttribute("Surface", "Floor")
	root:SetAttribute("Posture", 1)
	root:SetAttribute("TargetUserId", 0)
	root:SetAttribute("Inspect", 0)
	root:SetAttribute("Victim", 0)
	root:SetAttribute("Room", M.model.Name)
	CollectionService:AddTag(root, "Sakasama")
	root.Parent = workspace
	startRoam()
	dprint("it is in the house")
	-- it starts up on a ceiling, out of sight
	task.delay(0.2, function()
		if E and E.root == root and E.state == "Roam" then
			climbUp()
		end
	end)
end

--// THE MANSION COMING AND GOING ---------------------------------------
local function setupMansion(model)
	if M and M.model ~= model then
		return
	end
	local center = model:GetAttribute("Center")
	local half = model:GetAttribute("Half")
	if typeof(center) ~= "Vector3" then
		return
	end
	M = {
		model = model,
		center = center,
		half = half or 108,
		floorY = center.Y,
		hides = {},
		firstIn = nil,
		sealBroken = false,
	}
	table.clear(ceilCache)
	structureParams.FilterDescendantsInstances = { model:WaitForChild("Structure") }
	table.clear(nodes)
	table.clear(roomNodes)
	table.clear(nodeArea)
	for _, n in ipairs(model:WaitForChild("Nodes"):GetChildren()) do
		table.insert(nodes, n.Position)
		if not string.find(n:GetAttribute("Area") or "", "Corridor") then
			table.insert(roomNodes, n.Position)
			nodeArea[n.Position] = n:GetAttribute("Area")
		end
	end
	for _, hm in ipairs(model:WaitForChild("Hides"):GetChildren()) do
		local id = hm:GetAttribute("HideId")
		local pp = hm:FindFirstChild("PromptPart")
		if id and pp then
			local prompt = Instance.new("ProximityPrompt")
			prompt.Name = "HidePrompt"
			prompt.ActionText = "Hide"
			prompt.ObjectText = pp:GetAttribute("Text") or "Wardrobe"
			prompt.KeyboardKeyCode = Enum.KeyCode.E
			prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
			prompt.HoldDuration = 0
			prompt.MaxActivationDistance = 6
			prompt.RequiresLineOfSight = false
			prompt.Parent = pp
			local h = { id = id, model = hm, prompt = prompt, occupant = nil }
			M.hides[id] = h
			prompt.Triggered:Connect(function(plr)
				enterHide(plr, h)
			end)
		end
	end
	for _, pm in ipairs(model:WaitForChild("Papers"):GetChildren()) do
		local sheet = pm.PrimaryPart
		if sheet then
			local prompt = Instance.new("ProximityPrompt")
			prompt.Name = "PaperPrompt"
			prompt.ActionText = "Take"
			prompt.ObjectText = "Old paper"
			prompt.KeyboardKeyCode = Enum.KeyCode.E
			prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
			prompt.HoldDuration = 0.5
			prompt.MaxActivationDistance = 8
			prompt.RequiresLineOfSight = false
			prompt.Parent = sheet
			prompt.Triggered:Connect(function(plr)
				collectPaper(plr, pm)
			end)
		end
	end
	dprint(("mansion ready: %d hiding places, %d papers, %d wander points"):format(#model.Hides:GetChildren(), #model.Papers:GetChildren(), #nodes))
end

local function onRoom(model)
	if model:GetAttribute("Biome") == "Mansion" then
		task.defer(setupMansion, model)
	end
end
roomsFolder.ChildAdded:Connect(onRoom)
for _, r in ipairs(roomsFolder:GetChildren()) do
	onRoom(r)
end
roomsFolder.ChildRemoved:Connect(function(model)
	if M and M.model == model then
		despawn()
		M = nil
	end
end)

-- the main loop: who's inside, bringing it out, thinking
task.spawn(function()
	while true do
		task.wait(0.15)
		if M and M.model.Parent then
			local anyone = false
			for _, plr in ipairs(Players:GetPlayers()) do
				if inMansion(plr) then
					anyone = true
				end
			end
			if anyone and not M.firstIn then
				M.firstIn = os.clock()
				dprint("someone walked in")
			end
			if not E and M.firstIn and anyone and os.clock() - M.firstIn > Difficulty.wait(SPAWN_DELAY) then
				spawnCreature(hiddenNode(60))
			end
			if E then
				if not anyone then
					-- nobody left inside (everyone out, or dead): it waits where it is, still
					if E.state ~= "Found" then
						stopPath()
						if E.state ~= "Watch" then
							setState("Watch")
						end
						E.watchUntil = os.clock() + 1
					end
				else
					local ok, err = pcall(think)
					if not ok then
						warn("[Sakasama] " .. tostring(err))
						startRoam()
					end
				end
			end
		end
	end
end)

--// ADMIN ---------------------------------------------------------------
local admin = Instance.new("BindableFunction")
admin.Name = "AdminMansion"
admin.OnInvoke = function(plr, what)
	if not M then
		return false
	end
	if what == "papers" then
		for _, pm in ipairs(M.model.Papers:GetChildren()) do
			collectPaper(plr, pm)
			if not pm.Parent then
				continue
			end
			-- (too far away for the normal check: take it anyway)
			pm:SetAttribute("Collected", true)
			local found = (M.model:GetAttribute("PapersFound") or 0) + 1
			M.model:SetAttribute("PapersFound", found)
			eventRemote:FireAllClients("Paper", found, M.model:GetAttribute("PapersNeeded") or 5, plr.DisplayName, pm.PrimaryPart.Position)
			pm:Destroy()
			burnOfuda(found)
		end
		breakSeal()
		return true
	elseif what == "inspect" then
		-- (testing) it comes straight to the hiding place this player is in and looks inside
		local char = plr.Character
		local h = char and hideById(char:GetAttribute("Hiding"))
		if not h then
			return false
		end
		if not E then
			spawnCreature(hiddenNode(30))
		end
		startInspect(h, true, "Roam")
		return true
	elseif what == "spawn" then
		if not E then
			spawnCreature(hiddenNode(30))
		end
		return true
	end
	return false
end
admin.Parent = ServerStorage
