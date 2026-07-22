--!strict

local RunService = game:GetService("RunService")

local Logger = require(script.Parent.Logger)
local MovementController = require(script.Parent.MovementController)
local MovementService = require(script.Parent.MovementService)
local RollService = require(script.Parent.RollService)

type RollUpdatedListener = (rollAngle: number, aircraft: Model) -> ()
type RollResetListener = (aircraft: Model) -> ()

local Log = Logger.new("RollController")

local RollController = {}

local RenderSteppedConnection: RBXScriptConnection? = nil
local MovementEnabledDisconnect: (() -> ())? = nil
local MovementDisabledDisconnect: (() -> ())? = nil
local RollUpdatedListeners: { [number]: RollUpdatedListener } = {}
local RollResetListeners: { [number]: RollResetListener } = {}
local NextListenerId = 0
local IsInitialized = false
local IsEnabled = false
local LifecycleState = "Waiting"

local function subscribe<T>(listeners: { [number]: T }, listener: T): () -> ()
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

local function notifyUpdated(angle: number, aircraft: Model): ()
	local listeners: { RollUpdatedListener } = {}
	for _, listener in RollUpdatedListeners do
		table.insert(listeners, listener)
	end
	for _, listener in listeners do
		local succeeded, failureReason = pcall(listener, angle, aircraft)
		if not succeeded then
			Log:Warn("Warning: RollUpdated listener failed.", failureReason)
		end
	end
end

local function notifyReset(aircraft: Model): ()
	local listeners: { RollResetListener } = {}
	for _, listener in RollResetListeners do
		table.insert(listeners, listener)
	end
	for _, listener in listeners do
		local succeeded, failureReason = pcall(listener, aircraft)
		if not succeeded then
			Log:Warn("Warning: RollReset listener failed.", failureReason)
		end
	end
end

function RollController.Initialize(): boolean
	if IsInitialized then
		Log:Warn("Warning: Roll is already initialized.")
		return true
	end
	if not MovementController.IsInitialized() then
		Log:Warn("Warning: Movement is not initialized.")
		return false
	end
	if not RollService.Initialize() then
		Log:Error("Roll initialization failed: RollService is unavailable.")
		return false
	end

	MovementEnabledDisconnect = MovementController.OnMovementEnabled(function(aircraft: Model): ()
		if not RollController.SetControlledAircraft(aircraft) then
			Log:Error("Movement aircraft could not be handed to RollService.")
			return
		end
		RollController.Enable()
	end)
	MovementDisabledDisconnect = MovementController.OnMovementDisabled(function(): ()
		RollController.Disable()
		RollController.Reset()
	end)
	RenderSteppedConnection = RunService.RenderStepped:Connect(function(deltaTime: number): ()
		RollController.Update(deltaTime)
	end)
	IsInitialized = true
	LifecycleState = "Waiting"

	local controlledAircraft = MovementService.GetControlledAircraft()
	if controlledAircraft ~= nil then
		RollController.SetControlledAircraft(controlledAircraft)
		if MovementController.IsEnabled() then
			RollController.Enable()
		end
	end
	Log:Info("Initialize.")
	return true
end

function RollController.SetControlledAircraft(aircraft: any): boolean
	if not IsInitialized then
		Log:Warn("Warning: Roll is not initialized.")
		return false
	end
	RollController.Disable()
	if not RollService.SetControlledAircraft(aircraft) then
		LifecycleState = "Waiting"
		return false
	end
	LifecycleState = "Ready"
	return true
end

function RollController.SetInputVector(inputVector: any): boolean
	if not IsInitialized then
		return false
	end
	return RollService.SetInputVector(inputVector)
end

function RollController.Update(deltaTime: any): boolean
	if not IsInitialized or not IsEnabled then
		return false
	end
	if not RollService.SetInputVector(MovementController.GetInputVector()) then
		RollController.Disable()
		return false
	end
	local previousAngle = RollService.GetCurrentRollAngle()
	if not RollService.Update(deltaTime) then
		if RollService.GetControlledAircraft() == nil then
			RollController.Disable()
		end
		return false
	end
	local currentAngle = RollService.GetCurrentRollAngle()
	LifecycleState = if math.abs(RollService.GetTargetRollAngle()) > 0 then "Rolling" else "Returning"
	local aircraft = RollService.GetControlledAircraft()
	if aircraft ~= nil and currentAngle ~= previousAngle then
		notifyUpdated(currentAngle, aircraft)
	end
	return true
end

function RollController.Enable(): boolean
	if not IsInitialized then
		Log:Warn("Warning: Roll is not initialized.")
		return false
	end
	if IsEnabled then
		return true
	end
	if RollService.GetControlledAircraft() == nil then
		Log:Warn("Warning: Roll cannot be enabled without a controlled aircraft.")
		return false
	end
	IsEnabled = true
	LifecycleState = "Rolling"
	Log:Info("Roll Enabled.")
	return true
end

function RollController.Disable(): boolean
	local wasEnabled = IsEnabled
	IsEnabled = false
	if IsInitialized then
		LifecycleState = "Disabled"
	end
	if wasEnabled then
		Log:Info("Roll Disabled.")
	end
	return wasEnabled
end

function RollController.GetCurrentRollAngle(): number
	return RollService.GetCurrentRollAngle()
end

function RollController.Reset(): boolean
	local reset = RollService.Reset()
	if not reset then
		return false
	end
	local aircraft = RollService.GetControlledAircraft()
	if aircraft ~= nil then
		notifyReset(aircraft)
	end
	LifecycleState = if IsEnabled then "Returning" else "Disabled"
	return true
end

function RollController.IsEnabled(): boolean
	return IsEnabled
end

function RollController.IsInitialized(): boolean
	return IsInitialized
end

function RollController.OnRollUpdated(listener: RollUpdatedListener): () -> ()
	return subscribe(RollUpdatedListeners, listener)
end

function RollController.OnRollReset(listener: RollResetListener): () -> ()
	return subscribe(RollResetListeners, listener)
end

function RollController.GetSnapshot(): { [string]: any }
	return {
		Initialized = IsInitialized,
		Enabled = IsEnabled,
		LifecycleState = LifecycleState,
		CurrentRollAngle = RollService.GetCurrentRollAngle(),
		TargetRollAngle = RollService.GetTargetRollAngle(),
	}
end

function RollController.Destroy(): ()
	RollController.Disable()
	if RenderSteppedConnection ~= nil then
		RenderSteppedConnection:Disconnect()
	end
	if MovementEnabledDisconnect ~= nil then
		MovementEnabledDisconnect()
	end
	if MovementDisabledDisconnect ~= nil then
		MovementDisabledDisconnect()
	end
	RenderSteppedConnection = nil
	MovementEnabledDisconnect = nil
	MovementDisabledDisconnect = nil
	table.clear(RollUpdatedListeners)
	table.clear(RollResetListeners)
	RollService.Destroy()
	IsInitialized = false
	IsEnabled = false
	LifecycleState = "Destroyed"
end

return RollController
