--!strict

local RunService = game:GetService("RunService")

local InputController = require(script.Parent.InputController)
local Logger = require(script.Parent.Logger)
local PlayerSpawnController = require(script.Parent.PlayerSpawnController)
local SharedTypes = require(script.Parent.SharedTypes)
local StateMachineModule = require(script.Parent.StateMachine)
local WeaponConfig = require(script.Parent.WeaponConfig)
local WeaponFireService = require(script.Parent.WeaponFireService)

type GameState = SharedTypes.GameState
type StateMachine = StateMachineModule.StateMachine
export type FireRequest = WeaponFireService.FireRequest
type FireState = WeaponFireService.FireState
export type FireRequestedListener = (request: FireRequest) -> ()
export type LifecycleListener = () -> ()

local Log = Logger.new("WeaponFireController")
local VULCAN: WeaponConfig.WeaponSettings = WeaponConfig.Weapons.VULCAN

local WeaponFireController = {}

local CurrentStateMachine: StateMachine? = nil
local InputDisconnect: (() -> ())? = nil
local StateDisconnect: (() -> ())? = nil
local SpawnDisconnect: (() -> ())? = nil
local ServiceFireDisconnect: (() -> ())? = nil
local ServiceStartedDisconnect: (() -> ())? = nil
local ServiceStoppedDisconnect: (() -> ())? = nil
local UpdateConnection: RBXScriptConnection? = nil
local FireRequestedListeners: { [number]: FireRequestedListener } = {}
local FireStartedListeners: { [number]: LifecycleListener } = {}
local FireStoppedListeners: { [number]: LifecycleListener } = {}
local EnabledListeners: { [number]: LifecycleListener } = {}
local DisabledListeners: { [number]: LifecycleListener } = {}
local NextListenerId = 0
local Initialized = false
local Enabled = false
local Destroyed = false
local DidLogFireRequested = false

local function notify<T>(listeners: { [number]: T }, ...: any): ()
	local snapshot: { T } = {}
	for _, listener in listeners do
		table.insert(snapshot, listener)
	end
	for _, listener in snapshot do
		local succeeded, failureReason = pcall(listener :: any, ...)
		if not succeeded then
			Log:Warn("Warning: Weapon fire listener failed.", failureReason)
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

function WeaponFireController.Initialize(stateMachine: StateMachine?): boolean
	if Initialized then
		Log:Warn("Warning: Weapon Fire is already initialized.")
		return true
	end
	if stateMachine == nil then
		Log:Error("Error: GameState is not initialized.")
		return false
	end
	if not InputController.IsInitialized() then
		Log:Error("Error: InputController is not initialized.")
		return false
	end
	if not WeaponFireService.Initialize({
		WeaponType = VULCAN.WeaponId,
		FireInterval = VULCAN.FireInterval,
		AllowHoldToFire = true,
		InitialDelay = 0,
	}) then
		Log:Error("Error: WeaponFireService initialization failed.")
		return false
	end

	Destroyed = false
	Initialized = true
	CurrentStateMachine = stateMachine
	InputDisconnect = InputController.OnActionChanged(function(action: any, isPressed: boolean): ()
		if action == "PRIMARY_FIRE" then
			WeaponFireController.SetPrimaryFireHeld(isPressed)
		end
	end)
	StateDisconnect = stateMachine:OnStateChanged(function(state: GameState, _previousState: GameState): ()
		if state == "COMBAT" then
			WeaponFireController.Enable()
		else
			WeaponFireController.Disable()
		end
	end)
	SpawnDisconnect = PlayerSpawnController.OnPlayerSpawned(function(_aircraft: Model, _aircraftId: any): ()
		WeaponFireController.Reset()
	end)
	ServiceFireDisconnect = WeaponFireService.OnFireRequested(function(request: FireRequest): ()
		if not DidLogFireRequested then
			DidLogFireRequested = true
			Log:Debug("FireRequested.", "WeaponType:", request.WeaponType)
		end
		notify(FireRequestedListeners, request)
	end)
	ServiceStartedDisconnect = WeaponFireService.OnFireStarted(function(): ()
		notify(FireStartedListeners)
	end)
	ServiceStoppedDisconnect = WeaponFireService.OnFireStopped(function(): ()
		notify(FireStoppedListeners)
	end)
	UpdateConnection = RunService.RenderStepped:Connect(function(deltaTime: number): ()
		WeaponFireController.Update(deltaTime)
	end)

	if stateMachine:GetState() == "COMBAT" then
		WeaponFireController.Enable()
	end
	Log:Info("Initialize.")
	return true
