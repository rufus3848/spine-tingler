--[[
	SPINETINGLER - The Host's puzzles (SERVER ONLY: the answers never leave the server)
	------------------------------------------------------------
	SETUP: ModuleScript in ServerScriptService, used by HostAI. Nothing else to do.

	Each puzzle TYPE is a table in HostPuzzles.TYPES:
	  weight              how often it is picked, relative to the other types
	  generate(rng)       -> puzzle { type, id, public = {...sent to players...}, ...secret... }
	  validKey(pz, key)   is `key` a well-formed answer for this puzzle? (anything else is ignored)
	  check(pz, key)      is it the right answer?
	  describe(pz, key)   a short readable version of an answer, e.g. "Rook a1 to a8"
	The client draws a puzzle from its `public` table (HostPuzzleUI knows "riddle" and "chess").

	TO ADD A PUZZLE TYPE: add an entry to TYPES here and a matching drawer in HostPuzzleUI.
	TO ADD A RIDDLE OR A CHESS POSITION: add it to RIDDLES / POSITIONS below.
	  Riddles: the first option is always the right one (they are shuffled before anyone sees them).
	  Chess: white to move and mate in one. List EVERY move that mates in `answers` (from..to, e.g.
	  "a1a8"). The positions below were checked by a move generator: each listed answer mates and
	  no other move does. Positions are randomly mirrored left-right, so each is really two.
]]

local HostPuzzles = {}

--// CONFIG ------------------------------------------------------
local RECENT = 10 -- a puzzle isn't repeated until this many others have been used in this server
--// END CONFIG --------------------------------------------------

--// RIDDLES (first option = the answer) ---------------------------------
local RIDDLES = {
	{ cat = "RIDDLE", q = "The more of me you take, the more of me you leave behind.", o = { "Footsteps", "Memories", "Breaths", "Shadows", "Time" } },
	{ cat = "RIDDLE", q = "I have cities, but no houses. I have mountains, but no trees. I have water, but no fish.", o = { "A map", "A dream", "A painting", "A desert", "A mirror" } },
	{ cat = "RIDDLE", q = "What has to be broken before you can use it?", o = { "An egg", "A mirror", "A candle", "A bone", "A rule" } },
	{ cat = "RIDDLE", q = "I speak without a mouth and hear without ears. I have no body, but I come alive in empty halls.", o = { "An echo", "A ghost", "A whisper", "A bell", "A draught" } },
	{ cat = "RIDDLE", q = "The one who makes it sells it. The one who buys it never uses it. The one who uses it never knows.", o = { "A coffin", "A will", "A noose", "A portrait", "A gift" } },
	{ cat = "RIDDLE", q = "What has hands, but cannot clap?", o = { "A clock", "A glove", "A map", "A chair", "A shadow" } },
	{ cat = "RIDDLE", q = "What can fill a whole room, yet takes up no space at all?", o = { "Light", "Smoke", "Water", "Dust", "Bones" } },
	{ cat = "RIDDLE", q = "Forwards I am heavy. Backwards I am not. What am I?", o = { "A ton", "A stone", "A body", "A sin", "A bag" } },
	{ cat = "RIDDLE", q = "What gets wetter the more it dries?", o = { "A towel", "A river", "A candle", "A tear", "A grave" } },
	{ cat = "RIDDLE", q = "What has one eye, but cannot see?", o = { "A needle", "A skull", "A key", "A doll", "A candle" } },
	{ cat = "RIDDLE", q = "What can you catch, but never throw?", o = { "A cold", "A fish", "A rope", "A knife", "A ghost" } },
	{ cat = "RIDDLE", q = "If you have me, you want to share me. If you share me, you no longer have me.", o = { "A secret", "A curse", "A meal", "A fear", "Money" } },
	{ cat = "RIDDLE", q = "The more of it there is, the less of anything you can see.", o = { "Darkness", "Light", "Bones", "Mirrors", "Candles" } },
	{ cat = "RIDDLE", q = "I am taken from a mine and shut up in a wooden case, from which I am never released, and yet I am used by almost everyone.", o = { "Pencil lead", "Coal", "Gold", "A body", "Iron" } },
	{ cat = "RIDDLE", q = "I go up, and I go down, but I never move.", o = { "A staircase", "A ghost", "The tide", "A coffin lid", "A bucket" } },
	{ cat = "RIDDLE", q = "The poor have it. The rich need it. If you eat it, you die.", o = { "Nothing", "Bread", "Poison", "Gold", "Bones" } },
	{ cat = "LOGIC", q = "A man looks at a portrait and says: \"Brothers and sisters I have none, but that man's father is my father's son.\" Who is in the portrait?", o = { "His son", "Himself", "His father", "His brother", "His nephew" } },
	{ cat = "LOGIC", q = "How many months of the year have 28 days?", o = { "All twelve", "One", "Two", "Eleven", "None" } },
	{ cat = "LOGIC", q = "A farmer had 17 sheep. All but 9 died. How many sheep does he have left?", o = { "9", "8", "17", "0", "26" } },
	{ cat = "LOGIC", q = "You are running a race and you overtake the person in second place. What place are you in now?", o = { "Second", "First", "Third", "Last", "Still behind" } },
	{ cat = "LOGIC", q = "Before Mount Everest was discovered, what was the tallest mountain in the world?", o = { "Mount Everest", "K2", "Kilimanjaro", "Mont Blanc", "Olympus" } },
	{ cat = "SEQUENCE", q = "Which number comes next?   2,  3,  5,  7,  11,  ...", o = { "13", "12", "14", "15", "17" } },
	{ cat = "SEQUENCE", q = "Which number comes next?   1,  1,  2,  3,  5,  8,  ...", o = { "13", "11", "12", "15", "16" } },
	{ cat = "SEQUENCE", q = "Which number comes next?   1,  4,  9,  16,  25,  ...", o = { "36", "30", "32", "34", "49" } },
	{ cat = "SEQUENCE", q = "Which letter comes next?   O,  T,  T,  F,  F,  S,  S,  E,  ...", o = { "N", "T", "E", "S", "O" } },
}

