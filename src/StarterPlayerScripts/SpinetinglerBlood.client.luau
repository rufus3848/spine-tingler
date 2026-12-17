--[[
	SPINETINGLER - Blood (drawn on every screen)
	------------------------------------------------------------
	SETUP: LocalScript in StarterPlayer > StarterPlayerScripts (the game).
	Works with ServerScriptService > SpinetinglerRevive, which decides WHEN there is blood and
	sends each case once to every screen through ReplicatedStorage.BloodFx:
	  ("hurt", character, seed, damage)   a hit: a small burst, bigger for big hits
	  ("down", character, seed)           went down: burst and spray, a pool that grows under the
	                                      body and stays while they're down, splashes nearby
	  ("death", character, seed)          died for good: a bigger, varied burst and gush, more
	                                      splashes, a pool that stays, a short shake for anyone near
	The seed makes every screen draw the same splash. While someone is down and crawls, this
	script also leaves a faint smear behind them (from their Downed attribute; no event needed).

	Looks: stylised dark crimson, flat textured stains and particles (textures made by
	assets/BloodFx/make_textures.py). Nothing here can be bumped into, stood on, hit or touched:
	every part is anchored, CanCollide / CanQuery / CanTouch off, and lives only on this screen
	in workspace.BloodFx. The stains are capped (MAX_STAINS: the oldest go first).
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")
local SoundService = game:GetService("SoundService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

--// CONFIG ------------------------------------------------------
local TEX = {
	drop = "rbxassetid://93116213961865", -- a round wet drop (particles)
	streak = "rbxassetid://128606672180063", -- a long flung drop (spray particles)
	mist = "rbxassetid://129502458787536", -- a soft puff
	pool = "rbxassetid://100812131502818", -- the pool under a body
	splat = { "rbxassetid://119739616695875", "rbxassetid://99611244863367" }, -- splashes on floor/walls
	smear = "rbxassetid://122706471588360", -- the crawl trail
}
-- the colours blood is picked between (dark red to crimson)
local DARK = Color3.fromRGB(70, 3, 7)
local CRIMSON = Color3.fromRGB(140, 10, 18)
local POOL_COLOUR = Color3.fromRGB(78, 4, 8)

local SOUNDS = { -- (Pro Sound Effects, free in the Creator Store)
	splat = { "rbxassetid://9120572784", "rbxassetid://9120572959" },
	wet = { "rbxassetid://9117283124", "rbxassetid://9117284238" },
	thud = { "rbxassetid://9113480917", "rbxassetid://9113480915" },
	gush = { "rbxassetid://9120591248", "rbxassetid://9120591140" },
}

local MAX_STAINS = 140 -- most stains (pools, splashes, smears) on this screen at once
local MAX_BURSTS = 12 -- most particle bursts alive at once (more are skipped)
local DRAW_RANGE = 220 -- studs: blood further from your camera than this isn't drawn

local HURT_SPOT_DAMAGE = 15 -- a hit at least this big also drips a spot on the floor
local DOWN_POOL = { 5, 7 } -- studs across, the pool under a downed body (grows over POOL_GROW_DOWN s)
local POOL_GROW_DOWN = 4
local DEATH_POOL = { 8, 11.5 } -- studs across, the pool a dead body leaves (grows over POOL_GROW_DEATH s)
local POOL_GROW_DEATH = 6
local DEATH_POOL_LIFE = 300 -- seconds a death pool stays
local SPLASH_LIFE = 90 -- seconds a splash on the floor / walls stays
local TRAIL_STEP = 1.5 -- studs crawled between two smears
local TRAIL_LIFE = 25 -- seconds a smear stays
local SHAKE_RANGE = 40 -- studs: a death this close shakes your view a little
local SHAKE_STRENGTH = 0.012 -- radians at point blank
local SHAKE_TIME = 0.45 -- seconds
--// END CONFIG --------------------------------------------------

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

local folder = workspace:FindFirstChild("BloodFx")
if not folder then
	folder = Instance.new("Folder")
	folder.Name = "BloodFx"
	folder.Parent = workspace
end

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.RespectCanCollide = true -- (prompt hitboxes, zone overlays, gear: nothing you can't stand on)
local function refreshFilter()
	local list = { folder }
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr.Character then
			table.insert(list, plr.Character)
		end
	end
	rayParams.FilterDescendantsInstances = list
end

local function lerpColour(r)
	return DARK:Lerp(CRIMSON, r:NextNumber())
end

local function near(pos)
	return (camera.CFrame.Position - pos).Magnitude < DRAW_RANGE
end

-- a bare, untouchable anchored part (only ever on this screen)
local function ghost(size, cf)
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Massless = true
	p.Transparency = 1
	p.Size = size
	p.CFrame = cf
	return p
end

--// SOUNDS -------------------------------------------------------
local function sound(kind, pos, r, volume, speed)
	local pool = SOUNDS[kind]
	local s = Instance.new("Sound")
	s.SoundId = pool[r:NextInteger(1, #pool)]
	s.Volume = volume
	s.PlaybackSpeed = speed * r:NextNumber(0.92, 1.08)
	s.RollOffMode = Enum.RollOffMode.InverseTapered
	s.RollOffMinDistance = 6
	s.RollOffMaxDistance = 90
	s.SoundGroup = SoundService:FindFirstChild("SpinetinglerSFXRoom", true) -- (the catacomb echo, if it's there; SpinetinglerVolume moves it inside its master group)
	local holder = ghost(Vector3.one * 0.2, CFrame.new(pos))
	s.Parent = holder
	holder.Parent = folder
	s:Play()
	Debris:AddItem(holder, 6)
end

--// STAINS (pools, splashes, smears) ----------------------------------
local stains = {} -- oldest first: { part, keep }
local lift = 0

local function trim()
	local i = 1
	while #stains > MAX_STAINS and i <= #stains do
		local st = stains[i]
		if st.keep and st.keep() then
			i += 1 -- (a pool under someone still down stays)
		else
			table.remove(stains, i)
			if st.part.Parent then
				st.part:Destroy()
			end
		end
	end
end

-- lays a flat textured stain on a surface (pos, normal); `xDir` points the texture's long side
local function stain(pos, normal, sizeX, sizeZ, texture, colour, transparency, life, spin, xDir)
	-- (every stain sits a hair higher than the last, so overlapping ones don't flicker)
	lift = (lift + 1) % 12
	local up = normal.Unit
	local x = xDir and (xDir - up * xDir:Dot(up)) or nil
	if not x or x.Magnitude < 0.05 then
		x = math.abs(up.Y) > 0.9 and Vector3.xAxis or up:Cross(Vector3.yAxis)
		x = x - up * x:Dot(up)
	end
	x = x.Unit
	local cf = CFrame.fromMatrix(pos + up * (0.025 + lift * 0.004), x, up) * CFrame.Angles(0, spin or 0, 0)
	local part = ghost(Vector3.new(sizeX, 0.02, sizeZ), cf)
	part.Name = "Stain"
	local d = Instance.new("Decal")
	d.Face = Enum.NormalId.Top
	d.Texture = texture
	d.Color3 = colour
	d.Transparency = transparency
	d.Parent = part
	part.Parent = folder
	local entry = { part = part, decal = d }
	table.insert(stains, entry)
	trim()
	if life then
		-- fades out over its last few seconds, then goes
		task.delay(math.max(0, life - 4), function()
			if d.Parent then
				TweenService:Create(d, TweenInfo.new(4), { Transparency = 1 }):Play()
			end
		end)
		Debris:AddItem(part, life)
	end
	return entry
end

local function floorUnder(pos, depth)
	refreshFilter()
	return workspace:Raycast(pos, Vector3.new(0, -(depth or 10), 0), rayParams)
end

-- a pool under `pos` that grows from small to `size` over `grow` seconds
local function pool(pos, r, size, grow, life, colour)
	local hit = floorUnder(pos + Vector3.new(0, 1, 0), 12)
	if not hit then
		return nil
	end
	local entry = stain(hit.Position, hit.Normal, size * 0.2, size * 0.2, TEX.pool, colour, 0.35, life, r:NextNumber(0, math.pi * 2))
	local aspect = r:NextNumber(0.8, 1.15)
	TweenService:Create(entry.part, TweenInfo.new(grow, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(size * aspect, 0.02, size / aspect),
	}):Play()
	TweenService:Create(entry.decal, TweenInfo.new(grow * 0.6), { Transparency = 0.05 }):Play()
	return entry
end

-- flings `n` drops out from `origin` (mostly along `dir`, some down) and leaves a splash where each
-- lands on a floor or wall within `reach` studs, timed as if it flew there
local function splashes(origin, dir, n, reach, sizeMin, sizeMax, r)
	refreshFilter()
	for _ = 1, n do
		local d = (dir + Vector3.new(r:NextNumber(-1, 1), r:NextNumber(-1.2, 0.4), r:NextNumber(-1, 1)) * 0.9).Unit
		local fly = d * r:NextNumber(reach * 0.4, reach)
		local hit = workspace:Raycast(origin, fly, rayParams)
		if not hit then
			-- (it hit nothing on the way: it falls to the floor where it ended up)
			hit = workspace:Raycast(origin + fly, Vector3.new(0, -14, 0), rayParams)
		end
		if hit then
			local size = r:NextNumber(sizeMin, sizeMax)
			local tex = TEX.splat[r:NextInteger(1, #TEX.splat)]
			local colour = lerpColour(r)
			local spin = r:NextNumber(0, math.pi * 2)
			local delay = (hit.Position - origin).Magnitude / 28
			local tr = r:NextNumber(0.05, 0.25)
			task.delay(delay, function()
				stain(hit.Position, hit.Normal, size, size, tex, colour, tr, SPLASH_LIFE, spin)
			end)
		end
	end
end

--// PARTICLES ----------------------------------------------------
local bursts = 0

local function emitter(parent, props)
	local e = Instance.new("ParticleEmitter")
	e.Enabled = false
	e.LightInfluence = 0.6 -- (still visible in the dark tunnels, but darker away from the lamps)
	e.LightEmission = 0
	e.Brightness = 1.3
	e.Rate = 0
	for k, v in pairs(props) do
		e[k] = v
	end
	e.Parent = parent
	return e
end

local function seq(...)
	return NumberSequence.new(...)
end

-- one burst of blood at `pos` towards `dir`; `scale` 0.3 (a scratch) .. 2.5 (a death)
local function burst(pos, dir, scale, r, pulses)
	if bursts >= MAX_BURSTS or not near(pos) then
		return
	end
	bursts += 1
	local up = dir.Unit
	local x = math.abs(up.Y) > 0.9 and Vector3.xAxis or up:Cross(Vector3.yAxis).Unit
	local holder = ghost(Vector3.one * 0.2, CFrame.fromMatrix(pos, x, up))
	holder.Name = "Burst"
	local att = Instance.new("Attachment")
	att.Parent = holder
	local c1, c2 = lerpColour(r), lerpColour(r)
	local colour = ColorSequence.new(c1, c2)

	local drops = emitter(att, {
		Texture = TEX.drop,
		Color = colour,
		Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.16 * scale ^ 0.5, 0.06),
			NumberSequenceKeypoint.new(1, 0.06 * scale ^ 0.5),
		}),
		Transparency = seq({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.8, 0.1), NumberSequenceKeypoint.new(1, 1) }),
		Lifetime = NumberRange.new(0.45, 0.9),
		Speed = NumberRange.new(8 * scale ^ 0.4, 20 * scale ^ 0.4),
		SpreadAngle = Vector2.new(40, 40),
		Acceleration = Vector3.new(0, -60, 0),
		Drag = 1.2,
		Rotation = NumberRange.new(0, 360),
	})
	local streaks = emitter(att, {
		Texture = TEX.streak,
		Color = colour,
		Orientation = Enum.ParticleOrientation.VelocityParallel,
		Squash = seq(0.9),
		Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.22 * scale ^ 0.5, 0.08),
			NumberSequenceKeypoint.new(1, 0.08 * scale ^ 0.5),
		}),
		Transparency = seq({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.7, 0.2), NumberSequenceKeypoint.new(1, 1) }),
		Lifetime = NumberRange.new(0.3, 0.6),
		Speed = NumberRange.new(14 * scale ^ 0.4, 28 * scale ^ 0.4),
		SpreadAngle = Vector2.new(22, 22),
		Acceleration = Vector3.new(0, -70, 0),
		Drag = 0.8,
	})
	local mist = emitter(att, {
		Texture = TEX.mist,
		Color = ColorSequence.new(c1:Lerp(Color3.new(), 0.2)),
		Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.5 * scale ^ 0.5, 0.2),
			NumberSequenceKeypoint.new(1, 1.8 * scale ^ 0.5, 0.4),
		}),
		Transparency = seq({ NumberSequenceKeypoint.new(0, 0.55), NumberSequenceKeypoint.new(1, 1) }),
		Lifetime = NumberRange.new(0.5, 1.1),
		Speed = NumberRange.new(1.5, 5 * scale ^ 0.4),
		SpreadAngle = Vector2.new(70, 70),
		Acceleration = Vector3.new(0, -4, 0),
		Drag = 4,
		Rotation = NumberRange.new(0, 360),
		RotSpeed = NumberRange.new(-60, 60),
	})
	holder.Parent = folder

	-- the first gush, then weaker pulses that swing a little each time (a heartbeat pushing it out)
	pulses = pulses or 1
	for i = 1, pulses do
		local k = 1 / i ^ 0.6
		task.delay((i - 1) * r:NextNumber(0.12, 0.2), function()
			if not holder.Parent then
				return
			end
			if i > 1 then
				local wob = CFrame.Angles(r:NextNumber(-0.35, 0.35), 0, r:NextNumber(-0.35, 0.35))
				holder.CFrame = holder.CFrame * wob
			end
			drops:Emit(math.floor(14 * scale * k + 0.5))
			streaks:Emit(math.floor(9 * scale * k + 0.5))
			mist:Emit(math.max(1, math.floor(3 * scale * k + 0.5)))
		end)
	end
	task.delay(1.6 + pulses * 0.2, function()
		bursts -= 1
	end)
	Debris:AddItem(holder, 1.6 + pulses * 0.2)
