--[[
	SPINETINGLER - Dig's animation system
	------------------------------------------------------------
	SETUP: ModuleScript named "DigAnimator" in ReplicatedStorage. Used by DigModel.

	HOW IT WORKS
	Every pose is a set of numbers (the POSE KEYS below), one per joint movement.
	On top of a base CLIP, layers are added every frame:
	  1. CLIP       keyframes (or a looping cycle) for the whole body, crossfaded when
	                the clip changes, played a little differently every time
	                (speed and strength vary by VARIATION)
	  2. LOOK       the neck turns toward its target in sudden, irregular jumps
	  3. NECK SNAP  now and then the head whips round to one side and holds there
	  4. BREATHING  a slow heave whose rate keeps drifting
	  5. TWITCHES   random jerks of the head, shoulders, elbows and claws
	  6. JAW / SNIFF one-off jaw stretches, and fast sniffing with the nose feelers
	The server only says which clip is playing and when it started (the model's
	"Clip" and "ClipT0" attributes), so every player sees the same animation at the
	same time and two players can never start conflicting ones.

	YOUR OWN ANIMATIONS
	Any clip can be replaced by an animation made in Roblox's Animation Editor:
	upload it and paste its id into ANIMATION_IDS. It then plays on the rig's
	Animator instead of the built-in clip. Joints your animation doesn't key keep
	the procedural layers (so if it leaves NeckUpper and JawHinge alone, the head
	still tracks the player and the jaw still twitches).

	THE RIG (built by DigModel from ReplicatedStorage > DigRig, all Motor6Ds):
	  Root -Waist-> Pelvis -Spine-> Torso -NeckLower-> NeckBase -NeckUpper-> Head -JawHinge-> Jaw
	  Torso -ShoulderL/R-> UpperArm -ElbowL/R-> Forearm -WristL/R-> Paw -ClawL1..4 / ClawR1..4-> Claw
	  Pelvis -HipL/R-> Thigh -KneeL/R-> Shin
	Every joint's axes line up with the creature (X right, Y up, -Z forward), so a
	positive X rotation lifts a limb forward, a positive Y turns it to its left.
]]

local Anim = {}

--// CONFIG ------------------------------------------------------
-- Your own uploaded animations (leave "" to use the built-in clip)
Anim.ANIMATION_IDS = {
	UndergroundCrawl = "",
	EmergeSlow = "",
	EmergeFast = "",
	DigOut = "",
	DigIn = "",
	Idle = "",
	Stare = "",
	Sniff = "",
	ClawDrag = "",
	Crawl = "",
	CrawlFast = "",
	Approach = "",
	Lunge = "",
	Attack = "",
	Search = "",
	Investigate = "",
	Retreat = "",
	Death = "",
}
Anim.SPEED = 1 -- every clip plays at this speed
Anim.VARIATION = 0.12 -- each time a clip plays, its speed and strength vary by up to this much
Anim.FADE = 0.25 -- seconds to blend from one clip into the next
-- THE JUMPSCARE: when each beat lands, in seconds from the moment it goes for you.
-- (DigModel.TIMING hands these to DigAI and DigClient, so the body, the camera, the sounds and
-- the kill all stay in step: change them here and everything follows)
Anim.SCARE = {
	appear = 0.3, -- 1. it surges into view, head first, shoulders and body dragged after it
	close = 0.62, -- 2. ...right in your face now, the mouth opening wider and wider...
	recoil = 0.8, -- ...it gathers itself, a fraction back...
	strike = 0.92, -- 3. ...and lunges the last of the way, jaws at their widest...
	kill = 1.02, -- ...the claw lands (you die)
	hold = 1.8, -- 4. it holds there, trembling and breathing on you, until the screen goes dark
}
Anim.HAIR_SAG = 0.55 -- how much the fur strands hang toward the ground when it bends (0 = stiff, 1 = straight down)
--// END CONFIG --------------------------------------------------

local TAU = math.pi * 2

