--[[
	SPINETINGLER - The modification room (LOBBY place, player side)
	------------------------------------------------------------
	LocalScript in StarterPlayer > StarterPlayerScripts (the LOBBY place). Works with ModRoomServer,
	ModRoomConfig, RadioConfig, HorrorUI and ModTerminalClient.

	- The walk-in: the title screen's MODIFICATIONS fires ModRoomGui > Enter. The menu fades into the
	  corridor, you walk to the door in first person, put your hand on the scanner, the bolts draw, the
	  wheel spins and the vault door swings open, you walk through and get your controls back (locked
	  first person while you're in the room).
	- The walk-out: the "Leave" prompt on the room-side scanner (the server marks you Leaving), the same
	  door, then back to the menu.
	- The door, the station's scan ring and the radio, animated for everyone from the server's attributes.
	- The station: "Begin scan" on the pad, the ring sweeps you, then the modification terminal opens
	  with the camera on the station; closing it gives you first person back.
	- The screens in the room (parts tagged ModScreen), the room's lighting, the radio's music.
	If anything goes wrong mid-sequence you are sent back to the lobby menu (never left stuck).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local Debris = game:GetService("Debris")

local C = require(ReplicatedStorage:WaitForChild("ModRoomConfig"))
local Radio = require(ReplicatedStorage:WaitForChild("RadioConfig"))
local HorrorUI = require(ReplicatedStorage:WaitForChild("HorrorUI"))
local Config = require(ReplicatedStorage:WaitForChild("ModificationConfig"))
local make, tween = HorrorUI.make, HorrorUI.tween
local F = HorrorUI.Fonts

local remote = ReplicatedStorage:WaitForChild(C.REMOTE)
local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local camera = workspace.CurrentCamera

local room = workspace:WaitForChild("ModRoom")
local door = room:WaitForChild("Door")
local station = room:WaitForChild("Station")
local radio = room:WaitForChild("Radio")

--// CONFIG ------------------------------------------------------
local EYE = Vector3.new(0, 0.2, 0) -- camera offset from the head during the sequences
local CAM_SMOOTH = 9 -- how quickly the sequence camera follows the head (higher = tighter)
local REACH_ANGLE = 82 -- degrees the right arm lifts to the scanner
local UNDERGROUND = { -- the room's lighting (put back when you leave)
	Ambient = Color3.fromRGB(14, 15, 17),
	OutdoorAmbient = Color3.fromRGB(10, 11, 12),
	Brightness = 0,
	ClockTime = 0,
	EnvironmentDiffuseScale = 0.15,
	EnvironmentSpecularScale = 0.45,
	ExposureCompensation = 0.25,
}
local COL = {
	cyan = Color3.fromRGB(96, 214, 232),
	ice = Color3.fromRGB(196, 236, 244),
	muted = Color3.fromRGB(110, 124, 130),
	red = Color3.fromRGB(214, 58, 52),
	amber = Color3.fromRGB(255, 170, 70),
	green = Color3.fromRGB(90, 220, 140),
	screen = Color3.fromRGB(6, 12, 14),
}
--// END CONFIG --------------------------------------------------

local INTO = C.ORIGIN:VectorToWorldSpace(Vector3.new(0, 0, 1)) -- from the door into the room

local function now()
	return workspace:GetServerTimeNow()
end
local function smooth(t)
	t = math.clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

local function sound(id, parent, volume, speed)
	local s = make("Sound", { SoundId = id, Volume = volume or 0.8, PlaybackSpeed = speed or 1, RollOffMinDistance = 6, RollOffMaxDistance = 70 }, parent)
	s:Play()
	Debris:AddItem(s, 8)
	return s
end

--// THE OVERLAY (fades) AND THE ENTER EVENT --------------------------------
local old = playerGui:FindFirstChild("ModRoomGui")
if old then
	old:Destroy()
end
local gui = make("ScreenGui", { Name = "ModRoomGui", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 950 }, playerGui)
local enterEvent = make("BindableEvent", { Name = "Enter" }, gui)
local black = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 1, BorderSizePixel = 0 }, gui)
local caption = HorrorUI.label(gui, "", F.tech, 13, COL.cyan, {
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -40),
	Size = UDim2.fromOffset(600, 18),
	TextXAlignment = Enum.TextXAlignment.Center,
	TextTransparency = 1,
})

