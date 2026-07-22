--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Modules = ReplicatedStorage.Modules

local GameConfig = require(Modules.GameConfig)
local Logger = require(Modules.Logger)
local MovementController = require(Modules.MovementController)
local RollController = require(Modules.RollController)
local InputController = require(script.Parent.Parent.Input.InputController)

local Log = Logger.new("AircraftController")

local MovementConfig = GameConfig.AircraftMovement
local BASE_MAX_SPEED: number = MovementConfig.MaxSpeed
local ACCELERATION: number = MovementConfig.Acceleration
local DECELERATION: number = MovementConfig.Deceleration
local Bounds = MovementConfig.Bounds
local MIN_X: number = Bounds.MinX
local MAX_X: number = Bounds.MaxX
local MIN_Y: number = Bounds.MinY
local MAX_Y: number = Bounds.MaxY
local Bank = MovementConfig.Bank
local MAX_ROLL_RADIANS: number = math.rad(Bank.MaxRollDegrees)
local BANK_RESPONSE_SPEED: number = Bank.ResponseSpeed
local BANK_DIRECTION_SIGN: number = Bank.DirectionSign

local AircraftController = {}

local FangModel: Model? = nil
local InitialPivot: CFrame? = nil
local CurrentPosition = Vector3.zero
local BaseRotation: CFrame? = nil
local CurrentVelocity = Vector2.zero
local CurrentRoll = 0
local CurrentMaxSpeed = BASE_MAX_SPEED
local RenderSteppedConnection: RBXScriptConnection? = nil
local Initialized = false
local Enabled = false
local UsingMovementSystem = false
local EffectiveMinX = MIN_X
local EffectiveMaxX = MAX_X
local EffectiveMinY = MIN_Y
local EffectiveMaxY = MAX_Y

local function moveTowards(current: Vector2, target: Vector2, maxDelta: number): Vector2
	local difference = target - current
	local distance = difference.Magnitude

	if distance == 0 or distance <= maxDelta then
		return target
	end

	if maxDelta <= 0 then
		return current
	end

	return current + difference.Unit * maxDelta
end

local function clampMagnitude(value: Vector2, maximum: number): Vector2
	if value.Magnitude <= maximum then
		return value
	end

	return value.Unit * maximum
end

local function validateBounds(): boolean
	if MIN_X >= MAX_X then
		Log:Warn(`可動域設定が不正です: MinX ({MIN_X}) は MaxX ({MAX_X}) より小さくする必要があります`)
		return false
	end

	if MIN_Y >= MAX_Y then
		Log:Warn(`可動域設定が不正です: MinY ({MIN_Y}) は MaxY ({MAX_Y}) より小さくする必要があります`)
		return false
	end

	return true
end

local function clampPosition(position: Vector3): Vector3
	return Vector3.new(
		math.clamp(position.X, EffectiveMinX, EffectiveMaxX),
		math.clamp(position.Y, EffectiveMinY, EffectiveMaxY),
		position.Z
	)
end

local function isFinitePositive(value: number): boolean
	return value == value and value > 0 and value < math.huge
end

local function isFiniteNumber(value: number): boolean
	return value == value and value > -math.huge and value < math.huge
end

local function resolveBoundaryVelocity(
	nextPosition: Vector3,
	clampedPosition: Vector3,
	velocity: Vector2
): Vector2
	local velocityX = velocity.X
	local velocityY = velocity.Y

	if (nextPosition.X > clampedPosition.X and velocityX > 0)
		or (nextPosition.X < clampedPosition.X and velocityX < 0)
	then
		velocityX = 0
	end

	if (nextPosition.Y > clampedPosition.Y and velocityY > 0)
		or (nextPosition.Y < clampedPosition.Y and velocityY < 0)
	then
		velocityY = 0
	end

	return Vector2.new(velocityX, velocityY)
end

