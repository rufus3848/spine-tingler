--[[
	SPINETINGLER - The headquarters (server): the hall every expedition starts in
	------------------------------------------------------------
	ModuleScript in ServerScriptService (the game). IntroCutscene calls build() once: an abandoned research hall
	around the shaft above Room 1. It replaced the Paris street (ParisStreetBuilder is still here: swap the one
	line in IntroCutscene to go back to it).

	The hall is a Blender model (assets/Headquarters/source/build_hq.py): ServerStorage.StationKit.Headquarters is
	what you see, HeadquartersLayout says where the invisible walls, the lights and the stations go.

	THE STATIONS (folder "Stations"; StagingClient keeps their signs up to date for each player)
	  Locker_<class>   a bay for each class: somebody dressed as it, its sign, its abilities, a prompt to take it
	  Cabinet_<item>   the six equipment cabinets: the thing itself, what it does, a prompt that opens the shop on it
	  ShopCounter      the quartermaster's counter: opens the shop
	  FieldRadio       the terminal on the briefing table: report ready. Its "Board" is the big team screen
	  ObjectiveBoard   the three objectives of this expedition (ObjectiveService)

	build() returns the staging area StagingService runs:
	  { face, centre, half, spawns, prompts, coffins, model, onAllReady(), openForJump() }
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")
local TweenService = game:GetService("TweenService")
local CollectionService = game:GetService("CollectionService")

local Layout = require(ServerScriptService:WaitForChild("HeadquartersLayout"))
local ObjectiveService = require(ServerScriptService:WaitForChild("ObjectiveService"))
local ClassConfig = require(ReplicatedStorage:WaitForChild("ClassConfig"))
local ClassAvatar = require(ReplicatedStorage:WaitForChild("ClassAvatar"))
local EquipmentConfig = require(ReplicatedStorage:WaitForChild("EquipmentConfig"))
local ObjectiveConfig = require(ReplicatedStorage:WaitForChild("ObjectiveConfig"))
local HorrorUI = require(ReplicatedStorage:WaitForChild("HorrorUI"))
local Story = require(ReplicatedStorage:WaitForChild("StoryConfig"))
local CompanyMark = require(ServerScriptService:WaitForChild("CompanyMark"))

--// CONFIG ------------------------------------------------------
-- the lights: { range, brightness, colour, cone in degrees (nil = shines all round), shadows }
local LIGHTS = {
	lamp = { 40, 2.1, Color3.fromRGB(255, 214, 164), 125, true },
	work = { 26, 1.7, Color3.fromRGB(255, 206, 150) },
	bay = { 13, 1.5, Color3.fromRGB(255, 222, 184) },
	cabinet = { 11, 1.3, Color3.fromRGB(222, 232, 240) },
	board = { 24, 1.5, Color3.fromRGB(255, 220, 176) },
	dim = { 20, 0.5, Color3.fromRGB(255, 190, 130) },
	red = { 13, 1.1, Color3.fromRGB(255, 34, 24) },
}
local GUARD_HALF = 8.8 -- the invisible fence round the shaft (half its width)
local SPAWNS = { { -4.5, 46 }, { 4.5, 46 }, { 0, 49 }, { -9, 48 }, { 9, 48 }, { 0, 43 } }
local GLOW_READY = 3 -- how bright the shaft glows red once the team is ready
-- The hall was modelled with five class bays. The sixth (the Priest's) is the same bay again, BAY_STEP further
-- along the wall: a copy of all five moved five places on, so its first is the new one and the rest are
-- behind the end wall. A pillar covers the bit of the next one that would stick out into the room.
local BAY_STEP = 8
local BAY_PILLAR = { size = Vector3.new(6.4, 13, 3), at = Vector3.new(-31.05, 6.5, 61.1) }
local BAY_PILLAR_HEAD = { size = Vector3.new(6.8, 2.7, 3.3), at = Vector3.new(-30.9, 11.75, 60.95) } -- (over the next bay's sign)
local NO_COFFIN = 1 -- (the coffin spot the sixth bay took; five are left, one for everybody in a full team)
--// END CONFIG --------------------------------------------------

local C, F = HorrorUI.Colors, HorrorUI.Fonts

local HeadquartersBuilder = {}

-- the sixth bay's places, worked out from the fifth's (HeadquartersLayout is generated, so not in there)
for _, name in ipairs({ "Class", "ClassPlate", "ClassScreen" }) do
	local a = Layout.anchors[name .. 5]
	Layout.anchors[name .. 6] = Layout.anchors[name .. 6] or { a[1], a[2], a[3] + BAY_STEP, a[4] }
end

function HeadquartersBuilder.build(m, hole, _holeHalf, helpers)
	local part = helpers.part
	local base = CFrame.new(hole)
	local ghost = { Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false }

	local function at(name)
		local a = assert(Layout.anchors[name], "no anchor " .. name)
		return base * CFrame.new(a[1], a[2], a[3]) * CFrame.Angles(0, -math.rad(a[4]), 0) -- (its front, -Z, faces the room)
	end

	--// 1. THE HALL -------------------------------------------------
	local kit = ServerStorage:WaitForChild("StationKit"):WaitForChild("Headquarters"):Clone()
	kit:PivotTo(base)
	for _, p in ipairs(kit:GetChildren()) do
		if p:IsA("BasePart") and p.Name:match("^ClassBays__") then
			local copy = p:Clone()
			copy.CFrame += Vector3.new(0, 0, BAY_STEP * 5)
			copy.Parent = kit
		end
	end
	kit.Parent = m
	for _, p in ipairs({ BAY_PILLAR, BAY_PILLAR_HEAD }) do
		part(m, "BayPillar", p.size, base * CFrame.new(p.at), Color3.fromRGB(70, 66, 60), Enum.Material.Concrete)
	end
	local walls = Instance.new("Folder")
	walls.Name = "Collision"
	walls.Parent = m
	for _, c in ipairs(Layout.colliders) do
		part(walls, "Solid", Vector3.new(c[1], c[2], c[3]), base * CFrame.new(c[4], c[5], c[6]) * CFrame.Angles(0, -math.rad(c[7]), 0), Color3.new(), Enum.Material.Concrete, { Transparency = 1, CastShadow = false })
	end
	local z5 = Layout.anchors.Class5[3]
	for _, c in ipairs({ { 6, 0.7, 7.4, -31, 0.35, z5 }, { 5.8, 11, 0.5, -31.1, 5.5, z5 + 3.6 } }) do -- (the sixth bay's floor and side)
		part(walls, "Solid", Vector3.new(c[1], c[2], c[3]), base * CFrame.new(c[4], c[5], c[6] + BAY_STEP), Color3.new(), Enum.Material.Concrete, { Transparency = 1, CastShadow = false })
	end
	local lamps = Instance.new("Folder")
	lamps.Name = "Lights"
	lamps.Parent = m
	local lights = table.clone(Layout.lights)
	table.insert(lights, { "bay", -29.4, 10.2, z5 + BAY_STEP })
	for i, l in ipairs(lights) do
		local def = LIGHTS[l[1]]
		local holder = part(lamps, "Light_" .. l[1], Vector3.one * 0.2, base * CFrame.new(l[2], l[3], l[4]), def[3], Enum.Material.SmoothPlastic, ghost)
		local light = Instance.new(def[4] and "SpotLight" or "PointLight")
		light.Range, light.Brightness, light.Color, light.Shadows = def[1], def[2], def[3], def[5] or false
		if def[4] then
			light.Angle, light.Face = def[4], Enum.NormalId.Bottom
		end
		light.Parent = holder
		if l[1] == "lamp" and i % 5 == 0 then
			CollectionService:AddTag(holder, "HeadquartersFlicker") -- (StagingClient makes it stutter)
		elseif l[1] == "red" then
			CollectionService:AddTag(holder, "HeadquartersWarning") -- (and these breathe)
		end
	end

	--// 2. THE SHAFT ------------------------------------------------
	local guards = {}
	for _, s in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
		local size = s[1] ~= 0 and Vector3.new(1, 14, GUARD_HALF * 2 + 1) or Vector3.new(GUARD_HALF * 2 + 1, 14, 1)
		table.insert(guards, part(m, "HoleGuard", size, base * CFrame.new(s[1] * GUARD_HALF, 7, s[2] * GUARD_HALF), Color3.new(), Enum.Material.SmoothPlastic, { Transparency = 1, CanQuery = false, CanTouch = false, CastShadow = false }))
	end
	local glowPart = part(m, "HoleGlow", Vector3.one * 0.4, base * CFrame.new(0, -4, 0), Color3.new(), Enum.Material.SmoothPlastic, ghost)
	local glow = Instance.new("PointLight")
	glow.Color, glow.Range, glow.Brightness = Color3.fromRGB(255, 40, 28), 26, 0.7
	glow.Parent = glowPart

	--// 3. THE STATIONS ---------------------------------------------
	local stations = Instance.new("Folder")
	stations.Name = "Stations"
	stations.Parent = m
	local prompts = {}
	local function station(name)
		local s = Instance.new("Model")
		s.Name = name
		s.Parent = stations
		return s
	end
	-- a lit screen or a painted sign: an invisible sheet with a SurfaceGui called Sign on its front
	local function screen(parent, name, cf, w, h, pps)
		local p = part(parent, name, Vector3.new(w, h, 0.05), cf, Color3.new(), Enum.Material.SmoothPlastic, ghost)
		local sg = Instance.new("SurfaceGui")
		sg.Name = "Sign"
		sg.Face = Enum.NormalId.Front
		sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		sg.PixelsPerStud = pps or 60
		sg.LightInfluence = 0.15
		sg.Brightness = 1.3
		sg.MaxDistance = 90
		sg.Parent = p
		return sg
	end
	local function text(sg, name, str, y, h, size, font, color, props)
		local l = Instance.new("TextLabel")
		l.Name = name
		l.BackgroundTransparency = 1
		l.Position, l.Size = UDim2.new(0.04, 0, y, 0), UDim2.new(0.92, 0, h, 0)
		l.FontFace, l.TextSize, l.TextColor3, l.Text = font, size, color, str
		l.TextWrapped = true
		l.TextXAlignment = Enum.TextXAlignment.Left
		for k, v in pairs(props or {}) do
			l[k] = v
		end
		l.Parent = sg
		return l
	end
	local function picture(sg, cell, pos, size)
		local i = Instance.new("ImageLabel")
		local s = EquipmentConfig.ICONS
		i.Name = "Icon"
		i.BackgroundTransparency = 1
		i.Image = s.image
		i.ImageRectOffset, i.ImageRectSize = Vector2.new(cell[1], cell[2]) * s.cell, Vector2.one * s.cell
		i.Position, i.Size = pos, size
		i.Parent = sg
		return i
	end
	local CENTRE = { TextXAlignment = Enum.TextXAlignment.Center }
	local TOP = { TextYAlignment = Enum.TextYAlignment.Top }
	-- a prompt in front of a station. action: asks StagingService; open = { tab, item }: only opens this player's menu
	local function prompt(parent, cf, object, actionText, action, value, open)
		local p = part(parent, "Prompt", Vector3.one * 0.4, cf, Color3.new(), Enum.Material.SmoothPlastic, ghost)
		local pp = Instance.new("ProximityPrompt")
		pp.ObjectText, pp.ActionText = object, actionText
		pp.MaxActivationDistance = 9
		pp.RequiresLineOfSight = false
		pp.Exclusivity = Enum.ProximityPromptExclusivity.OnePerButton
		if action then
			pp:SetAttribute("StagingAction", action)
			pp:SetAttribute("StagingValue", value)
			table.insert(prompts, pp)
		else
			pp:SetAttribute("OpenTab", open[1])
			pp:SetAttribute("OpenItem", open[2])
			CollectionService:AddTag(pp, "HeadquartersOpen")
		end
		pp.Parent = p
	end

	-- A. the class bays
	for i, id in ipairs(ClassConfig.ORDER) do
		if not Layout.anchors["Class" .. i] then
			warn("[Headquarters] no bay left for the class " .. id .. ": it can still be picked in the menu")
			break
		end
		local def = ClassConfig.get(id)
		local s = station("Locker_" .. id)
		s:SetAttribute("ClassId", id)
		local plate = screen(s, "Plate", at("ClassPlate" .. i) * CFrame.new(0, 0, -0.06), 6.8, 1.8)
		text(plate, "Title", def.name, 0, 0.62, 62, F.title, C.text, CENTRE)
		text(plate, "Status", "", 0.62, 0.32, 26, F.techBold, C.bloodBright, CENTRE)
		local info = screen(s, "Info", at("ClassScreen" .. i) * CFrame.new(0, 0, -0.04), 2.4, 3.1, 100)
		text(info, "Role", def.role, 0.03, 0.07, 15, F.techBold, C.bloodBright)
		text(info, "Blurb", def.blurb, 0.11, 0.24, 17, F.body, C.text, TOP)
		text(info, "Abilities", "+ " .. table.concat(def.abilities, "\n+ "), 0.37, 0.4, 15, F.tech, C.text, TOP)
		text(info, "Kit", ("STARTS WITH\nAXE, FLASHLIGHT, %d MEDKIT%s"):format(ClassConfig.medkits(id), ClassConfig.medkits(id) == 1 and "" or "S"), 0.8, 0.18, 14, F.tech, C.muted, TOP)
		prompt(s, at("Class" .. i) * CFrame.new(0, 2.6, -3.4), def.name, "Take this class", "class", id)
		task.spawn(function() -- (dressing somebody takes a moment: the hall doesn't wait for it)
			local ok, body = pcall(ClassAvatar.preview, id)
			if ok and body then
				-- (preview stands at the origin with its feet on the floor)
				body:PivotTo(at("Class" .. i) * body:GetPivot())
				body.Parent = s
			elseif not ok then
				warn("[Headquarters] no figure for " .. id .. ": " .. tostring(body))
			end
		end)
	end

	-- B. the equipment cabinets
	for i, id in ipairs(EquipmentConfig.CABINETS) do
		local def = EquipmentConfig.byId[id]
		local s = station("Cabinet_" .. id)
		s:SetAttribute("ItemId", id)
		local plate = screen(s, "Plate", at("GearPlate" .. i) * CFrame.new(0, 0, -0.06), 6.2, 1.4)
		text(plate, "Title", def.name, 0, 0.62, 48, F.title, C.text, CENTRE)
		text(plate, "Status", "", 0.62, 0.32, 21, F.techBold, C.bloodBright, CENTRE)
		local info = screen(s, "Info", at("GearScreen" .. i) * CFrame.new(0, 0.9, -0.16), 4.4, 1.9, 80)
		text(info, "Blurb", def.blurb, 0, 1, 20, F.body, C.text, { Size = UDim2.fromScale(1, 1), Position = UDim2.new(), BackgroundTransparency = 0.12, BackgroundColor3 = C.black, TextXAlignment = Enum.TextXAlignment.Center })
		local n = #def.models
		for k, name in ipairs(def.models) do
			local src = ReplicatedStorage.StationKit:FindFirstChild(name)
			if src then
				local model = src:Clone()
				local size = model:GetExtentsSize()
				model:ScaleTo(math.min(1, 2.9 / size.Y, (n > 1 and 1.75 or 3) / math.max(size.X, size.Z)))
				model:PivotTo(at("Gear" .. i) * CFrame.new((k - (n + 1) / 2) * 1.95, 0, 0) * CFrame.Angles(0, math.rad((k - (n + 1) / 2) * 12), 0))
				model.Parent = s
			end
		end
		prompt(s, at("Gear" .. i) * CFrame.new(0, 1, -3), def.name, "Look at it", nil, nil, { def.carry and "gear" or "shop", id })
	end

	-- C. the quartermaster
	local shop = station("ShopCounter")
	text(screen(shop, "Plate", at("ShopSign") * CFrame.new(0, 0, -0.08), 18, 1.7), "Title", "QUARTERMASTER", 0, 1, 78, F.title, C.text, CENTRE)
	local till = screen(shop, "Till", at("ShopScreen") * CFrame.new(0, 0, -0.06), 3.8, 2.4, 90)
	text(till, "Head", "YOUR FUNDS", 0.08, 0.15, 24, F.tech, C.muted)
	text(till, "Money", "", 0.26, 0.34, 62, F.title, C.text) -- (each screen shows that player's own: StagingClient)
	text(till, "Foot", "NO CREDIT. NO REFUNDS.\nNO QUESTIONS.", 0.66, 0.28, 19, F.tech, C.bloodBright, TOP)
	prompt(shop, at("Shop") * CFrame.new(0, 0.6, -0.6), "Quartermaster", "Buy and upgrade", nil, nil, { "shop" })

	-- D. the ready terminal, and the team on the wall screen
	local radio = station("FieldRadio")
	local ready = screen(radio, "Screen", at("ReadyScreen") * CFrame.new(0, 0, -0.04), 2.3, 1.5, 120)
	text(ready, "Head", "EXPEDITION", 0.06, 0.2, 26, F.tech, C.muted, CENTRE)
	text(ready, "Count", "0 / 0 READY", 0.3, 0.5, 46, F.title, C.text, CENTRE)
	local team = screen(radio, "Board", at("Roster") * CFrame.new(0, 0, -0.05), 9, 7)
	text(team, "Title", "THE TEAM", 0.03, 0.1, 38, F.title, C.text)
	for k = 1, 8 do
		text(team, "Row" .. k, "", 0.14 + (k - 1) * 0.085, 0.08, 23, F.tech, C.muted, { TextTruncate = Enum.TextTruncate.AtEnd, TextWrapped = false })
	end
	text(team, "Difficulty", "", 0.84, 0.07, 24, F.techBold, C.text)
	text(team, "Host", "", 0.91, 0.06, 18, F.tech, C.muted)
	prompt(radio, at("Ready") * CFrame.new(0, 0.4, -0.6), "Field terminal", "Report ready", "toggleReady")

	-- E. the objective board
	local board = station("ObjectiveBoard")
	local sg = screen(board, "Paper", at("Board") * CFrame.new(0, 0, -0.06), 22.6, 11, 45)
	text(sg, "Head", "THIS EXPEDITION", 0.02, 0.1, 62, F.title, C.text, CENTRE)
	text(sg, "Foot", "ALL THREE ARE THE TEAM'S. YOU CAN LEAVE WITHOUT THEM: YOU'RE PAID FOR WHAT GOT DONE, IF YOU GET OUT.", 0.91, 0.07, 23, F.tech, C.muted, CENTRE)
	for i, o in ipairs(ObjectiveService.list()) do
		local def = o.def
		local card = Instance.new("Frame")
		card.Name = "Objective" .. i
		card.Position, card.Size = UDim2.new(0.02 + (i - 1) * 0.325, 0, 0.13, 0), UDim2.new(0.31, 0, 0.77, 0)
		card.BackgroundColor3, card.BackgroundTransparency, card.BorderSizePixel = C.black, 0.12, 0
		card.Parent = sg
		HorrorUI.stroke(card, C.blood, 2)
		picture(card, def.icon, UDim2.new(0.5, -62, 0.03, 0), UDim2.fromOffset(124, 124))
		text(card, "Name", def.name, 0.37, 0.17, 33, F.title, C.text, CENTRE)
		text(card, "Desc", def.desc, 0.55, 0.17, 21, F.body, C.muted, { TextXAlignment = Enum.TextXAlignment.Center, TextYAlignment = Enum.TextYAlignment.Top })
		text(card, "Goal", def.goal, 0.72, 0.13, 19, F.techBold, C.text, CENTRE)
		text(card, "Pay", ("%s   £%d EACH"):format(ObjectiveConfig.LEVELS[def.level], ObjectiveConfig.REWARD[def.level]), 0.84, 0.08, 21, F.techBold, C.bloodBright, CENTRE)
		text(card, "Client", "CLIENT: " .. Story.client(def.id), 0.92, 0.06, 17, F.tech, C.muted, CENTRE)
	end

	-- F. whose hall it is (StoryConfig): the firm's name over the team screen, notices either side of the way in,
	--    its stencil on the crates
	local firm = station("Firm")
	local over = screen(firm, "Name", at("Roster") * CFrame.new(0, 6, -0.05), 14, 2.6)
	text(over, "Company", Story.COMPANY, 0, 0.72, 108, F.title, C.text, CENTRE)
	text(over, "Trade", Story.TRADE, 0.74, 0.22, 24, F.techBold, C.text, CENTRE)
	for _, n in ipairs({ { "rules", -14.5 }, { "crews", 14.5 } }) do
		local words = Story.NOTICES[n[1]]
		local paper = screen(firm, "Notice_" .. n[1], base * CFrame.new(n[2], 7, 61.94), 4.4, 5.4, 70)
		paper.LightInfluence, paper.Brightness = 0.6, 1 -- (that wall is nearly black)
		local sheet = Instance.new("Frame")
		sheet.Name, sheet.Size, sheet.BorderSizePixel, sheet.BackgroundColor3 = "Paper", UDim2.fromScale(1, 1), 0, Color3.fromRGB(176, 163, 134)
		sheet.Parent = paper
		local ink = Color3.fromRGB(38, 30, 25)
		text(sheet, "Firm", Story.COMPANY, 0.04, 0.08, 22, F.title, ink, CENTRE)
		text(sheet, "Head", words[1], 0.13, 0.13, 38, F.title, ink, CENTRE)
		text(sheet, "Words", words[2], 0.3, 0.66, 24, F.body, ink, { TextYAlignment = Enum.TextYAlignment.Top, Position = UDim2.fromScale(0.09, 0.3), Size = UDim2.fromScale(0.82, 0.66) })
	end
	for _, c in ipairs({ { 28.4, 0.84, 3.6, 22, -90, 1.05 }, { -28, 0.88, 7.4, 30, 90, 1.1 }, { 11, 1.2, -30, 12, 0, 1.5 } }) do -- (x, y, z, turn, seen from, half its width)
		-- (the crates' collision boxes are turned the other way from the crates you see: go by the ones you see)
		CompanyMark.at(walls, base * CFrame.new(c[1], c[2], c[3]) * CFrame.Angles(0, math.rad(c[5] + c[4]), 0) * CFrame.new(0, 0, c[6]), 1.7, 0.7)
	end

	--// THE STAGING AREA ---------------------------------------------
	local area = {
		face = Vector3.new(0, 0, -1),
		centre = base * CFrame.new(0, 0, 14),
		half = Vector3.new(35, 30, 49),
		spawns = {},
		prompts = prompts,
		coffins = {},
		model = m,
	}
	for _, s in ipairs(SPAWNS) do
		table.insert(area.spawns, hole + Vector3.new(s[1], 0, s[2]))
	end
	for i = 1, 6 do
		if i ~= NO_COFFIN then
			table.insert(area.coffins, at("Coffin" .. i))
		end
	end

	-- the team is ready: the railing sinks into the floor and the shaft glows
	function area.onAllReady()
		for _, p in ipairs(kit:GetChildren()) do
			if p:IsA("BasePart") and p.Name:match("^Fence__") then
				TweenService:Create(p, TweenInfo.new(2, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { CFrame = p.CFrame - Vector3.new(0, 5, 0) }):Play()
			end
		end
		TweenService:Create(glow, TweenInfo.new(2.2, Enum.EasingStyle.Sine), { Brightness = GLOW_READY }):Play()
		local steam = m:FindFirstChild("HoleMouth") and m.HoleMouth:FindFirstChild("Steam")
		if steam then
			steam.Rate = 18
			steam.Color = ColorSequence.new(Color3.fromRGB(150, 110, 110))
		end
	end

	-- (the players are anchored by now: IntroCutscene)
	function area.openForJump()
		for _, g in ipairs(guards) do
			g:Destroy()
		end
		for _, p in ipairs(kit:GetChildren()) do
			if p.Name:match("^Fence__") then
				p:Destroy()
			end
		end
	end

	return area
end

return HeadquartersBuilder
