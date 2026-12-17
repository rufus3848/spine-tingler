--[[
	SPINETINGLER - Overall sound volume (this player's screen)
	------------------------------------------------------------
	LocalScript in StarterPlayer > StarterPlayerScripts (the game). Nothing else to set up.

	Every sound in the game (the scripts' own, the monsters', the server's) is turned down here in
	one place, without touching each script's own numbers:

	  - every sound without a SoundGroup goes into SoundService > SpinetinglerMaster (MASTER volume),
	    which also has a compressor on it, so sudden peaks are squashed more than quiet sounds;
	  - a sound a script sets at LOUD_AT or louder (the jumpscares: screams, stings, kill sounds use
	    volumes of 2 to 10) goes into SpinetinglerLoud instead, inside the master: MASTER x LOUD;
	  - SpinetinglerSFX's catacomb echo group (SpinetinglerSFXRoom) is moved inside the master too,
	    so its sounds keep their echo and are turned down the same way (find it with
	    SoundService:FindFirstChild("SpinetinglerSFXRoom", true): it isn't directly in SoundService).
	Sounds a script put in any other SoundGroup are left alone.

	Turn it all up or down with the numbers below (1 = as loud as the scripts ask for).
]]

local Players = game:GetService("Players")
local SoundService = game:GetService("SoundService")

--// CONFIG ------------------------------------------------------
local MASTER = 0.45 -- every sound effect (0-1)
local LOUD_AT = 2 -- a sound set this loud or louder counts as a jumpscare / big hit...
local LOUD = 0.4 -- ...and is turned down this much more (so 0.45 x 0.4 = 0.18 of what it was)
local COMPRESS = true -- squash sudden peaks (jumpscares) more than quiet sounds
local COMPRESS_THRESHOLD = -16 -- dB: sounds louder than this get squashed
local COMPRESS_RATIO = 4 -- how hard (4 = every 4 dB over the threshold comes out as 1)
local ECHO_GROUP = "SpinetinglerSFXRoom" -- SpinetinglerSFX's echo group (moved inside the master)
--// END CONFIG --------------------------------------------------

local function group(name, parent, volume)
	local old = parent:FindFirstChild(name)
	if old then
		old:Destroy()
	end
	local g = Instance.new("SoundGroup")
	g.Name = name
	g.Volume = volume
	g.Parent = parent
	return g
end

local master = group("SpinetinglerMaster", SoundService, MASTER)
if COMPRESS then
	local c = Instance.new("CompressorSoundEffect")
	c.Threshold = COMPRESS_THRESHOLD
	c.Ratio = COMPRESS_RATIO
	c.Attack = 0.003
	c.Release = 0.15
	c.GainMakeup = 0
	c.Parent = master
end
local loud = group("SpinetinglerLoud", master, LOUD)

-- the echo group: inside the master (SpinetinglerSFX keeps its own reference to it)
local function adoptEcho(g)
	if g:IsA("SoundGroup") and g.Name == ECHO_GROUP and g.Parent ~= master then
		g.Parent = master
	end
end
for _, g in ipairs(SoundService:GetChildren()) do
	adoptEcho(g)
end
SoundService.ChildAdded:Connect(adoptEcho)

-- a sound we may sort (none of ours yet, or none at all)
local function sortable(s)
	local g = s.SoundGroup
	return g == nil or g == master or g == loud
end

local function sort(s)
	if not sortable(s) then
		return
	end
	local want = s.Volume >= LOUD_AT and loud or (s.SoundGroup == loud and loud or master)
	if s.SoundGroup ~= want then
		s.SoundGroup = want
	end
end

local watched = setmetatable({}, { __mode = "k" })
local function onSound(s)
	if watched[s] then
		return
	end
	watched[s] = true
	-- (one frame later: the script that made it may still be setting its volume / group)
	task.defer(function()
		if s.Parent then
			sort(s)
		end
	end)
	-- a sound turned up past LOUD_AT later (a scream set to full when the scare starts) moves to LOUD
	s:GetPropertyChangedSignal("Volume"):Connect(function()
		if s.Volume >= LOUD_AT and s.SoundGroup ~= loud and sortable(s) then
			s.SoundGroup = loud
		end
	end)
end

-- everywhere a sound can play from on this screen (the player covers PlayerGui and the character's own)
for _, root in ipairs({ workspace, SoundService, Players.LocalPlayer, game:GetService("ReplicatedStorage"), game:GetService("Lighting") }) do
	root.DescendantAdded:Connect(function(d)
		if d:IsA("Sound") then
			onSound(d)
		end
	end)
	for _, d in ipairs(root:GetDescendants()) do
		if d:IsA("Sound") then
			onSound(d)
		end
	end
end
