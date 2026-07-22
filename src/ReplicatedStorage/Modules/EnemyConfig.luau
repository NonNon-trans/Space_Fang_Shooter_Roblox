--!strict

local SharedTypes = require(script.Parent.SharedTypes)

type EnemyId = SharedTypes.EnemyId

export type EnemyDefinition = {
	Id: EnemyId,
	DisplayName: string,
	ModelName: string,
	MaxHealth: number,
	MoveSpeed: number,
	FireInterval: number,
	ProjectileSpeed: number,
	Score: number,
	Experience: number,
	HitboxSize: Vector3,
}

export type EnemyDefinitionMap = { [EnemyId]: EnemyDefinition }

-- TEMPORARY: LUA-026の標的敵およびVULCAN 3発分の動作確認用暫定値。
-- PC版の確定仕様を確認後、このConfig内の値だけを調整する。
local TargetDrone: EnemyDefinition = table.freeze({
	Id = "TARGET_DRONE",
	DisplayName = "Target Drone",
	ModelName = "TargetDrone",
	MaxHealth = 30,
	MoveSpeed = 20,
	FireInterval = 0,
	ProjectileSpeed = 0,
	Score = 100,
	Experience = 10,
	HitboxSize = Vector3.new(6, 6, 2),
})

local Enemies: EnemyDefinitionMap = table.freeze({
	TARGET_DRONE = TargetDrone,
})

local EnemyConfig = {
	Enemies = Enemies,
}

function EnemyConfig.Get(enemyId: EnemyId): EnemyDefinition?
	return Enemies[enemyId]
end

return table.freeze(EnemyConfig)
