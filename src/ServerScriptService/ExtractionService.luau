--[[
	SPINETINGLER - Getting out, and getting paid for it (server)
	------------------------------------------------------------
	ModuleScript in ServerScriptService (the game).

	THE HOISTS (ExpeditionProps puts one in every dozen rooms). Anyone on their feet can call one:
	  Idle -> Called (CALL seconds, very loud) -> Open (OPEN seconds, sooner if everybody is aboard) -> Leaving -> Idle
	Whoever is standing on the platform when it leaves is out. You don't need the objectives or the quota. It
	comes back empty, so whoever was left behind can call it again. A downed player can't be taken: revive
	them first. Once nobody who's left can revive them they die, like always (SpinetinglerRevive).
	On the model: State, EndsAt (server time), Room. On ReplicatedStorage: "Hoist" = "State:EndsAt:Room" (the HUD).

	THE MONEY: payOut(plr), once a run for each player, only when they really got out (also by the lift, "RETURN
	HOME": ElevatorService). The dead get nothing.
	  objectives (the finished ones, whoever did them) + getting out (more the deeper you went) + the valuables
	  you're carrying + your photographs + your own teddy bear
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")
local TweenService = game:GetService("TweenService")

local Difficulty = require(ReplicatedStorage:WaitForChild("DifficultyConfig"))
local LootTools = require(ServerScriptService:WaitForChild("LootTools"))
local ObjectiveService = require(ServerScriptService:WaitForChild("ObjectiveService"))
local EquipmentService = require(ServerScriptService:WaitForChild("EquipmentService"))
local QuotaService = require(ServerScriptService:WaitForChild("QuotaService"))

--// CONFIG ------------------------------------------------------
local CALL = 25 -- seconds from calling it until it's down
local OPEN = 20 -- seconds it waits
local LEAVE = 3 -- seconds it takes to go
local NOISE = 75 -- studs creatures hear the winch from, every NOISE_EVERY seconds (much more and every bone wall two rooms away wakes up)
local NOISE_EVERY = 5
local OUT_BASE, OUT_ROOM = 100, 8 -- FUNDS for getting out, and for each room deep you got (x the difficulty's rewards)
local PLATFORM = Vector3.new(5.4, 9, 3.7) -- half its width, its height, half its depth
local SOUNDS = {
	winch = { "rbxassetid://9126234868", 0.9, true },
	bell = { "rbxassetid://9113584742", 1, false },
}
--// END CONFIG --------------------------------------------------

local ExtractionService = {}

local paidRemote = ReplicatedStorage:FindFirstChild("ExpeditionPaid") or Instance.new("RemoteEvent")
paidRemote.Name = "ExpeditionPaid" -- server -> client: what you were paid
paidRemote.Parent = ReplicatedStorage

--// THE MONEY ---------------------------------------------------
local paid = {} -- [UserId] = true (the id: leaving and coming back doesn't pay twice)

function ExtractionService.payOut(plr)
	if paid[plr.UserId] or plr:GetAttribute("PermaDead") then
		return nil
	end
	paid[plr.UserId] = true
	local mult = Difficulty.mult("rewards")
	local function whole(n)
		return math.floor(n * mult + 0.5)
	end
	local pay = {}
	pay.objectives, pay.done = ObjectiveService.reward()
	pay.room = plr:GetAttribute("TombRoom") or 1
	pay.out = whole(OUT_BASE + OUT_ROOM * pay.room)
	local value, tools = LootTools.carried(plr)
	pay.valuables, pay.pieces = whole(value), #tools
	for _, t in ipairs(tools) do
		t:Destroy()
	end
	local shots, n = EquipmentService.photos(plr)
	pay.photos, pay.shots = whole(shots), n
	pay.bear = EquipmentService.bearHome(plr)
	pay.total = pay.objectives + pay.out + pay.valuables + pay.photos + pay.bear
	local ok, Economy = pcall(require, ServerScriptService:WaitForChild("Economy", 5))
	if not (ok and Economy and Economy.addMoney(plr, pay.total, "EXTRACTED")) then
		warn(("[Extraction] %s's %d FUNDS couldn't be paid"):format(plr.Name, pay.total))
		pay.failed = true
	end
	if pay.valuables > 0 then
		QuotaService.earned(plr, pay.valuables) -- (carried out counts towards the team's quota, like the chute)
	end
	QuotaService.note(plr, "paid", pay)
	paidRemote:FireClient(plr, pay)
	print(("[Extraction] %s got out of room %d with %d FUNDS"):format(plr.Name, pay.room, pay.total))
	return pay
end

--// THE HOIST ---------------------------------------------------
-- up and in the run (a downed player has 0 health)
local function standing(plr)
	local char = plr.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if hum and hrp and hum.Health > 0 and not char:GetAttribute("Downed") and not plr:GetAttribute("PermaDead")
		and not plr:GetAttribute("Extracted") and not plr:GetAttribute("InIntro") then
		return hrp, char
	end
	return nil
end

-- who is on the platform, and is that everybody who could be?
function ExtractionService.aboard(base)
	local on, everybody = {}, true
	for _, plr in ipairs(Players:GetPlayers()) do
		local hrp, char = standing(plr)
		if hrp then
			local p = base:PointToObjectSpace(hrp.Position)
			if math.abs(p.X) <= PLATFORM.X and math.abs(p.Z) <= PLATFORM.Z and p.Y > 0 and p.Y < PLATFORM.Y then
				table.insert(on, { plr = plr, char = char })
			else
				everybody = false
			end
		elseif plr.Character and plr.Character:GetAttribute("Downed") then
			everybody = false -- (somebody may still be going back for them)
		end
	end
	return on, everybody and #on > 0
end

local function leave(who)
	for _, s in ipairs(who) do
		-- (they may have been hit, or have stepped into the shaft, while it was leaving)
		if s.plr.Parent and s.plr.Character == s.char and standing(s.plr) then
			ExtractionService.payOut(s.plr)
			s.plr:SetAttribute("Extracted", true) -- (SpinetinglerProgress pays XP, SpinetinglerSession counts them out)
			-- their body leaves the tomb: nothing can hunt it, and nobody left behind can be revived by it
			task.defer(function()
				if s.plr.Character == s.char then
					s.plr.Character = nil
				end
				s.char:Destroy()
			end)
		end
	end
end

function ExtractionService.run(model, room)
	local base = model:GetPivot()
	local root = model.PrimaryPart
	local sounds = {}
	for name, def in pairs(SOUNDS) do
		local s = Instance.new("Sound")
		s.Name, s.SoundId, s.Volume, s.Looped = name, def[1], def[2], def[3]
		s.RollOffMode = Enum.RollOffMode.InverseTapered
		s.RollOffMinDistance, s.RollOffMaxDistance = 14, 220
		s.Parent = root
		sounds[name] = s
	end
	local at = Instance.new("Attachment")
	at.Position = Vector3.new(0, 4, 0)
	at.Parent = root
	local light = Instance.new("PointLight")
	light.Color, light.Range, light.Brightness = Color3.fromRGB(255, 60, 40), 22, 1
	light.Parent = at
	local pp = Instance.new("ProximityPrompt")
	pp.ActionText, pp.ObjectText, pp.HoldDuration = "Call the hoist", "Extraction hoist", 1.2
	pp.MaxActivationDistance, pp.RequiresLineOfSight = 12, false
	pp.Parent = at

	-- the platform rides out of sight up the shaft until it's called
	local lift = {}
	for _, p in ipairs(model:GetChildren()) do
		if p:IsA("BasePart") and p.Name:match("^Platform__") then
			lift[p] = p.CFrame
		end
	end
	local solid = model:FindFirstChild("Solid")
	local function move(up, seconds)
		for p, cf in pairs(lift) do
			TweenService:Create(p, TweenInfo.new(seconds, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), { CFrame = cf + Vector3.new(0, up, 0), Transparency = up > 0 and 1 or 0 }):Play()
		end
		if solid then
			solid.CanCollide = up == 0
		end
	end
	local function set(state, seconds)
		local ends = seconds and workspace:GetServerTimeNow() + seconds or 0
		model:SetAttribute("State", state)
		model:SetAttribute("EndsAt", ends)
		ReplicatedStorage:SetAttribute("Hoist", state ~= "Idle" and ("%s:%.2f:%d"):format(state, ends, room) or nil)
	end
	model:SetAttribute("Room", room)
	move(16, 0)
	set("Idle")

	local busy = false
	local function go(caller)
		set("Called", CALL)
		pp.Enabled = false
		light.Color = Color3.fromRGB(255, 170, 60)
		sounds.winch:Play()
		move(0, CALL)
		if solid then
			solid.CanCollide = false
		end
		local ends, lastNoise = os.clock() + CALL, 0
		while os.clock() < ends and model.Parent do
			if os.clock() - lastNoise >= NOISE_EVERY then
				lastNoise = os.clock()
				local ev = ServerStorage:FindFirstChild("CreatureNoise")
				if ev and caller.Parent then
					ev:Fire(caller, base.Position, NOISE)
				end
			end
			task.wait(0.25)
		end
		if solid then
			solid.CanCollide = true
		end
		sounds.winch:Stop()
		sounds.bell:Play()
		light.Color = Color3.fromRGB(150, 230, 150)
		set("Open", OPEN)
		ends = os.clock() + OPEN
		local full = 0
		while os.clock() < ends and model.Parent do
			local _, everybody = ExtractionService.aboard(base)
			full = everybody and full + 0.25 or 0
			if full >= 2.5 then
				break -- (everyone's on: no need to wait)
			end
			task.wait(0.25)
		end
		local on = ExtractionService.aboard(base)
		if #on > 0 and model.Parent then
			set("Leaving", LEAVE)
			for _, s in ipairs(on) do
				s.plr:SetAttribute("Leaving", true) -- (their screen fades: ExpeditionHUD)
			end
			sounds.winch:Play()
			task.wait(LEAVE)
			for _, s in ipairs(on) do
				s.plr:SetAttribute("Leaving", nil)
			end
			-- (only those still on it)
			local still = ExtractionService.aboard(base)
			leave(still)
		end
		sounds.winch:Stop()
		light.Color = Color3.fromRGB(255, 60, 40)
		move(16, 4)
		set("Idle")
		pp.Enabled = true
	end
	pp.Triggered:Connect(function(plr)
		local hrp = standing(plr)
		if busy or not hrp or (hrp.Position - base.Position).Magnitude > 18 then
			return
		end
		local other = ReplicatedStorage:GetAttribute("Hoist")
		if other then
			return -- (one at a time: the HUD can only show one)
		end
		busy = true
		local ok, err = pcall(go, plr)
		if not ok then
			warn("[Extraction] the hoist in room " .. room .. " broke: " .. tostring(err))
			set("Idle")
			pp.Enabled = true
		end
		busy = false
	end)
	-- (its room was deleted while it was working)
	model.AncestryChanged:Connect(function()
		if not model:IsDescendantOf(workspace) and busy then
			ReplicatedStorage:SetAttribute("Hoist", nil)
		end
	end)
end

return ExtractionService
