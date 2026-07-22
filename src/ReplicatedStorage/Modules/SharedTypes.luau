--!strict

export type Difficulty = "EASY" | "NORMAL" | "HARD"
export type PlayMode = "CAMPAIGN" | "STAGE_SELECT"
export type PlayModeSelection = PlayMode | "BACK"

export type GameState =
	"BOOT"
	| "MAIN_MENU"
	| "DIFFICULTY_SELECT"
	| "AIRCRAFT_SELECT"
	| "PLAYER_SPAWN"
	| "PLAY_MODE_SELECT"
	| "STAGE_SELECT"
	| "STAGE_INTRO"
	| "COMBAT"
	| "LEVEL_UP"
	| "PAUSED"
	| "RESULT"

export type AircraftId = "FANG" | "RAPTOR" | "BUSTER" | "PHANTOM"
export type AircraftSelectionAction = AircraftId | "CONFIRM" | "BACK"

export type EnemyId = "TARGET_DRONE"

export type FormationId = string

export type WeaponId = "VULCAN" | "HOMING_MISSILE" | "WIDE_SHOT" | "NUMBER_9" | "DRONE"

export type HitFeedbackPayload = {
	Position: Vector3,
	Normal: Vector3,
	Damage: number,
	Killed: boolean,
	EnemyId: EnemyId?,
	Target: Model?,
}

export type PlayerStats = {
	Kills: number,
	Score: number,
}

export type RewardData = {
	Label: string?,
	Amount: number?,
	Items: { string }?,
}

export type ResultPresentationData = {
	Stage: string,
	Score: number?,
	Kills: number?,
	Result: string,
	RewardData: RewardData?,
	IsBossClear: boolean?,
	TransitionSceneId: string?,
}

-- Luauはnumberのsingleton typeをサポートしないため、値域1〜6は利用側で検証する。
export type StageId = number

return {}
