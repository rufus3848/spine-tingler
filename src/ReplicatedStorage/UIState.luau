--[[
	SPINETINGLER - UI state (which part of the game this player's screen is in)
	------------------------------------------------------------
	SETUP: ModuleScript in ReplicatedStorage, named UIState. Nothing to set up by hand.

	One place that says whether the gameplay HUD may be on screen. Every HUD script asks
	UIState.gameplay() instead of guessing from which screens happen to exist, so nothing
	(hotbar, health, stamina, flash meter, crosshair, prompts, exit marker...) can show over the
	loading screen or the intro cutscene.

	THE STATES (kept in the LocalPlayer's "UIState" attribute, on this player's computer only):
	  Loading     joined or spawning: black / loading screen, the world is not ready yet
	              (set by ReplicatedFirst > SpinetinglerJoinCover and the loading screen)
  Staging     in the headquarters before the descent: class / gear / READY (StagingClient)
  Cutscene    the intro cutscene is playing (IntroCutsceneClient)
	  Transition  the screen is fading from black into the game; controls are coming back
	  InGame      playing: the gameplay HUD shows
	  Dead        your body died: the death screen and spectating take over (HUD hidden)
	  Reviving    you were revived: a black cover until the new body is where it belongs

	Only InGame shows the gameplay HUD. Menus and cinematic screens (loading screen, intro,
	death screen, spectating, run results) are not gameplay HUD and do their own thing.
	No state set yet counts as Loading (hidden): the join cover sets it the moment you join.
]]

local Players = game:GetService("Players")

local UIState = {}

UIState.Loading = "Loading"
UIState.Staging = "Staging"
UIState.Cutscene = "Cutscene"
UIState.Transition = "Transition"
UIState.InGame = "InGame"
UIState.Dead = "Dead"
UIState.Reviving = "Reviving"

local VALID = {
	Loading = true,
	Staging = true,
	Cutscene = true,
	Transition = true,
	InGame = true,
	Dead = true,
	Reviving = true,
}

local ATTRIBUTE = "UIState"
local player = Players.LocalPlayer -- (nil on the server: this module is for client scripts)

function UIState.get()
	local s = player and player:GetAttribute(ATTRIBUTE)
	if VALID[s] then
		return s
	end
	return UIState.Loading
end

function UIState.set(state)
	if not player or not VALID[state] then
		return
	end
	if player:GetAttribute(ATTRIBUTE) ~= state then
		player:SetAttribute(ATTRIBUTE, state)
	end
end

-- true only while playing: the one check every gameplay HUD element uses
function UIState.gameplay()
	return UIState.get() == UIState.InGame
end

-- fn(newState) every time the state changes; returns the connection
function UIState.changed(fn)
	if not player then
		return nil
	end
	return player:GetAttributeChangedSignal(ATTRIBUTE):Connect(function()
		fn(UIState.get())
	end)
end

return UIState
