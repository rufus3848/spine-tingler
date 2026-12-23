--[[
	Biomes: which stretch of rooms belongs to which biome, and which monsters may hunt there.
	Shared by the server scripts (TombGenerator, the monster AIs) and the client (ambience).

	THE TOMBS AND CAVES: catacombs and dirt tunnels take turns, CAVE_STRETCH rooms each (isCave).

	THE EXTRACTION ROOMS: after each major biome (the tombs and caves, then the maze and mansion, then
	tombs and caves again every EXTRACT_EVERY rooms) there is one room with an old mine lift
	(ElevatorService). It's the only way on. No monster may enter it.

	THE STONE MAZE: the room after the first lift is one huge stone-brick maze (TombGenerator builds it,
	3 x 3 normal rooms in size). Its way out leads into the mansion.
	Only the Wall Crawler and the Mimic hunt in it. Every other monster script asks
	`Biomes.allows("<Monster>", roomNumber)` (or `isMaze`) before it spawns, targets a player
	or walks somewhere, so nothing else ever turns up in the maze, even from timers or
	random picks. The other monsters keep working everywhere else.

	THE ABANDONED MANSION: the room right behind the maze's way out (TombGenerator builds it,
	MansionBuilder lays it out). An old Japanese estate, one big room in the room count like the
	maze. Only the Sakasama (MansionAI) hunts in it. Its way out is sealed until the team has
	found the 5 papers; it opens into the second extraction room.

	THE DEEP CATACOMBS (Layer 2): the room behind the lift after the mansion. Endless quarry tunnels under Paris
	(DeepCatacombs builds them, DeepLayout plans them), one "room" in the room count however far anyone walks. Only
	Asper (AsperAI) is down there; no other monster may enter it. A ladder leads on to the tombs after it.
]]

local Biomes = {}

--// CONFIG ------------------------------------------------------
Biomes.CAVE_STRETCH = 50 -- catacombs and caves take turns, this many rooms each (1-49 catacombs, 50-99 caves...)

Biomes.EXTRACT_EVERY = 200 -- a lift at the end of every stretch of tombs and caves this long (rooms 200, 400, 600...)

Biomes.MAZE_FROM = 201 -- the maze's room number (right after the first lift)
Biomes.MAZE_TO = 201 -- (the maze is one big room)

Biomes.MANSION_FROM = 202 -- the mansion's room number (right after the maze)
Biomes.MANSION_TO = 202 -- (one big room too; the second lift is right behind it)

Biomes.DEEP_AT = 204 -- Layer 2, the Deep Catacombs: right behind the lift after the mansion

-- the only monsters allowed inside each biome (biomes not listed here allow every monster)
Biomes.ONLY = {
	Maze = { WallCrawler = true, Mimic = true },
	Mansion = { Sakasama = true },
	Extraction = {}, -- (nothing hunts by the lift)
	Catacombs = { Asper = true }, -- (his, and nobody else's: AsperAI)
}
--// END CONFIG --------------------------------------------------

function Biomes.isMaze(idx)
	return typeof(idx) == "number" and idx >= Biomes.MAZE_FROM and idx <= Biomes.MAZE_TO
end

function Biomes.isMansion(idx)
	return typeof(idx) == "number" and idx >= Biomes.MANSION_FROM and idx <= Biomes.MANSION_TO
end

-- an extraction room (the lift)?
function Biomes.isExtraction(idx)
	return typeof(idx) == "number" and idx > 0 and (idx % Biomes.EXTRACT_EVERY == 0 or idx == Biomes.MANSION_TO + 1)
end

-- the Deep Catacombs?
function Biomes.isDeep(idx)
	return idx == Biomes.DEEP_AT
end

-- the biome name of room `idx` ("Maze", "Mansion", "Extraction", "Catacombs" or "Tomb")
function Biomes.of(idx)
	return (Biomes.isMaze(idx) and "Maze") or (Biomes.isMansion(idx) and "Mansion") or (Biomes.isExtraction(idx) and "Extraction") or (Biomes.isDeep(idx) and "Catacombs") or "Tomb"
end

-- is room `idx` in a stretch of caves (dirt tunnels)? The only place ore grows.
function Biomes.isCave(idx)
	return Biomes.of(idx) == "Tomb" and math.floor(idx / Biomes.CAVE_STRETCH) % 2 == 1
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

function Biomes.playerInMansion(plr)
	return Biomes.isMansion(plr:GetAttribute("TombRoom"))
end

-- the number of the room of biome `which` ("Maze", "Mansion") around `pos`, or nil (reads the rooms TombGenerator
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

-- the number of the mansion room around `pos`, or nil
function Biomes.mansionRoomAt(pos)
	return Biomes.roomAt(pos, "Mansion")
end

-- the number of a big room around `pos` that `monster` may not be in (the maze, the mansion...), or nil
function Biomes.closedRoomAt(monster, pos)
	return Biomes.roomAt(pos, function(b)
		local only = Biomes.ONLY[b]
		return only ~= nil and only[monster] ~= true
	end)
end

-- self-check: where everything is
assert(Biomes.isExtraction(200) and Biomes.isExtraction(203) and Biomes.isExtraction(400) and not Biomes.isExtraction(204), "lifts")
assert(Biomes.isCaveEnd(99) and Biomes.isCaveEnd(199) and not Biomes.isCave(200) and not Biomes.isCave(202), "caves")
assert(Biomes.of(204) == "Catacombs" and Biomes.of(205) == "Tomb" and Biomes.of(203) == "Extraction" and not Biomes.allows("Brute", 204), "deep catacombs")
assert(select(2, Biomes.stretch(1)) == 200 and Biomes.stretch(202) == 201 and Biomes.stretch(204) == 204, "stretches")

return Biomes
