--[[
	SPINETINGLER - The Abandoned Mansion (builder)
	------------------------------------------------------------
	SETUP: ModuleScript in ServerScriptService, named MansionBuilder. TombGenerator requires it and
	calls MansionBuilder.build() for room 201 (see ReplicatedStorage > Biomes), right behind the
	Stone Maze's way out. MansionAI (the Sakasama, the hiding spots, the papers and the seal) reads
	what this leaves in the room model. Nothing to place by hand.

	THE LAYOUT (one storey, SIZE x SIZE studs, the way in from the maze on the near wall and the
	sealed way out on the far wall, straight across from it):
	  Four long corridors cross like a # (each runs wall to wall, so each ends in a dead end
	  under a moonlit window). Between them:
	    far side:  the Great Room (zashiki) | the RITUAL HALL (the sealed door) | bedroom + nursery
	    middle:    tea room + study         | the open COURTYARD garden        | family shrine + servants
	    near side: the kitchen              | the ENTRANCE HALL (from the maze) | bath house + collapsed wing
	  Corner rooms open onto two corridors and many rooms onto each other, so there are always two
	  ways round. Nothing is random in the plan (it reads as a real house); what's in the rooms,
	  which lamps still burn, where the hiding places stand and where the 5 papers lie is.

	WHAT IT LEAVES FOR MansionAI (all inside the room model):
	  Hides    Models tagged "MansionHide": wardrobes, closets, cupboards you can get into.
	           Parts: DoorL/DoorR (the doors), Inside (where you stand, facing out), Peek (where the
	           creature's face goes when it looks in), Out (where you step out to), PromptPart.
	           Attributes: HideId, Kind, Occupant (UserId, 0 = empty), Inspecting.
	  Papers   Models tagged "MansionPaper" (exactly PAPERS of them, spread out). Attribute PaperId.
	  Seal     Model "MansionSeal": DoorL/DoorR block the way out; Ofuda1..5 are the talismans
	           pasted across it (one burns away per paper found); Rope is the shimenawa.
	  Nodes    Parts tagged "MansionNode" (invisible): where the creature wanders to. Attribute Area.
	  Structure  Folder holding the walls, ceilings and transoms (the creature crawls on those).
]]

local CollectionService = game:GetService("CollectionService")
local MaterialService = game:GetService("MaterialService")
local ServerStorage = game:GetService("ServerStorage")

local MansionBuilder = {}

-- THE KIT (assets/MansionKit, README there): Blender-made materials and meshes the house is dressed with.
--   MaterialService variants: MansionPlaster, MansionShoji (paper with the lattice in it), MansionTatami,
--   MansionBoards, MansionTimber, MansionCeiling, MansionStone. They are painted light and plain: each
--   part's Color still gives it its colour, so the colours below are still the look of the house.
--   ServerStorage.MansionKit: Andon, ChochinFrame, Toro, Ranma (MeshParts, tinted by Color).
-- Anything missing falls back to the plain parts look, so the house always builds.
local VARIANT_FOR = { -- (applied to every part of that material)
	[Enum.Material.Plaster] = "MansionPlaster",
	[Enum.Material.Wood] = "MansionTimber",
	[Enum.Material.WoodPlanks] = "MansionBoards",
	[Enum.Material.Slate] = "MansionStone",
}
local variants = {} -- name -> true when MaterialService has it (checked at each build)
local kit -- ServerStorage.MansionKit or nil

--// CONFIG ------------------------------------------------------
MansionBuilder.SIZE = 216 -- outside size of the whole house (studs, square)
MansionBuilder.CEILING = 14 -- ceiling height
MansionBuilder.PAPERS = 5 -- how many papers are laid out (MansionAI needs this many)
local DOOR_W, DOOR_H = 6.5, 9.5 -- an inner doorway
local EXIT_W, EXIT_H = 12, 12 -- the sealed way out (room 202's doorway is 12 wide)
local LIT_LAMP_CHANCE = 0.45 -- chance each lantern still burns (the rest are dark)
local LAMP_COLOR = Color3.fromRGB(255, 146, 72) -- warm, dim paper-lantern light
local LAMP_BRIGHTNESS = 0.85
local LAMP_RANGE = 17
local MOON_COLOR = Color3.fromRGB(128, 150, 205) -- cold moonlight through the windows
local DECAY = 1.8 -- how much grime, damage and clutter (0 = clean, 1 = tidy-ish, 2 = a wreck)
--// END CONFIG --------------------------------------------------

local S = MansionBuilder.SIZE / 2 -- 108
local IN = S - 2 -- inside face of the outer walls (106)
local CH = MansionBuilder.CEILING

-- colours
local WOOD_DARK = Color3.fromRGB(46, 32, 24)
local WOOD = Color3.fromRGB(78, 56, 40)
local WOOD_OLD = Color3.fromRGB(96, 78, 62)
local PLASTER = Color3.fromRGB(122, 104, 84)
local PLASTER_DARK = Color3.fromRGB(88, 74, 60)
local PAPER = Color3.fromRGB(176, 160, 128)
local PAPER_DIRTY = Color3.fromRGB(140, 124, 96)
local TATAMI = Color3.fromRGB(122, 112, 70)
local TATAMI_OLD = Color3.fromRGB(96, 86, 56)
local TATAMI_EDGE = Color3.fromRGB(28, 26, 22)
local BLOOD = Color3.fromRGB(52, 8, 8)
local GRIME = Color3.fromRGB(14, 11, 9)
local RED_LACQUER = Color3.fromRGB(98, 22, 18)
local STONE = Color3.fromRGB(92, 90, 86)
local CLOTH = Color3.fromRGB(190, 184, 170)

local rng
local model, F, folders
local hideCount, nodeCount = 0, 0
local paperSpots = {}

local function R(a, b)
	return rng:NextNumber(a, b)
end
local function chance(p)
	return rng:NextNumber() < p
end
local function pick(list)
	return list[rng:NextInteger(1, #list)]
end

-- local -> world: x = across, y = up, z = toward the way in (the far wall, the exit, is at -z)
local function L(x, y, z)
	return F * CFrame.new(x, y, z)
end

local function part(parent, name, size, cf, color, material, solid, extra)
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	local v = VARIANT_FOR[p.Material]
	if v and variants[v] then
		p.MaterialVariant = v
	end
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if not solid then
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
	end
	if extra then
		for k, v in pairs(extra) do
			p[k] = v
		end
	end
	p.Parent = parent
	return p
end
-- puts one of the kit's materials on a part (if the place has it and the part's material matches)
local function skin(p, name)
	if variants[name] then
		local mv = MaterialService:FindFirstChild(name)
		if mv and mv.BaseMaterial == p.Material then
			p.MaterialVariant = name
		end
	end
	return p
end
-- a copy of one of the kit's meshes with its pivot on cf, tinted, or nil if the kit doesn't have it
local function kitMesh(parent, name, cf, color, size)
	local src = kit and kit:FindFirstChild(name)
	if not src then
		return nil
	end
	local p = src:Clone()
	if size then
		local piv = p.PivotOffset
		local scale = size / p.Size
		p.Size = size
		p.PivotOffset = CFrame.new(piv.Position * scale) * piv.Rotation
	end
	p:PivotTo(cf)
	if color then
		p.Color = color
	end
	p.Parent = parent
	return p
end

-- solid, part of the building (walls, ceilings): the creature crawls on these
local function structure(name, size, cf, color, material)
	local p = part(folders.Structure, name, size, cf, color, material, true)
	p.CastShadow = true
	return p
end
-- something you bump into (furniture)
local function solid(parent, name, size, cf, color, material)
	local p = part(parent, name, size, cf, color, material, true)
	p.CastShadow = true
	return p
end
-- just for looks: never collides, never blocks a raycast or a path
local function deco(parent, name, size, cf, color, material, shadow)
	local p = part(parent, name, size, cf, color, material, false)
	p.CastShadow = shadow == true
	return p
end
local function ball(parent, name, size, cf, color, material)
	local p = deco(parent, name, size, cf, color, material)
	local m = Instance.new("SpecialMesh")
	m.MeshType = Enum.MeshType.Sphere
	m.Parent = p
	return p
end
local function cyl(parent, name, length, radius, cf, color, material)
	-- a cylinder lying along the CFrame's X axis
	local p = deco(parent, name, Vector3.new(length, radius * 2, radius * 2), cf, color, material)
	p.Shape = Enum.PartType.Cylinder
	return p
end

-- a soft stain (the same smoke texture the catacombs use)
local function stain(parent, size, cf, color, transparency)
	local p = deco(parent, "Stain", size, cf, color, Enum.Material.SmoothPlastic)
	p.Transparency = 1
	for _, face in ipairs({ Enum.NormalId.Top, Enum.NormalId.Front, Enum.NormalId.Back }) do
		local d = Instance.new("Decal")
		d.Texture = "rbxasset://textures/particles/smoke_main.dds"
		d.Color3 = color
		d.Transparency = transparency
		d.Face = face
		d.Parent = p
	end
	return p
end
local function floorStain(parent, x, z, w, d, color, tr)
	return stain(parent, Vector3.new(w, 0.05, d), L(x, 0.09, z) * CFrame.Angles(0, R(0, 6.28), 0), color, tr)
end

-- Japanese writing on a surface (talismans, papers, scrolls): vertical columns of characters
local GLYPHS = { "封", "呪", "霊", "鬼", "逆", "様", "還", "祓", "禁", "死", "影", "血", "門", "家", "母", "子", "見", "る", "な", "の" }
local function writing(p, face, columns, color, seal)
	local g = Instance.new("SurfaceGui")
	g.Face = face
	g.LightInfluence = 1
	g.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	g.PixelsPerStud = 40
	g.MaxDistance = 60
	g.Parent = p
	for c = 1, columns do
		local txt = {}
		for _ = 1, rng:NextInteger(3, 6) do
			table.insert(txt, pick(GLYPHS))
		end
		local l = Instance.new("TextLabel")
		l.BackgroundTransparency = 1
		l.Size = UDim2.new(1 / columns, 0, 0.92, 0)
		l.Position = UDim2.new(1 - c / columns, 0, 0.04, 0)
		l.Text = table.concat(txt, "\n")
		l.TextScaled = true
		l.Font = Enum.Font.Antique
		l.TextColor3 = color
		l.TextTransparency = R(0.05, 0.25)
		l.Parent = g
	end
	if seal then
		local s = Instance.new("Frame")
		s.BackgroundColor3 = Color3.fromRGB(150, 24, 20)
		s.BackgroundTransparency = 0.25
		s.BorderSizePixel = 0
		s.Size = UDim2.new(0.3, 0, 0.12, 0)
		s.SizeConstraint = Enum.SizeConstraint.RelativeXX
		s.Position = UDim2.new(0.08, 0, 0.82, 0)
		s.Parent = g
	end
	return g
end

-- a paper-and-lattice panel face (shoji): a grid of thin wooden bars drawn on the paper
local function lattice(p, face, cols, rows, torn)
	-- with the kit, the paper material has the lattice in it: only the torn panes are drawn
	local baked = variants.MansionShoji and p.Material == Enum.Material.Fabric
	if baked then
		skin(p, "MansionShoji")
		if not torn then
			return nil
		end
	end
	local g = Instance.new("SurfaceGui")
	g.Face = face
	g.LightInfluence = 1
	g.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	g.PixelsPerStud = 20
	g.MaxDistance = 90
	g.Parent = p
	for i = 1, baked and 0 or cols - 1 do
		local f = Instance.new("Frame")
		f.BackgroundColor3 = WOOD_DARK
		f.BorderSizePixel = 0
		f.Size = UDim2.new(0, 2, 1, 0)
		f.Position = UDim2.new(i / cols, -1, 0, 0)
		f.Parent = g
	end
	for i = 1, baked and 0 or rows - 1 do
		local f = Instance.new("Frame")
		f.BackgroundColor3 = WOOD_DARK
		f.BorderSizePixel = 0
		f.Size = UDim2.new(1, 0, 0, 2)
		f.Position = UDim2.new(0, 0, i / rows, -1)
		f.Parent = g
	end
	if torn then
		-- a few panes ripped out: dark holes
		for _ = 1, rng:NextInteger(1, 4) do
			local f = Instance.new("Frame")
			f.BackgroundColor3 = Color3.fromRGB(6, 5, 5)
			f.BackgroundTransparency = R(0, 0.3)
			f.BorderSizePixel = 0
			f.Size = UDim2.new(1 / cols * R(0.5, 0.95), 0, 1 / rows * R(0.4, 0.95), 0)
			f.Position = UDim2.new(rng:NextInteger(0, cols - 1) / cols + 0.02, 0, rng:NextInteger(0, rows - 1) / rows + 0.02, 0)
			f.Parent = g
		end
	end
	return g
end

-- an invisible point the creature wanders to
local function node(x, z, area)
	nodeCount += 1
	local p = part(folders.Nodes, "Node" .. nodeCount, Vector3.new(1, 1, 1), L(x, 2.5, z), Color3.new(1, 0, 0), Enum.Material.SmoothPlastic, false)
	p.Transparency = 1
	p:SetAttribute("Area", area)
	CollectionService:AddTag(p, "MansionNode")
	return p
end

--// LIGHTS -------------------------------------------------------
local function flame(holder, brightness, range, color)
	local light = Instance.new("PointLight")
	light.Color = color or LAMP_COLOR
	light.Brightness = brightness or LAMP_BRIGHTNESS
	light.Range = range or LAMP_RANGE
	light.Shadows = true
	light:SetAttribute("Base", light.Brightness)
	light.Parent = holder
	CollectionService:AddTag(light, "TombFlicker")
	return light
end

-- andon: a paper floor lantern in a wooden frame
local function andon(parent, cf, lit)
	local paper = deco(parent, "Andon", Vector3.new(1.3, 2, 1.3), cf * CFrame.new(0, 1.6, 0), lit and Color3.fromRGB(255, 196, 130) or PAPER_DIRTY, lit and Enum.Material.Neon or Enum.Material.SmoothPlastic)
	if lit then
		paper.Transparency = 0.25
		flame(paper)
	end
	if kitMesh(parent, "Andon", cf, WOOD_DARK) then
		return -- (the kit's frame: legs, shelf, lattice bars, handle)
	end
	for _, sx in ipairs({ -1, 1 }) do
		for _, sz in ipairs({ -1, 1 }) do
			deco(parent, "AndonLeg", Vector3.new(0.16, 2.9, 0.16), cf * CFrame.new(sx * 0.7, 1.45, sz * 0.7), WOOD_DARK, Enum.Material.Wood)
		end
	end
	deco(parent, "AndonTop", Vector3.new(1.6, 0.14, 1.6), cf * CFrame.new(0, 2.7, 0), WOOD_DARK, Enum.Material.Wood)
end

-- chochin: a round paper lantern hanging from the ceiling (some have fallen)
local function chochin(parent, x, z, lit, y)
	y = y or CH
	local drop = R(2.2, 3.4)
	local at = L(x, y - drop, z)
	deco(parent, "Cord", Vector3.new(0.06, drop - 1.1, 0.06), L(x, y - (drop - 1.1) / 2, z), Color3.fromRGB(20, 18, 16), Enum.Material.Fabric)
	local body = ball(parent, "Chochin", Vector3.new(1.7, 2.2, 1.7), at, lit and Color3.fromRGB(240, 120, 70) or Color3.fromRGB(110, 40, 30), lit and Enum.Material.Neon or Enum.Material.Fabric)
	if lit then
		body.Transparency = 0.3
		flame(body, LAMP_BRIGHTNESS * 1.1, LAMP_RANGE + 2)
	end
	if kitMesh(parent, "ChochinFrame", at * CFrame.Angles(0, R(0, 6.28), 0), Color3.fromRGB(22, 18, 14)) then
		return -- (the kit's ribs and lacquered caps)
	end
	for _, dy in ipairs({ 1.1, -1.1 }) do
		cyl(parent, "Rim", 0.2, 0.55, at * CFrame.new(0, dy, 0) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(22, 18, 14), Enum.Material.Wood)
	end
end

-- toro: a stone garden lantern
local function toro(parent, cf, lit)
	solid(parent, "ToroBlock", Vector3.new(2.4, 6, 2.4), cf * CFrame.new(0, 3, 0), STONE, Enum.Material.Rock).Transparency = 1
	if kitMesh(parent, "Toro", cf * CFrame.Angles(0, R(-0.2, 0.2), 0), STONE:Lerp(Color3.fromRGB(80, 96, 74), R(0, 0.35))) then
		if lit then
			local f = deco(parent, "ToroFlame", Vector3.new(0.5, 0.6, 0.5), cf * CFrame.new(0, 4.42, 0), Color3.fromRGB(255, 150, 70), Enum.Material.Neon)
			flame(f, 0.7, 14)
		end
		return
	end
	deco(parent, "ToroBase", Vector3.new(2.4, 0.8, 2.4), cf * CFrame.new(0, 0.4, 0), STONE, Enum.Material.Rock, true)
	deco(parent, "ToroPost", Vector3.new(1, 3, 1), cf * CFrame.new(0, 2.3, 0), STONE, Enum.Material.Rock, true)
	local box = deco(parent, "ToroBox", Vector3.new(1.8, 1.5, 1.8), cf * CFrame.new(0, 4.5, 0), STONE, Enum.Material.Rock, true)
	local roof = deco(parent, "ToroRoof", Vector3.new(3, 0.7, 3), cf * CFrame.new(0, 5.6, 0) * CFrame.Angles(0, math.rad(45), 0), Color3.fromRGB(70, 74, 70), Enum.Material.Rock, true)
	ball(parent, "ToroTop", Vector3.new(0.7, 0.7, 0.7), roof.CFrame * CFrame.new(0, 0.55, 0), STONE, Enum.Material.Rock)
	if lit then
		local f = deco(parent, "ToroFlame", Vector3.new(0.5, 0.6, 0.5), box.CFrame, Color3.fromRGB(255, 150, 70), Enum.Material.Neon)
		flame(f, 0.7, 14)
	end
end

-- a lattice window high in an outer wall with moonlight falling through it
-- (cf: on the inside face of the wall, LookVector pointing into the house)
local function moonWindow(cf, w, h)
	local p = folders.Props
	deco(p, "WindowBack", Vector3.new(w, h, 0.05), cf * CFrame.new(0, 0, -0.04), Color3.fromRGB(40, 50, 76), Enum.Material.Neon)
	for i = 0, math.floor(w / 0.9) do
		deco(p, "WindowBar", Vector3.new(0.2, h, 0.22), cf * CFrame.new(-w / 2 + i * (w / math.floor(w / 0.9)), 0, -0.16), WOOD_DARK, Enum.Material.Wood)
	end
	for _, dy in ipairs({ -h / 2, h / 2 }) do
		deco(p, "WindowSill", Vector3.new(w + 0.8, 0.4, 0.5), cf * CFrame.new(0, dy, -0.2), WOOD_DARK, Enum.Material.Wood)
	end
	-- boarded up long ago: planks nailed across, the light only gets in through the cracks
	for k = 1, 4 do
		if chance(0.85) then
			deco(p, "WindowBoard", Vector3.new(w + R(0.6, 1.6), R(0.6, 0.9), 0.25), cf * CFrame.new(R(-0.3, 0.3), -h / 2 + (k - 0.5) * h / 4, -0.42) * CFrame.Angles(0, 0, R(-0.18, 0.18)), WOOD_OLD:Lerp(GRIME, R(0.3, 0.6)), Enum.Material.WoodPlanks, true)
		end
	end
	local glow = deco(p, "Moonlight", Vector3.new(w, h, 0.1), cf * CFrame.new(0, 0, -0.3), MOON_COLOR, Enum.Material.SmoothPlastic)
	glow.Transparency = 1
	local s = Instance.new("SpotLight")
	s.Face = Enum.NormalId.Front -- (the part's front faces into the house)
	s.Color = MOON_COLOR
	s.Brightness = 0.9
	s.Range = 30
	s.Angle = 70
	s.Shadows = true
	s.Parent = glow
	-- the beam in the dust
	local a0 = Instance.new("Attachment")
	a0.Parent = glow
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(0, -8, -14)
	a1.Parent = glow
	local beam = Instance.new("Beam")
	beam.Attachment0 = a0
	beam.Attachment1 = a1
	beam.Width0 = w
	beam.Width1 = w * 1.6
	beam.Color = ColorSequence.new(MOON_COLOR)
	beam.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.92), NumberSequenceKeypoint.new(1, 1) })
	beam.LightEmission = 0.4
	beam.FaceCamera = true
	beam.Segments = 2
	beam.Parent = glow
end

-- dust drifting in a lit room
local function dust(parent, cf, size)
	local p = deco(parent, "Dust", size, cf, Color3.new(), Enum.Material.SmoothPlastic)
	p.Transparency = 1
	local e = Instance.new("ParticleEmitter")
	e.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	e.Color = ColorSequence.new(Color3.fromRGB(220, 200, 170))
	e.LightEmission = 0.1
	e.LightInfluence = 1
	e.Size = NumberSequence.new(0.06)
	e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.3, 0.55), NumberSequenceKeypoint.new(1, 1) })
	e.Lifetime = NumberRange.new(8, 14)
	e.Rate = 5
	e.Speed = NumberRange.new(0.1, 0.4)
	e.SpreadAngle = Vector2.new(180, 180)
	e.Acceleration = Vector3.new(0, -0.03, 0)
	e.Shape = Enum.ParticleEmitterShape.Box
	e.ShapeInOut = Enum.ParticleEmitterShapeInOut.Outward
	e.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
	e.Parent = p
