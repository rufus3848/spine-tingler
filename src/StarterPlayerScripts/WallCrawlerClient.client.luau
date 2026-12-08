--[[
	WALL CRAWLER - what every player sees and hears (LocalScript, StarterPlayerScripts)

	The server (WallCrawlerAI) decides everything: where, when, who, hit or miss, damage.
	This only draws it, from WallCrawlerEvent:
	  Warn    - the wall starts to crack and drip dust, something scrapes inside it, and at the
	            end its claw tips scratch out through the stone
	  Burst   - the stone blows out and the arm shoots toward its target
	  Grab    - the fingers close on whoever it caught (everyone sees this)
	  Miss    - the fingers snap shut on nothing
	  Retract - it drags itself back into the wall, leaving a dark broken hole
	  Cancel  - it gave up during the warning
	WallCrawlerScare comes only to the player who was caught: their camera is held looking at the
	hole while a pale face pushes out of it and screams right in their face, then it's handed
	straight back.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")
local Lighting = game:GetService("Lighting")
local SoundService = game:GetService("SoundService")

local WallCrawlerModel = require(ReplicatedStorage:WaitForChild("WallCrawlerModel"))
local event = ReplicatedStorage:WaitForChild("WallCrawlerEvent")
local scareRemote = ReplicatedStorage:WaitForChild("WallCrawlerScare")
local player = Players.LocalPlayer

--// CONFIG ------------------------------------------------------
local SOUNDS = {
	scrape = { "rbxassetid://9113807062", 0.9, 0.55 }, -- stone grinding inside the wall { id, volume, speed }
	scratch = { "rbxassetid://9120634046", 0.7, 0.8 }, -- claws on stone
	tear = { "rbxassetid://9126171951", 0.5, 0.6 }, -- the stone splitting
	burst = { "rbxassetid://9118692384", 1.4, 0.9 }, -- the wall blowing out
	burstKnock = { "rbxassetid://9118689425", 1.1, 0.8 },
	crumble = { "rbxassetid://9113218938", 0.9, 1 },
	grab = { "rbxassetid://7385343500", 1.3, 0.8 }, -- fingers closing on someone
	miss = { "rbxassetid://9118690959", 0.9, 0.75 }, -- closing on nothing, stones falling
	retract = { "rbxassetid://9116327919", 0.9, 0.6 }, -- dragging back into the stone
	-- the caught player's jumpscare (heard only by them)
	sting = { "rbxassetid://85438846694496", 1.2, 1 },
	screech = { "rbxassetid://96043144707893", 1, 1 }, -- the face's scream ("short monster scream")
	shriek = { "rbxassetid://113309977574893", 0.7, 0.85 }, -- a deeper scream under it ("Monster Scream / Horror")
	breath = { "rbxassetid://9120494643", 0.8, 0.9 },
}
local BEHIND_VOLUME = 1.6 -- the warning is louder when it's coming from behind you
local SCARE_FOV = 58 -- the camera snaps in this tight when the face screams
local SHAKE = 0.35 -- how hard the camera shakes when grabbed (studs)
local RED_FLASH = true -- the screen flashes dark red when the face screams
local FACE_EMERGE_AT = 0.15 -- seconds after you've been dragged up to the wall before the face comes out
local FACE_DISTANCE = 3.4 -- how close to your eyes the face stops (studs: smaller = fills more of the screen)
local HAND_LIGHT = 0.7 -- a faint cold light on the hand so it shows in the dark (0 = none)
--// END CONFIG --------------------------------------------------

local attacks = {} -- [id] = the attack being drawn
local HAND = WallCrawlerModel.HAND_LEN

local function holder(pos)
	local p = Instance.new("Part")
	p.Name = "WallCrawlerSound"
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Transparency = 1
	p.Size = Vector3.new(0.2, 0.2, 0.2)
	p.Position = pos
	p.Parent = workspace
	return p
end

local function play(key, parent, volumeScale, looped)
	local info = SOUNDS[key]
	local s = Instance.new("Sound")
	s.SoundId = info[1]
	s.Volume = info[2] * (volumeScale or 1)
	s.PlaybackSpeed = info[3] * (0.94 + math.random() * 0.12)
	s.Looped = looped or false
	s.RollOffMode = Enum.RollOffMode.InverseTapered
	s.RollOffMinDistance = 8
	s.RollOffMaxDistance = 110
	s.Parent = parent
	s:Play()
	if not looped then
		Debris:AddItem(s, 8)
	end
	return s
end

local function serverNow()
	return workspace:GetServerTimeNow()
end

local function ease(x)
	x = math.clamp(x, 0, 1)
	return 1 - (1 - x) * (1 - x)
end

--// WALL DAMAGE -------------------------------------------------
local STONE_DARK = Color3.fromRGB(24, 24, 26)

local function wallFrame(pos, normal)
	-- a frame flat on the wall: looking out of it
	return CFrame.lookAt(pos + normal * 0.03, pos + normal * 2)
end

local function deco(name, size, cf, color, material)
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.Slate
	p.Parent = workspace
	return p
end

-- cracks spreading out from the spot during the warning
local function startCracks(a, warnTime)
	local f = wallFrame(a.pos, a.normal)
	a.cracks = {}
	for i = 1, 6 do
		local angle = (i / 6) * math.pi * 2 + math.random() * 0.6
		local len = 1.6 + math.random() * 2.2
		local crack = deco("WallCrawlerCrack", Vector3.new(0.14, 0.05, 0.05), f * CFrame.Angles(0, 0, angle), STONE_DARK)
		table.insert(a.cracks, crack)
		local final = f * CFrame.Angles(0, 0, angle) * CFrame.new(0, len / 2, 0)
		TweenService:Create(crack, TweenInfo.new(warnTime * (0.6 + math.random() * 0.4), Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			Size = Vector3.new(0.14, len, 0.05),
			CFrame = final,
		}):Play()
	end
	-- grit trickling down the wall
	local dustPart = deco("WallCrawlerDust", Vector3.new(0.2, 0.2, 0.2), CFrame.new(a.pos + a.normal * 0.3), STONE_DARK)
	dustPart.Transparency = 1
	local dust = Instance.new("ParticleEmitter")
	dust.Texture = "rbxasset://textures/particles/smoke_main.dds"
	dust.Color = ColorSequence.new(Color3.fromRGB(90, 88, 84))
	dust.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, 1.2) })
	dust.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 1) })
	dust.Lifetime = NumberRange.new(0.8, 1.4)
	dust.Speed = NumberRange.new(0.5, 1.5)
	dust.Acceleration = Vector3.new(0, -6, 0)
	dust.SpreadAngle = Vector2.new(40, 40)
	dust.Rate = 6
	dust.LightInfluence = 1
	dust.EmissionDirection = Enum.NormalId.Front
	dust.Parent = dustPart
	dustPart.CFrame = CFrame.lookAt(a.pos + a.normal * 0.3, a.pos + a.normal * 2)
	a.dustPart, a.dust = dustPart, dust
	TweenService:Create(dust, TweenInfo.new(warnTime), { Rate = 30 }):Play()
