--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Logger = require(ReplicatedStorage.Modules.Logger)
local SharedTypes = require(ReplicatedStorage.Modules.SharedTypes)
local StageDatabase = require(ReplicatedStorage.Modules.StageDatabase)
local StageSelectionService = require(ReplicatedStorage.Modules.StageSelectionService)
local StateMachineModule = require(ReplicatedStorage.Modules.StateMachine)
local StageSelectionView = require(script.Parent.StageSelectionView)
local TransitionController = require(script.Parent.TransitionController)

type GameState = SharedTypes.GameState
type StageId = StageDatabase.StageId
type StateMachine = StateMachineModule.StateMachine
type StageSelectedListener = (stageId: StageId) -> ()
type TransitionListener = (sceneId: string) -> ()

local Log = Logger.new("StageSelectionController")
local CONFIRM_SCENE = "COMBAT"
local BACK_SCENE = "AIRCRAFT_SELECT"
local TRANSITION_DELAY_SECONDS = 0.2

local StageSelectionController = {}

local CurrentStateMachine: StateMachine? = nil
local StateDisconnect: (() -> ())? = nil
local ButtonConnections: { RBXScriptConnection } = {}
local StageListeners: { [number]: StageSelectedListener } = {}
local TransitionListeners: { [number]: TransitionListener } = {}
local NextListenerId = 0
local Initialized = false
local Enabled = false
local Destroyed = false
local InputLocked = false
local TransitionSent = false
local PendingScene: string? = nil
local Generation = 0
local LifecycleState = "Idle"

local function notify<T>(listeners: { [number]: T }, ...: any): ()
	local snapshot: { T } = {}
	for _, listener in listeners do
		table.insert(snapshot, listener)
	end
	for _, listener in snapshot do
		local succeeded, failureReason = pcall(listener :: any, ...)
		if not succeeded then
			Log:Warn("Warning: Stage Selection listener failed.", failureReason)
		end
	end
end

local function subscribe<T>(listeners: { [number]: T }, listener: T): () -> ()
	NextListenerId += 1
	local id = NextListenerId
	local connected = true
	listeners[id] = listener
	return function(): ()
		if connected then
			connected = false
			listeners[id] = nil
		end
	end
end

local function disconnectButtons(): ()
	for _, connection in ButtonConnections do
		connection:Disconnect()
	end
	table.clear(ButtonConnections)
end

local function restoreInput(): ()
	InputLocked = false
	TransitionSent = false
	PendingScene = nil
	LifecycleState = if Enabled then "WaitingInput" else "Disabled"
end

local function performTransition(generation: number, sceneId: string): ()
	if not Initialized or Destroyed or not Enabled or generation ~= Generation or PendingScene ~= sceneId or TransitionSent then
		return
	end
	local stateMachine = CurrentStateMachine
	if stateMachine == nil or stateMachine:GetState() ~= "STAGE_SELECT" then
		Log:Warn("Warning: Stage Selection transition was rejected outside its GameState.")
		restoreInput()
		return
	end
	TransitionSent = true
	LifecycleState = "TransitionRequested"
	notify(TransitionListeners, sceneId)
	Log:Info("Transition requested.", "SceneId:", sceneId)
	TransitionController.Reset()
	if not TransitionController.RequestTransition(sceneId) then
		Log:Warn("Warning: Stage Selection transition failed.", sceneId)
		restoreInput()
		return
	end
	LifecycleState = "Finished"
	PendingScene = nil
	Log:Info("GameState updated.", "State:", stateMachine:GetState())
end

local function requestTransition(sceneId: string): boolean
	if not Initialized or Destroyed or not Enabled or InputLocked or LifecycleState ~= "WaitingInput" then
		return false
	end
	local stateMachine = CurrentStateMachine
	if stateMachine == nil or stateMachine:GetState() ~= "STAGE_SELECT" then
		Log:Warn("Warning: Stage Selection input was rejected outside its GameState.")
		return false
	end
	InputLocked = true
	PendingScene = sceneId
	LifecycleState = if sceneId == CONFIRM_SCENE then "Confirmed" else "BackRequested"
	local generation = Generation
	task.delay(TRANSITION_DELAY_SECONDS, function(): ()
		performTransition(generation, sceneId)
	end)
	return true
end

