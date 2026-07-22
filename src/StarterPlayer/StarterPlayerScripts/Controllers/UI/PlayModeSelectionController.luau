--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Logger = require(ReplicatedStorage.Modules.Logger)
local PlayModeState = require(ReplicatedStorage.Modules.PlayModeState)
local SharedTypes = require(ReplicatedStorage.Modules.SharedTypes)
local StateMachineModule = require(ReplicatedStorage.Modules.StateMachine)
local PlayModeButton = require(script.Parent.PlayModeButton)
local PlayModeView = require(script.Parent.PlayModeView)
local TransitionController = require(script.Parent.TransitionController)

type GameState = SharedTypes.GameState
type PlayMode = SharedTypes.PlayMode
type PlayModeSelection = SharedTypes.PlayModeSelection
type StateMachine = StateMachineModule.StateMachine
type PlayModeListener = (mode: PlayMode) -> ()
type TransitionListener = (sceneId: string) -> ()

local Log = Logger.new("PlayModeSelectionController")
local SELECTIONS: { PlayModeSelection } = table.freeze({ "CAMPAIGN", "STAGE_SELECT", "BACK" })
local VALID_SELECTIONS: { [string]: boolean } = table.freeze({
	CAMPAIGN = true,
	STAGE_SELECT = true,
	BACK = true,
})
local TARGET_SCENES: { [PlayModeSelection]: string } = table.freeze({
	CAMPAIGN = "AIRCRAFT_SELECT",
	STAGE_SELECT = "AIRCRAFT_SELECT",
	BACK = "DIFFICULTY_SELECT",
})
local SELECTION_DELAY_SECONDS = 0.24

local PlayModeSelectionController = {}

local CurrentStateMachine: StateMachine? = nil
local StateDisconnect: (() -> ())? = nil
local ButtonControllers: { PlayModeButton.PlayModeButton } = {}
local PlayModeListeners: { [number]: PlayModeListener } = {}
local TransitionListeners: { [number]: TransitionListener } = {}
local NextListenerId = 0
local IsInitialized = false
local IsVisible = false
local InputLocked = false
local TransitionSent = false
local PendingSelection: PlayModeSelection? = nil
local Generation = 0
local LifecycleState = "Idle"

local function isValidSelection(value: any): boolean
	return typeof(value) == "string" and VALID_SELECTIONS[value] == true
end

local function notifyPlayModeSelected(mode: PlayMode): ()
	local listeners: { PlayModeListener } = {}
	for _, listener in PlayModeListeners do
		table.insert(listeners, listener)
	end
	for _, listener in listeners do
		local succeeded, failureReason = pcall(listener, mode)
		if not succeeded then
			Log:Warn("PlayModeSelected listener failed.", failureReason)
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
	PlayModeView.Hide()
	IsVisible = false
end

local function restoreWaitingInput(): ()
	InputLocked = false
	TransitionSent = false
	PendingSelection = nil
	LifecycleState = "WaitingInput"
	PlayModeView.SetSelected(PlayModeState.GetMode())
end

local function performTransition(generation: number, selection: PlayModeSelection): ()
	if not IsInitialized or generation ~= Generation or TransitionSent or PendingSelection ~= selection then
		return
	end

	local stateMachine = CurrentStateMachine
	if stateMachine == nil then
		Log:Error("Transition failed: GameState is unavailable.")
		restoreWaitingInput()
		return
	end
	if stateMachine:GetState() ~= "PLAY_MODE_SELECT" then
		Log:Error("Transition failed: PlayMode screen is no longer active.")
		Generation += 1
		InputLocked = false
		PendingSelection = nil
		LifecycleState = "Idle"
		return
	end

	local sceneId = TARGET_SCENES[selection]
	TransitionSent = true
	LifecycleState = "TransitionRequested"
	Log:Info("Transition requested.", "SceneId:", sceneId)
	notifyTransitionRequested(sceneId)

	TransitionController.Reset()
	local succeeded = TransitionController.RequestTransition(sceneId)
	if not succeeded then
		Log:Error("Transition failed.", "SceneId:", sceneId)
		restoreWaitingInput()
		return
	end

	LifecycleState = "Finished"
	PendingSelection = nil
	Log:Info("GameState updated.", "State:", stateMachine:GetState())
end

local function handleDifficultySelectionCompleted(): ()
	local stateMachine = CurrentStateMachine
	if stateMachine == nil or stateMachine:GetState() ~= "PLAY_MODE_SELECT" then
		return
	end
	PlayModeSelectionController.Show()
end

local function onGameStateChanged(state: GameState, _previousState: GameState): ()
	if state == "PLAY_MODE_SELECT" then
		-- PLAY_MODE_SELECT到達をDifficultySelectionCompletedとして受信する。
		handleDifficultySelectionCompleted()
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

local function bindButtons(): boolean
	destroyButtons()
	for _, selection in SELECTIONS do
		local button = PlayModeView.GetButton(selection)
		if button == nil then
			Log:Error("PlayMode UI button is unavailable.", "Selection:", selection)
			destroyButtons()
			return false
		end
		table.insert(ButtonControllers, PlayModeButton.new(button, selection, function(value: PlayModeSelection): ()
			PlayModeSelectionController.SelectMode(value)
		end))
	end
	return true
end

