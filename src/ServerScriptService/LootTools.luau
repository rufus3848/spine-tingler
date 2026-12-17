--[[
	SPINETINGLER - Loot, supplies and toys you carry (server)
	------------------------------------------------------------
	ModuleScript in ServerScriptService. Builds every carryable thing of the quota loop as a Tool
	(part-built, no assets) and gives it its behaviour. TombGenerator lays loot in the rooms; the
	street shop (ShopService) hands out supplies and toys. Every tool is tagged "PickupItem" (so
	TombGenerator gives it a pickup prompt while it lies on the floor, and DropItem can drop it).
	Loot is also tagged "LootItem" and carries Value (FUNDS) and Weight (SpinetinglerSprint slows you).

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

--// CONFIG ------------------------------------------------------
local ITEM_TAG = "PickupItem" -- (TombGenerator's pickup tag)
local LOOT_TAG = "LootItem"
local NOISE = { music = 60, squeak = 35, airhorn = 140, kazoo = 45, disco = 70 } -- studs monsters hear them from
local MUSIC_NOISE_EVERY = 2 -- seconds between the gramophone's noise pulses
local FLARE_RANGE = 35 -- studs: a lit flare blinds the Brute this close
local FLARE_LIFE = 25 -- seconds a flare burns
local CAMERA_RANGE = 16 -- the camera's flash blinds the Brute this close
local CAMERA_COOLDOWN = 8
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
-- the player who has it at all (hands or backpack)
local function owner(tool)
	local p = tool.Parent
	if p and p:IsA("Backpack") then
		return p.Parent
	end
	return holder(tool)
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

local function attach(tool, handle, name, size, offset, color, material, round)
	local p = part(tool, name, size, color, material, { CanCollide = false, Massless = true })
	p.CFrame = handle.CFrame * offset
	if round then
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Parent = p
	end
	local w = Instance.new("WeldConstraint")
	w.Part0, w.Part1 = handle, p
	w.Parent = p
	return p
end

-- a few extra pieces so the bigger loot reads as what it is
local DETAILS = {
	gramophone = function(tool, h)
		attach(tool, h, "Horn", Vector3.new(1.4, 1.4, 0.4), CFrame.new(0.3, 1.3, -0.2) * CFrame.Angles(math.rad(-30), 0, 0), Color3.fromRGB(176, 140, 60), Enum.Material.Metal, true)
		attach(tool, h, "Record", Vector3.new(1.3, 0.05, 1.3), CFrame.new(0, 0.53, 0), Color3.fromRGB(16, 16, 18), Enum.Material.SmoothPlastic, true)
	end,
	rifle = function(tool, h)
		attach(tool, h, "Barrel", Vector3.new(0.18, 0.18, 2.6), CFrame.new(0, 0.2, -2.6), Color3.fromRGB(52, 52, 56), Enum.Material.Metal)
	end,
	duck = function(tool, h)
		attach(tool, h, "Head", Vector3.new(0.5, 0.5, 0.5), CFrame.new(0, 0.45, -0.3), h.Color, Enum.Material.SmoothPlastic, true)
		attach(tool, h, "Beak", Vector3.new(0.25, 0.1, 0.25), CFrame.new(0, 0.45, -0.6), Color3.fromRGB(240, 120, 30), Enum.Material.SmoothPlastic)
	end,
	statue = function(tool, h)
		attach(tool, h, "Head", Vector3.new(0.8, 0.8, 0.8), CFrame.new(0, 2.1, 0), h.Color, Enum.Material.Limestone, true)
		attach(tool, h, "Base", Vector3.new(1.6, 0.4, 1.6), CFrame.new(0, -1.9, 0), Color3.fromRGB(120, 116, 108), Enum.Material.Limestone)
	end,
	skull = function(tool, h)
		attach(tool, h, "EyeL", Vector3.new(0.25, 0.25, 0.1), CFrame.new(-0.2, 0.1, -0.52), Color3.new(0, 0, 0), Enum.Material.SmoothPlastic, true)
		attach(tool, h, "EyeR", Vector3.new(0.25, 0.25, 0.1), CFrame.new(0.2, 0.1, -0.52), Color3.new(0, 0, 0), Enum.Material.SmoothPlastic, true)
	end,
	crucifix = function(tool, h)
		attach(tool, h, "Bar", Vector3.new(0.7, 0.12, 0.12), CFrame.new(0, 0.2, 0), h.Color, Enum.Material.Metal)
	end,
	candlestick = function(tool, h)
		attach(tool, h, "Candle", Vector3.new(0.25, 0.6, 0.25), CFrame.new(0, 1.4, 0), Color3.fromRGB(236, 226, 200), Enum.Material.SmoothPlastic)
	end,
}

--// NOISY LOOT ----------------------------------------------------
local function musicBehaviour(tool, handle)
	local music = sound(handle, "gramophone", true)
	local token = 0
	tool.Equipped:Connect(function()
		token += 1
		local my = token
		music:Play()
		task.spawn(function()
			while token == my and tool.Parent do
				local plr = holder(tool)
				if plr then
					noise(plr, handle.Position, NOISE.music)
				end
				task.wait(MUSIC_NOISE_EVERY)
			end
		end)
	end)
	tool.Unequipped:Connect(function()
		token += 1
		music:Stop()
	end)
end

local function squeakBehaviour(tool, handle)
	local squeak = sound(handle, "squeak")
	local last = 0
	local function doSqueak()
		local plr = holder(tool)
		if not plr or os.clock() - last < 0.5 then
			return
		end
		last = os.clock()
		squeak.PlaybackSpeed = rng:NextNumber(0.9, 1.15)
		squeak:Play()
		noise(plr, handle.Position, NOISE.squeak)
	end
	tool.Activated:Connect(doSqueak)
	-- held while you run: it squeaks on its own
	local alive = true
	tool.Destroying:Connect(function()
		alive = false
	end)
	task.spawn(function()
		while alive do
			task.wait(0.6)
			local plr = holder(tool)
			local hrp = plr and plr.Character and plr.Character:FindFirstChild("HumanoidRootPart")
			if hrp then
				local v = hrp.AssemblyLinearVelocity
				if Vector3.new(v.X, 0, v.Z).Magnitude > 20 and rng:NextNumber() < 0.6 then
					doSqueak()
				end
			end
		end
	end)
end

local function whisperBehaviour(tool, handle)
	local whisper = sound(handle, "whisper")
	whisper.RollOffMaxDistance = 14 -- (practically only whoever carries it)
	local alive = true
	tool.Destroying:Connect(function()
		alive = false
	end)
	task.spawn(function()
		while alive do
			task.wait(rng:NextNumber(9, 18))
			if owner(tool) then
				whisper:Play()
			end
		end
	end)
end

--// LOOT ------------------------------------------------------------
-- a piece of loot `id` worth `value` FUNDS, its Handle placed at `cf`
function LootTools.loot(id, value, cf)
	local def = QuotaConfig.lootById[id]
	assert(def, "unknown loot " .. tostring(id))
	local tool, handle = baseTool(def.name, def.size, def.color, def.material, def.round)
	tool.ToolTip = "£" .. value
	tool:SetAttribute("LootId", id)
	tool:SetAttribute("Value", value)
	tool:SetAttribute("Weight", def.weight)
	handle.CFrame = cf
	if DETAILS[id] then
		DETAILS[id](tool, handle)
	end
	if def.noise == "music" then
		musicBehaviour(tool, handle)
	elseif def.noise == "squeak" then
		squeakBehaviour(tool, handle)
	elseif def.noise == "whisper" then
		whisperBehaviour(tool, handle)
	end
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

--// SUPPLIES AND TOYS (the street shop) --------------------------------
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
	tool.ToolTip = "Recharges your flash"
	tool.Activated:Connect(function()
		local plr = standingHolder(tool)
		if not plr then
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

SUPPLIES.camera = function()
	local tool, handle = baseTool("Camera", Vector3.new(0.9, 0.6, 0.5), Color3.fromRGB(30, 30, 34), Enum.Material.SmoothPlastic)
	tool.ToolTip = "Flash photo: blinds the Brute up close"
	local last = -CAMERA_COOLDOWN
	tool.Activated:Connect(function()
		local plr = standingHolder(tool)
		if not plr or os.clock() - last < CAMERA_COOLDOWN then
			return
		end
		last = os.clock()
		local flash = Instance.new("PointLight")
		flash.Range = 30
		flash.Brightness = 8
		flash.Parent = handle
		Debris:AddItem(flash, 0.15)
		local blind = ServerStorage:FindFirstChild("BruteFlare")
		if blind then
			blind:Invoke(plr, handle.Position, CAMERA_RANGE)
		end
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
