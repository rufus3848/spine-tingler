--[[
	SPINETINGLER - The modification room (LOBBY place): the shared settings
	------------------------------------------------------------
	ModuleScript in ReplicatedStorage (the LOBBY place). Read by ModRoomBuilder (the room's shape),
	ModRoomServer (door, station, entering and leaving) and ModRoomClient (the walk-in, the door, the
	station scan). Every point below is in ROOM space: x across, y up from the floor, z from the door
	into the room (the corridor is behind the door, negative z).
]]

local ModRoomConfig = {}

ModRoomConfig.ORIGIN = CFrame.new(0, -420, 700) -- where the room is built (far under the lobby's Baseplate)
ModRoomConfig.LOBBY_RETURN = CFrame.new(0, 4, 0) -- where a body goes back to when the player leaves

-- the room
ModRoomConfig.ROOM = { halfWidth = 20, depth = 36, height = 14 }
ModRoomConfig.CORRIDOR = { halfWidth = 5, length = 26, height = 11 }
ModRoomConfig.DOOR = { halfWidth = 3.5, height = 9, thick = 1.1, wall = 1.4 }

-- where people stand during the walk-in / walk-out (room space; y is ignored)
ModRoomConfig.SPOTS = {
	corridorStart = Vector3.new(1.4, 0, -9.5), -- a few steps from the door, facing it (the lift is behind)
	panelOut = Vector3.new(2.6, 0, -3.1), -- in front of the hand scanner, corridor side
	inside = Vector3.new(0.4, 0, 6.5), -- where the walk-in ends
	panelIn = Vector3.new(2.6, 0, 3.1), -- in front of the hand scanner, room side
	outside = Vector3.new(0.4, 0, -7), -- where the walk-out ends (then back to the lobby)
	pad = Vector3.new(0, 0, 25.5), -- the station's standing pad
}
ModRoomConfig.PANEL_OUT = Vector3.new(4.75, 4.35, -0.72) -- hand scanners on the door wall
ModRoomConfig.PANEL_IN = Vector3.new(4.75, 4.35, 0.72)

-- timing (seconds)
ModRoomConfig.T = {
	fadeIn = 0.45, -- the menu fades to the corridor
	walkToPanel = 1.1, -- the most the walk to the scanner may take
	reach = 0.35, -- hand onto the scanner
	unlock = 0.6, -- bolts out, wheel turns
	swing = 1.1, -- the door swings open
	hold = 3.5, -- it stays open this long after the last person asked (longer while someone is in the doorway)
	close = 1.2,
	walkIn = 1.6, -- the most the walk through may take
	fadeOut = 0.35, -- leaving: the last fade before the lobby
	scan = 2.6, -- the station's scan sweep
}

ModRoomConfig.SOUNDS = { -- (all checked to load, 14 Dec 2026)
	bolts = "rbxassetid://936628495", -- heavy metal thud: the locking bolts
	doorOpen = "rbxassetid://137843505116528", -- heavy metal door opening
	doorStop = "rbxassetid://128741991489817", -- heavy door stop
	servo = "rbxassetid://9118939725",
	hiss = "rbxassetid://80904932277803", -- pressure seal
	beep = "rbxassetid://9116276051",
}

ModRoomConfig.REMOTE = "ModRoom" -- ReplicatedStorage RemoteEvent (made by ModRoomServer)

-- room space -> world
function ModRoomConfig.at(x, y, z)
	return ModRoomConfig.ORIGIN * CFrame.new(x, y, z)
end
function ModRoomConfig.point(v)
	return ModRoomConfig.ORIGIN:PointToWorldSpace(v)
end

return ModRoomConfig
