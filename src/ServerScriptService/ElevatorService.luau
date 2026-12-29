--[[
	SPINETINGLER - The extraction rooms and their lift (server)
	------------------------------------------------------------
	ModuleScript in ServerScriptService. TombGenerator calls build() for every room Biomes.isExtraction says is
	one. The room, the lift and the chute are Blender models (ServerStorage.StationKit; sources in
	assets/ExtractionOverhaul). This script owns everything that matters; the clients (LiftClient) only draw it
	from the lift's attributes.

	THE LIFT NEVER REALLY MOVES: the cab stays put and the shaft's walls roll past it on every screen, so nobody can
	be shaken through a floor or left behind by lag. Its front gates face the room; the rear gates open onto the
	next biome, which is the only way on.

	Lift attributes: State, StateAt (server time), Crew / Aboard (counts), Missing (names), BoardAt (server time the
	gates shut), Met, VoteReturn / VoteContinue / VoteEnds.
	  Waiting    front gates open, until EVERY player still alive (downed ones too) is in the cab
	  Closing    gates shut, the machinery wakes
	  Verdict    the quota is checked (QuotaService.evaluate)
	  Ascending -> Arrived   met: up, then the results with RETURN TO LOBBY / CONTINUE RUN (LiftVote remote)
	  Falling -> Crashed     missed: down, and everyone in it dies
	  Returned   carrying on: everybody is up in the headquarters (the dead too, in new bodies) until they jump back into the cab
	  Descending carrying on from the lift before Layer 2: down to it first (the title: DeepClient)
	  Open       carrying on: the rear gates are open
	Anyone who dies, bleeds out or leaves stops counting at once, at every stage.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")
local CollectionService = game:GetService("CollectionService")

local Biomes = require(ReplicatedStorage:WaitForChild("Biomes"))
local QuotaConfig = require(ReplicatedStorage:WaitForChild("QuotaConfig"))
local Difficulty = require(ReplicatedStorage:WaitForChild("DifficultyConfig"))
local QuotaService = require(ServerScriptService:WaitForChild("QuotaService"))
local ChuteService = require(ServerScriptService:WaitForChild("ChuteService"))
local LootTools = require(ServerScriptService:WaitForChild("LootTools"))
local ExtractionService = require(ServerScriptService:WaitForChild("ExtractionService"))
local Profile = require(ServerScriptService:WaitForChild("PlayerProfile"))
local ClassService = require(ServerScriptService:WaitForChild("ClassService"))
local StagingService = require(ServerScriptService:WaitForChild("StagingService"))

local TIME = QuotaConfig.LIFT
local KILLED_BY = "the lift"
local HEADQUARTERS_UP = 600 -- studs above the lift the headquarters stands when the team carries on (well clear of everything)

local ElevatorService = {}
local kit = ServerStorage:WaitForChild("StationKit")
local shared = ReplicatedStorage:WaitForChild("StationKit")
local CompanyMark = require(ServerScriptService:WaitForChild("CompanyMark"))
local FLIP = CFrame.Angles(0, math.pi, 0)
local CAB = CFrame.new(0, 0, -30) -- the middle of the cab's floor, in the room (entrance at +Z, exit at -Z)

local voteRemote = ReplicatedStorage:FindFirstChild("LiftVote") or Instance.new("RemoteEvent")
voteRemote.Name = "LiftVote" -- client -> server: "return" / "continue"
voteRemote.Parent = ReplicatedStorage

local DARK = Color3.fromRGB(20, 18, 17)
local function block(parent, name, size, cf, seen)
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Color = DARK
	p.Material = Enum.Material.Slate
	p.Transparency = seen and 0 or 1
	p.CastShadow = seen or false
	p.Anchored = true
	p.Parent = parent
	return p
end

--// BUILDING ------------------------------------------------------
-- lamps hanging in the hall: x, z, and how they behave ("steady", "flicker", "dead")
local LAMPS = {
	{ -14, 32, "flicker" }, { 14, 24, "dead" }, { -14, 10, "steady" }, { 14, 0, "flicker" }, { -9, -14, "steady" }, { 9, -14, "flicker" },
}
-- the solid room behind the stonework (the meshes have no collisions): x, y, z, sx, sy, sz, seen
local SOLID = {
	{ 0, -1, 0, 90, 2, 90 }, { 0, -3.4, 0, 90, 2, 90, true }, { 0, 31.5, 0, 90, 2, 90, true },
	{ -24.6, 13, 0, 4, 30, 90 }, { 24.6, 13, 0, 4, 30, 90 }, { -27, 13, 0, 2, 34, 90, true }, { 27, 13, 0, 2, 34, 90, true },
	{ -25.5, 13, 43.2, 39, 34, 3.6, true }, { 25.5, 13, 43.2, 39, 34, 3.6, true }, { 0, 22.6, 43.2, 12, 16, 3.6, true },
	{ -25.5, 13, -43.2, 39, 34, 3.6, true }, { 25.5, 13, -43.2, 39, 34, 3.6, true }, { 0, 22.6, -43.2, 12, 16, 3.6, true },
	{ -15, 13, -20.6, 16.6, 30, 2.6 }, { 15, 13, -20.6, 16.6, 30, 2.6 }, { 0, 19.5, -20.6, 14, 14, 2.6 }, -- the lift's front
	{ -13.2, 13, -30, 2, 34, 22, true }, { 13.2, 13, -30, 2, 34, 22, true }, -- the shaft's sides
	{ -7.4, 6, -40, 1.6, 14, 4 }, { 7.4, 6, -40, 1.6, 14, 4 },
	-- what stands about in the hall
	{ 21, 3.2, 28.2, 2.4, 6.6, 9 }, { -19.4, 1.6, 27, 2.6, 3.2, 6.8 }, { -18.4, 2.6, 14.4, 3, 5.4, 3 }, { -15.4, 1.1, 13.6, 2.3, 2.2, 2.3 },
	{ 17.8, 1.3, -12, 2.8, 2.6, 2.8 }, { 17.6, 1, -9, 2.2, 2, 2.2 }, { 10.2, 1.6, 32, 3.4, 3.2, 7 }, { 13.7, 2, 14.4, 2, 5, 2 },
}
for _, z in ipairs({ 35, 21, 7, -7 }) do
	table.insert(SOLID, { -21.9, 10, z, 3, 20, 3.8 })
	table.insert(SOLID, { 21.9, 10, z, 3, 20, 3.8 })
end

local function buildHall(m, at)
	local hall = kit:WaitForChild("Room"):Clone()
	hall.Name = "Hall"
	hall:PivotTo(at * FLIP)
	hall.Parent = m
	local folder = Instance.new("Model")
	folder.Name = "Solid"
	for _, s in ipairs(SOLID) do
		block(folder, "Solid", Vector3.new(s[4], s[5], s[6]), at * CFrame.new(s[1], s[2], s[3]), s[7])
	end
	folder.Parent = m
	for _, l in ipairs(LAMPS) do
		if l[3] ~= "dead" then
			local holder = block(m, "LampLight", Vector3.new(0.4, 0.4, 0.4), at * CFrame.new(l[1], 19.3, l[2]))
			holder.CanCollide, holder.CanQuery, holder.CanTouch = false, false, false
			local light = Instance.new("SpotLight")
			light.Face = Enum.NormalId.Bottom
			light.Angle = 140
			light.Range = 46
			light.Brightness = 4.5
			light.Color = Color3.fromRGB(255, 190, 122)
			light.Shadows = true
			light.Parent = holder
			if l[3] == "flicker" then
				light:SetAttribute("Electric", true)
				CollectionService:AddTag(light, "TombFlicker") -- (SpinetinglerTorchLight)
			end
		end
	end
end

local function buildLift(m, at)
	local cab = at * CAB
	local lift = kit:WaitForChild("Lift"):Clone()
	lift.Name = "Lift"
	lift:PivotTo(cab * FLIP)
	-- one gate leaf in the kit: four in the lift (front and rear, left and right)
	for _, p in ipairs(lift:GetChildren()) do
		if p.Name:sub(1, 6) == "Gate__" then
			local rel = lift.Root.CFrame:ToObjectSpace(p.CFrame)
			for _, g in ipairs({ { "FrontL", -1, 1 }, { "FrontR", 1, 1 }, { "RearL", -1, -1 }, { "RearR", 1, -1 } }) do
				local leaf = p:Clone()
				leaf.Name = g[1] .. p.Name:sub(5)
				-- (shut, its middle is 3 off the centre line; LiftClient slides it out along X to open)
				leaf:SetAttribute("Gate", g[1])
				leaf.CFrame = cab * CFrame.new(g[2] * 3, 0, g[3] * 7.95) * (g[3] == 1 and FLIP or CFrame.new()) * rel
				leaf.Parent = lift
			end
			p:Destroy()
		end
	end
	for _, s in ipairs({
		{ "Side", -8, 6, 0, 0.8, 13, 17 }, { "Side", 8, 6, 0, 0.8, 13, 17 }, { "Top", 0, 12.6, 0, 17, 1, 17 },
		{ "Jamb", -7.2, 6, 7.9, 2.2, 13, 1 }, { "Jamb", 7.2, 6, 7.9, 2.2, 13, 1 }, { "Jamb", -7.2, 6, -7.9, 2.2, 13, 1 }, { "Jamb", 7.2, 6, -7.9, 2.2, 13, 1 },
		{ "Desk", 6.3, 2, 5.6, 1.6, 4, 1.3 },
	}) do
		block(lift, s[1], Vector3.new(s[5], s[6], s[7]), cab * CFrame.new(s[2], s[3], s[4]))
	end
	local front = block(lift, "FrontBar", Vector3.new(12.4, 12, 0.8), cab * CFrame.new(0, 6, 7.95))
	local rear = block(lift, "RearBar", Vector3.new(12.4, 12, 0.8), cab * CFrame.new(0, 6, -7.95))
	front.CanCollide = false
	front.CanQuery, rear.CanQuery = false, false
	-- the shaft's walls either side (LiftClient rolls copies of the same tile past while it travels)
	for _, side in ipairs({ -1, 1 }) do
		for k = -1, 2 do
			local t = shared:WaitForChild("Tile"):Clone()
			t.Name = "ShaftTile"
			t:PivotTo(cab * CFrame.new(side * 11.9, k * 13, 0) * CFrame.Angles(0, side * math.pi / 2, 0))
			t.Parent = lift
		end
	end
	local light = Instance.new("PointLight")
	light.Name = "CabLight"
	light.Range = 26
	light.Brightness = 1.8
	light.Color = Color3.fromRGB(255, 186, 112)
	light.Shadows = true
	light.Parent = lift:FindFirstChild("Bulb__Glow")
	lift:SetAttribute("State", "Waiting")
	lift:SetAttribute("StateAt", workspace:GetServerTimeNow())
	lift.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	CollectionService:AddTag(lift, "ExtractionLift")
	lift.Parent = m
	for _, side in ipairs({ -1, 1 }) do -- (inside, on both walls)
		CompanyMark.at(lift, cab * CFrame.new(side * 7.46, 1.8, 0) * CFrame.Angles(0, -side * math.pi / 2, 0), 4, 1.4)
	end
	return lift, front, rear
end

--// WHO IS ABOARD ---------------------------------------------------
-- everyone still alive in the run (downed counts: they can crawl in, or be revived)
local function survivors()
	local list = {}
	for _, plr in ipairs(Players:GetPlayers()) do
		local char = plr.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		if hum and hrp and not plr:GetAttribute("PermaDead") and not plr:GetAttribute("InIntro") and (hum.Health > 0 or char:GetAttribute("Downed")) then
			table.insert(list, { plr = plr, char = char, hum = hum, hrp = hrp })
		end
	end
	return list
end

local function inside(cab, pos)
	local p = cab:PointToObjectSpace(pos)
	return math.abs(p.X) < 7.6 and math.abs(p.Z) < 7.6 and p.Y > -2 and p.Y < 12
end

-- what everyone still alive has on them would sell for: loot (x rewards) and ore
local function inHand()
	local total = 0
	local oreAxe = ServerStorage:FindFirstChild("OreAxe") -- (OreSystem)
	for _, s in ipairs(survivors()) do
		local loot = LootTools.carried(s.plr)
		total += loot * Difficulty.mult("rewards")
		if oreAxe then
			local ok, v = pcall(oreAxe.Invoke, oreAxe, "worth", s.plr)
			total += ok and type(v) == "number" and v or 0
		end
	end
	return math.floor(total)
end

--// THE RIDE --------------------------------------------------------
local votes = nil -- [player] = "return" / "continue" while a vote is open (false = hasn't chosen)
voteRemote.OnServerEvent:Connect(function(plr, choice)
	if votes and votes[plr] ~= nil and (choice == "return" or choice == "continue") then
		votes[plr] = choice
	end
end)

local function setState(lift, state)
	lift:SetAttribute("StateAt", workspace:GetServerTimeNow())
	lift:SetAttribute("State", state)
	print("[Lift] " .. state)
end

-- anyone left outside (a late joiner, somebody flung through a wall) is put in the cab
local function gather(cab)
	for i, s in ipairs(survivors()) do
		if not inside(cab, s.hrp.Position) then
			s.char:PivotTo(cab * CFrame.new(((i - 1) % 4 - 1.5) * 2.4, 3.2, -1))
		end
	end
end

local function waitAboard(lift, cab, idx)
	local since
	while lift.Parent do
		local near = false
		for _, plr in ipairs(Players:GetPlayers()) do
			near = near or plr:GetAttribute("TombRoom") == idx
		end
		if near then
			local crew = survivors()
			local aboard, missing = 0, {}
			for _, s in ipairs(crew) do
				if inside(cab, s.hrp.Position) then
					aboard += 1
				else
					table.insert(missing, s.plr.DisplayName)
				end
			end
			lift:SetAttribute("Crew", #crew)
			lift:SetAttribute("Aboard", aboard)
			lift:SetAttribute("Missing", table.concat(missing, ", "))
			if #crew > 0 and aboard == #crew then
				if not since then
					since = os.clock()
					lift:SetAttribute("BoardAt", workspace:GetServerTimeNow() + TIME.boarding)
				end
				if os.clock() - since >= TIME.boarding then
					return true
				end
			elseif since then
				since = nil
				lift:SetAttribute("BoardAt", nil)
			end
			task.wait(0.2)
		else
			since = nil
			lift:SetAttribute("BoardAt", nil)
			task.wait(1)
		end
	end
	return false
end

-- the choice at the top: true = carry on. A tie, or nobody choosing in time, goes home (nothing can be lost there).
local function vote(lift)
	votes = {}
	for _, s in ipairs(survivors()) do
		votes[s.plr] = false
	end
	local ends = os.clock() + TIME.vote
	local ret, cont
	while true do
		local alive = {}
		for _, s in ipairs(survivors()) do
			alive[s.plr] = true
		end
		local open = 0
		ret, cont = 0, 0
		for plr, v in pairs(votes) do
			if not alive[plr] then
				votes[plr] = nil -- (left or died: their vote goes with them)
			elseif v == "return" then
				ret += 1
			elseif v == "continue" then
				cont += 1
			else
				open += 1
			end
		end
		lift:SetAttribute("VoteReturn", ret)
		lift:SetAttribute("VoteContinue", cont)
		if open == 0 or os.clock() >= ends then
			break
		end
		task.wait(0.15)
	end
	votes = nil
	return cont > ret
end

local function killAll(cab)
	ReplicatedStorage:SetAttribute("LiftFell", true)
	gather(cab) -- (nobody sits this one out)
	for _, s in ipairs(survivors()) do
		s.char:SetAttribute("KilledBy", KILLED_BY)
		s.char:SetAttribute("AllowDeath", true) -- (a real death: no guard, no going down. SpinetinglerRevive)
		s.hum:SetStateEnabled(Enum.HumanoidStateType.Dead, true)
		s.hum.Health = 0
		s.hum:ChangeState(Enum.HumanoidStateType.Dead)
	end
end

-- a dead player back in the run, in a new body. It appears in the cab; their loading screen then sends them up to the others
local function newBody(plr)
	plr:SetAttribute("Respawned", true) -- (SpinetinglerProgress: the same run, so no XP twice for the same rooms)
	plr:SetAttribute("PermaDead", nil)
	QuotaService.note(plr, "back")
	local old = plr.Character
	plr.Character = nil
	if old then
		old:Destroy()
	end
	ClassService.spawn(plr)
end

-- CONTINUE RUN: everybody goes back to the headquarters, the dead too, and jumps in again, landing in this cab
-- (IntroCutscene's PlayReturn). Comes back when they're down, or at once if it can't be done.
local function backToHeadquarters(lift, cab)
	local back = ServerStorage:FindFirstChild("PlayReturn")
	if not back then
		return
	end
	setState(lift, "Returned")
	local list, dead = {}, {}
	for _, s in ipairs(survivors()) do
		table.insert(list, s.plr)
	end
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr:GetAttribute("PermaDead") and not plr:GetAttribute("Extracted") then
			table.insert(dead, plr)
			StagingService.expect(plr)
		end
	end
	task.spawn(function()
		-- (not before the headquarters is open: that's when a loading screen that finishes puts its player up there)
		local t0 = os.clock()
		while ReplicatedStorage:GetAttribute("StagingState") ~= "Open" and os.clock() - t0 < 15 do
			task.wait(0.1)
		end
		for _, plr in ipairs(dead) do
			if plr.Parent == Players and plr:GetAttribute("PermaDead") then
				task.spawn(newBody, plr)
			end
		end
	end)
	pcall(back.Invoke, back, list, cab * CFrame.new(0, 3.2, 0), cab.Position + Vector3.new(0, HEADQUARTERS_UP, 0))
	for _, s in ipairs(survivors()) do
		if s.hum.Health > 0 then
			s.hum.Health = s.hum.MaxHealth -- (everybody starts afresh, not only the ones with new bodies)
		end
	end
	gather(cab)
end

local function run(model, lift, front, rear, cab, idx)
	if not waitAboard(lift, cab, idx) then
		return
	end
	front.CanCollide = true
	setState(lift, "Closing")
	task.wait(0.4)
	gather(cab)
	task.wait(TIME.closing - 0.4)

	local met = QuotaService.evaluate()
	lift:SetAttribute("Met", met)
	setState(lift, "Verdict")
	task.wait(TIME.verdict)

	if not met then
		setState(lift, "Falling")
		task.wait(TIME.descend)
		setState(lift, "Crashed")
		killAll(cab)
		return -- (nobody left: SpinetinglerSession ends the run)
	end

	setState(lift, "Ascending")
	task.wait(TIME.ascend)
	if #survivors() == 0 then
		return
	end
	lift:SetAttribute("VoteEnds", workspace:GetServerTimeNow() + TIME.vote)
	setState(lift, "Arrived")
	local carried = inHand()
	local nextTarget, over = QuotaService.preview(idx, carried)
	QuotaService.show(QuotaService.report("lift", { next = nextTarget, over = over, carried = carried, lift = lift }))
	local goOn = vote(lift)
	lift:SetAttribute("VoteEnds", nil)

	if not goOn then
		setState(lift, "Home")
		local out = survivors()
		for _, s in ipairs(out) do
			pcall(ExtractionService.payOut, s.plr) -- (objectives, valuables, photographs)
		end
		task.spawn(QuotaService.finish, "home") -- (first, so the last player out doesn't end the run a second time)
		for _, s in ipairs(out) do
			s.plr:SetAttribute("Extracted", true) -- (SpinetinglerProgress pays the run's XP)
		end
		return
	end

	QuotaService.nextStretch(idx, inHand())
	for _, s in ipairs(survivors()) do
		task.spawn(Profile.save, s.plr)
	end
	gather(cab)
	-- (from now on anyone new, or lost, is put in the cab: the way back is shut. TombGenerator reads it)
	model:SetAttribute("Passed", cab * CFrame.new(0, 3.5, 2))
	model:SetAttribute("ExitPos", model:GetAttribute("WayOut"))
	backToHeadquarters(lift, cab)
	if Biomes.isDeep(idx + 1) then
		lift:SetAttribute("Deep", true) -- (LiftClient: it stops at the bottom, not the top)
		setState(lift, "Descending")
		task.wait(TIME.deep)
		gather(cab)
	end
	setState(lift, "Open")
	task.wait(1.2)
	rear.CanCollide = false
end

-- Builds the room for number `idx` in `model`, centred on C (TombGenerator: entrance on +Z, exit on -Z).
function ElevatorService.build(model, C, idx)
	local at = CFrame.new(C)
	buildHall(model, at)
	local lift, front, rear = buildLift(model, at)
	ChuteService.build(model, at * CFrame.new(-19.6, 0, -13.2) * CFrame.Angles(0, -math.pi / 2, 0))
	model:SetAttribute("Half", 45)
	model:SetAttribute("WayOut", C + Vector3.new(0, 0, -41))
	task.spawn(function()
		while not model:IsDescendantOf(workspace) do
			task.wait(0.2)
		end
		local ok, err = pcall(run, model, lift, front, rear, at * CAB, idx)
		if not ok then
			warn("[Lift] " .. tostring(err))
			rear.CanCollide = false -- (never leave a team shut in)
			setState(lift, "Open")
		end
	end)
end

return ElevatorService