end

--// WALLS --------------------------------------------------------
-- a wall run between (x1, z1) and (x2, z2) (straight along x or z), 1 stud thick, floor to ceiling,
-- with doorway gaps { at = distance along from the start, w = width, h = height }.
-- style: "plaster" (earth walls with a dark wood skirting) or "shoji" (paper screens)
local function wallRun(x1, z1, x2, z2, gaps, style, height)
	height = height or CH
	local alongX = z1 == z2
	local len = alongX and (x2 - x1) or (z2 - z1)
	local function at(t, y)
		if alongX then
			return x1 + t, y, z1
		end
		return x1, y, z1 + t
	end
	local function piece(t0, t1, y0, y1)
		local l = t1 - t0
		if l <= 0.05 or y1 - y0 <= 0.05 then
			return
		end
		local x, y, z = at((t0 + t1) / 2, (y0 + y1) / 2)
		local size = alongX and Vector3.new(l, y1 - y0, 1) or Vector3.new(1, y1 - y0, l)
		local shoji = style == "shoji" and y0 < 1
		local w = structure("Wall", size, L(x, y, z), shoji and PAPER:Lerp(PAPER_DIRTY, R(0, 0.7)) or PLASTER:Lerp(PLASTER_DARK, R(0, 0.8)), shoji and Enum.Material.Fabric or Enum.Material.Plaster)
		if y0 >= 1 and kit and kit:FindFirstChild("Ranma") and y1 - y0 > 3 then
			-- over a doorway: the kit's open lattice transom (ranma). The solid transom stays (the creature
			-- crawls over it) but is invisible, so you see through the lattice into the next room.
			w.Transparency = 1
			w.CastShadow = false
			local ry0, ry1 = y0 + 0.7, y1 - 0.5 -- (between the lintel and the top rail)
			local rx, ry, rz = at((t0 + t1) / 2, (ry0 + ry1) / 2)
			kitMesh(folders.Props, "Ranma", L(rx, ry, rz) * (alongX and CFrame.identity or CFrame.Angles(0, math.pi / 2, 0)), WOOD_DARK:Lerp(WOOD, R(0, 0.3)), Vector3.new(l, ry1 - ry0, 0.3))
			return
		end
		if shoji then
			-- paper screens: lattice on both faces, some torn
			local faces = alongX and { Enum.NormalId.Front, Enum.NormalId.Back } or { Enum.NormalId.Left, Enum.NormalId.Right }
			for _, face in ipairs(faces) do
				lattice(w, face, math.max(2, math.floor(l / 1.2)), math.max(3, math.floor((y1 - y0) / 1.4)), chance(0.35 * DECAY))
			end
		end
	end
	table.sort(gaps, function(a, b)
		return a.at < b.at
	end)
	local t = 0
	for _, g in ipairs(gaps) do
		local g0, g1 = g.at - g.w / 2, g.at + g.w / 2
		piece(t, g0, 0, height)
		piece(g0, g1, g.h, height) -- the transom over the doorway
		-- the door frame
		for _, e in ipairs({ g0, g1 }) do
			local x, _, z = at(e, 0)
			deco(folders.Props, "DoorPost", Vector3.new(0.7, g.h, 0.7) + (alongX and Vector3.new(0, 0, 0.8) or Vector3.new(0.8, 0, 0)), L(x, g.h / 2, z), WOOD_DARK, Enum.Material.Wood, true)
		end
		local x, _, z = at(g.at, 0)
		deco(folders.Props, "Lintel", alongX and Vector3.new(g.w + 1.4, 0.7, 1.6) or Vector3.new(1.6, 0.7, g.w + 1.4), L(x, g.h + 0.35, z), WOOD_DARK, Enum.Material.Wood, true)
		deco(folders.Props, "Sill", alongX and Vector3.new(g.w, 0.18, 1.3) or Vector3.new(1.3, 0.18, g.w), L(x, 0.09, z), WOOD_DARK, Enum.Material.Wood)
		t = g1
	end
	piece(t, len, 0, height)

	-- dark wooden posts (hashira) along it, a skirting board and the rail (nageshi) at door height
	local nPosts = math.max(1, math.floor(len / 7.5))
	for i = 0, nPosts do
		local tt = len * i / nPosts
		local inGap = false
		for _, g in ipairs(gaps) do
			if math.abs(tt - g.at) < g.w / 2 + 0.4 then
				inGap = true
			end
		end
		if not inGap then
			local x, _, z = at(tt, 0)
			deco(folders.Props, "Post", Vector3.new(0.75, height, 0.75) + (alongX and Vector3.new(0, 0, 0.6) or Vector3.new(0.6, 0, 0)), L(x, height / 2, z), WOOD_DARK:Lerp(WOOD, R(0, 0.4)), Enum.Material.Wood, true)
		end
	end
	local x, _, z = at(len / 2, 0)
	local rail = alongX and Vector3.new(len, 0.5, 1.35) or Vector3.new(1.35, 0.5, len)
	deco(folders.Props, "Rail", rail, L(x, DOOR_H + 0.25, z), WOOD_DARK, Enum.Material.Wood)
	deco(folders.Props, "Rail", rail, L(x, height - 0.25, z), WOOD_DARK, Enum.Material.Wood)
	if style ~= "shoji" then
		-- the skirting stops at the doorways
		local t0 = 0
		local runs = {}
		for _, g in ipairs(gaps) do
			table.insert(runs, { t0, g.at - g.w / 2 })
			t0 = g.at + g.w / 2
		end
		table.insert(runs, { t0, len })
		for _, r in ipairs(runs) do
			if r[2] - r[1] > 0.5 then
				local sx, _, sz = at((r[1] + r[2]) / 2, 0)
				deco(folders.Props, "Skirting", alongX and Vector3.new(r[2] - r[1], 2.4, 1.2) or Vector3.new(1.2, 2.4, r[2] - r[1]), L(sx, 1.2, sz), WOOD:Lerp(WOOD_DARK, R(0.2, 0.7)), Enum.Material.WoodPlanks)
			end
		end
	end
	-- stains and grime down the plaster
	for _ = 1, math.floor(len / 14 * DECAY + R(0, 1)) do
		local tt = R(1, math.max(1.1, len - 1))
		local sx, _, sz = at(tt, 0)
		local side = chance(0.5) and 0.56 or -0.56
		local off = alongX and Vector3.new(0, 0, side) or Vector3.new(side, 0, 0)
		local cf = CFrame.lookAt(L(sx, 0, sz).Position + F:VectorToWorldSpace(off) + F.UpVector * R(3, 10), L(sx, 0, sz).Position + F:VectorToWorldSpace(off * 4) + F.UpVector * R(3, 10))
		stain(folders.Props, Vector3.new(R(2, 6), R(3, 8), 0.05), cf, chance(0.12) and BLOOD or GRIME, R(0.35, 0.6))
	end
end

