--[[
	SPINETINGLER - The Abandoned Mansion (each player's screen)
	------------------------------------------------------------
	SETUP: LocalScript in StarterPlayer > StarterPlayerScripts. Needs ReplicatedStorage >
	SakasamaModel, HorrorUI, UIState, and the MansionEvent / MansionAction remotes (MansionAI
	makes them).

	- Builds and animates the Sakasama from the invisible root the server moves (smoothed, so it
	  never stutters), and plays its sounds: crawling, creaking wood, scraping, breathing and
	  whispers, and a chase that gets louder the closer it is.
	- Hiding: your view from inside the cupboard, looking out through the gap in the doors, with a
	  little room to look about. Leave with Space, E or the button (not while it's looking in).
	  The doors swing / slide when anyone climbs in or out.
	- Being found: the face comes through the doors, then the jumpscare. Being caught: a red hit.
	- PAPERS COLLECTED x/5 (top of the screen, only in the mansion), the "THE SEAL HAS BEEN
	  BROKEN" message, and the seal's rumble.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Debris = game:GetService("Debris")

local Sakasama = require(ReplicatedStorage:WaitForChild("SakasamaModel"))
local HorrorUI = require(ReplicatedStorage:WaitForChild("HorrorUI"))
local UIState = require(ReplicatedStorage:WaitForChild("UIState"))
local C = HorrorUI.Colors

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera
local eventRemote = ReplicatedStorage:WaitForChild("MansionEvent")
local actionRemote = ReplicatedStorage:WaitForChild("MansionAction")

--// CONFIG ------------------------------------------------------
local ANIMATE_RANGE = 220 -- studs: further away than this it isn't animated
local SMOOTH = 14 -- how quickly the drawn body catches up with the server's root
local HIDE_LOOK = 38 -- degrees you can turn your head while hiding
local SOUNDS = {
	crawl = { "rbxassetid://9120634046", 0.5 }, -- claws on wood (looped while it moves)
	scrape = { "rbxassetid://9116327919", 0.55 }, -- dragging along a wall / ceiling
	creak = { "rbxassetid://9120838740", 0.6 }, -- a floorboard giving
	breath = { "rbxassetid://9120494643", 0.45 }, -- its breathing (looped, close by)
	whisper = { "rbxassetid://2643071410", 0.35 }, -- whispering while it watches you
	spotted = { "rbxassetid://6929727004", 0.9 }, -- it has seen someone
	chase = { "rbxassetid://87137334865541", 0.0 }, -- the chase (a heartbeat, louder when close)
	inspect = { "rbxassetid://9120718279", 0.7 }, -- a door eased open
	scream = { "rbxassetid://85438846694496", 1.0 }, -- the jumpscare
	bite = { "rbxassetid://9125467298", 1.0 },
	gulp = { "rbxassetid://9113859745", 0.9 },
	hit = { "rbxassetid://7385343500", 0.8 },
	drop = { "rbxassetid://84939363835764", 0.9 },
	paper = { "rbxassetid://88417291126033", 0.7 },
	rumble = { "rbxassetid://9112775181", 1.0 },
	door = { "rbxassetid://9120838740", 0.45 },
}
--// END CONFIG --------------------------------------------------

local function flatLook(v)
	local f = Vector3.new(v.X, 0, v.Z)
	return f.Magnitude > 0.01 and f.Unit or Vector3.new(0, 0, -1)
end

local function serverNow()
	return workspace:GetServerTimeNow()
end

local soundHolder = Instance.new("Folder")
soundHolder.Name = "MansionSounds"
soundHolder.Parent = workspace.Terrain

-- a one-shot sound at a point (or on the screen if pos is nil)
local function play(kind, pos, volume, speed)
	local def = SOUNDS[kind]
	if not def then
		return
	end
	local s = Instance.new("Sound")
	s.SoundId = def[1]
	s.Volume = (volume or 1) * def[2]
	s.PlaybackSpeed = speed or 1
	s.RollOffMinDistance = 8
	s.RollOffMaxDistance = 140
	s.RollOffMode = Enum.RollOffMode.InverseTapered
	local holder
	if pos then
		holder = Instance.new("Attachment")
		holder.WorldPosition = pos
		holder.Parent = workspace.Terrain
		s.Parent = holder
	else
		s.Parent = soundHolder
	end
	s:Play()
	s.Ended:Connect(function()
		(holder or s):Destroy()
	end)
	Debris:AddItem(holder or s, 12)
	return s
end

local function shake(power, time)
	local t0 = os.clock()
	local conn
	conn = RunService.RenderStepped:Connect(function()
		local a = os.clock() - t0
		if a > time then
			conn:Disconnect()
			return
		end
		local k = power * (1 - a / time)
		camera.CFrame = camera.CFrame * CFrame.Angles(math.rad((math.random() - 0.5) * k), math.rad((math.random() - 0.5) * k), 0)
	end)
end

--// THE SCREEN ------------------------------------------------------
local gui = Instance.new("ScreenGui")
gui.Name = "MansionUI"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 6
gui.Parent = player:WaitForChild("PlayerGui")

-- a red flash over everything
local flash = HorrorUI.make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(120, 0, 0), BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 50 }, gui)
local function redFlash(amount, time)
	flash.BackgroundTransparency = 1 - amount
	HorrorUI.tween(flash, time or 0.6, { BackgroundTransparency = 1 })
end

-- PAPERS COLLECTED x/5
local counter, counterStroke = HorrorUI.panel(gui, {
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 58),
	Size = UDim2.fromOffset(236, 38),
	Visible = false,
}, { bracketLength = 8, scratchAlpha = 0.7 })
local counterTag = HorrorUI.tag(counter, "// THE SEAL", { Position = UDim2.fromOffset(10, 3), Size = UDim2.fromOffset(120, 12) })
local counterText = HorrorUI.label(counter, "PAPERS COLLECTED: 0/5", HorrorUI.Fonts.heading, 17, C.text, {
	Position = UDim2.fromOffset(10, 13),
	Size = UDim2.new(1, -20, 0, 22),
})
local pips = {}
for i = 1, 5 do
	pips[i] = HorrorUI.make("Frame", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -10 - (5 - i) * 11, 0, 5),
		Size = UDim2.fromOffset(7, 7),
		BackgroundColor3 = C.charcoal,
		BorderSizePixel = 0,
		Rotation = 45,
	}, counter)
