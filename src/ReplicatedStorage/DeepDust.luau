--[[
	DeepDust: grit and a cloud of dust coming off the roof at a place, on this screen. DeepDust(position, amount 0.3-5)
	------------------------------------------------------------
	ModuleScript in ReplicatedStorage, client only. Used by DeepClient (the place settling) and AsperClient (him, angry).
]]

local Debris = game:GetService("Debris")
local make = require(script.Parent:WaitForChild("HorrorUI")).make

return function(pos, amount)
	local at = make("Attachment", { WorldPosition = pos }, workspace.Terrain)
	local grit = make("ParticleEmitter", {
		Texture = "rbxasset://textures/particles/smoke_main.dds", Rate = 0, Lifetime = NumberRange.new(0.5, 0.9), Speed = NumberRange.new(0, 1.5), SpreadAngle = Vector2.new(180, 180), Acceleration = Vector3.new(0, -34, 0),
		Size = NumberSequence.new(0.09), Color = ColorSequence.new(Color3.fromRGB(150, 128, 98)), LightInfluence = 1, Transparency = NumberSequence.new(0.1, 0.4),
	}, at)
	local cloud = make("ParticleEmitter", {
		Texture = "rbxasset://textures/particles/smoke_main.dds", Rate = 0, Lifetime = NumberRange.new(2.5, 4.5), Speed = NumberRange.new(0.3, 1.2), SpreadAngle = Vector2.new(60, 60), Acceleration = Vector3.new(0, -1.1, 0), EmissionDirection = Enum.NormalId.Bottom,
		Size = NumberSequence.new(0.5, 2.6), Color = ColorSequence.new(Color3.fromRGB(150, 132, 104)), LightInfluence = 1, Rotation = NumberRange.new(0, 360),
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.75), NumberSequenceKeypoint.new(0.4, 0.88), NumberSequenceKeypoint.new(1, 1) }),
	}, at)
	grit:Emit(math.floor(22 * amount))
	cloud:Emit(math.floor(9 * amount))
	Debris:AddItem(at, 6)
end
