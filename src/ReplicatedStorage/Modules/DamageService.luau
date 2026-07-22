--!strict

local Workspace = game:GetService("Workspace")

local HitDetectionService = require(script.Parent.HitDetectionService)
local Logger = require(script.Parent.Logger)
local WeaponConfig = require(script.Parent.WeaponConfig)

type HitResult = HitDetectionService.HitResult

export type DamageRequest = {
	HitResult: HitResult,
	Target: Instance,
	Source: Instance,
	ProjectileId: string,
	ProjectileType: string,
	BaseDamage: number,
	DamageType: string,
}

export type DamageResult = {
	Target: Instance,
	Source: Instance,
	ProjectileId: string,
	ProjectileType: string,
	DamageType: string,
	PreviousHealth: number,
	CurrentHealth: number,
	MaxHealth: number,
	AppliedDamage: number,
	WasDestroyed: boolean,
	Timestamp: number,
}

export type TargetHealthState = {
	MaxHealth: number,
	CurrentHealth: number,
	IsDestroyed: boolean,
	LastDamageAt: number?,
}

export type DamageAppliedListener = (result: DamageResult) -> ()
export type DestroyRequestedListener = (target: Instance, result: DamageResult) -> ()

local Log = Logger.new("DamageService")
local MAX_HEALTH = 1_000_000_000
local MAX_DAMAGE = 1_000_000_000
local MAX_POSITION_MAGNITUDE = 1_000_000
local MAX_DELTA_TIME = 0.25
local MAX_HEALTH_ATTRIBUTE = "MaxHealth"
local HEALTH_ATTRIBUTE = "Health"

local DamageService = {}

local HealthStates: { [Instance]: TargetHealthState } = {}
local LastResults: { [Instance]: DamageResult } = {}
local DamageAppliedListeners: { [number]: DamageAppliedListener } = {}
local DestroyRequestedListeners: { [number]: DestroyRequestedListener } = {}
local NextListenerId = 0
local Initialized = false
local Enabled = false
local Destroyed = false

local function isFiniteNumber(value: number): boolean
	return value == value and value > -math.huge and value < math.huge
end

local function isFiniteVector3(value: Vector3): boolean
	return isFiniteNumber(value.X)
		and isFiniteNumber(value.Y)
		and isFiniteNumber(value.Z)
		and value.Magnitude <= MAX_POSITION_MAGNITUDE
end

local function isValidTarget(target: any): boolean
	return typeof(target) == "Instance" and target ~= Workspace and target.Parent ~= nil
end

local function isValidHealth(value: any): boolean
	return typeof(value) == "number" and isFiniteNumber(value) and value >= 0 and value <= MAX_HEALTH
end

local function isValidPositiveHealth(value: any): boolean
	return isValidHealth(value) and value > 0
end

local function snapshotState(state: TargetHealthState): TargetHealthState
	return table.freeze({
		MaxHealth = state.MaxHealth,
		CurrentHealth = state.CurrentHealth,
		IsDestroyed = state.IsDestroyed,
		LastDamageAt = state.LastDamageAt,
	})
end

local function snapshotResult(result: DamageResult): DamageResult
	return table.freeze({
		Target = result.Target,
		Source = result.Source,
		ProjectileId = result.ProjectileId,
		ProjectileType = result.ProjectileType,
		DamageType = result.DamageType,
		PreviousHealth = result.PreviousHealth,
		CurrentHealth = result.CurrentHealth,
		MaxHealth = result.MaxHealth,
		AppliedDamage = result.AppliedDamage,
		WasDestroyed = result.WasDestroyed,
		Timestamp = result.Timestamp,
	})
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

local function notifyDamageApplied(result: DamageResult): ()
	local resultSnapshot = snapshotResult(result)
	local listeners: { DamageAppliedListener } = {}
	for _, listener in DamageAppliedListeners do
		table.insert(listeners, listener)
	end
	for _, listener in listeners do
		local succeeded, failureReason = pcall(listener, resultSnapshot)
		if not succeeded then
			Log:Warn("Warning: DamageApplied listener failed.", failureReason)
		end
	end
end

local function notifyDestroyRequested(target: Instance, result: DamageResult): ()
	local resultSnapshot = snapshotResult(result)
	local listeners: { DestroyRequestedListener } = {}
	for _, listener in DestroyRequestedListeners do
		table.insert(listeners, listener)
	end
	for _, listener in listeners do
		local succeeded, failureReason = pcall(listener, target, resultSnapshot)
		if not succeeded then
			Log:Warn("Warning: DestroyRequested listener failed.", failureReason)
		end
	end
