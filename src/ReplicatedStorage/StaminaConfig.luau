--[[
	StaminaConfig: every stamina number in one place. SpinetinglerSprint (StarterPlayerScripts)
	reads it; change the numbers here, nothing else needs touching.

	Rebalanced (from the old values in SpinetinglerSprint):
	- sprinting drains 8% less (10 -> 9.2 per second; it was 8.75 for a while, which was too forgiving)
	- stamina comes back about 13% faster (15 -> 17 per second)
	- a slide (the dash: C while sprinting) costs about 17% less (12 -> 10)
	The delay before it recovers, the maximum and the exhausted threshold are unchanged.
]]

return {
	ENABLED = true, -- false = unlimited sprinting (for testing)
	MAX_STAMINA = 100, -- (Scout x1.2 = 120; the Chest modification adds 20: both = 140)
	SPRINT_DRAIN = 9.2, -- per second while sprinting (was 10, then 8.75)
	REGEN = 17, -- per second while resting (was 15)
	REGEN_DELAY = 1.2, -- seconds after sprinting or sliding before it starts to recover
	DASH_COST = 10, -- taken by each slide (was 12)
	EXHAUST_RECOVER = 30, -- once you run out completely, sprinting comes back at this much
}
