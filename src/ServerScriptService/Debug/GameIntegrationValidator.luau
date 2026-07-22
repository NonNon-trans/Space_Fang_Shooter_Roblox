--!strict

local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local Systems = ServerScriptService.Systems

local EnemyService = require(Systems.EnemyService)
local GameFlow = require(Systems.GameFlow)
local GameRuntime = require(Systems.GameRuntime)
local PathService = require(Systems.PathService)
local SpawnService = require(Systems.SpawnService)
local WaveManager = require(Systems.WaveManager)
local ValidationResult = require(script.Parent.ValidationResult)

export type ValidationResult = ValidationResult.ValidationResult

local SETTLE_TIMEOUT_SECONDS = 3

local GameIntegrationValidator = {}

local function destroyActiveEnemies(): ()
	for _, activeEnemy in EnemyService.GetActiveEnemies() do
		PathService.UnregisterEnemy(activeEnemy.Model)
		EnemyService.DestroyEnemy(activeEnemy.Model)
	end
end

local function waitForWaveState(expectedState: WaveManager.WaveState, metrics: { [string]: number }): boolean
	local deadline = os.clock() + SETTLE_TIMEOUT_SECONDS
	repeat
		GameFlow.Update(0.02)
		metrics.UpdateCount += 1
		if WaveManager.GetSnapshot().CurrentState == expectedState then
			return true
		end
		task.wait(0.02)
	until os.clock() >= deadline
	return false
end

function GameIntegrationValidator.Validate(): ValidationResult
	if not RunService:IsStudio() then
		return ValidationResult.Make(0, {}, {})
	end

	local total = 0
	local failures: { string } = {}
	local metrics: { [string]: number } = {
		UpdateCount = 0,
		EnemyCount = 0,
		FollowerCount = 0,
	}
	local function check(condition: boolean, id: string, message: string): ()
		total += 1
		if not condition then
			table.insert(failures, `{id}: {message}`)
		end
	end

	GameFlow.Destroy()
	PathService.Destroy()
	EnemyService.Destroy()

	local succeeded, failure = xpcall(function(): ()
		EnemyService.Initialize()
		PathService.Initialize()
		check(GameFlow.Initialize(), "GI-01", "GameFlow initialization failed")
		check(GameFlow.GetSnapshot().CurrentState == "Idle", "GI-02", "initial state was not Idle")
		check(GameFlow.StartGame(), "GI-03", "GameFlow could not start the default Game")
		check(GameFlow.GetSnapshot().CurrentState == "Preparing", "GI-04", "StartGame did not enter Preparing")

		GameFlow.Update(0.02)
		metrics.UpdateCount += 1
		check(GameFlow.GetSnapshot().CurrentState == "Playing", "GI-05", "Preparing did not enter Playing")
		local waiting = waitForWaveState("WaitingForClear", metrics)
		local gameSnapshot = GameFlow.GetSnapshot()
		local waveSnapshot = WaveManager.GetSnapshot()
		local spawnSnapshot = SpawnService.GetSnapshot()
		metrics.EnemyCount = #EnemyService.GetActiveEnemies()
		metrics.FollowerCount = #PathService.GetFollowers()
		check(waiting, "GI-06", "WaveManager did not reach WaitingForClear")
		check(
			gameSnapshot.CurrentState == "Playing"
				and gameSnapshot.CurrentWaveId == waveSnapshot.CurrentWaveId
				and waveSnapshot.CurrentWaveId == "WAVE_01",
			"GI-07",
			"GameFlow did not mirror WaveManager public state"
		)
		check(
			spawnSnapshot.QueueLength == 0
				and metrics.EnemyCount == 3
				and metrics.FollowerCount == 3,
			"GI-08",
			"Wave delegation did not create one Formation"
		)

		destroyActiveEnemies()
		task.wait()
		GameFlow.Update(0.02)
		metrics.UpdateCount += 1
		local completed = GameFlow.GetSnapshot()
		check(
			completed.CurrentState == "Completed"
				and completed.IsGameClear
				and not completed.IsGameOver
				and GameFlow.IsGameComplete(),
			"GI-09",
			"Wave completion did not produce GameClear"
		)

		GameFlow.Update()
		metrics.UpdateCount += 1
		local returnedIdle = GameFlow.GetSnapshot()
		check(
			returnedIdle.CurrentState == "Idle"
				and returnedIdle.CurrentWaveId == nil
				and not returnedIdle.IsGameClear
				and not GameFlow.IsGameComplete(),
			"GI-10",
			"Completed did not return to Idle on the next Update"
		)

		local gameOverRuntime = GameRuntime.New()
		gameOverRuntime.CurrentState = "GameOver"
		gameOverRuntime.IsGameOver = true
		check(GameRuntime.GetSnapshot(gameOverRuntime).IsGameOver, "GI-11", "GameOver terminal state was not observable")
		GameRuntime.Reset(gameOverRuntime)
		check(gameOverRuntime.CurrentState == "Idle", "GI-12", "GameOver terminal state did not reset")
	end, debug.traceback)

	if not succeeded then
		total += 1
		table.insert(failures, `GI-UNEXPECTED: {failure}`)
	end

	local cleanupSucceeded, cleanupFailure = pcall(function(): ()
		destroyActiveEnemies()
		GameFlow.Destroy()
		PathService.Destroy()
		EnemyService.Destroy()
	end)
	if not cleanupSucceeded then
		total += 1
		table.insert(failures, `GI-CLEANUP: {cleanupFailure}`)
	else
		metrics.QueueAfterCleanup = SpawnService.GetSnapshot().QueueLength
		metrics.EnemiesAfterCleanup = #EnemyService.GetActiveEnemies()
		metrics.FollowersAfterCleanup = #PathService.GetFollowers()
		local runtimeSnapshot = GameFlow.GetSnapshot()
		metrics.RuntimeIdleAfterCleanup = if runtimeSnapshot.CurrentState == "Idle"
			and runtimeSnapshot.CurrentWaveId == nil
			and not runtimeSnapshot.IsGameClear
			and not runtimeSnapshot.IsGameOver
			then 1
			else 0
		check(
			metrics.QueueAfterCleanup == 0
				and metrics.EnemiesAfterCleanup == 0
				and metrics.FollowersAfterCleanup == 0
				and metrics.RuntimeIdleAfterCleanup == 1,
			"GI-13",
			"Cleanup left Queue, Enemy, Follower, or GameRuntime state behind"
		)
	end

	return ValidationResult.Make(total, failures, metrics)
end

return table.freeze(GameIntegrationValidator)
