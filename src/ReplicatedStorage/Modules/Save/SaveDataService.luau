--!strict

local Logger = require(script.Parent.Parent.Logger)
local StageDatabase = require(script.Parent.Parent.StageDatabase)
local SaveDataDefaults = require(script.Parent.SaveDataDefaults)
local SaveDataMigration = require(script.Parent.SaveDataMigration)
local SaveDataRepository = require(script.Parent.SaveDataRepository)
local SaveDataSerializer = require(script.Parent.SaveDataSerializer)
local SaveDataValidator = require(script.Parent.SaveDataValidator)

type Difficulty = SaveDataDefaults.Difficulty
type SaveData = SaveDataDefaults.SaveData
type StorageProvider = SaveDataRepository.StorageProvider

local Log = Logger.new("SaveDataService")
local STORAGE_KEY = "FOUNDATION_PROGRESS_V1"
local SaveDataService = {}

local CurrentData: SaveData? = nil
local Initialized = false
local Destroyed = false
local Loading = false
local Saving = false
local Dirty = false

local function deepCopy(value: any): any
	if typeof(value) ~= "table" then
		return value
	end
	local copy = {}
	for key, child in value do
		copy[deepCopy(key)] = deepCopy(child)
	end
	return copy
end

local function deepFreeze(value: any): any
	if typeof(value) ~= "table" then
		return value
	end
	for _, child in value do
		deepFreeze(child)
	end
	return table.freeze(value)
end

local function available(operation: string): SaveData?
	if not Initialized or Destroyed or CurrentData == nil then
		Log:Warn(`Warning: {operation} was ignored because SaveDataService is unavailable.`)
		return nil
	end
	return CurrentData
end

local function validStage(stageId: any): boolean
	if not StageDatabase.IsValidStage(stageId) then
		Log:Warn("Warning: Unknown StageId was rejected.", stageId)
		return false
	end
	return true
end

local function validDifficulty(difficulty: any): boolean
	if not SaveDataValidator.IsValidDifficulty(difficulty) then
		Log:Warn("Warning: Unknown Difficulty was rejected.", difficulty)
		return false
	end
	return true
end

local function useDefaults(reason: string): ()
	CurrentData = SaveDataDefaults.Create()
	Dirty = true
	Log:Warn("Warning: Default SaveData was restored.", reason)
end

function SaveDataService.Initialize(provider: StorageProvider?): boolean
	if Initialized and not Destroyed then
		Log:Warn("Warning: SaveDataService is already initialized.")
		return true
	end
	if not SaveDataRepository.Initialize(provider) then
		Log:Warn("Warning: SaveDataService initialization failed.")
		return false
	end
	CurrentData = SaveDataDefaults.Create()
	Initialized = true
	Destroyed = false
	Loading = false
	Saving = false
	Dirty = true
	Log:Info("SaveData initialized.")
	return true
end

function SaveDataService.Load(): boolean
	if available("Load") == nil then
		return false
	end
	if Loading then
		Log:Warn("Warning: Duplicate SaveData Load was ignored.")
		return false
	end
	Loading = true
	local repositorySucceeded, serialized = SaveDataRepository.Load(STORAGE_KEY)
	if not repositorySucceeded then
		useDefaults("Repository Load failed.")
		Loading = false
		return true
	end
	if serialized == nil then
		CurrentData = SaveDataDefaults.Create()
		Dirty = true
		Loading = false
		Log:Info("SaveData loaded from defaults.")
		return true
	end

	local decoded = SaveDataSerializer.Deserialize(serialized)
	local migrated = SaveDataMigration.Migrate(decoded, SaveDataDefaults.CURRENT_VERSION)
	local validation = SaveDataValidator.Validate(migrated)
	if not validation.Valid then
		useDefaults(validation.Reason or "Validation failed.")
	else
		CurrentData = deepCopy(migrated) :: SaveData
		Dirty = false
		Log:Info("SaveData loaded.")
	end
	Loading = false
	return true
end

function SaveDataService.Save(): boolean
	local data = available("Save")
	if data == nil then
		return false
	end
	if Saving then
		Log:Warn("Warning: Duplicate SaveData Save was ignored.")
		return false
	end
	Saving = true
	local validation = SaveDataValidator.Validate(data)
	if not validation.Valid then
		useDefaults(validation.Reason or "Validation failed before Save.")
		Saving = false
		return false
	end
	local serialized = SaveDataSerializer.Serialize(data)
	if serialized == nil or not SaveDataRepository.Save(STORAGE_KEY, serialized) then
		Log:Warn("Warning: SaveData Save failed.")
		Saving = false
		return false
	end
	Dirty = false
	Saving = false
	Log:Info("SaveData saved.")
	return true
end

function SaveDataService.Reset(): boolean
	if available("Reset") == nil then
		return false
	end
	if Loading or Saving then
		Log:Warn("Warning: SaveData Reset was ignored during an active operation.")
		return false
	end
	if not SaveDataRepository.Delete(STORAGE_KEY) then
		Log:Warn("Warning: Saved data could not be deleted during Reset.")
		return false
	end
	CurrentData = SaveDataDefaults.Create()
	Dirty = true
	Log:Info("SaveData reset.")
	return true
end

function SaveDataService.GetSnapshot(): SaveData?
	local data = available("GetSnapshot")
	if data == nil then
		return nil
	end
	return deepFreeze(deepCopy(data)) :: SaveData
end

function SaveDataService.IsStageUnlocked(stageId: any): boolean
	local data = available("IsStageUnlocked")
	if data == nil or not validStage(stageId) then
		return false
	end
	return data.UnlockedStages[stageId] == true
end

function SaveDataService.UnlockStage(stageId: any): boolean
	local data = available("UnlockStage")
	if data == nil or not validStage(stageId) then
		return false
	end
	if data.UnlockedStages[stageId] then
		return true
	end
	data.UnlockedStages[stageId] = true
	Dirty = true
	Log:Info("Stage unlocked.", "StageId:", stageId)
	return true
end

function SaveDataService.IsCleared(stageId: any, difficulty: any): boolean
	local data = available("IsCleared")
	if data == nil or not validStage(stageId) or not validDifficulty(difficulty) then
		return false
	end
	return data.ClearedStages[stageId][difficulty] == true
end

function SaveDataService.SetCleared(stageId: any, difficulty: any): boolean
	local data = available("SetCleared")
	if data == nil or not validStage(stageId) or not validDifficulty(difficulty) then
		return false
	end
	local clearState = data.ClearedStages[stageId]
	local validDifficultyValue = difficulty :: Difficulty
	if clearState[validDifficultyValue] then
		return true
	end
	clearState[validDifficultyValue] = true
	Dirty = true
	Log:Info("Stage clear recorded.", "StageId:", stageId, "Difficulty:", difficulty)
	return true
end

function SaveDataService.IsInitialized(): boolean
	return Initialized and not Destroyed and CurrentData ~= nil
end

function SaveDataService.GetStatus(): { [string]: any }
	return table.freeze({
		Initialized = Initialized,
		Destroyed = Destroyed,
		Loading = Loading,
		Saving = Saving,
		Dirty = Dirty,
	})
end

function SaveDataService.Destroy(): ()
	if Destroyed then
		Log:Warn("Warning: SaveDataService is already destroyed.")
		return
	end
	SaveDataRepository.Destroy()
	CurrentData = nil
	Initialized = false
	Destroyed = true
	Loading = false
	Saving = false
	Dirty = false
	Log:Info("SaveData destroyed.")
end

return SaveDataService
