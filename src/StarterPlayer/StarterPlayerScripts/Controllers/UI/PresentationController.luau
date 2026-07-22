--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Modules = ReplicatedStorage.Modules
local Logger = require(Modules.Logger)
local RemoteRegistry = require(Modules.RemoteRegistry)
local ScoreConfig = require(Modules.ScoreConfig)
local SharedTypes = require(Modules.SharedTypes)
local StateMachineModule = require(Modules.StateMachine)
local ResultView = require(script.Parent.ResultView)
local RewardView = require(script.Parent.RewardView)
local StageClearAnimator = require(script.Parent.StageClearAnimator)
local TransitionController = require(script.Parent.TransitionController)

type GameState = SharedTypes.GameState
type ResultPresentationData = SharedTypes.ResultPresentationData
type RewardData = SharedTypes.RewardData
type StateMachine = StateMachineModule.StateMachine
type ResultDisplayedListener = (resultData: ResultPresentationData) -> ()
type TransitionRequestedListener = (sceneId: string, succeeded: boolean) -> ()
export type PresentationState = "Idle" | "Preparing" | "ShowingResult" | "PlayingAnimation" | "WaitingTransition" | "Finished"
export type Snapshot = {
	State: PresentationState,
	Initialized: boolean,
	Showing: boolean,
	TransitionRequested: boolean,
}

local Log = Logger.new("PresentationController")
local DEFAULT_TRANSITION_SCENE = "MAIN_MENU"

local PresentationController = {}

local LocalPlayer = Players.LocalPlayer
local CurrentStateMachine: StateMachine? = nil
local ResultReadyConnection: RBXScriptConnection? = nil
local ResultDisplayedListeners: { [number]: ResultDisplayedListener } = {}
local TransitionRequestedListeners: { [number]: TransitionRequestedListener } = {}
local NextListenerId = 0
local Generation = 0
local State: PresentationState = "Idle"
local IsInitialized = false
local IsShowing = false
local TransitionRequestSent = false

local function isFiniteNonNegativeInteger(value: any): boolean
	return typeof(value) == "number"
		and value == value
		and value >= 0
		and value < math.huge
		and math.floor(value) == value
		and value <= ScoreConfig.MaxSafeInteger
end

local function readPlayerStat(attributeName: string, fallback: number): number
	local value = LocalPlayer:GetAttribute(attributeName)
	return if isFiniteNonNegativeInteger(value) then value else fallback
end

local function parseRewardData(value: any): RewardData?
	if value == nil then
		return nil
	end
	if typeof(value) ~= "table" then
		return nil
	end

	local label = if typeof(value.Label) == "string" and value.Label ~= "" then value.Label else nil
	local amount = if isFiniteNonNegativeInteger(value.Amount) then value.Amount else nil
	local items: { string } = {}
	if typeof(value.Items) == "table" then
		for _, item in value.Items do
			if typeof(item) == "string" and item ~= "" then
				table.insert(items, item)
			end
		end
	end
	if label == nil and amount == nil and #items == 0 then
		return nil
	end
	return {
		Label = label,
		Amount = amount,
		Items = if #items > 0 then items else nil,
	}
end

local function parseResultData(value: any): ResultPresentationData?
	if typeof(value) ~= "table"
		or typeof(value.Stage) ~= "string"
		or value.Stage == ""
		or typeof(value.Result) ~= "string"
		or value.Result == ""
	then
		return nil
	end

	local score = if isFiniteNonNegativeInteger(value.Score)
		then value.Score
		else readPlayerStat(ScoreConfig.AttributeNames.Score, ScoreConfig.InitialValues.Score)
	local kills = if isFiniteNonNegativeInteger(value.Kills)
		then value.Kills
		else readPlayerStat(ScoreConfig.AttributeNames.Kills, ScoreConfig.InitialValues.Kills)
	local sceneId = if typeof(value.TransitionSceneId) == "string" and value.TransitionSceneId ~= ""
		then value.TransitionSceneId
		else DEFAULT_TRANSITION_SCENE

	return {
		Stage = value.Stage,
		Score = score,
		Kills = kills,
		Result = value.Result,
		RewardData = parseRewardData(value.RewardData),
		IsBossClear = value.IsBossClear == true,
		TransitionSceneId = sceneId,
	}