end

function WeaponFireController.Enable(): boolean
	if not Initialized or Destroyed then
		return false
	end
	if Enabled then
		return true
	end
	Enabled = true
	WeaponFireService.SetEnabled(true)
	WeaponFireService.SetPrimaryFireHeld(InputController.IsActionPressed("PRIMARY_FIRE"))
	Log:Info("Enable.")
	notify(EnabledListeners)
	return true
end

function WeaponFireController.Disable(): boolean
	if not Initialized or Destroyed then
		return false
	end
	if not Enabled then
		return true
	end
	Enabled = false
	WeaponFireService.SetEnabled(false)
	Log:Info("Disable.")
	notify(DisabledListeners)
	return true
end

function WeaponFireController.Update(deltaTime: any): boolean
	if not Initialized or Destroyed or not Enabled then
		return false
	end
	return WeaponFireService.Update(deltaTime)
end

function WeaponFireController.SetPrimaryFireHeld(isHeld: any): boolean
	if not Initialized or Destroyed then
		return false
	end
	return WeaponFireService.SetPrimaryFireHeld(isHeld)
end

function WeaponFireController.RequestPrimaryFire(): boolean
	if not Initialized or Destroyed or not Enabled then
		return false
	end
	return WeaponFireService.RequestPrimaryFire()
end

function WeaponFireController.CanFire(): boolean
	return Initialized and not Destroyed and Enabled and WeaponFireService.CanFire()
end

function WeaponFireController.GetFireState(): FireState
	return WeaponFireService.GetFireState()
end

function WeaponFireController.Reset(): ()
	if Destroyed then
		return
	end
	WeaponFireService.Reset()
end

function WeaponFireController.OnFireRequested(listener: FireRequestedListener): () -> ()
	return subscribe(FireRequestedListeners, listener)
end

function WeaponFireController.OnFireStarted(listener: LifecycleListener): () -> ()
	return subscribe(FireStartedListeners, listener)
end

function WeaponFireController.OnFireStopped(listener: LifecycleListener): () -> ()
	return subscribe(FireStoppedListeners, listener)
end

function WeaponFireController.OnWeaponFireEnabled(listener: LifecycleListener): () -> ()
	return subscribe(EnabledListeners, listener)
end

function WeaponFireController.OnWeaponFireDisabled(listener: LifecycleListener): () -> ()
	return subscribe(DisabledListeners, listener)
end

function WeaponFireController.Destroy(): ()
	if Destroyed then
		return
	end
	Destroyed = true
	Enabled = false
	for _, disconnect in {
		InputDisconnect,
		StateDisconnect,
		SpawnDisconnect,
		ServiceFireDisconnect,
		ServiceStartedDisconnect,
		ServiceStoppedDisconnect,
	} do
		if disconnect ~= nil then
			disconnect()
		end
	end
	InputDisconnect = nil
	StateDisconnect = nil
	SpawnDisconnect = nil
	ServiceFireDisconnect = nil
	ServiceStartedDisconnect = nil
	ServiceStoppedDisconnect = nil
	if UpdateConnection ~= nil then
		UpdateConnection:Disconnect()
		UpdateConnection = nil
	end
	WeaponFireService.Destroy()
	CurrentStateMachine = nil
	Initialized = false
	DidLogFireRequested = false
	table.clear(FireRequestedListeners)
	table.clear(FireStartedListeners)
	table.clear(FireStoppedListeners)
	table.clear(EnabledListeners)
	table.clear(DisabledListeners)
end

return WeaponFireController
