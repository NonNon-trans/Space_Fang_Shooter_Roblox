--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local BossConfig = require(ReplicatedStorage.Modules.BossConfig)
local BossAI = require(ServerScriptService.Systems.BossAI)
local BossAttack = require(ServerScriptService.Systems.BossAttack)
local BossHP = require(ServerScriptService.Systems.BossHP)
local BossService = require(ServerScriptService.Systems.BossService)
local HPRuntime = require(ServerScriptService.Systems.HPRuntime)
local ValidationResult = require(script.Parent.ValidationResult)

export type ValidationResult = ValidationResult.ValidationResult

local BossHPValidator = {}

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
	BossHP.Destroy()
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

function BossHPValidator.Validate(): ValidationResult
	if not RunService:IsStudio() then
		return ValidationResult.Make(0, {}, {})
	end

	local total = 0
	local failures: { string } = {}
	local metrics: { [string]: number } = {
		DamageRequestCount = 0,
		AcceptedDamageCount = 0,
		RejectedInvalidInputCount = 0,
		DeadTransitionCount = 0,
		HeartbeatConnectionsCreatedByBossHP = 0,
	}
	local function check(condition: boolean, id: string, message: string): ()
		total += 1
		if not condition then
			table.insert(failures, `{id}: {message}`)
		end
	end
	local function applyDamage(amount: any): boolean
		metrics.DamageRequestCount += 1
		local accepted = BossHP.ApplyDamage(amount)
		if accepted then
			metrics.AcceptedDamageCount += 1
		end
		return accepted
	end

	destroyFixture(nil)
	local fixture: Fixture? = nil
	local succeeded, failure = xpcall(function(): ()
		local uninitialized = BossHP.GetSnapshot()
		check(
			BossHP.GetCurrentHP() == 0
				and BossHP.GetMaxHP() == 0
				and not BossHP.IsAlive()
				and not uninitialized.Initialized
				and uninitialized.BossInstance == nil,
			"BHP-01",
			"pre-Initialize API state was unsafe"
		)
		check(not applyDamage(1), "BHP-02", "ApplyDamage succeeded before Initialize")
		check(not BossHP.Initialize(100), "BHP-03", "Initialize succeeded without BossInstance")

		fixture = createFixture()
		check(BossService.Initialize() and BossService.Spawn("BOSS_01"), "BHP-04", "BossService fixture could not spawn BOSS_01")
		local definition = BossConfig.Get("BOSS_01")
		check(definition ~= nil, "BHP-05", "BossConfig did not provide BOSS_01 MaxHP")
		local maxHP = if definition ~= nil then definition.MaxHP else 1000
		check(BossHP.Initialize(maxHP), "BHP-06", "normal Initialize failed")

		local initialSnapshot = BossHP.GetSnapshot()
		check(
			initialSnapshot.BossInstance == BossService.GetBossInstance()
				and initialSnapshot.MaxHP == maxHP
				and initialSnapshot.CurrentHP == maxHP
				and initialSnapshot.IsAlive
				and initialSnapshot.State == "Alive"
				and initialSnapshot.Initialized
				and not initialSnapshot.Destroyed,
			"BHP-07",
			"Initialize did not produce the expected Snapshot"
		)
		check(not BossHP.Initialize(0) and BossHP.GetMaxHP() == maxHP, "BHP-08A", "initialized BossHP accepted invalid maxHP")
		check(BossHP.Initialize(maxHP / 2) and BossHP.GetMaxHP() == maxHP, "BHP-08", "Initialize was not idempotent or changed MaxHP")

		check(applyDamage(100) and BossHP.GetCurrentHP() == maxHP - 100, "BHP-09", "normal damage was not applied")
		check(applyDamage(200) and BossHP.GetCurrentHP() == maxHP - 300, "BHP-10", "consecutive damage was not applied")
		check(BossHP.IsAlive() and BossHP.GetSnapshot().State == "Alive", "BHP-11", "positive CurrentHP was not Alive")
		check(applyDamage(maxHP * 2) and BossHP.GetCurrentHP() == 0, "BHP-12", "overkill damage did not clamp CurrentHP to zero")
		if not BossHP.IsAlive() then
			metrics.DeadTransitionCount += 1
		end
		check(not BossHP.IsAlive() and BossHP.GetSnapshot().State == "Dead", "BHP-13", "zero CurrentHP was not Dead")
		check(applyDamage(1) and BossHP.GetCurrentHP() == 0 and not BossHP.IsAlive(), "BHP-14", "damage after Dead corrupted state")

		local beforeInvalid = BossHP.GetCurrentHP()
		for _, invalidAmount: any in { -1, 0 / 0, math.huge, -math.huge, "1", nil } do
			local safe, accepted = pcall(applyDamage, invalidAmount)
			if safe and not accepted then
				metrics.RejectedInvalidInputCount += 1
			end
			check(safe and not accepted and BossHP.GetCurrentHP() == beforeInvalid, "BHP-INVALID", "invalid damage was unsafe or changed CurrentHP")
		end

		BossHP.Destroy()
		local destroyed = BossHP.GetSnapshot()
		check(
			destroyed.BossInstance == nil
				and destroyed.MaxHP == 0
				and destroyed.CurrentHP == 0
				and not destroyed.IsAlive
				and not destroyed.Initialized
				and destroyed.Destroyed,
			"BHP-15",
			"Destroy left Runtime state"
		)
		check(
			not applyDamage(1)
				and BossHP.GetCurrentHP() == 0
				and BossHP.GetMaxHP() == 0
				and not BossHP.IsAlive(),
			"BHP-16",
			"post-Destroy API calls were unsafe"
		)
		BossHP.Destroy()
		check(BossHP.GetSnapshot().Destroyed, "BHP-17", "second Destroy was not safe")

		check(not BossHP.Initialize(0), "BHP-18", "zero maxHP was accepted")
		for _, invalidMaxHP: any in { -1, 0 / 0, math.huge, -math.huge, "1000", nil } do
			local safe, initialized = pcall(BossHP.Initialize, invalidMaxHP)
			if safe and not initialized then
				metrics.RejectedInvalidInputCount += 1
			end
			check(safe and not initialized, "BHP-MAX-INVALID", "invalid maxHP was unsafe or accepted")
		end

		check(BossHP.Initialize(maxHP), "BHP-19", "BossHP could not reinitialize after Destroy")
		local protectedSnapshot = BossHP.GetSnapshot()
		local mutationSucceeded = pcall(function(): ()
			protectedSnapshot.CurrentHP = 0
		end)
		local secondSnapshot = BossHP.GetSnapshot()
		check(
			table.isfrozen(protectedSnapshot)
				and not mutationSucceeded
				and protectedSnapshot ~= secondSnapshot
				and BossHP.GetCurrentHP() == maxHP,
			"BHP-20",
			"Snapshot was mutable or shared with Runtime"
		)

		local isolatedInstance = Instance.new("Model")
		local isolatedRuntime = HPRuntime.New()
		isolatedRuntime.BossInstance = isolatedInstance
		isolatedRuntime.MaxHP = 10
		isolatedRuntime.CurrentHP = 5
		isolatedRuntime.Alive = true
		isolatedRuntime.Initialized = true
		isolatedRuntime.Destroyed = true
		HPRuntime.Reset(isolatedRuntime)
		isolatedInstance:Destroy()
		check(
			isolatedRuntime.BossInstance == nil
				and isolatedRuntime.MaxHP == 0
				and isolatedRuntime.CurrentHP == 0
				and not isolatedRuntime.Alive
				and not isolatedRuntime.Initialized
				and not isolatedRuntime.Destroyed,
			"BHP-21",
			"HPRuntime.Reset left mutable state"
		)
		check(table.isfrozen(BossHP) and table.isfrozen(HPRuntime), "BHP-22", "BossHP public module table was mutable")

		local activeBoss = BossService.GetBossInstance()
		check(activeBoss ~= nil, "BHP-23", "BossInstance disappeared before missing-instance test")
		if activeBoss ~= nil then
			activeBoss:Destroy()
		end
		check(
			not applyDamage(1)
				and BossHP.GetCurrentHP() == 0
				and BossHP.GetMaxHP() == 0
				and not BossHP.IsAlive(),
			"BHP-24",
			"missing BossInstance was not rejected safely"
		)
	end, debug.traceback)

	if not succeeded then
		total += 1
		table.insert(failures, `BHP-UNEXPECTED: {failure}`)
	end

	local cleanupSucceeded, cleanupFailure = pcall(function(): ()
		destroyFixture(fixture)
	end)
	if not cleanupSucceeded then
		total += 1
		table.insert(failures, `BHP-CLEANUP: {cleanupFailure}`)
	else
		local cleanupSnapshot = BossHP.GetSnapshot()
		metrics.HeartbeatConnectionsAfterCleanup = if BossAI.IsRunning() then 1 else 0
		metrics.BossInstancesAfterCleanup = if BossService.GetBossInstance() == nil then 0 else 1
		metrics.RuntimeFieldsAfterCleanup = if cleanupSnapshot.BossInstance == nil
			and cleanupSnapshot.MaxHP == 0
			and cleanupSnapshot.CurrentHP == 0
			and not cleanupSnapshot.IsAlive
			then 0
			else 1
		check(
			metrics.HeartbeatConnectionsAfterCleanup == 0
				and metrics.BossInstancesAfterCleanup == 0
				and metrics.RuntimeFieldsAfterCleanup == 0,
			"BHP-25",
			"Cleanup left BossInstance, Runtime, or Heartbeat state"
		)
	end

	return ValidationResult.Make(total, failures, metrics)
end

return table.freeze(BossHPValidator)
