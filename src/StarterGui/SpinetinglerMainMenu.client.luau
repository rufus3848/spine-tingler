--[[
	SPINETINGLER - Loading screen (the game place)
	------------------------------------------------------------
	SETUP: LocalScript in StarterGui (the game). Uses ReplicatedStorage > HorrorUI for its look.

	The title screen (PLAY / PERKS / SETTINGS / CREDITS) and the lobbies live in the LOBBY place
	(133133689833350); players arrive here already committed to a run. This script only covers the
	screen with the loading screen until the character is standing in the tomb (never on the
	baseplate it spawns on) and the sounds are loaded, tells the server this player is ready
	(GameStarted), waits for the others, and hands over to the intro cutscene, only once the
	cutscene's own black screen is up. A player who joins after the intro (or when it doesn't
	play) is faded straight into the tomb instead.

	It also drives ReplicatedStorage > UIState: Loading while this screen is up, Transition while
	it fades, InGame when the gameplay HUD may show, Dead when the body dies, and Reviving on a
	revive (a short black cover until the new body is moved to where it was revived).
	Its ScreenGui is still called SpinetinglerMenu (ambience and scare effects keep quiet while
	it exists).
]]

--// CONFIG ------------------------------------------------------
local GAME_TITLE = "SO FAR BELOW"

-- Runs once the loading screen is done.
local function onGameStart()
	-- Tells the server the game has started (the brute's timers wait for this)
	task.spawn(function()
		local remote = game:GetService("ReplicatedStorage"):WaitForChild("GameStarted", 10)
		if remote then
			remote:FireServer()
		end
	end)
end
--// END CONFIG --------------------------------------------------

local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local HorrorUI = require(ReplicatedStorage:WaitForChild("HorrorUI"))
local UIState = require(ReplicatedStorage:WaitForChild("UIState"))
local C, F = HorrorUI.Colors, HorrorUI.Fonts
local make, tween = HorrorUI.make, HorrorUI.tween

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local camera = workspace.CurrentCamera

local REVIVE_COVER_MAX = 3 -- seconds: the revive cover never stays up longer than this

local function restoreCoreGui()
	pcall(function()
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.All, true)
		-- the custom HUD replaces these two
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Health, false)
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
	end)
end

-- (never two at once)
local oldMenu = playerGui:FindFirstChild("SpinetinglerMenu")
if oldMenu then
	oldMenu:Destroy()
end

-- This body dying hides the gameplay HUD (the death screen and spectating take over)
task.spawn(function()
	local char = player.Character or player.CharacterAdded:Wait()
	local hum = char:WaitForChild("Humanoid", 10)
	if hum then
		hum.Died:Connect(function()
			if player.Character == char then
				UIState.set(UIState.Dead)
			end
		end)
	end
end)

-- A revive respawns the body (SpinetinglerRevive sets ReviveAt first, then LoadCharacter), and
-- this script is copied in again on every spawn. A revived player is mid-run: no loading screen,
-- just black for the moment the new body appears where bodies spawn, until the server has moved
-- it to the revive spot.
local reviveAt = player:GetAttribute("ReviveAt")
if typeof(reviveAt) == "Vector3" then
	UIState.set(UIState.Reviving)
	local cover = make("ScreenGui", {
		Name = "SpinetinglerMenu",
		IgnoreGuiInset = true,
		ResetOnSpawn = false,
		DisplayOrder = 100,
	}, playerGui)
	local black = make("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BorderSizePixel = 0,
		Active = false,
	}, cover)
	camera.CameraType = Enum.CameraType.Custom
	restoreCoreGui()
	task.spawn(function()
		local started = os.clock()
		while os.clock() - started < REVIVE_COVER_MAX do
			local char = player.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			if hrp and (hrp.Position - reviveAt).Magnitude < 15 then
				break
			end
			task.wait(0.05)
		end
		UIState.set(UIState.InGame)
		tween(black, 0.4, { BackgroundTransparency = 1 }).Completed:Wait()
		cover:Destroy()
	end)
	return
end

UIState.set(UIState.Loading)

--// Freeze controls and hide core UI while loading
pcall(function()
	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.All, false)
end)
local controls
task.spawn(function()
	local ok, result = pcall(function()
		local module = player:WaitForChild("PlayerScripts", 10):WaitForChild("PlayerModule", 10)
		return require(module):GetControls()
	end)
	if ok and result then
		controls = result
		controls:Disable()
	end
end)
camera.CameraType = Enum.CameraType.Scriptable

