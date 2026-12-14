--[[
	SPINETINGLER - Blocking with the axe (server)
	------------------------------------------------------------
	ModuleScript in ServerScriptService. Required by SpinetinglerRevive, which shows it every drop in a
	player's health before anything else (before the Brawler's guard, before going down).

	- The client holds right click / L2 / BLOCK and sends AxeBlock(true), lets go and sends (false).
	  The server only raises the guard if they are holding the axe, alive, not downed and not in the
	  cooldown after their last block; it sets the character's `Blocking` attribute (everyone's screen
	  poses the arms from it).
	- A guard that has been up for AxeConfig.BLOCK_RAISE stops ONE blow: health goes straight back,
	  the rest of the same attack can't hurt them for BLOCK_GRACE, the guard drops and can't be raised
	  again for BLOCK_COOLDOWN. The character's `BlockedAt` (server time) tells every screen to play the
	  impact (SpinetinglerAxe).
	- Not blocked: damage over time (small drops close together), kill sequences (BLOCK_IGNORES, e.g.
	  the Demon's), and anything once AllowDeath is set. Where the blow came from isn't known here
	  (monsters just lower Health), so a raised guard stops a blow from any side.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AxeConfig = require(ReplicatedStorage:WaitForChild("AxeConfig"))

local AxeBlock = {}

local MAX_CHANGES_PER_SECOND = 8 -- raise/lower messages a player may send

local remote = ReplicatedStorage:FindFirstChild("AxeBlock")
if not (remote and remote:IsA("RemoteEvent")) then
	remote = Instance.new("RemoteEvent")
	remote.Name = "AxeBlock"
	remote.Parent = ReplicatedStorage
end

-- [player] = { char, up, raisedAt, cooldownUntil, lastHitAt, graceUntil, savedHealth, windowStart, count }
local state = {}

local function holdingAxe(char)
	local t = char and char:FindFirstChild("Axe")
	return t ~= nil and t:IsA("Tool")
end

local function stateFor(plr, char)
	local st = state[plr]
	if not st or st.char ~= char then
		st = {
			char = char,
			up = false,
			raisedAt = 0,
			cooldownUntil = 0,
			lastHitAt = -math.huge,
			graceUntil = 0,
			savedHealth = 0,
			windowStart = 0,
			count = 0,
		}
		state[plr] = st
	end
	return st
end

local function lower(st)
	st.up = false
	if st.char and st.char.Parent then
		st.char:SetAttribute("Blocking", nil)
	end
end

remote.OnServerEvent:Connect(function(plr, up)
	if type(up) ~= "boolean" then
		return
	end
	local char = plr.Character
	if not char then
		return
	end
	local st = stateFor(plr, char)
	local now = os.clock()
	if now - st.windowStart > 1 then
		st.windowStart, st.count = now, 0
	end
	st.count += 1
	if st.count > MAX_CHANGES_PER_SECOND then
		return
	end

	if not up then
		lower(st)
		return
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if st.up or now < st.cooldownUntil or not (hum and hum.Health > 0 and holdingAxe(char)) then
		return
	end
	if char:GetAttribute("Downed") or char:GetAttribute("AllowDeath") then
		return
	end
	st.up = true
	st.raisedAt = now
	char:SetAttribute("Blocking", true)
end)

-- Called by SpinetinglerRevive for every drop in health (before > after). True = this drop was
-- blocked and health has been put back (the caller must not treat it as a hit).
function AxeBlock.absorb(plr, char, hum, before, after)
	local st = state[plr]
	if not st or st.char ~= char then
		return false
	end
	local now = os.clock()
	local lastHit = st.lastHitAt
	st.lastHitAt = now

	-- the rest of the attack the guard already stopped
	if now < st.graceUntil and not char:GetAttribute("AllowDeath") then
		hum.Health = math.max(st.savedHealth, after)
		return true
	end

	if not st.up or now - st.raisedAt < AxeConfig.BLOCK_RAISE then
		return false
	end
	if before <= 0 or char:GetAttribute("Downed") or char:GetAttribute("AllowDeath") or not holdingAxe(char) then
		return false
	end
	local killer = char:GetAttribute("KilledBy")
	if killer and AxeConfig.BLOCK_IGNORES[killer] then
		return false -- (a kill sequence: no axe stops that)
	end
	if before - after < AxeConfig.BLOCK_MIN_HIT and now - lastHit < AxeConfig.BLOCK_DOT_GAP then
		return false -- (damage over time)
	end

	st.savedHealth = before
	st.graceUntil = now + AxeConfig.BLOCK_GRACE
	st.cooldownUntil = now + AxeConfig.BLOCK_COOLDOWN
	lower(st)
	char:SetAttribute("KilledBy", nil)
	hum.Health = before
	char:SetAttribute("BlockedAt", workspace:GetServerTimeNow())
	return true
end

-- the guard drops the moment the axe leaves their hand
local function watch(plr, char)
	char.ChildRemoved:Connect(function(c)
		local st = state[plr]
		if st and st.char == char and st.up and c:IsA("Tool") and c.Name == "Axe" then
			lower(st)
		end
	end)
end
local function onPlayer(plr)
	plr.CharacterAdded:Connect(function(char)
		watch(plr, char)
	end)
	if plr.Character then
		watch(plr, plr.Character)
	end
end
Players.PlayerAdded:Connect(onPlayer)
for _, plr in ipairs(Players:GetPlayers()) do
	onPlayer(plr)
end
Players.PlayerRemoving:Connect(function(plr)
	state[plr] = nil
end)

return AxeBlock
