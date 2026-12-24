--[[
	SPINETINGLER - Coffins and recovery chutes (this player's screen)
	------------------------------------------------------------
	LocalScript in StarterPlayerScripts. Only draws what the server says (CoffinService, ChuteService; the ore
	machine's button from OreSystem's OreFx). Sounds go through SpinetinglerSFX where it has them.

	COFFINS (remote CoffinFx, model attribute Hits): the lid is already in pieces, held together. Every blow shoves
	the pieces a little further apart, some drop off along the way, dust and chips fly; the tenth bursts the lid
	and the chains off it.
	CHUTES (remote ChuteFx): pieces land on the tray; the button sinks, the flap lifts, the cogs turn, the pieces
	ride the rollers in, the flap slams, the duct swallows them, then your payout.
	Also the one-line notice at the bottom of the screen: what you picked up, sold, or why something was refused.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")
local Debris = game:GetService("Debris")

local HorrorUI = require(ReplicatedStorage:WaitForChild("HorrorUI"))
local QuotaConfig = require(ReplicatedStorage:WaitForChild("QuotaConfig"))
local C, F = HorrorUI.Colors, HorrorUI.Fonts
local make, tween = HorrorUI.make, HorrorUI.tween

local player = Players.LocalPlayer
local rng = Random.new()

--// CONFIG ------------------------------------------------------
local FALLS_AT = { 3, 5, 7, 9 } -- the blows that knock a piece of the lid right off
local SHIFT = 0.05 -- studs the pieces of the lid move apart with every blow
local SOUNDS = { -- (Roblox's licensed ProSoundEffects library)
	flap = { 9114882891, 0.9, 1.1 }, -- short iron door groan
	slam = { 9117180053, 0.9, 0.8 }, -- oven door dropped shut
	motor = { 9113910297, 0.8, 1 }, -- conveyor, clanky motor
	suck = { 9119740460, 1.4, 0.35 }, -- a swoosh slowed right down: the duct swallowing
	rattle = { 9113381863, 0.7, 0.9 }, -- pieces rattling up the duct
	servo = { 9116494032, 0.6, 0.9 },
	found = { 9116163448, 0.55, 0.8 }, -- a faint crystalline ring
	paid = { 9114650491, 0.45, 1 }, -- counting up
	refuse = { 9120146668, 0.4, 0.55 },
}
--// END CONFIG --------------------------------------------------

local function sfx(kind, pos)
	local s = player.PlayerScripts:FindFirstChild("SpinetinglerSFX")
	local ev = s and s:FindFirstChild("Play")
	if ev then
		ev:Fire(kind, pos)
	end
end

local function sound(key, parent, length)
	local d = SOUNDS[key]
	local s = make("Sound", { SoundId = "rbxassetid://" .. d[1], Volume = d[2], PlaybackSpeed = d[3], RollOffMinDistance = 8, RollOffMaxDistance = 90 }, parent)
	s:Play()
	Debris:AddItem(s, length or 8)
	if length then
		task.delay(length - 0.35, function()
			if s.Parent then
				tween(s, 0.3, { Volume = 0 })
			end
		end)
	end
	return s
end

--// THE NOTICE ----------------------------------------------------
local gui = make("ScreenGui", { Name = "StationNotice", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 30 }, player:WaitForChild("PlayerGui"))
local box = make("CanvasGroup", { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -150), Size = UDim2.fromOffset(460, 44), BackgroundColor3 = C.black, BackgroundTransparency = 0.25, GroupTransparency = 1, Visible = false, BorderSizePixel = 0 }, gui)
HorrorUI.autoScale(box, 1080, 0.65, 1.3)
HorrorUI.stroke(box, C.charcoal, 1)
local accent = make("Frame", { Size = UDim2.new(0, 3, 1, 0), BackgroundColor3 = C.blood, BorderSizePixel = 0 }, box)
local title = HorrorUI.label(box, "", F.heading, 18, C.text, { Position = UDim2.fromOffset(16, 3), Size = UDim2.new(1, -120, 0, 22), TextTruncate = Enum.TextTruncate.AtEnd })
local sub = HorrorUI.label(box, "", F.tech, 11, C.muted, { Position = UDim2.fromOffset(16, 25), Size = UDim2.new(1, -120, 0, 14) })
local amount = HorrorUI.label(box, "", F.title, 22, C.text, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -14, 0, 0), Size = UDim2.new(0, 110, 1, 0), TextXAlignment = Enum.TextXAlignment.Right })
local token = 0
local function notice(a, b, money, color)
	token += 1
	local my = token
	title.Text, sub.Text, amount.Text = a, b or "", money or ""
	accent.BackgroundColor3 = color or C.blood
	box.Visible = true
	tween(box, 0.15, { GroupTransparency = 0 })
	task.delay(3.2, function()
		if my == token then
			tween(box, 0.7, { GroupTransparency = 1 })
			task.wait(0.7)
			box.Visible = my ~= token -- (a group faded right out can leave its last picture on screen)
		end
	end)
end
local function pounds(n)
	return "£" .. tostring(math.floor(n)):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
end

-- a piece of loot into your slots
local known = setmetatable({}, { __mode = "k" })
local function watch(container)
	container.ChildAdded:Connect(function(t)
		local def = t:IsA("Tool") and QuotaConfig.lootById[t:GetAttribute("LootId") or ""]
		if def and not known[t] then
			known[t] = true
			local rarity = QuotaConfig.RARITIES[def.rarity]
			notice(string.upper(def.name), string.upper(def.rarity .. "  -  " .. def.kind), pounds(t:GetAttribute("Value") or 0), rarity.color)
			sfx("itemPickup")
		elseif not def and t:IsA("Tool") then
			known[t] = nil
		end
	end)
end
player.ChildAdded:Connect(function(c)
	if c:IsA("Backpack") then
		watch(c)
	end
end)
if player:FindFirstChildOfClass("Backpack") then
	watch(player:FindFirstChildOfClass("Backpack"))
end
-- (dropped again: picking it up later is news again)
CollectionService:GetInstanceAddedSignal("LootItem"):Connect(function(t)
	t.AncestryChanged:Connect(function()
		if t.Parent == workspace then
			known[t] = nil
		end
	end)
end)

--// PARTICLES AND DEBRIS ------------------------------------------
local function burst(pos, color, n, size, speed)
	local a = make("Attachment", { WorldPosition = pos }, workspace.Terrain)
	local e = make("ParticleEmitter", {
		Texture = "rbxasset://textures/particles/smoke_main.dds", Color = ColorSequence.new(color), LightInfluence = 1,
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.55), NumberSequenceKeypoint.new(1, 1) }),
		Size = NumberSequence.new(size * 0.4, size), Lifetime = NumberRange.new(0.7, 1.6), Speed = NumberRange.new(speed * 0.3, speed),
		SpreadAngle = Vector2.new(180, 180), Drag = 3, Acceleration = Vector3.new(0, 0.6, 0), Rate = 0,
	}, a)
	e:Emit(n)
	Debris:AddItem(a, 2.5)
