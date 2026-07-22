--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Modules = ReplicatedStorage.Modules

local GameConfig = require(Modules.GameConfig)
local WaveConfig = require(Modules.WaveConfig)
local ValidationResult = require(script.Parent.ValidationResult)

type GameDefinition = GameConfig.GameDefinition
export type ValidationResult = ValidationResult.ValidationResult

local GameConfigValidator = {}

local function validateDefinitions(definitions: { any }): { string }
	local errors: { string } = {}
	local ids: { [string]: boolean } = {}

	for _, definition in definitions do
		if typeof(definition) ~= "table" then
			table.insert(errors, "INVALID_DEFINITION_TYPE")
			continue
		end

		local gameId = definition.GameId
		if typeof(gameId) ~= "string" or gameId == "" then
			table.insert(errors, "INVALID_GAME_ID")
		elseif ids[gameId] then
			table.insert(errors, `DUPLICATE_GAME_ID:{gameId}`)
		else
			ids[gameId] = true
		end

		if typeof(definition.DisplayName) ~= "string" or definition.DisplayName == "" then
			table.insert(errors, `INVALID_DISPLAY_NAME:{tostring(gameId)}`)
		end
		if typeof(definition.FirstWaveId) ~= "string" or not WaveConfig.Has(definition.FirstWaveId) then
			table.insert(errors, `FIRST_WAVE_NOT_FOUND:{tostring(definition.FirstWaveId)}`)
		end
		if definition.ClearCondition ~= "ALL_WAVES_COMPLETED" then
			table.insert(errors, `INVALID_CLEAR_CONDITION:{tostring(gameId)}`)
		end
		if definition.FailureCondition ~= "NONE" then
			table.insert(errors, `INVALID_FAILURE_CONDITION:{tostring(gameId)}`)
		end
	end

	return errors
end

local function makeDefinition(gameId: string): GameDefinition
	return {
		GameId = gameId,
		DisplayName = gameId,
		FirstWaveId = "WAVE_01",
		ClearCondition = "ALL_WAVES_COMPLETED",
		FailureCondition = "NONE",
	}
end

function GameConfigValidator.Validate(): ValidationResult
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

	local ids = GameConfig.GetAllIds()
	check(table.isfrozen(ids) and #ids > 0, "GC-01", "GameId collection is empty or mutable")
	check(GameConfig.Get("__MISSING_GAME__") == nil, "GC-02", "unknown GameId was resolved")
	check(GameConfig.Has(GameConfig.DefaultGameId), "GC-03", "DefaultGameId does not resolve")

	local productionValid = true
	local referencesValid = true
	local frozenValid = true
	local seenIds: { [string]: boolean } = {}
	local duplicateFree = true
	for _, gameId in ids do
		local definition = GameConfig.Get(gameId)
		if definition == nil then
			productionValid = false
			continue
		end

		if seenIds[definition.GameId] then
			duplicateFree = false
		end
		seenIds[definition.GameId] = true
		productionValid = productionValid
			and definition.GameId == gameId
			and definition.DisplayName ~= ""
			and definition.ClearCondition == "ALL_WAVES_COMPLETED"
			and definition.FailureCondition == "NONE"
		referencesValid = referencesValid and WaveConfig.Has(definition.FirstWaveId)
		frozenValid = frozenValid and table.isfrozen(definition)
	end
	check(productionValid, "GC-04", "production GameDefinition fields are inconsistent")
	check(referencesValid, "GC-05", "FirstWaveId does not resolve through WaveConfig")
	check(frozenValid, "GC-06", "production GameDefinition is mutable")
	check(duplicateFree, "GC-07", "production GameId values are duplicated")
	check(#validateDefinitions({ makeDefinition("TEST_GAME") }) == 0, "GC-08", "valid definition was rejected")

	local duplicate = makeDefinition("DUPLICATE")
	check(#validateDefinitions({ duplicate, duplicate }) > 0, "GC-09", "duplicate GameId was not detected")

	local emptyId: any = makeDefinition("EMPTY")
	emptyId.GameId = ""
	check(#validateDefinitions({ emptyId }) > 0, "GC-10", "empty GameId was not detected")

	local missingWave: any = makeDefinition("MISSING_WAVE")
	missingWave.FirstWaveId = "__MISSING_WAVE__"
	check(#validateDefinitions({ missingWave }) > 0, "GC-11", "missing FirstWaveId was not detected")

	local invalidClear: any = makeDefinition("INVALID_CLEAR")
	invalidClear.ClearCondition = "INVALID"
	check(#validateDefinitions({ invalidClear }) > 0, "GC-12", "invalid ClearCondition was not detected")

	local invalidFailure: any = makeDefinition("INVALID_FAILURE")
	invalidFailure.FailureCondition = "INVALID"
	check(#validateDefinitions({ invalidFailure }) > 0, "GC-13", "invalid FailureCondition was not detected")
	local nilFields: any = {
		GameId = nil,
		DisplayName = nil,
		FirstWaveId = nil,
		ClearCondition = nil,
		FailureCondition = nil,
	}
	check(#validateDefinitions({ nilFields }) > 0, "GC-14", "nil fields were not detected")

	return ValidationResult.Make(total, failures, {
		ProductionGameCount = #ids,
		RejectedInvalidDefinitions = 6,
	})
end

return table.freeze(GameConfigValidator)