end
counterTag.TextTransparency = 0.2

-- a small line under the counter ("Alex found a paper")
local toast = HorrorUI.label(gui, "", HorrorUI.Fonts.body, 15, C.muted, {
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 100),
	Size = UDim2.fromOffset(400, 20),
	TextXAlignment = Enum.TextXAlignment.Center,
	TextTransparency = 1,
})

-- the big message when the seal breaks
local bigTitle = HorrorUI.label(gui, "THE SEAL HAS BEEN BROKEN", HorrorUI.Fonts.title, 46, C.bloodBright, {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.36),
	Size = UDim2.fromOffset(900, 60),
	TextXAlignment = Enum.TextXAlignment.Center,
	TextTransparency = 1,
	TextStrokeTransparency = 1,
	TextStrokeColor3 = Color3.new(0, 0, 0),
	ZIndex = 20,
})
local bigSub = HorrorUI.label(gui, "EXIT UNLOCKED", HorrorUI.Fonts.heading, 22, C.text, {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.36 + 0.06),
	Size = UDim2.fromOffset(600, 30),
	TextXAlignment = Enum.TextXAlignment.Center,
	TextTransparency = 1,
	ZIndex = 20,
})

local function mansionModel()
	local rooms = workspace:FindFirstChild("TombRooms")
	if not rooms then
		return nil
	end
	for _, r in ipairs(rooms:GetChildren()) do
		if r:GetAttribute("Biome") == "Mansion" then
			return r
		end
	end
	return nil
