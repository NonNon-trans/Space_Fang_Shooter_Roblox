--!strict

export type StageId = string
export type StageDefinition = {
	StageId: StageId,
	DisplayName: string,
	DisplayOrder: number,
	Description: string?,
}

local Definitions: { StageDefinition } = table.freeze({
	table.freeze({
		StageId = "STAGE_01",
		DisplayName = "Stage 1",
		DisplayOrder = 1,
		Description = "First sortie",
	}),
	table.freeze({
		StageId = "STAGE_02",
		DisplayName = "Stage 2",
		DisplayOrder = 2,
		Description = "Locked",
	}),
	table.freeze({
		StageId = "STAGE_03",
		DisplayName = "Stage 3",
		DisplayOrder = 3,
		Description = "Locked",
	}),
})

local ById: { [StageId]: StageDefinition } = {}
for _, definition in Definitions do
	ById[definition.StageId] = definition
end
table.freeze(ById)

local StageDatabase = {}

function StageDatabase.GetStage(stageId: any): StageDefinition?
	if typeof(stageId) ~= "string" or stageId == "" then
		return nil
	end
	return ById[stageId]
end

function StageDatabase.GetAllStages(): { StageDefinition }
	return Definitions
end

function StageDatabase.IsValidStage(stageId: any): boolean
	return StageDatabase.GetStage(stageId) ~= nil
end

return table.freeze(StageDatabase)