end

local function chips(pos, color, material, n)
	for _ = 1, n do
		local p = make("Part", {
			Size = Vector3.new(rng:NextNumber(0.1, 0.4), rng:NextNumber(0.06, 0.16), rng:NextNumber(0.1, 0.5)), Color = color, Material = material,
			CanQuery = false, CanTouch = false, CastShadow = false, CFrame = CFrame.new(pos + rng:NextUnitVector() * 0.8) * CFrame.Angles(rng:NextNumber(0, 6), rng:NextNumber(0, 6), 0),
		}, workspace)
		p.AssemblyLinearVelocity = Vector3.new(rng:NextNumber(-9, 9), rng:NextNumber(6, 15), rng:NextNumber(-9, 9))
		p.AssemblyAngularVelocity = rng:NextUnitVector() * 12
		Debris:AddItem(p, rng:NextNumber(1.8, 3))
	end
end

--// COFFINS ---------------------------------------------------------
local coffins = {} -- [model] = { lids = { { parts, rest, off } }, shown = blows drawn so far }
local LOOKS = { stone = { Color3.fromRGB(150, 140, 120), Enum.Material.Limestone }, wood = { Color3.fromRGB(84, 62, 44), Enum.Material.Wood } }

local function lidsOf(m)
	local rec = coffins[m]
	if rec then
		return rec
	end
	rec = { lids = {}, shown = 0 }
	local groups = {}
	for _, p in ipairs(m:GetChildren()) do
		local n = p:IsA("BasePart") and p.Name:match("^Lid(%d+)__")
		if n then
			groups[n] = groups[n] or {}
			table.insert(groups[n], p)
		end
	end
	local mid = m:GetPivot()
	for _, parts in pairs(groups) do
		local biggest = parts[1]
		for _, p in ipairs(parts) do
			if p.Size.Magnitude > biggest.Size.Magnitude then
				biggest = p
			end
		end
		local out = mid:PointToObjectSpace(biggest.Position) * Vector3.new(1, 0, 1)
		local rest = {}
		for _, p in ipairs(parts) do
			rest[p] = p.CFrame
		end
		table.insert(rec.lids, { parts = parts, rest = rest, at = biggest.Position, size = biggest.Size.Magnitude,
			out = mid:VectorToWorldSpace(out.Magnitude > 0.1 and out.Unit or Vector3.xAxis), spin = rng:NextUnitVector() })
	end
	table.sort(rec.lids, function(a, b)
		return a.size < b.size
	end)
	coffins[m] = rec
	m.Destroying:Connect(function()
		coffins[m] = nil
	end)
	return rec
