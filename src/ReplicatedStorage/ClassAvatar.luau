--[[
	SPINETINGLER - What each class looks like (shared, used by the SERVER)
	------------------------------------------------------------
	ModuleScript in ReplicatedStorage, in BOTH places (lobby and game): copy this file into both.
	Used by ClassService (game) and ClassLobbyServer (lobby). Only the server dresses characters, so
	every player sees the same body, and a player can never put on another class's look.

	A class body is a plain R15 Roblox body (no player avatar items: description() below) in the
	class's colours, with its gear built from parts and welded on (addGear). Every class has the same
	robotic right arm (ROBOT_ARM, the arm that holds the Salvaged Axe: gunmetal casing, black glove,
	cyan LEDs like the axe's), on top of the class's own gear. The gear is
	massless and has no collision, query or touch, so the body moves, collides, animates, crouches,
	slides and crawls exactly like any R15 character, and monsters treat it the same.

	Each LOOKS entry:
	  skinless     (optional) colours for torso / arms / legs: { torso, arms, legs }
	  scale        (optional) { width, depth, height } body scales (the Brawler is bigger)
	  gear         a list of pieces: { part, shape, size, pos, rot, color, material, extra }
	               part   the body part it is welded to (sizes and positions are for a normal
	                      body and grow with the part: the Brawler's gear fits the Brawler)
	               shape  "Block" | "Cylinder" (along X) | "Ball" | "Wedge" | "Sphere" (a Block with a
	                      stretchable sphere mesh)
	               pos    studs from the part's centre (R15 parts face -Z: -Z = front, +Z = back)
	               rot    degrees (X, Y, Z)
	               extra  optional: { light = "spot", neon = true, name = "..." }
]]

local Players = game:GetService("Players")

local ClassAvatar = {}

--// CONFIG ------------------------------------------------------
-- skin tones (picked from the player's UserId, so it's the same every run): sallow, worn, grim
local SKIN = {
	Color3.fromRGB(196, 170, 150),
	Color3.fromRGB(164, 128, 100),
	Color3.fromRGB(120, 86, 62),
	Color3.fromRGB(78, 56, 42),
}

local F, M = Enum.Material.Fabric, Enum.Material.Metal
local L, P, W = Enum.Material.Leather, Enum.Material.SmoothPlastic, Enum.Material.Wood
local V3, rgb = Vector3.new, Color3.fromRGB

ClassAvatar.LOOKS = {
	Medic = {
		colors = { torso = rgb(150, 150, 140), arms = rgb(150, 150, 140), legs = rgb(58, 70, 70) }, -- stained scrubs
		gear = {
			-- medic backpack with a red cross on a pale patch
			{ "UpperTorso", "Block", V3(1.5, 1.45, 0.62), V3(0, -0.05, 0.8), nil, rgb(72, 40, 36), F },
			{ "UpperTorso", "Block", V3(1.3, 0.3, 0.5), V3(0, 0.7, 0.78), nil, rgb(60, 34, 30), F },
			{ "UpperTorso", "Block", V3(0.7, 0.7, 0.04), V3(0, 0, 1.12), nil, rgb(176, 168, 152), F },
			{ "UpperTorso", "Block", V3(0.5, 0.14, 0.05), V3(0, 0, 1.14), nil, rgb(132, 22, 20), F },
			{ "UpperTorso", "Block", V3(0.14, 0.5, 0.05), V3(0, 0, 1.14), nil, rgb(132, 22, 20), F },
			-- straps over the shoulders
			{ "UpperTorso", "Block", V3(0.22, 1.72, 1.08), V3(-0.5, 0, 0.02), nil, rgb(46, 34, 30), F },
			{ "UpperTorso", "Block", V3(0.22, 1.72, 1.08), V3(0.5, 0, 0.02), nil, rgb(46, 34, 30), F },
			-- arm band with a cross
			{ "LeftUpperArm", "Cylinder", V3(0.32, 1.06, 1.06), V3(0, 0.1, 0), V3(0, 0, 90), rgb(176, 168, 152), F },
			{ "LeftUpperArm", "Block", V3(0.06, 0.26, 0.08), V3(-0.53, 0.1, 0), nil, rgb(132, 22, 20), F },
			{ "LeftUpperArm", "Block", V3(0.06, 0.08, 0.26), V3(-0.53, 0.1, 0), nil, rgb(132, 22, 20), F },
			-- surgical mask pulled up, and a scrub cap
			{ "Head", "Block", V3(0.98, 0.5, 0.12), V3(0, -0.22, -0.56), nil, rgb(120, 140, 140), F },
			{ "Head", "Sphere", V3(1.24, 0.62, 1.24), V3(0, 0.42, 0.02), nil, rgb(62, 78, 78), F },
			-- a pouch on the hip with a roll of bandage
			{ "LowerTorso", "Block", V3(0.5, 0.5, 0.4), V3(0.85, -0.1, -0.2), nil, rgb(60, 52, 44), F },
			{ "LowerTorso", "Cylinder", V3(0.3, 0.3, 0.3), V3(0.85, 0.25, -0.2), nil, rgb(168, 160, 144), F },
		},
	},
	Scout = {
		colors = { torso = rgb(70, 76, 56), arms = rgb(70, 76, 56), legs = rgb(92, 80, 62) }, -- waxed jacket, canvas trousers
		gear = {
			-- small pack with a bedroll on top
			{ "UpperTorso", "Block", V3(1.1, 1.0, 0.45), V3(0, -0.15, 0.72), nil, rgb(84, 72, 52), F },
			{ "UpperTorso", "Cylinder", V3(1.3, 0.38, 0.38), V3(0, 0.55, 0.72), nil, rgb(58, 62, 50), F },
			-- chest straps (crossed)
			{ "UpperTorso", "Block", V3(0.16, 2.0, 0.06), V3(0, 0, -0.53), V3(0, 0, 38), rgb(46, 36, 28), L },
			-- hood bunched at the back of the neck, and a scarf
			{ "UpperTorso", "Block", V3(1.3, 0.45, 0.6), V3(0, 0.78, 0.38), nil, rgb(62, 68, 50), F },
			{ "UpperTorso", "Block", V3(1.2, 0.3, 1.1), V3(0, 0.75, -0.05), nil, rgb(92, 46, 36), F },
			-- goggles pushed up on the forehead
			{ "Head", "Block", V3(1.2, 0.14, 1.2), V3(0, 0.3, 0), nil, rgb(36, 32, 28), L },
			{ "Head", "Cylinder", V3(0.12, 0.3, 0.3), V3(-0.22, 0.32, -0.6), V3(0, 90, 0), rgb(70, 72, 70), M },
			{ "Head", "Cylinder", V3(0.12, 0.3, 0.3), V3(0.22, 0.32, -0.6), V3(0, 90, 0), rgb(70, 72, 70), M },
			-- a canteen on the belt and a compass on a cord
			{ "LowerTorso", "Cylinder", V3(0.5, 0.5, 0.5), V3(-0.9, -0.05, 0.1), V3(0, 0, 90), rgb(60, 64, 56), M },
			{ "UpperTorso", "Cylinder", V3(0.06, 0.24, 0.24), V3(0.25, -0.25, -0.53), V3(0, 90, 0), rgb(120, 104, 70), M },
			-- light shin wraps
			{ "LeftLowerLeg", "Cylinder", V3(0.5, 1.02, 1.02), V3(0, -0.2, 0), V3(0, 0, 90), rgb(70, 64, 52), F },
			{ "RightLowerLeg", "Cylinder", V3(0.5, 1.02, 1.02), V3(0, -0.2, 0), V3(0, 0, 90), rgb(70, 64, 52), F },
		},
	},
	Brawler = {
		colors = { torso = rgb(96, 76, 58), arms = rgb(84, 68, 52), legs = rgb(46, 44, 42) }, -- padded canvas jacket, heavy trousers
		scale = { 1.14, 1.1, 1.03 }, -- bigger and heavier (width, depth, height)
		gear = {
			-- a battered chest plate and a padded collar
			{ "UpperTorso", "Block", V3(1.5, 1.15, 0.22), V3(0, 0.05, -0.56), nil, rgb(76, 76, 78), M },
			{ "UpperTorso", "Block", V3(1.4, 1.0, 0.18), V3(0, 0.05, 0.56), nil, rgb(66, 66, 68), M },
			{ "UpperTorso", "Block", V3(1.3, 0.34, 1.25), V3(0, 0.82, 0), nil, rgb(54, 42, 34), L },
			-- shoulder pads
			{ "LeftUpperArm", "Block", V3(1.12, 0.34, 1.12), V3(0, 0.52, 0), V3(0, 0, 10), rgb(48, 38, 32), L },
			{ "RightUpperArm", "Block", V3(1.12, 0.34, 1.12), V3(0, 0.52, 0), V3(0, 0, -10), rgb(48, 38, 32), L },
			-- forearm wraps and knee pads
			{ "LeftLowerArm", "Cylinder", V3(0.8, 1.08, 1.08), V3(0, -0.1, 0), V3(0, 0, 90), rgb(110, 100, 86), F },
			{ "LeftLowerLeg", "Block", V3(0.8, 0.6, 0.3), V3(0, 0.38, -0.5), nil, rgb(46, 46, 48), M },
			{ "RightLowerLeg", "Block", V3(0.8, 0.6, 0.3), V3(0, 0.38, -0.5), nil, rgb(46, 46, 48), M },
			-- a padded head guard
			{ "Head", "Block", V3(1.24, 0.34, 1.24), V3(0, 0.3, 0), nil, rgb(54, 42, 34), L },
			{ "Head", "Block", V3(1.0, 0.24, 1.18), V3(0, 0.56, 0.02), nil, rgb(48, 38, 32), L },
			-- a thick belt
			{ "LowerTorso", "Block", V3(2.06, 0.3, 1.08), V3(0, 0.05, 0), nil, rgb(32, 28, 26), L },
		},
	},
	Miner = {
		colors = { torso = rgb(70, 74, 80), arms = rgb(70, 74, 80), legs = rgb(80, 64, 48) }, -- work shirt, canvas trousers
		gear = {
			-- hard hat: dome, brim, headlamp
			{ "Head", "Sphere", V3(1.34, 0.82, 1.4), V3(0, 0.48, 0), nil, rgb(150, 120, 44), P },
			{ "Head", "Cylinder", V3(0.07, 1.6, 1.6), V3(0, 0.36, 0.05), V3(0, 0, 90), rgb(136, 108, 40), P },
			{ "Head", "Cylinder", V3(0.22, 0.34, 0.34), V3(0, 0.55, -0.68), V3(0, 90, 0), rgb(40, 40, 42), M },
			{ "Head", "Cylinder", V3(0.04, 0.26, 0.26), V3(0, 0.55, -0.8), V3(0, 90, 0), rgb(255, 226, 170), P, { neon = true, light = "spot", name = "Headlamp" } },
			-- grime on the face, suspenders, battery pack on the belt
			{ "Head", "Block", V3(0.5, 0.2, 0.05), V3(0.2, -0.15, -0.58), V3(0, 0, 14), rgb(52, 46, 42), F },
			{ "UpperTorso", "Block", V3(0.2, 1.72, 1.08), V3(-0.48, 0, 0), nil, rgb(54, 40, 30), L },
			{ "UpperTorso", "Block", V3(0.2, 1.72, 1.08), V3(0.48, 0, 0), nil, rgb(54, 40, 30), L },
			{ "LowerTorso", "Block", V3(2.04, 0.22, 1.06), V3(0, 0.08, 0), nil, rgb(40, 32, 26), L },
			{ "LowerTorso", "Block", V3(0.7, 0.5, 0.32), V3(0, 0, 0.66), nil, rgb(44, 44, 46), M },
			{ "UpperTorso", "Cylinder", V3(0.09, 0.09, 0.09), V3(0, 0.6, 0.6), nil, rgb(30, 30, 30), P }, -- (the lamp's cable)
			-- heavy boots
			{ "LeftFoot", "Block", V3(1.08, 0.42, 1.1), V3(0, 0.05, -0.04), nil, rgb(40, 32, 26), L },
			{ "RightFoot", "Block", V3(1.08, 0.42, 1.1), V3(0, 0.05, -0.04), nil, rgb(40, 32, 26), L },
		},
	},
	Carpenter = {
		colors = { torso = rgb(112, 92, 72), arms = rgb(112, 92, 72), legs = rgb(58, 66, 78) }, -- shirt, faded overalls
		gear = {
			-- overall bib and straps
			{ "UpperTorso", "Block", V3(1.2, 1.0, 0.08), V3(0, -0.3, -0.52), nil, rgb(58, 66, 78), F },
			{ "UpperTorso", "Block", V3(0.24, 1.72, 1.08), V3(-0.45, 0, 0), nil, rgb(58, 66, 78), F },
			{ "UpperTorso", "Block", V3(0.24, 1.72, 1.08), V3(0.45, 0, 0), nil, rgb(58, 66, 78), F },
			{ "UpperTorso", "Block", V3(0.36, 0.3, 0.06), V3(0.25, -0.2, -0.57), nil, rgb(50, 58, 68), F }, -- (bib pocket)
			{ "LowerTorso", "Block", V3(2.0, 0.44, 1.02), V3(0, 0, 0), nil, rgb(58, 66, 78), F },
			-- tool belt with pouches and a hammer
			{ "LowerTorso", "Block", V3(2.08, 0.2, 1.1), V3(0, 0.02, 0), nil, rgb(80, 56, 36), L },
			{ "LowerTorso", "Block", V3(0.55, 0.6, 0.35), V3(-0.75, -0.25, -0.5), nil, rgb(92, 64, 40), L },
			{ "LowerTorso", "Block", V3(0.45, 0.5, 0.35), V3(0.55, -0.22, -0.52), nil, rgb(86, 60, 38), L },
			{ "LowerTorso", "Block", V3(0.12, 1.0, 0.12), V3(1.08, -0.45, 0.1), nil, rgb(104, 78, 50), W },
			{ "LowerTorso", "Block", V3(0.2, 0.2, 0.6), V3(1.08, 0.08, 0.1), nil, rgb(60, 60, 62), M },
			-- a flat cap and a pencil behind the ear
			{ "Head", "Block", V3(1.22, 0.24, 1.22), V3(0, 0.48, 0.02), nil, rgb(46, 42, 38), F },
			{ "Head", "Wedge", V3(1.1, 0.12, 0.4), V3(0, 0.4, -0.75), nil, rgb(42, 38, 34), F },
			{ "Head", "Cylinder", V3(0.5, 0.06, 0.06), V3(-0.6, 0.05, 0.05), V3(0, 70, 30), rgb(150, 120, 60), W },
			-- knee patches
			{ "LeftUpperLeg", "Block", V3(0.7, 0.5, 0.05), V3(0, -0.4, -0.5), nil, rgb(70, 60, 48), F },
			{ "RightUpperLeg", "Block", V3(0.7, 0.5, 0.05), V3(0, -0.4, -0.5), nil, rgb(70, 60, 48), F },
		},
	},
	Priest = {
		colors = { torso = rgb(30, 28, 30), arms = rgb(30, 28, 30), legs = rgb(26, 24, 26) }, -- a black cassock
		gear = {
			-- the white collar
			{ "UpperTorso", "Block", V3(1.2, 0.2, 1.06), V3(0, 0.82, 0), nil, rgb(26, 24, 26), F },
			{ "UpperTorso", "Block", V3(0.36, 0.2, 0.06), V3(0, 0.82, -0.53), nil, rgb(214, 208, 194), F },
			-- a worn purple stole: over the shoulders, down the front, a cross at each end
			{ "UpperTorso", "Block", V3(0.34, 1.74, 1.1), V3(-0.55, 0, 0), nil, rgb(70, 34, 78), F },
			{ "UpperTorso", "Block", V3(0.34, 1.74, 1.1), V3(0.55, 0, 0), nil, rgb(70, 34, 78), F },
			{ "UpperTorso", "Block", V3(0.07, 0.32, 0.04), V3(-0.55, -0.5, -0.57), nil, rgb(168, 138, 70), F },
			{ "UpperTorso", "Block", V3(0.22, 0.07, 0.04), V3(-0.55, -0.44, -0.57), nil, rgb(168, 138, 70), F },
			{ "UpperTorso", "Block", V3(0.07, 0.32, 0.04), V3(0.55, -0.5, -0.57), nil, rgb(168, 138, 70), F },
			{ "UpperTorso", "Block", V3(0.22, 0.07, 0.04), V3(0.55, -0.44, -0.57), nil, rgb(168, 138, 70), F },
			-- a brass cross on the chest, hung on a cord
			{ "UpperTorso", "Block", V3(0.04, 0.5, 0.04), V3(-0.13, 0.42, -0.53), V3(0, 0, 28), rgb(58, 46, 34), L },
			{ "UpperTorso", "Block", V3(0.04, 0.5, 0.04), V3(0.13, 0.42, -0.53), V3(0, 0, -28), rgb(58, 46, 34), L },
			{ "UpperTorso", "Block", V3(0.1, 0.56, 0.08), V3(0, -0.06, -0.56), nil, rgb(150, 122, 62), M },
			{ "UpperTorso", "Block", V3(0.34, 0.1, 0.08), V3(0, 0.04, -0.56), nil, rgb(150, 122, 62), M },
			-- the cassock's skirt (a piece on each leg, so it moves with them), a sash, a prayer book on the hip
			{ "LeftUpperLeg", "Block", V3(1.08, 1.4, 1.1), V3(0, -0.02, 0), nil, rgb(28, 26, 28), F },
			{ "RightUpperLeg", "Block", V3(1.08, 1.4, 1.1), V3(0, -0.02, 0), nil, rgb(28, 26, 28), F },
			{ "LowerTorso", "Block", V3(2.06, 0.34, 1.1), V3(0, 0.05, 0), nil, rgb(70, 34, 78), F },
			{ "LowerTorso", "Block", V3(0.26, 0.6, 0.5), V3(1.14, -0.2, -0.1), nil, rgb(74, 26, 22), L },
			{ "LowerTorso", "Block", V3(0.2, 0.52, 0.5), V3(1.14, -0.2, -0.13), nil, rgb(190, 178, 150), F },
			-- the broad black hat
			{ "Head", "Cylinder", V3(0.08, 2, 2), V3(0, 0.4, 0), V3(0, 0, 90), rgb(24, 22, 24), F },
			{ "Head", "Sphere", V3(1.26, 0.9, 1.26), V3(0, 0.46, 0), nil, rgb(24, 22, 24), F },
			{ "Head", "Cylinder", V3(0.12, 1.28, 1.28), V3(0, 0.49, 0), V3(0, 0, 90), rgb(70, 34, 78), F },
		},
	},
	Survivor = {
		colors = { torso = rgb(84, 80, 76), arms = rgb(84, 80, 76), legs = rgb(52, 50, 50) },
		gear = {},
	},
}

-- The robotic right arm every class has (the axe arm). The arm itself is coloured ROBOT_ARM_COLOR.
local GUN, DARK, STEEL = rgb(64, 66, 70), rgb(34, 34, 38), rgb(132, 134, 138)
local LED = rgb(64, 232, 255) -- (the axe's and the glove's LED colour)
ClassAvatar.ROBOT_ARM_COLOR = rgb(52, 54, 58)
ClassAvatar.ROBOT_ARM = {
	-- shoulder: a joint hub and the upper casing, with a piston down the back
	{ "RightUpperArm", "Cylinder", V3(0.5, 0.92, 0.92), V3(0.3, 0.42, 0), nil, DARK, M },
	{ "RightUpperArm", "Block", V3(1.06, 0.86, 1.06), V3(0, 0.02, 0), nil, GUN, M },
	{ "RightUpperArm", "Cylinder", V3(0.95, 0.16, 0.16), V3(0, -0.05, 0.56), V3(0, 0, 90), STEEL, M },
	{ "RightUpperArm", "Block", V3(0.06, 0.7, 0.08), V3(0.54, 0, -0.22), nil, LED, P, { neon = true, name = "ArmLED" } },
	-- elbow joint and the forearm casing with vents
	{ "RightLowerArm", "Cylinder", V3(1.12, 0.52, 0.52), V3(0, 0.5, 0), nil, DARK, M },
	{ "RightLowerArm", "Block", V3(1.08, 0.86, 1.08), V3(0, -0.04, 0), nil, GUN, M },
	{ "RightLowerArm", "Block", V3(0.62, 0.06, 0.04), V3(0, 0.12, -0.55), nil, DARK, M },
	{ "RightLowerArm", "Block", V3(0.62, 0.06, 0.04), V3(0, -0.06, -0.55), nil, DARK, M },
	{ "RightLowerArm", "Block", V3(0.06, 0.6, 0.08), V3(0.55, -0.04, -0.22), nil, LED, P, { neon = true, name = "ArmLED" } },
	{ "RightLowerArm", "Block", V3(0.16, 0.1, 0.16), V3(0.55, -0.42, 0.1), nil, LED, P, { neon = true, name = "CuffLED" } },
	-- the gloved hand with a hard knuckle plate (like the first-person glove)
	{ "RightHand", "Block", V3(1.04, 0.34, 1.04), V3(0, 0, 0), nil, rgb(22, 22, 24), L },
	{ "RightHand", "Block", V3(0.86, 0.16, 0.3), V3(0, -0.04, -0.42), nil, STEEL, M },
}
--// END CONFIG --------------------------------------------------

-- the size of each part on a normal R15 body (gear sizes and positions are relative to these)
local REF = {
	Head = V3(1.16, 1.18, 1.16),
	UpperTorso = V3(1.94, 1.7, 1.0),
	LowerTorso = V3(1.99, 0.4, 1.0),
	LeftUpperArm = V3(1.0, 1.24, 1.0),
	RightUpperArm = V3(1.0, 1.24, 1.0),
	LeftLowerArm = V3(1.0, 1.12, 1.0),
	RightLowerArm = V3(1.0, 1.12, 1.0),
	LeftUpperLeg = V3(0.99, 1.36, 0.97),
	RightUpperLeg = V3(0.99, 1.36, 0.97),
	LeftLowerLeg = V3(0.99, 1.3, 0.97),
	RightLowerLeg = V3(0.99, 1.3, 0.97),
	RightHand = V3(0.98, 0.3, 0.98),
	LeftFoot = V3(1.01, 0.31, 1.0),
	RightFoot = V3(1.01, 0.31, 1.0),
}

local function look(classId)
	return ClassAvatar.LOOKS[classId] or ClassAvatar.LOOKS.Survivor
end

local function skinFor(plr)
	local id = (plr and plr.UserId) or 0
	return SKIN[(math.abs(id) % #SKIN) + 1]
end

-- The body for this class: a plain R15 body (no avatar items, clothes or packages) in its colours.
-- Use with Player:LoadCharacterWithHumanoidDescription or Humanoid:ApplyDescription (server).
function ClassAvatar.description(classId, plr)
	local lk = look(classId)
	local d = Instance.new("HumanoidDescription")
	local skin = skinFor(plr)
	d.HeadColor = skin
	d.TorsoColor = lk.colors.torso
	d.LeftArmColor = lk.colors.arms
	d.RightArmColor = ClassAvatar.ROBOT_ARM_COLOR -- (every class: the robotic arm)
	d.LeftLegColor = lk.colors.legs
	d.RightLegColor = lk.colors.legs
	if lk.scale then
		d.WidthScale = lk.scale[1]
		d.DepthScale = lk.scale[2]
		d.HeightScale = lk.scale[3]
	end
	return d
end

local function weldPiece(char, folder, spec)
	local partName, shape, size, pos, rot, color, material, extra = table.unpack(spec)
	local bp = char:FindFirstChild(partName)
	local ref = REF[partName]
	if not (bp and bp:IsA("BasePart") and ref) then
		return
	end
	local k = bp.Size / ref -- (bigger bodies: bigger gear)
	local p = Instance.new("Part")
	p.Name = extra and extra.name or "Gear"
	if shape == "Sphere" then
		p.Shape = Enum.PartType.Block
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Parent = p
	else
		p.Shape = Enum.PartType[shape] or Enum.PartType.Block
	end
	p.Size = size * k
	p.Color = color
	p.Material = material or Enum.Material.Fabric
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Massless = true
	p.CastShadow = false
	p.Anchored = false
	if extra and extra.neon then
		p.Material = Enum.Material.Neon
	end
	local r = rot or Vector3.zero
	local offset = CFrame.new(pos * k) * CFrame.Angles(math.rad(r.X), math.rad(r.Y), math.rad(r.Z))
	p.CFrame = bp.CFrame * offset
	local weld = Instance.new("Weld")
	weld.Part0 = bp
	weld.Part1 = p
	weld.C0 = offset
	weld.Parent = p
	if extra and extra.light == "spot" then
		-- the miner's headlamp: a weak warm beam straight ahead (the lens is a cylinder turned so
		-- its +X, the Right face, looks forward)
		local light = Instance.new("SpotLight")
		light.Face = Enum.NormalId.Right
		light.Brightness = 1.1
		light.Range = 22
		light.Angle = 55
		light.Color = Color3.fromRGB(255, 222, 170)
		light.Shadows = false
		light.Parent = p
	end
	p.Parent = folder
end

-- Welds the class's gear onto a character (removes any old gear first). Server only.
function ClassAvatar.addGear(char, classId)
	local old = char:FindFirstChild("ClassGear")
	if old then
		old:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = "ClassGear"
	folder:SetAttribute("Class", classId)
	for _, spec in ipairs(look(classId).gear) do
		weldPiece(char, folder, spec)
	end
	for _, spec in ipairs(ClassAvatar.ROBOT_ARM) do
		weldPiece(char, folder, spec)
	end
	folder.Parent = char
	return folder
end

-- A statue of the class for menus (lobby's class cards): anchored, no scripts, facing -Z,
-- feet on the origin. Server only (CreateHumanoidModelFromDescription).
function ClassAvatar.preview(classId)
	local d = ClassAvatar.description(classId, nil)
	local ok, model = pcall(function()
		return Players:CreateHumanoidModelFromDescription(d, Enum.HumanoidRigType.R15)
	end)
	if not ok or not model then
		warn("[ClassAvatar] couldn't build the " .. tostring(classId) .. " preview: " .. tostring(model))
		return nil
	end
	model.Name = classId
	local hrp = model:FindFirstChild("HumanoidRootPart")
	if hrp then
		model.PrimaryPart = hrp
		local hum = model:FindFirstChildOfClass("Humanoid")
		local rootToFeet = (hum and hum.HipHeight or 2) + hrp.Size.Y / 2
		model:PivotTo(CFrame.new(0, rootToFeet, 0))
	end
	ClassAvatar.addGear(model, classId)
	for _, d2 in ipairs(model:GetDescendants()) do
		if d2:IsA("BaseScript") or d2:IsA("ModuleScript") then
			d2:Destroy()
		elseif d2:IsA("BasePart") then
			d2.Anchored = true
			d2.CanCollide = false
			d2.CanQuery = false
			d2.CanTouch = false
		end
	end
	local hum = model:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	end
	return model
end

return ClassAvatar
