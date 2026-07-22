--!strict

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Logger = require(script.Parent.Logger)
local PlayerSpawnController = require(script.Parent.PlayerSpawnController)
local ProjectileService = require(script.Parent.ProjectileService)

type ProjectileId = ProjectileService.ProjectileId
type ProjectileState = ProjectileService.ProjectileState
export type HitResult = {
	ProjectileId: ProjectileId,
	ProjectileType: string,
	Owner: Instance,
	Target: Instance,
	HitPosition: Vector3,
	HitNormal: Vector3,
	Origin: Vector3,
	Distance: number,
	Timestamp: number,
}
export type HitDetectedListener = (result: HitResult) -> ()
export type ProjectileDestroyRequestedListener = (projectileId: ProjectileId) -> ()
export type ProjectileProvider = (projectileId: ProjectileId) -> ProjectileState?

type MonitoredProjectile = {
	ProjectileId: ProjectileId,
	LastTransform: CFrame,
	RaycastParams: RaycastParams,
	HitDetected: boolean,
}

local Log = Logger.new("HitDetectionService")
local MAX_DELTA_TIME = 0.25
local MAX_POSITION_MAGNITUDE = 1_000_000
local MAX_RAY_DISTANCE = 15_000

local HitDetectionService = {}

local GetProjectile: ProjectileProvider? = nil
local Monitored: { [ProjectileId]: MonitoredProjectile } = {}
local HitResults: { [ProjectileId]: HitResult } = {}
local PendingRegistrations: { [ProjectileId]: boolean } = {}
local PendingUnregistrations: { [ProjectileId]: boolean } = {}
local HitListeners: { [number]: HitDetectedListener } = {}
local DestroyRequestListeners: { [number]: ProjectileDestroyRequestedListener } = {}
local NextListenerId = 0
local ActiveCount = 0
local Initialized = false
local Enabled = false
local Destroyed = false
local IsUpdating = false

local function isFiniteNumber(value: number): boolean
	return value == value and value > -math.huge and value < math.huge
end

local function isFiniteVector3(value: Vector3): boolean
	return isFiniteNumber(value.X) and isFiniteNumber(value.Y) and isFiniteNumber(value.Z)
end

local function isFiniteCFrame(value: CFrame): boolean
	local components = { value:GetComponents() }
	for _, component in components do
		if not isFiniteNumber(component) then
			return false
		end
	end
	return value.Position.Magnitude <= MAX_POSITION_MAGNITUDE
end

local function isValidProjectile(projectile: ProjectileState?): boolean
	return projectile ~= nil
		and typeof(projectile.ProjectileId) == "string"
		and typeof(projectile.Transform) == "CFrame"
		and isFiniteCFrame(projectile.Transform)
		and typeof(projectile.Owner) == "Instance"
		and typeof(projectile.ProjectileType) == "string"
		and projectile.ProjectileType ~= ""
end

local function createRaycastParams(projectile: ProjectileState): RaycastParams
	local excluded: { Instance } = {}
	local owner = projectile.Owner
	if owner:IsA("Player") then
		local character = owner.Character
		if character ~= nil then
			table.insert(excluded, character)
		end
		if owner == Players.LocalPlayer then
			local aircraft = PlayerSpawnController.GetCurrentAircraft()
			if aircraft ~= nil and aircraft.Parent ~= nil then
				table.insert(excluded, aircraft)
			end
		end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = excluded
	params.IgnoreWater = true
	params.RespectCanCollide = false
	return params
end

