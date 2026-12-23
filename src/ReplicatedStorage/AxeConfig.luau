--[[
	SPINETINGLER - The salvaged axe: timing, feel and what a swing hits (shared)
	------------------------------------------------------------
	ModuleScript in ReplicatedStorage. Read by:
	- SpinetinglerAxe (every player's screen): the first-person viewmodel, the swing animation on
	  every character holding an axe, the camera, and instant sounds for your own swings;
	- TombGenerator (server): builds the Tool, receives swings (the AxeSwing remote), decides what
	  each swing hit and applies it (planks here, ore through OreSystem's ServerStorage.OreAxe);
	- AxeBlock (server, ServerScriptService): the guard (BLOCK_*), asked by SpinetinglerRevive whenever
	  a player's health drops;
	- SpinetinglerSprint: no sprinting or sliding while blocking (BLOCK_WALK_SPEED).

	The server never trusts the client's timing or target: it rate-limits swings, finds the target
	itself with findTarget below (the client's hint is only accepted if it is in reach), and only
	then chops or mines.

	The model: ReplicatedStorage.ToolModels.SalvagedAxe (Blender, assets/SalvagedAxe). It holds
	GripRef (where the hand closes round the handle: Y up the shaft, -Z the way the edge faces),
	AxeBody + AxeGlow (the axe) and ViewHand + HandGlow (the first-person gloved hand). Without it the
	old part-built fire axe is used and there is no first-person hand.
]]

local AxeConfig = {}

--// CONFIG ------------------------------------------------------
-- Swing timing (seconds). The hit lands at WINDUP + STRIKE.
AxeConfig.WINDUP = 0.17 -- drawing the axe back over the shoulder
AxeConfig.STRIKE = 0.085 -- bringing it down
AxeConfig.RECOVER = 0.36 -- back to the ready pose
AxeConfig.COOLDOWN = 0.56 -- from one swing to the next (the client waits this long)
AxeConfig.SERVER_MIN_GAP = 0.45 -- the server refuses swings closer together than this

-- Reach (studs, flat distance from the body) and how much "in front" a target must be
AxeConfig.BARRIER_REACH = 16 -- (planks are big: the hitbox is in the middle of the doorway)
AxeConfig.ORE_REACH = 9
AxeConfig.COFFIN_REACH = 8 -- (from its middle; they are 8 long)
AxeConfig.FACING_DOT = 0.2 -- 1 = dead ahead, 0 = right beside you
AxeConfig.HINT_SLACK = 3 -- a prompt's own target may be this much further than REACH (E pressed at the edge of range)

-- The LEDs on the axe (and the glove's cuff): a dim cold glow that flares on every hit
AxeConfig.GLOW_COLOR = Color3.fromRGB(70, 230, 255)
AxeConfig.GLOW_IDLE = 0.55 -- 0..1 transparency of the glow at rest (higher = dimmer)
AxeConfig.GLOW_FLASH = 0.0
AxeConfig.VIEW_LIGHT = 0.7 -- the faint cyan the cuff LED throws on your glove in first person (0 = off)

-- First-person viewmodel: where the hand sits relative to the camera (studs: right, up, back)
-- (the shaft leans forward so the head sits up and to the right, the flat of the blade turned to you)
AxeConfig.VIEW_OFFSET = CFrame.new(1.0, -0.95, -1.6) * CFrame.Angles(math.rad(-34), math.rad(22), math.rad(-14))
AxeConfig.VIEW_SPRINT = CFrame.new(0.15, -0.25, 0.25) * CFrame.Angles(math.rad(-18), math.rad(18), math.rad(16)) -- added while sprinting
AxeConfig.VIEW_SWAY = 0.9 -- how much the axe lags behind when you turn
AxeConfig.VIEW_BOB = 1 -- how much it bounces with your steps
AxeConfig.EQUIP_TIME = 0.38 -- raising it into view when you equip it

-- Swing keyframes for the viewmodel: offsets from the ready pose (studs and radians).
-- p = position (right, up, back), r = rotation (pitch, yaw, roll). Pitch + tips the head backwards.
AxeConfig.VIEW_KEYS = {
	ready = { p = Vector3.new(0, 0, 0), r = Vector3.new(0, 0, 0) },
	windup = { p = Vector3.new(-0.15, 0.85, 0.55), r = Vector3.new(1.05, 0.2, 0.35) },
	strike = { p = Vector3.new(-0.65, -0.55, -0.9), r = Vector3.new(-1.45, -0.15, -0.25) },
}
-- On a hit, the axe stops dead (hit-stop) and kicks back: seconds, and how far
AxeConfig.HIT_STOP = 0.05
AxeConfig.HIT_RECOIL = 0.22

-- Camera during a swing (degrees): a lift while winding up, a sharp nod down into the strike
AxeConfig.CAM_WINDUP = Vector3.new(1.6, 0.4, -1.2)
AxeConfig.CAM_STRIKE = Vector3.new(-3.2, -0.6, 1.4)
AxeConfig.CAM_FOV_PUNCH = 3.5 -- the field of view narrows this much at the moment of the strike

-- Third person (what everyone else sees): extra joint rotation on top of the tool-holding pose (radians)
AxeConfig.BODY_KEYS = {
	ready = { shoulder = Vector3.new(0, 0, 0), elbow = Vector3.new(0, 0, 0), waist = Vector3.new(0, 0, 0) },
	windup = { shoulder = Vector3.new(1.9, 0, 0.35), elbow = Vector3.new(1.1, 0, 0), waist = Vector3.new(-0.12, 0.45, 0) },
	strike = { shoulder = Vector3.new(-0.95, 0, -0.1), elbow = Vector3.new(0.05, 0, 0), waist = Vector3.new(0.22, -0.3, 0) },
}

-- Sliding with the axe (first person). When a slide starts the axe whips up out of the sprint
-- carry and leans in across your view (the hazard-striped blade turned to you, clear of the
-- crosshair), held braced and chattering while you skid, then flicks back to the ready pose when
-- the slide ends. Offsets from the ready pose, like VIEW_KEYS (studs right/up/back, radians
-- pitch/yaw/roll).
AxeConfig.SLIDE_KEYS = {
	brace = { p = Vector3.new(-0.05, 0.25, 0), r = Vector3.new(0.1, -0.1, 0.45) },
	flick = { p = Vector3.new(0.05, 0.12, 0.05), r = Vector3.new(0.3, 0, -0.15) }, -- the top of the flick back
}
AxeConfig.SLIDE_IN = 0.17 -- seconds to drop into the brace (it overshoots a little and settles)
AxeConfig.SLIDE_OUT = 0.32 -- seconds to swing back up when the slide ends
AxeConfig.SLIDE_SHUDDER = 0.03 -- studs the axe chatters over the ground at full slide speed
AxeConfig.SLIDE_FULL_SPEED = 54 -- the speed that counts as "full" for the chatter (SpinetinglerSprint SLIDE_SPEED)
-- ...and your free left hand drops to the ground beside you as you go down, gloved knuckles skimming the
-- dirt (shuddering with it) until the slide ends, then it is pulled back out of view. SLIDE_HAND is where
-- that fist sits (camera space, like BLOCK_POSE: where its grip would be); it comes up from SLIDE_HAND_FROM.
AxeConfig.SLIDE_HAND = CFrame.new(-0.85, -0.8, -1.3) * CFrame.Angles(math.rad(10), math.rad(-25), math.rad(-80))
AxeConfig.SLIDE_HAND_FROM = Vector3.new(-0.35, -0.9, 0.5) -- (studs: out of view below and behind)
AxeConfig.SLIDE_HAND_IN = 0.14 -- seconds for the hand to reach the ground
AxeConfig.SLIDE_HAND_OUT = 0.22 -- seconds to pull it back out of view
AxeConfig.SLIDE_HAND_SHUDDER = 0.045 -- studs the knuckles bounce over the ground at full slide speed

-- Crouching with the axe (first person): a low, tucked carry, closer to your chest with the head tipped
-- forward, ready to come up. Dropping into the crouch dips the axe (it settles with a small overshoot),
-- standing up lifts it; crouch-walking turns the step bob into a slow, rolling creep.
-- Offsets from the ready pose, like SLIDE_KEYS.
AxeConfig.CROUCH_VIEW = { p = Vector3.new(-0.1, -0.15, 0.12), r = Vector3.new(-0.32, 0.2, 0.18) } -- (low, but kept up in your flashlight)
AxeConfig.CROUCH_SETTLE = { p = Vector3.new(0.02, -0.16, 0.03), r = Vector3.new(-0.12, 0, 0.06) } -- the dip at its deepest
AxeConfig.CROUCH_SETTLE_TIME = 0.34
AxeConfig.CROUCH_IN = 0.2 -- seconds (about) into the crouch carry
AxeConfig.CROUCH_OUT = 0.24 -- ...and back out of it
AxeConfig.CROUCH_CREEP = 0.06 -- radians the axe rolls side to side with each crouched step

-- What everyone else sees while you crouch or slide holding the axe: extra joint rotation on top of the
-- tool-holding pose (radians). Crouched: the axe arm drops and tucks the axe in low across the hips, the
-- free arm comes up in front as a guard. Sliding: the axe arm swings out and back for balance with the
-- head trailing, the free arm reaches back and down to the ground.
AxeConfig.BODY_CROUCH = {
	rightShoulder = Vector3.new(-0.55, 0, -0.2),
	rightElbow = Vector3.new(0.75, 0, 0),
	rightWrist = Vector3.new(0.35, 0, 0),
	leftShoulder = Vector3.new(0.85, 0, 0.3),
	leftElbow = Vector3.new(1.05, 0, 0),
}
AxeConfig.BODY_SLIDE = {
	rightShoulder = Vector3.new(-0.35, 0, 0.95),
	rightElbow = Vector3.new(0.45, 0, 0),
	rightWrist = Vector3.new(-1.05, 0, 0), -- (the head tipped back, trailing the slide)
	leftShoulder = Vector3.new(-0.75, 0, -0.45),
	leftElbow = Vector3.new(0.15, 0, 0),
}

-- Blocking: hold right click (L2 on a controller, the BLOCK button on a touch screen). The axe tips
-- over and turns in your fist as the handle slides down through your right hand, and your left hand
-- catches the head end: the handle braced across your body in both hands. A raised guard stops ONE blow
-- completely; the blow knocks the guard down and you can't raise it again for BLOCK_COOLDOWN.
-- The server decides (AxeBlock): the guard must have been up for BLOCK_RAISE before the blow lands.
AxeConfig.BLOCK_RAISE = 0.26 -- seconds from the ready pose to the guard (the catch is part of it)
AxeConfig.BLOCK_LOWER = 0.24 -- seconds to drop it back to the ready pose
AxeConfig.BLOCK_COOLDOWN = 3 -- seconds after a blocked blow before you can raise the guard again
AxeConfig.BLOCK_GRACE = 0.6 -- seconds after a block when the rest of the same attack can't hurt you
AxeConfig.BLOCK_MIN_HIT = 10 -- a drop smaller than this soon after another (bleeding, fire...) can't be blocked
AxeConfig.BLOCK_DOT_GAP = 1.0 -- ...where "soon" is this many seconds
AxeConfig.BLOCK_IGNORES = { Demon = true, Host = true, Asper = true } -- kill sequences an axe can't stop
AxeConfig.BLOCK_WALK_SPEED = 8 -- you shuffle while blocking (no sprinting or sliding)

-- The guard in first person. Where your right hand holds the axe (studs from the camera: right, up,
-- back; negative back = in front of you), which way the handle runs from that hand, and which way
-- the blade's edge faces. Your left hand closes round the handle BLOCK_LEFT_GRIP studs further up.
AxeConfig.BLOCK_HAND = Vector3.new(0.35, -0.62, -1.55)
AxeConfig.BLOCK_SHAFT = Vector3.new(-1, 0.24, -0.1)
AxeConfig.BLOCK_EDGE = Vector3.new(0.1, 1, 0.5)
AxeConfig.BLOCK_LEFT_GRIP = 1.45
AxeConfig.BLOCK_LEFT_TURN = 0 -- radians the left hand is turned round the handle
AxeConfig.BLOCK_HAND_SLIDE = 0.45 -- studs your right hand slides down the handle (towards the butt) on the way up
AxeConfig.BLOCK_FOREARM = Vector3.new(0, -0.5, 0.85) -- which way both forearms run from the handle in the guard (back and down, off the bottom of the screen)
AxeConfig.BLOCK_CATCH_K = 0.8 -- how far through the raise (0..1) your left hand catches the head end
-- the axe dropping into your left palm at the catch (studs at the peak, from the camera; radians in the hand)
AxeConfig.BLOCK_CATCH = { p = Vector3.new(-0.03, -0.08, 0.02), r = Vector3.new(0, 0, 0.1) }
AxeConfig.BLOCK_CATCH_TIME = 0.22
-- A blocked blow: the guard is driven back at you and shudders (studs/radians at the peak), the view
-- jolts (degrees), then the guard drops after BLOCK_IMPACT_HOLD
AxeConfig.BLOCK_IMPACT = { p = Vector3.new(0.05, -0.2, 0.45), r = Vector3.new(0.3, 0.05, 0.18) }
AxeConfig.BLOCK_IMPACT_TIME = 0.5
AxeConfig.BLOCK_IMPACT_HOLD = 0.22
AxeConfig.CAM_BLOCK_IMPACT = Vector3.new(2.6, 0.8, -2.2)
-- What everyone else sees: extra joint rotation while blocking (radians), and the shove of a blocked blow
AxeConfig.BLOCK_BODY = {
	rightShoulder = Vector3.new(1.05, 0.35, -0.55),
	rightElbow = Vector3.new(0.85, 0, 0),
	rightWrist = Vector3.new(0, 0, 1.35),
	leftShoulder = Vector3.new(1.3, -0.3, 0.6),
	leftElbow = Vector3.new(1.0, 0, 0),
	waist = Vector3.new(0.05, 0.25, 0),
}
AxeConfig.BLOCK_BODY_SHOVE = Vector3.new(-0.35, 0, 0) -- added to both shoulders when a blow is blocked
--// END CONFIG --------------------------------------------------

-- the guard's pose in camera space (where GripRef sits), from BLOCK_HAND / BLOCK_SHAFT / BLOCK_EDGE
do
	local y = AxeConfig.BLOCK_SHAFT.Unit
	local back = -AxeConfig.BLOCK_EDGE -- (GripRef's -Z is the edge)
	local z = (back - y * back:Dot(y)).Unit
	AxeConfig.BLOCK_POSE = CFrame.fromMatrix(AxeConfig.BLOCK_HAND, y:Cross(z), y, z)
	-- how far the axe turns inside your fists on the way up: the turn round the handle that points your
	-- forearms (the gloves' +Z) along BLOCK_FOREARM, so the hands tilt into the guard instead of spinning
	local w = AxeConfig.BLOCK_FOREARM.Unit
	AxeConfig.BLOCK_HAND_TWIST = math.atan2(AxeConfig.BLOCK_POSE.RightVector:Dot(w), AxeConfig.BLOCK_POSE.ZVector:Dot(w))
end

AxeConfig.IMPACT_AT = AxeConfig.WINDUP + AxeConfig.STRIKE
AxeConfig.TOTAL = AxeConfig.IMPACT_AT + AxeConfig.RECOVER

-- Where in the swing we are at `t` seconds after it began: "windup", "strike", "recover" or nil
-- (over), and how far through that stage (0..1).
function AxeConfig.stage(t)
	if t < 0 then
		return nil, 0
	elseif t < AxeConfig.WINDUP then
		return "windup", t / AxeConfig.WINDUP
	elseif t < AxeConfig.IMPACT_AT then
		return "strike", (t - AxeConfig.WINDUP) / AxeConfig.STRIKE
	elseif t < AxeConfig.TOTAL then
		return "recover", (t - AxeConfig.IMPACT_AT) / AxeConfig.RECOVER
	end
	return nil, 1
end

local function flatOffset(from, to)
	local d = to - from
	return Vector3.new(d.X, 0, d.Z)
end

-- What a swing from a body at `rootCF` hits. `barriers` = parts tagged PlankBarrier (their hitboxes),
-- `deposits` = models tagged OreDeposit. Returns ("barrier", part) / ("ore", model) / nil.
-- `hint` (optional): the thing the player pressed E on; taken if it is in reach even when not ahead.
function AxeConfig.findTarget(rootCF, barriers, deposits, hint, coffins)
	local pos = rootCF.Position
	local look = Vector3.new(rootCF.LookVector.X, 0, rootCF.LookVector.Z)
	look = look.Magnitude > 1e-3 and look.Unit or Vector3.new(0, 0, -1)
	local best, bestKind, bestScore = nil, nil, math.huge

	local function consider(kind, inst, at, reach)
		local flat = flatOffset(pos, at)
		local dist = flat.Magnitude
		if dist > reach + (inst == hint and AxeConfig.HINT_SLACK or 0) then
			return
		end
		local ahead = dist < 0.1 or look:Dot(flat.Unit) > AxeConfig.FACING_DOT
		if not ahead and inst ~= hint then
			return
		end
		-- closer and more straight ahead wins; the E-pressed one wins ties
		local score = dist - (dist > 0.1 and look:Dot(flat.Unit) * 2 or 0) - (inst == hint and 100 or 0)
		if score < bestScore then
			best, bestKind, bestScore = inst, kind, score
		end
	end

	for _, hb in ipairs(barriers) do
		if hb:IsA("BasePart") and hb.Parent then
			consider("barrier", hb, hb.Position, AxeConfig.BARRIER_REACH)
		end
	end
	for _, m in ipairs(deposits) do
		if m:IsA("Model") and m.Parent and (m:GetAttribute("Units") or 0) > 0 then
			local core = m:FindFirstChild("Ore") or m:FindFirstChild("Rock") or m.PrimaryPart
			local at = core and core.Position or m:GetPivot().Position
			consider("ore", m, at, AxeConfig.ORE_REACH)
		end
	end
	for _, m in ipairs(coffins or {}) do
		if m:IsA("Model") and m.Parent and m.PrimaryPart and m:GetAttribute("State") == "Locked" then
			consider("coffin", m, m.PrimaryPart.Position, AxeConfig.COFFIN_REACH)
		end
	end
	return bestKind, best
end

-- self-check (runs once when first required)
do
	assert(AxeConfig.IMPACT_AT < AxeConfig.COOLDOWN, "the hit must land before the next swing may start")
	assert(AxeConfig.SERVER_MIN_GAP < AxeConfig.COOLDOWN, "the server must allow the client's fastest swing rate")
	local s1 = AxeConfig.stage(0.01)
	local s2 = AxeConfig.stage(AxeConfig.WINDUP + 0.01)
	local s3 = AxeConfig.stage(AxeConfig.IMPACT_AT + 0.01)
	local s4 = AxeConfig.stage(AxeConfig.TOTAL + 0.01)
	assert(s1 == "windup" and s2 == "strike" and s3 == "recover" and s4 == nil, "swing stages")
	assert(AxeConfig.BLOCK_IMPACT_HOLD < AxeConfig.BLOCK_IMPACT_TIME, "the guard must drop before the impact is over")
	assert(AxeConfig.BLOCK_GRACE < AxeConfig.BLOCK_COOLDOWN, "a second guard must not start inside the first one's grace")
	local bp = AxeConfig.BLOCK_POSE
	assert(math.abs(bp.UpVector:Dot(AxeConfig.BLOCK_SHAFT.Unit) - 1) < 1e-4, "guard pose: the handle runs along GripRef Y")
	assert(AxeConfig.BLOCK_CATCH_K > 0 and AxeConfig.BLOCK_CATCH_K < 1, "the catch happens during the raise")
	assert(AxeConfig.CROUCH_IN > 0 and AxeConfig.CROUCH_OUT > 0 and AxeConfig.SLIDE_HAND_IN > 0 and AxeConfig.SLIDE_HAND_OUT > 0, "crouch/slide hand times must be > 0")
	local _, handTurn = (AxeConfig.VIEW_OFFSET.Rotation:Inverse() * bp.Rotation * CFrame.Angles(0, AxeConfig.BLOCK_HAND_TWIST, 0)):ToAxisAngle()
	assert(handTurn < math.rad(120), "guard pose: the right hand would have to spin to reach it")
end

return AxeConfig
