--[[
	AsperTricks: the small things. One function each; AsperClient runs one now and then, between the sightings and the visions.
	------------------------------------------------------------
	ModuleScript in ReplicatedStorage, client only. Same rules as AsperVisions (same `v`: see there): on one screen, untouchable, gone when it's
	over. They're shorter, nothing announces them, and nothing says who did it. To add one: a function here, its name in AsperConfig.TRICK.
	Also in v here:  v.behind(studs) > a place on the floor behind you      v.fx.turn = radians your head is turned by (+ = left)
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local A = require(script.Parent:WaitForChild("AsperSound"))
local CreatureRig = require(script.Parent:WaitForChild("CreatureRig"))
local player = Players.LocalPlayer

local T = {}
local UP = Vector3.yAxis

local function look()
	local l = workspace.CurrentCamera.CFrame.LookVector
	return Vector3.new(l.X, 0, l.Z).Unit
end
local function speed()
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	return root and (root.AssemblyLinearVelocity * Vector3.new(1, 0, 1)).Magnitude or 0
end

-- three knocks on the other side of the wall, beside you. You go on: so do they
function T.Knocks(v)
	local side = v.rng:NextNumber() < 0.5 and 1 or -1
	for i = 1, 3 do
		A.play("Knock3", v.eye() + look():Cross(UP) * side * 5 + look() * (2 * i - 2), { muffled = 0.25, volume = 0.8 + 0.3 * i })
		if not v.sleep(v.rng:NextNumber(1.9, 2.5)) then
			return
		end
	end
end

-- a child. It goes round you, and it's having a lovely time
function T.Laugh(v)
	local a = v.rng:NextNumber(0, 6.28)
	for i = 1, v.rng:NextInteger(3, 5) do
		a += v.rng:NextNumber(1.2, 2.4)
		A.play("Laugh", v.eye() + Vector3.new(math.cos(a), -0.3, math.sin(a)) * (17 - 3 * i), { volume = 0.8 + 0.15 * i, speed = 1 - 0.05 * i })
		if not v.sleep(v.rng:NextNumber(0.7, 1.5)) then
			return
		end
	end
end

-- something heavy, dragged along behind the stone, keeping up
function T.Drag(v)
	local side = look():Cross(UP) * (v.rng:NextNumber() < 0.5 and 7 or -7)
	A.play("Drag", v.eye() + side - UP * 3, { volume = 1.3, muffled = 0.2 })
	if v.sleep(3.4) then
		A.play("Growl", v.eye() + side - UP * 2, { volume = 0.9, muffled = 0.35 })
		v.sleep(2)
	end
end

-- your own steps behind you. You stop. They take two more
function T.Echo(v)
	local t0, side = os.clock(), 1
	while os.clock() - t0 < 5 do
		if speed() > 3 then
			A.play("Slap", v.behind(8) + UP * 0.3 + look():Cross(UP) * 0.5 * side, { volume = 1.1, speed = 0.9 })
			side = -side
		elseif os.clock() - t0 > 1.2 then
			break
		end
		if not v.sleep(0.55) then
			return
		end
	end
	for i = 1, 2 do
		A.play("Slap", v.behind(7 - 2.2 * i) + UP * 0.3, { volume = 1.4, speed = 0.85 })
		if not v.sleep(0.6) then
			return
		end
	end
	A.play("Breath", v.behind(2) + UP * 4.6, { volume = 1.3 })
	v.sleep(1.2)
end

-- small and quick on its hands and feet: past your ankles, from back to front, and nothing goes by
function T.Patter(v)
	local d, side = look(), look():Cross(UP) * (v.rng:NextNumber() < 0.5 and 1.6 or -1.6)
	local from = v.eye() - UP * 4.4 + side
	A.play("Skitter", from - d * 12, { volume = 1.8 })
	for i = 0, 11 do
		A.play("Slap", from + d * (i * 3 - 14), { volume = 1.2, speed = 1.45 })
		if not v.sleep(0.085) then
			return
		end
	end
	v.sleep(0.6)
	A.play("Mask", from + d * 20, { volume = 1.2 })
end

-- right in your ear, and your head comes round to it before you can stop it
function T.Ear(v)
	local side = v.rng:NextNumber() < 0.5 and 1 or -1
	A.play("Gasp", v.eye() - look():Cross(UP) * side * 1.2, { volume = 1.7 })
	v.startle(0.6)
	local t0 = os.clock()
	while v.sleep(0) and os.clock() - t0 < 1.7 do
		local t = os.clock() - t0
		v.fx.turn = side * 0.5 * math.min(1, t / 0.16) * (1 - math.clamp((t - 0.7) / 0.9, 0, 1))
	end
	v.fx.turn = 0
	A.play("Whisper", v.eye() - look():Cross(UP) * side * 1.2, { volume = 1.3 })
	v.sleep(1.5)
end

-- your light goes out. Something breathes in it, nearer each time. Your light comes on
function T.Out(v)
	v.fx.torch = 0
	A.play("Mask", nil, { volume = 0.8 })
	for i = 1, 3 do
		if not v.sleep(i == 1 and 0.8 or 0.95) then
			return
		end
		A.play(i == 3 and "Gasp" or "Breath", v.eye() + look() * (13 - 4 * i), { volume = 0.9 + 0.5 * i })
	end
	v.sleep(0.45)
	v.fx.torch = 1
	A.play("Tingle")
	v.startle(0.5)
	v.sleep(1)
end

-- your head is turned, slowly, to look behind you. There's nothing there: it has just gone round the other way
function T.Turned(v)
	local side = v.rng:NextNumber() < 0.5 and 1 or -1
	A.play("Scrape", v.behind(9) + UP * 2, { volume = 1.4 })
	local t0 = os.clock()
	while v.sleep(0) and os.clock() - t0 < 4.2 do
		local t = os.clock() - t0
		local k = math.clamp((t - 0.5) / 1.8, 0, 1) * (1 - math.clamp((t - 3.2) / 0.9, 0, 1))
		v.fx.turn, v.fx.drain = side * 1.9 * k * k * (3 - 2 * k), 0.35 * k
	end
	v.fx.turn, v.fx.drain = 0, 0
	A.play("Bones", v.eye() + look() * 5, { volume = 1.8 })
	v.sleep(0.8)
end

-- whispering, going round and round your head, faster and nearer, and off
function T.Round(v)
	local a, t0 = v.rng:NextNumber(0, 6.28), os.clock()
	for i = 1, 8 do
		a += 1.15
		A.play("Whisper", v.eye() + Vector3.new(math.cos(a), 0, math.sin(a)) * (7 - 0.7 * i), { volume = 0.7 + 0.08 * i, speed = 0.95 + 0.03 * i })
		v.fx.sway = 0.2 * i
		if not v.sleep(0.62 - 0.05 * i) or os.clock() - t0 > 5 then
			break
		end
	end
	v.fx.sway = 0
	A.play("KnockHit", v.eye() - look() * 3, { volume = 1.2 })
	v.sleep(0.5)
end

-- your light dips. For as long as it takes to dip, he's there
function T.Glimpse(v)
	local s = v.spot(9, 17, 30)
	if not s then
		return
	end
	v.fx.torch = 0
	if not v.sleep(0.3) then
		return
	end
	local rig = CreatureRig.new("Asper", v.box)
	local at, light = v.lamp(rig, 1.5, 12)
	local d = (v.eye() - s.pos) * Vector3.new(1, 0, 1)
	local cf = CFrame.lookAlong(s.pos, d.Magnitude > 0.1 and d.Unit or Vector3.zAxis)
	rig.gaze = v.eye()
	rig:play(({ "PoseStill", "PoseNeck", "Still", "Wrong" })[v.rng:NextInteger(1, 4)], { at = 0.6 })
	v.fx.torch = 1
	A.play("Appear", nil, { volume = 0.9 })
	v.startle(1)
	local t0 = os.clock()
	while os.clock() - t0 < 0.55 and v.on() do
		rig:step(math.min(0.1, RunService.RenderStepped:Wait()), cf)
		at.WorldPosition = rig:point("Head") + d.Unit * 1.8
	end
	light.Enabled = false
	v.fx.torch = 0
	rig:destroy()
	v.sleep(0.35)
	v.fx.torch = 1
	v.sleep(0.6)
end

return T
