--[[
	SPINETINGLER - Getting paid for getting out (server)
	------------------------------------------------------------
	ModuleScript in ServerScriptService (the game).

	payOut(plr): once a run for each player, only when they really got out: the lift's RETURN HOME (ElevatorService), or
	LEAVE FOR THE LOBBY from the headquarters after Layer 2: Entrance (goHome, SpinetinglerSession). The dead get nothing.
	(The hoists that let you leave from any room were removed on 24 Dec 2026: owner's request.)
	  objectives (the finished ones, whoever did them) + getting out (more the deeper you went) + the valuables
	  you're carrying + your photographs + your own teddy bear
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Difficulty = require(ReplicatedStorage:WaitForChild("DifficultyConfig"))
local LootTools = require(ServerScriptService:WaitForChild("LootTools"))
local ObjectiveService = require(ServerScriptService:WaitForChild("ObjectiveService"))
local EquipmentService = require(ServerScriptService:WaitForChild("EquipmentService"))
local QuotaService = require(ServerScriptService:WaitForChild("QuotaService"))

--// CONFIG ------------------------------------------------------
local OUT_BASE, OUT_ROOM = 100, 8 -- FUNDS for getting out, and for each room deep you got (x the difficulty's rewards)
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

--// LEAVING -----------------------------------------------------
-- out of the headquarters for good, with what they carry
function ExtractionService.goHome(plr)
	local char = plr.Character
	ExtractionService.payOut(plr)
	plr:SetAttribute("InIntro", nil) -- (before StagingService lets go of them: InIntro alone would start the cutscene on their screen)
	plr:SetAttribute("Extracted", true) -- (SpinetinglerProgress pays XP, SpinetinglerSession counts them out)
	-- their body goes: nothing can hunt it, and nobody left behind can be revived by it
	task.defer(function()
		if plr.Character == char then
			plr.Character = nil
		end
		if char then
			char:Destroy()
		end
	end)
end

return ExtractionService
