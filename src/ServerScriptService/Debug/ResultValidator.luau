--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local BossAI = require(ServerScriptService.Systems.BossAI)
local BossConfig = require(ReplicatedStorage.Modules.BossConfig)
local BossDefeat = require(ServerScriptService.Systems.BossDefeat)
local BossHP = require(ServerScriptService.Systems.BossHP)
local BossService = require(ServerScriptService.Systems.BossService)
local Result = require(ServerScriptService.Systems.Result)
local ResultRuntime = require(ServerScriptService.Systems.ResultRuntime)
local ValidationResult = require(script.Parent.ValidationResult)

export type ValidationResult = ValidationResult.ValidationResult

local ResultValidator = {}

type Fixture = {
	CreatedPrefabsFolder: Folder?,
	CreatedPrefab: Model?,
	CreatedStageRoot: Folder?,
}

local function createFixture(): Fixture
	local fixture: Fixture = {
		CreatedPrefabsFolder = nil,
		CreatedPrefab = nil,
		CreatedStageRoot = nil,
	}

	local prefabsFolder = ServerStorage:FindFirstChild("Bosses")
	if prefabsFolder == nil then
		local folder = Instance.new("Folder")
		folder.Name = "Bosses"
		folder.Parent = ServerStorage
		prefabsFolder = folder
		fixture.CreatedPrefabsFolder = folder
	end

	if prefabsFolder:IsA("Folder") and prefabsFolder:FindFirstChild("SpaceFangBoss") == nil then
		local prefab = Instance.new("Model")
		prefab.Name = "SpaceFangBoss"
		local body = Instance.new("Part")
		body.Name = "Body"
		body.Anchored = true
		body.Parent = prefab
		prefab.PrimaryPart = body
		prefab.Parent = prefabsFolder
		fixture.CreatedPrefab = prefab
	end

	if Workspace:FindFirstChild("StageRoot") == nil then
		local stageRoot = Instance.new("Folder")
		stageRoot.Name = "StageRoot"
		stageRoot.Parent = Workspace
		fixture.CreatedStageRoot = stageRoot
	end

	return fixture
end

local function resetBossLifecycle(initializeDefeat: boolean): (boolean, number)
	BossAI.Destroy()
	Result.Destroy()
	BossDefeat.Destroy()
	BossHP.Destroy()
	BossService.Destroy()
	if not BossService.Initialize() or not BossService.Spawn("BOSS_01") then
		return false, 0
	end

	local definition = BossConfig.Get("BOSS_01")
	if definition == nil or not BossHP.Initialize(definition.MaxHP) then
		return false, 0
	end
	if initializeDefeat and not BossDefeat.Initialize() then
		return false, 0
	end

	return true, definition.MaxHP
end

local function destroyFixture(fixture: Fixture?): ()
	BossAI.Destroy()
	Result.Destroy()
	BossDefeat.Destroy()
	BossHP.Destroy()
	BossService.Destroy()
	if fixture == nil then
		return
	end

	if fixture.CreatedPrefab ~= nil then
		fixture.CreatedPrefab:Destroy()
	end
	if fixture.CreatedPrefabsFolder ~= nil and #fixture.CreatedPrefabsFolder:GetChildren() == 0 then
		fixture.CreatedPrefabsFolder:Destroy()
	end
	if fixture.CreatedStageRoot ~= nil and #fixture.CreatedStageRoot:GetChildren() == 0 then
		fixture.CreatedStageRoot:Destroy()
	end
end

local function waitForHeartbeats(count: number): ()
	for _ = 1, count do
		RunService.Heartbeat:Wait()
	end
end

