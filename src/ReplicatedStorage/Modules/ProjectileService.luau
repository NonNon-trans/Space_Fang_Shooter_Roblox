--!strict

local Logger = require(script.Parent.Logger)

export type ProjectileId = string
export type ProjectileRequest = {
	Transform: CFrame,
	Velocity: Vector3,
	Lifetime: number,
	Owner: Instance,
	ProjectileType: string,
}
export type ProjectileState = {
	ProjectileId: ProjectileId,
	Transform: CFrame,
	Velocity: Vector3,
	Lifetime: number,
	RemainingLifetime: number,
	Age: number,
	Owner: Instance,
	ProjectileType: string,
	CreatedAt: number,
}
export type DestroyReason = "EXPLICIT" | "HIT_DETECTED" | "LIFETIME_EXPIRED" | "RESET" | "DISABLED" | "DESTROYED"
export type ProjectileCreatedListener = (projectile: ProjectileState) -> ()
export type ProjectileDestroyedListener = (projectile: ProjectileState, reason: DestroyReason) -> ()

type InternalProjectile = ProjectileState

local Log = Logger.new("ProjectileService")
local DEFAULT_MAX_ACTIVE = 512
local MAX_ACTIVE_LIMIT = 4096
local MAX_DELTA_TIME = 0.25
local MAX_LIFETIME = 300
local MAX_POSITION_MAGNITUDE = 1_000_000
local MAX_VELOCITY_MAGNITUDE = 1_000_000

local ProjectileService = {}

local ActiveProjectiles: { [ProjectileId]: InternalProjectile } = {}
local ExpiredIds: { ProjectileId } = {}
local CreatedListeners: { [number]: ProjectileCreatedListener } = {}
local DestroyedListeners: { [number]: ProjectileDestroyedListener } = {}
local NextProjectileId = 0
local NextListenerId = 0
local ActiveCount = 0
local MaxActive = DEFAULT_MAX_ACTIVE
local Initialized = false
local Enabled = false
local Destroyed = false
local IsUpdating = false
local ValidDestroyReasons: { [string]: boolean } = table.freeze({
	EXPLICIT = true,
	HIT_DETECTED = true,
	LIFETIME_EXPIRED = true,
	RESET = true,
	DISABLED = true,
	DESTROYED = true,
})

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

local function isValidRequest(request: any): boolean
	return type(request) == "table"
		and typeof(request.Transform) == "CFrame"
		and isFiniteCFrame(request.Transform)
		and typeof(request.Velocity) == "Vector3"
		and isFiniteVector3(request.Velocity)
		and request.Velocity.Magnitude > 0
		and request.Velocity.Magnitude <= MAX_VELOCITY_MAGNITUDE
		and typeof(request.Lifetime) == "number"
		and isFiniteNumber(request.Lifetime)
		and request.Lifetime > 0
		and request.Lifetime <= MAX_LIFETIME
		and typeof(request.Owner) == "Instance"
		and typeof(request.ProjectileType) == "string"
		and request.ProjectileType ~= ""
end

local function snapshot(projectile: InternalProjectile): ProjectileState
	return table.freeze({
		ProjectileId = projectile.ProjectileId,
		Transform = projectile.Transform,
		Velocity = projectile.Velocity,
		Lifetime = projectile.Lifetime,
		RemainingLifetime = projectile.RemainingLifetime,
		Age = projectile.Age,
		Owner = projectile.Owner,
		ProjectileType = projectile.ProjectileType,
		CreatedAt = projectile.CreatedAt,
	})
end

local function notifyCreated(projectile: InternalProjectile): ()
	local projectileSnapshot = snapshot(projectile)
	local listeners: { ProjectileCreatedListener } = {}
	for _, listener in CreatedListeners do
		table.insert(listeners, listener)
	end
	for _, listener in listeners do
		local succeeded, failureReason = pcall(listener, projectileSnapshot)
		if not succeeded then
			Log:Warn("Warning: ProjectileCreated listener failed.", failureReason)
		end
	end
end

local function notifyDestroyed(projectile: InternalProjectile, reason: DestroyReason): ()
	local projectileSnapshot = snapshot(projectile)
	local listeners: { ProjectileDestroyedListener } = {}
	for _, listener in DestroyedListeners do
		table.insert(listeners, listener)
	end
	for _, listener in listeners do
		local succeeded, failureReason = pcall(listener, projectileSnapshot, reason)
		if not succeeded then
			Log:Warn("Warning: ProjectileDestroyed listener failed.", failureReason)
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

function ProjectileService.Initialize(maxActive: number?): boolean
	if Initialized then
		Log:Warn("Warning: ProjectileService is already initialized.")
		return true
	end
	local resolvedMax = maxActive or DEFAULT_MAX_ACTIVE
	if not isFiniteNumber(resolvedMax)
		or resolvedMax % 1 ~= 0
		or resolvedMax <= 0
		or resolvedMax > MAX_ACTIVE_LIMIT
	then
		Log:Error("Error: Invalid projectile capacity was rejected.", maxActive)
		return false
	end
	MaxActive = resolvedMax
	Initialized = true
	Enabled = false
	Destroyed = false
	IsUpdating = false
	NextProjectileId = 0
	ActiveCount = 0
	table.clear(ActiveProjectiles)
	table.clear(ExpiredIds)
	return true