end

--// SHAKE (a death close by) ----------------------------------------
local shakeUntil, shakePower, shakeDelta, shakeApplied = 0, 0, CFrame.new(), false
pcall(function()
	RunService:UnbindFromRenderStep("BloodShakePre")
	RunService:UnbindFromRenderStep("BloodShake")
end)
RunService:BindToRenderStep("BloodShakePre", Enum.RenderPriority.Camera.Value - 3, function()
	if shakeApplied then
		shakeApplied = false
		camera.CFrame = camera.CFrame * shakeDelta:Inverse()
	end
end)
RunService:BindToRenderStep("BloodShake", Enum.RenderPriority.Camera.Value + 4, function()
	local left = shakeUntil - os.clock()
	if left <= 0 or camera.CameraType ~= Enum.CameraType.Custom then
		return
	end
	local s = shakePower * (left / SHAKE_TIME)
	shakeDelta = CFrame.Angles(math.noise(os.clock() * 30, 1) * s, math.noise(os.clock() * 30, 2) * s, 0)
	camera.CFrame = camera.CFrame * shakeDelta
	shakeApplied = true
end)

--// THE CASES ----------------------------------------------------
local function bodyOf(char)
	if typeof(char) ~= "Instance" or not char:IsA("Model") or not char.Parent then
		return nil
	end
	local hrp = char:FindFirstChild("HumanoidRootPart")
	local torso = char:FindFirstChild("UpperTorso") or char:FindFirstChild("Torso") or hrp
	return hrp, torso
