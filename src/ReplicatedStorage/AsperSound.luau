--[[
	AsperSound: Asper's and his observers' sounds on this screen (which recordings, how loud, how far: AsperConfig.SOUNDS and REACH).
	------------------------------------------------------------
	ModuleScript in ReplicatedStorage, client only. Played by DeepSound, so they bend round corners and echo like everything else down
	there: from the sound alone you can't tell him from the place.

	AsperSound.play("Breath", part or attachment or Vector3, { i = which, volume = x, speed = x, muffled = 0-1 })     nil as place = in your head
	  > { length = seconds, stop() }
	AsperSound.static(level 0-1, how far gone 1-5, dt)   the old set in another room, every frame while it matters (0 lets it fade)
]]

local C = require(script.Parent:WaitForChild("AsperConfig"))
local Sound = require(script.Parent:WaitForChild("DeepSound"))

local A = {}
local rng, last = Random.new(), {}

function A.play(kind, place, o)
	o = o or {}
	local list = C.SOUNDS[kind]
	local i = o.i or rng:NextInteger(1, #list)
	if not o.i and #list > 1 and i == last[kind] then
		i = i % #list + 1
	end
	last[kind] = i
	local reach = C.REACH[kind] or { 6, 80 }
	return Sound.play(list[i], place, { volume = o.volume, speed = o.speed, muffled = o.muffled, near = reach[1], far = reach[2] })
end

-- every recording he uses
function A.preload()
	local ids = { C.LOOP[1], C.STATIC.SIGNAL.take[1] }
	table.insert(ids, C.HEART.take[1])
	local all = table.clone(C.SOUNDS)
	for name, e in C.ANGER.EVENTS do
		all["Anger" .. name] = e.takes
	end
	for _, b in C.ANGER.BEDS do
		table.insert(ids, b.take[1])
	end
	for _, list in all do
		for _, take in list do
			for _, d in type(take[1]) == "number" and { take } or take do
				table.insert(ids, d[1])
			end
		end
	end
	for _, b in C.STATIC.BED do
		table.insert(ids, b.take[1])
	end
	for _, b in C.STATIC.BURSTS do
		table.insert(ids, b[1])
	end
	Sound.hold(ids)
end

--// THE STATIC ------------------------------------------------------
local set -- { beds, signal, v, nextBurst }
function A.stopStatic()
	if set then
		for _, l in set.loops do
			l.stop()
		end
		set = nil
	end
end

function A.static(want, depth, dt)
	local T = C.STATIC
	if not set then
		if want <= 0 then
			return
		end
		set = { loops = {}, v = 0, nextBurst = os.clock() + rng:NextNumber(1, 2.5) }
		for _, b in T.BED do
			table.insert(set.loops, Sound.loop(b.take, nil, { from = b.from, to = b.to, thin = T.THIN }))
		end
		table.insert(set.loops, Sound.loop(T.SIGNAL.take, nil, { thin = T.THIN }))
	end
	set.v += (want - set.v) * (1 - math.exp(-(want > set.v and T.IN or T.OUT) * dt))
	if want <= 0 and set.v < 0.002 then
		A.stopStatic()
		return
	end
	-- (never steady: the line comes and goes, and the tape under it drags)
	local t = os.clock()
	local a = 0.62 + 0.55 * math.noise(t * 0.55, 3) + 0.25 * math.noise(t * 3.1, 8)
	local b = 0.55 + 0.7 * math.noise(t * 0.4, 21) + 0.2 * math.noise(t * 4.3, 5)
	local dropout = math.noise(t * 1.3, 40) > 0.46 and 0.25 or 1
	set.loops[1].level(set.v * math.max(0, a) * dropout)
	set.loops[2].level(set.v * math.max(0, b) * dropout)
	set.loops[3].level(depth >= 2 and set.v * T.SIGNAL.share * math.max(0, math.noise(t * 0.35, 60) * 2.2) or 0)
	for i, l in set.loops do
		l.player.PlaybackSpeed = ({ T.BED[1].take[3], T.BED[2].take[3], T.SIGNAL.take[3] })[i] * (1 + 0.035 * math.noise(t * 0.8, i * 7))
	end
	if want > 0 and t > set.nextBurst then
		set.nextBurst = t + rng:NextNumber(T.GAP[1], T.GAP[2]) * (1.3 - 0.1 * depth)
		Sound.play(T.BURSTS[rng:NextInteger(1, #T.BURSTS)], nil, { volume = set.v * 1.3, thin = T.THIN })
	end
end

return A
