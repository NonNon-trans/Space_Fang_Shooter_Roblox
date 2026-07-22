--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local Modules = ReplicatedStorage.Modules
local Systems = ServerScriptService.Systems

local StageConfig = require(Modules.StageConfig)
local WaveConfig = require(Modules.WaveConfig)
local EnemyService = require(Systems.EnemyService)
local GameFlow = require(Systems.GameFlow)
local PathService = require(Systems.PathService)
local SpawnService = require(Systems.SpawnService)
local WaveManager = require(Systems.WaveManager)
local ValidationResult = require(script.Parent.ValidationResult)

export type ValidationResult = ValidationResult.ValidationResult

local StageIntegrationValidator = {}

local function destroyActiveEnemies(): ()
	for _, activeEnemy in EnemyService.GetActiveEnemies() do
		PathService.UnregisterEnemy(activeEnemy.Model)
		EnemyService.DestroyEnemy(activeEnemy.Model)
	end
end

local function cleanup(): ()
	destroyActiveEnemies()
	GameFlow.Destroy()
	WaveManager.Destroy()
	PathService.Destroy()
	EnemyService.Destroy()
end

function StageIntegrationValidator.Validate(): ValidationResult
	if not RunService:IsStudio() then
		return ValidationResult.Make(0, {}, {})
	end

	local total = 0
	local failures: { string } = {}
	local metrics: { [string]: number } = {
		StageCount = 0,
		StageWaveReferenceCount = 0,
		ResolvedWaveReferenceCount = 0,
		MissingWaveReferenceCount = 0,
		DelegatedWaveCount = 0,
		GameFlowFirstWaveMatchesStage = 0,
	}
	local function check(condition: boolean, id: string, message: string): ()
		total += 1
		if not condition then
			table.insert(failures, `{id}: {message}`)
		end
	end

	cleanup()
	local succeeded, failure = xpcall(function(): ()
		local ids = StageConfig.GetAllIds()
		metrics.StageCount = #ids
		local stage = StageConfig.Get("STAGE_01")
		check(stage ~= nil, "SI-01", "GameFlow boundary could not obtain STAGE_01")
		if stage == nil then
			return
		end

		check(GameFlow.Initialize(), "SI-02", "GameFlow public boundary could not initialize")
		check(GameFlow.GetSnapshot().CurrentState == "Idle", "SI-03", "GameFlow was not Idle before Stage handoff")
		check(GameFlow.StartGame(), "SI-04", "GameFlow could not start through its public API")
		local gameSnapshot = GameFlow.GetSnapshot()
		metrics.GameFlowFirstWaveMatchesStage = if gameSnapshot.CurrentWaveId == stage.WaveIds[1] then 1 else 0
		check(
			metrics.GameFlowFirstWaveMatchesStage == 1,
			"SI-05",
			`GameFlow selected {tostring(gameSnapshot.CurrentWaveId)} instead of Stage first Wave {tostring(stage.WaveIds[1])}`
		)
		check(
			stage.BackgroundId == "SPACE_01" and stage.BossId == "BOSS_01",
			"SI-06",
			"BackgroundId or BossId was not available at the orchestration boundary"
		)
		check(
			#stage.WaveIds == 3
				and stage.WaveIds[1] == "WAVE_01"
				and stage.WaveIds[2] == "WAVE_02"
				and stage.WaveIds[3] == "WAVE_03",
			"SI-07",
			"Stage WaveIds order was not preserved"
		)

		metrics.StageWaveReferenceCount = #stage.WaveIds
		local missingWaveIds: { string } = {}
		for _, waveId in stage.WaveIds do
			if WaveConfig.Has(waveId) then
				metrics.ResolvedWaveReferenceCount += 1
			else
				metrics.MissingWaveReferenceCount += 1
				table.insert(missingWaveIds, waveId)
			end
		end
		check(
			metrics.MissingWaveReferenceCount == 0,
			"SI-08",
			`StageConfig WaveIds missing from WaveConfig: {table.concat(missingWaveIds, ",")}`
		)

		GameFlow.Destroy()
		EnemyService.Initialize()
		PathService.Initialize()
		for _, waveId in stage.WaveIds do
			WaveManager.Destroy()
			WaveManager.Initialize()
			if WaveManager.StartWave(waveId) then
				metrics.DelegatedWaveCount += 1
			end
		end
		check(
			metrics.DelegatedWaveCount == #stage.WaveIds,
			"SI-09",
			"WaveManager rejected one or more Stage WaveIds"
		)

		local snapshot = StageConfig.GetSnapshot(stage.StageId)
		check(
			snapshot ~= nil
				and snapshot.WaveCount == #stage.WaveIds
				and snapshot.BackgroundId == stage.BackgroundId
				and snapshot.HasBoss == (stage.BossId ~= nil),
			"SI-10",
			"StageSnapshot did not match StageDefinition"
		)
	end, debug.traceback)

	if not succeeded then
		total += 1
		table.insert(failures, `SI-UNEXPECTED: {failure}`)
	end

	local cleanupSucceeded, cleanupFailure = pcall(cleanup)
	if not cleanupSucceeded then
		total += 1
		table.insert(failures, `SI-CLEANUP: {cleanupFailure}`)
	else
		metrics.QueueAfterCleanup = SpawnService.GetSnapshot().QueueLength
		metrics.EnemiesAfterCleanup = #EnemyService.GetActiveEnemies()
		metrics.FollowersAfterCleanup = #PathService.GetFollowers()
		local gameSnapshot = GameFlow.GetSnapshot()
		local waveSnapshot = WaveManager.GetSnapshot()
		metrics.GameRuntimeIdleAfterCleanup = if gameSnapshot.CurrentState == "Idle"
			and gameSnapshot.CurrentWaveId == nil
			then 1
			else 0
		metrics.WaveRuntimeIdleAfterCleanup = if waveSnapshot.CurrentState == "Idle"
			and waveSnapshot.CurrentWaveId == nil
			then 1
			else 0
		check(
			metrics.QueueAfterCleanup == 0
				and metrics.EnemiesAfterCleanup == 0
				and metrics.FollowersAfterCleanup == 0
				and metrics.GameRuntimeIdleAfterCleanup == 1
				and metrics.WaveRuntimeIdleAfterCleanup == 1,
			"SI-11",
			"Cleanup left Runtime, Queue, Enemy, or Follower state behind"
		)
	end

	return ValidationResult.Make(total, failures, metrics)
end

return table.freeze(StageIntegrationValidator)
