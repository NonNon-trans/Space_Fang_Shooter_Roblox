--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local GuiService = game:GetService("GuiService")

local Modules = ReplicatedStorage.Modules

local GameConfig = require(Modules.GameConfig)
local Logger = require(Modules.Logger)

local Log = Logger.new("CameraController")

local CameraConfig = GameConfig.Camera
local POSITION_OFFSET: Vector3 = CameraConfig.PositionOffset
local LOOK_AT_OFFSET: Vector3 = CameraConfig.LookAtOffset
local FOLLOW_RATIO: Vector2 = CameraConfig.FollowRatio
local RESPONSE_SPEED: number = CameraConfig.ResponseSpeed
local BASE_FIELD_OF_VIEW: number = CameraConfig.FieldOfView
local FieldOfViewRange = GameConfig.Display.FieldOfViewRange
local SAFE_VIEWPORT_PADDING: Vector2 = GameConfig.Display.SafeViewportPadding
local ConfiguredMinFieldOfView: number = FieldOfViewRange.X
local ConfiguredMaxFieldOfView: number = FieldOfViewRange.Y
local FieldOfViewRangeIsValid = ConfiguredMinFieldOfView == ConfiguredMinFieldOfView
	and ConfiguredMaxFieldOfView == ConfiguredMaxFieldOfView
	and ConfiguredMinFieldOfView > -math.huge
	and ConfiguredMaxFieldOfView < math.huge
	and ConfiguredMinFieldOfView >= 1
	and ConfiguredMaxFieldOfView <= 120
	and ConfiguredMinFieldOfView < ConfiguredMaxFieldOfView
local MIN_FIELD_OF_VIEW: number = if FieldOfViewRangeIsValid then ConfiguredMinFieldOfView else 40
local MAX_FIELD_OF_VIEW: number = if FieldOfViewRangeIsValid then ConfiguredMaxFieldOfView else 90

local RENDER_STEP_NAME = "SpaceFangCameraController"
local RENDER_PRIORITY = Enum.RenderPriority.Camera.Value + 1

local CameraController = {}

local FangModel: Model? = nil
local BaseFangPosition: Vector3? = nil
local CurrentCameraPosition: Vector3? = nil
local CurrentLookAt: Vector3? = nil
local ControlledCamera: Camera? = nil
local CurrentCameraConnection: RBXScriptConnection? = nil
local Initialized = false
local Enabled = false
local IsBound = false
local CameraDistanceScale = 1
local AdjustedFieldOfView = BASE_FIELD_OF_VIEW

export type WorldBounds = {
	MinX: number,
	MaxX: number,
	MinY: number,
	MaxY: number,
}

local function findFangModel(): Model?
	local stageRoot = Workspace:FindFirstChild("StageRoot")
	if stageRoot == nil then
		Log:Warn("Workspace.StageRootが見つからないため、カメラ制御を開始できません")
		return nil
	end

	local aircrafts = stageRoot:FindFirstChild("Aircrafts")
	if aircrafts == nil then
		Log:Warn("Workspace.StageRoot.Aircraftsが見つからないため、カメラ制御を開始できません")
		return nil
	end

	local candidate = aircrafts:FindFirstChild("FANG")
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

local function calculateTargets(basePosition: Vector3, fangPosition: Vector3): (Vector3, Vector3)
	local displacement = fangPosition - basePosition
	local followOffset = Vector3.new(
		displacement.X * FOLLOW_RATIO.X,
		displacement.Y * FOLLOW_RATIO.Y,
		0
	)

	local adjustedPositionOffset = Vector3.new(
		POSITION_OFFSET.X,
		POSITION_OFFSET.Y,
		POSITION_OFFSET.Z * CameraDistanceScale
	)
	local targetCameraPosition = basePosition + adjustedPositionOffset + followOffset
	local targetLookAt = basePosition + LOOK_AT_OFFSET + followOffset
	return targetCameraPosition, targetLookAt
end

