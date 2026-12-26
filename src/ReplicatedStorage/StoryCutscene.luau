--[[
	StoryCutscene: the opening. Who you work for, and what happened to the last crew.
	------------------------------------------------------------
	ModuleScript in ReplicatedStorage, client only. StagingClient calls play() when a lobby's team has arrived in the game, before
	the headquarters is shown. (The jump down the shaft afterwards is another cutscene: IntroCutscene.)

	- It plays on each player's own screen, from sets built on that screen only, far from the map: skipping
	  yours never cuts anyone else's. Whoever is done walks about the headquarters and gets ready meanwhile.
	- SKIP: the button, SPACE, or B on a controller.
	- play(stop) returns when it is over or skipped, or as soon as stop() is true (the team left without you).

	The words are the `lines` in SHOTS below. Names come from StoryConfig.
]]

local ContentProvider = game:GetService("ContentProvider")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local UserInputService = game:GetService("UserInputService")

local HorrorUI = require(script.Parent:WaitForChild("HorrorUI"))
local Story = require(script.Parent:WaitForChild("StoryConfig"))
local C, F = HorrorUI.Colors, HorrorUI.Fonts
local make, tween, label = HorrorUI.make, HorrorUI.tween, HorrorUI.label

--// CONFIG ------------------------------------------------------
local ENABLED = true -- false: straight into the headquarters
local ORIGIN = CFrame.new(3000, 2600, 3000) -- where the sets stand (nothing else is up there)
local LOAD_MAX = 4 -- seconds of black at most while the sets' textures load
local TYPE_SPEED = 34 -- letters a second
local BARS = 0.105 -- the black bars, as a share of the screen's height
local DARK = Color3.fromRGB(9, 8, 9) -- how dark the unlit parts of the sets are

local SOUNDS = { -- (Pro Sound Effects) { id, volume, speed }
	drone = { 9112840575, 0.5 },
	key = { 9120300060, 0.22 },
	gavel = { 9125573849, 1.4, 0.85 },
	paper = { 9117233449, 0.9 },
	stamp = { 9114773735, 1.6, 0.8 },
	out = { 9125742111, 0.8, 1.3 }, -- (cold air, as the candles go out)
	breath = { 9112863181, 0.9, 0.9 },
	boom = { 9113551995, 1.1 },
}

local function at(x, y, z)
	return ORIGIN * CFrame.new(x, y, z)
end
local function look(x, y, z, tx, ty, tz)
	return CFrame.lookAt(at(x, y, z).Position, at(tx, ty, tz).Position)
end

