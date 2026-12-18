--[[
	SPINETINGLER - Torch light
	------------------------------------------------------------
	SETUP: LocalScript in StarterPlayer > StarterPlayerScripts.

	Makes every torch, sconce and candle (lights tagged "TombFlicker" by
	TombGenerator) flicker like a real flame: a slow breathing glow with quick
	gutters on top, each flame out of step with the others. It runs on each
	player's screen, so it is smooth and costs no network traffic.
	Lights with the Electric attribute (the bare bulbs in the Stone Maze) burn
	steady instead, then now and then go through a bad spell of stuttering
	on and off; their bulb goes dark with them.
]]

local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")

local MAX_DISTANCE = 140 -- flames further than this from the camera aren't updated
local BAD_SPELL = 0.18 -- bulbs: higher = longer, more frequent stuttering spells (0 = about half the time)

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
				-- Kept on the light: entries in the weak table get collected, and re-reading the flickered Range shrank every flame to nothing
				if not light:GetAttribute("BaseRange") then
					light:SetAttribute("BaseRange", light.Range)
				end
				seed = { math.random() * 1000, light:GetAttribute("Base") or light.Brightness, light:GetAttribute("BaseRange"), light:GetAttribute("Electric") == true }
				seeds[light] = seed
			end
			if seed[4] then
				-- a bare bulb on a bad connection: steady, except in a bad spell when it cuts in and out
				local on = true
				if math.noise(t * 0.6, seed[1]) > BAD_SPELL then
					on = math.noise(t * 22, seed[1] + 9) > -0.05
				end
				light.Brightness = on and seed[2] or seed[2] * 0.05
				holder.Transparency = on and 0 or 0.75 -- (bulbs are opaque when lit)
				continue
			end
			local slow = math.noise(t * 1.3, seed[1]) -- the flame breathing
			local fast = math.noise(t * 9, seed[1] + 50) -- quick gutters
			local k = 0.88 + slow * 0.25 + fast * 0.14
			light.Brightness = seed[2] * math.max(k, 0.35)
			light.Range = seed[3] * (0.95 + slow * 0.06)
		end
	end
end)
