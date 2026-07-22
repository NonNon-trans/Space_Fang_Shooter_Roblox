--!strict

local AircraftConfig = require(script.Parent.AircraftConfig)
local GameConfig = require(script.Parent.GameConfig)
local Logger = require(script.Parent.Logger)

type AircraftDefinition = AircraftConfig.AircraftDefinition

export type MovementBounds = {
	MinX: number,
	MaxX: number,
	MinY: number,
	MaxY: number,
}

local Log = Logger.new("MovementService")
local MAX_DELTA_TIME = 0.25

local MovementService = {}

local ControlledAircraft: Model? = nil
local ControlledRoot: BasePart? = nil
local CurrentDefinition: AircraftDefinition? = nil
local InitialPivot: CFrame? = nil
local BaseRotation: CFrame? = nil
local InputVector = Vector2.zero
local CurrentVelocity = Vector2.zero
local Bounds: MovementBounds = {
	MinX = GameConfig.AircraftMovement.Bounds.MinX,
	MaxX = GameConfig.AircraftMovement.Bounds.MaxX,
	MinY = GameConfig.AircraftMovement.Bounds.MinY,
	MaxY = GameConfig.AircraftMovement.Bounds.MaxY,
}
local IsInitialized = false

local function isFiniteNumber(value: number): boolean
	return value == value and value > -math.huge and value < math.huge
end

local function isFiniteVector2(value: Vector2): boolean
	return isFiniteNumber(value.X) and isFiniteNumber(value.Y)
end

local function isFiniteVector3(value: Vector3): boolean
	return isFiniteNumber(value.X) and isFiniteNumber(value.Y) and isFiniteNumber(value.Z)
end

local function isValidBounds(value: any): boolean
	return type(value) == "table"
		and typeof(value.MinX) == "number"
		and typeof(value.MaxX) == "number"
		and typeof(value.MinY) == "number"
		and typeof(value.MaxY) == "number"
		and isFiniteNumber(value.MinX)
		and isFiniteNumber(value.MaxX)
		and isFiniteNumber(value.MinY)
		and isFiniteNumber(value.MaxY)
		and value.MinX < value.MaxX
		and value.MinY < value.MaxY
end

local function clearControlledAircraft(): ()
	ControlledAircraft = nil
	ControlledRoot = nil
	CurrentDefinition = nil
	InitialPivot = nil
	BaseRotation = nil
	InputVector = Vector2.zero
	CurrentVelocity = Vector2.zero
end

local function resolveAircraft(value: any): (Model?, BasePart?, AircraftDefinition?)
	if typeof(value) ~= "Instance" or not value:IsA("Model") or value.Parent == nil then
		return nil, nil, nil
	end
	local model = value :: Model
	local root = model:FindFirstChild("Root")
	if root == nil or not root:IsA("BasePart") then
		return nil, nil, nil
	end
	local aircraftId = model:GetAttribute("AircraftId")
	local definition = AircraftConfig.GetAircraftConfig(aircraftId)
	if definition == nil then
		return nil, nil, nil
	end
	if not isFiniteNumber(definition.MoveSpeed)
		or definition.MoveSpeed <= 0
		or not isFiniteNumber(definition.MaxSpeed)
		or definition.MaxSpeed <= 0
	then
		return nil, nil, nil
	end
	return model, root, definition
end

local function clampPosition(position: Vector3): Vector3
	return Vector3.new(
		math.clamp(position.X, Bounds.MinX, Bounds.MaxX),
		math.clamp(position.Y, Bounds.MinY, Bounds.MaxY),
		position.Z
	)
end

local function applyPosition(model: Model, position: Vector3): boolean
	local rotation = BaseRotation
	if rotation == nil or not isFiniteVector3(position) then
		return false
	end
	local succeeded = pcall(function(): ()
		model:PivotTo(CFrame.new(position) * rotation)
	end)
	return succeeded
end

function MovementService.Initialize(): boolean
	if IsInitialized then
		Log:Warn("Warning: MovementService is already initialized.")
		return true
	end
	if not isValidBounds(Bounds) then
		Log:Error("MovementService initialization failed: Bounds are invalid.")
		return false
	end
	IsInitialized = true
	return true
end

function MovementService.SetControlledAircraft(value: any): boolean
	if not IsInitialized then
		Log:Warn("Warning: MovementService is not initialized.")
		return false
	end
	local model, root, definition = resolveAircraft(value)
	if model == nil or root == nil or definition == nil then
		Log:Warn("Warning: Invalid controlled aircraft was rejected.")
		clearControlledAircraft()
		return false
	end

	local pivot = model:GetPivot()
	if not isFiniteVector3(pivot.Position) then
		Log:Warn("Warning: Controlled aircraft has an invalid position.")
		clearControlledAircraft()
		return false
	end
	model.PrimaryPart = root
	ControlledAircraft = model
	ControlledRoot = root
	CurrentDefinition = definition
	InitialPivot = pivot
	BaseRotation = pivot.Rotation
	InputVector = Vector2.zero
	CurrentVelocity = Vector2.zero
	local clampedPosition = clampPosition(pivot.Position)
	if not applyPosition(model, clampedPosition) then
		clearControlledAircraft()
		return false
	end
	return true
