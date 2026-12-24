--[[
	WarningText: a few scratched words across your screen, flickering, redrawn by hand each time ("RUN AWAY", "DONT MOVE")
	------------------------------------------------------------
	ModuleScript in ReplicatedStorage (client only). Used by WarningClient (every creature about to attack) and WatcherClient.

	WarningText.flicker("RUN AWAY", 0.25)          -- on screen for this long from now; call it again to keep it there
	WarningText.flicker("DONT MOVE", 0.12, true)   -- true = the violent one: bigger, faster, thrown about, over everything else

	The letters are strokes (GLYPHS), not a font or a picture: a thick white one with black scribbled over it. A new word only needs
	its letters in there.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local WarningText = {}

--// CONFIG ------------------------------------------------------
-- rate = redraws a second; gone = how often a redraw is nothing at all (the flicker); width = share of the screen; y = how far down it
-- sits; shake = how far it's thrown (share of its own height); tilt = degrees; grow = how much bigger or smaller it jumps
local CALM = { rate = 11, gone = 0.24, width = 0.6, y = 0.2, shake = 0.03, tilt = 1.2, grow = 0.02 }
local WILD = { rate = 24, gone = 0.36, width = 0.78, y = 0.24, shake = 0.16, tilt = 4.5, grow = 0.13 }
local WHITE, BLACK = Color3.new(1, 1, 1), Color3.new(0, 0, 0)
local EDGE = 0.2 -- how thick the white is (share of a letter's height)
local PEN = { 0.02, 0.05 } -- the black lines, thinnest to thickest
local SCRIBBLES = 8 -- black lines over each stroke
local DRAWINGS = 4 -- different drawings of each word it flips between

-- { width, stroke, stroke... }, each stroke = x, y, x, y... (0-1, from the top left; more than two points make a curve)
local GLYPHS = {
	A = { 0.56, { 0.28, 0, 0, 1 }, { 0.28, 0, 0.56, 1 }, { 0.08, 0.66, 0.5, 0.6 } },
	D = { 0.54, { 0.05, 0, 0.03, 1 }, { 0, 0.03, 0.36, 0.16, 0.52, 0.48, 0.36, 0.83, 0, 0.98 } },
	E = { 0.46, { 0.05, 0, 0.03, 1 }, { 0.03, 0.03, 0.45, 0 }, { 0.04, 0.5, 0.38, 0.46 }, { 0.02, 0.98, 0.46, 0.94 } },
	M = { 0.7, { 0.04, 0.02, 0, 1 }, { 0.04, 0.02, 0.35, 0.62 }, { 0.65, 0, 0.35, 0.62 }, { 0.65, 0, 0.7, 1 } },
	N = { 0.52, { 0.04, 0.02, 0.02, 1 }, { 0.04, 0.02, 0.48, 0.96 }, { 0.5, 0, 0.48, 0.96 } },
	O = { 0.56, { 0.32, 0, 0.08, 0.16, 0, 0.5, 0.08, 0.86, 0.3, 0.98, 0.5, 0.78, 0.56, 0.42, 0.46, 0.1, 0.24, 0.01 } },
	R = { 0.54, { 0.05, 0, 0.03, 1 }, { 0, 0.04, 0.34, 0.04, 0.48, 0.24, 0.34, 0.46, 0.04, 0.54 }, { 0.06, 0.52, 0.54, 0.98 } },
	T = { 0.56, { 0, 0.04, 0.56, 0 }, { 0.29, 0.02, 0.26, 1 } },
	U = { 0.52, { 0.02, 0, 0.04, 0.68, 0.22, 0.97, 0.44, 0.78, 0.52, 0.02 } },
	V = { 0.54, { 0, 0, 0.25, 0.98 }, { 0.54, 0.02, 0.25, 0.98 } },
	W = { 0.78, { 0, 0, 0.18, 0.96 }, { 0.39, 0.3, 0.18, 0.96 }, { 0.39, 0.3, 0.58, 0.96 }, { 0.78, 0, 0.58, 0.96 } },
	Y = { 0.54, { 0, 0, 0.28, 0.48 }, { 0.54, 0, 0.22, 1 } },
}
local GAP, SPACE, MARGIN = 0.17, 0.36, 0.18 -- between letters, between words, round the edge (shares of a letter's height)
--// END CONFIG --------------------------------------------------

local rng = Random.new()
local gui
local words = {} -- [text] = { aspect, drawings = { { frame, lines = { { path, thickness } } } } }
local on -- { word, look, untilAt, nextAt, wild }

local function wobble(by)
	return rng:NextNumber(-by, by)
end

local function draw(text, total)
	local frame = Instance.new("Frame")
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.BackgroundTransparency = 1
	frame.Visible = false
	frame.Parent = gui
	local lines = {}
	local high = 1 + MARGIN * 2
	local function line(points, thickness, color, z)
		local curve = {}
		for i, p in points do
			local from, to = points[math.max(1, i - 1)], points[math.min(#points, i + 1)]
			local t = (to - from) / (i > 1 and i < #points and 6 or 3) -- (a smooth curve through every point)
			curve[i] = Path2DControlPoint.new(UDim2.fromScale(p.X / total, p.Y / high), UDim2.fromScale(-t.X / total, -t.Y / high), UDim2.fromScale(t.X / total, t.Y / high))
		end
		local path = Instance.new("Path2D")
		path.Color3, path.ZIndex = color, z
		path.Parent = frame
		path:SetControlPoints(curve)
		table.insert(lines, { path, thickness })
	end
	local x = MARGIN
	for i = 1, #text do
		local glyph = GLYPHS[text:sub(i, i)]
		if glyph then
			local drop, size, lean = wobble(0.05), rng:NextNumber(0.92, 1.08), wobble(0.06) -- (no two letters sit quite level)
			for s = 2, #glyph do
				local stroke = glyph[s]
				-- the stroke by an unsteady hand, `over` past its ends
				local function trace(by, over)
					local points = {}
					for p = 1, #stroke - 1, 2 do
						table.insert(points, Vector2.new(x + stroke[p] * size + (0.5 - stroke[p + 1]) * lean + wobble(by), MARGIN + drop + stroke[p + 1] * size + wobble(by)))
					end
					if #points == 2 then
						table.insert(points, 2, points[1]:Lerp(points[2], 0.5) + Vector2.new(wobble(by), wobble(by)))
					end
					local n = #points
					local first, last = (points[1] - points[2]).Unit * over, (points[n] - points[n - 1]).Unit * over
					points[1] += first
					points[n] += last
					return points
				end
				line(trace(0.008, 0.075), EDGE, WHITE, 1)
				for _ = 1, SCRIBBLES do
					line(trace(0.045, wobble(0.03)), rng:NextNumber(PEN[1], PEN[2]), BLACK, 2)
				end
			end
			x += glyph[1] + GAP
		else
			x += SPACE
		end
	end
	return { frame = frame, lines = lines }
end

local function prepare(text)
	if words[text] then
		return words[text]
	end
	if not gui then
		gui = Instance.new("ScreenGui")
		gui.Name = "WarningText"
		gui.IgnoreGuiInset, gui.ResetOnSpawn = true, false
		gui.DisplayOrder = 505 -- (over the Watcher's black, 501; under the death screens)
		gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	end
	local total = MARGIN * 2 - GAP
	for i = 1, #text do
		local glyph = GLYPHS[text:sub(i, i)]
		assert(glyph or text:sub(i, i) == " ", "WarningText has no letter " .. text:sub(i, i))
		total += glyph and glyph[1] + GAP or SPACE
	end
	local word = { aspect = total / (1 + MARGIN * 2), drawings = {} }
	for i = 1, DRAWINGS do
		word.drawings[i] = draw(text, total)
	end
	words[text] = word
	return word
end

local function hide(word)
	for _, d in word.drawings do
		d.frame.Visible = false
	end
end

local function step()
	local now = os.clock()
	if now >= on.untilAt then
		hide(on.word)
		on = nil
		RunService:UnbindFromRenderStep("WarningText")
		return
	elseif now < on.nextAt then
		return
	end
	local look, word = on.look, on.word
	on.nextAt = now + rng:NextNumber(0.6, 1.4) / look.rate
	hide(word)
	-- (never nothing twice running: it has to be readable)
	on.blank = not on.blank and rng:NextNumber() < look.gone
	if on.blank then
		return
	end
	on.last = (on.last + rng:NextInteger(1, DRAWINGS - 1) - 1) % DRAWINGS + 1 -- (never the same drawing twice running)
	local d = word.drawings[on.last]
	local screen = gui.AbsoluteSize
	local wide = math.min(screen.X * look.width, screen.Y * 1.5) * (1 + wobble(look.grow))
	local tall = wide / word.aspect
	d.frame.Size = UDim2.fromOffset(wide, tall)
	d.frame.Position = UDim2.new(0.5, wobble(look.shake) * tall, look.y, wobble(look.shake) * tall)
	d.frame.Rotation = wobble(look.tilt)
	if d.tall ~= tall then
		d.tall = tall
		for _, l in d.lines do
			l[1].Thickness = math.max(1, l[2] * tall / (1 + MARGIN * 2))
		end
	end
	d.frame.Visible = true
end

function WarningText.flicker(text, seconds, wild)
	local now = os.clock()
	if on and on.wild and not wild and now < on.untilAt then
		return
	end
	local word = prepare(text)
	if not on or on.word ~= word then
		if on then
			hide(on.word)
		else
			RunService:BindToRenderStep("WarningText", Enum.RenderPriority.Last.Value, step)
		end
		on = { word = word, look = wild and WILD or CALM, nextAt = 0, wild = wild, last = 1, blank = true }
	end
	on.untilAt = now + seconds
end

-- drawn ahead of time: several hundred strokes in the middle of a scare would stutter
prepare("RUN AWAY")
prepare("DONT MOVE")

return WarningText