end

-- the stone blows out: a dark hole and chunks flying
local function blowOut(a)
	local f = wallFrame(a.pos, a.normal)
	a.hole = deco("WallCrawlerHole", Vector3.new(0.06, 2.9, 2.6), f * CFrame.Angles(0, math.rad(90), 0), Color3.new(0, 0, 0))
	a.hole.Shape = Enum.PartType.Cylinder
	a.hole.Material = Enum.Material.SmoothPlastic
	for i = 1, 5 do
		local angle = (i / 5) * math.pi * 2
		deco("WallCrawlerHoleEdge", Vector3.new(0.9, 0.5, 0.35), f * CFrame.Angles(0, 0, angle) * CFrame.new(0, 1.45, 0.1) * CFrame.Angles(math.random() * 0.4, 0, math.random() * 0.6), Color3.fromRGB(70, 70, 73), Enum.Material.Brick).Name = "WallCrawlerHoleEdge"
	end
	for _ = 1, 9 do
		local s = 0.3 + math.random() * 0.7
		local chunk = Instance.new("Part")
		chunk.Name = "WallCrawlerChunk"
		chunk.Size = Vector3.new(s * 1.6, s, s)
		chunk.Color = Color3.fromRGB(80, 80, 84)
		chunk.Material = Enum.Material.Brick
		chunk.CanQuery = false
		chunk.CanTouch = false
		chunk.CFrame = CFrame.new(a.pos + a.normal * 0.6 + Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5) * 1.6)
		chunk.Parent = workspace
		chunk.AssemblyLinearVelocity = a.normal * (10 + math.random() * 18) + Vector3.new(math.random() - 0.5, math.random() * 0.8, math.random() - 0.5) * 14
		chunk.AssemblyAngularVelocity = Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5) * 20
		Debris:AddItem(chunk, 5)
	end
	if a.dust then
		a.dust.Speed = NumberRange.new(6, 14)
		a.dust.Acceleration = Vector3.new(0, -3, 0)
		a.dust:Emit(40)
		a.dust.Rate = 0
	end
