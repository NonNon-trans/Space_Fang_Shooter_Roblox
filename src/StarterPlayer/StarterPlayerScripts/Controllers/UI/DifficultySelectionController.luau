--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DifficultyState = require(ReplicatedStorage.Modules.DifficultyState)
local Logger = require(ReplicatedStorage.Modules.Logger)
local SharedTypes = require(ReplicatedStorage.Modules.SharedTypes)
local StateMachineModule = require(ReplicatedStorage.Modules.StateMachine)
local DifficultyButton = require(script.Parent.DifficultyButton)
local DifficultyView = require(script.Parent.DifficultyView)
local TransitionController = require(script.Parent.TransitionController)

type Difficulty = SharedTypes.Difficulty
type GameState = SharedTypes.GameState
type StateMachine = StateMachineModule.StateMachine
type DifficultyListener = (difficulty: Difficulty) -> ()
type TransitionListener = (sceneId: string) -> ()

local Log = Logger.new("DifficultySelectionController")
local DIFFICULTIES: { Difficulty } = table.freeze({ "EASY", "NORMAL", "HARD" })
local TARGET_SCENE_ID = "PLAY_MODE_SELECT"
local SELECTION_DELAY_SECONDS = 0.24

local DifficultySelectionController = {}

local CurrentStateMachine: StateMachine? = nil
local StateDisconnect: (() -> ())? = nil
local ButtonControllers: { DifficultyButton.DifficultyButton } = {}
local DifficultyListeners: { [number]: DifficultyListener } = {}
local TransitionListeners: { [number]: TransitionListener } = {}
local NextListenerId = 0
local IsInitialized = false
local IsVisible = false
local InputLocked = false
local TransitionSent = false
local Generation = 0
local LifecycleState = "Idle"

local function notifyDifficultySelected(difficulty: Difficulty): ()
	local listeners: { DifficultyListener } = {}
	for _, listener in DifficultyListeners do
		table.insert(listeners, listener)
	end
	for _, listener in listeners do
		local succeeded, failureReason = pcall(listener, difficulty)
		if not succeeded then
			Log:Warn("DifficultySelected listener failed.", failureReason)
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
	DifficultyView.Hide()
	IsVisible = false
end

local function handleMainMenuOpened(): ()
	Generation += 1
	InputLocked = false
	TransitionSent = false
	LifecycleState = "Idle"
	hideForExternalState()

	local stateMachine = CurrentStateMachine
	if stateMachine == nil then
		Log:Warn("Warning: MainMenuOpened was ignored because GameState is unavailable.")
		return
	end
	if stateMachine:GetState() ~= "MAIN_MENU" then
		return
	end
	if not stateMachine:Transition("DIFFICULTY_SELECT") then
		Log:Error("Difficulty GameState update failed.")
		return
	end
	Log:Info("GameState updated.", "State:", stateMachine:GetState())
end

local function performTransition(generation: number): ()
	if not IsInitialized or generation ~= Generation or TransitionSent then
		return
	end

	local stateMachine = CurrentStateMachine
	if stateMachine == nil then
		LifecycleState = "Finished"
		TransitionSent = true
		Log:Error("Transition failed: GameState is unavailable.")
		return
	end
	if stateMachine:GetState() ~= "DIFFICULTY_SELECT" then
		LifecycleState = "Finished"
		TransitionSent = true
		Log:Error("Transition failed: Difficulty screen is no longer active.")
		return
	end

	TransitionSent = true
	LifecycleState = "TransitionRequested"
	Log:Info("Transition requested.", "SceneId:", TARGET_SCENE_ID)
	notifyTransitionRequested(TARGET_SCENE_ID)

	TransitionController.Reset()
	local succeeded = TransitionController.RequestTransition(TARGET_SCENE_ID)
	if not succeeded then
		LifecycleState = "Finished"
		Log:Error("Transition failed.", "SceneId:", TARGET_SCENE_ID)
		return
	end

	LifecycleState = "Finished"
	Log:Info("GameState updated.", "State:", stateMachine:GetState())
end

local function onGameStateChanged(state: GameState, _previousState: GameState): ()
	if state == "MAIN_MENU" then
		-- MAIN_MENUへの遷移を、仕様上のMainMenuOpened受信として扱う。
		handleMainMenuOpened()
		return
	end

	if state == "DIFFICULTY_SELECT" then
		DifficultySelectionController.Show()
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
	for _, difficulty in DIFFICULTIES do
		local button = DifficultyView.GetButton(difficulty)
		if button == nil then
			Log:Error("Difficulty UI button is unavailable.", "Difficulty:", difficulty)
			destroyButtons()
			return false
		end
		table.insert(ButtonControllers, DifficultyButton.new(button, difficulty, function(selected: Difficulty): ()
			DifficultySelectionController.SelectDifficulty(selected)
		end))
	end
	return true
end

