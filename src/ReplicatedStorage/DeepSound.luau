--[[
	DeepSound: every sound of Layer 2, played inside the real shape of the tunnels.
	------------------------------------------------------------
	ModuleScript in ReplicatedStorage, client only. Used by DeepClient (the place), AsperSound (him and his observers), DeepNote
	(paper) and SpingtinglerFootsteps (water, grit).

	REAL ROOMS, NOT EFFECTS. Roblox's acoustic simulation works on the solid rock DeepCatacombs builds round every player: a
	sound bends round corners, goes dull through a wall and echoes by the size of the place it's in. It is only switched on
	while you're down here, and only for these sounds.
	REAL RECORDINGS. Takes are library recordings (DeepTakes: where each one really starts and ends, and how loud it is), so
	"level" means the same loudness whichever take is picked: 3 is a blow in the face (his few), 1 loud, 0.3 ordinary, 0.05 barely there.

	A TAKE is { id, level, slowest, fastest }, or several of them played together: { { id, ..., at = seconds, cut = seconds }, ... }
	  (cut: stopped dead after so long, however much of the recording is left)
	  Sound.play(take, place, o)   place: Vector3, a part or an attachment; nil = in your head
	                               o = { volume, speed, muffled 0-1, near, far, thin }   > { length = seconds, stop() }
	  Sound.loop(take, place, o)   o = { from, to, near, far, thin }                    > { level(x), move(Vector3), player, stop() }
	  Sound.ear(high, mid, low, volume)   what Asper does to your hearing (dB, dB, dB, 0-1)
]]

local SoundService = game:GetService("SoundService")
local TAKES = require(script.Parent:WaitForChild("DeepTakes"))

--// CONFIG ------------------------------------------------------
local REFERENCE = 0.1 -- how loud (0-1) a take at level 1 peaks
local MAX_GAIN = 8 -- a very quiet recording is never turned up more than this (its hiss would come up too)
local VOICES = 44 -- sounds at once; past that new ones are dropped
local GROUP = "Deep" -- only our own ear hears these, and it hears nothing else
--// END CONFIG --------------------------------------------------

local Sound = {}
local rng = Random.new()
local graph, holder
local voices = 0

local function make(class, props, parent)
	local i = Instance.new(class)
	for k, v in props or {} do
		i[k] = v
	end
	i.Parent = parent
	return i
end
local function wire(from, to, pin)
	local w = make("Wire", { SourceInstance = from, TargetInstance = to }, to)
	if pin then
		w.TargetName = pin
	end
	return w
end

-- ear in the tunnels > what he does to it > no sudden peaks > the game's own master volume > out
function Sound.start()
	if graph then
		return
	end
	holder = make("Folder", { Name = "DeepSound" }, SoundService)
	local g = {}
	g.listener = make("AudioListener", { AudioInteractionGroup = GROUP, AcousticSimulationEnabled = true }, workspace.CurrentCamera)
	g.head = make("AudioFader", { Name = "InYourHead" }, holder)
	g.eq = make("AudioEqualizer", { Name = "Ear", HighGain = 0, MidGain = 0, LowGain = 0 }, holder)
	g.fade = make("AudioFader", { Name = "Hush" }, holder)
	g.press = make("AudioCompressor", { Threshold = -4, Ratio = 8, Attack = 0.004, Release = 0.18, MakeupGain = 0 }, holder)
	g.out = make("AudioFader", { Name = "Master" }, holder)
	g.device = make("AudioDeviceOutput", {}, holder)
	wire(g.listener, g.eq)
	wire(g.eq, g.fade)
	wire(g.fade, g.press)
	wire(g.head, g.press) -- (what's in your head isn't dulled by your ears)
	wire(g.press, g.out)
	wire(g.out, g.device)
	graph = g
	g.wasOn = SoundService.AcousticSimulationEnabled
	SoundService.AcousticSimulationEnabled = true
	-- (the camera can be replaced; the master follows SpinetinglerVolume)
	g.follow = game:GetService("RunService").Heartbeat:Connect(function()
		if g.listener.Parent ~= workspace.CurrentCamera then
			g.listener.Parent = workspace.CurrentCamera
		end
		local master = SoundService:FindFirstChild("SpinetinglerMaster")
		g.out.Volume = master and master.Volume or 0.45
	end)
end

function Sound.stop()
	local g = graph
	if g then
		graph = nil
		g.follow:Disconnect()
		g.listener:Destroy()
		holder:Destroy()
		SoundService.AcousticSimulationEnabled = g.wasOn
	end
end

