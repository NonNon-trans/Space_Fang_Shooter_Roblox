--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Modules = ReplicatedStorage.Modules
local Systems = ServerScriptService.Systems

local FormationConfig = require(Modules.FormationConfig)
local Logger = require(Modules.Logger)
local PathConfig = require(Modules.PathConfig)
local SharedTypes = require(Modules.SharedTypes)
local EnemyService = require(Systems.EnemyService)
local PathService = require(Systems.PathService)

type EnemyId = SharedTypes.EnemyId
type FormationId = SharedTypes.FormationId
type PathId = PathConfig.PathId
type ActiveEnemy = EnemyService.ActiveEnemy

export type RequestId = string
export type ServiceState = "Idle" | "Queueing" | "Spawning" | "Completed" | "Cancelled"

export type SpawnRequest = {
	FormationId: FormationId,
	PathId: PathId,
	EnemyType: EnemyId,
	SpawnCount: number,
	SpawnInterval: number,
	StartDistance: number,
	Metadata: { [string]: any }?,
}

export type RequestSnapshot = {
	RequestId: RequestId,
	Request: SpawnRequest,
}

export type Snapshot = {
	Initialized: boolean,
	State: ServiceState,
	QueueLength: number,
	ActiveRequestId: RequestId?,
	Queue: { RequestSnapshot },
}

type QueueEntry = {
	RequestId: RequestId,
	Request: SpawnRequest,
}

local Log = Logger.new("SpawnService")

local SpawnService = {}

local Queue: { QueueEntry } = {}
local ActiveEntry: QueueEntry? = nil
local ActiveModels: { Model } = {}
local State: ServiceState = "Idle"
local IsInitialized = false
local IsProcessing = false
local RequestSequence = 0
local Generation = 0

