--[[
	SPINETINGLER - Modifications in a run (player side)
	------------------------------------------------------------
	LocalScript in StarterPlayer > StarterPlayerScripts (the game). Works with ServerScriptService >
	ModService and ReplicatedStorage > ModificationConfig (every number is there).

	- The two ability keys (the player's ModKey1 / ModKey2: Q and R unless changed in the lobby's
	  SETTINGS) through ContextActionService. They only ask the server (remote ModAbility); it checks
	  the recharge and does it. No key works while typing, in menus, downed or hiding.
	- The HUD: two compact modules above the stamina bar, one per equipped modification, with its key,
	  name, recharge sweep and seconds, boost charges and Defensive Blocks left.
	- The Creature Tracker's display (a bearing strip at the top of the screen).
	- Enhanced Ore Vision: ore deposits (tag OreDeposit) glow a little.
	- Sounds and effects for everyone's abilities (remote ModEvent).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ContextActionService = game:GetService("ContextActionService")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage:WaitForChild("ModificationConfig"))
local HorrorUI = require(ReplicatedStorage:WaitForChild("HorrorUI"))
local UIState = require(ReplicatedStorage:WaitForChild("UIState"))
local F = HorrorUI.Fonts
local make, tween = HorrorUI.make, HorrorUI.tween

local abilityRemote = ReplicatedStorage:WaitForChild("ModAbility")
local event = ReplicatedStorage:WaitForChild("ModEvent")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

--// CONFIG ------------------------------------------------------
-- The modification look: graphite and steel with a restrained cyan, red only for warnings
local COL = {
	panel = Color3.fromRGB(14, 16, 18),
	edge = Color3.fromRGB(58, 66, 72),
	cyan = Color3.fromRGB(96, 214, 232),
	ice = Color3.fromRGB(196, 236, 244),
	text = Color3.fromRGB(226, 230, 232),
	muted = Color3.fromRGB(120, 130, 136),
	warn = Color3.fromRGB(214, 58, 52),
}
local SOUND = { -- (all already used elsewhere in the project)
	whoosh = "rbxassetid://9114374049",
	electric = "rbxassetid://9116276051",
	servo = "rbxassetid://9118939725",
	hiss = "rbxassetid://80904932277803",
	crackle = "rbxassetid://9118770347",
}
local TRACK_NAMES = {
	Brute = "BRUTE", Fright = "FRIGHT", Cultist = "CULTIST", Demon = "DEMON", Dig = "DIG",
	Mimic = "MIMIC", Sakasama = "SAKASAMA", TheHost = "THE HOST", WallCrawler = "CRAWLER",
}
local STUDS_TO_M = 0.28
--// END CONFIG --------------------------------------------------

local function now()
	return workspace:GetServerTimeNow()
end

local function sound(id, volume, speed, at, parent)
	local holder = parent
	if not holder and at then
		holder = make("Part", { Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, Transparency = 1, Size = Vector3.one * 0.2, Position = at }, workspace)
		Debris:AddItem(holder, 6)
	end
	local s = make("Sound", { SoundId = id, Volume = volume, PlaybackSpeed = speed or 1, RollOffMinDistance = 8, RollOffMaxDistance = 140 }, holder or playerGui)
	s:Play()
	Debris:AddItem(s, 6)
	return s
end

local function sfx(kind, pos)
	local s = player:FindFirstChild("PlayerScripts") and player.PlayerScripts:FindFirstChild("SpinetinglerSFX")
	local ev = s and s:FindFirstChild("Play")
	if ev then
		ev:Fire(kind, pos)
	end
end

--// HUD ---------------------------------------------------------
local old = playerGui:FindFirstChild("ModHUD")
if old then
	old:Destroy()
end
local gui = make("ScreenGui", { Name = "ModHUD", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 40, ZIndexBehavior = Enum.ZIndexBehavior.Sibling }, playerGui)
local holder = make("Frame", {
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -62),
	Size = UDim2.fromOffset(372, 52),
	BackgroundTransparency = 1,
}, gui)
HorrorUI.autoScale(holder, 1080, 0.7, 1.3)
make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Center, Padding = UDim.new(0, 12), SortOrder = Enum.SortOrder.LayoutOrder }, holder)

