--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Logger = require(ReplicatedStorage.Modules.Logger)
local SharedTypes = require(ReplicatedStorage.Modules.SharedTypes)
local StateMachineModule = require(ReplicatedStorage.Modules.StateMachine)

type GameState = SharedTypes.GameState
type StateMachine = StateMachineModule.StateMachine

local Log = Logger.new("TransitionController")
local FADE_DURATION_SECONDS = 0.45

local SceneStates: { [string]: GameState } = table.freeze({
	BOOT = "BOOT",
	MAIN_MENU = "MAIN_MENU",
	DIFFICULTY_SELECT = "DIFFICULTY_SELECT",
	AIRCRAFT_SELECT = "AIRCRAFT_SELECT",
	PLAYER_SPAWN = "PLAYER_SPAWN",
	PLAY_MODE_SELECT = "PLAY_MODE_SELECT",
	STAGE_SELECT = "STAGE_SELECT",
	STAGE_INTRO = "STAGE_INTRO",
	COMBAT = "COMBAT",
	LEVEL_UP = "LEVEL_UP",
	PAUSED = "PAUSED",
	RESULT = "RESULT",
})

local TransitionController = {}

local CurrentStateMachine: StateMachine? = nil
local FadeGui: ScreenGui? = nil
local FadeFrame: Frame? = nil
local ActiveTween: Tween? = nil
local CompletedConnection: RBXScriptConnection? = nil
local Generation = 0
local TransitionRequested = false

local function cancelTween(): ()
	Generation += 1
	if CompletedConnection ~= nil then
		CompletedConnection:Disconnect()
		CompletedConnection = nil
	end
	if ActiveTween ~= nil then
		ActiveTween:Cancel()
		ActiveTween = nil
	end
end

local function fade(fromTransparency: number, toTransparency: number, onFinished: () -> ()): boolean
	local frame = FadeFrame
	if frame == nil or frame.Parent == nil then
		onFinished()
		return false
	end

	cancelTween()
	local generation = Generation
	frame.Visible = true
	frame.BackgroundTransparency = fromTransparency
	local succeeded, tweenValue = pcall(function(): Tween
		return TweenService:Create(
			frame,
			TweenInfo.new(FADE_DURATION_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut),
			{ BackgroundTransparency = toTransparency }
		)
	end)
	if not succeeded then
		frame.BackgroundTransparency = toTransparency
		frame.Visible = toTransparency < 1
		onFinished()
		return false
	end

	local tween = tweenValue
	ActiveTween = tween
	CompletedConnection = tween.Completed:Connect(function(): ()
		if generation ~= Generation then
			return
		end
		if CompletedConnection ~= nil then
			CompletedConnection:Disconnect()
			CompletedConnection = nil
		end
		ActiveTween = nil
		frame.Visible = toTransparency < 1
		onFinished()
	end)
	tween:Play()
	return true
end

function TransitionController.Initialize(playerGui: PlayerGui, stateMachine: StateMachine): boolean
	TransitionController.Destroy()
	if typeof(playerGui) ~= "Instance" or not playerGui:IsA("PlayerGui") or playerGui.Parent == nil then
		return false
	end

	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "ResultTransitionUI"
	screenGui.DisplayOrder = 200
	screenGui.IgnoreGuiInset = true
	screenGui.ResetOnSpawn = false
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	local frame = Instance.new("Frame")
	frame.Name = "Fade"
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.Visible = false
	frame.Parent = screenGui
	screenGui.Parent = playerGui

	CurrentStateMachine = stateMachine
	FadeGui = screenGui
	FadeFrame = frame
	TransitionRequested = false
	return true
end

function TransitionController.FadeIn(onFinished: () -> ()): boolean
	return fade(0, 1, onFinished)
end

function TransitionController.FadeOut(onFinished: () -> ()): boolean
	return fade(1, 0, onFinished)
end

function TransitionController.RequestTransition(sceneId: string): boolean
	if TransitionRequested then
		return false
	end
	TransitionRequested = true

	local stateMachine = CurrentStateMachine
	local targetState = SceneStates[sceneId]
	if stateMachine == nil or targetState == nil then
		Log:Error("Transition failed.", "SceneId:", sceneId)
		return false
	end
	if stateMachine:GetState() == targetState then
		return true
	end

	local succeeded, transitioned = pcall(function(): boolean
		return stateMachine:Transition(targetState)
	end)
	if not succeeded or not transitioned then
		Log:Error("Transition failed.", "SceneId:", sceneId)
		return false
	end
	return true
end

function TransitionController.Reset(): ()
	cancelTween()
	TransitionRequested = false
	local frame = FadeFrame
	if frame ~= nil and frame.Parent ~= nil then
		frame.Visible = false
		frame.BackgroundTransparency = 1
	end
end

function TransitionController.Destroy(): ()
	cancelTween()
	local screenGui = FadeGui
	if screenGui ~= nil and screenGui.Parent ~= nil then
		screenGui:Destroy()
	end
	CurrentStateMachine = nil
	FadeGui = nil
	FadeFrame = nil
	TransitionRequested = false
end

return TransitionController
