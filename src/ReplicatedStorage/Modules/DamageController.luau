--!strict

local RunService = game:GetService("RunService")

local DamageService = require(script.Parent.DamageService)
local HitDetectionController = require(script.Parent.HitDetectionController)
local HitDetectionService = require(script.Parent.HitDetectionService)
local Logger = require(script.Parent.Logger)
local SharedTypes = require(script.Parent.SharedTypes)
local StateMachineModule = require(script.Parent.StateMachine)

type GameState = SharedTypes.GameState
type StateMachine = StateMachineModule.StateMachine
type HitResult = HitDetectionService.HitResult
type DamageResult = DamageService.DamageResult
export type DamageAppliedListener = (result: DamageResult) -> ()
export type DestroyRequestedListener = (target: Instance, result: DamageResult) -> ()
export type LifecycleListener = () -> ()

local Log = Logger.new("DamageController")

local DamageController = {}

local HitDisconnect: (() -> ())? = nil
local StateDisconnect: (() -> ())? = nil
local ServiceDamageDisconnect: (() -> ())? = nil
local ServiceDestroyDisconnect: (() -> ())? = nil
local UpdateConnection: RBXScriptConnection? = nil
local DamageAppliedListeners: { [number]: DamageAppliedListener } = {}
local DestroyRequestedListeners: { [number]: DestroyRequestedListener } = {}
local EnabledListeners: { [number]: LifecycleListener } = {}
local DisabledListeners: { [number]: LifecycleListener } = {}
local NextListenerId = 0
local Initialized = false
local Enabled = false
local Destroyed = false
local DidLogDamage = false
local DidLogDestroy = false

local function notify<T>(listeners: { [number]: T }, ...: any): ()
	local snapshot: { T } = {}
	for _, listener in listeners do
		table.insert(snapshot, listener)
	end
	for _, listener in snapshot do
		local succeeded, failureReason = pcall(listener :: any, ...)
		if not succeeded then
			Log:Warn("Warning: Damage listener failed.", failureReason)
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

function DamageController.Initialize(stateMachine: StateMachine?): boolean
	if Initialized then
		Log:Warn("Warning: Damage System is already initialized.")
		return true
	end
	if stateMachine == nil then
		Log:Error("Error: GameState is not initialized.")
		return false
	end
	if not HitDetectionController.IsInitialized() then
		Log:Error("Error: HitDetectionController is not initialized.")
		return false
	end
	if not DamageService.Initialize() then
		Log:Error("Error: DamageService initialization failed.")
		return false
	end

	Initialized = true
	Destroyed = false
	HitDisconnect = HitDetectionController.OnHitDetected(function(hitResult: HitResult): ()
		DamageController.ApplyDamage(hitResult)
	end)
	StateDisconnect = stateMachine:OnStateChanged(function(state: GameState, _previousState: GameState): ()
		if state == "COMBAT" then
			DamageController.Enable()
		else
			DamageController.Disable()
		end
	end)
	ServiceDamageDisconnect = DamageService.OnDamageApplied(function(result: DamageResult): ()
		if not DidLogDamage then
			DidLogDamage = true
			Log:Debug(
				"DamageApplied.",
				"Target:",
				result.Target:GetFullName(),
				"Damage:",
				result.AppliedDamage,
				"Health:",
				result.CurrentHealth
			)
		end
		notify(DamageAppliedListeners, result)
	end)
	ServiceDestroyDisconnect = DamageService.OnDestroyRequested(function(target: Instance, result: DamageResult): ()
		if not DidLogDestroy then
			DidLogDestroy = true
			Log:Debug("DestroyRequested.", "Target:", target:GetFullName())
		end
		notify(DestroyRequestedListeners, target, result)
	end)
	UpdateConnection = RunService.RenderStepped:Connect(function(deltaTime: number): ()
		DamageController.Update(deltaTime)
	end)
	if stateMachine:GetState() == "COMBAT" then
		DamageController.Enable()
	end
	Log:Info("Initialize.")
	return true
end

function DamageController.Enable(): boolean
	if not Initialized or Destroyed then
		return false
	end
	if Enabled then
		return true
	end
	Enabled = true
	DamageService.SetEnabled(true)
	notify(EnabledListeners)
	return true
end

function DamageController.Disable(): boolean
	if not Initialized or Destroyed then
		return false
	end
	if not Enabled then
		return true
	end
	Enabled = false
	DamageService.SetEnabled(false)
	notify(DisabledListeners)
	return true
end

function DamageController.Update(deltaTime: any): boolean
	if not Initialized or Destroyed or not Enabled then
		return false
	end
	return DamageService.Update(deltaTime)
end

function DamageController.ApplyDamage(hitResult: any): DamageResult?
	if not Initialized or Destroyed or not Enabled then
		return nil
	end
	local request = DamageService.CreateDamageRequest(hitResult)
	if request == nil then
		return nil
	end
	return DamageService.ApplyDamageRequest(request)
end

function DamageController.GetHealth(target: any): number?
	if not Initialized or Destroyed then
		return nil
	end
	return DamageService.GetHealth(target)
end

function DamageController.SetHealth(target: any, value: any): boolean
	if not Initialized or Destroyed then
		return false
	end
	return DamageService.SetHealth(target, value)
end

function DamageController.IsDestroyed(target: any): boolean
	if not Initialized or Destroyed then
		return false
	end
	return DamageService.IsDestroyed(target)
end

function DamageController.Reset(): ()
	if not Initialized or Destroyed then
		return
	end
	DamageService.Reset()
end

function DamageController.OnDamageApplied(listener: DamageAppliedListener): () -> ()
	return subscribe(DamageAppliedListeners, listener)
end

function DamageController.OnDestroyRequested(listener: DestroyRequestedListener): () -> ()
	return subscribe(DestroyRequestedListeners, listener)
end

function DamageController.OnDamageSystemEnabled(listener: LifecycleListener): () -> ()
	return subscribe(EnabledListeners, listener)
end

function DamageController.OnDamageSystemDisabled(listener: LifecycleListener): () -> ()
	return subscribe(DisabledListeners, listener)
end

function DamageController.IsInitialized(): boolean
	return Initialized and not Destroyed
end

function DamageController.Destroy(): ()
	if Destroyed then
		return
	end
	Destroyed = true
	Enabled = false
	for _, disconnect in { HitDisconnect, StateDisconnect, ServiceDamageDisconnect, ServiceDestroyDisconnect } do
		if disconnect ~= nil then
			disconnect()
		end
	end
	HitDisconnect = nil
	StateDisconnect = nil
	ServiceDamageDisconnect = nil
	ServiceDestroyDisconnect = nil
	if UpdateConnection ~= nil then
		UpdateConnection:Disconnect()
		UpdateConnection = nil
	end
	DamageService.Destroy()
	Initialized = false
	DidLogDamage = false
	DidLogDestroy = false
	table.clear(DamageAppliedListeners)
	table.clear(DestroyRequestedListeners)
	table.clear(EnabledListeners)
	table.clear(DisabledListeners)
end

return DamageController
