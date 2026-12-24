--[[
	SPINETINGLER - The carrying slots (server)
	------------------------------------------------------------
	ModuleScript in ServerScriptService. Everything you carry besides ore is a Tool in one of
	8 slots, more with a backpack (EquipmentConfig.SLOTS). The hotbar shows the first 8. The hotbar (Health+InvUI) and the backpack page (BackpackPage) are two
	views of the same slots: which one a tool is in is its `Slot` attribute, set here only, so every screen
	agrees with the server. Ore is separate (the satchel: OreSystem).

	Remote MoveItem (client -> server): (from, to) moves the tool in slot `from` to slot `to`, swapping with
	whatever is there. Checked and rate-limited.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local EquipmentConfig = require(ReplicatedStorage:WaitForChild("EquipmentConfig"))

local slotsOf = EquipmentConfig.slots -- (the server's own GearBackpack attribute)
local MOVE_GAP = 0.08 -- seconds between moves

local InventoryService = {}

local remote = ReplicatedStorage:FindFirstChild("MoveItem") or Instance.new("RemoteEvent")
remote.Name = "MoveItem"
remote.Parent = ReplicatedStorage

function InventoryService.tools(plr)
	local list = {}
	for _, c in ipairs({ plr:FindFirstChildOfClass("Backpack") or false, plr.Character or false }) do
		for _, t in ipairs(c and c:GetChildren() or {}) do
			if t:IsA("Tool") then
				table.insert(list, t)
			end
		end
	end
	return list
end

function InventoryService.isFull(plr)
	return #InventoryService.tools(plr) >= slotsOf(plr)
end

-- every tool gets a slot of its own; the ones that have a good one keep it
local function assign(plr)
	local used, homeless, count = {}, {}, slotsOf(plr)
	for _, t in ipairs(InventoryService.tools(plr)) do
		local s = t:GetAttribute("Slot")
		if type(s) == "number" and s >= 1 and s <= count and not used[s] then
			used[s] = t
		else
			table.insert(homeless, t)
		end
	end
	for _, t in ipairs(homeless) do
		local free
		for s = 1, count do
			if not used[s] then
				free = s
				break
			end
		end
		t:SetAttribute("Slot", free)
		if free then
			used[free] = t
		end
	end
	return used
end

local function watch(plr, container)
	container.ChildAdded:Connect(function(c)
		if c:IsA("Tool") then
			assign(plr)
		end
	end)
	container.ChildRemoved:Connect(function(c)
		-- (put down, sold or used: its slot is free. Equipping only moves it between hands and backpack.)
		if c:IsA("Tool") then
			task.defer(function()
				local p = c.Parent
				if not (p and (p:IsA("Backpack") or Players:GetPlayerFromCharacter(p))) then
					c:SetAttribute("Slot", nil)
				end
			end)
		end
	end)
	assign(plr)
end

local function onPlayer(plr)
	plr.ChildAdded:Connect(function(c)
		if c:IsA("Backpack") then
			watch(plr, c)
		end
	end)
	local bp = plr:FindFirstChildOfClass("Backpack")
	if bp then
		watch(plr, bp)
	end
	plr.CharacterAdded:Connect(function(char)
		watch(plr, char)
	end)
	plr:GetAttributeChangedSignal("GearBackpack"):Connect(function()
		assign(plr) -- (a bigger backpack: anything without a slot gets one)
	end)
	if plr.Character then
		watch(plr, plr.Character)
	end
end
Players.PlayerAdded:Connect(onPlayer)
for _, plr in ipairs(Players:GetPlayers()) do
	onPlayer(plr)
end

local lastMove = {}
Players.PlayerRemoving:Connect(function(plr)
	lastMove[plr] = nil
end)

local function slotOk(plr, n)
	return type(n) == "number" and n == math.floor(n) and n >= 1 and n <= slotsOf(plr)
end

function InventoryService.move(plr, from, to)
	if not (slotOk(plr, from) and slotOk(plr, to)) or from == to then
		return false
	end
	local used = assign(plr)
	local a, b = used[from], used[to]
	if not a then
		return false
	end
	a:SetAttribute("Slot", to)
	if b then
		b:SetAttribute("Slot", from)
	end
	return true
end

remote.OnServerEvent:Connect(function(plr, from, to)
	local now = os.clock()
	if now - (lastMove[plr] or 0) < MOVE_GAP then
		return
	end
	lastMove[plr] = now
	InventoryService.move(plr, from, to)
end)

return InventoryService