end

local shownFound = -1
local function refreshCounter(animate)
	local m = mansionModel()
	local inside = m and player:GetAttribute("Biome") == "Mansion" and UIState.gameplay()
	counter.Visible = inside and true or false
	if not m then
		return
	end
	local found = m:GetAttribute("PapersFound") or 0
	local need = m:GetAttribute("PapersNeeded") or 5
	counterText.Text = ("PAPERS COLLECTED: %d/%d"):format(found, need)
	for i, p in ipairs(pips) do
		p.Visible = i <= need
		p.BackgroundColor3 = i <= found and C.bloodBright or C.charcoal
	end
	if found >= need then
		counterText.TextColor3 = C.bloodBright
		counterTag.Text = "// THE SEAL IS BROKEN"
	else
		counterText.TextColor3 = C.text
		counterTag.Text = "// THE SEAL"
	end
	if animate and found ~= shownFound and counter.Visible then
		counter.Size = UDim2.fromOffset(262, 44)
		HorrorUI.tween(counter, 0.45, { Size = UDim2.fromOffset(236, 38) }, Enum.EasingStyle.Back)
		counterStroke.Color = C.bloodBright
		HorrorUI.tween(counterStroke, 1.2, { Color = C.charcoal })
		local pip = pips[found]
		if pip then
			pip.Size = UDim2.fromOffset(14, 14)
			HorrorUI.tween(pip, 0.5, { Size = UDim2.fromOffset(7, 7) }, Enum.EasingStyle.Back)
		end
		HorrorUI.glitch(counterText, 0.2)
	end
	shownFound = found
end
task.spawn(function()
	while true do
		refreshCounter(false)
		task.wait(0.5)
	end
end)

--// HIDING (your view from inside) --------------------------------------
local hideGui = HorrorUI.make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false, ZIndex = 5 }, gui)
-- the louvred doors: dark slats you can just see between, and a gap down the middle where they meet
for _, side in ipairs({ 0, 1 }) do
	local door = HorrorUI.make("Frame", {
		AnchorPoint = Vector2.new(side, 0),
		Position = UDim2.fromScale(side, 0),
		Size = UDim2.new(0.47, 0, 1, 0),
		BackgroundColor3 = Color3.fromRGB(12, 8, 6),
		BackgroundTransparency = 0.45,
		BorderSizePixel = 0,
		ZIndex = 5,
	}, hideGui)
	for i = 0, 15 do
		HorrorUI.make("Frame", {
			Position = UDim2.fromScale(0, i / 16),
			Size = UDim2.new(1, 0, 1 / 16, -5),
			BackgroundColor3 = Color3.fromRGB(16, 11, 8),
			BackgroundTransparency = 0.06,
			BorderSizePixel = 0,
			ZIndex = 6,
		}, door)
	end
end
local vignette = HorrorUI.make("ImageLabel", {
	Size = UDim2.fromScale(1, 1),
	BackgroundTransparency = 1,
	Image = "rbxassetid://6431358018",
	ImageColor3 = Color3.new(0, 0, 0),
	ImageTransparency = 0.05,
	ZIndex = 7,
}, hideGui)
local leaveButton = HorrorUI.make("TextButton", {
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -40),
	Size = UDim2.fromOffset(180, 34),
	BackgroundColor3 = C.panel,
	BackgroundTransparency = 0.2,
	BorderSizePixel = 0,
	Text = "LEAVE  [SPACE]",
	FontFace = HorrorUI.Fonts.button,
	TextSize = 16,
	TextColor3 = C.text,
	AutoButtonColor = false,
	ZIndex = 9,
}, hideGui)
HorrorUI.stroke(leaveButton, C.charcoalLight)
local function leaveText()
	local pref = UserInputService.PreferredInput
	leaveButton.Text = pref == Enum.PreferredInput.Gamepad and "LEAVE  [A]" or pref == Enum.PreferredInput.Touch and "LEAVE" or "LEAVE  [SPACE]"
