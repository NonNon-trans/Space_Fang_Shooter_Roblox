--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Modules = ReplicatedStorage.Modules

local EnemyConfig = require(Modules.EnemyConfig)
local FormationConfig = require(Modules.FormationConfig)
local Logger = require(Modules.Logger)
local PathConfig = require(Modules.PathConfig)
local SharedTypes = require(Modules.SharedTypes)

type EnemyId = SharedTypes.EnemyId
type FormationId = SharedTypes.FormationId
type PathDefinition = PathConfig.PathDefinition
type PathId = PathConfig.PathId

export type ActiveEnemy = {
	Model: Model,
	EnemyId: EnemyId,
	FormationId: FormationId,
	FormationIndex: number,
	PathId: PathId,
}

export type RegisterResult = {
	Success: boolean,
	Reason: string?,
}

export type FollowerSnapshot = {
	Model: Model,
	PathId: PathId,
	Distance: number,
	Progress: number,
	FormationIndex: number,
	LocalOffset: Vector3,
}

type StraightGeometry = {
	Start: Vector3,
	Direction: Vector3,
	Length: number,
}

type FollowerState = {
	Model: Model,
	PathId: PathId,
	Path: PathDefinition,
	PathOrigin: CFrame,
	Distance: number,
	Progress: number,
	FormationIndex: number,
	LocalOffset: Vector3,
	Speed: number,
	Geometry: StraightGeometry,
	DestroyingConnection: RBXScriptConnection?,
}

local MAX_STEP_SECONDS = 0.1
local MIN_PATH_LENGTH = 0.0001

local Log = Logger.new("PathService")

local PathService = {}

local FollowersByModel: { [Model]: FollowerState } = {}
local HeartbeatConnection: RBXScriptConnection? = nil
local IsInitialized = false

local function makeResult(success: boolean, reason: string?): RegisterResult
	return table.freeze({
		Success = success,
		Reason = reason,
	})
end

local function makeSnapshot(follower: FollowerState): FollowerSnapshot
	return table.freeze({
		Model = follower.Model,
		PathId = follower.PathId,
		Distance = follower.Distance,
		Progress = follower.Progress,
		FormationIndex = follower.FormationIndex,
		LocalOffset = follower.LocalOffset,
	})
end

local function releaseFollower(model: Model): boolean
	local follower = FollowersByModel[model]
	if follower == nil then
		return false
	end

	FollowersByModel[model] = nil
	local connection = follower.DestroyingConnection
	if connection ~= nil then
		connection:Disconnect()
		follower.DestroyingConnection = nil
	end

	return true
end