--// CHESS POSITIONS (white to move, mate in one; checked by a move generator) ----
-- pieces: square -> piece. Upper case = white (yours), lower case = black. K Q R B N P.
local POSITIONS = {
	{ name = "The Back Rank", pieces = { g8 = "k", f7 = "p", g7 = "p", h7 = "p", a1 = "R", g1 = "K", f2 = "P", g2 = "P", h2 = "P" }, answers = { "a1a8" } },
	{ name = "Smothered", pieces = { h8 = "k", g8 = "r", g7 = "p", h7 = "p", g5 = "N", g1 = "K", h2 = "P", g2 = "P" }, answers = { "g5f7" } },
	{ name = "The Arabian", pieces = { h8 = "k", f6 = "N", a7 = "R", g1 = "K" }, answers = { "a7h7" } },
	{ name = "The Ladder", pieces = { h8 = "k", a7 = "R", b1 = "R", g1 = "K" }, answers = { "b1b8" } },
	{ name = "The Window", pieces = { g8 = "k", f8 = "r", f7 = "p", g7 = "p", h5 = "Q", d3 = "B", g1 = "K" }, answers = { "h5h7" } },
	{ name = "The Corner", pieces = { a8 = "k", b6 = "K", c2 = "Q" }, answers = { "c2c8" } },
	{ name = "The Long Diagonal", pieces = { g8 = "k", f8 = "r", f7 = "p", g7 = "p", h7 = "p", f6 = "Q", b2 = "B", g1 = "K" }, answers = { "f6g7" } },
	{ name = "Anastasia", pieces = { h7 = "k", g7 = "p", e7 = "N", d1 = "R", a1 = "K" }, answers = { "d1h1" } },
	{ name = "The Pawn's Guard", pieces = { h8 = "k", h7 = "p", g6 = "P", d6 = "Q", g1 = "K" }, answers = { "d6f8" } },
	{ name = "Locked In", pieces = { a8 = "k", a7 = "p", b7 = "p", c1 = "R", g1 = "K" }, answers = { "c1c8" } },
	{ name = "The Escort", pieces = { b8 = "k", b6 = "K", h7 = "Q" }, answers = { "h7b7", "h7h8", "h7g8" } },
	{ name = "Bishop's Wall", pieces = { h8 = "k", h7 = "p", g7 = "p", e1 = "R", b2 = "B", g1 = "K" }, answers = { "e1e8" } },
}

local PIECE_NAMES = { K = "King", Q = "Queen", R = "Rook", B = "Bishop", N = "Knight", P = "Pawn" }
HostPuzzles.PIECE_NAMES = PIECE_NAMES

local recent = {}
local function remember(id)
	table.insert(recent, id)
	while #recent > RECENT do
		table.remove(recent, 1)
	end
end
local function isRecent(id)
	return table.find(recent, id) ~= nil
end
-- a random entry of `list` that hasn't been used lately (if every one has, any of them)
local function pick(rng, list, prefix)
	local fresh = {}
	for i in ipairs(list) do
		if not isRecent(prefix .. i) then
			table.insert(fresh, i)
		end
	end
	local i = #fresh > 0 and fresh[rng:NextInteger(1, #fresh)] or rng:NextInteger(1, #list)
	remember(prefix .. i)
	return i, list[i]
