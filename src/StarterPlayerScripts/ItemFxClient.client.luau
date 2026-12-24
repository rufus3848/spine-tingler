--[[
	SPINETINGLER - Using things: sounds, poses and moving pieces (every screen)
	------------------------------------------------------------
	LocalScript in StarterPlayer > StarterPlayerScripts (the game). Decides nothing: the server marks a tool when
	it's used (attributes UseT, UseEnd: server times; NoveltyService, EquipmentService) and this plays it, for
	your own tools and everybody else's:
	  - its sound, from the tool, stopped at UseEnd
	  - the arms of whoever holds it (POSES, on top of the normal holding pose)
	  - the pieces that move: a gramophone's record, a wind-up key, the violin's bow, the camera's flash
	and it sends TakePhoto when you press with a camera in your hands. It also turns a running generator's flywheel.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")

local NoveltyConfig = require(ReplicatedStorage:WaitForChild("NoveltyConfig"))
local EquipmentConfig = require(ReplicatedStorage:WaitForChild("EquipmentConfig"))
local HorrorUI = require(ReplicatedStorage:WaitForChild("HorrorUI"))

--// CONFIG ------------------------------------------------------
local GEAR = { -- what equipment does when it's used (the same words as NoveltyConfig.ITEMS)
	flask = { sound = "rbxassetid://9114172109", volume = 0.7, pose = "drink" },
	camera = { sound = "rbxassetid://9113678227", volume = 0.8, pose = "photo", flash = true },
}
-- where each moving piece turns, in the model's own space: { point, axis }
local PIVOTS = {
	toyphone = { Spin = { Vector3.new(0, 0.5, -0.45), "Z" } },
	mouse = { Key = { Vector3.new(0, 0.879, 0.1), "Y" } },
	gramophone = { Key = { Vector3.new(1.017, 0.305, 0.1), "X" } },
	musicbox = { Key = { Vector3.new(0.768, 0.185, 0), "X" } },
}
local UPRIGHT = { Vector3.zero, "Y" } -- (everything else turns on its own foot)
-- each pose: (seconds in, 0..1 how far into it) -> right shoulder, right elbow, left shoulder, left elbow (radians)
local V = Vector3.new
local POSES = {
	play = function(t)
		local s = math.sin(t * 9)
		return V(0.35, 0.5, 0), V(0.7, 0, 0), V(1.35 + s * 0.12, -0.35 + s * 0.25, 0), V(0.9 + s * 0.35, 0, 0)
	end,
	raise = function(t)
		return V(0.45, math.sin(t * 5) * 0.12, 0), V(0.35, 0, 0)
	end,
	shake = function(t)
		return V(0.4 + math.sin(t * 26) * 0.12, 0, math.sin(t * 31) * 0.1), V(0.3, 0, 0)
	end,
	swing = function(t)
		return V(math.sin(math.min(t / 0.45, 1) * math.pi * 2) * 1.1, 0, 0), V(0.2, 0, 0)
	end,
	squeeze = function(t)
		local k = math.max(0, math.sin(math.min(t / 0.35, 1) * math.pi))
		return V(0.25, 0, 0), V(0.35 + k * 0.4, 0, 0)
	end,
	crank = function(t)
		return V(0.1, 0.2, 0), V(0.5, 0, 0), V(1.2 + math.sin(t * 11) * 0.12, -0.5, 0), V(0.8 + math.cos(t * 11) * 0.2, 0, 0)
	end,
	ear = function()
		return V(0.5, -0.2, -0.3), V(1.5, 0, 0)
	end,
	drink = function(t)
		local k = math.sin(math.clamp(t / 1.5, 0, 1) * math.pi)
		return V(0.35 * k, 0.3 * k, 0), V(1.5 * k, 0, 0)
	end,
	photo = function()
		return V(0.35, 0.25, 0), V(0.95, 0, 0), V(1.7, -0.3, 0), V(0.95, 0, 0)
	end,
}
--// END CONFIG --------------------------------------------------

local player = Players.LocalPlayer
local playing = {} -- [tool] = { def, id, t0, sound }
local offsets = {} -- [tool] = { [weld] = its C0 when nothing moves }
local turn = {} -- [tool] = { Spin = angle, Key = angle } (they stay where they stopped)

local function defOf(tool)
	local id = tool:GetAttribute("LootId") or tool:GetAttribute("GearId")
	return id and (NoveltyConfig.ITEMS[id] or GEAR[id]), id
end

local function stop(tool)
	local p = playing[tool]
	if p then
		playing[tool] = nil
		if p.sound then
			p.sound:Destroy()
		end
	end
end

--// PIECES THAT MOVE ------------------------------------------------
-- every weld called `piece` gets the same movement, in the model's space
local function movePiece(tool, piece, cf)
	local foot, scale = tool:GetAttribute("Foot"), tool:GetAttribute("Scale") or 1
	local at = offsets[tool]
	if not at then
		at = {}
		offsets[tool] = at
		for _, w in ipairs(tool:GetDescendants()) do
			if w:IsA("Weld") and w.Parent:IsA("MeshPart") then
				at[w] = w.C0
			end
		end
	end
	if not foot then
		return
	end
	local move = CFrame.new(cf.Position * scale) * cf.Rotation
	for w, c0 in pairs(at) do
		if w.Name == piece then
			w.C0 = foot * move * foot:Inverse() * c0
		end
	end
end

local function about(pivot, angle)
	local p, axis = pivot[1], pivot[2]
	return CFrame.new(p) * CFrame.Angles(axis == "X" and angle or 0, axis == "Y" and angle or 0, axis == "Z" and angle or 0) * CFrame.new(-p)
end

local function flash(tool)
	local handle = tool:FindFirstChild("Handle")
	if not handle then
		return
	end
	local l = Instance.new("PointLight")
	l.Color, l.Range, l.Brightness = Color3.fromRGB(235, 240, 255), 45, 7
	l.Parent = handle
	task.delay(0.12, l.Destroy, l)
end

--// STARTING ---------------------------------------------------------
local function start(tool)
	local def, id = defOf(tool)
	local handle = tool:FindFirstChild("Handle")
	local now = workspace:GetServerTimeNow()
	local t0, ends = tool:GetAttribute("UseT"), tool:GetAttribute("UseEnd")
	if not (def and handle and t0 and ends) or ends <= now or not tool:IsDescendantOf(workspace) then
		return
	end
	stop(tool)
	local p = { def = def, id = id, t0 = os.clock() - math.clamp(now - t0, 0, ends - t0) }
	playing[tool] = p
	if def.sound then
		local s = Instance.new("Sound")
		s.SoundId, s.Volume, s.PlaybackSpeed = def.sound, def.volume or 0.8, def.speed or 1
		s.RollOffMode = Enum.RollOffMode.InverseTapered
		s.RollOffMinDistance, s.RollOffMaxDistance = 8, NoveltyConfig.HEARD
		s.Looped = (def.lasts or 0) > 3 -- (short recordings go round again until UseEnd)
		s.Parent = handle
		s:Play()
		p.sound = s
	end
	if def.flash then
		flash(tool)
	end
end

local known = setmetatable({}, { __mode = "k" })
local function watch(tool)
	if known[tool] or not tool:IsA("Tool") then
		return
	end
	known[tool] = true
	tool:GetAttributeChangedSignal("UseT"):Connect(function()
		start(tool)
	end)
	tool:GetAttributeChangedSignal("UseEnd"):Connect(function()
		if (tool:GetAttribute("UseEnd") or 0) <= workspace:GetServerTimeNow() then
			stop(tool)
		end
	end)
	start(tool) -- (already playing when you came near)
	local lastShot = 0
	tool.Activated:Connect(function()
		if tool:GetAttribute("GearId") == "camera" and tool.Parent == player.Character and (tool:GetAttribute("Film") or 0) > 0
			and os.clock() - lastShot >= EquipmentConfig.CAMERA.gap then
			lastShot = os.clock()
			local remote = ReplicatedStorage:FindFirstChild("TakePhoto")
			if remote then
				remote:FireServer(workspace.CurrentCamera.CFrame.LookVector)
				HorrorUI.playSound("click")
			end
		elseif tool:GetAttribute("GearId") == "camera" and tool:GetAttribute("Film") == 0 then
			HorrorUI.playSound("click")
		end
	end)
end
CollectionService:GetInstanceAddedSignal("PickupItem"):Connect(watch)
for _, t in ipairs(CollectionService:GetTagged("PickupItem")) do
	watch(t)
end
CollectionService:GetInstanceRemovedSignal("PickupItem"):Connect(function(t)
	stop(t)
	offsets[t], turn[t] = nil, nil
end)

--// POSES --------------------------------------------------------------
-- (R15 joints are Motor6Ds or, on upgraded avatars, AnimationConstraints: both have Transform)
local written = setmetatable({}, { __mode = "k" }) -- joint -> { base, final }
local function offsetJoint(char, partName, jointName, v)
	local part = char:FindFirstChild(partName)
	local j = part and part:FindFirstChild(jointName)
	if not (j and v) or not (j:IsA("Motor6D") or j:IsA("AnimationConstraint")) then
		return
	end
	local rec, cur = written[j], j.Transform
	local base = rec and cur == rec[2] and rec[1] or cur
	local final = base * CFrame.Angles(v.X, v.Y, v.Z)
	j.Transform = final
	written[j] = { base, final }
end

RunService.PreSimulation:Connect(function(dt)
	local now = workspace:GetServerTimeNow()
	for tool, p in pairs(playing) do
		if not tool:IsDescendantOf(workspace) or (tool:GetAttribute("UseEnd") or 0) <= now then
			stop(tool)
			continue
		end
		local def, t = p.def, os.clock() - p.t0
		local char = tool.Parent
		local pose = def.pose and POSES[def.pose]
		if pose and char:FindFirstChildOfClass("Humanoid") then
			local rs, re, ls, le = pose(t)
			local k = math.min(1, t / 0.15, math.max(0, (tool:GetAttribute("UseEnd") - now) / 0.15)) -- (eases in and out)
			offsetJoint(char, "RightUpperArm", "RightShoulder", rs * k)
			offsetJoint(char, "RightLowerArm", "RightElbow", re * k)
			offsetJoint(char, "LeftUpperArm", "LeftShoulder", ls and ls * k)
			offsetJoint(char, "LeftLowerArm", "LeftElbow", le and le * k)
		end
		local a = turn[tool]
		if not a then
			a = { Spin = 0, Key = 0 }
			turn[tool] = a
		end
		for piece, speed in pairs({ Spin = def.spin, Key = def.key or (def.place and 0.5) or nil }) do
			a[piece] += speed * dt * math.pi * 2
			movePiece(tool, piece, about(PIVOTS[p.id] and PIVOTS[p.id][piece] or UPRIGHT, a[piece]))
		end
		if p.id == "violin" then
			movePiece(tool, "Bow", CFrame.new(math.sin(t * 9) * 0.45, 0, 0))
		elseif def.pose == "squeeze" then
			movePiece(tool, "Squeeze", CFrame.new(0, -0.12 * math.max(0, math.sin(math.min(t / 0.35, 1) * math.pi)), 0))
		end
	end
end)

--// THE GENERATORS' FLYWHEELS ---------------------------------------
-- (fixed in place, so their parts are turned themselves; only ones close by)
local rest = setmetatable({}, { __mode = "k" }) -- part -> its CFrame in the model
local function turnProp(model, pivot, angle)
	local base = model:GetPivot()
	local move = base * about(pivot, angle)
	for _, p in ipairs(model:GetChildren()) do
		if p:IsA("BasePart") and p.Name:match("^Spin__") then
			rest[p] = rest[p] or base:ToObjectSpace(p.CFrame)
			p.CFrame = move * rest[p]
		end
	end
end
local engines = {}
local function engine(model)
	if model:IsA("Model") and model.Name == "PropGenerator" then
		engines[model] = 0
	end
end
workspace.DescendantAdded:Connect(engine)
for _, d in ipairs(workspace:GetDescendants()) do
	engine(d)
end
RunService.Heartbeat:Connect(function(dt)
	for m, angle in pairs(engines) do
		if not m.Parent then
			engines[m] = nil
		elseif m:GetAttribute("Running") then
			engines[m] = angle + dt * 14
			turnProp(m, { Vector3.new(2.99, 1.8, 0), "X" }, engines[m])
		end
	end
end)