end

-- throws a piece of the lid off (a loose copy, only on this screen)
local function throwOff(lid, force)
	if lid.gone then
		return
	end
	lid.gone = true
	local root
	local model = make("Model", { Name = "LidPiece" }, workspace)
	for _, p in ipairs(lid.parts) do
		if p.Parent then
			local c = p:Clone()
			c.Anchored = false
			c.CanCollide = root == nil
			c.Parent = model
			if root then
				make("WeldConstraint", { Part0 = root, Part1 = c }, c)
			else
				root = c
			end
			p.LocalTransparencyModifier = 1
			p.Transparency = 1
		end
	end
	if root then
		root.AssemblyLinearVelocity = lid.out * rng:NextNumber(7, 12) * force + Vector3.new(0, rng:NextNumber(9, 15) * force, 0)
		root.AssemblyAngularVelocity = lid.spin * 7 * force
	end
	task.delay(5, function()
		for _, p in ipairs(model:GetChildren()) do
			if p:IsA("BasePart") then
				tween(p, 1, { Transparency = 1 })
			end
		end
	end)
	Debris:AddItem(model, 6.2)
end

-- the lid as it looks after `n` blows
local function showDamage(m, n, jolt)
	local rec = lidsOf(m)
	rec.shown = n
	local fallen = 0
	for _, at in ipairs(FALLS_AT) do
		if n >= at then
			fallen += 1
		end
	end
	for i, lid in ipairs(rec.lids) do
		if i <= fallen and #rec.lids > 2 and i <= #rec.lids - 2 then
			if jolt then
				throwOff(lid, 0.7)
			else
				lid.gone = true
				for _, p in ipairs(lid.parts) do
					p.Transparency = 1
				end
			end
		elseif not lid.gone then
			local k = n * SHIFT
			local move = CFrame.new(lid.out * k * 0.8 - Vector3.new(0, k * 0.25 * (i % 2), 0))
			local turn = CFrame.fromAxisAngle(lid.spin, n * 0.012)
			for _, p in ipairs(lid.parts) do
				local goal = move * CFrame.new(lid.at) * turn * CFrame.new(-lid.at) * lid.rest[p]
				if jolt then
					p.CFrame = goal + Vector3.new(0, 0.12, 0) + rng:NextUnitVector() * 0.06
					tween(p, 0.25, { CFrame = goal }, Enum.EasingStyle.Bounce)
				else
					p.CFrame = goal
				end
			end
		end
	end
	if jolt then
		for _, p in ipairs(m:GetChildren()) do -- the chains and the lock jump
			if p:IsA("BasePart") and (p.Name:sub(1, 5) == "Chain" or p.Name:sub(1, 4) == "Lock") then
				local home = p:GetAttribute("Home") or p.CFrame
				p:SetAttribute("Home", home)
				p.CFrame = home * CFrame.new(0, 0.1, 0) * CFrame.Angles(rng:NextNumber(-0.03, 0.03), 0, rng:NextNumber(-0.03, 0.03))
				tween(p, 0.3, { CFrame = home }, Enum.EasingStyle.Elastic)
			end
		end
	end
end

local function swingerSide(m, userId)
	local who = Players:GetPlayerByUserId(userId or 0)
	local hrp = who and who.Character and who.Character:FindFirstChild("HumanoidRootPart")
	local top = m:GetPivot().Position + Vector3.new(0, 2.8, 0)
	return hrp and top:Lerp(Vector3.new(hrp.Position.X, top.Y, hrp.Position.Z), 0.35) or top, who == player
end

