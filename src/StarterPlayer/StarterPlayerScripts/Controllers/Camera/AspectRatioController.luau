--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Modules = ReplicatedStorage.Modules

local GameConfig = require(Modules.GameConfig)
local Logger = require(Modules.Logger)
local AircraftController = require(script.Parent.Parent.Aircraft.AircraftController)
local CameraController = require(script.Parent.CameraController)

local Log = Logger.new("AspectRatioController")

type CategoryConfig = {
	Name: string,
	MinAspectRatio: number,
	HorizontalBoundsScale: number,
	VerticalBoundsScale: number,
	CameraDistanceScale: number,
	FieldOfViewOffset: number,
}

type DisplayAdjustment = {
	CategoryName: string,
	HorizontalBoundsScale: number,
	VerticalBoundsScale: number,
	CameraDistanceScale: number,
	FieldOfViewOffset: number,
}

local DisplayConfig = GameConfig.Display
local Categories: { CategoryConfig } = DisplayConfig.Categories
local ReferenceAspectRatio: number = DisplayConfig.ReferenceAspectRatio
local MinimumViewportSize: Vector2 = DisplayConfig.MinimumViewportSize
local FieldOfViewRange: Vector2 = DisplayConfig.FieldOfViewRange
local BaseFieldOfView: number = GameConfig.Camera.FieldOfView
local BaseBounds = GameConfig.AircraftMovement.Bounds

local FALLBACK_ASPECT_RATIO = 16 / 9
local FALLBACK_ADJUSTMENT: DisplayAdjustment = {
	CategoryName = "Fallback",
	HorizontalBoundsScale = 1,
	VerticalBoundsScale = 1,
	CameraDistanceScale = 1,
	FieldOfViewOffset = 0,
}

local AspectRatioController = {}

local CurrentAspectRatio = FALLBACK_ASPECT_RATIO
local CurrentAdjustment = FALLBACK_ADJUSTMENT
local ViewportSizeConnection: RBXScriptConnection? = nil
local CurrentCameraConnection: RBXScriptConnection? = nil
local ConfigurationIsValid = false
local Initialized = false
local RecalculateScheduled = false

local function isFiniteNumber(value: number): boolean
	return value == value and value > -math.huge and value < math.huge
end

local function isFinitePositive(value: number): boolean
	return isFiniteNumber(value) and value > 0
end

