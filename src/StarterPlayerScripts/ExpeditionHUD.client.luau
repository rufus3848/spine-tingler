--[[
	SPINETINGLER - The expedition on your screen
	------------------------------------------------------------
	LocalScript in StarterPlayer > StarterPlayerScripts (the game). Only draws what the server says:
	  - the three objectives, small, on the right (ReplicatedStorage attribute "Objectives"); one that has just
	    moved on shows what it asks for, a finished one is ticked and struck through
	  - FUNDS, and over the hotbar the water in the flask or the film in the camera you're holding
	  - the hoist: called, open, leaving (ReplicatedStorage attribute "Hoist")
	  - what a photograph showed (TakePhoto), and what you were paid when you got out (ExpeditionPaid)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local HorrorUI = require(ReplicatedStorage:WaitForChild("HorrorUI"))
local UIState = require(ReplicatedStorage:WaitForChild("UIState"))
local EquipmentConfig = require(ReplicatedStorage:WaitForChild("EquipmentConfig"))
local ObjectiveConfig = require(ReplicatedStorage:WaitForChild("ObjectiveConfig"))
local C, F = HorrorUI.Colors, HorrorUI.Fonts
local make, tween, label = HorrorUI.make, HorrorUI.tween, HorrorUI.label

--// CONFIG ------------------------------------------------------
local WIDTH = 236
local ROW, OPEN_ROW = 30, 64 -- pixels: a row, and one that's showing what it asks for
local OPEN_TIME = 8 -- seconds a row stays open when the run starts or it moves on
local TOAST_TIME = 3
local PAID_TIME = 6
local DONE = Color3.fromRGB(150, 220, 160)
--// END CONFIG --------------------------------------------------

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local RIGHT, CENTRE = Enum.TextXAlignment.Right, Enum.TextXAlignment.Center

local function money(n)
	local s = tostring(math.floor(n or 0)):reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return "£" .. (s:sub(1, 1) == "," and s:sub(2) or s)
end

local gui = make("ScreenGui", { Name = "ExpeditionHUD", ResetOnSpawn = false, DisplayOrder = 9, Enabled = false }, playerGui)
local over = make("ScreenGui", { Name = "ExpeditionOver", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 58 }, playerGui)

--// OBJECTIVES -------------------------------------------------------
local UserInputService = game:GetService("UserInputService")
local list = make("Frame", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -14, 0.5, -40), Size = UDim2.fromOffset(WIDTH, 200), BackgroundTransparency = 1 }, gui)
HorrorUI.autoScale(list, 1080, 0.7, 1.2)
-- (a phone's buttons are down the right-hand side: the list goes on the left there, under the class strip)
local function side()
	local touch = UserInputService.PreferredInput == Enum.PreferredInput.Touch
	list.AnchorPoint = touch and Vector2.new(0, 0) or Vector2.new(1, 0.5)
	list.Position = touch and UDim2.fromOffset(12, 100) or UDim2.new(1, -14, 0.5, -40)
end
side()
UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(side)
make("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, list)
HorrorUI.tag(list, "// OBJECTIVES", { Size = UDim2.new(1, 0, 0, 14), LayoutOrder = 0, TextColor3 = C.bloodBright })
local funds = label(list, "", F.techBold, 13, C.muted, { Size = UDim2.new(1, 0, 0, 18), LayoutOrder = 10 })

local rows = {} -- [id] = row
local function newRow(def, order)
	local f = make("Frame", { Size = UDim2.new(1, 0, 0, ROW), BackgroundColor3 = C.black, BackgroundTransparency = 0.45, BorderSizePixel = 0, ClipsDescendants = true, LayoutOrder = order }, list)
	local stroke = HorrorUI.stroke(f, C.charcoal, 1)
	local sheet = EquipmentConfig.ICONS
	local icon = make("ImageLabel", { Position = UDim2.fromOffset(5, 4), Size = UDim2.fromOffset(22, 22), BackgroundTransparency = 1, Image = sheet.image, ImageRectSize = Vector2.one * sheet.cell, ImageRectOffset = Vector2.new(def.icon[1], def.icon[2]) * sheet.cell }, f)
	local name = label(f, def.name, F.heading, 14, C.text, { Position = UDim2.fromOffset(33, 0), Size = UDim2.new(1, -72, 0, ROW), TextTruncate = Enum.TextTruncate.AtEnd })
	local count = label(f, "", F.techBold, 12, C.muted, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -8, 0, 0), Size = UDim2.fromOffset(40, ROW), TextXAlignment = RIGHT })
	local strike = make("Frame", { Position = UDim2.fromOffset(33, ROW / 2), Size = UDim2.fromOffset(0, 1), BackgroundColor3 = DONE, BorderSizePixel = 0 }, f)
	label(f, def.goal, F.body, 12, C.muted, { Position = UDim2.fromOffset(33, ROW), Size = UDim2.new(1, -41, 0, 30), TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top })
	return { f = f, stroke = stroke, icon = icon, name = name, count = count, strike = strike, token = 0 }
