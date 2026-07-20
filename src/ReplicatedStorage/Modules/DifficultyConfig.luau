--!strict

local SharedTypes = require(script.Parent.SharedTypes)

type Difficulty = SharedTypes.Difficulty

type DifficultySettings = {
	EnemyHealthMultiplier: number?,
	EnemyDamageMultiplier: number?,
	ScoreMultiplier: number?,
	ExperienceMultiplier: number?,
}

type DifficultyConfigMap = { [Difficulty]: DifficultySettings }

-- TODO: PC版の確定仕様を確認後、各難易度の倍率を追加する。
-- 現行の移植仕様書には数値がないため、推測値は設定しない。
local DifficultyConfig: DifficultyConfigMap = {
	EASY = {},
	NORMAL = {},
	HARD = {},
}

return DifficultyConfig