local function applyCamera(camera: Camera): ()
	local cameraPosition = CurrentCameraPosition
	local lookAt = CurrentLookAt
	if cameraPosition == nil or lookAt == nil then
		return
	end

	camera.CameraType = Enum.CameraType.Scriptable
	camera.FieldOfView = AdjustedFieldOfView
	camera.CFrame = CFrame.lookAt(cameraPosition, lookAt)
	camera.Focus = CFrame.new(lookAt)
	ControlledCamera = camera
end

local function synchronizeViewState(fangPosition: Vector3): boolean
	local basePosition = BaseFangPosition
	if basePosition == nil then
		Log:Warn("FANGのカメラ追従基準位置が失われたため、カメラ制御を停止しました")
		Enabled = false
		return false
	end

	local targetCameraPosition, targetLookAt = calculateTargets(basePosition, fangPosition)
	CurrentCameraPosition = targetCameraPosition
	CurrentLookAt = targetLookAt
	return true
end

local function handleCurrentCameraChanged(): ()
	local camera = Workspace.CurrentCamera
	ControlledCamera = camera

	if Enabled and camera ~= nil then
		applyCamera(camera)
	end
end

local function stopForInvalidFang(message: string): ()
	Enabled = false
	Log:Warn(message)
end

local function isFiniteNumber(value: number): boolean
	return value == value and value > -math.huge and value < math.huge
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
		Log:Warn("Display.SafeViewportPaddingが不正なため、安全表示範囲を計算できません")
		return nil
	end

	-- CameraのFOVはFullscreen基準、ViewportSizeはDeviceSafeInsets基準。
	-- 共通座標系のRectからSafeArea端をFullscreenのNDCへ変換する。
	local succeeded, fullscreenRect, deviceSafeRect = pcall(function(): (Rect, Rect)
		return GuiService:GetInsetArea(Enum.ScreenInsets.None),
			GuiService:GetInsetArea(Enum.ScreenInsets.DeviceSafeInsets)
	end)
	if succeeded
		and fullscreenRect.Width > 0
		and fullscreenRect.Height > 0
		and deviceSafeRect.Width > 0
		and deviceSafeRect.Height > 0
	then
		local safeLeft = deviceSafeRect.Min.X + deviceSafeRect.Width * paddingX
		local safeRight = deviceSafeRect.Max.X - deviceSafeRect.Width * paddingX
		local safeTop = deviceSafeRect.Min.Y + deviceSafeRect.Height * paddingY
		local safeBottom = deviceSafeRect.Max.Y - deviceSafeRect.Height * paddingY
		local normalizedLeft = ((safeLeft - fullscreenRect.Min.X) / fullscreenRect.Width) * 2 - 1
		local normalizedRight = ((safeRight - fullscreenRect.Min.X) / fullscreenRect.Width) * 2 - 1
		local normalizedTop = 1 - ((safeTop - fullscreenRect.Min.Y) / fullscreenRect.Height) * 2
		local normalizedBottom = 1 - ((safeBottom - fullscreenRect.Min.Y) / fullscreenRect.Height) * 2

		return fullscreenRect.Width / fullscreenRect.Height,
			normalizedLeft,
			normalizedRight,
			normalizedBottom,
			normalizedTop
	end

	-- Insets APIを利用できない環境ではViewportSizeをFullscreen相当として扱う。
	return viewportSize.X / viewportSize.Y,
		-1 + paddingX * 2,
		1 - paddingX * 2,
		-1 + paddingY * 2,
		1 - paddingY * 2
end

