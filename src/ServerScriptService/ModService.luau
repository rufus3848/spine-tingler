--[[
	SPINETINGLER - Modifications in a run (server)
	------------------------------------------------------------
	ModuleScript in ServerScriptService (the game). Required by SpinetinglerRevive, which shows it every
	drop in a player's health (ModService.absorb: the Left Arm's Defensive Blocks) after the axe guard
	and before the Brawler's guard. All numbers are in ReplicatedStorage.ModificationConfig.

	When a player's profile loads, the two paths in their loadout are switched on: player attributes
	  Mod_<path>    the tier they own of an equipped path (ModificationConfig.equippedTier reads it)
	  ModSlot1/2    which path's ability is on slot 1 / 2
	  ModReady1/2   server time the slot's ability is ready again
	  ModBlocks     Defensive Blocks left this run
	  ModCharges    boost charges, ModChargeAt: server time the next one comes back (0 = full)
	The client (ModClient) only ASKS for an ability (remote ModAbility: slot, look direction); this
	script checks the slot, the tier, the recharge and that you're up, then does it. Stamina lives on
	the client (SpinetinglerSprint), so the oxygen tank and the boost are approved here and carried out
	there (player attributes OxygenUsed / BoostAt).

	Creatures hear things through ServerStorage.CreatureNoise (BindableEvent: player, position, radius),
	fired by the Creature Tracker. Fire from the Molotov / Incendiary Grenade is a part tagged FireBlock
	(attributes Radius, Until) with a PathfindingModifier labelled "ModFire"; BruteAI routes around it
	and won't walk through it.

	Studio only: ServerStorage.AdminMods:Invoke(player, { legs = 3, chest = 2 }) equips those tiers for
	testing (nothing is saved).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")
local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")
local Debris = game:GetService("Debris")

local Config = require(ReplicatedStorage:WaitForChild("ModificationConfig"))
local Profile = require(ServerScriptService:WaitForChild("PlayerProfile"))

--// CONFIG ------------------------------------------------------
local BLOCK_MIN_HIT = 8 -- smaller drops (damage over time) never use up a block
local BLOCK_GRACE = 0.5 -- seconds after a block in which the rest of the same attack is ignored too
local BLOCK_IGNORES = { Demon = true, Dig = true, Host = true } -- kills that are a whole sequence
local THROW_SPEED = 48 -- studs/second the canister leaves your hand at
local THROW_LIFT = 14
local THROW_GRAVITY = 80
local THROW_BOUNCE = 0.5 -- speed kept after each bounce
local THROW_MAX_TIME = 3.5
local TRACK_TAGS = { "Brute", "Fright", "Cultist", "Demon", "Dig", "Mimic", "Sakasama", "TheHost" }
local TRACK_TICK = { 0.75, 0.4 } -- seconds between tracker updates (tier 2, tier 3)
local ABILITY_GAP = 0.25 -- the fastest anyone may ask for an ability
--// END CONFIG --------------------------------------------------

local ModService = {}

local remote = Instance.new("RemoteEvent")
remote.Name = "ModAbility" -- client -> server: (slot 1|2, look Vector3)
remote.Parent = ReplicatedStorage
local event = Instance.new("RemoteEvent")
event.Name = "ModEvent" -- server -> clients: what happened, for sounds and effects
event.Parent = ReplicatedStorage
local noise = ServerStorage:FindFirstChild("CreatureNoise") or Instance.new("BindableEvent")
noise.Name = "CreatureNoise"
noise.Parent = ServerStorage

local fires = Instance.new("Folder")
fires.Name = "ModFires"
fires.Parent = workspace

local function now()
	return workspace:GetServerTimeNow()
end

local function alive(plr)
	local char = plr.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if hum and hrp and hum.Health > 0 and not char:GetAttribute("Downed") and not char:GetAttribute("Hiding") then
		return char, hum, hrp
	end
	return nil
end

--// EQUIPPING ---------------------------------------------------
local function clearMods(plr)
	for _, p in ipairs(Config.PATHS) do
		plr:SetAttribute("Mod_" .. p.id, nil)
	end
	for _, a in ipairs({ "ModSlot1", "ModSlot2", "ModReady1", "ModReady2", "ModBlocks", "ModCharges", "ModChargeAt" }) do
		plr:SetAttribute(a, nil)
	end
end

-- tiers = { [pathId] = tier } in slot order `order`
local function equip(plr, order, tiers)
	clearMods(plr)
	for slot, id in ipairs(order) do
		local t = tiers[id] or 0
		if t > 0 and Config.byId[id] and slot <= Config.MAX_EQUIPPED then
			plr:SetAttribute("Mod_" .. id, t)
			plr:SetAttribute("ModSlot" .. slot, id)
			plr:SetAttribute("ModReady" .. slot, 0)
		end
	end
	local armL = Config.equippedTier(plr, "armL")
	if armL >= 1 then
		plr:SetAttribute("ModBlocks", Config.byId.armL.tiers[1].blocks)
	end
	local legs = Config.equippedTier(plr, "legs")
	local boost = Config.activeTier("legs", legs)
	if boost then
		plr:SetAttribute("ModCharges", boost.charges)
		plr:SetAttribute("ModChargeAt", 0)
	end
end

local function loadMods(plr)
	local d = Profile.get(plr)
	if not d or not plr.Parent then
		return
	end
	equip(plr, d.loadout, d.mods)
end

Players.PlayerAdded:Connect(loadMods)
for _, plr in ipairs(Players:GetPlayers()) do
	task.spawn(loadMods, plr)
end

-- re-equips the player's loadout from their profile (StagingService calls it after a GEAR change)
function ModService.reload(plr)
	loadMods(plr)
end

--// NOISE AND FIRE (what the creatures react to) ----------------------
local function makeNoise(plr, pos, radius)
	noise:Fire(plr, pos, radius)
end

local function ignite(pos, def, plr)
	local r = def.radius
	local zone = Instance.new("Part")
	zone.Name = "FireZone"
	zone.Shape = Enum.PartType.Cylinder
	zone.Size = Vector3.new(7, r * 2, r * 2)
	zone.CFrame = CFrame.new(pos + Vector3.new(0, 3, 0)) * CFrame.Angles(0, 0, math.rad(90))
	zone.Transparency = 1
	zone.Anchored = true
	zone.CanCollide = false
	zone.CanQuery = false
	zone.CanTouch = false
	zone:SetAttribute("Radius", r)
	zone:SetAttribute("Until", now() + def.fire)
	zone:SetAttribute("Burn", def.fire)
	local mod = Instance.new("PathfindingModifier")
	mod.Label = "ModFire" -- (BruteAI's path costs say it can't go through this)
	mod.PassThrough = false
	mod.Parent = zone
	zone.Parent = fires
	CollectionService:AddTag(zone, "FireBlock")
	Debris:AddItem(zone, def.fire + 0.2)
	event:FireAllClients("fire", plr, pos, r, def.fire)
	-- the burn is loud: anything close hears it (and sees it) but it is the fire it stops at
	makeNoise(plr, pos, 40)
end

-- The canister's flight, worked out in one go: straight on, falling, bouncing off walls and floors
-- twice, then landing on the next floor it reaches. Returns the points (every 1/30 s) and where it lands.
local function simulateThrow(origin, dir, ignore)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	local pos, vel = origin, dir * THROW_SPEED + Vector3.new(0, THROW_LIFT, 0)
	local points = { pos }
	local bounces, t, dt = 0, 0, 1 / 30
	while t < THROW_MAX_TIME do
		t += dt
		local nextVel = vel - Vector3.new(0, THROW_GRAVITY * dt, 0)
		local step = (vel + nextVel) * 0.5 * dt
		local hit = workspace:Raycast(pos, step, params)
		if hit then
			pos = hit.Position + hit.Normal * 0.15
			table.insert(points, pos)
			if bounces >= 2 and hit.Normal.Y > 0.55 then
				return points, hit.Position
			end
			bounces += 1
			vel = (nextVel - 2 * nextVel:Dot(hit.Normal) * hit.Normal) * THROW_BOUNCE
			if hit.Normal.Y > 0.55 and vel.Magnitude < 6 then
				return points, hit.Position -- (lost its bounce: it lands here)
			end
		else
			pos += step
			vel = nextVel
			table.insert(points, pos)
		end
	end
	local down = workspace:Raycast(pos, Vector3.new(0, -30, 0), params)
	return points, down and down.Position or pos
end

--// THE ABILITIES -------------------------------------------------
-- each returns true if it happened (then the recharge starts)
local ABILITIES = {}

ABILITIES.chest = function(plr, char, _, hrp, def)
	plr:SetAttribute("OxygenUsed", now()) -- (SpinetinglerSprint refills your stamina)
	event:FireAllClients("oxygen", plr, hrp.Position, def == Config.byId.chest.tiers[3])
	return true
end

local tracking = {} -- [player] = token of the live scan
ABILITIES.head = function(plr, _, _, hrp, def, tier)
	local token = {}
	tracking[plr] = token
	makeNoise(plr, hrp.Position, def.noise) -- (the downside: the pulse can be heard)
	event:FireAllClients("ping", plr, hrp.Position, def.noise)
	task.spawn(function()
		local stop = os.clock() + def.duration
		local tick = TRACK_TICK[tier == 3 and 2 or 1]
		while tracking[plr] == token and os.clock() < stop and plr.Parent do
			local _, _, me = alive(plr)
			if not me then
				break
			end
			local found = {}
			local function add(kind, pos)
				local d = (pos - me.Position).Magnitude
				if d <= def.range then
					table.insert(found, { kind, pos })
				end
			end
			for _, tag in ipairs(TRACK_TAGS) do
				for _, m in ipairs(CollectionService:GetTagged(tag)) do
					if m:IsDescendantOf(workspace) then
						local pos = m:IsA("BasePart") and m.Position or (m:IsA("Model") and m:GetPivot().Position)
						if pos then
							add(tag, pos)
						end
					end
				end
			end
			local crawler = workspace:FindFirstChild("WallCrawler")
			if crawler and crawler:IsA("Model") and crawler:GetAttribute("State") and crawler:GetAttribute("State") ~= "Idle" then
				add("WallCrawler", crawler:GetPivot().Position)
			end
			event:FireClient(plr, "track", plr, found, stop - os.clock(), def.range)
			task.wait(tick)
		end
		if tracking[plr] == token then
			tracking[plr] = nil
			event:FireClient(plr, "track", plr, nil, 0, def.range)
		end
	end)
	return true
end

ABILITIES.armR = function(plr, char, _, hrp, def, _, look)
	local head = char:FindFirstChild("Head") or hrp
	local ignore = { fires }
	for _, p in ipairs(Players:GetPlayers()) do
		if p.Character then
			table.insert(ignore, p.Character)
		end
	end
	local origin = head.Position + look * 1.2 + hrp.CFrame.RightVector * 0.6
	local points, landAt = simulateThrow(origin, look, ignore)
	local flight = (#points - 1) / 30
	event:FireAllClients("throw", plr, points, def.fire >= 3)
	task.delay(flight, function()
		ignite(landAt, def, plr)
	end)
	return true
end

local healing = {} -- [player] = token
ABILITIES.armL = function(plr, char, hum, hrp, def, tier)
	local area = tier >= 3
	local token = {}
	healing[plr] = token
	event:FireAllClients("heal", plr, hrp.Position, area, def.duration, def.radius)
	task.spawn(function()
		local given = {} -- [player] = health given so far
		local t0 = os.clock()
		local last = t0
		while healing[plr] == token and os.clock() - t0 < def.duration do
			task.wait(0.1)
			local nowC = os.clock()
			local dt = math.min(nowC - last, 0.25)
			last = nowC
			local _, _, centre = alive(plr)
			if not centre then
				break -- (you went down: it stops)
			end
			local who = { plr }
			if area then
				for _, other in ipairs(Players:GetPlayers()) do
					local _, _, oh = alive(other)
					if other ~= plr and oh and (oh.Position - centre.Position).Magnitude <= def.radius then
						table.insert(who, other)
					end
				end
			end
			for _, p in ipairs(who) do
				local _, h = alive(p)
				local left = def.cap - (given[p] or 0)
				if h and left > 0 and h.Health < h.MaxHealth then
					local amount = math.min(def.rate * dt, left, h.MaxHealth - h.Health)
					h.Health += amount
					given[p] = (given[p] or 0) + amount
				end
			end
		end
		if healing[plr] == token then
			healing[plr] = nil
		end
	end)
	return true
end

ABILITIES.legs = function(plr)
	plr:SetAttribute("BoostAt", now()) -- (SpinetinglerSprint launches you)
	local _, _, hrp = alive(plr)
	event:FireAllClients("boost", plr, hrp and hrp.Position)
	return true
end

--// THE REMOTE ----------------------------------------------------
local lastAsk = {}
remote.OnServerEvent:Connect(function(plr, slot, look)
	local t = os.clock()
	if t - (lastAsk[plr] or 0) < ABILITY_GAP then
		return
	end
	lastAsk[plr] = t
	if slot ~= 1 and slot ~= 2 then
		return
	end
	local id = plr:GetAttribute("ModSlot" .. slot)
	local path = typeof(id) == "string" and Config.byId[id]
	if not path then
		return
	end
	local def, tier = Config.activeTier(id, Config.equippedTier(plr, id))
	if not def then
		return -- (only passive tiers owned: nothing on this key)
	end
	local char, hum, hrp = alive(plr)
	if not char then
		return
	end
	-- the look direction is only used to aim a throw: a unit vector, or the way the body faces
	if typeof(look) ~= "Vector3" or look.Magnitude ~= look.Magnitude or look.Magnitude < 0.5 or look.Magnitude > 1.5 then
		look = hrp.CFrame.LookVector
	end
	look = look.Unit
	local n = now()
	if id == "legs" then
		local charges = plr:GetAttribute("ModCharges") or 0
		if charges <= 0 then
			return
		end
		if ABILITIES.legs(plr, char, hum, hrp, def, tier, look) then
			plr:SetAttribute("ModCharges", charges - 1)
			if (plr:GetAttribute("ModChargeAt") or 0) <= 0 then
				plr:SetAttribute("ModChargeAt", n + def.cooldown)
			end
		end
		return
	end
	if n < (plr:GetAttribute("ModReady" .. slot) or 0) then
		return
	end
	if ABILITIES[id](plr, char, hum, hrp, def, tier, look) then
		plr:SetAttribute("ModReady" .. slot, n + def.cooldown)
	end
end)

-- boost charges come back one at a time
task.spawn(function()
	while true do
		task.wait(0.25)
		local n = now()
		for _, plr in ipairs(Players:GetPlayers()) do
			local def = Config.activeTier("legs", Config.equippedTier(plr, "legs"))
			local at = plr:GetAttribute("ModChargeAt") or 0
			if def and at > 0 and n >= at then
				local charges = math.min(def.charges, (plr:GetAttribute("ModCharges") or 0) + 1)
				plr:SetAttribute("ModCharges", charges)
				plr:SetAttribute("ModChargeAt", charges < def.charges and n + def.cooldown or 0)
			end
		end
	end
end)

Players.PlayerRemoving:Connect(function(plr)
	lastAsk[plr], tracking[plr], healing[plr] = nil, nil, nil
end)

--// DEFENSIVE BLOCKS (called by SpinetinglerRevive on every drop in health) ----
local blockedAt = {}
function ModService.absorb(plr, char, hum, before, health)
	local left = plr:GetAttribute("ModBlocks") or 0
	if Config.equippedTier(plr, "armL") < 1 or char:GetAttribute("AllowDeath") then
		return false
	end
	if os.clock() - (blockedAt[plr] or -math.huge) < BLOCK_GRACE then
		hum.Health = before -- (the rest of the attack that was just blocked)
		return true
	end
	local killer = char:GetAttribute("KilledBy")
	if left <= 0 or before - health < BLOCK_MIN_HIT or (killer and BLOCK_IGNORES[killer]) then
		return false
	end
	blockedAt[plr] = os.clock()
	plr:SetAttribute("ModBlocks", left - 1)
	hum.Health = before
	local hrp = char:FindFirstChild("HumanoidRootPart")
	event:FireAllClients("block", plr, hrp and hrp.Position, left - 1)
	return true
end

--// STUDIO TEST HOOK ------------------------------------------------
if RunService:IsStudio() then
	local admin = Instance.new("BindableFunction")
	admin.Name = "AdminMods"
	admin.OnInvoke = function(plr, tiers)
		local order = {}
		for _, p in ipairs(Config.PATHS) do
			if tiers[p.id] then
				table.insert(order, p.id)
			end
		end
		equip(plr, order, tiers)
		return order
	end
	admin.Parent = ServerStorage
end

return ModService