function DifficultySelectionController.Initialize(stateMachine: StateMachine?): boolean
	DifficultySelectionController.Destroy()
	if stateMachine == nil then
		Log:Warn("Warning: GameState is not initialized.")
		return false
	end

	local player = Players.LocalPlayer
	if player == nil then
		Log:Error("Difficulty initialization failed: LocalPlayer is unavailable.")
		return false
	end
	local playerGui = player:FindFirstChildOfClass("PlayerGui")
	if playerGui == nil then
		local value = player:WaitForChild("PlayerGui", 5)
		if value == nil or not value:IsA("PlayerGui") then
			Log:Error("Difficulty initialization failed: PlayerGui is unavailable.")
			return false
		end
		playerGui = value
	end

	if not DifficultyView.Initialize(playerGui) or not bindButtons() then
		DifficultyView.Destroy()
		return false
	end

	CurrentStateMachine = stateMachine
	StateDisconnect = stateMachine:OnStateChanged(onGameStateChanged)
	IsInitialized = true
	LifecycleState = "Idle"
	Log:Info("Difficulty initialized.")

	if stateMachine:GetState() == "MAIN_MENU" then
		handleMainMenuOpened()
	elseif stateMachine:GetState() == "DIFFICULTY_SELECT" then
		DifficultySelectionController.Show()
	end
	return true
end

function DifficultySelectionController.Show(): boolean
	if not IsInitialized then
		Log:Warn("Warning: Difficulty UI is not initialized.")
		return false
	end

	Generation += 1
	InputLocked = false
	TransitionSent = false
	LifecycleState = "WaitingInput"
	IsVisible = DifficultyView.Show()
	if not IsVisible then
		LifecycleState = "Idle"
		Log:Error("Difficulty UI could not be displayed.")
		return false
	end

	if not DifficultyView.SetSelected(DifficultyState.GetDifficulty()) then
		Log:Warn("Warning: Difficulty selection style could not be updated.")
	end
	return true
end

function DifficultySelectionController.Hide(): ()
	Generation += 1
	InputLocked = false
	TransitionSent = false
	LifecycleState = "Idle"
	hideForExternalState()
end

function DifficultySelectionController.SelectDifficulty(value: any): boolean
	if not DifficultyState.IsValidDifficulty(value) then
		Log:Warn("Warning: Invalid difficulty was rejected.", value)
		return false
	end
	local difficulty = value :: Difficulty

	if not IsInitialized or not IsVisible then
		Log:Warn("Warning: Difficulty selection is not currently available.")
		return false
	end
	if InputLocked then
		return DifficultyState.GetDifficulty() == difficulty
	end
	if LifecycleState ~= "WaitingInput" then
		Log:Warn("Warning: Difficulty selection is not currently available.")
		return false
	end

	local stateMachine = CurrentStateMachine
	if stateMachine == nil then
		Log:Warn("Warning: GameState is not initialized.")
		return false
	end
	if stateMachine:GetState() ~= "DIFFICULTY_SELECT" then
		Log:Warn("Warning: Difficulty selection was rejected outside its GameState.")
		return false
	end

	if not DifficultyState.SetDifficulty(difficulty) then
		Log:Warn("Warning: Invalid difficulty was rejected.", value)
		return false
	end

	InputLocked = true
	LifecycleState = "DifficultySelected"
	DifficultyView.SetSelected(difficulty)
	Log:Info("Difficulty selected.", "Difficulty:", difficulty)
	notifyDifficultySelected(difficulty)

	local generation = Generation
	task.delay(SELECTION_DELAY_SECONDS, function(): ()
		performTransition(generation)
	end)
	return true
end

function DifficultySelectionController.GetSelectedDifficulty(): Difficulty?
	return DifficultyState.GetDifficulty()
end

function DifficultySelectionController.ClearSelection(): ()
	if InputLocked then
		return
	end
	DifficultyState.Clear()
	if IsVisible then
		DifficultyView.SetSelected(nil)
	end
end

function DifficultySelectionController.OnDifficultySelected(listener: DifficultyListener): () -> ()
	NextListenerId += 1
	local listenerId = NextListenerId
	local connected = true
	DifficultyListeners[listenerId] = listener
	return function(): ()
		if connected then
			connected = false
			DifficultyListeners[listenerId] = nil
		end
	end
end

function DifficultySelectionController.OnTransitionRequested(listener: TransitionListener): () -> ()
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

function DifficultySelectionController.GetSnapshot(): { [string]: any }
	return {
		Initialized = IsInitialized,
		Visible = IsVisible,
		InputLocked = InputLocked,
		TransitionSent = TransitionSent,
		LifecycleState = LifecycleState,
		SelectedDifficulty = DifficultyState.GetDifficulty(),
	}
end

function DifficultySelectionController.Destroy(): ()
	Generation += 1
	if StateDisconnect ~= nil then
		StateDisconnect()
	end
	StateDisconnect = nil
	destroyButtons()
	DifficultyView.Destroy()
	table.clear(DifficultyListeners)
	table.clear(TransitionListeners)
	CurrentStateMachine = nil
	IsInitialized = false
	IsVisible = false
	InputLocked = false
	TransitionSent = false
	LifecycleState = "Idle"
end

return DifficultySelectionController
