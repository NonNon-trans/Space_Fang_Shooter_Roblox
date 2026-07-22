--!strict

local RunService = game:GetService("RunService")

local CameraService = require(script.Parent.CameraService)
local Logger = require(script.Parent.Logger)
local PlayerSpawnController = require(script.Parent.PlayerSpawnController)
local RollController = require(script.Parent.RollController)

type CameraListener = (target: Model) -> ()
export type WorldBounds = CameraService.WorldBounds

local Log = Logger.new("CameraController")
local RENDER_STEP_NAME = "SpaceFangCameraSystem"
local RENDER_PRIORITY = Enum.RenderPriority.Camera.Value + 1

local CameraController = {}

local PlayerSpawnedDisconnect: (() -> ())? = nil
local RollUpdatedDisconnect: (() -> ())? = nil
local CameraEnabledListeners: { [number]: CameraListener } = {}
local CameraDisabledListeners: { [number]: CameraListener } = {}
local NextListenerId = 0
local IsInitialized = false
local IsEnabled = false
local IsBound = false
local LifecycleState = "Waiting"

local function notify(listenersById: { [number]: CameraListener }, target: Model): ()
	local listeners: { CameraListener } = {}
	for _, listener in listenersById do
		table.insert(listeners, listener)
	end
	for _, listener in listeners do
		local succeeded, failureReason = pcall(listener, target)
		if not succeeded then
			Log:Warn("Warning: Camera listener failed.", failureReason)
		end
	end
end

local function subscribe(listeners: { [number]: CameraListener }, listener: CameraListener): () -> ()
	NextListenerId += 1
	local listenerId = NextListenerId
	local connected = true
	listeners[listenerId] = listener
	return function(): ()
		if connected then
			connected = false
			listeners[listenerId] = nil
		end
	end
end

function CameraController.Initialize(): boolean
	if IsInitialized then
		Log:Warn("Warning: Camera is already initialized.")
		return true
	end
	if not CameraService.Initialize() then
		Log:Error("Camera initialization failed: CameraService is unavailable.")
		return false
	end

	PlayerSpawnedDisconnect = PlayerSpawnController.OnPlayerSpawned(function(target: Model): ()
		if not CameraController.SetFollowTarget(target) then
			Log:Error("PlayerSpawned aircraft could not be followed.")
			return
		end
		CameraController.Enable()
	end)
	RollUpdatedDisconnect = RollController.OnRollUpdated(function(rollAngle: number): ()
		CameraService.SetRollAngle(rollAngle)
	end)
	RunService:BindToRenderStep(RENDER_STEP_NAME, RENDER_PRIORITY, function(deltaTime: number): ()
		CameraController.Update(deltaTime)
	end)
	IsBound = true
	IsInitialized = true
	LifecycleState = "Waiting"

	local currentTarget = PlayerSpawnController.GetCurrentAircraft()
	if currentTarget ~= nil then
		CameraController.SetFollowTarget(currentTarget)
		CameraController.Enable()
	end
	Log:Info("Initialize.")
	return true
end

function CameraController.SetFollowTarget(target: any): boolean
	if not IsInitialized then
		Log:Warn("Warning: Camera is not initialized.")
		return false
	end
	CameraController.Disable()
	if not CameraService.SetFollowTarget(target) then
		LifecycleState = "Waiting"
		return false
	end
	CameraService.SetRollAngle(RollController.GetCurrentRollAngle())
	LifecycleState = "Ready"
	return true
end

function CameraController.SetOffset(offset: any): boolean
	if not IsInitialized then
		return false
	end
	return CameraService.SetOffset(offset)
end

function CameraController.Update(deltaTime: any): boolean
	if not IsInitialized or not IsEnabled then
		return false
	end
	if not CameraService.SetRollAngle(RollController.GetCurrentRollAngle()) then
		return false
	end
	if not CameraService.Update(deltaTime) then
		if CameraService.GetFollowTarget() == nil then
			CameraController.Disable()
		end
		return false
	end
	LifecycleState = "Following"
	return true
end

function CameraController.Enable(): boolean
	if not IsInitialized then
		Log:Warn("Warning: Camera is not initialized.")
		return false
	end
	if IsEnabled then
		return true
	end
	local target = CameraService.GetFollowTarget()
	if target == nil then
		Log:Warn("Warning: Camera cannot be enabled without a follow target.")
		return false
	end
	if not CameraService.HasCurrentCamera() then
		Log:Warn("Warning: Workspace.CurrentCamera is unavailable.")
		return false
	end
	IsEnabled = true
	LifecycleState = "Following"
	CameraService.Reset()
	notify(CameraEnabledListeners, target)
	Log:Info("Camera Enabled.")
	return true
end

function CameraController.Disable(): boolean
	local wasEnabled = IsEnabled
	IsEnabled = false
	if IsInitialized then
		LifecycleState = if CameraService.GetFollowTarget() == nil then "Waiting" else "Disabled"
	end
	local target = CameraService.GetFollowTarget()
	if wasEnabled and target ~= nil then
		notify(CameraDisabledListeners, target)
		Log:Info("Camera Disabled.")
	end
	return wasEnabled
end

function CameraController.GetCurrentCameraCFrame(): CFrame?
	return CameraService.GetCurrentCameraCFrame()
end

function CameraController.Reset(): boolean
	if not IsInitialized then
		return false
	end
	return CameraService.Reset()
end

function CameraController.IsEnabled(): boolean
	return IsEnabled
end

function CameraController.IsInitialized(): boolean
	return IsInitialized
end

function CameraController.SetDisplayAdjustment(distanceScale: any, fieldOfViewOffset: any): boolean
	if not IsInitialized then
		return false
	end
	return CameraService.SetDisplayAdjustment(distanceScale, fieldOfViewOffset)
end

function CameraController.GetSafeAircraftBounds(): CameraService.WorldBounds?
	return CameraService.GetSafeAircraftBounds()
end

function CameraController.OnCameraEnabled(listener: CameraListener): () -> ()
	return subscribe(CameraEnabledListeners, listener)
end

function CameraController.OnCameraDisabled(listener: CameraListener): () -> ()
	return subscribe(CameraDisabledListeners, listener)
end

function CameraController.GetSnapshot(): { [string]: any }
	local target = CameraService.GetFollowTarget()
	return {
		Initialized = IsInitialized,
		Enabled = IsEnabled,
		LifecycleState = LifecycleState,
		Target = target,
		CameraCFrame = CameraService.GetCurrentCameraCFrame(),
	}
end

function CameraController.Destroy(): ()
	CameraController.Disable()
	if IsBound then
		RunService:UnbindFromRenderStep(RENDER_STEP_NAME)
	end
	if PlayerSpawnedDisconnect ~= nil then
		PlayerSpawnedDisconnect()
	end
	if RollUpdatedDisconnect ~= nil then
		RollUpdatedDisconnect()
	end
	IsBound = false
	PlayerSpawnedDisconnect = nil
	RollUpdatedDisconnect = nil
	table.clear(CameraEnabledListeners)
	table.clear(CameraDisabledListeners)
	CameraService.Destroy()
	IsInitialized = false
	IsEnabled = false
	LifecycleState = "Destroyed"
end

return CameraController
