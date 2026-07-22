--!strict

local GuiService = game:GetService("GuiService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(script.Parent.GameConfig)
local Logger = require(script.Parent.Logger)

export type WorldBounds = {
	MinX: number,
	MaxX: number,
	MinY: number,
	MaxY: number,
}

local Log = Logger.new("CameraService")
local MAX_DELTA_TIME = 0.25

local CameraConfig = GameConfig.Camera
local DisplayConfig = GameConfig.Display
local DEFAULT_POSITION_OFFSET: Vector3 = CameraConfig.PositionOffset
local LOOK_AT_OFFSET: Vector3 = CameraConfig.LookAtOffset
local FOLLOW_RATIO: Vector2 = CameraConfig.FollowRatio
local RESPONSE_SPEED: number = CameraConfig.ResponseSpeed
local ROLL_INFLUENCE: number = CameraConfig.RollInfluence
local BASE_FIELD_OF_VIEW: number = CameraConfig.FieldOfView
local SAFE_VIEWPORT_PADDING: Vector2 = DisplayConfig.SafeViewportPadding
local FIELD_OF_VIEW_RANGE: Vector2 = DisplayConfig.FieldOfViewRange

local CameraService = {}

local FollowTarget: Model? = nil
local FollowRoot: BasePart? = nil
local BaseTargetPosition: Vector3? = nil
local PositionOffset = DEFAULT_POSITION_OFFSET
local CurrentCameraCFrame: CFrame? = nil
local CurrentFocus: CFrame? = nil
local CurrentRollAngle = 0
local CameraDistanceScale = 1
local AdjustedFieldOfView = BASE_FIELD_OF_VIEW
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

local function clearTarget(): ()
	FollowTarget = nil
	FollowRoot = nil
	BaseTargetPosition = nil
	CurrentCameraCFrame = nil
	CurrentFocus = nil
	CurrentRollAngle = 0
end

local function resolveTarget(value: any): (Model?, BasePart?)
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

local function calculateTarget(targetPosition: Vector3): (CFrame?, CFrame?)
	local basePosition = BaseTargetPosition
	if basePosition == nil or not isFiniteVector3(targetPosition) then
		return nil, nil
	end
	local displacement = targetPosition - basePosition
	local followOffset = Vector3.new(
		displacement.X * FOLLOW_RATIO.X,
		displacement.Y * FOLLOW_RATIO.Y,
		0
	)
	local adjustedOffset = Vector3.new(
		PositionOffset.X,
		PositionOffset.Y,
		PositionOffset.Z * CameraDistanceScale
	)
	local cameraPosition = basePosition + adjustedOffset + followOffset
	local lookAtPosition = basePosition + LOOK_AT_OFFSET + followOffset
	if not isFiniteVector3(cameraPosition) or not isFiniteVector3(lookAtPosition) then
		return nil, nil
	end
	local succeeded, cameraCFrame = pcall(function(): CFrame
		return CFrame.lookAt(cameraPosition, lookAtPosition)
			* CFrame.Angles(0, 0, CurrentRollAngle * ROLL_INFLUENCE)
	end)
	if not succeeded then
		return nil, nil
	end
	return cameraCFrame, CFrame.new(lookAtPosition)
end

local function applyCamera(): boolean
	local camera = Workspace.CurrentCamera
	local cameraCFrame = CurrentCameraCFrame
	local focus = CurrentFocus
	if camera == nil or cameraCFrame == nil or focus == nil then
		return false
	end
	return pcall(function(): ()
		camera.CameraType = Enum.CameraType.Scriptable
		camera.FieldOfView = AdjustedFieldOfView
		camera.CFrame = cameraCFrame
		camera.Focus = focus
	end)
end

local function synchronizeToTarget(): boolean
	local model = FollowTarget
	if model == nil or model.Parent == nil then
		return false
	end
	local targetCFrame, focus = calculateTarget(model:GetPivot().Position)
	if targetCFrame == nil or focus == nil then
		return false
	end
	CurrentCameraCFrame = targetCFrame
	CurrentFocus = focus
	return applyCamera()
end

function CameraService.Initialize(): boolean
	if IsInitialized then
		Log:Warn("Warning: CameraService is already initialized.")
		return true
	end
	if not isFiniteVector3(DEFAULT_POSITION_OFFSET)
		or not isFiniteVector3(LOOK_AT_OFFSET)
		or not isFiniteVector2(FOLLOW_RATIO)
		or FOLLOW_RATIO.X < 0
		or FOLLOW_RATIO.X >= 1
		or FOLLOW_RATIO.Y < 0
		or FOLLOW_RATIO.Y >= 1
		or not isFiniteNumber(RESPONSE_SPEED)
		or RESPONSE_SPEED <= 0
		or not isFiniteNumber(ROLL_INFLUENCE)
	then
		Log:Error("Camera initialization failed: Camera settings are invalid.")
		return false
	end
	IsInitialized = true
	return true
end

function CameraService.SetFollowTarget(value: any): boolean
	if not IsInitialized then
		Log:Warn("Warning: CameraService is not initialized.")
		return false
	end
	local model, root = resolveTarget(value)
	if model == nil or root == nil then
		Log:Warn("Warning: Invalid camera follow target was rejected.")
		clearTarget()
		return false
	end
	local position = model:GetPivot().Position
	if not isFiniteVector3(position) then
		Log:Warn("Warning: Camera follow target position is invalid.")
		clearTarget()
		return false
	end
	model.PrimaryPart = root
	FollowTarget = model
	FollowRoot = root
	BaseTargetPosition = position
	CurrentRollAngle = 0
	local targetCFrame, focus = calculateTarget(position)
	CurrentCameraCFrame = targetCFrame
	CurrentFocus = focus
	return targetCFrame ~= nil and focus ~= nil
end

function CameraService.SetOffset(value: any): boolean
	if typeof(value) ~= "Vector3" or not isFiniteVector3(value) then
		Log:Warn("Warning: Invalid camera offset was rejected.")
		return false
	end
	PositionOffset = value :: Vector3
	return true
end

function CameraService.SetRollAngle(value: any): boolean
	if typeof(value) ~= "number" or not isFiniteNumber(value) then
		Log:Warn("Warning: Invalid camera roll angle was rejected.")
		return false
	end
	CurrentRollAngle = value
	return true
end

function CameraService.Update(deltaTime: any): boolean
	if not IsInitialized then
		return false
	end
	if typeof(deltaTime) ~= "number"
		or not isFiniteNumber(deltaTime)
		or deltaTime <= 0
		or deltaTime > MAX_DELTA_TIME
	then
		Log:Warn("Warning: Invalid camera deltaTime was rejected.", deltaTime)
		return false
	end
	local model = FollowTarget
	local root = FollowRoot
	if model == nil or model.Parent == nil or root == nil or root.Parent ~= model then
		Log:Warn("Warning: Camera follow target was lost; camera stopped.")
		clearTarget()
		return false
	end
	if Workspace.CurrentCamera == nil then
		Log:Warn("Warning: Workspace.CurrentCamera is unavailable.")
		return false
	end
	local targetCFrame, targetFocus = calculateTarget(model:GetPivot().Position)
	if targetCFrame == nil or targetFocus == nil then
		return false
	end
	local currentCFrame = CurrentCameraCFrame
	local currentFocus = CurrentFocus
	local alpha = 1 - math.exp(-RESPONSE_SPEED * deltaTime)
	CurrentCameraCFrame = if currentCFrame == nil then targetCFrame else currentCFrame:Lerp(targetCFrame, alpha)
	CurrentFocus = if currentFocus == nil then targetFocus else currentFocus:Lerp(targetFocus, alpha)
	return applyCamera()
end

function CameraService.GetCurrentCameraCFrame(): CFrame?
	return CurrentCameraCFrame
end

function CameraService.GetFollowTarget(): Model?
	local model = FollowTarget
	if model == nil or model.Parent == nil then
		return nil
	end
	return model
end

function CameraService.HasCurrentCamera(): boolean
	return Workspace.CurrentCamera ~= nil
end

function CameraService.SetDisplayAdjustment(distanceScale: any, fieldOfViewOffset: any): boolean
	if typeof(distanceScale) ~= "number"
		or not isFiniteNumber(distanceScale)
		or distanceScale <= 0
		or typeof(fieldOfViewOffset) ~= "number"
		or not isFiniteNumber(fieldOfViewOffset)
	then
		Log:Warn("Warning: Invalid camera display adjustment was rejected.")
		return false
	end
	CameraDistanceScale = distanceScale
	AdjustedFieldOfView = math.clamp(
		BASE_FIELD_OF_VIEW + fieldOfViewOffset,
		FIELD_OF_VIEW_RANGE.X,
		FIELD_OF_VIEW_RANGE.Y
	)
	if FollowTarget ~= nil then
		return synchronizeToTarget()
	end
	return true
end

local function intersectAircraftPlane(
	cameraCFrame: CFrame,
	aircraftPlaneZ: number,
	normalizedX: number,
	normalizedY: number,
	aspectRatio: number,
	verticalTangent: number
): Vector3?
	local cameraDirection = Vector3.new(
		normalizedX * verticalTangent * aspectRatio,
		normalizedY * verticalTangent,
		-1
	).Unit
	local worldDirection = cameraCFrame:VectorToWorldSpace(cameraDirection)
	if math.abs(worldDirection.Z) < 1e-6 then
		return nil
	end
	local distance = (aircraftPlaneZ - cameraCFrame.Position.Z) / worldDirection.Z
	if distance <= 0 then
		return nil
	end
	return cameraCFrame.Position + worldDirection * distance
end

local function getProjectionGeometry(camera: Camera): (number?, number?, number?, number?, number?)
	local viewportSize = camera.ViewportSize
	if viewportSize.X <= 0 or viewportSize.Y <= 0 then
		return nil
	end
	local paddingX = SAFE_VIEWPORT_PADDING.X
	local paddingY = SAFE_VIEWPORT_PADDING.Y
	if not isFiniteNumber(paddingX)
		or not isFiniteNumber(paddingY)
		or paddingX < 0
		or paddingX >= 0.5
		or paddingY < 0
		or paddingY >= 0.5
	then
		return nil
	end
	local succeeded, fullscreenRect, safeRect = pcall(function(): (Rect, Rect)
		return GuiService:GetInsetArea(Enum.ScreenInsets.None),
			GuiService:GetInsetArea(Enum.ScreenInsets.DeviceSafeInsets)
	end)
	if succeeded
		and fullscreenRect.Width > 0
		and fullscreenRect.Height > 0
		and safeRect.Width > 0
		and safeRect.Height > 0
	then
		local safeLeft = safeRect.Min.X + safeRect.Width * paddingX
		local safeRight = safeRect.Max.X - safeRect.Width * paddingX
		local safeTop = safeRect.Min.Y + safeRect.Height * paddingY
		local safeBottom = safeRect.Max.Y - safeRect.Height * paddingY
		return fullscreenRect.Width / fullscreenRect.Height,
			((safeLeft - fullscreenRect.Min.X) / fullscreenRect.Width) * 2 - 1,
			((safeRight - fullscreenRect.Min.X) / fullscreenRect.Width) * 2 - 1,
			1 - ((safeBottom - fullscreenRect.Min.Y) / fullscreenRect.Height) * 2,
			1 - ((safeTop - fullscreenRect.Min.Y) / fullscreenRect.Height) * 2
	end
	return viewportSize.X / viewportSize.Y,
		-1 + paddingX * 2,
		1 - paddingX * 2,
		-1 + paddingY * 2,
		1 - paddingY * 2
end

function CameraService.GetSafeAircraftBounds(): WorldBounds?
	local model = FollowTarget
	local basePosition = BaseTargetPosition
	local camera = Workspace.CurrentCamera
	if model == nil or model.Parent == nil or basePosition == nil or camera == nil then
		return nil
	end
	local aspectRatio, left, right, bottom, top = getProjectionGeometry(camera)
	if aspectRatio == nil or left == nil or right == nil or bottom == nil or top == nil then
		return nil
	end
	local adjustedOffset = Vector3.new(PositionOffset.X, PositionOffset.Y, PositionOffset.Z * CameraDistanceScale)
	local baseCameraCFrame = CFrame.lookAt(basePosition + adjustedOffset, basePosition + LOOK_AT_OFFSET)
	local tangent = math.tan(math.rad(AdjustedFieldOfView) * 0.5)
	local bottomLeft = intersectAircraftPlane(baseCameraCFrame, basePosition.Z, left, bottom, aspectRatio, tangent)
	local topLeft = intersectAircraftPlane(baseCameraCFrame, basePosition.Z, left, top, aspectRatio, tangent)
	local bottomRight = intersectAircraftPlane(baseCameraCFrame, basePosition.Z, right, bottom, aspectRatio, tangent)
	local topRight = intersectAircraftPlane(baseCameraCFrame, basePosition.Z, right, top, aspectRatio, tangent)
	if bottomLeft == nil or topLeft == nil or bottomRight == nil or topRight == nil then
		return nil
	end
	local margin = (model:GetExtentsSize() * 0.5).Magnitude
	local minX = basePosition.X + (math.max(bottomLeft.X, topLeft.X) + margin - basePosition.X) / (1 - FOLLOW_RATIO.X)
	local maxX = basePosition.X + (math.min(bottomRight.X, topRight.X) - margin - basePosition.X) / (1 - FOLLOW_RATIO.X)
	local minY = basePosition.Y + (math.max(bottomLeft.Y, bottomRight.Y) + margin - basePosition.Y) / (1 - FOLLOW_RATIO.Y)
	local maxY = basePosition.Y + (math.min(topLeft.Y, topRight.Y) - margin - basePosition.Y) / (1 - FOLLOW_RATIO.Y)
	if minX >= maxX or minY >= maxY then
		return nil
	end
	return { MinX = minX, MaxX = maxX, MinY = minY, MaxY = maxY }
end

function CameraService.Reset(): boolean
	return synchronizeToTarget()
end

function CameraService.Destroy(): ()
	clearTarget()
	PositionOffset = DEFAULT_POSITION_OFFSET
	CameraDistanceScale = 1
	AdjustedFieldOfView = BASE_FIELD_OF_VIEW
	IsInitialized = false
end

return CameraService
