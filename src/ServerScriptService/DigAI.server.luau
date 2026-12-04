--[[
	SPINETINGLER - Dig
	------------------------------------------------------------
	SETUP: Script in ServerScriptService (the game). Needs ReplicatedStorage >
	DigModel (ModuleScript) and StarterPlayerScripts > DigClient (LocalScript).

	Only in the caves. Now and then the dirt in front of you bursts open and Dig
	climbs out, as tall as the tunnel, and stands there watching you.
	Walk up to it and it jumps you: mouth wide, one slash, dead.
	Wait WATCH seconds and it burrows back into the soil and leaves you alone.

	Remote (made here, in ReplicatedStorage):
	  DigScare (server -> client) "it is coming for you"
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")

local DigModel = require(ReplicatedStorage:WaitForChild("DigModel"))
local T = DigModel.TIMING

--// CONFIG ------------------------------------------------------
local FIRST_WAIT = { 8, 20 } -- seconds in a cave before the first one can come
local BETWEEN = { 25, 50 } -- seconds between appearances (per player)
local AHEAD = { 34, 38, 30, 40, 26, 22 } -- studs in front of you it tries to burst out (closer only if the tunnel bends)
local TRIGGER = 9 -- walk closer than this (studs) and it goes for you
local MIN_HEIGHT, MAX_HEIGHT = 9, 24 -- it fills the tunnel, within these limits
local DIRT_SOUND = "rbxassetid://9118770347"
local THUD_SOUND = "rbxassetid://9120950231"
local SNIFF_SOUND = "rbxassetid://80904932277803"
--// END CONFIG --------------------------------------------------

local scareRemote = ReplicatedStorage:FindFirstChild("DigScare") or Instance.new("RemoteEvent")
scareRemote.Name = "DigScare"
scareRemote.Parent = ReplicatedStorage

local rng = Random.new()
local rooms = workspace:WaitForChild("TombRooms")
local nextTry = {} -- [player] = when one may next appear for them
local busy = {} -- [player] = being attacked
local digs = {} -- [model] = { target = player }

local function alive(plr)
	local char = plr.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if hum and hrp and hum.Health > 0 then
		return char, hum, hrp
	end
	return nil
end

local function inCave(plr)
	local idx = plr:GetAttribute("TombRoom")
	local room = typeof(idx) == "number" and rooms:FindFirstChild("Room_" .. idx)
	return room and room:GetAttribute("RoomType") == "Dirt Tunnel" and room or nil
end

local function sound(id, parent, volume, speed, looped)
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = volume
	s.PlaybackSpeed = speed
	s.Looped = looped or false
	s.RollOffMode = Enum.RollOffMode.InverseTapered
	s.RollOffMinDistance = 8
	s.RollOffMaxDistance = 80
	s.Parent = parent
	s:Play()
	return s
end

-- dirt and stones thrown up where it breaks through (or sinks back)
local function dirtBurst(pos, H, amount)
	local holder = Instance.new("Part")
	holder.Name = "DigDirt"
	holder.Anchored = true
	holder.CanCollide = false
	holder.CanQuery = false
	holder.CanTouch = false
	holder.Transparency = 1
	holder.Size = Vector3.new(H * 0.4, 0.2, H * 0.4)
	holder.Position = pos
	holder.Parent = workspace
	for k, c in ipairs({ Color3.fromRGB(62, 46, 32), Color3.fromRGB(40, 32, 26) }) do
		local e = Instance.new("ParticleEmitter")
		e.Texture = "rbxasset://textures/particles/smoke_main.dds"
		e.Color = ColorSequence.new(c)
		e.LightInfluence = 1
		e.Size = NumberSequence.new(k == 1 and 1.1 or 0.35, 0.3)
		e.Lifetime = NumberRange.new(0.7, 1.4)
		e.Speed = NumberRange.new(16, 34)
		e.SpreadAngle = Vector2.new(35, 35)
		e.EmissionDirection = Enum.NormalId.Top
		e.Acceleration = Vector3.new(0, -70, 0)
		e.Rate = 0
		e.Parent = holder
		e:Emit(amount * (k == 1 and 1 or 0.6))
	end
	sound(DIRT_SOUND, holder, 2.2, 0.55)
	sound(THUD_SOUND, holder, 1.6, 0.6)
	Debris:AddItem(holder, 4)
end

-- lumps of dirt heaped round its feet while it stands there
local function mound(model, pos, H)
	for k = 1, 8 do
		local a = k / 8 * math.pi * 2 + rng:NextNumber(-0.3, 0.3)
		local d = rng:NextNumber(0.9, 1.6)
		local lump = Instance.new("Part")
		lump.Name = "Mound"
		lump.Shape = Enum.PartType.Ball
		lump.Size = Vector3.new(d, d, d) * H / 12
		lump.Material = Enum.Material.Ground
		lump.Color = Color3.fromRGB(58, 44, 32)
		lump.Anchored = true
		lump.CanCollide = false
		lump.CanQuery = false
		lump.CanTouch = false
		lump.Position = pos + Vector3.new(math.cos(a), -0.15, math.sin(a)) * H * 0.24
		lump.Parent = model
	end
end

local function setState(model, state)
	model:SetAttribute("State", state)
	model:SetAttribute("T0", workspace:GetServerTimeNow())
end

local function burrow(model)
	if not digs[model] or model:GetAttribute("State") == "Burrow" then
		return
	end
	setState(model, "Burrow")
	local root = model:GetAttribute("Root")
	local sniff = model.PrimaryPart and model.PrimaryPart:FindFirstChild("Sniff")
	if sniff then
		sniff:Stop()
	end
	dirtBurst(root.Position, model:GetAttribute("Height"), 25)
	task.delay(T.burrow + 0.2, function()
		digs[model] = nil
		model:Destroy()
	end)
end

-- tries to bring one up in the tunnel ahead of `plr`
local function trySpawn(plr, room)
	local char, hum, hrp = alive(plr)
	local head = char and char:FindFirstChild("Head")
	if not head then
		return false
	end
	local fwd = hum.MoveDirection.Magnitude > 0.1 and hum.MoveDirection or hrp.CFrame.LookVector
	fwd = Vector3.new(fwd.X, 0, fwd.Z)
	if fwd.Magnitude < 0.1 then
		return false
	end
	fwd = fwd.Unit

	local dirt = RaycastParams.new()
	dirt.FilterType = Enum.RaycastFilterType.Include
	dirt.FilterDescendantsInstances = { workspace.Terrain }
	-- straight ahead first, then further round (the tunnels bend)
	for _, turn in ipairs({ 0, 0.35, -0.35, 0.7, -0.7, 1.05, -1.05, 1.4, -1.4 }) do
		local dir = CFrame.Angles(0, turn, 0):VectorToWorldSpace(fwd)
		for _, d in ipairs(AHEAD) do
			local spot = hrp.Position + dir * d
			-- it has to be open tunnel all the way there, with floor and roof
			if not workspace:Raycast(head.Position, spot - head.Position, dirt) then
				local floor = workspace:Raycast(spot, Vector3.new(0, -10, 0), dirt)
				local roof = floor and workspace:Raycast(floor.Position + Vector3.new(0, 1, 0), Vector3.new(0, 40, 0), dirt)
				if floor and roof and floor.Normal.Y > 0.6 then
					local H = roof.Position.Y - floor.Position.Y - 0.3
					if H >= MIN_HEIGHT then
						H = math.min(H, MAX_HEIGHT)
						local base = floor.Position
						local toPlr = Vector3.new(hrp.Position.X - base.X, 0, hrp.Position.Z - base.Z)
						local rootCF = CFrame.lookAt(base, base + toPlr)
						local model = DigModel.build(H)
						model:SetAttribute("Root", rootCF)
						model:SetAttribute("Seed", rng:NextNumber(0, 1000))
						model:SetAttribute("Target", plr.UserId)
						setState(model, "Burst")
						DigModel.pose(model, rootCF, { rise = 0 })
						mound(model, base, H)
						CollectionService:AddTag(model, "Dig")
						model.Parent = room
						local sniff = sound(SNIFF_SOUND, model.PrimaryPart, 0.6, 0.55, true)
						sniff.Name = "Sniff"
						dirtBurst(base, H, 60)
						digs[model] = { target = plr }
						print(("[Dig] burst out %d studs in front of %s (%.1f studs tall)"):format(d, plr.Name, H))
						task.delay(T.burst, function()
							if model.Parent and model:GetAttribute("State") == "Burst" then
								setState(model, "Watch")
							end
						end)
						return true
					end
				end
			end
		end
	end
	return false
end

local function scare(plr, model)
	local char, hum, hrp = alive(plr)
	busy[plr] = true
	setState(model, "Scare")
	model:SetAttribute("Victim", hrp.Position)
	local sniff = model.PrimaryPart and model.PrimaryPart:FindFirstChild("Sniff")
	if sniff then
		sniff:Stop()
	end
	hrp.Anchored = true -- frozen where you stand
	char:SetAttribute("KilledBy", "Dig") -- (so the death screen doesn't show the brute instead)
	scareRemote:FireClient(plr, model)
	print("[Dig] got " .. plr.Name)

	task.wait(T.kill)
	if hum.Parent and hum.Health > 0 then
		hum.Health = 0 -- one slash
	end
	task.wait(0.3)
	if hrp.Parent then
		hrp.Anchored = false
	end
	busy[plr] = nil
	task.wait(1.2)
	if model.Parent then
		-- it burrows where the lunge left it (the same place DigModel.animate puts it)
		local root, H = model:GetAttribute("Root"), model:GetAttribute("Height")
		local victim = model:GetAttribute("Victim")
		local to = Vector3.new(victim.X - root.X, 0, victim.Z - root.Z)
		if to.Magnitude > 0.1 then
			model:SetAttribute("Root", CFrame.lookAt(root.Position, root.Position + to) + to.Unit * math.max(0, to.Magnitude - 0.3 * H))
		end
		burrow(model)
	end
end

Players.PlayerRemoving:Connect(function(plr)
	nextTry[plr] = nil
	busy[plr] = nil
end)

while true do
	task.wait(0.1)
	local now = os.clock()
	local running = ReplicatedStorage:GetAttribute("GameRunning")

	-- the ones already up: watching, waiting for someone to come close
	for model in pairs(digs) do
		local state = model:GetAttribute("State")
		if not model.Parent then
			digs[model] = nil
		elseif state == "Watch" or state == "Burst" then
			local root = model:GetAttribute("Root").Position
			local victim
			for _, plr in ipairs(Players:GetPlayers()) do
				local _, _, hrp = alive(plr)
				if hrp and not busy[plr] then
					local off = hrp.Position - root
					if Vector3.new(off.X, 0, off.Z).Magnitude < TRIGGER and math.abs(off.Y) < 12 then
						victim = plr
						break
					end
				end
			end
			if victim then
				task.spawn(scare, victim, model)
			elseif state == "Watch" and workspace:GetServerTimeNow() - model:GetAttribute("T0") >= T.watch then
				burrow(model) -- you kept your distance: it leaves you alone
			end
		end
	end

	-- now and then, one comes up in front of a player in the caves
	for _, plr in ipairs(Players:GetPlayers()) do
		local room = running and alive(plr) and not busy[plr] and inCave(plr)
		if not room then
			nextTry[plr] = nil
		elseif not nextTry[plr] then
			nextTry[plr] = now + rng:NextNumber(FIRST_WAIT[1], FIRST_WAIT[2])
		elseif now >= nextTry[plr] then
			local already = false
			for _, info in pairs(digs) do
				already = already or info.target == plr
			end
			if already then
				nextTry[plr] = now + 3
			elseif trySpawn(plr, room) then
				nextTry[plr] = now + rng:NextNumber(BETWEEN[1], BETWEEN[2])
			else
				nextTry[plr] = now + 1.5 -- no room for it here, try again shortly
			end
		end
	end
end