function CameraController.GetSafeAircraftBounds(): WorldBounds?
	local model = FangModel
	local basePosition = BaseFangPosition
	local camera = Workspace.CurrentCamera
	if not Initialized
		or model == nil
		or model.Parent == nil
		or model.PrimaryPart == nil
		or basePosition == nil
		or camera == nil
	then
		return nil
	end

	local aspectRatio, normalizedLeft, normalizedRight, normalizedBottom, normalizedTop =
		getProjectionGeometry(camera)
	if aspectRatio == nil
		or normalizedLeft == nil
		or normalizedRight == nil
		or normalizedBottom == nil
		or normalizedTop == nil
	then
		return nil
	end

	local adjustedPositionOffset = Vector3.new(
		POSITION_OFFSET.X,
		POSITION_OFFSET.Y,
		POSITION_OFFSET.Z * CameraDistanceScale
	)
	local baseCameraCFrame = CFrame.lookAt(
		basePosition + adjustedPositionOffset,
		basePosition + LOOK_AT_OFFSET
	)
	local verticalTangent = math.tan(math.rad(AdjustedFieldOfView) * 0.5)

	local bottomLeft = intersectAircraftPlane(
		baseCameraCFrame,
		basePosition.Z,
		normalizedLeft,
		normalizedBottom,
		aspectRatio,
		verticalTangent
	)
	local topLeft = intersectAircraftPlane(
		baseCameraCFrame,
		basePosition.Z,
		normalizedLeft,
		normalizedTop,
		aspectRatio,
		verticalTangent
	)
	local bottomRight = intersectAircraftPlane(
		baseCameraCFrame,
		basePosition.Z,
		normalizedRight,
		normalizedBottom,
		aspectRatio,
		verticalTangent
	)
	local topRight = intersectAircraftPlane(
		baseCameraCFrame,
		basePosition.Z,
		normalizedRight,
		normalizedTop,
		aspectRatio,
		verticalTangent
	)
	if bottomLeft == nil or topLeft == nil or bottomRight == nil or topRight == nil then
		return nil
	end

	-- Bank中も全体が収まるよう、モデルのBoundingBoxを包む球の半径を余白に使う。
	local modelMargin = (model:GetExtentsSize() * 0.5).Magnitude
	local visibleMinX = math.max(bottomLeft.X, topLeft.X) + modelMargin
	local visibleMaxX = math.min(bottomRight.X, topRight.X) - modelMargin
	local visibleMinY = math.max(bottomLeft.Y, bottomRight.Y) + modelMargin
	local visibleMaxY = math.min(topLeft.Y, topRight.Y) - modelMargin
	local remainingHorizontal = 1 - FOLLOW_RATIO.X
	local remainingVertical = 1 - FOLLOW_RATIO.Y
	if remainingHorizontal <= 0 or remainingVertical <= 0 then
		return nil
	end

	local minX = basePosition.X + (visibleMinX - basePosition.X) / remainingHorizontal
	local maxX = basePosition.X + (visibleMaxX - basePosition.X) / remainingHorizontal
	local minY = basePosition.Y + (visibleMinY - basePosition.Y) / remainingVertical
	local maxY = basePosition.Y + (visibleMaxY - basePosition.Y) / remainingVertical
	if minX >= maxX or minY >= maxY then
		return nil
	end

	return {
		MinX = minX,
		MaxX = maxX,
		MinY = minY,
		MaxY = maxY,
	}
end

local function updateCamera(deltaTime: number): ()
	if not Enabled then
		return
	end

	local model = FangModel
	if model == nil or model.Parent == nil then
		stopForInvalidFang("FANGが削除されたため、カメラ制御を停止しました")
		return
	end

	if model.PrimaryPart == nil then
		stopForInvalidFang("FANGのPrimaryPartが失われたため、カメラ制御を停止しました")
		return
	end

	local basePosition = BaseFangPosition
	if basePosition == nil then
		stopForInvalidFang("FANGのカメラ追従基準位置が失われたため、カメラ制御を停止しました")
		return
	end

	local camera = Workspace.CurrentCamera
	if camera ~= ControlledCamera then
		handleCurrentCameraChanged()
		camera = Workspace.CurrentCamera
	end

	if camera == nil then
		return
	end

	local targetCameraPosition, targetLookAt = calculateTargets(basePosition, model:GetPivot().Position)
	local cameraPosition = CurrentCameraPosition
	local lookAt = CurrentLookAt
	if cameraPosition == nil or lookAt == nil then
		CurrentCameraPosition = targetCameraPosition
		CurrentLookAt = targetLookAt
	else
		local alpha = 1 - math.exp(-RESPONSE_SPEED * deltaTime)
		CurrentCameraPosition = cameraPosition:Lerp(targetCameraPosition, alpha)
		CurrentLookAt = lookAt:Lerp(targetLookAt, alpha)
	end

	applyCamera(camera)
