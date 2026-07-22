--!strict

export type PathId = string
export type Interpolation = "STRAIGHT"
export type CompletionMode = "COMPLETE"

export type PathDefinition = {
	Id: PathId,
	ControlPoints: { Vector3 },
	Interpolation: Interpolation,
	CompletionMode: CompletionMode,
}

type PathDefinitionMap = { [PathId]: PathDefinition }

-- ControlPoints are local to FormationDefinition.SpawnCFrame. The first point is
-- the shared Formation origin; Formation UnitSpacing is applied by PathService.
local StraightControlPoints: { Vector3 } = table.freeze({
	Vector3.new(0, 0, 0),
	Vector3.new(0, 0, -120),
})

local Straight: PathDefinition = table.freeze({
	Id = "STRAIGHT",
	ControlPoints = StraightControlPoints,
	Interpolation = "STRAIGHT",
	CompletionMode = "COMPLETE",
})

local Paths: PathDefinitionMap = table.freeze({
	STRAIGHT = Straight,
})

local PathIds: { PathId } = {}
for pathId in Paths do
	table.insert(PathIds, pathId)
end
table.sort(PathIds)
table.freeze(PathIds)

local PathConfig = {}

function PathConfig.Get(pathId: PathId): PathDefinition?
	return Paths[pathId]
end

function PathConfig.Has(pathId: PathId): boolean
	return Paths[pathId] ~= nil
end

function PathConfig.GetAllIds(): { PathId }
	return PathIds
end

return table.freeze(PathConfig)
