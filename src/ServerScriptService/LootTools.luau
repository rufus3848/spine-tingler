--[[
	SPINETINGLER - Loot, supplies and toys you carry (server)
	------------------------------------------------------------
	ModuleScript in ServerScriptService. Builds every carryable thing of the quota loop as a Tool.
	Loot (the jewellery and fossils in the coffins: QuotaConfig.LOOT) is a Blender model from
	ReplicatedStorage.StationKit; the quartermaster's supplies and toys (ShopService) are part-built.
	EquipmentService makes its flask, camera and bear with LootTools.gear.
	Every tool is tagged "PickupItem" (so TombGenerator gives it a pickup prompt while it lies about,
	and DropItem can drop it). Loot is also tagged "LootItem" and carries LootId, Value (FUNDS) and
	Weight (SpinetinglerSprint slows you).

	NOISE: loud things fire ServerStorage.CreatureNoise (player, position, radius): the Brute goes
	after whoever made it, Le Dormeur stirs, and it counts for the LOUDEST award.
	Every number and sound is in ReplicatedStorage.QuotaConfig.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")

local QuotaConfig = require(ReplicatedStorage:WaitForChild("QuotaConfig"))
local ClassConfig = require(ReplicatedStorage:WaitForChild("ClassConfig"))

--// CONFIG ------------------------------------------------------
local ITEM_TAG = "PickupItem" -- (TombGenerator's pickup tag)
local LOOT_TAG = "LootItem"
local NOISE = { airhorn = 140, kazoo = 45, disco = 70 } -- studs monsters hear them from
local FLARE_RANGE = 35 -- studs: a lit flare blinds the Brute this close
local FLARE_LIFE = 25 -- seconds a flare burns
local DISCO_LIFE = 20
--// END CONFIG --------------------------------------------------

local LootTools = {}
local rng = Random.new()

local function noise(plr, pos, radius)
	local ev = ServerStorage:FindFirstChild("CreatureNoise")
	if ev and plr then
		ev:Fire(plr, pos, radius)
	end
end

local function sound(parent, key, looped)
	local def = QuotaConfig.SOUNDS[key]
	local s = Instance.new("Sound")
	s.Name = key
	s.SoundId = def.id
	s.Volume = def.volume
	s.Looped = looped or false
	s.RollOffMaxDistance = 80
	s.Parent = parent
	return s
end

-- the player holding `tool` in their hands (nil if it's in a backpack or on the floor)
local function holder(tool)
	return Players:GetPlayerFromCharacter(tool.Parent)
end
local function part(parent, name, size, color, material, props)
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Color = color
	p.Material = material
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	for k, v in pairs(props or {}) do
		p[k] = v
	end
	p.Parent = parent
	return p
end

-- a bare tool with a Handle (round = an ellipsoid) and a faint glow so it can be seen on the floor
local function baseTool(name, size, color, material, round, glowColor)
	local tool = Instance.new("Tool")
	tool.Name = name
	tool.CanBeDropped = false
	tool.RequiresHandle = true
	local handle = part(tool, "Handle", size, color, material)
	if round then
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Parent = handle
	end
	local glow = Instance.new("PointLight")
	glow.Name = "ItemGlow"
	glow.Color = glowColor or Color3.fromRGB(255, 214, 150)
	glow.Range = 7
	glow.Brightness = 0.45
	glow.Shadows = false
	glow.Parent = handle
	CollectionService:AddTag(tool, ITEM_TAG)
	return tool, handle
end

--// LOOT ------------------------------------------------------------
local kit = ReplicatedStorage:WaitForChild("StationKit")

-- the bare model of loot `id` (anchored, no collisions), pivoted on its foot: for a coffin, a tray, a screen
function LootTools.display(id)
	local def = QuotaConfig.lootById[id]
	assert(def, "unknown loot " .. tostring(id))
	local src = kit:FindFirstChild(def.folder or "Loot" .. def.model)
	assert(src, "no model for loot " .. id)
	local m = src:Clone()
	m.Name = def.name
	m:SetAttribute("LootId", id)
	return m
end

-- turns a kit model into a Tool, its foot at `cf`. The moving pieces (Spin, Key, Hand...: `<Piece>__<Material>`) are
-- held by Welds named after them, so ItemFxClient can turn them; `hold`: the longest it may be, in studs
local function wrap(model, name, glow, cf, hold)
	local scale = hold and math.min(1, hold / math.max(1e-3, (function(v)
		return math.max(v.X, v.Y, v.Z)
	end)(model:GetExtentsSize()))) or 1
	model:ScaleTo(scale)
	model:PivotTo(cf)
	local root = model:FindFirstChild("Root")
	if root then
		root:Destroy() -- (only there to hold the model together)
	end
	local box, size = model:GetBoundingBox()
	local tool, handle = baseTool(name, Vector3.new(math.max(size.X, 0.4), math.max(size.Y, 0.4), math.max(size.Z, 0.4)),
		Color3.new(1, 1, 1), Enum.Material.SmoothPlastic, false, glow)
	handle.Transparency = 1
	handle.CFrame = box
	for _, p in ipairs(model:GetChildren()) do
		if p:IsA("MeshPart") then
			p.Parent = tool
			p.Anchored = false
			p.Massless = true
			p.CanCollide = false
			local w = Instance.new("Weld")
			w.Name = p.Name:match("^(%w+)__") or "Item"
			w.Part0, w.Part1 = handle, p
			w.C0 = box:ToObjectSpace(p.CFrame)
			w.Parent = p
		end
	end
	model:Destroy()
	tool:SetAttribute("Foot", box:ToObjectSpace(cf)) -- (where the model's own origin is, from the Handle)
	tool:SetAttribute("Scale", scale)
	tool.GripPos = Vector3.new(0, -handle.Size.Y * 0.3, 0)
	return tool
end

-- a piece of equipment as a Tool (EquipmentService): `model` from the kit
function LootTools.gear(model, name, hold)
	return wrap(kit:WaitForChild(model):Clone(), name, Color3.fromRGB(230, 220, 200), CFrame.new(), hold)
end

-- a piece of loot `id` worth `value` FUNDS as a Tool, its foot at `cf`
function LootTools.loot(id, value, cf)
	local def = QuotaConfig.lootById[id]
	local tool = wrap(LootTools.display(id), def.name, QuotaConfig.RARITIES[def.rarity].color, cf, def.kind == "Novelty" and (def.hold or 1.5) or nil)
	tool.ToolTip = def.rarity .. "  -  £" .. value
	tool:SetAttribute("LootId", id)
	tool:SetAttribute("Value", value)
	tool:SetAttribute("Weight", def.weight)
	CollectionService:AddTag(tool, LOOT_TAG)
	return tool
end

-- what the loot `plr` is carrying is worth (FUNDS), and the tools themselves
function LootTools.carried(plr)
	local total, list = 0, {}
	local function scan(container)
		if not container then
			return
		end
		for _, t in ipairs(container:GetChildren()) do
			if t:IsA("Tool") and CollectionService:HasTag(t, LOOT_TAG) then
				local v = t:GetAttribute("Value")
				total += (type(v) == "number" and v == v) and math.max(0, v) or 0
				table.insert(list, t)
			end
		end
	end
	scan(plr:FindFirstChildOfClass("Backpack"))
	scan(plr.Character)
	return total, list
end

--// SUPPLIES AND TOYS (the quartermaster) --------------------------------
local function consume(tool)
	tool:Destroy()
end

local function standingHolder(tool)
	local plr = holder(tool)
	local char = plr and plr.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not (hum and hrp) or hum.Health <= 0 or char:GetAttribute("Downed") then
		return nil
	end
	return plr, hrp
end

local function floorAt(pos)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local chars = {}
	for _, p in ipairs(Players:GetPlayers()) do
		if p.Character then
			table.insert(chars, p.Character)
		end
	end
	params.FilterDescendantsInstances = chars
	local hit = workspace:Raycast(pos, Vector3.new(0, -12, 0), params)
	return hit and hit.Position or (pos - Vector3.new(0, 3, 0))
end

-- something lit dropped at your feet (flare, glowstick, disco ball)
local function dropped(name, pos, size, color, material, light, life)
	local p = part(workspace, name, size, color, material, {
		Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false,
	})
	p.CFrame = CFrame.new(pos + Vector3.new(0, size.Y / 2, 0)) * CFrame.Angles(0, rng:NextNumber(0, 6.28), math.rad(80))
	local l = Instance.new("PointLight")
	l.Color = light.color
	l.Range = light.range
	l.Brightness = light.brightness
	l.Shadows = false
	l.Parent = p
	if life then
		Debris:AddItem(p, life)
	end
	return p, l
end

local SUPPLIES = {}

SUPPLIES.flare = function()
	local tool, handle = baseTool("Flare", Vector3.new(0.3, 1.2, 0.3), Color3.fromRGB(200, 30, 24), Enum.Material.SmoothPlastic, false, Color3.fromRGB(255, 60, 40))
	tool.ToolTip = "Light it: blinds the Brute nearby"
	tool.Activated:Connect(function()
		local plr, hrp = standingHolder(tool)
		if not plr then
			return
		end
		consume(tool)
		local f, light = dropped("BurningFlare", floorAt(hrp.Position), Vector3.new(0.3, 1.2, 0.3), Color3.fromRGB(255, 70, 50), Enum.Material.Neon,
			{ color = Color3.fromRGB(255, 50, 30), range = 30, brightness = 3 }, FLARE_LIFE)
		local fire = Instance.new("Fire")
		fire.Color = Color3.fromRGB(255, 80, 40)
		fire.SecondaryColor = Color3.fromRGB(255, 200, 120)
		fire.Size = 2
		fire.Heat = 4
		fire.Parent = f
		task.spawn(function()
			while f.Parent do
				light.Brightness = 2.4 + rng:NextNumber() * 1.4
				task.wait(0.08)
			end
		end)
		local blind = ServerStorage:FindFirstChild("BruteFlare")
		if blind then
			blind:Invoke(plr, f.Position, FLARE_RANGE)
		end
	end)
	return tool
end

SUPPLIES.battery = function()
	local tool = baseTool("Battery", Vector3.new(0.4, 0.8, 0.4), Color3.fromRGB(40, 120, 60), Enum.Material.SmoothPlastic, false, Color3.fromRGB(120, 255, 140))
	tool.ToolTip = "Recharges the Priest's flash"
	tool.Activated:Connect(function()
		local plr = standingHolder(tool)
		if not plr or not ClassConfig.canFlash(plr) then -- (no use to anybody else: they keep it)
			return
		end
		consume(tool)
		plr:SetAttribute("FlashRefillAt", workspace:GetServerTimeNow()) -- (BruteAI and SpinetinglerFlashlight read it)
	end)
	return tool
end

SUPPLIES.glowstick = function()
	local tool = baseTool("Glowstick", Vector3.new(0.2, 1, 0.2), Color3.fromRGB(90, 255, 120), Enum.Material.Neon, false, Color3.fromRGB(90, 255, 120))
	tool.ToolTip = "Drop it to mark the way"
	tool.Activated:Connect(function()
		local plr, hrp = standingHolder(tool)
		if not plr then
			return
		end
		consume(tool)
		dropped("Glowstick", floorAt(hrp.Position), Vector3.new(0.2, 1, 0.2), Color3.fromRGB(90, 255, 120), Enum.Material.Neon,
			{ color = Color3.fromRGB(90, 255, 120), range = 12, brightness = 1.2 })
	end)
	return tool
end

local function hornLike(name, size, color, key, radius, cooldown)
	local tool, handle = baseTool(name, size, color, Enum.Material.SmoothPlastic)
	local s = sound(handle, key)
	local last = 0
	tool.Activated:Connect(function()
		local plr = standingHolder(tool)
		if not plr or os.clock() - last < cooldown then
			return
		end
		last = os.clock()
		s:Play()
		noise(plr, handle.Position, radius)
	end)
	return tool
end

SUPPLIES.airhorn = function()
	return hornLike("Air Horn", Vector3.new(0.5, 0.9, 0.5), Color3.fromRGB(220, 40, 40), "airhorn", NOISE.airhorn, 3)
end

SUPPLIES.kazoo = function()
	return hornLike("Kazoo", Vector3.new(0.25, 0.25, 1), Color3.fromRGB(120, 60, 200), "kazoo", NOISE.kazoo, 2)
end

SUPPLIES.disco = function()
	local tool = baseTool("Disco Ball", Vector3.new(1, 1, 1), Color3.fromRGB(220, 220, 230), Enum.Material.Glass, true, Color3.fromRGB(200, 120, 255))
	tool.ToolTip = "Drop it. Party."
	tool.Activated:Connect(function()
		local plr, hrp = standingHolder(tool)
		if not plr then
			return
		end
		consume(tool)
		local pos = floorAt(hrp.Position) + Vector3.new(0, 4, 0)
		local ball = part(workspace, "DiscoBall", Vector3.new(1.4, 1.4, 1.4), Color3.fromRGB(220, 220, 230), Enum.Material.Glass,
			{ Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, Reflectance = 0.6, Shape = Enum.PartType.Ball })
		ball.Position = pos
		local light = Instance.new("PointLight")
		light.Range = 24
		light.Brightness = 2
		light.Parent = ball
		local music = sound(ball, "gramophone", true)
		music:Play()
		Debris:AddItem(ball, DISCO_LIFE)
		task.spawn(function()
			local t0 = os.clock()
			local lastNoise = 0
			while ball.Parent do
				local t = os.clock() - t0
				ball.CFrame = CFrame.new(pos) * CFrame.Angles(0, t * 2, 0)
				light.Color = Color3.fromHSV((t * 0.6) % 1, 0.8, 1)
				if t - lastNoise > 2 then
					lastNoise = t
					noise(plr, pos, NOISE.disco)
				end
				task.wait(0.05)
			end
		end)
	end)
	return tool
end

-- a supply or toy from the shop (nil for anything that isn't a tool, e.g. the medkit)
function LootTools.supply(id)
	local make = SUPPLIES[id]
	if not make then
		return nil
	end
	local tool = make()
	tool:SetAttribute("ShopId", id)
	return tool
end

return LootTools
