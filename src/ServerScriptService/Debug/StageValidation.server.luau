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
local GameFlow = require(ServerScriptService.Systems.GameFlow)
local PathService = require(ServerScriptService.Systems.PathService)
local ValidationResult = require(script.Parent.ValidationResult)
local EnemyServiceValidator = require(script.Parent.EnemyServiceValidator)
local GameConfigValidator = require(script.Parent.GameConfigValidator)
local GameFlowValidator = require(script.Parent.GameFlowValidator)
local GameIntegrationValidator = require(script.Parent.GameIntegrationValidator)
local PathConfigValidator = require(script.Parent.PathConfigValidator)
local PathIntegrationValidator = require(script.Parent.PathIntegrationValidator)
local PathServiceValidator = require(script.Parent.PathServiceValidator)
local SpawnConfigValidator = require(script.Parent.SpawnConfigValidator)
local SpawnIntegrationValidator = require(script.Parent.SpawnIntegrationValidator)
local SpawnServiceValidator = require(script.Parent.SpawnServiceValidator)
local StageConfigValidator = require(script.Parent.StageConfigValidator)
local StageIntegrationValidator = require(script.Parent.StageIntegrationValidator)
local StageServiceValidator = require(script.Parent.StageServiceValidator)
local WaveConfigValidator = require(script.Parent.WaveConfigValidator)
local WaveIntegrationValidator = require(script.Parent.WaveIntegrationValidator)
local WaveManagerValidator = require(script.Parent.WaveManagerValidator)

type ValidationResult = ValidationResult.ValidationResult

local EXISTING_RUNNERS_SETTLE_SECONDS = 60
local OriginalTestSceneEnabled = GameConfig.Debug.TestSceneEnabled
local Log = Logger.new("StageValidation")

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

local function summarize(name: string, results: { ValidationResult }): (number, number)
	local total = 0
	local failed = 0
	for _, result in results do
		total += result.Total
		failed += result.Failed
	end
	Log:Info(`{name} completed.`, "Passed:", total - failed, "Failed:", failed, "Total:", total)
	return total, failed
end

local function run(): ()
	Log:Info("LUA-039 Part3 validation started.")

	local stageConfigResult = StageConfigValidator.Validate()
	logResult("StageConfigValidator", stageConfigResult)
	local stageServiceResult = StageServiceValidator.Validate()
	logResult("StageServiceValidator", stageServiceResult)
	local stageIntegrationResult = StageIntegrationValidator.Validate()
	logResult("StageIntegrationValidator", stageIntegrationResult)
	Log:Info(
		"Stage integration metrics.",
		"Stages:", stageIntegrationResult.Metrics.StageCount or 0,
		"WaveReferences:", stageIntegrationResult.Metrics.StageWaveReferenceCount or 0,
		"ResolvedWaveReferences:", stageIntegrationResult.Metrics.ResolvedWaveReferenceCount or 0,
		"MissingWaveReferences:", stageIntegrationResult.Metrics.MissingWaveReferenceCount or 0,
		"DelegatedWaves:", stageIntegrationResult.Metrics.DelegatedWaveCount or 0,
		"GameFlowFirstWaveMatchesStage:", stageIntegrationResult.Metrics.GameFlowFirstWaveMatchesStage or 0,
		"QueueAfterCleanup:", stageIntegrationResult.Metrics.QueueAfterCleanup or 0,
		"EnemiesAfterCleanup:", stageIntegrationResult.Metrics.EnemiesAfterCleanup or 0,
		"FollowersAfterCleanup:", stageIntegrationResult.Metrics.FollowersAfterCleanup or 0,
		"GameRuntimeIdleAfterCleanup:", stageIntegrationResult.Metrics.GameRuntimeIdleAfterCleanup or 0,
		"WaveRuntimeIdleAfterCleanup:", stageIntegrationResult.Metrics.WaveRuntimeIdleAfterCleanup or 0
	)
	local stageTotal, stageFailed = summarize(
		"Stage Validators",
		{ stageConfigResult, stageServiceResult, stageIntegrationResult }
	)

	local gameResults = {
		GameConfigValidator.Validate(),
		GameFlowValidator.Validate(),
		GameIntegrationValidator.Validate(),
	}
	for index, name in { "LUA-038 GameConfigValidator", "LUA-038 GameFlowValidator", "LUA-038 GameIntegrationValidator" } do
		logResult(name, gameResults[index])
	end
	local gameTotal, gameFailed = summarize("LUA-038 regression suite", gameResults)

	local waveResults = {
		WaveConfigValidator.Validate(),
		WaveManagerValidator.Validate(),
		WaveIntegrationValidator.Validate(),
	}
	for index, name in { "LUA-037 WaveConfigValidator", "LUA-037 WaveManagerValidator", "LUA-037 WaveIntegrationValidator" } do
		logResult(name, waveResults[index])
	end
	local waveTotal, waveFailed = summarize("LUA-037 regression suite", waveResults)

	local spawnResults = {
		SpawnConfigValidator.Validate(),
		SpawnServiceValidator.Validate(),
		SpawnIntegrationValidator.Validate(),
	}
	for index, name in { "LUA-036 SpawnConfigValidator", "LUA-036 SpawnServiceValidator", "LUA-036 SpawnIntegrationValidator" } do
		logResult(name, spawnResults[index])
	end
	local spawnTotal, spawnFailed = summarize("LUA-036 regression suite", spawnResults)

	local pathResults = {
		PathConfigValidator.Validate(),
		PathServiceValidator.Validate(),
		PathIntegrationValidator.Validate(),
		adaptEnemyServiceResult(),
	}
	for index, name in {
		"LUA-035 PathConfigValidator",
		"LUA-035 PathServiceValidator",
		"LUA-035 PathIntegrationValidator",
		"EnemyServiceValidator regression",
	} do
		logResult(name, pathResults[index])
	end
	local pathTotal, pathFailed = summarize("LUA-035 regression suite", pathResults)

	local total = stageTotal + gameTotal + waveTotal + spawnTotal + pathTotal
	local failed = stageFailed + gameFailed + waveFailed + spawnFailed + pathFailed
	Log:Info("LUA-039 Part3 validation completed.", "Passed:", total - failed, "Failed:", failed, "Total:", total)
	if failed > 0 then
		error(`LUA-039 Part3 validation failed with {failed} failure(s)`)
	end
end

task.defer(function(): ()
	-- LUA-035 through LUA-038 own shared Enemy/Path/Spawn/Wave/Game state.
	-- Start after their established 2/18/30/45-second windows and own the
	-- complete validation sequence serially.
	task.wait(EXISTING_RUNNERS_SETTLE_SECONDS)
	local succeeded, failure = xpcall(run, debug.traceback)

	GameFlow.Destroy()
	PathService.Destroy()
	EnemyService.Destroy()
	GameConfig.Debug.TestSceneEnabled = OriginalTestSceneEnabled

	if not succeeded then
		Log:Error("LUA-039 Part3 runner raised unexpectedly.", failure)
		error(failure)
	end
end)
