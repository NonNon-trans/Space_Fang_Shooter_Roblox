--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Modules = ReplicatedStorage.Modules

local BossConfig = require(Modules.BossConfig)
local StageConfig = require(Modules.StageConfig)
local ValidationResult = require(script.Parent.ValidationResult)

type BossDefinition = BossConfig.BossDefinition
export type ValidationResult = ValidationResult.ValidationResult

local BossConfigValidator = {}

local function isFinite(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge
end

local function validateDefinition(definition: BossDefinition): boolean
	local stage = StageConfig.Get(definition.StageId)
	return definition.BossId ~= ""
		and definition.StageId ~= ""
		and definition.DisplayName ~= ""
		and definition.PrefabName ~= ""
		and isFinite(definition.MaxHP)
		and definition.MaxHP > 0
		and isFinite(definition.MoveSpeed)
		and definition.MoveSpeed >= 0
		and definition.AttackPatternId ~= ""
		and isFinite(definition.RewardScore)
		and definition.RewardScore >= 0
		and definition.SpawnPointId ~= ""
		and stage ~= nil
		and stage.BossId == definition.BossId
end

function BossConfigValidator.Validate(): ValidationResult
	if not RunService:IsStudio() then
		return ValidationResult.Make(0, {}, {})
	end

	local total = 0
	local failures: { string } = {}
	local function check(condition: boolean, id: string, message: string): ()
		total += 1
		if not condition then
			table.insert(failures, `{id}: {message}`)
		end
	end

	BossConfig.Destroy()
	check(BossConfig.Get("BOSS_01") == nil, "BC-01", "Get succeeded before Initialize")
	check(not BossConfig.Has("BOSS_01"), "BC-02", "Has succeeded before Initialize")
	local beforeInitialize = BossConfig.GetAll()
	check(table.isfrozen(beforeInitialize) and next(beforeInitialize) == nil, "BC-03", "GetAll exposed data before Initialize")

	check(BossConfig.Initialize() and BossConfig.Initialize(), "BC-04", "Initialize was not idempotent")
	local boss = BossConfig.Get("BOSS_01")
	check(boss ~= nil, "BC-05", "BOSS_01 did not resolve")
	check(boss ~= nil and boss.BossId == "BOSS_01" and boss.StageId == "STAGE_01", "BC-06", "Boss/Stage identifiers are inconsistent")
	check(boss ~= nil and validateDefinition(boss), "BC-07", "BOSS_01 contains an invalid setting")
	check(BossConfig.Has("BOSS_01"), "BC-08", "Has rejected BOSS_01")
	check(BossConfig.Get("__MISSING_BOSS__") == nil and not BossConfig.Has("__MISSING_BOSS__"), "BC-09", "unknown BossId resolved")

	local invalidBossId: any = nil
	local invalidInputSafe, invalidInputResult = pcall(function(): BossDefinition?
		return BossConfig.Get(invalidBossId)
	end)
	check(invalidInputSafe and invalidInputResult == nil, "BC-10", "invalid BossId was unsafe or resolved")

	local all = BossConfig.GetAll()
	local productionCount = 0
	for bossId, definition in all do
		productionCount += 1
		check(definition.BossId == bossId, `BC-ID-{bossId}`, "BossDefinition key and BossId differ")
	end
	check(table.isfrozen(all) and productionCount == 1 and all.BOSS_01 == boss, "BC-11", "GetAll returned an invalid collection")
	check(boss ~= nil and table.isfrozen(boss), "BC-12", "BossDefinition is mutable")

	local mapMutationSucceeded = pcall(function(): ()
		local mutableView: any = all
		mutableView.BOSS_02 = boss
	end)
	local definitionMutationSucceeded = pcall(function(): ()
		local mutableBoss: any = boss
		mutableBoss.MaxHP = 0
	end)
	check(not mapMutationSucceeded and not definitionMutationSucceeded, "BC-13", "BossConfig data was writable")

	check(
		boss ~= nil
			and (boss :: any).CurrentHP == nil
			and (boss :: any).State == nil
			and (boss :: any).Instance == nil
			and (BossConfig :: any).Runtime == nil,
		"BC-14",
		"BossConfig retained Runtime state"
	)
	check(table.isfrozen(BossConfig), "BC-15", "BossConfig public API table is mutable")

	BossConfig.Destroy()
	check(
		BossConfig.Get("BOSS_01") == nil and not BossConfig.Has("BOSS_01") and next(BossConfig.GetAll()) == nil,
		"BC-16",
		"Destroy left Boss definitions accessible"
	)
	check(BossConfig.Initialize() and BossConfig.Get("BOSS_01") == boss, "BC-17", "BossConfig could not be reinitialized")
	BossConfig.Destroy()

	return ValidationResult.Make(total, failures, {
		ProductionBossCount = productionCount,
		StageReferenceCount = if boss ~= nil and StageConfig.Has(boss.StageId) then 1 else 0,
		RuntimeFieldCount = 0,
	})
end

return table.freeze(BossConfigValidator)