local gui = make("ScreenGui", {
	Name = "SpinetinglerMenu",
	IgnoreGuiInset = true,
	ResetOnSpawn = false,
	DisplayOrder = 100,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, playerGui)

-- Black underlay (so the world never shows before the loading screen is up)
local fade = make("Frame", {
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = Color3.new(0, 0, 0),
	BackgroundTransparency = 0,
	BorderSizePixel = 0,
	ZIndex = 50,
	Active = false,
}, gui)

--// Loading screen (up from the start until the game is actually ready)
local LOADING_MIN_TIME = 2.5 -- seconds it stays up at least, so it never just flickers
local LOADING_MAX_TIME = 20 -- never wait longer than this
local INTRO_HANDOVER_MAX = 5 -- seconds to wait for the intro's black screen before giving up on it
local LOADING_LINES = {
	"Descending into the catacombs...",
	"Six million dead lie down here.",
	"Don't let it see you first.",
	"Only the Priest's light can blind it.",
	"The planks won't hold it for long.",
	"Listen for your heartbeat.",
	"Some passages are too tight to stand up in. Not for it.",
	"Everything down there is the property of Harrow & Vale.",
	"Crew 13's contract is closed.",
	"Never put anything back.",
}
local SEGMENTS = 32

local loading = make("CanvasGroup", {
	Name = "Loading",
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = Color3.new(0, 0, 0),
	BorderSizePixel = 0,
	GroupTransparency = 1,
	Visible = false,
	ZIndex = 200,
}, gui)
HorrorUI.texture(loading, "grain", 0.82, { ZIndex = 1 })
HorrorUI.texture(loading, "scanlines", 0.85, { ZIndex = 2 })

local loadBox = make("Frame", {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(560, 230),
	BackgroundTransparency = 1,
	ZIndex = 5,
}, loading)
HorrorUI.autoScale(loadBox, 1080, 0.55, 1.4)

HorrorUI.tag(loadBox, "// DESCENT IN PROGRESS", {
	Size = UDim2.new(1, 0, 0, 16),
	TextXAlignment = Enum.TextXAlignment.Center,
	TextColor3 = C.bloodBright,
	TextSize = 13,
	ZIndex = 6,
})
local loadGhost = HorrorUI.label(loadBox, GAME_TITLE, F.title, 76, C.blood, {
	Position = UDim2.fromOffset(3, 22),
	Size = UDim2.new(1, 0, 0, 86),
	TextXAlignment = Enum.TextXAlignment.Center,
	TextTransparency = 0.5,
	ZIndex = 6,
})
local loadTitle = HorrorUI.label(loadBox, GAME_TITLE, F.title, 76, C.text, {
	Position = UDim2.fromOffset(0, 20),
	Size = UDim2.new(1, 0, 0, 86),
	TextXAlignment = Enum.TextXAlignment.Center,
	ZIndex = 7,
})
local loadLine = HorrorUI.label(loadBox, "", F.body, 20, C.muted, {
	Position = UDim2.fromOffset(0, 116),
	Size = UDim2.new(1, 0, 0, 26),
	TextXAlignment = Enum.TextXAlignment.Center,
	ZIndex = 7,
})
-- the segmented bar
local segBox = make("Frame", {
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 162),
	Size = UDim2.fromOffset(SEGMENTS * 13 - 3, 8),
	BackgroundTransparency = 1,
	ZIndex = 7,
}, loadBox)
local segs = {}
for i = 1, SEGMENTS do
	segs[i] = make("Frame", {
		Position = UDim2.fromOffset((i - 1) * 13, 0),
		Size = UDim2.fromOffset(10, 8),
		BackgroundColor3 = C.charcoal,
		BorderSizePixel = 0,
		ZIndex = 7,
	}, segBox)
end
local loadStatus = HorrorUI.label(loadBox, "", F.tech, 13, C.dim, {
	Position = UDim2.fromOffset(0, 184),
	Size = UDim2.new(1, 0, 0, 16),
	TextXAlignment = Enum.TextXAlignment.Center,
	ZIndex = 7,
})

-- Is this player's body standing on the tomb? (Bodies first appear on the baseplate, high above
-- the tomb, until the server moves them down: that floor must never count as ready.)
local floorParams = RaycastParams.new()
floorParams.FilterType = Enum.RaycastFilterType.Exclude
local function inTomb()
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	local rooms = workspace:FindFirstChild("TombRooms")
	if not (hrp and rooms) then
		return false
	end
	floorParams.FilterDescendantsInstances = { char }
	local hit = workspace:Raycast(hrp.Position, Vector3.new(0, -12, 0), floorParams)
	return hit ~= nil and hit.Instance:IsDescendantOf(rooms)
end

