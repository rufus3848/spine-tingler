--[[
	StoryConfig: every word of the story, in one place.
	------------------------------------------------------------
	ModuleScript in ReplicatedStorage (the game). Change a line here and it changes everywhere it is shown.

	THE STORY
	  You are crew 14, hired by HARROW & VALE: a London auction house that secretly sells what it has dug up from under
	  Paris. The quota is what its buyers have already paid for. One buyer, LOT 0, pays more than all the others
	  together, and doesn't want jewellery: it wants the five stone faces of Layer 2 woken and the well opened.
	  The grave goods were left there to keep what sleeps below asleep. Lot 0 isn't a person: it is what lies at the bottom of the
	  well, buying its own way out. Nothing in the game says that outright; crew 13's pages come closest.

	WHO SHOWS WHAT
	  CUTSCENE   StoryCutscene (when a lobby's team arrives, before the headquarters; each player can skip their own)
	  STAMPS     CompanyMark (server): painted on crates, machines, the lift, the headquarters
	  CLIENTS    who ordered each objective (the big board and the OBJECTIVES tab)
	  RESULTS    the firm's message on the results screen, LIFT the one at each lift
	  NOTES      crew 13's pages, lying in the rooms (ExpeditionProps puts them down, CrewNoteClient shows them)
]]

local StoryConfig = {}

--// CONFIG ------------------------------------------------------
StoryConfig.COMPANY = "HARROW & VALE"
StoryConfig.TRADE = "PRIVATE AUCTIONEERS   -   LONDON   -   EST. 1786"
StoryConfig.CREW = 14
StoryConfig.OFFICE = "// HARROW & VALE  -  PARIS OFFICE  -  CREW 14  -  02:47" -- top left in the headquarters

StoryConfig.PROPERTY = "PROPERTY OF\nHARROW & VALE"

-- the notices on the headquarters' walls { heading, text }
StoryConfig.NOTICES = {
	rules = { "NOTICE TO CREWS", "1. Meet the quota.\n2. What you find belongs to the firm.\n3. Never put anything back.\n4. Do not discuss Lot 0." },
	crews = { "CONTRACTS", "CREW 11   CLOSED\nCREW 12   CLOSED\nCREW 13   CLOSED\nCREW 14   ACTIVE\nCREW 15   HIRING" },
}

-- who ordered each objective (ObjectiveConfig ids). Anything not here is OTHER_CLIENT
StoryConfig.CLIENTS = {
	ruby = "LOT 88, GENEVA",
	relic = "LOT 41, VIENNA",
	documents = "HARROW & VALE, INTERNAL",
	case = "HARROW & VALE, INTERNAL",
	photo_ritual = "LOT 0",
	crate = "LOT 0",
	generator = "LOT 0",
	depth = "LOT 0",
	survive_brute = "LOT 0",
}
StoryConfig.OTHER_CLIENT = "LOT 63, NEW YORK"

-- the firm's message at each lift, in order (after the last one, the last one again)
StoryConfig.LIFT = {
	"Good work, crew 14. Go home if you like. Or stay, and be paid properly.",
	"Crew 13 stopped here to think it over. Your next offer is better than theirs was.",
	"Lot 0 is very pleased with you. It has asked us not to let you leave.",
	"You are closer than anyone has been since 1786. Please continue down.",
}
StoryConfig.RESULTS = {
	home = "Payment approved. Get some sleep. We will call.",
	out = "Payment approved. Get some sleep. We will call.",
	fell = "Contract closed. Crew 15 starts on Monday.",
	wipe = "The firm regrets the loss of its equipment. Crew 15 starts on Monday.",
}
-- back in the headquarters after the well
StoryConfig.AFTER_WELL = "Lot 0 thanks you. Please continue down."

-- crew 13's pages: `room` = the first room each can turn up in (in this order, one at a time)
StoryConfig.NOTES = {
	{ room = 3, text = "Crew 13, first day.\n\nThe pay is good. The coffee isn't. I asked what happened to crew 12 and they said \"moved on\". Nobody will say where to." },
	{ room = 8, text = "One ring in every grave. Same hand, same finger.\n\nYou don't hide treasure like that. You leave it out where somebody can see it.\n\nIt looks like a payment." },
	{ room = 14, text = "Sent the first bag up the chute today.\n\nThe thing under the floor went quiet straight after. We were glad.\n\nIt wasn't sleeping. It was listening." },
	{ room = 22, text = "Asked the firm who Lot 0 is. \"Our oldest client.\"\n\nAsked what Lot 0 collects.\n\nThe line was quiet for a while. Then: \"Doors.\"" },
	{ room = 31, text = "Found one of the firm's old ledgers.\n\nLot 0 has been paying since 1786. A new crew every few years, and the same signature on every page.\n\nNot the same name. The same hand." },
	{ room = 44, text = "We put some of it back. A ring, two crosses.\n\nThe breathing in the wall slowed right down.\n\nThen the phone rang, and the firm asked where its property was." },
	{ room = 62, text = "There is an old man down here in a grey cloak. He looked at us one at a time and then he left.\n\nLike he was checking a delivery." },
	{ room = 85, text = "Every time we say we're leaving, the offer goes up.\n\nNobody pays this much for gold.\n\nThey aren't paying us to bring things up. They're paying us to go down." },
	{ room = 120, text = "Five stone faces, below the maze. Lot 0 wants them awake.\n\nThe firm calls it an opening. I've seen the well they face.\n\nIt's a lock. We're the key." },
	{ room = 204, text = "To crew 14.\n\nI know why nobody has ever met Lot 0. It has been paying from the bottom.\n\nIt can't open the well from its side.\n\nPut it back. All of it. Don't wake the f" },
}
--// END CONFIG --------------------------------------------------

function StoryConfig.client(objectiveId)
	return StoryConfig.CLIENTS[objectiveId] or StoryConfig.OTHER_CLIENT
end

-- the firm's words on the results screen
function StoryConfig.message(result, quota)
	if result == "lift" then
		return StoryConfig.LIFT[math.clamp(tonumber(quota) or 1, 1, #StoryConfig.LIFT)]
	end
	return StoryConfig.RESULTS[result]
end

for i = 2, #StoryConfig.NOTES do -- (self-check)
	assert(StoryConfig.NOTES[i].room > StoryConfig.NOTES[i - 1].room, "crew 13's pages must be in room order")
end

return StoryConfig
