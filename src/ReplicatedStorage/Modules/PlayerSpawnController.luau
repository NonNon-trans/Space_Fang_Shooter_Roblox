--!strict

local AircraftConfig = require(script.Parent.AircraftConfig)
local AircraftSelectionState = require(script.Parent.AircraftSelectionState)
local Logger = require(script.Parent.Logger)
local SharedTypes = require(script.Parent.SharedTypes)
local SpawnService = require(script.Parent.SpawnService)
local StateMachineModule = require(script.Parent.StateMachine)

type AircraftId = SharedTypes.AircraftId
type GameState = SharedTypes.GameState
type StateMachine = StateMachineModule.StateMachine
type PlayerSpawnedListener = (aircraft: Model, aircraftId: AircraftId) -> ()
type GameplayReadyListener = (aircraft: Model, aircraftId: AircraftId) -> ()

local Log = Logger.new("PlayerSpawnController")
local GAMEPLAY_SCENE_ID = "STAGE_INTRO"

local PlayerSpawnController = {}

local CurrentStateMachine: StateMachine? = nil
local StateDisconnect: (() -> ())? = nil
local TransitionRequester: ((sceneId: string) -> boolean)? = nil
local PlayerSpawnedListeners: { [number]: PlayerSpawnedListener } = {}
local GameplayReadyListeners: { [number]: GameplayReadyListener } = {}
local NextListenerId = 0
local IsInitialized = false
local IsSpawning = false
local LifecycleState = "Idle"

local function notifyPlayerSpawned(aircraft: Model, aircraftId: AircraftId): ()
	local listeners: { PlayerSpawnedListener } = {}
	for _, listener in PlayerSpawnedListeners do
		table.insert(listeners, listener)
	end
	for _, listener in listeners do
		local succeeded, failureReason = pcall(listener, aircraft, aircraftId)
		if not succeeded then
			Log:Warn("PlayerSpawned listener failed.", failureReason)
		end
	end
end

local function notifyGameplayReady(aircraft: Model, aircraftId: AircraftId): ()
	local listeners: { GameplayReadyListener } = {}
	for _, listener in GameplayReadyListeners do
		table.insert(listeners, listener)
	end
	for _, listener in listeners do
		local succeeded, failureReason = pcall(listener, aircraft, aircraftId)
		if not succeeded then
			Log:Warn("GameplayReady listener failed.", failureReason)
		end
	end
end

local function requestGameplayTransition(): boolean
	local requester = TransitionRequester
	if requester == nil then
		Log:Error("Gameplay transition failed: TransitionController is unavailable.")
		return false
	end
	local succeeded, transitionSucceeded = pcall(requester, GAMEPLAY_SCENE_ID)
	if not succeeded or not transitionSucceeded then
		Log:Error("Gameplay transition failed.", "SceneId:", GAMEPLAY_SCENE_ID)
		return false
	end
	return true
end

local function onGameStateChanged(state: GameState, _previousState: GameState): ()
	if state == "PLAYER_SPAWN" then
		PlayerSpawnController.SpawnSelectedAircraft()
	elseif state == "COMBAT" and not SpawnService.IsSpawned() then
		PlayerSpawnController.SpawnSelectedAircraft(false)
	end
end

function PlayerSpawnController.Initialize(
	stateMachine: StateMachine?,
	transitionRequester: ((sceneId: string) -> boolean)?
): boolean
	if IsInitialized then
		Log:Warn("Warning: Player Spawn is already initialized.")
		return true
	end
	if stateMachine == nil then
		Log:Warn("Warning: GameState is not initialized.")
		return false
	end
	if transitionRequester == nil then
		Log:Warn("Warning: TransitionController is not initialized.")
		return false
	end
	if not SpawnService.Initialize() then
		Log:Error("Player Spawn initialization failed: SpawnService is unavailable.")
		return false
	end

	CurrentStateMachine = stateMachine
	TransitionRequester = transitionRequester
	StateDisconnect = stateMachine:OnStateChanged(onGameStateChanged)
	IsInitialized = true
	LifecycleState = "Waiting"
	Log:Info("Initialize.")

	if stateMachine:GetState() == "PLAYER_SPAWN" then
		PlayerSpawnController.SpawnSelectedAircraft()
	elseif stateMachine:GetState() == "COMBAT" and not SpawnService.IsSpawned() then
		PlayerSpawnController.SpawnSelectedAircraft(false)
	end
	return true
end

