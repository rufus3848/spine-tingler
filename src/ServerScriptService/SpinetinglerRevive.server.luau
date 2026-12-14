--[[
	SPINETINGLER - Downed, bleeding out, reviving
	------------------------------------------------------------
	SETUP: Script in ServerScriptService (the game). Works with:
	  StarterPlayerScripts > SpinetinglerDowned       keeps your body from dying while you're down,
	                                                  the crawl, your countdown
	  StarterPlayerScripts > SpinetinglerReviveMarker the marker your teammates see over you
	  StarterCharacterScripts > Health                regeneration that never heals you at 0

	When something kills you (your health reaches 0) you don't die: you go DOWN. You crawl
	along the floor and you have BLEED_OUT seconds. A teammate standing next to you who holds R
	for REVIVE_TIME seconds gets you back up, right there, with REVIVE_HEALTH of your health.
	It's the same body: no respawn, so the menu doesn't come back, and you keep your items.
	If the time runs out you die for real and spectate as before.

	MEDKITS (ServerScriptService > ClassService): reviving needs a medkit. Holding R with none shows
	"MEDKIT REQUIRED" and does nothing; a revive that completes uses exactly one of the REVIVER's
	medkits (nothing is used if the hold is let go early). Two people finishing the same revive at
	once can't both pay: the first one to finish revives, the second finds nobody down.
	THE AXE GUARD (ServerScriptService > AxeBlock): every drop in health is shown to it first; a raised
	guard puts one blow's health straight back.
	THE BRAWLER (ClassService.guard): then the Brawler's guard; it may take one downing blow per run,
	in which case the player doesn't go down.

	If nobody is left standing to revive anyone (the last player standing is killed), nobody
	goes down: they die, everyone who is down dies with them, and SpinetinglerSession takes
	everyone back to the menu as before.

	Every monster treats health 0 as dead, so a downed player is left alone.
	Once a body really dies, the server takes over its physics (network ownership), so the corpse
	lies in the same place on every screen.

	On the character (for the clients):
	  Downed      true while down
	  BleedOutAt  server time (workspace:GetServerTimeNow()) when the time runs out
	  AllowDeath  true once it really has to die (the client lets the body die)
]]

local Players = game:GetService("Players")
local CollectionService = game:GetService("CollectionService")
local ServerScriptService = game:GetService("ServerScriptService")

local ClassService = require(ServerScriptService:WaitForChild("ClassService"))
local AxeBlock = require(ServerScriptService:WaitForChild("AxeBlock"))
local ModService = require(ServerScriptService:WaitForChild("ModService")) -- (modifications: Defensive Blocks, and it runs the abilities)

--// CONFIG ------------------------------------------------------
local BLEED_OUT = 60 -- seconds you have, once down
local REVIVE_TIME = 1.5 -- seconds a teammate holds the key
local REVIVE_KEY = Enum.KeyCode.R
local REACH = 9 -- studs
local REVIVE_HEALTH = 0.5 -- fraction of max health you come back with
local CRAWL_SPEED = 4 -- studs per second (walking is 12)
--// END CONFIG --------------------------------------------------

local downed = {} -- [player] = { char, hum, hrp, prompt, walk, jumpPower, jumpHeight }

-- on their feet: alive, not down, playing
local function standing(plr)
	local char = plr.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if hum and hrp and hum.Health > 0 and not char:GetAttribute("Downed") and not plr:GetAttribute("Spectating") then
		return hrp
	end
	return nil
end

local function anyoneStanding(except)
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= except and standing(plr) then
			return true
		end
	end
	return false
end

local function clearDowned(plr)
	local d = downed[plr]
	downed[plr] = nil
	if d then
		if d.prompt then
			d.prompt:Destroy()
		end
		CollectionService:RemoveTag(d.hrp, "ReviveMarker")
		d.char:SetAttribute("Downed", nil)
		d.char:SetAttribute("BleedOutAt", nil)
	end
	return d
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

-- dies for real: SpinetinglerDowned lets the body die on the player's side too, then the death
-- screen, spectating, XP and the everyone-dead countdown all follow from Humanoid.Died as before
local function die(plr, why)
	local d = clearDowned(plr)
	local char = d and d.char or plr.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not hum or char:GetAttribute("AllowDeath") then
		return
	end
	print(("[Revive] %s died (%s)"):format(plr.Name, why))
	char:SetAttribute("AllowDeath", true)
	hum:SetStateEnabled(Enum.HumanoidStateType.Dead, true)
	hum.Health = 0
	hum:ChangeState(Enum.HumanoidStateType.Dead)
end

-- nobody left on their feet: nobody can come for the ones who are down
local function checkAllDown()
	if next(downed) and not anyoneStanding(nil) then
		local list = {}
		for plr in pairs(downed) do
			table.insert(list, plr)
		end
		for _, plr in ipairs(list) do
			die(plr, "nobody left standing")
		end
	end
