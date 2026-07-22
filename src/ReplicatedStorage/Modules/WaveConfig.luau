--!strict

local SharedTypes = require(script.Parent.SharedTypes)

type EnemyId = SharedTypes.EnemyId
type FormationId = SharedTypes.FormationId

export type WaveId = string
export type ClearCondition = "ALL_ENEMIES_DEFEATED"

export type SpawnRequestDefinition = {
	FormationId: FormationId,
	PathId: string,
	EnemyType: EnemyId,
	SpawnCount: number,
	SpawnInterval: number,
	StartDistance: number,
	Metadata: { [string]: any }?,
}

export type WaveDefinition = {
	WaveId: WaveId,
	DisplayName: string,
	SpawnRequests: { SpawnRequestDefinition },
	ClearCondition: ClearCondition,
	NextWaveId: WaveId?,
}

type WaveDefinitionMap = { [WaveId]: WaveDefinition }

local Wave01RequestMetadata = table.freeze({
	Source = "WaveManager",
	WaveId = "WAVE_01",
})

local Wave01SpawnRequests: { SpawnRequestDefinition } = table.freeze({
	table.freeze({
		FormationId = "TARGET_DRONE_LINE",
		PathId = "STRAIGHT",
		EnemyType = "TARGET_DRONE",
		SpawnCount = 1,
		SpawnInterval = 0,
		StartDistance = 0,
		Metadata = Wave01RequestMetadata,
	}),
})

local Wave01: WaveDefinition = table.freeze({
	WaveId = "WAVE_01",
	DisplayName = "Wave 1",
	SpawnRequests = Wave01SpawnRequests,
	ClearCondition = "ALL_ENEMIES_DEFEATED",
	NextWaveId = "WAVE_02",
})

local Wave02RequestMetadata = table.freeze({
	Source = "WaveManager",
	WaveId = "WAVE_02",
})

local Wave02SpawnRequests: { SpawnRequestDefinition } = table.freeze({
	table.freeze({
		FormationId = "TARGET_DRONE_LINE",
		PathId = "STRAIGHT",
		EnemyType = "TARGET_DRONE",
		SpawnCount = 1,
		SpawnInterval = 0,
		StartDistance = 0,
		Metadata = Wave02RequestMetadata,
	}),
})

local Wave02: WaveDefinition = table.freeze({
	WaveId = "WAVE_02",
	DisplayName = "Wave 2",
	SpawnRequests = Wave02SpawnRequests,
	ClearCondition = "ALL_ENEMIES_DEFEATED",
	NextWaveId = "WAVE_03",
})

local Wave03RequestMetadata = table.freeze({
	Source = "WaveManager",
	WaveId = "WAVE_03",
})

local Wave03SpawnRequests: { SpawnRequestDefinition } = table.freeze({
	table.freeze({
		FormationId = "TARGET_DRONE_LINE",
		PathId = "STRAIGHT",
		EnemyType = "TARGET_DRONE",
		SpawnCount = 1,
		SpawnInterval = 0,
		StartDistance = 0,
		Metadata = Wave03RequestMetadata,
	}),
})

local Wave03: WaveDefinition = table.freeze({
	WaveId = "WAVE_03",
	DisplayName = "Wave 3",
	SpawnRequests = Wave03SpawnRequests,
	ClearCondition = "ALL_ENEMIES_DEFEATED",
	NextWaveId = nil,
})

local Waves: WaveDefinitionMap = table.freeze({
	WAVE_01 = Wave01,
	WAVE_02 = Wave02,
	WAVE_03 = Wave03,
})

local WaveIds: { WaveId } = {}
for waveId in Waves do
	table.insert(WaveIds, waveId)
end
table.sort(WaveIds)
table.freeze(WaveIds)

local WaveConfig = {}

function WaveConfig.Get(waveId: WaveId): WaveDefinition?
	return Waves[waveId]
end

function WaveConfig.Has(waveId: WaveId): boolean
	return Waves[waveId] ~= nil
end

function WaveConfig.GetAllIds(): { WaveId }
	return WaveIds
end

return table.freeze(WaveConfig)