end
leaveText()
UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(leaveText)
local holdBreath = HorrorUI.label(hideGui, "DON'T MOVE.", HorrorUI.Fonts.title, 28, C.bloodBright, {
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -40),
	Size = UDim2.fromOffset(400, 34),
	TextXAlignment = Enum.TextXAlignment.Center,
	Visible = false,
	ZIndex = 9,
})

local hidingIn = nil -- the hide model you're in
local hideYaw, hidePitch = 0, 0
local savedCameraType = nil

local function hideModelById(id)
	local m = mansionModel()
	local hides = m and m:FindFirstChild("Hides")
	if not hides then
		return nil
	end
	for _, h in ipairs(hides:GetChildren()) do
		if h:GetAttribute("HideId") == id then
			return h
		end
	end
	return nil
end

local function setOwnBodyVisible(visible)
	local char = player.Character
	if not char then
		return
	end
	for _, d in ipairs(char:GetDescendants()) do
		if d:IsA("BasePart") or d:IsA("Decal") then
			d.LocalTransparencyModifier = visible and 0 or 1
		end
	end
end

local function requestLeave()
	if hidingIn then
		actionRemote:FireServer("Unhide")
	end
end
leaveButton.Activated:Connect(requestLeave)
UserInputService.InputBegan:Connect(function(input, processed)
	if not hidingIn then
		return
	end
	if input.KeyCode == Enum.KeyCode.Space or input.KeyCode == Enum.KeyCode.E or input.KeyCode == Enum.KeyCode.ButtonA or input.KeyCode == Enum.KeyCode.ButtonB then
		requestLeave()
	end
end)

-- the doors of a hiding place open and close (everyone sees this)
local function animateDoors(h, hold)
	for _, name in ipairs({ "DoorL", "DoorR" }) do
		local d = h:FindFirstChild(name)
		if d and not d:GetAttribute("Animating") then
			d:SetAttribute("Animating", true)
			local home = d.CFrame
			local side = d:GetAttribute("Side") or 1
			local open
			if h:GetAttribute("Kind") == "Closet" then
				open = home * CFrame.new(side * d.Size.X * 0.8, 0, 0)
			else
				-- hinged on its outer edge, swinging out into the room
				local hinge = home * CFrame.new(side * d.Size.X / 2, 0, 0)
				open = hinge * CFrame.Angles(0, side * math.rad(70), 0) * CFrame.new(-side * d.Size.X / 2, 0, 0)
			end
			local info = TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
			TweenService:Create(d, info, { CFrame = open }):Play()
			task.delay(0.28 + (hold or 0.35), function()
				local back = TweenService:Create(d, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { CFrame = home })
				back:Play()
				back.Completed:Wait()
				d.CFrame = home
				d:SetAttribute("Animating", nil)
			end)
		end
	end
	local pp = h:FindFirstChild("PromptPart")
	if pp then
		play("door", pp.Position, 1, 1.1 + math.random() * 0.2)
	end
end

local watchedHides = {}
local function watchHides()
	local m = mansionModel()
	local hides = m and m:FindFirstChild("Hides")
	if not hides then
		return
	end
	for _, h in ipairs(hides:GetChildren()) do
		if not watchedHides[h] then
			watchedHides[h] = true
			h:GetAttributeChangedSignal("Occupant"):Connect(function()
				animateDoors(h)
			end)
			h.Destroying:Connect(function()
				watchedHides[h] = nil
			end)
		end
	end
end

local function startHiding(h)
	hidingIn = h
	hideYaw, hidePitch = 0, 0
	savedCameraType = camera.CameraType
	camera.CameraType = Enum.CameraType.Scriptable
	hideGui.Visible = true
	setOwnBodyVisible(false)
	UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter
