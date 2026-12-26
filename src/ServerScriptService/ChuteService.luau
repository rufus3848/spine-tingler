--[[
	SPINETINGLER - Recovery chutes: selling jewellery and fossils (server)
	------------------------------------------------------------
	ModuleScript in ServerScriptService. build() puts one down (TombGenerator: in a tomb room every
	QuotaConfig.SELL_EVERY rooms; ElevatorService: one by every lift). The model is ServerStorage.StationKit.Chute.
	(Ore is sold at its own machine at the end of the caves: OreSystem.)

	- "Place" (E at the tray) puts the piece in your hands, or else the first one in your backpack, on the tray.
	  It leaves your slots for good in that same step; the chute remembers whose it was.
	- The big button sends everything on the tray up: each piece is paid to whoever put it there (Economy), once,
	  x the difficulty's rewards, and counts towards the team quota (QuotaService.earned).
	While it runs the button and the tray do nothing, and what was on the tray is already off the list, so nothing
	can be sold twice. The clients animate it from the ChuteFx remote (StationClient).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")
local CollectionService = game:GetService("CollectionService")

local QuotaConfig = require(ReplicatedStorage:WaitForChild("QuotaConfig"))
local Difficulty = require(ReplicatedStorage:WaitForChild("DifficultyConfig"))
local LootTools = require(ServerScriptService:WaitForChild("LootTools"))
local QuotaService = require(ServerScriptService:WaitForChild("QuotaService"))
local CompanyMark = require(ServerScriptService:WaitForChild("CompanyMark"))

local CONFIG = QuotaConfig.CHUTE
local SWALLOW = 2.0 -- seconds after the button: the tray is empty (the flap has shut behind them)
local PAY = 3.0 -- ...and the money comes in

local ChuteService = {}
local kit = ServerStorage:WaitForChild("StationKit")

local fx = ReplicatedStorage:FindFirstChild("ChuteFx") or Instance.new("RemoteEvent")
fx.Name = "ChuteFx"
fx.Parent = ReplicatedStorage

local last = {} -- [player] = os.clock() of their last action
Players.PlayerRemoving:Connect(function(plr)
	last[plr] = nil
end)

local function standing(plr, at)
	local char = plr.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	return hum ~= nil and hrp ~= nil and hum.Health > 0 and not char:GetAttribute("Downed") and (hrp.Position - at).Magnitude <= CONFIG.reach
end

local function rateOk(plr, gap)
	local now = os.clock()
	if now - (last[plr] or 0) < gap then
		return false
	end
	last[plr] = now
	return true
end

-- the loot in their hands, or the first in their slots
local function pickTool(plr)
	local _, tools = LootTools.carried(plr)
	local best
	for _, t in ipairs(tools) do
		if t.Parent == plr.Character then
			return t
		end
		if not best or (t:GetAttribute("Slot") or 99) < (best:GetAttribute("Slot") or 99) then
			best = t
		end
	end
	return best
end

local function prompt(parent, name, object, action)
	local p = Instance.new("ProximityPrompt")
	p.Name = name
	p.ObjectText = object
	p.ActionText = action
	p.KeyboardKeyCode = Enum.KeyCode.E
	p.GamepadKeyCode = Enum.KeyCode.ButtonX
	p.MaxActivationDistance = 7
	p.RequiresLineOfSight = false
	p.Parent = parent
	return p
end

local function collider(m, name, size, cf)
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Transparency = 1
	p.Anchored = true
	p.Parent = m
	return p
end

-- a chute standing at `cf` (its front, the tray, looks along cf's -Z)
function ChuteService.build(parent, cf)
	local m = kit:WaitForChild("Chute"):Clone()
	m.Name = "RecoveryChute"
	m:PivotTo(cf)
	collider(m, "Block", Vector3.new(6.6, 9, 5.4), cf * CFrame.new(0, 4.5, 0))
	local tray = collider(m, "Tray", Vector3.new(4.2, 0.5, 2.6), cf * CFrame.new(0, 2.6, -3.9))
	local button = m:FindFirstChild("Button__ButtonRed")
	local post = collider(m, "Post", Vector3.new(1.6, 3.9, 1.5), CFrame.new(button.Position.X, cf.Y + 1.95, button.Position.Z) * cf.Rotation)
	local items = Instance.new("Folder")
	items.Name = "Items"
	items.Parent = m
	local placePrompt = prompt(tray, "PlacePrompt", "Recovery chute", "Place an item")
	local at = Instance.new("Attachment")
	at.Position = Vector3.new(0, 2.1, 0)
	at.Parent = post
	local pressPrompt = prompt(at, "PressPrompt", "Recovery chute", "Send it up")

	local list = {} -- { { id, value, owner = player, name, view = model } }
	local busy = false
	m:SetAttribute("Waiting", 0)

	local function place(plr)
		if busy or not standing(plr, tray.Position) or not rateOk(plr, 0.15) then
			return false
		end
		local tool = pickTool(plr)
		if not tool then
			fx:FireClient(plr, "denied", m, "NOTHING TO PLACE")
			return false
		end
		if #list >= CONFIG.trayMax then
			fx:FireClient(plr, "denied", m, "THE TRAY IS FULL: PRESS THE BUTTON")
			return false
		end
		-- (out of the slots and onto the tray in one step, no yields)
		local id, value = tool:GetAttribute("LootId"), tool:GetAttribute("Value")
		tool:Destroy()
		local i = #list
		local view = LootTools.display(id)
		view:ScaleTo(0.85)
		view:PivotTo(cf * CFrame.new(-1.35 + (i % 4) * 0.9, 2.9, i < 4 and -4.5 or -3.3) * CFrame.Angles(0, (i * 1.7) % 3, 0))
		view.Parent = items
		table.insert(list, { id = id, value = value, owner = plr, view = view })
		m:SetAttribute("Waiting", #list)
		fx:FireAllClients("place", m, view)
		return true
	end

	local function press(plr)
		if not standing(plr, post.Position) or not rateOk(plr, CONFIG.pressGap) then
			return false
		end
		if busy then
			return false
		end
		if #list == 0 then
			fx:FireAllClients("empty", m)
			fx:FireClient(plr, "denied", m, "THE TRAY IS EMPTY")
			return false
		end
		busy = true
		local batch = list
		list = {} -- (from here on these can't be sold again)
		m:SetAttribute("Waiting", 0)
		placePrompt.Enabled, pressPrompt.Enabled = false, false
		fx:FireAllClients("run", m)
		task.delay(SWALLOW, function()
			items:ClearAllChildren()
		end)
		task.delay(PAY, function()
			local Economy = require(ServerScriptService:WaitForChild("Economy"))
			local mult = Difficulty.mult("rewards")
			local pay = {} -- [player] = { total, n }
			for _, piece in ipairs(batch) do
				local who = piece.owner.Parent == Players and piece.owner or plr -- (left meanwhile: whoever pressed)
				if who.Parent == Players then
					pay[who] = pay[who] or { total = 0, n = 0 }
					pay[who].total += piece.value * mult
					pay[who].n += 1
				end
			end
			for who, p in pairs(pay) do
				local total = math.floor(p.total + 0.5)
				if not Economy.addMoney(who, total, "LOOT SOLD") then
					warn("[Chute] couldn't pay " .. who.Name .. " (their profile isn't loaded)")
				end
				QuotaService.earned(who, total)
				fx:FireClient(who, "sold", m, p.n, total)
				print(("[Chute] %s sold %d piece(s) for %d"):format(who.Name, p.n, total))
			end
		end)
		task.delay(CONFIG.cycle, function()
			busy = false
			placePrompt.Enabled, pressPrompt.Enabled = true, true
		end)
		return true
	end

	placePrompt.Triggered:Connect(place)
	pressPrompt.Triggered:Connect(press)
	ChuteService._test[m] = { place = place, press = press }
	m.Destroying:Connect(function()
		ChuteService._test[m] = nil
	end)
	m.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	CollectionService:AddTag(m, "RecoveryChute")
	m.Parent = parent
	CompanyMark.on(m, cf * CFrame.new(0, 5.2, -8) * CFrame.Angles(0, math.pi, 0), 2.4, 0.9)
	return m
end
ChuteService._test = setmetatable({}, { __mode = "k" }) -- (Studio tests press the button through this: StationDebug)

return ChuteService
