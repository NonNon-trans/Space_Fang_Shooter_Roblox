--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local Modules = ReplicatedStorage.Modules
local Systems = ServerScriptService.Systems

local FormationConfig = require(Modules.FormationConfig)
local PathConfig = require(Modules.PathConfig)
local SpawnService = require(Systems.SpawnService)
local ValidationResult = require(script.Parent.ValidationResult)

type SpawnRequest = SpawnService.SpawnRequest
export type ValidationResult = ValidationResult.ValidationResult

local SpawnConfigValidator = {}

local function makeRequest(): SpawnRequest
	return {
		FormationId = "TARGET_DRONE_LINE",
		PathId = "STRAIGHT",
		EnemyType = "TARGET_DRONE",
		SpawnCount = 1,
		SpawnInterval = 0,
		StartDistance = 0,
		Metadata = {
			Validator = "SpawnConfigValidator",
		},
	}
end

function SpawnConfigValidator.Validate(): ValidationResult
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

	SpawnService.Destroy()
	SpawnService.Initialize()

	local succeeded, failure = xpcall(function(): ()
		local formation = FormationConfig.Get("TARGET_DRONE_LINE")
		check(formation ~= nil, "SC-01", "TARGET_DRONE_LINE is unavailable")
		check(PathConfig.Has("STRAIGHT"), "SC-02", "STRAIGHT PathDefinition is unavailable")
		check(
			formation ~= nil and formation.PathId == "STRAIGHT" and formation.EnemyId == "TARGET_DRONE",
			"SC-03",
			"SpawnRequest identifiers do not agree with FormationConfig"
		)

		local invalidFormation = makeRequest()
		invalidFormation.FormationId = "__MISSING_FORMATION__"
		check(SpawnService.Enqueue(invalidFormation) == nil, "SC-04", "unknown FormationId was accepted")

		local invalidPath = makeRequest()
		invalidPath.PathId = "__MISSING_PATH__"
		check(SpawnService.Enqueue(invalidPath) == nil, "SC-05", "unknown PathId was accepted")

		local mismatchedEnemy = makeRequest()
		mismatchedEnemy.EnemyType = "__MISSING_ENEMY__" :: any
		check(SpawnService.Enqueue(mismatchedEnemy) == nil, "SC-06", "mismatched EnemyType was accepted")

		local zeroCount = makeRequest()
		zeroCount.SpawnCount = 0
		check(SpawnService.Enqueue(zeroCount) == nil, "SC-07", "SpawnCount=0 was accepted")

		local fractionalCount = makeRequest()
		fractionalCount.SpawnCount = 1.5
		check(SpawnService.Enqueue(fractionalCount) == nil, "SC-08", "fractional SpawnCount was accepted")

		local negativeInterval = makeRequest()
		negativeInterval.SpawnInterval = -0.1
		check(SpawnService.Enqueue(negativeInterval) == nil, "SC-09", "negative SpawnInterval was accepted")

		local infiniteInterval = makeRequest()
		infiniteInterval.SpawnInterval = math.huge
		check(SpawnService.Enqueue(infiniteInterval) == nil, "SC-10", "infinite SpawnInterval was accepted")

		local negativeDistance = makeRequest()
		negativeDistance.StartDistance = -1
		check(SpawnService.Enqueue(negativeDistance) == nil, "SC-11", "negative StartDistance was accepted")

		local unsupportedDistance = makeRequest()
		unsupportedDistance.StartDistance = 1
		check(SpawnService.Enqueue(unsupportedDistance) == nil, "SC-12", "unsupported StartDistance was accepted")
	end, debug.traceback)

	if not succeeded then
		total += 1
		table.insert(failures, `SC-UNEXPECTED: {failure}`)
	end

	SpawnService.Destroy()
	return ValidationResult.Make(total, failures, {
		RejectedInvalidRequests = 9,
		QueueAfterValidation = SpawnService.GetSnapshot().QueueLength,
	})
end

return table.freeze(SpawnConfigValidator)
