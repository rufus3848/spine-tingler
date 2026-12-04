--[[
	SPINETINGLER - Reviving
	------------------------------------------------------------
	SETUP: Script in ServerScriptService (the game).

	Where a player dies, a marker with their name hangs over the body (visible
	through walls to everyone still alive). A living teammate who walks up to it
	and holds R for REVIVE_TIME seconds brings them back, right there, on their
	feet. Their run carries on (TombGenerator puts them at the spot,
	SpinetinglerProgress keeps their deepest room and doesn't pay XP twice).
	If everyone is dead there is no one left to revive anyone: back to the menu.
]]

local Players = game:GetService("Players")

local REVIVE_TIME = 3 -- seconds to hold the key
local REVIVE_KEY = Enum.KeyCode.R
local REACH = 9 -- studs

local markers = {} -- [player] = the marker over their body

local function clearMarker(plr)
	if markers[plr] then
		markers[plr]:Destroy()
		markers[plr] = nil
	end
end

local function alive(plr)
	local char = plr.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	return hum and hrp and hum.Health > 0 and hrp or nil
end

local function makeMarker(plr, char, pos)
	local m = Instance.new("Part")
	m.Name = "Revive_" .. plr.Name
	m.Anchored = true
	m.CanCollide = false
	m.CanQuery = false
	m.CanTouch = false
	m.Transparency = 1
	m.Size = Vector3.new(1, 1, 1)
	m.Position = pos + Vector3.new(0, 1, 0)

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Revive"
	prompt.ObjectText = plr.DisplayName
	prompt.KeyboardKeyCode = REVIVE_KEY
	prompt.HoldDuration = REVIVE_TIME
	prompt.MaxActivationDistance = REACH
	prompt.RequiresLineOfSight = false
	prompt.Parent = m

	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromOffset(160, 44)
	bb.StudsOffset = Vector3.new(0, 4, 0)
	bb.AlwaysOnTop = true
	bb.LightInfluence = 0
	bb.MaxDistance = 220
	bb.Parent = m
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBlack
	label.TextSize = 15
	label.TextColor3 = Color3.fromRGB(255, 120, 110)
	label.TextStrokeTransparency = 0.3
	label.Text = "✚ " .. plr.DisplayName .. "\nhold R to revive"
	label.Parent = bb

	prompt.Triggered:Connect(function(reviver)
		local hrp = alive(reviver)
		-- the dead player must still be this body, and the reviver alive and next to it
		if reviver == plr or not hrp or plr.Character ~= char or not plr.Parent then
			return
		end
		if (hrp.Position - m.Position).Magnitude > REACH + 4 then
			return
		end
		clearMarker(plr)
		print(("[Revive] %s revived %s"):format(reviver.Name, plr.Name))
		plr:SetAttribute("ReviveAt", pos) -- read by TombGenerator / SpinetinglerProgress as the new body spawns
		plr:LoadCharacter()
	end)

	m.Parent = workspace
	markers[plr] = m
end

local function onCharacter(plr, char)
	clearMarker(plr)
	task.delay(3, function()
		if plr.Character == char then
			plr:SetAttribute("ReviveAt", nil)
		end
	end)
	local hum = char:WaitForChild("Humanoid", 10)
	local hrp = char:WaitForChild("HumanoidRootPart", 10)
	if not (hum and hrp) then
		return
	end
	hum.Died:Connect(function()
		if plr.Character == char then
			makeMarker(plr, char, hrp.Position)
		end
	end)
end

local function onPlayer(plr)
	plr.CharacterAdded:Connect(function(char)
		onCharacter(plr, char)
	end)
	if plr.Character then
		task.spawn(onCharacter, plr, plr.Character)
	end
end

Players.PlayerAdded:Connect(onPlayer)
for _, plr in ipairs(Players:GetPlayers()) do
	onPlayer(plr)
end
Players.PlayerRemoving:Connect(clearMarker)
