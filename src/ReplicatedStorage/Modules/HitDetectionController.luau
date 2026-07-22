--!strict

local RunService = game:GetService("RunService")

local HitDetectionService = require(script.Parent.HitDetectionService)
local Logger = require(script.Parent.Logger)
local ProjectileController = require(script.Parent.ProjectileController)
local ProjectileService = require(script.Parent.ProjectileService)
local SharedTypes = require(script.Parent.SharedTypes)
local StateMachineModule = require(script.Parent.StateMachine)

type GameState = SharedTypes.GameState
type StateMachine = StateMachineModule.StateMachine
type ProjectileId = ProjectileService.ProjectileId
type ProjectileState = ProjectileService.ProjectileState
type DestroyReason = ProjectileService.DestroyReason
type HitResult = HitDetectionService.HitResult
export type HitDetectedListener = (result: HitResult) -> ()
export type ProjectileDestroyRequestedListener = (projectileId: ProjectileId) -> ()
export type LifecycleListener = () -> ()

local Log = Logger.new("HitDetectionController")

local HitDetectionController = {}

local ProjectileCreatedDisconnect: (() -> ())? = nil
local ProjectileDestroyedDisconnect: (() -> ())? = nil
local StateDisconnect: (() -> ())? = nil
local ServiceHitDisconnect: (() -> ())? = nil
local ServiceDestroyRequestDisconnect: (() -> ())? = nil
local UpdateConnection: RBXScriptConnection? = nil
local HitListeners: { [number]: HitDetectedListener } = {}
local DestroyRequestListeners: { [number]: ProjectileDestroyRequestedListener } = {}
local EnabledListeners: { [number]: LifecycleListener } = {}
local DisabledListeners: { [number]: LifecycleListener } = {}
local NextListenerId = 0
local Initialized = false
local Enabled = false
local Destroyed = false
local DidLogRegistered = false
local DidLogUnregistered = false
local DidLogHit = false

local function notify<T>(listeners: { [number]: T }, ...: any): ()
	local snapshot: { T } = {}
	for _, listener in listeners do
		table.insert(snapshot, listener)
	end
	for _, listener in snapshot do
		local succeeded, failureReason = pcall(listener :: any, ...)
		if not succeeded then
			Log:Warn("Warning: Hit detection listener failed.", failureReason)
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

function HitDetectionController.Initialize(stateMachine: StateMachine?): boolean
	if Initialized then
		Log:Warn("Warning: Hit Detection is already initialized.")
		return true
	end
	if stateMachine == nil then
		Log:Error("Error: GameState is not initialized.")
		return false
	end
	if not ProjectileController.IsInitialized() then
		Log:Error("Error: ProjectileController is not initialized.")
		return false
	end
	if not HitDetectionService.Initialize(function(projectileId: ProjectileId): ProjectileState?
		return ProjectileController.GetProjectile(projectileId)
	end) then
		Log:Error("Error: HitDetectionService initialization failed.")
		return false
	end

	Initialized = true
	Destroyed = false
	ProjectileCreatedDisconnect = ProjectileController.OnProjectileCreated(function(projectile: ProjectileState): ()
		HitDetectionController.RegisterProjectile(projectile.ProjectileId)
	end)
	ProjectileDestroyedDisconnect = ProjectileController.OnProjectileDestroyed(
		function(projectile: ProjectileState, _reason: DestroyReason): ()
			HitDetectionController.UnregisterProjectile(projectile.ProjectileId)
		end
	)
	StateDisconnect = stateMachine:OnStateChanged(function(state: GameState, _previousState: GameState): ()
		if state == "COMBAT" then
			HitDetectionController.Enable()
		else
			HitDetectionController.Disable()
		end
	end)
	ServiceHitDisconnect = HitDetectionService.OnHitDetected(function(result: HitResult): ()
		if not DidLogHit then
			DidLogHit = true
			Log:Debug("HitDetected.", "ProjectileId:", result.ProjectileId, "Target:", result.Target:GetFullName())
		end
		notify(HitListeners, result)
	end)
	ServiceDestroyRequestDisconnect = HitDetectionService.OnProjectileDestroyRequested(function(projectileId: ProjectileId): ()
		notify(DestroyRequestListeners, projectileId)
		ProjectileController.DestroyProjectile(projectileId, "HIT_DETECTED")
	end)
	UpdateConnection = RunService.RenderStepped:Connect(function(deltaTime: number): ()
		HitDetectionController.Update(deltaTime)
	end)
	if stateMachine:GetState() == "COMBAT" then
		HitDetectionController.Enable()
	end
	Log:Info("Initialize.")
	return true
