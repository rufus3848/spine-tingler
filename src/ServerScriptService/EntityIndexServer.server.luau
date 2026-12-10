--[[
	SPINETINGLER - Entity Index (starts the server side)
	------------------------------------------------------------
	SETUP: Script in ServerScriptService, in BOTH places, next to the ModuleScript EntityIndex.
	Everything is in EntityIndex: this only makes sure it runs (loading every player's index)
	even in the lobby, where no monster script requires it.
]]

require(script.Parent:WaitForChild("EntityIndex"))
