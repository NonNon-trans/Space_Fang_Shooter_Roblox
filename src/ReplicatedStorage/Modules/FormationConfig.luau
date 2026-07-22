--!strict

local SharedTypes = require(script.Parent.SharedTypes)

type EnemyId = SharedTypes.EnemyId
type FormationId = SharedTypes.FormationId

export type PathId = string

export type AttackStartCondition =
	{ Kind: "IMMEDIATE" }
	| { Kind: "AFTER_DELAY", DelaySeconds: number }
	| { Kind: "PATH_PROGRESS", Progress: number }

export type FormationDefinition = {
	Id: FormationId,
	EnemyId: EnemyId,
	SpawnCFrame: CFrame,
	UnitCount: number,
	UnitSpacing: Vector3,
	PathId: PathId,
	AttackStart: AttackStartCondition,
}

type FormationDefinitionMap = { [FormationId]: FormationDefinition }

local TargetDroneLineAttackStart: AttackStartCondition = table.freeze({
	Kind = "IMMEDIATE",
})

-- TEMPORARY: Vertical SliceのFormationConfig接続確認用。
-- PC版の確定値を確認後、この定義内の値だけを調整する。
local TargetDroneLine: FormationDefinition = table.freeze({
	Id = "TARGET_DRONE_LINE",
	EnemyId = "TARGET_DRONE",
	SpawnCFrame = CFrame.new(0, 20, -40),
	UnitCount = 3,
	UnitSpacing = Vector3.new(8, 0, 0),
	PathId = "STRAIGHT",
	AttackStart = TargetDroneLineAttackStart,
})

local Formations: FormationDefinitionMap = table.freeze({
	TARGET_DRONE_LINE = TargetDroneLine,
})

local FormationIds: { FormationId } = {}
for formationId in Formations do
	table.insert(FormationIds, formationId)
end
table.sort(FormationIds)
table.freeze(FormationIds)

local FormationConfig = {}

function FormationConfig.Get(formationId: FormationId): FormationDefinition?
	return Formations[formationId]
end

function FormationConfig.Has(formationId: FormationId): boolean
	return Formations[formationId] ~= nil
end

function FormationConfig.GetAllIds(): { FormationId }
	return FormationIds
end

return table.freeze(FormationConfig)
