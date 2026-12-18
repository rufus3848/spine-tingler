--[[
	SPINETINGLER - Dig
	------------------------------------------------------------
	SETUP: Script in ServerScriptService (the game). Needs ReplicatedStorage >
	DigModel (ModuleScript) and StarterPlayerScripts > DigClient (LocalScript).

	Only in the caves. Now and then you hear it first: a deep rumble and the grinding
	of claws through rock, coming closer under the floor, the ground shaking harder,
	dirt sifting down from the roof... then the floor in front of you bursts open and
	Dig claws its way out, as tall as the tunnel, and stands there watching you.
	Walk up to it and it jumps you: mouth wide, one slash, dead.
	Wait WATCH seconds and it tears its way back down into the floor and leaves you alone.
	(How long each part takes: DigModel.TIMING.)

	Remote (made here, in ReplicatedStorage):
	  DigScare (server -> client) "it is coming for you"
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")
local TweenService = game:GetService("TweenService")

local DigModel = require(ReplicatedStorage:WaitForChild("DigModel"))
local EntityIndex = require(game:GetService("ServerScriptService"):WaitForChild("EntityIndex"))
-- DIFFICULTY (ReplicatedStorage.DifficultyConfig): the waits before / between appearances (spawn) and
-- how close sets it off (detection). Its slash still kills on every tier. Read each time, never stored.
local Difficulty = require(ReplicatedStorage:WaitForChild("DifficultyConfig"))
local T = DigModel.TIMING

--// CONFIG ------------------------------------------------------
local FIRST_WAIT = { 8, 20 } -- seconds in a cave before the first one can come
local BETWEEN = { 25, 50 } -- seconds between appearances (one Dig at a time, for the whole server)
local AHEAD = { 34, 38, 30, 40, 26, 22 } -- studs in front of you it tries to burst out (closer only if the tunnel bends)
local TRIGGER = 9 -- walk closer than this (studs) and it goes for you
local MIN_HEIGHT, MAX_HEIGHT = 7, 24 -- it fills the tunnel, within these limits
-- the floor blowing open when it breaks out (dirt explosions: bang, blast, earth raining down)
local BURST_SOUNDS = { "rbxassetid://9114086455", "rbxassetid://9114086657", "rbxassetid://9114086583" }
local SNIFF_SOUND = "rbxassetid://80904932277803"
local CRUMBLE_SOUND = "rbxassetid://9113218938" -- rock and earth bursting apart (breaking out, digging in)
local CLAWING_SOUND = "rbxassetid://9120634046" -- claws gouging through wet dirt (looped while it digs)
local RUMBLE_SOUND = "rbxassetid://9112775181" -- the deep rumble of it tunnelling under you (looped)
local SWELL_SOUND = "rbxassetid://9113222895" -- a rumble that keeps getting stronger as it closes in
local APPROACH_FROM = 75 -- studs ahead of you the tunnelling sound starts (it then closes in to where it breaks out)
local LOUDNESS = 1 -- multiplies every Dig sound (dirt, rumble, clawing)
--// END CONFIG --------------------------------------------------

local scareRemote = ReplicatedStorage:FindFirstChild("DigScare") or Instance.new("RemoteEvent")
scareRemote.Name = "DigScare"
scareRemote.Parent = ReplicatedStorage

local rng = Random.new()
local rooms = workspace:WaitForChild("TombRooms")
local nextTry = {} -- [player] = when one may next appear for them
local nextAny = 0 -- when the next one may appear for anyone (there is only ever one Dig at a time)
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

-- Which way is onward (deeper into the caves) from where `plr` stands, whichever way they're
-- facing: toward the middle of their cave cell, then its exit, then on into the next cell.
local function flat(v)
	return Vector3.new(v.X, 0, v.Z)
end
local function onward(plr, at)
	local idx = plr:GetAttribute("TombRoom")
	local room = typeof(idx) == "number" and rooms:FindFirstChild("Room_" .. idx)
	local c, exit = room and room:GetAttribute("Center"), room and room:GetAttribute("ExitPos")
	if typeof(c) ~= "Vector3" or typeof(exit) ~= "Vector3" then
		return nil
	end
	local target
	if flat(at - c).Magnitude > 12 and flat(at - exit).Magnitude > flat(c - exit).Magnitude then
		target = c -- (still in the half before the middle)
	elseif flat(at - exit).Magnitude > 14 then
		target = exit
	else
		local nextRoom = rooms:FindFirstChild("Room_" .. (idx + 1))
		local nc = nextRoom and nextRoom:GetAttribute("Center")
		target = typeof(nc) == "Vector3" and nc or exit + flat(exit - c).Unit * 20
	end
	local d = flat(target - at)
	return d.Magnitude > 0.1 and d.Unit or nil
end

-- Which way it comes from: onward, unless the player has turned their back on that way; then it's the way
-- they're looking. It always breaks out in front of them, never behind.
local function ahead(plr, hrp)
	local look = flat(hrp.CFrame.LookVector)
	look = look.Magnitude > 0.1 and look.Unit or Vector3.new(0, 0, -1)
	local way = onward(plr, hrp.Position)
	return way and way:Dot(look) > 0.2 and way or look, look
end

local function sound(id, parent, volume, speed, looped)
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = volume * LOUDNESS
	s.PlaybackSpeed = speed
	s.Looped = looped or false
	s.RollOffMode = Enum.RollOffMode.InverseTapered
	s.RollOffMinDistance = 10
	s.RollOffMaxDistance = 140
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
	sound(BURST_SOUNDS[rng:NextInteger(1, #BURST_SOUNDS)], holder, 4, rng:NextNumber(0.85, 1))
	sound(BURST_SOUNDS[rng:NextInteger(1, #BURST_SOUNDS)], holder, 2.5, 0.6) -- (pitched down underneath: the weight of it)
	sound(CRUMBLE_SOUND, holder, 3, 1.1)
	Debris:AddItem(holder, 8)
end

-- a fountain of dirt out of the hole for `duration` seconds while it digs, with the sound of
-- its claws gouging the earth
local function dirtSpray(pos, H, duration)
	local holder = Instance.new("Part")
	holder.Name = "DigSpray"
	holder.Anchored = true
	holder.CanCollide = false
	holder.CanQuery = false
	holder.CanTouch = false
	holder.Transparency = 1
	holder.Size = Vector3.new(H * 0.35, 0.2, H * 0.35)
	holder.Position = pos
	holder.Parent = workspace
	local emitters = {}
	for k, c in ipairs({ Color3.fromRGB(66, 49, 34), Color3.fromRGB(38, 30, 24), Color3.fromRGB(92, 76, 60) }) do
		local e = Instance.new("ParticleEmitter")
		e.Texture = "rbxasset://textures/particles/smoke_main.dds"
		e.Color = ColorSequence.new(c)
		e.LightInfluence = 0.6 -- (a little of its own light, or it vanishes in the dark caves)
		e.Size = k == 3 and NumberSequence.new(H * 0.12, H * 0.35) or NumberSequence.new(k == 1 and 0.9 or 0.3, 0.25)
		e.Transparency = k == 3 and NumberSequence.new(0.6, 1) or NumberSequence.new(0, 0.3)
		e.Lifetime = k == 3 and NumberRange.new(1.5, 2.5) or NumberRange.new(0.6, 1.2)
		e.Speed = k == 3 and NumberRange.new(2, 5) or NumberRange.new(12, 28)
		e.SpreadAngle = Vector2.new(40, 40)
		e.EmissionDirection = Enum.NormalId.Top
		e.Acceleration = k == 3 and Vector3.new(0, 1, 0) or Vector3.new(0, -65, 0)
		e.Drag = k == 3 and 1.5 or 0.5
		e.Rotation = NumberRange.new(0, 360)
		e.RotSpeed = NumberRange.new(-120, 120)
		e.Rate = k == 3 and 8 or (k == 1 and 45 or 70)
		e.Parent = holder
		table.insert(emitters, e)
	end
	local claws = sound(CLAWING_SOUND, holder, 3.5, 1.35, true)
	claws.TimePosition = rng:NextNumber(0, 15)
	sound(CRUMBLE_SOUND, holder, 2.5, 0.8)
	task.delay(duration, function()
		for _, e in ipairs(emitters) do
			e.Enabled = false
		end
		TweenService:Create(claws, TweenInfo.new(0.4), { Volume = 0 }):Play()
	end)
	Debris:AddItem(holder, duration + 3)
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
	-- the hole it came out of
	local hole = Instance.new("Part")
	hole.Name = "Hole"
	hole.Shape = Enum.PartType.Cylinder
	hole.Size = Vector3.new(0.1, H * 0.42, H * 0.42)
	hole.CFrame = CFrame.new(pos + Vector3.new(0, 0.06, 0)) * CFrame.Angles(0, 0, math.pi / 2)
	hole.Material = Enum.Material.Ground
	hole.Color = Color3.fromRGB(16, 12, 9)
	hole.Anchored = true
	hole.CanCollide = false
	hole.CanQuery = false
	hole.CanTouch = false
	hole.CastShadow = false
	hole.Parent = model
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
	local H = model:GetAttribute("Height")
	-- it slams down onto all fours, then tears down into the floor
	task.delay(0.25, function()
		dirtBurst(root.Position, H, 30)
		dirtSpray(root.Position, H, T.burrow - 0.4)
	end)
	task.delay(T.burrow - 0.35, function()
		dirtBurst(root.Position, H, 45) -- the last kick of its legs as it goes under
	end)
	task.delay(T.burrow + 0.2, function()
		digs[model] = nil
		model:Destroy()
	end)
end

-- tries to bring one up in the tunnel ahead of `plr` (returns where it broke out).
-- With `dryRun` it only checks there is room for one, and spawns nothing.
local function trySpawn(plr, room, dryRun)
	local char, hum, hrp = alive(plr)
	local head = char and char:FindFirstChild("Head")
	if not head then
		return false
	end
	local fwd, look = ahead(plr, hrp)

	local dirt = RaycastParams.new()
	dirt.FilterType = Enum.RaycastFilterType.Include
	dirt.FilterDescendantsInstances = { workspace.Terrain, table.unpack(CollectionService:GetTagged("CaveShell")) }
	-- straight ahead first, then further round (the tunnels bend)
	for _, turn in ipairs({ 0, 0.35, -0.35, 0.7, -0.7, 1.05, -1.05, 1.4, -1.4 }) do
		local dir = CFrame.Angles(0, turn, 0):VectorToWorldSpace(fwd)
		if dir:Dot(look) < 0.3 then
			continue -- (out of their sight)
		end
		for _, d in ipairs(AHEAD) do
			local spot = hrp.Position + dir * d
			-- it has to be open tunnel all the way there, with floor and roof
			if not workspace:Raycast(head.Position, spot - head.Position, dirt) then
				local floor = workspace:Raycast(spot, Vector3.new(0, -10, 0), dirt)
				local roof = floor and workspace:Raycast(floor.Position + Vector3.new(0, 1, 0), Vector3.new(0, 40, 0), dirt)
				if floor and roof and floor.Normal.Y > 0.6 then
					local H = roof.Position.Y - floor.Position.Y - 0.3
					-- level enough all round, or its legs end up buried in the slope
					local level = true
					for k = 0, 3 do
						local at = floor.Position + CFrame.Angles(0, k * math.pi / 2, 0).LookVector * 2.2 + Vector3.new(0, 3, 0)
						local near = workspace:Raycast(at, Vector3.new(0, -6, 0), dirt)
						level = level and near ~= nil and math.abs(near.Position.Y - floor.Position.Y) < 0.7
					end
					if H >= MIN_HEIGHT and level then
						if dryRun then
							return floor.Position
						end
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
						dirtBurst(base, H, 70)
						dirtSpray(base, H, T.burst * 0.6)
						digs[model] = { target = plr }
						print(("[Dig] burst out %d studs in front of %s (%.1f studs tall)"):format(d, plr.Name, H))
						task.delay(T.burst, function()
							if model.Parent and model:GetAttribute("State") == "Burst" then
								setState(model, "Watch")
							end
						end)
						return base
					end
				end
			end
		end
	end
	return nil
end

-- Before it breaks out you hear it coming: a rumble and the grinding of claws moving under the
-- floor from far ahead toward you, louder and louder, the ground shaking harder (DigClient shakes
-- your view and sifts dirt from the roof off the "Strength" attribute). Then it breaks out.
-- If there's nowhere for it to come up by then, the sound just fades away under you.
local approaching = {} -- [player] = it is tunnelling toward them
local function approach(plr)
	approaching[plr] = true
	local holder = Instance.new("Part")
	holder.Name = "DigTunnel"
	holder.Anchored = true
	holder.CanCollide = false
	holder.CanQuery = false
	holder.CanTouch = false
	holder.Transparency = 1
	holder.Size = Vector3.new(1, 1, 1)
	holder:SetAttribute("Strength", 0)
	local _, _, hrp0 = alive(plr)
	holder.Position = hrp0 and hrp0.Position or Vector3.zero
	CollectionService:AddTag(holder, "DigTunnel")
	holder.Parent = workspace
	local rumble = sound(RUMBLE_SOUND, holder, 0, 0.9, true)
	local claws = sound(CLAWING_SOUND, holder, 0, 0.9, true)
	claws.TimePosition = rng:NextNumber(0, 15)
	local swell = sound(SWELL_SOUND, holder, 0, 1)
	for _, s in ipairs({ rumble, claws, swell }) do
		s.RollOffMaxDistance = 200
	end

	local start, pos = os.clock(), nil
	local wobble = rng:NextNumber(0, 100)
	while os.clock() - start < T.approach do
		local char, hum, hrp = alive(plr)
		if not char or not inCave(plr) then
			break
		end
		local u = (os.clock() - start) / T.approach
		local fwd = ahead(plr, hrp)
		local side = Vector3.new(-fwd.Z, 0, fwd.X) * math.noise(wobble, u * 3) * 14
		local goal = hrp.Position + fwd * (APPROACH_FROM + (AHEAD[1] - APPROACH_FROM) * u) + side - Vector3.new(0, 4, 0)
		pos = pos and pos:Lerp(goal, 0.15) or goal
		holder.Position = pos
		local k = u * u
		holder:SetAttribute("Strength", k)
		rumble.Volume = (1.5 + 3 * k) * LOUDNESS
		claws.Volume = (0.4 + 3.6 * k) * LOUDNESS
		claws.PlaybackSpeed = 0.9 + 0.5 * k
		swell.Volume = (1 + 2.5 * k) * LOUDNESS
		task.wait(0.05)
	end

	-- it breaks out (trying for a moment if there's no room where you are now)
	local base
	for _ = 1, 8 do
		local room = alive(plr) and not busy[plr] and inCave(plr)
		base = room and trySpawn(plr, room)
		if base or not room then
			break
		end
		task.wait(0.25)
	end
	if base then
		holder.Position = base
	end
	holder:SetAttribute("Strength", 0)
	for _, s in ipairs({ rumble, claws, swell }) do
		TweenService:Create(s, TweenInfo.new(base and 0.8 or 2.5), { Volume = 0 }):Play()
	end
	Debris:AddItem(holder, 3)
	approaching[plr] = nil
	return base ~= nil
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
	EntityIndex.discover(plr, "Dig") -- (the Entity Index: it got you)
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
	approaching[plr] = nil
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
			-- the Entity Index: anyone close who can see it
			EntityIndex.near("Dig", root + Vector3.new(0, (model:GetAttribute("Height") or 10) * 0.6, 0), model)
			local victim
			for _, plr in ipairs(Players:GetPlayers()) do
				local _, _, hrp = alive(plr)
				if hrp and not busy[plr] then
					local off = hrp.Position - root
					if Vector3.new(off.X, 0, off.Z).Magnitude < Difficulty.range(TRIGGER) and math.abs(off.Y) < 12 then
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

	-- now and then, one comes up in front of a player in the caves. Only ever ONE at a time for
	-- the whole server (several players in the caves used to get one each, all at once): it picks
	-- one of the players whose turn it is, at random.
	local ready = {}
	for _, plr in ipairs(Players:GetPlayers()) do
		local room = running and alive(plr) and not busy[plr] and inCave(plr)
		if not room then
			nextTry[plr] = nil
		elseif not nextTry[plr] then
			nextTry[plr] = now + Difficulty.wait(rng:NextNumber(FIRST_WAIT[1], FIRST_WAIT[2]))
		elseif now >= nextTry[plr] then
			table.insert(ready, { plr, room })
		end
	end
	if #ready > 0 and now >= nextAny and not next(digs) and not next(approaching) then
		local pick = ready[rng:NextInteger(1, #ready)]
		local plr, room = pick[1], pick[2]
		if trySpawn(plr, room, true) then
			-- there's room for it ahead: it starts tunnelling toward them
			local gap = T.approach + Difficulty.wait(rng:NextNumber(BETWEEN[1], BETWEEN[2]))
			nextAny = now + gap
			nextTry[plr] = now + gap
			task.spawn(approach, plr)
		else
			nextTry[plr] = now + 1.5 -- no room for it here, try again shortly
		end
	end
end
