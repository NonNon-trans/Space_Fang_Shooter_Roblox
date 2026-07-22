--!strict

export type StageId = string
export type WaveId = string
export type BossId = string
export type ClearCondition = "BossDefeated"

export type StageDefinition = {
	StageId: StageId,
	DisplayName: string,
	BackgroundId: string,
	WaveIds: { WaveId },
	BossId: BossId?,
	ClearCondition: ClearCondition,
	NextStageId: StageId?,
}

export type StageSnapshot = {
	StageId: StageId,
	DisplayName: string,
	WaveCount: number,
	HasBoss: boolean,
	BackgroundId: string,
}

type StageDefinitionMap = { [StageId]: StageDefinition }

local Stage01WaveIds: { WaveId } = table.freeze({
	"WAVE_01",
	"WAVE_02",
	"WAVE_03",
})

local Stage01: StageDefinition = table.freeze({
	StageId = "STAGE_01",
	DisplayName = "Stage 1",
	BackgroundId = "SPACE_01",
	WaveIds = Stage01WaveIds,
	BossId = "BOSS_01",
	ClearCondition = "BossDefeated",
	NextStageId = nil,
})

local Stages: StageDefinitionMap = table.freeze({
	STAGE_01 = Stage01,
})

local StageIds: { StageId } = {}
for stageId in Stages do
	table.insert(StageIds, stageId)
end
table.sort(StageIds)
table.freeze(StageIds)

local StageConfig = {}

function StageConfig.Get(stageId: StageId): StageDefinition?
	return Stages[stageId]
end

function StageConfig.Has(stageId: StageId): boolean
	return Stages[stageId] ~= nil
end

function StageConfig.GetAllIds(): { StageId }
	return StageIds
end

function StageConfig.GetSnapshot(stageId: StageId): StageSnapshot?
	local stage = Stages[stageId]
	if stage == nil then
		return nil
	end

	return table.freeze({
		StageId = stage.StageId,
		DisplayName = stage.DisplayName,
		WaveCount = #stage.WaveIds,
		HasBoss = stage.BossId ~= nil,
		BackgroundId = stage.BackgroundId,
	})
end

return table.freeze(StageConfig)
