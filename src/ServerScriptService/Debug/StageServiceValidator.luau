--!strict

local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local Systems = ServerScriptService.Systems

local EnemyService = require(Systems.EnemyService)
local PathService = require(Systems.PathService)
local SpawnService = require(Systems.SpawnService)
local StageRuntime = require(Systems.StageRuntime)
local StageService = require(Systems.StageService)
local WaveManager = require(Systems.WaveManager)
local ValidationResult = require(script.Parent.ValidationResult)

export type ValidationResult = ValidationResult.ValidationResult

local SETTLE_TIMEOUT_SECONDS = 3

local StageServiceValidator = {}

local function destroyActiveEnemies(): ()
	for _, activeEnemy in EnemyService.GetActiveEnemies() do
		PathService.UnregisterEnemy(activeEnemy.Model)
		EnemyService.DestroyEnemy(activeEnemy.Model)
	end
end

local function cleanup(): ()
	destroyActiveEnemies()
	StageService.Destroy()
	PathService.Destroy()
	EnemyService.Destroy()
end

local function waitForStageState(
	expectedState: StageService.StageState,
	expectedWaveIndex: number,
	metrics: { [string]: number }
): boolean
	local deadline = os.clock() + SETTLE_TIMEOUT_SECONDS
	repeat
		StageService.Update()
		metrics.UpdateCount += 1
		local snapshot = StageService.GetSnapshot()
		if snapshot.CurrentState == expectedState and snapshot.CurrentWaveIndex == expectedWaveIndex then
			return true
		end
		task.wait(0.02)
	until os.clock() >= deadline
	return false
end