end
local function open(row)
	row.token += 1
	local token = row.token
	tween(row.f, 0.25, { Size = UDim2.new(1, 0, 0, OPEN_ROW) })
	task.delay(OPEN_TIME, function()
		if row.token == token then
			tween(row.f, 0.4, { Size = UDim2.new(1, 0, 0, ROW) })
		end
	end)
end

--// THE LINE IN THE MIDDLE (photographs, objectives) ----------------------------
local toast = make("Frame", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0.22, 0), Size = UDim2.fromOffset(560, 60), BackgroundTransparency = 1, Visible = false }, gui)
HorrorUI.autoScale(toast, 1080, 0.65, 1.3)
local toastHead = label(toast, "", F.title, 28, C.text, { Size = UDim2.new(1, 0, 0, 32), TextXAlignment = CENTRE, TextStrokeTransparency = 0.5 })
local toastLine = label(toast, "", F.techBold, 13, C.muted, { Position = UDim2.fromOffset(0, 34), Size = UDim2.new(1, 0, 0, 16), TextXAlignment = CENTRE, TextStrokeTransparency = 0.5 })
local queue, showing = {}, false
local function say(head, line, color)
	table.insert(queue, { head, line, color })
	if showing then
		return
	end
	showing = true
	task.spawn(function()
		while queue[1] do
			local m = table.remove(queue, 1)
			toastHead.Text, toastLine.Text, toastHead.TextColor3 = m[1], m[2], m[3] or C.text
			toast.Visible = true
			task.wait(TOAST_TIME)
		end
		toast.Visible = false
		showing = false
	end)
end

local first = true
local function objectives()
	local i = 0
	local now = ReplicatedStorage:GetAttribute("Objectives") or ""
	for id, row in pairs(rows) do -- (only the Studio test hook swaps them)
		if not ("," .. now):find("," .. id .. ":", 1, true) then
			row.f:Destroy()
			rows[id] = nil
		end
	end
	for id, have, need in (ReplicatedStorage:GetAttribute("Objectives") or ""):gmatch("([%w_]+):(%d+):(%d+)") do
		local def = ObjectiveConfig.byId[id]
		have, need = tonumber(have), tonumber(need)
		if def then
			i += 1
			local row = rows[id]
			if not row then
				row = newRow(def, i)
				rows[id] = row
			end
			local done = have >= need
			row.count.Text = done and "DONE" or (need > 1 and have .. "/" .. need or "")
			row.count.TextColor3 = done and DONE or C.muted
			row.name.TextColor3 = done and C.dim or C.text
			row.icon.ImageTransparency = done and 0.6 or 0
			row.stroke.Color = done and Color3.fromRGB(60, 90, 64) or C.charcoal
			if row.have ~= have then
				if done then
					tween(row.strike, 0.5, { Size = UDim2.fromOffset(math.min(row.name.TextBounds.X, WIDTH - 72), 1) })
					if not first then
						say("OBJECTIVE COMPLETE", def.name .. "   " .. money(ObjectiveConfig.REWARD[def.level]) .. " IF YOU GET OUT", DONE)
						HorrorUI.playSound("click")
					end
				elseif row.have and def.event ~= "depth" then
					open(row)
				end
				row.have = have
			end
		end
	end
	first = false
end
ReplicatedStorage:GetAttributeChangedSignal("Objectives"):Connect(objectives)
objectives()

local function drawFunds()
	funds.Text = "FUNDS  " .. money(player:GetAttribute("Money"))
end
player:GetAttributeChangedSignal("Money"):Connect(drawFunds)
drawFunds()

