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
	medkits (nothing is used if the hold is let go early). Your own medkits are never used on you.
	One reviver at a time: whoever starts holding first is the reviver; anyone else holding is told
	"SOMEONE IS ALREADY REVIVING" and their hold does nothing (until the first one lets go).
	The server also times the hold itself (a finish sooner than REVIVE_TIME is ignored).

	NO MEDKIT LEFT = DEAD FOR GOOD: you only stay down while at least one OTHER teammate on their
	feet still has a medkit. If nobody does, you die at once (no bleeding out). This is checked
	again whenever anyone's medkits change, someone goes down, gets up, dies or leaves: a downed
	player whose last possible rescue is gone dies right then. Death is final for the run (the
	player's `PermaDead` attribute; nothing in the game gives a dead player a new body).

	BLOOD (drawn by StarterPlayerScripts > SpinetinglerBlood): this script decides when, and tells
	every screen once per case through the BloodFx RemoteEvent (server -> clients only):
	  ("hurt", character, seed, damage)  a hit (small; bigger for big hits; at most one per
	                                     HURT_COOLDOWN, damage over time is added up meanwhile)
	  ("down", character, seed)          went down: burst, spray, a pool that grows, splashes
	  ("death", character, seed)         died for real: a bigger burst, more splashes, a pool that stays
	The seed makes every screen draw the same varied splash.

	THE AXE GUARD (ServerScriptService > AxeBlock): every drop in health is shown to it first; a raised
	guard puts one blow's health straight back.
	THE BRAWLER (ClassService.guard): then the Brawler's guard; it may take one downing blow per run,
	in which case the player doesn't go down.

	If nobody is left standing (the last player standing is killed), nobody can have a medkit for
	anyone: they die, everyone who is down dies with them, and SpinetinglerSession takes everyone
	back to the menu as before. (Players who die while others still stand don't end the round.)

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
local QuotaService = require(ServerScriptService:WaitForChild("QuotaService")) -- (counts revives for the end-of-dive awards)
local AxeBlock = require(ServerScriptService:WaitForChild("AxeBlock"))
local EquipmentConfig = require(game:GetService("ReplicatedStorage"):WaitForChild("EquipmentConfig")) -- (KIT: what each medkit upgrade does)
-- DIFFICULTY (healing): a revive gives back the medkit's health (KIT) x the tier's healing (DifficultyConfig, capped).
-- (Monster DAMAGE is scaled by each monster where it hits, not here, so it's applied exactly once.)
local Difficulty = require(game:GetService("ReplicatedStorage"):WaitForChild("DifficultyConfig"))

--// CONFIG ------------------------------------------------------
local BLEED_OUT = 60 -- seconds you have, once down
local REVIVE_TIME = EquipmentConfig.KIT[0].hold -- seconds a teammate holds the key (their medkit upgrade makes it shorter: EquipmentConfig.KIT)
local REVIVE_KEY = Enum.KeyCode.R
local REACH = 9 -- studs
local CRAWL_SPEED = 4 -- studs per second (walking is 12)
local HOLD_SLACK = 0.3 -- seconds: a revive finishing this much sooner than it should still counts (lag)
local HURT_MIN = 4 -- damage (added up) before a hit shows blood
local HURT_COOLDOWN = 0.45 -- seconds between two blood bursts on the same body
local BLOOD_PER_SECOND = 25 -- most blood events sent to the clients per second (all bodies together)
--// END CONFIG --------------------------------------------------

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local kitsSaved = {} -- [player] = medkits that weren't used up this run (KIT.saved)
local downed = {} -- [player] = { char, hum, hrp, prompt, walk, jumpPower, jumpHeight, reviver, holdAt }

-- BloodFx: server -> clients only (no client ever sends anything on it; anything they send is ignored)
local bloodFx = ReplicatedStorage:FindFirstChild("BloodFx")
if not bloodFx then
	bloodFx = Instance.new("RemoteEvent")
	bloodFx.Name = "BloodFx"
	bloodFx.Parent = ReplicatedStorage
end
local bloodBudget, bloodBudgetAt = BLOOD_PER_SECOND, os.clock()
local function blood(kind, char, amount)
	local now = os.clock()
	bloodBudget = math.min(BLOOD_PER_SECOND, bloodBudget + (now - bloodBudgetAt) * BLOOD_PER_SECOND)
	bloodBudgetAt = now
	-- (going down and dying always show; only small hits are dropped when too many come at once)
	if kind == "hurt" and bloodBudget < 1 then
		return
	end
	bloodBudget -= 1
	bloodFx:FireAllClients(kind, char, math.random(1, 2 ^ 30), amount)
end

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

-- can anyone still pick `plr` up? another player on their feet with a medkit
local leaving = setmetatable({}, { __mode = "k" }) -- (players on their way out still show in GetPlayers)
local function rescuable(plr)
	for _, other in ipairs(Players:GetPlayers()) do
		if other ~= plr and not leaving[other] and standing(other) and ClassService.medkits(other) >= 1 then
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
	plr:SetAttribute("PermaDead", true)
	char:SetAttribute("AllowDeath", true)
	hum:SetStateEnabled(Enum.HumanoidStateType.Dead, true)
	hum.Health = 0
	hum:ChangeState(Enum.HumanoidStateType.Dead)
end

-- anyone down whom nobody can revive any more (no one on their feet with a medkit) dies now.
-- (Deferred and run once per frame however many things changed: a medkit taken for a revive must
-- not kill the one being revived halfway through the same step.)
local checkQueued = false
local function checkRescues()
	checkQueued = false
	local list = {}
	for plr in pairs(downed) do
		if not rescuable(plr) then
			table.insert(list, plr)
		end
	end
	for _, plr in ipairs(list) do
		if downed[plr] then
			die(plr, "no one left with a medkit to revive them")
		end
	end
end
local function checkAllDown()
	if not checkQueued then
		checkQueued = true
		task.defer(checkRescues)
	end
end

local function revive(plr, reviver)
	local d = clearDowned(plr)
	if not d then
		return
	end
	print(("[Revive] %s revived %s (%d medkits left)"):format(reviver.Name, plr.Name, ClassService.medkits(reviver)))
	if reviver ~= plr then
		QuotaService.note(reviver, "revive") -- (the HERO award)
	end
	d.char:SetAttribute("KilledBy", nil) -- (EncounterAI won't hunt anyone still marked as killed)
	d.hrp.Anchored = false
	d.hum.WalkSpeed = d.walk
	d.hum.JumpPower = d.jumpPower
	d.hum.JumpHeight = d.jumpHeight
	local health = EquipmentConfig.kit(reviver).health
	local share = math.min(Difficulty.heal(health), math.max(health, Difficulty.MAX_REVIVE_HEALTH))
	d.hum.Health = math.max(1, d.hum.MaxHealth * share)
end

local function goDown(plr, char, hum, hrp)
	if downed[plr] or char:GetAttribute("AllowDeath") then
		return
	end
	if plr:GetAttribute("PermaDead") or not rescuable(plr) then
		-- nobody on their feet has a medkit (or nobody is on their feet): no one can come for them
		die(plr, "no one can revive them")
		checkAllDown() -- (and anyone else down loses their last rescue too)
		return
	end

	local d = { char = char, hum = hum, hrp = hrp, walk = hum.WalkSpeed, jumpPower = hum.JumpPower, jumpHeight = hum.JumpHeight }
	downed[plr] = d
	char:SetAttribute("Downed", true)
	char:SetAttribute("BleedOutAt", workspace:GetServerTimeNow() + BLEED_OUT)
	char:SetAttribute("Crouching", nil)
	blood("down", char)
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
	-- one reviver at a time: the first to start holding (still on their feet, still here).
	-- (no medkit: say so the moment they start holding; the hold then does nothing)
	local function reviverValid(r)
		return r and r.Parent == Players and standing(r) ~= nil
	end
	prompt.PromptButtonHoldBegan:Connect(function(reviver)
		if reviver == plr or downed[plr] ~= d then
			return
		end
		if ClassService.medkits(reviver) < 1 then
			ClassService.notify(reviver, "medkit_required")
			return
		end
		if d.reviver and d.reviver ~= reviver and reviverValid(d.reviver) then
			ClassService.notify(reviver, "revive_busy")
			return
		end
		d.reviver = reviver
		d.holdAt = os.clock()
	end)
	prompt.PromptButtonHoldEnded:Connect(function(reviver)
		-- (let go early: nothing is spent; someone else may start)
		if d.reviver == reviver then
			task.defer(function()
				-- (deferred: a hold that just completed fires Triggered too, which must still see it)
				if d.reviver == reviver then
					d.reviver = nil
					d.holdAt = nil
				end
			end)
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
		-- only the one reviver, and only after a real hold timed here on the server
		if d.reviver ~= reviver or not d.holdAt or os.clock() - d.holdAt < EquipmentConfig.kit(reviver).hold - HOLD_SLACK then
			return
		end
		-- (checked, paid and revived in one step with no yield in between: a second reviver
		-- finishing in the same moment finds downed[plr] already cleared above and pays nothing)
		if ClassService.medkits(reviver) < 1 then
			ClassService.notify(reviver, "medkit_required")
			return
		end
		-- (the best medkit upgrade: the first one or so each run isn't used up, but it has to be in hand)
		local saved = kitsSaved[reviver] or 0
		if saved < EquipmentConfig.kit(reviver).saved then
			kitsSaved[reviver] = saved + 1
		else
			ClassService.takeMedkit(reviver)
		end
		revive(plr, reviver)
		ClassService.notify(reviver, "medkit_used", ClassService.medkits(reviver))
		ClassService.notify(plr, "revived_you", reviver.DisplayName)
		checkAllDown() -- (that may have been the last medkit: anyone else down may have lost their rescue)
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
	local hurtSum, hurtAt, hurtLast = 0, 0, 0
	hum.HealthChanged:Connect(function(health)
		local before = lastHealth
		lastHealth = health
		if plr.Character ~= char then
			return
		end
		-- (a raised axe guard, then the Brawler's guard, see every hit first: either may take this one)
		if health < before and not downed[plr]
			and (AxeBlock.absorb(plr, char, hum, before, health) or ClassService.guard(plr, char, hum, before, health)) then
			lastHealth = hum.Health
			return
		end
		if health <= 0 then
			goDown(plr, char, hum, hrp)
		elseif health < before and not downed[plr] then
			-- a hit: blood, at most one burst per HURT_COOLDOWN (damage over time adds up meanwhile)
			local now = os.clock()
			if now - hurtLast > 2 then
				hurtSum = 0 -- (old scratches don't count towards a new burst)
			end
			hurtSum += before - health
			hurtLast = now
			if hurtSum >= HURT_MIN and now - hurtAt >= HURT_COOLDOWN then
				blood("hurt", char, math.floor(math.min(hurtSum, 200)))
				hurtSum, hurtAt = 0, now
			end
		end
	end)
	hum.Died:Connect(function()
		blood("death", char) -- (Died fires once per body, whatever killed it)
		if plr.Character == char then
			plr:SetAttribute("PermaDead", true) -- (however it died: final for this run)
		end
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
		checkAllDown()
	end)
	-- a medkit used, given or taken anywhere: someone down may have just lost (or kept) their rescue
	plr:GetAttributeChangedSignal("Medkits"):Connect(checkAllDown)
	-- crawled down Layer 2's well: back on their feet in the headquarters, no medkit needed
	plr:GetAttributeChangedSignal("InStaging"):Connect(function()
		if plr:GetAttribute("InStaging") and downed[plr] then
			revive(plr, plr)
		end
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
	leaving[plr] = true
	kitsSaved[plr] = nil
	clearDowned(plr)
	for _, d in pairs(downed) do
		if d.reviver == plr then
			d.reviver, d.holdAt = nil, nil -- (left mid-revive: nothing was spent)
		end
	end
	checkAllDown() -- (the one who left may have been the last one with a medkit)
end)

-- (a safety net: anything else that changes who's on their feet is caught within a second)
task.spawn(function()
	while true do
		task.wait(1)
		if next(downed) then
			checkAllDown()
		end
	end
end)