-- time: seconds. from / to: where the camera starts and ends. lines: { second it starts, text }.
-- sounds: { second, name }. cues: { second, function name in the sets, what it's told }
-- title: { big, small, seconds it stays }. air: how light the unlit parts are (DARK if not given). hold: seconds of black after it
-- (where the sets stand: the auction x 0, the catacombs x 200, the desk x 400, the caves x 800, Paris x -1500)
local SHOTS = {
	{ -- the auction room: along the table to an empty stand
		time = 9, fov = 38, from = look(-9, 5.4, -8, -5.5, 3.5, 0), to = look(4.4, 5, -7.2, 6.4, 3.6, 0),
		title = { Story.COMPANY, Story.TRADE, 5.2 },
		lines = { { 2.6, "We sell what nobody else can find." }, { 6, "To people who never ask where it came from." } },
		sounds = { { 0.3, "gavel" } },
	},
	{ -- Paris: the Eiffel Tower over the way in, and up to the door
		time = 7, fov = 46, from = look(-1500, 5, 40, -1493, 15, -14), to = look(-1500, 5, 4, -1500, 5.5, -14), air = Color3.fromRGB(30, 34, 46),
		title = { "PARIS", "THE CATACOMBS   -   20 METRES BELOW THE STREET", 5 },
		lines = { { 2.4, "It comes from under Paris." } },
	},
	{ -- the real doorway of the ossuary
		time = 6, fov = 56, from = look(200, 6, 34, 200, 8.6, 0), to = look(200, 5.8, 17, 200, 8, 0),
		lines = { { 0.6, "Six million dead." }, { 3, "And everything they were buried with." } },
	},
	{ -- the tombs
		time = 5.6, fov = 62, from = look(203, 6, -6, 197, 6, -40), to = look(198.5, 5.6, -30, 201, 5.4, -66),
		lines = { { 0.7, "Crews go down. We pay for what comes back up." } },
	},
	{ -- the caves
		time = 5.6, fov = 64, from = look(802, 5, 20, 802.5, 4.6, -10), to = look(802.4, 5, -12, 800, 4.4, -46),
		lines = { { 0.7, "The deeper they go, the more we pay." } },
	},
	{ -- what crew 13 left behind
		time = 6.6, fov = 44, from = look(196.4, 1.8, -49, 200.5, 0.8, -58), to = look(198, 1.3, -51, 200.6, 0.9, -59),
		lines = { { 0.7, "Crew 13 stopped answering nine days ago." }, { 3.9, "Their equipment is still down there." } },
	},
	{ -- you never see it: the candles go out one pair at a time, towards you, and then the lamp
		time = 8.4, fov = 50, from = look(200, 4.6, -42, 200, 5, -90), to = look(200, 4.4, -45, 200, 4.6, -90), hold = 1.6,
		cues = { { 1.4, "out", 6 }, { 2.7, "out", 5 }, { 3.9, "out", 4 }, { 5, "out", 3 }, { 6.6, "lampOut" } },
		sounds = { { 0.4, "breath" }, { 1.3, "out" }, { 6.6, "boom" } },
	},
	{ -- the contract
		time = 8.8, fov = 40, from = look(400, 9.4, 1.2, 400, 3, 0.1), to = look(400.2, 7.5, 0.9, 400.1, 3, 0.1),
		lines = { { 0.7, "You are crew 14." }, { 2.9, "Meet the quota." }, { 5.6, "Don't ask about crew 13." } },
		sounds = { { 0.1, "paper" }, { 4.8, "stamp" } }, cues = { { 4.8, "approve" } },
	},
}
--// END CONFIG --------------------------------------------------

local StoryCutscene = {}

--// THE SETS --------------------------------------------------------
local function part(parent, size, cf, color, material, variant)
	return make("Part", {
		Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false,
		Size = size, CFrame = cf, Color = color, Material = material or Enum.Material.SmoothPlastic, MaterialVariant = variant or "",
	}, parent)
end

local function lamp(parent, cf, range, brightness, color, angle, shadows)
	local holder = part(parent, Vector3.one * 0.1, cf, Color3.new())
	holder.Transparency = 1
	return make(angle and "SpotLight" or "PointLight", angle and {
		Range = range, Brightness = brightness, Color = color, Angle = angle, Face = Enum.NormalId.Bottom, Shadows = shadows or false,
	} or { Range = range, Brightness = brightness, Color = color, Shadows = shadows or false }, holder)
end

-- a sheet of card or paper with writing on its `face`
local function sheet(parent, size, cf, color, face, pps)
	local p = part(parent, size, cf, color)
	return make("SurfaceGui", { Face = face, SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud, PixelsPerStud = pps, LightInfluence = 1 }, p)
end

local function prop(parent, folder, name, cf, scale)
	local src = folder and folder:FindFirstChild(name)
	if not src then
		return nil
	end
	local m = src:Clone()
	for _, d in ipairs(m:GetDescendants()) do
		if d:IsA("BasePart") then
			d.Anchored, d.CanCollide, d.CanQuery, d.CanTouch = true, false, false, false
		elseif d:IsA("LuaSourceContainer") or d:IsA("Sound") then
			d:Destroy()
		end
	end
	if scale then
		m:ScaleTo(m:GetScale() * scale)
	end
	m:PivotTo(cf)
	m.Parent = parent
	return m
end

-- standing on the floor at `cf`, `height` studs tall
local function stand(parent, folder, name, cf, height)
	local m = prop(parent, folder, name, cf)
	if m then
		local _, size = m:GetBoundingBox()
		m:ScaleTo(m:GetScale() * height / size.Y)
		local box
		box, size = m:GetBoundingBox()
		m:PivotTo(m:GetPivot() + Vector3.new(0, cf.Y - (box.Y - size.Y / 2), 0))
	end
	return m
end

-- one of the tombs' wall bays, the way CatacombKit.place does it (cf: its foot, the relief facing +Z)
local function bay(parent, folder, name, cf)
	local src = folder and folder:FindFirstChild(name)
	if src then
		local p = src:Clone()
		p.CFrame = cf * p.PivotOffset:Inverse()
		p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch = true, false, false, false
		p.Parent = parent
	end
end

-- a burning candle: returns its light and its flame
local function candle(parent, folder, cf, height)
	stand(parent, folder, "CandleTall", cf, height)
	local l = lamp(parent, cf * CFrame.new(0, height + 0.5, 1), 20, 1.5, Color3.fromRGB(255, 170, 96))
	local fire = make("ParticleEmitter", {
		Texture = "rbxassetid://108423111233130", FlipbookLayout = Enum.ParticleFlipbookLayout.Grid4x4, FlipbookMode = Enum.ParticleFlipbookMode.Loop, -- (the tombs' own flame)
		FlipbookFramerate = NumberRange.new(13, 18), FlipbookStartRandom = true, Orientation = Enum.ParticleOrientation.FacingCameraWorldUp, Lifetime = NumberRange.new(0.6, 0.8),
		Rate = 6, Speed = NumberRange.new(0), LockedToPart = true, Size = NumberSequence.new(0.8, 0.9), LightEmission = 1, LightInfluence = 0,
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.25, 0.3), NumberSequenceKeypoint.new(0.7, 0.3), NumberSequenceKeypoint.new(1, 1) }),
	}, part(parent, Vector3.one * 0.05, cf * CFrame.new(0, height + 0.3, 0), Color3.new()))
	fire.Parent.Transparency = 1
	return l, fire
