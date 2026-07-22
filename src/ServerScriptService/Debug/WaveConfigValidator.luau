--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Modules = ReplicatedStorage.Modules

local FormationConfig = require(Modules.FormationConfig)
local PathConfig = require(Modules.PathConfig)
local WaveConfig = require(Modules.WaveConfig)
local ValidationResult = require(script.Parent.ValidationResult)

type WaveDefinition = WaveConfig.WaveDefinition
type SpawnRequestDefinition = WaveConfig.SpawnRequestDefinition
export type ValidationResult = ValidationResult.ValidationResult

local WaveConfigValidator = {}

local function isFinite(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge
end

local function validateDefinitions(definitions: { WaveDefinition }): { string }
	local errors: { string } = {}
	local ids: { [string]: boolean } = {}
	for _, definition in definitions do
		if ids[definition.WaveId] then
			table.insert(errors, `DUPLICATE_WAVE_ID:{definition.WaveId}`)
		end
		ids[definition.WaveId] = true
	end

	for _, definition in definitions do
		if definition.WaveId == "" then
			table.insert(errors, "EMPTY_WAVE_ID")
		end
		if definition.DisplayName == "" then
			table.insert(errors, `EMPTY_DISPLAY_NAME:{definition.WaveId}`)
		end
		if #definition.SpawnRequests == 0 then
			table.insert(errors, `EMPTY_SPAWN_REQUESTS:{definition.WaveId}`)
		end
		if definition.ClearCondition ~= "ALL_ENEMIES_DEFEATED" then
			table.insert(errors, `INVALID_CLEAR_CONDITION:{definition.WaveId}`)
		end
		if definition.NextWaveId ~= nil and not ids[definition.NextWaveId] then
			table.insert(errors, `NEXT_WAVE_NOT_FOUND:{definition.NextWaveId}`)
		end

		for _, request in definition.SpawnRequests do
			if not isFinite(request.SpawnCount) or request.SpawnCount % 1 ~= 0 or request.SpawnCount <= 0 then
				table.insert(errors, `INVALID_SPAWN_COUNT:{definition.WaveId}`)
			end
			if not isFinite(request.SpawnInterval) or request.SpawnInterval < 0 then
				table.insert(errors, `INVALID_SPAWN_INTERVAL:{definition.WaveId}`)
			end
			if not isFinite(request.StartDistance) or request.StartDistance < 0 then
				table.insert(errors, `INVALID_START_DISTANCE:{definition.WaveId}`)
			end
		end
	end
	return errors
end

local function makeRequest(): SpawnRequestDefinition
	return {
		FormationId = "TARGET_DRONE_LINE",
		PathId = "STRAIGHT",
		EnemyType = "TARGET_DRONE",
		SpawnCount = 1,
		SpawnInterval = 0,
		StartDistance = 0,
	}
end

local function makeDefinition(waveId: string, nextWaveId: string?): WaveDefinition
	return {
		WaveId = waveId,
		DisplayName = waveId,
		SpawnRequests = { makeRequest() },
		ClearCondition = "ALL_ENEMIES_DEFEATED",
		NextWaveId = nextWaveId,
	}
end

function WaveConfigValidator.Validate(): ValidationResult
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

	local ids = WaveConfig.GetAllIds()
	check(table.isfrozen(ids) and #ids > 0, "WC-01", "WaveId collection is empty or mutable")
	check(WaveConfig.Get("__MISSING_WAVE__") == nil, "WC-02", "unknown WaveId was resolved")

	local productionValid = true
	local identifiersValid = true
	local frozenValid = true
	local nextWaveValid = true
	for _, waveId in ids do
		local definition = WaveConfig.Get(waveId)
		if definition == nil then
			productionValid = false
			continue
		end
		productionValid = productionValid
			and definition.WaveId == waveId
			and definition.DisplayName ~= ""
			and #definition.SpawnRequests > 0
			and definition.ClearCondition == "ALL_ENEMIES_DEFEATED"
		frozenValid = frozenValid and table.isfrozen(definition) and table.isfrozen(definition.SpawnRequests)
		if definition.NextWaveId ~= nil then
			nextWaveValid = nextWaveValid and WaveConfig.Has(definition.NextWaveId)
		end
		for _, request in definition.SpawnRequests do
			local formation = FormationConfig.Get(request.FormationId)
			identifiersValid = identifiersValid
				and formation ~= nil
				and PathConfig.Has(request.PathId)
				and formation.PathId == request.PathId
				and formation.EnemyId == request.EnemyType
			frozenValid = frozenValid and table.isfrozen(request)
		end
	end
	check(productionValid, "WC-03", "production WaveDefinition fields are inconsistent")
	check(identifiersValid, "WC-04", "SpawnRequest identifiers do not resolve")
	check(frozenValid, "WC-05", "production WaveConfig is not deeply frozen")
	check(nextWaveValid, "WC-06", "production NextWaveId does not resolve")
	check(validateDefinitions({ makeDefinition("TEST_1", "TEST_2"), makeDefinition("TEST_2", nil) })[1] == nil, "WC-07", "valid two-Wave chain was rejected")

	local missingNext = makeDefinition("TEST_1", "__MISSING_NEXT__")
	check(#validateDefinitions({ missingNext }) > 0, "WC-08", "missing NextWaveId was not detected")

	local duplicate = makeDefinition("DUPLICATE", nil)
	check(#validateDefinitions({ duplicate, duplicate }) > 0, "WC-09", "duplicate WaveId was not detected")

	local emptyRequests = makeDefinition("EMPTY", nil)
	emptyRequests.SpawnRequests = {}
	check(#validateDefinitions({ emptyRequests }) > 0, "WC-10", "empty SpawnRequests was not detected")

	local invalidCount = makeDefinition("INVALID_COUNT", nil)
	invalidCount.SpawnRequests[1].SpawnCount = 0
	check(#validateDefinitions({ invalidCount }) > 0, "WC-11", "invalid SpawnCount was not detected")

	local invalidInterval = makeDefinition("INVALID_INTERVAL", nil)
	invalidInterval.SpawnRequests[1].SpawnInterval = math.huge
	check(#validateDefinitions({ invalidInterval }) > 0, "WC-12", "invalid SpawnInterval was not detected")

	local invalidDistance = makeDefinition("INVALID_DISTANCE", nil)
	invalidDistance.SpawnRequests[1].StartDistance = -1
	check(#validateDefinitions({ invalidDistance }) > 0, "WC-13", "invalid StartDistance was not detected")

	return ValidationResult.Make(total, failures, {
		ProductionWaveCount = #ids,
		TestWaveCount = 2,
		RejectedInvalidDefinitions = 6,
	})
end

return table.freeze(WaveConfigValidator)
