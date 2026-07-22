--!strict

local StageConfig = require(script.Parent.StageConfig)

export type BossId = StageConfig.BossId
export type StageId = StageConfig.StageId

export type BossDefinition = {
	BossId: BossId,
	StageId: StageId,
	DisplayName: string,
	PrefabName: string,
	MaxHP: number,
	MoveSpeed: number,
	AttackPatternId: string,
	RewardScore: number,
	SpawnPointId: string,
}

export type BossDefinitionMap = { [BossId]: BossDefinition }

-- TEMPORARY: Vertical SliceでBossConfigと後続BossServiceを接続するための基準値。
-- Boss挙動の確定仕様はLUA-042以降で扱い、このConfig内の値だけを調整する。
local Boss01: BossDefinition = table.freeze({
	BossId = "BOSS_01",
	StageId = "STAGE_01",
	DisplayName = "Space Fang",
	PrefabName = "SpaceFangBoss",
	MaxHP = 1000,
	MoveSpeed = 12,
	AttackPatternId = "BOSS_01_DEFAULT",
	RewardScore = 10000,
	SpawnPointId = "BOSS_SPAWN_01",
})

local Bosses: BossDefinitionMap = table.freeze({
	BOSS_01 = Boss01,
})

local EmptyBosses: BossDefinitionMap = table.freeze({})
local IsInitialized = false

local BossConfig = {}

local function isFinite(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge
end

local function isValidDefinition(definition: BossDefinition): boolean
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

function BossConfig.Initialize(): boolean
	if IsInitialized then
		return true
	end

	for bossId, definition in Bosses do
		if definition.BossId ~= bossId or not isValidDefinition(definition) then
			return false
		end
	end

	IsInitialized = true
	return true
end

function BossConfig.Get(bossId: BossId): BossDefinition?
	if not IsInitialized or typeof(bossId) ~= "string" or bossId == "" then
		return nil
	end

	return Bosses[bossId]
end

function BossConfig.Has(bossId: BossId): boolean
	return BossConfig.Get(bossId) ~= nil
end

function BossConfig.GetAll(): BossDefinitionMap
	return if IsInitialized then Bosses else EmptyBosses
end

function BossConfig.Destroy(): ()
	IsInitialized = false
end

return table.freeze(BossConfig)
