--[[
	SPINETINGLER - Torch flicker
	------------------------------------------------------------
	Makes every torch, sconce and candle flicker. The tomb generator tags their
	lights "TombFlicker" and stores their normal brightness in a "Base" attribute.

	This used to run on the server, which meant every brightness change was sent
	to every player ~8 times a second. Running it here costs no network at all,
	and each player still sees the same flickering.
]]

local CollectionService = game:GetService("CollectionService")

local rng = Random.new()

while true do
	for _, light in ipairs(CollectionService:GetTagged("TombFlicker")) do
		local base = light:GetAttribute("Base")
		if base then
			light.Brightness = base * (0.75 + rng:NextNumber() * 0.5)
		end
	end
	task.wait(0.12)
end
