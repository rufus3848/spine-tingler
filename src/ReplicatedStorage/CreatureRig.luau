--[[
	CreatureRig: puts a Blender creature (the Watcher, the Demon) on this screen and plays its Blender clips.
	------------------------------------------------------------
	ModuleScript in ReplicatedStorage, used by WatcherClient and DemonClient. Client only.

	ReplicatedStorage.CreatureRigs.<Name> is a Model standing on the origin facing -Z: one skinned MeshPart with its
	Bones (assets/WatcherDemon). ReplicatedStorage.<Name>ClipData holds the clips, sampled from Blender: for every frame,
	each bone's turn relative to its parent. This poses the Bones from them every frame (no animation assets, nothing
	over the network) and puts the burning white eyes in the head.

	local rig = CreatureRig.new("Demon", workspace)
	rig:play("Scream", { fade = 0.15, at = 0.8 })   -- once, or round and round if the clip loops
	rig:step(dt, cframe, phase?)                     -- every frame; `phase` (0-1) drives the clip by distance instead of time
	rig:point("Head") > Vector3                      rig:destroy()
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local EncodingService = game:GetService("EncodingService")

local CreatureRig = {}
CreatureRig.__index = CreatureRig

--// CONFIG ------------------------------------------------------
-- the eyes: where they are at rest (studs, model space: -Z forward, its own left is -X) and how big
local EYES = {
	Watcher = { at = Vector3.new(0.205, 6.16, -0.755), size = 0.13 },
	Demon = { at = Vector3.new(0.165, 6.17, -0.965), size = 0.075 },
}
--// END CONFIG --------------------------------------------------

-- everything about a creature that never changes: worked out once
local cache = {}
local function load(name)
	if cache[name] then
		return cache[name]
	end
	local data = require(ReplicatedStorage:WaitForChild(name .. "ClipData"))
	local template = ReplicatedStorage:WaitForChild("CreatureRigs"):WaitForChild(name)
	local mesh = template:FindFirstChildWhichIsA("MeshPart", true)
	local rest = {} -- [bone name] = its rest frame in model space
	local function walk(parent, cf)
		for _, b in ipairs(parent:GetChildren()) do
			if b:IsA("Bone") then
				rest[b.Name] = cf * b.CFrame
				walk(b, rest[b.Name])
			end
		end
	end
	walk(mesh, template:GetPivot():ToObjectSpace(mesh.CFrame))
	local c = { template = template, rest = rest, names = data.BONES, fps = data.FPS, clips = {}, data = data }
	for _, n in ipairs(data.BONES) do
		assert(rest[n], ("CreatureRig: %s has no bone %s"):format(name, n))
	end
	cache[name] = c
	return c
end

-- a clip's frames as bone Transforms (decoded the first time it's played)
local function clip(c, name)
	local k = c.clips[name]
	if k then
		return k
	end
	local src = c.data.CLIPS[name]
	assert(src, "CreatureRig: no clip " .. tostring(name))
	local raw = EncodingService:Base64Decode(buffer.fromstring(src.data))
	local n = #c.names
	local frames = table.create(src.frames)
	local turn = table.create(n)
	for i, b in ipairs(c.names) do
		turn[i] = c.rest[b].Rotation
	end
	for f = 0, src.frames - 1 do
		local at, pose = f * (n + 1) * 6, table.create(n)
		local function vec(i)
			return Vector3.new(buffer.readi16(raw, at + i * 6), buffer.readi16(raw, at + i * 6 + 2), buffer.readi16(raw, at + i * 6 + 4))
		end
		for i = 1, n do
			local w = vec(i) / 10000
			local a = w.Magnitude
			local R = turn[i]
			pose[i] = a > 1e-5 and R:Inverse() * CFrame.fromAxisAngle(w / a, a) * R or CFrame.identity
		end
		pose[1] = CFrame.new(turn[1]:VectorToObjectSpace(vec(0) / 2000)) * pose[1]
		frames[f + 1] = pose
	end
	k = { frames = frames, n = src.frames, loop = src.loop, length = src.frames / c.fps }
	c.clips[name] = k
	return k
end

-- decode a creature's clips ahead of time, a little each frame, so the first scare doesn't stutter
function CreatureRig.preload(name)
	local c = load(name)
	for k in pairs(c.data.CLIPS) do
		clip(c, k)
		task.wait()
	end
