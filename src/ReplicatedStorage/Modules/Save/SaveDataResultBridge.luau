--!strict

local Logger = require(script.Parent.Parent.Logger)
local StageDatabase = require(script.Parent.Parent.StageDatabase)
local SaveDataService = require(script.Parent.SaveDataService)

local Log = Logger.new("SaveDataResultBridge")
local SaveDataResultBridge = {}

local function getNextStageId(stageId: string): string?
	local current = StageDatabase.GetStage(stageId)
	if current == nil then
		return nil
	end
	for _, definition in StageDatabase.GetAllStages() do
		if definition.DisplayOrder == current.DisplayOrder + 1 then
			return definition.StageId
		end
	end
	return nil
end

function SaveDataResultBridge.Process(resultData: any, fallbackStageId: any, difficulty: any): boolean
	if typeof(resultData) ~= "table" or typeof(resultData.Result) ~= "string" then
		Log:Warn("Warning: Invalid Result data was rejected.")
		return false
	end
	if string.upper(resultData.Result) ~= "CLEAR" then
		return true
	end
	local stageId = if StageDatabase.IsValidStage(resultData.Stage) then resultData.Stage else fallbackStageId
	if not StageDatabase.IsValidStage(stageId) then
		Log:Warn("Warning: Result progress has no valid StageId.")
		return false
	end
	if not SaveDataService.SetCleared(stageId, difficulty) then
		return false
	end
	local nextStageId = getNextStageId(stageId)
	if nextStageId ~= nil and not SaveDataService.UnlockStage(nextStageId) then
		return false
	end
	if not SaveDataService.Save() then
		return false
	end
	Log:Info("Result progress saved.", "StageId:", stageId, "Difficulty:", difficulty)
	return true
end

return table.freeze(SaveDataResultBridge)
