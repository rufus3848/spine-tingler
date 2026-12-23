--[[
	SPINETINGLER - Admin commands
	------------------------------------------------------------
	SETUP: Script in ServerScriptService (the game). Works with
	StarterPlayerScripts > SpinetinglerAdminMenu (the menu, press P).

	Only the players listed in ADMINS get the menu, and the server checks every
	request against that list itself (the menu is just buttons).

	Commands:
	  "Cave"  sends you straight to the next stretch of caves (TombGenerator builds
	          the rooms up to it first, so it can take a few seconds)
	  "Room100" sends you to room 100 (just before the first Singing Cultist stretch;
	          only works while room 100 hasn't been left behind and deleted)
	  "Cave2"  sends you to room 150, the start of the second stretch of caves (where the
	          Angered Demon lives; same rule: only while room 150 still exists)
	  "Maze"   sends you to the Stone Maze (right after the first lift)
	  "Mansion" sends you to the Abandoned Mansion (right after the maze)
	  "Deep"   sends you to Layer 2, the Deep Catacombs (room 204, by the lift)
	  "DeepFace" puts you in front of the next stone face still asleep there; "DeepHurry" cuts the countdown to 10 s
	  "MansionPapers" collects all 5 of the mansion's papers at once (breaks the seal)
	  "Sakasama" brings the mansion's creature out straight away (MansionAI)
	  "Cultist" puts you in front of the Singing Cultist (walking you to the room of the next statue first
	          if none stands yet; CultistAI). Stand still and look at it: it's only a statue while you're
	          in its room or before it
	  "Mimic"  sends you to the Stone Maze if you aren't there, then puts a fresh disguised
	          Mimic a little way off (MimicAI; it replaces any Mimic already there)

	Remote (made here, in ReplicatedStorage):
	  AdminCommand (client -> server) the command's name
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

--// CONFIG ------------------------------------------------------
-- admins by user ID (IDs never change; usernames can)
local ADMINS = {
	[141032777] = true, -- CulturedRufus
	[2654835011] = true, -- Xincorp
	[3771331829] = true, -- Graciouswetfart5
}
local COOLDOWN = 3 -- seconds between commands
--// END CONFIG --------------------------------------------------

local remote = ReplicatedStorage:FindFirstChild("AdminCommand") or Instance.new("RemoteEvent")
remote.Name = "AdminCommand"
remote.Parent = ReplicatedStorage

local last = {} -- [player] = when they last ran a command

local function teleport(plr, toRoom)
	local tp = ServerStorage:WaitForChild("AdminTeleportToCave", 10)
	local ok, sent = pcall(function()
		return tp and tp:Invoke(plr, toRoom)
	end)
	if not (ok and sent) then
		warn("[Admin] couldn't send " .. plr.Name .. " to " .. (toRoom and "room " .. toRoom or "the caves"))
	end
end

local COMMANDS = {
	Cave = function(plr)
		teleport(plr)
	end,
	Room100 = function(plr)
		teleport(plr, 100)
	end,
	Cave2 = function(plr)
		teleport(plr, 150)
	end,
	Maze = function(plr)
		teleport(plr, require(ReplicatedStorage:WaitForChild("Biomes")).MAZE_FROM)
	end,
	Lift = function(plr)
		teleport(plr, require(ReplicatedStorage:WaitForChild("Biomes")).EXTRACT_EVERY)
	end,
	Mansion = function(plr)
		teleport(plr, require(ReplicatedStorage:WaitForChild("Biomes")).MANSION_FROM)
	end,
	Deep = function(plr)
		teleport(plr, require(ReplicatedStorage:WaitForChild("Biomes")).DEEP_AT)
	end,
	DeepFace = function(plr)
		local f = ServerStorage:FindFirstChild("AdminDeep")
		if f and plr:GetAttribute("Biome") == "Catacombs" then
			f:Invoke(plr, "face")
		end
	end,
	DeepHurry = function(plr)
		local f = ServerStorage:FindFirstChild("AdminDeep")
		if f and f:Invoke(plr, "hurry") then
			f:Invoke(plr, "well")
		end
	end,
	MansionPapers = function(plr)
		local f = ServerStorage:FindFirstChild("AdminMansion")
		if not (f and pcall(f.Invoke, f, plr, "papers")) then
			warn("[Admin] no mansion to collect papers in (go there first)")
		end
	end,
	Sakasama = function(plr)
		local f = ServerStorage:FindFirstChild("AdminMansion")
		if not (f and pcall(f.Invoke, f, plr, "spawn")) then
			warn("[Admin] no mansion for the Sakasama (go there first)")
		end
	end,
	Cultist = function(plr)
		local find = ServerStorage:FindFirstChild("AdminCultist")
		if not find then
			warn("[Admin] CultistAI isn't running")
			return
		end
		local ok, got = pcall(find.Invoke, find, plr:GetAttribute("TombRoom"))
		if ok and type(got) == "number" then
			-- It's put up half a second after its room is built. A room with no space for it (a narrow
			-- passage) passes it on to the next room built, so after 2 s with nothing, walk one room on.
			local toRoom = got
			teleport(plr, toRoom)
			for tries = 1, 24 do
				task.wait(0.5)
				ok, got = pcall(find.Invoke, find, toRoom)
				if not ok or typeof(got) == "Instance" then
					break
				end
				if tries % 4 == 0 then
					toRoom += 1
					teleport(plr, toRoom)
				end
			end
		end
		local char = plr.Character
		if not (ok and typeof(got) == "Instance" and char and char.PrimaryPart) then
			warn("[Admin] couldn't find the Singing Cultist for " .. plr.Name)
			return
		end
		local at = got:GetPivot()
		local stand = at.Position + at.LookVector * 10 + Vector3.new(0, 3.2, 0) -- 10 studs in front of its face
		char:PivotTo(CFrame.lookAt(stand, at.Position + Vector3.new(0, 3.2, 0)))
	end,
	Mimic = function(plr)
		local Biomes = require(ReplicatedStorage:WaitForChild("Biomes"))
		if not Biomes.playerInMaze(plr) then
			teleport(plr, Biomes.MAZE_FROM)
		end
		local spawnMimic = ServerStorage:FindFirstChild("AdminSpawnMimic")
		local ok, done = pcall(function()
			return spawnMimic and spawnMimic:Invoke(plr)
		end)
		if not (ok and done) then
			warn("[Admin] couldn't spawn the Mimic near " .. plr.Name)
		end
	end,
}

remote.OnServerEvent:Connect(function(plr, command)
	if not ADMINS[plr.UserId] or typeof(command) ~= "string" or not COMMANDS[command] then
		return
	end
	local now = os.clock()
	if last[plr] and now - last[plr] < COOLDOWN then
		return
	end
	last[plr] = now
	print(("[Admin] %s: %s"):format(plr.Name, command))
	COMMANDS[command](plr)
end)

-- tells the menu who may see it (the server still checks every command)
local function mark(plr)
	if ADMINS[plr.UserId] then
		plr:SetAttribute("Admin", true)
	end
end
Players.PlayerAdded:Connect(mark)
for _, plr in ipairs(Players:GetPlayers()) do
	mark(plr)
end
Players.PlayerRemoving:Connect(function(plr)
	last[plr] = nil
end)
