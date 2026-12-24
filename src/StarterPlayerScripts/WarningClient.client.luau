--[[
	WarningClient: "RUN AWAY" flickers on your screen while you can see a creature that is about to attack
	------------------------------------------------------------
	LocalScript in StarterPlayerScripts. The creatures' own scripts say when that is, by the attributes below; this only checks that you
	can see it (on your screen, near enough, no wall between). The lettering is ReplicatedStorage > WarningText.
	The Watcher has his own words (WatcherClient). The Fright and the Host have no wait before they attack, so they have none.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")

local WarningText = require(ReplicatedStorage:WaitForChild("WarningText"))
local UIState = require(ReplicatedStorage:WaitForChild("UIState"))

--// CONFIG ------------------------------------------------------
local RANGE = 80 -- studs: further than this it's lost in the dark anyway
-- tag = { the attribute, its values while it's about to attack, how far above its root to look for it (studs) }
local ABOUT_TO = {
	Brute = { "Action", { Grace = true, Stare = true }, 2 },
	Demon = { "State", { Grace = true }, 4 },
	Mimic = { "Action", { Notice = true, Reveal = true }, 1 },
	Dormeur = { "State", { Emerging = true }, 1 },
	Cultist = { "Waking", { [true] = true }, 6 },
	WallCrawler = { "State", { Warn = true }, 0 }, -- (you see the wall crack: WarnAt)
	Asper = { "Clip", { Reveal = true }, 0 },
}
--// END CONFIG --------------------------------------------------

local player = Players.LocalPlayer
local ray = RaycastParams.new()
ray.FilterType = Enum.RaycastFilterType.Exclude
ray.RespectCanCollide = true

local function sees(creature, up)
	local part = creature:IsA("BasePart") and creature or creature:IsA("Model") and creature.PrimaryPart or creature:FindFirstChildWhichIsA("BasePart", true)
	local at = creature:GetAttribute("WarnAt") or part and part.Position + Vector3.new(0, up, 0)
	local camera = workspace.CurrentCamera
	if not at or not select(2, camera:WorldToViewportPoint(at)) then
		return false
	end
	local eye = camera.CFrame.Position
	if (at - eye).Magnitude > RANGE then
		return false
	end
	local ignore = { creature }
	for _, p in Players:GetPlayers() do
		table.insert(ignore, p.Character)
	end
	ray.FilterDescendantsInstances = ignore
	return workspace:Raycast(eye, at - eye, ray) == nil
end

local function threatened()
	for tag, a in ABOUT_TO do
		for _, creature in CollectionService:GetTagged(tag) do
			if a[2][creature:GetAttribute(a[1])] and creature:IsDescendantOf(workspace) and sees(creature, a[3]) then
				return true
			end
		end
	end
	return false
end

while true do
	task.wait(0.1)
	local char = player.Character
	if UIState.gameplay() and char and not char:GetAttribute("Downed") and threatened() then
		WarningText.flicker("RUN AWAY", 0.25)
	end
end
