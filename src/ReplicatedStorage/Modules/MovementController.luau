--!strict

local RunService = game:GetService("RunService")

local Logger = require(script.Parent.Logger)
local MovementService = require(script.Parent.MovementService)
local PlayerSpawnController = require(script.Parent.PlayerSpawnController)

type InputProvider = () -> Vector2
type MovementListener = (aircraft: Model) -> ()

local Log = Logger.new("MovementController")

local MovementController = {}

local CurrentInputProvider: InputProvider? = nil
local RenderSteppedConnection: RBXScriptConnection? = nil
local PlayerSpawnedDisconnect: (() -> ())? = nil
local GameplayReadyDisconnect: (() -> ())? = nil
local MovementEnabledListeners: { [number]: MovementListener } = {}
local MovementDisabledListeners: { [number]: MovementListener } = {}
local NextListenerId = 0
local IsInitialized = false
local IsEnabled = false
local LifecycleState = "Waiting"

local function notifyListeners(listenersById: { [number]: MovementListener }, aircraft: Model): ()
	local listeners: { MovementListener } = {}
	for _, listener in listenersById do
		table.insert(listeners, listener)
	end
	for _, listener in listeners do
		local succeeded, failureReason = pcall(listener, aircraft)
		if not succeeded then
			Log:Warn("Warning: Movement listener failed.", failureReason)
		end
	end
end

local function subscribe(listeners: { [number]: MovementListener }, listener: MovementListener): () -> ()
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

function MovementController.Initialize(inputProvider: InputProvider?): boolean
	if IsInitialized then
		Log:Warn("Warning: Movement is already initialized.")
		return true
	end
	if inputProvider == nil then
		Log:Warn("Warning: Movement input provider is unavailable.")
		return false
	end
	if not MovementService.Initialize() then
		Log:Error("Movement initialization failed: MovementService is unavailable.")
		return false
	end

	CurrentInputProvider = inputProvider
	PlayerSpawnedDisconnect = PlayerSpawnController.OnPlayerSpawned(function(aircraft: Model): ()
		MovementController.Disable()
		if not MovementController.SetControlledAircraft(aircraft) then
			Log:Error("PlayerSpawned aircraft could not be controlled.")
		end
	end)
	GameplayReadyDisconnect = PlayerSpawnController.OnGameplayReady(function(aircraft: Model): ()
		if MovementService.GetControlledAircraft() ~= aircraft
			and not MovementController.SetControlledAircraft(aircraft)
		then
			return
		end
		MovementController.Enable()
	end)
	RenderSteppedConnection = RunService.RenderStepped:Connect(function(deltaTime: number): ()
		MovementController.Update(deltaTime)
	end)
	IsInitialized = true
	LifecycleState = "Waiting"

	local currentAircraft = PlayerSpawnController.GetCurrentAircraft()
	if currentAircraft ~= nil then
		MovementController.SetControlledAircraft(currentAircraft)
	end
	Log:Info("Movement Initialized.")
	return true
end

function MovementController.SetControlledAircraft(aircraft: any): boolean
	if not IsInitialized then
		Log:Warn("Warning: Movement is not initialized.")
		return false
	end
	MovementController.Disable()
	if not MovementService.SetControlledAircraft(aircraft) then
		LifecycleState = "Waiting"
		return false
	end
	LifecycleState = "Ready"
	return true
end

function MovementController.SetInputVector(inputVector: any): boolean
	if not IsInitialized then
		return false
	end
	return MovementService.SetInputVector(inputVector)
end

function MovementController.Update(deltaTime: any): boolean
	if not IsInitialized or not IsEnabled then
		return false
	end
	local inputProvider = CurrentInputProvider
	if inputProvider == nil then
		MovementController.Disable()
		return false
	end
	local succeeded, inputVector = pcall(inputProvider)
	if not succeeded or not MovementService.SetInputVector(inputVector) then
		Log:Warn("Warning: Movement input provider returned invalid input.")
		MovementController.Disable()
		return false
	end
	if not MovementService.Update(deltaTime) then
		if MovementService.GetControlledAircraft() == nil then
			MovementController.Disable()
		end
		return false
	end
	return true
end

function MovementController.Enable(): boolean
	if not IsInitialized then
		Log:Warn("Warning: Movement is not initialized.")
		return false
	end
	if IsEnabled then
		return true
	end
	local aircraft = MovementService.GetControlledAircraft()
	if aircraft == nil then
		Log:Warn("Warning: Movement cannot be enabled without a spawned aircraft.")
		return false
	end
	IsEnabled = true
	LifecycleState = "Moving"
	notifyListeners(MovementEnabledListeners, aircraft)
	Log:Info("Movement Enabled.")
	return true
end

function MovementController.Disable(): boolean
	local wasEnabled = IsEnabled
	IsEnabled = false
	MovementService.Stop()
	local aircraft = MovementService.GetControlledAircraft()
	if IsInitialized and aircraft ~= nil then
		LifecycleState = "Disabled"
		if wasEnabled then
			notifyListeners(MovementDisabledListeners, aircraft)
			Log:Info("Movement Disabled.")
		end
	elseif IsInitialized then
		LifecycleState = "Waiting"
	end
	return wasEnabled
end

function MovementController.GetCurrentVelocity(): Vector2
	return MovementService.GetCurrentVelocity()
end

function MovementController.GetInputVector(): Vector2
	return MovementService.GetInputVector()
end

function MovementController.SetBounds(bounds: any): boolean
	if not IsInitialized then
		return false
	end
	return MovementService.SetBounds(bounds)
end

function MovementController.Reset(): boolean
	MovementService.Stop()
	return MovementService.Reset()
end

function MovementController.IsEnabled(): boolean
	return IsEnabled
end

function MovementController.IsInitialized(): boolean
	return IsInitialized
end

function MovementController.OnMovementEnabled(listener: MovementListener): () -> ()
	return subscribe(MovementEnabledListeners, listener)
end

function MovementController.OnMovementDisabled(listener: MovementListener): () -> ()
	return subscribe(MovementDisabledListeners, listener)
end

function MovementController.GetSnapshot(): { [string]: any }
	local aircraft = MovementService.GetControlledAircraft()
	return {
		Initialized = IsInitialized,
		Enabled = IsEnabled,
		LifecycleState = LifecycleState,
		AircraftId = if aircraft ~= nil then aircraft:GetAttribute("AircraftId") else nil,
		Velocity = MovementService.GetCurrentVelocity(),
	}
end

function MovementController.Destroy(): ()
	MovementController.Disable()
	if RenderSteppedConnection ~= nil then
		RenderSteppedConnection:Disconnect()
	end
	if PlayerSpawnedDisconnect ~= nil then
		PlayerSpawnedDisconnect()
	end
	if GameplayReadyDisconnect ~= nil then
		GameplayReadyDisconnect()
	end
	RenderSteppedConnection = nil
	PlayerSpawnedDisconnect = nil
	GameplayReadyDisconnect = nil
	CurrentInputProvider = nil
	table.clear(MovementEnabledListeners)
	table.clear(MovementDisabledListeners)
	MovementService.Destroy()
	IsInitialized = false
	IsEnabled = false
	LifecycleState = "Destroyed"
end

return MovementController