local slots = {}
for i = 1, 2 do
	local f = make("Frame", { Name = "Slot" .. i, LayoutOrder = i, Size = UDim2.fromOffset(180, 52), BackgroundColor3 = COL.panel, BackgroundTransparency = 0.18, BorderSizePixel = 0, Visible = false }, holder)
	local stroke = HorrorUI.stroke(f, COL.edge, 1)
	make("Frame", { Size = UDim2.new(0, 2, 1, 0), BackgroundColor3 = COL.cyan, BorderSizePixel = 0 }, f) -- (the module's status rail)
	local keyChip = make("Frame", { Position = UDim2.fromOffset(9, 9), Size = UDim2.fromOffset(34, 34), BackgroundColor3 = Color3.fromRGB(24, 28, 31), BorderSizePixel = 0 }, f)
	local keyStroke = HorrorUI.stroke(keyChip, COL.cyan, 1, 0.3)
	local keyLabel = HorrorUI.label(keyChip, "Q", F.techBold, 16, COL.ice, { Size = UDim2.fromScale(1, 1), TextXAlignment = Enum.TextXAlignment.Center })
	-- the recharge sweep: fills the key chip from the bottom
	local sweep = make("Frame", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.fromScale(1, 0), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.35, BorderSizePixel = 0, ZIndex = 2 }, keyChip)
	local secs = HorrorUI.label(keyChip, "", F.techBold, 13, COL.text, { Size = UDim2.fromScale(1, 1), TextXAlignment = Enum.TextXAlignment.Center, ZIndex = 3 })
	local name = HorrorUI.label(f, "", F.heading, 14, COL.text, { Position = UDim2.fromOffset(52, 7), Size = UDim2.new(1, -58, 0, 18), TextTruncate = Enum.TextTruncate.AtEnd })
	local info = HorrorUI.label(f, "", F.tech, 10, COL.muted, { Position = UDim2.fromOffset(52, 27), Size = UDim2.new(1, -58, 0, 14), TextTruncate = Enum.TextTruncate.AtEnd })
	slots[i] = { frame = f, stroke = stroke, keyChip = keyChip, keyStroke = keyStroke, key = keyLabel, sweep = sweep, secs = secs, name = name, info = info, readyShown = true }
end

-- the Creature Tracker: a bearing strip across the top of the screen
local tracker = make("CanvasGroup", {
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 22),
	Size = UDim2.fromOffset(520, 64),
	BackgroundColor3 = COL.panel,
	BackgroundTransparency = 0.25,
	GroupTransparency = 1,
	Visible = false,
}, gui)
HorrorUI.autoScale(tracker, 1080, 0.7, 1.3)
HorrorUI.stroke(tracker, COL.edge, 1)
HorrorUI.label(tracker, "// TRACKER", F.tech, 10, COL.cyan, { Position = UDim2.fromOffset(8, 4), Size = UDim2.fromOffset(120, 12) })
local trackerTime = HorrorUI.label(tracker, "", F.tech, 10, COL.muted, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -8, 0, 4), Size = UDim2.fromOffset(160, 12), TextXAlignment = Enum.TextXAlignment.Right })
local strip = make("Frame", { Position = UDim2.fromOffset(8, 20), Size = UDim2.new(1, -16, 0, 22), BackgroundTransparency = 1, ClipsDescendants = true }, tracker)
for n = -4, 4 do -- bearing ticks, a tall one straight ahead
	make("Frame", { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5 + n / 9, 0, 1, 0), Size = UDim2.fromOffset(1, n == 0 and 22 or 8), BackgroundColor3 = n == 0 and COL.cyan or COL.edge, BorderSizePixel = 0 }, strip)
end
local trackerNearest = HorrorUI.label(tracker, "", F.techBold, 12, COL.ice, { Position = UDim2.fromOffset(8, 44), Size = UDim2.new(1, -16, 0, 16), TextXAlignment = Enum.TextXAlignment.Center })
local blips = {}
local trackData, trackUntil, trackRange = nil, 0, 150

--// STATE ---------------------------------------------------------
local function slotDef(i)
	local id = player:GetAttribute("ModSlot" .. i)
	local path = typeof(id) == "string" and Config.byId[id]
	if not path then
		return nil
	end
	local tier = Config.equippedTier(player, id)
	local active, t = Config.activeTier(id, tier)
	return path, tier, active, t
