--[[
	SPINETINGLER - Glitchless telemetry (server)
	------------------------------------------------------------
	SETUP:
	1. Insert Glitchless.rbxmx into ReplicatedStorage
	   (right-click ReplicatedStorage > Insert from File). It must end up as
	   ReplicatedStorage.Glitchless.
	2. Game Settings > Security > turn ON "Allow HTTP Requests", then SAVE or
	   PUBLISH the place (the setting is only kept after a save/publish).
	3. Insert a normal SCRIPT (not a LocalScript) into ServerScriptService,
	   name it SpinetinglerGlitchless, and paste this whole file in.

	WHAT IT SENDS (all anonymous: no names, display names or user IDs):
	- Automatically: every player's frame rate, stutters, script errors, ping,
	  loading time and device type, plus the server's frame rate and memory.
	- From the game:
	    death            cause = "monster" / "other", and the room it happened in
	    room_reached     each new tomb room a player enters (number + room type)
	    syringe_used     a stamina syringe was injected
	    monster_stare    the monster froze and stared at this player
	    monster_chase    the monster started chasing this player
	    monster_broke_plank  (server) the monster smashed a plank
	    all_players_dead     (server) the whole server died

	Studio play tests are tagged as tester / dev, so they stay out of the real
	player numbers.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local CollectionService = game:GetService("CollectionService")

local Glitchless = require(ReplicatedStorage:WaitForChild("Glitchless"))

Glitchless.init({
	service = "spine-tingler",
	clientToken = "gl_pub__jGZVpe3V_Ia4yXE0KIOxd1u", -- public, write-only; stays on the server
	intake = "https://api.glitchless.gg",
})

local MONSTER_KILL_RANGE = 15 -- a death this close to the monster counts as the monster's

local function roomTypeOf(index)
	local folder = workspace:FindFirstChild("TombRooms")
	local room = folder and folder:FindFirstChild("Room_" .. tostring(index))
	return room and room:GetAttribute("RoomType") or "unknown"
end

local function monsterNear(pos)
	for _, model in ipairs(CollectionService:GetTagged("Monster")) do
		local part = model:FindFirstChild("MonsterSkull") or model.PrimaryPart
		if part and (part.Position - pos).Magnitude <= MONSTER_KILL_RANGE then
			return true
		end
	end
	return false
end

-- ---------------------------------------------------------------- players
local function onCharacter(plr, char)
	local hum = char:WaitForChild("Humanoid", 10)
	local hrp = char:WaitForChild("HumanoidRootPart", 10)
	if not hum then
		return
	end
	hum.Died:Connect(function()
		local room = plr:GetAttribute("TombRoom")
		Glitchless.death(plr, {
			cause = (hrp and monsterNear(hrp.Position)) and "monster" or "other",
			room = room or 0,
		})
	end)
end

local function onPlayer(plr)
	local furthest = 0
	plr:GetAttributeChangedSignal("TombRoom"):Connect(function()
		local room = plr:GetAttribute("TombRoom")
		if typeof(room) == "number" and room > furthest then
			furthest = room
			Glitchless.track(plr, "room_reached", { room = room, room_type = roomTypeOf(room) })
		end
	end)
	plr:GetAttributeChangedSignal("SyringeUsed"):Connect(function()
		Glitchless.track(plr, "syringe_used", { room = plr:GetAttribute("TombRoom") or 0 })
	end)

	plr.CharacterAdded:Connect(function(char)
		onCharacter(plr, char)
	end)
	if plr.Character then
		task.spawn(onCharacter, plr, plr.Character)
	end
end

Players.PlayerAdded:Connect(onPlayer)
for _, plr in ipairs(Players:GetPlayers()) do
	task.spawn(onPlayer, plr)
end

-- ---------------------------------------------------------------- monster
local watched = {}
local function watchMonster(model)
	if watched[model] then
		return
	end
	watched[model] = true
	local last = model:GetAttribute("State")
	model:GetAttributeChangedSignal("State"):Connect(function()
		local state = model:GetAttribute("State")
		if state ~= last and (state == "Stare" or state == "Chase") then
			local userId = model:GetAttribute("TargetUserId")
			local target = typeof(userId) == "number" and Players:GetPlayerByUserId(userId)
			if target then
				Glitchless.track(target, state == "Stare" and "monster_stare" or "monster_chase", {
					room = target:GetAttribute("TombRoom") or 0,
				})
			end
		end
		last = state
	end)
	-- forget the monster once it is gone, so this table doesn't grow forever
	model.Destroying:Connect(function()
		watched[model] = nil
	end)
end
for _, model in ipairs(CollectionService:GetTagged("Monster")) do
	watchMonster(model)
end
CollectionService:GetInstanceAddedSignal("Monster"):Connect(watchMonster)

-- the tomb generator makes this event; the monster fires it whenever it smashes a plank
task.spawn(function()
	local plankEvent = ServerStorage:WaitForChild("PlankBreakSound", 30)
	if plankEvent then
		plankEvent.Event:Connect(function(_, last)
			Glitchless.server.count("monster_broke_plank", { barricade_destroyed = last and true or false }, 1)
		end)
	end
end)

-- ---------------------------------------------------------------- whole server
local countingDown = false
ReplicatedStorage:GetAttributeChangedSignal("AllDeadCountdown"):Connect(function()
	local v = ReplicatedStorage:GetAttribute("AllDeadCountdown")
	if v ~= nil and not countingDown then
		countingDown = true
		Glitchless.server.track("all_players_dead", { players = #Players:GetPlayers() })
	elseif v == nil then
		countingDown = false
	end
end)
