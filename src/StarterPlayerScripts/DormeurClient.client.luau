--[[
	SPINETINGLER - Le Dormeur (client)
	------------------------------------------------------------
	LocalScript in StarterPlayerScripts. Draws what DormeurAI decides:
	  - the bone walls (tag "DormeurNest") breathe in and out, deeper and faster as their Stir rises,
	    with a slow breath you can hear and bones rattling when it's close to waking;
	  - when one bursts, bones fly out and the body (DormeurModel) crawls after the invisible root
	    (tag "Dormeur"): the body follows the root's trail like a centipede;
	  - your own mic level, sent a few times a second near a wall (remote DormeurVoice), so talking wakes it.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")
local Debris = game:GetService("Debris")

local DormeurModel = require(ReplicatedStorage:WaitForChild("DormeurModel"))

local player = Players.LocalPlayer

--// CONFIG ------------------------------------------------------
local DRAW_RANGE = 160 -- walls further than this don't breathe (saves work)
local BREATH = { id = "rbxassetid://9113971531", volume = 0.9, speed = 0.45 } -- slowed right down: a sleeper's breath
local RATTLE = { id = "rbxassetid://9126253139", volume = 0.7, speed = 1.4 }
local ROAR = { id = "rbxassetid://9114628818", volume = 1.4, speed = 0.8 }
local VOICE_EVERY = 0.25 -- seconds between mic reports (DormeurAI's VOICE_EVERY)
local VOICE_RANGE = 90 -- only report while a wall is this close
--// END CONFIG --------------------------------------------------

local function sound(parent, def, looped)
	local s = Instance.new("Sound")
	s.SoundId = def.id
	s.Volume = def.volume
	s.PlaybackSpeed = def.speed
	s.Looped = looped or false
	s.RollOffMinDistance = 8
	s.RollOffMaxDistance = 110
	s.Parent = parent
	return s
end

--// THE WALLS -------------------------------------------------------
local walls = {} -- [nest] = { bones, rest, breath, phase, lastRattle }

local function addWall(nest)
	if walls[nest] then
		return
	end
	local bones = nest:WaitForChild("Bones", 5)
	local hole = nest:WaitForChild("Hole", 5)
	if not (bones and hole) then
		return
	end
	local breath = sound(hole, BREATH, true)
	breath.Volume = 0
	breath:Play()
	walls[nest] = { bones = bones, rest = bones:GetPivot(), breath = breath, hole = hole, phase = math.random() * 6, lastRattle = 0, state = nest:GetAttribute("State") }
end

local function burst(w, front)
	-- bones fly out of the wall
	for _ = 1, 14 do
		local b = Instance.new("Part")
		b.Shape = Enum.PartType.Cylinder
		b.Size = Vector3.new(math.random(9, 15) / 10, 0.6, 0.6)
		b.Color = Color3.fromRGB(190, 176, 146)
		b.Material = Enum.Material.Limestone
		b.CanQuery = false
		b.CanTouch = false
		b.CollisionGroup = "Default"
		b.CFrame = w.hole.CFrame * CFrame.new(math.random(-30, 30) / 10, math.random(-20, 20) / 10, 0) * CFrame.Angles(math.random() * 6, math.random() * 6, 0)
		b.Parent = workspace
		b.AssemblyLinearVelocity = front * math.random(18, 34) + Vector3.new(math.random(-8, 8), math.random(4, 14), math.random(-8, 8))
		Debris:AddItem(b, 6)
	end
	local roar = sound(w.hole, ROAR)
	roar:Play()
	Debris:AddItem(roar, 6)
	local cam = workspace.CurrentCamera
	local hrp = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	if cam and hrp and (hrp.Position - w.hole.Position).Magnitude < 60 then
		task.spawn(function()
			local t0 = os.clock()
			while os.clock() - t0 < 0.8 do
				local k = (1 - (os.clock() - t0) / 0.8) * 0.4
				cam.CFrame *= CFrame.Angles(math.rad(math.random(-10, 10) * k / 10), math.rad(math.random(-10, 10) * k / 10), 0)
				RunService.RenderStepped:Wait()
			end
		end)
	end
end

CollectionService:GetInstanceAddedSignal("DormeurNest"):Connect(function(n)
	task.spawn(addWall, n)
end)
CollectionService:GetInstanceRemovedSignal("DormeurNest"):Connect(function(n)
	walls[n] = nil
end)
for _, n in ipairs(CollectionService:GetTagged("DormeurNest")) do
	task.spawn(addWall, n)
end

--// THE BODY ----------------------------------------------------------
local body -- { root, model, trail = { positions, newest first }, t }

local function spineFrom(trail, n, len)
	-- points every `len` studs back along the trail (the body follows where the head has been)
	local pts = { trail[1] }
	local need = len
	local i = 1
	local from = trail[1]
	while #pts < n and i < #trail do
		local to = trail[i + 1]
		local seg = (to - from).Magnitude
		if seg >= need then
			from = from + (to - from).Unit * need
			table.insert(pts, from)
			need = len
		else
			need -= seg
			from = to
			i += 1
		end
	end
	while #pts < n do
		local last, prev = pts[#pts], pts[#pts - 1] or (pts[#pts] + Vector3.new(0, 0, 1))
		local dir = (last - prev).Magnitude > 1e-3 and (last - prev).Unit or Vector3.new(0, 0, 1)
		table.insert(pts, last + dir * len)
	end
	return pts
end

local function startBody(root)
	local model = DormeurModel.build()
	model.Parent = workspace
	local front = root:GetAttribute("Front") or Vector3.new(0, 0, -1)
	local trail = {}
	-- the body starts coiled straight back into the wall
	for k = 0, 30 do
		table.insert(trail, root.Position - front * k)
	end
	body = { root = root, model = model, trail = trail, t = 0 }
	local rattle = sound(model:FindFirstChild("Head"), RATTLE, true)
	rattle:Play()
	for nest, w in pairs(walls) do
		if nest:GetAttribute("Room") == root:GetAttribute("Nest") then
			burst(w, front)
		end
	end
end

local function stopBody()
	if body then
		body.model:Destroy()
		body = nil
	end
end

CollectionService:GetInstanceAddedSignal("Dormeur"):Connect(function(root)
	stopBody()
	startBody(root)
end)
CollectionService:GetInstanceRemovedSignal("Dormeur"):Connect(function(root)
	if body and body.root == root then
		stopBody()
	end
end)
for _, r in ipairs(CollectionService:GetTagged("Dormeur")) do
	startBody(r)
end

local floorParams = RaycastParams.new()
floorParams.FilterType = Enum.RaycastFilterType.Exclude
floorParams.RespectCanCollide = true
local function floorY(pos)
	floorParams.FilterDescendantsInstances = { body and body.model, player.Character }
	local hit = workspace:Raycast(pos + Vector3.new(0, 2, 0), Vector3.new(0, -12, 0), floorParams)
	return hit and hit.Position.Y or (pos.Y - DormeurModel.HOVER)
end

RunService.RenderStepped:Connect(function(dt)
	local cam = workspace.CurrentCamera
	local camPos = cam and cam.CFrame.Position or Vector3.zero
	-- breathing walls
	for nest, w in pairs(walls) do
		if not nest.Parent then
			walls[nest] = nil
		else
			local d = (w.hole.Position - camPos).Magnitude
			local stir = nest:GetAttribute("Stir") or 0
			local state = nest:GetAttribute("State")
			if d < DRAW_RANGE then
				w.phase += dt * (1.1 + stir * 3.5)
				local push = (0.08 + stir * 0.45) * (0.5 + 0.5 * math.sin(w.phase))
				local front = nest:GetAttribute("Front") or Vector3.zero
				w.bones:PivotTo(w.rest + front * push)
				w.breath.Volume = state == "Awake" and 0 or (BREATH.volume * (0.25 + stir))
				w.breath.PlaybackSpeed = BREATH.speed * (1 + stir * 0.5)
				if stir > 0.6 and os.clock() - w.lastRattle > 2.5 - stir * 1.5 then
					w.lastRattle = os.clock()
					local r = sound(w.hole, RATTLE)
					r.Volume = RATTLE.volume * stir
					r:Play()
					Debris:AddItem(r, 3)
				end
			else
				w.breath.Volume = 0
			end
		end
	end
	-- the body
	if body then
		if not body.root.Parent then
			stopBody()
			return
		end
		local head = body.root.Position
		if (head - body.trail[1]).Magnitude > 0.3 then
			table.insert(body.trail, 1, head)
			if #body.trail > 120 then
				table.remove(body.trail)
			end
		end
		local moving = (body.root:GetAttribute("State") ~= "Emerging") and 1 or 0.6
		body.t += dt * moving
		local pts = spineFrom(body.trail, DormeurModel.SEGMENTS + 1, DormeurModel.SEG_LENGTH)
		-- (the head rises and sways a little: it's sniffing for you)
		pts[1] += Vector3.new(0, 0.6 + math.sin(body.t * 2) * 0.3, 0)
		local gape = body.root:GetAttribute("State") == "Hunting" and (0.6 + 0.4 * math.sin(body.t * 7)) or 0.3
		local parts, cfs = DormeurModel.pose(body.model, pts, body.t, floorY, gape)
		workspace:BulkMoveTo(parts, cfs, Enum.BulkMoveMode.FireCFrameChanged)
	end
end)

--// YOUR MIC (voice chat wakes it) -----------------------------------
task.spawn(function()
	local remote = ReplicatedStorage:WaitForChild("DormeurVoice", 60)
	if not remote then
		return
	end
	local analyzer
	local function hook()
		local input = player:FindFirstChildOfClass("AudioDeviceInput") -- (exists when voice chat uses the audio API)
		if not input or analyzer then
			return
		end
		analyzer = Instance.new("AudioAnalyzer")
		analyzer.Name = "DormeurMic"
		analyzer.Parent = input
		local wire = Instance.new("Wire")
		wire.SourceInstance = input
		wire.TargetInstance = analyzer
		wire.Parent = analyzer
	end
	player.ChildAdded:Connect(function(c)
		if c:IsA("AudioDeviceInput") then
			hook()
		end
	end)
	hook()
	while true do
		task.wait(VOICE_EVERY)
		if analyzer and analyzer.Parent then
			local input = analyzer.Parent
			local hrp = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if hrp and not input.Muted then
				local near = false
				for _, w in pairs(walls) do
					if (w.hole.Position - hrp.Position).Magnitude < VOICE_RANGE then
						near = true
						break
					end
				end
				local level = math.clamp(analyzer.PeakLevel, 0, 1)
				if near and level > 0.05 then
					remote:FireServer(level)
				end
			end
		end
	end
end)