end
-- the line under a slot's name; an active tier still carries the tier 1 passive, so name it
local function slotInfo(path, tier, active)
	return active and ("TIER %d  /  + %s"):format(tier, path.tiers[1].name) or ("TIER %d  /  PASSIVE"):format(tier)
end

local function canUse()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	return hum and hum.Health > 0 and not char:GetAttribute("Downed") and not char:GetAttribute("Hiding") and UIState.gameplay()
		and workspace.CurrentCamera.CameraType == Enum.CameraType.Custom
end

local function deny(i)
	local s = slots[i]
	HorrorUI.playSound("hover")
	s.stroke.Color = COL.warn
	tween(s.stroke, 0.4, { Color = COL.edge })
end

local function ask(i)
	local path, _, active = slotDef(i)
	if not (path and active) or not canUse() then
		return
	end
	if path.id == "legs" then
		if (player:GetAttribute("ModCharges") or 0) <= 0 then
			deny(i)
			return
		end
	elseif now() < (player:GetAttribute("ModReady" .. i) or 0) then
		deny(i)
		return
	end
	abilityRemote:FireServer(i, workspace.CurrentCamera.CFrame.LookVector)
	local s = slots[i]
	s.keyStroke.Transparency = 0
	tween(s.keyStroke, 0.5, { Transparency = 0.3 })
end

-- Controller: D-pad left / right use slot 1 / 2. Phones: the two ability buttons (TouchControls).
local PAD_KEYS = { Enum.KeyCode.DPadLeft, Enum.KeyCode.DPadRight }
local TouchControls = require(ReplicatedStorage:WaitForChild("TouchControls"))
local touchButtons = {}
for i = 1, 2 do
	touchButtons[i] = TouchControls.add("Mod" .. i, {
		label = "MOD " .. i,
		slot = "mod" .. i,
		visible = function()
			local _, _, active = slotDef(i)
			return active ~= nil
		end,
		onDown = function()
			ask(i)
		end,
	})
end

