--!strict

local SharedTypes = require(script.Parent.SharedTypes)

type GameState = SharedTypes.GameState
type AllowedDestinationStates = { [GameState]: boolean }
type StateTransitionTable = { [GameState]: AllowedDestinationStates }

export type GameId = string
export type ClearCondition = "ALL_WAVES_COMPLETED"
export type FailureCondition = "NONE"

export type GameDefinition = {
	GameId: GameId,
	DisplayName: string,
	FirstWaveId: string,
	ClearCondition: ClearCondition,
	FailureCondition: FailureCondition,
}

type GameDefinitionMap = { [GameId]: GameDefinition }

local StateTransitions: StateTransitionTable = {
	BOOT = {
		MAIN_MENU = true,
	},
	MAIN_MENU = {
		DIFFICULTY_SELECT = true,
	},
	DIFFICULTY_SELECT = {
		MAIN_MENU = true,
		AIRCRAFT_SELECT = true,
		PLAY_MODE_SELECT = true,
	},
	AIRCRAFT_SELECT = {
		DIFFICULTY_SELECT = true,
		PLAY_MODE_SELECT = true,
		PLAYER_SPAWN = true,
		STAGE_SELECT = true,
	},
	PLAYER_SPAWN = {
		STAGE_INTRO = true,
	},
	PLAY_MODE_SELECT = {
		DIFFICULTY_SELECT = true,
		AIRCRAFT_SELECT = true,
		STAGE_SELECT = true,
	},
	STAGE_SELECT = {
		AIRCRAFT_SELECT = true,
		COMBAT = true,
		PLAY_MODE_SELECT = true,
		STAGE_INTRO = true,
	},
	STAGE_INTRO = {
		COMBAT = true,
	},
	COMBAT = {
		LEVEL_UP = true,
		PAUSED = true,
		RESULT = true,
	},
	LEVEL_UP = {
		COMBAT = true,
	},
	PAUSED = {
		COMBAT = true,
		MAIN_MENU = true,
	},
	RESULT = {
		MAIN_MENU = true,
	},
}

local VerticalSliceGame: GameDefinition = table.freeze({
	GameId = "VERTICAL_SLICE",
	DisplayName = "Vertical Slice",
	FirstWaveId = "WAVE_01",
	ClearCondition = "ALL_WAVES_COMPLETED",
	FailureCondition = "NONE",
})

local Games: GameDefinitionMap = table.freeze({
	VERTICAL_SLICE = VerticalSliceGame,
})

local GameIds: { GameId } = {}
for gameId in Games do
	table.insert(GameIds, gameId)
end
table.sort(GameIds)
table.freeze(GameIds)

local GameConfig = {
	DefaultGameId = "VERTICAL_SLICE" :: GameId,

	Runtime = {
		-- Robloxの描画FPSではなく、時間計算と設計上の基準値。
		TargetFrameRate = 60,
	},

	Player = {
		-- TEMPORARY: 実装検証専用。正式なゲームバランス値ではない。
		-- TODO: PC版の確定仕様を確認後に置き換える。
		StartingHP = 100,
	},

	Continue = {
		-- TODO: PC版の確定仕様を確認後にMaxCountを追加する。
	},

	Debug = {
		Enabled = false,
		VerboseLogging = false,
		TestSceneEnabled = false,
	},

	AircraftMovement = {
		-- TEMPORARY: LUA-013の実装検証用。正式なゲームバランス値ではない。
		MaxSpeed = 60,
		Acceleration = 180,
		Deceleration = 220,
		Bounds = {
			-- TEMPORARY: LUA-014の実装検証用。正式なステージ可動域ではない。
			MinX = -80,
			MaxX = 80,
			MinY = 10,
			MaxY = 90,
		},
		Bank = {
			-- TEMPORARY: LUA-015の演出検証用。FANGの実機向きに応じて調整する。
			MaxRollDegrees = 22,
			ResponseSpeed = 8,
			DirectionSign = -1,
		},
	},

	Camera = {
		-- TEMPORARY: LUA-016のレールシューティング視点検証用。
		PositionOffset = Vector3.new(0, 12, 42),
		LookAtOffset = Vector3.new(0, 4, 0),
		FollowRatio = Vector2.new(0.18, 0.12),
		ResponseSpeed = 7,
		RollInfluence = 0.18,
		FieldOfView = 60,
	},

	Display = {
		-- TEMPORARY: LUA-017の主要画面比率検証用。
		ReferenceAspectRatio = 16 / 9,
		-- Cameraの表示端から追加で確保する正規化余白。
		-- FANGのBoundingBox余白と併用し、Camera追従の補間遅延も吸収する。
		SafeViewportPadding = Vector2.new(0.05, 0.05),
		Categories = {
			{
				Name = "Wide",
				MinAspectRatio = 1.58,
				HorizontalBoundsScale = 1.0,
				VerticalBoundsScale = 1.0,
				CameraDistanceScale = 1.0,
				FieldOfViewOffset = 0,
			},
			{
				Name = "Standard",
				MinAspectRatio = 1.25,
				HorizontalBoundsScale = 0.84,
				VerticalBoundsScale = 0.96,
				CameraDistanceScale = 1.08,
				FieldOfViewOffset = 2,
			},
			{
				Name = "Narrow",
				MinAspectRatio = 0.9,
				HorizontalBoundsScale = 0.62,
				VerticalBoundsScale = 0.88,
				CameraDistanceScale = 1.18,
				FieldOfViewOffset = 4,
			},
			{
				Name = "Portrait",
				MinAspectRatio = 0,
				HorizontalBoundsScale = 0.42,
				VerticalBoundsScale = 0.72,
				CameraDistanceScale = 1.30,
				FieldOfViewOffset = 6,
			},
		},
		MinimumViewportSize = Vector2.new(1, 1),
		FieldOfViewRange = Vector2.new(40, 90),
	},

	StateTransitions = StateTransitions,
}

function GameConfig.Get(gameId: GameId): GameDefinition?
	return Games[gameId]
end

function GameConfig.Has(gameId: GameId): boolean
	return Games[gameId] ~= nil
end

function GameConfig.GetAllIds(): { GameId }
	return GameIds
end

return GameConfig