local function isFinite(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge
end

local function freezeRequest(request: SpawnRequest): SpawnRequest
	local metadata: { [string]: any }? = nil
	if request.Metadata ~= nil then
		local metadataCopy: { [string]: any } = {}
		for key, value in request.Metadata do
			metadataCopy[key] = value
		end
		table.freeze(metadataCopy)
		metadata = metadataCopy
	end

	return table.freeze({
		FormationId = request.FormationId,
		PathId = request.PathId,
		EnemyType = request.EnemyType,
		SpawnCount = request.SpawnCount,
		SpawnInterval = request.SpawnInterval,
		StartDistance = request.StartDistance,
		Metadata = metadata,
	})
end

local function validateRequest(request: SpawnRequest): string?
	local formation = FormationConfig.Get(request.FormationId)
	if formation == nil then
		return "FORMATION_NOT_FOUND"
	end
	if not PathConfig.Has(request.PathId) then
		return "PATH_NOT_FOUND"
	end
	if formation.PathId ~= request.PathId then
		return "PATH_ID_MISMATCH"
	end
	if formation.EnemyId ~= request.EnemyType then
		return "ENEMY_TYPE_MISMATCH"
	end
	if not isFinite(request.SpawnCount) or request.SpawnCount % 1 ~= 0 or request.SpawnCount <= 0 then
		return "INVALID_SPAWN_COUNT"
	end
	if not isFinite(request.SpawnInterval) or request.SpawnInterval < 0 then
		return "INVALID_SPAWN_INTERVAL"
	end
	if not isFinite(request.StartDistance) or request.StartDistance < 0 then
		return "INVALID_START_DISTANCE"
	end
	-- LUA-035 currently exposes no initial-distance mutation API. Silently ignoring a
	-- non-zero value would violate the SpawnRequest contract and PathService ownership.
	if request.StartDistance ~= 0 then
		return "UNSUPPORTED_START_DISTANCE"
	end

	return nil
end

local function cleanupModels(models: { Model }): ()
	for index = #models, 1, -1 do
		local model = models[index]
		PathService.UnregisterEnemy(model)
		EnemyService.DestroyEnemy(model)
	end
	table.clear(models)
end

local function failEntry(entry: QueueEntry, reason: string, models: { Model }): ()
	cleanupModels(models)
	Log:Warn("Spawn request failed.", "RequestId:", entry.RequestId, "Reason:", reason)
end

local function spawnFormation(entry: QueueEntry, models: { Model }): boolean
	local spawnResult = EnemyService.SpawnFormation(entry.Request.FormationId)
	if not spawnResult.Success then
		failEntry(entry, spawnResult.Reason or "ENEMY_SPAWN_FAILED", models)
		return false
	end

	local formationModels: { Model } = {}
	for _, activeEnemy in spawnResult.Enemies do
		table.insert(formationModels, activeEnemy.Model)
		table.insert(models, activeEnemy.Model)
	end
	if #formationModels == 0 then
		failEntry(entry, "EMPTY_FORMATION", models)
		return false
	end

	for _, activeEnemy in spawnResult.Enemies do
		local registerResult = PathService.RegisterEnemy(activeEnemy :: ActiveEnemy)
		if not registerResult.Success then
			failEntry(entry, registerResult.Reason or "PATH_REGISTRATION_FAILED", models)
			return false
		end
	end

	return true
end

local function processEntry(entry: QueueEntry, runGeneration: number): boolean
	local spawnedModels: { Model } = {}
	ActiveModels = spawnedModels

	for spawnIndex = 1, entry.Request.SpawnCount do
		if not IsInitialized or Generation ~= runGeneration then
			cleanupModels(spawnedModels)
			return false
		end

		if not spawnFormation(entry, spawnedModels) then
			return false
		end

		if spawnIndex < entry.Request.SpawnCount and entry.Request.SpawnInterval > 0 then
			task.wait(entry.Request.SpawnInterval)
		end
	end

	if not IsInitialized or Generation ~= runGeneration then
		cleanupModels(spawnedModels)
		return false
	end

	-- Completed enemies are owned by EnemyService and their movement by PathService.
	-- SpawnService retains no Model ownership after the request completes.
	table.clear(spawnedModels)
	return true
end

local function processQueue(runGeneration: number): ()
	while IsInitialized and Generation == runGeneration and #Queue > 0 do
		local entry = table.remove(Queue, 1)
		ActiveEntry = entry
		State = "Spawning"
		local succeeded = processEntry(entry, runGeneration)

		if Generation ~= runGeneration then
			return
		end

		ActiveEntry = nil
		ActiveModels = {}
		State = if succeeded then "Completed" else "Cancelled"
	end

	if Generation == runGeneration then
		IsProcessing = false
		if #Queue > 0 then
			State = "Queueing"
		elseif ActiveEntry ~= nil then
			State = "Spawning"
		end
	end
end

local function scheduleProcessor(): ()
	if IsProcessing then
		return
	end

	IsProcessing = true
	local runGeneration = Generation
	task.defer(function(): ()
		processQueue(runGeneration)
	end)
end

function SpawnService.Initialize(): boolean
	if IsInitialized then
		return true
	end

	IsInitialized = true
	State = "Idle"
	Log:Info("Initialized.")
	return true
end

function SpawnService.Enqueue(request: SpawnRequest): RequestId?
	if not IsInitialized then
		return nil
	end

	local failureReason = validateRequest(request)
	if failureReason ~= nil then
		Log:Warn("Spawn request was rejected.", "Reason:", failureReason)
		return nil
	end

	RequestSequence += 1
	local entry: QueueEntry = {
		RequestId = `SPAWN-{string.format("%06d", RequestSequence)}`,
		Request = freezeRequest(request),
	}
	table.insert(Queue, entry)
	State = if ActiveEntry == nil then "Queueing" else "Spawning"
	scheduleProcessor()
	return entry.RequestId
end

function SpawnService.Cancel(requestId: RequestId): boolean
	if not IsInitialized then
		return false
	end

	for index, entry in Queue do
		if entry.RequestId == requestId then
			table.remove(Queue, index)
			if ActiveEntry == nil and #Queue == 0 then
				State = "Cancelled"
			end
			return true
		end
	end

	return false
end

function SpawnService.Flush(): ()
	if not IsInitialized then
		return
	end

	table.clear(Queue)
	if ActiveEntry == nil then
		State = "Idle"
	end
end

function SpawnService.GetSnapshot(): Snapshot
	local queueSnapshots: { RequestSnapshot } = {}
	for _, entry in Queue do
		table.insert(queueSnapshots, table.freeze({
			RequestId = entry.RequestId,
			Request = entry.Request,
		}))
	end
	table.freeze(queueSnapshots)

	return table.freeze({
		Initialized = IsInitialized,
		State = State,
		QueueLength = #queueSnapshots,
		ActiveRequestId = if ActiveEntry ~= nil then ActiveEntry.RequestId else nil,
		Queue = queueSnapshots,
	})
end

function SpawnService.Destroy(): ()
	Generation += 1
	IsInitialized = false
	IsProcessing = false
	table.clear(Queue)

	local models = ActiveModels
	ActiveModels = {}
	cleanupModels(models)
	ActiveEntry = nil
	State = "Idle"
	Log:Info("Destroyed.")
end

return table.freeze(SpawnService)