local function snapshot(result: HitResult): HitResult
	return table.freeze({
		ProjectileId = result.ProjectileId,
		ProjectileType = result.ProjectileType,
		Owner = result.Owner,
		Target = result.Target,
		HitPosition = result.HitPosition,
		HitNormal = result.HitNormal,
		Origin = result.Origin,
		Distance = result.Distance,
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

local function notifyHit(result: HitResult): ()
	local resultSnapshot = snapshot(result)
	local listeners: { HitDetectedListener } = {}
	for _, listener in HitListeners do
		table.insert(listeners, listener)
	end
	for _, listener in listeners do
		local succeeded, failureReason = pcall(listener, resultSnapshot)
		if not succeeded then
			Log:Warn("Warning: HitDetected listener failed.", failureReason)
		end
	end
end

local function notifyDestroyRequested(projectileId: ProjectileId): ()
	local listeners: { ProjectileDestroyRequestedListener } = {}
	for _, listener in DestroyRequestListeners do
		table.insert(listeners, listener)
	end
	for _, listener in listeners do
		local succeeded, failureReason = pcall(listener, projectileId)
		if not succeeded then
			Log:Warn("Warning: Projectile destroy request listener failed.", failureReason)
		end
	end
end

local function unregisterNow(projectileId: ProjectileId): boolean
	if Monitored[projectileId] == nil then
		return false
	end
	Monitored[projectileId] = nil
	ActiveCount -= 1
	return true
end

local function registerNow(projectileId: ProjectileId): boolean
	if Monitored[projectileId] ~= nil then
		return true
	end
	local provider = GetProjectile
	if provider == nil then
		return false
	end
	local projectile = provider(projectileId)
	if not isValidProjectile(projectile) then
		Log:Warn("Warning: Invalid projectile state was rejected.", projectileId)
		return false
	end
	local validProjectile = projectile :: ProjectileState
	Monitored[projectileId] = {
		ProjectileId = projectileId,
		LastTransform = validProjectile.Transform,
		RaycastParams = createRaycastParams(validProjectile),
		HitDetected = false,
	}
	ActiveCount += 1
	return true
end

local function flushPending(): ()
	for projectileId in PendingUnregistrations do
		unregisterNow(projectileId)
	end
	table.clear(PendingUnregistrations)
	for projectileId in PendingRegistrations do
		registerNow(projectileId)
	end
	table.clear(PendingRegistrations)
end

function HitDetectionService.Initialize(projectileProvider: ProjectileProvider?): boolean
	if Initialized then
		Log:Warn("Warning: HitDetectionService is already initialized.")
		return true
	end
	if projectileProvider == nil or typeof(projectileProvider) ~= "function" then
		Log:Error("Error: Projectile provider is unavailable.")
		return false
	end
	GetProjectile = projectileProvider
	Initialized = true
	Enabled = false
	Destroyed = false
	IsUpdating = false
	ActiveCount = 0
	table.clear(Monitored)
	table.clear(HitResults)
	table.clear(PendingRegistrations)
	table.clear(PendingUnregistrations)
	return true
end

function HitDetectionService.SetEnabled(enabled: boolean): boolean
	if not Initialized or Destroyed then
		return false
	end
	Enabled = enabled
	return true
end

function HitDetectionService.RegisterProjectile(projectileId: any): boolean
	if not Initialized or Destroyed or typeof(projectileId) ~= "string" or projectileId == "" then
		return false
	end
	if IsUpdating then
		PendingRegistrations[projectileId] = true
		PendingUnregistrations[projectileId] = nil
		return true
	end
	return registerNow(projectileId)
end

function HitDetectionService.UnregisterProjectile(projectileId: any): boolean
	if not Initialized or Destroyed or typeof(projectileId) ~= "string" or projectileId == "" then
		return false
	end
	if IsUpdating then
		PendingUnregistrations[projectileId] = true
		PendingRegistrations[projectileId] = nil
		return Monitored[projectileId] ~= nil
	end
	return unregisterNow(projectileId)
end

function HitDetectionService.Update(deltaTime: any): boolean
	if not Initialized or Destroyed or not Enabled or IsUpdating then
		return false
	end
	if typeof(deltaTime) ~= "number"
		or not isFiniteNumber(deltaTime)
		or deltaTime <= 0
		or deltaTime > MAX_DELTA_TIME
	then
		Log:Warn("Warning: Invalid hit detection deltaTime was rejected.", deltaTime)
		return false
	end
	local provider = GetProjectile
	if provider == nil then
		return false
	end

	IsUpdating = true
	for projectileId, monitored in Monitored do
		if monitored.HitDetected then
			PendingUnregistrations[projectileId] = true
			continue
		end
		local projectile = provider(projectileId)
		if not isValidProjectile(projectile) then
			PendingUnregistrations[projectileId] = true
			continue
		end
		local validProjectile = projectile :: ProjectileState
		local origin = monitored.LastTransform.Position
		local destination = validProjectile.Transform.Position
		monitored.LastTransform = validProjectile.Transform
		local direction = destination - origin
		local distance = direction.Magnitude
		if not isFiniteVector3(direction) or not isFiniteNumber(distance) or distance <= 0 then
			continue
		end
		if distance > MAX_RAY_DISTANCE then
			Log:Warn("Warning: Excessive projectile ray distance was rejected.", projectileId, distance)
			PendingUnregistrations[projectileId] = true
			continue
		end
		local raycastResult = Workspace:Raycast(origin, direction, monitored.RaycastParams)
		if raycastResult == nil then
			continue
		end
		local target = raycastResult.Instance
		if target == nil
			or target.Parent == nil
			or not isFiniteVector3(raycastResult.Position)
			or not isFiniteVector3(raycastResult.Normal)
			or raycastResult.Normal.Magnitude <= 0
		then
			continue
		end
		local result: HitResult = {
			ProjectileId = projectileId,
			ProjectileType = validProjectile.ProjectileType,
			Owner = validProjectile.Owner,
			Target = target,
			HitPosition = raycastResult.Position,
			HitNormal = raycastResult.Normal,
			Origin = origin,
			Distance = (raycastResult.Position - origin).Magnitude,
			Timestamp = os.clock(),
		}
		monitored.HitDetected = true
		HitResults[projectileId] = table.freeze(result)
		PendingUnregistrations[projectileId] = true
		notifyHit(result)
		notifyDestroyRequested(projectileId)
	end
	IsUpdating = false
	flushPending()
	return true
end

function HitDetectionService.GetHitResult(projectileId: any): HitResult?
	if not Initialized or Destroyed or typeof(projectileId) ~= "string" then
		return nil
	end
	local result = HitResults[projectileId]
	return if result ~= nil then snapshot(result) else nil
end

function HitDetectionService.GetActiveProjectileCount(): number
	return ActiveCount
end

function HitDetectionService.OnHitDetected(listener: HitDetectedListener): () -> ()
	return subscribe(HitListeners, listener)
end

function HitDetectionService.OnProjectileDestroyRequested(listener: ProjectileDestroyRequestedListener): () -> ()
	return subscribe(DestroyRequestListeners, listener)
end

function HitDetectionService.Reset(): ()
	if not Initialized or Destroyed then
		return
	end
	ActiveCount = 0
	IsUpdating = false
	table.clear(Monitored)
	table.clear(HitResults)
	table.clear(PendingRegistrations)
	table.clear(PendingUnregistrations)
end

function HitDetectionService.Destroy(): ()
	if Destroyed then
		return
	end
	HitDetectionService.Reset()
	Destroyed = true
	Initialized = false
	Enabled = false
	GetProjectile = nil
	table.clear(HitListeners)
	table.clear(DestroyRequestListeners)
end

return HitDetectionService