end

local function cleanUp(a, delay)
	attacks[a.id] = nil
	local function fade(p, t)
		if p and p.Parent then
			TweenService:Create(p, TweenInfo.new(t), { Transparency = 1 }):Play()
			Debris:AddItem(p, t + 0.1)
		end
	end
	for _, c in ipairs(a.cracks or {}) do
		fade(c, 3 + delay)
	end
	fade(a.hole, 4 + delay)
	for _, p in ipairs(workspace:GetChildren()) do
		if p.Name == "WallCrawlerHoleEdge" and (p.Position - a.pos).Magnitude < 3 then
			fade(p, 4 + delay)
		end
	end
	if a.dustPart then
		Debris:AddItem(a.dustPart, 3)
		if a.dust then
			a.dust.Rate = 0
		end
	end
	if a.scrape then
		TweenService:Create(a.scrape, TweenInfo.new(0.4), { Volume = 0 }):Play()
	end
	if a.sounds then
		Debris:AddItem(a.sounds, 8)
	end
	WallCrawlerModel.destroy(a.arm)
	a.arm = nil
end

--// EVENTS ------------------------------------------------------
local function validVector(v)
	return typeof(v) == "Vector3" and v == v and v.Magnitude < 1e6
end

event.OnClientEvent:Connect(function(msg)
	if typeof(msg) ~= "table" or typeof(msg.id) ~= "number" then
		return
	end
	local a = attacks[msg.id]

	if msg.kind == "Warn" and validVector(msg.pos) and validVector(msg.normal) and typeof(msg.time) == "number" then
		a = {
			id = msg.id,
			pos = msg.pos,
			normal = msg.normal,
			dir = msg.normal,
			phase = "Warn",
			warnStart = os.clock(),
			warnTime = math.clamp(msg.time, 0.1, 5),
			ext = -HAND - 1,
			grip = -0.1,
		}
		attacks[msg.id] = a
		a.sounds = holder(msg.pos + msg.normal * 0.5)
		local loud = msg.behind and BEHIND_VOLUME or 1
		a.scrape = play("scrape", a.sounds, loud, true)
		a.scrape.Volume = 0
		TweenService:Create(a.scrape, TweenInfo.new(a.warnTime * 0.7), { Volume = SOUNDS.scrape[2] * loud }):Play()
		task.delay(a.warnTime * 0.45, function()
			if attacks[msg.id] == a and a.phase == "Warn" then
				play("scratch", a.sounds, loud)
				play("tear", a.sounds, loud)
			end
		end)
		startCracks(a, a.warnTime)
		a.arm = WallCrawlerModel.build(workspace)
	elseif not a then
		return
	elseif msg.kind == "Burst" and validVector(msg.dir) and typeof(msg.length) == "number" and typeof(msg.time) == "number" then
		a.phase = "Burst"
		a.dir = msg.dir.Unit
		a.length = math.clamp(msg.length, 0, 30)
		a.burstTime = math.max(msg.time, 0.05)
		a.t0 = typeof(msg.t0) == "number" and msg.t0 or serverNow()
		a.fromExt = a.ext
		if a.scrape then
			a.scrape:Stop()
		end
		play("burst", a.sounds)
		play("burstKnock", a.sounds)
		play("crumble", a.sounds)
		blowOut(a)
		if HAND_LIGHT > 0 and a.arm then
			local l = Instance.new("PointLight")
			l.Color = Color3.fromRGB(200, 212, 230)
			l.Range = 12
			l.Brightness = HAND_LIGHT
			l.Shadows = false
			l.Parent = a.arm.palm
		end
	elseif msg.kind == "Grab" and typeof(msg.userId) == "number" then
		a.phase = "Grab"
		a.victim = Players:GetPlayerByUserId(msg.userId)
		a.grabStart = os.clock()
		local vchar = a.victim and a.victim.Character
		local vhrp = vchar and vchar:FindFirstChild("HumanoidRootPart")
		play("grab", vhrp or a.sounds)
	elseif msg.kind == "Miss" then
		a.phase = "Miss"
		a.missStart = os.clock()
		play("miss", a.sounds)
	elseif msg.kind == "Retract" then
		a.phase = "Retract"
		a.retractStart = os.clock()
		a.retractTime = math.clamp(typeof(msg.time) == "number" and msg.time or 0.5, 0.1, 3)
		a.fromExt = a.ext
		a.fromWrist = a.wrist
		play("retract", a.sounds)
	elseif msg.kind == "Cancel" then
		a.phase = "Retract"
		a.retractStart = os.clock()
		a.retractTime = 0.4
		a.fromExt = a.ext
	end
end)

