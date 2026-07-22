--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AircraftConfig = require(ReplicatedStorage.Modules.AircraftConfig)
local AircraftSelectionState = require(ReplicatedStorage.Modules.AircraftSelectionState)
local Logger = require(ReplicatedStorage.Modules.Logger)
local SharedTypes = require(ReplicatedStorage.Modules.SharedTypes)
local StateMachineModule = require(ReplicatedStorage.Modules.StateMachine)
local AircraftButton = require(script.Parent.AircraftButton)
local AircraftSelectionView = require(script.Parent.AircraftSelectionView)
local TransitionController = require(script.Parent.TransitionController)

type AircraftId = SharedTypes.AircraftId
type AircraftSelectionAction = SharedTypes.AircraftSelectionAction
type GameState = SharedTypes.GameState
type StateMachine = StateMachineModule.StateMachine
type AircraftListener = (aircraftId: AircraftId) -> ()
type TransitionListener = (sceneId: string) -> ()

local Log = Logger.new("AircraftSelectionController")
local AIRCRAFT_IDS: { AircraftId } = table.freeze({ "FANG", "RAPTOR", "BUSTER", "PHANTOM" })
local ACTIONS: { AircraftSelectionAction } = table.freeze({
	"FANG",
	"RAPTOR",
	"BUSTER",
	"PHANTOM",
	"CONFIRM",
	"BACK",
})
local STAGE_SELECT_SCENE_ID = "STAGE_SELECT"
local PLAY_MODE_SCENE_ID = "PLAY_MODE_SELECT"
local TRANSITION_DELAY_SECONDS = 0.2

local AircraftSelectionController = {}

local CurrentStateMachine: StateMachine? = nil
local StateDisconnect: (() -> ())? = nil
local ButtonControllers: { AircraftButton.AircraftButton } = {}
local AircraftListeners: { [number]: AircraftListener } = {}
local TransitionListeners: { [number]: TransitionListener } = {}
local NextListenerId = 0
local IsInitialized = false
local IsVisible = false
local InputLocked = false
local TransitionSent = false
local PendingSceneId: string? = nil
local Generation = 0
local LifecycleState = "Idle"

local function notifyAircraftSelected(aircraftId: AircraftId): ()
	local listeners: { AircraftListener } = {}
	for _, listener in AircraftListeners do
		table.insert(listeners, listener)
	end
	for _, listener in listeners do
		local succeeded, failureReason = pcall(listener, aircraftId)
		if not succeeded then
			Log:Warn("AircraftSelected listener failed.", failureReason)
		end
	end
end

local function notifyTransitionRequested(sceneId: string): ()
	local listeners: { TransitionListener } = {}
	for _, listener in TransitionListeners do
		table.insert(listeners, listener)
	end
	for _, listener in listeners do
		local succeeded, failureReason = pcall(listener, sceneId)
		if not succeeded then
			Log:Warn("TransitionRequested listener failed.", failureReason)
		end
	end
end

local function hideForExternalState(): ()
	AircraftSelectionView.Hide()
	IsVisible = false
end

local function restoreWaitingInput(): ()
	InputLocked = false
	TransitionSent = false
	PendingSceneId = nil
	LifecycleState = "WaitingInput"
	AircraftSelectionView.SetSelected(AircraftSelectionState.GetAircraft())
end

local function performTransition(generation: number, sceneId: string): ()
	if not IsInitialized or generation ~= Generation or TransitionSent or PendingSceneId ~= sceneId then
		return
	end

	local stateMachine = CurrentStateMachine
	if stateMachine == nil then
		Log:Error("Transition failed: GameState is unavailable.")
		restoreWaitingInput()
		return
	end
	if stateMachine:GetState() ~= "AIRCRAFT_SELECT" then
		Log:Error("Transition failed: Aircraft Selection is no longer active.")
		Generation += 1
		InputLocked = false
		PendingSceneId = nil
		LifecycleState = "Idle"
		return
	end

	TransitionSent = true
	LifecycleState = "TransitionRequested"
	Log:Info("Transition Requested.", "SceneId:", sceneId)
	notifyTransitionRequested(sceneId)

	TransitionController.Reset()
	local succeeded = TransitionController.RequestTransition(sceneId)
	if not succeeded then
		Log:Error("Transition failed.", "SceneId:", sceneId)
		restoreWaitingInput()
		return
	end

	LifecycleState = "Finished"
	PendingSceneId = nil
	Log:Info("GameState updated.", "State:", stateMachine:GetState())
end

