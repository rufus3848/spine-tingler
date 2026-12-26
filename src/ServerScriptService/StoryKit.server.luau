--[[
	StoryKit: lets the opening cutscene use the game's own tombs and caves (server).
	------------------------------------------------------------
	Script in ServerScriptService (the game). The tomb and cave meshes live in ServerStorage, where players' screens can't reach
	them; this copies the few StoryCutscene shows into ReplicatedStorage.StoryKit when the server starts. A mesh that is
	redone in Blender is therefore the new one in the cutscene too.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

--// CONFIG ------------------------------------------------------
local WANTED = {
	CatacombKit = { "WallBones", "WallHeart", "WallCross", "WallHague", "WallDoor", "CeilTile", "CaveStraightStation", "CaveStraightHollow" },
	PropModels = { "BoneBarrel", "SepulchralLamp", "CandleTall", "TombChest", "StoneCross", "Lantern", "BonePile" },
}
--// END CONFIG --------------------------------------------------

local kit = Instance.new("Folder")
kit.Name = "StoryKit"
for from, names in pairs(WANTED) do
	local folder = ServerStorage:FindFirstChild(from)
	for _, name in ipairs(names) do
		local src = folder and folder:FindFirstChild(name)
		if src then
			src:Clone().Parent = kit
		else
			warn("[Story] no " .. from .. "." .. name .. " for the cutscene")
		end
	end
end
kit.Parent = ReplicatedStorage
