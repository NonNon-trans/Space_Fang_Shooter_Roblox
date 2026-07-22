--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local BossConfig = require(ReplicatedStorage.Modules.BossConfig)
local BossRuntime = require(ServerScriptService.Systems.BossRuntime)
local BossService = require(ServerScriptService.Systems.BossService)
local ValidationResult = require(script.Parent.ValidationResult)

export type ValidationResult = ValidationResult.ValidationResult

local BossServiceValidator = {}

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

function BossServiceValidator.Validate(): ValidationResult
	if not RunService:IsStudio() then
		return ValidationResult.Make(0, {}, {})
	end

	local total = 0
	local failures: { string } = {}
	local metrics: { [string]: number } = {
		SpawnRequestCount = 0,
		SuccessfulSpawnCount = 0,
		DuplicateSpawnCount = 0,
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
		local idle = BossService.GetSnapshot()
		check(
			idle.BossId == nil
				and idle.StageId == nil
				and not idle.Alive
				and not idle.Spawned
				and not BossService.IsAlive()
				and BossService.GetBossInstance() == nil,
			"BS-01",
			"pre-Initialize state was not idle"
		)
		check(not BossService.Spawn("BOSS_01"), "BS-02", "Spawn succeeded before Initialize")

		check(BossService.Initialize() and BossService.Initialize(), "BS-03", "Initialize was not idempotent")
		local initialized = BossService.GetSnapshot()
		check(
			initialized.BossId == nil
				and initialized.StageId == nil
				and not initialized.Alive
				and not initialized.Spawned,
			"BS-04",
			"Initialize did not produce a clean Runtime"
		)
		check(BossConfig.Get("BOSS_01") ~= nil, "BS-05", "Initialize did not initialize BossConfig")
		check(not BossService.Spawn("__MISSING_BOSS__"), "BS-06", "unknown BossId was spawned")

		local invalidBossId: any = nil
		local invalidInputSafe, invalidInputResult = pcall(function(): boolean
			return BossService.Spawn(invalidBossId)
		end)
		check(invalidInputSafe and not invalidInputResult, "BS-07", "invalid BossId was unsafe or spawned")

		fixture = createFixture()
		metrics.SpawnRequestCount += 1
		local spawned = BossService.Spawn("BOSS_01")
		if spawned then
			metrics.SuccessfulSpawnCount += 1
		end
		local bossInstance = BossService.GetBossInstance()
		check(spawned and bossInstance ~= nil, "BS-08", "BOSS_01 did not spawn")
		check(
			bossInstance ~= nil
				and bossInstance.Parent == Workspace:FindFirstChild("StageRoot")
				and bossInstance:GetAttribute("BossId") == "BOSS_01"
				and bossInstance:GetAttribute("StageId") == "STAGE_01",
			"BS-09",
			"BossInstance was not configured or parented correctly"
		)

		local active = BossService.GetSnapshot()
		check(
			active.BossId == "BOSS_01"
				and active.StageId == "STAGE_01"
				and active.Alive
				and active.Spawned
				and BossService.IsAlive(),
			"BS-10",
			"Spawn did not populate BossRuntime"
		)

		metrics.SpawnRequestCount += 1
		local duplicateRejected = not BossService.Spawn("BOSS_01")
		if duplicateRejected then
			metrics.DuplicateSpawnCount += 1
		end
		check(duplicateRejected and BossService.GetBossInstance() == bossInstance, "BS-11", "duplicate Spawn created or replaced a Boss")

		local mutationSucceeded = pcall(function(): ()
			active.Alive = false
		end)
		local secondSnapshot = BossService.GetSnapshot()
		check(
			table.isfrozen(active)
				and not mutationSucceeded
				and active ~= secondSnapshot
				and secondSnapshot.Alive,
			"BS-12",
			"BossSnapshot was mutable or shared with Runtime"
		)
		check((active :: any).Instance == nil, "BS-13", "BossSnapshot exposed BossInstance")

		local isolatedRuntime = BossRuntime.New()
		local isolatedSnapshot = BossRuntime.GetSnapshot(isolatedRuntime)
		isolatedRuntime.Alive = true
		check(not isolatedSnapshot.Alive and isolatedRuntime.Alive, "BS-14", "BossRuntime and BossSnapshot were not separated")
		check(table.isfrozen(BossService) and table.isfrozen(BossRuntime), "BS-15", "Boss public module table was mutable")

		BossService.Destroy()
		local destroyed = BossService.GetSnapshot()
		check(
			destroyed.BossId == nil
				and destroyed.StageId == nil
				and not destroyed.Alive
				and not destroyed.Spawned
				and not BossService.IsAlive()
				and BossService.GetBossInstance() == nil
				and bossInstance ~= nil
				and bossInstance.Parent == nil,
			"BS-16",
			"Destroy left Boss Runtime or Instance state"
		)
		check(not BossService.Spawn("BOSS_01"), "BS-17", "Spawn succeeded after Destroy without Initialize")

		check(BossService.Initialize(), "BS-18", "BossService could not be reinitialized")
		metrics.SpawnRequestCount += 1
		local respawned = BossService.Spawn("BOSS_01")
		if respawned then
			metrics.SuccessfulSpawnCount += 1
		end
		check(respawned and BossService.GetBossInstance() ~= bossInstance, "BS-19", "reinitialized BossService did not create a fresh Boss")
	end, debug.traceback)

	if not succeeded then
		total += 1
		table.insert(failures, `BS-UNEXPECTED: {failure}`)
	end

	local cleanupSucceeded, cleanupFailure = pcall(function(): ()
		destroyFixture(fixture)
	end)
	if not cleanupSucceeded then
		total += 1
		table.insert(failures, `BS-CLEANUP: {cleanupFailure}`)
	else
		metrics.InstancesAfterCleanup = if BossService.GetBossInstance() == nil then 0 else 1
		metrics.RuntimeFieldsAfterCleanup = if BossService.GetSnapshot().BossId == nil then 0 else 1
		check(
			metrics.InstancesAfterCleanup == 0 and metrics.RuntimeFieldsAfterCleanup == 0,
			"BS-20",
			"Cleanup left Boss Instance or Runtime state"
		)
	end

	return ValidationResult.Make(total, failures, metrics)
end

return table.freeze(BossServiceValidator)