end

local function notifyResultDisplayed(resultData: ResultPresentationData): ()
	local listeners: { ResultDisplayedListener } = {}
	for _, listener in ResultDisplayedListeners do
		table.insert(listeners, listener)
	end
	for _, listener in listeners do
		local succeeded, failure = pcall(listener, resultData)
		if not succeeded then
			Log:Warn("ResultDisplayed listener failed.", failure)
		end
	end
end

local function notifyTransitionRequested(sceneId: string, succeeded: boolean): ()
	local listeners: { TransitionRequestedListener } = {}
	for _, listener in TransitionRequestedListeners do
		table.insert(listeners, listener)
	end
	for _, listener in listeners do
		local listenerSucceeded, failure = pcall(listener, sceneId, succeeded)
		if not listenerSucceeded then
			Log:Warn("TransitionRequested listener failed.", failure)
		end
	end
end

local function enterResultState(): ()
	local stateMachine = CurrentStateMachine
	if stateMachine == nil or stateMachine:GetState() == "RESULT" then
		return
	end
	local succeeded, transitioned = pcall(function(): boolean
		return stateMachine:Transition("RESULT" :: GameState)
	end)
	if not succeeded or not transitioned then
		Log:Warn("Client state could not transition to RESULT before presentation.")
	end
end

local function ensureViews(): boolean
	local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
	if playerGui == nil then
		Log:Warn("Result UI was not generated because PlayerGui is unavailable.")
		return false
	end
	local stateMachine = CurrentStateMachine
	if stateMachine == nil then
		return false
	end
	if not ResultView.Initialize(playerGui) then
		return false
	end
	local rewardContainer = ResultView.GetRewardContainer()
	local stageClearLabel = ResultView.GetStageClearLabel()
	if rewardContainer == nil
		or stageClearLabel == nil
		or not RewardView.Initialize(rewardContainer)
		or not StageClearAnimator.Initialize(stageClearLabel)
		or not TransitionController.Initialize(playerGui, stateMachine)
	then
		ResultView.Destroy()
		RewardView.Destroy()
		StageClearAnimator.Destroy()
		TransitionController.Destroy()
		return false
	end
	return true
end

function PresentationController.RequestTransition(sceneId: string): boolean
	if not IsInitialized or TransitionRequestSent or typeof(sceneId) ~= "string" or sceneId == "" then
		return false
	end
	TransitionRequestSent = true
	Log:Info("Transition Requested", "SceneId:", sceneId)
	local succeeded = TransitionController.RequestTransition(sceneId)
	notifyTransitionRequested(sceneId, succeeded)
	if not succeeded then
		-- Keep the result readable when the destination is unavailable instead of
		-- leaving the player on an opaque transition frame.
		TransitionController.FadeIn(function(): () end)
	end
	State = "Finished"
	IsShowing = false
	return succeeded
end

local function playSequence(resultData: ResultPresentationData, generation: number): ()
	TransitionController.FadeIn(function(): ()
		if generation ~= Generation or not IsShowing then
			return
		end
		State = "PlayingAnimation"
		RewardView.Show(resultData.RewardData, function(): ()
			if generation ~= Generation or not IsShowing then
				return
			end
			local started = StageClearAnimator.Play(function(): ()
				if generation ~= Generation or not IsShowing then
					return
				end
				Log:Info("Stage Clear Animation Finished")
				State = "WaitingTransition"
				TransitionController.FadeOut(function(): ()
					if generation ~= Generation or not IsShowing then
						return
					end
					PresentationController.RequestTransition(resultData.TransitionSceneId or DEFAULT_TRANSITION_SCENE)
				end)
			end)
			if not started then
				Log:Warn("Stage Clear animation was unavailable; continuing safely.")
				State = "WaitingTransition"
				TransitionController.FadeOut(function(): ()
					if generation == Generation and IsShowing then
						PresentationController.RequestTransition(resultData.TransitionSceneId or DEFAULT_TRANSITION_SCENE)
					end
				end)
			end
		end)
	end)
