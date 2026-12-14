--[[
	SPINETINGLER - Builds the modification room (LOBBY place)
	------------------------------------------------------------
	ModuleScript in ServerScriptService (the LOBBY place). ModRoomServer calls ModRoomBuilder.build()
	once when the server starts; it makes workspace.ModRoom (anchored, script-free):
	  Corridor, Room           walls, floors, ceilings, pipes, lights (the only parts that collide)
	  Door                     Frame, Leaf (a Model pivoted on its hinge: Body, Bolts, Wheel), Lamps,
	                           Block (the invisible part that actually stops people: the server toggles it)
	  PanelOut / PanelIn       the hand scanners either side of the door
	  Station                  Pad (the prompt), Ring (a Model, moved by every client), Screens, Arm, Console
	  Radio                    Body, Speaker (the music comes out of this part), Needle, Led
	  Props                    workstations, surgical chair, cabinets, bench, tanks

	THE KIT: the furniture and fittings are modelled in Blender (assets/ModRoom/source/build_room_kit.py)
	and exported as one GLB per piece into ReplicatedStorage.ModRoomKit (a Model per kit, named after
	the kit). Each piece is cloned and pivoted to its placement. The parts code below is the fallback:
	if a kit is missing, that piece is built from parts exactly as before, so the room always works.
	Kit part names carry a material token ("Body__Metal"); finishKit strips it and sets the material.

	Every point is in ROOM space (ModRoomConfig): x across, y up from the floor, z from the door inwards.
	Screens are parts tagged "ModScreen" (attribute Kind); ModRoomClient draws on them.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local C = require(ReplicatedStorage:WaitForChild("ModRoomConfig"))
local O = C.ORIGIN

local ModRoomBuilder = {}

--// LOOK ------------------------------------------------------------
local COL = {
	steel = Color3.fromRGB(116, 122, 126),
	steelDark = Color3.fromRGB(62, 67, 71),
	graphite = Color3.fromRGB(32, 35, 38),
	black = Color3.fromRGB(14, 15, 17),
	concrete = Color3.fromRGB(84, 82, 78),
	concreteDark = Color3.fromRGB(58, 57, 55),
	hazard = Color3.fromRGB(198, 158, 42),
	rust = Color3.fromRGB(104, 66, 44),
	rubber = Color3.fromRGB(24, 25, 27),
	cyan = Color3.fromRGB(96, 214, 232),
	warm = Color3.fromRGB(255, 226, 188),
	amber = Color3.fromRGB(255, 170, 70),
	red = Color3.fromRGB(214, 58, 52),
	green = Color3.fromRGB(90, 220, 140),
	tank = Color3.fromRGB(74, 92, 80),
	wood = Color3.fromRGB(92, 58, 36),
	glass = Color3.fromRGB(150, 190, 200),
}
local M = Enum.Material

-- the kit's material tokens (the names end "__<Token>" in the GLBs)
local TOKEN_MATERIAL = {
	Metal = M.Metal,
	DiamondPlate = M.DiamondPlate,
	SmoothPlastic = M.SmoothPlastic,
	Rubber = M.Rubber,
	Fabric = M.Fabric,
	Leather = M.Leather,
	Wood = M.Wood,
	WoodPlanks = M.WoodPlanks,
	Concrete = M.Concrete,
	Glass = M.Glass,
	Neon = M.Neon,
}
-- kit parts of these materials are for looking at, not walking into (as the parts build was)
local DECOR_TOKENS = { Rubber = true, Fabric = true, Glass = true, Neon = true, SmoothPlastic = true }
-- named kit parts that stay non-collidable
local DECOR_NAMES = { Knuckle = true, Speaker = true, Needle = true, Led = true, LockerLed = true, Key1 = true, Key2 = true, Key3 = true, SurgicalLens = true }

local KIT = ReplicatedStorage:FindFirstChild("ModRoomKit")
if not KIT then
	warn("ModRoomBuilder: ReplicatedStorage.ModRoomKit is missing, the room is built from parts")
end

-- one anchored part; cf is in ROOM space. opts: collide, shape, transparency, reflect, name
local function part(parent, name, size, cf, color, material, opts)
	opts = opts or {}
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.CFrame = O * cf
	p.Color = color
	p.Material = material or M.Metal
	p.Shape = opts.shape or Enum.PartType.Block
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.CanCollide = opts.collide == true
	p.CanQuery = opts.collide == true or opts.query == true
	p.CanTouch = false
	p.Transparency = opts.transparency or 0
	p.Reflectance = opts.reflect or 0
	p.CastShadow = opts.shadow ~= false
	p.Parent = parent
	return p
end
local function at(x, y, z, rx, ry, rz)
	return CFrame.new(x, y, z) * CFrame.Angles(math.rad(rx or 0), math.rad(ry or 0), math.rad(rz or 0))
end
-- a cylinder between two room-space points
local function rod(parent, name, a, b, diameter, color, material, opts)
	local mid, len = (a + b) / 2, (b - a).Magnitude
	local cf = CFrame.lookAt(mid, b) * CFrame.Angles(0, math.rad(90), 0) -- (a cylinder's axis is its X)
	opts = opts or {}
	opts.shape = Enum.PartType.Cylinder
	return part(parent, name, Vector3.new(len, diameter, diameter), cf, color, material, opts)
end
local function folder(parent, name)
	local f = Instance.new("Folder")
	f.Name = name
	f.Parent = parent
	return f
end
local function model(parent, name)
	local m = Instance.new("Model")
	m.Name = name
	m.Parent = parent
	return m
end
local function spot(p, face, color, brightness, range, angle, shadows)
	local l = Instance.new("SpotLight")
	l.Face = face
	l.Color = color
	l.Brightness = brightness
	l.Range = range
	l.Angle = angle
	l.Shadows = shadows ~= false
	l.Parent = p
	return l
end
local function glow(p, color, brightness, range)
	local l = Instance.new("PointLight")
	l.Color = color
	l.Brightness = brightness
	l.Range = range
	l.Shadows = false
	l.Parent = p
	return l
end
local function screen(parent, name, size, cf, kind)
	local s = part(parent, name, size, cf, COL.black, M.SmoothPlastic, { reflect = 0.05 })
	s:SetAttribute("Kind", kind)
	CollectionService:AddTag(s, "ModScreen")
	return s
end
local function sign(p, face, text, size, color)
	local g = Instance.new("SurfaceGui")
	g.Face = face
	g.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	g.PixelsPerStud = 50
	g.LightInfluence = 1
	local t = Instance.new("TextLabel")
	t.BackgroundTransparency = 1
	t.Size = UDim2.fromScale(1, 1)
	t.Text = text
	t.TextColor3 = color
	t.TextScaled = true
	t.FontFace = Font.new("rbxasset://fonts/families/RobotoMono.json", Enum.FontWeight.Bold)
	t.Parent = g
	local pad = Instance.new("UIPadding")
	pad.PaddingTop, pad.PaddingBottom = UDim.new(0.12, 0), UDim.new(0.12, 0)
	pad.Parent = t
	g.Parent = p
end

--// KIT: the modelled furniture ----------------------------------------
-- Clones a kit model, pivots it to cf (room space) and returns it; nil when the kit is missing,
-- so the caller falls back to the parts build.
local function finishKit(m, noCollide)
	for _, d in ipairs(m:GetDescendants()) do
		if d:IsA("BasePart") then
			local base, token = d.Name:match("^(.-)__(%a+)$")
			if base then
				d.Name = base
			end
			if token and TOKEN_MATERIAL[token] then
				d.Material = TOKEN_MATERIAL[token]
			end
			if token == "Glass" then
				d.Transparency = 0.45
			end
			d.Anchored = true
			d.CanCollide = not noCollide and not (DECOR_TOKENS[token] or DECOR_NAMES[base])
			d.CanTouch = false
		end
	end
end
local function kitModel(kitName, cf, parent, name, noCollide)
	local kit = KIT and KIT:FindFirstChild(kitName)
	if not kit then
		return nil
	end
	local m = kit:Clone()
	m.Name = name or kitName
	m:PivotTo(O * cf)
	finishKit(m, noCollide)
	m.Parent = parent
	return m
end
-- the lit parts the scripts and the look depend on are set by the builder, not by the file
local function tint(m, name, colour)
	local p = m and m:FindFirstChild(name, true)
	if p then
		p.Color = colour
		p.Material = M.Neon
	end
end

--// SHELL: the corridor and the room ---------------------------------------
local function buildShell(root)
	local R, K, D = C.ROOM, C.CORRIDOR, C.DOOR
	local hw, depth, h = R.halfWidth, R.depth, R.height
	local cw, clen, ch = K.halfWidth, K.length, K.height
	local wall = D.wall

	local corridor = folder(root, "Corridor")
	part(corridor, "Floor", Vector3.new(cw * 2, 1, clen), at(0, -0.5, -clen / 2 - wall / 2), COL.steelDark, M.DiamondPlate, { collide = true })
	part(corridor, "Ceiling", Vector3.new(cw * 2 + 2, 1, clen), at(0, ch + 0.5, -clen / 2 - wall / 2), COL.concreteDark, M.Concrete, { collide = true })
	for _, s in ipairs({ -1, 1 }) do
		part(corridor, "Wall", Vector3.new(1, ch, clen), at(s * (cw + 0.5), ch / 2, -clen / 2 - wall / 2), COL.concrete, M.Concrete, { collide = true })
		-- steel ribs and a kick plate down each side
		for z = -4, -clen + 2, -5 do
			part(corridor, "Rib", Vector3.new(0.35, ch, 0.6), at(s * (cw - 0.1), ch / 2, z), COL.steelDark, M.Metal)
		end
		part(corridor, "KickPlate", Vector3.new(0.2, 1.4, clen), at(s * (cw - 0.05), 0.7, -clen / 2 - wall / 2), COL.steelDark, M.DiamondPlate)
	end
	-- the lift you came down in
	local endZ = -clen - wall / 2
	part(corridor, "EndWall", Vector3.new(cw * 2, ch, 1), at(0, ch / 2, endZ - 0.5), COL.concrete, M.Concrete, { collide = true })
	for _, s in ipairs({ -1, 1 }) do
		part(corridor, "LiftDoor", Vector3.new(2.15, 8, 0.3), at(s * 1.1, 4, endZ + 0.1), COL.steel, M.Metal, { reflect = 0.04 })
	end
	part(corridor, "LiftFrame", Vector3.new(5.2, 0.6, 0.5), at(0, 8.3, endZ + 0.15), COL.steelDark)
	local liftLamp = part(corridor, "LiftLamp", Vector3.new(0.9, 0.25, 0.1), at(0, 8.95, endZ + 0.2), COL.amber, M.Neon)
	glow(liftLamp, COL.amber, 0.6, 6)
	-- pipes under the ceiling, and two caged wall lights
	for i, y in ipairs({ ch - 0.7, ch - 1.4 }) do
		rod(corridor, "Pipe", Vector3.new(-cw + 0.6, y, endZ + 0.5), Vector3.new(-cw + 0.6, y, -wall / 2 - 0.1), i == 1 and 0.6 or 0.4, i == 1 and COL.rust or COL.steelDark)
	end
	for _, z in ipairs({ -7, -17 }) do
		local cage = part(corridor, "WallLamp", Vector3.new(0.35, 0.6, 1.1), at(cw - 0.25, 7.2, z), COL.amber, M.Neon, { transparency = 0.15 })
		part(corridor, "Cage", Vector3.new(0.5, 0.8, 1.3), at(cw - 0.25, 7.2, z), COL.steelDark, M.Metal, { transparency = 0.55 })
		local l = glow(cage, COL.amber, 0.9, 16)
		l.Shadows = true
	end
	-- the sign over the door
	local plate = part(corridor, "Sign", Vector3.new(6.4, 0.9, 0.12), at(0, D.height + 1.05, -wall / 2 - 0.42), COL.graphite, M.Metal)
	sign(plate, Enum.NormalId.Front, "AUGMENTATION  //  AUTHORISED SUBJECTS ONLY", 1, COL.hazard)

	local room = folder(root, "Room")
	part(room, "Floor", Vector3.new(hw * 2, 1, depth), at(0, -0.5, depth / 2 + wall / 2), COL.concreteDark, M.Concrete, { collide = true })
	part(room, "Ceiling", Vector3.new(hw * 2 + 2, 1, depth + 2), at(0, h + 0.5, depth / 2 + wall / 2), COL.concreteDark, M.Concrete, { collide = true })
	part(room, "BackWall", Vector3.new(hw * 2 + 2, h, 1), at(0, h / 2, depth + wall / 2 + 0.5), COL.concrete, M.Concrete, { collide = true })
	for _, s in ipairs({ -1, 1 }) do
		part(room, "SideWall", Vector3.new(1, h, depth + 2), at(s * (hw + 0.5), h / 2, depth / 2 + wall / 2), COL.concrete, M.Concrete, { collide = true })
	end
	-- the door wall: either side of the opening and above it
	local dw, dh = D.halfWidth, D.height
	for _, s in ipairs({ -1, 1 }) do
		local w = hw - dw
		part(room, "DoorWall", Vector3.new(w, h, wall), at(s * (dw + w / 2), h / 2, 0), COL.concrete, M.Concrete, { collide = true })
	end
	part(room, "DoorWallTop", Vector3.new(dw * 2, h - dh, wall), at(0, dh + (h - dh) / 2, 0), COL.concrete, M.Concrete, { collide = true })

	-- floor: a steel walkway down the middle, hazard banding at the door and round the station
	part(room, "Walkway", Vector3.new(8, 0.1, depth - 6), at(0, 0.05, depth / 2 - 1), COL.steelDark, M.DiamondPlate)
	for i = 0, 9 do
		part(room, "Hazard", Vector3.new(0.8, 0.11, 0.6), at(-3.6 + i * 0.8, 0.06, 1.3), i % 2 == 0 and COL.hazard or COL.black, M.SmoothPlastic)
	end
	-- walls: steel ribs, a steel dado, cable conduits
	for _, s in ipairs({ -1, 1 }) do
		for z = 3, depth - 1, 4 do
			part(room, "Rib", Vector3.new(0.4, h, 0.5), at(s * (hw - 0.2), h / 2, z), COL.steelDark)
		end
		part(room, "Dado", Vector3.new(0.18, 3.2, depth), at(s * (hw - 0.09), 1.6, depth / 2 + wall / 2), COL.graphite, M.DiamondPlate)
		for i, y in ipairs({ 10.4, 10.9 }) do
			rod(room, "Conduit", Vector3.new(s * (hw - 0.45), y, 1.2), Vector3.new(s * (hw - 0.45), y, depth), i == 1 and 0.3 or 0.22, COL.steelDark)
		end
	end
	for x = -16, 16, 4 do
		part(room, "BackRib", Vector3.new(0.5, h, 0.4), at(x, h / 2, depth + wall / 2 - 0.2), COL.steelDark)
	end
	-- ceiling: three beams, pipes along the right, the lights
	for _, x in ipairs({ -10, 0, 10 }) do
		part(room, "Beam", Vector3.new(0.8, 1.1, depth), at(x, h - 0.55, depth / 2 + wall / 2), COL.steelDark)
	end
	for i, d in ipairs({ { 0.8, 18.4, 12.9, COL.rust }, { 0.55, 17.3, 13.1, COL.steelDark }, { 0.4, 16.5, 12.6, COL.steel } }) do
		rod(room, "Pipe", Vector3.new(d[2], d[3], 1), Vector3.new(d[2], d[3], depth + 0.5), d[1], d[4])
		for z = 6, depth - 2, 8 do
			rod(room, "Flange", Vector3.new(d[2], d[3], z - 0.12), Vector3.new(d[2], d[3], z + 0.12), d[1] + 0.22, COL.steelDark)
		end
	end
	for _, p in ipairs({ { -5, 9 }, { 5, 9 }, { -5, 21 }, { 5, 21 } }) do
		local housing = part(room, "LightHousing", Vector3.new(1.4, 0.45, 5), at(p[1], h - 1.3, p[2]), COL.graphite)
		local tube = part(room, "LightTube", Vector3.new(0.9, 0.1, 4.6), at(p[1], h - 1.55, p[2]), COL.warm, M.Neon, { transparency = 0.05 })
		tube.CastShadow = false
		spot(housing, Enum.NormalId.Bottom, COL.warm, 1.5, 28, 120, true)
		rod(room, "Hanger", Vector3.new(p[1], h - 1.1, p[2] - 2), Vector3.new(p[1], h - 0.4, p[2] - 2), 0.08, COL.steelDark)
		rod(room, "Hanger", Vector3.new(p[1], h - 1.1, p[2] + 2), Vector3.new(p[1], h - 0.4, p[2] + 2), 0.08, COL.steelDark)
	end
end

--// THE DOOR ------------------------------------------------------------
-- the jambs, header, sill, hazard banding and hinge knuckles (the fallback for the DoorFrame kit)
local function doorFrameParts(frame, D)
	local dw, dh, wall = D.halfWidth, D.height, D.wall
	-- heavy jambs and header, hazard banding on the corridor side
	for _, s in ipairs({ -1, 1 }) do
		part(frame, "Jamb", Vector3.new(1.0, dh + 1, wall + 0.8), at(s * (dw + 0.5), (dh + 1) / 2, 0), COL.steelDark, M.Metal, { collide = true })
		for i = 0, 7 do
			part(frame, "Band", Vector3.new(0.9, 0.55, 0.08), at(s * (dw + 0.5), 0.6 + i * 1.1, -wall / 2 - 0.44), i % 2 == 0 and COL.hazard or COL.black, M.SmoothPlastic)
		end
	end
	part(frame, "Header", Vector3.new(dw * 2 + 2, 1, wall + 0.8), at(0, dh + 0.5, 0), COL.steelDark, M.Metal, { collide = true })
	part(frame, "Sill", Vector3.new(dw * 2, 0.12, wall + 0.8), at(0, 0.06, 0), COL.steel, M.DiamondPlate)
	-- hinge knuckles (the leaf turns about x = -dw)
	for _, y in ipairs({ 1.6, dh / 2, dh - 1.6 }) do
		part(frame, "Knuckle", Vector3.new(1.3, 0.55, 0.55), at(-dw, y, 0.55, 0, 0, 90), COL.steel, M.Metal, { shape = Enum.PartType.Cylinder })
	end
end

local function buildDoor(root)
	local D = C.DOOR
	local dw, dh, wall = D.halfWidth, D.height, D.wall
	local door = model(root, "Door")
	local frame = kitModel("DoorFrame", CFrame.new(), door, "Frame", false)
	if not frame then
		frame = folder(door, "Frame")
		doorFrameParts(frame, D)
	end

	local leaf = model(door, "Leaf")
	local hinge = part(leaf, "Hinge", Vector3.new(0.2, 0.2, 0.2), at(-dw, dh / 2, 0), COL.black, M.Metal, { transparency = 1 })
	leaf.PrimaryPart = hinge
	local t = D.thick
	part(leaf, "Body", Vector3.new(dw * 2 - 0.15, dh - 0.15, t), at(0, dh / 2, 0), COL.steel, M.Metal, { reflect = 0.03 })
	for _, side in ipairs({ -1, 1 }) do
		local fz = side * (t / 2 + 0.08)
		-- raised border and cross braces on both faces
		part(leaf, "Rim", Vector3.new(dw * 2 - 0.4, 0.45, 0.16), at(0, dh - 0.45, fz), COL.steelDark)
		part(leaf, "Rim", Vector3.new(dw * 2 - 0.4, 0.45, 0.16), at(0, 0.45, fz), COL.steelDark)
		part(leaf, "Rim", Vector3.new(0.45, dh - 0.5, 0.16), at(-dw + 0.45, dh / 2, fz), COL.steelDark)
		part(leaf, "Rim", Vector3.new(0.45, dh - 0.5, 0.16), at(dw - 0.45, dh / 2, fz), COL.steelDark)
		part(leaf, "Plate", Vector3.new(dw * 2 - 1.6, 2.2, 0.1), at(0, 1.7, fz), COL.graphite, M.DiamondPlate)
		part(leaf, "Slit", Vector3.new(2.2, 0.35, 0.06), at(0, dh - 1.5, fz), COL.glass, M.Glass, { transparency = 0.35 })
	end
	-- the wheel (spins while unlocking) on both faces
	local wheel = model(leaf, "Wheel")
	local hub = part(wheel, "Hub", Vector3.new(t + 0.7, 0.9, 0.9), at(0, dh / 2, 0, 0, 90, 0), COL.steelDark, M.Metal, { shape = Enum.PartType.Cylinder })
	wheel.PrimaryPart = hub
	for _, side in ipairs({ -1, 1 }) do
		local fz = side * (t / 2 + 0.38)
		for a = 0, 315, 45 do
			local r = math.rad(a)
			part(wheel, "Rim", Vector3.new(0.85, 0.16, 0.16), CFrame.new(math.cos(r) * 1.45, dh / 2 + math.sin(r) * 1.45, fz) * CFrame.Angles(0, 0, r + math.rad(90)), COL.steel)
		end
		for a = 0, 270, 90 do
			local r = math.rad(a)
			part(wheel, "Spoke", Vector3.new(1.4, 0.14, 0.14), CFrame.new(math.cos(r) * 0.75, dh / 2 + math.sin(r) * 0.75, fz) * CFrame.Angles(0, 0, r), COL.steelDark)
		end
	end
	-- three locking bolts on the free edge (they slide into the frame)
	local bolts = model(leaf, "Bolts")
	for _, y in ipairs({ 1.8, dh / 2, dh - 1.8 }) do
		part(bolts, "Bolt", Vector3.new(1.4, 0.42, 0.42), at(dw + 0.2, y, 0), COL.steel, M.Metal, { shape = Enum.PartType.Cylinder, reflect = 0.1 })
	end
	-- the invisible part that actually blocks the doorway (ModRoomServer toggles CanCollide)
	local block = part(door, "Block", Vector3.new(dw * 2, dh, 0.6), at(0, dh / 2, 0), COL.black, M.SmoothPlastic, { collide = true, transparency = 1 })
	block.CastShadow = false
	-- status lamps above the door, both sides
	for _, side in ipairs({ -1, 1 }) do
		local lamp = part(door, "Lamp", Vector3.new(1.2, 0.3, 0.2), at(0, dh + 1.65, side * (wall / 2 + 0.5)), COL.red, M.Neon)
		glow(lamp, COL.red, 0.8, 7)
	end
	-- hand scanners either side of the door
	for name, p in pairs({ PanelOut = C.PANEL_OUT, PanelIn = C.PANEL_IN }) do
		local s = p.Z < 0 and -1 or 1
		local panel = model(root, name)
		part(panel, "Back", Vector3.new(1.2, 1.7, 0.2), at(p.X, p.Y, p.Z), COL.graphite, M.Metal)
		local glass = part(panel, "Glass", Vector3.new(0.85, 0.95, 0.06), at(p.X, p.Y - 0.15, p.Z + s * 0.12), Color3.fromRGB(20, 52, 60), M.SmoothPlastic, { reflect = 0.15 })
		glass:SetAttribute("Base", glass.Color)
		local strip = part(panel, "Strip", Vector3.new(0.85, 0.12, 0.06), at(p.X, p.Y + 0.6, p.Z + s * 0.12), COL.red, M.Neon)
		strip:SetAttribute("Base", strip.Color)
		panel.PrimaryPart = glass
	end
	return door
end

--// THE STATION ----------------------------------------------------------
-- the rails, canopy, motor, rear unit, cables and console (the fallback for the StationFrame kit)
local function stationFrameParts(st, px, pz)
	part(st, "Base", Vector3.new(0.5, 8.6, 8.6), at(px, 0.25, pz, 0, 0, 90), COL.steelDark, M.DiamondPlate, { shape = Enum.PartType.Cylinder, collide = true })
	for _, s in ipairs({ -1, 1 }) do
		part(st, "RailFoot", Vector3.new(1.2, 0.5, 1.2), at(px + s * 3.1, 0.6, pz), COL.steelDark)
		part(st, "Rail", Vector3.new(0.55, 9.6, 0.55), at(px + s * 3.1, 5.2, pz), COL.steel, M.Metal, { collide = true })
		for y = 1.5, 9, 1.5 do
			part(st, "Rung", Vector3.new(0.62, 0.08, 0.62), at(px + s * 3.1, y, pz), COL.steelDark)
		end
	end
	part(st, "Canopy", Vector3.new(7.6, 0.8, 5.4), at(px, 10.2, pz + 1.6), COL.graphite)
	part(st, "CanopyLip", Vector3.new(7.8, 0.25, 0.3), at(px, 9.7, pz - 1.05), COL.steel)
	part(st, "Motor", Vector3.new(1.6, 1.1, 1.6), at(px, 11.15, pz + 1.6), COL.steelDark)
	local rz = pz + 5
	part(st, "Unit", Vector3.new(8.4, 9.6, 2.6), at(px, 4.8, rz + 0.3), COL.graphite, M.Metal, { collide = true })
	part(st, "UnitTrim", Vector3.new(8.6, 0.3, 2.8), at(px, 9.75, rz + 0.3), COL.steel)
	part(st, "UnitKick", Vector3.new(8.6, 0.8, 2.8), at(px, 0.4, rz + 0.3), COL.steelDark, M.DiamondPlate)
	part(st, "Bezel", Vector3.new(5.4, 3.3, 0.25), at(px, 6.1, rz - 1.05), COL.black)
	for _, s in ipairs({ -1, 1 }) do
		part(st, "SideBezel", Vector3.new(1.7, 2.5, 0.25), at(px + s * 3.35, 5.7, rz - 1.05) * CFrame.Angles(0, math.rad(-s * 12), 0), COL.black)
		for y = 1.6, 3.4, 0.45 do
			part(st, "Vent", Vector3.new(2.4, 0.12, 0.1), at(px + s * 2.6, y, rz - 1.04), COL.black)
		end
		-- cables from the unit to the rails
		local a = Vector3.new(px + s * 3.9, 2.2, rz - 1)
		local b = Vector3.new(px + s * 3.6, 0.35, rz - 2.6)
		local c = Vector3.new(px + s * 3.2, 0.9, pz + 0.6)
		rod(st, "Cable", a, b, 0.22, COL.rubber, M.Rubber)
		rod(st, "Cable", b, c, 0.22, COL.rubber, M.Rubber)
	end
	-- a console on the left of the pad
	local cx, cz = px - 4.6, pz - 1.2
	part(st, "ConsoleBody", Vector3.new(1.8, 3.2, 1.6), at(cx, 1.6, cz), COL.graphite, M.Metal, { collide = true })
	part(st, "ConsoleTop", Vector3.new(2.0, 0.2, 1.9), at(cx, 3.35, cz - 0.1, -25, 0, 0), COL.steelDark)
	for i, colr in ipairs({ COL.cyan, COL.green, COL.amber }) do
		local b = part(st, "Key" .. i, Vector3.new(0.18, 0.08, 0.18), at(cx - 0.5 + i * 0.25, 3.47, cz + 0.55, -25, 0, 0), colr, M.Neon)
		b.CastShadow = false
	end
end

local function buildStation(root)
	local st = model(root, "Station")
	local P = C.SPOTS.pad
	local px, pz = P.X, P.Z
	-- the pad
	local pad = part(st, "Pad", Vector3.new(0.12, 3.4, 3.4), at(px, 0.56, pz, 0, 0, 90), COL.graphite, M.Metal, { shape = Enum.PartType.Cylinder, query = true })
	local padRing = part(st, "PadRing", Vector3.new(0.1, 3.7, 3.7), at(px, 0.53, pz, 0, 0, 90), COL.cyan, M.Neon, { shape = Enum.PartType.Cylinder, transparency = 0.45 })
	padRing.CastShadow = false
	if not kitModel("StationFrame", CFrame.new(px, 0, pz), st) then
		stationFrameParts(st, px, pz)
	end
	-- the canopy light, then the scan ring (a Model every client moves up and down)
	local canopyLight = part(st, "CanopyLight", Vector3.new(2.4, 0.08, 2.4), at(px, 9.77, pz), COL.cyan, M.Neon, { transparency = 0.6 })
	canopyLight.CastShadow = false
	spot(canopyLight, Enum.NormalId.Bottom, COL.cyan, 0.6, 14, 60, true)

	local ring = model(st, "Ring")
	local centre = part(ring, "Centre", Vector3.new(0.2, 0.2, 0.2), at(px, 7.6, pz), COL.black, M.Metal, { transparency = 1 })
	ring.PrimaryPart = centre
	local n = 20
	for i = 0, n - 1 do
		local a = i / n * math.pi * 2
		local cf = CFrame.new(px + math.cos(a) * 2.45, 7.6, pz + math.sin(a) * 2.45) * CFrame.Angles(0, -a, 0)
		part(ring, "Segment", Vector3.new(0.4, 0.34, 0.82), cf, COL.steelDark, M.Metal)
		if i % 2 == 0 then
			local e = part(ring, "Emitter", Vector3.new(0.06, 0.1, 0.38), cf * CFrame.new(-0.22, -0.05, 0), COL.cyan, M.Neon)
			e.CastShadow = false
		end
	end
	for _, s in ipairs({ -1, 1 }) do
		part(ring, "Carriage", Vector3.new(0.8, 0.7, 0.9), at(px + s * 2.85, 7.6, pz), COL.steel)
	end
	local beam = part(ring, "Beam", Vector3.new(0.05, 4.7, 4.7), at(px, 7.6, pz, 0, 0, 90), COL.cyan, M.Neon, { shape = Enum.PartType.Cylinder, transparency = 1 })
	beam.CastShadow = false
	local ringLight = glow(centre, COL.cyan, 0, 9)
	ringLight.Name = "ScanLight"

	-- the rear unit's screens and their cables' stands (the unit body itself is in the StationFrame kit)
	local rz = pz + 5
	screen(st, "MainScreen", Vector3.new(5, 2.9, 0.1), at(px, 6.1, rz - 1.2), "Main")
	for _, s in ipairs({ -1, 1 }) do
		screen(st, s < 0 and "LeftScreen" or "RightScreen", Vector3.new(1.45, 2.2, 0.1), at(px + s * 3.35, 5.7, rz - 1.2) * CFrame.Angles(0, math.rad(-s * 12), 0), s < 0 and "Vitals" or "Hardware")
	end
	local status = part(st, "Status", Vector3.new(5, 0.1, 0.06), at(px, 7.95, rz - 1.2), COL.cyan, M.Neon, { transparency = 0.2 })
	status.CastShadow = false
	-- the articulated service arm on the right, aimed at the pad
	local arm = model(st, "Arm")
	local base = Vector3.new(px + 4.9, 7.6, rz - 0.6)
	local elbow = Vector3.new(px + 3.9, 6.2, pz + 1.6)
	local tip = Vector3.new(px + 2.0, 5.3, pz + 0.6)
	part(arm, "Mount", Vector3.new(1.2, 1.2, 1.2), CFrame.new(base), COL.steelDark)
	rod(arm, "Upper", base, elbow, 0.5, COL.steel)
	part(arm, "Joint", Vector3.new(0.75, 0.75, 0.75), CFrame.new(elbow), COL.steelDark, M.Metal, { shape = Enum.PartType.Ball })
	rod(arm, "Fore", elbow, tip, 0.38, COL.steel)
	local head = part(arm, "Head", Vector3.new(0.5, 0.5, 0.9), CFrame.lookAt(tip, Vector3.new(px, 4.5, pz)), COL.graphite)
	local lens = part(arm, "Lens", Vector3.new(0.3, 0.3, 0.06), CFrame.lookAt(tip, Vector3.new(px, 4.5, pz)) * CFrame.new(0, 0, -0.47), COL.cyan, M.Neon)
	lens.CastShadow = false
	head:SetAttribute("Aim", Vector3.new(px, 4.5, pz))
	-- the console's screen (its body and keys are in the kit)
	local cx, cz = px - 4.6, pz - 1.2
	screen(st, "ConsoleScreen", Vector3.new(1.5, 0.9, 0.05), at(cx, 3.47, cz - 0.15, 65, 0, 0), "Console") -- (tilted up towards whoever stands at it)
	return st
end

--// THE RADIO ---------------------------------------------------------------
local function radioParts(r, cf)
	local function rp(name, size, offset, color, material, opts)
		return part(r, name, size, cf * offset, color, material, opts)
	end
	local body = rp("Body", Vector3.new(2.6, 1.45, 0.95), CFrame.new(0, 0.73, 0), Color3.fromRGB(58, 72, 66), M.Metal, { query = true })
	r.PrimaryPart = body
	for _, s in ipairs({ -1, 1 }) do
		rp("Cheek", Vector3.new(0.14, 1.55, 1.05), CFrame.new(s * 1.33, 0.73, 0), COL.wood, M.Wood)
		rp("Foot", Vector3.new(0.4, 0.08, 0.8), CFrame.new(s * 0.95, 0.02, 0), COL.rubber, M.Rubber)
	end
	rp("Face", Vector3.new(2.45, 1.25, 0.06), CFrame.new(0, 0.73, -0.48), Color3.fromRGB(196, 188, 164), M.SmoothPlastic)
	rp("Grille", Vector3.new(0.06, 0.95, 0.95), CFrame.new(-0.55, 0.73, -0.52) * CFrame.Angles(0, math.rad(90), 0), COL.steelDark, M.DiamondPlate, { shape = Enum.PartType.Cylinder })
	local speaker = rp("Speaker", Vector3.new(0.05, 0.7, 0.7), CFrame.new(-0.55, 0.73, -0.55) * CFrame.Angles(0, math.rad(90), 0), COL.black, M.Fabric, { shape = Enum.PartType.Cylinder })
	speaker.Name = "Speaker"
	rp("Dial", Vector3.new(0.95, 0.34, 0.04), CFrame.new(0.55, 0.98, -0.52), Color3.fromRGB(226, 200, 140), M.Glass, { transparency = 0.15 })
	for i = 0, 6 do
		rp("Tick", Vector3.new(0.02, 0.12, 0.02), CFrame.new(0.17 + i * 0.125, 1.04, -0.545), COL.black, M.SmoothPlastic)
	end
	local needle = rp("Needle", Vector3.new(0.025, 0.28, 0.02), CFrame.new(0.2, 0.98, -0.555), COL.red, M.Neon)
	needle.CastShadow = false
	for _, x in ipairs({ 0.3, 0.8 }) do
		rp("Knob", Vector3.new(0.16, 0.3, 0.3), CFrame.new(x, 0.45, -0.58) * CFrame.Angles(0, math.rad(90), 0), COL.black, M.SmoothPlastic, { shape = Enum.PartType.Cylinder })
		rp("KnobCap", Vector3.new(0.03, 0.22, 0.22), CFrame.new(x, 0.45, -0.67) * CFrame.Angles(0, math.rad(90), 0), COL.steel, M.Metal, { shape = Enum.PartType.Cylinder })
	end
	local led = rp("Led", Vector3.new(0.08, 0.08, 0.04), CFrame.new(1.05, 0.98, -0.53), COL.green, M.Neon)
	led.CastShadow = false
	-- handle and antenna
	for _, s in ipairs({ -1, 1 }) do
		rp("HandlePost", Vector3.new(0.1, 0.35, 0.1), CFrame.new(s * 0.8, 1.6, 0), COL.steel)
	end
	rp("Handle", Vector3.new(1.7, 0.1, 0.12), CFrame.new(0, 1.78, 0), COL.black, M.Rubber)
	rp("Antenna", Vector3.new(2.2, 0.05, 0.05), CFrame.new(1.0, 2.2, 0.25) * CFrame.Angles(0, 0, math.rad(62)), COL.steel, M.Metal, { shape = Enum.PartType.Cylinder, reflect = 0.2 })
end

local function buildRadio(root, cf)
	local r = kitModel("Radio", cf, root, "Radio", true)
	if r then
		tint(r, "Needle", COL.red)
		tint(r, "Led", COL.green)
		return r
	end
	r = model(root, "Radio")
	radioParts(r, cf)
	return r
end

--// FURNITURE ---------------------------------------------------------------
-- workstation: the desk, stands, bezels, keyboard and chair (the screens are added by buildProps)
local function workstationParts(props, x, z)
	part(props, "Desk", Vector3.new(2.6, 0.25, 5), at(x, 3, z), COL.steelDark, M.Metal, { collide = true })
	part(props, "DeskModesty", Vector3.new(0.15, 2.6, 4.8), at(x - 1.2, 1.6, z), COL.graphite)
	for _, dz in ipairs({ -2.2, 2.2 }) do
		part(props, "DeskLeg", Vector3.new(2.4, 2.9, 0.2), at(x, 1.45, z + dz), COL.graphite)
	end
	for j, dz in ipairs({ -1.15, 1.15 }) do
		local yaw = j == 1 and -98 or -82 -- (screens face into the room, +x)
		part(props, "MonitorStand", Vector3.new(0.15, 0.7, 0.15), at(x - 0.4, 3.45, z + dz), COL.black)
		part(props, "MonitorBezel", Vector3.new(2.1, 1.35, 0.12), at(x - 0.35, 4.4, z + dz, 0, yaw, 0), COL.black)
	end
	part(props, "Keyboard", Vector3.new(0.55, 0.06, 1.5), at(x + 0.5, 3.16, z, 0, 0, -4), COL.black)
	local cx = x + 2.1
	part(props, "ChairSeat", Vector3.new(1.4, 0.25, 1.4), at(cx, 1.75, z), COL.rubber, M.Fabric)
	part(props, "ChairBack", Vector3.new(0.2, 1.5, 1.3), at(cx + 0.65, 2.75, z, 0, 0, -8), COL.rubber, M.Fabric)
	part(props, "ChairPost", Vector3.new(0.18, 1.2, 0.18), at(cx, 1.05, z), COL.steel)
	for a = 0, 288, 72 do
		local r = math.rad(a)
		part(props, "ChairFoot", Vector3.new(0.9, 0.1, 0.12), at(cx + math.cos(r) * 0.4, 0.4, z + math.sin(r) * 0.4, 0, -a, 0), COL.black)
	end
end

-- one equipment locker; i = 0..2 (the middle one's light is amber)
local function lockerParts(props, x, z, i)
	part(props, "Locker", Vector3.new(1.8, 8.2, 2.4), at(x, 4.1, z), COL.steelDark, M.Metal, { collide = true })
	part(props, "LockerDoor", Vector3.new(0.08, 7.6, 2.1), at(x + 0.93, 4.1, z), COL.steel, M.Metal, { reflect = 0.03 })
	for y = 6.4, 7.4, 0.25 do
		part(props, "LockerVent", Vector3.new(0.05, 0.08, 1.4), at(x + 0.98, y, z), COL.black)
	end
	part(props, "LockerHandle", Vector3.new(0.12, 0.9, 0.12), at(x + 1.0, 4, z + 0.75), COL.black)
	local led = part(props, "LockerLed", Vector3.new(0.05, 0.1, 0.1), at(x + 0.98, 5.1, z + 0.75), i == 1 and COL.amber or COL.green, M.Neon)
	led.CastShadow = false
	part(props, "LockerLabel", Vector3.new(0.04, 0.35, 1.1), at(x + 0.99, 7.9, z), COL.hazard, M.SmoothPlastic)
end

-- the augmentation chair, with its overhead arm and surgical lamp, and the instrument tray
local function surgicalChairParts(props, sx, sz)
	part(props, "ChairPedestal", Vector3.new(1.4, 2.0, 1.4), at(sx, 1.0, sz), COL.steel, M.Metal, { collide = true })
	part(props, "ChairBase", Vector3.new(0.3, 3.2, 3.2), at(sx, 0.15, sz, 0, 0, 90), COL.steelDark, M.DiamondPlate, { shape = Enum.PartType.Cylinder })
	part(props, "Seat", Vector3.new(2.2, 0.45, 2.6), at(sx, 2.3, sz + 0.3), Color3.fromRGB(44, 52, 56), M.Leather, { collide = true })
	part(props, "Backrest", Vector3.new(2.2, 0.45, 3.4), at(sx, 3.2, sz - 2.1, 35, 0, 0), Color3.fromRGB(44, 52, 56), M.Leather, { collide = true })
	part(props, "Headrest", Vector3.new(1.3, 0.4, 1.0), at(sx, 4.3, sz - 3.75, 35, 0, 0), Color3.fromRGB(44, 52, 56), M.Leather)
	part(props, "Legrest", Vector3.new(2.0, 0.4, 2.2), at(sx, 1.85, sz + 2.5, 25, 0, 0), Color3.fromRGB(44, 52, 56), M.Leather, { collide = true })
	for _, s in ipairs({ -1, 1 }) do
		part(props, "Armrest", Vector3.new(0.4, 0.25, 2.2), at(sx + s * 1.3, 2.9, sz - 0.3), COL.steelDark)
		part(props, "Strap", Vector3.new(0.45, 0.3, 0.25), at(sx + s * 1.3, 3.0, sz + 0.4), COL.rubber, M.Leather)
	end
	local top = Vector3.new(sx + 1.5, C.ROOM.height - 1.1, sz - 1)
	local mid = Vector3.new(sx + 2.6, 9.8, sz + 0.6)
	local lampAt = Vector3.new(sx + 0.8, 7.6, sz + 0.2)
	part(props, "ArmMount", Vector3.new(1.4, 0.6, 1.4), CFrame.new(top), COL.steelDark)
	rod(props, "ArmUpper", top, mid, 0.35, COL.steel)
	rod(props, "ArmLower", mid, lampAt, 0.3, COL.steel)
	local lamp = part(props, "SurgicalLamp", Vector3.new(0.5, 2.0, 2.0), CFrame.new(lampAt) * CFrame.Angles(0, 0, math.rad(90)), COL.steel, M.Metal, { shape = Enum.PartType.Cylinder })
	local lens = part(props, "SurgicalLens", Vector3.new(0.06, 1.6, 1.6), CFrame.new(lampAt - Vector3.new(0, 0.28, 0)) * CFrame.Angles(0, 0, math.rad(90)), COL.warm, M.Neon, { shape = Enum.PartType.Cylinder, transparency = 0.3 })
	lens.CastShadow = false
	spot(lamp, Enum.NormalId.Left, COL.warm, 1.1, 12, 45, true)
	-- a tray of instruments beside it
	part(props, "TrayPost", Vector3.new(0.15, 3.3, 0.15), at(sx - 2.4, 1.65, sz + 1.2), COL.steel)
	part(props, "Tray", Vector3.new(1.6, 0.1, 1.0), at(sx - 2.4, 3.3, sz + 1.2), COL.steel, M.Metal, { reflect = 0.15 })
	for i = 0, 3 do
		part(props, "Instrument", Vector3.new(0.06, 0.06, 0.7), at(sx - 3.0 + i * 0.3, 3.38, sz + 1.2), COL.steel, M.Metal, { reflect = 0.3 })
	end
end

-- the bench with its pegboard, tools, vice and canister (the radio sits on it)
local function workbenchParts(props, hw, bx)
	part(props, "Bench", Vector3.new(2.6, 0.3, 9), at(bx, 3, 10), COL.wood, M.WoodPlanks, { collide = true })
	for _, dz in ipairs({ -4.2, 4.2 }) do
		part(props, "BenchLeg", Vector3.new(2.3, 2.85, 0.25), at(bx, 1.43, 10 + dz), COL.steelDark)
	end
	part(props, "BenchShelf", Vector3.new(2.3, 0.15, 8.5), at(bx, 0.9, 10), COL.steelDark)
	part(props, "Pegboard", Vector3.new(0.15, 4, 9), at(hw - 0.3, 5.2, 10), COL.concreteDark, M.Metal)
	for i, z in ipairs({ 7.2, 7.8, 12.6, 13.2, 13.8 }) do
		part(props, "Tool", Vector3.new(0.08, 1.1 - (i % 2) * 0.3, 0.12), at(hw - 0.42, 5.5, z), i % 2 == 0 and COL.steel or COL.rust)
	end
	part(props, "Vice", Vector3.new(0.8, 0.6, 0.7), at(bx - 0.4, 3.45, 13.8), COL.steelDark)
	part(props, "Canister", Vector3.new(0.9, 0.5, 0.5), at(bx + 0.2, 3.6, 6.4, 0, 0, 90), COL.tank, M.Metal, { shape = Enum.PartType.Cylinder })
end

-- medical cabinet with glass doors
local function medCabinetParts(props, hw, mz)
	part(props, "Cabinet", Vector3.new(1.6, 6.6, 5), at(hw - 0.8, 3.3, mz), COL.steelDark, M.Metal, { collide = true })
	part(props, "CabinetGlass", Vector3.new(0.06, 3.8, 4.6), at(hw - 1.62, 4.4, mz), COL.glass, M.Glass, { transparency = 0.6 })
	for y = 3.2, 5.6, 1.2 do
		part(props, "CabinetShelf", Vector3.new(1.3, 0.06, 4.6), at(hw - 0.9, y, mz), COL.steel)
		for k = -1.8, 1.8, 0.6 do
			local tint = (math.floor(y * 10 + k * 10) % 3 == 0) and COL.cyan or COL.amber
			part(props, "Vial", Vector3.new(0.4, 0.18, 0.18), at(hw - 1.1, y + 0.23, mz + k, 0, 0, 90), tint, M.Glass, { shape = Enum.PartType.Cylinder, transparency = 0.25 })
		end
	end
	local cross = part(props, "CabinetSign", Vector3.new(0.04, 0.6, 0.6), at(hw - 1.63, 6.3, mz), COL.green, M.Neon)
	cross.CastShadow = false
end

-- a rack of three upright oxygen tanks with a hazard strap
local function oxygenRackParts(props, hw, z0)
	for _, z in ipairs({ 26.5, 27.6, 28.7 }) do
		part(props, "Tank", Vector3.new(4.2, 0.9, 0.9), at(hw - 1.0, 2.1, z, 0, 0, 90), COL.tank, M.Metal, { shape = Enum.PartType.Cylinder, collide = true })
		part(props, "TankValve", Vector3.new(0.4, 0.35, 0.35), at(hw - 1.0, 4.35, z, 0, 0, 90), COL.steel, M.Metal, { shape = Enum.PartType.Cylinder })
	end
	part(props, "TankStrap", Vector3.new(0.2, 0.2, 3.6), at(hw - 0.5, 3.2, z0), COL.hazard, M.SmoothPlastic)
end

local function buildProps(root)
	local props = folder(root, "Props")
	local hw = C.ROOM.halfWidth
	-- two workstations on the left wall (monitors face into the room); the screens stay parts
	for i, z in ipairs({ 9, 17 }) do
		local x = -hw + 2
		if not kitModel("Workstation", CFrame.new(x, 0, z), props) then
			workstationParts(props, x, z)
		end
		for j, dz in ipairs({ -1.15, 1.15 }) do
			local yaw = j == 1 and -98 or -82
			screen(props, "Monitor", Vector3.new(1.9, 1.15, 0.04), at(x - 0.28, 4.4, z + dz, 0, yaw, 0), i == 1 and (j == 1 and "Vitals" or "Code") or (j == 1 and "Schematic" or "Code"))
		end
	end
	-- three equipment lockers at the back left; the middle one's light is amber
	for i = 0, 2 do
		local z = 24 + i * 2.6
		local x = -hw + 1.0
		local locker = kitModel("Locker", CFrame.new(x, 0, z), props)
		if locker then
			tint(locker, "LockerLed", i == 1 and COL.amber or COL.green)
		else
			lockerParts(props, x, z, i)
		end
	end
	-- the augmentation chair, with its overhead arm and surgical lamp
	local sx, sz = -6, 16
	local chair = kitModel("SurgicalChair", CFrame.new(sx, 0, sz), props)
	if chair then
		local lamp = chair:FindFirstChild("SurgicalLamp", true)
		if lamp then
			spot(lamp, Enum.NormalId.Left, COL.warm, 1.1, 12, 45, true)
		end
		tint(chair, "SurgicalLens", COL.warm)
	else
		surgicalChairParts(props, sx, sz)
	end
	-- the right wall: a workbench with a pegboard (the radio sits here), a medical cabinet, oxygen tanks
	local bx = hw - 1.6
	if not kitModel("Workbench", CFrame.new(bx, 0, 10), props) then
		workbenchParts(props, hw, bx)
	end
	if not kitModel("MedCabinet", CFrame.new(hw - 0.8, 0, 21), props) then
		medCabinetParts(props, hw, 21)
	end
	if not kitModel("OxygenRack", CFrame.new(hw - 1, 0, 27.6), props) then
		oxygenRackParts(props, hw, 27.6)
	end
end

--// BUILD ---------------------------------------------------------------------
function ModRoomBuilder.build()
	local old = workspace:FindFirstChild("ModRoom")
	if old then
		old:Destroy()
	end
	local root = model(nil, "ModRoom")
	buildShell(root)
	buildDoor(root)
	buildStation(root)
	buildRadio(root, at(C.ROOM.halfWidth - 1.7, 3.15, 9.2, 0, 90, 0))
	buildProps(root)
	root.ModelStreamingMode = Enum.ModelStreamingMode.Persistent -- (sent whole to every client when they join, never streamed out)
	root.Parent = workspace
	return root
end

return ModRoomBuilder