local function findFangModel(): Model?
	local stageRoot = Workspace:FindFirstChild("StageRoot")
	if stageRoot == nil then
		Log:Warn("Workspace.StageRootが見つからないため、機体制御を開始できません")
		return nil
	end

	local aircrafts = stageRoot:FindFirstChild("Aircrafts")
	if aircrafts == nil then
		Log:Warn("Workspace.StageRoot.Aircraftsが見つからないため、機体制御を開始できません")
		return nil
	end

	local candidate: Instance? = nil
	for _, child in aircrafts:GetChildren() do
		if child:IsA("Model") and child:GetAttribute("IsPlayerAircraft") == true then
			candidate = child
			break
		end
	end
	if candidate == nil then
		candidate = aircrafts:FindFirstChild("FANG")
	end
	if candidate == nil or not candidate:IsA("Model") then
		Log:Warn("Workspace.StageRoot.Aircrafts.FANGがModelとして見つかりません")
		return nil
	end

	-- StreamingEnabled環境では空のModelが先に複製されるため、Rootの到着を待つ。
	local root = candidate:WaitForChild("Root", 5)
	if root == nil or not root:IsA("BasePart") then
		Log:Warn("FANG.RootがBasePartとして見つかりません")
		return nil
	end

	if candidate.PrimaryPart ~= root then
		Log:Warn("FANGのPrimaryPartがRootに設定されていません")
		return nil
	end

	return candidate
end

local function synchronizePositionFromPivot(model: Model, pivot: CFrame, warnWhenClamped: boolean): ()
	local clampedPosition = clampPosition(pivot.Position)
	CurrentPosition = clampedPosition

	if clampedPosition ~= pivot.Position then
		if warnWhenClamped then
			Log:Warn("FANGの初期位置が可動域外だったため、範囲内へ補正しました")
		end

		local baseRotation = BaseRotation
		if baseRotation ~= nil then
			model:PivotTo(CFrame.new(clampedPosition) * baseRotation)
		end
	end
end

local function stopForInvalidModel(message: string): ()
	CurrentVelocity = Vector2.zero
	CurrentRoll = 0
	Enabled = false
	Log:Warn(message)
end

local function applyCurrentTransform(model: Model): ()
	local baseRotation = BaseRotation
	if baseRotation == nil then
		stopForInvalidModel("FANGの基準回転が失われたため、機体制御を停止しました")
		return
	end

	model:PivotTo(
		CFrame.new(CurrentPosition)
			* baseRotation
			* CFrame.Angles(0, 0, CurrentRoll)
	)
end

local function applyEffectiveBounds(minX: number, maxX: number, minY: number, maxY: number): boolean
	if not isFiniteNumber(minX)
		or not isFiniteNumber(maxX)
		or not isFiniteNumber(minY)
		or not isFiniteNumber(maxY)
		or minX >= maxX
		or minY >= maxY
	then
		Log:Warn("補正後の可動域が不正なため、Bounds更新を無視しました")
		return false
	end

	EffectiveMinX = minX
	EffectiveMaxX = maxX
	EffectiveMinY = minY
	EffectiveMaxY = maxY

	local previousPosition = CurrentPosition
	local clampedPosition = clampPosition(previousPosition)
	CurrentVelocity = resolveBoundaryVelocity(previousPosition, clampedPosition, CurrentVelocity)
	CurrentPosition = clampedPosition

	local model = FangModel
	if Initialized and model ~= nil and model.Parent ~= nil and model.PrimaryPart ~= nil then
		applyCurrentTransform(model)
	end

	return true
end

local function update(deltaTime: number): ()
	if not Enabled then
		return
	end

	local model = FangModel
	if model == nil or model.Parent == nil then
		stopForInvalidModel("FANGが削除されたため、機体制御を停止しました")
		return
	end

	if model.PrimaryPart == nil then
		stopForInvalidModel("FANGのPrimaryPartが失われたため、機体制御を停止しました")
		return
	end

	local moveVector = InputController.GetMoveVector()
	local targetVelocity = clampMagnitude(moveVector * CurrentMaxSpeed, CurrentMaxSpeed)
	local rate = if moveVector.Magnitude > 0 then ACCELERATION else DECELERATION

	CurrentVelocity = moveTowards(CurrentVelocity, targetVelocity, rate * deltaTime)
	CurrentVelocity = clampMagnitude(CurrentVelocity, CurrentMaxSpeed)

	local nextPosition = CurrentPosition
		+ Vector3.new(CurrentVelocity.X, CurrentVelocity.Y, 0) * deltaTime
	local clampedPosition = clampPosition(nextPosition)
	CurrentVelocity = resolveBoundaryVelocity(nextPosition, clampedPosition, CurrentVelocity)
	CurrentPosition = clampedPosition

	local normalizedHorizontalSpeed = math.clamp(CurrentVelocity.X / CurrentMaxSpeed, -1, 1)
	local targetRoll = normalizedHorizontalSpeed * MAX_ROLL_RADIANS * BANK_DIRECTION_SIGN
	local rollAlpha = 1 - math.exp(-BANK_RESPONSE_SPEED * deltaTime)
	CurrentRoll += (targetRoll - CurrentRoll) * rollAlpha

	applyCurrentTransform(model)