--// WATER AND FILM ----------------------------------------------------
local meter = make("Frame", { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -128), Size = UDim2.fromOffset(200, 26), BackgroundTransparency = 1, Visible = false }, gui)
HorrorUI.autoScale(meter, 1080, 0.7, 1.3)
local meterName = label(meter, "", F.techBold, 11, C.muted, { Size = UDim2.new(1, 0, 0, 13), TextXAlignment = CENTRE })
local pips = make("Frame", { Position = UDim2.fromOffset(0, 16), Size = UDim2.new(1, 0, 0, 7), BackgroundTransparency = 1 }, meter)
make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Center, Padding = UDim.new(0, 4) }, pips)
local meterText
local function drawMeter()
	local tool = player.Character and player.Character:FindFirstChildOfClass("Tool")
	local water, film = tool and tool:GetAttribute("Water"), tool and tool:GetAttribute("Film")
	local have, max = water or film, water and tool:GetAttribute("WaterMax") or EquipmentConfig.CAMERA.film
	meter.Visible = have ~= nil
	local text = have and (water and "w" or "f") .. have
	if not have or text == meterText then
		return
	end
	meterText = text
	meterName.Text = have == 0 and (water and "EMPTY: FIND A WELL" or "NO FILM LEFT") or water and "WATER" or have .. " PHOTOGRAPHS LEFT"
	meterName.TextColor3 = have == 0 and C.bloodBright or C.muted
	for _, c in ipairs(pips:GetChildren()) do
		if c:IsA("Frame") then
			c:Destroy()
		end
	end
	for i = 1, max do
		local full = i <= have
		make("Frame", { Size = UDim2.fromOffset(water and 26 or 14, 7), BorderSizePixel = 0, BackgroundColor3 = full and (water and Color3.fromRGB(130, 160, 176) or C.text) or C.charcoalLight, BackgroundTransparency = full and 0.1 or 0.5 }, pips)
	end
end

--// THE HOIST ----------------------------------------------------------
local hoist = make("Frame", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 14), Size = UDim2.fromOffset(400, 58), BackgroundColor3 = C.black, BackgroundTransparency = 0.35, BorderSizePixel = 0, Visible = false }, gui)
HorrorUI.stroke(hoist, C.blood, 1)
HorrorUI.autoScale(hoist, 1080, 0.65, 1.2)
local hoistHead = label(hoist, "", F.title, 24, C.text, { Position = UDim2.fromOffset(0, 5), Size = UDim2.new(1, 0, 0, 28), TextXAlignment = CENTRE })
local hoistLine = label(hoist, "", F.tech, 12, C.muted, { Position = UDim2.fromOffset(0, 34), Size = UDim2.new(1, 0, 0, 14), TextXAlignment = CENTRE })
local function drawHoist()
	local state, ends, room = (ReplicatedStorage:GetAttribute("Hoist") or ""):match("^(%a+):([%d%.]+):(%d+)$")
	hoist.Visible = state ~= nil
	if not state then
		return
	end
	local left = math.max(0, math.ceil(tonumber(ends) - workspace:GetServerTimeNow()))
	local mine, there = player:GetAttribute("TombRoom") or 0, tonumber(room)
	local where = mine == there and "THIS ROOM" or ("ROOM %d, %s"):format(there, there > mine and "AHEAD OF YOU" or "BEHIND YOU")
	if state == "Called" then
		hoistHead.Text = ("HOIST ARRIVING  %d"):format(left)
		hoistLine.Text = where .. ".  ANYTHING NEARBY CAN HEAR IT."
	elseif state == "Open" then
		hoistHead.Text = ("HOIST LEAVES IN  %d"):format(left)
		hoistLine.Text = where .. ".  STAND ON THE PLATFORM TO GET OUT."
	else
		hoistHead.Text = player:GetAttribute("Leaving") and "GOING UP" or "THE HOIST IS LEAVING"
		hoistLine.Text = player:GetAttribute("Leaving") and "STAY ON THE PLATFORM" or "IT CAN BE CALLED AGAIN"
	end
	hoistHead.TextColor3 = state == "Open" and DONE or C.text
end
local black = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 1, BorderSizePixel = 0 }, over)
player:GetAttributeChangedSignal("Leaving"):Connect(function()
	local going = player:GetAttribute("Leaving")
	tween(black, going and 2.6 or 1.2, { BackgroundTransparency = going and 0 or 1 })
end)