local function fade(to, time)
	local t = tween(black, time, { BackgroundTransparency = to and 0 or 1 })
	task.wait(time)
	return t
end
local function say(text)
	caption.Text = text
	caption.TextTransparency = 0
	task.delay(1.6, function()
		if caption.Text == text then
			tween(caption, 0.5, { TextTransparency = 1 })
		end
	end)
end

--// LIGHTING AND THE MENU -----------------------------------------------------
local savedLighting
local function underground(on)
	local post = { Lighting:FindFirstChildOfClass("SunRaysEffect"), Lighting:FindFirstChildOfClass("DepthOfFieldEffect") }
	if on and not savedLighting then
		savedLighting = {}
		for k, v in pairs(UNDERGROUND) do
			savedLighting[k] = Lighting[k]
			Lighting[k] = v
		end
		local atmo = Lighting:FindFirstChildOfClass("Atmosphere")
		if atmo then
			savedLighting.atmo = { atmo.Density, atmo.Haze, atmo.Color, atmo.Decay }
			atmo.Density, atmo.Haze, atmo.Color, atmo.Decay = 0.28, 0, Color3.fromRGB(18, 20, 22), Color3.fromRGB(10, 11, 12)
		end
		savedLighting.post = {}
		for _, e in ipairs(post) do
			savedLighting.post[e] = e.Enabled
			e.Enabled = false
		end
	elseif not on and savedLighting then
		for k in pairs(UNDERGROUND) do
			Lighting[k] = savedLighting[k]
		end
		local atmo = Lighting:FindFirstChildOfClass("Atmosphere")
		if atmo and savedLighting.atmo then
			atmo.Density, atmo.Haze, atmo.Color, atmo.Decay = table.unpack(savedLighting.atmo)
		end
		for e, was in pairs(savedLighting.post) do
			e.Enabled = was
		end
		savedLighting = nil
	end
end

local function menuGui()
	return playerGui:FindFirstChild("LobbyMenuGui")
end
local function showMenu(on)
	local m = menuGui()
	if m then
		m.Enabled = on
	end
end

--// CONTROLS, CAMERA AND THE ARM ---------------------------------------------
-- movement keys are swallowed during a sequence (this place may not have Roblox's PlayerModule, so
-- never wait for it: use it if it is there, and always sink the keys as well)
local ContextActionService = game:GetService("ContextActionService")
local FREEZE_KEYS = {
	Enum.KeyCode.W, Enum.KeyCode.A, Enum.KeyCode.S, Enum.KeyCode.D, Enum.KeyCode.Up, Enum.KeyCode.Down,
	Enum.KeyCode.Left, Enum.KeyCode.Right, Enum.KeyCode.Space, Enum.KeyCode.Thumbstick1, Enum.KeyCode.ButtonA,
}
local function getControls()
	local ps = player:FindFirstChild("PlayerScripts")
	local pm = ps and ps:FindFirstChild("PlayerModule")
	if pm then
		local ok, c = pcall(function()
			return require(pm):GetControls()
		end)
		return ok and c or nil
	end
end
local function setControls(on)
	local controls = getControls()
	if controls then
		if on then
			controls:Enable()
		else
			controls:Disable()
		end
	end
	if on then
		ContextActionService:UnbindAction("ModRoomFreeze")
	else
		ContextActionService:BindActionAtPriority("ModRoomFreeze", function()
			return Enum.ContextActionResult.Sink
		end, false, 3000, table.unpack(FREEZE_KEYS))
	end
end

local function body()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	local head = char and char:FindFirstChild("Head")
	if hum and hrp and head and hum.Health > 0 then
		return char, hum, hrp, head
	end
end

-- the sequence camera: in the head, turning smoothly towards `look` (a world point)
local seq = { active = false, look = nil, reach = 0, reachTarget = 0, camTarget = nil }
local hidden = {}
local function hideHead(char, on)
	for _, d in ipairs(char:GetDescendants()) do
		if d:IsA("BasePart") then
			local head = char:FindFirstChild("Head")
			local nearHead = d.Name == "Head" or d:FindFirstAncestorOfClass("Accessory") ~= nil
				or (head and d:FindFirstAncestor("ClassGear") and (d.Position - head.Position).Magnitude < 1.6)
			if nearHead then
				d.LocalTransparencyModifier = on and 1 or 0
				hidden[d] = on or nil
			end
		end
	end
