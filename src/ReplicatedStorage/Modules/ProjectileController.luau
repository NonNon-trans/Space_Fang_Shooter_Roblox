--!strict

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Logger = require(script.Parent.Logger)
local PlayerSpawnController = require(script.Parent.PlayerSpawnController)
local ProjectileService = require(script.Parent.ProjectileService)
local SharedTypes = require(script.Parent.SharedTypes)
local StateMachineModule = require(script.Parent.StateMachine)
local WeaponConfig = require(script.Parent.WeaponConfig)
local WeaponFireController = require(script.Parent.WeaponFireController)

type GameState = SharedTypes.GameState
type StateMachine = StateMachineModule.StateMachine
type FireRequest = WeaponFireController.FireRequest
type ProjectileId = ProjectileService.ProjectileId
type ProjectileRequest = ProjectileService.ProjectileRequest
type ProjectileState = ProjectileService.ProjectileState
type DestroyReason = ProjectileService.DestroyReason
export type ProjectileCreatedListener = (projectile: ProjectileState) -> ()
export type ProjectileDestroyedListener = (projectile: ProjectileState, reason: DestroyReason) -> ()
export type LifecycleListener = () -> ()

local Log = Logger.new("ProjectileController")

local ProjectileController = {}

local FireDisconnect: (() -> ())? = nil
local StateDisconnect: (() -> ())? = nil
local ServiceCreatedDisconnect: (() -> ())? = nil
local ServiceDestroyedDisconnect: (() -> ())? = nil
local UpdateConnection: RBXScriptConnection? = nil
local CreatedListeners: { [number]: ProjectileCreatedListener } = {}
local DestroyedListeners: { [number]: ProjectileDestroyedListener } = {}
local EnabledListeners: { [number]: LifecycleListener } = {}
local DisabledListeners: { [number]: LifecycleListener } = {}
local NextListenerId = 0
local Initialized = false
local Enabled = false
local Destroyed = false
local DidWarnInvalidFireRequest = false
local DidLogCreated = false
local DidLogDestroyed = false

local function notify<T>(listeners: { [number]: T }, ...: any): ()
	local snapshot: { T } = {}
	for _, listener in listeners do
		table.insert(snapshot, listener)
	end
	for _, listener in snapshot do
		local succeeded, failureReason = pcall(listener :: any, ...)
		if not succeeded then
			Log:Warn("Warning: Projectile listener failed.", failureReason)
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

local function getMuzzleTransform(aircraft: Model, muzzleName: string): CFrame?
	local muzzle = aircraft:FindFirstChild(muzzleName, true)
	if muzzle ~= nil then
		if muzzle:IsA("Attachment") then
			return muzzle.WorldCFrame
		elseif muzzle:IsA("BasePart") then
			return muzzle.CFrame
		end
	end
	local primaryPart = aircraft.PrimaryPart
	return if primaryPart ~= nil and primaryPart.Parent == aircraft then primaryPart.CFrame else nil
end

local function buildProjectileRequest(fireRequest: FireRequest): ProjectileRequest?
	local settings = WeaponConfig.Weapons[fireRequest.WeaponType :: any]
	local aircraft = PlayerSpawnController.GetCurrentAircraft()
	local owner = Players.LocalPlayer
	if settings == nil or aircraft == nil or aircraft.Parent == nil or owner == nil then
		return nil
	end
	local transform = getMuzzleTransform(aircraft, settings.Muzzle.PartName)
	if transform == nil or settings.ProjectileSpeed <= 0 or settings.Range <= 0 then
		return nil
	end
	return {
		Transform = transform,
		Velocity = transform.LookVector * settings.ProjectileSpeed,
		Lifetime = settings.Range / settings.ProjectileSpeed,
		Owner = owner,
		ProjectileType = fireRequest.WeaponType,
	}
end