end
local function stopHiding()
	if not hidingIn then
		return
	end
	hidingIn = nil
	hideGui.Visible = false
	camera.FieldOfView = 70
	setOwnBodyVisible(true)
	camera.CameraType = savedCameraType or Enum.CameraType.Custom
	if camera.CameraType == Enum.CameraType.Scriptable then
		camera.CameraType = Enum.CameraType.Custom
	end
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum then
		camera.CameraSubject = hum
	end
end

local function watchCharacter(char)
	stopHiding()
	jumpscare = nil
	camera.CameraType = Enum.CameraType.Custom
	camera.FieldOfView = 70
	char:GetAttributeChangedSignal("Hiding"):Connect(function()
		local id = char:GetAttribute("Hiding")
		if id then
			local h = hideModelById(id)
			if h then
				startHiding(h)
			end
		else
			stopHiding()
		end
	end)
end
if player.Character then
	watchCharacter(player.Character)
end
player.CharacterAdded:Connect(watchCharacter)

-- looking around inside a hiding place: the mouse, a finger dragged on the screen, or the right stick
local hideStick = Vector2.zero
UserInputService.InputChanged:Connect(function(input, processed)
	if not hidingIn then
		return
	end
	if input.UserInputType == Enum.UserInputType.MouseMovement or (input.UserInputType == Enum.UserInputType.Touch and not processed) then
		local k = input.UserInputType == Enum.UserInputType.Touch and 0.35 or 0.25
		hideYaw = math.clamp(hideYaw - input.Delta.X * k, -HIDE_LOOK, HIDE_LOOK)
		hidePitch = math.clamp(hidePitch - input.Delta.Y * k, -25, 20)
	elseif input.KeyCode == Enum.KeyCode.Thumbstick2 then
		hideStick = Vector2.new(input.Position.X, input.Position.Y)
	end
end)
RunService.RenderStepped:Connect(function(dt)
	if not hidingIn then
		hideStick = Vector2.zero
		return
	end
	if hideStick.Magnitude > 0.15 then
		hideYaw = math.clamp(hideYaw - hideStick.X * 90 * dt, -HIDE_LOOK, HIDE_LOOK)
		hidePitch = math.clamp(hidePitch + hideStick.Y * 60 * dt, -25, 20)
	end
end)

--// THE CREATURE ---------------------------------------------------------
local creatures = {} -- [root] = { rig, cf, loops, ... }
local jumpscare = nil -- { t0, rig } while you're being eaten

local function loopSound(kind, parent)
	local def = SOUNDS[kind]
	local s = Instance.new("Sound")
	s.SoundId = def[1]
	s.Looped = true
	s.Volume = 0
	s.RollOffMinDistance = 6
	s.RollOffMaxDistance = 120
	s.RollOffMode = Enum.RollOffMode.InverseTapered
	s.Parent = parent
	s:Play()
	return s
end

local function addCreature(root)
	if creatures[root] then
		return
	end
	local rig = Sakasama.build()
	rig.model.Parent = workspace
	local ear = Instance.new("Attachment")
	ear.Name = "SakasamaSounds"
	ear.Parent = workspace.Terrain
	local c = {
		root = root,
		rig = rig,
		cf = root.CFrame,
		ear = ear,
		crawl = loopSound("crawl", ear),
		breath = loopSound("breath", ear),
		chase = loopSound("chase", soundHolder),
		nextCreak = os.clock() + 3,
		nextWhisper = 0,
		lastState = nil,
		lastPos = root.Position,
	}
	c.chase.RollOffMaxDistance = 100000
	creatures[root] = c
end

local function removeCreature(root)
	local c = creatures[root]
	if not c then
		return
	end
	creatures[root] = nil
	c.rig.model:Destroy()
	c.ear:Destroy()
	c.chase:Destroy()
end