function ResultValidator.Validate(): ValidationResult
	if not RunService:IsStudio() then
		return ValidationResult.Make(0, {}, {})
	end

	local total = 0
	local failures: { string } = {}
	local metrics: { [string]: number } = {
		ResultStartRequestCount = 0,
		DuplicateStartPreventedCount = 0,
		ResultUIRequestCount = 0,
		ScreenTransitionRequestCount = 0,
		RewardProcessingRequestCount = 0,
		BossAIIntegrationStartCount = 0,
		HeartbeatConnectionsCreatedByResult = 0,
	}
	local function check(condition: boolean, id: string, message: string): ()
		total += 1
		if not condition then
			table.insert(failures, `{id}: {message}`)
		end
	end

	destroyFixture(nil)
	local fixture: Fixture? = nil
	local succeeded, failure = xpcall(function(): ()
		local idle = Result.GetSnapshot()
		check(
			not Result.Update()
				and not Result.CheckResultRequest()
				and not Result.HasStarted()
				and idle.BossInstance == nil
				and idle.State == "Idle"
				and not idle.Initialized,
			"RESULT-01",
			"pre-Initialize API state was unsafe"
		)
		check(not Result.Initialize(), "RESULT-02", "Initialize succeeded without BossDefeat")

		fixture = createFixture()
		local prepared, maxHP = resetBossLifecycle(false)
		check(prepared, "RESULT-03", "Boss fixture could not initialize")
		check(not Result.Initialize(), "RESULT-04", "BossDefeat-uninitialized state was accepted")
		check(BossDefeat.Initialize(), "RESULT-05", "BossDefeat fixture could not initialize")
		check(Result.Initialize() and Result.Initialize(), "RESULT-06", "Initialize was not idempotent")

		local initialized = Result.GetSnapshot()
		check(
			initialized.BossInstance == BossService.GetBossInstance()
				and initialized.State == "Idle"
				and not initialized.ResultRequested
				and not initialized.ResultStarted
				and initialized.Initialized
				and not initialized.Destroyed
				and not initialized.ResultUIRequested
				and not initialized.ScreenTransitionRequested
				and not initialized.RewardProcessingRequested,
			"RESULT-07",
			"Initialize did not produce Idle state"
		)
		check(not Result.CheckResultRequest() and not Result.HasStarted(), "RESULT-08", "live Boss triggered Result")
		check(BossHP.ApplyDamage(maxHP), "RESULT-09", "lethal damage could not be applied")
		check(BossDefeat.Update() and BossDefeat.GetSnapshot().ResultRequested, "RESULT-10", "BossDefeat did not publish Result request")

		local startedBefore = Result.HasStarted()
		check(Result.CheckResultRequest() and Result.HasStarted(), "RESULT-11", "Result request did not start Result")
		local started = Result.GetSnapshot()
		if not startedBefore and started.ResultStarted then
			metrics.ResultStartRequestCount += 1
		end
		metrics.ResultUIRequestCount = if started.ResultUIRequested then 1 else 0
		metrics.ScreenTransitionRequestCount = if started.ScreenTransitionRequested then 1 else 0
		metrics.RewardProcessingRequestCount = if started.RewardProcessingRequested then 1 else 0
		check(
			started.State == "Started"
				and started.ResultRequested
				and started.ResultStarted
				and started.ResultUIRequested
				and started.ScreenTransitionRequested
				and started.RewardProcessingRequested,
			"RESULT-12",
			"Result start request interfaces were not exposed together"
		)

		Result.CheckResultRequest()
		Result.Update()
		local repeated = Result.GetSnapshot()
		if metrics.ResultStartRequestCount == 1 and repeated.ResultStarted then
			metrics.DuplicateStartPreventedCount += 1
		end
		check(repeated.State == "Started" and metrics.ResultStartRequestCount == 1, "RESULT-13", "Result start ran more than once")

		local mutationSucceeded = pcall(function(): ()
			started.ResultStarted = false
		end)
		local secondSnapshot = Result.GetSnapshot()
		check(
			table.isfrozen(started)
				and not mutationSucceeded
				and started ~= secondSnapshot
				and secondSnapshot.ResultStarted,
			"RESULT-14",
			"Snapshot was mutable or shared with Runtime"
		)

		Result.Destroy()
		local destroyed = Result.GetSnapshot()
		check(
			destroyed.BossInstance == nil
				and destroyed.State == "Idle"
				and not destroyed.ResultRequested
				and not destroyed.ResultStarted
				and not destroyed.Initialized
				and destroyed.Destroyed,
			"RESULT-15",
			"Destroy left Runtime state"
		)
		check(
			not Result.Update() and not Result.CheckResultRequest() and not Result.HasStarted(),
			"RESULT-16",
			"post-Destroy API calls were unsafe"
		)
		Result.Destroy()
		check(Result.GetSnapshot().Destroyed, "RESULT-17", "second Destroy was not safe")

		local isolatedInstance = Instance.new("Model")
		local isolatedRuntime = ResultRuntime.New()
		isolatedRuntime.BossInstance = isolatedInstance
		isolatedRuntime.ResultRequested = true
		isolatedRuntime.ResultStarted = true
		isolatedRuntime.Initialized = true
		isolatedRuntime.Destroyed = true
		ResultRuntime.Reset(isolatedRuntime)
		isolatedInstance:Destroy()
		check(
			isolatedRuntime.BossInstance == nil
				and not isolatedRuntime.ResultRequested
				and not isolatedRuntime.ResultStarted
				and not isolatedRuntime.Initialized
				and not isolatedRuntime.Destroyed,
			"RESULT-18",
			"ResultRuntime.Reset left mutable state"
		)
		check(table.isfrozen(Result) and table.isfrozen(ResultRuntime), "RESULT-19", "Result public module table was mutable")

		local integratedPrepared, integratedMaxHP = resetBossLifecycle(true)
		check(integratedPrepared, "RESULT-20", "Boss lifecycle could not reset for BossAI integration")
		check(BossAI.Initialize() and BossAI.Start(), "RESULT-21", "BossAI integration could not Start")
		waitForHeartbeats(2)
		check(not Result.HasStarted(), "RESULT-22", "BossAI started Result before defeat")
		check(BossHP.ApplyDamage(integratedMaxHP), "RESULT-23", "BossAI integration lethal damage failed")
		waitForHeartbeats(2)
		local integrated = Result.GetSnapshot()
		if integrated.ResultStarted then
			metrics.BossAIIntegrationStartCount += 1
		end
		check(
			BossAI.IsRunning()
				and integrated.State == "Started"
				and integrated.ResultRequested
				and integrated.ResultStarted,
			"RESULT-24",
			"BossAI.Update did not drive the Result transition"
		)
		waitForHeartbeats(2)
		check(Result.HasStarted() and metrics.BossAIIntegrationStartCount == 1, "RESULT-25", "BossAI integration duplicated Result start")
		BossAI.Stop()
	end, debug.traceback)

	if not succeeded then
		total += 1
		table.insert(failures, `RESULT-UNEXPECTED: {failure}`)
	end

	local cleanupSucceeded, cleanupFailure = pcall(function(): ()
		destroyFixture(fixture)
	end)
	if not cleanupSucceeded then
		total += 1
		table.insert(failures, `RESULT-CLEANUP: {cleanupFailure}`)
	else
		local cleanupSnapshot = Result.GetSnapshot()
		metrics.HeartbeatConnectionsAfterCleanup = if BossAI.IsRunning() then 1 else 0
		metrics.BossInstancesAfterCleanup = if BossService.GetBossInstance() == nil then 0 else 1
		metrics.RuntimeFieldsAfterCleanup = if cleanupSnapshot.BossInstance == nil
			and not cleanupSnapshot.ResultRequested
			and not cleanupSnapshot.ResultStarted
			then 0
			else 1
		check(
			metrics.HeartbeatConnectionsAfterCleanup == 0
				and metrics.BossInstancesAfterCleanup == 0
				and metrics.RuntimeFieldsAfterCleanup == 0,
			"RESULT-26",
			"Cleanup left BossInstance, ResultRuntime, or Heartbeat state"
		)
	end

	return ValidationResult.Make(total, failures, metrics)
end

return table.freeze(ResultValidator)
