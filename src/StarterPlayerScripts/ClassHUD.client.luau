--[[
	SPINETINGLER - Class indicator and class messages (gameplay HUD)
	------------------------------------------------------------
	LocalScript in StarterPlayer > StarterPlayerScripts (the game). Uses ReplicatedStorage > HorrorUI,
	UIState, ClassConfig, ClassUI. Only DRAWS what the server says (the player's Class, Medkits and
	BrawlerGuard attributes, and the ClassNotice remote); it decides nothing.

	Top left, under the Entity Index button: a small strip with your class's emblem and name, your
	medkits, and what your class does right now (the Brawler's guard READY / USED, etc.). Only while
	UIState.gameplay() (InGame).
	Messages in the lower middle of the screen: MEDKIT REQUIRED, MEDKIT USED, GUARD BROKEN, REVIVED BY.
	Revive prompts read "Revive (no medkit)" on your screen while you have none.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local HorrorUI = require(ReplicatedStorage:WaitForChild("HorrorUI"))
local UIState = require(ReplicatedStorage:WaitForChild("UIState"))
local ClassConfig = require(ReplicatedStorage:WaitForChild("ClassConfig"))
local ClassUI = require(ReplicatedStorage:WaitForChild("ClassUI"))
local EquipmentConfig = require(ReplicatedStorage:WaitForChild("EquipmentConfig"))
local C, F = HorrorUI.Colors, HorrorUI.Fonts
local make, tween = HorrorUI.make, HorrorUI.tween

--// CONFIG ------------------------------------------------------
local POSITION = UDim2.fromOffset(12, 58) -- top left, under the Entity Index button
local WIDTH, HEIGHT = 214, 44
local NOTICE_TIME = 2.6 -- seconds a message stays up
--// END CONFIG --------------------------------------------------

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local old = playerGui:FindFirstChild("ClassHUD")
if old then
	old:Destroy()
end
local gui = make("ScreenGui", {
	Name = "ClassHUD",
	ResetOnSpawn = false,
	IgnoreGuiInset = false,
	DisplayOrder = 9,
	Enabled = false,
}, playerGui)

local holder = make("Frame", {
	Position = POSITION,
	Size = UDim2.fromOffset(WIDTH, HEIGHT),
	BackgroundTransparency = 1,
}, gui)
HorrorUI.autoScale(holder, 1080, 0.7, 1.3)
local panel = HorrorUI.panel(holder, {
	Size = UDim2.fromScale(1, 1),
	BackgroundTransparency = 0.35,
}, { bracketLength = 6 })

local iconBox = make("Frame", {
	Position = UDim2.fromOffset(9, 9),
	Size = UDim2.fromOffset(26, 26),
	BackgroundTransparency = 1,
}, panel)
local icon
local nameLabel = HorrorUI.label(panel, "", F.heading, 17, C.text, {
	Position = UDim2.fromOffset(44, 4),
	Size = UDim2.new(1, -110, 0, 20),
})
local medLabel = HorrorUI.label(panel, "", F.techBold, 11, C.text, {
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -8, 0, 7),
	Size = UDim2.fromOffset(70, 14),
	TextXAlignment = Enum.TextXAlignment.Right,
})
local statusLabel = HorrorUI.label(panel, "", F.tech, 10, C.muted, {
	Position = UDim2.fromOffset(44, 25),
	Size = UDim2.new(1, -52, 0, 13),
	TextTruncate = Enum.TextTruncate.AtEnd,
})

-- what the class is doing right now
local function statusText(id)
	local def = ClassConfig.get(id)
	if not def then
		return ""
	end
	if id == "Brawler" then
		return player:GetAttribute("BrawlerGuard") == "Ready" and "GUARD READY · ONE BLOW" or "GUARD USED"
	elseif id == "Medic" then
		return "FIELD MEDIC · EXTRA MEDKITS"
	elseif id == "Scout" then
		return ("STAMINA +%d%% · EXIT SIGHT"):format(math.floor((def.staminaMax - 1) * 100 + 0.5))
	elseif id == "Miner" then
		return ("ORE FROM MINING +%d%%"):format(math.floor(def.oreBonus * 100 + 0.5))
	elseif id == "Carpenter" then
		return ("BARRICADES IN %d BLOWS"):format(math.ceil(3 / def.chopPower - 0.001))
	elseif id == "Priest" then
		return "YOUR FLASH BLINDS THE BRUTE"
	end
	return "NO SPECIALITY"
end

local function draw()
	local id = player:GetAttribute("Class")
	local def = ClassConfig.get(id)
	holder.Visible = def ~= nil
	if not def then
		return
	end
	if not icon or icon:GetAttribute("Class") ~= id then
		if icon then
			icon:Destroy()
		end
		icon = ClassUI.icon(iconBox, id, def.color)
		icon:SetAttribute("Class", id)
	end
	nameLabel.Text = def.name
	local n = player:GetAttribute("Medkits") or 0
	medLabel.Text = ("MEDKIT x%d"):format(n)
	medLabel.TextColor3 = n > 0 and C.text or C.bloodBright
	statusLabel.Text = statusText(id)
	statusLabel.TextColor3 = (id == "Brawler" and player:GetAttribute("BrawlerGuard") ~= "Ready") and C.dim or C.muted
end
for _, a in ipairs({ "Class", "Medkits", "BrawlerGuard" }) do
	player:GetAttributeChangedSignal(a):Connect(draw)
end
draw()

--// MESSAGES ------------------------------------------------------
local noticeGui = make("ScreenGui", {
	Name = "ClassNotices",
	ResetOnSpawn = false,
	IgnoreGuiInset = true,
	DisplayOrder = 12,
}, gui.Parent)
local noticeHolder = make("Frame", {
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -150),
	Size = UDim2.fromOffset(520, 52),
	BackgroundTransparency = 1,
}, noticeGui)
HorrorUI.autoScale(noticeHolder, 1080, 0.7, 1.3)
local noticeTitle = HorrorUI.label(noticeHolder, "", F.title, 26, C.bloodBright, {
	Size = UDim2.new(1, 0, 0, 30),
	TextXAlignment = Enum.TextXAlignment.Center,
	TextTransparency = 1,
})
local noticeSub = HorrorUI.label(noticeHolder, "", F.tech, 12, C.text, {
	Position = UDim2.fromOffset(0, 32),
	Size = UDim2.new(1, 0, 0, 16),
	TextXAlignment = Enum.TextXAlignment.Center,
	TextTransparency = 1,
})
local stroke = HorrorUI.stroke(noticeTitle, Color3.new(0, 0, 0), 1.5, 1)
stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual

-- a red flash round the edges (the Brawler's guard breaking)
local flash = make("Frame", {
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = C.blood,
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
}, noticeGui)

local token = 0
local function notice(title, sub, color)
	token += 1
	local my = token
	noticeTitle.Text = title
	noticeTitle.TextColor3 = color or C.bloodBright
	noticeSub.Text = sub or ""
	noticeTitle.TextTransparency = 0
	noticeSub.TextTransparency = 0
	stroke.Transparency = 0.3
	HorrorUI.glitch(noticeTitle, 0.18)
	task.delay(NOTICE_TIME, function()
		if token == my then
			tween(noticeTitle, 0.5, { TextTransparency = 1 })
			tween(noticeSub, 0.5, { TextTransparency = 1 })
			tween(stroke, 0.5, { Transparency = 1 })
		end
	end)
end

local remote = ReplicatedStorage:WaitForChild("ClassNotice", 30)
if remote then
	remote.OnClientEvent:Connect(function(kind, a)
		if kind == "medkit_required" then
			notice("MEDKIT REQUIRED", "YOU NEED A MEDKIT TO REVIVE", C.bloodBright)
		elseif kind == "revive_busy" then
			notice("ALREADY BEING REVIVED", "SOMEONE ELSE IS HOLDING THE REVIVE", C.text)
		elseif kind == "medkit_used" then
			notice("MEDKIT USED", ("%d LEFT"):format(tonumber(a) or 0), C.text)
		elseif kind == "guard_used" then
			notice("GUARD BROKEN", "YOU TOOK A BLOW THAT SHOULD HAVE DOWNED YOU · NO SECOND CHANCE", C.bloodBright)
			flash.BackgroundTransparency = 0.55
			tween(flash, 0.9, { BackgroundTransparency = 1 })
		elseif kind == "revived_you" then
			notice("BACK ON YOUR FEET", ("REVIVED BY %s"):format(string.upper(tostring(a or ""))), C.text)
		end
	end)
end

--// REVIVE PROMPTS ---------------------------------------------------
-- (your screen only: without a medkit the revive prompt says so before you even hold it)
local prompts = {}
local function relabel(p)
	if p.Parent then
		p.ActionText = (player:GetAttribute("Medkits") or 0) > 0 and "Revive" or "Revive (no medkit)"
		p.HoldDuration = EquipmentConfig.kit(player).hold -- (a better medkit is quicker; the server checks each reviver's own)
	end
end
local function watch(d)
	if d:IsA("ProximityPrompt") and d.Name == "RevivePrompt" then
		prompts[d] = true
		relabel(d)
		d.AncestryChanged:Connect(function(_, parent)
			if not parent then
				prompts[d] = nil
			end
		end)
	end
end
workspace.DescendantAdded:Connect(watch)
for _, d in ipairs(workspace:GetDescendants()) do
	watch(d)
end
player:GetAttributeChangedSignal("Medkits"):Connect(function()
	for p in pairs(prompts) do
		relabel(p)
	end
end)

--// SHOW / HIDE -------------------------------------------------------
local function applyState()
	gui.Enabled = UIState.gameplay()
end
UIState.changed(applyState)
applyState()