end

RunService:BindToRenderStep("ModRoomCamera", Enum.RenderPriority.Camera.Value + 1, function(dt)
	if not seq.active then
		return
	end
	local char, _, hrp, head = body()
	if not char then
		return
	end
	if not seq.camTarget then
		for p in pairs(hidden) do
			p.LocalTransparencyModifier = 1
		end
	end
	local a = 1 - math.exp(-CAM_SMOOTH * dt)
	if seq.camTarget then -- a set shot (the station): your whole body is in view
		for _, d in ipairs(char:GetDescendants()) do
			if d:IsA("BasePart") then
				d.LocalTransparencyModifier = 0
			end
		end
		camera.CFrame = camera.CFrame:Lerp(seq.camTarget, 1 - math.exp(-4 * dt))
		return
	end
	local eye = head.Position + EYE
	local look = seq.look or (eye + hrp.CFrame.LookVector)
	local want = CFrame.lookAt(eye, look)
	camera.CFrame = CFrame.new(eye) * (camera.CFrame - camera.CFrame.Position):Lerp(want - want.Position, a)
end)

-- the right arm reaching for the scanner (posed after the Animator each frame)
RunService.Stepped:Connect(function(_, dt)
	seq.reach += (seq.reachTarget - seq.reach) * (1 - math.exp(-14 * dt))
	if seq.reach < 0.01 then
		return
	end
	local char = player.Character
	local upper = char and char:FindFirstChild("RightUpperArm")
	local shoulder = upper and upper:FindFirstChild("RightShoulder")
	local lower = char and char:FindFirstChild("RightLowerArm")
	local elbow = lower and lower:FindFirstChild("RightElbow")
	if shoulder then
		shoulder.Transform = CFrame.Angles(math.rad(REACH_ANGLE * seq.reach), math.rad(-14 * seq.reach), math.rad(8 * seq.reach))
	end
	if elbow then
		elbow.Transform = CFrame.Angles(math.rad(12 * seq.reach), 0, 0)
	end
end)

local function beginSequence()
	local char, hum, hrp, head = body()
	if not char then
		return false
	end
	setControls(false)
	hideHead(char, true)
	camera.CameraType = Enum.CameraType.Scriptable
	camera.CFrame = CFrame.lookAt(head.Position + EYE, head.Position + EYE + hrp.CFrame.LookVector)
	seq.active, seq.look, seq.camTarget = true, nil, nil
	return true
end
local OUT_ZOOM = 12 -- third-person camera distance when you come back out to the lobby
local function endSequence(firstPerson)
	seq.active, seq.look, seq.camTarget = false, nil, nil
	seq.reachTarget = 0
	local char = player.Character
	if char then
		hideHead(char, false)
	end
	table.clear(hidden)
	player.CameraMode = firstPerson and Enum.CameraMode.LockFirstPerson or Enum.CameraMode.Classic
	camera.CameraType = Enum.CameraType.Custom
	if not firstPerson then
		-- Classic alone leaves the camera zoomed into the head, which Roblox still treats as first person
		-- (mouse locked to the centre): push the zoom back out for a moment, then free the mouse
		local minZoom = player.CameraMinZoomDistance
		player.CameraMinZoomDistance = math.max(minZoom, OUT_ZOOM)
		task.delay(0.1, function()
			player.CameraMinZoomDistance = minZoom
		end)
		game:GetService("UserInputService").MouseBehavior = Enum.MouseBehavior.Default
	end
	setControls(true)
end

-- walks to a ROOM-space spot (gives up after `limit` seconds)
local function walkTo(spot, limit)
	local _, hum, hrp = body()
	if not hum then
		return
	end
	local target = C.point(Vector3.new(spot.X, 0, spot.Z))
	target = Vector3.new(target.X, hrp.Position.Y, target.Z)
	hum:MoveTo(target)
	local t0 = os.clock()
	while os.clock() - t0 < limit do
		if (Vector3.new(hrp.Position.X, 0, hrp.Position.Z) - Vector3.new(target.X, 0, target.Z)).Magnitude < 1 then
			break
		end
		task.wait()
	end
	hum:Move(Vector3.zero)
