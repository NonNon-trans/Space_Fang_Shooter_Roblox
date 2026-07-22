--!strict

local RunService = game:GetService("RunService")

-- This Script must never expose a validation command or run in a published server.
if not RunService:IsStudio() then
	return
end

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Modules = ReplicatedStorage.Modules

local FormationConfig = require(Modules.FormationConfig)
local Logger = require(Modules.Logger)
local FormationConfigValidator = require(script.Parent.FormationConfigValidator)

type AttackStartCondition = FormationConfig.AttackStartCondition

local Log = Logger.new("FormationConfigValidation")

local function describeAttackStart(condition: AttackStartCondition): string
	if condition.Kind == "IMMEDIATE" then
		return condition.Kind
	end
	if condition.Kind == "AFTER_DELAY" then
		return `{condition.Kind}:{condition.DelaySeconds}`
	end

	return `{condition.Kind}:{condition.Progress}`
end

local function validate(): ()
	local result = FormationConfigValidator.ValidateAll()
	if not result.Passed then
		for _, validationError in result.Errors do
			Log:Error(validationError)
		end
		error(`FormationConfig validation failed with {#result.Errors} error(s)`)
	end

	for _, formationId in FormationConfig.GetAllIds() do
		local definition = FormationConfig.Get(formationId)
		assert(definition ~= nil, `Validated Formation {formationId} became unavailable`)

		-- LUA-034 consumes one immutable FormationDefinition per FormationId.
		-- Enemy creation, offsets, Path movement, and AttackStart execution remain external.
		Log:Info(
			"Validated Formation.",
			"Id:",
			definition.Id,
			"EnemyId:",
			definition.EnemyId,
			"SpawnPosition:",
			definition.SpawnCFrame.Position,
			"UnitCount:",
			definition.UnitCount,
			"UnitSpacing:",
			definition.UnitSpacing,
			"PathId:",
			definition.PathId,
			"AttackStart:",
			describeAttackStart(definition.AttackStart)
		)
	end

	Log:Info("All Formation definitions passed validation.", "Count:", result.FormationCount)
end

validate()
