--[[
	SPINETINGLER - Wall of flesh (animation)
	------------------------------------------------------------
	SETUP: LocalScript in StarterPlayer > StarterPlayerScripts (the game).
	Needs ReplicatedStorage > FleshWall.

	Animates every wall of flesh near you: it grows out of nothing when it
	appears, its lumps pulse with a heartbeat and its tentacles writhe and
	reach for you. Runs on your screen only, so it is smooth and costs no
	network traffic.
]]

local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local FleshWall = require(ReplicatedStorage:WaitForChild("FleshWall"))

local RANGE = 160 -- studs; walls further away aren't animated

RunService.RenderStepped:Connect(function()
	local cam = workspace.CurrentCamera
	local camPos = cam.CFrame.Position
	local now = workspace:GetServerTimeNow()
	local t = os.clock()
	for _, wall in ipairs(CollectionService:GetTagged("FleshWall")) do
		local origin = wall:GetAttribute("Origin")
		if origin and wall:IsDescendantOf(workspace) and (origin.Position - camPos).Magnitude < RANGE then
			local k = math.clamp((now - (wall:GetAttribute("Born") or 0)) / FleshWall.GROW_TIME, 0, 1)
			local grow = 1 - (1 - k) ^ 3 -- bursts out fast, then settles
			FleshWall.animate(wall, t, grow, camPos)
		end
	end
end)
