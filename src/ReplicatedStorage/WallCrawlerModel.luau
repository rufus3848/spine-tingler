--[[
	WallCrawlerModel: builds and poses the Wall Crawler's arm. Used only by WallCrawlerClient
	(every player's screen draws its own copy, so it moves smoothly with no network lag).

	The arm is a chain of short pale segments with knotted, swollen joints, a bony hand and
	four long fingers (three joints each) ending in black claws, plus a thumb.
	`pose` lays it out from the wall: the wrist sits `ext` studs out of the wall along `dir`;
	everything still inside the wall (behind its face) is hidden, so it looks like it comes
	straight through the stone.
]]

local WallCrawlerModel = {}

--// CONFIG (looks) ----------------------------------------------
WallCrawlerModel.SEGMENTS = 11 -- arm pieces behind the wrist
WallCrawlerModel.SEG_LEN = 1.7 -- studs each (so the arm is about 19 studs long)
WallCrawlerModel.HAND_LEN = 3.4 -- wrist to fingertips, fingers open
local WRIST_THICK, SHOULDER_THICK = 0.62, 1.25
local FINGER_LENGTHS = { 1.25, 1.05, 0.85 } -- each joint of the long fingers
local FINGER_THICK = 0.19
local SKIN = Color3.fromRGB(206, 203, 188) -- pale, bloodless
local ROT = Color3.fromRGB(118, 124, 104) -- grey-green decay
local BRUISE = Color3.fromRGB(92, 70, 78)
local NAIL = Color3.fromRGB(30, 26, 22)
local SKIN_VARIANT = "" -- optional MaterialService variant for the skin ("" = plain; PaleFleshSkin looked too pink)
--// END CONFIG --------------------------------------------------

local MaterialService = game:GetService("MaterialService")
local hasSkin = SKIN_VARIANT ~= "" and MaterialService:FindFirstChild(SKIN_VARIANT, true) ~= nil

local function part(arm, name, size, color, shape, material)
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	if hasSkin and not material then
		p.MaterialVariant = SKIN_VARIANT
	end
	if shape then
		p.Shape = shape
	end
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = true
	p.Transparency = 1
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = arm.model
	table.insert(arm.parts, p)
	table.insert(arm.cframes, CFrame.new())
	return p
end

function WallCrawlerModel.build(parent)
	local rng = Random.new()
	local arm = { parts = {}, cframes = {}, segs = {}, knobs = {}, fingers = {}, rots = {}, seed = rng:NextNumber(0, 100) }
	arm.model = Instance.new("Model")
	arm.model.Name = "WallCrawlerArm"

	local n = WallCrawlerModel.SEGMENTS
	for k = 1, n do
		local f = (k - 1) / (n - 1)
		local thick = WRIST_THICK + (SHOULDER_THICK - WRIST_THICK) * f
		local color = SKIN:Lerp(ROT, rng:NextNumber(0, 0.35) + f * 0.25)
		arm.segs[k] = { part = part(arm, "Arm", Vector3.new(WallCrawlerModel.SEG_LEN + 0.35, thick, thick), color, Enum.PartType.Cylinder), thick = thick }
	end
	-- swollen, knotted joints (one where an elbow should be, and more where there shouldn't)
	for _, k in ipairs({ 3, 6, 9 }) do
		local t = arm.segs[k].thick * 1.35
		table.insert(arm.knobs, { part = part(arm, "Knot", Vector3.new(t, t, t), SKIN:Lerp(BRUISE, 0.35), Enum.PartType.Ball), at = k })
	end
	-- patches of rot along the forearm
	for _ = 1, 5 do
		local k = rng:NextInteger(1, n - 2)
		local s = arm.segs[k].thick * rng:NextNumber(0.45, 0.7)
		table.insert(arm.rots, {
			part = part(arm, "Rot", Vector3.new(s, s * 0.5, s * 1.4), ROT:Lerp(BRUISE, rng:NextNumber(0, 0.6))),
			at = k,
			angle = rng:NextNumber(0, math.pi * 2),
			along = rng:NextNumber(-0.4, 0.4),
		})
	end

	-- the hand
	arm.palm = part(arm, "Palm", Vector3.new(1.3, 0.34, 1.45), SKIN:Lerp(ROT, 0.15))
	arm.wrist = part(arm, "Wrist", Vector3.new(0.85, 0.85, 0.85), SKIN:Lerp(BRUISE, 0.2), Enum.PartType.Ball)
	for i, x in ipairs({ -0.48, -0.16, 0.16, 0.48 }) do
		-- every finger is a little wrong: its own length, a crooked joint, splayed off at an angle
		local finger = {
			x = x,
			bones = {},
			yaw = rng:NextNumber(-0.12, 0.12),
			knuckle = part(arm, "Knuckle", Vector3.new(0.3, 0.3, 0.3), SKIN:Lerp(BRUISE, 0.3), Enum.PartType.Ball),
		}
		local scale = ((i == 2 or i == 3) and 1.08 or 0.92) * rng:NextNumber(0.88, 1.15)
		for j, len in ipairs(FINGER_LENGTHS) do
			local thick = FINGER_THICK * (1.15 - j * 0.12)
			finger.bones[j] = {
				part = part(arm, "Finger", Vector3.new(thick, thick, len * scale + 0.08), SKIN:Lerp(ROT, 0.1 * j)),
				len = len * scale,
				crook = rng:NextNumber(-0.25, 0.35),
				twist = rng:NextNumber(-0.18, 0.18),
			}
		end
		finger.claw = part(arm, "Claw", Vector3.new(0.13, 0.11, 0.55), NAIL, nil, Enum.Material.Slate)
		arm.fingers[i] = finger
	end
	arm.thumb = { bones = {}, x = 0.66 }
	for j, len in ipairs({ 0.75, 0.6 }) do
		arm.thumb.bones[j] = { part = part(arm, "Thumb", Vector3.new(0.21, 0.21, len + 0.08), SKIN:Lerp(ROT, 0.1)), len = len }
	end
	arm.thumb.claw = part(arm, "Claw", Vector3.new(0.12, 0.1, 0.42), NAIL, nil, Enum.Material.Slate)

	arm.model.Parent = parent
	return arm
end

-- Lays the arm out.
--   wallPos, wallNormal: the point on the wall it comes out of, and which way the wall faces
--   dir: the way the arm points; ext: how far the wrist is out of the wall along dir
--   grip: -0.3 = fingers splayed wide, 0 = open, 1 = clenched shut; t = time (for writhing)
--   wristAt: optional, put the wrist here instead (when it is holding someone)
function WallCrawlerModel.pose(arm, wallPos, wallNormal, dir, ext, grip, t, wristAt)
	local upHint = math.abs(dir.Y) > 0.95 and Vector3.new(1, 0, 0) or Vector3.new(0, 1, 0)
	local wrist = wristAt or (wallPos + dir * ext)
	local frame = CFrame.lookAt(wrist, wrist + dir, upHint)
	local right, up = frame.RightVector, frame.UpVector
	local i = 0
	local parts, cframes = arm.parts, arm.cframes
	local function set(p, cf, visible)
		i += 1
		cframes[i] = cf
		local want = visible and 0 or 1
		if p.Transparency ~= want then
			p.Transparency = want
		end
	end
	-- is a point out of the wall (in front of its face)?
	local function outside(pos, margin)
		return (pos - wallPos):Dot(wallNormal) > (margin or 0.1)
	end

	-- the arm: back from the wrist, along the way it came out (it bends where it leaves the wall)
	local points = { wrist }
	local s = arm.seed
	local behind = -dir
	for k = 1, #arm.segs do
		local prev = points[k]
		local d = (k - 1) * WallCrawlerModel.SEG_LEN
		-- once it's deep in the wall it just runs straight back into the stone
		local wob = (math.sin(t * 3.1 + k * 0.9 + s) * right + math.cos(t * 2.3 + k * 1.3 + s) * up) * 0.12 * math.min(k, 4)
		local p = wrist + behind * (d + WallCrawlerModel.SEG_LEN) + wob
		points[k + 1] = p
		local seg = arm.segs[k]
		local mid = (prev + p) / 2
		-- (a cylinder's length runs along its X axis)
		local cf = CFrame.lookAt(mid, p, upHint) * CFrame.Angles(0, math.rad(90), 0)
		-- (shown while its outer end is out of the wall, so it runs right into the stone with no gap)
		set(seg.part, cf, outside(prev, 0.25))
	end
	for _, knob in ipairs(arm.knobs) do
		local pos = points[knob.at]
		set(knob.part, CFrame.new(pos), outside(pos, 0.3))
	end
	for _, rot in ipairs(arm.rots) do
		local a, b = points[rot.at], points[rot.at + 1]
		local mid = a:Lerp(b, 0.5 + rot.along)
		local axis = CFrame.lookAt(mid, b, upHint) * CFrame.Angles(0, 0, rot.angle)
		local thick = arm.segs[rot.at].thick
		set(rot.part, axis * CFrame.new(0, thick * 0.42, 0), outside(mid, 0.3))
	end

	-- the hand (palm facing down / toward what it's reaching for)
	local twitch = math.sin(t * 17 + s) * 0.04
	local palmCF = frame * CFrame.new(0, 0, -0.75)
	set(arm.palm, palmCF, outside(palmCF.Position, 0.05))
	set(arm.wrist, frame, outside(wrist, 0.2))
	local spread = 0.32 * (1 - math.clamp(grip, 0, 1) * 0.75)
	local curl = -0.28 + grip * 1.15
	for idx, finger in ipairs(arm.fingers) do
		local cf = frame * CFrame.new(finger.x, 0, -1.45) * CFrame.Angles(0, -finger.x * spread * 1.6 + finger.yaw, 0)
		set(finger.knuckle, cf, outside(cf.Position, 0.05))
		for j, bone in ipairs(finger.bones) do
			cf = cf * CFrame.Angles(-(curl + twitch * idx) * (j == 1 and 0.8 or 1.1) - bone.crook * 0.5, bone.twist, 0)
			local partCF = cf * CFrame.new(0, 0, -bone.len / 2)
			set(bone.part, partCF, outside(partCF.Position, 0.05))
			cf = cf * CFrame.new(0, 0, -bone.len)
		end
		local clawCF = cf * CFrame.Angles(-0.35 - grip * 0.3, 0, 0) * CFrame.new(0, 0, -0.24)
		set(finger.claw, clawCF, outside(clawCF.Position, 0.05))
	end
	local tcf = frame * CFrame.new(arm.thumb.x, -0.05, -0.55) * CFrame.Angles(0, -0.9 + grip * 0.7, 0)
	for _, bone in ipairs(arm.thumb.bones) do
		tcf = tcf * CFrame.Angles(-(0.1 + grip * 0.6), 0, 0)
		local partCF = tcf * CFrame.new(0, 0, -bone.len / 2)
		set(bone.part, partCF, outside(partCF.Position, 0.05))
		tcf = tcf * CFrame.new(0, 0, -bone.len)
	end
	local thumbClaw = tcf * CFrame.Angles(-0.4, 0, 0) * CFrame.new(0, 0, -0.2)
	set(arm.thumb.claw, thumbClaw, outside(thumbClaw.Position, 0.05))

	workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	return frame
end

function WallCrawlerModel.destroy(arm)
	if arm and arm.model then
		arm.model:Destroy()
	end
end

return WallCrawlerModel
