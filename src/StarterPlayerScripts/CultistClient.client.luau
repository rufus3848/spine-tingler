--[[
	SPINETINGLER - The Singing Cultist (player side)
	------------------------------------------------------------
	SETUP: LocalScript in StarterPlayer > StarterPlayerScripts (the game).
	Works with ServerScriptService > CultistAI, ReplicatedStorage > CultistModel, CreatureRig, CultistClipData and
	CreatureRigs.Cultist.

	- Draws every cultist where the server has it, in the pose the server picked. It never walks while seen, but it isn't a
	  photograph: its mouth was open on a note when you looked, and slowly closes. For a while it is as still as the stone it
	  came from; then you notice it is breathing, and that its head has come round towards whoever is nearest. Watch it long
	  enough and it starts to mouth the hymn, without a sound.
	- Unseen it runs, singing: its jaw follows the real loudness of the hymn.
	- The jumpscare, when you turn round and it's at your back (timings: CultistModel.SCARE): your view is wrenched onto it,
	  it rears up over you, then folds down into your face with its jaw hanging and its hands either side of your head, and
	  the screen cuts to black. When it comes back, it's gone.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local ContentProvider = game:GetService("ContentProvider")
local Lighting = game:GetService("Lighting")
local Debris = game:GetService("Debris")

local CultistModel = require(ReplicatedStorage:WaitForChild("CultistModel"))
local CreatureRig = require(ReplicatedStorage:WaitForChild("CreatureRig"))
local scareRemote = ReplicatedStorage:WaitForChild("CultistScare")
local S = CultistModel.SCARE

--// CONFIG ------------------------------------------------------
local INHALE_SOUND = "rbxassetid://9120494643" -- the sharp breath as you turn and see it
local SCREECH_SOUND = "rbxassetid://6929727004" -- as it rears up
local STING_SOUND = "rbxassetid://85438846694496" -- as it lunges
local HIT_SOUND = "rbxassetid://7385343500" -- as it hits you
local FOV_CLOSE = 58 -- your view narrows to this as it fills it
local SHAKE = 1 -- how violently your view shakes (0 = not at all)
-- caught in the open (seconds since it froze)
local JAW_CLOSE = 3.5 -- its mouth takes this long to close on the note it was singing
local STILL = 3 -- it is perfectly still this long, then its breathing fades in
local HEAD_TURN = 14 -- degrees: how far its head comes round towards the nearest player...
local HEAD_TIME = 14 -- ...and how long that takes: too slow to see it move
local MOUTH_AFTER, MOUTH_FOR, MOUTH_REST = 7, 8, 9 -- then it mouths the hymn for a while, and stops, and does it again
-- the hymn
local LOUD = 260 -- PlaybackLoudness that opens its jaw all the way
local JAW_OPEN = 0.38 -- radians further than the clip has it
local STRIDE = 6.5 -- studs it covers in one full cycle of its run
-- where the scare is staged: the clip is animated for exactly this
local SCARE_AWAY, SCARE_EYE = 2.4, 4.9 -- studs from you, and how far your eyes are above its feet
local MASK = Vector3.new(0, 8.95, -1.1) -- the middle of its face at rest (studs, model space)
--// END CONFIG --------------------------------------------------

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

task.spawn(function()
	pcall(ContentProvider.PreloadAsync, ContentProvider, { ReplicatedStorage:WaitForChild("CreatureRigs"):WaitForChild("Cultist") })
	CreatureRig.preload("Cultist")
end)

local function sound(id, volume, speed)
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = volume
	s.PlaybackSpeed = speed or 1
	s.Parent = playerGui
	s:Play()
	Debris:AddItem(s, 8)
end
local function smooth(a, b, x)
	x = math.clamp((x - a) / (b - a), 0, 1)
	return x * x * (3 - 2 * x)
end

--// DRAWING IT ------------------------------------------------------
local drawn = {} -- [the server's model] = what this screen shows for it
local function forget(m)
	local a = drawn[m]
	if a and not a.stage then -- (never in the middle of this screen's jumpscare: it goes once the black lifts)
		drawn[m] = nil
		a.rig:destroy()
	end
end
CollectionService:GetInstanceRemovedSignal("Cultist"):Connect(forget)

local function make(m)
	local rig = CreatureRig.new("Cultist", workspace)
	rig.layers.Breathe, rig.layers.Sing = { t = 0, w = 0 }, { t = 0, w = 0 }
	local a = { rig = rig, jaw = 0, skins = {}, phase = 0, at = m:GetPivot(), stone = false }
	-- every mesh has two skins: cloth and clay, and the same thing in stone (the folder Stone in the rig)
	local stones = rig.model:FindFirstChild("Stone")
	for _, p in ipairs(rig.model:GetChildren()) do
		if p:IsA("MeshPart") then
			table.insert(a.skins, { part = p, cloth = p:FindFirstChildOfClass("SurfaceAppearance"), stone = stones and stones:FindFirstChild(p.Name) })
		end
	end
	drawn[m] = a
	return a
end
local function setStone(a, stone)
	a.stone = stone
	for _, s in ipairs(a.skins) do
		if s.cloth and s.stone then
			s.cloth.Parent = not stone and s.part or nil
			s.stone.Parent = stone and s.part or nil
		end
	end
end

-- how far round (radians) its head should come to face whoever is nearest: the same on every screen
local function towardNearest(cf)
	local best, bestD
	for _, plr in ipairs(Players:GetPlayers()) do
		local hrp = plr.Character and plr.Character:FindFirstChild("HumanoidRootPart")
		local d = hrp and (hrp.Position - cf.Position).Magnitude
		if d and (not bestD or d < bestD) then
			best, bestD = hrp.Position, d
		end
	end
	if not best then
		return 0
	end
	local v = cf:PointToObjectSpace(best)
	local limit = math.rad(HEAD_TURN)
	return math.clamp(math.atan2(-v.X, -v.Z), -limit, limit)
end

RunService:BindToRenderStep("CultistPose", Enum.RenderPriority.Camera.Value - 1, function(dt)
	local now = workspace:GetServerTimeNow()
	for m in pairs(drawn) do
		if not m:IsDescendantOf(workspace) then
			forget(m) -- (between a scare and its next statue the server takes it out of the world)
		end
	end
	for _, m in ipairs(CollectionService:GetTagged("Cultist")) do
		if m:IsDescendantOf(workspace) then
			local a = drawn[m] or make(m)
			local rig, cf = a.rig, a.stage or m:GetPivot()
			local state, pose, moving = m:GetAttribute("State"), m:GetAttribute("Pose") or "Statue", m:GetAttribute("Moving") == true
			local stone = m:GetAttribute("Stone") == true
			if stone ~= a.stone then
				setStone(a, stone)
			end
			local doing = state == "Scare" and "Scare" or moving and "Run" or pose
			local still = state == "Statue" and doing == a.doing and cf == a.at
			if doing ~= a.doing then
				-- (it is caught in a pose at once: only its run is ever eased into)
				rig:play(doing, { fade = doing == "Run" and 0.12 or 0, at = doing == "Scare" and math.max(0, now - (m:GetAttribute("T0") or now)) or 0, restart = true })
				a.doing, a.since = doing, now
			end
			if not still then -- (a stone statue costs nothing)
				local t = now - a.since
				local breathe, sing, head = 0, 0, 0
				if state == "Statue" or doing == "Scare" then
					a.jaw = 0
				elseif moving then
					local chant = m.PrimaryPart and m.PrimaryPart:FindFirstChild("Chant")
					local loud = chant and chant.IsPlaying and math.clamp(chant.PlaybackLoudness / LOUD, 0, 1) or 0
					a.jaw += (loud * JAW_OPEN - a.jaw) * (1 - math.exp(-dt * 16))
					sing = 0.35
				else
					breathe = state == "Behind" and 1 or smooth(STILL, STILL + 4, t)
					a.jaw *= math.exp(-dt * 3 / JAW_CLOSE)
					if t > MOUTH_AFTER then
						local k = (t - MOUTH_AFTER) % (MOUTH_FOR + MOUTH_REST)
						sing = 0.75 * smooth(0, 1.5, k) * (1 - smooth(MOUTH_FOR - 1.5, MOUTH_FOR, k))
					end
					head = towardNearest(cf) * smooth(1, HEAD_TIME, t)
				end
				rig.layers.Breathe.t, rig.layers.Breathe.w = now % 5, breathe * (1 - sing)
				rig.layers.Sing.t, rig.layers.Sing.w = now % 4, sing
				rig.turns.Jaw = Vector3.new(-a.jaw, 0, 0)
				rig.turns.Head = Vector3.new(0, head, 0)
				local phase
				if doing == "Run" then
					a.phase = (a.phase + (cf.Position - a.at.Position).Magnitude / STRIDE) % 1
					phase = a.phase
				end
				a.at = cf
				rig:step(dt, cf, phase)
			end
		end
	end
end)

--// THE JUMPSCARE ---------------------------------------------------
local gui = Instance.new("ScreenGui")
gui.Name = "CultistScare"
gui.IgnoreGuiInset = true
gui.ResetOnSpawn = false
gui.DisplayOrder = 61
gui.Parent = playerGui
local function cover(color)
	local f = Instance.new("Frame")
	f.Size = UDim2.fromScale(1, 1)
	f.BackgroundColor3 = color
	f.BackgroundTransparency = 1
	f.BorderSizePixel = 0
	f.Parent = gui
	return f
end
local flash = cover(Color3.fromRGB(140, 0, 0))
local black = cover(Color3.new(0, 0, 0))

local scaring = false
scareRemote.OnClientEvent:Connect(function(model)
	if scaring or typeof(model) ~= "Instance" or not model:IsDescendantOf(workspace) then
		return
	end
	local char = player.Character
	local head = char and char:FindFirstChild("Head")
	if not head then
		return
	end
	scaring = true
	local a = drawn[model] or make(model)
	local cam = workspace.CurrentCamera
	local from, oldFov = cam.CFrame, cam.FieldOfView
	cam.CameraType = Enum.CameraType.Scriptable
	local grade = Instance.new("ColorCorrectionEffect")
	grade.Saturation = -0.6
	grade.Contrast = 0.3
	grade.Parent = Lighting
	-- on this screen it stands exactly where the clip was animated to be, however you were moving
	local eye = head.Position + Vector3.new(0, 0.4, 0)
	local away = model:GetPivot().Position - eye
	away = Vector3.new(away.X, 0, away.Z)
	away = away.Magnitude > 0.1 and away.Unit or Vector3.new(0, 0, -1)
	local feet = eye + away * SCARE_AWAY - Vector3.new(0, SCARE_EYE, 0)
	a.stage = CFrame.lookAt(feet, feet - away)
	local maskAt = a.rig.c.rest.Head:PointToObjectSpace(MASK)
	-- a little cold light on it, from just over your eyes: enough to see what it is
	local lamp = Instance.new("Part")
	lamp.Anchored, lamp.CanCollide, lamp.CanQuery, lamp.CanTouch, lamp.Transparency, lamp.Size = true, false, false, false, 1, Vector3.one * 0.1
	lamp.Position = eye + Vector3.new(0, 1.1, 0) - away * 0.4
	local light = Instance.new("PointLight")
	light.Color, light.Brightness, light.Range, light.Shadows = Color3.fromRGB(205, 215, 230), 1.1, 11, false
	light.Parent = lamp
	lamp.Parent = workspace
	sound(INHALE_SOUND, 0.9, 2.2)

	local start = os.clock()
	local cues = { { S.rise - 0.2, SCREECH_SOUND, 2.5, 0.95 }, { S.lunge - 0.08, STING_SOUND, 2.5, 1 }, { S.strike, HIT_SOUND, 2, 0.9 } }
	local hit = false
	RunService:BindToRenderStep("CultistScareCam", Enum.RenderPriority.Camera.Value + 1, function()
		local t = os.clock() - start
		local face = a.rig:frame("Head") * maskAt
		local pos = eye
		local amp = SHAKE * (0.012 + (t > S.rise and 0.05 or 0) + (t > S.strike and 0.18 * math.exp(-(t - S.strike) * 7) or 0))
		local shake = CFrame.Angles(math.noise(t * 30, 1) * amp, math.noise(t * 30, 2) * amp, math.noise(t * 25, 3) * amp)
		local cf = CFrame.lookAt(pos, face) * shake
		if t < S.snap then
			cf = from:Lerp(cf, 1 - (1 - t / S.snap) ^ 3) -- (wrenched round onto it)
		end
		if hit then
			-- knocked sideways by the blow
			local k = math.clamp((t - S.strike) / 0.2, 0, 1)
			cf *= CFrame.Angles(0, 0, 0.45 * k) * CFrame.new(0.4 * k, -0.3 * k, 0.6 * k)
		end
		cam.CFrame = cf
		local close = math.clamp(t / S.lunge, 0, 1)
		cam.FieldOfView = oldFov + (FOV_CLOSE - oldFov) * close * close
		for i = #cues, 1, -1 do
			if t >= cues[i][1] then
				sound(cues[i][2], cues[i][3], cues[i][4])
				table.remove(cues, i)
			end
		end
		if not hit and t >= S.strike then
			hit = true
			flash.BackgroundTransparency = 0.15
		end
		if hit then
			flash.BackgroundTransparency = math.min(1, flash.BackgroundTransparency + 0.03)
		end
		-- the cut to black (and when it lifts, it's gone)
		black.BackgroundTransparency = t >= S.vanish and math.clamp((t - S.vanish - 0.25) / 0.35, 0, 1) or 1
	end)

	task.wait(S.length)
	RunService:UnbindFromRenderStep("CultistScareCam")
	grade:Destroy()
	lamp:Destroy()
	a.stage = nil
	flash.BackgroundTransparency = 1
	black.BackgroundTransparency = 1
	cam.FieldOfView = oldFov
	local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if hum then
		cam.CameraType = Enum.CameraType.Custom
		cam.CameraSubject = hum
	end
	scaring = false
end)