CollectionService:GetInstanceAddedSignal("Sakasama"):Connect(addCreature)
CollectionService:GetInstanceRemovedSignal("Sakasama"):Connect(removeCreature)
for _, r in ipairs(CollectionService:GetTagged("Sakasama")) do
	addCreature(r)
end

local function myHead()
	local char = player.Character
	return char and char:FindFirstChild("Head")
end

local function updateCreature(c, dt)
	local root = c.root
	if not root.Parent then
		removeCreature(root)
		return
	end
	-- follow the root smoothly
	c.cf = c.cf:Lerp(root.CFrame, 1 - math.exp(-SMOOTH * dt))
	local pos = c.cf.Position
	c.ear.WorldPosition = pos + c.cf.UpVector * 2
	local state = root:GetAttribute("State")
	local camPos = camera.CFrame.Position
	local dist = (camPos - pos).Magnitude

	-- sounds: crawling while it moves, breathing up close, a creak now and then
	local moved = (pos - c.lastPos).Magnitude / math.max(dt, 1e-3)
	c.lastPos = pos
	local moving = math.clamp(moved / 12, 0, 1)
	local surface = root:GetAttribute("Surface")
	c.crawl.Volume = moving * SOUNDS.crawl[2]
	c.crawl.PlaybackSpeed = 0.8 + moving * 0.6
	c.crawl.SoundId = (surface == "Floor") and SOUNDS.crawl[1] or SOUNDS.scrape[1]
	c.breath.Volume = SOUNDS.breath[2] * ((state == "Inspect" or state == "Stalk" or state == "Linger") and 1.4 or 0.7)
	if os.clock() > c.nextCreak then
		c.nextCreak = os.clock() + 4 + math.random() * 7
		play("creak", pos + Vector3.new(math.random(-8, 8), 0, math.random(-8, 8)), 0.8 + math.random() * 0.4, 0.8 + math.random() * 0.4)
	end
	if state == "Stalk" and os.clock() > c.nextWhisper then
		c.nextWhisper = os.clock() + 5
		play("whisper", pos, 1, 0.9)
	end
	-- the chase: louder the closer it is, only while it's after someone
	local chasing = state == "Chase" or state == "Attack"
	local want = chasing and math.clamp(1.3 - dist / 90, 0.15, 1) or 0
	c.chase.Volume = c.chase.Volume + (want - c.chase.Volume) * math.min(1, dt * 3)
	c.chase.PlaybackSpeed = 1 + (chasing and math.clamp(1 - dist / 60, 0, 0.6) or 0)
	if state ~= c.lastState then
		if state == "Inspect" then
			play("inspect", pos, 1, 0.8)
		end
		c.lastState = state
	end

	if dist > ANIMATE_RANGE then
		c.rig.model.Parent = nil
		return
	end
	c.rig.model.Parent = workspace

	-- what it's looking at: the target, the hiding place, or you if you're near and it's idle
	local look = root:GetAttribute("LookAt")
	local inspectAt, inspectK = nil, 0
	local inspectId = root:GetAttribute("Inspect")
	if inspectId and inspectId ~= 0 then
		local h = hideModelById(inspectId)
		local pp = h and h:FindFirstChild("PromptPart")
		if pp then
			inspectAt = pp.Position + pp.CFrame.LookVector * 0 - Vector3.new(0, 0.2, 0)
			-- (to the front face of the doors, right at the seam)
			local inside = h:FindFirstChild("Inside")
			if inside then
				inspectAt = Vector3.new(inspectAt.X, inside.Position.Y + 4.5, inspectAt.Z)
			end
			local t = serverNow() - (root:GetAttribute("InspectT0") or serverNow())
			inspectK = math.clamp(t / 1.8, 0, 1)
			look = inspectAt
		end
	end
	if not look then
		local head = myHead()
		if head and (head.Position - pos).Magnitude < 30 and state ~= "Chase" then
			look = head.Position
		end
	end
	local victim = root:GetAttribute("Victim")
	local eating = victim and victim ~= 0
	if eating then
		local vp = Players:GetPlayerByUserId(victim)
		local vh = vp and vp.Character and vp.Character:FindFirstChild("Head")
		look = vh and vh.Position or look
	end
	Sakasama.pose(c.rig, c.cf, dt, {
		-- (it walks upright on the floor; on a wall or the ceiling it is always on all fours)
		posture = surface == "Floor" and (root:GetAttribute("Posture") or 1) or 0,
		-- the hair parts to show the face when it stares into your hiding place
		reveal = (state == "Inspect" and inspectK > 0.85) and 1 or 0,
		look = look,
		inspect = inspectK,
		inspectAt = inspectAt,
		mouth = eating and 1 or (state == "Chase" and 0.35 or (state == "Inspect" and inspectK > 0.9 and 0.15 or 0)),
		lunge = eating and 1 or (state == "Attack" and 0.8 or 0),
		twitch = state ~= "Inspect",
		surface = surface,
	})
