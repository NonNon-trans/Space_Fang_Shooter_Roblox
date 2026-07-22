--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Modules = ReplicatedStorage.Modules
local Systems = ServerScriptService.Systems

local StageConfig = require(Modules.StageConfig)
local EnemyService = require(Systems.EnemyService)
local StageRuntime = require(Systems.StageRuntime)
local WaveManager = require(Systems.WaveManager)

type StageId = StageConfig.StageId
type StageDefinition = StageConfig.StageDefinition
type Runtime = StageRuntime.Runtime

export type StageState = StageRuntime.StageState
export type Snapshot = StageRuntime.Snapshot
export type BossStartRequest = {
	StageId: StageConfig.StageId,
	BossId: StageConfig.BossId,
}

local StageService = {}

local RuntimeState: Runtime = StageRuntime.New()
local IsInitialized = false

local function resetToIdle(): ()
	StageRuntime.Reset(RuntimeState)
end

local function getTotalWaveCount(): number
	local stageId = RuntimeState.StageId
	if stageId == nil then
		return 0
	end

	local definition = StageConfig.Get(stageId)
	return if definition ~= nil then #definition.WaveIds else 0
end

local function getCurrentDefinition(): StageDefinition?
	local stageId = RuntimeState.StageId
	return if stageId ~= nil then StageConfig.Get(stageId) else nil
end

local function startWave(definition: StageDefinition, waveIndex: number): boolean
	local waveId = definition.WaveIds[waveIndex]
	if waveId == nil or not WaveManager.StartWave(waveId) then
		return false
	end

	RuntimeState.CurrentState = "WaveRunning"
	RuntimeState.CurrentWaveIndex = waveIndex
	RuntimeState.CurrentWaveId = waveId
	return true
end

local function completeStage(): ()
	if RuntimeState.StageCompleted then
		return
	end

	RuntimeState.CurrentState = "StageCompleted"
	RuntimeState.StageCompleted = true
	RuntimeState.Running = false
end

local function beginBossTransition(definition: StageDefinition): ()
	if definition.BossId == nil then
		completeStage()
		return
	end
	if RuntimeState.BossStarted then
		return
	end

	RuntimeState.CurrentState = "BossTransition"
	RuntimeState.BossStarted = true
end

local function advanceAfterWaveComplete(definition: StageDefinition): ()
	-- WaveManager exposes Completed for one update, then returns to Idle. A new Wave
	-- can only be requested after that public transition has completed.
	WaveManager.Update()

	local nextWaveIndex = RuntimeState.CurrentWaveIndex + 1
	if nextWaveIndex <= #definition.WaveIds then
		if not startWave(definition, nextWaveIndex) then
			resetToIdle()
		end
		return
	end

	beginBossTransition(definition)
end

function StageService.Initialize(): boolean
	if IsInitialized then
		return true
	end

	if not WaveManager.Initialize() then
		return false
	end

	resetToIdle()
	IsInitialized = true
	return true
end

function StageService.StartStage(stageId: StageId): boolean
	if not IsInitialized or RuntimeState.CurrentState ~= "Idle" or typeof(stageId) ~= "string" or stageId == "" then
		return false
	end

	local definition = StageConfig.Get(stageId)
	if definition == nil or #definition.WaveIds == 0 then
		return false
	end

	if not startWave(definition, 1) then
		return false
	end

	RuntimeState.StageId = definition.StageId
	RuntimeState.BossStarted = false
	RuntimeState.StageCompleted = false
	RuntimeState.Running = true
	return true
end

function StageService.Update(): ()
	if not IsInitialized or not RuntimeState.Running then
		return
	end

	local definition = getCurrentDefinition()
	if definition == nil then
		resetToIdle()
		return
	end

	local state = RuntimeState.CurrentState
	if state == "WaveRunning" then
		WaveManager.Update()
		local waveSnapshot = WaveManager.GetSnapshot()
		if waveSnapshot.CurrentState == "WaitingForClear" then
			RuntimeState.CurrentState = "WaitingForClear"
		elseif waveSnapshot.CurrentState == "Idle" then
			resetToIdle()
		end
	elseif state == "WaitingForClear" then
		local noActiveEnemies = #EnemyService.GetActiveEnemies() == 0
		WaveManager.Update()
		if noActiveEnemies and WaveManager.IsWaveComplete() then
			advanceAfterWaveComplete(definition)
		end
	elseif state == "BossTransition" then
		completeStage()
	end
end

function StageService.GetSnapshot(): Snapshot
	return StageRuntime.GetSnapshot(RuntimeState, getTotalWaveCount())
end

function StageService.GetBossStartRequest(): BossStartRequest?
	if not RuntimeState.BossStarted then
		return nil
	end

	local definition = getCurrentDefinition()
	if definition == nil or definition.BossId == nil then
		return nil
	end

	return table.freeze({
		StageId = definition.StageId,
		BossId = definition.BossId,
	})
end

function StageService.IsRunning(): boolean
	return IsInitialized and RuntimeState.Running
end

function StageService.Destroy(): ()
	WaveManager.Destroy()
	IsInitialized = false
	resetToIdle()
end

return table.freeze(StageService)
