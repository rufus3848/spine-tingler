--[[
	SPINETINGLER - Wall of flesh (model + animation)
	------------------------------------------------------------
	SETUP: ModuleScript named "FleshWall" in ReplicatedStorage (the game).
	TombGenerator builds the walls (FleshWall.build); FleshWallClient animates
	them on each player's screen (FleshWall.animate).

	A membrane of raw flesh stretched across a doorway: swollen lumps that pulse
	like a heartbeat, dark veins, puckered holes, and long smooth tentacles that
	writhe out of it and curl towards whoever comes close. When it appears it
	grows out of nothing over GROW_TIME seconds.
]]

local FleshWall = {}

FleshWall.GROW_TIME = 2.6

local FLESH = Color3.fromRGB(86, 18, 24)
local LUMP_COLORS = {
	Color3.fromRGB(118, 32, 38),
	Color3.fromRGB(138, 52, 54),
	Color3.fromRGB(78, 14, 22),
	Color3.fromRGB(96, 40, 58), -- bruised
}
local VEIN = Color3.fromRGB(40, 4, 12)
local TENT_ROOT = Color3.fromRGB(112, 34, 40)
local TENT_TIP = Color3.fromRGB(168, 86, 86)

local SEGMENTS = 11

local function part(model, name, size, color, shape)
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Color = color
	p.Material = Enum.Material.SmoothPlastic
	p.Reflectance = 0.06 -- wet
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	if shape then
		p.Shape = shape
	end
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = model
	return p
end

local function blob(model, name, size, color)
	local p = part(model, name, size, color)
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = p
	return p
end