local coffinFx = ReplicatedStorage:WaitForChild("CoffinFx", 60)
if coffinFx then
	coffinFx.OnClientEvent:Connect(function(kind, m, n, userId)
		if typeof(m) ~= "Instance" or not m.Parent then
			return
		end
		if kind == "notyours" then
			notice("NOT YOUR COFFIN", "EVERYONE HAS THEIR OWN AT THE HEADQUARTERS")
			return
		end
		local material = m:GetAttribute("Kind") or "wood"
		local look = LOOKS[material]
		local at, mine = swingerSide(m, userId)
		if not mine then
			sfx(material == "stone" and "coffinStone" or "coffinWood", at) -- (your own swing already played it)
		end
		burst(at, Color3.fromRGB(92, 84, 72), 6 + n, 2.4, 6)
		chips(at, look[1], look[2], 3 + math.floor(n / 2))
		showDamage(m, n, true)
		if kind == "break" then
			sfx(material == "stone" and "coffinBreakStone" or "coffinBreakWood", at)
			for _, lid in ipairs(lidsOf(m).lids) do
				throwOff(lid, 1.15)
			end
			for _, p in ipairs(m:GetChildren()) do
				if p:IsA("BasePart") and (p.Name:sub(1, 5) == "Chain" or p.Name:sub(1, 4) == "Lock") then
					local c = p:Clone()
					c.Anchored = false
					c.CanCollide = true
					c.Parent = workspace
					c.AssemblyLinearVelocity = Vector3.new(rng:NextNumber(-8, 8), 12, rng:NextNumber(-8, 8))
					c.AssemblyAngularVelocity = rng:NextUnitVector() * 9
					Debris:AddItem(c, 6)
					p.Transparency = 1
				end
			end
			local mid = m:GetPivot().Position + Vector3.new(0, 2, 0)
			burst(mid, Color3.fromRGB(120, 108, 90), 34, 5, 11)
			chips(mid, look[1], look[2], 16)
			-- stale air and a cold breath of light out of the open box
			local a = make("Attachment", { WorldPosition = mid }, workspace.Terrain)
			local l = make("PointLight", { Color = Color3.fromRGB(255, 206, 130), Range = 14, Brightness = 0 }, a)
			task.delay(0.9, function()
				sound("found", a)
				tween(l, 0.7, { Brightness = 1.6 })
				task.wait(1.6)
				tween(l, 3, { Brightness = 0 })
			end)
			Debris:AddItem(a, 7)
		end
	end)
end
-- one that was already damaged before this screen saw it (joined late, streamed in)
local function onCoffin(m)
	local n = m:GetAttribute("Hits") or 0
	if n > 0 and lidsOf(m).shown ~= n then
		showDamage(m, n, false)
	end
end
CollectionService:GetInstanceAddedSignal("Coffin"):Connect(onCoffin)
for _, m in ipairs(CollectionService:GetTagged("Coffin")) do
	onCoffin(m)
end

--// MACHINES --------------------------------------------------------
-- a button sinking into its housing and coming back (along its own axis: up, tipped towards you)
local function pressButton(part)
	if not part or part:GetAttribute("Busy") then
		return
	end
	part:SetAttribute("Busy", true)
	local home = part.CFrame
	sfx("buttonPress", part.Position)
	tween(part, 0.08, { CFrame = home - Vector3.new(0, 0.16, 0) })
	task.delay(0.45, function()
		tween(part, 0.25, { CFrame = home }, Enum.EasingStyle.Back)
		task.wait(0.3)
		part.CFrame = home
		part:SetAttribute("Busy", nil)
	end)
end

local function animate(time, step)
	local t0 = os.clock()
	while true do
		local k = math.min(1, (os.clock() - t0) / time)
		step(k)
		if k >= 1 then
			return
		end
		RunService.Heartbeat:Wait()
	end
end

local function smooth(k)
	return k * k * (3 - 2 * k)
end

