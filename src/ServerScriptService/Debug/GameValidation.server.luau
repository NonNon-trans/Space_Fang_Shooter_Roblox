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
local WaveConfigValidator = require(script.Parent.WaveConfigValidator)
local WaveIntegrationValidator = require(script.Parent.WaveIntegrationValidator)
local WaveManagerValidator = require(script.Parent.WaveManagerValidator)

type ValidationResult = ValidationResult.ValidationResult

local EXISTING_RUNNERS_SETTLE_SECONDS = 45
local Log = Logger.new("GameValidation")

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
	Log:Info("LUA-038 Part3 validation started.")

	local gameConfigResult = GameConfigValidator.Validate()
	logResult("GameConfigValidator", gameConfigResult)
	local gameFlowResult = GameFlowValidator.Validate()
	logResult("GameFlowValidator", gameFlowResult)
	local gameIntegrationResult = GameIntegrationValidator.Validate()
	logResult("GameIntegrationValidator", gameIntegrationResult)
	Log:Info(
		"Game integration metrics.",
		"Updates:", gameIntegrationResult.Metrics.UpdateCount or 0,
		"Enemies:", gameIntegrationResult.Metrics.EnemyCount or 0,
		"Followers:", gameIntegrationResult.Metrics.FollowerCount or 0,
		"QueueAfterCleanup:", gameIntegrationResult.Metrics.QueueAfterCleanup or 0,
		"EnemiesAfterCleanup:", gameIntegrationResult.Metrics.EnemiesAfterCleanup or 0,
		"FollowersAfterCleanup:", gameIntegrationResult.Metrics.FollowersAfterCleanup or 0,
		"RuntimeIdleAfterCleanup:", gameIntegrationResult.Metrics.RuntimeIdleAfterCleanup or 0
	)

	local gameResults = { gameConfigResult, gameFlowResult, gameIntegrationResult }
	local gameTotal, gameFailed = summarize("Game Validators", gameResults)

	local waveConfigResult = WaveConfigValidator.Validate()
	logResult("LUA-037 WaveConfigValidator", waveConfigResult)
	local waveManagerResult = WaveManagerValidator.Validate()
	logResult("LUA-037 WaveManagerValidator", waveManagerResult)
	local waveIntegrationResult = WaveIntegrationValidator.Validate()
	logResult("LUA-037 WaveIntegrationValidator", waveIntegrationResult)
	local waveResults = { waveConfigResult, waveManagerResult, waveIntegrationResult }
	local waveTotal, waveFailed = summarize("LUA-037 regression suite", waveResults)

	local spawnConfigResult = SpawnConfigValidator.Validate()
	logResult("LUA-036 SpawnConfigValidator", spawnConfigResult)
	local spawnServiceResult = SpawnServiceValidator.Validate()
	logResult("LUA-036 SpawnServiceValidator", spawnServiceResult)
	local spawnIntegrationResult = SpawnIntegrationValidator.Validate()
	logResult("LUA-036 SpawnIntegrationValidator", spawnIntegrationResult)
	local spawnResults = { spawnConfigResult, spawnServiceResult, spawnIntegrationResult }
	local spawnTotal, spawnFailed = summarize("LUA-036 regression suite", spawnResults)

	local pathConfigResult = PathConfigValidator.Validate()
	logResult("LUA-035 PathConfigValidator", pathConfigResult)
	local pathServiceResult = PathServiceValidator.Validate()
	logResult("LUA-035 PathServiceValidator", pathServiceResult)
	local pathIntegrationResult = PathIntegrationValidator.Validate()
	logResult("LUA-035 PathIntegrationValidator", pathIntegrationResult)
	local enemyResult = adaptEnemyServiceResult()
	logResult("EnemyServiceValidator regression", enemyResult)
	local pathResults = { pathConfigResult, pathServiceResult, pathIntegrationResult, enemyResult }
	local pathTotal, pathFailed = summarize("LUA-035 regression suite", pathResults)

	local total = gameTotal + waveTotal + spawnTotal + pathTotal
	local failed = gameFailed + waveFailed + spawnFailed + pathFailed
	Log:Info("LUA-038 Part3 validation completed.", "Passed:", total - failed, "Failed:", failed, "Total:", total)
	if failed > 0 then
		error(`LUA-038 Part3 validation failed with {failed} failure(s)`)
	end
end

task.defer(function(): ()
	-- LUA-035, LUA-036, and LUA-037 runners own the same Enemy/Path/Spawn/Wave
	-- state. Start after their established 2/18/30-second windows and then own the
	-- services serially for the complete LUA-038 suite.
	task.wait(EXISTING_RUNNERS_SETTLE_SECONDS)
	local succeeded, failure = xpcall(run, debug.traceback)

	GameFlow.Destroy()
	PathService.Destroy()
	EnemyService.Destroy()
	GameConfig.Debug.TestSceneEnabled = false

	if not succeeded then
		Log:Error("LUA-038 Part3 runner raised unexpectedly.", failure)
		error(failure)
	end
end)