end

local function waitFor(check, limit)
	local t0 = os.clock()
	while not check() do
		if os.clock() - t0 > limit then
			return false
		end
		task.wait()
	end
	return true
end

--// THE DOOR (every client animates it from the server's attributes) ---------------
local leaf = door:WaitForChild("Leaf")
local hingeRest = leaf:WaitForChild("Hinge").CFrame
local leafParts, wheelParts, boltParts = {}, {}, {}
for _, p in ipairs(leaf:GetDescendants()) do
	if p:IsA("BasePart") then
		local rel = hingeRest:ToObjectSpace(p.CFrame)
		if p:FindFirstAncestor("Wheel") then
			table.insert(wheelParts, { p, rel })
		elseif p:FindFirstAncestor("Bolts") then
			table.insert(boltParts, { p, rel })
		else
			table.insert(leafParts, { p, rel })
		end
	end
end
local hubRel = hingeRest:ToObjectSpace(leaf:WaitForChild("Wheel"):WaitForChild("Hub").CFrame)
local lamps = {}
for _, c in ipairs(door:GetChildren()) do
	if c.Name == "Lamp" then
		table.insert(lamps, c)
	end
end
local panels = { room:WaitForChild("PanelOut"), room:WaitForChild("PanelIn") }

local lastDoor = { state = "Closed", t0 = 0 }
local function doorSounds(state)
	local body = leaf:FindFirstChild("Body")
	if state == "Open" then
		sound(C.SOUNDS.bolts, body, 1.1, 0.9)
		task.delay(0.15, function()
			sound(C.SOUNDS.hiss, body, 0.55, 1.25)
		end)
		task.delay(C.T.unlock * 0.85, function()
			sound(C.SOUNDS.doorOpen, body, 0.9, 1)
			sound(C.SOUNDS.servo, body, 0.5, 0.65)
		end)
	else
		sound(C.SOUNDS.servo, body, 0.45, 0.6)
		task.delay(C.T.close * 0.92, function()
			sound(C.SOUNDS.doorStop, body, 1, 0.95)
			sound(C.SOUNDS.bolts, body, 0.8, 1.1)
		end)
	end
end

