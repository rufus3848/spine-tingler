--[[
	SPINETINGLER - Sound effects (barricades, axe, flash)
	------------------------------------------------------------
	SETUP:
	Insert a LocalScript into StarterPlayer > StarterPlayerScripts, name it
	SpinetinglerSFX (exactly), and paste this whole file in.

	PUT YOUR SOUND IDS IN THE "id" FIELDS BELOW.
	Every id is checked when the game starts. If Roblox can't load one, the
	Output says so once and a built-in fallback (your footstep sound, pitched)
	plays instead, so there is never silence.

	"Failed to load sound ...: Temp read failed" means Roblox could not fetch
	that upload. Usually one of these:
	  - it was uploaded a few minutes ago and is still being checked
	    (moderation). Wait 5-30 minutes and try again.
	  - it was uploaded by a different account / group than the one that owns
	    this game. Upload it with the owner, or on the Creator Dashboard open
	    the audio > Permissions and add this experience.
	  - the upload was rejected (check Creator Dashboard > Audio).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local ContentProvider = game:GetService("ContentProvider")
local Debris = game:GetService("Debris")

--// CONFIG ------------------------------------------------------
local FALLBACK_ID = "rbxassetid://84939363835764" -- your footstep sound (known to load)

-- fallback = list of { speedMin, speedMax, volume, delay } layers of the fallback sound
local SFX = {
	chop = { -- axe biting into the planks (chop_hit.wav)
		id = "rbxassetid://124719136373441",
		volume = 3,
		speed = { 0.92, 1.08 },
		fallback = { { 0.45, 0.6, 3.5, 0 }, { 1.5, 1.9, 1.8, 0.015 } },
	},
	snap = { -- one plank splitting off (plank_snap.wav)
		id = "rbxassetid://130624669842911",
		volume = 2.6,
		speed = { 0.9, 1.15 },
		fallback = { { 1.7, 2.3, 2.8, 0 }, { 0.8, 1.1, 1.6, 0.025 } },
	},
	crash = { -- the whole barricade giving way (barricade_collapse.wav)
		id = "rbxassetid://77872133244435",
		volume = 4.5,
		speed = { 0.95, 1.05 },
		fallback = {
			{ 0.3, 0.3, 4.5, 0 },
			{ 0.45, 0.45, 3.2, 0.05 },
			{ 1.4, 2.4, 2, 0.12 },
			{ 1.4, 2.4, 1.8, 0.22 },
			{ 1.4, 2.4, 1.6, 0.33 },
			{ 1.4, 2.4, 1.4, 0.45 },
		},
	},
	swing = { -- whoosh of the axe (axe_swing.wav); no fallback, silent until you add an id
		id = "rbxassetid://72744394272044",
		volume = 1.6,
		speed = { 0.92, 1.1 },
	},
	flash = { -- the flashlight flash, F (has its own charge-up at the start)
		id = "rbxassetid://89288987041962",
		volume = 2.5,
		speed = { 1, 1 }, -- not varied, so the charge-up always lines up with the flash
		fallback = { { 2.6, 3.0, 2.5, 0 }, { 0.5, 0.6, 2, 0.01 } },
	},
}
--// END CONFIG --------------------------------------------------

local rng = Random.new()
local failed = {} -- kind -> true when its id can't be loaded

local function normalize(id)
	id = tostring(id or ""):gsub("%s+", "")
	if id == "" then
		return ""
	end
	if id:match("^%d+$") then
		return "rbxassetid://" .. id
	end
	return id
end

for kind, def in pairs(SFX) do
	def.id = normalize(def.id)
	if def.id ~= "" then
		task.spawn(function()
			local probe = Instance.new("Sound")
			probe.SoundId = def.id
			local ok = pcall(function()
				ContentProvider:PreloadAsync({ probe }, function(_, status)
					if status ~= Enum.AssetFetchStatus.Success then
						failed[kind] = true
					end
				end)
			end)
			if not ok then
				failed[kind] = true
			end
			if failed[kind] then
				warn("[SFX] The '" .. kind .. "' sound (" .. def.id .. ") can't be loaded, so a fallback plays instead. See the notes at the top of SpinetinglerSFX.")
			end
			probe:Destroy()
		end)
	end
end

local function emit(id, volume, speed, pos, delay, startAt)
	task.delay(delay or 0, function()
		local s = Instance.new("Sound")
		s.SoundId = id
		s.Volume = volume
		s.PlaybackSpeed = speed
		local holder
		if pos then
			holder = Instance.new("Attachment")
			holder.WorldPosition = pos
			holder.Parent = workspace.Terrain
			s.RollOffMode = Enum.RollOffMode.InverseTapered
			s.RollOffMinDistance = 14
			s.RollOffMaxDistance = 150
			s.Parent = holder
		else
			s.Parent = SoundService
		end
		if startAt and startAt > 0 then
			s.TimePosition = startAt
		end
		s:Play()
		Debris:AddItem(holder or s, 6)
	end)
end

local function play(kind, pos, startAt)
	local def = SFX[kind]
	if not def then
		return
	end
	if def.id ~= "" and not failed[kind] then
		emit(def.id, def.volume, rng:NextNumber(def.speed[1], def.speed[2]), pos, 0, startAt)
	elseif def.fallback then
		for _, layer in ipairs(def.fallback) do
			emit(FALLBACK_ID, layer[3], rng:NextNumber(layer[1], layer[2]), pos, layer[4])
		end
	end
end

-- other LocalScripts (the flashlight) play sounds through this
local bindable = Instance.new("BindableEvent")
bindable.Name = "Play"
bindable.Parent = script
bindable.Event:Connect(play)

-- the server (barricades, the axe, other players' flashes) plays sounds through this
task.spawn(function()
	local remote = ReplicatedStorage:WaitForChild("SpinetinglerSFX", 30)
	if remote then
		remote.OnClientEvent:Connect(play)
	end
end)