local function runChute(m)
	local root = m.PrimaryPart
	local button = m:FindFirstChild("Button__ButtonRed")
	pressButton(button)
	local rc = root.CFrame
	-- the flap swings up on the hinge along its top edge; the cogs turn about their own centres
	local function pieces(prefix)
		local list = {}
		for _, p in ipairs(m:GetChildren()) do
			if p:IsA("BasePart") and p.Name:sub(1, #prefix) == prefix then
				p:SetAttribute("Rest", p:GetAttribute("Rest") or rc:ToObjectSpace(p.CFrame))
				table.insert(list, p)
			end
		end
		return list
	end
	local flap, cogA, cogB = pieces("Flap__"), pieces("CogA__"), pieces("CogB__")
	local hinge = Vector3.new(0, 6.3, -2.43)
	local function setFlap(a)
		for _, p in ipairs(flap) do
			p.CFrame = rc * CFrame.new(hinge) * CFrame.Angles(a, 0, 0) * CFrame.new(-hinge) * p:GetAttribute("Rest")
		end
	end
	local function turn(list, centre, a)
		for _, p in ipairs(list) do
			p.CFrame = rc * CFrame.new(centre) * CFrame.Angles(a, 0, 0) * CFrame.new(-centre) * p:GetAttribute("Rest")
		end
	end
	local beacon = m:FindFirstChild("Beacon__RedGlow")
	local light = beacon and (beacon:FindFirstChild("Spin") or make("PointLight", { Name = "Spin", Color = Color3.fromRGB(255, 50, 30), Range = 14, Brightness = 0, Shadows = false }, beacon))
	local coA, coB = cogA[1] and cogA[1]:GetAttribute("Rest").Position, cogB[1] and cogB[1]:GetAttribute("Rest").Position
	sound("motor", root, 4)
	task.spawn(function() -- the drive: cogs and beacon for the whole cycle
		local a = 0
		local t0, last = os.clock(), os.clock()
		while os.clock() - t0 < 3.9 and m.Parent do
			local now = os.clock()
			local e = now - t0
			a += (now - last) * 7 * math.clamp(e / 0.5, 0, 1) * math.clamp((3.9 - e) / 0.8, 0, 1)
			last = now
			if coA then
				turn(cogA, Vector3.new(coA.X, 6.2, coA.Z), a)
			end
			if coB then
				turn(cogB, Vector3.new(coB.X, 4.05, coB.Z), -a * 1.42)
			end
			if light then
				light.Brightness = (math.sin(e * 14) > 0) and 2.2 or 0.1
			end
			RunService.Heartbeat:Wait()
		end
		if light then
			light.Brightness = 0
		end
	end)
	task.wait(0.25)
	sound("flap", root)
	animate(0.55, function(k)
		setFlap(-smooth(k) * 1.35)
	end)
	-- along the rollers and in
	local items = m:FindFirstChild("Items")
	for i, v in ipairs(items and items:GetChildren() or {}) do
		local from = rc:ToObjectSpace(v:GetPivot())
		task.delay(i * 0.04, function()
			animate(0.8, function(k)
				if v.Parent then
					v:PivotTo(rc * CFrame.new(0, math.sin(k * 40) * 0.02, smooth(k) * 4.6) * from)
				end
			end)
		end)
	end
	task.wait(0.85)
	animate(0.22, function(k)
		setFlap(-(1 - k * k) * 1.35)
	end)
	sound("slam", root)
	burst(rc * Vector3.new(0, 4, -3), Color3.fromRGB(80, 72, 62), 10, 2, 5)
	sound("suck", root, 2)
	sound("rattle", root, 1.8)
	-- the lump going up the duct: every joint jumps in turn
	local duct = make("Part", { Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, Transparency = 1, Size = Vector3.one, CFrame = rc * CFrame.new(0, 10, 0) }, workspace)
	tween(duct, 1.3, { CFrame = rc * CFrame.new(0, 25, 0) }, Enum.EasingStyle.Linear)
	task.spawn(function()
		for _ = 1, 5 do
			burst(duct.Position, Color3.fromRGB(70, 60, 52), 3, 1.6, 4)
			task.wait(0.25)
		end
	end)
	Debris:AddItem(duct, 2)
end

local chuteFx = ReplicatedStorage:WaitForChild("ChuteFx", 60)
if chuteFx then
	chuteFx.OnClientEvent:Connect(function(kind, m, a, b)
		if typeof(m) ~= "Instance" or not m.Parent then
			return
		end
		if kind == "place" and typeof(a) == "Instance" then
			local goal = a:GetPivot()
			sfx("itemPlace", goal.Position)
			animate(0.18, function(k)
				if a.Parent then
					a:PivotTo(goal + Vector3.new(0, (1 - k * k) * 0.8, 0))
				end
			end)
		elseif kind == "run" then
			runChute(m)
		elseif kind == "empty" then
			pressButton(m:FindFirstChild("Button__ButtonRed"))
		elseif kind == "denied" then
			notice(tostring(a), "RECOVERY CHUTE")
			sound("refuse", m.PrimaryPart, 1)
		elseif kind == "sold" then
			notice(("%d ITEM%s SOLD"):format(a, a == 1 and "" or "S"), "PAID TO YOU  -  COUNTS TOWARDS THE TEAM QUOTA", "+" .. pounds(b), Color3.fromRGB(110, 160, 110))
			sound("paid", m.PrimaryPart, 2)
		end
	end)
end

-- the ore machine's button (the rest of that machine is OreClient's)
task.spawn(function()
	local folder = ReplicatedStorage:WaitForChild("OreSystem", 60)
	local fx = folder and folder:WaitForChild("OreFx", 30)
	if fx then
		fx.OnClientEvent:Connect(function(kind, station)
			if (kind == "sold" or kind == "denied") and typeof(station) == "Instance" and station:IsA("Model") then
				pressButton(station:FindFirstChild("Button__ButtonRed", true))
			end
		end)
	end
end)
