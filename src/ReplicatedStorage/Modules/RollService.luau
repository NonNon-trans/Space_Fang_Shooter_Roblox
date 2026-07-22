--!strict

local GameConfig = require(script.Parent.GameConfig)
local Logger = require(script.Parent.Logger)

export type RollSettings = {
	MaxRollRadians: number,
	ResponseSpeed: number,
	DirectionSign: number,
}

local Log = Logger.new("RollService")
local MAX_DELTA_TIME = 0.25
local ANGLE_EPSILON = math.rad(0.01)

local RollService = {}

local ControlledAircraft: Model? = nil
local ControlledRoot: BasePart? = nil
local NeutralRotation: CFrame? = nil
local InputVector = Vector2.zero
local CurrentRollAngle = 0
local TargetRollAngle = 0
local IsInitialized = false
local Settings: RollSettings = {
	MaxRollRadians = math.rad(GameConfig.AircraftMovement.Bank.MaxRollDegrees),
	ResponseSpeed = GameConfig.AircraftMovement.Bank.ResponseSpeed,
	DirectionSign = GameConfig.AircraftMovement.Bank.DirectionSign,
}

local function isFiniteNumber(value: number): boolean
	return value == value and value > -math.huge and value < math.huge
end

local function isFiniteVector2(value: Vector2): boolean
	return isFiniteNumber(value.X) and isFiniteNumber(value.Y)
end

local function isFiniteVector3(value: Vector3): boolean
	return isFiniteNumber(value.X) and isFiniteNumber(value.Y) and isFiniteNumber(value.Z)
end

local function isValidSettings(value: RollSettings): boolean
	return isFiniteNumber(value.MaxRollRadians)
		and value.MaxRollRadians > 0
		and isFiniteNumber(value.ResponseSpeed)
		and value.ResponseSpeed > 0
		and isFiniteNumber(value.DirectionSign)
		and value.DirectionSign ~= 0
end

local function clearControlledAircraft(): ()
	ControlledAircraft = nil
	ControlledRoot = nil
	NeutralRotation = nil
	InputVector = Vector2.zero
	CurrentRollAngle = 0
	TargetRollAngle = 0
end

local function resolveAircraft(value: any): (Model?, BasePart?)
	if typeof(value) ~= "Instance" or not value:IsA("Model") or value.Parent == nil then
		return nil, nil
	end
	local model = value :: Model
	local root = model:FindFirstChild("Root")
	if root == nil or not root:IsA("BasePart") or root.Parent ~= model then
		return nil, nil
	end
	return model, root
end

local function applyRoll(): boolean
	local model = ControlledAircraft
	local rotation = NeutralRotation
	if model == nil or model.Parent == nil or rotation == nil then
		return false
	end
	local position = model:GetPivot().Position
	if not isFiniteVector3(position) or not isFiniteNumber(CurrentRollAngle) then
		return false
	end
	return pcall(function(): ()
		model:PivotTo(CFrame.new(position) * rotation * CFrame.Angles(0, 0, CurrentRollAngle))
	end)
end

function RollService.Initialize(): boolean
	if IsInitialized then
		Log:Warn("Warning: RollService is already initialized.")
		return true
	end
	if not isValidSettings(Settings) then
		Log:Error("Roll initialization failed: RollSettings are invalid.")
		return false
	end
	IsInitialized = true
	return true
end

function RollService.SetControlledAircraft(value: any): boolean
	if not IsInitialized then
		Log:Warn("Warning: RollService is not initialized.")
		return false
	end
	local model, root = resolveAircraft(value)
	if model == nil or root == nil then
		Log:Warn("Warning: Invalid roll aircraft was rejected.")
		clearControlledAircraft()
		return false
	end
	local pivot = model:GetPivot()
	if not isFiniteVector3(pivot.Position) then
		Log:Warn("Warning: Roll aircraft has an invalid position.")
		clearControlledAircraft()
		return false
	end
	model.PrimaryPart = root
	ControlledAircraft = model
	ControlledRoot = root
	NeutralRotation = pivot.Rotation
	InputVector = Vector2.zero
	CurrentRollAngle = 0
	TargetRollAngle = 0
	return true
end

function RollService.SetInputVector(value: any): boolean
	if typeof(value) ~= "Vector2" or not isFiniteVector2(value) then
		Log:Warn("Warning: Invalid roll input was rejected.")
		return false
	end
	local vector = value :: Vector2
	InputVector = if vector.Magnitude > 1 then vector.Unit else vector
	return true
end

function RollService.Update(deltaTime: any): boolean
	if not IsInitialized then
		return false
	end
	if typeof(deltaTime) ~= "number"
		or not isFiniteNumber(deltaTime)
		or deltaTime <= 0
		or deltaTime > MAX_DELTA_TIME
	then
		Log:Warn("Warning: Invalid roll deltaTime was rejected.", deltaTime)
		return false
	end
	local model = ControlledAircraft
	local root = ControlledRoot
	if model == nil or model.Parent == nil or root == nil or root.Parent ~= model then
		Log:Warn("Warning: Roll aircraft was lost; roll stopped.")
		clearControlledAircraft()
		return false
	end

	TargetRollAngle = math.clamp(InputVector.X, -1, 1)
		* Settings.MaxRollRadians
		* Settings.DirectionSign
	local alpha = 1 - math.exp(-Settings.ResponseSpeed * deltaTime)
	CurrentRollAngle += (TargetRollAngle - CurrentRollAngle) * alpha
	if math.abs(TargetRollAngle - CurrentRollAngle) <= ANGLE_EPSILON then
		CurrentRollAngle = TargetRollAngle
	end
	if not applyRoll() then
		Log:Warn("Warning: Roll pose update failed; roll stopped.")
		clearControlledAircraft()
		return false
	end
	root.AssemblyAngularVelocity = Vector3.zero
	return true
end

function RollService.GetCurrentRollAngle(): number
	return CurrentRollAngle
end

function RollService.GetTargetRollAngle(): number
	return TargetRollAngle
end

function RollService.GetControlledAircraft(): Model?
	local model = ControlledAircraft
	if model == nil or model.Parent == nil then
		return nil
	end
	return model
end

function RollService.Reset(): boolean
	InputVector = Vector2.zero
	TargetRollAngle = 0
	CurrentRollAngle = 0
	return applyRoll()
end

function RollService.Destroy(): ()
	if ControlledAircraft ~= nil then
		RollService.Reset()
	end
	clearControlledAircraft()
	IsInitialized = false
end

return RollService
