--[[
	SPINETINGLER - Equipment (server): what you own, what you bring, and the flask, camera and teddy bear
	------------------------------------------------------------
	ModuleScript in ServerScriptService (the game). It replaced the modifications. Every number is in
	ReplicatedStorage.EquipmentConfig; ShopService sells it; the profile saves it:
	  data.gear   { [id] = tier or how many }      data.bring  { [id] = true }: what goes with you from the cabinets
	Published as player attributes: GearBackpack, GearFlash, GearKit, GearAxe, GearSatchel, GearFlask, GearCamera,
	GearTeddy, and Bring ("flask,camera").

	In the headquarters the things you bring are tools in your backpack already (take or put back freely).
	depart() makes it final: from then on the bear is really spent, and only comes back if you carry it out.

	USING THINGS: a tool's own Activated event, checked here. The tool's attributes tell every screen what to
	play (ItemFxClient): UseT / UseEnd = the server times this use began and ends.
	  Flask   Water, WaterMax          the drink itself: player attribute DrinkAt (SpinetinglerSprint gives the stamina)
	  Camera  Film                     the client sends where it's looking (remote TakePhoto); we work out what's in it

	ServerStorage.CreatureNoise (player, position, radius) is made here: the creatures listen to it.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")
local CollectionService = game:GetService("CollectionService")

local noise = ServerStorage:FindFirstChild("CreatureNoise") or Instance.new("BindableEvent")
noise.Name = "CreatureNoise"
noise.Parent = ServerStorage

local Config = require(ReplicatedStorage:WaitForChild("EquipmentConfig"))
local ObjectiveConfig = require(ReplicatedStorage:WaitForChild("ObjectiveConfig"))
local Profile = require(ServerScriptService:WaitForChild("PlayerProfile"))
local LootTools = require(ServerScriptService:WaitForChild("LootTools"))
local InventoryService = require(ServerScriptService:WaitForChild("InventoryService"))
local ObjectiveService = require(ServerScriptService:WaitForChild("ObjectiveService"))

local EquipmentService = {}

local photoRemote = ReplicatedStorage:FindFirstChild("TakePhoto") or Instance.new("RemoteEvent")
photoRemote.Name = "TakePhoto" -- client -> server: (look Vector3). server -> client: (kind or nil, FUNDS it's worth)
photoRemote.Parent = ReplicatedStorage

local function now()
	return workspace:GetServerTimeNow()
end

--// WHAT YOU OWN ------------------------------------------------
-- the profile's gear, cleaned up: every id a whole number between what you start with and the most there is
function EquipmentService.gear(d)
	if type(d.gear) ~= "table" then
		d.gear = {}
	end
	for _, def in ipairs(Config.SHOP) do
		if def.kind == "gear" or def.kind == "stock" then
			local low = def.from or 0
			local v = d.gear[def.id]
			d.gear[def.id] = (type(v) == "number" and v == v) and math.clamp(math.floor(v), low, Config.top(def)) or low
		end
	end
	return d.gear
end

local function bring(d)
	if type(d.bring) ~= "table" then
		d.bring = {}
	end
	return d.bring
end

-- may they take this from its cabinet? theirs, or a camera on loan when an objective needs photographs
local function available(id, g)
	return g[id] > 0 or (id == "camera" and ObjectiveService.needsCamera())
end

function EquipmentService.publish(plr, d)
	local g, b, list = EquipmentService.gear(d), bring(d), {}
	for _, def in ipairs(Config.SHOP) do
		if def.attr then
			plr:SetAttribute(def.attr, g[def.id])
			if def.carry and b[def.id] == true and available(def.id, g) then
				table.insert(list, def.id)
			end
		end
	end
	plr:SetAttribute("Bring", table.concat(list, ","))
end

--// THE TOOLS ----------------------------------------------------
-- up, in a body and with `tool` in their hands
local function user(tool)
	local plr = Players:GetPlayerFromCharacter(tool.Parent)
	local char = plr and plr.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if hum and hrp and hum.Health > 0 and not char:GetAttribute("Downed") and not char:GetAttribute("Hiding") then
		return plr, char, hrp
	end
	return nil
end

local BUILD = {}

function BUILD.flask()
	local F = Config.FLASK
	local tool = LootTools.gear("GearFlask", "Flask", 1.1)
	tool:SetAttribute("Water", F.water)
	tool:SetAttribute("WaterMax", F.water)
	local last = -math.huge
	tool.Activated:Connect(function()
		local plr = user(tool)
		local left = tool:GetAttribute("Water")
		if not plr or left < 1 or os.clock() - last < F.gap then
			return
		end
		last = os.clock()
		tool:SetAttribute("Water", left - 1)
		tool:SetAttribute("UseEnd", now() + 1.6)
		tool:SetAttribute("UseT", now())
		plr:SetAttribute("DrinkAt", now())
	end)
	return tool
end

function BUILD.camera(_, owned)
	local tool = LootTools.gear("GearCamera", "Camera", 1.2)
	tool:SetAttribute("Film", owned and Config.CAMERA.film or Config.CAMERA.loan)
	return tool
end

function BUILD.teddy(plr)
	local tool = LootTools.gear("GearTeddy", "Teddy Bear", 1.3)
	tool:SetAttribute("OwnerId", plr.UserId) -- (it only pays the one who brought it)
	return tool
end

local issued = {} -- [player] = { [id] = tool }: what they took from the cabinets
local departed = {} -- [player] = true once the expedition has started

local function held(plr, tool)
	return tool.Parent ~= nil and (tool.Parent == plr.Character or tool.Parent:IsA("Backpack") and tool.Parent.Parent == plr)
end

-- puts what they chose to bring in their backpack (only in the headquarters; safe to call again)
function EquipmentService.issue(plr)
	if departed[plr] then
		return
	end
	local d = Profile.get(plr)
	local backpack = plr:FindFirstChildOfClass("Backpack")
	if not (d and backpack) or departed[plr] then
		return
	end
	local mine = issued[plr] or {}
	issued[plr] = mine
	local g, b = EquipmentService.gear(d), bring(d)
	for _, def in ipairs(Config.SHOP) do
		if def.carry then
			local want = b[def.id] == true and available(def.id, g)
			local tool = mine[def.id]
			if tool and (not want or not tool.Parent) then
				tool:Destroy()
				mine[def.id], tool = nil, nil
			end
			if want and not tool then
				if InventoryService.isFull(plr) then
					b[def.id] = nil -- (no slot for it: it stays in the cabinet)
				else
					tool = BUILD[def.id](plr, g[def.id] > 0)
					tool:SetAttribute("GearId", def.id)
					mine[def.id] = tool
					tool.Parent = backpack
				end
			end
		end
	end
	EquipmentService.publish(plr, d)
end

-- take `id` along, or leave it behind. Returns true, or false and a notice
function EquipmentService.toggle(plr, id)
	local def = type(id) == "string" and Config.byId[id]
	local d = Profile.get(plr)
	if not (def and def.carry and d) or departed[plr] then
		return false
	end
	if not available(id, EquipmentService.gear(d)) then
		return false, "YOU DON'T OWN ONE: THE QUARTERMASTER SELLS THEM"
	end
	local b = bring(d)
	if not b[id] and InventoryService.isFull(plr) then
		return false, "NO ROOM: PUT SOMETHING BACK FIRST"
	end
	b[id] = not b[id] or nil
	EquipmentService.issue(plr)
	return true
end

-- the expedition starts: what's in their backpack is final, and the bear is gone unless it comes back out
function EquipmentService.depart(plr)
	if departed[plr] then
		return
	end
	departed[plr] = true
	local bear = (issued[plr] or {}).teddy
	local d = Profile.get(plr)
	if d and bear and bear.Parent then
		local g = EquipmentService.gear(d)
		g.teddy = math.max(0, g.teddy - 1)
		EquipmentService.publish(plr, d)
		task.spawn(Profile.save, plr)
	end
end

-- they got out: their own bear, if they're carrying it, goes back in the cabinet. Returns the bonus it pays
function EquipmentService.bearHome(plr)
	local bear = (issued[plr] or {}).teddy
	if not (departed[plr] and bear and held(plr, bear) and bear:GetAttribute("OwnerId") == plr.UserId) then
		return 0
	end
	issued[plr].teddy = nil
	bear:Destroy()
	local d = Profile.get(plr)
	if d then
		local g = EquipmentService.gear(d)
		g.teddy = math.min(Config.byId.teddy.max, g.teddy + 1)
		EquipmentService.publish(plr, d)
	end
	return Config.TEDDY_BONUS
end

-- fills every flask they carry. Returns true if there was one to fill
function EquipmentService.refill(plr)
	local did = false
	for _, t in ipairs(InventoryService.tools(plr)) do
		local max = t:GetAttribute("WaterMax")
		if max and t:GetAttribute("Water") < max then
			t:SetAttribute("Water", max)
			did = true
		end
	end
	return did
end

--// PHOTOGRAPHS -------------------------------------------------
-- the middle of a tagged creature or prop, whatever kind of instance carries the tag
local function middle(inst)
	if inst:IsA("Model") then
		return (inst:GetBoundingBox()).Position
	elseif inst:IsA("BasePart") then
		return inst.Position
	end
	return nil
end

-- what a photograph taken from `eye` along `look` shows: the kind closest to the middle of the picture, or nil
function EquipmentService.subject(eye, look, char)
	local C = Config.CAMERA
	local best, bestAngle, bestInst = nil, math.rad(C.cone), nil
	for kind, def in pairs(ObjectiveConfig.PHOTOS) do
		for _, inst in ipairs(CollectionService:GetTagged(def.tag)) do
			local at = inst:IsDescendantOf(workspace) and middle(inst)
			local to = at and at - eye
			if to and to.Magnitude <= C.range and to.Magnitude > 0.5 then
				local angle = math.acos(math.clamp(to.Unit:Dot(look), -1, 1))
				if angle < bestAngle then
					local params = RaycastParams.new()
					params.FilterType = Enum.RaycastFilterType.Exclude
					params.FilterDescendantsInstances = { char, inst }
					params.RespectCanCollide = true
					-- (stopping short of it: its own colliders, or the wall it's coming out of, don't hide it)
					if not workspace:Raycast(eye, to.Unit * math.max(0, to.Magnitude - 3), params) then
						best, bestAngle, bestInst = kind, angle, inst
					end
				end
			end
		end
	end
	return best, bestInst
end

local photos = {} -- [player] = { [kind] = FUNDS }: the best of each kind, paid if they get out
local lastPhoto = {}

photoRemote.OnServerEvent:Connect(function(plr, look)
	local C = Config.CAMERA
	if typeof(look) ~= "Vector3" or look.Magnitude ~= look.Magnitude or look.Magnitude < 0.5 or look.Magnitude > 1.5
		or os.clock() - (lastPhoto[plr] or -math.huge) < C.gap then
		return
	end
	local tool = plr.Character and plr.Character:FindFirstChildOfClass("Tool")
	local film = tool and tool:GetAttribute("GearId") == "camera" and tool:GetAttribute("Film")
	local _, char, hrp = nil, nil, nil
	if film and film > 0 then
		_, char, hrp = user(tool)
	end
	if not char then
		return
	end
	look = look.Unit
	-- (you can only photograph what your body is facing: the body follows the camera in first person)
	local flat, facing = Vector3.new(look.X, 0, look.Z), hrp.CFrame.LookVector
	if flat.Magnitude > 0.35 and flat.Unit:Dot(Vector3.new(facing.X, 0, facing.Z).Unit) < 0.2 then
		return
	end
	lastPhoto[plr] = os.clock()
	tool:SetAttribute("Film", film - 1)
	tool:SetAttribute("UseEnd", now() + 1)
	tool:SetAttribute("UseT", now())
	local head = char:FindFirstChild("Head") or hrp
	local kind = EquipmentService.subject(head.Position, look, char)
	local worth = 0
	if kind then
		photos[plr] = photos[plr] or {}
		if not photos[plr][kind] then
			worth = ObjectiveConfig.PHOTOS[kind].value
			photos[plr][kind] = worth
		end
		ObjectiveService.advance("photo", kind, plr)
	end
	photoRemote:FireClient(plr, kind, worth)
	noise:Fire(plr, hrp.Position, C.noise)
	local blind = ServerStorage:FindFirstChild("BruteFlare") -- (BruteAI: only while it's hunting)
	if blind then
		task.spawn(blind.Invoke, blind, plr, head.Position, C.blind)
	end
end)

-- what their photographs are worth: total FUNDS, and how many
function EquipmentService.photos(plr)
	local total, n = 0, 0
	for _, v in pairs(photos[plr] or {}) do
		total += v
		n += 1
	end
	return total, n
end

--// JOINING AND LEAVING -------------------------------------------
local function onPlayer(plr)
	task.spawn(function()
		local d = Profile.get(plr) -- (waits for the profile to load)
		if d and plr.Parent == Players then
			EquipmentService.publish(plr, d)
		end
	end)
end
Players.PlayerAdded:Connect(onPlayer)
for _, plr in ipairs(Players:GetPlayers()) do
	onPlayer(plr)
end
Players.PlayerRemoving:Connect(function(plr)
	task.defer(function()
		issued[plr], departed[plr], photos[plr], lastPhoto[plr] = nil, nil, nil, nil
	end)
end)

return EquipmentService
