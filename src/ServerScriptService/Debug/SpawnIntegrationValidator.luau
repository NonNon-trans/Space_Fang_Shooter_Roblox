--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local Modules = ReplicatedStorage.Modules
local Systems = ServerScriptService.Systems

local FormationConfig = require(Modules.FormationConfig)
local EnemyService = require(Systems.EnemyService)
local PathService = require(Systems.PathService)
local SpawnService = require(Systems.SpawnService)
local ValidationResult = require(script.Parent.ValidationResult)

type SpawnRequest = SpawnService.SpawnRequest
export type ValidationResult = ValidationResult.ValidationResult

local REQUEST_COUNT = 2
local FIRST_REQUEST_FORMATIONS = 2
local SECOND_REQUEST_FORMATIONS = 1
local SETTLE_TIMEOUT_SECONDS = 3
local SPACING_TOLERANCE = 0.1

local SpawnIntegrationValidator = {}

local function makeRequest(spawnCount: number, spawnInterval: number, label: string): SpawnRequest
	return {
		FormationId = "TARGET_DRONE_LINE",
		PathId = "STRAIGHT",
		EnemyType = "TARGET_DRONE",
		SpawnCount = spawnCount,
		SpawnInterval = spawnInterval,
		StartDistance = 0,
		Metadata = {
			Scenario = label,
		},
	}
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

function SpawnIntegrationValidator.Validate(): ValidationResult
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
		local formation = FormationConfig.Get("TARGET_DRONE_LINE")
		assert(formation ~= nil, "TARGET_DRONE_LINE is unavailable")

		EnemyService.Initialize()
		PathService.Initialize()
		SpawnService.Initialize()

		local firstId = SpawnService.Enqueue(makeRequest(FIRST_REQUEST_FORMATIONS, 0.15, "FIRST"))
		local secondId = SpawnService.Enqueue(makeRequest(SECOND_REQUEST_FORMATIONS, 0.05, "SECOND"))
		local queued = SpawnService.GetSnapshot()
		metrics.RequestCount = REQUEST_COUNT
		metrics.FormationCount = FIRST_REQUEST_FORMATIONS + SECOND_REQUEST_FORMATIONS
		check(
			firstId ~= nil
				and secondId ~= nil
				and queued.QueueLength == REQUEST_COUNT
				and queued.Queue[1].RequestId == firstId
				and queued.Queue[2].RequestId == secondId,
			"SI-01",
			"multiple requests were not queued in FIFO order"
		)

		local settled = waitUntilSettled(SETTLE_TIMEOUT_SECONDS)
		local completed = SpawnService.GetSnapshot()
		check(settled and completed.State == "Completed", "SI-02", "multiple requests did not complete")
		check(completed.QueueLength == 0 and completed.ActiveRequestId == nil, "SI-03", "completed Queue was not empty")

		local activeEnemies = EnemyService.GetActiveEnemies()
		local followers = PathService.GetFollowers()
		local formationCount = FIRST_REQUEST_FORMATIONS + SECOND_REQUEST_FORMATIONS
		local expectedEnemyCount = formationCount * formation.UnitCount
		metrics.EnemyCount = #activeEnemies
		metrics.FollowerCount = #followers
		check(#activeEnemies == expectedEnemyCount, "SI-04", "EnemyService did not create the expected Enemy count")
		check(#followers == expectedEnemyCount, "SI-05", "PathService did not register the expected Follower count")

		local metadataValid = true
		local spawnSequenceValid = true
		local previousSpawnSequence = 0
		local followerModels: { [Model]: boolean } = {}
		for _, follower in followers do
			followerModels[follower.Model] = true
		end
		for activeIndex, activeEnemy in activeEnemies do
			local expectedFormationIndex = ((activeIndex - 1) % formation.UnitCount) + 1
			metadataValid = metadataValid
				and activeEnemy.FormationId == formation.Id
				and activeEnemy.PathId == formation.PathId
				and activeEnemy.FormationIndex == expectedFormationIndex
		spawnSequenceValid = spawnSequenceValid and activeEnemy.SpawnSequence > previousSpawnSequence
		previousSpawnSequence = activeEnemy.SpawnSequence
		end
		check(metadataValid, "SI-06", "Formation or Path metadata was not preserved")
		check(spawnSequenceValid, "SI-07", "Enemy SpawnSequence was not strictly increasing")

		local allFollowersRegistered = true
		for _, activeEnemy in activeEnemies do
			allFollowersRegistered = allFollowersRegistered and followerModels[activeEnemy.Model] == true
		end
		check(allFollowersRegistered, "SI-08", "one or more spawned Enemies were not registered with PathService")

		local maxSpacingError = 0
		for formationStart = 1, #activeEnemies, formation.UnitCount do
			for index = formationStart + 1, formationStart + formation.UnitCount - 1 do
				local previousModel = activeEnemies[index - 1].Model
				local currentModel = activeEnemies[index].Model
				local actualSpacing = (currentModel:GetPivot().Position - previousModel:GetPivot().Position).Magnitude
				maxSpacingError = math.max(maxSpacingError, math.abs(actualSpacing - formation.UnitSpacing.Magnitude))
			end
		end
		metrics.MaxSpacingError = maxSpacingError
		check(maxSpacingError <= SPACING_TOLERANCE, "SI-09", "Formation spacing changed during integrated spawning")
	end, debug.traceback)

	if not succeeded then
		total += 1
		table.insert(failures, `SI-UNEXPECTED: {failure}`)
	end

	local cleanupSucceeded, cleanupFailure = pcall(function(): ()
		SpawnService.Destroy()
		PathService.Destroy()
		EnemyService.Destroy()
	end)
	if not cleanupSucceeded then
		total += 1
		table.insert(failures, `SI-CLEANUP: {cleanupFailure}`)
	else
		metrics.QueueAfterCleanup = SpawnService.GetSnapshot().QueueLength
		metrics.EnemiesAfterCleanup = #EnemyService.GetActiveEnemies()
		metrics.FollowersAfterCleanup = #PathService.GetFollowers()
		check(
			metrics.QueueAfterCleanup == 0
				and metrics.EnemiesAfterCleanup == 0
				and metrics.FollowersAfterCleanup == 0,
			"SI-10",
			"integration cleanup left Queue, Enemy, or Follower state behind"
		)
	end

	return ValidationResult.Make(total, failures, metrics)
end

return table.freeze(SpawnIntegrationValidator)