end

function AircraftController.Initialize(): ()
	if Initialized then
		return
	end
	if MovementController.IsInitialized() then
		UsingMovementSystem = true
		Initialized = true
		Enabled = MovementController.IsEnabled()
		Log:Debug("AircraftController is using MovementController compatibility mode.")
		return
	end

	if not validateBounds() then
		CurrentVelocity = Vector2.zero
		Enabled = false
		return
	end

	local model = findFangModel()
	if model == nil then
		return
	end

	local pivot = model:GetPivot()
	local maxSpeed = model:GetAttribute("MaxSpeed")
	CurrentMaxSpeed = if typeof(maxSpeed) == "number" and isFinitePositive(maxSpeed)
		then maxSpeed
		else BASE_MAX_SPEED
	FangModel = model
	InitialPivot = pivot
	BaseRotation = pivot.Rotation
	synchronizePositionFromPivot(model, pivot, true)
	CurrentVelocity = Vector2.zero
	CurrentRoll = 0
	Enabled = true
	Initialized = true
	RenderSteppedConnection = RunService.RenderStepped:Connect(update)

	Log:Debug("FANGの機体制御を初期化しました")
end

function AircraftController.BindAircraft(model: Model): boolean
	if MovementController.IsInitialized() then
		UsingMovementSystem = true
		Initialized = true
		local succeeded = MovementController.SetControlledAircraft(model)
		Enabled = MovementController.IsEnabled()
		return succeeded
	end
	if typeof(model) ~= "Instance" or not model:IsA("Model") or model.Parent == nil then
		Log:Warn("PlayerSpawnから無効な機体Modelを受信しました")
		return false
	end
	local root = model:FindFirstChild("Root")
	if root == nil or not root:IsA("BasePart") then
		Log:Warn("PlayerSpawn機体にRootが存在しません")
		return false
	end
	if model.PrimaryPart ~= root then
		model.PrimaryPart = root
	end
	if not validateBounds() then
		return false
	end

	local maxSpeed = model:GetAttribute("MaxSpeed")
	CurrentMaxSpeed = if typeof(maxSpeed) == "number" and isFinitePositive(maxSpeed)
		then maxSpeed
		else BASE_MAX_SPEED
	local pivot = model:GetPivot()
	FangModel = model
	InitialPivot = pivot
	BaseRotation = pivot.Rotation
	synchronizePositionFromPivot(model, pivot, true)
	CurrentVelocity = Vector2.zero
	CurrentRoll = 0
	Enabled = true
	Initialized = true
	if RenderSteppedConnection == nil then
		RenderSteppedConnection = RunService.RenderStepped:Connect(update)
	end
	Log:Debug("PlayerSpawn機体をMovementへ引き渡しました", "AircraftId:", model:GetAttribute("AircraftId"))
	return true
end

function AircraftController.SetEnabled(enabled: boolean): ()
	if UsingMovementSystem or MovementController.IsInitialized() then
		UsingMovementSystem = true
		if enabled then
			MovementController.Enable()
		else
			MovementController.Disable()
		end
		Enabled = MovementController.IsEnabled()
		return
	end
	if not enabled then
		local wasEnabled = Enabled
		CurrentVelocity = Vector2.zero
		CurrentRoll = 0
		Enabled = false

		local model = FangModel
		local baseRotation = BaseRotation
		if model ~= nil and model.Parent ~= nil and model.PrimaryPart ~= nil and baseRotation ~= nil then
			model:PivotTo(CFrame.new(CurrentPosition) * baseRotation)
		end

		if wasEnabled then
			Log:Debug("機体制御を無効化しました")
		end
		return
	end

	if Enabled then
		return
	end

	if not Initialized then
		AircraftController.Initialize()
		return
	end

	if not validateBounds() then
		CurrentVelocity = Vector2.zero
		Enabled = false
		return
	end

	local model = FangModel
	if model == nil or model.Parent == nil or model.PrimaryPart == nil then
		model = findFangModel()
		if model == nil then
			return
		end
		FangModel = model
	end

	synchronizePositionFromPivot(model, model:GetPivot(), false)
	CurrentVelocity = Vector2.zero
	CurrentRoll = 0
	local maxSpeed = model:GetAttribute("MaxSpeed")
	CurrentMaxSpeed = if typeof(maxSpeed) == "number" and isFinitePositive(maxSpeed)
		then maxSpeed
		else BASE_MAX_SPEED

	local baseRotation = BaseRotation
	if baseRotation == nil then
		stopForInvalidModel("FANGの基準回転が失われたため、機体制御を再開できません")
		return
	end
	model:PivotTo(CFrame.new(CurrentPosition) * baseRotation)

	Enabled = true
	Log:Debug("機体制御を再有効化しました")