local function bindButtons(): boolean
	disconnectButtons()
	for _, definition in StageDatabase.GetAllStages() do
		local button = StageSelectionView.GetStageButton(definition.StageId)
		if button == nil then
			Log:Warn("Warning: Stage button is unavailable.", definition.StageId)
			disconnectButtons()
			return false
		end
		table.insert(ButtonConnections, button.Activated:Connect(function(): ()
			StageSelectionController.SelectStage(definition.StageId)
		end))
	end
	local confirm = StageSelectionView.GetConfirmButton()
	local back = StageSelectionView.GetBackButton()
	if confirm == nil or back == nil then
		Log:Warn("Warning: Stage Selection action buttons are unavailable.")
		disconnectButtons()
		return false
	end
	table.insert(ButtonConnections, confirm.Activated:Connect(function(): ()
		StageSelectionController.Confirm()
	end))
	table.insert(ButtonConnections, back.Activated:Connect(function(): ()
		StageSelectionController.Back()
	end))
	return true
end

local function onGameStateChanged(state: GameState, _previousState: GameState): ()
	if state == "STAGE_SELECT" then
		StageSelectionController.Enable()
	else
		StageSelectionController.Disable()
	end
end

function StageSelectionController.Initialize(stateMachine: StateMachine?): boolean
	if Initialized and not Destroyed then
		Log:Warn("Warning: Stage Selection is already initialized.")
		return true
	end
	if stateMachine == nil then
		Log:Warn("Warning: GameState is not initialized.")
		return false
	end
	local player = Players.LocalPlayer
	if player == nil then
		Log:Warn("Warning: LocalPlayer is unavailable.")
		return false
	end
	local playerGui = player:FindFirstChildOfClass("PlayerGui")
	if playerGui == nil then
		local value = player:WaitForChild("PlayerGui", 5)
		if value == nil or not value:IsA("PlayerGui") then
			Log:Warn("Warning: PlayerGui is unavailable.")
			return false
		end
		playerGui = value
	end
	if not StageSelectionService.Initialize(stateMachine) then
		return false
	end
	local definitions = StageDatabase.GetAllStages()
	if not StageSelectionView.Initialize(playerGui, definitions, function(stageId: StageId): boolean
		return StageSelectionService.IsUnlocked(stageId)
	end) or not bindButtons() then
		StageSelectionView.Destroy()
		StageSelectionService.Destroy()
		return false
	end

	CurrentStateMachine = stateMachine
	StateDisconnect = stateMachine:OnStateChanged(onGameStateChanged)
	Initialized = true
	Enabled = false
	Destroyed = false
	InputLocked = false
	TransitionSent = false
	LifecycleState = "Disabled"
	Log:Info("Stage Selection initialized.")
	if stateMachine:GetState() == "STAGE_SELECT" then
		StageSelectionController.Enable()
	end
	return true
end

function StageSelectionController.Enable(): boolean
	if not Initialized or Destroyed then
		Log:Warn("Warning: Stage Selection cannot be enabled after Destroy.")
		return false
	end
	if Enabled then
		return true
	end
	if not StageSelectionService.Enable() then
		Log:Warn("Warning: Stage Selection service could not be enabled.")
		return false
	end
	for _, definition in StageDatabase.GetAllStages() do
		if not StageSelectionView.SetStageUnlocked(definition.StageId, StageSelectionService.IsUnlocked(definition.StageId)) then
			Log:Warn("Warning: Stage unlock display could not be refreshed.", definition.StageId)
			StageSelectionService.Disable()
			return false
		end
	end
	if not StageSelectionView.Show() then
		Log:Warn("Warning: Stage Selection UI could not be enabled.")
		StageSelectionService.Disable()
		return false
	end
	Generation += 1
	Enabled = true
	restoreInput()
	local selected = StageSelectionService.GetSelectedStage()
	if selected ~= nil and not StageSelectionService.IsUnlocked(selected) then
		StageSelectionService.Reset()
		selected = nil
	end
	if not StageSelectionView.SetSelected(selected) then
		Log:Warn("Warning: Stage selection display could not be restored.")
		StageSelectionController.Disable()
		return false
	end
	Log:Info("Stage Selection enabled.")
	return true
end

function StageSelectionController.Disable(): boolean
	if not Initialized or Destroyed then
		return false
	end
	if not Enabled then
		return true
	end
	Generation += 1
	Enabled = false
	InputLocked = false
	TransitionSent = false
	PendingScene = nil
	LifecycleState = "Disabled"
	StageSelectionView.Hide()
	StageSelectionService.Disable()
	return true
