--[[
	SPINETINGLER - The modification room (LOBBY place, server)
	------------------------------------------------------------
	Script in ServerScriptService (the LOBBY place). Needs ModRoomBuilder (ServerScriptService),
	ModRoomConfig and RadioConfig (ReplicatedStorage). Builds workspace.ModRoom when the server starts.

	The server decides everything that other players see; ModRoomClient only asks (remote ModRoom):
	  "enter"   from the lobby menu: your body is put in the corridor (player attribute ModRoom = "Entering")
	  "door"    at a hand scanner (you must be standing at one): the door opens for everyone
	  "inside"  the walk-in is over (ModRoom = "Inside")
	  "leave"   back to the lobby (ModRoom cleared). Also the client's way out if anything goes wrong.
	The room-side "Leave" prompt is handled here too: ModRoom = "Leaving", and that player's client walks out.
	The station's "Begin scan" prompt is handled here: if you are inside and the station is free it
	scans you (Station attributes ScanUserId / ScanAt, the sweep starting SCAN_WALK seconds later so
	you can step onto the pad); your ModRoomClient sees its own UserId and plays the scan.
	Door state is attributes on workspace.ModRoom.Door: State ("Closed" / "Open") and T0 (server time);
	every client animates the door from them, and the server switches the Door.Block's collision.
	Radio state is attributes on workspace.ModRoom.Radio: On, Track (index into RadioConfig.TRACKS),
	StartedAt (server time); every client plays the track from the radio's speaker at the right point.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local C = require(ReplicatedStorage:WaitForChild("ModRoomConfig"))
local Radio = require(ReplicatedStorage:WaitForChild("RadioConfig"))
local Builder = require(ServerScriptService:WaitForChild("ModRoomBuilder"))

--// CONFIG ------------------------------------------------------
local ASK_GAP = 0.25 -- seconds between requests from one player
local PANEL_REACH = 5 -- studs: how close to a hand scanner you must be for "door"
local RADIO_GAP = 0.6 -- seconds between radio button presses (anyone)
local SCAN_WALK = 0.8 -- seconds to step onto the pad before the ring starts its sweep
--// END CONFIG --------------------------------------------------

local room = Builder.build()
local door, block = room.Door, room.Door.Block
local station, radio = room.Station, room.Radio

local remote = Instance.new("RemoteEvent")
remote.Name = C.REMOTE
remote.Parent = ReplicatedStorage

local function now()
	return workspace:GetServerTimeNow()
end

-- where a player's body is, in ROOM space (nil if no living body)
local function roomPos(plr)
	local char = plr.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not (hum and hrp and hum.Health > 0) then
		return nil
	end
	return C.ORIGIN:PointToObjectSpace(hrp.Position), char
end

local function flatDist(a, b)
	return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

-- puts a body at a ROOM-space spot, facing room-space direction `look`
local function place(char, spot, look)
	local hum = char:FindFirstChildOfClass("Humanoid")
	local height = hum and (hum.HipHeight + (char:FindFirstChild("HumanoidRootPart") and char.HumanoidRootPart.Size.Y / 2 or 1)) or 3
	local pos = C.point(Vector3.new(spot.X, height + 0.05, spot.Z))
	local dir = C.ORIGIN:VectorToWorldSpace(look)
	char:PivotTo(CFrame.lookAt(pos, pos + dir))
	for _, p in ipairs(char:GetDescendants()) do
		if p:IsA("BasePart") then
			p.AssemblyLinearVelocity = Vector3.zero
		end
	end
end

--// THE DOOR ------------------------------------------------------------
local lastAsk = 0
door:SetAttribute("State", "Closed")
door:SetAttribute("T0", 0)

local function openDoor()
	lastAsk = now()
	if door:GetAttribute("State") == "Open" then
		return
	end
	door:SetAttribute("State", "Open")
	door:SetAttribute("T0", lastAsk)
	-- the doorway clears once the bolts are out and the leaf is half open
	task.delay(C.T.unlock + C.T.swing * 0.45, function()
		if door:GetAttribute("State") == "Open" then
			block.CanCollide = false
		end
	end)
end

-- anyone standing in the doorway keeps it open
local function doorwayBusy()
	for _, plr in ipairs(Players:GetPlayers()) do
		local p = roomPos(plr)
		if p and math.abs(p.X) < C.DOOR.halfWidth + 1 and math.abs(p.Z) < 3 and p.Y > -2 and p.Y < C.DOOR.height then
			return true
		end
	end
	return false
end

task.spawn(function()
	while true do
		task.wait(0.25)
		if door:GetAttribute("State") == "Open" and now() > lastAsk + C.T.unlock + C.T.swing + C.T.hold then
			if doorwayBusy() then
				lastAsk = now() - (C.T.unlock + C.T.swing + C.T.hold) + 0.75
			else
				door:SetAttribute("State", "Closed")
				door:SetAttribute("T0", now())
				block.CanCollide = true
			end
		end
	end
end)

--// THE STATION -----------------------------------------------------------
station:SetAttribute("ScanUserId", 0)
station:SetAttribute("ScanAt", 0)

local stationPrompt = Instance.new("ProximityPrompt")
stationPrompt.Name = "ScanPrompt"
stationPrompt.ActionText = "Begin scan"
stationPrompt.ObjectText = "Augmentation station"
stationPrompt.HoldDuration = 0.35
stationPrompt.MaxActivationDistance = 7
stationPrompt.RequiresLineOfSight = false
stationPrompt.Parent = station.Pad
stationPrompt.Triggered:Connect(function(plr)
	local busy = station:GetAttribute("ScanUserId") ~= 0 and now() - station:GetAttribute("ScanAt") < C.T.scan + 0.5
	local p = roomPos(plr)
	if p and plr:GetAttribute("ModRoom") == "Inside" and not busy and flatDist(p, C.SPOTS.pad) < 9 then
		station:SetAttribute("ScanUserId", plr.UserId)
		station:SetAttribute("ScanAt", now() + SCAN_WALK)
	end
end)

local leavePrompt = Instance.new("ProximityPrompt")
leavePrompt.Name = "LeavePrompt"
leavePrompt.ActionText = "Leave"
leavePrompt.ObjectText = "Back to the lobby"
leavePrompt.HoldDuration = 0.25
leavePrompt.MaxActivationDistance = 7
leavePrompt.RequiresLineOfSight = false
leavePrompt.Parent = room.PanelIn.Glass
leavePrompt.Triggered:Connect(function(plr)
	if plr:GetAttribute("ModRoom") == "Inside" then
		plr:SetAttribute("ModRoom", "Leaving") -- (that player's ModRoomClient plays the walk-out)
	end
end)

--// THE RADIO -------------------------------------------------------------
local lengths = {} -- [track index] = seconds (read once from the audio itself)
local function trackLength(i)
	if lengths[i] then
		return lengths[i]
	end
	local s = Instance.new("Sound")
	s.SoundId = "rbxassetid://" .. Radio.TRACKS[i].id
	s.Volume = 0
	s.Parent = radio.Speaker
	local t0 = os.clock()
	while not s.IsLoaded and os.clock() - t0 < 10 do
		task.wait(0.2)
	end
	local len = s.IsLoaded and s.TimeLength > 1 and s.TimeLength or 180
	s:Destroy()
	lengths[i] = len
	return len
end

local function pickNext(current)
	if Radio.SHUFFLE and #Radio.TRACKS > 1 then
		local n
		repeat
			n = math.random(1, #Radio.TRACKS)
		until n ~= current
		return n
	end
	return current % #Radio.TRACKS + 1
end

local radioToken = 0
local function playTrack(i)
	radioToken += 1
	local token = radioToken
	radio:SetAttribute("Track", i)
	radio:SetAttribute("StartedAt", now())
	task.spawn(function()
		local len = trackLength(i)
		task.wait(math.max(1, len - (now() - radio:GetAttribute("StartedAt"))) + Radio.GAP)
		if radioToken == token and radio:GetAttribute("On") then
			playTrack(pickNext(i))
		end
	end)
end

radio:SetAttribute("On", Radio.START_ON)
radio:SetAttribute("Track", Radio.SHUFFLE and math.random(1, #Radio.TRACKS) or Radio.DEFAULT_TRACK)
radio:SetAttribute("StartedAt", now())
if Radio.START_ON then
	playTrack(radio:GetAttribute("Track"))
end

local powerPrompt = Instance.new("ProximityPrompt")
powerPrompt.Name = "PowerPrompt"
powerPrompt.ObjectText = "Radio"
powerPrompt.ActionText = Radio.START_ON and "Turn off" or "Turn on"
powerPrompt.KeyboardKeyCode = Enum.KeyCode.E
powerPrompt.GamepadKeyCode = Enum.KeyCode.ButtonX
powerPrompt.MaxActivationDistance = 7
powerPrompt.RequiresLineOfSight = false
powerPrompt.Parent = radio.Body
local tunePrompt = Instance.new("ProximityPrompt")
tunePrompt.Name = "TunePrompt"
tunePrompt.ObjectText = "Radio"
tunePrompt.ActionText = "Next track"
tunePrompt.KeyboardKeyCode = Enum.KeyCode.F
tunePrompt.GamepadKeyCode = Enum.KeyCode.ButtonY
tunePrompt.UIOffset = Vector2.new(0, 80)
tunePrompt.MaxActivationDistance = 7
tunePrompt.RequiresLineOfSight = false
tunePrompt.Enabled = Radio.START_ON
tunePrompt.Parent = radio.Body

local lastRadio = 0
local function radioPress(kind)
	if os.clock() - lastRadio < RADIO_GAP then
		return
	end
	lastRadio = os.clock()
	radio:SetAttribute("Press", now()) -- (clients play the click)
	if kind == "power" then
		local on = not radio:GetAttribute("On")
		radio:SetAttribute("On", on)
		powerPrompt.ActionText = on and "Turn off" or "Turn on"
		tunePrompt.Enabled = on
		if on then
			playTrack(radio:GetAttribute("Track"))
		else
			radioToken += 1
		end
	elseif radio:GetAttribute("On") then
		playTrack(pickNext(radio:GetAttribute("Track")))
	end
end
powerPrompt.Triggered:Connect(function()
	radioPress("power")
end)
tunePrompt.Triggered:Connect(function()
	radioPress("tune")
end)

--// REQUESTS --------------------------------------------------------------
local lastFrom = {}
remote.OnServerEvent:Connect(function(plr, action)
	local t = os.clock()
	if typeof(action) ~= "string" or t - (lastFrom[plr] or 0) < ASK_GAP then
		return
	end
	lastFrom[plr] = t
	local state = plr:GetAttribute("ModRoom")
	local p, char = roomPos(plr)
	if action == "leave" then
		-- always allowed: it only ever sends you back to the lobby
		if char and state then
			char:PivotTo(C.LOBBY_RETURN)
		end
		plr:SetAttribute("ModRoom", nil)
		return
	end
	if not p then
		return
	end
	if action == "enter" then
		if state == nil then
			place(char, C.SPOTS.corridorStart, Vector3.new(0, 0, 1))
			plr:SetAttribute("ModRoom", "Entering")
		end
	elseif action == "door" then
		if state and (flatDist(p, C.PANEL_OUT) < PANEL_REACH or flatDist(p, C.PANEL_IN) < PANEL_REACH) then
			openDoor()
		end
	elseif action == "inside" then
		if state == "Entering" and p.Z > 1 then
			plr:SetAttribute("ModRoom", "Inside")
		end
	end
end)

local function track(plr)
	plr.CharacterAdded:Connect(function()
		plr:SetAttribute("ModRoom", nil) -- (a new body always starts in the lobby)
	end)
end
Players.PlayerAdded:Connect(track)
for _, plr in ipairs(Players:GetPlayers()) do
	track(plr)
end
Players.PlayerRemoving:Connect(function(plr)
	lastFrom[plr] = nil
	if station:GetAttribute("ScanUserId") == plr.UserId then
		station:SetAttribute("ScanUserId", 0)
	end
end)
