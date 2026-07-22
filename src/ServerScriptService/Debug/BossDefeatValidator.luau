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
local DefeatRuntime = require(ServerScriptService.Systems.DefeatRuntime)
local ValidationResult = require(script.Parent.ValidationResult)

export type ValidationResult = ValidationResult.ValidationResult

local BossDefeatValidator = {}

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

local function resetBossLifecycle(): boolean
	BossAI.Destroy()
	BossDefeat.Destroy()
	BossHP.Destroy()
	BossService.Destroy()
	if not BossService.Initialize() or not BossService.Spawn("BOSS_01") then
		return false
	end

	local definition = BossConfig.Get("BOSS_01")
	return definition ~= nil and BossHP.Initialize(definition.MaxHP)
end

local function destroyFixture(fixture: Fixture?): ()
	BossAI.Destroy()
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

function BossDefeatValidator.Validate(): ValidationResult
	if not RunService:IsStudio() then
		return ValidationResult.Make(0, {}, {})
	end

	local total = 0
	local failures: { string } = {}
	local metrics: { [string]: number } = {
		DefeatProcessingCount = 0,
		DuplicateDefeatPreventedCount = 0,
		BossRemovalRequestCount = 0,
		DefeatEffectRequestCount = 0,
		ResultRequestCount = 0,
		BossAIIntegrationDefeatCount = 0,
		HeartbeatConnectionsCreatedByBossDefeat = 0,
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
		local idle = BossDefeat.GetSnapshot()
		check(
			not BossDefeat.CheckDefeat()
				and not BossDefeat.Update()
				and not BossDefeat.IsDefeated()
				and idle.BossInstance == nil
				and not idle.Initialized,
			"BD-01",
			"pre-Initialize API state was unsafe"
		)
		check(not BossDefeat.Initialize(), "BD-02", "Initialize succeeded without BossInstance")

		fixture = createFixture()
		BossService.Initialize()
		check(BossService.Spawn("BOSS_01"), "BD-03", "BossService fixture could not spawn BOSS_01")
		check(not BossDefeat.Initialize(), "BD-04", "BossHP-uninitialized boss was accepted")

		local definition = BossConfig.Get("BOSS_01")
		check(definition ~= nil, "BD-05", "BossConfig did not provide BOSS_01")
		local maxHP = if definition ~= nil then definition.MaxHP else 1000
		check(BossHP.Initialize(maxHP), "BD-06", "BossHP fixture could not initialize")
		check(BossDefeat.Initialize() and BossDefeat.Initialize(), "BD-07", "Initialize was not idempotent")

		local alive = BossDefeat.GetSnapshot()
		check(
			alive.BossInstance == BossService.GetBossInstance()
				and alive.State == "Alive"
				and not alive.Defeated
				and alive.Initialized
				and not alive.Destroyed
				and alive.DefeatCount == 0
				and not alive.BossRemovalRequested
				and not alive.DefeatEffectRequested
				and not alive.ResultRequested,
			"BD-08",
			"Initialize did not produce Alive state"
		)
		check(not BossDefeat.CheckDefeat() and not BossDefeat.IsDefeated(), "BD-09", "alive Boss was marked defeated")
		check(BossHP.ApplyDamage(maxHP / 2) and not BossDefeat.Update(), "BD-10", "partial damage triggered defeat")
		check(BossHP.ApplyDamage(maxHP), "BD-11", "lethal damage could not be applied")
		check(BossDefeat.CheckDefeat() and BossDefeat.IsDefeated(), "BD-12", "lethal HP state did not trigger defeat")

		local defeated = BossDefeat.GetSnapshot()
		metrics.DefeatProcessingCount = defeated.DefeatCount
		metrics.BossRemovalRequestCount = if defeated.BossRemovalRequested then 1 else 0
		metrics.DefeatEffectRequestCount = if defeated.DefeatEffectRequested then 1 else 0
		metrics.ResultRequestCount = if defeated.ResultRequested then 1 else 0
		check(
			defeated.State == "Defeated"
				and defeated.Defeated
				and defeated.DefeatCount == 1
				and defeated.BossRemovalRequested
				and defeated.DefeatEffectRequested
				and defeated.ResultRequested,
			"BD-13",
			"defeat requests were not exposed together"
		)

		BossDefeat.CheckDefeat()
		BossDefeat.Update()
		local repeated = BossDefeat.GetSnapshot()
		if repeated.DefeatCount == 1 then
			metrics.DuplicateDefeatPreventedCount += 1
		end
		check(repeated.DefeatCount == 1 and BossDefeat.IsDefeated(), "BD-14", "defeat processing ran more than once")

		local mutationSucceeded = pcall(function(): ()
			defeated.Defeated = false
		end)
		local secondSnapshot = BossDefeat.GetSnapshot()
		check(
			table.isfrozen(defeated)
				and not mutationSucceeded
				and defeated ~= secondSnapshot
				and secondSnapshot.Defeated,
			"BD-15",
			"Snapshot was mutable or shared with Runtime"
		)

		BossDefeat.Destroy()
		local destroyed = BossDefeat.GetSnapshot()
		check(
			destroyed.BossInstance == nil
				and destroyed.State == "Alive"
				and not destroyed.Defeated
				and not destroyed.Initialized
				and destroyed.Destroyed
				and destroyed.DefeatCount == 0,
			"BD-16",
			"Destroy left Runtime state"
		)
		check(
			not BossDefeat.CheckDefeat()
				and not BossDefeat.Update()
				and not BossDefeat.IsDefeated(),
			"BD-17",
			"post-Destroy API calls were unsafe"
		)
		BossDefeat.Destroy()
		check(BossDefeat.GetSnapshot().Destroyed, "BD-18", "second Destroy was not safe")

		local isolatedInstance = Instance.new("Model")
		local isolatedRuntime = DefeatRuntime.New()
		isolatedRuntime.BossInstance = isolatedInstance
		isolatedRuntime.Defeated = true
		isolatedRuntime.Initialized = true
		isolatedRuntime.Destroyed = true
		isolatedRuntime.DefeatCount = 3
		DefeatRuntime.Reset(isolatedRuntime)
		isolatedInstance:Destroy()
		check(
			isolatedRuntime.BossInstance == nil
				and not isolatedRuntime.Defeated
				and not isolatedRuntime.Initialized
				and not isolatedRuntime.Destroyed
				and isolatedRuntime.DefeatCount == 0,
			"BD-19",
			"DefeatRuntime.Reset left mutable state"
		)
		check(table.isfrozen(BossDefeat) and table.isfrozen(DefeatRuntime), "BD-20", "BossDefeat public module table was mutable")

		check(resetBossLifecycle(), "BD-21", "Boss lifecycle could not reset for missing-instance test")
		check(BossDefeat.Initialize(), "BD-22", "BossDefeat could not initialize for missing-instance test")
		local activeBoss = BossService.GetBossInstance()
		check(activeBoss ~= nil, "BD-23", "BossInstance disappeared before missing-instance test")
		if activeBoss ~= nil then
			activeBoss:Destroy()
		end
		check(not BossDefeat.CheckDefeat() and not BossDefeat.IsDefeated(), "BD-24", "missing BossInstance was treated as defeat")

		check(resetBossLifecycle(), "BD-25", "Boss lifecycle could not reset for BossAI integration")
		check(BossAI.Initialize() and BossAI.Start(), "BD-26", "BossAI integration could not Start")
		waitForHeartbeats(2)
		check(not BossDefeat.IsDefeated(), "BD-27", "BossAI marked a live Boss defeated")
		check(BossHP.ApplyDamage(maxHP), "BD-28", "BossAI integration lethal damage failed")
		waitForHeartbeats(2)
		local integrated = BossDefeat.GetSnapshot()
		if integrated.Defeated and integrated.DefeatCount == 1 then
			metrics.BossAIIntegrationDefeatCount += 1
		end
		check(
			BossAI.IsRunning() and integrated.Defeated and integrated.DefeatCount == 1,
			"BD-29",
			"BossAI.Update did not drive one BossDefeat transition"
		)
		BossAI.Stop()
	end, debug.traceback)

	if not succeeded then
		total += 1
		table.insert(failures, `BD-UNEXPECTED: {failure}`)
	end

	local cleanupSucceeded, cleanupFailure = pcall(function(): ()
		destroyFixture(fixture)
	end)
	if not cleanupSucceeded then
		total += 1
		table.insert(failures, `BD-CLEANUP: {cleanupFailure}`)
	else
		local cleanupSnapshot = BossDefeat.GetSnapshot()
		metrics.HeartbeatConnectionsAfterCleanup = if BossAI.IsRunning() then 1 else 0
		metrics.BossInstancesAfterCleanup = if BossService.GetBossInstance() == nil then 0 else 1
		metrics.RuntimeFieldsAfterCleanup = if cleanupSnapshot.BossInstance == nil
			and not cleanupSnapshot.Defeated
			and cleanupSnapshot.DefeatCount == 0
			then 0
			else 1
		check(
			metrics.HeartbeatConnectionsAfterCleanup == 0
				and metrics.BossInstancesAfterCleanup == 0
				and metrics.RuntimeFieldsAfterCleanup == 0,
			"BD-30",
			"Cleanup left BossInstance, DefeatRuntime, or Heartbeat state"
		)
	end

	return ValidationResult.Make(total, failures, metrics)
end

return table.freeze(BossDefeatValidator)
