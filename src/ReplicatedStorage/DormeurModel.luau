--[[
	SPINETINGLER - Le Dormeur's body (shared)
	------------------------------------------------------------
	ModuleScript in ReplicatedStorage. Builds the creature from plain anchored parts (no joints)
	and poses it by CFrame, from a chain of spine points (head first). DormeurClient draws it this
	way on every screen; the Entity Index preview (EntityModels > Dormeur) was baked from `rest()`.

	What it is: far too long, pale and starved, a spine of SEGMENTS vertebrae with three pairs of
	thin arms along the front, a long eyeless head and a jaw that hangs open.
]]

local DormeurModel = {}

--// CONFIG ------------------------------------------------------
DormeurModel.SEGMENTS = 10 -- vertebrae (the body is SEGMENTS x SEG_LENGTH long)
DormeurModel.SEG_LENGTH = 2.1
DormeurModel.HOVER = 1.3 -- studs from the floor to the spine
local ARMS_AT = { 1, 3, 5 } -- which spine points carry a pair of arms
local UPPER, FORE = 3.1, 3.4 -- arm bone lengths
local REACH = 2.7 -- how far out to the side the hands land
local STRIDE = 1.6 -- how far a hand swings forward and back
local LIFT = 0.9
local SKIN = Color3.fromRGB(178, 168, 146)
local DARK = Color3.fromRGB(46, 34, 30)
--// END CONFIG --------------------------------------------------

local function part(model, name, size, color, round)
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = true
	p.Size = size
	p.Color = color
	p.Material = Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if round then
		local m = Instance.new("SpecialMesh")
		m.MeshType = Enum.MeshType.Sphere
		m.Parent = p
	end
	p.Parent = model
	return p
end

-- a new, unposed body (call pose() before showing it)
function DormeurModel.build()
	local model = Instance.new("Model")
	model.Name = "Dormeur"
	for i = 1, DormeurModel.SEGMENTS do
		local thick = 1.25 - 0.55 * (i / DormeurModel.SEGMENTS) -- (tapers to the tail)
		part(model, "Seg" .. i, Vector3.new(thick, thick * 0.8, DormeurModel.SEG_LENGTH + 0.4), SKIN, true)
		part(model, "Ridge" .. i, Vector3.new(0.25, 0.45, 0.5), SKIN:Lerp(Color3.new(1, 1, 1), 0.15), false)
	end
	part(model, "Head", Vector3.new(1.2, 1, 2.6), SKIN, true)
	part(model, "Jaw", Vector3.new(0.9, 0.3, 2), SKIN:Lerp(DARK, 0.2), true)
	part(model, "Mouth", Vector3.new(0.8, 0.5, 1.6), DARK, true)
	for _, k in ipairs(ARMS_AT) do
		for _, s in ipairs({ "L", "R" }) do
			part(model, ("Upper%d%s"):format(k, s), Vector3.new(0.32, 0.32, UPPER), SKIN, false)
			part(model, ("Fore%d%s"):format(k, s), Vector3.new(0.26, 0.26, FORE), SKIN, false)
			part(model, ("Hand%d%s"):format(k, s), Vector3.new(0.7, 0.15, 0.9), SKIN:Lerp(DARK, 0.35), false)
		end
	end
	model.PrimaryPart = model.Head
	return model
end

local function between(a, b, extra)
	local mid = (a + b) / 2
	if (b - a).Magnitude < 1e-3 then
		return CFrame.new(mid)
	end
	return CFrame.lookAt(mid, b), (b - a).Magnitude + (extra or 0)
end