end

function ProjectileService.SetEnabled(enabled: boolean): boolean
	if not Initialized or Destroyed then
		return false
	end
	Enabled = enabled
	return true
end

function ProjectileService.CreateProjectile(request: any): ProjectileState?
	if not Initialized or Destroyed or not Enabled then
		return nil
	end
	if not isValidRequest(request) then
		Log:Warn("Warning: Invalid ProjectileRequest was rejected.")
		return nil
	end
	if ActiveCount >= MaxActive then
		Log:Warn("Warning: Projectile capacity was reached.", MaxActive)
		return nil
	end

	NextProjectileId += 1
	local projectileId = string.format("PROJECTILE_%08d", NextProjectileId)
	local projectile: InternalProjectile = {
		ProjectileId = projectileId,
		Transform = request.Transform,
		Velocity = request.Velocity,
		Lifetime = request.Lifetime,
		RemainingLifetime = request.Lifetime,
		Age = 0,
		Owner = request.Owner,
		ProjectileType = request.ProjectileType,
		CreatedAt = os.clock(),
	}
	ActiveProjectiles[projectileId] = projectile
	ActiveCount += 1
	notifyCreated(projectile)
	return snapshot(projectile)
end

function ProjectileService.DestroyProjectile(projectileId: any, reason: DestroyReason?): boolean
	if not Initialized or Destroyed or typeof(projectileId) ~= "string" then
		return false
	end
	if reason ~= nil and (typeof(reason) ~= "string" or not ValidDestroyReasons[reason]) then
		return false
	end
	local projectile = ActiveProjectiles[projectileId]
	if projectile == nil then
		return false
	end
	ActiveProjectiles[projectileId] = nil
	ActiveCount -= 1
	notifyDestroyed(projectile, reason or "EXPLICIT")
	return true
end

function ProjectileService.GetProjectile(projectileId: any): ProjectileState?
	if not Initialized or Destroyed or typeof(projectileId) ~= "string" then
		return nil
	end
	local projectile = ActiveProjectiles[projectileId]
	return if projectile ~= nil then snapshot(projectile) else nil
end

function ProjectileService.GetActiveProjectiles(): { ProjectileState }
	local result: { ProjectileState } = {}
	if not Initialized or Destroyed then
		return result
	end
	for _, projectile in ActiveProjectiles do
		table.insert(result, snapshot(projectile))
	end
	return result
end

function ProjectileService.Update(deltaTime: any): boolean
	if not Initialized or Destroyed or not Enabled or IsUpdating then
		return false
	end
	if typeof(deltaTime) ~= "number"
		or not isFiniteNumber(deltaTime)
		or deltaTime <= 0
		or deltaTime > MAX_DELTA_TIME
	then
		Log:Warn("Warning: Invalid projectile deltaTime was rejected.", deltaTime)
		return false
	end

	IsUpdating = true
	table.clear(ExpiredIds)
	for projectileId, projectile in ActiveProjectiles do
		projectile.Age += deltaTime
		projectile.RemainingLifetime = math.max(projectile.Lifetime - projectile.Age, 0)
		projectile.Transform += projectile.Velocity * deltaTime
		if projectile.RemainingLifetime <= 0 then
			table.insert(ExpiredIds, projectileId)
		end
	end
	IsUpdating = false
	for _, projectileId in ExpiredIds do
		ProjectileService.DestroyProjectile(projectileId, "LIFETIME_EXPIRED")
	end
	table.clear(ExpiredIds)
	return true
end

function ProjectileService.OnProjectileCreated(listener: ProjectileCreatedListener): () -> ()
	return subscribe(CreatedListeners, listener)
end

function ProjectileService.OnProjectileDestroyed(listener: ProjectileDestroyedListener): () -> ()
	return subscribe(DestroyedListeners, listener)
end

function ProjectileService.GetActiveCount(): number
	return ActiveCount
end

function ProjectileService.Reset(reason: DestroyReason?): ()
	if not Initialized or Destroyed then
		return
	end
	table.clear(ExpiredIds)
	for projectileId in ActiveProjectiles do
		table.insert(ExpiredIds, projectileId)
	end
	for _, projectileId in ExpiredIds do
		ProjectileService.DestroyProjectile(projectileId, reason or "RESET")
	end
	table.clear(ExpiredIds)
end

function ProjectileService.Destroy(): ()
	if Destroyed then
		return
	end
	ProjectileService.Reset("DESTROYED")
	Destroyed = true
	Initialized = false
	Enabled = false
	IsUpdating = false
	ActiveCount = 0
	table.clear(ActiveProjectiles)
	table.clear(ExpiredIds)
	table.clear(CreatedListeners)
	table.clear(DestroyedListeners)
end

return ProjectileService
