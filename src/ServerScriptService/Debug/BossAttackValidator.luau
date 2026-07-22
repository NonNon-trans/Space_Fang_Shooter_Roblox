--!strict

local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local AttackRuntime = require(ServerScriptService.Systems.AttackRuntime)
local BossAI = require(ServerScriptService.Systems.BossAI)
local BossAttack = require(ServerScriptService.Systems.BossAttack)
local BossService = require(ServerScriptService.Systems.BossService)
local ValidationResult = require(script.Parent.ValidationResult)

export type ValidationResult = ValidationResult.ValidationResult

local BossAttackValidator = {}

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
	BossAttack.Destroy()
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

function BossAttackValidator.Validate(): ValidationResult
	if not RunService:IsStudio() then
		return ValidationResult.Make(0, {}, {})
	end

	local total = 0
	local failures: { string } = {}
	local metrics: { [string]: number } = {
		ProjectileRequestCount = 0,
		CooldownCompletedCount = 0,
		BossAIIntegrationAttackCount = 0,
		HeartbeatConnectionsCreatedByBossAttack = 0,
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
		check(BossAttack.GetState() == "Idle" and not BossAttack.CanAttack(), "BAT-01", "pre-Initialize state was not safe")
		BossAttack.Update(1)
		check(not BossAttack.PerformAttack() and BossAttack.GetState() == "Idle", "BAT-02", "attack succeeded before Initialize")

		check(BossAttack.Initialize() and BossAttack.Initialize(), "BAT-03", "Initialize was not idempotent")
		check(BossAttack.GetState() == "Idle" and not BossAttack.CanAttack(), "BAT-04", "missing BossInstance was not rejected")

		fixture = createFixture()
		check(BossService.Initialize() and BossService.Spawn("BOSS_01"), "BAT-05", "BossService fixture could not spawn BOSS_01")
		check(BossAttack.Initialize() and BossAttack.CanAttack(), "BAT-06", "initialized BossAttack could not attack")

		local firstAttack = BossAttack.PerformAttack()
		if firstAttack then
			metrics.ProjectileRequestCount += 1
		end
		check(firstAttack and BossAttack.GetState() == "Cooldown", "BAT-07", "PerformAttack did not enter Cooldown")
		check(not BossAttack.CanAttack() and not BossAttack.PerformAttack(), "BAT-08", "Cooldown allowed another attack")

		BossAttack.Update(-1)
		BossAttack.Update(0 / 0)
		BossAttack.Update(math.huge)
		check(BossAttack.GetState() == "Cooldown", "BAT-09", "invalid deltaTime changed attack state")

		BossAttack.Update(0.4)
		check(BossAttack.GetState() == "Cooldown" and not BossAttack.CanAttack(), "BAT-10", "partial cooldown ended too early")
		BossAttack.Update(0.6)
		if BossAttack.GetState() == "Idle" then
			metrics.CooldownCompletedCount += 1
		end
		check(BossAttack.GetState() == "Idle" and BossAttack.CanAttack(), "BAT-11", "cooldown did not return to Idle")

		BossAttack.Update(0)
		if BossAttack.GetState() == "Cooldown" then
			metrics.ProjectileRequestCount += 1
		end
		check(BossAttack.GetState() == "Cooldown", "BAT-12", "Update did not run attack decision")

		local activeBoss = BossService.GetBossInstance()
		check(activeBoss ~= nil, "BAT-13", "BossInstance disappeared before missing-instance test")
		if activeBoss ~= nil then
			activeBoss:Destroy()
		end
		BossAttack.Update(1)
		check(BossAttack.GetState() == "Idle" and not BossAttack.CanAttack(), "BAT-14", "missing BossInstance did not stop attacks")

		BossAttack.Destroy()
		BossAttack.Update(1)
		check(
			BossAttack.GetState() == "Idle" and not BossAttack.CanAttack() and not BossAttack.PerformAttack(),
			"BAT-15",
			"Destroy did not reject Update or PerformAttack"
		)

		local isolatedInstance = Instance.new("Model")
		local isolatedRuntime = AttackRuntime.New()
		isolatedRuntime.BossInstance = isolatedInstance
		isolatedRuntime.AttackState = "Cooldown"
		isolatedRuntime.CooldownRemaining = 5
		isolatedRuntime.Initialized = true
		isolatedRuntime.Destroyed = true
		isolatedRuntime.AttackCount = 3
		AttackRuntime.Reset(isolatedRuntime)
		isolatedInstance:Destroy()
		check(
			isolatedRuntime.BossInstance == nil
				and isolatedRuntime.AttackState == "Idle"
				and isolatedRuntime.CooldownRemaining == 0
				and not isolatedRuntime.Initialized
				and not isolatedRuntime.Destroyed
				and isolatedRuntime.AttackCount == 0,
			"BAT-16",
			"AttackRuntime.Reset left mutable state"
		)
		check(table.isfrozen(BossAttack) and table.isfrozen(AttackRuntime), "BAT-17", "BossAttack public module table was mutable")

		BossService.Destroy()
		check(BossService.Initialize() and BossService.Spawn("BOSS_01"), "BAT-18", "BossService could not respawn for integration test")
		check(BossAI.Initialize() and BossAI.Start(), "BAT-19", "BossAI integration could not Start")
		waitForHeartbeats(2)
		if BossAttack.GetState() == "Cooldown" then
			metrics.BossAIIntegrationAttackCount += 1
		end
		check(BossAI.IsRunning() and BossAttack.GetState() == "Cooldown", "BAT-20", "BossAI.Update did not drive BossAttack.Update")
		BossAI.Stop()
		check(not BossAI.IsRunning(), "BAT-21", "BossAI integration Heartbeat did not stop")
	end, debug.traceback)

	if not succeeded then
		total += 1
		table.insert(failures, `BAT-UNEXPECTED: {failure}`)
	end

	local cleanupSucceeded, cleanupFailure = pcall(function(): ()
		destroyFixture(fixture)
	end)
	if not cleanupSucceeded then
		total += 1
		table.insert(failures, `BAT-CLEANUP: {cleanupFailure}`)
	else
		metrics.HeartbeatConnectionsAfterCleanup = if BossAI.IsRunning() then 1 else 0
		metrics.BossInstancesAfterCleanup = if BossService.GetBossInstance() == nil then 0 else 1
		check(
			metrics.HeartbeatConnectionsAfterCleanup == 0
				and metrics.BossInstancesAfterCleanup == 0
				and BossAttack.GetState() == "Idle",
			"BAT-22",
			"Cleanup left Heartbeat, BossInstance, or AttackRuntime state"
		)
	end

	return ValidationResult.Make(total, failures, metrics)
end

return table.freeze(BossAttackValidator)
