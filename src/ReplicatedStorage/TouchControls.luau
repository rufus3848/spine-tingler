--[[
	TouchControls (ModuleScript, ReplicatedStorage)

	The on-screen action buttons for phones and tablets: square buttons in a small grid at the top
	right, above the HUD and clear of Roblox's own jump button and thumbstick. Each feature adds its own button from its own script:

		local TouchControls = require(ReplicatedStorage.TouchControls)
		local b = TouchControls.add("Flash", {
			label = "FLASH",            -- text on the button
			slot = "flash",             -- where it sits (SLOTS below)
			hold = false,               -- true: onDown when pressed, onUp when let go (crouch, block)
			onDown = function() ... end,
			onUp = function() ... end,  -- (hold buttons only)
			visible = function() return true end, -- extra condition, checked a few times a second
		})
		b:setLabel("TEXT")   b:setActive(true)   -- (lit up, e.g. sprint switched on)

	Buttons only show while the player is mainly using touch (UserInputService.PreferredInput) and is
	actually playing (UIState.gameplay()), unless the button passes `anyState = true`.
	The look matches HorrorUI: sharp dark squares with a thin red edge (no rounded corners, no neon).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local HorrorUI = require(ReplicatedStorage:WaitForChild("HorrorUI"))
local UIState = require(ReplicatedStorage:WaitForChild("UIState"))

local TouchControls = {}

--// CONFIG ----------------------------------------------------------
-- Button centres, in pixels from the TOP-RIGHT corner on a large screen (shrunk on small ones):
-- three columns (x) and three rows (y), kept above the hotbar / vitals at the bottom right.
local COL = { -50, -130, -210 }
local ROW = { 86, 164, 242 }
local SLOTS = {
	flash = Vector2.new(COL[1], ROW[1]),
	sprint = Vector2.new(COL[1], ROW[2]),
	crouch = Vector2.new(COL[1], ROW[3]),
	mod1 = Vector2.new(COL[2], ROW[1]),
	block = Vector2.new(COL[2], ROW[2]),
	drop = Vector2.new(COL[2], ROW[3]),
	mod2 = Vector2.new(COL[3], ROW[1]),
	-- spare spots for later features
	extra1 = Vector2.new(COL[3], ROW[2]),
	extra2 = Vector2.new(COL[3], ROW[3]),
}
local SIZE = 70 -- button size on a large screen (pixels)
local SMALL_SCREEN = 500 -- below this (shortest side, pixels) everything shrinks
local SMALL_SCALE = 0.72
local IDLE_TRANSPARENCY = 0.35 -- background when not pressed
local C = HorrorUI.Colors

--// THE SCREEN ------------------------------------------------------
local player = Players.LocalPlayer
local gui -- the ScreenGui (made on first use)
local buttons = {} -- [id] = button table

local function screenScale()
	local cam = workspace.CurrentCamera
	local v = cam and cam.ViewportSize or Vector2.new(1280, 720)
	return math.min(v.X, v.Y) <= SMALL_SCREEN and SMALL_SCALE or 1
end

local function place(b)
	local s = screenScale()
	local at = SLOTS[b.slot] or SLOTS.extra1
	b.frame.Size = UDim2.fromOffset(SIZE * s, SIZE * s)
	b.frame.Position = UDim2.new(1, at.X * s, 0, at.Y * s)
end

local function touchMode()
	return UserInputService.PreferredInput == Enum.PreferredInput.Touch
end

local function refresh()
	local touch = touchMode()
	for _, b in pairs(buttons) do
		local show = touch and (b.anyState or UIState.gameplay())
		if show and b.visible then
			local ok, v = pcall(b.visible)
			show = ok and v == true
		end
		if not show and b.down then
			b.down = false
			if b.hold and b.onUp then
				task.spawn(b.onUp)
			end
		end
		b.frame.Visible = show
	end
end

local function ensureGui()
	if gui and gui.Parent then
		return gui
	end
	local pg = player:WaitForChild("PlayerGui")
	local old = pg:FindFirstChild("SpinetinglerTouch")
	if old then
		old:Destroy()
	end
	gui = Instance.new("ScreenGui")
	gui.Name = "SpinetinglerTouch"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 6
	gui.Parent = pg
	return gui
end

local function paint(b)
	local lit = b.active or b.down
	b.frame.BackgroundColor3 = lit and C.crimson or C.black
	b.frame.BackgroundTransparency = lit and 0.1 or IDLE_TRANSPARENCY
	b.stroke.Color = lit and C.bloodBright or C.blood
end

--// ADDING BUTTONS --------------------------------------------------
function TouchControls.add(id, def)
	ensureGui()
	if buttons[id] then
		buttons[id].frame:Destroy()
	end
	local frame = Instance.new("TextButton")
	frame.Name = id
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.AutoButtonColor = false
	frame.BorderSizePixel = 0
	frame.Text = ""
	frame.Selectable = false
	frame.Visible = false
	frame.Parent = gui
	local stroke = HorrorUI.stroke(frame, C.blood, 1.5)
	local text = Instance.new("TextLabel")
	text.BackgroundTransparency = 1
	text.Size = UDim2.fromScale(0.86, 0.5)
	text.Position = UDim2.fromScale(0.07, 0.25)
	text.FontFace = HorrorUI.Fonts.button
	text.TextScaled = true
	text.TextColor3 = C.text
	text.Text = def.label or id
	text.Parent = frame

	local b = {
		frame = frame,
		stroke = stroke,
		text = text,
		slot = def.slot,
		hold = def.hold == true,
		onDown = def.onDown,
		onUp = def.onUp,
		visible = def.visible,
		anyState = def.anyState == true,
		active = false,
		down = false,
	}
	function b:setLabel(t)
		text.Text = t
	end
	function b:setActive(on)
		b.active = on == true
		paint(b)
	end
	function b:destroy()
		buttons[id] = nil
		frame:Destroy()
	end

	frame.InputBegan:Connect(function(input)
		if input.UserInputType ~= Enum.UserInputType.Touch and input.UserInputType ~= Enum.UserInputType.MouseButton1 then
			return
		end
		if b.down then
			return
		end
		b.down = true
		paint(b)
		if b.onDown then
			task.spawn(b.onDown)
		end
		if not b.hold then
			task.delay(0.12, function()
				b.down = false
				paint(b)
			end)
		end
	end)
	frame.InputEnded:Connect(function(input)
		if input.UserInputType ~= Enum.UserInputType.Touch and input.UserInputType ~= Enum.UserInputType.MouseButton1 then
			return
		end
		if b.hold and b.down then
			b.down = false
			paint(b)
			if b.onUp then
				task.spawn(b.onUp)
			end
		end
	end)

	buttons[id] = b
	place(b)
	paint(b)
	refresh()
	return b
end

--// KEEPING THEM UP TO DATE -----------------------------------------
local started = false
local function start()
	if started then
		return
	end
	started = true
	local acc = 0
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc >= 0.1 then
			acc = 0
			refresh()
		end
	end)
	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(refresh)
	local function watchCam()
		local cam = workspace.CurrentCamera
		if cam then
			cam:GetPropertyChangedSignal("ViewportSize"):Connect(function()
				for _, b in pairs(buttons) do
					place(b)
				end
			end)
		end
	end
	watchCam()
	workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(watchCam)
end
start()

-- true when the player is mainly using touch (for scripts that change their own hints)
TouchControls.isTouch = touchMode

return TouchControls
