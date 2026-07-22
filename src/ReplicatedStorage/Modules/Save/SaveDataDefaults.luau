--!strict

local StageDatabase = require(script.Parent.Parent.StageDatabase)

export type Difficulty = "EASY" | "NORMAL" | "HARD"
export type DifficultyClearState = {
	EASY: boolean,
	NORMAL: boolean,
	HARD: boolean,
}
export type SaveData = {
	Version: number,
	UnlockedStages: { [string]: boolean },
	ClearedStages: { [string]: DifficultyClearState },
}

local CURRENT_VERSION = 1
local DIFFICULTIES: { Difficulty } = table.freeze({ "EASY", "NORMAL", "HARD" })

local SaveDataDefaults = {
	CURRENT_VERSION = CURRENT_VERSION,
	DIFFICULTIES = DIFFICULTIES,
}

function SaveDataDefaults.Create(): SaveData
	local unlockedStages: { [string]: boolean } = {}
	local clearedStages: { [string]: DifficultyClearState } = {}
	for _, definition in StageDatabase.GetAllStages() do
		unlockedStages[definition.StageId] = definition.StageId == "STAGE_01"
		clearedStages[definition.StageId] = {
			EASY = false,
			NORMAL = false,
			HARD = false,
		}
	end
	return {
		Version = CURRENT_VERSION,
		UnlockedStages = unlockedStages,
		ClearedStages = clearedStages,
	}
end

return table.freeze(SaveDataDefaults)
