--[[
	SPINETINGLER - Class icons (shared, client)
	------------------------------------------------------------
	ModuleScript in ReplicatedStorage, in BOTH places (lobby and game): copy this file into both.
	ClassUI.icon(parent, classId, color) draws the class's small emblem out of plain frames (no image
	uploads, so it stays sharp at any size and takes the HorrorUI colours). Used by the lobby's class
	menu (ClassMenuClient) and the in-game indicator (ClassHUD).

	Each ICONS entry is a list of bars: { x, y, w, h, rotation } in 0..1 of the icon's box
	(x, y = the bar's centre).
]]

local ClassUI = {}

--// CONFIG ------------------------------------------------------
ClassUI.ICONS = {
	-- a cross
	Medic = { { 0.5, 0.5, 0.24, 0.8, 0 }, { 0.5, 0.5, 0.8, 0.24, 0 } },
	-- a compass needle: an arrow pointing up, with a ring mark
	Scout = { { 0.5, 0.56, 0.12, 0.66, 0 }, { 0.38, 0.3, 0.12, 0.38, -38 }, { 0.62, 0.3, 0.12, 0.38, 38 }, { 0.5, 0.9, 0.42, 0.08, 0 } },
	-- a shield: a broad top and a point below
	Brawler = { { 0.5, 0.32, 0.7, 0.4, 0 }, { 0.5, 0.56, 0.5, 0.5, 45 } },
	-- a pickaxe: curved head across the top, handle down to the bottom right
	Miner = { { 0.38, 0.3, 0.5, 0.12, -18 }, { 0.62, 0.3, 0.5, 0.12, 18 }, { 0.58, 0.6, 0.1, 0.66, -25 } },
	-- a hammer: head across the top, handle down
	Carpenter = { { 0.5, 0.22, 0.66, 0.2, 0 }, { 0.5, 0.6, 0.13, 0.62, 0 }, { 0.2, 0.22, 0.1, 0.32, 0 } },
	-- a tall church cross
	Priest = { { 0.5, 0.5, 0.13, 0.94, 0 }, { 0.5, 0.34, 0.58, 0.13, 0 } },
	-- a plain bar
	Survivor = { { 0.5, 0.5, 0.7, 0.14, 0 } },
}
--// END CONFIG --------------------------------------------------

-- Draws the emblem into a new Frame filling `parent` (keep the parent square). Returns the frame.
function ClassUI.icon(parent, classId, color, zIndex)
	local box = Instance.new("Frame")
	box.Name = "ClassIcon"
	box.BackgroundTransparency = 1
	box.Size = UDim2.fromScale(1, 1)
	box.ZIndex = zIndex or parent.ZIndex or 1
	for _, bar in ipairs(ClassUI.ICONS[classId] or ClassUI.ICONS.Survivor) do
		local f = Instance.new("Frame")
		f.AnchorPoint = Vector2.new(0.5, 0.5)
		f.Position = UDim2.fromScale(bar[1], bar[2])
		f.Size = UDim2.fromScale(bar[3], bar[4])
		f.Rotation = bar[5]
		f.BackgroundColor3 = color or Color3.new(1, 1, 1)
		f.BorderSizePixel = 0
		f.ZIndex = box.ZIndex
		f.Parent = box
	end
	box.Parent = parent
	return box
end

-- recolours an emblem made by icon()
function ClassUI.recolor(box, color)
	for _, f in ipairs(box:GetChildren()) do
		if f:IsA("Frame") then
			f.BackgroundColor3 = color
		end
	end
end

return ClassUI
