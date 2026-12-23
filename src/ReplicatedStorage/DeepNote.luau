--[[
	DeepNote: the scrap of paper, held up in front of your eyes.
	------------------------------------------------------------
	ModuleScript in ReplicatedStorage, client only. AsperAI (server) leaves the paper lying somewhere and says who picked it up; AsperClient
	calls show(). The paper is the real one (ReplicatedStorage.DeepKit.Note, assets/DeepCatacombs/source/note.py), lit by a little of
	your own torch thrown back off your chest, turning slightly with your hand and as you look about. The world behind it goes soft but doesn't stop:
	you can walk, and you can be found. E, a click, a tap or B puts it away; so does going down.
]]

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local DeepSound = require(script.Parent:WaitForChild("DeepSound"))
local HorrorUI = require(script.Parent:WaitForChild("HorrorUI"))
local make = HorrorUI.make

--// CONFIG ------------------------------------------------------
local HELD = CFrame.new(0.02, -0.05, -1.32) * CFrame.Angles(math.rad(-7), math.rad(4), math.rad(-2.2)) -- from your eyes
local LOWERED = CFrame.new(0.35, -1.5, -0.9) * CFrame.Angles(math.rad(-60), math.rad(18), math.rad(14)) -- where your hand comes up from
local RISE, FALL = 0.7, 0.4 -- seconds
local LIGHT = 0.85
local SOUNDS = { -- real paper { id, level, speed }
	up = { { 9125722939, 0.3, 0.95 }, { 9125723700, 0.26, 0.95, at = 0.35 } }, -- lifted off the stone, opened out
	turn = { { 9125723307, 0.12, 0.95 }, { 9125722099, 0.12, 0.95 } },
	away = { 9117231544, 0.22, 0.95 }, -- folded
}
--// END CONFIG --------------------------------------------------

local DeepNote = {}
local rng = Random.new()
local held -- { close() }

local function ease(t)
	t = math.clamp(t, 0, 1)
	return 1 - (1 - t) ^ 3
end

function DeepNote.close()
	if held then
		held.close()
	end
end

function DeepNote.show()
	local kit = ReplicatedStorage:FindFirstChild("DeepKit")
	local template = kit and kit:FindFirstChild("Note")
	if held or not template then
		return
	end
	local player = Players.LocalPlayer
	local paper = template:Clone()
	paper.Name = "HeldNote"
	paper.Anchored, paper.CanCollide, paper.CanQuery, paper.CanTouch, paper.CastShadow = true, false, false, false, false
	local lamp = make("Attachment", { Position = Vector3.new(0.25, 0.55, -0.9) }, paper)
	local light = make("PointLight", { Brightness = 0, Range = 2.6, Color = Color3.fromRGB(255, 240, 214), Shadows = false }, lamp)
	local soft = make("DepthOfFieldEffect", { Name = "NoteFocus", FocusDistance = 1.3, InFocusRadius = 0.7, NearIntensity = 0, FarIntensity = 0 }, Lighting)
	local gui = make("ScreenGui", { Name = "NoteHint", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 12 }, player:WaitForChild("PlayerGui"))
	local pref = UserInputService.PreferredInput
	local hint = HorrorUI.label(gui, pref == Enum.PreferredInput.Touch and "TAP TO PUT IT AWAY" or pref == Enum.PreferredInput.Gamepad and "[B]  PUT IT AWAY" or "[E]  PUT IT AWAY", HorrorUI.Fonts.tech, 14, HorrorUI.Colors.muted, {
		AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 0.835, 0), Size = UDim2.fromOffset(320, 20), TextXAlignment = Enum.TextXAlignment.Center, TextTransparency = 1,
	})
	HorrorUI.autoScale(hint, 1080, 0.7, 1.4)
	paper.Parent = workspace
	for _, take in SOUNDS.up do
		DeepSound.play(take)
	end

	local t0, leaving, lag = os.clock(), nil, workspace.CurrentCamera.CFrame.Rotation
	local turnAt = t0 + rng:NextNumber(3, 6)
	local pressed
	local me = {}
	held = me
	function me.close()
		if not leaving then
			leaving = os.clock()
			DeepSound.play(SOUNDS.away)
		end
	end
	pressed = UserInputService.InputBegan:Connect(function(input)
		if os.clock() - t0 < 0.6 then
			return -- (the press that picked it up)
		end
		if input.KeyCode == Enum.KeyCode.E or input.KeyCode == Enum.KeyCode.ButtonB or input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			me.close()
		end
	end)
	RunService:BindToRenderStep("DeepNote", Enum.RenderPriority.Last.Value + 5, function(dt) -- (after everything that moves the camera)
		local t = os.clock()
		local char = player.Character
		if not char or char:GetAttribute("Downed") or not paper.Parent then
			leaving = leaving or t
		end
		local k = ease((t - t0) / RISE) * (leaving and 1 - ease((t - leaving) / FALL) or 1)
		if leaving and t - leaving > FALL or not paper.Parent then
			RunService:UnbindFromRenderStep("DeepNote")
			pressed:Disconnect()
			paper:Destroy()
			soft:Destroy()
			gui:Destroy()
			held = nil
			return
		end
		local cam = workspace.CurrentCamera.CFrame
		-- the hand comes after the eyes, and is never quite still
		lag = lag:Lerp(cam.Rotation, 1 - math.exp(-11 * dt))
		local drag = cam.Rotation:ToObjectSpace(lag)
		local sway = CFrame.new(math.noise(t * 0.7, 1) * 0.02, math.noise(t * 0.6, 5) * 0.022, 0) * CFrame.Angles(math.noise(t * 0.5, 9) * 0.05, math.noise(t * 0.45, 13) * 0.07, math.noise(t * 0.4, 17) * 0.03)
		paper.CFrame = cam * CFrame.identity:Lerp(drag, 0.35) * LOWERED:Lerp(HELD, k) * sway * CFrame.Angles(0, math.pi, 0)
		light.Brightness = LIGHT * k
		soft.FarIntensity = 0.55 * k
		hint.TextTransparency = 1 - 0.75 * k * math.clamp((t - t0 - 1.4) / 0.8, 0, 1)
		if t > turnAt and not leaving then
			turnAt = t + rng:NextNumber(4, 9)
			DeepSound.play(SOUNDS.turn[rng:NextInteger(1, #SOUNDS.turn)])
		end
	end)
end

return DeepNote
