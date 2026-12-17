--[[
	SPINETINGLER - Fright
	------------------------------------------------------------
	SETUP: Script in ServerScriptService. Needs ReplicatedStorage > FrightModel
	(ModuleScript) and StarterPlayerScripts > FrightClient (LocalScript).

	From room 21 on, each new room has a 1 in 6 chance of a Fright: a small
	black thing hanging upside down from the ceiling, breathing quietly and
	turning its head to stare at you as you pass. Don't look at it.
	If your crosshair lands on it, it drops into your face, slams you onto
	your back and pins you there for 1.5 s, then crumbles to dust.

	Remotes (made here, in ReplicatedStorage):
	  FrightLook  (client -> server) "my crosshair is on this Fright"
	  FrightScare (server -> client) "it is coming for you"
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Biomes = require(ReplicatedStorage:WaitForChild("Biomes"))
local CollectionService = game:GetService("CollectionService")

local FrightModel = require(ReplicatedStorage:WaitForChild("FrightModel"))
-- DIFFICULTY (ReplicatedStorage.DifficultyConfig): how often it hangs in a room (spawn), how far looking
-- at it counts (detection) and its slam (damage). Read each time, never stored.
local Difficulty = require(ReplicatedStorage:WaitForChild("DifficultyConfig"))
local EntityIndex = require(game:GetService("ServerScriptService"):WaitForChild("EntityIndex"))
local T = FrightModel.TIMING

--// CONFIG ------------------------------------------------------
local FIRST_ROOM = 21 -- only after room 20
local CHANCE = 6 -- 1 in this many rooms
local LOOK_RANGE = 90 -- studs; further than this and looking at it is safe
local MIN_CLEARANCE = 20 -- studs from floor to ceiling needed to hang it
local BREATHING_SOUND = "rbxassetid://80904932277803"
local BREATHING_VOLUME = 0.45
local DAMAGE = 35 -- taken when it slams you to the floor
--// END CONFIG --------------------------------------------------

local function remote(name)
	local r = ReplicatedStorage:FindFirstChild(name)
	if r then
		r:Destroy()
	end
	r = Instance.new("RemoteEvent")
	r.Name = name
	r.Parent = ReplicatedStorage
	return r
end
local lookRemote = remote("FrightLook")
local scareRemote = remote("FrightScare")

local rng = Random.new()
local busy = {}

local function spawnFright(room)
	local C = room:GetAttribute("Center")
	local safe = room:GetAttribute("SafeSpot")
	if typeof(C) ~= "Vector3" then
		return
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { room }

	for _ = 1, 25 do
		local p = C + Vector3.new(rng:NextNumber(-24, 24), 4, rng:NextNumber(-24, 24))
		local floor = workspace:Raycast(p, Vector3.new(0, -12, 0), params)
		local ceil = workspace:Raycast(p, Vector3.new(0, 45, 0), params)
		local farFromEntrance = typeof(safe) ~= "Vector3" or (Vector3.new(p.X, 0, p.Z) - Vector3.new(safe.X, 0, safe.Z)).Magnitude > 14
		if floor and ceil and ceil.Normal.Y < -0.5 and ceil.Position.Y - floor.Position.Y >= MIN_CLEARANCE and farFromEntrance then
			-- it faces the way players come in
			local facing = typeof(safe) == "Vector3" and (safe - ceil.Position) or Vector3.new(0, 0, -1)
			local model = FrightModel.build()
			model:SetAttribute("State", "Hanging")
			model:SetAttribute("Ceiling", ceil.Position)
			model:SetAttribute("Facing", Vector3.new(facing.X, 0, facing.Z))
			FrightModel.pose(model, FrightModel.hang(ceil.Position, facing, 0, nil))

			local breath = Instance.new("Sound")
			breath.Name = "Breathing"
			breath.SoundId = BREATHING_SOUND
			breath.Volume = BREATHING_VOLUME
			breath.Looped = true
			breath.PlaybackSpeed = 0.92
			breath.RollOffMode = Enum.RollOffMode.InverseTapered
			breath.RollOffMinDistance = 5
			breath.RollOffMaxDistance = 45
			breath.Parent = model.PrimaryPart

			CollectionService:AddTag(model, "Fright")
			model.Parent = room
			breath:Play()
			print("[Fright] hanging in " .. room.Name)
			return model
		end
	end
end

local rooms = workspace:WaitForChild("TombRooms")
rooms.ChildAdded:Connect(function(room)
	local n = tonumber(string.match(room.Name, "^Room_(%d+)$"))
	-- (never in the Stone Maze: only the Wall Crawler hunts there)
	if not n or n < FIRST_ROOM or room:GetAttribute("RoomType") == "Narrow Passage" or not Biomes.allows("Fright", n) then
		return
	end
	if rng:NextNumber() < Difficulty.chance(1 / CHANCE) then
		task.defer(spawnFright, room)
	end
end)

local function alive(plr)
	local char = plr.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	local head = char and char:FindFirstChild("Head")
	if hum and hum.Health > 0 and hrp and head then
		return char, hum, hrp, head
	end
	return nil
end

local function scare(plr, fright)
	local char, hum, hrp = alive(plr)
	busy[plr] = true
	fright:SetAttribute("State", "Pounce")
	local breath = fright.PrimaryPart and fright.PrimaryPart:FindFirstChild("Breathing")
	if breath then
		breath:Stop()
	end
	-- frozen where you stand
	local standCF = hrp.CFrame
	hrp.Anchored = true
	scareRemote:FireClient(plr, fright)
	EntityIndex.discover(plr, "Fright") -- (the Entity Index: it got you)
	print("[Fright] got " .. plr.Name)

	task.wait(T.snap + T.lunge)
	-- slammed onto your back, it crouched on top (this is what other players see)
	if hrp.Parent then
		local params = RaycastParams.new()
		params.FilterDescendantsInstances = { char, fright }
		local hit = workspace:Raycast(standCF.Position, Vector3.new(0, -12, 0), params)
		local floorY = hit and hit.Position.Y or standCF.Position.Y - 3
		local lieCF = CFrame.new(standCF.Position.X, floorY + 0.6, standCF.Position.Z) * standCF.Rotation * CFrame.Angles(math.rad(90), 0, 0)
		char:PivotTo(lieCF)
		hum:TakeDamage(Difficulty.damage(DAMAGE * (plr:GetAttribute("DamageTaken") or 1))) -- (perks can lower it)
		local head = char:FindFirstChild("Head")
		local eye = head and head.Position or lieCF.Position
		if fright.Parent then
			FrightModel.pose(fright, FrightModel.inFace(CFrame.lookAt(eye, eye + Vector3.new(0, 1, 0), standCF.LookVector), 1.25, 0, 1))
		end
	end

	task.wait(T.tackle + T.pin)
	-- it crumbles away (each client plays the dust effect)
	fright:SetAttribute("State", "Dust")
	task.delay(1, function()
		fright:Destroy()
	end)

	task.wait(T.dust)
	-- back on your feet (still held in place while you get up and look around)
	if hrp.Parent then
		char:PivotTo(standCF + Vector3.new(0, 0.5, 0))
	end
	task.wait(T.recover)
	if hrp.Parent then
		hrp.Anchored = false
	end
	busy[plr] = nil
end

lookRemote.OnServerEvent:Connect(function(plr, fright)
	-- trust nothing: it must be a hanging Fright, close, and in plain sight
	if busy[plr] or typeof(fright) ~= "Instance" or not fright:IsA("Model") or not CollectionService:HasTag(fright, "Fright") then
		return
	end
	if fright:GetAttribute("State") ~= "Hanging" or not fright:IsDescendantOf(workspace) then
		return
	end
	local char, _, _, head = alive(plr)
	local face = fright.PrimaryPart
	if not char or not face then
		return
	end
	local v = face.Position - head.Position
	if v.Magnitude > Difficulty.range(LOOK_RANGE) then
		return
	end
	local params = RaycastParams.new()
	params.FilterDescendantsInstances = { char, fright }
	local hit = workspace:Raycast(head.Position, v, params)
	if hit and (hit.Position - head.Position).Magnitude < v.Magnitude - 1 then
		return -- something is in the way
	end
	scare(plr, fright)
end)

Players.PlayerRemoving:Connect(function(plr)
	busy[plr] = nil
end)

-- the Entity Index: anyone close who can see a hanging Fright has met it (looking at it is enough)
task.spawn(function()
	while true do
		task.wait(0.5)
		for _, fright in ipairs(CollectionService:GetTagged("Fright")) do
			if fright.PrimaryPart and fright:IsDescendantOf(workspace) and fright:GetAttribute("State") == "Hanging" then
				EntityIndex.near("Fright", fright.PrimaryPart.Position, fright)
			end
		end
	end
end)