-- every pose number, and its value at rest (the creature's sculpted, hunched stance)
local REST = {
	rise = 1, -- 0 = fully underground, 1 = standing on the surface
	drop = 0, -- lower (-) or raise (+) the body, in creature heights
	fwd = 0, -- move the body forward, in creature heights
	turn = 0, -- turn the whole body (radians)
	waist = 0, -- tip the pelvis forward
	spine = 0, -- bend the back forward (+) / arch it back (-)
	twist = 0, -- twist the upper body (+ = to its left)
	roll = 0, -- lean the upper body to one side
	neck1P = 0, neck1Y = 0, -- lower neck: pitch (+ = up), yaw
	neck2P = 0, neck2Y = 0, -- upper neck
	headR = 0, -- tilt the head
	jaw = 0, -- 0 shut .. 1 gaping
	sL = 0, oL = 0, eL = 0, wL = 0, cL = 0, -- left: shoulder raise, shoulder out, elbow, wrist, claw curl
	sR = 0, oR = 0, eR = 0, wR = 0, cR = 0, -- right
	hL = 0, kL = 0, hR = 0, kR = 0, -- hips (+ = thigh forward), knees (+ = bend)
	lookW = -1, -- how strongly the head tracks its target (-1 = use the clip's own setting)
}
local KEYS = {}
for k in pairs(REST) do
	table.insert(KEYS, k)
end
-- (strength variation scales movement, not these)
local NO_SCALE = { rise = true, drop = true, fwd = true, turn = true, lookW = true, jaw = true }

local function smooth(u)
	return u * u * (3 - 2 * u)
end
local EASE = {
	smooth = smooth,
	linear = function(u)
		return u
	end,
	out = function(u) -- fast then settling
		return 1 - (1 - u) ^ 3
	end,
	["in"] = function(u) -- slow then sudden
		return u * u * u
	end,
	snap = function(u) -- almost instant
		return 1 - (1 - u) ^ 8
	end,
}

local function blend(a, b, u)
	local p = {}
	for _, k in ipairs(KEYS) do
		local x, y = a[k] or REST[k], b[k] or REST[k]
		p[k] = x + (y - x) * u
	end
	return p
end

local function copy(src)
	local p = {}
	for _, k in ipairs(KEYS) do
		p[k] = src[k] or REST[k]
	end
	return p
end

--// THE CLIPS --------------------------------------------------------
-- keys = { { time, pose, easing into this key }, ... } for one-off clips
-- cycle(t, pose, rng) adds a looping motion on top (t in seconds)
-- look / breath / twitch / snaps / jawStretch / sniff: how much of each layer this clip gets
local C = {}
Anim.CLIPS = C

-- (a hunched, four-legged crawling stance, shared by the crawls and the underground crawl)
-- (arms reach far forward: the oversized forearms would sink into the floor otherwise)
local CRAWL_BASE = { spine = 1.25, waist = 0.25, neck1P = 0.75, neck2P = 0.35, sL = 2.2, sR = 2.2, eL = 0.35, eR = 0.35, wL = -0.7, wR = -0.7, hL = 0.9, kL = 1.1, hR = 0.9, kR = 1.1, cL = -0.2, cR = -0.2 }

local function gait(t, p, period, size, rng)
	local ph = t * TAU / period
	p.sL += 0.45 * size * math.sin(ph)
	p.sR += 0.45 * size * math.sin(ph + math.pi)
	p.eL += -0.35 * size * math.max(0, math.cos(ph))
	p.eR += -0.35 * size * math.max(0, math.cos(ph + math.pi))
	p.hL += 0.35 * size * math.sin(ph + math.pi)
	p.hR += 0.35 * size * math.sin(ph)
	p.kL += 0.4 * size * math.max(0, math.sin(ph + math.pi / 2))
	p.kR += 0.4 * size * math.max(0, math.sin(ph - math.pi / 2))
	p.drop += 0.015 * size * math.abs(math.sin(ph))
	p.roll += 0.07 * size * math.sin(ph)
	p.twist += 0.09 * size * math.sin(ph)
	p.cL += 0.3 * math.sin(ph)
	p.cR += 0.3 * math.sin(ph + math.pi)
end

C.UndergroundCrawl = {
	loop = true,
	pose = { rise = -0.05, spine = 1.25, waist = 0.25, drop = -0.3, neck1P = 0.75, sL = 1.55, sR = 1.55, eL = 0.35, eR = 0.35, hL = 0.9, kL = 1.1, hR = 0.9, kR = 1.1 },
	cycle = function(t, p, rng)
		gait(t, p, 1.3, 1, rng)
	end,
	look = 0, breath = 0, twitch = 0,
}

-- one claw tears up through the dirt, then the other grips, then the head comes up
-- gaping and it hauls itself out, twisting, and finally whips its head round at you
C.EmergeSlow = {
	length = 5.3,
	keys = {
		{ 0.0, { rise = 0, spine = 0.8, sR = 3.1, eR = 0, wR = 0.3, cR = 0, sL = 0.4, cL = 1, neck1P = -0.6, lookW = 0 } },
		{ 1.0, { rise = 0.14, spine = 0.8, sR = 3.1, eR = 0.05, wR = 0.5, cR = -0.3, sL = 0.4, cL = 1, neck1P = -0.6, lookW = 0 }, "out" },
		{ 1.5, { rise = 0.14, spine = 0.8, sR = 2.2, eR = 0.5, wR = 0.9, cR = 1.2, sL = 0.4, cL = 1, neck1P = -0.6, lookW = 0 }, "snap" },
		{ 2.1, { rise = 0.18, spine = 0.85, sR = 2.2, eR = 0.5, wR = 0.9, cR = 1.2, sL = 3.0, eL = 0.05, cL = -0.3, neck1P = -0.6, lookW = 0 }, "out" },
		{ 2.5, { rise = 0.18, spine = 0.85, sR = 2.2, eR = 0.5, wR = 0.9, cR = 1.2, sL = 2.1, eL = 0.5, wL = 0.9, cL = 1.2, neck1P = -0.6, lookW = 0 }, "snap" },
		{ 3.2, { rise = 0.5, spine = 0.6, neck1P = 0.7, neck2P = 0.35, jaw = 0.5, roll = 0.2, twist = 0.25, sL = 1.8, sR = 1.9, eL = -0.3, eR = -0.3, wL = 0.6, wR = 0.6, cL = 1.2, cR = 1.2, lookW = 0 } },
		{ 3.6, { rise = 0.58, spine = 0.5, neck1P = 0.7, neck2P = 0.5, jaw = 1.0, roll = -0.15, twist = 0.1, sL = 1.8, sR = 1.9, eL = -0.3, eR = -0.3, wL = 0.6, wR = 0.6, cL = 1.2, cR = 1.2, lookW = 0 }, "out" },
		{ 4.1, { rise = 0.7, spine = 0.6, twist = -0.3, roll = -0.3, jaw = 0.7, neck2P = 0.2, sL = 1.3, sR = 1.5, eL = -0.6, eR = -0.5, cL = 1.2, cR = 1.2, hL = 0.4, kL = 0.5, lookW = 0 } },
		{ 4.6, { rise = 0.95, spine = 0.5, twist = 0.1, roll = 0.1, jaw = 0.25, sL = 0.9, sR = 1.0, eL = 0.2, eR = 0.2, cL = 1, cR = 1, hL = 0.1, kL = 0.1, lookW = 0 } },
		{ 5.0, { rise = 1, spine = 0.45, neck1P = -0.1, jaw = 0.1, sL = 0.5, sR = 0.55, eL = 0.2, eR = 0.2, cL = 0.9, cR = 0.9, lookW = 0 } },
		-- dead still... then the head snaps round to look straight at you
		{ 5.12, { rise = 1, spine = 0.45, neck1P = -0.1, jaw = 0.1, sL = 0.5, sR = 0.55, eL = 0.2, eR = 0.2, cL = 0.9, cR = 0.9, lookW = 1 }, "snap" },
		{ 5.3, { rise = 1, spine = 0.45, neck1P = -0.1, jaw = 0.1, sL = 0.5, sR = 0.55, eL = 0.2, eR = 0.2, cL = 0.9, cR = 0.9, lookW = 1 } },
	},
	look = 1, breath = 0.03, twitch = 0.15,
}

-- bursts straight up out of the ground, claws first
C.EmergeFast = {
	length = 0.9,
	keys = {
		{ 0.0, { rise = 0, spine = 0.9, sL = 2.9, sR = 3.0, eL = -0.2, eR = -0.2, neck1P = -0.5 } },
		{ 0.25, { rise = 0.55, spine = 0.7, sL = 2.6, sR = 2.4, cL = 0.3, cR = 0.3, jaw = 0.7, neck1P = 0.2, neck2P = 0.3 }, "out" },
		{ 0.5, { rise = 1.03, spine = 0.25, sL = 1.4, sR = 1.3, eL = 0.3, eR = 0.3, cL = 1, cR = 1, jaw = 0.5, roll = 0.15 }, "out" },
		{ 0.9, { rise = 1, spine = 0.15, sL = 0.5, sR = 0.5, eL = 0.2, eR = 0.2, cL = 0.6, cR = 0.6 } },
	},
	look = 0.6, breath = 0.02, twitch = 0.3,
}

-- DigAI's burst: the claws punch up through the floor, slam down either side of the hole and
-- tear it open, the head heaves up gaping, it hauls itself out, and its head snaps round to you
C.DigOut = {
	length = 1.7,
	keys = {
		{ 0.0, { rise = 0, spine = 0.9, sL = 3.0, sR = 3.0, eL = -0.1, eR = -0.1, cL = 1.2, cR = 1.2, neck1P = -0.6, lookW = 0 } },
		{ 0.16, { rise = 0.14, spine = 0.9, sL = 3.1, sR = 2.9, eL = -0.2, eR = -0.15, wL = -0.5, wR = -0.5, cL = -0.5, cR = -0.5, neck1P = -0.6, lookW = 0 }, "snap" },
		{ 0.38, { rise = 0.34, spine = 1.0, sL = 2.3, sR = 2.4, oL = 0.45, oR = 0.45, eL = 0.8, eR = 0.75, wL = 0.6, wR = 0.6, cL = 1.4, cR = 1.4, neck1P = -0.6, lookW = 0 }, "snap" },
		{ 0.68, { rise = 0.5, spine = 1.05, sL = 1.2, sR = 1.3, oL = 0.4, oR = 0.4, eL = 1.0, eR = 1.0, wL = 0.7, wR = 0.7, cL = 1.4, cR = 1.4, neck1P = -0.2, jaw = 0.6, lookW = 0 }, "out" },
		{ 0.9, { rise = 0.74, spine = 0.6, sL = 1.0, sR = 1.1, oL = 0.2, oR = 0.2, eL = 0.6, eR = 0.6, cL = 1.3, cR = 1.3, neck1P = 0.65, neck2P = 0.45, jaw = 1.0, roll = 0.15, lookW = 0 }, "out" },
		{ 1.2, { rise = 0.97, spine = 0.5, twist = -0.2, sL = 0.7, sR = 0.8, eL = 0.3, eR = 0.3, cL = 1.1, cR = 1.1, hL = 0.6, kL = 0.9, jaw = 0.6, lookW = 0 } },
		{ 1.45, { rise = 1, spine = 0.45, neck1P = -0.1, jaw = 0.15, sL = 0.5, sR = 0.55, eL = 0.2, eR = 0.2, cL = 0.9, cR = 0.9, lookW = 0 } },
		-- dead still... then the head snaps round onto you
		{ 1.55, { rise = 1, spine = 0.45, neck1P = -0.1, jaw = 0.15, sL = 0.5, sR = 0.55, eL = 0.2, eR = 0.2, cL = 0.9, cR = 0.9, lookW = 1 }, "snap" },
		{ 1.7, { rise = 1, spine = 0.45, neck1P = -0.1, jaw = 0.1, sL = 0.5, sR = 0.55, eL = 0.2, eR = 0.2, cL = 0.9, cR = 0.9, lookW = 1 } },
	},
	cycle = function(t, p)
		-- the claws quiver with the strain while it hauls itself out
		local strain = math.clamp((t - 0.38) / 0.1, 0, 1) * math.clamp((1.2 - t) / 0.2, 0, 1)
		p.cL += strain * 0.18 * math.sin(t * 53)
		p.cR += strain * 0.18 * math.sin(t * 47 + 1)
		p.drop += strain * 0.01 * math.sin(t * 38)
	end,
	look = 1, breath = 0, twitch = 0.25,
}

-- DigAI's burrow: it drops onto all fours and tears down into the floor head first, the huge
-- forearms raking the dirt out from under it in turn (reach, claws open... then a fast, heavy
-- pull back under the body), its whole body lurching with each stroke, sinking deeper each
-- time, until only the hind legs are left kicking, and then nothing.
Anim.DIG_STROKE = 0.46 -- seconds per stroke of each forearm while it digs down (smaller = more frantic)
C.DigIn = {
	length = 3.6,
	keys = {
		{ 0.0, { rise = 1, spine = 0.45, jaw = 0.15, sL = 0.5, sR = 0.55, eL = 0.2, eR = 0.2, cL = 0.9, cR = 0.9 } },
		-- slams down onto all fours, mouth open, arms flung forward
		{ 0.3, { rise = 1, spine = 1.15, waist = 0.3, drop = -0.04, neck1P = -0.2, neck2P = 0.15, jaw = 0.7, hL = 0.8, kL = 1.0, hR = 0.8, kR = 1.0, sL = 2.6, sR = 2.4, eL = 0.1, eR = 0.1, cL = -0.3, cR = -0.3 }, "out" },
		-- digging: its head goes in first, then the shoulders, then the back
		{ 0.9, { rise = 1, spine = 1.3, waist = 0.3, drop = -0.05, neck1P = -0.5, jaw = 0.5, hL = 0.9, kL = 1.15, hR = 0.9, kR = 1.15, fwd = 0.05, sL = 2, sR = 2, cL = 1, cR = 1 } },
		{ 1.8, { rise = 0.9, spine = 1.45, waist = 0.35, drop = -0.08, neck1P = -0.7, jaw = 0.4, hL = 0.9, kL = 1.2, hR = 0.9, kR = 1.2, fwd = 0.15, sL = 2, sR = 2, cL = 1, cR = 1 } },
		-- only the haunches left, the legs straightening as they shove it down
		{ 2.7, { rise = 0.58, spine = 1.5, waist = 0.4, drop = -0.1, neck1P = -0.8, hL = 0.5, kL = 0.6, hR = 0.5, kR = 0.6, fwd = 0.25, sL = 2, sR = 2, cL = 1, cR = 1 } },
		{ 3.6, { rise = -0.08, spine = 1.5, waist = 0.4, drop = -0.1, neck1P = -0.8, hL = 0.2, kL = 0.3, hR = 0.2, kR = 0.3, fwd = 0.3, sL = 2, sR = 2, cL = 1, cR = 1 }, "in" },
	},
	cycle = function(t, p)
		local w = math.clamp((t - 0.3) / 0.25, 0, 1) * math.clamp((3.45 - t) / 0.4, 0, 1)
		if w > 0 then
			for side, offset in pairs({ L = 0, R = 0.5 }) do
				local u = ((t - 0.3) / Anim.DIG_STROKE + offset) % 1
				local s, e, wr, c, bang
				if u < 0.6 then
					-- the reach: the arm swings forward out of the dirt, claws opening
					local k = smooth(u / 0.6)
					s, e, wr, c, bang = 0.9 + 1.9 * k, 1.0 - 0.9 * k, 0.6 - 1.1 * k, 1.3 - 1.7 * k, 0
				else
					-- the stroke: claws hook in and rake down and back under the body, fast
					local k = (u - 0.6) / 0.4
					local f = 1 - (1 - k) ^ 2
					s, e, wr, c, bang = 2.8 - 1.9 * f, 0.1 + 0.9 * f, -0.5 + 1.1 * f, -0.4 + 1.7 * f, math.sin(k * math.pi)
				end
				p["s" .. side] += (s - p["s" .. side]) * w
				p["e" .. side] += (e - p["e" .. side]) * w
				p["w" .. side] += (wr - p["w" .. side]) * w
				p["c" .. side] += (c - p["c" .. side]) * w
				p["o" .. side] += 0.25 * w
				-- the whole body lurches with each stroke, the head jerking down into the hole
				local dir = side == "L" and 1 or -1
				p.twist += bang * 0.2 * dir * w
				p.roll += bang * 0.08 * dir * w
				p.neck2P -= bang * 0.12 * w
				p.drop -= bang * 0.012 * w
			end
		end
		-- the hind legs kick and scrabble as they go under
		local kick = math.clamp((t - 2.1) / 0.4, 0, 1) * math.clamp((3.6 - t) / 0.3, 0, 1)
		p.hL += kick * 0.45 * math.sin(t * 15)
		p.hR += kick * 0.45 * math.sin(t * 15 + math.pi)
		p.kL += kick * 0.35 * math.max(0, math.sin(t * 15 + 1))
		p.kR += kick * 0.35 * math.max(0, math.sin(t * 15 + 1 + math.pi))
	end,
	look = 0, breath = 0, twitch = 0.15,
}

C.Idle = {
	loop = true,
	pose = { spine = 0.2, sL = 0.2, sR = 0.25, eL = 0.15, eR = 0.1, cL = 0.4, cR = 0.5, neck1P = -0.05 },
	cycle = function(t, p)
		p.roll += math.sin(t * 0.6) * 0.05
		p.twist += math.sin(t * 0.4) * 0.06
	end,
	look = 0.5, breath = 0.05, twitch = 0.35, snaps = 0.08, jawStretch = 0.03, sniff = 0.05,
}

-- utterly still, head tilted, watching you
C.Stare = {
	loop = true,
	pose = { spine = 0.25, headR = 0.3, neck1P = 0.1, sL = 0.15, sR = 0.15, cL = 0.7, cR = 0.7, jaw = 0.04 },
	cycle = function(t, p)
		p.headR += math.sin(t * 0.25) * 0.15 -- the slow, curious tilt
		p.spine += math.noise(t * 3, 1.3) * 0.01 -- a faint tremor
	end,
	look = 1, breath = 0.015, twitch = 0.12, snaps = 0.04, jawStretch = 0.02,
}

C.Sniff = {
	loop = true,
	pose = { spine = 0.45, neck1P = -0.25, neck2P = 0.15, sL = 0.3, sR = 0.3, cL = 0.6, cR = 0.6 },
	cycle = function(t, p)
		p.neck2P += math.sin(t * 48) * 0.05
		p.neck1Y += math.sin(t * 3.1) * 0.25
		p.headR += math.sin(t * 2.3) * 0.1
	end,
	look = 0.3, breath = 0.02, twitch = 0.2, sniff = 1,
}

-- claws scraping along the floor, one arm then the other
C.ClawDrag = {
	loop = true,
	pose = { spine = 0.55, neck1P = 0.2, drop = -0.03, eL = -0.1, eR = -0.1, cL = 0.9, cR = 0.9 },
	cycle = function(t, p)
		local ph = t * TAU / 2.4
		p.sL += 0.2 + 0.5 * math.max(0, math.sin(ph))
		p.sR += 0.2 + 0.5 * math.max(0, math.sin(ph + math.pi))
		p.wL += 0.3 * math.sin(ph)
		p.wR += 0.3 * math.sin(ph + math.pi)
	end,
	look = 0.6, breath = 0.03, twitch = 0.25,
}

C.Crawl = {
	loop = true,
	pose = CRAWL_BASE,
	cycle = function(t, p, rng)
		gait(t, p, 1.1, 1, rng)
	end,
	look = 0.7, breath = 0.02, twitch = 0.25, snaps = 0.06,
}

-- the same crawl, far too fast, jerky and uneven
C.CrawlFast = {
	loop = true,
	pose = CRAWL_BASE,
	cycle = function(t, p, rng)
		gait(t + math.noise(t * 2, 4.2) * 0.12, p, 0.55, 1.35, rng)
		p.neck2Y += math.noise(t * 5, 7.7) * 0.3
	end,
	look = 0.8, breath = 0.01, twitch = 0.5, snaps = 0.2,
}

-- creeping toward you, low, deliberate, head fixed on you
C.Approach = {
	loop = true,
	pose = { spine = 0.75, drop = -0.12, neck1P = 0.4, neck2P = 0.2, eL = 0.3, eR = 0.3, hL = 0.35, kL = 0.5, hR = 0.35, kR = 0.5, cL = 0.9, cR = 0.9, jaw = 0.08 },
	cycle = function(t, p)
		local ph = t * TAU / 2.8
		-- one slow reach at a time (a placed step, not a swing)
		p.sL += 0.9 + 0.35 * smooth(math.max(0, math.sin(ph)))
		p.sR += 0.9 + 0.35 * smooth(math.max(0, math.sin(ph + math.pi)))
		p.jaw += 0.12 * math.max(0, math.sin(t * 0.7)) ^ 4
	end,
	look = 1, breath = 0.03, twitch = 0.2, snaps = 0.03,
}

-- rears back and throws itself forward, claws splayed, mouth gaping
C.Lunge = {
	length = 0.55,
	showTeeth = true, -- (an attack: the mouth may open)
	keys = {
		{ 0.0, { spine = 0.5, sL = 0.6, sR = 0.6 } },
		{ 0.18, { spine = 0.2, sL = 2.2, sR = 2.3, eL = -0.6, eR = -0.6, jaw = 0.6, neck1P = 0.3 }, "out" },
		{ 0.38, { spine = 1.1, sL = 1.7, sR = 1.8, eL = 0.05, eR = 0.05, cL = -0.3, cR = -0.3, jaw = 1, fwd = 0.32, drop = -0.08 }, "snap" },
		{ 0.55, { spine = 1.1, sL = 1.7, sR = 1.8, eL = 0.05, eR = 0.05, cL = -0.3, cR = -0.3, jaw = 1, fwd = 0.32, drop = -0.08 } },
	},
	look = 1, breath = 0, twitch = 0.3,
}

-- THE JUMPSCARE, in four beats (when each lands: Anim.SCARE)
--  1 head first it surges at you, the shoulders and body dragged after it, the jaw parting
--  2 right in your face: the mouth opens slowly, then faster, the head tilting, a claw drawn
--    back; then it gathers itself, a fraction back...
--  3 ...and strikes: the last lunge, jaws at their widest, the claw slashing across, the body
--    following through
--  4 it holds on you, trembling, heaving, the mouth still gaping
-- (DigModel.animate moves the whole body toward you in the same beats)
local S = Anim.SCARE
C.Attack = {
	length = S.hold,
	exact = true, -- (no random speed: the camera, the sounds and the kill are timed to it)
	fadeIn = 0.06, -- (no slow blend: suddenly it is there)
	lockLook = true, -- (its eyes never leave you)
	showTeeth = true, -- (the only time its mouth opens)
	keys = {
		{ 0.0, { spine = 0.3, neck1P = -0.1, sL = 0.9, sR = 0.9 } },
		-- 1. the head leads...
		{ S.appear * 0.4, { spine = 0.35, neck1P = 0.55, neck2P = 0.4, headR = 0.12, jaw = 0.2, sL = 1.1, sR = 1.1, cL = 0.6, cR = 0.6 }, "snap" },
		-- ...the shoulders and body follow
		{ S.appear, { spine = 0.75, twist = 0.12, neck1P = 0.3, neck2P = 0.25, headR = -0.08, jaw = 0.35, sL = 1.7, sR = 1.9, eL = -0.5, eR = -0.5, cL = -0.2, cR = -0.2 }, "out" },
		-- 2. the mouth opens, slow and then faster; the claw goes back
		{ S.close, { spine = 0.8, twist = 0.05, neck1P = 0.25, neck2P = 0.3, headR = 0.3, jaw = 0.85, sL = 1.8, sR = 2.6, oR = 0.4, eR = -1.1, wR = 0.3, cL = -0.3, cR = -0.3 }, "in" },
		-- ...it gathers itself
		{ S.recoil, { spine = 0.6, twist = 0.15, neck1P = 0.05, neck2P = 0.2, headR = 0.38, jaw = 0.9, sL = 1.9, sR = 3.0, oR = 0.55, eR = -1.4, wR = 0.45, cL = -0.4, cR = -0.4 }, "smooth" },
		-- 3. strikes: jaws at their widest
		{ S.strike, { spine = 1.15, twist = -0.1, neck1P = 0.45, neck2P = 0.35, headR = 0.1, jaw = 1.2, sL = 2.1, sR = 3.0, oR = 0.55, eR = -1.4, wR = 0.45, cL = -0.4, cR = -0.4 }, "snap" },
		-- ...the claw slashes across, the body following through
		{ S.kill + 0.06, { spine = 1.2, twist = -0.35, roll = 0.15, neck1P = 0.4, neck2P = 0.3, headR = -0.25, jaw = 1.2, sL = 2.0, sR = 0.5, oR = -0.75, eR = -0.2, wR = -0.2, cL = -0.3, cR = 1.2 }, "snap" },
		-- 4. it holds on you
		{ S.kill + 0.35, { spine = 1.05, twist = -0.15, roll = 0.05, neck1P = 0.35, neck2P = 0.3, headR = -0.12, jaw = 1.1, sL = 2.0, sR = 0.7, oR = -0.5, eR = -0.3, wR = -0.1, cL = -0.2, cR = 1.0 }, "smooth" },
		{ S.hold, { spine = 1.0, twist = -0.1, neck1P = 0.3, neck2P = 0.3, headR = -0.18, jaw = 1.05, sL = 2.0, sR = 0.75, oR = -0.45, eR = -0.3, wR = -0.1, cL = -0.2, cR = 1.0 } },
	},
	-- while it holds you: the jaw trembling, the head never quite still, heaving breaths
	cycle = function(t, p)
		local hold = math.clamp((t - S.kill - 0.2) / 0.3, 0, 1)
		if hold > 0 then
			p.jaw += math.sin(t * 37) * 0.025 * hold
			p.headR += math.noise(t * 6, 1.7) * 0.08 * hold
			p.neck2P += math.noise(t * 5, 4.1) * 0.06 * hold
			p.spine += math.sin(t * 5.5) * 0.04 * hold
		end
	end,
	look = 1, breath = 0, twitch = 0.6,
}

-- standing tall, head sweeping from side to side, stopping to sniff
C.Search = {
	loop = true,
	pose = { spine = 0.1, neck1P = 0.2, neck2P = 0.1, sL = 0.2, sR = 0.2, cL = 0.6, cR = 0.6 },
	cycle = function(t, p, rng)
		-- turn to a new side every ~1.3 s, quickly, then hold
		local step = math.floor(t / 1.3)
		local u = math.clamp((t - step * 1.3) / 0.35, 0, 1)
		local from = math.noise(step - 1, 9.1) * 2.2
		local to = math.noise(step, 9.1) * 2.2
		p.neck1Y += (from + (to - from) * smooth(u)) * 0.5
		p.neck2Y += (from + (to - from) * smooth(u)) * 0.5
		p.neck2P += math.sin(t * 48) * 0.03 * (u >= 1 and 1 or 0) -- sniffs while holding still
	end,
	look = 0.15, breath = 0.04, twitch = 0.25, sniff = 0.5,
}

-- crouched low over something, head cocked near the ground, poking at it with a claw
C.Investigate = {
	loop = true,
	pose = { spine = 1.0, waist = 0.2, drop = -0.18, neck1P = -0.3, neck2P = 0.35, hL = 0.5, kL = 0.7, hR = 0.5, kR = 0.7, sL = 0.5, eL = 0.3, cL = 0.8 },
	cycle = function(t, p)
		local pulse = math.max(0, math.sin(t * TAU / 1.6)) ^ 3
		p.sR += 1.1 + 0.4 * pulse
		p.eR += 0.3
		p.cR += 1 - 0.6 * pulse
		p.headR += math.sin(t * 0.8) * 0.3
	end,
	look = 0.2, breath = 0.03, twitch = 0.2, sniff = 1,
}

-- digs itself back down, paws clawing in turns
C.Retreat = {
	length = 0.9,
	keys = {
		{ 0.0, { rise = 1, spine = 0.3, jaw = 0.2 } },
		{ 0.9, { rise = 0, spine = 0.9, neck1P = -0.7, jaw = 0.3 }, "in" },
	},
	cycle = function(t, p)
		p.sL += 1.4 + math.sin(t * 24) * 0.7
		p.sR += 1.4 + math.sin(t * 24 + math.pi) * 0.7
		p.eL += -0.6
		p.eR += -0.6
		p.cL += 1
		p.cR += 1
	end,
	look = 0, breath = 0, twitch = 0.2,
}

-- convulses, rears up, collapses forward and sinks half into the dirt
C.Death = {
	length = 2.6,
	keys = {
		{ 0.0, { spine = 0.3 } },
		{ 0.15, { spine = -0.3, neck1P = 0.6, jaw = 1, sL = 2.5, sR = 2.6, eL = -0.8, eR = -0.8 }, "snap" },
		{ 0.35, { spine = -0.2, roll = 0.4, twist = 0.5, headR = 0.6, neck1P = 0.5, jaw = 1, sL = 2.0, sR = 2.4, eL = -0.5, eR = -0.8 } },
		{ 0.55, { spine = -0.1, roll = -0.4, twist = -0.4, headR = -0.5, neck1P = 0.4, jaw = 0.9, sL = 1.0, sR = 2.0, eL = -0.2, eR = -0.6 } },
		{ 0.8, { spine = 0.9, roll = 0.2, neck1P = 0, jaw = 0.8, sL = 1.4, sR = 1.6, eL = 0.3, eR = 0.3 } },
		{ 1.2, { spine = 1.4, drop = -0.1, neck1P = -0.6, jaw = 0.7, sL = 2.0, sR = 1.6, eL = 0.9, eR = 0.9, cL = 1, cR = 1 }, "in" },
		{ 1.8, { spine = 1.5, drop = -0.2, roll = 0.3, neck1P = -0.3, jaw = 0.85, sL = 2.3, sR = 2.0, eL = 0.9, eR = 0.9, cL = 1.2, cR = 1.2, hL = 1.0, kL = 1.4, hR = 0.7, kR = 1.2 } },
		{ 2.6, { spine = 1.55, drop = -0.22, roll = 0.3, neck1P = -0.3, jaw = 0.85, sL = 2.3, sR = 2.0, eL = 0.9, eR = 0.9, cL = 1.2, cR = 1.2, hL = 1.0, kL = 1.4, hR = 0.7, kR = 1.2 } },
	},
	look = 0, breath = 0, twitch = 0.8,
}

-- (clips that only have a cycle start from their base pose)
for name, clip in pairs(C) do
	clip.name = name
	clip.base = copy(clip.pose or (clip.keys and clip.keys[1][2]) or {})
end

-- a clip's pose at time t (before any layers)
local function sampleClip(clip, t, rng)
	local p
	if clip.keys then
		local keys = clip.keys
		if t <= keys[1][1] then
			p = copy(keys[1][2])
		elseif t >= keys[#keys][1] then
			p = copy(keys[#keys][2])
		else
			for i = 1, #keys - 1 do
				local a, b = keys[i], keys[i + 1]
				if t <= b[1] then
					local u = (t - a[1]) / math.max(1e-3, b[1] - a[1])
					p = blend(a[2], b[2], EASE[b[3] or "smooth"](u))
					break
				end
			end
		end
	else
		p = copy(clip.base)
	end
	if clip.cycle then
		clip.cycle(t, p, rng)
	end
	return p
end

--// THE RIG ----------------------------------------------------------
local cache = setmetatable({}, { __mode = "k" })
local WRIST_TILT, CLAW_HOOK = 0.4, 0.9
local IS_CLIENT = game:GetService("RunService"):IsClient()
local DOWN = Vector3.new(0, -1, 0)

local function rigOf(model)
	local r = cache[model]
	if r then
		return r
	end
	r = { j = {}, claws = {}, mouth = {}, feelers = {}, hair = {}, root = model.PrimaryPart }
	for _, d in ipairs(model:GetDescendants()) do
		-- fur strands, grouped by the part they grow from, so they can sag with gravity
		if d:IsA("Beam") and d.Name:match("Hair") and d.Attachment0 and d.Attachment1 and d.Attachment1.Parent == d.Attachment0.Parent then
			local part = d.Attachment0.Parent
			local g = r.hair[part] or { strands = {} }
			r.hair[part] = g
			local off = d.Attachment1.Position - d.Attachment0.Position
			table.insert(g.strands, { a0 = d.Attachment0, a1 = d.Attachment1, dir = off.Unit, len = off.Magnitude })
		end
		if d:IsA("Motor6D") then
			r.j[d.Name] = d
			local side, n = d.Name:match("^Claw([LR])(%d)$")
			if side then
				table.insert(r.claws, { joint = d, side = side, n = tonumber(n) })
			end
		elseif d:IsA("Beam") and d.Name == "Feeler" then
			table.insert(r.feelers, { beam = d, c0 = d.CurveSize0, c1 = d.CurveSize1 })
		elseif d:IsA("BasePart") and (d:GetAttribute("Mouth") or d.Name:match("^Fang")) then
			table.insert(r.mouth, d)
		end
	end
	local head, maw = model:FindFirstChild("Head"), model:FindFirstChild("Maw")
	r.mouthOff = head and maw and head.CFrame:Inverse() * maw.CFrame or CFrame.new()
	r.animator = model:FindFirstChildWhichIsA("Animator", true)
	cache[model] = r
	return r
end
Anim.rigOf = rigOf

local function set(j, cf)
	if j then
		j.Transform = cf
	end
end

-- where Part1 of joint `j` ends up, given where its Part0 is
local function through(cf, j)
	return cf * j.C0 * j.Transform * j.C1:Inverse()
end

-- Puts the rig into pose `p` (any keys left out stay at rest). `feel` drives the nose
-- feelers. Returns { head = the head's frame, mouth = the middle of its mouth }.
function Anim.apply(model, rootCF, p, feel)
	local r = rigOf(model)
	if not r.root then
		return nil
	end
	local H = model:GetAttribute("Height") or 14
	local function v(k)
		local x = p[k]
		return x == nil and REST[k] or x
	end
	local rootAt = rootCF * CFrame.Angles(0, v("turn"), 0) * CFrame.new(0, -(1 - v("rise")) * H * 1.08 + v("drop") * H, -v("fwd") * H)
	r.root.CFrame = rootAt

	local j = r.j
	local waist, roll, twist = v("waist"), v("roll"), v("twist")
	set(j.Waist, CFrame.Angles(-waist, twist * 0.3, roll * 0.4))
	set(j.Spine, CFrame.Angles(-v("spine"), twist * 0.7, roll * 0.6))
	-- the legs hang from the pelvis: undo the pelvis tip so they only move when asked
	set(j.HipL, CFrame.Angles(waist + v("hL"), 0, 0))
	set(j.HipR, CFrame.Angles(waist + v("hR"), 0, 0))
	set(j.KneeL, CFrame.Angles(-v("kL"), 0, 0))
	set(j.KneeR, CFrame.Angles(-v("kR"), 0, 0))
	set(j.NeckLower, CFrame.Angles(v("neck1P"), v("neck1Y"), 0))
	set(j.NeckUpper, CFrame.Angles(v("neck2P"), v("neck2Y"), v("headR")))
	set(j.JawHinge, CFrame.Angles(-v("jaw"), 0, 0))
	set(j.ShoulderL, CFrame.Angles(v("sL"), 0, -v("oL")))
	set(j.ShoulderR, CFrame.Angles(v("sR"), 0, v("oR")))
	set(j.ElbowL, CFrame.Angles(v("eL"), 0, 0))
	set(j.ElbowR, CFrame.Angles(v("eR"), 0, 0))
	-- (+WRIST_TILT / +CLAW_HOOK: at rest the paws tip and the claws hook forward, clear of the floor)
	set(j.WristL, CFrame.Angles(v("wL") + WRIST_TILT, 0, 0))
	set(j.WristR, CFrame.Angles(v("wR") + WRIST_TILT, 0, 0))
	for _, c in ipairs(r.claws) do
		-- each claw curls a little differently (the outer ones lag)
		local curl = CLAW_HOOK + (c.side == "L" and v("cL") or v("cR")) * 0.6
		c.joint.Transform = CFrame.Angles(curl * (0.75 + 0.08 * c.n), 0, 0)
	end

	feel = feel or 0
	for i, f in ipairs(r.feelers) do
		f.beam.CurveSize0 = f.c0 + math.sin(feel * 9 + i * 1.7) * 0.22
		f.beam.CurveSize1 = f.c1 + math.cos(feel * 7 + i * 2.3) * 0.18
	end
	-- fur sags toward the ground (screen only; a part's strands are redone only once it has turned a bit)
	if IS_CLIENT and Anim.HAIR_SAG > 0 then
		for part, g in pairs(r.hair) do
			local look, up = part.CFrame.LookVector, part.CFrame.UpVector
			if not g.look or look:Dot(g.look) < 0.9995 or up:Dot(g.up) < 0.9995 then
				g.look, g.up = look, up
				local down = part.CFrame:VectorToObjectSpace(DOWN)
				for _, s in ipairs(g.strands) do
					s.a1.Position = s.a0.Position + s.dir:Lerp(down, Anim.HAIR_SAG).Unit * s.len
				end
			end
		end
	end

	local open = v("jaw") > 0.06
	for _, m in ipairs(r.mouth) do
		m.Transparency = open and 0 or 1
	end

	-- (the joints only move the parts next frame, so work the head out here)
	local head
	if j.Waist and j.Spine and j.NeckLower and j.NeckUpper then
		head = through(through(through(through(rootAt, j.Waist), j.Spine), j.NeckLower), j.NeckUpper)
	end
	return { head = head, mouth = head and (head * r.mouthOff).Position }
end

--// PLAYING CLIPS WITH LAYERS -------------------------------------------
local states = setmetatable({}, { __mode = "k" })

local function stateOf(model)
	local st = states[model]
	if not st then
		local seed = model:GetAttribute("Seed") or math.random() * 1000
		st = {
			rng = Random.new(math.floor(seed * 1000)),
			lookYaw = 0, lookPitch = 0, goalYaw = 0, goalPitch = 0, nextLook = 0,
			breathPhase = 0, twitches = {}, nextTwitch = 0,
			snap = nil, jawStretch = nil, sniffUntil = 0,
			lastNow = nil, event = nil,
		}
		states[model] = st
	end
	return st
end

local function startClip(st, name, t0, now, r)
	local clip = C[name] or C.Idle
	if st.clip then
		st.prev = { clip = st.clip, t0 = st.t0, speed = st.speed, amp = st.amp, track = st.track }
		st.fadeStart = now
	end
	local v = clip.exact and 0 or Anim.VARIATION
	st.clip = clip
	st.clipName = name
	st.t0 = t0
	st.speed = Anim.SPEED * (1 + st.rng:NextNumber(-v, v))
	st.amp = 1 + st.rng:NextNumber(-v, v)
	-- a custom animation for this clip?
	if st.prev and st.prev.track then
		st.prev.track:Stop(Anim.FADE)
	end
	st.track = nil
	local id = Anim.ANIMATION_IDS[name]
	if id and id ~= "" and r.animator then
		local a = Instance.new("Animation")
		a.AnimationId = id
		local ok, track = pcall(function()
			return r.animator:LoadAnimation(a)
		end)
		if ok and track then
			track.Looped = clip.loop == true
			track.Priority = Enum.AnimationPriority.Action
			track:Play(clip.fadeIn or Anim.FADE, 1, st.speed)
			st.track = track
		end
	end
end

local function clipPose(clip, t, speed, amp, rng)
	local length = clip.length
	local ct = t * speed
	if length and not clip.loop then
		ct = math.min(ct, length)
	end
	local p = sampleClip(clip, ct, rng)
	if amp ~= 1 then
		for _, k in ipairs(KEYS) do
			if not NO_SCALE[k] then
				p[k] = REST[k] + (p[k] - REST[k]) * amp
			end
		end
	end
	return p
end

-- Advances the animation of `model` to time `now` (workspace:GetServerTimeNow()).
--   clipName, t0: which clip and when it started (server time)
--   rootCF: where the creature stands; look: the point its head should track (or nil)
-- Returns { head, mouth } like Anim.apply.
function Anim.update(model, clipName, t0, now, rootCF, look)
	local r = rigOf(model)
	local st = stateOf(model)
	local dt = st.lastNow and math.clamp(now - st.lastNow, 0, 0.1) or 0
	st.lastNow = now
	if clipName ~= st.clipName or t0 ~= st.t0 then
		startClip(st, clipName, t0, now, r)
	end
	local clip = st.clip
	local rng = st.rng
	local t = now - st.t0

	-- 1. the clip, crossfaded from the last one
	local p = clipPose(clip, t, st.speed, st.amp, rng)
	if st.prev then
		local w = math.clamp((now - st.fadeStart) / (clip.fadeIn or Anim.FADE), 0, 1)
		if w >= 1 then
			st.prev = nil
		else
			local q = clipPose(st.prev.clip, now - st.prev.t0, st.prev.speed, st.prev.amp, rng)
			p = blend(q, p, smooth(w))
		end
	end
	local H = model:GetAttribute("Height") or 14

	-- 2. the head follows its target in sudden, irregular jumps
	local lookW = p.lookW >= 0 and p.lookW or (clip.look or 0)
	if look and lookW > 0 then
		local base = rootCF * CFrame.Angles(0, p.turn, 0)
		local rel = base:PointToObjectSpace(look)
		local flat = math.max(1, math.sqrt(rel.X * rel.X + rel.Z * rel.Z))
		-- (in sudden, irregular jumps; a clip with lockLook keeps its eyes fixed on you instead)
		local locked = clip.lockLook
		if locked or now >= st.nextLook then
			st.nextLook = now + rng:NextNumber(0.05, 0.35)
			st.goalYaw = math.clamp(math.atan2(-rel.X, -rel.Z), -1.5, 1.5) + (locked and 0 or rng:NextNumber(-0.08, 0.08))
			st.goalPitch = math.clamp(math.atan2(rel.Y - 0.8 * H, flat), -0.9, 0.6)
		end
		local k = 1 - math.exp(-dt * (locked and 40 or 22))
		st.lookYaw += (st.goalYaw - st.lookYaw) * k
		st.lookPitch += (st.goalPitch - st.lookPitch) * k
		p.neck1Y += st.lookYaw * 0.45 * lookW
		p.neck2Y += st.lookYaw * 0.55 * lookW
		p.neck1P += st.lookPitch * 0.4 * lookW
		p.neck2P += st.lookPitch * 0.6 * lookW
	end

	-- 3. now and then the head whips round to one side and holds there
	if not st.snap and (clip.snaps or 0) > 0 and rng:NextNumber() < clip.snaps * dt then
		st.snap = { t0 = now, yaw = (rng:NextNumber() < 0.5 and -1 or 1) * rng:NextNumber(0.8, 1.5), hold = rng:NextNumber(0.4, 0.9) }
	end
	if st.snap then
		local s = now - st.snap.t0
		local w
		if s < 0.07 then
			w = s / 0.07
		elseif s < 0.07 + st.snap.hold then
			w = 1
		else
			w = 1 - (s - 0.07 - st.snap.hold) / 0.25
		end
		if w <= 0 and s > 0.1 then
			st.snap = nil
		else
			p.neck2Y += st.snap.yaw * math.clamp(w, 0, 1)
			p.headR += st.snap.yaw * 0.25 * math.clamp(w, 0, 1)
		end
	end

	-- 4. breathing, at a rate that keeps drifting
	local breath = clip.breath or 0
	if breath > 0 then
		local rate = 0.35 * (1 + 0.35 * math.noise(now * 0.1, 3.3))
		st.breathPhase += dt * rate * TAU
		local b = math.sin(st.breathPhase)
		p.spine += b * breath
		p.sL += b * breath * 0.4
		p.sR += b * breath * 0.4
		p.neck1P -= b * breath * 0.3
		p.jaw += math.max(0, b) * breath * 0.15
	end

	-- 5. twitches: a sudden jerk of one body part that dies away
	local twitch = clip.twitch or 0
	if twitch > 0 and now >= st.nextTwitch then
		st.nextTwitch = now + -math.log(1 - rng:NextNumber()) / (twitch * 1.5) -- random gap, exponential
		local targets = { "headR", "neck2P", "neck2Y", "sL", "sR", "eL", "eR", "cL", "cR", "spine", "roll" }
		local key = targets[rng:NextInteger(1, #targets)]
		local size = (key == "spine" or key == "roll") and 0.1 or 0.35
		table.insert(st.twitches, { key = key, amount = rng:NextNumber(-size, size), t0 = now })
	end
	for i = #st.twitches, 1, -1 do
		local tw = st.twitches[i]
		local w = math.exp(-(now - tw.t0) * 6)
		if w < 0.02 then
			table.remove(st.twitches, i)
		else
			p[tw.key] += tw.amount * w
		end
	end

	-- 6. jaw stretches and sniffing (randomly, or when the server fires an event)
	local ev, evT0 = model:GetAttribute("Event"), model:GetAttribute("EventT0")
	if evT0 and evT0 ~= st.event then
		st.event = evT0
		if ev == "JawStretch" then
			st.jawStretch = evT0
		elseif ev == "Sniff" then
			st.sniffUntil = evT0 + 1.2
		elseif ev == "NeckSnap" then
			st.snap = { t0 = evT0, yaw = (rng:NextNumber() < 0.5 and -1 or 1) * rng:NextNumber(1.0, 1.5), hold = 0.6 }
		end
	end
	if not st.jawStretch and (clip.jawStretch or 0) > 0 and rng:NextNumber() < clip.jawStretch * dt then
		st.jawStretch = now
	end
	if st.jawStretch then
		local s = now - st.jawStretch
		local w = s < 0.7 and smooth(s / 0.7) or (s < 1.2 and 1 or 1 - (s - 1.2) / 0.6)
		if w <= 0 and s > 1 then
			st.jawStretch = nil
		else
			w = math.clamp(w, 0, 1)
			p.jaw = math.max(p.jaw, w)
			p.neck2P += 0.25 * w
			p.headR += 0.2 * w
		end
	end
	if (clip.sniff or 0) > 0 and now >= st.sniffUntil and rng:NextNumber() < (clip.sniff * 0.15) * dt then
		st.sniffUntil = now + rng:NextNumber(0.6, 1.4)
	end
	local sniffing = now < st.sniffUntil or (clip.sniff or 0) >= 1
	if sniffing then
		p.neck2P += math.sin(now * 55) * 0.035
	end

	-- the mouth stays shut, its teeth and fangs hidden, until the jumpscare (clips with showTeeth)
	if not clip.showTeeth then
		p.jaw = 0
	end

	local res = Anim.apply(model, rootCF, p, now * (sniffing and 4 or 1))
	return res
end

-- the length of a one-off clip in seconds at normal speed (nil for loops)
function Anim.length(name)
	local clip = C[name]
	return clip and not clip.loop and clip.length or nil
end

return Anim
