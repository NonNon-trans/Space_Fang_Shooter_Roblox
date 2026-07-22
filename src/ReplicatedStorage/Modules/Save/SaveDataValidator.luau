--!strict

local StageDatabase = require(script.Parent.Parent.StageDatabase)
local SaveDataDefaults = require(script.Parent.SaveDataDefaults)

export type ValidationResult = {
	Valid: boolean,
	Reason: string?,
}

local SaveDataValidator = {}

local function failure(reason: string): ValidationResult
	return table.freeze({
		Valid = false,
		Reason = reason,
	})
end

function SaveDataValidator.IsValidDifficulty(value: any): boolean
	return value == "EASY" or value == "NORMAL" or value == "HARD"
end

function SaveDataValidator.Validate(value: any): ValidationResult
	if typeof(value) ~= "table" then
		return failure("SaveData must be a table.")
	end
	if typeof(value.Version) ~= "number" or value.Version ~= SaveDataDefaults.CURRENT_VERSION then
		return failure("SaveData Version is missing or unsupported.")
	end
	if typeof(value.UnlockedStages) ~= "table" or typeof(value.ClearedStages) ~= "table" then
		return failure("SaveData stage collections are missing or invalid.")
	end

	local expectedStageCount = 0
	for _, definition in StageDatabase.GetAllStages() do
		expectedStageCount += 1
		local stageId = definition.StageId
		if typeof(value.UnlockedStages[stageId]) ~= "boolean" then
			return failure(`UnlockedStages is missing {stageId}.`)
		end
		local clearState = value.ClearedStages[stageId]
		if typeof(clearState) ~= "table" then
			return failure(`ClearedStages is missing {stageId}.`)
		end
		for _, difficulty in SaveDataDefaults.DIFFICULTIES do
			if typeof(clearState[difficulty]) ~= "boolean" then
				return failure(`ClearedStages.{stageId}.{difficulty} is invalid.`)
			end
		end
	end

	local unlockedCount = 0
	for stageId, unlocked in value.UnlockedStages do
		if not StageDatabase.IsValidStage(stageId) or typeof(unlocked) ~= "boolean" then
			return failure("UnlockedStages contains an unknown StageId or invalid value.")
		end
		unlockedCount += 1
	end
	local clearedCount = 0
	for stageId, clearState in value.ClearedStages do
		if not StageDatabase.IsValidStage(stageId) or typeof(clearState) ~= "table" then
			return failure("ClearedStages contains an unknown StageId or invalid value.")
		end
		for difficulty, cleared in clearState do
			if not SaveDataValidator.IsValidDifficulty(difficulty) or typeof(cleared) ~= "boolean" then
				return failure("ClearedStages contains an unknown Difficulty or invalid value.")
			end
		end
		clearedCount += 1
	end
	if unlockedCount ~= expectedStageCount or clearedCount ~= expectedStageCount then
		return failure("SaveData stage collection size is invalid.")
	end
	return table.freeze({ Valid = true })
end

return table.freeze(SaveDataValidator)
