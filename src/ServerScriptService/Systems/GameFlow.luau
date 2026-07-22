--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Modules = ReplicatedStorage.Modules
local Systems = ServerScriptService.Systems

local GameConfig = require(Modules.GameConfig)
local GameRuntime = require(Systems.GameRuntime)
local WaveManager = require(Systems.WaveManager)

type GameDefinition = GameConfig.GameDefinition
type Runtime = GameRuntime.Runtime

export type GameState = GameRuntime.GameState
export type Snapshot = GameRuntime.Snapshot

local GameFlow = {}

local RuntimeState: Runtime = GameRuntime.New()
local ConfigOverride: GameDefinition? = nil
local IsInitialized = false

local function isValidDefinition(definition: any): boolean
	return typeof(definition) == "table"
		and typeof(definition.GameId) == "string"
		and definition.GameId ~= ""
		and typeof(definition.DisplayName) == "string"
		and definition.DisplayName ~= ""
		and typeof(definition.FirstWaveId) == "string"
		and definition.FirstWaveId ~= ""
		and definition.ClearCondition == "ALL_WAVES_COMPLETED"
		and definition.FailureCondition == "NONE"
end

local function resolveDefinition(gameId: string?): GameDefinition?
	local override = ConfigOverride
	if override ~= nil then
		local requestedId = gameId or override.GameId
		if requestedId == override.GameId then
			return override
		end
	end

	return GameConfig.Get(gameId or GameConfig.DefaultGameId)
end

local function resetToIdle(): ()
	GameRuntime.Reset(RuntimeState)
end

local function applyDeltaTime(deltaTime: number?): ()
	if deltaTime == nil
		or deltaTime ~= deltaTime
		or deltaTime == math.huge
		or deltaTime == -math.huge
		or deltaTime < 0
	then
		return
	end

	RuntimeState.ElapsedTime += deltaTime
end

local function completeGame(): ()
	RuntimeState.CurrentState = "Completed"
	RuntimeState.IsGameClear = true
	RuntimeState.IsGameOver = false
end

function GameFlow.Initialize(config: GameDefinition?): boolean
	if IsInitialized then
		return true
	end

	if config ~= nil and not isValidDefinition(config) then
		return false
	end

	ConfigOverride = config
	resetToIdle()
	IsInitialized = true
	return true
end

function GameFlow.StartGame(gameId: string?): boolean
	if not IsInitialized or RuntimeState.CurrentState ~= "Idle" then
		return false
	end

	local definition = resolveDefinition(gameId)
	if definition == nil or not isValidDefinition(definition) then
		return false
	end

	RuntimeState.CurrentState = "Preparing"
	RuntimeState.CurrentWaveId = definition.FirstWaveId
	RuntimeState.StartTimestamp = os.clock()
	RuntimeState.ElapsedTime = 0
	RuntimeState.IsGameClear = false
	RuntimeState.IsGameOver = false

	if not WaveManager.Initialize() or not WaveManager.StartWave(definition.FirstWaveId) then
		WaveManager.Destroy()
		resetToIdle()
		return false
	end

	return true
end

function GameFlow.Update(deltaTime: number?): ()
	if not IsInitialized then
		return
	end

	local state = RuntimeState.CurrentState
	if state == "Preparing" then
		applyDeltaTime(deltaTime)
		WaveManager.Update()

		local waveSnapshot = WaveManager.GetSnapshot()
		RuntimeState.CurrentWaveId = waveSnapshot.CurrentWaveId
		if waveSnapshot.CurrentState == "Idle" then
			resetToIdle()
		else
			RuntimeState.CurrentState = "Playing"
		end
	elseif state == "Playing" then
		applyDeltaTime(deltaTime)

		if WaveManager.IsWaveComplete() then
			completeGame()
			return
		end

		WaveManager.Update()
		local waveSnapshot = WaveManager.GetSnapshot()
		RuntimeState.CurrentWaveId = waveSnapshot.CurrentWaveId

		if WaveManager.IsWaveComplete() then
			completeGame()
		elseif waveSnapshot.CurrentState == "Idle" then
			resetToIdle()
		end
	elseif state == "Completed" or state == "GameOver" then
		WaveManager.Destroy()
		resetToIdle()
	end
end

function GameFlow.IsGameComplete(): boolean
	return RuntimeState.CurrentState == "Completed" or RuntimeState.CurrentState == "GameOver"
end

function GameFlow.GetSnapshot(): Snapshot
	return GameRuntime.GetSnapshot(RuntimeState)
end

function GameFlow.Destroy(): ()
	WaveManager.Destroy()
	ConfigOverride = nil
	IsInitialized = false
	resetToIdle()
end

return table.freeze(GameFlow)