local function resolveStraightGeometry(path: PathDefinition): StraightGeometry?
	local controlPoints = path.ControlPoints
	if #controlPoints < 2 then
		return nil
	end

	local startPoint = controlPoints[1]
	local endPoint = controlPoints[#controlPoints]
	if typeof(startPoint) ~= "Vector3" or typeof(endPoint) ~= "Vector3" then
		return nil
	end

	local delta = endPoint - startPoint
	local length = delta.Magnitude
	if length < MIN_PATH_LENGTH or length ~= length or length == math.huge then
		return nil
	end

	return {
		Start = startPoint,
		Direction = delta.Unit,
		Length = length,
	}
end

local function evaluateStraight(follower: FollowerState): CFrame
	local geometry = follower.Geometry
	local localPosition = geometry.Start + geometry.Direction * follower.Distance
	local localPathCFrame = CFrame.lookAt(localPosition, localPosition + geometry.Direction)
	return follower.PathOrigin * localPathCFrame
end

local function updateFollower(model: Model, follower: FollowerState, dt: number): ()
	if model.Parent == nil or model.PrimaryPart == nil then
		releaseFollower(model)
		return
	end

	local geometry = follower.Geometry
	local distance = math.min(follower.Distance + follower.Speed * dt, geometry.Length)
	follower.Distance = distance
	follower.Progress = distance / geometry.Length

	local pathCFrame = evaluateStraight(follower)
	local finalCFrame = pathCFrame * CFrame.new(follower.LocalOffset)
	local succeeded, failure = pcall(function(): ()
		model:PivotTo(finalCFrame)
	end)
	if not succeeded then
		Log:Warn("Follower update failed; releasing Model.", model:GetFullName(), failure)
		releaseFollower(model)
		return
	end

	if follower.Path.CompletionMode == "COMPLETE" and distance >= geometry.Length then
		releaseFollower(model)
	end
end

local function onHeartbeat(dt: number): ()
	if dt ~= dt or dt <= 0 then
		return
	end

	local clampedDt = math.min(dt, MAX_STEP_SECONDS)
	for model, follower in FollowersByModel do
		updateFollower(model, follower, clampedDt)
	end
end

function PathService.Initialize(): ()
	if IsInitialized then
		return
	end

	IsInitialized = true
	HeartbeatConnection = RunService.Heartbeat:Connect(onHeartbeat)
	Log:Info("Initialized.")
end

function PathService.RegisterEnemy(activeEnemy: ActiveEnemy): RegisterResult
	if not IsInitialized then
		return makeResult(false, "NOT_INITIALIZED")
	end

	local model = activeEnemy.Model
	if FollowersByModel[model] ~= nil then
		return makeResult(false, "ALREADY_REGISTERED")
	end
	if model.Parent == nil then
		return makeResult(false, "MODEL_NOT_PARENTED")
	end
	if model.PrimaryPart == nil then
		return makeResult(false, "PRIMARY_PART_NOT_FOUND")
	end

	local formation = FormationConfig.Get(activeEnemy.FormationId)
	if formation == nil then
		return makeResult(false, "FORMATION_NOT_FOUND")
	end
	if activeEnemy.FormationIndex % 1 ~= 0
		or activeEnemy.FormationIndex < 1
		or activeEnemy.FormationIndex > formation.UnitCount
	then
		return makeResult(false, "INVALID_FORMATION_INDEX")
	end
	if formation.PathId ~= activeEnemy.PathId then
		return makeResult(false, "PATH_ID_MISMATCH")
	end

	local path = PathConfig.Get(activeEnemy.PathId)
	if path == nil then
		return makeResult(false, "PATH_NOT_FOUND")
	end
	if path.Interpolation ~= "STRAIGHT" then
		return makeResult(false, "UNSUPPORTED_INTERPOLATION")
	end

	local geometry = resolveStraightGeometry(path)
	if geometry == nil then
		return makeResult(false, "INVALID_PATH_DEFINITION")
	end

	local enemyDefinition = EnemyConfig.Get(activeEnemy.EnemyId)
	if enemyDefinition == nil then
		return makeResult(false, "ENEMY_DEFINITION_NOT_FOUND")
	end
	if enemyDefinition.MoveSpeed <= 0 then
		return makeResult(false, "INVALID_MOVE_SPEED")
	end

	local follower: FollowerState = {
		Model = model,
		PathId = activeEnemy.PathId,
		Path = path,
		PathOrigin = formation.SpawnCFrame,
		Distance = 0,
		Progress = 0,
		FormationIndex = activeEnemy.FormationIndex,
		LocalOffset = formation.UnitSpacing * (activeEnemy.FormationIndex - 1),
		Speed = enemyDefinition.MoveSpeed,
		Geometry = geometry,
		DestroyingConnection = nil,
	}

	FollowersByModel[model] = follower
	follower.DestroyingConnection = model.Destroying:Connect(function(): ()
		releaseFollower(model)
	end)

	return makeResult(true, nil)
end

function PathService.UnregisterEnemy(model: Model): boolean
	return releaseFollower(model)
end

function PathService.GetFollower(model: Model): FollowerSnapshot?
	local follower = FollowersByModel[model]
	if follower == nil then
		return nil
	end

	return makeSnapshot(follower)
end

function PathService.GetFollowers(): { FollowerSnapshot }
	local snapshots: { FollowerSnapshot } = {}
	for _, follower in FollowersByModel do
		table.insert(snapshots, makeSnapshot(follower))
	end
	table.sort(snapshots, function(left: FollowerSnapshot, right: FollowerSnapshot): boolean
		return left.Model.Name < right.Model.Name
	end)
	table.freeze(snapshots)
	return snapshots
end

function PathService.Destroy(): ()
	local connection = HeartbeatConnection
	if connection ~= nil then
		connection:Disconnect()
		HeartbeatConnection = nil
	end

	local models: { Model } = {}
	for model in FollowersByModel do
		table.insert(models, model)
	end
	for _, model in models do
		releaseFollower(model)
	end

	IsInitialized = false
	Log:Info("Destroyed.")
end

return table.freeze(PathService)
