--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Modules = ReplicatedStorage.Modules

local EnemyConfig = require(Modules.EnemyConfig)
local FormationConfig = require(Modules.FormationConfig)

type FormationDefinition = FormationConfig.FormationDefinition

export type ValidationResult = {
	Passed: boolean,
	FormationCount: number,
	Errors: { string },
}

local FormationConfigValidator = {}

local function isFiniteNumber(value: any): boolean
	return typeof(value) == "number" and value == value and value > -math.huge and value < math.huge
end

local function isFiniteVector3(value: Vector3): boolean
	return isFiniteNumber(value.X) and isFiniteNumber(value.Y) and isFiniteNumber(value.Z)
end

local function isFiniteCFrame(value: CFrame): boolean
	for _, component in { value:GetComponents() } do
		if not isFiniteNumber(component) then
			return false
		end
	end

	return true
end

local function addError(errors: { string }, formationId: string, fieldName: string, message: string): ()
	table.insert(errors, `Formation {formationId} field {fieldName}: {message}`)
end

local function validateAttackStart(
	formationId: string,
	condition: any,
	errors: { string }
): ()
	if typeof(condition) ~= "table" then
		addError(errors, formationId, "AttackStart", "must be a table")
		return
	end

	if condition.Kind == "IMMEDIATE" then
		return
	end

	if condition.Kind == "AFTER_DELAY" then
		if not isFiniteNumber(condition.DelaySeconds) or condition.DelaySeconds < 0 then
			addError(errors, formationId, "AttackStart.DelaySeconds", "must be a finite non-negative number")
		end
		return
	end

	if condition.Kind == "PATH_PROGRESS" then
		if not isFiniteNumber(condition.Progress) or condition.Progress < 0 or condition.Progress > 1 then
			addError(errors, formationId, "AttackStart.Progress", "must be a finite number in the range 0 to 1")
		end
		return
	end

	addError(errors, formationId, "AttackStart.Kind", "must be IMMEDIATE, AFTER_DELAY, or PATH_PROGRESS")
end

local function validateDefinition(
	formationId: string,
	definition: any,
	errors: { string }
): ()
	if typeof(definition) ~= "table" then
		addError(errors, formationId, "Definition", "must be a table")
		return
	end

	if typeof(definition.Id) ~= "string" or definition.Id == "" then
		addError(errors, formationId, "Id", "must be a non-empty string")
	elseif definition.Id ~= formationId then
		addError(errors, formationId, "Id", "must match the registered FormationId")
	end

	if typeof(definition.EnemyId) ~= "string" or definition.EnemyId == "" then
		addError(errors, formationId, "EnemyId", "must be a non-empty string")
	elseif EnemyConfig.Get(definition.EnemyId) == nil then
		addError(errors, formationId, "EnemyId", `{definition.EnemyId} is not registered in EnemyConfig`)
	end

	if typeof(definition.SpawnCFrame) ~= "CFrame" then
		addError(errors, formationId, "SpawnCFrame", "must be a CFrame")
	elseif not isFiniteCFrame(definition.SpawnCFrame) then
		addError(errors, formationId, "SpawnCFrame", "must contain only finite components")
	end

	if not isFiniteNumber(definition.UnitCount)
		or definition.UnitCount < 1
		or definition.UnitCount ~= math.floor(definition.UnitCount)
	then
		addError(errors, formationId, "UnitCount", "must be a positive integer")
	end

	if typeof(definition.UnitSpacing) ~= "Vector3" then
		addError(errors, formationId, "UnitSpacing", "must be a Vector3")
	elseif not isFiniteVector3(definition.UnitSpacing) then
		addError(errors, formationId, "UnitSpacing", "must contain only finite components")
	end

	if typeof(definition.PathId) ~= "string" or definition.PathId == "" then
		addError(errors, formationId, "PathId", "must be a non-empty string")
	end

	validateAttackStart(formationId, definition.AttackStart, errors)
end

function FormationConfigValidator.ValidateDefinition(formationId: string, definition: any): ValidationResult
	-- `any` is intentional at this validation boundary so malformed Studio test data can be
	-- reported field-by-field instead of raising before a useful diagnostic is produced.
	local errors: { string } = {}
	local normalizedFormationId = if formationId == "" then "<empty>" else formationId

	if formationId == "" then
		addError(errors, normalizedFormationId, "FormationId", "must be a non-empty string")
	end

	validateDefinition(normalizedFormationId, definition, errors)

	return table.freeze({
		Passed = #errors == 0,
		FormationCount = 1,
		Errors = table.freeze(errors),
	})
end

local function appendErrors(target: { string }, source: { string }): ()
	for _, validationError in source do
		table.insert(target, validationError)
	end
end

local function validateRegisteredDefinition(
	formationId: string,
	definition: FormationDefinition,
	errors: { string }
): ()
	local result = FormationConfigValidator.ValidateDefinition(formationId, definition)
	appendErrors(errors, result.Errors)
end

function FormationConfigValidator.ValidateAll(): ValidationResult
	local errors: { string } = {}
	local formationIds = FormationConfig.GetAllIds()

	if #formationIds == 0 then
		table.insert(errors, "FormationConfig must contain at least one Formation")
	end

	for _, formationId in formationIds do
		local definition = FormationConfig.Get(formationId)
		if definition == nil then
			addError(errors, formationId, "Definition", "Get returned nil for a registered FormationId")
		else
			validateRegisteredDefinition(formationId, definition, errors)
		end
	end

	return table.freeze({
		Passed = #errors == 0,
		FormationCount = #formationIds,
		Errors = table.freeze(errors),
	})
end

return table.freeze(FormationConfigValidator)