end

local WOOD, WARM = Color3.fromRGB(58, 34, 22), Color3.fromRGB(255, 206, 146)
local INK = Color3.fromRGB(34, 28, 24)
local PAPER = Color3.fromRGB(186, 174, 148)

local function buildSets(folder)
	local kit = ReplicatedStorage:FindFirstChild("StationKit")
	local tombs = ReplicatedStorage:FindFirstChild("StoryKit") -- (the game's own tomb and cave meshes: StoryKit script)
	local cues = {}
	local flickers = {}

	--// the auction room
	part(folder, Vector3.new(44, 1, 30), at(0, -0.5, 0), Color3.fromRGB(38, 24, 18), Enum.Material.WoodPlanks)
	for i = -11, 11 do -- (a heavy curtain, in folds)
		part(folder, Vector3.new(2.1, 18, 1.2), at(i * 1.9, 9, 5.4 + (i % 2) * 0.5), Color3.fromRGB(58, 8, 12), Enum.Material.Fabric)
	end
	part(folder, Vector3.new(20, 0.4, 4), at(0.6, 2.8, 0), WOOD, Enum.Material.Wood)
	part(folder, Vector3.new(19.4, 2.6, 3.2), at(0.6, 1.3, 0.2), Color3.fromRGB(34, 6, 9), Enum.Material.Fabric)
	local lots = {
		{ "LootNecklace", "LOT 217", 1.1 }, { "LootRaptorSkull", "LOT 218", 1.5 }, { "PropRelic", "LOT 219", 1.2 }, { "LootGemPendant", "LOT 220", 1.2 }, { nil, "LOT 0" },
	}
	for i, lot in ipairs(lots) do
		local x = -5.6 + (i - 1) * 3
		part(folder, Vector3.new(2.3, 0.3, 2.3), at(x, 3.15, 0.3), Color3.fromRGB(24, 6, 8), Enum.Material.Fabric)
		if lot[1] then
			prop(folder, kit, lot[1], at(x, 3.32, 0.4) * CFrame.Angles(0, math.rad(20 - i * 6), 0), lot[3])
		end
		local card = sheet(folder, Vector3.new(1.5, 0.6, 0.04), at(x, 3.32, -1.4) * CFrame.Angles(math.rad(14), 0, 0), PAPER, Enum.NormalId.Front, 120)
		label(card, lot[2], F.title, 52, lot[1] and INK or C.blood, { Size = UDim2.fromScale(1, 1), TextXAlignment = Enum.TextXAlignment.Center })
		lamp(folder, at(x, 9.5, -1.2), 14, lot[1] and 2.6 or 3.6, WARM, 34, true)
	end

	--// PARIS: the way into the catacombs, the city and the Eiffel Tower behind it
	local px = -1500
	local LIMESTONE, NIGHT, GOLD = Color3.fromRGB(150, 140, 120), Color3.fromRGB(34, 38, 56), Color3.fromRGB(205, 100, 36)
	part(folder, Vector3.new(500, 1, 700), at(px, -0.5, -280), Color3.fromRGB(46, 46, 52), Enum.Material.Cobblestone)
	for _, s in ipairs({ -1, 1 }) do -- (the pavilion: two piers, a lintel, a cornice)
		part(folder, Vector3.new(7, 11, 8), at(px + s * 6.5, 5.5, -18), LIMESTONE, Enum.Material.Limestone)
		part(folder, Vector3.new(30, 6.5, 1.4), at(px + s * 25, 3.2, -16), LIMESTONE, Enum.Material.Limestone)
		lamp(folder, at(px + s * 4.6, 9.6, -11.4), 18, 1.7, WARM)
		part(folder, Vector3.new(0.5, 0.9, 0.5), at(px + s * 4.6, 9.4, -13.4), GOLD, Enum.Material.Neon)
	end
	part(folder, Vector3.new(20, 3.6, 8), at(px, 12.6, -18), LIMESTONE, Enum.Material.Limestone)
	part(folder, Vector3.new(22, 0.8, 10), at(px, 14.7, -18), LIMESTONE, Enum.Material.Limestone)
	part(folder, Vector3.new(6, 11, 0.4), at(px, 5.5, -21.5), Color3.new(), Enum.Material.Neon) -- (black Neon: no light shows on it)
	for i = -2, 2 do -- (the gate, standing open on the dark)
		part(folder, Vector3.new(0.16, 9, 0.16), at(px - 3.1, 4.6, -15.4 + i * 0.9 + 3), Color3.fromRGB(14, 14, 16), Enum.Material.Metal)
		part(folder, Vector3.new(0.16, 9, 0.16), at(px + 3.1, 4.6, -15.4 + i * 0.9 + 3), Color3.fromRGB(14, 14, 16), Enum.Material.Metal)
	end
	local CENTRED = { Size = UDim2.fromScale(1, 1), TextXAlignment = Enum.TextXAlignment.Center }
	local sign = sheet(folder, Vector3.new(12, 1.8, 0.1), at(px, 12.6, -13.9) * CFrame.Angles(0, math.pi, 0), Color3.fromRGB(24, 44, 34), Enum.NormalId.Front, 50)
	label(sign, "ENTRÉE DES CATACOMBES", F.title, 58, Color3.fromRGB(226, 214, 184), CENTRED)
	local street = sheet(folder, Vector3.new(4.2, 1.5, 0.08), at(px + 6.6, 7.4, -13.9) * CFrame.Angles(0, math.pi, 0), Color3.fromRGB(18, 38, 92), Enum.NormalId.Front, 60)
	label(street, "14e Arr.\nPLACE\nDENFERT-ROCHEREAU", F.title, 23, Color3.fromRGB(232, 232, 226), CENTRED)
	local rng = Random.new(14)
	for i = -6, 6 do -- (the rooftops; a gap where the tower stands)
		if i == 1 then
			continue
		end
		local w, h = rng:NextInteger(26, 34), rng:NextInteger(26, 38)
		local x, z = px + i * 32 + (i > 0 and 26 or i < 0 and -10 or -6), -rng:NextInteger(110, 150)
		part(folder, Vector3.new(w, h, 20), at(x, h / 2, z), NIGHT, Enum.Material.Neon)
		part(folder, Vector3.new(w - 4, 6, 14), at(x, h + 3, z), Color3.fromRGB(42, 47, 68), Enum.Material.Neon)
		for _ = 1, 7 do
			local wx, wy = rng:NextInteger(-w // 2 + 3, w // 2 - 3), rng:NextInteger(3, h // 6) * 6 - 2
			part(folder, Vector3.new(1.3, 2.6, 0.2), at(x + wx, wy, z + 10.05), GOLD:Lerp(NIGHT, rng:NextNumber(0.2, 0.7)), Enum.Material.Neon)
		end
	end
	local tall, foot = 210, at(px + 165, -6, -430).Position
	local function beam(a, b, thick)
		part(folder, Vector3.new(thick, thick, (b - a).Magnitude), CFrame.lookAt((a + b) / 2, b), GOLD, Enum.Material.Neon)
	end
	local levels = { { 0, 0.2 }, { 0.19, 0.115 }, { 0.38, 0.062 }, { 0.62, 0.032 }, { 0.86, 0.012 }, { 1, 0.002 } } -- (height, half width: shares of its height)
	local legs = { { 1, 1 }, { 1, -1 }, { -1, -1 }, { -1, 1 } }
	for li = 1, #levels - 1 do
		local function corner(l, c)
			return foot + Vector3.new(c[1] * l[2], l[1], c[2] * l[2]) * tall
		end
		local thick = math.max(0.7, 4.4 * (1 - li / #levels) ^ 1.3)
		for i, c in ipairs(legs) do
			local n, low, high = legs[i % 4 + 1], levels[li], levels[li + 1]
			beam(corner(low, c), corner(high, c), thick)
			beam(corner(high, c), corner(high, n), thick * 0.5)
			if li >= 2 then
				beam(corner(low, c), corner(high, n), thick * 0.3)
				beam(corner(low, n), corner(high, c), thick * 0.3)
			end
		end
	end

	--// THE CATACOMBS (they run along -Z): the doorway at z 0, the hall behind it
	local STONE = Color3.fromRGB(205, 197, 184)
	for z = 1, -3, -1 do
		part(folder, Vector3.new(44, 1, 41), at(200, -0.5, z * 41 - 20.5), STONE, Enum.Material.Cobblestone, "TombFlags")
		for _, s in ipairs({ -1, 1 }) do
			bay(folder, tombs, "CeilTile", at(200 + s * 20.5, z > 0 and 24 or 22, z * 41 - 20.5) * CFrame.fromMatrix(Vector3.new(0, 0, -20.5), Vector3.xAxis, Vector3.zAxis))
		end
	end
	bay(folder, tombs, "WallDoor", at(200, 0, 0))
	local BAYS = { "WallBones", "WallHeart", "WallBones", "WallCross", "WallHague", "WallBones", "WallHeart" }
	for i = -1, 5 do
		for _, s in ipairs({ -1, 1 }) do
			local half = i < 0 and 17 or 11
			bay(folder, tombs, BAYS[(i + 1 + (s > 0 and 3 or 0)) % #BAYS + 1], at(200 + s * half, 0, -10.25 - i * 20.5) * CFrame.Angles(0, -s * math.pi / 2, 0))
		end
	end
	part(folder, Vector3.new(44, 30, 1), at(200, 12, -124), Color3.new(), Enum.Material.Neon)
	part(folder, Vector3.new(60, 1, 170), at(200, 27, -40), Color3.new(), Enum.Material.Neon) -- (no sky through the roof)
	-- the words over the ossuary's real doorway
	part(folder, Vector3.new(17, 2.6, 0.8), at(200, 13.4, 2.6), STONE, Enum.Material.Limestone)
	local carved = sheet(folder, Vector3.new(16.4, 2, 0.1), at(200, 13.4, 3.06) * CFrame.Angles(0, math.pi, 0), Color3.fromRGB(150, 138, 116), Enum.NormalId.Front, 60)
	label(carved, "ARRÊTE !  C'EST ICI L'EMPIRE DE LA MORT", F.title, 58, Color3.fromRGB(20, 16, 14), CENTRED)
	for _, s in ipairs({ -1, 1 }) do -- (and its black and white pillars)
		local paint = sheet(folder, Vector3.new(2.4, 12.1, 0.7), at(200 + s * 7.3, 6.05, 2.6) * CFrame.Angles(0, math.pi, 0), Color3.fromRGB(22, 21, 22), Enum.NormalId.Front, 40)
		for k = 0, 2 do
			make("Frame", { AnchorPoint = Vector2.one / 2, Position = UDim2.fromScale(0.5, (k + 0.5) / 3), Size = UDim2.fromOffset(56, 56), Rotation = 45, BackgroundColor3 = Color3.fromRGB(196, 188, 170), BorderSizePixel = 0 }, paint)
		end
	end
	local candles = {} -- [pair] = { { light, flame }, ... }: 0 in front of the doorway, then down the hall
	for k, z in pairs({ [0] = 7, -14, -32, -62, -76, -90, -104 }) do
		candles[k] = {}
		for _, s in ipairs({ -1, 1 }) do
			local l, fire = candle(folder, tombs, at(200 + s * (k == 0 and 10.5 or 7.4), 0, z), 1.7 + (k + s) % 3 * 0.35)
			table.insert(candles[k], { l, fire })
			table.insert(flickers, l)
		end
	end
	stand(folder, tombs, "BoneBarrel", at(207, 0, -23), 8.4)
	stand(folder, tombs, "TombChest", at(193.4, 0, -42) * CFrame.Angles(0, math.pi / 2, 0), 4.6)
	stand(folder, tombs, "SepulchralLamp", at(200, 0, -84), 6.5)
	stand(folder, tombs, "BonePile", at(193, 0, -24), 1.6)
	stand(folder, tombs, "StoneCross", at(207.2, 0, -47) * CFrame.Angles(0, math.pi / 2, 0), 6.4)
	-- crew 13's things
	stand(folder, kit, "PropCrate", at(204.6, 0, -61) * CFrame.Angles(0, math.rad(156), 0), 3.1)
	local crate = sheet(folder, Vector3.new(2.3, 1.1, 0.03), at(204.6, 1.6, -61) * CFrame.Angles(0, math.rad(156), 0) * CFrame.new(0, 0, -1.92), PAPER, Enum.NormalId.Front, 90)
	label(crate, Story.PROPERTY, F.title, 32, INK, CENTRED)
	prop(folder, kit, "GearBackpack2", at(202.2, 0.7, -59.2) * CFrame.Angles(math.rad(-78), math.rad(35), 0))
	prop(folder, kit, "GearCamera", at(199.4, 0, -56.4) * CFrame.Angles(0, math.rad(140), 0))
	prop(folder, kit, "PropDocuments", at(200.9, 0, -55.6) * CFrame.Angles(0, math.rad(25), 0), 1.2)
	prop(folder, kit, "GearFlashlight1", at(198.6, 0.1, -58.4) * CFrame.Angles(0, math.rad(200), 0), 1.1)
	stand(folder, tombs, "Lantern", at(200.4, 0, -58), 1.7)
	local theirs = lamp(folder, at(200.4, 1.6, -57.2), 17, 2, Color3.fromRGB(255, 226, 176))
	table.insert(flickers, theirs)
	local function fade(l, seconds)
		table.remove(flickers, table.find(flickers, l) or #flickers + 1)
		tween(l, seconds, { Brightness = 0 })
	end
	function cues.out(pair)
		for _, c in ipairs(candles[pair]) do
			c[2].Enabled = false
			c[2]:Clear()
			fade(c[1], 0.45)
		end
	end
	function cues.lampOut()
		for k = 0, 2 do
			cues.out(k)
		end
		fade(theirs, 0.12)
	end

	--// THE CAVES: two of the game's own sections, end to end
	for i, name in ipairs({ "CaveStraightStation", "CaveStraightHollow" }) do
		local cave = prop(folder, tombs, name, at(800, 0, (1 - i) * 90))
		for _, d in ipairs(cave and cave:GetDescendants() or {}) do
			if d:IsA("BasePart") and d.Transparency == 1 then
				d:Destroy() -- (what's solid in the game: nobody walks here)
			end
		end
	end
	for _, l in ipairs({ { 806, 24 }, { 797, 2 }, { 805, -24 }, { 798, -62 } }) do
		local lantern = stand(folder, tombs, "Lantern", at(l[1], 0.35, l[2]), 1.8)
		for _, d in ipairs(lantern and lantern:GetDescendants() or {}) do
			if d:IsA("BasePart") then
				d.CastShadow = false
			end
		end
		table.insert(flickers, lamp(folder, at(l[1], 3, l[2]), 26, 1.5, Color3.fromRGB(255, 176, 104), nil, true))
	end

	--// the desk
	part(folder, Vector3.new(26, 0.6, 18), at(400, 2.7, 0), WOOD, Enum.Material.Wood)
	local paper = sheet(folder, Vector3.new(5.3, 0.02, 3.9), at(400, 3.02, 0) * CFrame.Angles(0, math.rad(-87), 0), PAPER, Enum.NormalId.Top, 130)
	local page = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 }, paper)
	local mid = Enum.TextXAlignment.Center
	label(page, Story.COMPANY, F.title, 58, INK, { Position = UDim2.fromScale(0, 0.05), Size = UDim2.fromScale(1, 0.1), TextXAlignment = mid })
	label(page, "RECOVERY CONTRACT", F.heading, 28, INK, { Position = UDim2.fromScale(0, 0.15), Size = UDim2.fromScale(1, 0.06), TextXAlignment = mid })
	make("Frame", { Position = UDim2.fromScale(0.1, 0.225), Size = UDim2.new(0.8, 0, 0, 2), BackgroundColor3 = INK, BorderSizePixel = 0 }, page)
	label(page, ("CREW          %d\nCLIENT       LOT 0\nTERM          UNTIL THE QUOTA IS MET\n\nEverything found below is the property of the firm.\nThe firm is not responsible for what finds you."):format(Story.CREW), F.body, 22, INK, {
		Position = UDim2.fromScale(0.1, 0.25), Size = UDim2.fromScale(0.8, 0.4), TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top,
	})
	label(page, "Signed for the crew:    already on file", F.body, 20, INK, { Position = UDim2.fromScale(0.1, 0.84), Size = UDim2.fromScale(0.8, 0.05) })
	local approved = label(page, "APPROVED", F.title, 74, C.blood, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.55, 0.62), Size = UDim2.fromOffset(300, 92), TextXAlignment = mid, Rotation = -9, Visible = false })
	HorrorUI.stroke(approved, C.blood, 5)
	function cues.approve()
		approved.Visible = true
	end
	prop(folder, kit, "LootPocketWatch", at(403.3, 3, -1.2) * CFrame.Angles(0, math.rad(30), 0))
	prop(folder, kit, "GearFlashlight1", at(403.4, 3, 1.6) * CFrame.Angles(0, math.rad(70), 0))
	prop(folder, kit, "LootSignetRing", at(396.9, 3, 1.5))
	lamp(folder, at(399.4, 12, -0.6), 20, 1.8, WARM, 74, true)

	return cues, flickers
end

--// PLAYING IT ------------------------------------------------------
local function getControls()
	local ok, controls = pcall(function()
		local ps = Players.LocalPlayer:FindFirstChildOfClass("PlayerScripts")
		local module = ps and ps:FindFirstChild("PlayerModule")
		return module and require(module):GetControls()
	end)
	return ok and controls or nil
end

function StoryCutscene.play(stop)
	if not ENABLED then
		return
	end
	local player = Players.LocalPlayer
	local cam = workspace.CurrentCamera
	local gui = make("ScreenGui", { Name = "SpinetinglerStory", IgnoreGuiInset = true, ResetOnSpawn = false, DisplayOrder = 90, ZIndexBehavior = Enum.ZIndexBehavior.Sibling }, player:WaitForChild("PlayerGui"))
	local black = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(), BorderSizePixel = 0, ZIndex = 20 }, gui)
	local folder = make("Folder", { Name = "StorySets" }, workspace)
	local sounds = make("Folder", { Name = "StorySounds" }, SoundService)
	local conns = {}
	local skipped = false
	local shotNow -- { shot, startedAt }
	local flickers = {}

	local function over()
		return skipped or gui.Parent == nil or (stop ~= nil and stop())
	end
	local function sound(name, looped)
		local def = SOUNDS[name]
		local s = make("Sound", { SoundId = "rbxassetid://" .. def[1], Volume = def[2], PlaybackSpeed = def[3] or 1, Looped = looped or false }, sounds)
		s:Play()
		if not looped then
			s.Ended:Once(function()
				s:Destroy()
			end)
		end
		return s
	end

	-- the light (StagingClient's air is already up: only ever put back while it still is)
	local wasAmbient, wasOutdoor, wasFov, wasView = Lighting.Ambient, Lighting.OutdoorAmbient, cam.FieldOfView, cam.CFrame
	local controls = getControls()

	local function run()
		if controls then
			controls:Disable()
		end
		Lighting.Ambient, Lighting.OutdoorAmbient = DARK, DARK
		cam.CameraType = Enum.CameraType.Scriptable
		RunService:BindToRenderStep("StoryCutscene", Enum.RenderPriority.Last.Value, function()
			UserInputService.MouseBehavior = Enum.MouseBehavior.Default -- (for the SKIP button)
			UserInputService.MouseIconEnabled = true
			local t = os.clock()
			for i, l in ipairs(flickers) do
				l.Brightness = 1.5 + math.noise(t * 3, i * 9.1) * 0.6 -- (candles, not a strobe)
			end
			if shotNow then
				local shot, k = shotNow[1], math.clamp((t - shotNow[2]) / shotNow[1].time, 0, 1)
				k = k * k * (3 - 2 * k) * 0.6 + k * 0.4 -- (hardly any easing: it never quite stops)
				local sway = CFrame.Angles(math.noise(t * 0.35, 3) * 0.012, math.noise(t * 0.3, 8) * 0.014, math.noise(t * 0.25, 5) * 0.008)
				cam.CameraType = Enum.CameraType.Scriptable
				cam.CFrame = shot.from:Lerp(shot.to, k) * sway
				cam.FieldOfView = shot.fov
			end
		end)

		-- skipping
		local pref = UserInputService.PreferredInput
		local skip = make("TextButton", {
			AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -30, 1, -26), Size = UDim2.fromOffset(170, 44),
			BackgroundColor3 = C.black, BackgroundTransparency = 0.35, AutoButtonColor = false, Modal = true, FontFace = F.button, TextSize = 20, TextColor3 = C.text,
			Text = pref == Enum.PreferredInput.Gamepad and "SKIP  [B]" or pref == Enum.PreferredInput.Touch and "SKIP" or "SKIP  [SPACE]", ZIndex = 30,
		}, gui)
		HorrorUI.stroke(skip, C.blood, 1)
		HorrorUI.autoScale(skip, 1080, 0.85, 1.4)
		skip.Activated:Connect(function()
			skipped = true
		end)
		table.insert(conns, UserInputService.InputBegan:Connect(function(input)
			if input.KeyCode == Enum.KeyCode.Space or input.KeyCode == Enum.KeyCode.ButtonB then
				skipped = true
			end
		end))

		-- the picture: black bars, film grain, the words
		for _, y in ipairs({ 0, 1 }) do
			make("Frame", { AnchorPoint = Vector2.new(0, y), Position = UDim2.fromScale(0, y), Size = UDim2.fromScale(1, BARS), BackgroundColor3 = Color3.new(), BorderSizePixel = 0, ZIndex = 21 }, gui)
		end
		local film = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 5 }, gui)
		HorrorUI.texture(film, "grain", 0.88)
		local shade = make("Frame", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1 - BARS), Size = UDim2.fromScale(1, 0.17), BackgroundColor3 = Color3.new(), BorderSizePixel = 0, ZIndex = 6 }, gui) -- (so the words read over anything)
		make("UIGradient", { Rotation = 90, Transparency = NumberSequence.new(1, 0.12) }, shade)
		local words = label(gui, "", F.body, 30, C.text, { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.fromScale(0.5, 1 - BARS - 0.045), Size = UDim2.fromOffset(1100, 44), TextXAlignment = Enum.TextXAlignment.Center, TextStrokeTransparency = 0.4, ZIndex = 25 })
		HorrorUI.autoScale(words, 1080, 0.5, 1.5)
		local card = make("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.27), Size = UDim2.fromOffset(1000, 130), BackgroundTransparency = 1, ZIndex = 25 }, gui)
		HorrorUI.autoScale(card, 1080, 0.45, 1.5)
		local name = label(card, Story.COMPANY, F.title, 92, C.text, { Size = UDim2.new(1, 0, 0, 98), TextXAlignment = Enum.TextXAlignment.Center, TextTransparency = 1, ZIndex = 25 })
		local trade = label(card, Story.TRADE, F.techBold, 17, C.muted, { Position = UDim2.fromOffset(0, 104), Size = UDim2.new(1, 0, 0, 20), TextXAlignment = Enum.TextXAlignment.Center, TextTransparency = 1, ZIndex = 25 })
		local function title(on)
			if on then
				name.Text, trade.Text = on[1], on[2]
			end
			tween(name, on and 0.9 or 0.5, { TextTransparency = on and 0 or 1 })
			tween(trade, on and 1.4 or 0.5, { TextTransparency = on and 0 or 1 })
		end

		local cues
		cues, flickers = buildSets(folder)
		local drone = sound("drone", true)
		drone.Volume = 0
		tween(drone, 3, { Volume = SOUNDS.drone[2] })

		-- the textures, behind the black (the camera is already there, so what's drawn first is what's needed first)
		shotNow = { SHOTS[1], math.huge }
		local loaded, t0 = false, os.clock()
		task.spawn(function()
			pcall(ContentProvider.PreloadAsync, ContentProvider, { folder })
			loaded = true
		end)
		while not over() and os.clock() - t0 < LOAD_MAX and not (loaded and os.clock() - t0 > 1) do
			task.wait()
		end

		for _, shot in ipairs(SHOTS) do
			if over() then
				break
			end
			words.Text = ""
			local began = os.clock()
			shotNow = { shot, began }
			Lighting.Ambient, Lighting.OutdoorAmbient = shot.air or DARK, shot.air or DARK
			tween(black, 0.7, { BackgroundTransparency = 1 })
			if shot.title then
				title(shot.title)
				task.delay(shot.title[3], title, false)
			end
			local todo = {} -- everything this shot does, by the second
			for _, l in ipairs(shot.lines or {}) do
				table.insert(todo, { l[1], function()
					words.Text, words.MaxVisibleGraphemes = l[2], 0
					local from, last = os.clock(), 0
					task.spawn(function()
						while words.Parent and words.Text == l[2] and last < #l[2] do
							local n = math.min(#l[2], math.floor((os.clock() - from) * TYPE_SPEED))
							if n > last and n // 3 > last // 3 then
								sound("key").PlaybackSpeed = 0.9 + math.random() * 0.25
							end
							last = n
							words.MaxVisibleGraphemes = n
							task.wait()
						end
					end)
				end })
			end
			for _, s in ipairs(shot.sounds or {}) do
				table.insert(todo, { s[1], function()
					sound(s[2])
				end })
			end
			for _, c in ipairs(shot.cues or {}) do
				table.insert(todo, { c[1], function()
					cues[c[2]](c[3])
				end })
			end
			table.insert(todo, { shot.time - 0.45, function()
				tween(black, 0.42, { BackgroundTransparency = 0 })
			end })
			while not over() and os.clock() - began < shot.time do
				for k = #todo, 1, -1 do
					if os.clock() - began >= todo[k][1] then
						local go = table.remove(todo, k)[2]
						go()
					end
				end
				task.wait()
			end
			local dark = os.clock() + (shot.hold or 0)
			while os.clock() < dark and not over() do
				task.wait()
			end
		end
	end

	local ok, err = pcall(run)
	if not ok then
		warn("[Story] the cutscene broke, going on without it: " .. tostring(err))
	end

	-- everything back as it was, under the black
	black.BackgroundTransparency = 0
	RunService:UnbindFromRenderStep("StoryCutscene")
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	if Lighting:GetAttribute("StagingAir") then
		Lighting.Ambient, Lighting.OutdoorAmbient = wasAmbient, wasOutdoor
	end
	cam.FieldOfView, cam.CFrame = wasFov, wasView -- (the last shot looks down: you'd be left staring at the floor)
	if controls and player:GetAttribute("InStaging") then
		controls:Enable()
	end
	for _, s in ipairs(sounds:GetChildren()) do
		tween(s, 0.6, { Volume = 0 })
	end
	task.delay(0.7, sounds.Destroy, sounds)
	folder:Destroy()
	gui:Destroy() -- (StagingClient's own black is still up underneath)
end

StoryCutscene.build, StoryCutscene.SHOTS = buildSets, SHOTS -- (for looking at a shot in Studio without playing)

return StoryCutscene