local function validateConfiguration(): boolean
	if not isFinitePositive(ReferenceAspectRatio) then
		Log:Warn("Display.ReferenceAspectRatioは有限の正数で指定してください。安全な既定値を使用します")
		return false
	end

	if not isFinitePositive(MinimumViewportSize.X) or not isFinitePositive(MinimumViewportSize.Y) then
		Log:Warn("Display.MinimumViewportSizeの各成分は有限の正数で指定してください。安全な既定値を使用します")
		return false
	end

	if not isFiniteNumber(FieldOfViewRange.X)
		or not isFiniteNumber(FieldOfViewRange.Y)
		or FieldOfViewRange.X < 1
		or FieldOfViewRange.Y > 120
		or FieldOfViewRange.X >= FieldOfViewRange.Y
		or not isFiniteNumber(BaseFieldOfView)
	then
		Log:Warn("Display.FieldOfViewRangeが不正です。安全な既定値を使用します")
		return false
	end

	if #Categories == 0 then
		Log:Warn("Display.Categoriesが空です。安全な既定値を使用します")
		return false
	end

	local previousThreshold = math.huge
	for index, category in Categories do
		if category.Name == "" then
			Log:Warn(`Display.Categories[{index}].Nameが空です。安全な既定値を使用します`)
			return false
		end

		if not isFiniteNumber(category.MinAspectRatio)
			or category.MinAspectRatio < 0
			or category.MinAspectRatio >= previousThreshold
		then
			Log:Warn("Display.CategoriesのMinAspectRatioは非負かつ降順で指定してください。安全な既定値を使用します")
			return false
		end

		if not isFinitePositive(category.HorizontalBoundsScale)
			or not isFinitePositive(category.VerticalBoundsScale)
			or not isFinitePositive(category.CameraDistanceScale)
		then
			Log:Warn(`Display.Categories[{index}]のScaleは有限の正数で指定してください。安全な既定値を使用します`)
			return false
		end

		if not isFiniteNumber(category.FieldOfViewOffset) then
			Log:Warn(`Display.Categories[{index}].FieldOfViewOffsetが不正です。安全な既定値を使用します`)
			return false
		end

		local adjustedFieldOfView = BaseFieldOfView + category.FieldOfViewOffset
		if adjustedFieldOfView < FieldOfViewRange.X or adjustedFieldOfView > FieldOfViewRange.Y then
			Log:Warn(`Display.Categories[{index}]の補正後FieldOfViewが有効範囲外です。安全な既定値を使用します`)
			return false
		end

		previousThreshold = category.MinAspectRatio
	end

	if Categories[#Categories].MinAspectRatio ~= 0 then
		Log:Warn("Display.Categoriesの最終閾値は0にしてください。安全な既定値を使用します")
		return false
	end

	return true
end

local function selectAdjustment(aspectRatio: number): DisplayAdjustment
	if not ConfigurationIsValid then
		return FALLBACK_ADJUSTMENT
	end

	for _, category in Categories do
		if aspectRatio >= category.MinAspectRatio then
			return {
				CategoryName = category.Name,
				HorizontalBoundsScale = category.HorizontalBoundsScale,
				VerticalBoundsScale = category.VerticalBoundsScale,
				CameraDistanceScale = category.CameraDistanceScale,
				FieldOfViewOffset = category.FieldOfViewOffset,
			}
		end
	end

	return FALLBACK_ADJUSTMENT
end

local function applyAdjustment(adjustment: DisplayAdjustment): ()
	CameraController.SetDisplayAdjustment(
		adjustment.CameraDistanceScale,
		adjustment.FieldOfViewOffset
	)

	local centerX = (BaseBounds.MinX + BaseBounds.MaxX) * 0.5
	local centerY = (BaseBounds.MinY + BaseBounds.MaxY) * 0.5
	local scaledHalfWidth = (BaseBounds.MaxX - BaseBounds.MinX)
		* 0.5
		* adjustment.HorizontalBoundsScale
	local scaledHalfHeight = (BaseBounds.MaxY - BaseBounds.MinY)
		* 0.5
		* adjustment.VerticalBoundsScale
	local minX = centerX - scaledHalfWidth
	local maxX = centerX + scaledHalfWidth
	local minY = centerY - scaledHalfHeight
	local maxY = centerY + scaledHalfHeight

	local visibleBounds = CameraController.GetSafeAircraftBounds()
	if visibleBounds ~= nil then
		minX = math.max(minX, visibleBounds.MinX)
		maxX = math.min(maxX, visibleBounds.MaxX)
		minY = math.max(minY, visibleBounds.MinY)
		maxY = math.min(maxY, visibleBounds.MaxY)
	end

	if AircraftController.SetEffectiveBounds(minX, maxX, minY, maxY) then
		-- 新しいBoundsへの即時Clamp後、Cameraの補間状態も同じFANG位置へ同期する。
		CameraController.Reset()
	else
		Log:Warn("Camera表示範囲と可動域の交差を適用できませんでした")
	end
	CurrentAdjustment = adjustment
end

function AspectRatioController.Recalculate(): ()
	local camera = Workspace.CurrentCamera
	if camera == nil then
		return
	end

	local viewportSize = camera.ViewportSize
	local minimumViewportSize = if ConfigurationIsValid then MinimumViewportSize else Vector2.one
	if viewportSize.X < minimumViewportSize.X or viewportSize.Y < minimumViewportSize.Y then
		return
	end

	local aspectRatio = viewportSize.X / viewportSize.Y
	if not isFinitePositive(aspectRatio) then
		return
	end

	local adjustment = selectAdjustment(aspectRatio)
	CurrentAspectRatio = aspectRatio
	applyAdjustment(adjustment)
end

local function scheduleRecalculate(): ()
	if RecalculateScheduled then
		return
	end

	RecalculateScheduled = true
	task.defer(function(): ()
		RunService.RenderStepped:Wait()
		RecalculateScheduled = false
		if Initialized then
			AspectRatioController.Recalculate()
		end
	end)
end

local function observeCurrentCamera(): ()
	if ViewportSizeConnection ~= nil then
		ViewportSizeConnection:Disconnect()
		ViewportSizeConnection = nil
	end

	local camera = Workspace.CurrentCamera
	if camera == nil then
		return
	end

	ViewportSizeConnection = camera:GetPropertyChangedSignal("ViewportSize"):Connect(scheduleRecalculate)
	AspectRatioController.Recalculate()
	scheduleRecalculate()
end

function AspectRatioController.Initialize(): ()
	if Initialized then
		return
	end

	ConfigurationIsValid = validateConfiguration()
	if ConfigurationIsValid then
		CurrentAspectRatio = ReferenceAspectRatio
	else
		CurrentAspectRatio = FALLBACK_ASPECT_RATIO
	end

	CurrentCameraConnection = Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(
		observeCurrentCamera
	)
	Initialized = true
	observeCurrentCamera()

	Log:Debug("画面比率補正を初期化しました")
end

function AspectRatioController.GetAspectRatio(): number
	return CurrentAspectRatio
end

function AspectRatioController.GetAspectCategory(): string
	return CurrentAdjustment.CategoryName
end

function AspectRatioController.GetHorizontalBoundsScale(): number
	return CurrentAdjustment.HorizontalBoundsScale
end

function AspectRatioController.GetVerticalBoundsScale(): number
	return CurrentAdjustment.VerticalBoundsScale
end

function AspectRatioController.GetCameraDistanceScale(): number
	return CurrentAdjustment.CameraDistanceScale
end

function AspectRatioController.GetFieldOfViewOffset(): number
	return CurrentAdjustment.FieldOfViewOffset
end

function AspectRatioController.Destroy(): ()
	if ViewportSizeConnection ~= nil then
		ViewportSizeConnection:Disconnect()
		ViewportSizeConnection = nil
	end

	if CurrentCameraConnection ~= nil then
		CurrentCameraConnection:Disconnect()
		CurrentCameraConnection = nil
	end

	CurrentAspectRatio = FALLBACK_ASPECT_RATIO
	CurrentAdjustment = FALLBACK_ADJUSTMENT
	ConfigurationIsValid = false
	Initialized = false
	RecalculateScheduled = false
end

return AspectRatioController
