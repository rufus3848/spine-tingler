--[[
	SPINETINGLER - What an expedition leaves in the rooms (server)
	------------------------------------------------------------
	ModuleScript in ServerScriptService (the game). TombGenerator calls dress() on every ordinary room it has just
	built (never the tight passages, the lift rooms, the maze or Layer 2), and this adds:
	  - a well every WELL.every rooms, to fill a flask at
	  - whatever the three objectives still need finding (ObjectiveConfig: prop, from)
	  - crew 13's pages (StoryConfig.NOTES), in order; CrewNoteClient shows them
	  - a curio now and then (QuotaConfig.LOOT, kind "Novelty")
	If something doesn't fit in a room, the next room gets it. If a room is deleted with an objective's thing
	still in it, another one is put further on: an objective can always still be done.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")
local Players = game:GetService("Players")
local CollectionService = game:GetService("CollectionService")

local QuotaConfig = require(ReplicatedStorage:WaitForChild("QuotaConfig"))
local NoveltyConfig = require(ReplicatedStorage:WaitForChild("NoveltyConfig"))
local Difficulty = require(ReplicatedStorage:WaitForChild("DifficultyConfig"))
local CatacombKit = require(ServerScriptService:WaitForChild("CatacombKit")) -- (Studio only, not in the repo)
local LootTools = require(ServerScriptService:WaitForChild("LootTools"))
local ObjectiveService = require(ServerScriptService:WaitForChild("ObjectiveService"))
local EquipmentService = require(ServerScriptService:WaitForChild("EquipmentService"))
local CompanyMark = require(ServerScriptService:WaitForChild("CompanyMark"))
local Story = require(ReplicatedStorage:WaitForChild("StoryConfig"))
require(ServerScriptService:WaitForChild("NoveltyService")) -- (runs the curios)

--// CONFIG ------------------------------------------------------
local HALF = 36 -- inside half-size of a room (TombGenerator's HALF)
local WELL = { from = 4, every = 9 }
local GENERATOR = { near = 25, seconds = 20, stall = 8, noise = 70 } -- studs, seconds near it in all, seconds alone before it dies
local CRATE_NOISE = 45
-- where the firm painted its name on its things: { from where (looking at it), width, height }
local MARKS = {
	PropCrate = { CFrame.new(0, 1.5, -5) * CFrame.Angles(0, math.pi, 0), 2.2, 0.9 },
	PropGenerator = { CFrame.new(0, 2.4, -6) * CFrame.Angles(0, math.pi, 0), 2.4, 0.9 },
	PropCase = { CFrame.new(0, 4, 0) * CFrame.Angles(-math.pi / 2, 0, 0), 1.3, 0.6 },
}
local SOUNDS = {
	water = { "rbxassetid://9117948597", 0.6 },
	paper = { "rbxassetid://9117233449", 0.8 },
	latch = { "rbxassetid://9118047781", 0.6 },
	knock = { "rbxassetid://9120918417", 1 },
	giggle = { "rbxassetid://114003927940942", 0.7 },
	start = { "rbxassetid://136132917853307", 0.9 },
	engine = { "rbxassetid://86237059218057", 0.6 },
}
--// END CONFIG --------------------------------------------------

local ExpeditionProps = {}

local kit = ReplicatedStorage:WaitForChild("StationKit")
local DIRS = { [0] = Vector3.new(0, 0, -1), Vector3.new(1, 0, 0), Vector3.new(0, 0, 1), Vector3.new(-1, 0, 0) }

local function sound(parent, key, looped, reach)
	local s = Instance.new("Sound")
	s.Name = key
	s.SoundId, s.Volume, s.Looped = SOUNDS[key][1], SOUNDS[key][2], looped or false
	s.RollOffMaxDistance = reach or 70
	s.Parent = parent
	return s
end

local function noise(plr, pos, radius)
	local ev = ServerStorage:FindFirstChild("CreatureNoise")
	if ev and plr then
		ev:Fire(plr, pos, radius)
	end
end

--// FINDING ROOM ---------------------------------------------------
local function params(room)
	local o = OverlapParams.new()
	o.FilterType = Enum.RaycastFilterType.Include
	o.FilterDescendantsInstances = { room.model }
	return o
end

local function clear(room, cf, size)
	for _, p in ipairs(workspace:GetPartBoundsInBox(cf, size, params(room))) do
		if p.CanCollide and p.Transparency < 0.95 or p.Name == "Solid" then
			return false
		end
	end
	return true
end

-- against a clear stretch of wall, front into the room (catacomb rooms). size: the space it needs
local function wallSpot(room, size, rng)
	local first = rng:NextInteger(0, 3)
	for k = 0, 3 do
		local s = (first + k) % 4
		if not (room.open and room.open[s]) then
			local d = DIRS[s]
			local along = Vector3.new(math.abs(d.Z), 0, math.abs(d.X))
			for _, a in ipairs((s == room.entranceSide or s == room.exitSide) and { -23, 23 } or { 0, -13, 13, -23, 23 }) do
				local pos = room.C + d * (HALF - size.Z / 2 - 1.2) + along * a
				local cf = CFrame.lookAt(pos, pos - d)
				if clear(room, cf * CFrame.new(0, size.Y / 2 + 0.6, 0), size) then
					return cf
				end
			end
		end
	end
	return nil
end

-- in a cave: a spot with `size` clear round it, facing the way through. The only true floor there is the line down the
-- middle of the tunnel (CatacombKit.tunnelRoute): behind the rock you see there are hidden gaps, so nothing may be looked
-- for from the room's middle. beside: something solid, so it stands clear of the way through
local BESIDE = 1.6 -- studs kept free between it and the middle of the tunnel
local function caveSpot(room, size, rng, tries, beside)
	local route = CatacombKit.tunnelRoute(room.model)
	if not route or #route < 3 then
		return nil
	end
	local ray = RaycastParams.new()
	ray.FilterType = Enum.RaycastFilterType.Include
	ray.FilterDescendantsInstances = { room.model }
	local hx, hz = size.X / 2, size.Z / 2
	for _ = 1, tries or 60 do
		local i = rng:NextInteger(2, #route - 1)
		local way = (route[i + 1] - route[i - 1]) * Vector3.new(1, 0, 1)
		if way.Magnitude > 0.05 then
			local side = way.Unit:Cross(Vector3.yAxis) * (rng:NextNumber() < 0.5 and -1 or 1)
			local out = beside and rng:NextNumber(hz + BESIDE, hz + BESIDE + 4) or rng:NextNumber(0, 3)
			local eye = route[i] + Vector3.new(0, 2.6, 0)
			local hit = not workspace:Raycast(eye, side * out, ray) and workspace:Raycast(eye + side * out, Vector3.new(0, -5, 0), ray)
			local ok = hit and hit.Instance.Name == "CaveFloorSolid" and hit.Normal.Y > 0.8
			if ok and beside then
				for _, q in ipairs(route) do -- (the tunnel bends: clear of all of it, not just of this bit)
					ok = ok and ((q - hit.Position) * Vector3.new(1, 0, 1)).Magnitude >= hz + BESIDE - 0.1
				end
			end
			if ok then
				local cf = CFrame.lookAt(hit.Position, hit.Position - side)
				local mid = hit.Position + Vector3.new(0, 1.8, 0)
				ok = not workspace:Raycast(mid, Vector3.new(0, size.Y - 1.8, 0), ray)
				for _, c in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }) do
					ok = ok and not workspace:Raycast(mid, cf:VectorToWorldSpace(Vector3.new(c[1] * hx, 0, c[2] * hz)), ray)
				end
				if ok then
					return cf
				end
			end
		end
	end
	return nil
end

-- a bare patch of floor `r` studs round and `h` high, anywhere in the room
local function floorSpot(room, r, h, rng, tries)
	if room.tunnel then
		return caveSpot(room, Vector3.new(r * 1.7, h, r * 1.7), rng, tries)
	end
	local ray = RaycastParams.new()
	ray.FilterType = Enum.RaycastFilterType.Include
	ray.FilterDescendantsInstances = { room.model }
	for _ = 1, tries or 40 do
		local at = room.C + Vector3.new(rng:NextNumber(-HALF + r, HALF - r), 5, rng:NextNumber(-HALF + r, HALF - r))
		local hit = workspace:Raycast(at, Vector3.new(0, -9, 0), ray)
		if hit and hit.Normal.Y > 0.8 then
			local mid = hit.Position + Vector3.new(0, 1.6, 0)
			local ok = not workspace:Raycast(mid, Vector3.new(0, h, 0), ray)
			for i = 0, 7 do
				local a = i * math.pi / 4
				ok = ok and not workspace:Raycast(mid, Vector3.new(math.cos(a), 0, math.sin(a)) * r, ray)
			end
			if ok then
				return CFrame.new(hit.Position) * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0)
			end
		end
	end
	return nil
end

-- something solid that stands against a wall, or beside the way through a cave
local function standing(room, size, rng)
	if room.tunnel then
		return caveSpot(room, size - Vector3.new(1.4, 0, 1.4), rng, 150, true)
	end
	return wallSpot(room, size, rng)
end

--// PUTTING THINGS DOWN ----------------------------------------------
-- a kit model at `cf` (its foot), with one invisible box to walk into if `solid` = { size, offset }
local function put(room, name, cf, solid)
	local m = kit:WaitForChild(name):Clone()
	m:PivotTo(cf)
	for _, p in ipairs(m:GetDescendants()) do
		if p:IsA("BasePart") then
			p.Anchored, p.CanCollide, p.CanTouch = true, false, false
		end
	end
	if solid then
		local box = Instance.new("Part")
		box.Name = "Solid"
		box.Anchored, box.Transparency, box.CanTouch, box.CastShadow = true, 1, false, false
		box.Size, box.CFrame = solid[1], cf * CFrame.new(solid[2])
		box.Parent = m
	end
	m.Parent = room.model
	local mark = MARKS[name]
	if mark then
		CompanyMark.on(m, cf * mark[1], mark[2], mark[3])
	end
	return m
end

local function prompt(m, text, object, hold, y)
	local pp = Instance.new("ProximityPrompt")
	pp.ActionText, pp.ObjectText, pp.HoldDuration = text, object, hold or 0
	pp.MaxActivationDistance = 9
	pp.RequiresLineOfSight = false
	local a = Instance.new("Attachment")
	a.Position = Vector3.new(0, y or 1.5, 0)
	a.Parent = m.PrimaryPart
	pp.Parent = a
	return pp
end

-- on their feet and really next to it
local function reaches(plr, m)
	local char = plr.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	return hum and hrp and hum.Health > 0 and not char:GetAttribute("Downed")
		and (hrp.Position - m:GetPivot().Position).Magnitude < 16
end

local function lamp(m, color, range, y)
	local l = Instance.new("PointLight")
	l.Color, l.Range, l.Brightness = color, range, 0.9
	local a = Instance.new("Attachment")
	a.Position = Vector3.new(0, y, 0)
	a.Parent = m.PrimaryPart
	l.Parent = a
	return l
end

--// THE OBJECTIVES' THINGS ---------------------------------------------
-- each returns what it put down (nil: no room for it here), and is found by calling advance()
local PROPS = {}

local function treasure(id)
	return function(room, idx, rng)
		local cf = floorSpot(room, 3, 6, rng)
		if not cf then
			return nil
		end
		local tool = LootTools.loot(id, QuotaConfig.valueOf(id, idx), cf)
		tool.Handle.Anchored = true
		tool.Parent = room.model
		local conn
		conn = tool.AncestryChanged:Connect(function()
			local p = tool.Parent
			local plr = p and (Players:GetPlayerFromCharacter(p) or p:IsA("Backpack") and p.Parent)
			if plr then
				conn:Disconnect()
				ObjectiveService.advance("loot", id, plr)
			end
		end)
		return tool
	end
end
PROPS.Ruby = treasure("ruby")
PROPS.Relic = treasure("relic")

function PROPS.Documents(room, _, rng)
	local cf = floorSpot(room, 3, 6, rng)
	local m = cf and put(room, "PropDocuments", cf)
	if m then
		lamp(m, Color3.fromRGB(255, 226, 180), 6, 1)
		prompt(m, "Take", "Case file").Triggered:Connect(function(plr)
			if reaches(plr, m) and m.Parent then
				local at = Instance.new("Attachment")
				at.WorldPosition = m:GetPivot().Position
				at.Parent = workspace.Terrain
				sound(at, "paper"):Play()
				game:GetService("Debris"):AddItem(at, 3)
				m:Destroy()
				ObjectiveService.advance("documents", nil, plr)
			end
		end)
	end
	return m
end

function PROPS.Case(room, _, rng)
	local cf = floorSpot(room, 3.5, 6, rng)
	local m = cf and put(room, "PropCase", cf)
	if m then
		lamp(m, Color3.fromRGB(190, 230, 190), 7, 1.2)
		local pp = prompt(m, "Open", "Survey case", 0.8)
		pp.Triggered:Connect(function(plr)
			if reaches(plr, m) then
				pp:Destroy()
				sound(m.PrimaryPart, "latch"):Play()
				ObjectiveService.advance("case", nil, plr)
			end
		end)
	end
	return m
end

function PROPS.Ritual(room, _, rng)
	local cf = floorSpot(room, 4.5, 7, rng)
	local m = cf and put(room, "PropRitual", cf)
	if m then
		lamp(m, Color3.fromRGB(255, 150, 70), 16, 1.2)
		CollectionService:AddTag(m, "RitualEvidence")
	end
	return m
end

function PROPS.Crate(room, _, rng)
	local cf = standing(room, Vector3.new(5, 5, 5), rng)
	local m = cf and put(room, "PropCrate", cf, { Vector3.new(3.2, 3, 3.2), Vector3.new(0, 1.5, 0) })
	if m then
		local knock = sound(m.PrimaryPart, "knock", false, 90)
		local pp = prompt(m, "Listen", "Chained crate", 3)
		local done = false
		task.spawn(function()
			while m.Parent and not done do
				knock:Play()
				task.wait(rng:NextNumber(3, 7))
			end
		end)
		pp.Triggered:Connect(function(plr)
			if not done and reaches(plr, m) then
				done = true
				pp:Destroy()
				sound(m.PrimaryPart, "giggle"):Play()
				noise(plr, m:GetPivot().Position, CRATE_NOISE)
				ObjectiveService.advance("crate", nil, plr)
			end
		end)
	end
	return m
end

function PROPS.Generator(room, _, rng)
	local cf = standing(room, Vector3.new(10.5, 7, 5), rng)
	local m = cf and put(room, "PropGenerator", cf, { Vector3.new(8.6, 4.4, 2.8), Vector3.new(0.3, 2.2, 0) })
	if m then
		local G = GENERATOR
		local pp = prompt(m, "Start it", "Generator", 2, 2.5)
		local engine = sound(m.PrimaryPart, "engine", true, 140)
		local light = lamp(m, Color3.fromRGB(255, 60, 40), 12, 5)
		pp.Triggered:Connect(function(plr)
			if not pp.Enabled or not reaches(plr, m) then
				return
			end
			pp.Enabled = false
			sound(m.PrimaryPart, "start", false, 140):Play()
			engine:Play()
			m:SetAttribute("Running", true) -- (ItemFxClient turns the flywheel)
			local near, alone, lastNoise = 0, 0, 0
			while m.Parent and near < G.seconds and alone < G.stall do
				local dt = task.wait(0.25)
				local who
				for _, p in ipairs(Players:GetPlayers()) do
					local char = p.Character
					local hrp = char and char:FindFirstChild("HumanoidRootPart")
					if hrp and p:GetAttribute("Alive") and not char:GetAttribute("Downed") and (hrp.Position - m:GetPivot().Position).Magnitude <= G.near then
						who = p
						break
					end
				end
				if who then
					near, alone = near + dt, 0
					if os.clock() - lastNoise > 5 then
						lastNoise = os.clock()
						noise(who, m:GetPivot().Position, G.noise)
					end
				else
					alone += dt
				end
				m:SetAttribute("Warm", math.floor(near / G.seconds * 100))
			end
			if near >= G.seconds then
				light.Color, light.Range, light.Brightness = Color3.fromRGB(255, 226, 170), 40, 1.6
				ObjectiveService.advance("generator", nil, plr)
			elseif m.Parent then
				engine:Stop()
				m:SetAttribute("Running", nil)
				pp.Enabled = true -- (it died: start again)
			end
		end)
	end
	return m
end

--// WELLS -------------------------------------------------------------
local function well(room, _, rng)
	local cf = standing(room, Vector3.new(9, 9, 7.5), rng)
	local m = cf and put(room, "PropWell", cf, { Vector3.new(5.6, 3, 5.6), Vector3.new(0, 1.5, 0) })
	if m then
		local splash = sound(m.PrimaryPart, "water")
		prompt(m, "Fill your flask", "Well", 0.8, 3).Triggered:Connect(function(plr)
			if reaches(plr, m) and EquipmentService.refill(plr) then
				splash:Play()
			end
		end)
	end
	return m
end

--// CREW 13'S PAGES ------------------------------------------------------
local nextNote = 1
local function page(room, rng)
	local cf = floorSpot(room, 2, 5, rng, 25)
	if not cf then
		return false
	end
	local m = Instance.new("Model")
	m.Name = "CrewNote"
	local p = Instance.new("Part")
	p.Name = "Paper"
	p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch = true, false, false, false
	p.Size, p.CFrame = Vector3.new(1.1, 0.03, 1.4), cf * CFrame.new(0, 0.05, 0)
	p.Color, p.Material = Color3.fromRGB(176, 163, 134), Enum.Material.SmoothPlastic
	p.Parent = m
	m.PrimaryPart = p
	local sg = Instance.new("SurfaceGui") -- (handwriting, too small to make out: read it)
	sg.Face, sg.SizingMode, sg.PixelsPerStud, sg.LightInfluence, sg.MaxDistance = Enum.NormalId.Top, Enum.SurfaceGuiSizingMode.PixelsPerStud, 120, 1, 30
	sg.Parent = p
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency, l.Position, l.Size = 1, UDim2.fromScale(0.1, 0.08), UDim2.fromScale(0.8, 0.84)
	l.FontFace, l.TextSize, l.TextWrapped = Font.new("rbxasset://fonts/families/SpecialElite.json"), 10, true
	l.TextXAlignment, l.TextYAlignment = Enum.TextXAlignment.Left, Enum.TextYAlignment.Top
	l.TextColor3, l.Text = Color3.fromRGB(38, 30, 25), Story.NOTES[nextNote].text
	l.Parent = sg
	m.Parent = room.model
	lamp(m, Color3.fromRGB(255, 226, 180), 6, 1)
	prompt(m, "Read", "Torn page", 0, 0.6):SetAttribute("CrewNote", nextNote)
	return true
end

--// EVERY ROOM -------------------------------------------------------
local nextWell = WELL.from
local placed = {} -- [prop] = { nextAt = room, live = { Instance } }

function ExpeditionProps.dress(room, idx, rng)
	if room.passage or idx < 2 then
		return
	end
	if idx >= nextWell and well(room, idx, rng) then
		nextWell = idx + WELL.every
	end
	local note = Story.NOTES[nextNote]
	if note and idx >= note.room and page(room, rng) then
		print(("[Expedition] room %d: crew 13's page %d"):format(idx, nextNote))
		nextNote += 1
	end
	for _, o in ipairs(ObjectiveService.list()) do
		local prop = o.def.prop
		if prop and o.have < o.need then
			local rec = placed[prop]
			if not rec then
				rec = { nextAt = o.def.from + rng:NextInteger(0, 5), live = {} }
				placed[prop] = rec
			end
			for i = #rec.live, 1, -1 do
				if not rec.live[i]:IsDescendantOf(workspace) then
					table.remove(rec.live, i) -- (found, or its room is gone)
				end
			end
			if idx >= rec.nextAt and o.have + #rec.live < o.need then
				local thing = PROPS[prop](room, idx, rng)
				if thing then
					table.insert(rec.live, thing)
					rec.nextAt = idx + rng:NextInteger(2, 4)
					print(("[Expedition] room %d: %s"):format(idx, prop))
					break -- (one of them a room: they'd end up on top of each other)
				end
			end
		end
	end
	if idx >= NoveltyConfig.FROM_ROOM and rng:NextNumber() < Difficulty.lootChance(NoveltyConfig.PER_ROOM) then
		local cf = floorSpot(room, 2.5, 5, rng, 20)
		local id = cf and QuotaConfig.pickLoot(rng, "Novelty")
		if id then
			local tool = LootTools.loot(id, QuotaConfig.valueOf(id, idx), cf)
			tool.Handle.Anchored = true
			tool.Parent = room.model
		end
	end
end

return ExpeditionProps