-- animate every attack in view, every frame
RunService.RenderStepped:Connect(function()
	local t = os.clock()
	for _, a in pairs(attacks) do
		if a.arm then
			local wristAt = nil
			if a.phase == "Warn" then
				-- the claw tips work their way out through the stone near the end of the warning
				local k = (t - a.warnStart) / a.warnTime
				a.ext = -HAND - 1 + math.clamp((k - 0.55) / 0.45, 0, 1) * 1.6
				a.grip = 0.2 + math.sin(t * 14) * 0.25
			elseif a.phase == "Burst" then
				local k = (serverNow() - a.t0) / a.burstTime
				a.ext = a.fromExt + (a.length - HAND * 0.85 - a.fromExt) * ease(k)
				a.grip = -0.3
			elseif a.phase == "Grab" then
				local vchar = a.victim and a.victim.Character
				local vhrp = vchar and vchar:FindFirstChild("HumanoidRootPart")
				if vhrp then
					-- the hand clamps round them and holds on
					local to = vhrp.Position - a.pos
					a.dir = to.Unit
					wristAt = vhrp.Position - a.dir * 1.7
					a.wrist = wristAt
				end
				a.grip = math.min(1, (t - a.grabStart) / 0.12) * 1.05 + math.sin(t * 30) * 0.03
			elseif a.phase == "Miss" then
				a.grip = math.min(1.1, (t - a.missStart) / 0.1) + math.sin(t * 20) * 0.08
			elseif a.phase == "Retract" then
				local k = math.clamp((t - a.retractStart) / a.retractTime, 0, 1)
				local kk = k * k
				if a.fromWrist then
					-- from where it held someone, back along the line into its hole
					local backTo = a.pos + a.dir * (-HAND - 2)
					wristAt = a.fromWrist:Lerp(backTo, kk)
				else
					a.ext = a.fromExt + (-HAND - 2 - a.fromExt) * kk
				end
				a.grip = 0.9
				if k >= 1 then
					cleanUp(a, 0)
				end
			end
			if a.arm then
				WallCrawlerModel.pose(a.arm, a.pos, a.normal, a.dir, a.ext, a.grip, t, wristAt)
			end
		end
	end
end)

