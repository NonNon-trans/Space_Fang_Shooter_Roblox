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
local ResultPresentation = require(ServerScriptService.Systems.ResultPresentation)
local ResultPresentationRuntime = require(ServerScriptService.Systems.ResultPresentationRuntime)
local ValidationResult = require(script.Parent.ValidationResult)

export type ValidationResult = ValidationResult.ValidationResult

local ResultPresentationValidator = {}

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

local function resetBossLifecycle(initializeResult: boolean): (boolean, number)
	BossAI.Destroy()
	ResultPresentation.Destroy()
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
	if not BossDefeat.Initialize() then
		return false, 0
	end
	if initializeResult and not Result.Initialize() then
		return false, 0
	end

	return true, definition.MaxHP
end

local function destroyFixture(fixture: Fixture?): ()
	BossAI.Destroy()
	ResultPresentation.Destroy()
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

function ResultPresentationValidator.Validate(): ValidationResult
	if not RunService:IsStudio() then
		return ValidationResult.Make(0, {}, {})
	end

	local total = 0
	local failures: { string } = {}
	local metrics: { [string]: number } = {
		PresentationRequestCount = 0,
		TransitionRequestCount = 0,
		RewardRequestCount = 0,
		SimultaneousRequestBatchCount = 0,
		DuplicateRequestPreventedCount = 0,
		CompletedTransitionCount = 0,
		BossAIIntegrationCompletedCount = 0,
		HeartbeatConnectionsCreatedByResultPresentation = 0,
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
		local idle = ResultPresentation.GetSnapshot()
		check(
			not ResultPresentation.Update()
				and not ResultPresentation.CheckRequests()
				and not ResultPresentation.IsCompleted()
				and idle.BossInstance == nil
				and idle.State == "Destroyed"
				and not idle.Initialized,
			"RP-01",
			"pre-Initialize API state was unsafe"
		)
		check(not ResultPresentation.Initialize(), "RP-02", "Initialize succeeded without Result")

		fixture = createFixture()
		local prepared, maxHP = resetBossLifecycle(false)
		check(prepared, "RP-03", "Boss fixture could not initialize")
		check(not ResultPresentation.Initialize(), "RP-04", "Result-uninitialized state was accepted")
		check(Result.Initialize(), "RP-05", "Result fixture could not initialize")
		check(
			ResultPresentation.Initialize() and ResultPresentation.Initialize(),
			"RP-06",
			"Initialize was not idempotent"
		)

		local initialized = ResultPresentation.GetSnapshot()
		check(
			initialized.BossInstance == BossService.GetBossInstance()
				and initialized.State == "Idle"
				and not initialized.PresentationRequested
				and not initialized.TransitionRequested
				and not initialized.RewardRequested
				and not initialized.Completed
				and initialized.Initialized
				and not initialized.Destroyed,
			"RP-07",
			"Initialize did not produce Idle state"
		)
		check(
			not ResultPresentation.CheckRequests() and not ResultPresentation.IsCompleted(),
			"RP-08",
			"Result start gate was ignored"
		)

		check(BossHP.ApplyDamage(maxHP) and BossDefeat.Update(), "RP-09", "Boss defeat fixture could not publish requests")
		check(
			BossDefeat.GetSnapshot().ResultRequested
				and not Result.GetSnapshot().ResultStarted
				and not ResultPresentation.CheckRequests(),
			"RP-10",
			"individual request source bypassed ResultStarted"
		)
		check(Result.Update(), "RP-11", "Result did not start")

		local before = ResultPresentation.GetSnapshot()
		check(ResultPresentation.CheckRequests(), "RP-12", "simultaneous Result requests were not accepted")
		local completed = ResultPresentation.GetSnapshot()
		if not before.PresentationRequested and completed.PresentationRequested then
			metrics.PresentationRequestCount += 1
		end
		if not before.TransitionRequested and completed.TransitionRequested then
			metrics.TransitionRequestCount += 1
		end
		if not before.RewardRequested and completed.RewardRequested then
			metrics.RewardRequestCount += 1
		end
		if completed.PresentationRequested
			and completed.TransitionRequested
			and completed.RewardRequested
		then
			metrics.SimultaneousRequestBatchCount += 1
		end
		if completed.Completed then
			metrics.CompletedTransitionCount += 1
		end
		check(
			completed.State == "Completed"
				and completed.PresentationRequested
				and completed.TransitionRequested
				and completed.RewardRequested
				and completed.Completed
				and ResultPresentation.IsCompleted(),
			"RP-13",
			"request batch did not reach Completed"
		)

		ResultPresentation.CheckRequests()
		ResultPresentation.Update()
		local repeated = ResultPresentation.GetSnapshot()
		if metrics.PresentationRequestCount == 1 then
			metrics.DuplicateRequestPreventedCount += 1
		end
		if metrics.TransitionRequestCount == 1 then
			metrics.DuplicateRequestPreventedCount += 1
		end
		if metrics.RewardRequestCount == 1 then
			metrics.DuplicateRequestPreventedCount += 1
		end
		check(
			repeated.Completed
				and metrics.PresentationRequestCount == 1
				and metrics.TransitionRequestCount == 1
				and metrics.RewardRequestCount == 1,
			"RP-14",
			"one or more requests were processed more than once"
		)

		local mutationSucceeded = pcall(function(): ()
			completed.Completed = false
		end)
		local secondSnapshot = ResultPresentation.GetSnapshot()
		check(
			table.isfrozen(completed)
				and not mutationSucceeded
				and completed ~= secondSnapshot
				and secondSnapshot.Completed,
			"RP-15",
			"Snapshot was mutable or shared with Runtime"
		)

		ResultPresentation.Destroy()
		local destroyed = ResultPresentation.GetSnapshot()
		check(
			destroyed.BossInstance == nil
				and destroyed.State == "Destroyed"
				and not destroyed.PresentationRequested
				and not destroyed.TransitionRequested
				and not destroyed.RewardRequested
				and not destroyed.Completed
				and not destroyed.Initialized
				and destroyed.Destroyed,
			"RP-16",
			"Destroy left Runtime state"
		)
		check(
			not ResultPresentation.Update()
				and not ResultPresentation.CheckRequests()
				and not ResultPresentation.IsCompleted(),
			"RP-17",
			"post-Destroy API calls were unsafe"
		)
		ResultPresentation.Destroy()
		check(ResultPresentation.GetSnapshot().Destroyed, "RP-18", "second Destroy was not safe")

		local isolatedInstance = Instance.new("Model")
		local isolatedRuntime = ResultPresentationRuntime.New()
		isolatedRuntime.BossInstance = isolatedInstance
		isolatedRuntime.State = "Completed"
		isolatedRuntime.PresentationRequested = true
		isolatedRuntime.TransitionRequested = true
		isolatedRuntime.RewardRequested = true
		isolatedRuntime.Completed = true
		isolatedRuntime.Initialized = true
		isolatedRuntime.Destroyed = true
		ResultPresentationRuntime.Reset(isolatedRuntime)
		isolatedInstance:Destroy()
		check(
			isolatedRuntime.BossInstance == nil
				and isolatedRuntime.State == "Idle"
				and not isolatedRuntime.PresentationRequested
				and not isolatedRuntime.TransitionRequested
				and not isolatedRuntime.RewardRequested
				and not isolatedRuntime.Completed
				and not isolatedRuntime.Initialized
				and not isolatedRuntime.Destroyed,
			"RP-19",
			"ResultPresentationRuntime.Reset left mutable state"
		)
		check(
			table.isfrozen(ResultPresentation) and table.isfrozen(ResultPresentationRuntime),
			"RP-20",
			"ResultPresentation public module table was mutable"
		)

		local destroyedResultPrepared = resetBossLifecycle(true)
		check(destroyedResultPrepared, "RP-21", "lifecycle could not reset for destroyed Result test")
		check(ResultPresentation.Initialize(), "RP-22", "presentation could not initialize for destroyed Result test")
		Result.Destroy()
		check(not ResultPresentation.CheckRequests(), "RP-23", "destroyed Result was not rejected")

		local integratedPrepared, integratedMaxHP = resetBossLifecycle(true)
		check(integratedPrepared, "RP-24", "Boss lifecycle could not reset for BossAI integration")
		check(BossAI.Initialize() and BossAI.Start(), "RP-25", "BossAI integration could not Start")
		waitForHeartbeats(2)
		check(not ResultPresentation.IsCompleted(), "RP-26", "BossAI completed presentation before defeat")
		check(BossHP.ApplyDamage(integratedMaxHP), "RP-27", "BossAI integration lethal damage failed")
		waitForHeartbeats(2)
		local integrated = ResultPresentation.GetSnapshot()
		if integrated.Completed then
			metrics.BossAIIntegrationCompletedCount += 1
		end
		check(
			BossAI.IsRunning()
				and integrated.State == "Completed"
				and integrated.PresentationRequested
				and integrated.TransitionRequested
				and integrated.RewardRequested
				and integrated.Completed,
			"RP-28",
			"BossAI.Update did not drive ResultPresentation in order"
		)
		BossAI.Stop()
	end, debug.traceback)

	if not succeeded then
		total += 1
		table.insert(failures, `RP-UNEXPECTED: {failure}`)
	end

	local cleanupSucceeded, cleanupFailure = pcall(function(): ()
		destroyFixture(fixture)
	end)
	if not cleanupSucceeded then
		total += 1
		table.insert(failures, `RP-CLEANUP: {cleanupFailure}`)
	else
		local cleanupSnapshot = ResultPresentation.GetSnapshot()
		metrics.HeartbeatConnectionsAfterCleanup = if BossAI.IsRunning() then 1 else 0
		metrics.BossInstancesAfterCleanup = if BossService.GetBossInstance() == nil then 0 else 1
		metrics.RuntimeFieldsAfterCleanup = if cleanupSnapshot.BossInstance == nil
			and not cleanupSnapshot.PresentationRequested
			and not cleanupSnapshot.TransitionRequested
			and not cleanupSnapshot.RewardRequested
			and not cleanupSnapshot.Completed
			then 0
			else 1
		check(
			metrics.HeartbeatConnectionsAfterCleanup == 0
				and metrics.BossInstancesAfterCleanup == 0
				and metrics.RuntimeFieldsAfterCleanup == 0,
			"RP-29",
			"Cleanup left BossInstance, Runtime, or Heartbeat state"
		)
	end

	return ValidationResult.Make(total, failures, metrics)
end

return table.freeze(ResultPresentationValidator)
