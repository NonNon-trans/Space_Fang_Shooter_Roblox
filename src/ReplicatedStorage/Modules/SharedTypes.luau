--!strict

export type Difficulty = "EASY" | "NORMAL" | "HARD"

export type GameState =
	"BOOT"
	| "MAIN_MENU"
	| "DIFFICULTY_SELECT"
	| "AIRCRAFT_SELECT"
	| "PLAY_MODE_SELECT"
	| "STAGE_SELECT"
	| "STAGE_INTRO"
	| "COMBAT"
	| "LEVEL_UP"
	| "PAUSED"
	| "RESULT"

export type AircraftId = "FANG" | "RAPTOR" | "BUSTER" | "PHANTOM"

export type WeaponId = "VULCAN" | "HOMING_MISSILE" | "WIDE_SHOT" | "NUMBER_9" | "DRONE"

-- Luauはnumberのsingleton typeをサポートしないため、値域1〜6は利用側で検証する。
export type StageId = number

return {}
