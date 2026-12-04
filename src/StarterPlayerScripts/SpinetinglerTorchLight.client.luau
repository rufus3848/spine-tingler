--[[
	SPINETINGLER - Torch light
	------------------------------------------------------------
	SETUP: LocalScript in StarterPlayer > StarterPlayerScripts.

	Makes every torch, sconce and candle (lights tagged "TombFlicker" by
	TombGenerator) flicker like a real flame: a slow breathing glow with quick
	gutters on top, each flame out of step with the others. It runs on each
	player's screen, so it is smooth and costs no network traffic.
]]

local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")

local MAX_DISTANCE = 140 -- flames further than this from the camera aren't updated

local seeds = setmetatable({}, { __mode = "k" })
local t = 0

RunService.RenderStepped:Connect(function(dt)
	t += dt
	local cam = workspace.CurrentCamera
	local camPos = cam and cam.CFrame.Position
	for _, light in ipairs(CollectionService:GetTagged("TombFlicker")) do
		local holder = light.Parent
		if holder and holder:IsA("BasePart") and (not camPos or (holder.Position - camPos).Magnitude < MAX_DISTANCE) then
			local seed = seeds[light]
			if not seed then
				seed = { math.random() * 1000, light:GetAttribute("Base") or light.Brightness, light.Range }
				seeds[light] = seed
			end
			local slow = math.noise(t * 1.3, seed[1]) -- the flame breathing
			local fast = math.noise(t * 9, seed[1] + 50) -- quick gutters
			local k = 0.88 + slow * 0.25 + fast * 0.14
			light.Brightness = seed[2] * math.max(k, 0.35)
			light.Range = seed[3] * (0.95 + slow * 0.06)
		end
	end
end)