end

function AircraftController.IsEnabled(): boolean
	if UsingMovementSystem or MovementController.IsInitialized() then
		return MovementController.IsEnabled()
	end
	return Enabled
end

function AircraftController.GetVelocity(): Vector2
	if UsingMovementSystem or MovementController.IsInitialized() then
		return MovementController.GetCurrentVelocity()
	end
	return CurrentVelocity
end

-- 現在のロール角をradianで返す。
function AircraftController.GetRollAngle(): number
	if RollController.IsInitialized() then
		return RollController.GetCurrentRollAngle()
	end
	return CurrentRoll
end

function AircraftController.SetBoundsScale(horizontalScale: number, verticalScale: number): boolean
	if not isFinitePositive(horizontalScale) or not isFinitePositive(verticalScale) then
		Log:Warn("可動域Scaleは有限の正数で指定してください")
		return false
	end

	local centerX = (MIN_X + MAX_X) * 0.5
	local centerY = (MIN_Y + MAX_Y) * 0.5
	local scaledHalfWidth = (MAX_X - MIN_X) * 0.5 * horizontalScale
	local scaledHalfHeight = (MAX_Y - MIN_Y) * 0.5 * verticalScale
	if UsingMovementSystem or MovementController.IsInitialized() then
		return MovementController.SetBounds({
			MinX = centerX - scaledHalfWidth,
			MaxX = centerX + scaledHalfWidth,
			MinY = centerY - scaledHalfHeight,
			MaxY = centerY + scaledHalfHeight,
		})
	end

	return applyEffectiveBounds(
		centerX - scaledHalfWidth,
		centerX + scaledHalfWidth,
		centerY - scaledHalfHeight,
		centerY + scaledHalfHeight
	)
end

function AircraftController.SetEffectiveBounds(
	minX: number,
	maxX: number,
	minY: number,
	maxY: number
): boolean
	if UsingMovementSystem or MovementController.IsInitialized() then
		return MovementController.SetBounds({
			MinX = minX,
			MaxX = maxX,
			MinY = minY,
			MaxY = maxY,
		})
	end
	return applyEffectiveBounds(minX, maxX, minY, maxY)
end

function AircraftController.Reset(): ()
	if UsingMovementSystem or MovementController.IsInitialized() then
		MovementController.Reset()
		if RollController.IsInitialized() then
			RollController.Reset()
		end
		return
	end
	CurrentVelocity = Vector2.zero
	CurrentRoll = 0

	local model = FangModel
	local pivot = InitialPivot
	local baseRotation = BaseRotation
	if model == nil or model.Parent == nil or model.PrimaryPart == nil or pivot == nil or baseRotation == nil then
		Log:Warn("FANGを初期位置へ戻せませんでした")
		return
	end

	local clampedPosition = clampPosition(pivot.Position)
	local clampedPivot = CFrame.new(clampedPosition) * baseRotation
	model:PivotTo(clampedPivot)
	synchronizePositionFromPivot(model, clampedPivot, false)
end

function AircraftController.Destroy(): ()
	if RenderSteppedConnection ~= nil then
		RenderSteppedConnection:Disconnect()
		RenderSteppedConnection = nil
	end

	CurrentVelocity = Vector2.zero
	CurrentRoll = 0
	CurrentMaxSpeed = BASE_MAX_SPEED
	CurrentPosition = Vector3.zero
	FangModel = nil
	InitialPivot = nil
	BaseRotation = nil
	Enabled = false
	Initialized = false
	UsingMovementSystem = false
	EffectiveMinX = MIN_X
	EffectiveMaxX = MAX_X
	EffectiveMinY = MIN_Y
	EffectiveMaxY = MAX_Y
end

return AircraftController
