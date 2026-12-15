--[[
	SPINETINGLER - Downed (player side)
	------------------------------------------------------------
	SETUP: LocalScript in StarterPlayer > StarterPlayerScripts (the game).
	Works with ServerScriptService > SpinetinglerRevive, which decides who is down and for how long.

	- Your body only dies when the server says so (AllowDeath). Until then health 0 means DOWN.
	- Down: you drop onto your front and crawl, slowly; your view sinks to the floor; the colour
	  drains; a heartbeat slows as the seconds run out; and the countdown from 60 is on screen.
	  You can't jump, and whatever you were holding is put away.
	- Every downed player is posed crawling on everyone's screen (no animation assets: the joints
	  are set each frame, after Roblox's own animations, and blend in and out).
	- Under the countdown: how many medkits your teammates on their feet still carry (only theirs can
	  get you up; when none are left the server lets you die at once).
	- The revive prompt on your own body is for your teammates: you don't see it.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Lighting = game:GetService("Lighting")

--// CONFIG ------------------------------------------------------
local CRAWL_SPEED = 4 -- keep equal to SpinetinglerRevive's CRAWL_SPEED
local BLEED_OUT = 60 -- keep equal to SpinetinglerRevive's BLEED_OUT (only used to scale the effects)
local CAMERA_DROP = 3 -- studs your view sinks while you're down
local CRAWL_STRIDE = 2.4 -- studs per crawl cycle (one reach with each arm)
local POSE_RANGE = 250 -- studs: downed players further from your camera than this aren't posed
local BLEND_TIME = 0.35 -- seconds to drop down / get back up
local HEARTBEAT_ID = "rbxassetid://87137334865541" -- (the heartbeat SpinetinglerBruteSounds uses)
local URGENT_AT = 10 -- seconds left when the countdown starts to throb
--// END CONFIG --------------------------------------------------

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local DEAD = Enum.HumanoidStateType.Dead

--// EVERY BODY, ON THIS SCREEN ------------------------------------
-- Health 0 is "down", not dead, until the server allows it: on EVERY character, not only your own.
-- (Each computer runs its own copy of everyone's Humanoid. With Dead left on for the others, your
-- copy of a downed teammate died at 0 HP and broke apart: after their revive they were still a
-- body on the floor, or invisible, on your screen while they walked around on theirs.)
local function hookBody(char)
	local hum = char:WaitForChild("Humanoid", 10)
	if not hum then
		return nil
	end
	hum:SetStateEnabled(DEAD, false)
	local function allow()
		if char:GetAttribute("AllowDeath") then
			hum:SetStateEnabled(DEAD, true)
			hum:ChangeState(DEAD)
		end
	end
	char:GetAttributeChangedSignal("AllowDeath"):Connect(allow)
	allow()
	return hum
end
local function hookPlayer(plr)
	if plr == player then
		return
	end
	plr.CharacterAdded:Connect(hookBody)
	if plr.Character then
		task.spawn(hookBody, plr.Character)
	end
end
Players.PlayerAdded:Connect(hookPlayer)
for _, plr in ipairs(Players:GetPlayers()) do
	hookPlayer(plr)
end

--// YOUR BODY ---------------------------------------------------
local function hookOwn(char)
	local hum = hookBody(char)
	if not hum then
		return
	end
	-- your teammates revive you; you don't get a prompt on yourself
	local hrp = char:WaitForChild("HumanoidRootPart", 10)
	if hrp then
		hrp.ChildAdded:Connect(function(c)
			if c:IsA("ProximityPrompt") then
				c.Enabled = false
			end
		end)
	end
end
player.CharacterAdded:Connect(hookOwn)
if player.Character then
	task.spawn(hookOwn, player.Character)
end

--// YOUR SCREEN WHILE DOWN ----------------------------------------
local gui = Instance.new("ScreenGui")
gui.Name = "SpinetinglerDownedUI"
gui.IgnoreGuiInset = true
gui.ResetOnSpawn = false
gui.DisplayOrder = 40
gui.Enabled = false
gui.Parent = playerGui

-- blood gathering at the edges of your sight
local function edge(rot)
	local f = Instance.new("Frame")
	f.Size = UDim2.fromScale(1, 1)
	f.BackgroundColor3 = Color3.fromRGB(45, 0, 0)
	f.BorderSizePixel = 0
	f.Parent = gui
	local g = Instance.new("UIGradient")
	g.Rotation = rot
	g.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.3, 1),
		NumberSequenceKeypoint.new(0.7, 1),
		NumberSequenceKeypoint.new(1, 0),
	})
	g.Parent = f
	return f