end

local function readHealthState(target: Instance): TargetHealthState?
	local maxHealth = target:GetAttribute(MAX_HEALTH_ATTRIBUTE)
	if not isValidPositiveHealth(maxHealth) then
		return nil
	end
	local currentHealth = target:GetAttribute(HEALTH_ATTRIBUTE)
	if currentHealth == nil then
		currentHealth = maxHealth
	end
	if not isValidHealth(currentHealth) or currentHealth > maxHealth then
		return nil
	end
	return {
		MaxHealth = maxHealth,
		CurrentHealth = currentHealth,
		IsDestroyed = currentHealth == 0,
		LastDamageAt = nil,
	}
end

local function resolveTarget(hitTarget: Instance): Instance?
	local current: Instance? = hitTarget
	while current ~= nil and current ~= Workspace do
		if isValidTarget(current) then
			if HealthStates[current] ~= nil then
				return current
			end
			if isValidPositiveHealth(current:GetAttribute(MAX_HEALTH_ATTRIBUTE)) then
				return current
			end
		end
		current = current.Parent
	end
	return nil
end

local function getOrCreateState(target: Instance): TargetHealthState?
	local existing = HealthStates[target]
	if existing ~= nil then
		return existing
	end
	local state = readHealthState(target)
	if state == nil then
		return nil
	end
	HealthStates[target] = state
	return state
end

local function isValidHitResult(hitResult: any): boolean
	return type(hitResult) == "table"
		and isValidTarget(hitResult.Target)
		and typeof(hitResult.Owner) == "Instance"
		and hitResult.Owner.Parent ~= nil
		and typeof(hitResult.ProjectileId) == "string"
		and hitResult.ProjectileId ~= ""
		and typeof(hitResult.ProjectileType) == "string"
		and hitResult.ProjectileType ~= ""
		and typeof(hitResult.HitPosition) == "Vector3"
		and isFiniteVector3(hitResult.HitPosition)
		and typeof(hitResult.HitNormal) == "Vector3"
		and isFiniteVector3(hitResult.HitNormal)
		and hitResult.HitNormal.Magnitude > 0
		and typeof(hitResult.Origin) == "Vector3"
		and isFiniteVector3(hitResult.Origin)
		and typeof(hitResult.Distance) == "number"
		and isFiniteNumber(hitResult.Distance)
		and hitResult.Distance >= 0
		and typeof(hitResult.Timestamp) == "number"
		and isFiniteNumber(hitResult.Timestamp)
end

function DamageService.Initialize(): boolean
	if Initialized then
		Log:Warn("Warning: DamageService is already initialized.")
		return true
	end
	Initialized = true
	Enabled = false
	Destroyed = false
	table.clear(HealthStates)
	table.clear(LastResults)
	return true
end

function DamageService.SetEnabled(enabled: boolean): boolean
	if not Initialized or Destroyed then
		return false
	end
	Enabled = enabled
	return true
end

function DamageService.CreateDamageRequest(hitResult: any): DamageRequest?
	if not Initialized or Destroyed or not isValidHitResult(hitResult) then
		Log:Warn("Warning: Invalid HitResult was rejected.")
		return nil
	end
	local target = resolveTarget(hitResult.Target)
	if target == nil or getOrCreateState(target) == nil then
		Log:Warn("Warning: Damage target is unavailable or has invalid Health attributes.")
		return nil
	end
	local weapon = WeaponConfig.Weapons[hitResult.ProjectileType :: any]
	if weapon == nil
		or typeof(weapon.Damage) ~= "number"
		or not isFiniteNumber(weapon.Damage)
		or weapon.Damage <= 0
		or weapon.Damage > MAX_DAMAGE
	then
		Log:Warn("Warning: Unsupported or invalid projectile damage was rejected.", hitResult.ProjectileType)
		return nil
	end
	return table.freeze({
		HitResult = hitResult,
		Target = target,
		Source = hitResult.Owner,
		ProjectileId = hitResult.ProjectileId,
		ProjectileType = hitResult.ProjectileType,
		BaseDamage = weapon.Damage,
		DamageType = hitResult.ProjectileType,
	})
end