end

RunService.RenderStepped:Connect(function(dt)
	for root, c in pairs(creatures) do
		updateCreature(c, dt)
	end
	-- the view from inside the cupboard
	if hidingIn then
		if not hidingIn.Parent then
			stopHiding()
		else
			local inside = hidingIn:FindFirstChild("Inside")
			if inside then
				local eye = inside.Position + Vector3.new(0, 4.6, 0)
				local base = CFrame.lookAt(eye, eye + flatLook(inside.CFrame.LookVector))
				local cf = base * CFrame.Angles(0, math.rad(hideYaw), 0) * CFrame.Angles(math.rad(hidePitch), 0, 0)
				-- breathing sway, and a tremble while it's looking in
				local inspecting = hidingIn:GetAttribute("Inspecting")
				local tremble = inspecting and 0.25 or 0.04
				cf = cf * CFrame.Angles(math.rad(math.sin(os.clock() * 1.7) * 0.4 + (math.random() - 0.5) * tremble), math.rad((math.random() - 0.5) * tremble), 0)
				camera.CFrame = cf
				camera.FieldOfView = 62
				UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter
				leaveButton.Visible = not inspecting
				holdBreath.Visible = inspecting and true or false
				vignette.ImageColor3 = inspecting and Color3.fromRGB(40, 0, 0) or Color3.new(0, 0, 0)
			end
			-- the doors themselves are drawn by the slatted overlay, not the 3D parts
			for _, name in ipairs({ "DoorL", "DoorR" }) do
				local d = hidingIn:FindFirstChild(name)
				if d then
					d.LocalTransparencyModifier = 1
				end
			end
		end
	end
	-- being eaten: wrenched round to its face
	if jumpscare then
		local a = os.clock() - jumpscare.t0
		local c = jumpscare.c
		if a > 1.6 or not c or not c.root.Parent then
			jumpscare = nil
		else
			local face = Sakasama.face(c.rig)
			local dist = 3.2 - math.min(a / 0.5, 1) * 1.9
			local eye = face.Position + face.LookVector * dist
			camera.CameraType = Enum.CameraType.Scriptable
			camera.CFrame = CFrame.lookAt(eye, face.Position) * CFrame.Angles(math.rad((math.random() - 0.5) * 6), math.rad((math.random() - 0.5) * 6), math.rad((math.random() - 0.5) * 8))
			camera.FieldOfView = 55 + a * 25
		end
	end
end)

-- after a hide, put the doors' look back
local function restoreDoors(h)
	for _, name in ipairs({ "DoorL", "DoorR" }) do
		local d = h and h:FindFirstChild(name)
		if d then
			d.LocalTransparencyModifier = 0
		end
	end
end
local lastHide = nil
RunService.Heartbeat:Connect(function()
	if lastHide ~= hidingIn then
		restoreDoors(lastHide)
		lastHide = hidingIn
	end
end)

