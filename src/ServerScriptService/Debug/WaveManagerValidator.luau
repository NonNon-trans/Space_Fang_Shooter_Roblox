--!strict

local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local Systems = ServerScriptService.Systems

local EnemyService = require(Systems.EnemyService)
local PathService = require(Systems.PathService)
local SpawnService = require(Systems.SpawnService)
local WaveManager = require(Systems.WaveManager)
local ValidationResult = require(script.Parent.ValidationResult)

export type ValidationResult = ValidationResult.ValidationResult

local SETTLE_TIMEOUT_SECONDS = 3

local WaveManagerValidator = {}

local function resetServices(): ()
	WaveManager.Destroy()
	PathService.Destroy()
	EnemyService.Destroy()
	EnemyService.Initialize()
	PathService.Initialize()
	WaveManager.Initialize()
end

local function waitForState(expectedState: WaveManager.WaveState, timeoutSeconds: number): boolean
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

function WaveManagerValidator.Validate(): ValidationResult
	if not RunService:IsStudio() then
		return ValidationResult.Make(0, {}, {})
	end

	local total = 0
	local failures: { string } = {}
	local metrics: { [string]: number } = {}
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
		check(not WaveManager.StartWave("WAVE_01"), "WM-01", "StartWave succeeded before Initialize")
		check(WaveManager.Initialize() and WaveManager.Initialize(), "WM-02", "Initialize was not idempotent")
		check(WaveManager.GetSnapshot().CurrentState == "Idle", "WM-03", "initial state was not Idle")
		check(not WaveManager.StartWave("__MISSING_WAVE__"), "WM-04", "unknown WaveId was accepted")

		EnemyService.Initialize()
		PathService.Initialize()
		check(WaveManager.StartWave("WAVE_01"), "WM-05", "valid Wave did not start")
		local preparing = WaveManager.GetSnapshot()
		check(
			preparing.CurrentState == "Preparing" and preparing.RemainingSpawnRequests == 1,
			"WM-06",
			"StartWave did not enter Preparing"
		)
		check(not WaveManager.StartWave("WAVE_01"), "WM-07", "duplicate StartWave was accepted")

		WaveManager.Update()
		check(WaveManager.GetSnapshot().CurrentState == "Spawning", "WM-08", "Preparing did not enter Spawning")
		local waiting = waitForState("WaitingForClear", SETTLE_TIMEOUT_SECONDS)
		local waitingSnapshot = WaveManager.GetSnapshot()
		local enemyCount = #EnemyService.GetActiveEnemies()
		local followerCount = #PathService.GetFollowers()
		metrics.EnemyCount = enemyCount
		metrics.FollowerCount = followerCount
		check(
			waiting and waitingSnapshot.RemainingSpawnRequests == 0,
			"WM-09",
			"Spawning did not enter WaitingForClear"
		)
		check(enemyCount == 3 and followerCount == 3, "WM-10", "SpawnService integration did not create one Formation")
		check(not WaveManager.IsWaveComplete(), "WM-11", "Wave completed while enemies remained")

		local mutationSucceeded = pcall(function(): ()
			waitingSnapshot.CurrentState = "Idle"
		end)
		check(table.isfrozen(waitingSnapshot) and not mutationSucceeded, "WM-12", "Snapshot was mutable")

		destroyActiveEnemies()
		task.wait()
		WaveManager.Update()
		local completed = WaveManager.GetSnapshot()
		check(completed.CurrentState == "Completed", "WM-13", "WaitingForClear did not enter Completed")
		check(WaveManager.IsWaveComplete(), "WM-14", "IsWaveComplete was false in Completed")

		WaveManager.Update()
		local stable = WaveManager.GetSnapshot()
		check(
			stable.CurrentState == "Idle" and stable.CurrentWaveId == nil,
			"WM-15",
			"Completed did not return to stable Idle"
		)

		WaveManager.Destroy()
		local destroyed = WaveManager.GetSnapshot()
		local postDestroySafe = pcall(function(): ()
			WaveManager.Update()
		end)
		check(
			postDestroySafe
				and destroyed.CurrentState == "Idle"
				and not WaveManager.StartWave("WAVE_01"),
			"WM-16",
			"Destroy left unsafe API state"
		)
		check(WaveManager.Initialize(), "WM-17", "WaveManager could not be reinitialized")
	end, debug.traceback)

	if not succeeded then
		total += 1
		table.insert(failures, `WM-UNEXPECTED: {failure}`)
	end

	local cleanupSucceeded, cleanupFailure = pcall(function(): ()
		destroyActiveEnemies()
		WaveManager.Destroy()
		PathService.Destroy()
		EnemyService.Destroy()
	end)
	if not cleanupSucceeded then
		total += 1
		table.insert(failures, `WM-CLEANUP: {cleanupFailure}`)
	end

	metrics.QueueAfterCleanup = SpawnService.GetSnapshot().QueueLength
	metrics.EnemiesAfterCleanup = #EnemyService.GetActiveEnemies()
	metrics.FollowersAfterCleanup = #PathService.GetFollowers()
	return ValidationResult.Make(total, failures, metrics)
end

return table.freeze(WaveManagerValidator)