end

function CreatureRig.length(name, clipName)
	return clip(load(name), clipName).length
end

function CreatureRig.new(name, parent)
	local c = load(name)
	local model = c.template:Clone()
	local mesh = model:FindFirstChildWhichIsA("MeshPart", true)
	local self = setmetatable({ model = model, mesh = mesh, c = c, bones = {}, pose = {}, t = 0, blend = 1, eyes = {} }, CreatureRig)
	self.offset = model:GetPivot():ToObjectSpace(mesh.CFrame)
	for i, n in ipairs(c.names) do
		self.bones[i] = mesh:FindFirstChild(n, true)
		self.pose[i] = CFrame.identity
	end
	for _, p in ipairs(model:GetDescendants()) do
		if p:IsA("BasePart") then
			p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch = true, false, false, false
		end
	end
	local e = EYES[name]
	local head = c.rest.Head
	for _, side in ipairs({ -1, 1 }) do
		local eye = Instance.new("Part")
		eye.Name = "Eye"
		eye.Shape = Enum.PartType.Ball
		eye.Size = Vector3.one * e.size
		eye.Material = Enum.Material.Neon
		eye.Color = Color3.new(1, 1, 1)
		eye.Anchored, eye.CanCollide, eye.CanQuery, eye.CanTouch, eye.CastShadow = true, false, false, false, false
		eye.Parent = model
		table.insert(self.eyes, { part = eye, at = head:PointToObjectSpace(Vector3.new(e.at.X * side, e.at.Y, e.at.Z)) })
	end
	model.Parent = parent
	return self
end

function CreatureRig:play(name, o)
	o = o or {}
	if self.name == name and self.clip and self.clip.loop and not o.restart then
		return
	end
	self.name, self.clip = name, clip(self.c, name)
	self.t, self.fade, self.blend = o.at or 0, o.fade or 0, (o.fade or 0) > 0 and 0 or 1
	self.from = self.blend < 1 and table.clone(self.pose) or nil
end

function CreatureRig:done()
	return self.clip == nil or (not self.clip.loop and self.t >= self.clip.length)
end

function CreatureRig:step(dt, cf, phase)
	local k = self.clip
	if k then
		self.t += dt
		local f = phase and phase * k.n or self.t * self.c.fps
		f = k.loop and f % k.n or math.clamp(f, 0, k.n - 1)
		local i = math.floor(f)
		local a, b, u = k.frames[i + 1], k.frames[k.loop and (i + 1) % k.n + 1 or math.min(i + 2, k.n)], f - i
		if self.blend < 1 then
			self.blend = math.min(1, self.blend + dt / self.fade)
		end
		local w = self.blend * self.blend * (3 - 2 * self.blend)
		for j, bone in ipairs(self.bones) do
			local p = a[j]:Lerp(b[j], u)
			if w < 1 then
				p = self.from[j]:Lerp(p, w)
			end
			self.pose[j] = p
			bone.Transform = p
		end
	end
	if cf then
		self.cf = cf
		self.mesh.CFrame = cf * self.offset
	end
	-- the eyes ride on the head (worked out here: a Bone's world position is a frame behind)
	local h = self:frame("Head")
	for _, e in ipairs(self.eyes) do
		e.part.CFrame = CFrame.new(h * e.at)
	end
end

-- where a bone is right now, in the world
function CreatureRig:frame(name)
	local chain, b = {}, self.mesh:FindFirstChild(name, true)
	while b and b:IsA("Bone") do
		table.insert(chain, 1, b)
		b = b.Parent
	end
	local cf = self.mesh.CFrame
	for _, x in ipairs(chain) do
		cf = cf * x.CFrame * x.Transform
	end
	return cf
end

function CreatureRig:point(name)
	return self:frame(name).Position
end

-- 0 = solid, 1 = not there
function CreatureRig:fadeTo(x)
	if self.shown ~= x then
		self.shown = x
		self.mesh.Transparency = x
		for _, e in ipairs(self.eyes) do
			e.part.Transparency = x > 0.97 and 1 or 0
		end
	end
end

function CreatureRig:destroy()
	self.model:Destroy()
	self.clip = nil
end

return CreatureRig