local function nearestCreature()
	local best, bestD
	for _, c in pairs(creatures) do
		local d = (c.cf.Position - camera.CFrame.Position).Magnitude
		if not bestD or d < bestD then
			best, bestD = c, d
		end
	end
	return best
end

--// WHAT THE SERVER TELLS US ------------------------------------------------
eventRemote.OnClientEvent:Connect(function(kind, a, b, c, d)
	if kind == "Spotted" then
		local cr = nearestCreature()
		if cr then
			play("spotted", cr.cf.Position, a == player.UserId and 1.1 or 0.7, 0.9 + math.random() * 0.2)
		end
		if a == player.UserId then
			redFlash(0.25, 0.8)
			shake(1.2, 0.4)
		end
	elseif kind == "Hit" then
		local victim = Players:GetPlayerByUserId(a)
		local head = victim and victim.Character and victim.Character:FindFirstChild("Head")
		play("hit", head and head.Position, 1)
		play("bite", head and head.Position, 0.8, 1.2)
		if a == player.UserId then
			redFlash(0.7, 1)
			shake(4, 0.5)
		end
	elseif kind == "Found" then
		local cr = nearestCreature()
		local h = hideModelById(a)
		if h then
			animateDoors(h, 1.0)
		end
		local where = cr and cr.cf.Position
		play("scream", where, b == player.UserId and 0 or 1)
		if b == player.UserId then
			-- the jumpscare
			stopHiding()
			jumpscare = { t0 = os.clock(), c = cr }
			play("scream", nil, 1.2)
			task.delay(0.35, function()
				play("bite", nil, 1.1)
				redFlash(0.85, 1.4)
			end)
			task.delay(1.0, function()
				play("gulp", nil, 1)
			end)
			shake(6, 1.4)
		else
			task.delay(0.6, function()
				play("bite", where, 1)
			end)
			task.delay(1.2, function()
				play("gulp", where, 1)
			end)
		end
	elseif kind == "Paper" then
		play("paper", nil, 1, 0.75)
		play("whisper", typeof(d) == "Vector3" and d or nil, 0.6, 1.3)
		toast.Text = ("%s found a paper"):format(tostring(c))
		toast.TextTransparency = 0
		HorrorUI.tween(toast, 3, { TextTransparency = 1 }, Enum.EasingStyle.Quint, Enum.EasingDirection.In)
		refreshCounter(true)
	elseif kind == "Unlocked" then
		refreshCounter(true)
		if player:GetAttribute("Biome") ~= "Mansion" then
			return
		end
		play("rumble", nil, 1, 0.8)
		task.delay(1.4, function()
			play("rumble", nil, 0.8, 0.6)
		end)
		shake(2, 2.5)
		bigTitle.TextTransparency = 1
		bigTitle.TextStrokeTransparency = 1
		bigSub.TextTransparency = 1
		HorrorUI.tween(bigTitle, 0.8, { TextTransparency = 0, TextStrokeTransparency = 0.4 })
		HorrorUI.glitch(bigTitle, 0.4)
		task.delay(1.2, function()
			HorrorUI.tween(bigSub, 0.6, { TextTransparency = 0 })
		end)
		task.delay(5, function()
			HorrorUI.tween(bigTitle, 1.5, { TextTransparency = 1, TextStrokeTransparency = 1 })
			HorrorUI.tween(bigSub, 1.5, { TextTransparency = 1 })
		end)
	elseif kind == "Drop" then
		if typeof(a) == "Vector3" then
			task.delay(0.35, function()
				play("drop", a, 1.2, 0.6)
			end)
		end
	end
end)

-- keep the hiding places' doors hooked up as the mansion streams in
task.spawn(function()
	while true do
		watchHides()
		task.wait(2)
	end
end)

-- if you die or get eaten while hiding, give the camera back
player.CharacterRemoving:Connect(function()
	stopHiding()
	jumpscare = nil
end)
