--[[
	SPINETINGLER - The results screen (client)
	------------------------------------------------------------
	LocalScript in StarterPlayerScripts. QuotaService fires ReplicatedStorage.DiveReport (server -> clients):
	  result   "lift" (the lift arrived, quota met: RETURN TO LOBBY or CONTINUE RUN), "home" (the team went back),
	           "fell" (quota missed), "wipe" (nobody left)
	  quota, room, haul, target, met, streak, players = { rows }, awards = { {who, award} }; for "lift" also next
	  (the next quota), over (already in towards it), carried (unsold, on you all) and lift (the model).
	It draws them over everything. With "lift" you vote (LiftVote remote; the lift's VoteReturn / VoteContinue /
	VoteEnds attributes): mouse, touch, or X / Y on a controller. The server counts; a tie or no votes goes home.
	Everything else counts down from ReplicatedStorage's AllDeadCountdown.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local HorrorUI = require(ReplicatedStorage:WaitForChild("HorrorUI"))
local Story = require(ReplicatedStorage:WaitForChild("StoryConfig"))
local C, F = HorrorUI.Colors, HorrorUI.Fonts
local make, label = HorrorUI.make, HorrorUI.label

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

--// CONFIG ------------------------------------------------------
local PAID_FIRST = 6 -- seconds you have to read your own pay before this covers it (PAID_TIME in ExpeditionHUD)
local HEADLINES = {
	lift = { "QUOTA MET", "THE LIFT HOLDS FOR %d" },
	home = { "EXTRACTED", "BACK TO HEADQUARTERS IN %d" },
	out = { "EXPEDITION OVER", "BACK TO HEADQUARTERS IN %d" },
	fell = { "QUOTA MISSED", "THE LIFT TOOK EVERYONE DOWN. BACK TO HEADQUARTERS IN %d" },
	wipe = { "TEAM LOST", "NOBODY CAME BACK UP. BACK TO HEADQUARTERS IN %d" },
}
local AWARD_NOTES = {
	["MOST GREEDY"] = "lost the most loot",
	HERO = "revived the most",
	LOUDEST = "made the most noise",
	["ALARM CLOCK"] = "woke Le Dormeur",
}
--// END CONFIG --------------------------------------------------

local function money(n)
	local s = tostring(math.floor(n or 0)):reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return "£" .. (s:sub(1, 1) == "," and s:sub(2) or s)
end

local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local RunService = game:GetService("RunService")

local gui
local function show(report)
	if type(report) ~= "table" then
		return
	end
	if gui then
		gui:Destroy()
	end
	gui = make("ScreenGui", { Name = "SpinetinglerDiveReport", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 60 }, playerGui)
	make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.15, BorderSizePixel = 0 }, gui)
	HorrorUI.texture(gui, "grain", 0.9)
	local box = make("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(760, 690), BackgroundTransparency = 1 }, gui)
	HorrorUI.autoScale(box, 1080, 0.55, 1.3)

	local head = HEADLINES[report.result] or HEADLINES.wipe
	local good = report.result == "out" or report.met == true and report.result ~= "wipe"
	local choosing = report.result == "lift"
	local title = label(box, head[1], F.title, 64, good and C.text or C.bloodBright, { Size = UDim2.new(1, 0, 0, 70), TextXAlignment = Enum.TextXAlignment.Center })
	HorrorUI.glitch(title, 0.25)
	local sub = label(box, "", F.techBold, 13, C.muted, { Position = UDim2.fromOffset(0, 72), Size = UDim2.new(1, 0, 0, 16), TextXAlignment = Enum.TextXAlignment.Center })

	-- a word from the firm (StoryConfig)
	local firm = Story.message(report.result, report.quota)
	if firm then
		label(box, Story.COMPANY .. ":  \"" .. firm .. "\"", F.body, 18, C.text, { Position = UDim2.fromOffset(-120, -34), Size = UDim2.new(1, 240, 0, 24), TextXAlignment = Enum.TextXAlignment.Center })
	end

	-- the haul against the quota
	local y = 104
	label(box, ("TEAM EARNINGS / QUOTA %d (ROOM %s)  -  %s"):format(report.quota or 1, tostring(report.room or "?"), report.met and "COMPLETED" or "NOT COMPLETED"), F.tech, 12, C.muted, { Position = UDim2.fromOffset(0, y), Size = UDim2.new(1, 0, 0, 14) })
	label(box, money(report.haul) .. " / " .. money(report.target), F.title, 26, C.text, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, y - 8), Size = UDim2.fromOffset(300, 28), TextXAlignment = Enum.TextXAlignment.Right })
	local bar = make("Frame", { Position = UDim2.fromOffset(0, y + 24), Size = UDim2.new(1, 0, 0, 8), BackgroundColor3 = Color3.fromRGB(20, 8, 8), BorderSizePixel = 0 }, box)
	HorrorUI.stroke(bar, C.charcoal, 1)
	make("Frame", { Size = UDim2.fromScale(math.clamp((report.haul or 0) / math.max(1, report.target or 1), 0, 1), 1), BackgroundColor3 = good and C.text or C.blood, BorderSizePixel = 0 }, bar)
	local total, mine = 0, 0
	for _, r in ipairs(type(report.players) == "table" and report.players or {}) do
		total += r.brought or 0
		if r.name == player.DisplayName then
			mine = r.brought or 0
		end
	end
	label(box, ("TOTAL MONEY EARNED THIS RUN: %s     YOURS: %s     QUOTAS MET: %d"):format(money(total), money(mine), report.streak or 0), F.techBold, 12, C.bloodBright, { Position = UDim2.fromOffset(0, y + 38), Size = UDim2.new(1, 0, 0, 14) })

	-- what each player sold (and how they ended)
	y += 70
	HorrorUI.tag(box, "// THE TEAM", { Position = UDim2.fromOffset(0, y), Size = UDim2.new(1, 0, 0, 12), TextColor3 = C.bloodBright })
	y += 18
	for i, r in ipairs(type(report.players) == "table" and report.players or {}) do
		if i > 6 then
			break
		end
		local row = make("Frame", { Position = UDim2.fromOffset(0, y), Size = UDim2.new(1, 0, 0, 40), BackgroundColor3 = C.panel, BackgroundTransparency = 0.3, BorderSizePixel = 0 }, box)
		HorrorUI.stroke(row, C.charcoal, 1)
		label(row, string.upper(tostring(r.name or "?")), F.heading, 18, C.text, { Position = UDim2.fromOffset(12, 0), Size = UDim2.new(0.4, 0, 1, 0) })
		local fate
		local alive = r.diedRoom == nil and r.diedBy == nil and report.result ~= "fell" and report.result ~= "wipe"
		if type(r.paid) == "table" then
			alive = true
			fate = ("GOT OUT OF ROOM %d  (OBJECTIVES %s, VALUABLES %s)"):format(r.paid.room or 1, money(r.paid.objectives), money(r.paid.valuables))
		elseif alive then
			fate = choosing and "ABOARD" or report.result == "out" and "LEFT BEHIND" or "EXTRACTED"
		elseif r.diedBy then
			fate = ("KILLED BY %s IN ROOM %s"):format(string.upper(tostring(r.diedBy)), tostring(r.diedRoom or "?"))
		else
			fate = "DIED" .. (r.diedRoom and (" IN ROOM " .. tostring(r.diedRoom)) or "")
		end
		if (r.lost or 0) > 0 then
			fate ..= "  (LOST " .. money(r.lost) .. ")"
		end
		label(row, fate, F.tech, 11, alive and C.muted or C.bloodBright, { Position = UDim2.new(0.4, 0, 0, 0), Size = UDim2.new(0.42, 0, 1, 0), TextTruncate = Enum.TextTruncate.AtEnd })
		label(row, money(type(r.paid) == "table" and r.paid.total or r.brought), F.title, 20, C.text, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 0), Size = UDim2.new(0.18, 0, 1, 0), TextXAlignment = Enum.TextXAlignment.Right })
		y += 46
	end

	-- the awards
	local awards = type(report.awards) == "table" and report.awards or {}
	if #awards > 0 then
		y += 6
		HorrorUI.tag(box, "// AWARDS", { Position = UDim2.fromOffset(0, y), Size = UDim2.new(1, 0, 0, 12), TextColor3 = C.bloodBright })
		y += 18
		for _, a in ipairs(awards) do
			label(box, ("%s  -  %s  (%s)"):format(tostring(a.award), string.upper(tostring(a.who)), AWARD_NOTES[a.award] or ""), F.body, 15, C.text, { Position = UDim2.fromOffset(0, y), Size = UDim2.new(1, 0, 0, 20) })
			y += 22
		end
	end

	local conns = {}
	gui.Destroying:Connect(function()
		for _, c in ipairs(conns) do
			c:Disconnect()
		end
	end)

	if choosing and typeof(report.lift) == "Instance" then
		-- RETURN TO LOBBY / CONTINUE RUN
		local lift = report.lift
		-- (first person locks the mouse every frame: free it again just after, while there's a choice to make)
		RunService:BindToRenderStep("LiftChoiceMouse", Enum.RenderPriority.Camera.Value + 7, function()
			UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		end)
		gui.Destroying:Once(function()
			RunService:UnbindFromRenderStep("LiftChoiceMouse")
		end)
		local remote = ReplicatedStorage:WaitForChild("LiftVote", 10)
		local choice
		local buttons = {}
		local function pick(id)
			choice = id
			if remote then
				remote:FireServer(id)
			end
			HorrorUI.playSound("click")
			for k, b in pairs(buttons) do
				b.stroke.Color = k == id and C.bloodBright or C.charcoalLight
				b.button.BackgroundColor3 = k == id and C.crimson or C.panel
			end
		end
		local function option(id, x, title, note, pad)
			local b = make("TextButton", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(x, x > 0 and 6 or 0, 1, 0), Size = UDim2.new(0.5, -6, 0, 92), BackgroundColor3 = C.panel, BackgroundTransparency = 0.1, AutoButtonColor = false, Text = "", BorderSizePixel = 0 }, box)
			local stroke = HorrorUI.stroke(b, C.charcoalLight, 1)
			HorrorUI.texture(b, "scratches", 0.6)
			label(b, title, F.title, 28, C.text, { Position = UDim2.fromOffset(16, 8), Size = UDim2.new(1, -90, 0, 34) })
			label(b, note, F.tech, 11, C.muted, { Position = UDim2.fromOffset(16, 44), Size = UDim2.new(1, -32, 0, 42), TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top })
			local count = label(b, "0", F.title, 28, C.bloodBright, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -16, 0, 8), Size = UDim2.fromOffset(70, 34), TextXAlignment = Enum.TextXAlignment.Right })
			b.MouseEnter:Connect(function()
				HorrorUI.playSound("hover")
				stroke.Color = C.bloodBright
			end)
			b.MouseLeave:Connect(function()
				stroke.Color = choice == id and C.bloodBright or C.charcoalLight
			end)
			b.Activated:Connect(function()
				pick(id)
			end)
			buttons[id] = { button = b, stroke = stroke, count = count, pad = pad }
		end
		option("return", 0, "RETURN HOME", "LEAVE NOW: PAID FOR OBJECTIVES, VALUABLES AND PHOTOGRAPHS.  [X]", Enum.KeyCode.ButtonX)
		option("continue", 0.5, "CONTINUE RUN", ("IT GETS HARDER.  NEXT QUOTA: %s.  ALREADY IN: %s.  UNSOLD ON THE TEAM: %s.  YOU KEEP WHAT YOU CARRY.  [Y]"):format(money(report.next), money(report.over), money(report.carried)), Enum.KeyCode.ButtonY)
		table.insert(conns, UserInputService.InputBegan:Connect(function(input)
			for id, b in pairs(buttons) do
				if input.KeyCode == b.pad then
					pick(id)
				end
			end
		end))
		local me = player.Character
		local voter = me ~= nil and not player:GetAttribute("PermaDead")
		for _, b in pairs(buttons) do
			b.button.Active = voter
			b.button.Interactable = voter
		end
		task.spawn(function()
			local mineGui = gui
			while mineGui.Parent and lift.Parent and lift:GetAttribute("State") == "Arrived" do
				local ends = lift:GetAttribute("VoteEnds")
				sub.Text = voter and head[2]:format(math.max(0, math.ceil((ends or 0) - workspace:GetServerTimeNow()))) .. "  -  THE TEAM DECIDES TOGETHER" or "THE SURVIVORS ARE DECIDING"
				buttons["return"].count.Text = tostring(lift:GetAttribute("VoteReturn") or 0)
				buttons.continue.count.Text = tostring(lift:GetAttribute("VoteContinue") or 0)
				task.wait(0.1)
			end
			-- carrying on: the screen clears. Going home: the "home" results replace it.
			if mineGui.Parent and lift:GetAttribute("State") ~= "Home" then
				mineGui:Destroy()
			end
		end)
		if UserInputService.PreferredInput == Enum.PreferredInput.Gamepad then
			GuiService.SelectedObject = buttons.continue.button
		end
		return
	end

	-- the countdown to the surface
	local function tick()
		local t = ReplicatedStorage:GetAttribute("AllDeadCountdown")
		sub.Text = player:GetAttribute("RunOver") and "NOWHERE TO RETURN TO IN STUDIO. STOP THE TEST TO PLAY AGAIN"
			or (t == 0 and "RETURNING TO HEADQUARTERS...")
			or head[2]:format(type(t) == "number" and t or 0)
	end
	tick()
	table.insert(conns, player:GetAttributeChangedSignal("RunOver"):Connect(tick))
	table.insert(conns, ReplicatedStorage:GetAttributeChangedSignal("AllDeadCountdown"):Connect(tick))
end

-- (whoever just got out reads what they were paid first: ExpeditionHUD's YOU GOT OUT screen)
local paidAt = -math.huge
ReplicatedStorage:WaitForChild("ExpeditionPaid").OnClientEvent:Connect(function()
	paidAt = os.clock()
	if gui then
		gui:Destroy() -- (the lift's vote: it would cover it)
	end
end)
local remote = ReplicatedStorage:WaitForChild("DiveReport", 60)
if remote then
	remote.OnClientEvent:Connect(function(report)
		task.delay(math.max(0, PAID_FIRST - (os.clock() - paidAt)), show, report)
	end)
end