end

local function revive(plr, reviver)
	local d = clearDowned(plr)
	if not d then
		return
	end
	print(("[Revive] %s revived %s (%d medkits left)"):format(reviver.Name, plr.Name, ClassService.medkits(reviver)))
	d.char:SetAttribute("KilledBy", nil) -- (DemonAI won't hunt anyone still marked as killed)
	d.hrp.Anchored = false
	d.hum.WalkSpeed = d.walk
	d.hum.JumpPower = d.jumpPower
	d.hum.JumpHeight = d.jumpHeight
	d.hum.Health = math.max(1, d.hum.MaxHealth * REVIVE_HEALTH)
end

local function goDown(plr, char, hum, hrp)
	if downed[plr] or char:GetAttribute("AllowDeath") then
		return
	end
	if not anyoneStanding(plr) then
		-- the last one standing: no one to revive them, so they (and anyone down) die now
		die(plr, "last one standing")
		checkAllDown()
		return
	end

	local d = { char = char, hum = hum, hrp = hrp, walk = hum.WalkSpeed, jumpPower = hum.JumpPower, jumpHeight = hum.JumpHeight }
	downed[plr] = d
	char:SetAttribute("Downed", true)
	char:SetAttribute("BleedOutAt", workspace:GetServerTimeNow() + BLEED_OUT)
	char:SetAttribute("Crouching", nil)
	hum.WalkSpeed = CRAWL_SPEED
	hum.JumpPower = 0
	hum.JumpHeight = 0
	print(("[Revive] %s is down (%d seconds to be revived)"):format(plr.Name, BLEED_OUT))

	-- the revive: on the body itself, so it moves with them as they crawl
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "RevivePrompt"
	prompt.ActionText = "Revive"
	prompt.ObjectText = plr.DisplayName
	prompt.KeyboardKeyCode = REVIVE_KEY
	prompt.HoldDuration = REVIVE_TIME
	prompt.MaxActivationDistance = REACH
	prompt.RequiresLineOfSight = false
	prompt.Parent = hrp
	d.prompt = prompt
	-- (no medkit: say so the moment they start holding; the hold then does nothing)
	prompt.PromptButtonHoldBegan:Connect(function(reviver)
		if reviver ~= plr and ClassService.medkits(reviver) < 1 then
			ClassService.notify(reviver, "medkit_required")
		end
	end)
	prompt.Triggered:Connect(function(reviver)
		local rhrp = standing(reviver)
		if reviver == plr or not rhrp or downed[plr] ~= d or plr.Character ~= char then
			return
		end
		if (rhrp.Position - hrp.Position).Magnitude > REACH + 4 then
			return
		end
		-- (checked, paid and revived in one step with no yield in between: a second reviver
		-- finishing in the same moment finds downed[plr] already cleared above and pays nothing)
		if not ClassService.takeMedkit(reviver) then
			ClassService.notify(reviver, "medkit_required")
			return
		end
		revive(plr, reviver)
		ClassService.notify(reviver, "medkit_used", ClassService.medkits(reviver))
		ClassService.notify(plr, "revived_you", reviver.DisplayName)
	end)

	-- the marker teammates see (drawn by SpinetinglerReviveMarker)
	hrp:SetAttribute("Who", plr.DisplayName)
	hrp:SetAttribute("UserId", plr.UserId)
	CollectionService:AddTag(hrp, "ReviveMarker")

	task.delay(BLEED_OUT, function()
		if downed[plr] == d then
			die(plr, "bled out")
		end
	end)
end

local function onCharacter(plr, char)
	local hum = char:WaitForChild("Humanoid", 10)
	local hrp = char:WaitForChild("HumanoidRootPart", 10)
	if not (hum and hrp) then
		return
	end
	-- (the player's own side does the same: SpinetinglerDowned)
	hum:SetStateEnabled(Enum.HumanoidStateType.Dead, false)
	local lastHealth = hum.Health
	hum.HealthChanged:Connect(function(health)
		local before = lastHealth
		lastHealth = health
		if plr.Character ~= char then
			return
		end
		-- (a raised axe guard, then a Defensive Block (Left Arm modification), then the Brawler's guard,
		-- see every hit first: any one of them may take this one)
		if health < before and not downed[plr]
			and (AxeBlock.absorb(plr, char, hum, before, health) or ModService.absorb(plr, char, hum, before, health)
				or ClassService.guard(plr, char, hum, before, health)) then
			lastHealth = hum.Health
			return
		end
		if health <= 0 then
			goDown(plr, char, hum, hrp)
		end
	end)
	hum.Died:Connect(function()
		claimBody(char)
		local d = downed[plr]
		if d and d.char == char then
			clearDowned(plr)
		end
		checkAllDown()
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
	clearDowned(plr)
	task.defer(checkAllDown) -- (the one who left may have been the last one standing)
end)