function DamageService.ApplyDamageRequest(request: DamageRequest?): DamageResult?
	if not Initialized or Destroyed or not Enabled or request == nil then
		return nil
	end
	if not isValidTarget(request.Target)
		or typeof(request.Source) ~= "Instance"
		or request.Source.Parent == nil
		or not isValidHitResult(request.HitResult)
		or typeof(request.ProjectileId) ~= "string"
		or request.ProjectileId == ""
		or typeof(request.ProjectileType) ~= "string"
		or request.ProjectileType == ""
		or typeof(request.DamageType) ~= "string"
		or request.DamageType == ""
		or typeof(request.BaseDamage) ~= "number"
		or not isFiniteNumber(request.BaseDamage)
		or request.BaseDamage <= 0
		or request.BaseDamage > MAX_DAMAGE
	then
		Log:Warn("Warning: Invalid DamageRequest was rejected.")
		return nil
	end
	local state = getOrCreateState(request.Target)
	if state == nil or state.IsDestroyed or state.CurrentHealth <= 0 then
		return nil
	end
	local previousHealth = state.CurrentHealth
	local currentHealth = math.max(previousHealth - request.BaseDamage, 0)
	local timestamp = os.clock()
	local wasDestroyed = currentHealth == 0
	state.CurrentHealth = currentHealth
	state.IsDestroyed = wasDestroyed
	state.LastDamageAt = timestamp
	local result: DamageResult = {
		Target = request.Target,
		Source = request.Source,
		ProjectileId = request.ProjectileId,
		ProjectileType = request.ProjectileType,
		DamageType = request.DamageType,
		PreviousHealth = previousHealth,
		CurrentHealth = currentHealth,
		MaxHealth = state.MaxHealth,
		AppliedDamage = previousHealth - currentHealth,
		WasDestroyed = wasDestroyed,
		Timestamp = timestamp,
	}
	LastResults[request.Target] = table.freeze(result)
	notifyDamageApplied(result)
	if wasDestroyed then
		notifyDestroyRequested(request.Target, result)
	end
	return snapshotResult(result)
end

function DamageService.GetHealth(target: any): number?
	if not Initialized or Destroyed or not isValidTarget(target) then
		return nil
	end
	local state = getOrCreateState(target)
	return if state ~= nil then state.CurrentHealth else nil
end

function DamageService.SetHealth(target: any, value: any): boolean
	if not Initialized or Destroyed or not isValidTarget(target) or not isValidHealth(value) then
		return false
	end
	local state = getOrCreateState(target)
	if state == nil or value > state.MaxHealth then
		return false
	end
	state.CurrentHealth = value
	state.IsDestroyed = value == 0
	state.LastDamageAt = nil
	LastResults[target] = nil
	return true
end

function DamageService.IsDestroyed(target: any): boolean
	if not Initialized or Destroyed or not isValidTarget(target) then
		return false
	end
	local state = getOrCreateState(target)
	return state ~= nil and state.IsDestroyed
end

function DamageService.GetHealthState(target: any): TargetHealthState?
	if not Initialized or Destroyed or not isValidTarget(target) then
		return nil
	end
	local state = getOrCreateState(target)
	return if state ~= nil then snapshotState(state) else nil
end

function DamageService.GetLastDamageResult(target: any): DamageResult?
	if not Initialized or Destroyed or not isValidTarget(target) then
		return nil
	end
	local result = LastResults[target]
	return if result ~= nil then snapshotResult(result) else nil
end

function DamageService.Update(deltaTime: any): boolean
	if not Initialized or Destroyed or not Enabled then
		return false
	end
	if typeof(deltaTime) ~= "number"
		or not isFiniteNumber(deltaTime)
		or deltaTime <= 0
		or deltaTime > MAX_DELTA_TIME
	then
		Log:Warn("Warning: Invalid damage deltaTime was rejected.", deltaTime)
		return false
	end
	return true
end

function DamageService.OnDamageApplied(listener: DamageAppliedListener): () -> ()
	return subscribe(DamageAppliedListeners, listener)
end

function DamageService.OnDestroyRequested(listener: DestroyRequestedListener): () -> ()
	return subscribe(DestroyRequestedListeners, listener)
end

function DamageService.Reset(): ()
	if not Initialized or Destroyed then
		return
	end
	table.clear(HealthStates)
	table.clear(LastResults)
end

function DamageService.Destroy(): ()
	if Destroyed then
		return
	end
	DamageService.Reset()
	Destroyed = true
	Initialized = false
	Enabled = false
	table.clear(DamageAppliedListeners)
	table.clear(DestroyRequestedListeners)
end

return DamageService