--// PHOTOGRAPHS ---------------------------------------------------------
local white = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(225, 228, 235), BackgroundTransparency = 1, BorderSizePixel = 0 }, over)
ReplicatedStorage:WaitForChild("TakePhoto").OnClientEvent:Connect(function(kind, worth)
	white.BackgroundTransparency = 0.45
	tween(white, 0.5, { BackgroundTransparency = 1 })
	local def = ObjectiveConfig.PHOTOS[kind or ""]
	if not def then
		say("NOTHING IN FRAME", "CLOSER, AND IN THE MIDDLE OF THE PICTURE", C.muted)
	elseif worth > 0 then
		say(def.name, "PHOTOGRAPHED:  " .. money(worth) .. " IF YOU GET OUT")
	else
		say(def.name, "YOU ALREADY HAVE ONE OF THAT", C.muted)
	end
end)

--// PAID ------------------------------------------------------------------
ReplicatedStorage:WaitForChild("ExpeditionPaid").OnClientEvent:Connect(function(pay)
	if type(pay) ~= "table" then
		return
	end
	local box = make("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(460, 400), BackgroundColor3 = C.black, BackgroundTransparency = 0.12, BorderSizePixel = 0 }, over)
	HorrorUI.stroke(box, C.blood, 1)
	HorrorUI.texture(box, "grain", 0.9)
	HorrorUI.autoScale(box, 1080, 0.6, 1.3)
	HorrorUI.glitch(label(box, "YOU GOT OUT", F.title, 48, C.text, { Position = UDim2.fromOffset(0, 18), Size = UDim2.new(1, 0, 0, 54), TextXAlignment = CENTRE }), 0.25)
	label(box, ("ROOM %d"):format(pay.room or 1), F.tech, 13, C.muted, { Position = UDim2.fromOffset(0, 74), Size = UDim2.new(1, 0, 0, 16), TextXAlignment = CENTRE })
	local lines = {
		{ ("OBJECTIVES  %d / %d"):format(pay.done or 0, ObjectiveConfig.COUNT), pay.objectives },
		{ "EXTRACTION", pay.out },
		{ ("VALUABLES  x%d"):format(pay.pieces or 0), pay.valuables },
		{ ("PHOTOGRAPHS  x%d"):format(pay.shots or 0), pay.photos },
		{ "THE BEAR MADE IT", pay.bear },
	}
	task.spawn(function()
		local y = 112
		for _, l in ipairs(lines) do
			if l[1] ~= "THE BEAR MADE IT" or (l[2] or 0) > 0 then
				task.wait(0.35)
				label(box, l[1], F.heading, 18, (l[2] or 0) > 0 and C.text or C.dim, { Position = UDim2.fromOffset(36, y), Size = UDim2.new(1, -72, 0, 24) })
				label(box, money(l[2]), F.title, 20, (l[2] or 0) > 0 and C.text or C.dim, { Position = UDim2.fromOffset(36, y), Size = UDim2.new(1, -72, 0, 24), TextXAlignment = RIGHT })
				HorrorUI.playSound("hover")
				y += 34
			end
		end
		task.wait(0.5)
		make("Frame", { Position = UDim2.fromOffset(36, 296), Size = UDim2.new(1, -72, 0, 1), BackgroundColor3 = C.blood, BorderSizePixel = 0 }, box)
		label(box, "PAID", F.title, 32, C.text, { Position = UDim2.fromOffset(36, 308), Size = UDim2.new(1, -72, 0, 40) })
		label(box, money(pay.total), F.title, 38, DONE, { Position = UDim2.fromOffset(36, 306), Size = UDim2.new(1, -72, 0, 44), TextXAlignment = RIGHT })
		if pay.failed then
			label(box, "THE PAYMENT DIDN'T GO THROUGH. PLEASE REPORT THIS.", F.techBold, 12, C.bloodBright, { Position = UDim2.fromOffset(0, 366), Size = UDim2.new(1, 0, 0, 16), TextXAlignment = CENTRE })
		end
		HorrorUI.playSound("click")
	end)
	task.delay(PAID_TIME, box.Destroy, box)
end)

--// SHOW / HIDE -------------------------------------------------------------
local opened = false
local function applyState()
	gui.Enabled = UIState.gameplay()
	if gui.Enabled and not opened then
		opened = true
		for _, row in pairs(rows) do
			open(row)
		end
	end
end
UIState.changed(applyState)
applyState()

while true do
	if gui.Enabled then
		drawMeter()
		drawHoist()
	end
	task.wait(0.15)
end
