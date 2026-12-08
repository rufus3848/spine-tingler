--[[
	SPINETINGLER - Perk effects (the game)
	------------------------------------------------------------
	SETUP: Script in ServerScriptService (the game). Needs ServerScriptService >
	PlayerProfile and ReplicatedStorage > Progression.

	Every time a character spawns, each perk the player has equipped (in the
	menu's PERKS screen) gets its effect here.

	TO ADD A PERK: add it to Progression.PERKS (in both places), then add a
	function with the same id to EFFECTS below. It is called with
	(player, character, humanoid) each time the character spawns.

	Damage from the Brute and Fright is multiplied by the player's
	"DamageTaken" attribute (1 = normal), so perks can make you tougher.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Progression = require(ReplicatedStorage:WaitForChild("Progression"))
local Profile = require(ServerScriptService:WaitForChild("PlayerProfile"))

local EFFECTS = {
	thick_skin = function(_, _, hum)
		hum.MaxHealth += 20
		hum.Health = hum.MaxHealth
	end,

	-- Roblox already heals 1% of max health a second: this adds the same again
	second_wind = function(_, _, hum)
		task.spawn(function()
			-- (keeps going through being downed and revived; never heals you while you're down)
			while hum.Parent and hum:GetState() ~= Enum.HumanoidStateType.Dead do
				local dt = task.wait(0.5)
				if hum.Health > 0 and hum.Health < hum.MaxHealth then
					hum.Health = math.min(hum.MaxHealth, hum.Health + hum.MaxHealth * 0.01 * dt)
				end
			end
		end)
	end,

	iron_will = function(plr)
		plr:SetAttribute("DamageTaken", (plr:GetAttribute("DamageTaken") or 1) * 0.85)
	end,
}

local function apply(plr, char)
	local hum = char:WaitForChild("Humanoid", 10)
	local data = Profile.get(plr)
	if not (hum and data) or char.Parent == nil then
		return
	end
	plr:SetAttribute("DamageTaken", 1)
	for _, id in ipairs(data.equipped) do
		local effect = EFFECTS[id]
		if effect and data.owned[id] then
			local ok, err = pcall(effect, plr, char, hum)
			if not ok then
				warn("[Perks] " .. id .. " failed: " .. tostring(err))
			end
		elseif not effect and Progression.byId[id] then
			warn("[Perks] " .. id .. " has no effect yet (add it to EFFECTS)")
		end
	end
end

local function onPlayer(plr)
	plr.CharacterAdded:Connect(function(char)
		apply(plr, char)
	end)
	if plr.Character then
		task.spawn(apply, plr, plr.Character)
	end
end

Players.PlayerAdded:Connect(onPlayer)
for _, plr in ipairs(Players:GetPlayers()) do
	onPlayer(plr)
end
