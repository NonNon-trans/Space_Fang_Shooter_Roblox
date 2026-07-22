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
local WaveManager = require(ServerScriptService.Systems.WaveManager)
local EnemyServiceValidator = require(script.Parent.EnemyServiceValidator)
local PathConfigValidator = require(script.Parent.PathConfigValidator)
local PathIntegrationValidator = require(script.Parent.PathIntegrationValidator)
local PathServiceValidator = require(script.Parent.PathServiceValidator)
local SpawnConfigValidator = require(script.Parent.SpawnConfigValidator)
local SpawnIntegrationValidator = require(script.Parent.SpawnIntegrationValidator)
local SpawnServiceValidator = require(script.Parent.SpawnServiceValidator)
local ValidationResult = require(script.Parent.ValidationResult)
local WaveConfigValidator = require(script.Parent.WaveConfigValidator)
local WaveIntegrationValidator = require(script.Parent.WaveIntegrationValidator)
local WaveManagerValidator = require(script.Parent.WaveManagerValidator)

type ValidationResult = ValidationResult.ValidationResult

local EXISTING_RUNNERS_SETTLE_SECONDS = 30
local Log = Logger.new("WaveValidation")

local function logResult(name: string, result: ValidationResult): ()
	for _, validationFailure in result.Failures do
		Log:Error(name, validationFailure)
	end
	Log:Info(`{name} completed.`, "Passed:", result.Passed, "Failed:", result.Failed, "Total:", result.Total)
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
	Log:Info("LUA-037 Part3 validation started.")

	local waveResults: { ValidationResult } = {}
	local configResult = WaveConfigValidator.Validate()
	table.insert(waveResults, configResult)
	logResult("WaveConfigValidator", configResult)

	local managerResult = WaveManagerValidator.Validate()
	table.insert(waveResults, managerResult)
	logResult("WaveManagerValidator", managerResult)

	local integrationResult = WaveIntegrationValidator.Validate()
	table.insert(waveResults, integrationResult)
	logResult("WaveIntegrationValidator", integrationResult)
	Log:Info(
		"Wave integration metrics.",
		"Waves:", integrationResult.Metrics.WaveCount or 0,
		"SpawnRequests:", integrationResult.Metrics.SpawnRequestCount or 0,
		"Formations:", integrationResult.Metrics.FormationCount or 0,
		"Enemies:", integrationResult.Metrics.EnemyCount or 0,
		"Followers:", integrationResult.Metrics.FollowerCount or 0,
		"QueueAfterCleanup:", integrationResult.Metrics.QueueAfterCleanup or 0,
		"EnemiesAfterCleanup:", integrationResult.Metrics.EnemiesAfterCleanup or 0,
		"FollowersAfterCleanup:", integrationResult.Metrics.FollowersAfterCleanup or 0
	)

	local waveTotal = 0
	local waveFailed = 0
	for _, result in waveResults do
		waveTotal += result.Total
		waveFailed += result.Failed
	end
	Log:Info("Wave Validators completed.", "Passed:", waveTotal - waveFailed, "Failed:", waveFailed, "Total:", waveTotal)

	local spawnConfigResult = SpawnConfigValidator.Validate()
	logResult("LUA-036 SpawnConfigValidator", spawnConfigResult)
	local spawnServiceResult = SpawnServiceValidator.Validate()
	logResult("LUA-036 SpawnServiceValidator", spawnServiceResult)
	local spawnIntegrationResult = SpawnIntegrationValidator.Validate()
	logResult("LUA-036 SpawnIntegrationValidator", spawnIntegrationResult)
	local pathConfigResult = PathConfigValidator.Validate()
	logResult("LUA-035 PathConfigValidator", pathConfigResult)
	local pathServiceResult = PathServiceValidator.Validate()
	logResult("LUA-035 PathServiceValidator", pathServiceResult)
	local pathIntegrationResult = PathIntegrationValidator.Validate()
	logResult("LUA-035 PathIntegrationValidator", pathIntegrationResult)
	local enemyResult = adaptEnemyServiceResult()
	logResult("EnemyServiceValidator regression", enemyResult)

	local regressionResults: { ValidationResult } = {
		spawnConfigResult,
		spawnServiceResult,
		spawnIntegrationResult,
		pathConfigResult,
		pathServiceResult,
		pathIntegrationResult,
		enemyResult,
	}
	local lua035Total = pathConfigResult.Total + pathServiceResult.Total + pathIntegrationResult.Total + enemyResult.Total
	local lua035Failed = pathConfigResult.Failed + pathServiceResult.Failed + pathIntegrationResult.Failed + enemyResult.Failed
	Log:Info("LUA-035 regression suite completed.", "Passed:", lua035Total - lua035Failed, "Failed:", lua035Failed, "Total:", lua035Total)
	local lua036Total = spawnConfigResult.Total
		+ spawnServiceResult.Total
		+ spawnIntegrationResult.Total
		+ pathServiceResult.Total
		+ enemyResult.Total
	local lua036Failed = spawnConfigResult.Failed
		+ spawnServiceResult.Failed
		+ spawnIntegrationResult.Failed
		+ pathServiceResult.Failed
		+ enemyResult.Failed
	Log:Info("LUA-036 regression suite completed.", "Passed:", lua036Total - lua036Failed, "Failed:", lua036Failed, "Total:", lua036Total)

	local regressionTotal = 0
	local regressionFailed = 0
	for _, result in regressionResults do
		regressionTotal += result.Total
		regressionFailed += result.Failed
	end
	Log:Info("Regression Validators completed.", "Passed:", regressionTotal - regressionFailed, "Failed:", regressionFailed, "Total:", regressionTotal)

	local failed = waveFailed + regressionFailed
	Log:Info(
		"LUA-037 Part3 validation completed.",
		"Passed:", waveTotal + regressionTotal - failed,
		"Failed:", failed,
		"Total:", waveTotal + regressionTotal
	)
	if failed > 0 then
		error(`LUA-037 Part3 validation failed with {failed} failure(s)`)
	end
end

task.defer(function(): ()
	-- LUA-035 and LUA-036 share global Enemy/Path/Spawn state and the same opt-in
	-- flag. Their current runners complete within this window, so this suite starts
	-- afterward and owns the services serially. A shared coordinator can replace
	-- this fixed delay when the debug-runner infrastructure is centralized.
	task.wait(EXISTING_RUNNERS_SETTLE_SECONDS)
	local succeeded, failure = xpcall(run, debug.traceback)

	WaveManager.Destroy()
	PathService.Destroy()
	EnemyService.Destroy()
	GameConfig.Debug.TestSceneEnabled = false

	if not succeeded then
		Log:Error("LUA-037 Part3 runner raised unexpectedly.", failure)
		error(failure)
	end
end)