end

local function randomDir(r, upMin, upMax)
	local a = r:NextNumber(0, math.pi * 2)
	return Vector3.new(math.cos(a), r:NextNumber(upMin, upMax), math.sin(a)).Unit
end

local downPools = {} -- [character] = pool entry (while they're down)

local function hurt(char, r, damage)
	local hrp, torso = bodyOf(char)
	if not hrp then
		return
	end
	local scale = math.clamp(damage / 25, 0.3, 1.6) -- (25 damage = a normal burst; big hits up to 1.6)
	local pos = torso.Position + Vector3.new(r:NextNumber(-0.4, 0.4), r:NextNumber(-0.3, 0.5), r:NextNumber(-0.4, 0.4))
	burst(pos, randomDir(r, 0.1, 0.6), scale, r, scale > 1 and 2 or 1)
	sound("wet", pos, r, 0.25 + 0.35 * math.min(1, scale), 1.1)
	if damage >= HURT_SPOT_DAMAGE and near(pos) then
		splashes(pos, Vector3.new(0, -1, 0), math.clamp(math.floor(damage / 15), 1, 4), 7, 0.6, 1.4, r)
	end
end

local function down(char, r)
	local hrp, torso = bodyOf(char)
	if not hrp then
		return
	end
	local pos = torso.Position
	local dir = randomDir(r, 0.2, 0.7)
	burst(pos, dir, 1.4, r, 3)
	sound("splat", pos, r, 0.7, 1)
	sound("thud", pos, r, 0.6, 0.95)
	if not near(pos) then
		return
	end
	splashes(pos, dir, r:NextInteger(5, 7), 9, 0.8, 2, r)
	local old = downPools[char]
	if old and old.part.Parent then
		old.part:Destroy()
	end
	local entry = pool(pos, r, r:NextNumber(DOWN_POOL[1], DOWN_POOL[2]), POOL_GROW_DOWN, nil, POOL_COLOUR)
	if entry then
		entry.keep = function()
			return char.Parent ~= nil and char:GetAttribute("Downed") == true
		end
		downPools[char] = entry
	end
end

local function death(char, r)
	local hrp, torso = bodyOf(char)
	if not hrp then
		return
	end
	local pos = torso.Position
	-- every death is different: which way it goes, how much, how many gushes
	local dir = randomDir(r, -0.1, 0.9)
	local scale = r:NextNumber(2, 2.8)
	burst(pos, dir, scale, r, r:NextInteger(4, 6))
	burst(pos + Vector3.new(0, 0.4, 0), randomDir(r, 0.3, 1), scale * 0.6, r, 2)
	sound("gush", pos, r, 0.9, 0.85)
	sound("splat", pos, r, 1, 0.8)
	task.delay(0.25, sound, "thud", pos, r, 0.9, 0.85)
	-- a short jolt for anyone close (not the one dying: their death screen has the camera)
	local dist = (camera.CFrame.Position - pos).Magnitude
	if char ~= player.Character and dist < SHAKE_RANGE then
		local k = 1 - dist / SHAKE_RANGE
		shakePower = math.max(shakeUntil > os.clock() and shakePower or 0, SHAKE_STRENGTH * k * k)
		shakeUntil = os.clock() + SHAKE_TIME
	end
	if not near(pos) then
		return
	end
	splashes(pos, dir, r:NextInteger(10, 15), 12, 1, 3, r)
	-- the pool it leaves (the one from going down stays too, a little longer now)
	local old = downPools[char]
	downPools[char] = nil
	if old and old.part.Parent then
		old.keep = nil
		task.delay(DEATH_POOL_LIFE - 4, function()
			if old.decal.Parent then
				TweenService:Create(old.decal, TweenInfo.new(4), { Transparency = 1 }):Play()
			end
		end)
		Debris:AddItem(old.part, DEATH_POOL_LIFE)
	end
	pool(pos, r, r:NextNumber(DEATH_POOL[1], DEATH_POOL[2]), POOL_GROW_DEATH, DEATH_POOL_LIFE, POOL_COLOUR:Lerp(DARK, 0.4))
end

local remote = ReplicatedStorage:WaitForChild("BloodFx", 30)
if remote then
	remote.OnClientEvent:Connect(function(kind, char, seed, amount)
		if typeof(seed) ~= "number" then
			return
		end
		local r = Random.new(seed)
		if kind == "hurt" then
			hurt(char, r, math.clamp(tonumber(amount) or 10, 1, 200))
		elseif kind == "down" then
			down(char, r)
		elseif kind == "death" then
			death(char, r)
		end
	end)
end

--// WHILE DOWN: the pool stays, a faint smear follows the crawl --------------
local trail = setmetatable({}, { __mode = "k" }) -- [character] = last smear position
local trailRandom = Random.new()
local acc = 0
RunService.Heartbeat:Connect(function(dt)
	acc += dt
	if acc < 0.1 then
		return
	end
	acc = 0
	-- pools of people who got back up (or left) fade away; a dead body's pool is handled by death()
	for char, entry in pairs(downPools) do
		if not char.Parent or not char:GetAttribute("Downed") then
			downPools[char] = nil
			if not char:GetAttribute("AllowDeath") and entry.part.Parent then
				entry.keep = nil
				TweenService:Create(entry.decal, TweenInfo.new(20), { Transparency = 1 }):Play()
				Debris:AddItem(entry.part, 20)
			end
		end
	end
	for _, plr in ipairs(Players:GetPlayers()) do
		local char = plr.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		if hrp and char:GetAttribute("Downed") and not char:GetAttribute("AllowDeath") and near(hrp.Position) then
			local pos = hrp.Position
			local last = trail[char]
			if not last then
				trail[char] = pos
			else
				local flat = Vector3.new(pos.X - last.X, 0, pos.Z - last.Z)
				if flat.Magnitude > 6 then
					trail[char] = pos -- (moved by something else, not crawling)
				elseif flat.Magnitude >= TRAIL_STEP then
					trail[char] = pos
					local hit = floorUnder(pos + Vector3.new(0, 1, 0), 8)
					if hit then
						local w = trailRandom:NextNumber(1.8, 2.6)
						stain(hit.Position - flat * 0.5, hit.Normal, w, w * trailRandom:NextNumber(0.4, 0.55), TEX.smear,
							lerpColour(trailRandom), trailRandom:NextNumber(0.45, 0.6), TRAIL_LIFE, 0, flat)
					end
				end
			end
		elseif char then
			trail[char] = nil
		end
	end
end)