-- `origin`: the middle of the doorway's floor, LookVector pointing out at the player.
function FleshWall.build(origin, w, h)
	local rng = Random.new()
	local model = Instance.new("Model")
	model.Name = "FleshWall"
	model:SetAttribute("Origin", origin)
	model:SetAttribute("W", w)
	model:SetAttribute("H", h)

	local membrane = part(model, "Membrane", Vector3.new(w, h, 1.4), FLESH)
	membrane.CFrame = origin * CFrame.new(0, h / 2, 0.5)
	membrane.CanCollide = true
	membrane.CanQuery = true
	membrane.CastShadow = true
	model.PrimaryPart = membrane

	-- lumps swelling out of the surface (each remembers where it sits, its size and pulse phase)
	for _ = 1, math.clamp(math.floor(w * h / 5), 20, 150) do
		local d = rng:NextNumber(1.2, 3.8)
		local size = Vector3.new(d * rng:NextNumber(0.8, 1.4), d * rng:NextNumber(0.7, 1.2), d * 0.8)
		local lump = blob(model, "Lump", size, LUMP_COLORS[rng:NextInteger(1, #LUMP_COLORS)])
		lump:SetAttribute("Off", Vector3.new(rng:NextNumber(-w / 2, w / 2), rng:NextNumber(0.3, h - 0.3), -0.1 - d * 0.2))
		lump:SetAttribute("Base", size)
		lump:SetAttribute("Ph", rng:NextNumber(0, 6.28))
	end

	-- swollen flesh bulging round the edges, as if it has grown into the doorframe
	for k = 0, 27 do
		local a = k / 28
		local off
		if a < 0.25 then
			off = Vector3.new(-w / 2 + a * 4 * w, 0.2, -0.2)
		elseif a < 0.5 then
			off = Vector3.new(w / 2, (a - 0.25) * 4 * h, -0.2)
		elseif a < 0.75 then
			off = Vector3.new(w / 2 - (a - 0.5) * 4 * w, h - 0.2, -0.2)
		else
			off = Vector3.new(-w / 2, h - (a - 0.75) * 4 * h, -0.2)
		end
		local d = rng:NextNumber(1.8, 3.2)
		local size = Vector3.new(d, d * rng:NextNumber(0.8, 1.2), d * 0.8)
		local edge = blob(model, "Lump", size, LUMP_COLORS[rng:NextInteger(1, #LUMP_COLORS)])
		edge:SetAttribute("Off", off)
		edge:SetAttribute("Base", size)
		edge:SetAttribute("Ph", rng:NextNumber(0, 6.28))
	end

	-- veins, and a few puckered holes the tentacles come out of
	for _ = 1, 12 do
		local len = rng:NextNumber(2, 6)
		local vein = part(model, "Vein", Vector3.new(len, 0.16, 0.16), VEIN, Enum.PartType.Cylinder)
		vein:SetAttribute("Off", Vector3.new(rng:NextNumber(-w / 2, w / 2), rng:NextNumber(1, h - 1), -0.75))
		vein:SetAttribute("Roll", rng:NextNumber(0, 3.14))
	end
	local holes = {}
	for _ = 1, math.clamp(math.floor(w / 10), 3, 8) do
		local off = Vector3.new(rng:NextNumber(-w * 0.35, w * 0.35), rng:NextNumber(h * 0.25, h * 0.8), -0.78)
		local hole = blob(model, "Hole", Vector3.new(1.8, 1.4, 0.3), Color3.fromRGB(25, 4, 8))
		hole:SetAttribute("Off", off)
		table.insert(holes, off)
		for k = 0, 7 do
			local a = k / 8 * math.pi * 2
			local ring = blob(model, "Lump", Vector3.new(0.9, 0.9, 0.5), LUMP_COLORS[2])
			ring:SetAttribute("Off", off + Vector3.new(math.cos(a) * 1.05, math.sin(a) * 0.85, 0.1))
			ring:SetAttribute("Base", Vector3.new(0.9, 0.9, 0.5))
			ring:SetAttribute("Ph", a)
		end
	end

	-- smooth tentacles: tapering segments with a ball at every joint so they bend without seams
	for i = 1, math.clamp(math.floor(w * h / 45), 7, 16) do
		local base = holes[(i - 1) % #holes + 1]
		if i > #holes then
			base = Vector3.new(rng:NextNumber(-w * 0.4, w * 0.4), rng:NextNumber(1, h - 1.5), -0.6)
		end
		local tent = Instance.new("Model")
		tent.Name = "Tentacle"
		tent:SetAttribute("Off", base)
		tent:SetAttribute("Ph", rng:NextNumber(0, 6.28))
		tent:SetAttribute("Speed", rng:NextNumber(0.8, 1.4))
		tent:SetAttribute("Aim", Vector3.new(rng:NextNumber(-0.6, 0.6), rng:NextNumber(-0.3, 0.6), 0))
		local len = rng:NextNumber(0.75, 1.05)
		tent:SetAttribute("Len", len)
		local r0 = rng:NextNumber(0.55, 0.8)
		for s = 1, SEGMENTS do
			local k = (s - 1) / (SEGMENTS - 1)
			local r = r0 * (1 - 0.82 * k)
			local color = TENT_ROOT:Lerp(TENT_TIP, k)
			part(tent, "S" .. s, Vector3.new(len + 0.05, r * 2, r * 2), color, Enum.PartType.Cylinder)
			part(tent, "J" .. s, Vector3.new(r * 2.1, r * 2.1, r * 2.1), color, Enum.PartType.Ball) -- (a touch fatter: hides the seams)
		end
		tent.Parent = model
	end

	return model
end

-- Poses a wall: `t` running time, `grow` 0..1 as it forms, `target` the camera position.
function FleshWall.animate(model, t, grow, target)
	local origin = model:GetAttribute("Origin")
	local w, h = model:GetAttribute("W"), model:GetAttribute("H")
	if not (origin and w and h) then
		return
	end
	local g = grow
	-- a double heartbeat: thump-thump... pause
	local beat = math.max(0, math.sin(t * 5.2)) ^ 6 + 0.6 * math.max(0, math.sin(t * 5.2 - 0.9)) ^ 6

	local parts, cfs = {}, {}
	local function put(p, cf)
		table.insert(parts, p)
		table.insert(cfs, cf)
	end
	-- everything spreads out from the middle of the doorway as it grows
	local function at(off)
		return origin * CFrame.new(off.X * g, h / 2 + (off.Y - h / 2) * g, off.Z)
	end

	for _, p in ipairs(model:GetChildren()) do
		if p.Name == "Membrane" then
			p.Size = Vector3.new(math.max(0.2, w * g), math.max(0.2, h * g), 1.4 + beat * 0.15)
		elseif p.Name == "Lump" then
			local base, ph = p:GetAttribute("Base"), p:GetAttribute("Ph") or 0
			local swell = 1 + 0.07 * math.sin(t * 1.7 + ph) + 0.12 * beat
			p.Size = base * math.max(0.05, g * swell)
			put(p, at(p:GetAttribute("Off")))
		elseif p.Name == "Vein" or p.Name == "Hole" then
			p.Transparency = g < 0.85 and 1 or 0
			local cf = at(p:GetAttribute("Off"))
			if p.Name == "Vein" then
				cf *= CFrame.Angles(0, 0, p:GetAttribute("Roll") or 0)
			end
			put(p, cf)
		elseif p.Name == "Tentacle" then
			local ph = p:GetAttribute("Ph") or 0
			local speed = p:GetAttribute("Speed") or 1
			local len = (p:GetAttribute("Len") or 0.9) * math.max(0.05, g)
			local aim = p:GetAttribute("Aim") or Vector3.zero
			local root = at(p:GetAttribute("Off"))
			local pos = root.Position
			local dir = (root.LookVector + root.RightVector * aim.X + root.UpVector * aim.Y).Unit
			-- close enough to reach for you? it curls toward you
			local reach = 0
			if target then
				reach = math.clamp(1 - (target - pos).Magnitude / 22, 0, 1)
			end
			for s = 1, SEGMENTS do
				local k = s / SEGMENTS
				-- a slow wave rolling down its length, stronger towards the tip, sagging under its own weight
				local cf = CFrame.lookAt(pos, pos + dir)
				local bendA = math.sin(t * 1.3 * speed + s * 0.55 + ph) * (0.16 + 0.22 * k)
				local bendB = math.cos(t * 1.05 * speed + s * 0.45 + ph * 1.7) * (0.12 + 0.2 * k)
				dir = (cf * CFrame.Angles(bendA, bendB, 0)).LookVector
				dir = (dir + Vector3.new(0, -0.07 * k, 0)).Unit
				if reach > 0 then
					dir = dir:Lerp((target - pos).Unit, 0.18 * reach * k).Unit
				end
				local nextPos = pos + dir * len
				local seg, joint = p:FindFirstChild("S" .. s), p:FindFirstChild("J" .. s)
				if seg and joint then
					put(joint, CFrame.new(pos))
					put(seg, CFrame.lookAt((pos + nextPos) / 2, nextPos) * CFrame.Angles(0, math.rad(90), 0))
				end
				pos = nextPos
			end
		end
	end
	workspace:BulkMoveTo(parts, cfs, Enum.BulkMoveMode.FireCFrameChanged)
end

return FleshWall
