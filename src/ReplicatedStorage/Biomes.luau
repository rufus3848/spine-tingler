--[[
	Biomes: which stretch of rooms belongs to which biome, and which monsters may hunt there.
	Shared by the server scripts (TombGenerator, the monster AIs) and the client (ambience).

	THE STONE MAZE: room 200 is one huge stone-brick maze (TombGenerator builds it, 3 x 3 normal
	rooms in size). Its way out leads into room 201, back in the catacombs where you started.
	Only the Wall Crawler and the Mimic hunt in it. Every other monster script asks
	`Biomes.allows("<Monster>", roomNumber)` (or `isMaze`) before it spawns, targets a player
	or walks somewhere, so nothing else ever turns up in the maze, even from timers or
	random picks. The other monsters keep working everywhere else.

	THE ABANDONED MANSION: room 201 sits right behind the maze's way out (TombGenerator builds it,
	MansionBuilder lays it out). An old Japanese estate, one big room in the room count like the
	maze. Only the Sakasama (MansionAI) hunts in it. Its way out is sealed until the team has
	found the 5 papers; it opens into room 202, the catacombs ("Tomb") again.
]]

local Biomes = {}

--// CONFIG ------------------------------------------------------
Biomes.MAZE_FROM = 200 -- the maze's room number
Biomes.MAZE_TO = 200 -- (the maze is one big room; room 201 is back in the catacombs)

Biomes.MANSION_FROM = 201 -- the mansion's room number (right after the maze)
Biomes.MANSION_TO = 201 -- (one big room too; room 202 is back in the catacombs)

-- the only monsters allowed inside each biome (biomes not listed here allow every monster)
Biomes.ONLY = {
	Maze = { WallCrawler = true, Mimic = true },
	Mansion = { Sakasama = true },
}
--// END CONFIG --------------------------------------------------

function Biomes.isMaze(idx)
	return typeof(idx) == "number" and idx >= Biomes.MAZE_FROM and idx <= Biomes.MAZE_TO
end

function Biomes.isMansion(idx)
	return typeof(idx) == "number" and idx >= Biomes.MANSION_FROM and idx <= Biomes.MANSION_TO
end

-- the biome name of room `idx` ("Maze", "Mansion" or "Tomb")
function Biomes.of(idx)
	return (Biomes.isMaze(idx) and "Maze") or (Biomes.isMansion(idx) and "Mansion") or "Tomb"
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

return Biomes
