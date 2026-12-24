--[[
	SPINETINGLER - The funny things (server)
	------------------------------------------------------------
	ModuleScript in ServerScriptService (the game; ExpeditionProps requires it). Every tool tagged "LootItem" whose
	LootId is in ReplicatedStorage.NoveltyConfig can be used: the use is checked and timed here, marked on the
	tool (UseT, UseEnd: server times), and played by ItemFxClient on every screen. Using it again while it
	plays stops it, and nothing plays for longer than its `lasts`.
	A `place` item (the gramophone) stands on the floor while it plays; TombGenerator's pickup prompt takes it back.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local CollectionService = game:GetService("CollectionService")

local Config = require(ReplicatedStorage:WaitForChild("NoveltyConfig"))

local NoveltyService = {}

local function now()
	return workspace:GetServerTimeNow()
end

local function noise(plr, pos, radius)
	local ev = ServerStorage:FindFirstChild("CreatureNoise")
	if ev and radius and plr.Parent then
		ev:Fire(plr, pos, radius)
	end
end

local known = setmetatable({}, { __mode = "k" })
local function setup(tool) -- (the tag signal fires each time the tool comes back into the game: once is enough)
	if known[tool] then
		return
	end
	known[tool] = true
	local def = tool:IsA("Tool") and Config.ITEMS[tool:GetAttribute("LootId") or ""]
	if not def then
		return
	end
	local ready = 0
	local function stop()
		if (tool:GetAttribute("UseEnd") or 0) > now() then
			tool:SetAttribute("UseEnd", 0)
		end
	end
	tool.Activated:Connect(function()
		local plr = Players:GetPlayerFromCharacter(tool.Parent)
		local char = plr and plr.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		if not (hum and hrp) or hum.Health <= 0 or char:GetAttribute("Downed") or char:GetAttribute("Hiding") then
			return
		end
		if (tool:GetAttribute("UseEnd") or 0) > now() and def.lasts > 1.5 then
			stop()
			ready = os.clock() + def.gap
			return
		end
		if os.clock() < ready then
			return
		end
		ready = os.clock() + def.lasts + def.gap
		local handle = tool.Handle
		if def.place then
			local params = RaycastParams.new()
			params.FilterType = Enum.RaycastFilterType.Exclude
			params.FilterDescendantsInstances = { char, tool }
			local ahead = hrp.Position + hrp.CFrame.LookVector * 3
			if workspace:Raycast(hrp.Position, ahead - hrp.Position, params) then
				ahead = hrp.Position
			end
			local hit = workspace:Raycast(ahead, Vector3.new(0, -9, 0), params)
			if not hit then
				ready = 0
				return
			end
			ready = os.clock() + def.gap -- (picking it up stops it)
			tool.Parent = workspace
			handle.Anchored = true
			local look = Vector3.new(hrp.Position.X, hit.Position.Y, hrp.Position.Z)
			local foot = (look - hit.Position).Magnitude > 0.1 and CFrame.lookAt(hit.Position, look) or CFrame.new(hit.Position)
			handle.CFrame = foot * tool:GetAttribute("Foot"):Inverse()
		end
		tool:SetAttribute("UseEnd", now() + def.lasts)
		tool:SetAttribute("UseT", now())
		noise(plr, handle.Position, def.noise)
		if def.place then
			task.spawn(function() -- (it goes on drawing things to it)
				while tool.Parent == workspace and (tool:GetAttribute("UseEnd") or 0) > now() do
					task.wait(6)
					if tool.Parent == workspace and (tool:GetAttribute("UseEnd") or 0) > now() then
						noise(plr, handle.Position, def.noise)
					end
				end
			end)
		end
	end)
	-- put away, dropped or picked up: it stops
	tool.AncestryChanged:Connect(function()
		if not (def.place and tool.Parent == workspace) then
			stop()
			if def.place then
				ready = 0
			end
		end
	end)
	CollectionService:AddTag(tool, "UsableItem")
end

CollectionService:GetInstanceAddedSignal("LootItem"):Connect(setup)
for _, t in ipairs(CollectionService:GetTagged("LootItem")) do
	setup(t)
end

return NoveltyService