end

function CameraController.Initialize(): ()
	if Initialized then
		return
	end

	local model = findFangModel()
	if model == nil then
		return
	end

	local fangPosition = model:GetPivot().Position
	FangModel = model
	BaseFangPosition = fangPosition
	if not synchronizeViewState(fangPosition) then
		return
	end

	CurrentCameraConnection = Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(
		handleCurrentCameraChanged
	)
	Enabled = true
	Initialized = true
	RunService:BindToRenderStep(RENDER_STEP_NAME, RENDER_PRIORITY, updateCamera)
	IsBound = true
	handleCurrentCameraChanged()

	Log:Debug("レールシューティング用カメラを初期化しました")
end

function CameraController.SetEnabled(enabled: boolean): ()
	if not enabled then
		local wasEnabled = Enabled
		Enabled = false
		if wasEnabled then
			Log:Debug("カメラ制御を無効化しました")
		end
		return
	end

	if Enabled then
		return
	end

	if not Initialized then
		CameraController.Initialize()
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

	if not synchronizeViewState(model:GetPivot().Position) then
		return
	end

	Enabled = true
	handleCurrentCameraChanged()
	Log:Debug("カメラ制御を再有効化しました")
end

function CameraController.IsEnabled(): boolean
	return Enabled
end

function CameraController.SetDisplayAdjustment(distanceScale: number, fieldOfViewOffset: number): boolean
	if not isFiniteNumber(distanceScale) or distanceScale <= 0 or not isFiniteNumber(fieldOfViewOffset) then
		Log:Warn("カメラ表示補正値が不正なため、更新を無視しました")
		return false
	end

	CameraDistanceScale = distanceScale
	AdjustedFieldOfView = math.clamp(
		BASE_FIELD_OF_VIEW + fieldOfViewOffset,
		MIN_FIELD_OF_VIEW,
		MAX_FIELD_OF_VIEW
	)

	local model = FangModel
	if Initialized and model ~= nil and model.Parent ~= nil and model.PrimaryPart ~= nil then
		if not synchronizeViewState(model:GetPivot().Position) then
			return false
		end

		local camera = Workspace.CurrentCamera
		ControlledCamera = camera
		if camera ~= nil then
			applyCamera(camera)
		end
	end

	return true
end

function CameraController.Reset(): ()
	if not Initialized then
		return
	end

	local model = FangModel
	if model == nil or model.Parent == nil or model.PrimaryPart == nil then
		model = findFangModel()
		if model == nil then
			Enabled = false
			return
		end
		FangModel = model
	end

	if not synchronizeViewState(model:GetPivot().Position) then
		return
	end

	local camera = Workspace.CurrentCamera
	ControlledCamera = camera
	if camera ~= nil then
		applyCamera(camera)
	end
end

function CameraController.Destroy(): ()
	if IsBound then
		RunService:UnbindFromRenderStep(RENDER_STEP_NAME)
		IsBound = false
	end

	if CurrentCameraConnection ~= nil then
		CurrentCameraConnection:Disconnect()
		CurrentCameraConnection = nil
	end

	FangModel = nil
	BaseFangPosition = nil
	CurrentCameraPosition = nil
	CurrentLookAt = nil
	ControlledCamera = nil
	Enabled = false
	Initialized = false
	CameraDistanceScale = 1
	AdjustedFieldOfView = BASE_FIELD_OF_VIEW
end

return CameraController