end
local edges = { edge(0), edge(90) }

local function text(t, font, size, y, color)
	local l = Instance.new("TextLabel")
	l.AnchorPoint = Vector2.new(0.5, 0.5)
	l.Position = UDim2.fromScale(0.5, y)
	l.Size = UDim2.new(0.9, 0, 0, size + 8)
	l.BackgroundTransparency = 1
	l.Text = t
	l.Font = font
	l.TextSize = size
	l.TextColor3 = color
	l.TextWrapped = true
	local s = Instance.new("UIStroke")
	s.Color = Color3.new(0, 0, 0)
	s.Thickness = 2
	s.Transparency = 0.2
	s.Parent = l
	l.Parent = gui
	return l
end
local title = text("YOU'RE DOWN", Enum.Font.GothamBlack, 30, 0.66, Color3.fromRGB(215, 30, 30))
local count = text("60", Enum.Font.GothamBlack, 76, 0.75, Color3.fromRGB(235, 225, 225))
local hint = text("Crawl to your team. They can hold R to get you up.", Enum.Font.GothamMedium, 16, 0.84, Color3.fromRGB(200, 185, 185))
-- how many medkits your teammates still carry (yours can't be used on you; none left = you die)
local kits = text("", Enum.Font.GothamMedium, 14, 0.885, Color3.fromRGB(170, 150, 150))
local countScale = Instance.new("UIScale")
countScale.Parent = count

local grade = Instance.new("ColorCorrectionEffect")
grade.Name = "DownedGrade"
grade.Enabled = false
grade.Parent = Lighting

local heartbeat = Instance.new("Sound")
heartbeat.Name = "DownedHeartbeat"
heartbeat.SoundId = HEARTBEAT_ID
heartbeat.Looped = true
heartbeat.Volume = 0
heartbeat.Parent = gui

local wasDown, fade, wasLeft = false, 0, math.huge

local function setDown(char, hum, down)
	if down then
		hum:UnequipTools()
		hum:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)
		heartbeat.TimePosition = 0
		heartbeat:Play()
	else
		hum:SetStateEnabled(Enum.HumanoidStateType.Jumping, true)
		hum.CameraOffset = Vector3.zero -- (SpinetinglerSprint takes the view over again)
	end
end

RunService.RenderStepped:Connect(function(dt)
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local down = hum ~= nil and char:GetAttribute("Downed") == true and not char:GetAttribute("AllowDeath")
	if down ~= wasDown and hum then
		setDown(char, hum, down)
	end
	wasDown = down

	fade = math.clamp(fade + (down and dt / 0.6 or -dt / 0.4), 0, 1)
	if fade <= 0 then
		if gui.Enabled then
			gui.Enabled = false
			grade.Enabled = false
			heartbeat:Stop()
		end
		return
	end
	gui.Enabled = true
	grade.Enabled = true

	local left = BLEED_OUT
	if down then
		left = math.max(0, (char:GetAttribute("BleedOutAt") or 0) - workspace:GetServerTimeNow())
		hum.WalkSpeed = CRAWL_SPEED
		hum.CameraOffset = hum.CameraOffset:Lerp(Vector3.new(0, -CAMERA_DROP, 0), math.min(1, dt * 6))
	end
	local u = 1 - left / BLEED_OUT -- 0 when you go down, 1 when the time is up
	if down then
		local n = 0
		for _, plr in ipairs(Players:GetPlayers()) do
			local c = plr.Character
			if plr ~= player and c and not c:GetAttribute("Downed") and not c:GetAttribute("AllowDeath") then
				n += plr:GetAttribute("Medkits") or 0
			end
		end
		kits.Text = ("TEAM MEDKITS: %d"):format(n)
	end
	local secs = math.ceil(left)
	count.Text = tostring(secs)
	-- each second ticks over with a small punch; harder (and red) in the last few
	if secs < wasLeft then
		countScale.Scale = secs <= URGENT_AT and 1.25 or 1.08
	end
	wasLeft = secs
	countScale.Scale += (1 - countScale.Scale) * math.min(1, dt * 8)
	count.TextColor3 = secs <= URGENT_AT and Color3.fromRGB(230, 40, 40) or Color3.fromRGB(235, 225, 225)

	local beat = math.max(0, math.sin(os.clock() * (4 - 2 * u))) ^ 8
	for _, e in ipairs(edges) do
		e.BackgroundTransparency = 1 - fade * (0.55 + 0.3 * u + 0.1 * beat)
	end
	for _, l in ipairs({ title, count, hint, kits }) do
		l.TextTransparency = 1 - fade
		l.UIStroke.Transparency = 1 - fade * 0.8
	end
	-- the colour drains and the world darkens as you bleed out
	grade.Saturation = -fade * (0.45 + 0.45 * u)
	grade.Brightness = -fade * 0.12 * u
	grade.TintColor = Color3.new(1, 1 - fade * 0.12, 1 - fade * 0.12)
	-- your heart slows as the time runs out
	heartbeat.Volume = fade * (0.7 + 0.5 * u)
	heartbeat.PlaybackSpeed = 1 - 0.35 * u
end)

