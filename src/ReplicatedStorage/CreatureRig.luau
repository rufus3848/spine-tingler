--[[
	CreatureRig: puts a Blender creature (the Watcher, the Demon) on this screen and plays its Blender clips.
	------------------------------------------------------------
	ModuleScript in ReplicatedStorage, used by WatcherClient and DemonClient. Client only.

	ReplicatedStorage.CreatureRigs.<Name> is a Model standing on the origin facing -Z: one skinned MeshPart with its
	Bones (assets/WatcherDemon), or several that share a skeleton (the Singing Cultist, assets/SingingCultist). A MeshPart
	without Bones rides on the bone named in its `Rides` attribute. ReplicatedStorage.<Name>ClipData holds the clips, sampled from Blender: for every frame,
	each bone's turn relative to its parent. This poses the Bones from them every frame (no animation assets, nothing
	over the network) and puts the burning white eyes in the head.

	local rig = CreatureRig.new("Demon", workspace)
	rig:play("Scream", { fade = 0.15, at = 0.8 })   -- once, or round and round if the clip loops
	rig:step(dt, cframe, phase?)                     -- every frame; `phase` (0-1) drives the clip by distance instead of time
	rig.layers.Breathe = { t = seconds, w = 0-1 }    -- a looping clip laid over whatever is playing (as its change from its first frame)
	rig.turns.Jaw = Vector3                          -- one bone turned a bit further, by hand (a rotation vector, model axes)
	rig.gaze = Vector3                               -- its head follows this place (rig.neck = how far it can turn, radians), eased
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
	Observer = { at = Vector3.new(0.204, 4.05, -0.77), size = 0.075 }, -- (on a rig RigScale big)
	-- (the Singing Cultist's eyes are wet black glass in its mesh: nothing glows)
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
	local rest = {} -- [bone name] = its rest frame in model space
	local function walk(parent, cf)
		for _, b in ipairs(parent:GetChildren()) do
			if b:IsA("Bone") then
				rest[b.Name] = cf * b.CFrame
				walk(b, rest[b.Name])
			end
		end
	end
	for _, p in ipairs(template:GetDescendants()) do
		if p:IsA("MeshPart") then
			walk(p, template:GetPivot():ToObjectSpace(p.CFrame))
		end
	end
	local c = { template = template, scale = template:GetAttribute("RigScale") or 1, rest = rest, names = data.BONES, fps = data.FPS, clips = {}, data = data }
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
		pose[1] = CFrame.new(turn[1]:VectorToObjectSpace(vec(0) / 2000 * c.scale)) * pose[1]
		frames[f + 1] = pose
	end
	local fps = src.fps or c.fps
	k = { frames = frames, n = src.frames, loop = src.loop, fps = fps, length = src.frames / fps }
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
	local self = setmetatable({ model = model, mesh = mesh, c = c, bones = {}, pose = {}, t = 0, blend = 1, eyes = {}, meshes = {}, riders = {}, layers = {}, turns = {} }, CreatureRig)
	local index = {}
	for i, n in ipairs(c.names) do
		self.bones[i] = {} -- (the same bone, in every mesh that has it)
		self.pose[i] = CFrame.identity
		index[n] = i
	end
	self.index = index
	for _, p in ipairs(model:GetDescendants()) do
		if p:IsA("BasePart") then
			p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch = true, false, false, false
			local offset, rides = model:GetPivot():ToObjectSpace(p.CFrame), p:GetAttribute("Rides")
			if rides then
				table.insert(self.riders, { part = p, bone = rides, at = c.rest[rides]:ToObjectSpace(offset) })
			else
				table.insert(self.meshes, { part = p, offset = offset })
			end
		elseif p:IsA("Bone") and index[p.Name] then
			table.insert(self.bones[index[p.Name]], p)
		end
	end
	local e = EYES[name]
	local head = c.rest.Head
	for _, side in ipairs(e and { -1, 1 } or {}) do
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
		local f = phase and phase * k.n or self.t * k.fps
		f = k.loop and f % k.n or math.clamp(f, 0, k.n - 1)
		local i = math.floor(f)
		local a, b, u = k.frames[i + 1], k.frames[k.loop and (i + 1) % k.n + 1 or math.min(i + 2, k.n)], f - i
		if self.blend < 1 then
			self.blend = math.min(1, self.blend + dt / self.fade)
		end
		local w = self.blend * self.blend * (3 - 2 * self.blend)
		-- the layers over it: where each is in its loop
		local over
		for layer, o in pairs(self.layers) do
			if o.w > 0.001 then
				local l = clip(self.c, layer)
				local lf = o.t * l.fps % l.n
				local li = math.floor(lf)
				over = over or {}
				table.insert(over, { l.frames[1], l.frames[li + 1], l.frames[(li + 1) % l.n + 1], lf - li, o.w })
			end
		end
		self:look(dt)
		for j, bones in ipairs(self.bones) do
			local p = a[j]:Lerp(b[j], u)
			if w < 1 then
				p = self.from[j]:Lerp(p, w)
			end
			self.pose[j] = p
			if over then
				for _, o in ipairs(over) do
					p *= CFrame.identity:Lerp(o[1][j]:Inverse() * o[2][j]:Lerp(o[3][j], o[4]), o[5])
				end
			end
			local turn = self.turns[self.c.names[j]]
			if turn and turn.Magnitude > 1e-4 then
				local R = self.c.rest[self.c.names[j]].Rotation
				p *= R:Inverse() * CFrame.fromAxisAngle(turn.Unit, turn.Magnitude) * R
			end
			for _, bone in ipairs(bones) do
				bone.Transform = p
			end
		end
	end
	if cf then
		self.cf = cf
		for _, m in ipairs(self.meshes) do
			m.part.CFrame = cf * m.offset
		end
	end
	for _, r in ipairs(self.riders) do
		r.part.CFrame = self:frame(r.bone) * r.at
	end
	if #self.eyes == 0 then
		return
	end
	-- the eyes ride on the head (worked out here: a Bone's world position is a frame behind)
	local h = self:frame("Head")
	for _, e in ipairs(self.eyes) do
		e.part.CFrame = CFrame.new(h * e.at)
	end
end

-- the head's own turn towards `gaze`, laid over whatever the clip does with it (a frame behind: nobody can tell)
function CreatureRig:look(dt)
	local want = Vector3.zero
	if self.gaze and self.cf then
		local h, R = self:frame("Head"), self.c.rest.Head.Rotation
		local now = self.turns.Head or Vector3.zero
		local Q = now.Magnitude > 1e-4 and CFrame.fromAxisAngle(now.Unit, now.Magnitude) or CFrame.identity
		local D = h.Rotation * R:Inverse() * Q:Inverse() -- (how the clip alone has turned it from rest)
		local to = D:VectorToObjectSpace(self.gaze - h.Position)
		if to.Magnitude > 0.1 then
			to = to.Unit
			local axis, angle = (-Vector3.zAxis):Cross(to), math.acos(math.clamp(-to.Z, -1, 1))
			if axis.Magnitude > 1e-3 then
				want = axis.Unit * math.min(angle, self.neck or 0.9)
			end
		end
	end
	if want.Magnitude > 0 or self.turns.Head then
		self.turns.Head = (self.turns.Head or Vector3.zero):Lerp(want, 1 - math.exp(-(self.quick or 5) * dt))
	end
end

-- where a bone is right now, in the world
function CreatureRig:frame(name)
	local chain, b = {}, self.bones[self.index[name]][1]
	while b and b:IsA("Bone") do
		table.insert(chain, 1, b)
		b = b.Parent
	end
	local cf = b.CFrame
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
		for _, p in ipairs(self.model:GetDescendants()) do
			if p:IsA("MeshPart") then
				p.Transparency = x
			end
		end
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
