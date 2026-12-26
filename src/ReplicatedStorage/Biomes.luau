--[[
	Biomes: which stretch of rooms belongs to which biome, and which monsters may hunt there.
	Shared by the server scripts (TombGenerator, the monster AIs) and the client (ambience).

	THE TOMBS AND CAVES: catacombs and dirt tunnels take turns, CAVE_STRETCH rooms each (isCave).

	THE EXTRACTION ROOMS: after every TWO biomes there is one room with an old mine lift
	(ElevatorService). It's the only way on. No monster may enter it.
	  1-49 tombs, 50-99 caves, LIFT 100
	  101-149 tombs, 150-199 caves, LIFT 200
	  201 the Stone Maze, 202-249 tombs, LIFT 250
	  251 Layer 2: Entrance, 252-299 caves, LIFT 300
	  then tombs and caves with a lift every EXTRACT_EVERY rooms (400, 500...)
	Each lift the team carries on from makes everything a bit harder (DifficultyConfig.RAMP).

	THE STONE MAZE: the room after the second lift is one huge stone-brick maze (TombGenerator builds it,
	3 x 3 normal rooms in size). Its way out leads into the tombs.
	Only the Wall Crawler and the Mimic hunt in it. Every other monster script asks
	`Biomes.allows("<Monster>", roomNumber)` (or `isMaze`) before it spawns, targets a player
	or walks somewhere, so nothing else ever turns up in the maze, even from timers or
	random picks. The other monsters keep working everywhere else.

	LAYER 2: ENTRANCE (the Deep Catacombs in the code): the room behind the third lift. Endless quarry tunnels under Paris
	(DeepCatacombs builds them, DeepLayout plans them), one "room" in the room count however far anyone walks. Only
	Asper (AsperAI) is down there; no other monster may enter it. Its well leads on to one tomb room, then the caves.
]]

local Biomes = {}

--// CONFIG ------------------------------------------------------
Biomes.CAVE_STRETCH = 50 -- catacombs and caves take turns, this many rooms each (1-49 catacombs, 50-99 caves...)

Biomes.EXTRACT_EVERY = 100 -- a lift after every two biomes: tombs + caves (rooms 100, 200, 300...)

Biomes.MAZE_FROM = 201 -- the maze's room number (right after the second lift)
Biomes.MAZE_TO = 201 -- (the maze is one big room)

Biomes.DEEP_AT = 251 -- Layer 2: Entrance (the Deep Catacombs). The room before it is always a lift (the ride down to it)

-- the only monsters allowed inside each biome (biomes not listed here allow every monster)
Biomes.ONLY = {
	Maze = { WallCrawler = true, Mimic = true },
	Extraction = {}, -- (nothing hunts by the lift)
	Catacombs = { Asper = true }, -- (his, and nobody else's: AsperAI)
}
--// END CONFIG --------------------------------------------------

function Biomes.isMaze(idx)
	return typeof(idx) == "number" and idx >= Biomes.MAZE_FROM and idx <= Biomes.MAZE_TO
end

-- an extraction room (the lift)?
function Biomes.isExtraction(idx)
	return typeof(idx) == "number" and idx > 0 and (idx % Biomes.EXTRACT_EVERY == 0 or idx == Biomes.DEEP_AT - 1)
end

-- the Deep Catacombs?
function Biomes.isDeep(idx)
	return idx == Biomes.DEEP_AT
end

-- the biome name of room `idx` ("Maze", "Extraction", "Catacombs" or "Tomb")
function Biomes.of(idx)
	return (Biomes.isMaze(idx) and "Maze") or (Biomes.isExtraction(idx) and "Extraction") or (Biomes.isDeep(idx) and "Catacombs") or "Tomb"
end

-- is room `idx` in a stretch of caves (dirt tunnels)? The only place ore grows.
-- (never the room right after Layer 2: the whole team lands in it side by side, and a tunnel is too narrow for that)
function Biomes.isCave(idx)
	return Biomes.of(idx) == "Tomb" and idx ~= Biomes.DEEP_AT + 1 and math.floor(idx / Biomes.CAVE_STRETCH) % 2 == 1
end

-- the last room of a stretch of caves (where the ore machine stands)
function Biomes.isCaveEnd(idx)
	return Biomes.isCave(idx) and not Biomes.isCave(idx + 1)
end

-- the stretch between two lifts that room `idx` is in: its first room and the lift's room number
function Biomes.stretch(idx)
	local from = idx
	while from > 1 and not Biomes.isExtraction(from - 1) do
		from -= 1
	end
	local lift = idx
	while not Biomes.isExtraction(lift) do
		lift += 1
	end
	return from, lift
end

-- may this monster be in room `idx`?
function Biomes.allows(monster, idx)
	local only = Biomes.ONLY[Biomes.of(idx)]
	return only == nil or only[monster] == true
end

-- is this player in the maze right now? (TombGenerator keeps the TombRoom attribute up to date)
function Biomes.playerInMaze(plr)
	return Biomes.isMaze(plr:GetAttribute("TombRoom"))
end

-- the number of the room of biome `which` ("Maze", "Catacombs") around `pos`, or nil (reads the rooms TombGenerator
-- built; only big rooms, the ones with Center/Half attributes)
-- (`which` may also be a function: any room whose biome it says yes to)
function Biomes.roomAt(pos, which)
	local folder = workspace:FindFirstChild("TombRooms")
	if not folder then
		return nil
	end
	for _, room in ipairs(folder:GetChildren()) do
		local b = room:GetAttribute("Biome")
		if b ~= nil and (b == which or (type(which) == "function" and which(b))) then
			local c = room:GetAttribute("Center")
			local half = room:GetAttribute("Half")
			if typeof(c) == "Vector3" and typeof(half) == "number" then
				local off = pos - c
				if math.abs(off.X) <= half and math.abs(off.Z) <= half and off.Y > -10 and off.Y < 40 then
					return tonumber(room.Name:match("^Room_(%d+)$"))
				end
			end
		end
	end
	return nil
end

-- the number of the maze room around `pos`, or nil
function Biomes.mazeRoomAt(pos)
	return Biomes.roomAt(pos, "Maze")
end

-- the number of a big room around `pos` that `monster` may not be in (the maze, a lift...), or nil
function Biomes.closedRoomAt(monster, pos)
	return Biomes.roomAt(pos, function(b)
		local only = Biomes.ONLY[b]
		return only ~= nil and only[monster] ~= true
	end)
end

-- self-check: where everything is
assert(Biomes.isExtraction(100) and Biomes.isExtraction(200) and Biomes.isExtraction(250) and Biomes.isExtraction(300) and not Biomes.isExtraction(202), "lifts")
assert(Biomes.isCaveEnd(99) and Biomes.isCaveEnd(199) and Biomes.isCaveEnd(299) and not Biomes.isCave(202) and not Biomes.isCave(252) and Biomes.isCave(253), "caves")
assert(Biomes.of(251) == "Catacombs" and Biomes.of(252) == "Tomb" and Biomes.of(250) == "Extraction" and not Biomes.allows("Brute", 251), "deep catacombs")
assert(select(2, Biomes.stretch(1)) == 100 and Biomes.stretch(250) == 201 and Biomes.stretch(251) == 251, "stretches")

return Biomes