--// ROOMS --------------------------------------------------------
-- every room: its box (x1 < x2, z1 < z2, inside the outer walls), its floor and its doorways
-- (side N = far, S = near, W, E; `at` = position along that side in local x (N/S) or z (W/E))
local ROOMS = {
	{ id = "Entrance", name = "Entrance Hall", x1 = -31, x2 = 31, z1 = 41, z2 = IN, floor = "wood", style = "plaster",
		doors = { { "N", 0, 9 }, { "W", 62 }, { "E", 62 } } },
	{ id = "Ritual", name = "Ritual Hall", x1 = -31, x2 = 31, z1 = -IN, z2 = -41, floor = "wood", style = "plaster",
		doors = { { "S", 0, 9 }, { "W", -62 }, { "E", -62 } } },
	{ id = "Courtyard", name = "Ancestral Hall", x1 = -31, x2 = 31, z1 = -31, z2 = 31, floor = "ruin", style = "shoji",
		doors = { { "N", 0, 8 }, { "S", 0, 8 }, { "W", 0, 8 }, { "E", 0, 8 } } },
	{ id = "Tea", name = "Tea Room", x1 = -IN, x2 = -41, z1 = -31, z2 = 0, floor = "tatami", style = "shoji",
		doors = { { "E", -15 }, { "N", -88 }, { "S", -75 } } },
	{ id = "Study", name = "Study", x1 = -IN, x2 = -41, z1 = 0, z2 = 31, floor = "tatami", style = "plaster",
		doors = { { "E", 15 }, { "N", -75 }, { "S", -88 } } },
	{ id = "Shrine", name = "Family Shrine", x1 = 41, x2 = IN, z1 = -31, z2 = 0, floor = "tatami", style = "plaster",
		doors = { { "W", -15 }, { "N", 88 } } },
	{ id = "Servants", name = "Servants' Quarters", x1 = 41, x2 = IN, z1 = 0, z2 = 31, floor = "wood", style = "plaster",
		doors = { { "W", 15 }, { "S", 88 } } },
	{ id = "GreatRoom", name = "Great Room", x1 = -IN, x2 = -41, z1 = -IN, z2 = -41, floor = "tatami", style = "shoji",
		doors = { { "S", -75 }, { "E", -75 }, { "E", -55 } } },
	{ id = "Bedroom", name = "Master Bedroom", x1 = 41, x2 = IN, z1 = -IN, z2 = -75, floor = "tatami", style = "plaster",
		doors = { { "W", -92 }, { "S", 90 } } },
	{ id = "Nursery", name = "Nursery", x1 = 41, x2 = IN, z1 = -75, z2 = -41, floor = "tatami", style = "shoji",
		doors = { { "W", -58 }, { "N", 90 }, { "S", 75 } } },
	{ id = "Kitchen", name = "Kitchen", x1 = -IN, x2 = -41, z1 = 41, z2 = IN, floor = "earth", style = "plaster",
		doors = { { "E", 75 }, { "N", -75 } } },
	{ id = "Bath", name = "Bath House", x1 = 41, x2 = 75, z1 = 41, z2 = IN, floor = "stone", style = "plaster",
		doors = { { "W", 75 }, { "N", 58 }, { "E", 92 } } },
	{ id = "Collapsed", name = "Collapsed Wing", x1 = 75, x2 = IN, z1 = 41, z2 = IN, floor = "ruin", style = "plaster",
		doors = { { "W", 92 }, { "N", 95 } } },
}

-- the corridors between them: { x1, x2, z1, z2, name }
local CORRIDORS = {
	{ -41, -31, -IN, IN, "West Corridor" },
	{ 31, 41, -IN, IN, "East Corridor" },
	{ -IN, IN, -41, -31, "North Corridor" },
	{ -IN, IN, 31, 41, "South Corridor" },
}

local function onOuter(v)
	return math.abs(math.abs(v) - IN) < 0.01
end

-- builds a room's walls (each room draws its own, 0.5 inside its box; the outer walls are separate)
local function roomWalls(r)
	local sides = {
		N = { r.x1, r.z1 + 0.5, r.x2, r.z1 + 0.5, onOuter(r.z1), r.x1 },
		S = { r.x1, r.z2 - 0.5, r.x2, r.z2 - 0.5, onOuter(r.z2), r.x1 },
		W = { r.x1 + 0.5, r.z1, r.x1 + 0.5, r.z2, onOuter(r.x1), r.z1 },
		E = { r.x2 - 0.5, r.z1, r.x2 - 0.5, r.z2, onOuter(r.x2), r.z1 },
	}
	r.gaps = { N = {}, S = {}, W = {}, E = {} }
	for _, d in ipairs(r.doors) do
		local w = d[3] or DOOR_W
		table.insert(r.gaps[d[1]], { at = d[2] - sides[d[1]][6], w = w, h = DOOR_H, world = d[2] })
	end
	for side, s in pairs(sides) do
		if not s[5] then
			-- (copy the gaps: wallRun sorts them)
			local gaps = {}
			for _, g in ipairs(r.gaps[side]) do
				table.insert(gaps, { at = g.at, w = g.w, h = g.h })
			end
			wallRun(s[1], s[2], s[3], s[4], gaps, r.style)
		end
	end
end

-- where along a side something `width` wide can stand against the wall, clear of the doorways and
-- of whatever is there already. Returns the CFrame on the floor, facing into the room, or nil.
local function wallSpot(r, side, width, depth, tries)
	r.used = r.used or { N = {}, S = {}, W = {}, E = {} }
	local lo, hi
	if side == "N" or side == "S" then
		lo, hi = r.x1 + 1.5 + width / 2, r.x2 - 1.5 - width / 2
	else
		lo, hi = r.z1 + 1.5 + width / 2, r.z2 - 1.5 - width / 2
	end
	if hi < lo then
		return nil
	end
	for _ = 1, tries or 14 do
		local t = R(lo, hi)
		local ok = true
		for _, g in ipairs(r.gaps[side]) do
			if math.abs(t - g.world) < g.w / 2 + width / 2 + 2.2 then
				ok = false
			end
		end
		for _, u in ipairs(r.used[side]) do
			if math.abs(t - u[1]) < (u[2] + width) / 2 + 1 then
				ok = false
			end
		end
		if ok then
			table.insert(r.used[side], { t, width })
			local inset = 1 + depth / 2
			if side == "N" then
				return L(t, 0, r.z1 + inset) * CFrame.Angles(0, math.pi, 0), t
			elseif side == "S" then
				return L(t, 0, r.z2 - inset), t
			elseif side == "W" then
				return L(r.x1 + inset, 0, t) * CFrame.Angles(0, -math.pi / 2, 0), t
			else
				return L(r.x2 - inset, 0, t) * CFrame.Angles(0, math.pi / 2, 0), t
			end
		end
	end
	return nil
end
-- (a wallSpot CFrame sits in the middle of the thing's depth, LookVector out into the room:
-- every prop built on one treats -Z as "out into the room" and +Z as "toward the wall")
local function shuffledSides(list)
	local copy = table.clone(list)
	for i = #copy, 2, -1 do
		local j = rng:NextInteger(1, i)
		copy[i], copy[j] = copy[j], copy[i]
	end
	return copy
end
local function anySide(r, width, depth, prefer)
	local sides = prefer or { "N", "S", "W", "E" }
	for _ = 1, 3 do
		for _, side in ipairs(shuffledSides(sides)) do
			local cf = wallSpot(r, side, width, depth)
			if cf then
				return cf, side
			end
		end
	end
	return nil
end
-- keeps a stretch of wall free (something built there by hand)
local function reserve(r, side, t, width)
	r.used = r.used or { N = {}, S = {}, W = {}, E = {} }
	table.insert(r.used[side], { t, width })
end

