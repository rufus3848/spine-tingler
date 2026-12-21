--[[
	SPINETINGLER - The Singing Cultist (shared)
	------------------------------------------------------------
	SETUP: ModuleScript in ReplicatedStorage. Used by ServerScriptService > CultistAI (which moves it) and
	StarterPlayerScripts > CultistClient (which draws it, poses it and runs the jumpscare).

	On the server it is only an invisible Root and some attributes: State, Pose, Moving, Stone, T0. What you see is
	ReplicatedStorage.CreatureRigs.Cultist (made in Blender, assets/SingingCultist), drawn and posed on every screen by
	CreatureRig from ReplicatedStorage.CultistClipData. Everyone reads the same attributes, so everyone sees the same thing.

	It never moves while anyone can see it: what you see is the pose it froze in, a different one each time you look back.
	The server picks the pose while nobody is looking (the "Pose" attribute).
]]

local CultistModel = {}

--// CONFIG ------------------------------------------------------
CultistModel.HEIGHT = 10.5 -- studs, hood tip to hem (a player is about 5.5). The model is built this tall

-- the jumpscare, in seconds from the moment you turn round and see it. (The Blender clip "Scare" is animated to these
-- times: change them here and in assets/SingingCultist/source/anim.py together.)
CultistModel.SCARE = {
	snap = 0.12, -- your view is wrenched onto it
	rise = 0.32, -- it rears up over you, its arms going up, its jaw dropping
	lunge = 0.55, -- it folds down into your face
	strike = 0.68, -- it hits you (half your health)
	vanish = 1.15, -- the screen cuts to black and it's gone
	length = 1.6,
}

-- the poses it can be caught in while hunting (clips in CultistClipData; "Statue" is the bowed stone one)
CultistModel.HUNT_POSES = { "Sprint", "Reach", "Broken", "Hymn", "Clawing", "Pointing", "Crouch" }
--// END CONFIG --------------------------------------------------

-- (server) a new cultist: the root everything hangs off
function CultistModel.build()
	local model = Instance.new("Model")
	model.Name = "SingingCultist"
	local root = Instance.new("Part")
	root.Name = "Root"
	root.Transparency = 1
	root.Anchored = true
	root.CanCollide = false
	root.CanQuery = false
	root.CanTouch = false
	root.Size = Vector3.new(2, 0.2, 2)
	root.CFrame = CFrame.new()
	root.Parent = model
	model.PrimaryPart = root
	return model
end

-- (server) stone, or cloth and clay
function CultistModel.setStone(model, stone)
	model:SetAttribute("Stone", stone)
end

return CultistModel