-- what the key chip on a slot shows (the key, the D-pad arrow, or the MOD 1 / MOD 2 button's number)
local function keyLabel(i, keyName)
	local pref = UserInputService.PreferredInput
	if pref == Enum.PreferredInput.Gamepad then
		return i == 1 and "D-L" or "D-R"
	elseif pref == Enum.PreferredInput.Touch then
		return "M" .. i
	end
	return keyName
end

-- (re)binds both keys: only slots with an ability, with the keys from the profile (plus the D-pad)
local function bind()
	for i = 1, 2 do
		ContextActionService:UnbindAction("ModAbility" .. i)
		local _, _, active = slotDef(i)
		local keyName = player:GetAttribute("ModKey" .. i) or Config.DEFAULT_KEYS[i]
		if not Config.validKey(keyName) then
			keyName = Config.DEFAULT_KEYS[i]
		end
		slots[i].key.Text = keyLabel(i, keyName)
		if active then
			ContextActionService:BindAction("ModAbility" .. i, function(_, state, input)
				-- (the D-pad also moves around open menus: the satchel, the Entity Index)
				local menuFocus = input.KeyCode == PAD_KEYS[i] and GuiService.SelectedObject ~= nil
				if state == Enum.UserInputState.Begin and not menuFocus then
					ask(i)
				end
				return Enum.ContextActionResult.Pass
			end, false, Enum.KeyCode[keyName], PAD_KEYS[i])
		end
	end
end

local function drawSlots()
	for i = 1, 2 do
		local s = slots[i]
		local path, tier, active = slotDef(i)
		s.frame.Visible = path ~= nil
		if path then
			local tierDef = active or path.tiers[tier]
			s.name.Text = tierDef.name
			s.keyChip.Visible = active ~= nil
			s.name.Position = UDim2.fromOffset(active and 52 or 12, 7)
			s.info.Position = UDim2.fromOffset(active and 52 or 12, 27)
			s.name.Size = UDim2.new(1, active and -58 or -18, 0, 18)
			s.info.Size = s.name.Size - UDim2.fromOffset(0, 4)
			s.info.Text = slotInfo(path, tier, active)
		end
	end
	bind()
end

for _, a in ipairs({ "ModSlot1", "ModSlot2", "ModKey1", "ModKey2", "Mod_chest", "Mod_head", "Mod_armR", "Mod_armL", "Mod_legs" }) do
	player:GetAttributeChangedSignal(a):Connect(drawSlots)
end
drawSlots()
UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(drawSlots)

-- every frame: recharge sweeps, charges, blocks, visibility, the tracker strip
RunService.RenderStepped:Connect(function()
	local show = UIState.gameplay()
	holder.Visible = show
	local n = now()
	for i = 1, 2 do
		local s = slots[i]
		local path, _, active = slotDef(i)
		if path then
			local frac, extra = 0, ""
			if path.id == "legs" and active then
				local charges = player:GetAttribute("ModCharges") or 0
				local at = player:GetAttribute("ModChargeAt") or 0
				if at > 0 then
					frac = math.clamp((at - n) / active.cooldown, 0, 1)
				end
				extra = ("  /  %s"):format(string.rep("■", charges) .. string.rep("□", active.charges - charges))
				if charges > 0 then
					frac = 0
				end
				s.secs.Text = charges == 0 and at > 0 and tostring(math.ceil(at - n)) or ""
			elseif active then
				local ready = player:GetAttribute("ModReady" .. i) or 0
				frac = math.clamp((ready - n) / active.cooldown, 0, 1)
				s.secs.Text = frac > 0 and tostring(math.ceil(ready - n)) or ""
			end
			if path.id == "armL" then
				local b = player:GetAttribute("ModBlocks") or 0
				extra = ("  /  BLOCKS %s"):format(string.rep("■", b) .. string.rep("□", math.max(0, 2 - b)))
			end
			s.sweep.Size = UDim2.fromScale(1, frac)
			s.key.TextTransparency = frac > 0 and 0.6 or 0
			s.info.Text = slotInfo(path, Config.equippedTier(player, path.id), active) .. extra
			-- a soft flash when it comes back
			local ready = frac <= 0
			if ready and not s.readyShown and active then
				s.stroke.Color = COL.cyan
				tween(s.stroke, 0.8, { Color = COL.edge })
				sound(SOUND.electric, 0.18, 1.6)
			end
			s.readyShown = ready
		end
	end

	-- the tracker strip
	local live = trackData ~= nil and os.clock() < trackUntil and show
	if live ~= tracker.Visible then
		if live then
			tracker.Visible = true
			tween(tracker, 0.25, { GroupTransparency = 0 })
		else
			tween(tracker, 0.4, { GroupTransparency = 1 }).Completed:Connect(function()
				if not (trackData and os.clock() < trackUntil) then
					tracker.Visible = false
				end
			end)
		end
	end
	if live then
		local char = player.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		local cam = workspace.CurrentCamera
		local fwd = Vector3.new(cam.CFrame.LookVector.X, 0, cam.CFrame.LookVector.Z)
		trackerTime.Text = ("%ds  /  RANGE %dm"):format(math.ceil(trackUntil - os.clock()), math.floor(trackRange * STUDS_TO_M))
		local nearest, nearestD
		for i, item in ipairs(trackData) do
			local b = blips[i]
			if not b then
				b = make("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(6, 6), BackgroundColor3 = COL.warn, BorderSizePixel = 0, Rotation = 45 }, strip)
				blips[i] = b
			end
			b.Visible = false
			if hrp and fwd.Magnitude > 0.01 then
				local to = item[2] - hrp.Position
				local flat = Vector3.new(to.X, 0, to.Z)
				local d = flat.Magnitude
				if d > 0.5 then
					local angle = math.atan2(fwd.Unit:Cross(flat.Unit).Y, fwd.Unit:Dot(flat.Unit)) -- (+ = to the left)
					local x = math.clamp(0.5 - angle / math.pi * 0.5 * 1.8, 0.02, 0.98)
					local closeness = 1 - math.clamp(d / trackRange, 0, 1)
					b.Position = UDim2.fromScale(x, 0.5)
					b.Size = UDim2.fromOffset(5 + 7 * closeness, 5 + 7 * closeness)
					b.BackgroundTransparency = 0.5 - 0.5 * closeness
					b.Visible = true
					if not nearestD or d < nearestD then
						nearest, nearestD = item, d
						nearest.angle = angle
					end
				end
			end
		end
		for i = #trackData + 1, #blips do
			blips[i].Visible = false
		end
		if nearest then
			local side = math.abs(nearest.angle) < 0.35 and "AHEAD" or (math.abs(nearest.angle) > 2.6 and "BEHIND" or (nearest.angle > 0 and "LEFT" or "RIGHT"))
			trackerNearest.Text = ("NEAREST  %s   %dm   %s   /   %d CONTACT%s"):format(TRACK_NAMES[nearest[1]] or "UNKNOWN", math.floor(nearestD * STUDS_TO_M), side, #trackData, #trackData == 1 and "" or "S")
			trackerNearest.TextColor3 = nearestD < 45 and COL.warn or COL.ice
		else
			trackerNearest.Text = "NO CONTACTS IN RANGE"
			trackerNearest.TextColor3 = COL.muted
		end
	end
end)

--// ENHANCED ORE VISION ------------------------------------------------
local oreLights = {}
local function oreGlow(model, on)
	local light = oreLights[model]
	if on and not light then
		local glow = Config.byId.head.tiers[1].oreGlow
		local part = model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart", true)
		if part then
			light = make("PointLight", { Name = "OreVision", Color = Color3.fromRGB(255, 222, 170), Range = glow.range, Brightness = glow.brightness, Shadows = false }, part)
			oreLights[model] = light
		end
	elseif not on and light then
		light:Destroy()
		oreLights[model] = nil
	end
end
local function refreshOre()
	local on = Config.equippedTier(player, "head") >= 1
	for _, m in ipairs(CollectionService:GetTagged("OreDeposit")) do
		oreGlow(m, on)
	end
end
CollectionService:GetInstanceAddedSignal("OreDeposit"):Connect(function(m)
	oreGlow(m, Config.equippedTier(player, "head") >= 1)
end)
CollectionService:GetInstanceRemovedSignal("OreDeposit"):Connect(function(m)
	oreGlow(m, false)
end)
player:GetAttributeChangedSignal("Mod_head"):Connect(refreshOre)
refreshOre()

--// EFFECTS --------------------------------------------------------------
local function screenPulse(color, strength, time)
	local f = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = color, BackgroundTransparency = 1 - strength, BorderSizePixel = 0, ZIndex = 0 }, gui)
	tween(f, time, { BackgroundTransparency = 1 })
	Debris:AddItem(f, time + 0.1)
end

local function anchorAt(pos, name)
	local p = make("Part", { Name = name, Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, Transparency = 1, Size = Vector3.one * 0.2, Position = pos }, workspace)
	return p
end

local function burn(pos, radius, duration, big)
	local base = anchorAt(pos + Vector3.new(0, 0.3, 0), "ModFireFx")
	local light = make("PointLight", { Color = Color3.fromRGB(255, 140, 60), Range = radius * 2.6, Brightness = 0, Shadows = true }, base)
	tween(light, 0.15, { Brightness = big and 4 or 3 })
	local flames = {}
	local count = big and 7 or 5
	for i = 1, count do
		local a = (i / count) * math.pi * 2
		local r = i == 1 and 0 or radius * (0.45 + 0.35 * math.random())
		local at = make("Attachment", { Position = Vector3.new(math.cos(a) * r, 0, math.sin(a) * r) }, base)
		local fire = make("Fire", { Size = big and 9 or 7, Heat = big and 14 or 10, Color = Color3.fromRGB(255, 120, 40), SecondaryColor = Color3.fromRGB(255, 220, 120) }, at)
		table.insert(flames, fire)
	end
	local embers = make("ParticleEmitter", {
		Rate = big and 40 or 22,
		Lifetime = NumberRange.new(0.6, 1.4),
		Speed = NumberRange.new(4, 9),
		SpreadAngle = Vector2.new(35, 35),
		Acceleration = Vector3.new(0, 6, 0),
		Size = NumberSequence.new(0.12, 0),
		Color = ColorSequence.new(Color3.fromRGB(255, 190, 90), Color3.fromRGB(255, 80, 30)),
		LightEmission = 1,
		Shape = Enum.ParticleEmitterShape.Disc,
		ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume,
	}, base)
	sound(SOUND.whoosh, big and 1.8 or 1.4, 0.45, nil, base) -- the whump as it catches
	local crackle = sound(SOUND.crackle, 0.9, 1.5, nil, base)
	crackle.Looped = true
	task.delay(duration, function()
		embers.Enabled = false
		for _, f in ipairs(flames) do
			f.Enabled = false
		end
		tween(light, 0.6, { Brightness = 0 })
		tween(crackle, 0.4, { Volume = 0 })
		Debris:AddItem(base, 1.6)
	end)
end

local function throwCanister(points, big)
	local can = make("Part", {
		Name = "ModCanister",
		Anchored = true,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		Size = Vector3.new(0.35, 0.7, 0.35),
		Material = Enum.Material.Metal,
		Color = big and Color3.fromRGB(70, 74, 78) or Color3.fromRGB(96, 76, 52),
		CFrame = CFrame.new(points[1]),
	}, workspace)
	local a0 = make("Attachment", { Position = Vector3.new(0, 0.3, 0) }, can)
	local a1 = make("Attachment", { Position = Vector3.new(0, -0.3, 0) }, can)
	make("Trail", { Attachment0 = a0, Attachment1 = a1, Lifetime = 0.25, Color = ColorSequence.new(Color3.fromRGB(255, 170, 80)), Transparency = NumberSequence.new(0.3, 1), LightEmission = 1 }, can)
	make("PointLight", { Color = Color3.fromRGB(255, 150, 70), Range = 6, Brightness = 1.5 }, can)
	sound(SOUND.whoosh, 0.7, 0.9, points[1])
	local t0 = os.clock()
	local conn
	conn = RunService.RenderStepped:Connect(function()
		local f = (os.clock() - t0) * 30 + 1
		local i = math.floor(f)
		if i >= #points then
			conn:Disconnect()
			can:Destroy()
			return
		end
		local p = points[i]:Lerp(points[i + 1], f - i)
		can.CFrame = CFrame.new(p) * CFrame.Angles(f * 0.7, f * 0.4, 0)
	end)
end

event.OnClientEvent:Connect(function(kind, who, a, b, c, d)
	local mine = who == player
	if kind == "oxygen" then
		sound(SOUND.hiss, 1.6, 1.5, a)
		sound(SOUND.servo, 0.5, 0.9, a)
		if mine then
			screenPulse(COL.ice, b and 0.22 or 0.16, 0.9)
			local cam = workspace.CurrentCamera
			local base = cam.FieldOfView
			cam.FieldOfView = base + 4
			TweenService:Create(cam, TweenInfo.new(0.6, Enum.EasingStyle.Quad), { FieldOfView = base }):Play()
		end
	elseif kind == "ping" then
		-- the tracker's pulse: everyone close hears it (that's the point)
		sound(SOUND.electric, math.clamp(b / 60, 0.4, 1.6), 0.55, a)
		sound(SOUND.servo, 0.6, 1.8, a)
		if mine then
			screenPulse(COL.cyan, 0.12, 0.6)
		end
	elseif kind == "track" then
		trackData, trackUntil, trackRange = a, os.clock() + (b or 0), c or trackRange
	elseif kind == "throw" then
		throwCanister(a, b)
	elseif kind == "fire" then
		burn(a, b, c, c >= 3)
	elseif kind == "heal" then
		local char = who and who.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		if root then
			local mist = make("ParticleEmitter", {
				Rate = b and 60 or 25,
				Lifetime = NumberRange.new(0.8, 1.4),
				Speed = NumberRange.new(b and 6 or 1, b and 10 or 2),
				SpreadAngle = Vector2.new(180, 30),
				Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, b and 2.2 or 0.8) }),
				Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 1) }),
				Color = ColorSequence.new(Color3.fromRGB(170, 235, 240)),
				LightEmission = 0.4,
			}, root)
			sound(SOUND.hiss, 1.1, b and 1.1 or 1.35, nil, root)
			task.delay(c or 5, function()
				mist.Enabled = false
				Debris:AddItem(mist, 2)
			end)
		end
		if mine then
			screenPulse(Color3.fromRGB(150, 230, 220), 0.15, 1.2)
		end
	elseif kind == "boost" then
		if a then
			sound(SOUND.whoosh, 1.2, 0.7, a)
			sound(SOUND.servo, 0.7, 0.7, a)
		end
		if mine then
			screenPulse(COL.ice, 0.1, 0.4)
		end
	elseif kind == "block" then
		sfx("blockHit", a)
		if mine then
			screenPulse(COL.cyan, 0.3, 0.5)
		end
	end
end)