local function requestTransition(sceneId: string): boolean
	if not IsInitialized or not IsVisible or InputLocked or LifecycleState ~= "WaitingInput" then
		return false
	end
	local stateMachine = CurrentStateMachine
	if stateMachine == nil then
		Log:Warn("Warning: GameState is not initialized.")
		return false
	end
	if stateMachine:GetState() ~= "AIRCRAFT_SELECT" then
		Log:Warn("Warning: Aircraft Selection input was rejected outside its GameState.")
		return false
	end

	InputLocked = true
	PendingSceneId = sceneId
	LifecycleState = if sceneId == STAGE_SELECT_SCENE_ID then "Confirmed" else "BackRequested"
	local generation = Generation
	task.delay(TRANSITION_DELAY_SECONDS, function(): ()
		performTransition(generation, sceneId)
	end)
	return true
end

local function handlePlayModeSelected(): ()
	local stateMachine = CurrentStateMachine
	if stateMachine == nil or stateMachine:GetState() ~= "AIRCRAFT_SELECT" then
		return
	end
	AircraftSelectionController.Show()
end

local function onGameStateChanged(state: GameState, _previousState: GameState): ()
	if state == "AIRCRAFT_SELECT" then
		handlePlayModeSelected()
		return
	end
	hideForExternalState()
end

local function destroyButtons(): ()
	for _, buttonController in ButtonControllers do
		buttonController:Destroy()
	end
	table.clear(ButtonControllers)
end

local function handleAction(action: AircraftSelectionAction): ()
	if action == "CONFIRM" then
		AircraftSelectionController.ConfirmSelection()
	elseif action == "BACK" then
		requestTransition(PLAY_MODE_SCENE_ID)
	else
		AircraftSelectionController.SelectAircraft(action)
	end
end

local function bindButtons(): boolean
	destroyButtons()
	for _, action in ACTIONS do
		local button = AircraftSelectionView.GetButton(action)
		if button == nil then
			Log:Error("Aircraft Selection UI button is unavailable.", "Action:", action)
			destroyButtons()
			return false
		end
		table.insert(ButtonControllers, AircraftButton.new(button, action, handleAction))
	end
	return true
end

local function getValidatedDefinitions(): AircraftConfig.AircraftDefinitionMap?
	local definitions = AircraftConfig.GetAllAircraftConfigs()
	if typeof(definitions) ~= "table" then
		Log:Error("AircraftConfig retrieval failed.")
		return nil
	end
	for _, aircraftId in AIRCRAFT_IDS do
		if AircraftConfig.GetAircraftConfig(aircraftId) == nil or definitions[aircraftId] == nil then
			Log:Error("AircraftConfig retrieval failed.", "AircraftId:", aircraftId)
			return nil
		end
	end
	return definitions
end

function AircraftSelectionController.Initialize(stateMachine: StateMachine?): boolean
	if IsInitialized then
		Log:Warn("Warning: Aircraft Selection is already initialized.")
		return true
	end
	if stateMachine == nil then
		Log:Warn("Warning: GameState is not initialized.")
		return false
	end

	local definitions = getValidatedDefinitions()
	if definitions == nil then
		return false
	end
	local player = Players.LocalPlayer
	if player == nil then
		Log:Error("Aircraft Selection initialization failed: LocalPlayer is unavailable.")
		return false
	end
	local playerGui = player:FindFirstChildOfClass("PlayerGui")
	if playerGui == nil then
		local value = player:WaitForChild("PlayerGui", 5)
		if value == nil or not value:IsA("PlayerGui") then
			Log:Error("Aircraft Selection initialization failed: PlayerGui is unavailable.")
			return false
		end
		playerGui = value
	end

	if not AircraftSelectionView.Initialize(playerGui, definitions) or not bindButtons() then
		AircraftSelectionView.Destroy()
		return false
	end

	CurrentStateMachine = stateMachine
	StateDisconnect = stateMachine:OnStateChanged(onGameStateChanged)
	IsInitialized = true
	LifecycleState = "Hidden"
	Log:Info("Aircraft Selection initialized.")

	if stateMachine:GetState() == "AIRCRAFT_SELECT" then
		handlePlayModeSelected()
	end
	return true
end

function AircraftSelectionController.Show(): boolean
	if not IsInitialized then
		Log:Warn("Warning: Aircraft Selection UI is not initialized.")
		return false
	end

	Generation += 1
	InputLocked = false
	TransitionSent = false
	PendingSceneId = nil
	LifecycleState = "WaitingInput"
	IsVisible = AircraftSelectionView.Show()
	if not IsVisible then
		LifecycleState = "Hidden"
		Log:Error("Aircraft Selection UI could not be displayed.")
		return false
	end

	if not AircraftSelectionView.SetSelected(AircraftSelectionState.GetAircraft()) then
		Log:Warn("Warning: Aircraft selection display could not be updated.")
	end
	return true