end

function MovementService.SetInputVector(value: any): boolean
	if typeof(value) ~= "Vector2" or not isFiniteVector2(value) then
		Log:Warn("Warning: Invalid movement input was rejected.")
		return false
	end
	local vector = value :: Vector2
	InputVector = if vector.Magnitude > 1 then vector.Unit else vector
	return true
end

function MovementService.Update(deltaTime: any): boolean
	if not IsInitialized then
		return false
	end
	if typeof(deltaTime) ~= "number"
		or not isFiniteNumber(deltaTime)
		or deltaTime <= 0
		or deltaTime > MAX_DELTA_TIME
	then
		CurrentVelocity = Vector2.zero
		Log:Warn("Warning: Invalid movement deltaTime was rejected.", deltaTime)
		return false
	end

	local model = ControlledAircraft
	local root = ControlledRoot
	local definition = CurrentDefinition
	if model == nil or model.Parent == nil or root == nil or root.Parent ~= model or definition == nil then
		Log:Warn("Warning: Controlled aircraft was lost; movement stopped.")
		clearControlledAircraft()
		return false
	end
	local currentPosition = model:GetPivot().Position
	if not isFiniteVector3(currentPosition) then
		Log:Warn("Warning: Controlled aircraft position is invalid; movement stopped.")
		clearControlledAircraft()
		return false
	end

	local requestedVelocity = InputVector * definition.MaxSpeed
	if requestedVelocity.Magnitude > definition.MaxSpeed then
		requestedVelocity = requestedVelocity.Unit * definition.MaxSpeed
	end
	local requestedPosition = currentPosition + Vector3.new(requestedVelocity.X, requestedVelocity.Y, 0) * deltaTime
	if not isFiniteVector3(requestedPosition) then
		CurrentVelocity = Vector2.zero
		return false
	end
	local clampedPosition = clampPosition(requestedPosition)
	local velocityX = requestedVelocity.X
	local velocityY = requestedVelocity.Y
	if clampedPosition.X ~= requestedPosition.X then
		velocityX = 0
	end
	if clampedPosition.Y ~= requestedPosition.Y then
		velocityY = 0
	end
	CurrentVelocity = Vector2.new(velocityX, velocityY)
	if not applyPosition(model, clampedPosition) then
		Log:Warn("Warning: Aircraft position update failed; movement stopped.")
		clearControlledAircraft()
		return false
	end
	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
	return true
end

function MovementService.SetBounds(value: any): boolean
	if not isValidBounds(value) then
		Log:Warn("Warning: Invalid movement bounds were rejected.")
		return false
	end
	Bounds = {
		MinX = value.MinX,
		MaxX = value.MaxX,
		MinY = value.MinY,
		MaxY = value.MaxY,
	}
	local model = ControlledAircraft
	if model ~= nil and model.Parent ~= nil then
		return applyPosition(model, clampPosition(model:GetPivot().Position))
	end
	return true
end

function MovementService.GetCurrentVelocity(): Vector2
	return CurrentVelocity
end

function MovementService.GetInputVector(): Vector2
	return InputVector
end

function MovementService.Stop(): ()
	InputVector = Vector2.zero
	CurrentVelocity = Vector2.zero
	local root = ControlledRoot
	if root ~= nil and root.Parent ~= nil then
		root.AssemblyLinearVelocity = Vector3.zero
		root.AssemblyAngularVelocity = Vector3.zero
	end
end

function MovementService.GetControlledAircraft(): Model?
	local model = ControlledAircraft
	if model == nil or model.Parent == nil then
		return nil
	end
	return model
end

function MovementService.Reset(): boolean
	InputVector = Vector2.zero
	CurrentVelocity = Vector2.zero
	local model = ControlledAircraft
	local pivot = InitialPivot
	if model == nil or model.Parent == nil or pivot == nil then
		return false
	end
	return applyPosition(model, clampPosition(pivot.Position))
end

function MovementService.Destroy(): ()
	clearControlledAircraft()
	Bounds = {
		MinX = GameConfig.AircraftMovement.Bounds.MinX,
		MaxX = GameConfig.AircraftMovement.Bounds.MaxX,
		MinY = GameConfig.AircraftMovement.Bounds.MinY,
		MaxY = GameConfig.AircraftMovement.Bounds.MaxY,
	}
	IsInitialized = false
end

return MovementService