end

function StageSelectionController.Update(deltaTime: any): boolean
	if not Initialized or Destroyed or not Enabled then
		return false
	end
	return StageSelectionService.Update(deltaTime)
end

function StageSelectionController.SelectStage(stageId: any): boolean
	if not Initialized or Destroyed then
		Log:Warn("Warning: SelectStage was ignored after Destroy.")
		return false
	end
	if not Enabled or InputLocked then
		return false
	end
	if not StageDatabase.IsValidStage(stageId) then
		Log:Warn("Warning: Unknown StageId was rejected.", stageId)
		return false
	end
	local current = StageSelectionService.GetSelectedStage()
	if current == stageId then
		return true
	end
	if not StageSelectionService.SelectStage(stageId) then
		return false
	end
	local selected = StageSelectionService.GetSelectedStage()
	if selected == nil or not StageSelectionView.SetSelected(selected) then
		Log:Warn("Warning: Stage Selection display update failed.")
		StageSelectionService.Reset()
		return false
	end
	notify(StageListeners, selected)
	Log:Info("Stage selected.", "StageId:", selected)
	return true
end

function StageSelectionController.Confirm(): boolean
	if not Initialized or Destroyed then
		Log:Warn("Warning: Confirm was ignored after Destroy.")
		return false
	end
	if InputLocked then
		return PendingScene == CONFIRM_SCENE
	end
	local selected = StageSelectionService.GetSelectedStage()
	if selected == nil or not StageSelectionService.IsUnlocked(selected) then
		Log:Warn("Warning: Confirm requires an unlocked Stage selection.")
		return false
	end
	return requestTransition(CONFIRM_SCENE)
end

function StageSelectionController.Back(): boolean
	if not Initialized or Destroyed then
		Log:Warn("Warning: Back was ignored after Destroy.")
		return false
	end
	if InputLocked then
		return PendingScene == BACK_SCENE
	end
	return requestTransition(BACK_SCENE)
end

function StageSelectionController.GetSelectedStage(): StageId?
	if not Initialized or Destroyed then
		Log:Warn("Warning: GetSelectedStage was ignored after Destroy.")
		return nil
	end
	return StageSelectionService.GetSelectedStage()
end

function StageSelectionController.IsUnlocked(stageId: any): boolean
	if not Initialized or Destroyed then
		Log:Warn("Warning: IsUnlocked was ignored after Destroy.")
		return false
	end
	return StageSelectionService.IsUnlocked(stageId)
end

function StageSelectionController.Reset(): ()
	if not Initialized or Destroyed then
		Log:Warn("Warning: Reset was ignored after Destroy.")
		return
	end
	Generation += 1
	restoreInput()
	StageSelectionService.Reset()
	StageSelectionView.SetSelected(nil)
end

function StageSelectionController.OnStageSelected(listener: StageSelectedListener): () -> ()
	return subscribe(StageListeners, listener)
end

function StageSelectionController.OnTransitionRequested(listener: TransitionListener): () -> ()
	return subscribe(TransitionListeners, listener)
end

function StageSelectionController.GetSnapshot(): { [string]: any }
	local service = StageSelectionService.GetSnapshot()
	local view = StageSelectionView.GetSnapshot()
	return {
		Initialized = Initialized,
		Enabled = Enabled,
		Destroyed = Destroyed,
		InputLocked = InputLocked,
		TransitionSent = TransitionSent,
		PendingScene = PendingScene,
		LifecycleState = LifecycleState,
		SelectedStage = service.SelectedStage,
		Visible = view.Visible,
		ConfirmEnabled = view.ConfirmEnabled,
		StageCount = view.StageCount,
		LockedStages = view.LockedStages,
	}
end

function StageSelectionController.Destroy(): ()
	if Destroyed then
		Log:Warn("Warning: Stage Selection is already destroyed.")
		return
	end
	Generation += 1
	if StateDisconnect ~= nil then
		StateDisconnect()
		StateDisconnect = nil
	end
	disconnectButtons()
	StageSelectionView.Destroy()
	StageSelectionService.Destroy()
	table.clear(StageListeners)
	table.clear(TransitionListeners)
	CurrentStateMachine = nil
	Initialized = false
	Enabled = false
	Destroyed = true
	InputLocked = false
	TransitionSent = false
	PendingScene = nil
	LifecycleState = "Destroyed"
	Log:Info("Stage Selection destroyed.")
end

return StageSelectionController
