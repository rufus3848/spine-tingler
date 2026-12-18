--[[
	SPINETINGLER - Locked coffins (server)
	------------------------------------------------------------
	ModuleScript in ServerScriptService. The loot of the tombs is in them. Every number is in
	ReplicatedStorage.QuotaConfig (COFFIN, LOOT); the models are ServerStorage.StationKit.Coffin* (Blender:
	a body, chains, a padlock and a lid already cut into pieces).

	- TombGenerator asks tryRoom() for every tomb room it builds: one coffin every 5-15 rooms, in the burial
	  alcove TombGenerator lets into one wall of each room (room.alcove). Never in the caves, the maze, the mansion or by a lift.
	- StagingService asks lobby() for each player on the street: their own coffin, always exactly
	  COFFIN.lobbyPieces (2) pieces, and only they can open it and take them.
	- Breaking one: the axe. TombGenerator works out what a swing hit (AxeConfig.findTarget) and calls hit().
	  Exactly COFFIN.hits (10) blows, whoever lands them. The server counts; the clients draw the damage
	  from the model's Hits attribute and the CoffinFx remote (StationClient).
	Model attributes: Hits, HitsMax, Kind ("stone" / "wood"), State ("Locked", "Opening", "Open"), Owner (UserId).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")
local CollectionService = game:GetService("CollectionService")

local Biomes = require(ReplicatedStorage:WaitForChild("Biomes"))
local QuotaConfig = require(ReplicatedStorage:WaitForChild("QuotaConfig"))
local LootTools = require(ServerScriptService:WaitForChild("LootTools"))

local CONFIG = QuotaConfig.COFFIN
local TAG = "Coffin"
local OPEN_TIME = 1.5 -- seconds from the last blow to the loot lying there (the lid bursting: StationClient)
local SIZE = Vector3.new(4.4, 3.3, 8.2)

local CoffinService = {}
local rng = Random.new()
local kit = ServerStorage:WaitForChild("StationKit")

local fx = ReplicatedStorage:FindFirstChild("CoffinFx") or Instance.new("RemoteEvent")
fx.Name = "CoffinFx"
fx.Parent = ReplicatedStorage

-- a locked coffin standing at `cf` (long along its Z). pieces = { { id, value } }
local function build(parent, cf, pieces, owner)
	local name = CONFIG.models[rng:NextInteger(1, #CONFIG.models)]
	local m = kit:WaitForChild(name):Clone()
	m.Name = "Coffin"
	m:PivotTo(cf)
	-- what you bump into and what the prompt hangs off
	local block = Instance.new("Part")
	block.Name = "Block"
	block.Size = SIZE
	block.CFrame = cf * CFrame.new(0, SIZE.Y / 2, 0)
	block.Transparency = 1
	block.Anchored = true
	block.Parent = m
	m:SetAttribute("Hits", 0)
	m:SetAttribute("HitsMax", CONFIG.hits)
	m:SetAttribute("Kind", name == "CoffinStone" and "stone" or "wood")
	m:SetAttribute("State", "Locked")
	m:SetAttribute("Pieces", #pieces)
	if owner then
		m:SetAttribute("Owner", owner.UserId)
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "BreakPrompt"
	prompt.ObjectText = owner and (owner.DisplayName .. "'s coffin") or "Locked coffin"
	prompt.ActionText = "Break open"
	prompt:SetAttribute("AxePrompt", "Break open") -- (SpinetinglerAxe: E swings the axe)
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
	prompt.MaxActivationDistance = CONFIG.reach - 1
	prompt.RequiresLineOfSight = false
	prompt.Parent = block
	m.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	CollectionService:AddTag(m, TAG)
	m.Parent = parent

	CoffinService._pieces[m] = pieces
	m.Destroying:Connect(function()
		CoffinService._pieces[m] = nil
	end)
	return m
end
CoffinService._pieces = {} -- [model] = { { id, value } }, until it's open

local function roll(n, room, kinds)
	local list = {}
	for i = 1, n do
		local id = QuotaConfig.pickLoot(rng, kinds and kinds[(i - 1) % #kinds + 1])
		table.insert(list, { id = id, value = QuotaConfig.valueOf(id, room) })
	end
	return list
end

-- the lid is off: the pieces lie on the rubble inside
local function spill(m)
	local pieces = CoffinService._pieces[m] or {}
	CoffinService._pieces[m] = nil
	for _, p in ipairs(m:GetChildren()) do
		if p.Name:sub(1, 3) == "Lid" or p.Name:sub(1, 5) == "Chain" or p.Name:sub(1, 4) == "Lock" then
			p:Destroy()
		end
	end
	local block = m:FindFirstChild("Block")
	if block then
		block.Size = Vector3.new(SIZE.X, 2.3, SIZE.Z)
		block.CFrame = m:GetPivot() * CFrame.new(0, 1.15, 0)
		block.CanQuery = false
	end
	local owner = m:GetAttribute("Owner")
	for i, piece in ipairs(pieces) do
		local z = (i - (#pieces + 1) / 2) * math.min(2, 6 / #pieces)
		local tool = LootTools.loot(piece.id, piece.value, m:GetPivot() * CFrame.new((i % 2 == 0 and 0.45 or -0.45), 0.95, z) * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0))
		tool.Handle.Anchored = true -- (it rests there until somebody takes it)
		tool:SetAttribute("ReservedFor", owner)
		tool.Parent = m.Parent
	end
	m:SetAttribute("State", "Open")
end

-- One axe blow on coffin `m` by `plr` (TombGenerator has checked the axe, the swing rate and that it was this
-- coffin). True if it counted.
function CoffinService.hit(plr, m)
	if typeof(m) ~= "Instance" or not m:IsDescendantOf(workspace) or m:GetAttribute("State") ~= "Locked" then
		return false
	end
	local owner = m:GetAttribute("Owner")
	if owner and owner ~= plr.UserId then
		fx:FireClient(plr, "notyours", m)
		return false
	end
	local hrp = plr.Character and plr.Character:FindFirstChild("HumanoidRootPart")
	if not hrp or (hrp.Position - m:GetPivot().Position).Magnitude > CONFIG.reach + 4 then
		return false
	end
	local n = m:GetAttribute("Hits") + 1
	m:SetAttribute("Hits", n)
	if n < CONFIG.hits then
		fx:FireAllClients("hit", m, n, plr.UserId)
		return true
	end
	m:SetAttribute("State", "Opening")
	CollectionService:RemoveTag(m, TAG)
	local prompt = m:FindFirstChild("BreakPrompt", true)
	if prompt then
		prompt:Destroy()
	end
	fx:FireAllClients("break", m, n, plr.UserId)
	task.delay(OPEN_TIME, function()
		if m.Parent then
			spill(m)
		end
	end)
	return true
end

--// THE STREET ------------------------------------------------------
-- `plr`'s own coffin at `cf`: always exactly lobbyPieces pieces, one of them jewellery and one a fossil
function CoffinService.lobby(plr, parent, cf)
	local m = build(parent, cf, roll(CONFIG.lobbyPieces, 1, { "Ancient Jewellery", "Ancient Fossil" }), plr)
	-- (the street is dark: a little warm light so you can find yours and see what's in it)
	local at = Instance.new("Attachment")
	at.Position = Vector3.new(0, 4.5, 0)
	at.Parent = m.PrimaryPart
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 186, 112)
	light.Range = 13
	light.Brightness = 1.1
	light.Parent = at
	return m
end

--// THE TOMBS -------------------------------------------------------
local nextRoom = rng:NextInteger(CONFIG.gap[1], CONFIG.gap[2])

-- maybe a coffin in tomb room `idx`, just built, lying in its alcove
function CoffinService.tryRoom(room, idx)
	if idx < nextRoom or Biomes.of(idx) ~= "Tomb" or Biomes.isCave(idx) or room.passage or not room.alcove then -- (no spare wall for an alcove: the next room gets it)
		return nil
	end
	-- (room.alcove: the foot of the wall, +Z into the room; its stone bed is 0.64 high)
	local cf = room.alcove * CFrame.new(0, 0.64, -0.1) * CFrame.Angles(0, math.rad(90), 0)
	nextRoom = idx + rng:NextInteger(CONFIG.gap[1], CONFIG.gap[2])
	local n = QuotaConfig.coffinPieces(math.max(1, #Players:GetPlayers()), rng:NextNumber(), rng:NextNumber())
	local m = build(room.model, cf, roll(n, idx), nil)
	print(("[Coffins] room %d: %s, %d piece(s)"):format(idx, m:GetAttribute("Kind"), n))
	return m
end

return CoffinService