--// HIDING PLACES -----------------------------------------------
-- cf: on the floor, against a wall, LookVector out into the room (-Z = the doors' side)
local HIDE_KINDS = {
	Wardrobe = { w = 5, h = 8.2, d = 3.9, color = WOOD_DARK, hinged = true, text = "Wardrobe" }, -- tansu
	Closet = { w = 6.6, h = 8.6, d = 4.2, color = WOOD, sliding = true, text = "Closet" }, -- oshiire
	Cupboard = { w = 5.6, h = 7.6, d = 4, color = WOOD_OLD, hinged = true, text = "Cupboard" },
}
local function hide(parent, cf, kind)
	local k = HIDE_KINDS[kind]
	hideCount += 1
	local m = Instance.new("Model")
	m.Name = "Hide_" .. hideCount
	local w, h, d = k.w, k.h, k.d
	-- local frame: origin on the floor in the middle of the front; +Z = into the cabinet
	local function at(x, y, z)
		return cf * CFrame.new(x, y, z)
	end
	local col = k.color:Lerp(WOOD_DARK, R(0, 0.4))
	solid(m, "Back", Vector3.new(w, h, 0.4), at(0, h / 2, d - 0.2), col, Enum.Material.Wood)
	solid(m, "SideL", Vector3.new(0.4, h, d), at(-w / 2 + 0.2, h / 2, d / 2), col, Enum.Material.Wood)
	solid(m, "SideR", Vector3.new(0.4, h, d), at(w / 2 - 0.2, h / 2, d / 2), col, Enum.Material.Wood)
	solid(m, "Top", Vector3.new(w, 0.4, d), at(0, h - 0.2, d / 2), col, Enum.Material.Wood)
	deco(m, "Base", Vector3.new(w + 0.2, 0.5, d + 0.1), at(0, 0.25, d / 2), WOOD_DARK, Enum.Material.Wood)
	-- the doors (solid while shut; clients swing/slide them open for the look)
	local dw = w / 2 - 0.05
	for i, sx in ipairs({ -1, 1 }) do
		local door = solid(m, i == 1 and "DoorL" or "DoorR", Vector3.new(dw, h - 0.9, 0.25), at(sx * (w / 4), h / 2 + 0.05, 0.2), col:Lerp(PAPER_DIRTY, k.sliding and 0.55 or 0), k.sliding and Enum.Material.Fabric or Enum.Material.Wood)
		door:SetAttribute("Side", sx)
		if k.sliding then
			lattice(door, Enum.NormalId.Front, 3, 5, chance(0.3 * DECAY))
		else
			-- iron pull and a panel line
			deco(m, "Pull", Vector3.new(0.12, 0.7, 0.14), at(sx * 0.35, h * 0.55, -0.02), Color3.fromRGB(30, 28, 26), Enum.Material.Metal)
			deco(m, "Panel", Vector3.new(dw - 0.7, h - 2.4, 0.04), at(sx * (w / 4), h / 2, 0.06), col:Lerp(Color3.new(), 0.25), Enum.Material.Wood)
		end
	end
	if kind == "Wardrobe" then
		-- iron corner fittings
		for _, sx in ipairs({ -1, 1 }) do
			for _, y in ipairs({ 0.9, h - 0.9 }) do
				deco(m, "Fitting", Vector3.new(0.5, 0.5, 0.08), at(sx * (w / 2 - 0.3), y, 0.03), Color3.fromRGB(34, 32, 30), Enum.Material.Metal)
			end
		end
	end
	-- grime, a scratch or a handprint by the door now and then
	if chance(0.35 * DECAY) then
		stain(m, Vector3.new(R(0.8, 1.6), R(1, 2.2), 0.05), at(R(-1.5, 1.5), R(2, 5), -0.05), chance(0.4) and BLOOD or GRIME, R(0.3, 0.55))
	end

	local function marker(name, c)
		local p = part(m, name, Vector3.new(1, 1, 1), c, Color3.new(), Enum.Material.SmoothPlastic, false)
		p.Transparency = 1
		return p
	end
	-- Inside: where you stand (feet on the floor), facing out through the doors
	marker("Inside", CFrame.lookAt(at(0, 0, d * 0.55).Position, at(0, 0, -5).Position))
	-- Peek: where its face goes when it looks in (in front of the door seam), facing the doors
	m.PrimaryPart = marker("Peek", CFrame.lookAt(at(0, 0, -2.4).Position, at(0, 0, 0).Position))
	-- Out: where you step out to
	marker("Out", CFrame.lookAt(at(0, 0, -3.3).Position, at(0, 0, -8).Position))
	local pp = marker("PromptPart", at(0, 3.4, -0.4))
	pp:SetAttribute("Text", k.text)

	m:SetAttribute("HideId", hideCount)
	m:SetAttribute("Kind", kind)
	m:SetAttribute("Occupant", 0)
	m:SetAttribute("Inspecting", false)
	m:SetAttribute("Width", w)
	m:SetAttribute("Height", h)
	CollectionService:AddTag(m, "MansionHide")
	m.Parent = parent
	return m
end

-- a hiding place against a wall of room r (any side unless told), or nothing if there's no room
local function hideIn(r, kind, prefer)
	local k = HIDE_KINDS[kind]
	local cf = anySide(r, k.w + 1.5, k.d, prefer)
	if cf then
		-- (anySide's frame looks into the room; the cabinet's +Z goes toward the wall)
		-- (the cabinet's own frame starts at its front face, the doors' side)
		return hide(folders.Hides, cf * CFrame.new(0, 0, -k.d / 2), kind)
	end
	return nil
end

-- a spot a paper may be laid on: danger 1 (quiet) .. 3 (where it likes to be)
local function paperSpot(cf, area, danger)
	table.insert(paperSpots, { cf = cf, area = area, danger = danger })
end

--// FURNITURE AND CLUTTER ------------------------------------------
local function lowTable(parent, cf, w, d)
	solid(parent, "LowTable", Vector3.new(w, 0.3, d), cf * CFrame.new(0, 1.15, 0), WOOD_DARK, Enum.Material.Wood)
	for _, sx in ipairs({ -1, 1 }) do
		for _, sz in ipairs({ -1, 1 }) do
			deco(parent, "Leg", Vector3.new(0.3, 1, 0.3), cf * CFrame.new(sx * (w / 2 - 0.4), 0.5, sz * (d / 2 - 0.4)), WOOD_DARK, Enum.Material.Wood)
		end
	end
	return cf * CFrame.new(0, 1.32, 0)
end
local function cushion(parent, cf, color)
	deco(parent, "Zabuton", Vector3.new(2, 0.3, 2.2), cf * CFrame.new(0, 0.15, 0) * CFrame.Angles(0, R(-0.4, 0.4), 0), color or Color3.fromRGB(70, 40, 40):Lerp(GRIME, R(0, 0.5)), Enum.Material.Fabric)
end
local function bowl(parent, cf)
	cyl(parent, "Bowl", 0.35, 0.45, cf * CFrame.new(0, 0.18, 0) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(40, 28, 22), Enum.Material.Wood)
end
local function cup(parent, cf, tipped)
	local c = cf * CFrame.new(0, tipped and 0.2 or 0.25, 0)
	if tipped then
		c = c * CFrame.Angles(0, R(0, 6), math.rad(90))
	else
		c = c * CFrame.Angles(0, 0, math.rad(90))
	end
	cyl(parent, "Cup", 0.5, 0.22, c, Color3.fromRGB(180, 172, 156), Enum.Material.SmoothPlastic)
end
local function futon(parent, cf, stained)
	deco(parent, "Futon", Vector3.new(3.6, 0.5, 7), cf * CFrame.new(0, 0.25, 0), CLOTH:Lerp(PAPER_DIRTY, R(0.1, 0.6)), Enum.Material.Fabric, true)
	deco(parent, "Quilt", Vector3.new(3.8, 0.35, 4.6), cf * CFrame.new(0, 0.62, 1) * CFrame.Angles(0, R(-0.15, 0.15), R(-0.05, 0.05)), Color3.fromRGB(84, 54, 60):Lerp(GRIME, R(0, 0.5)), Enum.Material.Fabric, true)
	deco(parent, "Pillow", Vector3.new(1.6, 0.6, 0.9), cf * CFrame.new(0, 0.7, -2.9), CLOTH, Enum.Material.Fabric)
	if stained then
		stain(parent, Vector3.new(R(2, 3.4), 0.05, R(2, 4)), cf * CFrame.new(R(-0.5, 0.5), 0.84, R(-1, 1)), BLOOD, R(0.1, 0.3))
	end
end
local function scroll(parent, cf, h)
	-- a hanging scroll (kakejiku) on the wall: cf on the wall face, LookVector into the room
	h = h or 5
	local p = deco(parent, "Scroll", Vector3.new(1.8, h, 0.06), cf, PAPER:Lerp(PAPER_DIRTY, R(0.2, 0.8)), Enum.Material.Fabric)
	writing(p, Enum.NormalId.Front, rng:NextInteger(1, 2), Color3.fromRGB(20, 16, 14), chance(0.5))
	cyl(parent, "ScrollRod", 2.3, 0.1, cf * CFrame.new(0, -h / 2, 0.05), WOOD_DARK, Enum.Material.Wood)
	cyl(parent, "ScrollRod", 2.1, 0.08, cf * CFrame.new(0, h / 2, 0.05), WOOD_DARK, Enum.Material.Wood)
end
local function ofuda(parent, cf, scale)
	scale = scale or 1
	local p = deco(parent, "Ofuda", Vector3.new(0.7, 2.2, 0.03) * scale, cf, Color3.fromRGB(214, 206, 180):Lerp(PAPER_DIRTY, R(0, 0.5)), Enum.Material.SmoothPlastic)
	writing(p, Enum.NormalId.Front, 1, Color3.fromRGB(150, 20, 16), true)
	writing(p, Enum.NormalId.Back, 1, Color3.fromRGB(150, 20, 16), true)
	return p
end
-- a sheet of paper: on the wall face (cf), LookVector into the room
local function wallOfuda(parent, cf, n)
	for _ = 1, n do
		ofuda(parent, cf * CFrame.new(R(-2, 2), R(-1.5, 1.5), 0) * CFrame.Angles(0, 0, R(-0.25, 0.25)), R(0.8, 1.1))
	end
end
local function candle(parent, cf, lit)
	local h = R(0.5, 1.3)
	cyl(parent, "Candle", h, 0.16, cf * CFrame.new(0, h / 2, 0) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(196, 188, 168), Enum.Material.SmoothPlastic)
	if lit then
		local f = deco(parent, "CandleFlame", Vector3.new(0.12, 0.26, 0.12), cf * CFrame.new(0, h + 0.15, 0), Color3.fromRGB(255, 170, 80), Enum.Material.Neon)
		return f
	end
end
local function candleGroup(parent, cf, n, lit)
	local lightHolder
	for _ = 1, n do
		local f = candle(parent, cf * CFrame.new(R(-1.2, 1.2), 0, R(-0.8, 0.8)), lit and chance(0.7))
		lightHolder = lightHolder or f
	end
	if lightHolder then
		flame(lightHolder, 0.55, 11)
	end
end
local function cobweb(parent, cf)
	-- a grey sheet stretched across a corner (cf: the corner up by the ceiling)
	local w = deco(parent, "Cobweb", Vector3.new(R(2, 4), R(2, 4), 0.02), cf * CFrame.Angles(math.rad(R(30, 60)), math.rad(45), 0), Color3.fromRGB(190, 190, 186), Enum.Material.SmoothPlastic)
	w.Transparency = 0.86
end
local function roomCorners(r, fn)
	for _, c in ipairs({ { r.x1 + 1.2, r.z1 + 1.2 }, { r.x2 - 1.2, r.z1 + 1.2 }, { r.x1 + 1.2, r.z2 - 1.2 }, { r.x2 - 1.2, r.z2 - 1.2 } }) do
		fn(c[1], c[2])
	end
end
local function doll(parent, cf, scale)
	scale = scale or 1
	deco(parent, "DollBody", Vector3.new(0.7, 0.9, 0.5) * scale, cf * CFrame.new(0, 0.45 * scale, 0), Color3.fromRGB(120, 24, 26):Lerp(GRIME, R(0, 0.4)), Enum.Material.Fabric)
	ball(parent, "DollHead", Vector3.new(0.5, 0.55, 0.5) * scale, cf * CFrame.new(0, 1.15 * scale, 0), Color3.fromRGB(232, 224, 214), Enum.Material.SmoothPlastic)
	deco(parent, "DollHair", Vector3.new(0.54, 0.4, 0.3) * scale, cf * CFrame.new(0, 1.3 * scale, 0.12 * scale), Color3.fromRGB(8, 8, 8), Enum.Material.Fabric)
end
local function screen(parent, cf, panels, torn)
	-- a folding screen (byobu): gold, with a black branch painted across
	local pw = 1.9
	for i = 1, panels do
		local ang = (i % 2 == 0) and 0.35 or -0.35
		local p = deco(parent, "Byobu", Vector3.new(pw, 5.4, 0.12), cf * CFrame.new((i - (panels + 1) / 2) * pw * 0.94, 2.75, (i % 2) * 0.5) * CFrame.Angles(0, ang, 0), Color3.fromRGB(150, 118, 58):Lerp(GRIME, R(0.1, 0.45)), Enum.Material.Fabric, true)
		local g = Instance.new("SurfaceGui")
		g.Face = Enum.NormalId.Front
		g.LightInfluence = 1
		g.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		g.PixelsPerStud = 24
		g.Parent = p
		for _ = 1, 3 do
			local b = Instance.new("Frame")
			b.BackgroundColor3 = Color3.fromRGB(16, 12, 10)
			b.BorderSizePixel = 0
			b.AnchorPoint = Vector2.new(0.5, 0.5)
			b.Size = UDim2.new(R(0.6, 1.3), 0, 0, rng:NextInteger(2, 4))
			b.Position = UDim2.new(R(0.2, 0.8), 0, R(0.2, 0.7), 0)
			b.Rotation = R(-40, 40)
			b.Parent = g
		end
		if torn and chance(0.5) then
			local hole = Instance.new("Frame")
			hole.BackgroundColor3 = Color3.fromRGB(8, 6, 6)
			hole.BorderSizePixel = 0
			hole.Size = UDim2.new(R(0.3, 0.7), 0, R(0.15, 0.4), 0)
			hole.Position = UDim2.new(R(0, 0.4), 0, R(0.1, 0.6), 0)
			hole.Rotation = R(-20, 20)
			hole.Parent = g
		end
	end
end
-- a fallen sliding door lying on the floor
local function fallenPanel(parent, cf)
	local p = deco(parent, "FallenShoji", Vector3.new(3.2, 0.2, 7.4), cf * CFrame.new(0, 0.12, 0) * CFrame.Angles(0, R(0, 6.28), R(-0.06, 0.06)), PAPER_DIRTY, Enum.Material.Fabric)
	lattice(p, Enum.NormalId.Top, 3, 6, true)
end
-- a broken patch of floorboards: a dark hole with splinters (just for looks: you can walk over it)
local function brokenBoards(parent, x, z)
	local cf = L(x, 0.02, z) * CFrame.Angles(0, R(0, 6.28), 0)
	deco(parent, "Hole", Vector3.new(R(2.5, 4), 0.06, R(1.5, 2.5)), cf, Color3.fromRGB(5, 4, 3), Enum.Material.SmoothPlastic)
	for _ = 1, rng:NextInteger(3, 5) do
		deco(parent, "Splinter", Vector3.new(R(0.8, 2), 0.14, 0.32), cf * CFrame.new(R(-1.6, 1.6), 0.12, R(-1, 1)) * CFrame.Angles(R(-0.4, 0.4), R(0, 6.28), R(-0.3, 0.3)), WOOD_OLD, Enum.Material.Wood)
	end
end
local function hairClump(parent, x, z)
	for _ = 1, rng:NextInteger(4, 8) do
		deco(parent, "Hair", Vector3.new(R(1.5, 3.5), 0.03, 0.05), L(x + R(-0.6, 0.6), 0.1, z + R(-0.6, 0.6)) * CFrame.Angles(0, R(0, 6.28), 0), Color3.fromRGB(6, 6, 6), Enum.Material.Fabric)
	end
end
-- scratch marks on the ceiling (it was here)
local function ceilingScratches(parent, x, z)
	local base = L(x, CH - 0.05, z) * CFrame.Angles(0, R(0, 6.28), 0)
	for i = 1, 4 do
		deco(parent, "Scratch", Vector3.new(0.12, 0.03, R(2.5, 4)), base * CFrame.new((i - 2.5) * 0.35, 0, R(-0.3, 0.3)), Color3.fromRGB(120, 100, 80), Enum.Material.Wood)
	end
end
local function handprints(parent, cf, n)
	for _ = 1, n do
		stain(parent, Vector3.new(0.6, 0.8, 0.05), cf * CFrame.new(R(-2, 2), R(-2, 2), 0) * CFrame.Angles(0, 0, R(-0.6, 0.6)), BLOOD, R(0.15, 0.4))
	end
end
-- a smear dragged across the floor from a to b
local function dragMark(parent, a, b)
	local n = math.max(2, math.floor((b - a).Magnitude / 2.5))
	for i = 0, n do
		local p = a:Lerp(b, i / n)
		stain(parent, Vector3.new(R(1, 1.6), 0.05, R(1.8, 2.6)), L(p.X, 0.1, p.Z) * CFrame.lookAt(Vector3.zero, Vector3.new((b - a).X, 0, (b - a).Z)).Rotation, BLOOD, R(0.25, 0.55))
	end
end

--// FLOORS --------------------------------------------------------
local function tatamiFloor(r)
	-- 6 x 6 blocks of two 3 x 6 mats each, turned alternately (the usual pattern), cut to fit at
	-- the edges; a little faded, some darker. Returns the mats.
	local mats = {}
	local x0, x1, z0, z1 = r.x1 + 0.6, r.x2 - 0.6, r.z1 + 0.6, r.z2 - 0.6
	local function mat(ax, az, bx, bz, alongX)
		ax, bx = math.max(ax, x0), math.min(bx, x1)
		az, bz = math.max(az, z0), math.min(bz, z1)
		local w, d = bx - ax, bz - az
		if w < 0.4 or d < 0.4 then
			return
		end
		local col = TATAMI:Lerp(TATAMI_OLD, R(0, 1)):Lerp(GRIME, R(0, 0.25 * DECAY))
		-- (each mat turned so its weave runs across it: the blocks alternate, like a real floor)
		local m = alongX and deco(folders.Props, "Tatami", Vector3.new(w - 0.06, 0.14, d - 0.06), L(ax + w / 2, 0.07, az + d / 2), col, Enum.Material.Fabric)
			or deco(folders.Props, "Tatami", Vector3.new(d - 0.06, 0.14, w - 0.06), L(ax + w / 2, 0.07, az + d / 2) * CFrame.Angles(0, math.pi / 2, 0), col, Enum.Material.Fabric)
		skin(m, "MansionTatami")
		table.insert(mats, m)
		-- the black cloth edging along the long sides
		for _, s2 in ipairs({ -1, 1 }) do
			if alongX then
				deco(folders.Props, "Heri", Vector3.new(w - 0.06, 0.15, 0.22), L(ax + w / 2, 0.075, az + d / 2 + s2 * (d / 2 - 0.14)), TATAMI_EDGE, Enum.Material.Fabric)
			else
				deco(folders.Props, "Heri", Vector3.new(0.22, 0.15, d - 0.06), L(ax + w / 2 + s2 * (w / 2 - 0.14), 0.075, az + d / 2), TATAMI_EDGE, Enum.Material.Fabric)
			end
		end
	end
	local bi = 0
	for bx = x0, x1 - 0.01, 6 do
		local bj = 0
		for bz = z0, z1 - 0.01, 6 do
			if (bi + bj) % 2 == 0 then
				mat(bx, bz, bx + 6, bz + 3, true)
				mat(bx, bz + 3, bx + 6, bz + 6, true)
			else
				mat(bx, bz, bx + 3, bz + 6, false)
				mat(bx + 3, bz, bx + 6, bz + 6, false)
			end
			bj += 1
		end
		bi += 1
	end
	return mats
end
local function roomFloor(r)
	local cx, cz = (r.x1 + r.x2) / 2, (r.z1 + r.z2) / 2
	local w, d = r.x2 - r.x1 - 1, r.z2 - r.z1 - 1
	if r.floor == "tatami" then
		tatamiFloor(r)
	elseif r.floor == "ruin" then
		-- the mats here have rotted: darker, some lifted and buckled
		for _, mat in ipairs(tatamiFloor(r)) do
			mat.Color = mat.Color:Lerp(Color3.fromRGB(30, 28, 18), R(0.4, 0.8))
			if chance(0.25) then
				mat.CFrame = mat.CFrame * CFrame.new(0, 0.3, 0) * CFrame.Angles(R(-0.12, 0.12), 0, R(-0.12, 0.12))
			end
		end
	elseif r.floor == "earth" then
		deco(folders.Props, "Doma", Vector3.new(w, 0.1, d), L(cx, 0.05, cz), Color3.fromRGB(58, 46, 36), Enum.Material.Ground)
	elseif r.floor == "stone" then
		deco(folders.Props, "StoneFloor", Vector3.new(w, 0.1, d), L(cx, 0.05, cz), Color3.fromRGB(62, 62, 60), Enum.Material.Slate)
	elseif r.floor == "garden" then
		deco(folders.Props, "Gravel", Vector3.new(w, 0.1, d), L(cx, 0.05, cz), Color3.fromRGB(96, 94, 90), Enum.Material.Pebble)
	end
	-- dust and grime on the floor
	for _ = 1, math.floor((w * d) / 500 * DECAY) + 1 do
		floorStain(folders.Props, R(r.x1 + 3, r.x2 - 3), R(r.z1 + 3, r.z2 - 3), R(3, 8), R(3, 8), GRIME, R(0.45, 0.7))
	end
	-- cobwebs in the top corners
	roomCorners(r, function(x, z)
		if chance(0.6 * DECAY) then
			cobweb(folders.Props, L(x, CH - 1, z))
		end
	end)
end

--// THE ROOMS' CONTENTS ---------------------------------------------
local P -- = folders.Props (set in build)
local function C(r)
	return (r.x1 + r.x2) / 2, (r.z1 + r.z2) / 2
end
-- a CFrame on the wall face of side `side` (LookVector into the room) at position t along it, height y
local function wallFace(r, side, t, y)
	if side == "N" then
		return CFrame.lookAt(L(t, y, r.z1 + 1.05).Position, L(t, y, r.z1 + 5).Position)
	elseif side == "S" then
		return CFrame.lookAt(L(t, y, r.z2 - 1.05).Position, L(t, y, r.z2 - 5).Position)
	elseif side == "W" then
		return CFrame.lookAt(L(r.x1 + 1.05, y, t).Position, L(r.x1 + 5, y, t).Position)
	end
	return CFrame.lookAt(L(r.x2 - 1.05, y, t).Position, L(r.x2 - 5, y, t).Position)
end
local function freeWallFace(r, side, width, y)
	local cf, t = wallSpot(r, side, width, 0.2)
	if cf then
		return wallFace(r, side, t, y)
	end
	return nil
end

local CONTENTS = {}

CONTENTS.Entrance = function(r)
	local cx, cz = C(r)
	-- the raised step up from the earthen entry, shoe shelves, a toppled screen, an umbrella stand
	deco(P, "Doma", Vector3.new(30, 0.1, 18), L(0, 0.05, r.z2 - 10), Color3.fromRGB(56, 46, 38), Enum.Material.Ground)
	deco(P, "Step", Vector3.new(30, 0.7, 2.2), L(0, 0.35, r.z2 - 20), WOOD_DARK, Enum.Material.Wood, true)
	reserve(r, "W", r.z2 - 12, 13)
	reserve(r, "E", r.z2 - 12, 13)
	for _, sx in ipairs({ -1, 1 }) do
		local x = sx * 26
		solid(P, "Getabako", Vector3.new(3, 5.5, 12), L(x, 2.75, r.z2 - 12), WOOD, Enum.Material.Wood)
		for k = 1, 4 do
			deco(P, "Shelf", Vector3.new(3.1, 0.12, 11.6), L(x, k * 1.25, r.z2 - 12), WOOD_DARK, Enum.Material.Wood)
		end
		paperSpot(L(x, 5.55, r.z2 - 12 + R(-4, 4)), r.id, 1)
	end
	for _ = 1, 6 do
		deco(P, "Geta", Vector3.new(0.8, 0.3, 1.9), L(R(-12, 12), 0.15, r.z2 - R(3, 16)) * CFrame.Angles(0, R(0, 6.28), 0), WOOD_OLD, Enum.Material.Wood)
	end
	screen(P, L(-12, 0, r.z1 + 14) * CFrame.Angles(math.rad(80), R(0, 6.28), 0) * CFrame.new(0, -2.5, 0), 3, true)
	screen(P, L(14, 0, r.z1 + 8) * CFrame.Angles(0, math.rad(10), 0), 4, true)
	andon(P, L(-20, 0, r.z1 + 4), chance(LIT_LAMP_CHANCE))
	andon(P, L(20, 0, r.z1 + 26), true)
	chochin(P, 0, cz, true)
	-- the way in from the maze: a door torn off its runners, splinters, and something dragged inside
	fallenPanel(P, L(5, 0, r.z2 - 5))
	brokenBoards(P, R(-10, 10), R(r.z1 + 8, r.z1 + 20))
	dragMark(P, Vector3.new(2, 0, r.z2 - 22), Vector3.new(-1, 0, r.z1 + 2))
	scroll(P, wallFace(r, "N", -16, 7))
	hideIn(r, "Wardrobe", { "W", "E" })
	hideIn(r, "Closet", { "N" })
	dust(P, L(0, 7, cz), Vector3.new(40, 10, 40))
	node(0, cz, r.name)
	node(-18, r.z1 + 12, r.name)
	node(18, r.z1 + 12, r.name)
end

CONTENTS.Ritual = function(r)
	local cx, cz = C(r)
	-- a circle of salt and cushions round a stained white kimono, candles, ropes and talismans
	local rc = L(0, 0, cz + 6)
	for i = 0, 35 do
		local a = i / 36 * math.pi * 2
		deco(P, "Salt", Vector3.new(1.9, 0.08, 0.4), rc * CFrame.Angles(0, a, 0) * CFrame.new(0, 0.1, -9), Color3.fromRGB(200, 196, 186), Enum.Material.Sand)
	end
	for i = 0, 7 do
		local a = i / 8 * math.pi * 2
		local cf = rc * CFrame.Angles(0, a, 0) * CFrame.new(0, 0, -11)
		cushion(P, cf, Color3.fromRGB(40, 22, 22))
		if i % 2 == 0 then
			candleGroup(P, rc * CFrame.Angles(0, a + 0.4, 0) * CFrame.new(0, 0, -8), 3, true)
		end
	end
	deco(P, "Kimono", Vector3.new(5, 0.2, 7), rc * CFrame.new(0, 0.12, 0) * CFrame.Angles(0, 0.3, 0), Color3.fromRGB(206, 200, 190), Enum.Material.Fabric)
	stain(P, Vector3.new(3, 0.05, 4), rc * CFrame.new(0.4, 0.25, 0.6), BLOOD, 0.1)
	paperSpot(rc * CFrame.new(-1.5, 0.25, -2.8), r.id, 3)
	-- shimenawa ropes across the hall with zigzag paper shide hanging off them
	for _, z in ipairs({ r.z1 + 14, r.z2 - 10 }) do
		local rope = cyl(P, "Shimenawa", r.x2 - r.x1 - 2, 0.35, L(0, CH - 2.5, z), Color3.fromRGB(176, 152, 96), Enum.Material.Fabric)
		for k = -4, 4 do
			local s = deco(P, "Shide", Vector3.new(0.5, 1.6, 0.03), rope.CFrame * CFrame.new(k * 5.5, -1.1, 0) * CFrame.Angles(0, 0, R(-0.15, 0.15)), Color3.fromRGB(214, 210, 196), Enum.Material.SmoothPlastic)
			s.Name = "Shide"
		end
	end
	-- talismans plastered over every wall
	for _, side in ipairs({ "N", "W", "E", "S" }) do
		for _ = 1, 4 do
			local f = freeWallFace(r, side, 3, R(4, 9))
			if f then
				wallOfuda(P, f, rng:NextInteger(3, 6))
			end
		end
	end
	-- side altars with candles and a cracked mirror
	for _, sx in ipairs({ -1, 1 }) do
		local base = L(sx * 22, 0, r.z1 + 12)
		solid(P, "Altar", Vector3.new(6, 2.4, 3), base * CFrame.new(0, 1.2, 0), RED_LACQUER:Lerp(GRIME, 0.4), Enum.Material.Wood)
		candleGroup(P, base * CFrame.new(0, 2.4, 0), 4, chance(0.7))
		paperSpot(base * CFrame.new(R(-1.5, 1.5), 2.42, 0.4), r.id, 2)
	end
	local mirror = deco(P, "Mirror", Vector3.new(3, 3, 0.15), L(0, 5, r.z1 + 22) * CFrame.Angles(0, math.pi, 0), Color3.fromRGB(150, 160, 170), Enum.Material.Glass, true)
	mirror.Reflectance = 0.35
	deco(P, "MirrorStand", Vector3.new(0.4, 3.6, 0.4), L(0, 1.8, r.z1 + 22.2), WOOD_DARK, Enum.Material.Wood)
	for _ = 1, 3 do
		deco(P, "Crack", Vector3.new(0.06, R(1, 2.4), 0.03), mirror.CFrame * CFrame.new(R(-0.6, 0.6), R(-0.6, 0.6), -0.09) * CFrame.Angles(0, 0, R(-1, 1)), Color3.fromRGB(20, 20, 20), Enum.Material.SmoothPlastic)
	end
	-- pillars
	for _, sx in ipairs({ -1, 1 }) do
		for _, z in ipairs({ r.z1 + 20, r.z2 - 20 }) do
			solid(P, "Pillar", Vector3.new(1.4, CH, 1.4), L(sx * 18, CH / 2, z), WOOD_DARK, Enum.Material.Wood)
		end
	end
	ceilingScratches(P, R(-10, 10), cz)
	hideIn(r, "Cupboard", { "W" })
	hideIn(r, "Cupboard", { "E" })
	hideIn(r, "Closet", { "S" })
	dust(P, L(0, 7, cz), Vector3.new(40, 10, 40))
	node(0, cz + 18, r.name)
	node(-16, cz, r.name)
	node(16, cz, r.name)
	node(0, r.z1 + 10, r.name)
end

CONTENTS.Courtyard = function(r)
	-- the Ancestral Hall: the heart of the house, roofed in, where the family gathered and something
	-- went very wrong. A sunken hearth, rows of overturned cushions, a smashed altar, the ceiling sagging.
	local cx, cz = C(r)
	-- the irori (sunken hearth) in the middle: a sooty frame, ash, a kettle on its hook
	local h = L(0, 0, 0)
	for _, e in ipairs({ { 0, -2.6, 6, 0.8 }, { 0, 2.6, 6, 0.8 }, { -2.6, 0, 0.8, 4.4 }, { 2.6, 0, 0.8, 4.4 } }) do
		solid(P, "HearthFrame", Vector3.new(e[3], 0.6, e[4]), h * CFrame.new(e[1], 0.3, e[2]), WOOD_DARK:Lerp(GRIME, 0.5), Enum.Material.Wood)
	end
	deco(P, "Ash", Vector3.new(4.4, 0.08, 4.4), h * CFrame.new(0, 0.1, 0), Color3.fromRGB(40, 38, 36), Enum.Material.Sand)
	deco(P, "HearthHook", Vector3.new(0.18, CH - 4, 0.18), h * CFrame.new(0, (CH + 4) / 2, 0), Color3.fromRGB(30, 26, 22), Enum.Material.Metal)
	ball(P, "Kettle", Vector3.new(1.8, 1.3, 1.8), h * CFrame.new(0.3, 3.2, 0) * CFrame.Angles(0, 0, 0.25), Color3.fromRGB(26, 24, 22), Enum.Material.Metal)
	stain(P, Vector3.new(9, 0.05, 9), h * CFrame.new(0, 0.12, 0), Color3.fromRGB(6, 5, 4), 0.35)
	-- the family's places round it: cushions kicked over, cups spilled, low tables on their sides
	for i = 0, 9 do
		local a = i / 10 * math.pi * 2
		local at = h * CFrame.Angles(0, a, 0) * CFrame.new(0, 0, -R(7, 9))
		if chance(0.75) then
			cushion(P, at * CFrame.Angles(R(-0.3, 0.3), R(0, 6.28), chance(0.35) and 1.4 or 0), Color3.fromRGB(96, 34, 30):Lerp(GRIME, R(0.3, 0.7)))
		end
		if chance(0.4) then
			cup(P, at * CFrame.new(R(-1, 1), 0, R(-1, 1)), true)
		end
	end
	for _ = 1, 2 do
		lowTable(P, L(R(-14, 14), 0, R(-14, 14)) * CFrame.Angles(0, R(0, 6.28), 0) * CFrame.Angles(0, 0, math.rad(80)) * CFrame.new(0.6, 0, 0), 4, 2.4)
	end
	-- the family altar against the far wall: smashed, the photographs face down
	local alt = freeWallFace(r, "N", 10, 0) or wallFace(r, "N", -14, 0)
	solid(P, "Altar", Vector3.new(8, 3.2, 2.4), alt * CFrame.new(0, 1.6, -1.3), RED_LACQUER:Lerp(GRIME, 0.55), Enum.Material.Wood)
	deco(P, "AltarTop", Vector3.new(8.6, 0.3, 2.8), alt * CFrame.new(0, 3.35, -1.3) * CFrame.Angles(0, 0, 0.08), WOOD_DARK, Enum.Material.Wood, true)
	for k = -2, 2 do
		local fr = deco(P, "PhotoFrame", Vector3.new(1, 1.3, 0.1), alt * CFrame.new(k * 1.5, 3.55, -1.3) * CFrame.Angles(math.rad(chance(0.7) and -84 or -8), 0, 0), Color3.fromRGB(20, 16, 14), Enum.Material.Wood)
		fr.CastShadow = false
	end
	for _ = 1, 3 do
		doll(P, alt * CFrame.new(R(-3, 3), 0, -R(3, 5)) * CFrame.Angles(R(-1.4, 1.4), R(0, 6.28), 0), R(0.8, 1.1))
	end
	candleGroup(P, alt * CFrame.new(0, 3.5, -1.4), 4, chance(0.6))
	wallOfuda(P, alt * CFrame.new(0, 7.5, 0), 6)
	-- the ceiling has started to come down over one side: boards hanging, plaster heaped below
	local sag = L(R(-16, -8), 0, R(8, 16))
	for _ = 1, 5 do
		deco(P, "HangingBoard", Vector3.new(R(0.8, 1.4), R(4, 8), 0.25), sag * CFrame.new(R(-5, 5), CH - R(2, 3.5), R(-5, 5)) * CFrame.Angles(R(-0.6, 0.6), R(0, 6.28), R(-0.6, 0.6)), Color3.fromRGB(38, 28, 22), Enum.Material.WoodPlanks, true)
	end
	for _ = 1, 9 do
		deco(P, "Rubble", Vector3.new(R(0.8, 2.6), R(0.3, 1), R(0.8, 2.6)), sag * CFrame.new(R(-5, 5), 0.35, R(-5, 5)) * CFrame.Angles(R(-0.4, 0.4), R(0, 6), R(-0.4, 0.4)), PLASTER_DARK:Lerp(GRIME, R(0.2, 0.6)), Enum.Material.Plaster, true)
	end
	deco(P, "FallenBeam", Vector3.new(1.2, 1.2, 16), sag * CFrame.new(0, 3.6, 0) * CFrame.Angles(math.rad(24), R(0, 6.28), 0), WOOD_DARK, Enum.Material.Wood, true)
	-- the struggle: a long smear from the hearth to the far corner, hair, handprints
	dragMark(P, Vector3.new(2, 0, -3), Vector3.new(R(18, 24), 0, -R(18, 24)))
	hairClump(P, R(-6, 6), R(-6, 6))
	handprints(P, wallFace(r, "E", R(-20, 20), 4), 4)
	ceilingScratches(P, R(-10, 10), R(-10, 10))
	screen(P, L(R(18, 22), 0, R(12, 20)) * CFrame.Angles(0, R(-0.6, 0.6), math.rad(70)), 4, true)
	chochin(P, -14, -14, chance(LIT_LAMP_CHANCE))
	chochin(P, 14, 14, chance(LIT_LAMP_CHANCE))
	andon(P, L(-22, 0, -22), chance(0.6))
	paperSpot(h * CFrame.new(0, 0.1, 3.9), r.id, 2)
	paperSpot(alt * CFrame.new(R(-2, 2), 3.55, -1.6), r.id, 2)
	hideIn(r, "Closet")
	hideIn(r, "Cupboard")
	dust(P, L(0, 7, 0), Vector3.new(50, 12, 50))
	node(0, 8, r.name)
	node(-16, 16, r.name)
	node(16, -16, r.name)
	node(-16, -16, r.name)
	node(16, 16, r.name)
end

CONTENTS.Tea = function(r)
	local cx, cz = C(r)
	local top = lowTable(P, L(cx, 0, cz), 4, 3)
	for k = 1, 3 do
		cup(P, top * CFrame.new(R(-1.4, 1.4), 0, R(-1, 1)), k == 1)
	end
	cushion(P, L(cx - 3.2, 0, cz))
	cushion(P, L(cx + 3.2, 0, cz))
	paperSpot(top * CFrame.new(0.6, 0.02, 0.4), r.id, 1)
	-- the sunken hearth (irori) with a kettle hanging over it
	local ir = L(cx - 10, 0, cz + 6)
	deco(P, "Irori", Vector3.new(4.5, 0.12, 4.5), ir * CFrame.new(0, 0.07, 0), Color3.fromRGB(70, 66, 60), Enum.Material.Sand)
	deco(P, "IroriFrame", Vector3.new(5.2, 0.2, 5.2), ir * CFrame.new(0, 0.1, 0), WOOD_DARK, Enum.Material.Wood)
	deco(P, "Chain", Vector3.new(0.12, CH - 3, 0.12), ir * CFrame.new(0, CH / 2 + 1.5, 0), Color3.fromRGB(30, 28, 26), Enum.Material.Metal)
	ball(P, "Kettle", Vector3.new(1.6, 1.4, 1.6), ir * CFrame.new(0, 2.6, 0), Color3.fromRGB(24, 22, 22), Enum.Material.Metal)
	-- the alcove (tokonoma) with a scroll and dead flowers
	local f = freeWallFace(r, "W", 6, 6.5)
	if f then
		scroll(P, f, 5.5)
		deco(P, "Tokonoma", Vector3.new(6, 0.6, 2.4), f * CFrame.new(0, -6.2, -1.1), WOOD, Enum.Material.Wood, true)
		cyl(P, "Vase", 1.3, 0.4, f * CFrame.new(1.6, -5.2, -1.2) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(60, 70, 74), Enum.Material.SmoothPlastic)
		for _ = 1, 4 do
			deco(P, "DeadStem", Vector3.new(0.06, R(1.6, 2.6), 0.06), f * CFrame.new(1.6, -3.8, -1.2) * CFrame.Angles(R(-0.5, 0.5), 0, R(-0.5, 0.5)), Color3.fromRGB(56, 44, 30), Enum.Material.Wood)
		end
	end
	andon(P, L(r.x2 - 4, 0, r.z1 + 4), chance(LIT_LAMP_CHANCE))
	hideIn(r, "Closet", { "N", "W" })
	node(cx, cz, r.name)
end

CONTENTS.Study = function(r)
	local cx, cz = C(r)
	-- a writing desk with an ink stone and brush, papers everywhere, shelves of scrolls
	local top = lowTable(P, L(cx - 4, 0, cz), 5, 2.6)
	deco(P, "InkStone", Vector3.new(0.9, 0.2, 1.4), top * CFrame.new(1.4, 0.1, 0), Color3.fromRGB(20, 20, 22), Enum.Material.Slate)
	deco(P, "Brush", Vector3.new(0.08, 0.08, 1.6), top * CFrame.new(0.6, 0.08, 0.2) * CFrame.Angles(0, 0.4, 0), WOOD, Enum.Material.Wood)
	cushion(P, L(cx - 4, 0, cz + 2.6))
	paperSpot(top * CFrame.new(-1, 0.02, 0), r.id, 1)
	for _ = 1, 14 do
		local p = deco(P, "LoosePaper", Vector3.new(1.1, 0.03, 1.5), L(cx + R(-12, 12), 0.18, cz + R(-10, 10)) * CFrame.Angles(0, R(0, 6.28), 0), PAPER:Lerp(PAPER_DIRTY, R(0, 1)), Enum.Material.SmoothPlastic)
		if chance(0.5) then
			writing(p, Enum.NormalId.Top, 2, Color3.fromRGB(30, 24, 20), false)
		end
	end
	for _ = 1, 2 do
		local cf = anySide(r, 7, 2.2, { "N", "W" })
		if cf then
			solid(P, "Shelf", Vector3.new(7, 7, 2.2), cf * CFrame.new(0, 3.5, 0), WOOD_DARK, Enum.Material.Wood)
			for k = 1, 3 do
				for _ = 1, 5 do
					cyl(P, "ScrollRoll", 1.8, R(0.18, 0.3), cf * CFrame.new(R(-3, 3), k * 2 + 0.2, -0.6) * CFrame.Angles(0, math.rad(90) + R(-0.3, 0.3), 0), PAPER_DIRTY, Enum.Material.Fabric)
				end
			end
		end
	end
	chochin(P, cx + 6, cz, chance(LIT_LAMP_CHANCE))
	hideIn(r, "Wardrobe", { "S", "W" })
	hideIn(r, "Closet")
	node(cx, cz, r.name)
end

CONTENTS.Shrine = function(r)
	local cx, cz = C(r)
	-- the family altar (butsudan), doors open on rows of memorial tablets, faded portraits
	local cf = anySide(r, 7, 3, { "E" }) or anySide(r, 7, 3)
	if cf then
		solid(P, "Butsudan", Vector3.new(6, 7, 3), cf * CFrame.new(0, 3.5, 0), Color3.fromRGB(20, 14, 12), Enum.Material.Wood)
		deco(P, "ButsudanInside", Vector3.new(5, 5.4, 0.1), cf * CFrame.new(0, 4, -1.4), Color3.fromRGB(110, 80, 30), Enum.Material.Foil)
		for k = 1, 5 do
			deco(P, "Ihai", Vector3.new(0.5, 1.6, 0.2), cf * CFrame.new(-2 + k, 3.6 + (k % 2) * 0.8, -1.6), Color3.fromRGB(14, 10, 10), Enum.Material.Wood)
		end
		for _, sx in ipairs({ -1, 1 }) do
			deco(P, "ButsudanDoor", Vector3.new(3, 5.6, 0.2), cf * CFrame.new(sx * 4.2, 4, -2.6) * CFrame.Angles(0, sx * 1.2, 0), Color3.fromRGB(20, 14, 12), Enum.Material.Wood)
		end
		candleGroup(P, cf * CFrame.new(0, 0, -3), 3, true)
		paperSpot(cf * CFrame.new(0.8, 0.1, -2.3), r.id, 2)
		-- portraits along the top: dark frames, faces scratched out
		for k = -1, 1 do
			local frame = deco(P, "Portrait", Vector3.new(1.6, 2.1, 0.1), cf * CFrame.new(k * 2.2, 9.5, 1.2), Color3.fromRGB(16, 14, 12), Enum.Material.Wood)
			local pic = deco(P, "Photo", Vector3.new(1.3, 1.8, 0.05), frame.CFrame * CFrame.new(0, 0, -0.06), Color3.fromRGB(70, 66, 60), Enum.Material.SmoothPlastic)
			ball(P, "Face", Vector3.new(0.6, 0.8, 0.04), pic.CFrame * CFrame.new(0, 0.2, -0.03), k == 0 and Color3.fromRGB(8, 8, 8) or Color3.fromRGB(150, 144, 134), Enum.Material.SmoothPlastic)
		end
	end
	for k = 1, 4 do
		cushion(P, L(cx + R(-6, 6), 0, cz + R(-6, 6)))
	end
	andon(P, L(r.x1 + 4, 0, r.z2 - 4), true)
	wallOfuda(P, wallFace(r, "N", cx, 7), 4)
	hideIn(r, "Wardrobe", { "S", "W" })
	node(cx, cz, r.name)
end

CONTENTS.Servants = function(r)
	local cx, cz = C(r)
	for k = 1, 4 do
		futon(P, L(r.x1 + 8 + (k - 1) * 13, 0, cz + R(-4, 4)) * CFrame.Angles(0, R(-0.3, 0.3), 0), k == 3)
	end
	for _ = 1, 3 do
		cyl(P, "RolledFuton", 3.4, 0.9, L(R(r.x1 + 4, r.x2 - 4), 0.9, r.z2 - 3) * CFrame.Angles(0, 0, 0), CLOTH:Lerp(GRIME, R(0.2, 0.6)), Enum.Material.Fabric)
	end
	paperSpot(L(r.x1 + 8 + 26 + 2.4, 0.1, cz + 1), r.id, 1)
	-- a kimono stand with a robe hung on it like a body
	local ks = anySide(r, 6, 1, { "N", "E" })
	if ks then
		for _, sx in ipairs({ -1, 1 }) do
			deco(P, "StandPost", Vector3.new(0.3, 6, 0.3), ks * CFrame.new(sx * 2.6, 3, 0), WOOD_DARK, Enum.Material.Wood, true)
		end
		deco(P, "StandBar", Vector3.new(6.4, 0.3, 0.3), ks * CFrame.new(0, 5.8, 0), WOOD_DARK, Enum.Material.Wood)
		deco(P, "Kimono", Vector3.new(5.6, 4.6, 0.2), ks * CFrame.new(0, 3.5, 0), Color3.fromRGB(150, 140, 160):Lerp(GRIME, 0.4), Enum.Material.Fabric, true)
	end
	chochin(P, cx, cz, chance(LIT_LAMP_CHANCE))
	hairClump(P, cx + R(-6, 6), cz + R(-6, 6))
	hideIn(r, "Closet", { "N" })
	hideIn(r, "Cupboard", { "E", "S" })
	node(cx, cz, r.name)
end

CONTENTS.GreatRoom = function(r)
	local cx, cz = C(r)
	-- the big formal room: a long banquet laid out and abandoned, pillars, screens and a doll stand
	for k = -2, 2 do
		local top = lowTable(P, L(cx + k * 6, 0, cz + 6), 5.6, 3)
		for _ = 1, 3 do
			if chance(0.7) then
				bowl(P, top * CFrame.new(R(-2, 2), 0, R(-1, 1)))
			end
		end
		cushion(P, L(cx + k * 6, 0, cz + 9.2))
		cushion(P, L(cx + k * 6, 0, cz + 2.8))
	end
	for _ = 1, 5 do
		cup(P, L(cx + R(-15, 15), 0, cz + R(2, 11)), true)
	end
	-- the hina doll stand: tiered red steps, the dolls on it all turned to face the wall
	local ds = anySide(r, 8, 5, { "N" }) or anySide(r, 8, 5)
	if ds then
		for k = 1, 4 do
			solid(P, "DollStep", Vector3.new(8, k * 1.1, 1.3), ds * CFrame.new(0, k * 0.55, -2.5 + k * 1.2), RED_LACQUER, Enum.Material.Fabric)
		end
		for k = 1, 4 do
			for j = 1, 3 do
				doll(P, ds * CFrame.new((j - 2) * 2.2, k * 1.1, -2.5 + k * 1.2) * CFrame.Angles(0, math.pi, 0), 0.8)
			end
		end
		-- ...except one, which faces you
		doll(P, ds * CFrame.new(0.6, 0, -3.2), 1)
		paperSpot(ds * CFrame.new(-2.2, 0.1, -3.4), r.id, 2)
	end
	for _, sx in ipairs({ -1, 1 }) do
		for _, sz in ipairs({ -1, 1 }) do
			solid(P, "Pillar", Vector3.new(1.4, CH, 1.4), L(cx + sx * 14, CH / 2, cz + sz * 14), WOOD_DARK, Enum.Material.Wood)
		end
	end
	screen(P, L(cx - 12, 0, cz - 14) * CFrame.Angles(0, 0.4, 0), 6, true)
	scroll(P, wallFace(r, "W", cz, 7), 6)
	chochin(P, cx, cz - 2, true)
	chochin(P, cx + 16, cz + 16, chance(LIT_LAMP_CHANCE))
	ceilingScratches(P, cx + R(-10, 10), cz + R(-10, 10))
	hideIn(r, "Closet", { "W" })
	hideIn(r, "Wardrobe", { "N" })
	hideIn(r, "Cupboard", { "S", "W" })
	dust(P, L(cx, 7, cz), Vector3.new(50, 10, 50))
	node(cx, cz - 8, r.name)
	node(cx - 18, cz + 16, r.name)
	node(cx + 18, cz + 16, r.name)
end

CONTENTS.Bedroom = function(r)
	local cx, cz = C(r)
	futon(P, L(cx, 0, cz) * CFrame.Angles(0, math.rad(90), 0), true)
	dragMark(P, Vector3.new(cx + 3, 0, cz), Vector3.new(r.x1 + 2, 0, r.z1 + 20))
	hairClump(P, cx - 4, cz + 3)
	hairClump(P, cx + 8, cz - 4)
	-- the dressing table: its mirror covered with a cloth
	local dt = anySide(r, 4, 2, { "E", "N" })
	if dt then
		solid(P, "Kyodai", Vector3.new(4, 2.6, 2), dt * CFrame.new(0, 1.3, 0), RED_LACQUER:Lerp(GRIME, 0.3), Enum.Material.Wood)
		deco(P, "MirrorCloth", Vector3.new(2.6, 3.4, 0.2), dt * CFrame.new(0, 4.4, 0.4), Color3.fromRGB(110, 30, 34), Enum.Material.Fabric, true)
		paperSpot(dt * CFrame.new(-0.8, 2.62, -0.2), r.id, 2)
		for _ = 1, 3 do
			deco(P, "Comb", Vector3.new(0.8, 0.06, 0.3), dt * CFrame.new(R(-1.4, 1.4), 2.64, R(-0.6, 0.6)) * CFrame.Angles(0, R(0, 6), 0), WOOD_OLD, Enum.Material.Wood)
		end
	end
	ceilingScratches(P, cx, cz)
	ceilingScratches(P, cx + 6, cz - 3)
	handprints(P, wallFace(r, "N", cx + R(-6, 6), 5), 4)
	andon(P, L(r.x2 - 4, 0, r.z2 - 4), chance(LIT_LAMP_CHANCE))
	hideIn(r, "Wardrobe", { "N", "E" })
	hideIn(r, "Closet", { "N", "E" })
	node(cx, cz, r.name)
end

CONTENTS.Nursery = function(r)
	local cx, cz = C(r)
	futon(P, L(cx - 6, 0, cz) * CFrame.Angles(0, 0.2, 0) * CFrame.new(0, 0, 0), false)
	futon(P, L(cx + 4, 0, cz + 2) * CFrame.Angles(0, -0.1, 0), false)
	-- toys: spinning tops, temari balls, a wooden horse; and a doll sitting facing the corner
	for _ = 1, 4 do
		ball(P, "Temari", Vector3.new(0.9, 0.9, 0.9), L(cx + R(-12, 12), 0.45, cz + R(-10, 10)), Color3.fromRGB(150, 40, 40):Lerp(Color3.fromRGB(40, 60, 120), R(0, 1)), Enum.Material.Fabric)
	end
	for _ = 1, 3 do
		deco(P, "Koma", Vector3.new(0.7, 0.5, 0.7), L(cx + R(-12, 12), 0.25, cz + R(-10, 10)) * CFrame.Angles(R(0, 1.2), R(0, 6), 0), Color3.fromRGB(160, 120, 50), Enum.Material.Wood)
	end
	solid(P, "WoodenHorse", Vector3.new(1, 2, 3), L(cx + 10, 1, cz - 8) * CFrame.Angles(0, 0.6, 0), WOOD_OLD, Enum.Material.Wood)
	doll(P, L(r.x2 - 2.2, 0, r.z1 + 2.2) * CFrame.Angles(0, math.rad(-45), 0), 1.4)
	-- children's drawings on the wall: a tall pale figure, scrawled in red, over and over
	for _ = 1, 6 do
		local f = freeWallFace(r, chance(0.5) and "S" or "N", 1.6, R(3, 6))
		if f then
			local p = deco(P, "Drawing", Vector3.new(1.4, 1.8, 0.03), f * CFrame.Angles(0, 0, R(-0.2, 0.2)), PAPER, Enum.Material.SmoothPlastic)
			local g = Instance.new("SurfaceGui")
			g.Face = Enum.NormalId.Front
			g.LightInfluence = 1
			g.Parent = p
			local fig = Instance.new("Frame")
			fig.BackgroundColor3 = Color3.fromRGB(150, 16, 16)
			fig.BorderSizePixel = 0
			fig.Size = UDim2.new(0.08, 0, 0.75, 0)
			fig.Position = UDim2.new(0.46, 0, 0.12, 0)
			fig.Rotation = 180
			fig.Parent = g
			local head = Instance.new("Frame")
			head.BackgroundColor3 = Color3.fromRGB(150, 16, 16)
			head.BorderSizePixel = 0
			head.Size = UDim2.new(0.3, 0, 0.18, 0)
			head.Position = UDim2.new(0.35, 0, 0.78, 0)
			head.Parent = g
		end
	end
	paperSpot(L(cx + R(-3, 3), 0.1, cz + 6), r.id, 1)
	chochin(P, cx, cz, chance(LIT_LAMP_CHANCE))
	hideIn(r, "Wardrobe", { "E" })
	node(cx, cz, r.name)
end

CONTENTS.Kitchen = function(r)
	local cx, cz = C(r)
	-- the clay stove (kamado) with pots, a big water jar, the sink, shelves, the butcher's block
	local ka = anySide(r, 10, 4, { "W" }) or anySide(r, 10, 4)
	if ka then
		solid(P, "Kamado", Vector3.new(10, 3, 4), ka * CFrame.new(0, 1.5, 0), Color3.fromRGB(110, 82, 62), Enum.Material.Concrete)
		for _, sx in ipairs({ -2.5, 2.5 }) do
			ball(P, "Pot", Vector3.new(2.4, 1.4, 2.4), ka * CFrame.new(sx, 3.6, 0), Color3.fromRGB(26, 24, 22), Enum.Material.Metal)
			deco(P, "Firebox", Vector3.new(1.6, 1.2, 0.1), ka * CFrame.new(sx, 1, -2.02), Color3.fromRGB(8, 6, 4), Enum.Material.SmoothPlastic)
		end
		paperSpot(ka * CFrame.new(R(-3, 3), 0.1, -3.2), r.id, 2)
	end
	for _ = 1, 2 do
		local cf = anySide(r, 6, 2, { "N", "S" })
		if cf then
			solid(P, "KitchenShelf", Vector3.new(6, 6, 2), cf * CFrame.new(0, 3, 0), WOOD_OLD, Enum.Material.Wood)
			for k = 1, 3 do
				for _ = 1, 3 do
					cyl(P, "Jar", 1.1, 0.45, cf * CFrame.new(R(-2.4, 2.4), k * 1.9 - 0.4, -0.2) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(90, 70, 50):Lerp(Color3.fromRGB(40, 40, 40), R(0, 1)), Enum.Material.SmoothPlastic)
				end
			end
		end
	end
	solid(P, "WaterJar", Vector3.new(4, 3, 3), L(cx + 8, 2, cz - 12) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(70, 56, 44), Enum.Material.Concrete).Shape = Enum.PartType.Cylinder
	local block = L(cx, 0, cz)
	solid(P, "ButcherBlock", Vector3.new(6, 3, 3.4), block * CFrame.new(0, 1.5, 0), WOOD_OLD, Enum.Material.WoodPlanks)
	stain(P, Vector3.new(3.4, 0.05, 2.2), block * CFrame.new(0.5, 3.03, 0), BLOOD, 0.1)
	deco(P, "Cleaver", Vector3.new(1.4, 0.06, 0.6), block * CFrame.new(-1.2, 3.06, 0.4) * CFrame.Angles(0, 0.5, 0), Color3.fromRGB(70, 70, 72), Enum.Material.Metal)
	floorStain(P, cx + 1.5, cz + 2.5, 4, 3, BLOOD, 0.2)
	for _ = 1, 6 do
		bowl(P, L(cx + R(-16, 16), 0, cz + R(-16, 16)))
	end
	chochin(P, cx - 10, cz, true)
	hideIn(r, "Cupboard", { "N" })
	hideIn(r, "Cupboard", { "S" })
	hideIn(r, "Cupboard", { "W", "E" })
	dust(P, L(cx, 7, cz), Vector3.new(40, 10, 40))
	node(cx, cz - 14, r.name)
	node(cx + 14, cz + 14, r.name)
end

CONTENTS.Bath = function(r)
	local cx, cz = C(r)
	-- the wooden tub full of black water, buckets, a stool
	local tub = L(cx, 0, cz + 8)
	solid(P, "Ofuro", Vector3.new(7, 3, 5), tub * CFrame.new(0, 1.5, 0), WOOD_OLD, Enum.Material.WoodPlanks)
	deco(P, "BlackWater", Vector3.new(6.2, 0.1, 4.2), tub * CFrame.new(0, 2.75, 0), Color3.fromRGB(6, 8, 8), Enum.Material.Glass).Reflectance = 0.25
	hairClump(P, cx + 2.6, cz + 5)
	handprints(P, tub * CFrame.new(0, 2.2, -2.56) * CFrame.Angles(0, math.pi, 0), 3)
	paperSpot(tub * CFrame.new(-2.4, 0.1, -3.4), r.id, 2)
	for _ = 1, 3 do
		cyl(P, "Bucket", 1.2, 0.7, L(cx + R(-8, 8), 0.6, cz + R(-14, -4)) * CFrame.Angles(0, 0, math.rad(90)), WOOD_OLD, Enum.Material.Wood)
	end
	deco(P, "Stool", Vector3.new(1.4, 1, 1.4), L(cx - 4, 0.5, cz - 2), WOOD_OLD, Enum.Material.Wood)
	andon(P, L(r.x1 + 4, 0, r.z1 + 4), chance(LIT_LAMP_CHANCE))
	hideIn(r, "Cupboard", { "S" })
	hideIn(r, "Closet", { "W", "N" })
	node(cx, cz - 6, r.name)
end

CONTENTS.Collapsed = function(r)
	local cx, cz = C(r)
	-- the floor above has fallen through: beams down across the room, rubble, boards hanging off the ceiling
	for _ = 1, 4 do
		deco(P, "FallenBeam", Vector3.new(1.4, 1.4, R(14, 22)), L(cx + R(-8, 8), R(2, 5), cz + R(-14, 14)) * CFrame.Angles(R(-0.4, 0.4), R(-0.6, 0.6), R(-0.2, 0.2)), WOOD_DARK, Enum.Material.Wood, true)
	end
	for _ = 1, 10 do
		deco(P, "Rubble", Vector3.new(R(1, 3), R(0.4, 1.4), R(1, 3)), L(cx + R(-12, 12), 0.4, cz + R(-25, 25)) * CFrame.Angles(R(-0.4, 0.4), R(0, 6), R(-0.4, 0.4)), PLASTER_DARK:Lerp(GRIME, R(0, 0.5)), Enum.Material.Plaster, true)
	end
	for _ = 1, 10 do
		deco(P, "HangingBoard", Vector3.new(R(0.8, 1.4), R(4, 9), 0.25), L(cx + R(-12, 12), CH - R(2, 4), cz + R(-25, 25)) * CFrame.Angles(R(-0.7, 0.7), R(0, 6.28), R(-0.7, 0.7)), Color3.fromRGB(38, 28, 22), Enum.Material.WoodPlanks, true)
	end
	for _ = 1, 6 do
		stain(P, Vector3.new(R(4, 8), R(4, 7), 0.05), wallFace(r, chance(0.5) and "E" or "W", cz + R(-24, 24), R(3, 10)), Color3.fromRGB(20, 26, 14), R(0.3, 0.55)) -- (black mould where the rain got in)
	end
	for _ = 1, 5 do
		floorStain(P, cx + R(-10, 10), cz + R(-22, 22), R(3, 6), R(3, 6), Color3.fromRGB(10, 12, 10), R(0.2, 0.4)) -- (old puddles)
	end
	-- a staircase that went up to the floor that isn't there any more
	local st = L(cx + 4, 0, r.z2 - 10)
	for k = 1, 9 do
		solid(P, "Stair", Vector3.new(4, 0.6, 1.8), st * CFrame.new(0, k * 1.05 - 0.3, -k * 1.6), WOOD_DARK:Lerp(WOOD, R(0, 0.3)), Enum.Material.Wood)
	end
	deco(P, "StairSide", Vector3.new(0.4, 10, 15), st * CFrame.new(2.2, 4.5, -7.5) * CFrame.Angles(math.rad(-34), 0, 0), WOOD_DARK, Enum.Material.Wood, true)
	paperSpot(L(cx - 6, 0.1, cz - 18), r.id, 3)
	hideIn(r, "Wardrobe", { "W" })
	dust(P, L(cx, 8, cz), Vector3.new(26, 12, 50))
	node(cx - 4, cz - 12, r.name)
	node(cx - 4, cz + 12, r.name)
end

--// DECAY (every room) ----------------------------------------------
-- years of nobody: mould and water down the walls, the ceiling coming apart, plaster and junk on the
-- floor, smashed pottery, paper everywhere, holes in the boards. All decoration (nothing to snag on).
local function ruinRoom(r)
	local cx, cz = C(r)
	local w, d = r.x2 - r.x1, r.z2 - r.z1
	local area = w * d
	local n = function(per)
		return math.floor(area / per * DECAY + R(0, 1))
	end
	-- mould and water streaks running down the walls (rooms only: corridors borrow the rooms' walls)
	for _ = 1, r.corridor and 0 or n(400) do
		local side = pick({ "N", "S", "W", "E" })
		local along = (side == "N" or side == "S") and R(r.x1 + 3, r.x2 - 3) or R(r.z1 + 3, r.z2 - 3)
		local cf = wallFace(r, side, along, R(5, 10))
		stain(P, Vector3.new(R(2, 6), R(5, 11), 0.05), cf * CFrame.new(0, 0, -0.06), chance(0.5) and Color3.fromRGB(18, 22, 12) or Color3.fromRGB(28, 20, 12), R(0.25, 0.5))
	end
	-- boards hanging down from the ceiling
	for _ = 1, n(900) do
		deco(P, "HangingBoard", Vector3.new(R(0.8, 1.3), R(3, 6), 0.2), L(R(r.x1 + 3, r.x2 - 3), CH - R(1.5, 2.8), R(r.z1 + 3, r.z2 - 3)) * CFrame.Angles(R(-0.5, 0.5), R(0, 6.28), R(-0.5, 0.5)), Color3.fromRGB(38, 28, 22), Enum.Material.WoodPlanks, true)
	end
	-- plaster fallen off the walls, heaped along their feet
	for _ = 1, r.corridor and 0 or n(250) do
		local side = pick({ "N", "S", "W", "E" })
		local along = (side == "N" or side == "S") and R(r.x1 + 2, r.x2 - 2) or R(r.z1 + 2, r.z2 - 2)
		local cf = wallFace(r, side, along, 0) * CFrame.new(R(-1, 1), 0.25, -R(0.6, 2))
		deco(P, "Plaster", Vector3.new(R(0.5, 1.8), R(0.15, 0.5), R(0.5, 1.4)), cf * CFrame.Angles(R(-0.3, 0.3), R(0, 6.28), R(-0.3, 0.3)), PLASTER:Lerp(GRIME, R(0.2, 0.6)), Enum.Material.Plaster)
	end
	-- smashed pottery, scattered papers, rags
	for _ = 1, n(350) do
		deco(P, "Shard", Vector3.new(R(0.3, 0.8), 0.08, R(0.3, 0.6)), L(R(r.x1 + 2, r.x2 - 2), 0.1, R(r.z1 + 2, r.z2 - 2)) * CFrame.Angles(R(-0.2, 0.2), R(0, 6.28), 0), pick({ Color3.fromRGB(170, 160, 140), Color3.fromRGB(60, 70, 90), Color3.fromRGB(110, 60, 40) }), Enum.Material.Glass)
	end
	for _ = 1, n(300) do
		local sheet = deco(P, "Scrap", Vector3.new(R(0.6, 1.2), 0.03, R(0.8, 1.5)), L(R(r.x1 + 2, r.x2 - 2), 0.1, R(r.z1 + 2, r.z2 - 2)) * CFrame.Angles(R(-0.15, 0.15), R(0, 6.28), R(-0.15, 0.15)), PAPER_DIRTY:Lerp(GRIME, R(0.1, 0.6)), Enum.Material.Fabric)
		sheet.CastShadow = false
	end
	for _ = 1, n(900) do
		deco(P, "Rag", Vector3.new(R(1, 2.2), 0.06, R(0.8, 1.6)), L(R(r.x1 + 2, r.x2 - 2), 0.12, R(r.z1 + 2, r.z2 - 2)) * CFrame.Angles(R(-0.2, 0.2), R(0, 6.28), 0), CLOTH:Lerp(GRIME, R(0.4, 0.8)), Enum.Material.Fabric)
	end
	-- rotten patches in the floor
	for _ = 1, n(1200) do
		brokenBoards(P, R(r.x1 + 4, r.x2 - 4), R(r.z1 + 4, r.z2 - 4))
	end
	-- more cobwebs, strung between the ceiling beams too
	for _ = 1, n(600) do
		cobweb(P, L(R(r.x1 + 2, r.x2 - 2), CH - 0.9, R(r.z1 + 2, r.z2 - 2)))
	end
	-- now and then, old blood
	if chance(0.35 * DECAY) then
		floorStain(P, cx + R(-w / 4, w / 4), cz + R(-d / 4, d / 4), R(2, 4), R(2, 4), BLOOD, R(0.2, 0.4))
	end
end

--// BUILD ------------------------------------------------------------
-- m: the room model; center: the middle of the house on the floor; facing: the direction of the
-- way out (the far wall); entryW: how wide the way in from the maze is; seed: Random
function MansionBuilder.build(m, center, facing, entryW, random)
	rng = random or Random.new()
	model = m
	hideCount, nodeCount = 0, 0
	table.clear(paperSpots)
	F = CFrame.lookAt(center, center + facing)
	folders = {}
	for _, n in ipairs({ "Structure", "Props", "Hides", "Papers", "Nodes" }) do
		local f = Instance.new("Folder")
		f.Name = n
		f.Parent = m
		folders[n] = f
	end
	P = folders.Props
	for _, r in ipairs(ROOMS) do
		r.used = nil
	end
	kit = ServerStorage:FindFirstChild("MansionKit")
	table.clear(variants)
	for _, name in ipairs({ "MansionPlaster", "MansionShoji", "MansionTatami", "MansionBoards", "MansionTimber", "MansionCeiling", "MansionStone" }) do
		variants[name] = MaterialService:FindFirstChild(name) ~= nil
	end

	-- the floor (walked on), and the ceiling in tiles, left open over the courtyard and the collapse
	local floor = part(m, "Floor", Vector3.new(2 * S, 2, 2 * S), L(0, -1, 0), WOOD:Lerp(WOOD_DARK, 0.5), Enum.Material.WoodPlanks, true)
	floor.CastShadow = false
	-- the ceiling: one whole slab (nothing in the house is open to the sky), sagging and patched
	skin(structure("Ceiling", Vector3.new(2 * S, 1.5, 2 * S), L(0, CH + 0.75, 0), Color3.fromRGB(52, 39, 31), Enum.Material.WoodPlanks), "MansionCeiling")
	-- the ceiling's beams, crossing every 12 studs; a few have cracked and dropped at one end
	for k = -S + 12, S - 12, 12 do
		if chance(0.15 * DECAY) then
			deco(P, "Beam", Vector3.new(2 * S - 4, 0.7, 0.6), L(0, CH - 0.35, k), WOOD_DARK, Enum.Material.Wood)
			local x = R(-80, 80)
			deco(P, "CrackedBeam", Vector3.new(14, 0.7, 0.6), L(x, CH - 2.2, k) * CFrame.Angles(0, 0, math.rad(R(12, 18)) * (chance(0.5) and 1 or -1)), WOOD_DARK:Lerp(GRIME, 0.3), Enum.Material.Wood, true)
		else
			deco(P, "Beam", Vector3.new(2 * S - 4, 0.7, 0.6), L(0, CH - 0.35, k), WOOD_DARK, Enum.Material.Wood)
		end
	end
	-- water stains spreading across the ceiling boards
	for _ = 1, math.floor(18 * DECAY) do
		stain(P, Vector3.new(R(4, 10), 0.05, R(4, 10)), L(R(-100, 100), CH - 0.05, R(-100, 100)) * CFrame.Angles(0, R(0, 6.28), 0), Color3.fromRGB(16, 12, 8), R(0.3, 0.6))
	end

	-- the outer walls, the way in from the maze (near side, middle) and the sealed way out (far side)
	local function outer(name, size, cf)
		structure(name, size, cf, PLASTER_DARK, Enum.Material.Plaster)
	end
	local H = CH + 1.5
	local function outerRun(zSide, gapW, gapH)
		-- along x at z = zSide * (S - 1), with a gap in the middle
		local z = zSide * (S - 1)
		local half = (2 * S - gapW) / 2
		outer("OuterWall", Vector3.new(half, H, 2), L(-S + half / 2, H / 2, z))
		outer("OuterWall", Vector3.new(half, H, 2), L(S - half / 2, H / 2, z))
		outer("OuterWall", Vector3.new(gapW, H - gapH, 2), L(0, gapH + (H - gapH) / 2, z))
	end
	outerRun(1, entryW, 12)
	outerRun(-1, EXIT_W, EXIT_H)
	outer("OuterWall", Vector3.new(2, H, 2 * S), L(-(S - 1), H / 2, 0))
	outer("OuterWall", Vector3.new(2, H, 2 * S), L(S - 1, H / 2, 0))
	for _, x in ipairs({ -S + 2, S - 2 }) do
		deco(P, "OuterSkirting", Vector3.new(1, 2.4, 2 * S - 4), L(x + (x < 0 and 0.5 or -0.5), 1.2, 0), WOOD_DARK, Enum.Material.WoodPlanks)
	end
	-- the broken frame of the way in: the door was smashed in from the maze side
	for _, sx in ipairs({ -1, 1 }) do
		deco(P, "EntryPost", Vector3.new(1, 12, 2.6), L(sx * (entryW / 2 + 0.5), 6, S - 1), WOOD_DARK, Enum.Material.Wood, true)
	end
	deco(P, "EntryLintel", Vector3.new(entryW + 3, 1, 2.6), L(0, 12.5, S - 1), WOOD_DARK, Enum.Material.Wood, true)
	for _ = 1, 6 do
		deco(P, "Splinter", Vector3.new(R(0.8, 2.4), 0.2, 0.4), L(R(-entryW / 2, entryW / 2), 0.15, S - R(3, 8)) * CFrame.Angles(0, R(0, 6.28), 0), WOOD_OLD, Enum.Material.Wood)
	end

	-- the windows at the corridors' dead ends: moonlight
	for _, w in ipairs({ { -36, -IN, 0 }, { 36, -IN, 0 }, { -36, IN, math.pi }, { 36, IN, math.pi }, { -IN, -36, -math.pi / 2 }, { -IN, 36, -math.pi / 2 }, { IN, -36, math.pi / 2 }, { IN, 36, math.pi / 2 } }) do
		local x, z = w[1], w[2]
		-- (frame on the inside face of the outer wall, LookVector pointing back into the house)
		local inward = Vector3.new(-math.sign(x) * (math.abs(x) >= IN - 0.1 and 1 or 0), 0, -math.sign(z) * (math.abs(z) >= IN - 0.1 and 1 or 0))
		local at = L(x, 10.5, z).Position -- (high up: a wardrobe may stand under it)
		moonWindow(CFrame.lookAt(at, at + F:VectorToWorldSpace(inward)), 6, 3.5)
	end
	task.wait()

	-- the rooms
	for _, r in ipairs(ROOMS) do
		roomWalls(r)
		roomFloor(r)
		local fill = CONTENTS[r.id]
		if fill then
			fill(r)
		end
		ruinRoom(r)
		task.wait()
	end

	-- the corridors: plank floors already; lanterns down them, the odd fallen door, broken boards,
	-- a hiding place in some of the dead ends and wander points along them
	for ci, c in ipairs(CORRIDORS) do
		local x1, x2, z1, z2, name = c[1], c[2], c[3], c[4], c[5]
		local alongX = (x2 - x1) > (z2 - z1)
		local mid = alongX and (z1 + z2) / 2 or (x1 + x2) / 2
		local len = alongX and (x2 - x1) or (z2 - z1)
		local start = alongX and x1 or z1
		ruinRoom({ x1 = x1, x2 = x2, z1 = z1, z2 = z2, corridor = true })
		-- a runner down the middle
		deco(P, "Runner", alongX and Vector3.new(len - 2, 0.06, 3) or Vector3.new(3, 0.06, len - 2), L(alongX and 0 or mid, 0.05, alongX and mid or 0), Color3.fromRGB(64, 30, 26):Lerp(GRIME, 0.5), Enum.Material.Fabric)
		for t = 12, len - 12, 26 do
			local x, z = alongX and start + t or mid, alongX and mid or start + t
			if not (math.abs(x) < 42 and math.abs(z) < 42 and (math.abs(x) > 30 and math.abs(z) > 30)) then -- (not right at a crossing)
				chochin(P, x, z, chance(LIT_LAMP_CHANCE * 0.8))
			end
		end
		for t = 14, len - 14, 24 do
			local x, z = alongX and start + t or mid, alongX and mid or start + t
			node(x, z, name)
		end
		for _ = 1, 2 do
			local t = R(10, len - 10)
			if chance(0.5 * DECAY) then
				brokenBoards(P, alongX and start + t or mid + R(-2, 2), alongX and mid + R(-2, 2) or start + t)
			end
		end
		if chance(0.5 * DECAY) then
			local t = R(20, len - 20)
			fallenPanel(P, L(alongX and start + t or mid, 0, alongX and mid or start + t))
		end
		-- the dead ends: one gets a hiding place, one a paper spot (they're dark and far from help)
		for e, endT in ipairs({ 3.5, len - 3.5 }) do
			local x, z = alongX and start + endT or mid, alongX and mid or start + endT
			if (ci + e) % 2 == 0 then
				-- a wardrobe against the end wall (off to one side), facing back up the corridor
				local dir = e == 1 and 1 or -1
				local ft = (e == 1 and 0 or len) + dir * (HIDE_KINDS.Wardrobe.d + 0.05)
				local side = R(-2.2, 2.2)
				local fx, fz = alongX and start + ft or mid + side, alongX and mid + side or start + ft
				local look = F:VectorToWorldSpace(alongX and Vector3.new(dir, 0, 0) or Vector3.new(0, 0, dir))
				local pos = L(fx, 0, fz).Position
				hide(folders.Hides, CFrame.lookAt(pos, pos + look), "Wardrobe")
			else
				paperSpot(L(x, 0.1, z) * CFrame.Angles(0, R(0, 6.28), 0), name, 2)
				candleGroup(P, L(x + R(-1.5, 1.5), 0, z + R(-1.5, 1.5)), 3, chance(0.5))
			end
		end
		task.wait()
	end

	-- THE SEAL: the way out, a heavy double door bound shut with rope and five talismans
	local seal = Instance.new("Model")
	seal.Name = "MansionSeal"
	local sz = -(S - 2) + 0.6
	local function sl(x, y, z)
		return L(x, y, z)
	end
	for _, sx in ipairs({ -1, 1 }) do
		deco(seal, "SealPost", Vector3.new(1.8, EXIT_H + 2, 1.8), sl(sx * (EXIT_W / 2 + 0.9), (EXIT_H + 2) / 2, sz + 0.4), Color3.fromRGB(26, 16, 14), Enum.Material.Wood, true)
	end
	deco(seal, "SealLintel", Vector3.new(EXIT_W + 6, 1.6, 2.2), sl(0, EXIT_H + 1.4, sz + 0.4), Color3.fromRGB(26, 16, 14), Enum.Material.Wood, true)
	deco(seal, "SealTorii", Vector3.new(EXIT_W + 9, 0.9, 1.4), sl(0, EXIT_H + 2.7, sz + 0.4) * CFrame.Angles(0, 0, 0), RED_LACQUER, Enum.Material.Wood, true)
	for i, sx in ipairs({ -1, 1 }) do
		local d = solid(seal, i == 1 and "DoorL" or "DoorR", Vector3.new(EXIT_W / 2, EXIT_H, 0.8), sl(sx * EXIT_W / 4, EXIT_H / 2, sz), Color3.fromRGB(44, 28, 22), Enum.Material.WoodPlanks)
		d:SetAttribute("Side", sx)
		for k = 1, 3 do
			deco(seal, "Band", Vector3.new(EXIT_W / 2, 0.35, 0.9), d.CFrame * CFrame.new(0, -EXIT_H / 2 + k * 3, 0), Color3.fromRGB(24, 22, 20), Enum.Material.Metal).Name = "Band" .. i
		end
	end
	local rope = cyl(seal, "Rope", EXIT_W + 4, 0.55, sl(0, EXIT_H - 2.5, sz + 0.9), Color3.fromRGB(170, 146, 92), Enum.Material.Fabric)
	for k = -3, 3 do
		deco(seal, "SealShide", Vector3.new(0.6, 2, 0.03), rope.CFrame * CFrame.new(k * 2.2, -1.4, -0.3), Color3.fromRGB(214, 210, 196), Enum.Material.SmoothPlastic)
	end
	-- the five talismans across the seam, one for each paper
	for k = 1, MansionBuilder.PAPERS do
		local o = ofuda(seal, sl(R(-0.3, 0.3), 1.6 + k * 1.75, sz + 0.45) * CFrame.Angles(0, math.pi, R(-0.3, 0.3)), 1.3)
		o.Name = "Ofuda" .. k
		local glow = Instance.new("PointLight")
		glow.Color = Color3.fromRGB(255, 60, 40)
		glow.Brightness = 0.35
		glow.Range = 5
		glow.Parent = o
	end
	-- a dim red glow on the seal so it reads as the way out
	local sealLight = deco(seal, "SealGlow", Vector3.new(1, 1, 1), sl(0, EXIT_H - 1, sz + 5), Color3.new(), Enum.Material.SmoothPlastic)
	sealLight.Transparency = 1
	local sg = Instance.new("PointLight")
	sg.Color = Color3.fromRGB(200, 40, 30)
	sg.Brightness = 0.7
	sg.Range = 18
	sg.Parent = sealLight
	seal.Parent = m

	-- pick where the papers go: one per room/corridor at most, well spread out, some risky ones
	local spots = {}
	for _, s in ipairs(paperSpots) do
		table.insert(spots, s)
	end
	for i = #spots, 2, -1 do
		local j = rng:NextInteger(1, i)
		spots[i], spots[j] = spots[j], spots[i]
	end
	table.sort(spots, function(a, b)
		return a.danger > b.danger -- (the dangerous ones first, so at least a couple make it in)
	end)
	local chosen, usedArea = {}, {}
	local function take(minDanger, maxCount, minGap)
		for _, s in ipairs(spots) do
			if #chosen >= maxCount then
				return
			end
			if s.danger >= minDanger and not usedArea[s.area] and s.area ~= "Entrance" then
				local far = true
				for _, c in ipairs(chosen) do
					if (c.cf.Position - s.cf.Position).Magnitude < minGap then
						far = false
					end
				end
				if far then
					usedArea[s.area] = true
					table.insert(chosen, s)
				end
			end
		end
	end
	take(3, 2, 50) -- up to two of the worst places
	take(2, 4, 50)
	take(1, MansionBuilder.PAPERS, 45)
	take(1, MansionBuilder.PAPERS, 25)
	take(1, MansionBuilder.PAPERS, 0)
	for i, s in ipairs(chosen) do
		local pm = Instance.new("Model")
		pm.Name = "Paper_" .. i
		local sheet = part(pm, "Sheet", Vector3.new(1.3, 0.04, 1.8), s.cf * CFrame.new(0, 0.03, 0) * CFrame.Angles(0, R(-0.6, 0.6), R(-0.03, 0.03)), Color3.fromRGB(206, 190, 150), Enum.Material.SmoothPlastic, false)
		sheet.CanQuery = true
		writing(sheet, Enum.NormalId.Top, 3, Color3.fromRGB(28, 20, 16), true)
		-- the second, folded-back page and a faint glimmer so it can be found in the dark
		part(pm, "Fold", Vector3.new(1.2, 0.03, 0.8), sheet.CFrame * CFrame.new(0.1, 0.06, -0.4) * CFrame.Angles(0.25, 0.15, 0), Color3.fromRGB(190, 174, 136), Enum.Material.SmoothPlastic, false)
		local glow = Instance.new("PointLight")
		glow.Color = Color3.fromRGB(255, 214, 160)
		glow.Brightness = 0.45
		glow.Range = 5
		glow.Parent = sheet
		pm.PrimaryPart = sheet
		pm:SetAttribute("PaperId", i)
		pm:SetAttribute("Area", s.area)
		CollectionService:AddTag(pm, "MansionPaper")
		pm.Parent = folders.Papers
	end
	if #chosen < MansionBuilder.PAPERS then
		warn(("[Mansion] only %d paper spots were free (need %d)"):format(#chosen, MansionBuilder.PAPERS))
	end

	m:SetAttribute("PapersNeeded", #chosen)
	m:SetAttribute("PapersFound", 0)
	m:SetAttribute("SealBroken", false)
	m:SetAttribute("Ceiling", CH)

	return {
		half = S,
		-- where people are put down: just inside the way in, looking into the house
		safe = CFrame.lookAt(L(0, 4, S - 14).Position, L(0, 4, -S).Position),
		-- the room after the mansion sits on its way out (room 202 is a normal 90-stud room)
		nextC = L(0, 0, -(S + 45)).Position,
		-- the way in gets bricked up once the maze behind it is gone
		seal = { size = Vector3.new(entryW, 12, 2), cf = L(0, 6, S - 1) },
		-- the exit marker points here once the seal is broken
		exitPos = L(0, 0, -(S - 3)).Position,
	}
end

return MansionBuilder
