--!strict

local RunService = game:GetService("RunService")

local DamageController = require(script.Parent.DamageController)
local DamageService = require(script.Parent.DamageService)
local DestructionService = require(script.Parent.DestructionService)
local Logger = require(script.Parent.Logger)
local SharedTypes = require(script.Parent.SharedTypes)
local StateMachineModule = require(script.Parent.StateMachine)

type GameState = SharedTypes.GameState
type StateMachine = StateMachineModule.StateMachine
type DamageResult = DamageService.DamageResult
type DestroyResult = DestructionService.DestroyResult
export type DestroyCompletedListener = (result: DestroyResult) -> ()
export type LifecycleListener = () -> ()

local Log = Logger.new("DestructionController")

local DestructionController = {}

local DestroyRequestedDisconnect: (() -> ())? = nil
local StateDisconnect: (() -> ())? = nil
local ServiceCompletedDisconnect: (() -> ())? = nil
local UpdateConnection: RBXScriptConnection? = nil
local CompletedListeners: { [number]: DestroyCompletedListener } = {}
local EnabledListeners: { [number]: LifecycleListener } = {}
local DisabledListeners: { [number]: LifecycleListener } = {}
local NextListenerId = 0
local Initialized = false
local Enabled = false
local Destroyed = false
local DidLogCompleted = false

local function notify<T>(listeners: { [number]: T }, ...: any): ()
	local snapshot: { T } = {}
	for _, listener in listeners do
		table.insert(snapshot, listener)
	end
	for _, listener in snapshot do
		local succeeded, failureReason = pcall(listener :: any, ...)
		if not succeeded then
			Log:Warn("Warning: Destruction listener failed.", failureReason)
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

function DestructionController.Initialize(stateMachine: StateMachine?): boolean
	if Initialized then
		Log:Warn("Warning: Destruction System is already initialized.")
		return true
	end
	if stateMachine == nil then
		Log:Error("Error: GameState is not initialized.")
		return false
	end
	if not DamageController.IsInitialized() then
		Log:Error("Error: DamageController is not initialized.")
		return false
	end
	if not DestructionService.Initialize() then
		Log:Error("Error: DestructionService initialization failed.")
		return false
	end

	Initialized = true
	Destroyed = false
	DestroyRequestedDisconnect = DamageController.OnDestroyRequested(
		function(target: Instance, damageResult: DamageResult): ()
			DestructionController.DestroyTarget(target, damageResult)
		end
	)
	StateDisconnect = stateMachine:OnStateChanged(function(state: GameState, _previousState: GameState): ()
		if state == "COMBAT" then
			DestructionController.Enable()
		else
			DestructionController.Disable()
		end
	end)
	ServiceCompletedDisconnect = DestructionService.OnDestroyCompleted(function(result: DestroyResult): ()
		if not DidLogCompleted then
			DidLogCompleted = true
			Log:Debug("DestroyCompleted.", "Target:", result.Target:GetFullName())
		end
		notify(CompletedListeners, result)
	end)
	UpdateConnection = RunService.RenderStepped:Connect(function(deltaTime: number): ()
		DestructionController.Update(deltaTime)
	end)
	if stateMachine:GetState() == "COMBAT" then
		DestructionController.Enable()
	end
	Log:Info("Initialize.")
	return true
end

function DestructionController.Enable(): boolean
	if not Initialized or Destroyed then
		return false
	end
	if Enabled then
		return true
	end
	Enabled = true
	DestructionService.SetEnabled(true)
	notify(EnabledListeners)
	return true
end

function DestructionController.Disable(): boolean
	if not Initialized or Destroyed then
		return false
	end
	if not Enabled then
		return true
	end
	Enabled = false
	DestructionService.SetEnabled(false)
	notify(DisabledListeners)
	return true
end

function DestructionController.Update(deltaTime: any): boolean
	if not Initialized or Destroyed or not Enabled then
		return false
	end
	return DestructionService.Update(deltaTime)
end

function DestructionController.DestroyTarget(target: any, damageResult: DamageResult?): DestroyResult?
	if not Initialized or Destroyed or not Enabled then
		return nil
	end
	local request = DestructionService.CreateDestroyRequest(target, damageResult)
	if request == nil then
		return nil
	end
	return DestructionService.DestroyTarget(request)
end

function DestructionController.IsDestroyed(target: any): boolean
	if not Initialized or Destroyed then
		return false
	end
	return DestructionService.IsDestroyed(target)
end

function DestructionController.GetDestroyResult(target: any): DestroyResult?
	if not Initialized or Destroyed then
		return nil
	end
	return DestructionService.GetDestroyResult(target)
end

function DestructionController.Reset(): ()
	if not Initialized or Destroyed then
		return
	end
	DestructionService.Reset()
end

function DestructionController.OnDestroyCompleted(listener: DestroyCompletedListener): () -> ()
	return subscribe(CompletedListeners, listener)
end

function DestructionController.OnDestructionSystemEnabled(listener: LifecycleListener): () -> ()
	return subscribe(EnabledListeners, listener)
end

function DestructionController.OnDestructionSystemDisabled(listener: LifecycleListener): () -> ()
	return subscribe(DisabledListeners, listener)
end

function DestructionController.IsInitialized(): boolean
	return Initialized and not Destroyed
end

function DestructionController.Destroy(): ()
	if Destroyed then
		return
	end
	Destroyed = true
	Enabled = false
	for _, disconnect in { DestroyRequestedDisconnect, StateDisconnect, ServiceCompletedDisconnect } do
		if disconnect ~= nil then
			disconnect()
		end
	end
	DestroyRequestedDisconnect = nil
	StateDisconnect = nil
	ServiceCompletedDisconnect = nil
	if UpdateConnection ~= nil then
		UpdateConnection:Disconnect()
		UpdateConnection = nil
	end
	DestructionService.Destroy()
	Initialized = false
	DidLogCompleted = false
	table.clear(CompletedListeners)
	table.clear(EnabledListeners)
	table.clear(DisabledListeners)
end

return DestructionController