end

function AircraftSelectionController.Hide(): ()
	Generation += 1
	InputLocked = false
	TransitionSent = false
	PendingSceneId = nil
	LifecycleState = "Hidden"
	hideForExternalState()
end

function AircraftSelectionController.SelectAircraft(value: any): boolean
	if not AircraftConfig.IsValidAircraft(value) then
		Log:Warn("Warning: Invalid AircraftId was rejected.", value)
		return false
	end
	local aircraftId = value :: AircraftId
	if not IsInitialized or not IsVisible or InputLocked or LifecycleState ~= "WaitingInput" then
		Log:Warn("Warning: Aircraft selection is not currently available.")
		return false
	end
	local stateMachine = CurrentStateMachine
	if stateMachine == nil then
		Log:Warn("Warning: GameState is not initialized.")
		return false
	end
	if stateMachine:GetState() ~= "AIRCRAFT_SELECT" then
		Log:Warn("Warning: Aircraft selection was rejected outside its GameState.")
		return false
	end
	if AircraftConfig.GetAircraftConfig(aircraftId) == nil then
		Log:Warn("Warning: AircraftConfig is unavailable.", aircraftId)
		return false
	end
	if AircraftSelectionState.GetAircraft() == aircraftId then
		return AircraftSelectionView.SetSelected(aircraftId)
	end
	if not AircraftSelectionState.SetAircraft(aircraftId) then
		Log:Warn("Warning: Invalid AircraftId was rejected.", value)
		return false
	end
	if not AircraftSelectionView.SetSelected(aircraftId) then
		Log:Error("Aircraft selection display update failed.", "AircraftId:", aircraftId)
		return false
	end

	LifecycleState = "AircraftSelected"
	notifyAircraftSelected(aircraftId)
	Log:Info("Aircraft Selected.", "AircraftId:", aircraftId)
	LifecycleState = "WaitingInput"
	return true
end

function AircraftSelectionController.ConfirmSelection(): boolean
	if not IsInitialized or not IsVisible then
		Log:Warn("Warning: Aircraft confirmation is not currently available.")
		return false
	end
	if InputLocked then
		return PendingSceneId == STAGE_SELECT_SCENE_ID
	end
	local aircraftId = AircraftSelectionState.GetAircraft()
	if aircraftId == nil or AircraftConfig.GetAircraftConfig(aircraftId) == nil then
		Log:Warn("Warning: Aircraft confirmation requires a valid selection.")
		return false
	end

	Log:Info("Confirm.", "AircraftId:", aircraftId)
	return requestTransition(STAGE_SELECT_SCENE_ID)
end

function AircraftSelectionController.GetSelectedAircraft(): AircraftId?
	return AircraftSelectionState.GetAircraft()
end

function AircraftSelectionController.ClearSelection(): ()
	if InputLocked then
		return
	end
	AircraftSelectionState.Clear()
	if IsVisible then
		AircraftSelectionView.SetSelected(nil)
	end
end

function AircraftSelectionController.OnAircraftSelected(listener: AircraftListener): () -> ()
	NextListenerId += 1
	local listenerId = NextListenerId
	local connected = true
	AircraftListeners[listenerId] = listener
	return function(): ()
		if connected then
			connected = false
			AircraftListeners[listenerId] = nil
		end
	end
end

function AircraftSelectionController.OnTransitionRequested(listener: TransitionListener): () -> ()
	NextListenerId += 1
	local listenerId = NextListenerId
	local connected = true
	TransitionListeners[listenerId] = listener
	return function(): ()
		if connected then
			connected = false
			TransitionListeners[listenerId] = nil
		end
	end
end

function AircraftSelectionController.GetSnapshot(): { [string]: any }
	return {
		Initialized = IsInitialized,
		Visible = IsVisible,
		InputLocked = InputLocked,
		TransitionSent = TransitionSent,
		PendingSceneId = PendingSceneId,
		LifecycleState = LifecycleState,
		SelectedAircraft = AircraftSelectionState.GetAircraft(),
	}
end

function AircraftSelectionController.Destroy(): ()
	Generation += 1
	if StateDisconnect ~= nil then
		StateDisconnect()
	end
	StateDisconnect = nil
	destroyButtons()
	AircraftSelectionView.Destroy()
	table.clear(AircraftListeners)
	table.clear(TransitionListeners)
	CurrentStateMachine = nil
	IsInitialized = false
	IsVisible = false
	InputLocked = false
	TransitionSent = false
	PendingSceneId = nil
	LifecycleState = "Destroyed"
end

return AircraftSelectionController
