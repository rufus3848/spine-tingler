--[[
	SPINETINGLER - The end-of-dive report (client)
	------------------------------------------------------------
	LocalScript in StarterPlayerScripts. When every player is out or dead, QuotaService fires
	ReplicatedStorage.DiveReport (server -> clients) with the dive's results:
	  result   "next" (more dives this quota), "passed" (quota met), "dismissed" (missed it), "wipe"
	  quota, dive, dives, haul, target, streak, pay, players = { rows }, awards = { {who, award} }
	This draws it over everything (the haul against the quota, what each player brought, how they
	died, the awards) and counts down from ReplicatedStorage's AllDeadCountdown.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local HorrorUI = require(ReplicatedStorage:WaitForChild("HorrorUI"))
local C, F = HorrorUI.Colors, HorrorUI.Fonts
local make, label = HorrorUI.make, HorrorUI.label

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

--// CONFIG ------------------------------------------------------
local HEADLINES = {
	next = { "DIVE COMPLETE", "THE QUOTA STILL STANDS. NEXT DIVE IN %d" },
	passed = { "QUOTA MET", "A NEW QUOTA IS SET. NEXT DIVE IN %d" },
	dismissed = { "DISMISSED", "THE QUOTA WAS MISSED. BACK TO THE SURFACE IN %d" },
	wipe = { "TEAM LOST", "NOBODY CAME BACK UP. BACK TO THE SURFACE IN %d" },
}
local AWARD_NOTES = {
	["MOST GREEDY"] = "lost the most loot",
	HERO = "revived the most",
	COWARD = "first up the rope",
	LOUDEST = "made the most noise",
	["ALARM CLOCK"] = "woke Le Dormeur",
}
--// END CONFIG --------------------------------------------------

local function money(n)
	local s = tostring(math.floor(n or 0)):reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return "£" .. (s:sub(1, 1) == "," and s:sub(2) or s)
end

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
	local box = make("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(760, 620), BackgroundTransparency = 1 }, gui)
	HorrorUI.autoScale(box, 1080, 0.55, 1.3)

	local head = HEADLINES[report.result] or HEADLINES.wipe
	local good = report.result == "next" or report.result == "passed"
	local title = label(box, head[1], F.title, 64, good and C.text or C.bloodBright, { Size = UDim2.new(1, 0, 0, 70), TextXAlignment = Enum.TextXAlignment.Center })
	HorrorUI.glitch(title, 0.25)
	local sub = label(box, "", F.techBold, 13, C.muted, { Position = UDim2.fromOffset(0, 72), Size = UDim2.new(1, 0, 0, 16), TextXAlignment = Enum.TextXAlignment.Center })

	-- the haul against the quota
	local y = 104
	label(box, ("QUOTA %d  -  DIVE %d OF %d"):format(report.quota or 1, report.dive or 1, report.dives or 3), F.tech, 12, C.muted, { Position = UDim2.fromOffset(0, y), Size = UDim2.new(1, 0, 0, 14) })
	label(box, money(report.haul) .. " / " .. money(report.target), F.title, 26, C.text, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, y - 8), Size = UDim2.fromOffset(300, 28), TextXAlignment = Enum.TextXAlignment.Right })
	local bar = make("Frame", { Position = UDim2.fromOffset(0, y + 24), Size = UDim2.new(1, 0, 0, 8), BackgroundColor3 = Color3.fromRGB(20, 8, 8), BorderSizePixel = 0 }, box)
	HorrorUI.stroke(bar, C.charcoal, 1)
	make("Frame", { Size = UDim2.fromScale(math.clamp((report.haul or 0) / math.max(1, report.target or 1), 0, 1), 1), BackgroundColor3 = good and C.text or C.blood, BorderSizePixel = 0 }, bar)
	local extra = report.pay and report.pay > 0 and ("SURPLUS PAID TO EVERYONE: " .. money(report.pay) .. "     ") or ""
	label(box, extra .. "QUOTAS IN A ROW: " .. tostring(report.streak or 0), F.techBold, 12, C.bloodBright, { Position = UDim2.fromOffset(0, y + 38), Size = UDim2.new(1, 0, 0, 14) })

	-- what each player brought up (or lost)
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
		if r.extractedAt then
			fate = "PULLED UP"
		elseif r.diedBy then
			fate = ("KILLED BY %s IN ROOM %s"):format(string.upper(tostring(r.diedBy)), tostring(r.diedRoom or "?"))
		else
			fate = "DIED" .. (r.diedRoom and (" IN ROOM " .. tostring(r.diedRoom)) or "")
		end
		if (r.lost or 0) > 0 then
			fate ..= "  (LOST " .. money(r.lost) .. ")"
		end
		label(row, fate, F.tech, 11, r.extractedAt and C.muted or C.bloodBright, { Position = UDim2.new(0.4, 0, 0, 0), Size = UDim2.new(0.42, 0, 1, 0), TextTruncate = Enum.TextTruncate.AtEnd })
		label(row, money(r.brought), F.title, 20, C.text, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 0), Size = UDim2.new(0.18, 0, 1, 0), TextXAlignment = Enum.TextXAlignment.Right })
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

	-- the countdown to the next dive / the surface
	local function tick()
		local t = ReplicatedStorage:GetAttribute("AllDeadCountdown")
		sub.Text = head[2]:format(type(t) == "number" and t or 0)
	end
	tick()
	local conn = ReplicatedStorage:GetAttributeChangedSignal("AllDeadCountdown"):Connect(tick)
	gui.Destroying:Connect(function()
		conn:Disconnect()
	end)
end

local remote = ReplicatedStorage:WaitForChild("DiveReport", 60)
if remote then
	remote.OnClientEvent:Connect(show)
end