function PlayerSpawnController.SpawnSelectedAircraft(transitionAfterSpawn: boolean?): boolean
	if not IsInitialized then
		Log:Warn("Warning: Player Spawn is not initialized.")
		return false
	end
	if IsSpawning or SpawnService.IsSpawned() then
		Log:Warn("Warning: Duplicate player spawn was rejected.")
		return false
	end
	local stateMachine = CurrentStateMachine
	if stateMachine == nil then
		Log:Warn("Warning: GameState is not initialized.")
		return false
	end
	local currentState = stateMachine:GetState()
	local shouldTransition = transitionAfterSpawn ~= false
	if currentState ~= "PLAYER_SPAWN" and (currentState ~= "COMBAT" or shouldTransition) then
		Log:Warn("Warning: Player spawn was rejected outside an allowed GameState.")
		return false
	end

	local selectedAircraft = AircraftSelectionState.GetAircraft()
	if selectedAircraft == nil then
		Log:Warn("Warning: SelectedAircraft is not set.")
		return false
	end
	if not AircraftConfig.IsValidAircraft(selectedAircraft) then
		Log:Warn("Warning: Invalid SelectedAircraft was rejected.", selectedAircraft)
		return false
	end
	local definition = AircraftConfig.GetAircraftConfig(selectedAircraft)
	if definition == nil then
		Log:Error("Player spawn failed: AircraftConfig is unavailable.", "AircraftId:", selectedAircraft)
		return false
	end

	IsSpawning = true
	LifecycleState = "SpawnRequested"
	Log:Info("Spawn Requested.", "AircraftId:", selectedAircraft)
	LifecycleState = "Spawning"
	local spawnResult = SpawnService.SpawnAircraft(selectedAircraft)
	local aircraft = spawnResult.Aircraft
	if not spawnResult.Success or aircraft == nil then
		IsSpawning = false
		LifecycleState = "Waiting"
		Log:Error("Player spawn failed.", "Reason:", spawnResult.Reason or "UNKNOWN")
		return false
	end

	LifecycleState = "SpawnCompleted"
	notifyPlayerSpawned(aircraft, selectedAircraft)
	if shouldTransition and not requestGameplayTransition() then
		SpawnService.Despawn()
		IsSpawning = false
		LifecycleState = "Waiting"
		return false
	end

	IsSpawning = false
	LifecycleState = "GameplayReady"
	Log:Info("Gameplay Ready.", "AircraftId:", selectedAircraft, "State:", stateMachine:GetState())
	notifyGameplayReady(aircraft, selectedAircraft)
	return true
end

function PlayerSpawnController.Despawn(): boolean
	if IsSpawning then
		return false
	end
	local despawned = SpawnService.Despawn()
	if despawned then
		LifecycleState = "Waiting"
	end
	return despawned
end

function PlayerSpawnController.GetCurrentAircraft(): Model?
	return SpawnService.GetCurrentAircraft()
end

function PlayerSpawnController.IsSpawned(): boolean
	return SpawnService.IsSpawned()
end

function PlayerSpawnController.OnPlayerSpawned(listener: PlayerSpawnedListener): () -> ()
	NextListenerId += 1
	local listenerId = NextListenerId
	local connected = true
	PlayerSpawnedListeners[listenerId] = listener
	return function(): ()
		if connected then
			connected = false
			PlayerSpawnedListeners[listenerId] = nil
		end
	end
end

function PlayerSpawnController.OnGameplayReady(listener: GameplayReadyListener): () -> ()
	NextListenerId += 1
	local listenerId = NextListenerId
	local connected = true
	GameplayReadyListeners[listenerId] = listener
	return function(): ()
		if connected then
			connected = false
			GameplayReadyListeners[listenerId] = nil
		end
	end
end

function PlayerSpawnController.GetSnapshot(): { [string]: any }
	local aircraft = SpawnService.GetCurrentAircraft()
	return {
		Initialized = IsInitialized,
		Spawning = IsSpawning,
		Spawned = aircraft ~= nil,
		LifecycleState = LifecycleState,
		CurrentAircraftId = if aircraft ~= nil then aircraft:GetAttribute("AircraftId") else nil,
	}
end

function PlayerSpawnController.Destroy(): ()
	if StateDisconnect ~= nil then
		StateDisconnect()
	end
	StateDisconnect = nil
	SpawnService.Destroy()
	table.clear(PlayerSpawnedListeners)
	table.clear(GameplayReadyListeners)
	CurrentStateMachine = nil
	TransitionRequester = nil
	IsInitialized = false
	IsSpawning = false
	LifecycleState = "Destroyed"
end

return PlayerSpawnController
