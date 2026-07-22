--!strict

local RunService = game:GetService("RunService")

local InputService = require(script.Parent.InputService)
local Logger = require(script.Parent.Logger)
local PlayerSpawnController = require(script.Parent.PlayerSpawnController)
local SharedTypes = require(script.Parent.SharedTypes)
local StateMachineModule = require(script.Parent.StateMachine)

type GameState = SharedTypes.GameState
type StateMachine = StateMachineModule.StateMachine
type InputAction = InputService.InputAction
export type InputChangedListener = (moveVector: Vector2, lookVector: Vector2) -> ()
export type ActionChangedListener = (action: InputAction, isPressed: boolean) -> ()
export type LifecycleListener = () -> ()

local Log = Logger.new("InputController")
local ACTIONS: { InputAction } = table.freeze({ "PRIMARY_FIRE", "CONFIRM", "BACK", "PAUSE" })

local InputController = {}

local CurrentStateMachine: StateMachine? = nil
local StateDisconnect: (() -> ())? = nil
local SpawnDisconnect: (() -> ())? = nil
local UpdateConnection: RBXScriptConnection? = nil
local InputChangedListeners: { [number]: InputChangedListener } = {}
local ActionChangedListeners: { [number]: ActionChangedListener } = {}
local InputEnabledListeners: { [number]: LifecycleListener } = {}
local InputDisabledListeners: { [number]: LifecycleListener } = {}
local PreviousMoveVector = Vector2.zero
local PreviousLookVector = Vector2.zero
local PreviousActions: { [InputAction]: boolean } = {}
local NextListenerId = 0
local Initialized = false
local Enabled = false
local Destroyed = false

local function copyListeners<T>(source: { [number]: T }): { T }
	local result: { T } = {}
	for _, listener in source do
		table.insert(result, listener)
	end
	return result
end

local function notifyLifecycle(listeners: { [number]: LifecycleListener }): ()
	for _, listener in copyListeners(listeners) do
		local succeeded, failureReason = pcall(listener)
		if not succeeded then
			Log:Warn("Warning: Input lifecycle listener failed.", failureReason)
		end
	end
end

local function notifyInputChanged(moveVector: Vector2, lookVector: Vector2): ()
	for _, listener in copyListeners(InputChangedListeners) do
		local succeeded, failureReason = pcall(listener, moveVector, lookVector)
		if not succeeded then
			Log:Warn("Warning: InputChanged listener failed.", failureReason)
		end
	end
end

local function notifyActionChanged(action: InputAction, isPressed: boolean): ()
	for _, listener in copyListeners(ActionChangedListeners) do
		local succeeded, failureReason = pcall(listener, action, isPressed)
		if not succeeded then
			Log:Warn("Warning: ActionChanged listener failed.", failureReason)
		end
	end
end

local function publishChanges(): ()
	local moveVector = InputService.GetMoveVector()
	local lookVector = InputService.GetLookVector()
	if moveVector ~= PreviousMoveVector or lookVector ~= PreviousLookVector then
		PreviousMoveVector = moveVector
		PreviousLookVector = lookVector
		notifyInputChanged(moveVector, lookVector)
	end
	for _, action in ACTIONS do
		local pressed = InputService.IsActionPressed(action)
		if PreviousActions[action] ~= pressed then
			PreviousActions[action] = pressed
			notifyActionChanged(action, pressed)
		end
	end
end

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

function InputController.Initialize(stateMachine: StateMachine?): boolean
	if Initialized then
		Log:Warn("Warning: Input is already initialized.")
		return true
	end
	if stateMachine == nil then
		Log:Error("Error: GameState is not initialized.")
		return false
	end
	if not InputService.Initialize() then
		Log:Error("Error: InputService initialization failed.")
		return false
	end

	Destroyed = false
	Initialized = true
	CurrentStateMachine = stateMachine
	StateDisconnect = stateMachine:OnStateChanged(function(state: GameState, _previousState: GameState): ()
		if state == "COMBAT" then
			InputController.Enable()
		else
			InputController.Disable()
		end
	end)
	SpawnDisconnect = PlayerSpawnController.OnPlayerSpawned(function(_aircraft: Model, _aircraftId: any): ()
		InputController.Reset()
	end)
	UpdateConnection = RunService.RenderStepped:Connect(function(deltaTime: number): ()
		InputController.Update(deltaTime)
	end)

	PreviousMoveVector = Vector2.zero
	PreviousLookVector = Vector2.zero
	table.clear(PreviousActions)
	for _, action in ACTIONS do
		PreviousActions[action] = false
	end
	if stateMachine:GetState() == "COMBAT" then
		InputController.Enable()
	else
		InputService.SetEnabled(false)
	end
	Log:Info("Initialize.")
	return true
