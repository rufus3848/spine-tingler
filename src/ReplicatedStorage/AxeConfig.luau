--[[
	SPINETINGLER - The salvaged axe: timing, feel and what a swing hits (shared)
	------------------------------------------------------------
	ModuleScript in ReplicatedStorage. Read by:
	- SpinetinglerAxe (every player's screen): the first-person viewmodel, the swing animation on
	  every character holding an axe, the camera, and instant sounds for your own swings;
	- TombGenerator (server): builds the Tool, receives swings (the AxeSwing remote), decides what
	  each swing hit and applies it (planks here, ore through OreSystem's ServerStorage.OreAxe).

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
AxeConfig.VIEW_SLIDE = CFrame.new(0.3, -0.1, 0) * CFrame.Angles(0, 0, math.rad(-28)) -- added while sliding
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
--// END CONFIG --------------------------------------------------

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
function AxeConfig.findTarget(rootCF, barriers, deposits, hint)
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
end

return AxeConfig