local function runLoadingScreen()
	loading.Visible = true
	loadLine.Text = LOADING_LINES[math.random(1, #LOADING_LINES)]
	tween(loading, 0.5, { GroupTransparency = 0 })

	local started = os.clock()
	local progress, shown = 0, 0
	local alive = true
	task.spawn(function()
		local nextLine = os.clock() + 3
		while alive do
			local dt = task.wait()
			shown += (progress - shown) * math.min(1, dt * 6)
			local lit = math.floor(math.clamp(shown, 0, 1) * SEGMENTS + 0.5)
			for i, s in ipairs(segs) do
				s.BackgroundColor3 = i <= lit and (i == lit and C.bloodBright or C.blood) or C.charcoal
			end
			loadTitle.TextTransparency = 0.05 + math.random() * (math.random() < 0.05 and 0.6 or 0.06)
			loadGhost.Position = UDim2.fromOffset(3 + (math.random() < 0.08 and math.random(-8, 8) or 0), 22)
			if os.clock() > nextLine then
				nextLine = os.clock() + 3
				loadLine.Text = LOADING_LINES[math.random(1, #LOADING_LINES)]
			end
		end
	end)
	local function timeUp()
		return os.clock() - started > LOADING_MAX_TIME
	end

	-- 1. the character
	loadStatus.Text = "> WAKING UP"
	local char = player.Character
	while not (char and char:FindFirstChild("HumanoidRootPart") and char:FindFirstChildOfClass("Humanoid")) and not timeUp() do
		task.wait(0.1)
		char = player.Character
	end
	progress = 0.25

	-- 2. the tomb around it: standing on a tomb floor (or taken up to the intro's street)
	loadStatus.Text = "> FINDING THE WAY DOWN"
	while not (inTomb() or player:GetAttribute("InIntro")) and not timeUp() do
		task.wait(0.1)
	end
	progress = 0.5

	-- 3. sounds and anything else the game's scripts have created so far
	loadStatus.Text = "> LISTENING"
	local list = {}
	for _, where in ipairs({ game:GetService("SoundService"), workspace, player:FindFirstChild("PlayerGui"), ReplicatedStorage }) do
		if where then
			for _, d in ipairs(where:GetDescendants()) do
				if d:IsA("Sound") and d.SoundId ~= "" then
					table.insert(list, d)
				end
			end
		end
	end
	if #list > 0 then
		local done = 0
		local finished = false
		task.spawn(function()
			pcall(function()
				game:GetService("ContentProvider"):PreloadAsync(list, function()
					done += 1
					progress = 0.5 + 0.45 * done / #list
				end)
			end)
			finished = true
		end)
		while not finished and not timeUp() do
			task.wait(0.1)
		end
	end
	progress = 1
	loadStatus.Text = ""

	while os.clock() - started < LOADING_MIN_TIME do
		task.wait(0.05)
	end
	task.wait(0.3)
	alive = false
end

--// Start: loading screen straight away
task.spawn(function()
	runLoadingScreen()
	-- Tell the server we're in, then wait (still frozen) until every player has finished loading
	onGameStart()
	while not ReplicatedStorage:GetAttribute("GameRunning") and not player:GetAttribute("InIntro") do
		loadStatus.Text = ("> WAITING FOR THE OTHERS   %d / %d"):format(
			ReplicatedStorage:GetAttribute("ReadyCount") or 0,
			ReplicatedStorage:GetAttribute("PlayerCount") or 1
		)
		task.wait(0.2)
	end
	loadStatus.Text = ""
	-- (back from the dead at a lift: the others are up in the headquarters, and the server is about to take us there)
	local asked = os.clock()
	while ReplicatedStorage:GetAttribute("StagingAgain") and not player:GetAttribute("InIntro") and os.clock() - asked < 5 do
		task.wait(0.05)
	end

	-- The Paris staging area (StagingClient) or the intro cutscene (IntroCutsceneClient) is starting:
	-- each puts up its own screen and takes over the camera and controls. This screen only goes once
	-- that screen is really there, so nothing shows in between.
	if player:GetAttribute("InIntro") then
		local started = os.clock()
		local function handover()
			return playerGui:FindFirstChild("SpinetinglerStaging") or playerGui:FindFirstChild("SpinetinglerIntro")
		end
		while not handover() and os.clock() - started < INTRO_HANDOVER_MAX do
			task.wait()
		end
		local screen = handover()
		if screen then
			if screen.Name == "SpinetinglerIntro" then
				UIState.set(UIState.Cutscene)
			end -- (the staging screen sets its own state)
			gui:Destroy()
			return
		end
		warn("[Loading] the staging area / intro never put its screen up: going straight into the game")
	end

	-- No cutscene (joined after it, or it is switched off): make sure the body is down in the
	-- tomb before showing anything, then fade into the game
	loadStatus.Text = "> FINDING THE WAY DOWN"
	local started = os.clock()
	while not inTomb() and os.clock() - started < LOADING_MAX_TIME do
		task.wait(0.1)
	end
	loadStatus.Text = ""
	UIState.set(UIState.Transition)

	-- Hand control back to the player
	camera.CameraType = Enum.CameraType.Custom
	restoreCoreGui()
	if controls then
		controls:Enable()
	end

	fade.BackgroundTransparency = 1
	tween(loading, 1.2, { GroupTransparency = 1 }).Completed:Wait()
	UIState.set(UIState.InGame)
	gui:Destroy()
end)
