--[[
	SPINETINGLER - The storage screen's BACKPACK page (and the quota bar both pages share)
	------------------------------------------------------------
	ModuleScript in ReplicatedStorage (client), used by OreStorage (the B screen) and the hotbar (icons, slots). The satchel page is ore; this one is
	everything else you carry: slots 1-8 are the hotbar, a backpack adds more (EquipmentConfig.SLOTS; InventoryService
	keeps them on the server).
	Click a slot to see what's in it; drag it, or MOVE then pick a slot, to rearrange; EQUIP / PUT AWAY; DROP.

	BackpackPage.new(body, opts) -> { frame, draw(), close(), count() }
	BackpackPage.quota(body, props) -> draws the team quota and keeps it up to date
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")

local HorrorUI = require(ReplicatedStorage:WaitForChild("HorrorUI"))
local QuotaConfig = require(ReplicatedStorage:WaitForChild("QuotaConfig"))
local EquipmentConfig = require(ReplicatedStorage:WaitForChild("EquipmentConfig"))
local C, F = HorrorUI.Colors, HorrorUI.Fonts
local make, tween, label = HorrorUI.make, HorrorUI.tween, HorrorUI.label

local player = Players.LocalPlayer

--// CONFIG ------------------------------------------------------
local COLS, SLOT, GAP = 5, 66, 7
local SLOTS = 0 -- the most anyone can have
for _, n in pairs(EquipmentConfig.SLOTS) do
	SLOTS = math.max(SLOTS, n)
end
local ROWS = math.ceil(SLOTS / COLS)
--// END CONFIG --------------------------------------------------

local BackpackPage = {}

local function money(n)
	return "£" .. tostring(math.floor(n or 0)):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
end
BackpackPage.money = money

-- what a tool is, for its icon: a piece of loot, or equipment
function BackpackPage.idOf(tool)
	return tool:GetAttribute("LootId") or tool:GetAttribute("GearId")
end

-- puts the icon of a piece of loot or equipment into an ImageLabel (a cell of an icon sheet, or an image of its own)
function BackpackPage.setIcon(img, id)
	local def = id and QuotaConfig.lootById[id]
	local gear = not def and id and EquipmentConfig.byId[id]
	if gear and gear.icon then
		local cell, sheet = EquipmentConfig.icon(gear, 1), EquipmentConfig.ICONS
		img.Image = sheet.image
		img.ImageRectSize = Vector2.one * sheet.cell
		img.ImageRectOffset = Vector2.new(cell[1], cell[2]) * sheet.cell
		return true
	end
	if not def then
		img.Image = ""
		return false
	end
	local sheet = type(def.icon) == "table" and QuotaConfig.SHEETS[def.icon[3] or 1]
	if type(def.icon) == "table" then
		img.Image = sheet.image
		img.ImageRectSize = Vector2.new(sheet.cell, sheet.cell)
		img.ImageRectOffset = Vector2.new(def.icon[1] * sheet.cell, def.icon[2] * sheet.cell)
	else
		img.Image = def.icon
		img.ImageRectSize = Vector2.zero
		img.ImageRectOffset = Vector2.zero
	end
	return true
end

-- the tools you carry, by slot
function BackpackPage.slots()
	local by = {}
	for _, c in ipairs({ player:FindFirstChildOfClass("Backpack") or false, player.Character or false }) do
		for _, t in ipairs(c and c:GetChildren() or {}) do
			local s = t:IsA("Tool") and t:GetAttribute("Slot")
			if s then
				by[s] = t
			end
		end
	end
	return by
end

--// THE TEAM QUOTA --------------------------------------------------
function BackpackPage.quota(body, props)
	local f = make("Frame", { BackgroundTransparency = 1 }, body)
	for k, v in pairs(props) do
		f[k] = v
	end
	label(f, "// TEAM QUOTA", F.tech, 10, C.muted, { Size = UDim2.fromOffset(110, 12) })
	local where = label(f, "", F.tech, 10, C.dim, { Position = UDim2.fromOffset(96, 0), Size = UDim2.fromOffset(160, 12) })
	local number = label(f, "", F.title, 17, C.text, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, -6), Size = UDim2.fromOffset(220, 20), TextXAlignment = Enum.TextXAlignment.Right })
	local bar = make("Frame", { Position = UDim2.fromOffset(0, 18), Size = UDim2.new(1, 0, 0, 6), BackgroundColor3 = Color3.fromRGB(20, 8, 8), BorderSizePixel = 0 }, f)
	HorrorUI.stroke(bar, C.charcoal, 1)
	local fill = make("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = C.blood, BorderSizePixel = 0 }, bar)
	local foot = label(f, "", F.tech, 10, C.muted, { Position = UDim2.fromOffset(0, 29), Size = UDim2.new(1, 0, 0, 12) })
	local function draw()
		local haul, target = ReplicatedStorage:GetAttribute("QuotaHaul") or 0, ReplicatedStorage:GetAttribute("QuotaTarget") or 0
		local met = haul >= target
		number.Text = money(haul) .. " / " .. money(target)
		number.TextColor3 = met and Color3.fromRGB(150, 220, 160) or C.text
		where.Text = "DUE AT THE LIFT, ROOM " .. tostring(ReplicatedStorage:GetAttribute("QuotaLift") or "?")
		fill.BackgroundColor3 = met and Color3.fromRGB(110, 160, 110) or C.blood
		tween(fill, 0.25, { Size = UDim2.fromScale(math.clamp(haul / math.max(1, target), 0, 1), 1) })
		foot.Text = (met and "QUOTA MET" or money(target - haul) .. " STILL TO SELL") .. "     YOU HAVE SOLD " .. money(player:GetAttribute("RunEarned") or 0)
	end
	for _, name in ipairs({ "QuotaHaul", "QuotaTarget", "QuotaLift" }) do
		ReplicatedStorage:GetAttributeChangedSignal(name):Connect(draw)
	end
	player:GetAttributeChangedSignal("RunEarned"):Connect(draw)
	draw()
	return f
end

--// THE PAGE --------------------------------------------------------
-- opts: position (UDim2), size (UDim2), gui (the ScreenGui: the dragged icon goes there), onChange()
function BackpackPage.new(body, opts)
	local page = make("Frame", { Name = "BackpackPage", Position = opts.position, Size = opts.size, BackgroundTransparency = 1, Visible = false }, body)
	local moveRemote = ReplicatedStorage:WaitForChild("MoveItem", 30)
	local selected, moving, press, dragging

	local grid = make("Frame", { Size = UDim2.fromOffset(COLS * SLOT + (COLS - 1) * GAP, ROWS * SLOT + (ROWS - 1) * GAP), BackgroundTransparency = 1 }, page)
	local cells = {}
	for i = 1, SLOTS do
		local b = make("TextButton", {
			Name = "Pack" .. i, Position = UDim2.fromOffset(((i - 1) % COLS) * (SLOT + GAP), math.floor((i - 1) / COLS) * (SLOT + GAP)),
			Size = UDim2.fromOffset(SLOT, SLOT), BackgroundColor3 = Color3.fromRGB(14, 12, 12), BackgroundTransparency = 0.15, AutoButtonColor = false, Text = "", BorderSizePixel = 0, LayoutOrder = i,
		}, grid)
		local cell = { button = b, stroke = HorrorUI.stroke(b, C.charcoal, 1) }
		HorrorUI.texture(b, "scratches", 0.6)
		cell.glow = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, BorderSizePixel = 0 }, b)
		make("UIGradient", { Rotation = -90, Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(0.55, 1), NumberSequenceKeypoint.new(1, 1) }) }, cell.glow)
		cell.icon = make("ImageLabel", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.48), Size = UDim2.fromScale(0.8, 0.8), BackgroundTransparency = 1, ScaleType = Enum.ScaleType.Fit }, b)
		cell.name = label(b, "", F.heading, 15, C.text, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(0.86, 0.6), TextXAlignment = Enum.TextXAlignment.Center, TextWrapped = true })
		cell.value = label(b, "", F.techBold, 10, C.muted, { AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -5, 1, -4), Size = UDim2.fromOffset(70, 12), TextXAlignment = Enum.TextXAlignment.Right })
		label(b, tostring(i), F.techBold, 11, C.dim, { Position = UDim2.fromOffset(5, 3), Size = UDim2.fromOffset(16, 13) })
		cell.held = make("Frame", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, 3), BackgroundColor3 = C.bloodBright, BorderSizePixel = 0, Visible = false }, b)
		cells[i] = cell
	end
	label(page, "1-8 ARE YOUR HOTBAR. ORE GOES IN THE SATCHEL.", F.tech, 10, C.dim, { Position = UDim2.fromOffset(0, ROWS * (SLOT + GAP) + 6), Size = UDim2.fromOffset(COLS * (SLOT + GAP), 12) })
	local worth = label(page, "", F.title, 18, Color3.fromRGB(150, 220, 160), { Position = UDim2.fromOffset(0, ROWS * (SLOT + GAP) + 22), Size = UDim2.fromOffset(300, 22) })

	-- what's in the slot you picked
	local infoX = COLS * (SLOT + GAP) + 14
	local info = make("Frame", { Position = UDim2.fromOffset(infoX, 0), Size = UDim2.new(1, -infoX, 1, 0), BackgroundColor3 = Color3.fromRGB(10, 9, 9), BackgroundTransparency = 0.3, BorderSizePixel = 0 }, page)
	HorrorUI.stroke(info, C.charcoal, 1)
	local none = label(info, "SELECT A SLOT\nTO INSPECT IT", F.tech, 11, C.dim, { Size = UDim2.fromScale(1, 1), TextXAlignment = Enum.TextXAlignment.Center })
	local details = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false }, info)
	local dIcon = make("ImageLabel", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 4), Size = UDim2.fromOffset(56, 56), BackgroundTransparency = 1, ScaleType = Enum.ScaleType.Fit }, details)
	local dName = label(details, "", F.heading, 17, C.text, { Position = UDim2.fromOffset(8, 60), Size = UDim2.new(1, -16, 0, 20), TextXAlignment = Enum.TextXAlignment.Center, TextWrapped = true })
	local dRare = label(details, "", F.techBold, 11, C.muted, { Position = UDim2.fromOffset(8, 80), Size = UDim2.new(1, -16, 0, 13), TextXAlignment = Enum.TextXAlignment.Center })
	local dKind = label(details, "", F.tech, 10, C.muted, { Position = UDim2.fromOffset(8, 93), Size = UDim2.new(1, -16, 0, 12), TextXAlignment = Enum.TextXAlignment.Center })
	local dValue = label(details, "", F.title, 22, Color3.fromRGB(150, 220, 160), { Position = UDim2.fromOffset(8, 140), Size = UDim2.new(1, -16, 0, 26), TextXAlignment = Enum.TextXAlignment.Center })
	local dBlurb = label(details, "", F.body, 12, C.muted, { Position = UDim2.fromOffset(8, 107), Size = UDim2.new(1, -16, 0, 34), TextXAlignment = Enum.TextXAlignment.Center, TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top })
	local function action(text, fromBottom, danger)
		local b = make("TextButton", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 10, 1, -fromBottom), Size = UDim2.new(1, -20, 0, 26), BackgroundColor3 = danger and C.crimson or C.panel, BackgroundTransparency = danger and 0.25 or 0.1, AutoButtonColor = false, Text = text, FontFace = F.button, TextSize = 14, TextColor3 = C.text, BorderSizePixel = 0 }, details)
		local s = HorrorUI.stroke(b, danger and C.blood or C.charcoalLight, 1)
		b.MouseEnter:Connect(function()
			HorrorUI.playSound("hover")
			tween(s, 0.12, { Color = C.bloodBright })
		end)
		b.MouseLeave:Connect(function()
			tween(s, 0.2, { Color = danger and C.blood or C.charcoalLight })
		end)
		return b
	end
	local equip, move, drop = action("EQUIP", 74, false), action("MOVE", 42, false), action("DROP", 10, true)

	local ghost = make("ImageLabel", { AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(SLOT, SLOT), BackgroundTransparency = 1, ScaleType = Enum.ScaleType.Fit, ImageTransparency = 0.15, Visible = false, ZIndex = 50 }, opts.gui)

	local api = { frame = page }

	function api.count()
		local n = 0
		for _ in pairs(BackpackPage.slots()) do
			n += 1
		end
		return n
	end

	function api.draw()
		local by = BackpackPage.slots()
		local total = 0
		local usable = EquipmentConfig.slots(player)
		for i, cell in ipairs(cells) do
			cell.button.Visible = i <= usable or by[i] ~= nil
			local t = by[i]
			local def = t and QuotaConfig.lootById[t:GetAttribute("LootId") or ""]
			local color = def and QuotaConfig.RARITIES[def.rarity].color
			local pictured = t ~= nil and BackpackPage.setIcon(cell.icon, BackpackPage.idOf(t))
			cell.icon.Visible = pictured
			if pictured then
				cell.icon.ImageTransparency = (moving == i or dragging == i) and 0.65 or 0
				total += t:GetAttribute("Value") or 0
			end
			cell.name.Text = (t and not pictured) and string.upper(t.Name) or ""
			cell.value.Text = def and money(t:GetAttribute("Value")) or ""
			cell.glow.BackgroundTransparency = def and 0.5 or 1
			cell.glow.BackgroundColor3 = color or C.charcoal
			cell.held.Visible = t ~= nil and t.Parent == player.Character
			cell.stroke.Color = (i == moving and C.bloodBright) or (i == selected and (color or C.text)) or (t and C.charcoalLight) or C.charcoal
			cell.stroke.Thickness = (i == selected or i == moving) and 2 or 1
		end
		worth.Text = total > 0 and ("UNSOLD: " .. money(total)) or ""
		local t = selected and by[selected]
		details.Visible = t ~= nil
		none.Visible = t == nil
		if t then
			local def = QuotaConfig.lootById[t:GetAttribute("LootId") or ""]
			dIcon.Visible = BackpackPage.setIcon(dIcon, BackpackPage.idOf(t))
			dName.Text = string.upper(def and def.name or (t.ToolTip ~= "" and t.ToolTip or t.Name))
			dRare.Text = def and string.upper(def.rarity) or ""
			dRare.TextColor3 = def and QuotaConfig.RARITIES[def.rarity].color or C.muted
			dKind.Text = def and string.upper(def.kind) or "EQUIPMENT"
			local about = def or EquipmentConfig.byId[t:GetAttribute("GearId") or t:GetAttribute("ShopId") or ""]
			dBlurb.Text = about and about.blurb or ""
			dValue.Text = def and money(t:GetAttribute("Value")) or ""
			equip.Text = t.Parent == player.Character and "PUT AWAY" or "EQUIP"
			move.Text = moving and "CANCEL MOVE" or "MOVE"
		end
		if opts.onChange then
			opts.onChange()
		end
	end

	local function swap(a, b)
		if a ~= b and moveRemote then
			moveRemote:FireServer(a, b)
			selected = b -- (the tools move when the server's Slot attributes arrive)
			HorrorUI.playSound("click")
		end
	end

	for i, cell in ipairs(cells) do
		cell.button.Activated:Connect(function()
			if moving then
				swap(moving, i)
				moving = nil
			else
				selected = (BackpackPage.slots()[i] and selected ~= i) and i or nil
			end
			api.draw()
		end)
		cell.button.MouseEnter:Connect(function()
			HorrorUI.playSound("hover")
			if i ~= selected and i ~= moving then
				cell.stroke.Color = C.bloodBright
			end
		end)
		cell.button.MouseLeave:Connect(api.draw)
		cell.button.InputBegan:Connect(function(input)
			if (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) and not moving and BackpackPage.slots()[i] then
				press = { slot = i, start = Vector2.new(input.Position.X, input.Position.Y) }
			end
		end)
	end
	UserInputService.InputChanged:Connect(function(input)
		if not press or not (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			return
		end
		local p = Vector2.new(input.Position.X, input.Position.Y)
		if not dragging and (p - press.start).Magnitude > 6 then
			local t = BackpackPage.slots()[press.slot]
			if not t then
				press = nil
				return
			end
			dragging = press.slot
			ghost.Visible = BackpackPage.setIcon(ghost, BackpackPage.idOf(t))
			ghost.Size = UDim2.fromOffset(cells[dragging].button.AbsoluteSize.X, cells[dragging].button.AbsoluteSize.Y)
			api.draw()
		end
		if dragging then
			local inset = GuiService:GetGuiInset()
			ghost.Position = UDim2.fromOffset(p.X + inset.X, p.Y + inset.Y)
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if not press or not (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
			return
		end
		local from = dragging
		press, dragging = nil, nil
		ghost.Visible = false
		if from then
			local p = Vector2.new(input.Position.X, input.Position.Y)
			for i, cell in ipairs(cells) do
				local a, s = cell.button.AbsolutePosition, cell.button.AbsoluteSize
				if p.X >= a.X and p.X <= a.X + s.X and p.Y >= a.Y and p.Y <= a.Y + s.Y then
					swap(from, i)
				end
			end
			api.draw()
		end
	end)

	local function humanoid()
		return player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	end
	equip.Activated:Connect(function()
		local t, hum = selected and BackpackPage.slots()[selected], humanoid()
		if t and hum then
			if t.Parent == player.Character then
				hum:UnequipTools()
			else
				hum:EquipTool(t)
			end
		end
	end)
	move.Activated:Connect(function()
		moving = (not moving and selected) or nil
		api.draw()
	end)
	-- (the server drops what's in your hands: hold it first)
	drop.Activated:Connect(function()
		local t, hum = selected and BackpackPage.slots()[selected], humanoid()
		local remote = ReplicatedStorage:FindFirstChild("DropItem")
		if t and hum and remote then
			if t.Parent ~= player.Character then
				hum:EquipTool(t)
				task.wait(0.15)
			end
			remote:FireServer()
			selected = nil
			api.draw()
		end
	end)

	function api.close()
		moving, selected, press, dragging = nil, nil, nil, nil
		ghost.Visible = false
	end
	function api.first()
		return cells[1].button
	end

	-- keep up with the server: anything gained, lost, equipped or moved
	local function changed()
		if page.Visible then
			api.draw()
		elseif opts.onChange then
			opts.onChange()
		end
	end
	player:GetAttributeChangedSignal("GearBackpack"):Connect(changed)
	local watched = setmetatable({}, { __mode = "k" })
	local function watch(container)
		local function tool(t)
			if t:IsA("Tool") and not watched[t] then
				watched[t] = true
				t:GetAttributeChangedSignal("Slot"):Connect(changed)
			end
		end
		for _, t in ipairs(container:GetChildren()) do
			tool(t)
		end
		container.ChildAdded:Connect(function(t)
			tool(t)
			changed()
		end)
		container.ChildRemoved:Connect(changed)
	end
	player.ChildAdded:Connect(function(c)
		if c:IsA("Backpack") then
			watch(c)
		end
	end)
	if player:FindFirstChildOfClass("Backpack") then
		watch(player:FindFirstChildOfClass("Backpack"))
	end
	player.CharacterAdded:Connect(watch)
	if player.Character then
		watch(player.Character)
	end
	return api
end

return BackpackPage