end

function PresentationController.ShowResult(resultDataValue: any): boolean
	if not IsInitialized then
		Log:Warn("ShowResult was ignored because PresentationController is not initialized.")
		return false
	end
	local resultData = parseResultData(resultDataValue)
	if resultData == nil then
		Log:Warn("ResultData=nil or invalid; presentation was safely ignored.")
		return false
	end
	if IsShowing or State ~= "Idle" then
		Log:Warn("Duplicate result display was ignored.")
		return false
	end
	if not ensureViews() then
		Log:Error("Result UI is unavailable; presentation ended safely.")
		State = "Finished"
		return false
	end

	Generation += 1
	local generation = Generation
	State = "Preparing"
	IsShowing = true
	TransitionRequestSent = false
	TransitionController.Reset()
	enterResultState()
	Log:Info("Result Ready")

	if not ResultView.Show(resultData) then
		IsShowing = false
		State = "Finished"
		return false
	end
	State = "ShowingResult"
	Log:Info("Result Displayed")
	notifyResultDisplayed(resultData)
	playSequence(resultData, generation)
	return true
end

function PresentationController.PlayStageClear(): boolean
	if not IsInitialized then
		return false
	end
	return StageClearAnimator.Play(function(): ()
		Log:Info("Stage Clear Animation Finished")
	end)
end

function PresentationController.HideResult(): ()
	Generation += 1
	IsShowing = false
	State = "Idle"
	TransitionRequestSent = false
	RewardView.Hide()
	StageClearAnimator.Cancel()
	TransitionController.Reset()
	ResultView.Hide()
end

function PresentationController.OnResultDisplayed(listener: ResultDisplayedListener): () -> ()
	NextListenerId += 1
	local listenerId = NextListenerId
	ResultDisplayedListeners[listenerId] = listener
	return function(): ()
		ResultDisplayedListeners[listenerId] = nil
	end
end

function PresentationController.OnTransitionRequested(listener: TransitionRequestedListener): () -> ()
	NextListenerId += 1
	local listenerId = NextListenerId
	TransitionRequestedListeners[listenerId] = listener
	return function(): ()
		TransitionRequestedListeners[listenerId] = nil
	end
end

function PresentationController.GetState(): PresentationState
	return State
end

function PresentationController.GetSnapshot(): Snapshot
	return table.freeze({
		State = State,
		Initialized = IsInitialized,
		Showing = IsShowing,
		TransitionRequested = TransitionRequestSent,
	})
end

function PresentationController.Initialize(stateMachine: StateMachine): boolean
	if IsInitialized then
		return CurrentStateMachine == stateMachine
	end
	CurrentStateMachine = stateMachine
	if not ensureViews() then
		CurrentStateMachine = nil
		return false
	end

	IsInitialized = true
	local remoteSucceeded, remoteValue = pcall(RemoteRegistry.GetRemote, RemoteRegistry.Names.ResultReady)
	if not remoteSucceeded or typeof(remoteValue) ~= "Instance" or not remoteValue:IsA("RemoteEvent") then
		PresentationController.Destroy()
		Log:Error("ResultReady RemoteEvent is unavailable.")
		return false
	end
	ResultReadyConnection = remoteValue.OnClientEvent:Connect(function(resultData: any): ()
		PresentationController.ShowResult(resultData)
	end)
	State = "Idle"
	Log:Info("Presentation Initialized")
	return true
end

function PresentationController.Destroy(): ()
	Generation += 1
	if ResultReadyConnection ~= nil then
		ResultReadyConnection:Disconnect()
		ResultReadyConnection = nil
	end
	RewardView.Destroy()
	StageClearAnimator.Destroy()
	TransitionController.Destroy()
	ResultView.Destroy()
	CurrentStateMachine = nil
	ResultDisplayedListeners = {}
	TransitionRequestedListeners = {}
	NextListenerId = 0
	State = "Idle"
	IsInitialized = false
	IsShowing = false
	TransitionRequestSent = false
end

return PresentationController
