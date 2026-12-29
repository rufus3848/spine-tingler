--[[
	SPINETINGLER - The headquarters: getting ready (server)
	------------------------------------------------------------
	ModuleScript in ServerScriptService (the game). Required by IntroCutscene, which calls
	StagingService.run(area, players) once the headquarters is built and everyone has loaded in, and plays
	the (short) intro cutscene when it returns. Needs ClassService, EquipmentService, PlayerProfile.

	WHAT HAPPENS
	1. Everyone who has loaded is put in the headquarters (the hall above Room 1, built by
	   HeadquartersBuilder; "the street" in the code: it used to be one), free to walk around. The shaft is
	   fenced off: nobody can fall in early.
	2. Each player walks up to the stations or uses the PREPARATION menu: a CLASS bay (one player per class,
	   ClassService.choose; everyone has to pick one here, even to keep the class they were given), the
	   equipment cabinets (what to bring), the quartermaster (ShopService), the objective board, then the
	   field terminal to report READY.
	3. Once EVERY player in the server is ready, the staging area closes ("AllReady"): classes and gear
	   lock, the shaft opens (red glow, the railing goes down), and after ALL_READY_PAUSE the cutscene.
	   It can only close once (phase goes Open -> AllReady -> Closed, never back).
	AFTER LAYER 2: ENTRANCE everybody who got down the well is back here (IntroCutscene's PlayReturn, run's third argument):
	READY goes on into Layer 2, LEAVE FOR THE LOBBY pays what they carry and takes them home (ExtractionService.goHome).
	Players who leave are dropped from the count. Players still loading hold the start for up to
	LATE_JOIN_GRACE seconds, then join the staging area as soon as they arrive. Anyone who walks out
	of the area, falls, or gets a new body is put back on the street.

	THE CLIENT NEVER DECIDES ANYTHING. It can only ask (remote StagingAction, client -> server):
	  ("class", classId)            take a free class
	  ("ready", true | false)       ready / not ready (class and gear can't change while ready)
	  ("toggleGear", itemId)        bring that piece of equipment, or put it back (EquipmentService)
	  ("toggleReady")               ready <-> not ready
	  ("buy", shopId)               the quartermaster (ShopService: EquipmentConfig.SHOP, paid in FUNDS)
	  ("difficulty", tierId)        the HOST picks the difficulty (DifficultyService; anyone else is told
	                                only the host can; changeable until the team is ready, even while ready)
	The street's prompts (area.prompts) ask the same things: each carries StagingAction / StagingValue.
	Every request is type-checked and rate-limited; anything wrong is ignored (the client gets a
	notice through the same remote: ("notice", text)).
	To add a new preparation feature later: put a handler in HANDLERS below and a tab in StagingClient.

	WHAT THE SCREENS READ
	  Player attributes: InStaging (on the street), StagingReady (pressed READY), StagingPicked (picked a
	                     class on the street), Class (ClassService),
	                     Gear... / Bring (EquipmentService)
	  ReplicatedStorage: StagingState ("Open" / "AllReady" / nil), StagingEndsAt (server time the
	                     time limit runs out, or nil), StagingReadyCount, StagingTotal
	  Also InIntro is set while on the street, so TombGenerator and the monsters leave them alone.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local ClassService = require(ServerScriptService:WaitForChild("ClassService"))
local Profile = require(ServerScriptService:WaitForChild("PlayerProfile"))
local EquipmentService = require(ServerScriptService:WaitForChild("EquipmentService"))
local DifficultyService = require(ServerScriptService:WaitForChild("DifficultyService"))
local ShopService = require(ServerScriptService:WaitForChild("ShopService"))
local QuotaService = require(ServerScriptService:WaitForChild("QuotaService"))
local CoffinService = require(ServerScriptService:WaitForChild("CoffinService")) -- (each player's own coffin on the street)

--// CONFIG ------------------------------------------------------
local TIME_LIMIT = 300 -- seconds: after this anyone not ready is made ready (an AFK player can't hold the team forever). 0 = no limit
local ALL_READY_PAUSE = 3 -- seconds between "the team is ready" (the hole opens) and the cutscene
local LATE_JOIN_GRACE = 45 -- seconds a player who is still loading holds the start
local ACTION_GAP = 0.2 -- the fastest one player may send requests
local KEEP_IN_CHECK = 0.5 -- seconds between checks that everyone is still on the street
local DEBUG = true
--// END CONFIG --------------------------------------------------

local StagingService = {}

local function dprint(...)
	if DEBUG then
		print("[Staging]", ...)
	end
end

local function now()
	return workspace:GetServerTimeNow()
end

local remote = ReplicatedStorage:FindFirstChild("StagingAction") or Instance.new("RemoteEvent")
remote.Name = "StagingAction"
remote.Parent = ReplicatedStorage

local phase = "Idle" -- Idle -> Open -> AllReady -> Closed (-> Open again: back from a lift or Layer 2)
local again = false -- the second time: the run is on, so classes, difficulty, equipment and the quota stay as they are
local area = nil -- { spawns = { Vector3 }, centre = CFrame, half = Vector3, face = Vector3 } from HeadquartersBuilder
local members = {} -- [player] = { char = Model?, ready = bool, picked = bool }
local lastAction = {} -- [player] = os.clock()
local dirtyGear = {} -- [player] = true: what they bring changed, save it when the area closes
local spawnIndex = 0
local joinedAt = {} -- [player] = os.clock() they joined the server

local function notice(plr, text)
	if plr.Parent == Players then
		remote:FireClient(plr, "notice", text)
	end
end

local function aliveCharacter(plr)
	local char = plr.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if plr.Parent == Players and hum and hrp and hum.Health > 0 then
		return char, hum, hrp
	end
	return nil
end

-- is this point inside the staging area's box?
local function inside(pos)
	local p = area.centre:PointToObjectSpace(pos)
	return math.abs(p.X) <= area.half.X and math.abs(p.Z) <= area.half.Z and p.Y > -6 and p.Y < area.half.Y
end

local function placeOnStreet(plr)
	local char, _, hrp = aliveCharacter(plr)
	if not char then
		return
	end
	spawnIndex = spawnIndex % #area.spawns + 1
	local spot = area.spawns[spawnIndex] + Vector3.new(0, 3, 0)
	hrp.Anchored = false
	hrp.AssemblyLinearVelocity = Vector3.zero
	char:PivotTo(CFrame.lookAt(spot, spot + area.face))
end

local function publishCounts()
	local total, ready = 0, 0
	for plr, m in pairs(members) do
		if plr.Parent == Players then
			total += 1
			if m.ready then
				ready += 1
			end
		end
	end
	ReplicatedStorage:SetAttribute("StagingTotal", total)
	ReplicatedStorage:SetAttribute("StagingReadyCount", ready)
	return total, ready
end

local function setReady(plr, on)
	local m = members[plr]
	if not m then
		return
	end
	m.ready = on
	plr:SetAttribute("StagingReady", on or nil)
	publishCounts()
end

local function add(plr)
	if phase ~= "Open" or members[plr] or plr.Parent ~= Players or plr:GetAttribute("Extracted") then
		return
	end
	members[plr] = { char = plr.Character, ready = false, picked = again }
	plr:SetAttribute("StagingReady", nil)
	plr:SetAttribute("StagingPicked", again or nil)
	-- (InStaging BEFORE InIntro: a screen that saw InIntro alone would start the cutscene)
	plr:SetAttribute("InStaging", true)
	plr:SetAttribute("InIntro", true) -- (TombGenerator and the monsters leave InIntro players alone)
	placeOnStreet(plr)
	publishCounts()
	task.spawn(EquipmentService.issue, plr) -- (what they brought last time is in their backpack already)
	-- their own coffin, hauled up onto the street (CoffinService: always exactly two pieces in it)
	local used = {}
	for _, other in pairs(members) do
		if other.coffinAt then
			used[other.coffinAt] = true
		end
	end
	for i, cf in ipairs(area.coffins or {}) do
		if not used[i] then
			members[plr].coffinAt = i
			members[plr].coffin = CoffinService.lobby(plr, area.model, cf)
			break
		end
	end
	dprint(plr.Name, "is on the street")
end

local function remove(plr)
	local m = members[plr]
	if not m then
		return
	end
	members[plr] = nil
	if m.coffin then
		m.coffin:Destroy() -- (it goes with them)
	end
	if plr.Parent then
		plr:SetAttribute("InStaging", nil)
		plr:SetAttribute("StagingReady", nil)
		plr:SetAttribute("StagingPicked", nil)
	end
	publishCounts()
end

--// WHAT A PLAYER CAN ASK FOR -----------------------------------
local HANDLERS = {}

HANDLERS.class = function(plr, m, id)
	if type(id) ~= "string" then
		return
	end
	if m.ready then
		notice(plr, "CANCEL READY TO CHANGE CLASS")
		return
	end
	local ok, why, other = ClassService.choose(plr, id)
	if ok then
		m.picked = true
		plr:SetAttribute("StagingPicked", true)
	else
		if why == "taken" and other then
			notice(plr, ("TAKEN BY %s"):format(string.upper(other.DisplayName)))
		elseif why == "locked" then
			notice(plr, "CLASSES ARE LOCKED")
		end
	end
end

-- the equipment cabinets: take it along, or put it back (EquipmentService checks that it's theirs)
HANDLERS.toggleGear = function(plr, m, id)
	if m.ready then
		notice(plr, "CANCEL READY TO CHANGE EQUIPMENT")
		return
	end
	local ok, why = EquipmentService.toggle(plr, id)
	if ok then
		dirtyGear[plr] = true
	elseif why or again then
		notice(plr, why or "YOU ALREADY HAVE WHAT YOU BROUGHT")
	end
end

HANDLERS.ready = function(plr, m, on)
	if type(on) ~= "boolean" then
		return
	end
	if on and not (m.picked and ClassService.get(plr)) then
		notice(plr, "PICK A CLASS FIRST")
		return
	end
	if on and m.coffin and m.coffin:GetAttribute("State") == "Locked" and not m.coffinWarned then
		m.coffinWarned = true -- (said once: READY again goes down without it)
		notice(plr, "YOUR COFFIN IS STILL LOCKED. READY AGAIN TO LEAVE IT")
		return
	end
	setReady(plr, on)
	dprint(plr.Name, on and "is READY" or "is not ready")
end

-- the host's difficulty pick (DifficultyService checks the host and the tier; it can't change once the team is ready)
HANDLERS.difficulty = function(plr, m, id)
	if type(id) ~= "string" then
		return
	end
	local ok, why = DifficultyService.pick(plr, id)
	if not ok and why == "locked" then
		notice(plr, "THE DIFFICULTY IS LOCKED")
	elseif not ok and why == "host" then
		local host = DifficultyService.host()
		notice(plr, "ONLY THE HOST" .. (host and (" (" .. string.upper(host.DisplayName) .. ")") or "") .. " PICKS THE DIFFICULTY")
	end
end

-- the quartermaster: supplies and curios for this expedition, equipment for good (ShopService checks the money)
HANDLERS.buy = function(plr, m, id)
	if type(id) ~= "string" then
		return
	end
	local ok, why = ShopService.buy(plr, id)
	if not ok and why then
		notice(plr, why)
	end
end

HANDLERS.toggleReady = function(plr, m)
	HANDLERS.ready(plr, m, not m.ready)
end

-- one request, from the remote or a street prompt
local function act(plr, action, value)
	local t = os.clock()
	if lastAction[plr] and t - lastAction[plr] < ACTION_GAP then
		return
	end
	lastAction[plr] = t
	local m = members[plr]
	local handler = type(action) == "string" and HANDLERS[action]
	if not (m and handler) or phase ~= "Open" then
		return -- (not on the street, or it's closing: nothing can change any more)
	end
	local ok, err = pcall(handler, plr, m, value)
	if not ok then
		warn("[Staging] " .. tostring(action) .. " from " .. plr.Name .. " failed: " .. tostring(err))
	end
end
remote.OnServerEvent:Connect(act)

--// LATE JOINERS AND LEAVERS -------------------------------------
-- (a player who finishes loading while the street is open joins it: their loading screen fires GameStarted)
task.spawn(function()
	local started = ReplicatedStorage:WaitForChild("GameStarted", 60)
	if started then
		started.OnServerEvent:Connect(function(plr)
			if phase == "Open" then
				task.defer(add, plr)
			end
		end)
	end
end)

Players.PlayerAdded:Connect(function(plr)
	joinedAt[plr] = os.clock()
end)
for _, plr in ipairs(Players:GetPlayers()) do
	joinedAt[plr] = joinedAt[plr] or os.clock()
end

Players.PlayerRemoving:Connect(function(plr)
	remove(plr)
	lastAction[plr] = nil
	joinedAt[plr] = nil
	if dirtyGear[plr] then
		dirtyGear[plr] = nil
		task.spawn(Profile.save, plr)
	end
end)

--// THE STAGING AREA ---------------------------------------------
-- Blocks until every player is ready (or the time limit). Returns the players to put in the cutscene.
-- Safe: an error inside never keeps the game from starting (IntroCutscene pcalls it).
-- back: the second time, after Layer 2: Entrance
function StagingService.run(stagingArea, list, back)
	if phase ~= (back and "Closed" or "Idle") then
		return {}
	end
	again = back or false
	area = stagingArea
	phase = "Open"
	local endsAt = TIME_LIMIT > 0 and now() + TIME_LIMIT or nil
	ReplicatedStorage:SetAttribute("StagingEndsAt", endsAt)
	ReplicatedStorage:SetAttribute("StagingState", "Open")
	for _, plr in ipairs(list) do
		if typeof(plr) == "Instance" and plr:IsA("Player") then
			add(plr)
		end
	end
	-- the expedition kit on the street (class bays, field terminal)
	local promptConns = {}
	for _, pp in ipairs(area.prompts or {}) do
		local action, value = pp:GetAttribute("StagingAction"), pp:GetAttribute("StagingValue")
		table.insert(promptConns, pp.Triggered:Connect(function(plr)
			act(plr, action, value)
		end))
	end
	dprint("the street is open:", publishCounts(), "player(s)")

	local lastKeep = 0
	while true do
		task.wait(0.2)
		-- drop anyone who left or lost their body for good; put strays back on the street
		local keepCheck = os.clock() - lastKeep >= KEEP_IN_CHECK
		if keepCheck then
			lastKeep = os.clock()
		end
		for plr, m in pairs(members) do
			if plr.Parent ~= Players or plr:GetAttribute("Extracted") then
				remove(plr)
			elseif keepCheck then
				local char, _, hrp = aliveCharacter(plr)
				if char and (char ~= m.char or not inside(hrp.Position)) then
					m.char = char
					plr:SetAttribute("InIntro", true)
					task.spawn(EquipmentService.issue, plr)
					placeOnStreet(plr) -- (new body, fell, walked off, or the tomb grabbed them)
				end
			end
		end

		-- anyone still loading who has been here a while is waited for no longer
		local loading = 0
		for _, plr in ipairs(Players:GetPlayers()) do
			if not members[plr] and os.clock() - (joinedAt[plr] or 0) < LATE_JOIN_GRACE then
				loading += 1
			end
		end

		local total, ready = publishCounts()
		if total == 0 and loading == 0 then
			break -- (everyone left)
		end
		if endsAt and now() >= endsAt then
			dprint("time limit: readying everyone who isn't")
			for plr in pairs(members) do
				setReady(plr, true)
			end
			break
		end
		if total > 0 and ready == total and loading == 0 then
			break
		end
	end

	-- the team is ready: lock everything, open the hole, then the cutscene
	phase = "AllReady"
	ClassService.lock()
	DifficultyService.lock() -- (the host's pick; nobody picked = Normal)
	if not again then
		QuotaService.diveStarted() -- (this quota's target is fixed now: players and difficulty are known)
	end
	for plr in pairs(members) do
		task.spawn(EquipmentService.depart, plr) -- (what's in their backpack is what they're taking)
	end
	for _, c in ipairs(promptConns) do
		c:Disconnect()
	end
	for _, pp in ipairs(area.prompts or {}) do
		pp.Enabled = false
	end
	ReplicatedStorage:SetAttribute("StagingEndsAt", nil)
	ReplicatedStorage:SetAttribute("StagingState", "AllReady")
	dprint("everyone is ready")
	for plr in pairs(dirtyGear) do
		dirtyGear[plr] = nil
		task.spawn(Profile.save, plr)
	end
	if area.onAllReady then
		pcall(area.onAllReady)
	end
	task.wait(ALL_READY_PAUSE)

	phase = "Closed"
	local cast = {}
	for plr in pairs(members) do
		if aliveCharacter(plr) then
			table.insert(cast, plr)
		end
	end
	-- (InIntro stays on: the cutscene uses it too and clears it when everyone is in Room 1)
	for plr in pairs(members) do
		if plr.Parent then
			plr:SetAttribute("InStaging", nil)
			plr:SetAttribute("StagingReady", nil)
			plr:SetAttribute("StagingPicked", nil)
		end
	end
	members = {}
	ReplicatedStorage:SetAttribute("StagingState", nil)
	ReplicatedStorage:SetAttribute("StagingTotal", nil)
	ReplicatedStorage:SetAttribute("StagingReadyCount", nil)
	return cast
end

-- someone who got down Layer 2's well after the others (does nothing once the area has closed)
StagingService.join = add

-- a dead player is on their way back (ElevatorService): hold the start for them like for anyone still loading
function StagingService.expect(plr)
	joinedAt[plr] = os.clock()
end

-- is a player on the street right now? (for other scripts)
function StagingService.isStaging(plr)
	return members[plr] ~= nil
end

return StagingService
