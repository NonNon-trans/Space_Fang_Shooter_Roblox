--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Modules = ReplicatedStorage.Modules
local Systems = ServerScriptService.Systems

local Logger = require(Modules.Logger)
local WaveConfig = require(Modules.WaveConfig)
local EnemyService = require(Systems.EnemyService)
local SpawnService = require(Systems.SpawnService)
local WaveRuntime = require(Systems.WaveRuntime)

type WaveDefinition = WaveConfig.WaveDefinition
type WaveId = WaveConfig.WaveId
type Runtime = WaveRuntime.Runtime
type RequestId = SpawnService.RequestId
type SpawnRequest = SpawnService.SpawnRequest

export type WaveState = WaveRuntime.WaveState
export type Snapshot = WaveRuntime.Snapshot

local Log = Logger.new("WaveManager")

local WaveManager = {}

local RuntimeState: Runtime = WaveRuntime.New()
local CurrentDefinition: WaveDefinition? = nil
local SubmittedRequestIds: { RequestId } = {}
local IsInitialized = false

local function copyMetadata(metadata: { [string]: any }?): { [string]: any }?
	if metadata == nil then
		return nil
	end

	local copy: { [string]: any } = {}
	for key, value in metadata do
		copy[key] = value
	end
	return copy
end

local function makeSpawnRequest(
	definition: WaveConfig.SpawnRequestDefinition
): SpawnRequest
	return {
		FormationId = definition.FormationId,
		PathId = definition.PathId,
		EnemyType = definition.EnemyType,
		SpawnCount = definition.SpawnCount,
		SpawnInterval = definition.SpawnInterval,
		StartDistance = definition.StartDistance,
		Metadata = copyMetadata(definition.Metadata),
	}
end

local function clearSubmittedRequests(): ()
	for _, requestId in SubmittedRequestIds do
		SpawnService.Cancel(requestId)
	end
	table.clear(SubmittedRequestIds)
end

local function countRemainingRequests(): number
	local spawnSnapshot = SpawnService.GetSnapshot()
	local activeIds: { [RequestId]: boolean } = {}
	if spawnSnapshot.ActiveRequestId ~= nil then
		activeIds[spawnSnapshot.ActiveRequestId] = true
	end
	for _, queued in spawnSnapshot.Queue do
		activeIds[queued.RequestId] = true
	end

	local remaining = 0
	for _, requestId in SubmittedRequestIds do
		if activeIds[requestId] then
			remaining += 1
		end
	end
	return remaining
end

local function submitCurrentWave(): boolean
	local definition = CurrentDefinition
	if definition == nil then
		return false
	end

	clearSubmittedRequests()
	for _, requestDefinition in definition.SpawnRequests do
		local requestId = SpawnService.Enqueue(makeSpawnRequest(requestDefinition))
		if requestId == nil then
			clearSubmittedRequests()
			Log:Warn("Wave SpawnRequest submission failed.", "WaveId:", definition.WaveId)
			return false
		end
		table.insert(SubmittedRequestIds, requestId)
	end
	return true
end

local function returnToIdle(): ()
	CurrentDefinition = nil
	table.clear(SubmittedRequestIds)
	WaveRuntime.Reset(RuntimeState)
end

function WaveManager.Initialize(): boolean
	if IsInitialized then
		return true
	end

	if not SpawnService.Initialize() then
		return false
	end

	IsInitialized = true
	returnToIdle()
	Log:Info("Initialized.")
	return true
end

function WaveManager.StartWave(waveId: WaveId): boolean
	if not IsInitialized or RuntimeState.CurrentState ~= "Idle" then
		return false
	end

	local definition = WaveConfig.Get(waveId)
	if definition == nil then
		return false
	end

	CurrentDefinition = definition
	RuntimeState.CurrentWaveId = definition.WaveId
	RuntimeState.CurrentState = "Preparing"
	RuntimeState.RemainingSpawnRequests = #definition.SpawnRequests
	RuntimeState.RemainingEnemies = 0
	RuntimeState.StartTimestamp = os.clock()
	return true
end

function WaveManager.Update(): ()
	if not IsInitialized then
		return
	end

	local state = RuntimeState.CurrentState
	if state == "Preparing" then
		if submitCurrentWave() then
			RuntimeState.CurrentState = if #SubmittedRequestIds > 0 then "Spawning" else "WaitingForClear"
		else
			returnToIdle()
		end
	elseif state == "Spawning" then
		RuntimeState.RemainingSpawnRequests = countRemainingRequests()
		if RuntimeState.RemainingSpawnRequests == 0 then
			RuntimeState.RemainingEnemies = #EnemyService.GetActiveEnemies()
			RuntimeState.CurrentState = "WaitingForClear"
		end
	elseif state == "WaitingForClear" then
		RuntimeState.RemainingEnemies = #EnemyService.GetActiveEnemies()
		if RuntimeState.RemainingEnemies == 0 then
			RuntimeState.CurrentState = "Completed"
		end
	elseif state == "Completed" then
		returnToIdle()
	end
end

function WaveManager.IsWaveComplete(): boolean
	return IsInitialized and RuntimeState.CurrentState == "Completed"
end

function WaveManager.GetSnapshot(): Snapshot
	return WaveRuntime.GetSnapshot(RuntimeState)
end

function WaveManager.Destroy(): ()
	clearSubmittedRequests()
	SpawnService.Destroy()
	CurrentDefinition = nil
	IsInitialized = false
	WaveRuntime.Reset(RuntimeState)
	Log:Info("Destroyed.")
end

return table.freeze(WaveManager)
