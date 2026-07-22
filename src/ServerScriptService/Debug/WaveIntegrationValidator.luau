--!strict

local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local Systems = ServerScriptService.Systems

local EnemyService = require(Systems.EnemyService)
local PathService = require(Systems.PathService)
local SpawnService = require(Systems.SpawnService)
local WaveManager = require(Systems.WaveManager)
local ValidationResult = require(script.Parent.ValidationResult)

type SpawnRequest = SpawnService.SpawnRequest
export type ValidationResult = ValidationResult.ValidationResult

type TestWave = {
	TestWaveId: string,
	ManagerWaveId: string,
	NextWaveId: string?,
	AdditionalRequests: number,
}

local SETTLE_TIMEOUT_SECONDS = 3

local TestWaves: { TestWave } = table.freeze({
	table.freeze({
		TestWaveId = "TEST_WAVE_01",
		ManagerWaveId = "WAVE_01",
		NextWaveId = "TEST_WAVE_02",
		AdditionalRequests = 1,
	}),
	table.freeze({
		TestWaveId = "TEST_WAVE_02",
		ManagerWaveId = "WAVE_01",
		NextWaveId = nil,
		AdditionalRequests = 0,
	}),
})

local WaveIntegrationValidator = {}

local function makeAdditionalRequest(testWaveId: string): SpawnRequest
	return {
		FormationId = "TARGET_DRONE_LINE",
		PathId = "STRAIGHT",
		EnemyType = "TARGET_DRONE",
		SpawnCount = 1,
		SpawnInterval = 0,
		StartDistance = 0,
		Metadata = {
			Validator = "WaveIntegrationValidator",
			TestWaveId = testWaveId,
		},
	}
end

local function waitForWaveState(expectedState: WaveManager.WaveState, timeoutSeconds: number): boolean
	local deadline = os.clock() + timeoutSeconds
	repeat
		WaveManager.Update()
		if WaveManager.GetSnapshot().CurrentState == expectedState then
			return true
		end
		task.wait(0.02)
	until os.clock() >= deadline
	return false
end

local function destroyActiveEnemies(): ()
	for _, activeEnemy in EnemyService.GetActiveEnemies() do
		PathService.UnregisterEnemy(activeEnemy.Model)
		EnemyService.DestroyEnemy(activeEnemy.Model)
	end
end

function WaveIntegrationValidator.Validate(): ValidationResult
	if not RunService:IsStudio() then
		return ValidationResult.Make(0, {}, {})
	end

	local total = 0
	local failures: { string } = {}
	local metrics: { [string]: number } = {
		WaveCount = #TestWaves,
		SpawnRequestCount = 0,
		FormationCount = 0,
		EnemyCount = 0,
		FollowerCount = 0,
	}
	local function check(condition: boolean, id: string, message: string): ()
		total += 1
		if not condition then
			table.insert(failures, `{id}: {message}`)
		end
	end

	WaveManager.Destroy()
	PathService.Destroy()
	EnemyService.Destroy()

	local succeeded, failure = xpcall(function(): ()
		EnemyService.Initialize()
		PathService.Initialize()
		WaveManager.Initialize()

		check(#TestWaves >= 2 and TestWaves[1].NextWaveId == TestWaves[2].TestWaveId, "WI-01", "test Wave chain is invalid")

		for waveIndex, testWave in TestWaves do
			check(WaveManager.StartWave(testWave.ManagerWaveId), `WI-{waveIndex}2`, `Wave {waveIndex} did not start`)
			WaveManager.Update()

			local beforeAdditional = SpawnService.GetSnapshot()
			local additionalIds: { string } = {}
			for _ = 1, testWave.AdditionalRequests do
				local requestId = SpawnService.Enqueue(makeAdditionalRequest(testWave.TestWaveId))
				if requestId ~= nil then
					table.insert(additionalIds, requestId)
				end
			end
			local queued = SpawnService.GetSnapshot()
			local waveRequestCount = 1 + testWave.AdditionalRequests
			metrics.SpawnRequestCount += waveRequestCount
			metrics.FormationCount += waveRequestCount

			local fifoValid = queued.QueueLength == waveRequestCount and beforeAdditional.QueueLength == 1
			if #additionalIds > 0 then
				fifoValid = fifoValid
					and queued.Queue[1].RequestId ~= additionalIds[1]
					and queued.Queue[2].RequestId == additionalIds[1]
			end
			check(fifoValid, `WI-{waveIndex}3`, `Wave {waveIndex} requests were not FIFO`)

			local waiting = waitForWaveState("WaitingForClear", SETTLE_TIMEOUT_SECONDS)
			local enemies = #EnemyService.GetActiveEnemies()
			local followers = #PathService.GetFollowers()
			local expectedEntities = waveRequestCount * 3
			metrics.EnemyCount += enemies
			metrics.FollowerCount += followers
			check(waiting, `WI-{waveIndex}4`, `Wave {waveIndex} did not reach WaitingForClear`)
			check(enemies == expectedEntities, `WI-{waveIndex}5`, `Wave {waveIndex} Enemy count was unexpected`)
			check(followers == expectedEntities, `WI-{waveIndex}6`, `Wave {waveIndex} Follower count was unexpected`)

			destroyActiveEnemies()
			task.wait()
			WaveManager.Update()
			check(
				WaveManager.GetSnapshot().CurrentState == "Completed" and WaveManager.IsWaveComplete(),
				`WI-{waveIndex}7`,
				`Wave {waveIndex} did not complete after enemy cleanup`
			)

			local nextWaveId = testWave.NextWaveId
			WaveManager.Update()
			check(WaveManager.GetSnapshot().CurrentState == "Idle", `WI-{waveIndex}8`, `Wave {waveIndex} did not return to Idle`)
			if waveIndex < #TestWaves then
				check(nextWaveId == TestWaves[waveIndex + 1].TestWaveId, `WI-{waveIndex}9`, "NextWaveId did not select the next test Wave")
			else
				check(nextWaveId == nil, `WI-{waveIndex}9`, "final test Wave had a NextWaveId")
			end
		end
	end, debug.traceback)

	if not succeeded then
		total += 1
		table.insert(failures, `WI-UNEXPECTED: {failure}`)
	end

	local cleanupSucceeded, cleanupFailure = pcall(function(): ()
		destroyActiveEnemies()
		WaveManager.Destroy()
		PathService.Destroy()
		EnemyService.Destroy()
	end)
	if not cleanupSucceeded then
		total += 1
		table.insert(failures, `WI-CLEANUP: {cleanupFailure}`)
	else
		metrics.QueueAfterCleanup = SpawnService.GetSnapshot().QueueLength
		metrics.EnemiesAfterCleanup = #EnemyService.GetActiveEnemies()
		metrics.FollowersAfterCleanup = #PathService.GetFollowers()
		local runtimeSnapshot = WaveManager.GetSnapshot()
		metrics.RuntimeIdleAfterCleanup = if runtimeSnapshot.CurrentState == "Idle" and runtimeSnapshot.CurrentWaveId == nil then 1 else 0
		check(
			metrics.QueueAfterCleanup == 0
				and metrics.EnemiesAfterCleanup == 0
				and metrics.FollowersAfterCleanup == 0
				and metrics.RuntimeIdleAfterCleanup == 1,
			"WI-20",
			"Cleanup left WaveRuntime, Queue, Enemy, or Follower state behind"
		)
	end

	return ValidationResult.Make(total, failures, metrics)
end

return table.freeze(WaveIntegrationValidator)