end

local FILES = "abcdefgh"
local function mirrorSquare(s)
	local f = string.find(FILES, string.sub(s, 1, 1), 1, true)
	return string.sub(FILES, 9 - f, 9 - f) .. string.sub(s, 2, 2)
end

HostPuzzles.TYPES = {
	riddle = {
		weight = 6,
		generate = function(rng)
			local i, r = pick(rng, RIDDLES, "r")
			local order = {}
			for k = 1, #r.o do
				order[k] = k
			end
			for k = #order, 2, -1 do
				local j = rng:NextInteger(1, k)
				order[k], order[j] = order[j], order[k]
			end
			local options, answer, texts = {}, nil, {}
			for slot, k in ipairs(order) do
				local key = string.char(64 + slot) -- A, B, C...
				table.insert(options, { key = key, text = r.o[k] })
				texts[key] = r.o[k]
				if k == 1 then
					answer = key
				end
			end
			return {
				type = "riddle",
				id = "r" .. i,
				answer = answer,
				texts = texts,
				public = {
					type = "riddle",
					title = r.cat == "RIDDLE" and "A RIDDLE" or r.cat == "LOGIC" and "A LITTLE LOGIC" or "WHAT COMES NEXT?",
					category = r.cat,
					prompt = r.q,
					options = options,
				},
			}
		end,
		validKey = function(pz, key)
			return pz.texts[key] ~= nil
		end,
		check = function(pz, key)
			return key == pz.answer
		end,
		describe = function(pz, key)
			return pz.texts[key] or key
		end,
	},

	chess = {
		weight = 4,
		generate = function(rng)
			local i, pos = pick(rng, POSITIONS, "c")
			local flip = rng:NextNumber() < 0.5
			local pieces, answers = {}, {}
			for s, pc in pairs(pos.pieces) do
				pieces[flip and mirrorSquare(s) or s] = pc
			end
			for _, a in ipairs(pos.answers) do
				local from, to = string.sub(a, 1, 2), string.sub(a, 3, 4)
				if flip then
					from, to = mirrorSquare(from), mirrorSquare(to)
				end
				answers[from .. to] = true
			end
			return {
				type = "chess",
				id = "c" .. i,
				pieces = pieces,
				answers = answers,
				public = {
					type = "chess",
					title = "CHECKMATE IN ONE",
					category = "CHESS",
					name = pos.name,
					prompt = "You play WHITE. Find the one move that traps the black king: it is attacked and has nowhere left to go.",
					pieces = pieces,
				},
			}
		end,
		validKey = function(pz, key)
			if not string.match(key, "^[a-h][1-8][a-h][1-8]$") then
				return false
			end
			local from, to = string.sub(key, 1, 2), string.sub(key, 3, 4)
			local pc = pz.pieces[from]
			local target = pz.pieces[to]
			-- one of your own pieces, not onto another of yours
			return from ~= to and pc ~= nil and string.upper(pc) == pc and not (target and string.upper(target) == target)
		end,
		check = function(pz, key)
			return pz.answers[key] == true
		end,
		describe = function(pz, key)
			local pc = pz.pieces[string.sub(key, 1, 2)]
			return (PIECE_NAMES[pc or ""] or "Piece") .. " " .. string.sub(key, 1, 2) .. " to " .. string.sub(key, 3, 4)
		end,
	},
}

-- a new random puzzle (`shares` optionally overrides the type weights, e.g. { riddle = 6, chess = 4 })
function HostPuzzles.generate(rng, shares)
	local total = 0
	local names = {}
	for name, t in pairs(HostPuzzles.TYPES) do
		local w = shares and shares[name] or t.weight
		if w and w > 0 then
			total += w
			table.insert(names, { name, w })
		end
	end
	table.sort(names, function(a, b)
		return a[1] < b[1]
	end)
	local roll = rng:NextNumber() * total
	for _, e in ipairs(names) do
		roll -= e[2]
		if roll <= 0 then
			return HostPuzzles.TYPES[e[1]].generate(rng)
		end
	end
	return HostPuzzles.TYPES[names[#names][1]].generate(rng)
end

function HostPuzzles.validKey(pz, key)
	local t = HostPuzzles.TYPES[pz.type]
	return typeof(key) == "string" and #key <= 8 and t ~= nil and t.validKey(pz, key)
end

function HostPuzzles.check(pz, key)
	return HostPuzzles.TYPES[pz.type].check(pz, key)
end

function HostPuzzles.describe(pz, key)
	return HostPuzzles.TYPES[pz.type].describe(pz, key)
end

return HostPuzzles