--// THE JUMPSCARE (only for the player who was caught) ----------
-- You're held, looking at the hole it came out of. A pale face pushes out of it on a long neck,
-- rushes right up to your face and screams, mouth opening far too wide. Then it's gone and
-- your camera and controls come straight back.
local scared = false
scareRemote.OnClientEvent:Connect(function(msg)
	if scared or typeof(msg) ~= "table" or not validVector(msg.pos) or not validVector(msg.normal) or typeof(msg.hold) ~= "number" or typeof(msg.pull) ~= "number" then
		return
	end
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local head = char and char:FindFirstChild("Head")
	if not (hum and head) then
		return
	end
	scared = true
	local hold = math.clamp(msg.hold, 0.5, 3)
	local cam = workspace.CurrentCamera
	local saved = { fov = cam.FieldOfView }
	local hole = msg.pos

	-- no moving while it has you
	local controls
	pcall(function()
		controls = require(player:WaitForChild("PlayerScripts"):WaitForChild("PlayerModule", 2)):GetControls()
		controls:Disable()
	end)

	-- screen effects
	local grade = Instance.new("ColorCorrectionEffect")
	grade.Name = "WallCrawlerGrade"
	grade.Parent = Lighting
	local blur = Instance.new("BlurEffect")
	blur.Name = "WallCrawlerBlur"
	blur.Size = 0
	blur.Parent = Lighting
	local gui = Instance.new("ScreenGui")
	gui.Name = "WallCrawlerScare"
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 50
	gui.ResetOnSpawn = false
	local flash = Instance.new("Frame")
	flash.Size = UDim2.fromScale(1, 1)
	flash.BorderSizePixel = 0
	flash.BackgroundColor3 = Color3.new(0, 0, 0)
	flash.BackgroundTransparency = 1
	flash.Parent = gui
	gui.Parent = player:WaitForChild("PlayerGui")

	local sfx = Instance.new("Folder")
	sfx.Name = "WallCrawlerScareSounds"
	sfx.Parent = SoundService
	play("grab", sfx, 0.8)
	play("breath", sfx)

	-- the face, with a cold light under it so it can be seen in the dark
	local face = WallCrawlerModel.buildFace(workspace)
	local faceLight = Instance.new("PointLight")
	faceLight.Color = Color3.fromRGB(200, 215, 235)
	faceLight.Range = 9
	faceLight.Brightness = 0
	faceLight.Shadows = false
	faceLight.Parent = face.skull

	cam.CameraType = Enum.CameraType.Scriptable
	local start = os.clock()
	local restored = false
	local screamed = false
	local conn

	-- (your own body is hidden while the camera is inside your head)
	local function hideBody(on)
		local c = player.Character
		if not c then
			return
		end
		for _, p in ipairs(c:GetDescendants()) do
			if p:IsA("BasePart") or p:IsA("Decal") then
				p.LocalTransparencyModifier = on and 1 or 0
			end
		end
	end

	local function restore()
		if restored then
			return
		end
		restored = true
		if conn then
			conn:Disconnect()
		end
		hideBody(false)
		WallCrawlerModel.destroy(face)
		local liveHum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		cam.FieldOfView = saved.fov
		if liveHum and (liveHum.Health > 0 or liveHum.Parent:GetAttribute("Downed")) then
			-- (a killing grab leaves the camera to the death screen; but if you're only down and
			-- crawling (SpinetinglerRevive), you get it back)
			cam.CameraType = Enum.CameraType.Custom
			cam.CameraSubject = liveHum
		end
		if controls then
			pcall(function()
				controls:Enable()
			end)
		end
		grade:Destroy()
		blur:Destroy()
		gui:Destroy()
		Debris:AddItem(sfx, 6)
		scared = false
	end

	local pull = math.clamp(msg.pull, 0, 1.5) -- (you're being dragged across to the wall for this long)
	local EMERGE = math.min(pull + FACE_EMERGE_AT, hold - 0.6) -- then the face comes
	local RUSH = 0.22 -- seconds for the face to rush out at you
	local rollSnap, roll = 0, 0
	conn = RunService.RenderStepped:Connect(function()
		local k = os.clock() - start
		if k >= hold or not head.Parent then
			restore()
			return
		end
		hideBody(true)
		-- your eyes, locked on the arm dragging you in, then on the hole as the face comes
		local eye = head.Position + Vector3.new(0, 0.25, 0)
		local focus = hole
		local a = attacks[msg.id]
		local hand = a and a.arm and a.arm.palm.Position
		if hand then
			focus = hole:Lerp(hand, 0.4 * (1 - math.clamp((k - EMERGE) / RUSH, 0, 1)))
		end
		local toHole = focus - eye
		local look = toHole.Magnitude > 0.1 and toHole.Unit or -msg.normal
		local amp = SHAKE * (k < EMERGE and 0.5 or 1.4) * math.max(0.25, 1 - k / hold)
		local shake = Vector3.new(math.noise(k * 25, 1), math.noise(k * 25, 2), math.noise(k * 25, 3)) * amp
		cam.CFrame = CFrame.lookAt(eye + shake * 0.3, eye + look * 10 + shake) * CFrame.Angles(0, 0, math.noise(k * 18, 4) * 0.1)

		-- the face: out of the hole, right up to you, screaming
		local inside = hole - msg.normal * 2
		local close = eye + look * FACE_DISTANCE + Vector3.new(0, 0.9, 0) -- (a little high, so its mouth is in the middle of your view)
		local f = math.clamp((k - EMERGE) / RUSH, 0, 1)
		f = 1 - (1 - f) ^ 3
		local lunge = k > EMERGE + RUSH and math.sin((k - EMERGE - RUSH) * 9) * 0.15 or 0
		local pos = inside:Lerp(close - look * lunge, f)
		-- it jerks its head in sudden twitches, never smoothly
		if os.clock() >= rollSnap then
			rollSnap = os.clock() + 0.06 + math.random() * 0.1
			roll = (math.random() - 0.5) * 0.5
		end
		local headCF = CFrame.lookAt(pos, eye) * CFrame.Angles(0, 0, roll) * CFrame.new(math.noise(k * 30, 7) * 0.05, math.noise(k * 30, 8) * 0.05, 0)
		local open = math.clamp((k - EMERGE - RUSH * 0.5) / 0.35, 0, 1) * 1.15 + math.max(0, math.sin(k * 40)) * 0.08 * f
		WallCrawlerModel.poseFace(face, headCF, open, k, hole)
		faceLight.Brightness = f * 0.9

		if k >= EMERGE and not screamed then
			screamed = true
			play("sting", sfx)
			play("screech", sfx)
			play("shriek", sfx)
			grade.TintColor = Color3.fromRGB(255, 175, 170)
			grade.Contrast = 0.4
			grade.Saturation = -0.4
			if RED_FLASH then
				flash.BackgroundColor3 = Color3.fromRGB(90, 0, 0)
				flash.BackgroundTransparency = 0.75
				TweenService:Create(flash, TweenInfo.new(hold - EMERGE), { BackgroundTransparency = 1 }):Play()
			end
			blur.Size = 2
			TweenService:Create(blur, TweenInfo.new(0.8), { Size = 1 }):Play()
		end
		-- the view snaps in tight when it screams
		local punch = math.clamp((k - EMERGE) / 0.08, 0, 1)
		cam.FieldOfView = saved.fov + (SCARE_FOV - saved.fov) * punch
	end)
	-- (always handed back, whatever happens)
	task.delay(hold + 1, restore)
end)