function PlayModeSelectionController.Initialize(stateMachine: StateMachine?): boolean
	if IsInitialized then
		Log:Warn("Warning: PlayMode is already initialized.")
		return true
	end
	if stateMachine == nil then
		Log:Warn("Warning: GameState is not initialized.")
		return false
	end

	local player = Players.LocalPlayer
	if player == nil then
		Log:Error("PlayMode initialization failed: LocalPlayer is unavailable.")
		return false
	end
	local playerGui = player:FindFirstChildOfClass("PlayerGui")
	if playerGui == nil then
		local value = player:WaitForChild("PlayerGui", 5)
		if value == nil or not value:IsA("PlayerGui") then
			Log:Error("PlayMode initialization failed: PlayerGui is unavailable.")
			return false
		end
		playerGui = value
	end

	if not PlayModeView.Initialize(playerGui) or not bindButtons() then
		PlayModeView.Destroy()
		return false
	end

	CurrentStateMachine = stateMachine
	StateDisconnect = stateMachine:OnStateChanged(onGameStateChanged)
	IsInitialized = true
	LifecycleState = "Hidden"
	Log:Info("PlayMode initialized.")

	if stateMachine:GetState() == "PLAY_MODE_SELECT" then
		handleDifficultySelectionCompleted()
	end
	return true
end

function PlayModeSelectionController.Show(): boolean
	if not IsInitialized then
		Log:Warn("Warning: PlayMode UI is not initialized.")
		return false
	end

	Generation += 1
	InputLocked = false
	TransitionSent = false
	PendingSelection = nil
	LifecycleState = "WaitingInput"
	IsVisible = PlayModeView.Show()
	if not IsVisible then
		LifecycleState = "Hidden"
		Log:Error("PlayMode UI could not be displayed.")
		return false
	end

	if not PlayModeView.SetSelected(PlayModeState.GetMode()) then
		Log:Warn("Warning: PlayMode selection style could not be updated.")
	end
	return true
end

function PlayModeSelectionController.Hide(): ()
	Generation += 1
	InputLocked = false
	TransitionSent = false
	PendingSelection = nil
	LifecycleState = "Hidden"
	hideForExternalState()
end

function PlayModeSelectionController.SelectMode(value: any): boolean
	if not isValidSelection(value) then
		Log:Warn("Warning: Invalid PlayMode was rejected.", value)
		return false
	end
	local selection = value :: PlayModeSelection

	if not IsInitialized or not IsVisible then
		Log:Warn("Warning: PlayMode selection is not currently available.")
		return false
	end
	if InputLocked then
		return PendingSelection == selection
	end
	if LifecycleState ~= "WaitingInput" then
		Log:Warn("Warning: PlayMode selection is not currently available.")
		return false
	end

	local stateMachine = CurrentStateMachine
	if stateMachine == nil then
		Log:Warn("Warning: GameState is not initialized.")
		return false
	end
	if stateMachine:GetState() ~= "PLAY_MODE_SELECT" then
		Log:Warn("Warning: PlayMode selection was rejected outside its GameState.")
		return false
	end

	if selection ~= "BACK" then
		local mode = selection :: PlayMode
		if not PlayModeState.SetMode(mode) then
			Log:Warn("Warning: Invalid PlayMode was rejected.", value)
			return false
		end
		notifyPlayModeSelected(mode)
	end

	InputLocked = true
	PendingSelection = selection
	LifecycleState = "ModeSelected"
	PlayModeView.SetSelected(selection)
	Log:Info("Mode selected.", "Mode:", selection)

	local generation = Generation
	task.delay(SELECTION_DELAY_SECONDS, function(): ()
		performTransition(generation, selection)
	end)
	return true
end

function PlayModeSelectionController.GetSelectedMode(): PlayMode?
	return PlayModeState.GetMode()
end

function PlayModeSelectionController.ClearSelection(): ()
	if InputLocked then
		return
	end
	PlayModeState.Clear()
	if IsVisible then
		PlayModeView.SetSelected(nil)
	end
end

function PlayModeSelectionController.OnPlayModeSelected(listener: PlayModeListener): () -> ()
	NextListenerId += 1
	local listenerId = NextListenerId
	local connected = true
	PlayModeListeners[listenerId] = listener
	return function(): ()
		if connected then
			connected = false
			PlayModeListeners[listenerId] = nil
		end
	end
end

function PlayModeSelectionController.OnTransitionRequested(listener: TransitionListener): () -> ()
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

function PlayModeSelectionController.GetSnapshot(): { [string]: any }
	return {
		Initialized = IsInitialized,
		Visible = IsVisible,
		InputLocked = InputLocked,
		TransitionSent = TransitionSent,
		PendingSelection = PendingSelection,
		LifecycleState = LifecycleState,
		SelectedMode = PlayModeState.GetMode(),
	}
end

-- 第1部のAPI名との互換エイリアス。
PlayModeSelectionController.SelectPlayMode = PlayModeSelectionController.SelectMode
PlayModeSelectionController.GetSelectedPlayMode = PlayModeSelectionController.GetSelectedMode

function PlayModeSelectionController.Destroy(): ()
	Generation += 1
	if StateDisconnect ~= nil then
		StateDisconnect()
	end
	StateDisconnect = nil
	destroyButtons()
	PlayModeView.Destroy()
	table.clear(PlayModeListeners)
	table.clear(TransitionListeners)
	CurrentStateMachine = nil
	IsInitialized = false
	IsVisible = false
	InputLocked = false
	TransitionSent = false
	PendingSelection = nil
	LifecycleState = "Destroyed"
end

return PlayModeSelectionController
