--[[
	Biomes: which stretch of rooms belongs to which biome, and which monsters may hunt there.
	Shared by the server scripts (TombGenerator, the monster AIs) and the client (ambience).

	THE STONE MAZE: room 200 is one huge stone-brick maze (TombGenerator builds it, 3 x 3 normal
	rooms in size). Its way out leads into room 201, back in the catacombs where you started.
	Only the Wall Crawler and the Mimic hunt in it. Every other monster script asks
	`Biomes.allows("<Monster>", roomNumber)` (or `isMaze`) before it spawns, targets a player
	or walks somewhere, so nothing else ever turns up in the maze, even from timers or
	random picks. The other monsters keep working everywhere else.
]]

local Biomes = {}

--// CONFIG ------------------------------------------------------
Biomes.MAZE_FROM = 200 -- the maze's room number
Biomes.MAZE_TO = 200 -- (the maze is one big room; room 201 is back in the catacombs)

-- the only monsters allowed inside each biome (biomes not listed here allow every monster)
Biomes.ONLY = {
	Maze = { WallCrawler = true, Mimic = true },
}
--// END CONFIG --------------------------------------------------

function Biomes.isMaze(idx)
	return typeof(idx) == "number" and idx >= Biomes.MAZE_FROM and idx <= Biomes.MAZE_TO
end

-- the biome name of room `idx` ("Maze" or "Tomb")
function Biomes.of(idx)
	return Biomes.isMaze(idx) and "Maze" or "Tomb"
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

-- the number of the maze room around `pos`, or nil (reads the rooms TombGenerator built)
function Biomes.mazeRoomAt(pos)
	local folder = workspace:FindFirstChild("TombRooms")
	if not folder then
		return nil
	end
	for _, room in ipairs(folder:GetChildren()) do
		if room:GetAttribute("Biome") == "Maze" then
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

return Biomes
