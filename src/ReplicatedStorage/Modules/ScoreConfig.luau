--!strict

local AttributeNames = table.freeze({
	Kills = "Kills",
	Score = "Score",
})

local InitialValues = table.freeze({
	Kills = 0,
	Score = 0,
})

local ScoreConfig = {
	AttributeNames = AttributeNames,
	InitialValues = InitialValues,
	KillsPerEnemyDefeat = 1,
	MaxSafeInteger = 9_007_199_254_740_991,
}

return table.freeze(ScoreConfig)