end

function InputController.Enable(): boolean
	if not Initialized or Destroyed then
		Log:Warn("Warning: Input cannot be enabled before initialization.")
		return false
	end
	if Enabled then
		return true
	end
	Enabled = true
	InputService.SetEnabled(true)
	Log:Info("Enable.")
	notifyLifecycle(InputEnabledListeners)
	return true
end

function InputController.Disable(): boolean
	if not Initialized or Destroyed then
		return false
	end
	if not Enabled then
		return true
	end
	Enabled = false
	InputService.SetEnabled(false)
	publishChanges()
	Log:Info("Disable.")
	notifyLifecycle(InputDisabledListeners)
	return true
end

function InputController.Update(deltaTime: any): boolean
	if not Initialized or Destroyed or not Enabled then
		return false
	end
	if not InputService.Update(deltaTime) then
		return false
	end
	publishChanges()
	return true
end

function InputController.GetMoveVector(): Vector2
	if not Initialized or Destroyed then
		return Vector2.zero
	end
	return InputService.GetMoveVector()
end

function InputController.GetLookVector(): Vector2
	if not Initialized or Destroyed then
		return Vector2.zero
	end
	return InputService.GetLookVector()
end

function InputController.IsActionPressed(action: any): boolean
	if not Initialized or Destroyed then
		return false
	end
	return InputService.IsActionPressed(action)
end

function InputController.Reset(): ()
	if Destroyed then
		return
	end
	InputService.Reset()
	publishChanges()
end

function InputController.IsEnabled(): boolean
	return Initialized and not Destroyed and Enabled
end

function InputController.IsInitialized(): boolean
	return Initialized and not Destroyed
end

function InputController.IsPrimaryFireHeld(): boolean
	return InputController.IsActionPressed("PRIMARY_FIRE")
end

function InputController.SetEnabled(enabled: boolean): ()
	if enabled then
		InputController.Enable()
	else
		InputController.Disable()
	end
end

function InputController.OnInputChanged(listener: InputChangedListener): () -> ()
	return subscribe(InputChangedListeners, listener)
end

function InputController.OnActionChanged(listener: ActionChangedListener): () -> ()
	return subscribe(ActionChangedListeners, listener)
end

function InputController.OnPrimaryFireChanged(listener: (isHeld: boolean) -> ()): () -> ()
	return InputController.OnActionChanged(function(action: InputAction, isPressed: boolean): ()
		if action == "PRIMARY_FIRE" then
			listener(isPressed)
		end
	end)
end

function InputController.OnInputEnabled(listener: LifecycleListener): () -> ()
	return subscribe(InputEnabledListeners, listener)
end

function InputController.OnInputDisabled(listener: LifecycleListener): () -> ()
	return subscribe(InputDisabledListeners, listener)
end

function InputController.GetSnapshot(): { [string]: any }
	return {
		Initialized = Initialized,
		Enabled = Enabled,
		Destroyed = Destroyed,
		MoveVector = InputController.GetMoveVector(),
		LookVector = InputController.GetLookVector(),
		GameState = if CurrentStateMachine ~= nil then CurrentStateMachine:GetState() else nil,
	}
end

function InputController.Destroy(): ()
	if Destroyed then
		return
	end
	Destroyed = true
	Enabled = false
	if UpdateConnection ~= nil then
		UpdateConnection:Disconnect()
		UpdateConnection = nil
	end
	if StateDisconnect ~= nil then
		StateDisconnect()
		StateDisconnect = nil
	end
	if SpawnDisconnect ~= nil then
		SpawnDisconnect()
		SpawnDisconnect = nil
	end
	InputService.Destroy()
	CurrentStateMachine = nil
	Initialized = false
	PreviousMoveVector = Vector2.zero
	PreviousLookVector = Vector2.zero
	table.clear(PreviousActions)
	table.clear(InputChangedListeners)
	table.clear(ActionChangedListeners)
	table.clear(InputEnabledListeners)
	table.clear(InputDisabledListeners)
end

return InputController
