--[[
	WarningText: a few scratched words across your screen, made of television static, with the hiss of it building up behind them
	------------------------------------------------------------
	ModuleScript in ReplicatedStorage (client only). Used by WarningClient (every creature about to attack) and WatcherClient.

	WarningText.flicker("RUN AWAY", 0.25)          -- on screen for this long from now; call it again to keep it there
	WarningText.flicker("DONT MOVE", 0.12, true)   -- true = the violent one: bigger, faster, thrown about, over everything else

	The letters are strokes (GLYPHS), not a font or a picture: scratched into a small image, a thick white line with black scribbled over
	it, then broken up into specks, with bands that drop out and tear sideways. A new word only needs its letters in there.
	The hiss is a real recording. It gets louder for as long as the words stay, and is cut off with them.
]]

local AssetService = game:GetService("AssetService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local WarningText = {}

--// CONFIG ------------------------------------------------------
-- rate = how often the letters jump (a second); gone = how often a jump is nothing at all (the flicker); width = share of the screen; y = how
-- far down it sits; shake = how far it's thrown (share of its own height); tilt = degrees; grow = how much bigger or smaller it jumps
-- faint = how see-through it is, strongest to weakest (0 = solid, 1 = nothing)
-- loud = the static at its loudest; rise = seconds it takes to get there
local CALM = { rate = 11, gone = 0.24, width = 0.6, y = 0.2, shake = 0.03, tilt = 1.2, grow = 0.02, faint = { 0.1, 0.5 }, loud = 1, rise = 2.5 }
local WILD = { rate = 24, gone = 0.36, width = 0.78, y = 0.24, shake = 0.16, tilt = 4.5, grow = 0.13, faint = { 0.2, 0.62 }, loud = 1.4, rise = 4 }
local STATIC = { id = "rbxassetid://9126097283", from = 1, to = 6.7 } -- a television with no signal (Pro Sound Effects), the steady part
local CUT = 0.1 -- seconds the static takes to die once the words are gone
local SNOW_RATE = 30 -- how often the specks change (a second)
local SPECKS = 0.68 -- how much of a letter is there at all (0-1)
local STRAY = 0.05 -- specks round the letters
local LOST, TEAR = 0.14, 0.05 -- how many bands are missing, how far the others slip sideways (share of a letter's height)
local TALL = 120 -- pixels in the image, top to bottom (fewer = coarser specks)
local EDGE = 0.2 -- how thick the white is (share of a letter's height)
local PEN = { 0.02, 0.05 } -- the black lines, thinnest to thickest
local SCRIBBLES = 6 -- black lines over each stroke
local DRAWINGS, SNOWS = 4, 3 -- different drawings of each word it flips between, and different static over each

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

local WHITE, BLACK = 1, 2
local UNIT = TALL / (1 + MARGIN * 2) -- pixels in a letter's height

local rng = Random.new()
local gui, static
local words = {} -- [text] = { aspect, drawings = { { ImageLabel, ... } } }
local on -- { word, look, untilAt, nextAt, snowAt, wild, last, blank, shown }

local function wobble(by)
	return rng:NextNumber(-by, by)
end

-- the word, scratched: a byte for every pixel (0, WHITE or BLACK)
local function scratch(text, wide)
	local mask = buffer.create(wide * TALL)
	-- a smooth curve through every point, `thick` across
	local function line(points, thick, ink)
		local r = thick * UNIT / 2
		for i = 1, #points - 1 do
			local a, b = points[i], points[i + 1]
			local ta = (b - (points[i - 1] or a)) * (points[i - 1] and 0.5 or 1)
			local tb = ((points[i + 2] or b) - a) * (points[i + 2] and 0.5 or 1)
			local steps = math.ceil((b - a).Magnitude * UNIT / math.max(1, r * 0.4))
			for n = 0, steps do
				local t = n / steps
				local t2, t3 = t * t, t * t * t
				local p = (a * (2 * t3 - 3 * t2 + 1) + ta * (t3 - 2 * t2 + t) + b * (3 * t2 - 2 * t3) + tb * (t3 - t2)) * UNIT
				for y = math.max(0, math.ceil(p.Y - r)), math.min(TALL - 1, math.floor(p.Y + r)) do
					local half = math.sqrt(math.max(0, r * r - (y - p.Y) ^ 2))
					for x = math.max(0, math.ceil(p.X - half)), math.min(wide - 1, math.floor(p.X + half)) do
						buffer.writeu8(mask, y * wide + x, ink)
					end
				end
			end
		end
	end
	local black = {} -- (over all the white: letters overlap)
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
				line(trace(0.008, 0.02), EDGE, WHITE)
				for _ = 1, SCRIBBLES do
					table.insert(black, trace(0.045, wobble(0.03)))
				end
			end
			x += glyph[1] + GAP
		else
			x += SPACE
		end
	end
	for _, points in black do
		line(points, rng:NextNumber(PEN[1], PEN[2]), BLACK)
	end
	return mask
end

-- the same through a dead channel: an image, or nil if this device has no memory left for one
local function snow(mask, wide)
	local pixels = buffer.create(wide * TALL * 4)
	local slip, strength, untilRow = 0, 1, 0
	for y = 0, TALL - 1 do
		if y >= untilRow then
			untilRow = y + rng:NextInteger(3, 18)
			slip = math.round(wobble(TEAR) * UNIT)
			strength = rng:NextNumber() < LOST and 0.2 or rng:NextNumber(0.55, 1)
		end
		for x = 0, wide - 1 do
			local from = x + slip
			local ink = from >= 0 and from < wide and buffer.readu8(mask, y * wide + from) or 0
			local roll, alpha, shade = math.random(), 0, 255
			if ink == 0 then
				local edge = math.min(x, wide - 1 - x, y, TALL - 1 - y) / (MARGIN * UNIT) -- (thinning out to nothing: no box round the words)
				if roll < STRAY * math.min(1, edge) * strength then
					alpha = 110
				end
			elseif roll < SPECKS then
				alpha = 255 * strength * (0.4 + 0.6 * math.random())
				shade = ink == WHITE and math.random(150, 255) or 0
			end
			buffer.writeu32(pixels, (y * wide + x) * 4, bit32.bor(bit32.lshift(math.floor(alpha), 24), shade * 0x010101))
		end
	end
	local image = AssetService:CreateEditableImage({ Size = Vector2.new(wide, TALL) })
	if not image then
		return nil
	end
	image:WritePixelsBuffer(Vector2.zero, image.Size, pixels)
	local label = Instance.new("ImageLabel")
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.BackgroundTransparency = 1
	label.ResampleMode = Enum.ResamplerMode.Pixelated
	label.Visible = false
	label.ImageContent = Content.fromObject(image)
	label.Parent = gui
	return label
end

local function prepare(text)
	if words[text] then
		return words[text]
	end
	local total = MARGIN * 2 - GAP
	for i = 1, #text do
		local glyph = GLYPHS[text:sub(i, i)]
		assert(glyph or text:sub(i, i) == " ", "WarningText has no letter " .. text:sub(i, i))
		total += glyph and glyph[1] + GAP or SPACE
	end
	local wide = math.ceil(total * UNIT)
	local word = { aspect = wide / TALL, drawings = {} }
	words[text] = word
	task.spawn(function() -- (a little each frame, so nothing stutters; it shows whatever is ready)
		for _ = 1, DRAWINGS do
			local mask, labels = scratch(text, wide), {}
			for _ = 1, SNOWS do
				task.wait()
				table.insert(labels, snow(mask, wide))
			end
			if #labels > 0 then
				table.insert(word.drawings, labels)
			end
		end
		if #word.drawings == 0 then
			warn("[WarningText] no memory for the words: only the static will be heard")
		end
	end)
	return word
end

-- up from wherever it is now, or away
local function hiss(volume, seconds)
	if volume > 0 and not static.IsPlaying then
		static:Play()
	end
	local fade = TweenService:Create(static, TweenInfo.new(seconds, Enum.EasingStyle.Linear), { Volume = volume })
	fade.Completed:Once(function(state)
		if volume == 0 and state == Enum.PlaybackState.Completed then
			static:Stop()
		end
	end)
	fade:Play()
end

local function hide()
	if on.shown then
		on.shown.Visible = false
		on.shown = nil
	end
end

local function step()
	local now = os.clock()
	local look, word = on.look, on.word
	if now >= on.untilAt then
		hide()
		on = nil
		RunService:UnbindFromRenderStep("WarningText")
		hiss(0, CUT)
		return
	end
	if now >= on.nextAt then
		on.nextAt = now + rng:NextNumber(0.6, 1.4) / look.rate
		on.snowAt = 0
		-- (never nothing twice running: it has to be readable)
		on.blank = not on.blank and rng:NextNumber() < look.gone
		on.last = (on.last + rng:NextInteger(1, math.max(1, #word.drawings - 1)) - 1) % math.max(1, #word.drawings) + 1 -- (never the same drawing twice running)
		local screen = gui.AbsoluteSize
		local wide = math.min(screen.X * look.width, screen.Y * 1.5) * (1 + wobble(look.grow))
		local tall = wide / word.aspect
		on.size = UDim2.fromOffset(wide, tall)
		on.at = UDim2.new(0.5, wobble(look.shake) * tall, look.y, wobble(look.shake) * tall)
		on.tilt = wobble(look.tilt)
	end
	if now < on.snowAt then
		return
	end
	on.snowAt = now + 1 / SNOW_RATE
	hide()
	local labels = not on.blank and word.drawings[on.last]
	if labels then
		on.snow = on.snow % #labels + 1
		local label = labels[on.snow]
		label.Size, label.Position, label.Rotation = on.size, on.at, on.tilt
		label.ImageTransparency = rng:NextNumber(look.faint[1], look.faint[2])
		label.Visible = true
		on.shown = label
	end
end

function WarningText.flicker(text, seconds, wild)
	local now = os.clock()
	if on and on.wild and not wild and now < on.untilAt then
		return
	end
	local word = prepare(text)
	if not on or on.word ~= word then
		if on then
			hide()
		else
			RunService:BindToRenderStep("WarningText", Enum.RenderPriority.Last.Value, step)
		end
		on = { word = word, look = wild and WILD or CALM, nextAt = 0, snowAt = 0, wild = wild, last = 1, snow = 1, blank = true }
		hiss(on.look.loud, on.look.rise)
	end
	on.untilAt = now + seconds
end

gui = Instance.new("ScreenGui")
gui.Name = "WarningText"
gui.IgnoreGuiInset, gui.ResetOnSpawn = true, false
gui.DisplayOrder = 505 -- (over the Watcher's black, 501; under the death screens)
gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

-- (its own group: the Watcher hushes the rest of the game, and this has to be heard in that silence)
local group = Instance.new("SoundGroup")
group.Name, group.Volume = "WarningStatic", 1
group.Parent = SoundService
static = Instance.new("Sound")
static.Name, static.SoundId, static.SoundGroup = "WarningStatic", STATIC.id, group
static.Looped, static.Volume = true, 0
static.PlaybackRegionsEnabled = true
static.PlaybackRegion = NumberRange.new(STATIC.from, STATIC.to)
static.LoopRegion = static.PlaybackRegion
static.Parent = group

-- drawn ahead of time
prepare("RUN AWAY")
prepare("DONT MOVE")

return WarningText
