--[[
	StaminaConfig: every stamina number in one place. SpinetinglerSprint (StarterPlayerScripts)
	reads it; change the numbers here, nothing else needs touching.

	Rebalanced (from the old values in SpinetinglerSprint):
	- sprinting drains 12.5% less (10 -> 8.75 per second)
	- stamina comes back about 13% faster (15 -> 17 per second)
	- a slide (the dash: C while sprinting) costs about 17% less (12 -> 10)
	The delay before it recovers, the maximum and the exhausted threshold are unchanged.
]]

return {
	ENABLED = true, -- false = unlimited sprinting (for testing)
	MAX_STAMINA = 120,
	SPRINT_DRAIN = 8.75, -- per second while sprinting (was 10)
	REGEN = 17, -- per second while resting (was 15)
	REGEN_DELAY = 1.2, -- seconds after sprinting or sliding before it starts to recover
	DASH_COST = 10, -- taken by each slide (was 12)
	EXHAUST_RECOVER = 30, -- once you run out completely, sprinting comes back at this much
}
