--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Modules = ReplicatedStorage.Modules

local SharedTypes = require(Modules.SharedTypes)
local _GameConfig = require(Modules.GameConfig)
local _DifficultyConfig = require(Modules.DifficultyConfig)
local Logger = require(Modules.Logger)
local _RemoteRegistry = require(Modules.RemoteRegistry)
local StateMachine = require(Modules.StateMachine)
local InputController = require(script.Parent.Controllers.Input.InputController)
local AircraftController = require(script.Parent.Controllers.Aircraft.AircraftController)
local CameraController = require(script.Parent.Controllers.Camera.CameraController)
local AspectRatioController = require(script.Parent.Controllers.Camera.AspectRatioController)

type GameState = SharedTypes.GameState
type InitializationStep = {
	Name: string,
	Run: () -> (),
}

local INITIAL_STATE: GameState = "BOOT"
local Log = Logger.new("Bootstrap.Client")

local ClientStateMachine: StateMachine.StateMachine? = nil

local InitializationSteps: { InitializationStep } = {
	{
		Name = "StateMachine",
		Run = function(): ()
			ClientStateMachine = StateMachine.new(INITIAL_STATE)
		end,
	},
	{
		Name = "InputController",
		Run = function(): ()
			InputController.Initialize()
		end,
	},
	{
		Name = "AircraftController",
		Run = function(): ()
			AircraftController.Initialize()
		end,
	},
	{
		Name = "CameraController",
		Run = function(): ()
			CameraController.Initialize()
		end,
	},
	{
		Name = "AspectRatioController",
		Run = function(): ()
			AspectRatioController.Initialize()
		end,
	},
}

local function runInitializationStep(step: InitializationStep): boolean
	Log:Debug(`Initializing {step.Name}.`)

	local succeeded, failureReason = pcall(step.Run)
	if not succeeded then
		Log:Error(`Initialization failed for {step.Name}:`, failureReason)
		return false
	end

	Log:Debug(`Initialized {step.Name}.`)
	return true
end

local function initialize(): ()
	Log:Info("Foundation initialization started.")

	for _, step in InitializationSteps do
		if not runInitializationStep(step) then
			Log:Error("Foundation initialization aborted.")
			return
		end
	end

	local stateMachine = ClientStateMachine
	if stateMachine == nil then
		Log:Error("Foundation initialization failed: StateMachine is unavailable.")
		return
	end

	Log:Info("Foundation initialization completed.", "InitialState:", stateMachine:GetState())
end

initialize()
