--!strict

local RunService = game:GetService("RunService")

if not RunService:IsStudio() then
	return
end

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local GameConfig = require(ReplicatedStorage.Modules.GameConfig)
if not GameConfig.Debug.TestSceneEnabled then
	return
end

local Logger = require(ReplicatedStorage.Modules.Logger)
local EnemyService = require(ServerScriptService.Systems.EnemyService)
local PathService = require(ServerScriptService.Systems.PathService)
local SpawnService = require(ServerScriptService.Systems.SpawnService)
local EnemyServiceValidator = require(script.Parent.EnemyServiceValidator)
local PathServiceValidator = require(script.Parent.PathServiceValidator)
local SpawnConfigValidator = require(script.Parent.SpawnConfigValidator)
local SpawnIntegrationValidator = require(script.Parent.SpawnIntegrationValidator)
local SpawnServiceValidator = require(script.Parent.SpawnServiceValidator)
local ValidationResult = require(script.Parent.ValidationResult)

type ValidationResult = ValidationResult.ValidationResult

local EXISTING_RUNNER_SETTLE_SECONDS = 18
local Log = Logger.new("SpawnValidation")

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

local function adaptEnemyServiceResult(): ValidationResult
	local result = EnemyServiceValidator.Validate()
	local failures: { string } = {}
	for _, validationError in result.Errors do
		table.insert(failures, validationError)
	end
	return ValidationResult.Make(result.CheckCount, failures, {})
end

local function run(): ()
	Log:Info("LUA-036 Part3 validation started.")

	local results: { ValidationResult } = {}
	local configResult = SpawnConfigValidator.Validate()
	table.insert(results, configResult)
	logResult("SpawnConfigValidator", configResult)

	local serviceResult = SpawnServiceValidator.Validate()
	table.insert(results, serviceResult)
	logResult("SpawnServiceValidator", serviceResult)
	Log:Info(
		"Service metrics.",
		"InitialQueue:",
		serviceResult.Metrics.InitialQueueLength or 0,
		"CompletedEnemies:",
		serviceResult.Metrics.CompletedEnemies or 0,
		"CompletedFollowers:",
		serviceResult.Metrics.CompletedFollowers or 0,
		"ActiveDestroyEnemiesBefore:",
		serviceResult.Metrics.ActiveDestroyEnemiesBefore or 0,
		"QueueAfterDestroy:",
		serviceResult.Metrics.QueueAfterDestroy or 0,
		"EnemiesAfterDestroy:",
		serviceResult.Metrics.EnemiesAfterDestroy or 0,
		"FollowersAfterDestroy:",
		serviceResult.Metrics.FollowersAfterDestroy or 0
	)

	local integrationResult = SpawnIntegrationValidator.Validate()
	table.insert(results, integrationResult)
	logResult("SpawnIntegrationValidator", integrationResult)
	Log:Info(
		"Integration metrics.",
		"Requests:",
		integrationResult.Metrics.RequestCount or 0,
		"Formations:",
		integrationResult.Metrics.FormationCount or 0,
		"Enemies:",
		integrationResult.Metrics.EnemyCount or 0,
		"Followers:",
		integrationResult.Metrics.FollowerCount or 0,
		"MaxSpacingError:",
		integrationResult.Metrics.MaxSpacingError or 0,
		"QueueAfterCleanup:",
		integrationResult.Metrics.QueueAfterCleanup or 0,
		"EnemiesAfterCleanup:",
		integrationResult.Metrics.EnemiesAfterCleanup or 0,
		"FollowersAfterCleanup:",
		integrationResult.Metrics.FollowersAfterCleanup or 0
	)

	local enemyResult = adaptEnemyServiceResult()
	table.insert(results, enemyResult)
	logResult("EnemyServiceValidator regression", enemyResult)

	local pathResult = PathServiceValidator.Validate()
	table.insert(results, pathResult)
	logResult("PathServiceValidator regression", pathResult)

	local total = 0
	local failed = 0
	for _, result in results do
		total += result.Total
		failed += result.Failed
	end
	Log:Info("LUA-036 Part3 validation completed.", "Passed:", total - failed, "Failed:", failed, "Total:", total)
	if failed > 0 then
		error(`LUA-036 Part3 validation failed with {failed} failure(s)`)
	end
end

task.defer(function(): ()
	-- LUA-035 uses the same opt-in flag and owns global PathService state. Let its
	-- existing runner finish first, then execute this suite serially.
	task.wait(EXISTING_RUNNER_SETTLE_SECONDS)
	local succeeded, failure = xpcall(run, debug.traceback)

	SpawnService.Destroy()
	PathService.Destroy()
	EnemyService.Destroy()
	GameConfig.Debug.TestSceneEnabled = false

	if not succeeded then
		Log:Error("LUA-036 Part3 runner raised unexpectedly.", failure)
		error(failure)
	end
end)
