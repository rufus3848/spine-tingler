--[[
	SPINETINGLER - LAYER 2: ENTRANCE, the Deep Catacombs (server)
	------------------------------------------------------------
	ModuleScript in ServerScriptService. TombGenerator calls build() for the room Biomes.isDeep says is this one (right behind
	the lift after the maze). It is one "room" in the room count, however far anybody walks.

	THE WORLD is DeepLayout's plan of one seed. The server only makes the SOLID parts (invisible), junction by junction, near
	players (SOLID_IN / SOLID_OUT), and takes them away when nobody is left there; every screen draws the stone for itself from
	the same seed (DeepClient). Nothing about the tunnels is ever sent, and nothing about them can be wrong on one screen.

	THE FACES. FACE_SPOTS of them, in places the seed fixes; any FACES (five) will do. Each has a prompt (E: FACE_REACH, FACE_TOUCH_TIME; where
	the body is gets checked here) that wakes it, once, for everybody. The fifth starts the countdown.

	THE WAY DOWN is always in the first chamber: the capped well everybody walks past on the way in. When the countdown ends
	the capstone falls in and there's a ladder. Once everybody alive is down it, the team is brought up to the headquarters
	(IntroCutscene's PlayReturn): ready up again and it's the jump into the next room, or leave for the lobby.

	NO CREATURES here yet (Biomes.ONLY.Catacombs is empty: every monster script asks it). To add one: list it there, and move it
	along DeepLayout's arms (layout:node(x, y).arms), as CaveNav does in the caves.

	What everyone sees comes from attributes of ReplicatedStorage, so a late joiner gets it all by itself:
	  DeepSeed, DeepOrigin   the world          DeepFaces  "01001": which are awake      DeepFaceAt  server time of the last one
	  DeepEndsAt             server time the way down opens (set by the fifth face)      DeepOpenAt  server time it did
	  DeepShown  "00100": which are marked on every screen (SHOW_AFTER, then one every SHOW_EVERY seconds)
	Player: DeepLeaving (server time they went down the shaft: DeepClient fades the screen). DeepWaiting (down it, held at the bottom until everybody
	else who's alive down here is in too: SpinetinglerSpectate lets them watch the others).
	Admin / testing: ServerStorage.AdminDeep:Invoke(player, "face" | "all" | "hurry" | "well" | "show" | "stats").
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local DeepConfig = require(ReplicatedStorage:WaitForChild("DeepConfig"))
local DeepLayout = require(ReplicatedStorage:WaitForChild("DeepLayout"))
local DeepDress = require(ReplicatedStorage:WaitForChild("DeepDress"))
local QuotaConfig = require(ReplicatedStorage:WaitForChild("QuotaConfig"))
local Difficulty = require(ReplicatedStorage:WaitForChild("DifficultyConfig"))
local LootTools = require(ServerScriptService:WaitForChild("LootTools"))

local DeepCatacombs = {}

DeepCatacombs.HALF = 5200 -- the "room" is a square this far to each side, north of the lift
DeepCatacombs.BELOW = 175 -- the room under the ladder is this much lower than the tunnels: deeper than any sound of what hunts there carries (the brute's heartbeat: 160)
local LADDER = Vector3.new(0, 0, -2.95) -- where the ladder stands in the well: the far side, facing the way in
local PIT = 17 -- studs down: an unseen floor, so nobody who jumps falls past the point they're taken from
local FOSSIL_KIND = "Quarry Fossil"
local STONE = Color3.fromRGB(120, 98, 72)

local current -- the run's catacombs, while they exist

local function now()
	return workspace:GetServerTimeNow()
end

local function publish(name, value)
	ReplicatedStorage:SetAttribute(name, value)
end

local function solidPart(size, cf, round)
	local p = Instance.new("Part")
	p.Name = "DeepSolid"
	p.Anchored = true
	p.Size = size
	p.CFrame = cf
	p.Color = STONE
	p.Material = Enum.Material.Limestone
	p.Transparency = 1
	p.CastShadow = false
	p.CanTouch = false
	if round then
		p.Shape = Enum.PartType.Cylinder
	end
	return p
end

-- a body that counts: alive, on its feet
local function standing(plr)
	local char = plr.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if hum and hrp and hum.Health > 0 and not char:GetAttribute("Downed") and not plr:GetAttribute("InIntro") then
		return hrp, char
	end
	return nil
end

--// ONE JUNCTION, SOLID ---------------------------------------------
local function dressed(self, x, y)
	local node = self.layout:node(x, y)
	return node, DeepDress.build(self.layout, node)
end

-- a fossil at this junction? (the same answer every time; once somebody has it, it's gone for the run)
local function addFossil(self, cell, node, d)
	if #d.finds == 0 or self.taken[node.key] or node.poi == "Root" or node.poi == "Face" then
		return
	end
	local chance = DeepConfig.FOSSIL_CHANCE[node.poi] or (node.exits == 1 and DeepConfig.FOSSIL_CHANCE.deadEnd) or DeepConfig.FOSSIL_CHANCE.other
	local h = DeepLayout.hash
	if h(self.seed, node.x, node.y, 40) >= Difficulty.lootChance(chance) then
		return
	end
	local rng = Random.new(math.floor(h(self.seed, node.x, node.y, 41) * 2 ^ 31))
	local id = QuotaConfig.pickLoot(rng, FOSSIL_KIND)
	local at = d.finds[rng:NextInteger(1, #d.finds)]
	-- (lying as it was left: tipped, and sunk a little into whatever it lies on)
	local cf = CFrame.new(self.origin) * at * CFrame.new(0, -0.08, 0) * CFrame.Angles(math.rad(rng:NextNumber(-24, 24)), 0, math.rad(rng:NextNumber(-24, 24)))
	local tool = LootTools.loot(id, QuotaConfig.valueOf(id, self.idx), cf)
	tool.Handle.Anchored = true -- (TombGenerator's setupItem lets go of it when it's picked up)
	local glow = tool.Handle:FindFirstChild("ItemGlow")
	if glow then
		glow:Destroy() -- (nothing down here shines: you find it with your torch or not at all)
	end
	tool.Parent = cell.model
	cell.fossil = tool
end

local function loadCell(self, x, y)
	local key = DeepLayout.key(x, y)
	if self.cells[key] then
		return
	end
	local node, d = dressed(self, x, y)
	local cell = { x = x, y = y, model = Instance.new("Model") }
	cell.model.Name = "Cell_" .. key
	self.cells[key] = cell
	local at = CFrame.new(self.origin)
	for _, s in d.solid do
		solidPart(s[1], at * s[2], s[3]).Parent = cell.model
	end
	addFossil(self, cell, node, d)
	cell.model.Parent = self.folder
end

local function unloadCell(self, key)
	local cell = self.cells[key]
	self.cells[key] = nil
	if cell.fossil and cell.fossil.Parent ~= cell.model then
		self.taken[key] = true
	end
	cell.model:Destroy()
end

-- keeps the stone solid round every player
local function stream(self)
	local want = {}
	for _, plr in Players:GetPlayers() do
		local hrp = plr.Character and plr.Character:FindFirstChild("HumanoidRootPart")
		local rel = hrp and hrp.Position - self.origin
		-- (from the lift hall on, so it's there before the gates open)
		if rel and rel.Z < 90 and rel.Y > -45 and rel.Y < 70 and math.abs(rel.X) < DeepCatacombs.HALF then
			for _, c in self.layout:near(rel, DeepConfig.SOLID_OUT) do
				local key = c[1] .. "," .. c[2]
				if c[3] <= DeepConfig.SOLID_IN then
					want[key] = c
				elseif want[key] == nil then
					want[key] = false -- (keep it if it's there)
				end
			end
		end
	end
	want["0,0"] = want["0,0"] or { 0, 0, 0 } -- (the way in, always)
	for key in self.cells do
		if want[key] == nil then
			unloadCell(self, key)
		end
	end
	local made = 0
	for key, c in want do
		if c and not self.cells[key] then
			loadCell(self, c[1], c[2])
			made += 1
			if made % 4 == 0 then
				task.wait() -- (a few a frame)
				if not self.model.Parent then
					return
				end
			end
		end
	end
end

--// THE WELL ---------------------------------------------------------
local function buildWell(self)
	local at = CFrame.new(self.origin + self.layout:node(0, 0).pos)
	local well = Instance.new("Model")
	well.Name = "Well"
	-- (the shaft: solid all the way down, whether or not the cap is on)
	for k = 0, 3 do
		solidPart(Vector3.new(9, 26, 1.4), at * CFrame.Angles(0, k * math.pi / 2, 0) * CFrame.new(0, -13, 4.35)).Parent = well
	end
	solidPart(Vector3.new(9, 2, 9), at * CFrame.new(0, -PIT - 1, 0)).Parent = well
	local lid = solidPart(Vector3.new(1, 8.6, 8.6), at * CFrame.new(0, 2.75, 0) * CFrame.Angles(0, 0, math.pi / 2), true)
	lid.Name = "Lid"
	lid.Parent = well
	well.Parent = self.model
	self.well, self.lid, self.wellAt = well, lid, at
end

local function openWell(self)
	if self.open then
		return
	end
	self.open = true
	self.lid:Destroy()
	local rungs = Instance.new("TrussPart")
	rungs.Name = "Ladder"
	rungs.Anchored = true
	rungs.Size = Vector3.new(2, 24, 2)
	rungs.CFrame = self.wellAt * CFrame.new(LADDER + Vector3.new(0, -8.4, 0))
	rungs.Transparency = 1
	rungs.Parent = self.well
	publish("DeepOpenAt", now())
	print("[Deep] the way down is open")
end

--// THE FACES ----------------------------------------------------------
local function publishFaces(self)
	local s = ""
	for _, f in self.faces do
		s ..= f.awake and "1" or "0"
	end
	publish("DeepFaces", s)
end

local function wake(self, k, who)
	local f = self.faces[k]
	if not f or f.awake or self.awake >= DeepConfig.FACES then
		return false
	end
	f.awake = true
	f.hand:Destroy()
	self.awake += 1
	publish("DeepFaceAt", now())
	publishFaces(self)
	print(("[Deep] %s woke face %d (%d of %d)"):format(who, k, self.awake, DeepConfig.FACES))
	if self.awake == DeepConfig.FACES then
		for _, other in self.faces do
			other.hand:Destroy() -- (five have heard: the rest sleep on)
		end
		self.endsAt = now() + DeepConfig.COUNTDOWN
		publish("DeepEndsAt", self.endsAt)
	end
	return true
end

local function buildFaces(self)
	self.faces = {}
	for k, c in self.layout:faceCells() do
		local _, d = dressed(self, c[1], c[2])
		local at = d.face[2]
		local f = { awake = false, cell = c, normal = d.face[3], at = self.origin + at.Position + d.face[3] * 1.6 }
		self.faces[k] = f
		local hand = solidPart(Vector3.one, CFrame.new(f.at + f.normal * 0.6 + Vector3.new(0, 3.2, 0)))
		hand.Name = "FaceTouch"
		hand.CanCollide, hand.CanQuery, hand.AudioCanCollide = false, false, false
		local prompt = Instance.new("ProximityPrompt")
		prompt.ActionText, prompt.ObjectText = "Touch", "Stone face"
		prompt.HoldDuration, prompt.MaxActivationDistance, prompt.RequiresLineOfSight = DeepConfig.FACE_TOUCH_TIME, DeepConfig.FACE_REACH, false
		prompt.Parent = hand
		hand.Parent = self.model
		f.hand = hand
		prompt.Triggered:Connect(function(plr)
			local hrp = plr:GetAttribute("TombRoom") == self.idx and standing(plr)
			if hrp and (hrp.Position - hand.Position).Magnitude < DeepConfig.FACE_REACH + 4 then
				wake(self, k, plr.Name)
			end
		end)
	end
end

-- time's getting on: the sleeping face nearest to anybody on their feet is given away, to everyone. One at a time
local function showFace(self)
	local best, near = nil, math.huge
	for _, f in self.faces do
		if not f.awake and not f.shown then
			for _, plr in Players:GetPlayers() do
				local hrp = plr:GetAttribute("TombRoom") == self.idx and standing(plr)
				local d = hrp and (hrp.Position - f.at).Magnitude or 1e6
				if d < near then
					best, near = f, d
				end
			end
		end
	end
	if best then
		best.shown = true
		local s = ""
		for _, f in self.faces do
			s ..= f.shown and "1" or "0"
		end
		publish("DeepShown", s)
		print(("[Deep] a face is marked, %.0f studs off"):format(near))
	end
end
local function watchClock(self, t)
	if not self.showAt then
		for _, plr in Players:GetPlayers() do
			if plr:GetAttribute("Biome") == "Catacombs" then
				self.showAt = t + DeepConfig.SHOW_AFTER
			end
		end
	elseif t >= self.showAt and self.awake < DeepConfig.FACES then
		self.showAt = t + DeepConfig.SHOW_EVERY
		showFace(self)
	end
end

--// GOING DOWN ------------------------------------------------------------
local BLACK = 0.7 -- seconds until the screen is dark (DeepClient)

-- is there anybody alive down here who isn't in the well? (Down counts: they may yet be picked up. Dead, gone home or in another room doesn't)
local function someoneLeft(self)
	for _, plr in Players:GetPlayers() do
		if plr:GetAttribute("Biome") == "Catacombs" and plr:GetAttribute("Alive") and not plr:GetAttribute("PermaDead") and not plr:GetAttribute("Extracted") and not self.leaving[plr] then
			return true
		end
	end
	return false
end

local function goDown(self)
	local team = {}
	for plr, l in self.leaving do
		if l.going then
			continue
		end
		l.going = true
		if l.waiting then
			plr:SetAttribute("DeepWaiting", nil)
			plr:SetAttribute("DeepLeaving", now()) -- (dark again)
		end
		table.insert(team, { plr = plr, l = l })
	end
	if #team == 0 then
		return
	end
	task.delay(BLACK, function()
		-- into the next room first (so Layer 2 is behind them, whatever happens)...
		local list, land = {}, nil
		for n, e in team do
			local l = e.l
			if l.hrp.Parent then
				self.descend(e.plr, l.char)
				land = land or l.char:GetPivot()
				l.char:PivotTo(l.char:GetPivot() * CFrame.new((n - 1) * 4 - 6, 0, 0)) -- (next to each other, not inside)
				table.insert(list, e.plr)
			end
			self.leaving[e.plr] = nil
		end
		-- ...and from there up to the headquarters. Comes back when they've jumped down again, or at once if it can't be done
		local back = ServerStorage:FindFirstChild("PlayReturn")
		if back and #list > 0 then
			pcall(back.Invoke, back, list, land)
		end
		for _, e in team do
			if e.l.hrp.Parent then
				e.l.hrp.Anchored = false
				e.l.hrp.AssemblyLinearVelocity = Vector3.zero
			end
		end
	end)
end

local function watchShaft(self)
	if not self.open then
		return
	end
	local t = os.clock()
	for _, plr in Players:GetPlayers() do
		local char = plr.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		if hrp and not self.leaving[plr] then
			local p = self.wellAt:PointToObjectSpace(hrp.Position)
			if math.abs(p.X) < 5 and math.abs(p.Z) < 5 and p.Y < -DeepConfig.EXIT_DEPTH then
				self.leaving[plr] = { at = t, char = char, hrp = hrp }
				plr:SetAttribute("DeepLeaving", now())
				hrp.Anchored = true -- (held in the dark until the screen has gone black)
			end
		end
	end
	for plr, l in self.leaving do
		if not plr.Parent then
			self.leaving[plr] = nil
		end
	end
	if next(self.leaving) and not someoneLeft(self) then
		goDown(self)
		return
	end
	for plr, l in self.leaving do
		if not l.waiting and not l.going and t - l.at > BLACK then
			l.waiting = true
			l.hrp.CFrame = self.wellAt * CFrame.new(0, -PIT - 6, 0) -- (under the floor of the shaft, or the next one lands on their head)
			plr:SetAttribute("DeepWaiting", true)
		end
	end
end

--// THE ROOM ----------------------------------------------------------------
-- Builds the catacombs in `model` as room `idx`. `door` = the middle of the lift's rear doorway, on the floor (they lie to its
-- north). descend(plr, char) puts a player in the next room. Returns the room's middle, half size, safe spot and the next
-- room's middle.
function DeepCatacombs.build(model, door, idx, rng, descend)
	local seed = rng:NextInteger(1, 2 ^ 30)
	local layout = DeepLayout.new(seed)
	local self = {
		model = model, idx = idx, seed = seed, layout = layout, origin = door, descend = descend,
		cells = {}, taken = {}, awake = 0, leaving = {}, open = false,
	}
	self.folder = Instance.new("Folder")
	self.folder.Name = "Solid"
	self.folder.Parent = model
	buildWell(self)
	buildFaces(self)
	loadCell(self, 0, 0)
	for _, name in { "DeepEndsAt", "DeepOpenAt", "DeepFaceAt", "DeepSealed", "DeepShown" } do
		publish(name, nil)
	end
	publishFaces(self)
	publish("DeepOrigin", door)
	publish("DeepSeed", seed)
	current = self
	print(("[Deep] seed %d"):format(seed))

	task.spawn(function()
		while not model:IsDescendantOf(workspace) do
			task.wait(0.2)
		end
		local nextStream = 0
		while model:IsDescendantOf(workspace) do
			task.wait(0.1)
			local t = os.clock()
			if self.endsAt and not self.open and now() >= self.endsAt then
				openWell(self)
			end
			watchShaft(self)
			watchClock(self, t)
			if t >= nextStream then
				local ok, err = pcall(stream, self)
				if not ok then
					warn("[Deep] " .. tostring(err))
				end
				nextStream = os.clock() + 0.3
			end
		end
		-- (everybody has gone on: TombGenerator deleted the room)
		if current == self then
			current = nil
			for _, name in { "DeepSeed", "DeepOrigin", "DeepFaces", "DeepFaceAt", "DeepEndsAt", "DeepOpenAt", "DeepSealed", "DeepShown" } do
				publish(name, nil)
			end
		end
	end)

	local rootAt = door + layout:node(0, 0).pos
	local stand = rootAt + Vector3.new(0, 3.2, 10.5)
	return {
		C = door - Vector3.new(0, 0, DeepCatacombs.HALF),
		half = DeepCatacombs.HALF,
		safe = CFrame.lookAt(stand, stand - Vector3.zAxis),
		nextC = rootAt - Vector3.new(0, DeepCatacombs.BELOW, 0),
	}
end

-- the lift's end is walled up once the lift hall has been deleted (TombGenerator's sealEntrance)
function DeepCatacombs.seal(model)
	if current and current.model == model and not current.sealed then
		current.sealed = true
		solidPart(Vector3.new(16, 18, 2), CFrame.new(current.origin + Vector3.new(0, 8, 0))).Parent = model
		publish("DeepSealed", true)
	end
end

--// TESTING -------------------------------------------------------------------
local admin = Instance.new("BindableFunction")
admin.Name = "AdminDeep"
admin.OnInvoke = function(plr, what)
	local self = current
	if not self then
		return false
	end
	local char = plr and plr.Character
	if what == "stats" then
		local cells, parts = 0, 0
		for _, c in self.cells do
			cells += 1
			parts += #c.model:GetChildren()
		end
		return { seed = self.seed, cells = cells, parts = parts, awake = self.awake, open = self.open, endsAt = self.endsAt }
	elseif what == "all" then
		for k in self.faces do
			wake(self, k, "admin")
		end
	elseif what == "hurry" and self.endsAt and not self.open then
		self.endsAt = now() + 10
		publish("DeepEndsAt", self.endsAt)
	elseif what == "show" then
		self.showAt = 0 -- (now)
	elseif what == "well" and char then
		char:PivotTo(CFrame.lookAt(self.wellAt.Position + Vector3.new(0, 3.2, 9), self.wellAt.Position + Vector3.new(0, 3.2, 0)))
	elseif what == "face" and char then
		for _, f in self.faces do
			if not f.awake then
				loadCell(self, f.cell[1], f.cell[2])
				local at = f.at + f.normal * 5 + Vector3.new(0, 3.2, 0)
				char:PivotTo(CFrame.lookAt(at, at - f.normal))
				break
			end
		end
	else
		return false
	end
	return true
end
admin.Parent = ServerStorage

return DeepCatacombs
