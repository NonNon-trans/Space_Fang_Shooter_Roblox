--!strict

local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local BossAI = require(ServerScriptService.Systems.BossAI)
local BossAIRuntime = require(ServerScriptService.Systems.BossAIRuntime)
local BossService = require(ServerScriptService.Systems.BossService)
local ValidationResult = require(script.Parent.ValidationResult)

export type ValidationResult = ValidationResult.ValidationResult

local BossAIValidator = {}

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

local function destroyFixture(fixture: Fixture?): ()
	BossAI.Destroy()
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

function BossAIValidator.Validate(): ValidationResult
	if not RunService:IsStudio() then
		return ValidationResult.Make(0, {}, {})
	end

	local total = 0
	local failures: { string } = {}
	local metrics: { [string]: number } = {
		StartRequestCount = 0,
		SuccessfulStartCount = 0,
		DuplicateStartRejectedCount = 0,
		PeakHeartbeatConnectionCount = 0,
		HeartbeatStopProofCount = 0,
	}
	local activeConnectionCount = 0
	local function check(condition: boolean, id: string, message: string): ()
		total += 1
		if not condition then
			table.insert(failures, `{id}: {message}`)
		end
	end
	local function recordStart(result: boolean): ()
		metrics.StartRequestCount += 1
		if result then
			metrics.SuccessfulStartCount += 1
			activeConnectionCount += 1
			metrics.PeakHeartbeatConnectionCount = math.max(metrics.PeakHeartbeatConnectionCount, activeConnectionCount)
		end
	end
	local function recordStop(): ()
		if activeConnectionCount > 0 then
			activeConnectionCount -= 1
		end
	end

	destroyFixture(nil)
	local fixture: Fixture? = nil
	local succeeded, failure = xpcall(function(): ()
		check(BossAI.GetState() == "Stopped" and not BossAI.IsRunning(), "BAI-01", "pre-Initialize state was not safely stopped")
		local preInitializeStart = BossAI.Start()
		recordStart(preInitializeStart)
		check(not preInitializeStart, "BAI-02", "Start succeeded before Initialize")

		check(BossAI.Initialize() and BossAI.Initialize(), "BAI-03", "Initialize was not idempotent")
		check(BossAI.GetState() == "Idle" and not BossAI.IsRunning(), "BAI-04", "Initialize did not produce Idle state")

		local missingBossStart = BossAI.Start()
		recordStart(missingBossStart)
		check(not missingBossStart and BossAI.GetState() == "Idle", "BAI-05", "Start did not safely reject a missing BossInstance")

		fixture = createFixture()
		check(BossService.Initialize() and BossService.Spawn("BOSS_01"), "BAI-06", "BossService fixture could not spawn BOSS_01")

		local firstStart = BossAI.Start()
		recordStart(firstStart)
		check(firstStart and BossAI.GetState() == "Active" and BossAI.IsRunning(), "BAI-07", "normal Start did not activate BossAI")
		waitForHeartbeats(2)
		check(BossAI.IsRunning() and BossAI.GetState() == "Active", "BAI-08", "Heartbeat update loop did not remain active")

		local duplicateStart = BossAI.Start()
		recordStart(duplicateStart)
		if not duplicateStart then
			metrics.DuplicateStartRejectedCount += 1
		end
		check(not duplicateStart and activeConnectionCount == 1 and BossAI.IsRunning(), "BAI-09", "duplicate Start was not rejected")

		BossAI.Update(-1)
		BossAI.Update(0 / 0)
		BossAI.Update(math.huge)
		check(BossAI.IsRunning() and BossAI.GetState() == "Active", "BAI-10", "invalid deltaTime changed AI state")

		BossAI.Stop()
		recordStop()
		BossAI.Stop()
		waitForHeartbeats(2)
		check(not BossAI.IsRunning() and BossAI.GetState() == "Stopped" and activeConnectionCount == 0, "BAI-11", "Stop did not halt the update loop")

		local restart = BossAI.Start()
		recordStart(restart)
		check(restart and BossAI.IsRunning() and BossAI.GetState() == "Active", "BAI-12", "Stopped BossAI could not restart")
		local activeBoss = BossService.GetBossInstance()
		check(activeBoss ~= nil, "BAI-13", "BossInstance disappeared before external-destroy test")
		if activeBoss ~= nil then
			activeBoss:Destroy()
		end
		waitForHeartbeats(2)
		if not BossAI.IsRunning() and BossAI.GetState() == "Stopped" then
			metrics.HeartbeatStopProofCount += 1
			recordStop()
		end
		check(
			not BossAI.IsRunning() and BossAI.GetState() == "Stopped" and activeConnectionCount == 0,
			"BAI-14",
			"Heartbeat did not stop after BossInstance was externally destroyed"
		)

		BossAI.Destroy()
		check(not BossAI.IsRunning() and BossAI.GetState() == "Stopped", "BAI-15", "Destroy left BossAI running")
		local postDestroyStart = BossAI.Start()
		recordStart(postDestroyStart)
		BossAI.Update(1 / 60)
		check(not postDestroyStart and not BossAI.IsRunning() and BossAI.GetState() == "Stopped", "BAI-16", "Destroy did not reject Start or Update")

		local isolatedInstance = Instance.new("Model")
		local isolatedRuntime = BossAIRuntime.New()
		isolatedRuntime.BossInstance = isolatedInstance
		isolatedRuntime.State = "Active"
		isolatedRuntime.Initialized = true
		isolatedRuntime.Running = true
		isolatedRuntime.Destroyed = true
		isolatedRuntime.UpdateCount = 5
		BossAIRuntime.Reset(isolatedRuntime)
		isolatedInstance:Destroy()
		check(
			isolatedRuntime.BossInstance == nil
				and isolatedRuntime.State == "Idle"
				and not isolatedRuntime.Initialized
				and not isolatedRuntime.Running
				and isolatedRuntime.HeartbeatConnection == nil
				and not isolatedRuntime.Destroyed
				and isolatedRuntime.UpdateCount == 0,
			"BAI-17",
			"BossAIRuntime.Reset left mutable state"
		)
		check(table.isfrozen(BossAI) and table.isfrozen(BossAIRuntime), "BAI-18", "BossAI public module table was mutable")

		BossService.Destroy()
		check(BossService.Initialize() and BossService.Spawn("BOSS_01"), "BAI-19", "BossService could not respawn for reinitialize test")
		check(BossAI.Initialize() and BossAI.GetState() == "Idle", "BAI-20", "BossAI could not reinitialize after Destroy")
		local reinitializedStart = BossAI.Start()
		recordStart(reinitializedStart)
		check(reinitializedStart and BossAI.IsRunning() and BossAI.GetState() == "Active", "BAI-21", "reinitialized BossAI could not Start")
		BossAI.Stop()
		recordStop()
	end, debug.traceback)

	if not succeeded then
		total += 1
		table.insert(failures, `BAI-UNEXPECTED: {failure}`)
	end

	local cleanupSucceeded, cleanupFailure = pcall(function(): ()
		destroyFixture(fixture)
	end)
	if not cleanupSucceeded then
		total += 1
		table.insert(failures, `BAI-CLEANUP: {cleanupFailure}`)
	else
		activeConnectionCount = 0
		metrics.HeartbeatConnectionsAfterCleanup = if BossAI.IsRunning() then 1 else 0
		metrics.BossInstancesAfterCleanup = if BossService.GetBossInstance() == nil then 0 else 1
		check(
			metrics.HeartbeatConnectionsAfterCleanup == 0
				and metrics.BossInstancesAfterCleanup == 0
				and not BossAI.IsRunning(),
			"BAI-22",
			"Cleanup left Heartbeat or BossInstance state"
		)
	end

	return ValidationResult.Make(total, failures, metrics)
end

return table.freeze(BossAIValidator)