function Sound.ear(high, mid, low, volume)
	if graph then
		graph.eq.HighGain, graph.eq.MidGain, graph.eq.LowGain, graph.fade.Volume = high, mid, low, volume
	end
end

-- (held loaded, so none comes late the first time)
local held = {}
function Sound.hold(ids)
	for _, id in ids do
		if not held[id] then
			held[id] = make("AudioPlayer", { Name = "Held", Asset = "rbxassetid://" .. id })
		end
	end
end

local function gain(id, level)
	local m = TAKES[id]
	return math.clamp(level * REFERENCE / (m and m[3] or REFERENCE), 0, MAX_GAIN)
end

-- a player and where it comes out: nil, or an emitter on something in the world
local function voice(id, place, o)
	local box = make("Folder", { Name = "Voice" }, holder)
	local p = make("AudioPlayer", { Asset = "rbxassetid://" .. id }, box)
	local last = p
	if o.muffled and o.muffled > 0.02 then
		local eq = make("AudioEqualizer", { HighGain = -30 * o.muffled, MidGain = -9 * o.muffled, LowGain = 0 }, box)
		wire(last, eq)
		last = eq
	end
	if o.thin then -- (a small old speaker)
		local eq = make("AudioEqualizer", { HighGain = o.thin.high, MidGain = o.thin.mid, LowGain = o.thin.low }, box)
		wire(last, eq)
		last = eq
	end
	local at, emitter = nil, nil
	if place then
		at = place
		if typeof(place) == "Vector3" then
			at = make("Attachment", { Name = "DeepSoundAt", WorldPosition = place }, workspace.Terrain)
		end
		emitter = make("AudioEmitter", {
			AudioInteractionGroup = GROUP, AcousticSimulationEnabled = true, DistanceAttenuationMode = Enum.DistanceAttenuationMode.InverseTapered, DistanceAttenuationBounds = NumberRange.new(o.near or 8, o.far or 120),
		}, at)
		wire(last, emitter)
	else
		wire(last, graph.head)
	end
	return p, function()
		box:Destroy()
		if emitter then
			emitter:Destroy()
		end
		if at and at ~= place then
			at:Destroy()
		end
	end, at
end

function Sound.play(take, place, o)
	o = o or {}
	local handle = { length = 0, stop = function() end }
	if not graph then
		return handle
	end
	local stopped, ends = false, {}
	for _, d in type(take[1]) == "number" and { take } or take do
		local m = TAKES[d[1]] or { 0, 4, REFERENCE, 4 }
		local speed = rng:NextNumber(d[3] or 1, d[4] or d[3] or 1) * (o.speed or 1)
		local wait, length = d.at or 0, math.min(d.cut or math.huge, (m[2] - m[1]) / speed)
		handle.length = math.max(handle.length, wait + length)
		local function go()
			if stopped or not graph or voices >= VOICES then
				return
			end
			if place and typeof(place) == "Instance" and not place:IsDescendantOf(workspace) then
				return -- (whatever made it has gone)
			end
			local p, clear = voice(d[1], place, o)
			voices += 1
			p.PlaybackRegion = NumberRange.new(m[1], m[2])
			p.TimePosition = m[1]
			p.PlaybackSpeed = speed
			p.Volume = gain(d[1], (d[2] or 0.3) * (o.volume or 1))
			p:Play()
			local done = false
			local function finish()
				if not done then
					done = true
					voices -= 1
					clear()
				end
			end
			table.insert(ends, finish)
			if d.cut then
				task.delay(length, function()
					p:Stop()
				end)
			end
			task.delay(length + 1.6, finish) -- (its echo outlives it)
		end
		if wait > 0 then
			task.delay(wait, go)
		else
			go()
		end
	end
	function handle.stop()
		stopped = true
		for _, f in ends do
			f()
		end
	end
	return handle
end

function Sound.loop(take, place, o)
	o = o or {}
	Sound.start()
	local m = TAKES[take[1]] or { 0, 4, REFERENCE, 4 }
	local p, clear, at = voice(take[1], place, o)
	local from, to = o.from or m[1], o.to or m[2]
	p.PlaybackRegion = NumberRange.new(from, to)
	p.LoopRegion = NumberRange.new(from, to)
	p.Looping = true
	p.PlaybackSpeed = take[3] or 1
	p.Volume = 0
	p.TimePosition = rng:NextNumber(from, to)
	p:Play()
	return {
		player = p,
		level = function(x)
			p.Volume = gain(take[1], x)
		end,
		move = function(pos)
			at.WorldPosition = pos
		end,
		stop = clear,
	}
end

return Sound