-- where an elbow goes between shoulder `s` and hand `h` (bent up and outward: a spider's knee)
local function elbow(s, h, out)
	local d = (h - s).Magnitude
	local rise = math.sqrt(math.max(0, (UPPER + FORE) ^ 2 / 4 - (d / 2) ^ 2))
	return (s + h) / 2 + Vector3.new(0, rise * 0.9, 0) + out * rise * 0.3
end

-- Poses `model` along `points` (SEGMENTS + 1 world positions, head first). `t` drives the gait,
-- `floorY(pos)` gives the floor height under a point (nil = the spine's height - HOVER),
-- `gape` 0..1 opens the jaw. Returns the parts and CFrames, ready for workspace:BulkMoveTo.
function DormeurModel.pose(model, points, t, floorY, gape)
	local parts, cfs = {}, {}
	local function put(name, cf)
		local p = model:FindFirstChild(name)
		if p then
			table.insert(parts, p)
			table.insert(cfs, cf)
		end
	end
	for i = 1, DormeurModel.SEGMENTS do
		local a, b = points[i], points[i + 1]
		put("Seg" .. i, (between(a, b)))
		put("Ridge" .. i, CFrame.new((a + b) / 2 + Vector3.new(0, 0.55 - 0.25 * (i / DormeurModel.SEGMENTS), 0)) * (between(a, b)).Rotation)
	end
	local head, neck = points[1], points[2]
	local fwd = (head - neck)
	fwd = fwd.Magnitude > 1e-3 and fwd.Unit or Vector3.new(0, 0, -1)
	local headCF = CFrame.lookAt(head + fwd * 1.1, head + fwd * 3)
	put("Head", headCF)
	local open = math.rad(10 + 30 * (gape or 0))
	put("Jaw", headCF * CFrame.new(0, -0.45, -0.1) * CFrame.Angles(-open, 0, 0) * CFrame.new(0, 0, -0.4))
	put("Mouth", headCF * CFrame.new(0, -0.3, -0.25) * CFrame.Angles(-open * 0.5, 0, 0))
	for n, k in ipairs(ARMS_AT) do
		local s0 = points[k]
		local dir = points[k] - points[k + 1]
		dir = dir.Magnitude > 1e-3 and Vector3.new(dir.X, 0, dir.Z) or Vector3.new(0, 0, -1)
		dir = dir.Magnitude > 1e-3 and dir.Unit or Vector3.new(0, 0, -1)
		local right = dir:Cross(Vector3.new(0, 1, 0))
		for side, sgn in ipairs({ -1, 1 }) do
			local out = right * sgn
			local shoulder = s0 + out * 0.5
			local phase = t * 5 + n * 2.1 + side * math.pi -- (alternating, like a centipede)
			local ground = floorY and floorY(shoulder) or (s0.Y - DormeurModel.HOVER)
			local hand = Vector3.new(shoulder.X, ground + 0.1, shoulder.Z) + out * REACH + dir * (math.sin(phase) * STRIDE + 0.8)
				+ Vector3.new(0, math.max(0, math.cos(phase)) * LIFT, 0)
			local e = elbow(shoulder, hand, out)
			local tag = ("%d%s"):format(k, sgn < 0 and "L" or "R")
			put("Upper" .. tag, (between(shoulder, e)))
			put("Fore" .. tag, (between(e, hand)))
			put("Hand" .. tag, CFrame.lookAt(hand, hand + dir) * CFrame.new(0, 0, -0.3))
		end
	end
	return parts, cfs
end

-- a straight, resting pose: head at the origin end facing -Z, hands on the floor (y = 0)
function DormeurModel.restPoints(origin)
	origin = origin or Vector3.zero
	local pts = {}
	for i = 1, DormeurModel.SEGMENTS + 1 do
		pts[i] = origin + Vector3.new(0, DormeurModel.HOVER + 0.15 * math.sin(i), (i - 1) * DormeurModel.SEG_LENGTH)
	end
	return pts
end

-- the still model for the Entity Index (anchored parts, no scripts)
function DormeurModel.rest()
	local model = DormeurModel.build()
	local parts, cfs = DormeurModel.pose(model, DormeurModel.restPoints(Vector3.new(0, 0, -DormeurModel.SEGMENTS * DormeurModel.SEG_LENGTH / 2)), 0, function()
		return 0
	end, 0.8)
	for i, p in ipairs(parts) do
		p.CFrame = cfs[i]
	end
	return model
end

-- self-check: every part gets a pose
do
	local m = DormeurModel.build()
	local parts = DormeurModel.pose(m, DormeurModel.restPoints(), 0)
	assert(#parts == #m:GetChildren(), "DormeurModel: every part is posed")
	m:Destroy()
end

return DormeurModel