end

function HitDetectionController.Enable(): boolean
	if not Initialized or Destroyed then
		return false
	end
	if Enabled then
		return true
	end
	Enabled = true
	HitDetectionService.SetEnabled(true)
	for _, projectile in ProjectileController.GetActiveProjectiles() do
		HitDetectionController.RegisterProjectile(projectile.ProjectileId)
	end
	notify(EnabledListeners)
	return true
end

function HitDetectionController.Disable(): boolean
	if not Initialized or Destroyed then
		return false
	end
	if not Enabled then
		return true
	end
	Enabled = false
	HitDetectionService.SetEnabled(false)
	HitDetectionService.Reset()
	notify(DisabledListeners)
	return true
end

function HitDetectionController.Update(deltaTime: any): boolean
	if not Initialized or Destroyed or not Enabled then
		return false
	end
	return HitDetectionService.Update(deltaTime)
end

function HitDetectionController.RegisterProjectile(projectileId: any): boolean
	if not Initialized or Destroyed or not Enabled then
		return false
	end
	local registered = HitDetectionService.RegisterProjectile(projectileId)
	if registered and not DidLogRegistered then
		DidLogRegistered = true
		Log:Debug("ProjectileRegistered.", projectileId)
	end
	return registered
end

function HitDetectionController.UnregisterProjectile(projectileId: any): boolean
	if not Initialized or Destroyed then
		return false
	end
	local unregistered = HitDetectionService.UnregisterProjectile(projectileId)
	if unregistered and not DidLogUnregistered then
		DidLogUnregistered = true
		Log:Debug("ProjectileUnregistered.", projectileId)
	end
	return unregistered
end

function HitDetectionController.GetHitResult(projectileId: any): HitResult?
	if not Initialized or Destroyed then
		return nil
	end
	return HitDetectionService.GetHitResult(projectileId)
end

function HitDetectionController.GetActiveProjectileCount(): number
	if not Initialized or Destroyed then
		return 0
	end
	return HitDetectionService.GetActiveProjectileCount()
end

function HitDetectionController.IsInitialized(): boolean
	return Initialized and not Destroyed
end

function HitDetectionController.Reset(): ()
	if not Initialized or Destroyed then
		return
	end
	HitDetectionService.Reset()
	if Enabled then
		for _, projectile in ProjectileController.GetActiveProjectiles() do
			HitDetectionService.RegisterProjectile(projectile.ProjectileId)
		end
	end
end

function HitDetectionController.OnHitDetected(listener: HitDetectedListener): () -> ()
	return subscribe(HitListeners, listener)
end

function HitDetectionController.OnProjectileDestroyRequested(listener: ProjectileDestroyRequestedListener): () -> ()
	return subscribe(DestroyRequestListeners, listener)
end

function HitDetectionController.OnHitDetectionEnabled(listener: LifecycleListener): () -> ()
	return subscribe(EnabledListeners, listener)
end

function HitDetectionController.OnHitDetectionDisabled(listener: LifecycleListener): () -> ()
	return subscribe(DisabledListeners, listener)
end

function HitDetectionController.Destroy(): ()
	if Destroyed then
		return
	end
	Destroyed = true
	Enabled = false
	for _, disconnect in {
		ProjectileCreatedDisconnect,
		ProjectileDestroyedDisconnect,
		StateDisconnect,
		ServiceHitDisconnect,
		ServiceDestroyRequestDisconnect,
	} do
		if disconnect ~= nil then
			disconnect()
		end
	end
	ProjectileCreatedDisconnect = nil
	ProjectileDestroyedDisconnect = nil
	StateDisconnect = nil
	ServiceHitDisconnect = nil
	ServiceDestroyRequestDisconnect = nil
	if UpdateConnection ~= nil then
		UpdateConnection:Disconnect()
		UpdateConnection = nil
	end
	HitDetectionService.Destroy()
	Initialized = false
	DidLogRegistered = false
	DidLogUnregistered = false
	DidLogHit = false
	table.clear(HitListeners)
	table.clear(DestroyRequestListeners)
	table.clear(EnabledListeners)
	table.clear(DisabledListeners)
end

return HitDetectionController
