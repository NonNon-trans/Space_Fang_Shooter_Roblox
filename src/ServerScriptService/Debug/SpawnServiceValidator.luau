--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local Systems = ServerScriptService.Systems

local EnemyService = require(Systems.EnemyService)
local PathService = require(Systems.PathService)
local SpawnService = require(Systems.SpawnService)
local ValidationResult = require(script.Parent.ValidationResult)

type SpawnRequest = SpawnService.SpawnRequest
export type ValidationResult = ValidationResult.ValidationResult

local SETTLE_TIMEOUT_SECONDS = 3

local SpawnServiceValidator = {}

local function makeRequest(spawnCount: number, spawnInterval: number): SpawnRequest
	return {
		FormationId = "TARGET_DRONE_LINE",
		PathId = "STRAIGHT",
		EnemyType = "TARGET_DRONE",
		SpawnCount = spawnCount,
		SpawnInterval = spawnInterval,
		StartDistance = 0,
		Metadata = {
			Validator = "SpawnServiceValidator",
		},
	}
end

local function resetServices(): ()
	SpawnService.Destroy()
	PathService.Destroy()
	EnemyService.Destroy()
	EnemyService.Initialize()
	PathService.Initialize()
	SpawnService.Initialize()
end

local function waitUntilSettled(timeoutSeconds: number): boolean
	local deadline = os.clock() + timeoutSeconds
	repeat
		local snapshot = SpawnService.GetSnapshot()
		if snapshot.QueueLength == 0 and snapshot.ActiveRequestId == nil then
			return true
		end
		task.wait(0.02)
	until os.clock() >= deadline
	return false
end

function SpawnServiceValidator.Validate(): ValidationResult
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

	SpawnService.Destroy()
	PathService.Destroy()
	EnemyService.Destroy()

	local succeeded, failure = xpcall(function(): ()
		check(SpawnService.Enqueue(makeRequest(1, 0)) == nil, "SS-01", "Enqueue was accepted before Initialize")
		check(SpawnService.Initialize() and SpawnService.Initialize(), "SS-02", "Initialize was not idempotent")

		local firstId = SpawnService.Enqueue(makeRequest(2, 0.15))
		local secondId = SpawnService.Enqueue(makeRequest(1, 0))
		local queueSnapshot = SpawnService.GetSnapshot()
		metrics.InitialQueueLength = queueSnapshot.QueueLength
		check(firstId ~= nil and secondId ~= nil and firstId ~= secondId, "SS-03", "unique RequestIds were not issued")
		check(
			firstId ~= nil
				and secondId ~= nil
				and queueSnapshot.QueueLength == 2
				and queueSnapshot.Queue[1].RequestId == firstId
				and queueSnapshot.Queue[2].RequestId == secondId,
			"SS-04",
			"Queue Snapshot did not preserve FIFO order"
		)
		local mutationSucceeded = pcall(function(): ()
			queueSnapshot.Queue[1].Request.SpawnCount = 99
		end)
		check(
			table.isfrozen(queueSnapshot)
				and table.isfrozen(queueSnapshot.Queue)
				and table.isfrozen(queueSnapshot.Queue[1])
				and table.isfrozen(queueSnapshot.Queue[1].Request)
				and not mutationSucceeded,
			"SS-05",
			"Snapshot or SpawnRequest was mutable"
		)
		check(secondId ~= nil and SpawnService.Cancel(secondId), "SS-06", "Cancel did not remove a pending request")
		check(not SpawnService.Cancel("__MISSING_REQUEST__"), "SS-07", "Cancel accepted an unknown RequestId")
		SpawnService.Flush()
		local flushed = SpawnService.GetSnapshot()
		check(flushed.QueueLength == 0 and flushed.ActiveRequestId == nil, "SS-08", "Flush did not clear the pending Queue")
		task.wait()

		resetServices()
		local completedId = SpawnService.Enqueue(makeRequest(1, 0))
		local settled = waitUntilSettled(SETTLE_TIMEOUT_SECONDS)
		local completed = SpawnService.GetSnapshot()
		local completedEnemies = #EnemyService.GetActiveEnemies()
		local completedFollowers = #PathService.GetFollowers()
		metrics.CompletedEnemies = completedEnemies
		metrics.CompletedFollowers = completedFollowers
		check(
			completedId ~= nil and settled and completed.State == "Completed" and completed.QueueLength == 0,
			"SS-09",
			"a valid request did not complete"
		)
		check(completedEnemies == 3 and completedFollowers == 3, "SS-10", "EnemyService or PathService integration failed")

		resetServices()
		local activeId = SpawnService.Enqueue(makeRequest(3, 0.4))
		task.wait(0.1)
		local activeEnemyCount = #EnemyService.GetActiveEnemies()
		metrics.ActiveDestroyEnemiesBefore = activeEnemyCount
		SpawnService.Destroy()
		task.wait(0.45)
		local destroyed = SpawnService.GetSnapshot()
		local enemiesAfterDestroy = #EnemyService.GetActiveEnemies()
		local followersAfterDestroy = #PathService.GetFollowers()
		metrics.QueueAfterDestroy = destroyed.QueueLength
		metrics.EnemiesAfterDestroy = enemiesAfterDestroy
		metrics.FollowersAfterDestroy = followersAfterDestroy
		check(activeId ~= nil and activeEnemyCount == 3, "SS-11", "active Destroy setup did not spawn one Formation")
		check(
			not destroyed.Initialized and destroyed.QueueLength == 0 and destroyed.ActiveRequestId == nil,
			"SS-12",
			"Destroy left request state behind"
		)
		check(enemiesAfterDestroy == 0 and followersAfterDestroy == 0, "SS-13", "Destroy left Enemy or Follower state behind")

		local postDestroySucceeded = pcall(function(): ()
			SpawnService.Flush()
		end)
		check(
			postDestroySucceeded
				and SpawnService.Enqueue(makeRequest(1, 0)) == nil
				and not SpawnService.Cancel("__MISSING_REQUEST__"),
			"SS-14",
			"API use after Destroy was unsafe"
		)
		check(SpawnService.Initialize(), "SS-15", "SpawnService could not be reinitialized after Destroy")
	end, debug.traceback)

	if not succeeded then
		total += 1
		table.insert(failures, `SS-UNEXPECTED: {failure}`)
	end

	local cleanupSucceeded, cleanupFailure = pcall(function(): ()
		SpawnService.Destroy()
		PathService.Destroy()
		EnemyService.Destroy()
	end)
	if not cleanupSucceeded then
		total += 1
		table.insert(failures, `SS-CLEANUP: {cleanupFailure}`)
	end

	return ValidationResult.Make(total, failures, metrics)
end

return table.freeze(SpawnServiceValidator)