function StageServiceValidator.Validate(): ValidationResult
	if not RunService:IsStudio() then
		return ValidationResult.Make(0, {}, {})
	end

	local total = 0
	local failures: { string } = {}
	local metrics: { [string]: number } = {
		WaveStartRequestCount = 0,
		WaitingForClearCount = 0,
		BossStartRequestCount = 0,
		StageCompletionCount = 0,
		UpdateCount = 0,
	}
	local function check(condition: boolean, id: string, message: string): ()
		total += 1
		if not condition then
			table.insert(failures, `{id}: {message}`)
		end
	end

	cleanup()
	local succeeded, failure = xpcall(function(): ()
		check(not StageService.StartStage("STAGE_01"), "SS-01", "StartStage succeeded before Initialize")
		check(StageService.Initialize() and StageService.Initialize(), "SS-02", "Initialize was not idempotent")

		local idle = StageService.GetSnapshot()
		check(
			idle.StageId == nil
				and idle.CurrentState == "Idle"
				and idle.CurrentWaveIndex == 0
				and idle.CurrentWaveId == nil
				and idle.TotalWaveCount == 0
				and not idle.BossStarted
				and not idle.StageCompleted
				and not StageService.IsRunning()
				and StageService.GetBossStartRequest() == nil,
			"SS-03",
			"Initialize did not produce a clean idle Runtime"
		)

		check(not StageService.StartStage("__MISSING_STAGE__"), "SS-04", "unknown StageId was accepted")
		check(StageService.GetSnapshot().StageId == nil, "SS-05", "unknown StageId changed Runtime")
		local invalidStageId: any = nil
		local invalidInputSafe, invalidInputRejected = pcall(function(): boolean
			return not StageService.StartStage(invalidStageId)
		end)
		check(invalidInputSafe and invalidInputRejected, "SS-05A", "invalid StageId input was unsafe or accepted")

		EnemyService.Initialize()
		PathService.Initialize()
		check(StageService.StartStage("STAGE_01"), "SS-06", "STAGE_01 did not start")
		metrics.WaveStartRequestCount = 1

		local running = StageService.GetSnapshot()
		check(
			running.StageId == "STAGE_01"
				and running.CurrentState == "WaveRunning"
				and running.CurrentWaveIndex == 1
				and running.CurrentWaveId == "WAVE_01"
				and running.TotalWaveCount == 3
				and not running.BossStarted
				and not running.StageCompleted
				and StageService.IsRunning(),
			"SS-07",
			"StartStage did not populate Runtime from StageConfig"
		)

		local firstWaveSnapshot = WaveManager.GetSnapshot()
		check(
			firstWaveSnapshot.CurrentState == "Preparing" and firstWaveSnapshot.CurrentWaveId == "WAVE_01",
			"SS-08",
			"StartStage did not request the first Wave"
		)
		check(not StageService.StartStage("STAGE_01"), "SS-09", "duplicate StartStage was accepted")
		local duplicateSnapshot = WaveManager.GetSnapshot()
		check(
			duplicateSnapshot.CurrentWaveId == firstWaveSnapshot.CurrentWaveId
				and duplicateSnapshot.StartTimestamp == firstWaveSnapshot.StartTimestamp
				and metrics.WaveStartRequestCount == 1,
			"SS-10",
			"duplicate StartStage issued another Wave start request"
		)

		local mutationSucceeded = pcall(function(): ()
			running.CurrentWaveIndex = 99
		end)
		local secondSnapshot = StageService.GetSnapshot()
		check(
			table.isfrozen(running)
				and not mutationSucceeded
				and running ~= secondSnapshot
				and secondSnapshot.CurrentWaveIndex == 1,
			"SS-11",
			"Snapshot was mutable or shared with Runtime"
		)

		local isolatedRuntime = StageRuntime.New()
		local isolatedSnapshot = StageRuntime.GetSnapshot(isolatedRuntime, 0)
		isolatedRuntime.CurrentWaveIndex = 7
		check(
			isolatedSnapshot.CurrentWaveIndex == 0 and isolatedRuntime.CurrentWaveIndex == 7,
			"SS-12",
			"StageRuntime and StageSnapshot were not separated"
		)
		check(table.isfrozen(StageService), "SS-13", "StageService public API table was mutable")

		for waveIndex, expectedWaveId in { "WAVE_01", "WAVE_02", "WAVE_03" } do
			local reachedWaiting = waitForStageState("WaitingForClear", waveIndex, metrics)
			if reachedWaiting then
				metrics.WaitingForClearCount += 1
			end
			local waiting = StageService.GetSnapshot()
			check(
				reachedWaiting
					and waiting.CurrentWaveId == expectedWaveId
					and #EnemyService.GetActiveEnemies() == 3,
				`SS-{13 + waveIndex * 2}`,
				`{expectedWaveId} did not reach WaitingForClear with one Formation`
			)

			destroyActiveEnemies()
			task.wait()
			if waveIndex < 3 then
				local advanced = waitForStageState("WaveRunning", waveIndex + 1, metrics)
				if advanced then
					metrics.WaveStartRequestCount += 1
				end
				check(
					advanced and StageService.GetSnapshot().CurrentWaveId == `WAVE_0{waveIndex + 1}`,
					`SS-{14 + waveIndex * 2}`,
					`{expectedWaveId} completion did not start the next Wave`
				)
			end
		end

		local beforeBoss = StageService.GetSnapshot()
		check(
			beforeBoss.CurrentState == "WaitingForClear"
				and not beforeBoss.BossStarted
				and StageService.GetBossStartRequest() == nil,
			"SS-20",
			"Boss request was visible before the final Wave completed"
		)

		local reachedBossTransition = waitForStageState("BossTransition", 3, metrics)
		local bossTransition = StageService.GetSnapshot()
		if reachedBossTransition and bossTransition.BossStarted then
			metrics.BossStartRequestCount += 1
		end
		local bossRequest = StageService.GetBossStartRequest()
		check(
			reachedBossTransition
				and bossTransition.BossStarted
				and not bossTransition.StageCompleted
				and bossRequest ~= nil
				and bossRequest.StageId == "STAGE_01"
				and bossRequest.BossId == "BOSS_01"
				and table.isfrozen(bossRequest),
			"SS-21",
			"final Wave did not produce one readonly Boss start request"
		)

		StageService.Update()
		metrics.UpdateCount += 1
		local completed = StageService.GetSnapshot()
		if completed.StageCompleted then
			metrics.StageCompletionCount += 1
		end
		check(
			completed.CurrentState == "StageCompleted"
				and completed.BossStarted
				and completed.StageCompleted
				and not StageService.IsRunning(),
			"SS-22",
			"BossTransition did not produce a stable StageCompleted state"
		)

		for _ = 1, 3 do
			StageService.Update()
			metrics.UpdateCount += 1
		end
		local stable = StageService.GetSnapshot()
		local repeatedBossRequest = StageService.GetBossStartRequest()
		check(
			stable.CurrentState == "StageCompleted"
				and stable.BossStarted
				and stable.StageCompleted
				and metrics.BossStartRequestCount == 1
				and metrics.StageCompletionCount == 1
				and repeatedBossRequest ~= nil
				and repeatedBossRequest.BossId == "BOSS_01",
			"SS-23",
			"Boss request or Stage completion was issued more than once"
		)
		check(not StageService.StartStage("STAGE_01"), "SS-24", "completed Stage restarted without Destroy")
	end, debug.traceback)

	if not succeeded then
		total += 1
		table.insert(failures, `SS-UNEXPECTED: {failure}`)
	end

	local cleanupSucceeded, cleanupFailure = pcall(cleanup)
	if not cleanupSucceeded then
		total += 1
		table.insert(failures, `SS-CLEANUP: {cleanupFailure}`)
	else
		local destroyed = StageService.GetSnapshot()
		metrics.QueueAfterCleanup = SpawnService.GetSnapshot().QueueLength
		metrics.EnemiesAfterCleanup = #EnemyService.GetActiveEnemies()
		metrics.FollowersAfterCleanup = #PathService.GetFollowers()
		metrics.RuntimeIdleAfterCleanup = if destroyed.StageId == nil
			and destroyed.CurrentState == "Idle"
			and destroyed.CurrentWaveIndex == 0
			and destroyed.CurrentWaveId == nil
			and destroyed.TotalWaveCount == 0
			and not destroyed.BossStarted
			and not destroyed.StageCompleted
			and not StageService.IsRunning()
			then 1
			else 0
		check(
			metrics.RuntimeIdleAfterCleanup == 1
				and metrics.QueueAfterCleanup == 0
				and metrics.EnemiesAfterCleanup == 0
				and metrics.FollowersAfterCleanup == 0,
			"SS-25",
			"Cleanup left Stage Runtime, Wave queue, Enemy, or Follower state behind"
		)
		check(not StageService.StartStage("STAGE_01"), "SS-26", "StartStage succeeded after Destroy")
	end

	return ValidationResult.Make(total, failures, metrics)
end

return table.freeze(StageServiceValidator)
