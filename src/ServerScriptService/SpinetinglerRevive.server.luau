--[[
	SPINETINGLER - Reviving
	------------------------------------------------------------
	SETUP: Script in ServerScriptService (the game).

	Where a player dies, a marker with their name hangs over the body (visible
	through walls to everyone still alive: drawn by StarterPlayerScripts >
	SpinetinglerReviveMarker). A living teammate who walks up to it
	and holds R for REVIVE_TIME seconds brings them back, right there, on their
	feet. Their run carries on (TombGenerator puts them at the spot,
	SpinetinglerProgress keeps their deepest room and doesn't pay XP twice).
	If everyone is dead there is no one left to revive anyone: back to the menu.

	HOW A REVIVE WORKS (and why it is done this way):
	- Death is decided here on the server. The moment a body dies, the server takes over its
	  physics (network ownership), so the dead body lies in the same place on every screen and
	  its own player's computer can no longer move it around.
	- A revive is a brand new character from Player:LoadCharacter(). That replaces the old one
	  on the server (so for everyone), the dead body is removed, and the new body is put where
	  the old one lay. Nothing is cloned or hidden on one screen only.
]]

local Players = game:GetService("Players")

--// CONFIG ------------------------------------------------------
local REVIVE_TIME = 3 -- seconds to hold the key
local REVIVE_KEY = Enum.KeyCode.R
local REACH = 9 -- studs
local REVIVE_HEALTH = 0.5 -- share of their max health a revived player comes back with (1 = full)
--// END CONFIG --------------------------------------------------

local markers = {} -- [player] = the marker over their body
local reviving = {} -- [player] = true while their new body is being made (so it only happens once)

local function clearMarker(plr)
	if markers[plr] then
		markers[plr]:Destroy()
		markers[plr] = nil
	end
end

local function alive(plr)
	local char = plr.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	return hum and hrp and hum.Health > 0 and hrp or nil
end

local function revive(plr, char, pos)
	if reviving[plr] then
		return
	end
	reviving[plr] = true
	clearMarker(plr)
	plr:SetAttribute("ReviveAt", pos) -- read by TombGenerator / SpinetinglerProgress as the new body spawns
	local ok, err = pcall(function()
		plr:LoadCharacter()
	end)
	-- (LoadCharacter removes the old body itself; this makes sure no corpse is ever left behind)
	if char.Parent and plr.Character ~= char then
		char:Destroy()
	end
	reviving[plr] = nil
	if not ok then
		warn("[Revive] couldn't revive " .. plr.Name .. ": " .. tostring(err))
	end
end

local function makeMarker(plr, char, pos)
	local m = Instance.new("Part")
	m.Name = "Revive_" .. plr.Name
	m.Anchored = true
	m.CanCollide = false
	m.CanQuery = false
	m.CanTouch = false
	m.Transparency = 1
	m.Size = Vector3.new(1, 1, 1)
	m.Position = pos + Vector3.new(0, 1, 0)

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Revive"
	prompt.ObjectText = plr.DisplayName
	prompt.KeyboardKeyCode = REVIVE_KEY
	prompt.HoldDuration = REVIVE_TIME
	prompt.MaxActivationDistance = REACH
	prompt.RequiresLineOfSight = false
	prompt.Parent = m

	-- the marker you see (bobbing, glowing, how far) is drawn by each player's
	-- SpinetinglerReviveMarker, like the exit marker
	m:SetAttribute("Who", plr.DisplayName)
	m:SetAttribute("UserId", plr.UserId)
	game:GetService("CollectionService"):AddTag(m, "ReviveMarker")

	prompt.Triggered:Connect(function(reviver)
		local hrp = alive(reviver)
		-- the dead player must still be this body, and the reviver alive and next to it
		if reviver == plr or not hrp or plr.Character ~= char or not plr.Parent then
			return
		end
		if (hrp.Position - m.Position).Magnitude > REACH + 4 then
			return
		end
		print(("[Revive] %s revived %s"):format(reviver.Name, plr.Name))
		revive(plr, char, pos)
	end)

	m.Parent = workspace
	markers[plr] = m
end

-- the dead body belongs to the server from now on: it can't be moved by its own player's
-- computer, so it is in the same place on every screen
local function claimBody(char)
	for _, p in ipairs(char:GetDescendants()) do
		if p:IsA("BasePart") and not p.Anchored then
			pcall(function()
				p:SetNetworkOwner(nil)
			end)
		end
	end
end

local function onCharacter(plr, char)
	clearMarker(plr)
	local revived = plr:GetAttribute("ReviveAt") ~= nil
	task.delay(3, function()
		if plr.Character == char then
			plr:SetAttribute("ReviveAt", nil)
		end
	end)
	local hum = char:WaitForChild("Humanoid", 10)
	local hrp = char:WaitForChild("HumanoidRootPart", 10)
	if not (hum and hrp) then
		return
	end
	if revived then
		-- (after the perks have set their max health)
		task.delay(0.5, function()
			if plr.Character == char and hum.Health > 0 then
				hum.Health = math.max(1, hum.MaxHealth * REVIVE_HEALTH)
			end
		end)
	end
	hum.Died:Connect(function()
		claimBody(char)
		if plr.Character == char then
			makeMarker(plr, char, hrp.Position)
		end
	end)
end

local function onPlayer(plr)
	plr.CharacterAdded:Connect(function(char)
		onCharacter(plr, char)
	end)
	if plr.Character then
		task.spawn(onCharacter, plr, plr.Character)
	end
end

Players.PlayerAdded:Connect(onPlayer)
for _, plr in ipairs(Players:GetPlayers()) do
	onPlayer(plr)
end
Players.PlayerRemoving:Connect(function(plr)
	clearMarker(plr)
	reviving[plr] = nil
end)
