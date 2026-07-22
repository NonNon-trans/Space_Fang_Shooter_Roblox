--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Modules = ReplicatedStorage.Modules

local StageConfig = require(Modules.StageConfig)
local ValidationResult = require(script.Parent.ValidationResult)

type StageDefinition = StageConfig.StageDefinition
export type ValidationResult = ValidationResult.ValidationResult

local StageConfigValidator = {}

local function validateDefinitions(definitions: { any }): { string }
	local errors: { string } = {}
	local ids: { [string]: boolean } = {}

	for _, definition in definitions do
		if typeof(definition) ~= "table" then
			table.insert(errors, "INVALID_DEFINITION_TYPE")
			continue
		end

		local stageId = definition.StageId
		if typeof(stageId) ~= "string" or stageId == "" then
			table.insert(errors, "INVALID_STAGE_ID")
		elseif ids[stageId] then
			table.insert(errors, `DUPLICATE_STAGE_ID:{stageId}`)
		else
			ids[stageId] = true
		end

		if typeof(definition.DisplayName) ~= "string" or definition.DisplayName == "" then
			table.insert(errors, `INVALID_DISPLAY_NAME:{tostring(stageId)}`)
		end
		if typeof(definition.BackgroundId) ~= "string" or definition.BackgroundId == "" then
			table.insert(errors, `INVALID_BACKGROUND_ID:{tostring(stageId)}`)
		end
		if definition.BossId ~= nil and (typeof(definition.BossId) ~= "string" or definition.BossId == "") then
			table.insert(errors, `INVALID_BOSS_ID:{tostring(stageId)}`)
		end
		if definition.ClearCondition ~= "BossDefeated" then
			table.insert(errors, `INVALID_CLEAR_CONDITION:{tostring(stageId)}`)
		end

		local waveIds = definition.WaveIds
		if typeof(waveIds) ~= "table" or #waveIds == 0 then
			table.insert(errors, `INVALID_WAVE_IDS:{tostring(stageId)}`)
		else
			local seenWaveIds: { [string]: boolean } = {}
			for _, waveId in waveIds do
				if typeof(waveId) ~= "string" or waveId == "" then
					table.insert(errors, `INVALID_WAVE_ID:{tostring(stageId)}`)
				elseif seenWaveIds[waveId] then
					table.insert(errors, `DUPLICATE_WAVE_ID:{waveId}`)
				else
					seenWaveIds[waveId] = true
				end
			end
		end
	end

	for _, definition in definitions do
		if typeof(definition) == "table" then
			local nextStageId = definition.NextStageId
			if nextStageId ~= nil and (typeof(nextStageId) ~= "string" or not ids[nextStageId]) then
				table.insert(errors, `NEXT_STAGE_NOT_FOUND:{tostring(nextStageId)}`)
			end
		end
	end

	return errors
end

local function makeDefinition(stageId: string, nextStageId: string?): StageDefinition
	return {
		StageId = stageId,
		DisplayName = stageId,
		BackgroundId = "TEST_BACKGROUND",
		WaveIds = { "TEST_WAVE_01" },
		BossId = "TEST_BOSS",
		ClearCondition = "BossDefeated",
		NextStageId = nextStageId,
	}
end

function StageConfigValidator.Validate(): ValidationResult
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

	local ids = StageConfig.GetAllIds()
	check(table.isfrozen(ids) and #ids > 0, "SC-01", "StageId collection is empty or mutable")
	check(StageConfig.Get("__MISSING_STAGE__") == nil, "SC-02", "unknown StageId was resolved")

	local productionValid = true
	local frozenValid = true
	local duplicateFree = true
	local nextStageValid = true
	local seenIds: { [string]: boolean } = {}
	local productionWaveReferenceCount = 0
	for _, stageId in ids do
		local definition = StageConfig.Get(stageId)
		if definition == nil then
			productionValid = false
			continue
		end

		if seenIds[definition.StageId] then
			duplicateFree = false
		end
		seenIds[definition.StageId] = true
		productionValid = productionValid
			and definition.StageId == stageId
			and definition.DisplayName ~= ""
			and definition.BackgroundId ~= ""
			and definition.BossId ~= ""
			and definition.ClearCondition == "BossDefeated"
			and #definition.WaveIds > 0
		productionWaveReferenceCount += #definition.WaveIds
		frozenValid = frozenValid and table.isfrozen(definition) and table.isfrozen(definition.WaveIds)
		nextStageValid = nextStageValid
			and (definition.NextStageId == nil or StageConfig.Has(definition.NextStageId))
	end
	check(productionValid, "SC-03", "production StageDefinition fields are inconsistent")
	check(frozenValid, "SC-04", "production StageDefinition or WaveIds is mutable")
	check(duplicateFree, "SC-05", "production StageId values are duplicated")
	check(nextStageValid, "SC-06", "NextStageId does not resolve through StageConfig")

	local snapshot = StageConfig.GetSnapshot("STAGE_01")
	check(snapshot ~= nil and table.isfrozen(snapshot), "SC-07", "StageSnapshot is missing or mutable")
	check(#validateDefinitions({ makeDefinition("TEST_STAGE", nil) }) == 0, "SC-08", "valid definition was rejected")

	local duplicate = makeDefinition("DUPLICATE", nil)
	check(#validateDefinitions({ duplicate, duplicate }) > 0, "SC-09", "duplicate StageId was not detected")

	local emptyId: any = makeDefinition("EMPTY", nil)
	emptyId.StageId = ""
	check(#validateDefinitions({ emptyId }) > 0, "SC-10", "empty StageId was not detected")

	local invalidFields: any = makeDefinition("INVALID_FIELDS", nil)
	invalidFields.DisplayName = ""
	invalidFields.BackgroundId = nil
	invalidFields.BossId = 123
	check(#validateDefinitions({ invalidFields }) >= 3, "SC-11", "invalid scalar fields were not detected")

	local invalidWaves: any = makeDefinition("INVALID_WAVES", nil)
	invalidWaves.WaveIds = { "TEST_WAVE_01", "TEST_WAVE_01", "" }
	check(#validateDefinitions({ invalidWaves }) >= 2, "SC-12", "invalid or duplicate WaveIds were not detected")

	local emptyWaves: any = makeDefinition("EMPTY_WAVES", nil)
	emptyWaves.WaveIds = {}
	check(#validateDefinitions({ emptyWaves }) > 0, "SC-13", "empty WaveIds were not detected")

	local invalidClear: any = makeDefinition("INVALID_CLEAR", nil)
	invalidClear.ClearCondition = "INVALID"
	check(#validateDefinitions({ invalidClear }) > 0, "SC-14", "invalid ClearCondition was not detected")

	local missingNext = makeDefinition("MISSING_NEXT", "__MISSING_STAGE__")
	check(#validateDefinitions({ missingNext }) > 0, "SC-15", "missing NextStageId was not detected")

	local nilFields: any = {
		StageId = nil,
		DisplayName = nil,
		BackgroundId = nil,
		WaveIds = nil,
		BossId = nil,
		ClearCondition = nil,
		NextStageId = nil,
	}
	check(#validateDefinitions({ nilFields }) > 0, "SC-16", "nil required fields were not detected")

	return ValidationResult.Make(total, failures, {
		ProductionStageCount = #ids,
		ProductionWaveReferenceCount = productionWaveReferenceCount,
		RejectedInvalidDefinitions = 7,
	})
end

return table.freeze(StageConfigValidator)
