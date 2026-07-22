--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Save = ReplicatedStorage.Modules.Save
local SaveDataDefaults = require(Save.SaveDataDefaults)
local SaveDataMigration = require(Save.SaveDataMigration)
local SaveDataResultBridge = require(Save.SaveDataResultBridge)
local SaveDataSerializer = require(Save.SaveDataSerializer)
local SaveDataService = require(Save.SaveDataService)
local SaveDataValidator = require(Save.SaveDataValidator)
local UnlockProvider = require(ReplicatedStorage.Modules.UnlockProvider)
local ValidationResult = require(script.Parent.ValidationResult)

export type ValidationResult = ValidationResult.ValidationResult

local SaveDataSystemValidator = {}

function SaveDataSystemValidator.Validate(): ValidationResult
	if not RunService:IsStudio() then
		return ValidationResult.Make(0, {}, {})
	end

	local total = 0
	local failures: { string } = {}
	local function check(condition: boolean, id: string, message: string): ()
		total += 1
		if not condition then
			table.insert(failures, `{id}: {message}`)
		end
	end

	local storage: { [string]: string } = {}
	local testLoadReentry = false
	local testSaveReentry = false
	local nestedLoadRejected = false
	local nestedSaveRejected = false
	local provider = {
		Save = function(key: string, value: string): boolean
			if testSaveReentry then
				testSaveReentry = false
				nestedSaveRejected = not SaveDataService.Save()
			end
			storage[key] = value
			return true
		end,
		Load = function(key: string): string?
			if testLoadReentry then
				testLoadReentry = false
				nestedLoadRejected = not SaveDataService.Load()
			end
			return storage[key]
		end,
		Delete = function(key: string): boolean
			storage[key] = nil
			return true
		end,
		Exists = function(key: string): boolean
			return storage[key] ~= nil
		end,
	}

	local succeeded, failure = xpcall(function(): ()
		SaveDataService.Destroy()
		check(SaveDataService.Initialize(provider), "SD-01", "Initialize failed")
		check(SaveDataService.Initialize(provider), "SD-02", "duplicate Initialize was not idempotent")
		testLoadReentry = true
		check(SaveDataService.Load() and nestedLoadRejected, "SD-03", "Load or duplicate Load protection failed")

		local defaults = SaveDataService.GetSnapshot()
		check(defaults ~= nil and defaults.Version == 1, "SD-04", "default Version is invalid")
		check(
			defaults ~= nil
				and defaults.UnlockedStages.STAGE_01
				and not defaults.UnlockedStages.STAGE_02
				and not defaults.UnlockedStages.STAGE_03,
			"SD-05",
			"default unlock state is invalid"
		)
		check(
			defaults ~= nil
				and not defaults.ClearedStages.STAGE_01.EASY
				and not defaults.ClearedStages.STAGE_02.NORMAL
				and not defaults.ClearedStages.STAGE_03.HARD,
			"SD-06",
			"default clear state is invalid"
		)
		check(
			defaults ~= nil
				and table.isfrozen(defaults)
				and table.isfrozen(defaults.UnlockedStages)
				and table.isfrozen(defaults.ClearedStages.STAGE_01),
			"SD-07",
			"Snapshot is not recursively frozen"
		)
		local mutationSucceeded = false
		if defaults ~= nil then
			mutationSucceeded = pcall(function(): ()
				defaults.UnlockedStages.STAGE_02 = true
			end)
		end
		check(not mutationSucceeded and not SaveDataService.IsStageUnlocked("STAGE_02"), "SD-08", "Snapshot was mutable")

		check(not SaveDataService.UnlockStage(nil), "SD-09", "nil StageId was accepted")
		check(not SaveDataService.UnlockStage(""), "SD-10", "empty StageId was accepted")
		check(not SaveDataService.UnlockStage("STAGE_99"), "SD-11", "unknown StageId was accepted")
		check(not SaveDataService.SetCleared("STAGE_01", nil), "SD-12", "nil Difficulty was accepted")
		check(not SaveDataService.SetCleared("STAGE_01", ""), "SD-13", "empty Difficulty was accepted")
		check(not SaveDataService.SetCleared("STAGE_01", "EXTREME"), "SD-14", "unknown Difficulty was accepted")

		check(SaveDataService.SetCleared("STAGE_01", "EASY"), "SD-15", "EASY clear failed")
		check(SaveDataService.SetCleared("STAGE_01", "NORMAL"), "SD-16", "NORMAL clear failed")
		check(SaveDataService.SetCleared("STAGE_01", "HARD"), "SD-17", "HARD clear failed")
		check(
			SaveDataService.IsCleared("STAGE_01", "EASY")
				and SaveDataService.IsCleared("STAGE_01", "NORMAL")
				and SaveDataService.IsCleared("STAGE_01", "HARD"),
			"SD-18",
			"difficulty clear state could not be read"
		)
		check(SaveDataService.UnlockStage("STAGE_02"), "SD-19", "Stage2 unlock failed")
		testSaveReentry = true
		check(SaveDataService.Save() and nestedSaveRejected, "SD-20", "Save or duplicate Save protection failed")
		check(SaveDataService.SetCleared("STAGE_02", "EASY"), "SD-21", "post-Save mutation failed")
		check(SaveDataService.Load(), "SD-22", "saved data could not be loaded")
		check(
			SaveDataService.IsStageUnlocked("STAGE_02")
				and SaveDataService.IsCleared("STAGE_01", "HARD")
				and not SaveDataService.IsCleared("STAGE_02", "EASY"),
			"SD-23",
			"Save to Load round-trip did not restore the saved snapshot"
		)

		check(UnlockProvider.Initialize(nil), "SD-24", "UnlockProvider Initialize failed")
		check(
			UnlockProvider.IsStageUnlocked("STAGE_01") and UnlockProvider.IsStageUnlocked("STAGE_02"),
			"SD-25",
			"UnlockProvider did not delegate to SaveDataService"
		)
		check(
			SaveDataResultBridge.Process({ Stage = "STAGE_02", Result = "CLEAR" }, nil, "NORMAL"),
			"SD-26",
			"Result bridge failed"
		)
		check(
			SaveDataService.IsCleared("STAGE_02", "NORMAL") and SaveDataService.IsStageUnlocked("STAGE_03"),
			"SD-27",
			"Result clear order did not record clear and unlock next Stage"
		)

		local created = SaveDataDefaults.Create()
		local serialized = SaveDataSerializer.Serialize(created)
		local deserialized = SaveDataSerializer.Deserialize(serialized)
		check(serialized ~= nil and SaveDataValidator.Validate(deserialized).Valid, "SD-28", "Serializer round-trip failed")
		check(SaveDataMigration.Migrate(created, 1) == created, "SD-29", "empty Migration changed current data")
		check(not SaveDataValidator.Validate(nil).Valid, "SD-30", "Validator accepted nil")
		check(not SaveDataValidator.Validate({}).Valid, "SD-31", "Validator accepted an empty table")
		local invalidVersion = SaveDataDefaults.Create()
		invalidVersion.Version = 2
		check(not SaveDataValidator.Validate(invalidVersion).Valid, "SD-32", "Validator accepted an unsupported Version")
		local missingStage = SaveDataDefaults.Create()
		missingStage.UnlockedStages.STAGE_03 = nil
		check(not SaveDataValidator.Validate(missingStage).Valid, "SD-33", "Validator accepted a missing Stage")
		local unknownStage = SaveDataDefaults.Create()
		unknownStage.UnlockedStages.STAGE_99 = false
		check(not SaveDataValidator.Validate(unknownStage).Valid, "SD-34", "Validator accepted an unknown Stage")
		local invalidDifficulty = SaveDataDefaults.Create()
		invalidDifficulty.ClearedStages.STAGE_01.EXTREME = false
		check(not SaveDataValidator.Validate(invalidDifficulty).Valid, "SD-35", "Validator accepted an unknown Difficulty")
		local invalidType = SaveDataDefaults.Create()
		invalidType.UnlockedStages.STAGE_02 = "false" :: any
		check(not SaveDataValidator.Validate(invalidType).Valid, "SD-36", "Validator accepted an invalid type")
		check(SaveDataService.Reset(), "SD-37", "Reset failed")
		check(
			SaveDataService.IsStageUnlocked("STAGE_01")
				and not SaveDataService.IsStageUnlocked("STAGE_02")
				and not SaveDataService.IsCleared("STAGE_01", "EASY"),
			"SD-38",
			"Reset did not restore defaults"
		)
		UnlockProvider.Destroy()
		SaveDataService.Destroy()
		check(
			SaveDataService.GetSnapshot() == nil
				and not SaveDataService.Save()
				and not SaveDataService.UnlockStage("STAGE_01"),
			"SD-39",
			"post-Destroy API was not protected"
		)
		SaveDataService.Destroy()
		check(not SaveDataService.IsInitialized(), "SD-40", "duplicate Destroy changed terminal state")
	end, debug.traceback)
	if not succeeded then
		table.insert(failures, `SD-X: Validator raised an exception: {tostring(failure)}`)
	end

	if UnlockProvider.IsInitialized() then
		UnlockProvider.Destroy()
	end
	if SaveDataService.IsInitialized() then
		SaveDataService.Destroy()
	end
	return ValidationResult.Make(total, failures, {
		SaveDataVersion = SaveDataDefaults.CURRENT_VERSION,
		StageCount = 3,
		DifficultyCount = 3,
	})
end

return table.freeze(SaveDataSystemValidator)
