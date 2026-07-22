--!strict

local RunService = game:GetService("RunService")

-- This long-running validation is opt-in and must never execute in published servers.
if not RunService:IsStudio() then
	return
end

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Modules.GameConfig)
if not GameConfig.Debug.TestSceneEnabled then
	return
end

local Logger = require(ReplicatedStorage.Modules.Logger)
local EnemyServiceValidator = require(script.Parent.EnemyServiceValidator)
local PathConfigValidator = require(script.Parent.PathConfigValidator)
local PathIntegrationValidator = require(script.Parent.PathIntegrationValidator)
local PathServiceValidator = require(script.Parent.PathServiceValidator)

local Log = Logger.new("PathValidation")

type ValidationResult = {
	Passed: number,
	Failed: number,
	Total: number,
	Failures: { string },
}

local function logResult(name: string, result: ValidationResult): ()
	for _, validationFailure in result.Failures do
		Log:Error(name, validationFailure)
	end
	Log:Info(
		`{name} completed.`,
		"Passed:",
		result.Passed,
		"Failed:",
		result.Failed,
		"Total:",
		result.Total
	)
end

local function run(): ()
	Log:Info("LUA-035 Part3 validation started.")

	local pathConfigResult = PathConfigValidator.Validate()
	logResult("PathConfigValidator", pathConfigResult)

	local pathServiceResult = PathServiceValidator.Validate()
	logResult("PathServiceValidator", pathServiceResult)
	Log:Info(
		"PathService metrics.",
		"WaitSeconds:",
		pathServiceResult.Metrics.WaitSeconds or 0,
		"ExpectedDistance:",
		pathServiceResult.Metrics.ExpectedDistance or 0,
		"ActualDistance:",
		pathServiceResult.Metrics.ActualDistance or 0,
		"DistanceError:",
		pathServiceResult.Metrics.DistanceError or 0
	)

	local integrationResult = PathIntegrationValidator.Validate()
	logResult("PathIntegrationValidator", integrationResult)
	Log:Info(
		"Integration metrics.",
		"Formations:",
		integrationResult.Metrics.FormationCount or 0,
		"Enemies:",
		integrationResult.Metrics.EnemyCount or 0,
		"AverageDistance:",
		integrationResult.Metrics.AverageDistance or 0,
		"MaxDistanceError:",
		integrationResult.Metrics.MaxDistanceError or 0,
		"MaxSpacingError:",
		integrationResult.Metrics.MaxSpacingError or 0,
		"MaxPositionError:",
		integrationResult.Metrics.MaxPositionError or 0
	)

	local enemyServiceResult = EnemyServiceValidator.Validate()
	local enemyFailures: { string } = {}
	for _, validationError in enemyServiceResult.Errors do
		table.insert(enemyFailures, validationError)
	end
	local adaptedEnemyResult: ValidationResult = {
		Passed = if enemyServiceResult.Passed then enemyServiceResult.CheckCount else enemyServiceResult.CheckCount - #enemyFailures,
		Failed = #enemyFailures,
		Total = enemyServiceResult.CheckCount,
		Failures = enemyFailures,
	}
	logResult("EnemyServiceValidator", adaptedEnemyResult)

	local total = pathConfigResult.Total + pathServiceResult.Total + integrationResult.Total + adaptedEnemyResult.Total
	local failed = pathConfigResult.Failed + pathServiceResult.Failed + integrationResult.Failed + adaptedEnemyResult.Failed
	Log:Info("LUA-035 Part3 validation completed.", "Passed:", total - failed, "Failed:", failed, "Total:", total)
	if failed > 0 then
		error(`LUA-035 Part3 validation failed with {failed} failure(s)`)
	end
end

-- Bootstrap and the existing EnemyService Validator run first. Path validation owns only
-- its opt-in, isolated Models and starts after Studio's initial loading spike has settled;
-- otherwise the production dt clamp intentionally diverges from wall-clock test timing.
task.defer(function(): ()
	task.wait(2)
	run()
end)