local function doorPose(angle, boltIn, spin)
	local hinge = hingeRest * CFrame.Angles(0, -math.rad(angle), 0)
	local parts, cfs = {}, {}
	for _, e in ipairs(leafParts) do
		table.insert(parts, e[1])
		table.insert(cfs, hinge * e[2])
	end
	local hub = hinge * hubRel
	local spinCF = CFrame.Angles(spin, 0, 0) -- (about the hub's own axis, through the door)
	for _, e in ipairs(wheelParts) do
		table.insert(parts, e[1])
		table.insert(cfs, hub * spinCF * hubRel:Inverse() * e[2])
	end
	for _, e in ipairs(boltParts) do
		table.insert(parts, e[1])
		table.insert(cfs, hinge * e[2] * CFrame.new(-(1 - boltIn) * 1.05, 0, 0))
	end
	workspace:BulkMoveTo(parts, cfs, Enum.BulkMoveMode.FireCFrameChanged)
end

local doorAnimating = true
RunService.Heartbeat:Connect(function()
	local state, t0 = door:GetAttribute("State") or "Closed", door:GetAttribute("T0") or 0
	if state ~= lastDoor.state or t0 ~= lastDoor.t0 then
		if lastDoor.t0 ~= 0 or state == "Open" then
			doorSounds(state)
		end
		lastDoor.state, lastDoor.t0 = state, t0
		doorAnimating = true
	end
	if not doorAnimating then
		return
	end
	local t = now() - t0
	local T = C.T
	local angle, boltIn, spin, lampCol
	if state == "Open" then
		boltIn = 1 - smooth(t / (T.unlock * 0.8))
		spin = smooth(t / T.unlock) * math.pi * 1.5
		local s = math.clamp((t - T.unlock) / T.swing, 0, 1)
		angle = 102 * (1 - (1 - s) ^ 3) -- heavy: fast start, long settle
		lampCol = t < T.unlock and COL.amber or COL.green
		doorAnimating = t < T.unlock + T.swing + 0.1
	else
		local s = math.clamp(t / T.close, 0, 1)
		angle = 102 * (1 - smooth(s))
		boltIn = smooth((t - T.close) / 0.35)
		spin = math.pi * 1.5 * (1 - smooth((t - T.close) / 0.4))
		lampCol = t < T.close + 0.35 and COL.amber or COL.red
		doorAnimating = t < T.close + 0.5
	end
	doorPose(angle, boltIn, spin)
	for _, l in ipairs(lamps) do
		l.Color = lampCol
		local pl = l:FindFirstChildOfClass("PointLight")
		if pl then
			pl.Color = lampCol
		end
	end
	for _, panel in ipairs(panels) do
		local strip = panel:FindFirstChild("Strip")
		if strip then
			strip.Color = state == "Open" and COL.green or strip:GetAttribute("Base")
		end
	end
end)

local function pressPanel(panel)
	local glass = panel:FindFirstChild("Glass")
	if not glass then
		return
	end
	sound(C.SOUNDS.beep, glass, 0.5, 1.4)
	glass.Material = Enum.Material.Neon
	glass.Color = COL.cyan
	task.delay(0.55, function()
		glass.Material = Enum.Material.SmoothPlastic
		tween(glass, 0.4, { Color = glass:GetAttribute("Base") })
	end)
end

--// THE SEQUENCES ---------------------------------------------------------------
local busy = false

local function abort()
	-- something went wrong: back to the lobby menu, never stuck
	pcall(function()
		remote:FireServer("leave")
	end)
	endSequence(false)
	underground(false)
	showMenu(true)
	tween(black, 0.4, { BackgroundTransparency = 1 })
	busy = false
end

local function doorWorld(y)
	return C.point(Vector3.new(0, y or 4.6, 0))
end

local function enter()
	if busy or player:GetAttribute("ModRoom") or not body() then
		return
	end
	busy = true
	local ok = pcall(function()
		fade(true, 0.3)
		showMenu(false)
		remote:FireServer("enter")
		if not waitFor(function()
			return player:GetAttribute("ModRoom") == "Entering"
		end, 4) then
			error("not let in")
		end
		task.wait(0.1) -- (the body arrives in the corridor)
		underground(true)
		if not beginSequence() then
			error("no body")
		end
		seq.look = doorWorld()
		tween(black, C.T.fadeIn, { BackgroundTransparency = 1 })
		say("ESTABLISHING BIOMETRIC LINK")
		-- the few steps to the scanner, eyes drifting to it
		task.delay(0.35, function()
			seq.look = C.point(C.PANEL_OUT)
		end)
		walkTo(C.SPOTS.panelOut, C.T.walkToPanel)
		-- hand on the scanner
		seq.reachTarget = 1
		task.wait(C.T.reach)
		pressPanel(room.PanelOut)
		remote:FireServer("door")
		task.wait(0.25)
		seq.reachTarget = 0
		seq.look = doorWorld(4.8)
		if not waitFor(function()
			return door:GetAttribute("State") == "Open"
		end, 2) then
			error("door stayed shut")
		end
		local t0 = door:GetAttribute("T0")
		waitFor(function()
			return now() > t0 + C.T.unlock + C.T.swing * 0.4
		end, 3)
		-- through the door
		seq.look = C.point(Vector3.new(0, 4.6, 20))
		walkTo(C.SPOTS.inside, C.T.walkIn)
		remote:FireServer("inside")
		endSequence(true)
		say("AUGMENTATION FACILITY  //  UNIT 07")
	end)
	if not ok then
		abort()
		return
	end
	busy = false
end

local function leave()
	if busy or player:GetAttribute("ModRoom") ~= "Leaving" or not body() then
		return
	end
	busy = true
	local ok = pcall(function()
		beginSequence()
		seq.look = C.point(C.PANEL_IN)
		walkTo(C.SPOTS.panelIn, 1.4)
		seq.reachTarget = 1
		task.wait(C.T.reach * 0.8)
		pressPanel(room.PanelIn)
		remote:FireServer("door")
		task.wait(0.2)
		seq.reachTarget = 0
		seq.look = doorWorld(4.8)
		waitFor(function()
			return door:GetAttribute("State") == "Open"
		end, 2)
		local t0 = door:GetAttribute("T0") or now()
		waitFor(function()
			return now() > t0 + C.T.unlock + C.T.swing * 0.35
		end, 3)
		seq.look = C.point(Vector3.new(0, 4.6, -20))
		task.delay(0.35, function()
			tween(black, C.T.fadeOut + 0.25, { BackgroundTransparency = 0 })
		end)
		walkTo(C.SPOTS.outside, 1.1)
		task.wait(0.1)
		remote:FireServer("leave")
		waitFor(function()
			return player:GetAttribute("ModRoom") == nil
		end, 3)
		endSequence(false)
		underground(false)
		showMenu(true)
		task.wait(0.15)
		fade(false, 0.45)
	end)
	if not ok then
		abort()
		return
	end
	busy = false
end

enterEvent.Event:Connect(function()
	task.spawn(enter)
end)
-- the server's "Leave" prompt marks you Leaving; then walk out
player:GetAttributeChangedSignal("ModRoom"):Connect(function()
	if player:GetAttribute("ModRoom") == "Leaving" then
		task.spawn(leave)
	end
end)

-- a new body (or a reset) always starts in the lobby with the menu up
player.CharacterAdded:Connect(function()
	if seq.active or savedLighting or busy then
		seq.active = false
		endSequence(false)
		underground(false)
		showMenu(true)
		black.BackgroundTransparency = 1
		busy = false
	end
end)
player:GetAttributeChangedSignal("ModRoom"):Connect(function()
	if player:GetAttribute("ModRoom") == nil and savedLighting and not busy then
		endSequence(false)
		underground(false)
		showMenu(true)
	end
end)

--// THE STATION ---------------------------------------------------------------
local ring = station:WaitForChild("Ring")
local ringHome = ring:GetPivot()
local ringCentre = ring:WaitForChild("Centre")
local scanLight = ringCentre:WaitForChild("ScanLight")
local beam = ring:FindFirstChild("Beam")
local lastScan = 0
local scanning = false

RunService.Heartbeat:Connect(function()
	local who, at = station:GetAttribute("ScanUserId") or 0, station:GetAttribute("ScanAt") or 0
	local t = now() - at
	local y, spin = 0, os.clock() * 0.35
	local active = who ~= 0 and t < C.T.scan + 0.6
	if active then
		if at ~= lastScan then
			lastScan = at
			sound(C.SOUNDS.servo, ringCentre, 0.7, 0.8)
			sound(C.SOUNDS.beep, ringCentre, 0.5, 0.9)
		end
		-- down over the subject, then back up: a hard ease each way
		local half = C.T.scan / 2
		local s = t < half and smooth(t / half) or 1 - smooth((t - half) / half)
		y = -6.9 * s
		spin = os.clock() * 2.4
	else
		y = math.sin(os.clock() * 0.9) * 0.06
	end
	ring:PivotTo(ringHome * CFrame.new(0, y, 0) * CFrame.Angles(0, spin % (math.pi * 2), 0))
	if beam then
		beam.Transparency = active and 0.78 or 1
	end
	if scanLight then
		scanLight.Brightness = active and 2.2 or 0.25
	end
end)

local terminal -- ModTerminalGui (made by ModTerminalClient)
local function openTerminal(on)
	terminal = terminal or playerGui:FindFirstChild("ModTerminalGui")
	local ev = terminal and terminal:FindFirstChild("SetOpen")
	if ev then
		ev:Fire(on)
	end
end

local function scan()
	if busy or scanning or player:GetAttribute("ModRoom") ~= "Inside" or not body() then
		return
	end
	scanning, busy = true, true
	local at = station:GetAttribute("ScanAt")
	local ok = pcall(function()
		beginSequence()
		local pad = C.point(C.SPOTS.pad)
		seq.look = pad + INTO * 5 + Vector3.new(0, 4.5, 0)
		walkTo(C.SPOTS.pad, math.max(1.2, at - now()))
		-- face the station's screens
		local _, _, hrp = body()
		hrp.CFrame = CFrame.lookAt(hrp.Position, hrp.Position + INTO)
		-- pull back to a three-quarter view of you inside the ring
		local camPos = C.ORIGIN:PointToWorldSpace(C.SPOTS.pad + Vector3.new(-5.4, 5.2, -6.2))
		seq.camTarget = CFrame.lookAt(camPos, pad + Vector3.new(0, 3.4, 0))
		waitFor(function()
			return now() > at + C.T.scan
		end, C.T.scan + 2)
		openTerminal(true)
		-- wait for the terminal to close, then hand first person back
		task.wait(0.2)
		waitFor(function()
			return terminal == nil or terminal:GetAttribute("Open") ~= true
		end, 3600)
		seq.camTarget = nil
		local _, _, _, head = body()
		if head then
			seq.look = head.Position + INTO * 10
		end
		task.wait(0.45)
		endSequence(true)
	end)
	scanning, busy = false, false
	if not ok then
		endSequence(true)
	end
end
-- the server starts a scan from the station's prompt; play it when it is ours
station:GetAttributeChangedSignal("ScanAt"):Connect(function()
	if station:GetAttribute("ScanUserId") == player.UserId then
		task.spawn(scan)
	end
end)

--// THE RADIO -----------------------------------------------------------------
local speaker = radio:WaitForChild("Speaker")
local music = make("Sound", {
	Name = "RadioMusic",
	RollOffMode = Enum.RollOffMode.InverseTapered,
	RollOffMinDistance = Radio.HEAR_FROM,
	RollOffMaxDistance = Radio.HEAR_TO,
	Volume = 0,
}, speaker)
make("EqualizerSoundEffect", { LowGain = Radio.TONE.low, MidGain = Radio.TONE.mid, HighGain = Radio.TONE.high }, music)
local needle, led = radio:WaitForChild("Needle"), radio:WaitForChild("Led")
local needleHome = needle.CFrame

local function radioVolume()
	return Radio.VOLUME * HorrorUI.getSetting("Music")
end

local function syncRadio()
	local on = radio:GetAttribute("On") == true
	local track = Radio.TRACKS[radio:GetAttribute("Track") or 1] or Radio.TRACKS[1]
	led.Color = on and COL.green or Color3.fromRGB(30, 34, 30)
	led.Material = on and Enum.Material.Neon or Enum.Material.SmoothPlastic
	-- the needle sits at the track's place on the dial
	local i = (radio:GetAttribute("Track") or 1) - 1
	local span = math.max(1, #Radio.TRACKS - 1)
	tween(needle, 0.5, { CFrame = needleHome * CFrame.new((i / span) * 0.68, 0, 0) })
	if not on then
		tween(music, 0.25, { Volume = 0 }).Completed:Connect(function()
			if radio:GetAttribute("On") ~= true then
				music:Stop()
			end
		end)
		return
	end
	local id = "rbxassetid://" .. track.id
	if music.SoundId ~= id then
		music:Stop()
		music.SoundId = id
	end
	local started = radio:GetAttribute("StartedAt") or now()
	if not music.IsLoaded then
		music.Loaded:Wait()
	end
	music.TimePosition = math.clamp(now() - started, 0, math.max(0, music.TimeLength - 0.5))
	music.Volume = 0
	music:Play()
	tween(music, 0.6, { Volume = radioVolume() })
end
for _, a in ipairs({ "On", "Track", "StartedAt" }) do
	radio:GetAttributeChangedSignal(a):Connect(function()
		task.spawn(syncRadio)
	end)
end
radio:GetAttributeChangedSignal("Press"):Connect(function()
	sound(C.SOUNDS.beep, radio.Body, 0.25, 2.2)
end)
HorrorUI.settingChanged("Music", function()
	if radio:GetAttribute("On") then
		tween(music, 0.4, { Volume = radioVolume() })
	end
end)
task.spawn(syncRadio)

--// THE SCREENS ----------------------------------------------------------------
local LINES = {
	"> link.bio  ok", "> servo.cal  14/14", "> o2.cell  98%", "> lattice.sync  ...", "> tracker.fw  2.7.1",
	"> neural.map  stable", "> grip.ctl  ok", "> thermal  31.2C", "> fault.log  0", "> purge  ready",
}
local screens = {}
local function makeScreen(part)
	local g = make("SurfaceGui", {
		Name = "ModScreen",
		Adornee = part,
		Face = Enum.NormalId[part:GetAttribute("Face") or "Front"],
		SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud,
		PixelsPerStud = 60,
		LightInfluence = 0,
		Brightness = 1.4,
		ResetOnSpawn = false,
		AlwaysOnTop = false,
	}, playerGui)
	local bg = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = COL.screen, BorderSizePixel = 0 }, g)
	HorrorUI.texture(bg, "scanlines", 0.85)
	local title = HorrorUI.label(bg, "", F.techBold, 16, COL.cyan, { Position = UDim2.new(0, 10, 0, 6), Size = UDim2.new(1, -20, 0, 20) })
	local body = HorrorUI.label(bg, "", F.tech, 13, COL.ice, { Position = UDim2.new(0, 10, 0, 30), Size = UDim2.new(1, -20, 1, -36), TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top })
	local s = { part = part, kind = part:GetAttribute("Kind"), title = title, body = body, n = math.random(1, #LINES) }
	table.insert(screens, s)
end
for _, p in ipairs(CollectionService:GetTagged("ModScreen")) do
	if p:IsDescendantOf(room) then
		makeScreen(p)
	end
end

local function installedLines()
	local owned = player:GetAttribute("ModOwned")
	local list = {}
	if typeof(owned) == "string" then
		for id, tier in owned:gmatch("(%w+)=(%d+)") do
			local path = Config.byId[id]
			if path then
				table.insert(list, ("%s  T%s"):format(path.name, tier))
			end
		end
	end
	return #list > 0 and table.concat(list, "\n") or "NO HARDWARE INSTALLED"
end

task.spawn(function()
	local beat = 0
	while true do
		beat += 1
		local who, at = station:GetAttribute("ScanUserId") or 0, station:GetAttribute("ScanAt") or 0
		local scanningNow = who ~= 0 and now() - at < C.T.scan + 0.6
		local subject = scanningNow and Players:GetPlayerByUserId(who)
		for _, s in ipairs(screens) do
			if s.kind == "Main" then
				if subject then
					local pct = math.clamp((now() - at) / C.T.scan, 0, 1)
					s.title.Text = "SCANNING SUBJECT  //  " .. string.upper(subject.DisplayName)
					s.body.Text = ("LEVEL %s\nFUNDS  £%s\nLOADOUT  %s\n\n%s  %d%%"):format(
						tostring(subject:GetAttribute("Level") or "?"),
						tostring(subject:GetAttribute("Money") or 0),
						tostring(subject:GetAttribute("ModLoadout") ~= "" and subject:GetAttribute("ModLoadout") or "NONE"):upper(),
						string.rep("|", math.floor(pct * 24)) .. string.rep(".", 24 - math.floor(pct * 24)), math.floor(pct * 100))
				else
					s.title.Text = "AUGMENTATION STATION  //  UNIT 07"
					s.body.Text = "STAND ON THE PAD TO BEGIN\n\n" .. (beat % 2 == 0 and "READY_" or "READY")
				end
			elseif s.kind == "Vitals" then
				s.title.Text = "VITALS"
				local bpm = 64 + math.floor(math.sin(beat * 0.3) * 6)
				s.body.Text = ("HR  %d\nO2  %d%%\nBP  %d/%d\n\n%s"):format(bpm, 97 + beat % 3, 118 + beat % 5, 76 + beat % 4, string.rep("_", beat % 6) .. "/\\" .. string.rep("_", 6 - beat % 6))
			elseif s.kind == "Hardware" then
				s.title.Text = "INSTALLED"
				s.body.Text = installedLines()
			elseif s.kind == "Code" then
				s.title.Text = "SYS"
				local out = {}
				for k = 0, 6 do
					table.insert(out, LINES[(s.n + beat + k) % #LINES + 1])
				end
				s.body.Text = table.concat(out, "\n")
			elseif s.kind == "Schematic" then
				s.title.Text = "LIMB SCHEMATIC"
				s.body.Text = "  [O]\n /|=|\\\n  | |\n _/ \\_\n\nSERVO LOAD " .. (40 + beat % 20) .. "%"
			elseif s.kind == "Console" then
				s.title.Text = "CTRL"
				s.body.Text = scanningNow and "SWEEP ACTIVE" or "IDLE"
			end
		end
		task.wait(0.5)
	end
end)
