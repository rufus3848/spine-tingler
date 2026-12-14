--[[
	SPINETINGLER - Session (no respawning, back to the menu)
	------------------------------------------------------------
	SETUP:
	1. Insert a normal SCRIPT (NOT a LocalScript) into ServerScriptService
	   and paste this in.
	2. Set MENU_PLACE_ID below to the place id of your main menu game.
	3. Add SpinetinglerSpectate (LocalScript, StarterPlayerScripts) and use
	   the updated HorrorDeathScreen.

	WHAT IT DOES:
	- Turns off Roblox's automatic respawning. A dead player stays dead and
	  spectates the players who are still alive.
	- A dead player can press the MAIN MENU button to be sent to your menu game.
	- When EVERY player in the server is dead, a short countdown starts and
	  then everyone is sent to the menu game automatically.

	TESTING IN STUDIO:
	Teleporting does not work inside Studio (and MENU_PLACE_ID = 0 means "no menu
	game set"). Then the run is simply over: dead players stay dead and are told to
	stop the test (they are NOT respawned: a fresh body would land back in the same
	run with every barricade already broken). In a real server they are teleported,
	and if the teleport keeps failing they are kicked with a "rejoin" message.
]]

local Players = game:GetService("Players")
local TeleportService = game:GetService("TeleportService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ClassService = require(game:GetService("ServerScriptService"):WaitForChild("ClassService"))

if not RunService:IsServer() then
	warn("[Session] This must be a normal Script in ServerScriptService, not a LocalScript.")
	return
end

--// CONFIG ------------------------------------------------------
local MENU_PLACE_ID = 133133689833350 -- <-- paste the place id of your main menu game here
local ALL_DEAD_DELAY = 8 -- seconds after the last player dies before everyone is sent to the menu
local KICK_MESSAGE = "The run is over, but the main menu could not be reached. Rejoin to play again."
local TELEPORT_RETRIES = 3
local DEBUG = true
--// END CONFIG --------------------------------------------------

local function dprint(...)
	if DEBUG then
		print("[Session]", ...)
	end
end

-- Dead players stay dead; the spectate script takes over
Players.CharacterAutoLoads = false

local returnRemote = Instance.new("RemoteEvent")
returnRemote.Name = "ReturnToMenu"
returnRemote.Parent = ReplicatedStorage

-- Crouching and sliding: each player tells the server when they crouch / slide, and it is copied
-- onto their character so every other player can pose it (SpinetinglerSprint)
local crouchRemote = Instance.new("RemoteEvent")
crouchRemote.Name = "SetCrouch"
crouchRemote.Parent = ReplicatedStorage
local ModificationConfig = require(ReplicatedStorage:WaitForChild("ModificationConfig"))
crouchRemote.OnServerEvent:Connect(function(plr, crouching, sliding)
	if typeof(crouching) == "boolean" and plr.Character then
		-- (sliding is the Legs modification's tier 1: without it equipped you only crouch)
		local canSlide = ModificationConfig.equippedTier(plr, "legs") >= 1
		plr.Character:SetAttribute("Crouching", crouching or nil)
		plr.Character:SetAttribute("Sliding", (typeof(sliding) == "boolean" and sliding and crouching and canSlide) or nil)
	end
end)

local dead = {} -- players whose character has died
local leaving = {}
local countdownToken = 0
local lastReturn = {}

local function menuConfigured()
	return MENU_PLACE_ID > 0 and not RunService:IsStudio()
end

-- No menu game to go to: the run is over for this player. They stay dead (spectating);
-- RunOver tells SpinetinglerSpectate to say so. (Never LoadCharacter here: that would be a
-- free revive in a run whose barricades are already broken.)
local function endRun(plr)
	plr:SetAttribute("RunOver", true)
end

local function sendToMenu(list)
	if #list == 0 then
		return
	end
	if not menuConfigured() then
		dprint("no menu game to teleport to (Studio, or MENU_PLACE_ID is 0): the run is over")
		for _, plr in ipairs(list) do
			endRun(plr)
		end
		return
	end

	for attempt = 1, TELEPORT_RETRIES do
		local ok, err = pcall(function()
			if #list == 1 then
				TeleportService:Teleport(MENU_PLACE_ID, list[1])
			else
				TeleportService:TeleportAsync(MENU_PLACE_ID, list)
			end
		end)
		if ok then
			dprint("teleporting", #list, "player(s) to the main menu")
			return
		end
		warn("[Session] Teleport failed (attempt " .. attempt .. "): " .. tostring(err))
		task.wait(1.5)
	end
	-- the menu game can't be reached: end the run properly rather than respawning
	for _, plr in ipairs(list) do
		if plr.Parent then
			plr:Kick(KICK_MESSAGE)
		end
	end
end

local function cancelCountdown()
	countdownToken += 1
	ReplicatedStorage:SetAttribute("AllDeadCountdown", nil)
end

local function startCountdown()
	countdownToken += 1
	local token = countdownToken
	task.spawn(function()
		for remaining = ALL_DEAD_DELAY, 1, -1 do
			if token ~= countdownToken then
				return
			end
			ReplicatedStorage:SetAttribute("AllDeadCountdown", remaining)
			task.wait(1)
		end
		if token ~= countdownToken then
			return
		end
		ReplicatedStorage:SetAttribute("AllDeadCountdown", nil)
		local list = {}
		for _, plr in ipairs(Players:GetPlayers()) do
			if dead[plr] then
				table.insert(list, plr)
			end
		end
		sendToMenu(list)
	end)
end

local function evaluate()
	local total, deadCount = 0, 0
	for _, plr in ipairs(Players:GetPlayers()) do
		if not leaving[plr] then
			total += 1
			if dead[plr] then
				deadCount += 1
			end
		end
	end
	if total > 0 and deadCount == total then
		if ReplicatedStorage:GetAttribute("AllDeadCountdown") == nil then
			dprint("everyone is dead: going back to the menu in", ALL_DEAD_DELAY, "seconds")
			startCountdown()
		end
	else
		if ReplicatedStorage:GetAttribute("AllDeadCountdown") ~= nil then
			cancelCountdown()
		end
	end
end

local function onCharacter(plr, char)
	dead[plr] = nil
	plr:SetAttribute("RunOver", nil) -- (a teammate's revive puts them back in the run)
	evaluate()
	local hum = char:WaitForChild("Humanoid", 10)
	if not hum then
		return
	end
	hum.Died:Connect(function()
		dead[plr] = true
		dprint(plr.Name, "died")
		evaluate()
	end)
end

local function onPlayer(plr)
	plr.CharacterAdded:Connect(function(char)
		onCharacter(plr, char)
	end)
	if plr.Character then
		task.spawn(onCharacter, plr, plr.Character)
	else
		-- first spawn (automatic loading is off, so do it here), in the player's class look
		-- (ClassService: the body is built from the class's description, never the player's avatar)
		task.spawn(function()
			task.wait(0.5) -- lets the tomb generator hook the player first
			if plr.Parent and not plr.Character then
				ClassService.spawn(plr)
			end
		end)
	end
end

Players.PlayerAdded:Connect(onPlayer)
for _, plr in ipairs(Players:GetPlayers()) do
	onPlayer(plr)
end

Players.PlayerRemoving:Connect(function(plr)
	leaving[plr] = true
	dead[plr] = nil
	lastReturn[plr] = nil
	task.defer(function()
		leaving[plr] = nil
		evaluate()
	end)
end)

-- The MAIN MENU button (only dead players may use it)
returnRemote.OnServerEvent:Connect(function(plr)
	if not dead[plr] then
		return
	end
	local now = os.clock()
	if now - (lastReturn[plr] or 0) < 3 then
		return
	end
	lastReturn[plr] = now
	dprint(plr.Name, "pressed MAIN MENU")
	sendToMenu({ plr })
end)