--// THE CRAWL (every downed player, on every screen) ---------------
local JOINTS = { "Root", "Waist", "Neck", "LeftShoulder", "RightShoulder", "LeftElbow", "RightElbow", "LeftHip", "RightHip", "LeftKnee", "RightKnee" }
local poses = setmetatable({}, { __mode = "k" }) -- [character] = { joints, phase, last, blend }

local function findJoints(char)
	local list = {}
	for _, name in ipairs(JOINTS) do
		for _, j in ipairs(char:GetDescendants()) do
			-- (Motor6D on older rigs, AnimationConstraint on upgraded ones: both have Transform)
			if j.Name == name and (j:IsA("Motor6D") or j:IsA("AnimationConstraint")) then
				list[name] = j
				break
			end
		end
	end
	return list.Root and list or nil -- (R15 only: an R6 body just isn't posed)
end

local function A(x, y, z)
	return CFrame.Angles(x, y or 0, z or 0)
end

RunService.PreSimulation:Connect(function(dt)
	local camPos = workspace.CurrentCamera.CFrame.Position
	for _, plr in ipairs(Players:GetPlayers()) do
		local char = plr.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		local p = char and poses[char]
		local down = hum ~= nil and hrp ~= nil and char:GetAttribute("Downed") == true and hum:GetState() ~= Enum.HumanoidStateType.Dead
		if hrp and (down or (p and p.blend > 0)) and (hrp.Position - camPos).Magnitude < POSE_RANGE then
			if not p then
				local joints = findJoints(char)
				if joints then
					p = { joints = joints, phase = 0, last = hrp.Position, blend = 0, move = 0 }
					poses[char] = p
				end
			end
			if p then
				p.blend = math.clamp(p.blend + (down and dt or -dt) / BLEND_TIME, 0, 1)
				local moved = Vector3.new(hrp.Position.X - p.last.X, 0, hrp.Position.Z - p.last.Z).Magnitude
				p.last = hrp.Position
				if moved > 4 then
					moved = 0 -- (moved by something, not crawling)
				end
				p.phase = (p.phase + moved / CRAWL_STRIDE) % 1
				p.move += ((moved > 0.002 and 1 or 0) - p.move) * math.min(1, dt * 6)
				local s, mv = math.sin(p.phase * math.pi * 2), p.move
				local reachL, reachR = math.max(0, s), math.max(0, -s)
				-- flat on your front: the body tips forward round the hips and sinks to the floor
				local drop = hum.HipHeight + hrp.Size.Y / 2 - 1.15 -- (measured: torso and feet just above the floor)
				local target = {
					Root = CFrame.new(0, -drop, 0) * A(-1.45 + 0.04 * s * mv, 0.06 * s * mv, 0.05 * s * mv),
					Waist = A(0.05, 0.12 * s * mv, 0.06 * s * mv),
					Neck = A(0.95, -0.1 * s * mv, 0), -- head up, looking ahead along the floor
					-- arms reach out ahead in turn and drag you along
					LeftShoulder = A(2.55 + 0.45 * s * mv, 0, 0.15),
					RightShoulder = A(2.55 - 0.45 * s * mv, 0, -0.15),
					LeftElbow = A(0.35 + 0.6 * reachR * mv),
					RightElbow = A(0.35 + 0.6 * reachL * mv),
					-- legs dragging behind, one knee pushing at a time
					LeftHip = A(-0.1 + 0.25 * reachR * mv, 0, 0.08),
					RightHip = A(-0.1 + 0.25 * reachL * mv, 0, -0.08),
					LeftKnee = A(-0.15 - 0.6 * reachR * mv),
					RightKnee = A(-0.15 - 0.6 * reachL * mv),
				}
				local k = p.blend * p.blend * (3 - 2 * p.blend)
				for name, j in pairs(p.joints) do
					if j.Parent then
						j.Transform = j.Transform:Lerp(target[name], k)
					end
				end
			end
		elseif p and not down and p.blend <= 0 then
			poses[char] = nil
		end
	end
end)
