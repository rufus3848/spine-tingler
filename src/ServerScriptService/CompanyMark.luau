--[[
	CompanyMark: PROPERTY OF HARROW & VALE, painted on things (server).
	------------------------------------------------------------
	ModuleScript in ServerScriptService (the game). The words are in StoryConfig.
	  CompanyMark.on(model, cf, w, h, words, color)   stencilled on whatever part of `model` lies in front of `cf`
	  CompanyMark.at(model, cf, w, h, words, color)   the same, exactly at `cf` (on the surface, looking at it)
	The mark is an invisible sheet lying on the surface, so it takes the light like paint does. If nothing is there to
	paint on it does nothing. A model still being built outside the Workspace gets its mark once it is put in.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Story = require(ReplicatedStorage:WaitForChild("StoryConfig"))
local HorrorUI = require(ReplicatedStorage:WaitForChild("HorrorUI"))

--// CONFIG ------------------------------------------------------
local PAINT = Color3.fromRGB(196, 184, 158) -- worn off-white
local FADED = 0.22 -- how worn it is (0 = fresh paint)
local SEEN = 45 -- studs
local REACH = 12 -- studs it looks for a surface
--// END CONFIG --------------------------------------------------

local CompanyMark = {}

-- cf: in front of the surface, looking at it
function CompanyMark.on(model, cf, w, h, words, color)
	if not model:IsDescendantOf(workspace) then -- (nothing can be looked for until it's in there)
		local waiting
		waiting = model.AncestryChanged:Connect(function()
			if waiting.Connected and model:IsDescendantOf(workspace) then
				waiting:Disconnect()
				task.defer(CompanyMark.on, model, cf, w, h, words, color)
			end
		end)
		return nil
	end
	local ray = RaycastParams.new()
	ray.FilterType = Enum.RaycastFilterType.Include
	ray.FilterDescendantsInstances = { model }
	local hit = workspace:Raycast(cf.Position, cf.LookVector * REACH, ray)
	if not hit then
		return nil
	end
	return CompanyMark.at(model, cf.Rotation + hit.Position, w, h, words, color)
end

function CompanyMark.at(model, cf, w, h, words, color)
	local p = Instance.new("Part")
	p.Name = "CompanyMark"
	p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
	p.Transparency = 1
	p.Size = Vector3.new(w, h, 0.05)
	p.CFrame = cf * CFrame.new(0, 0, 0.06) * CFrame.Angles(0, math.pi, 0) -- (its front looks back at you)
	local sg = Instance.new("SurfaceGui")
	sg.Name = "Mark"
	sg.Face = Enum.NormalId.Front
	sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	sg.PixelsPerStud = 60
	sg.LightInfluence = 1
	sg.MaxDistance = SEEN
	sg.Parent = p
	local l = Instance.new("TextLabel")
	l.Size = UDim2.new(1, -8, 1, -8)
	l.Position = UDim2.fromOffset(4, 4)
	l.BackgroundTransparency = 1
	l.Text = words or Story.PROPERTY
	l.FontFace = HorrorUI.Fonts.title
	l.TextScaled = true
	l.TextColor3, l.TextTransparency = color or PAINT, FADED
	l.Parent = sg
	HorrorUI.stroke(l, color or PAINT, 3, FADED)
	p.Parent = model
	return p
end

return CompanyMark