function ProjectileController.Initialize(stateMachine: StateMachine?): boolean
	if Initialized then
		Log:Warn("Warning: Projectile System is already initialized.")
		return true
	end
	if stateMachine == nil then
		Log:Error("Error: GameState is not initialized.")
		return false
	end
	if not WeaponFireController.GetFireState().Initialized then
		Log:Error("Error: WeaponFireController is not initialized.")
		return false
	end
	if not ProjectileService.Initialize() then
		Log:Error("Error: ProjectileService initialization failed.")
		return false
	end

	Initialized = true
	Destroyed = false
	FireDisconnect = WeaponFireController.OnFireRequested(function(fireRequest: FireRequest): ()
		local request = buildProjectileRequest(fireRequest)
		if request == nil then
			if not DidWarnInvalidFireRequest then
				DidWarnInvalidFireRequest = true
				Log:Warn("Warning: FireRequested could not be converted to a ProjectileRequest.")
			end
			return
		end
		ProjectileController.CreateProjectile(request)
	end)
	StateDisconnect = stateMachine:OnStateChanged(function(state: GameState, _previousState: GameState): ()
		if state == "COMBAT" then
			ProjectileController.Enable()
		else
			ProjectileController.Disable()
		end
	end)
	ServiceCreatedDisconnect = ProjectileService.OnProjectileCreated(function(projectile: ProjectileState): ()
		if not DidLogCreated then
			DidLogCreated = true
			Log:Debug("ProjectileCreated.", "ProjectileId:", projectile.ProjectileId)
		end
		notify(CreatedListeners, projectile)
	end)
	ServiceDestroyedDisconnect = ProjectileService.OnProjectileDestroyed(
		function(projectile: ProjectileState, reason: DestroyReason): ()
			if not DidLogDestroyed then
				DidLogDestroyed = true
				Log:Debug("ProjectileDestroyed.", "ProjectileId:", projectile.ProjectileId, "Reason:", reason)
			end
			notify(DestroyedListeners, projectile, reason)
		end
	)
	UpdateConnection = RunService.RenderStepped:Connect(function(deltaTime: number): ()
		ProjectileController.Update(deltaTime)
	end)
	if stateMachine:GetState() == "COMBAT" then
		ProjectileController.Enable()
	end
	Log:Info("Initialize.")
	return true
end

function ProjectileController.Enable(): boolean
	if not Initialized or Destroyed then
		return false
	end
	if Enabled then
		return true
	end
	Enabled = true
	ProjectileService.SetEnabled(true)
	notify(EnabledListeners)
	return true
end

function ProjectileController.Disable(): boolean
	if not Initialized or Destroyed then
		return false
	end
	if not Enabled then
		return true
	end
	Enabled = false
	ProjectileService.SetEnabled(false)
	ProjectileService.Reset("DISABLED")
	notify(DisabledListeners)
	return true
end

function ProjectileController.Update(deltaTime: any): boolean
	if not Initialized or Destroyed or not Enabled then
		return false
	end
	return ProjectileService.Update(deltaTime)
end

function ProjectileController.CreateProjectile(request: any): ProjectileState?
	if not Initialized or Destroyed or not Enabled then
		return nil
	end
	return ProjectileService.CreateProjectile(request)
end

function ProjectileController.DestroyProjectile(projectileId: any, reason: DestroyReason?): boolean
	if not Initialized or Destroyed then
		return false
	end
	return ProjectileService.DestroyProjectile(projectileId, reason or "EXPLICIT")
end

function ProjectileController.GetProjectile(projectileId: any): ProjectileState?
	if not Initialized or Destroyed then
		return nil
	end
	return ProjectileService.GetProjectile(projectileId)
end

function ProjectileController.GetActiveProjectiles(): { ProjectileState }
	if not Initialized or Destroyed then
		return {}
	end
	return ProjectileService.GetActiveProjectiles()
end

function ProjectileController.Reset(): ()
	if not Initialized or Destroyed then
		return
	end
	ProjectileService.Reset("RESET")
end

function ProjectileController.OnProjectileCreated(listener: ProjectileCreatedListener): () -> ()
	return subscribe(CreatedListeners, listener)
end

function ProjectileController.OnProjectileDestroyed(listener: ProjectileDestroyedListener): () -> ()
	return subscribe(DestroyedListeners, listener)
end

function ProjectileController.OnProjectileEnabled(listener: LifecycleListener): () -> ()
	return subscribe(EnabledListeners, listener)
end

function ProjectileController.OnProjectileDisabled(listener: LifecycleListener): () -> ()
	return subscribe(DisabledListeners, listener)
end

function ProjectileController.GetActiveCount(): number
	return ProjectileService.GetActiveCount()
end

function ProjectileController.IsInitialized(): boolean
	return Initialized and not Destroyed
end

function ProjectileController.Destroy(): ()
	if Destroyed then
		return
	end
	Destroyed = true
	Enabled = false
	ProjectileService.Reset("DESTROYED")
	for _, disconnect in { FireDisconnect, StateDisconnect, ServiceCreatedDisconnect, ServiceDestroyedDisconnect } do
		if disconnect ~= nil then
			disconnect()
		end
	end
	FireDisconnect = nil
	StateDisconnect = nil
	ServiceCreatedDisconnect = nil
	ServiceDestroyedDisconnect = nil
	if UpdateConnection ~= nil then
		UpdateConnection:Disconnect()
		UpdateConnection = nil
	end
	ProjectileService.Destroy()
	Initialized = false
	DidWarnInvalidFireRequest = false
	DidLogCreated = false
	DidLogDestroyed = false
	table.clear(CreatedListeners)
	table.clear(DestroyedListeners)
	table.clear(EnabledListeners)
	table.clear(DisabledListeners)
end

return ProjectileController
