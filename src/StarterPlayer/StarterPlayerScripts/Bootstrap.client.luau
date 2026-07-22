--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Modules = ReplicatedStorage.Modules

local SharedTypes = require(Modules.SharedTypes)
local _GameConfig = require(Modules.GameConfig)
local _DifficultyConfig = require(Modules.DifficultyConfig)
local _AircraftConfig = require(Modules.AircraftConfig)
local AircraftSelectionState = require(Modules.AircraftSelectionState)
local DifficultyState = require(Modules.DifficultyState)
local SaveDataService = require(Modules.Save.SaveDataService)
local SaveDataResultBridge = require(Modules.Save.SaveDataResultBridge)
local PlayerSpawnController = require(Modules.PlayerSpawnController)
local MovementController = require(Modules.MovementController)
local RollController = require(Modules.RollController)
local CameraController = require(Modules.CameraController)
local InputController = require(Modules.InputController)
local ProjectileController = require(Modules.ProjectileController)
local HitDetectionController = require(Modules.HitDetectionController)
local DamageController = require(Modules.DamageController)
local DestructionController = require(Modules.DestructionController)
local Logger = require(Modules.Logger)
local _RemoteRegistry = require(Modules.RemoteRegistry)
local StateMachine = require(Modules.StateMachine)
local BattleHUDController = require(script.Parent.Controllers.UI.BattleHUDController)
local PresentationController = require(script.Parent.Controllers.UI.PresentationController)
local DifficultySelectionController = require(script.Parent.Controllers.UI.DifficultySelectionController)
local PlayModeSelectionController = require(script.Parent.Controllers.UI.PlayModeSelectionController)
local AircraftSelectionController = require(script.Parent.Controllers.UI.AircraftSelectionController)
local StageSelectionController = require(script.Parent.Controllers.UI.StageSelectionController)
local TransitionController = require(script.Parent.Controllers.UI.TransitionController)
local AircraftController = require(script.Parent.Controllers.Aircraft.AircraftController)
local WeaponPresentation = require(script.Parent.Controllers.Combat.WeaponPresentation)
local WeaponFireController = require(script.Parent.Controllers.Combat.WeaponFireController)
local HitFeedbackPresentation = require(script.Parent.Controllers.Combat.HitFeedbackPresentation)
local AspectRatioController = require(script.Parent.Controllers.Camera.AspectRatioController)

type GameState = SharedTypes.GameState
type InitializationStep = {
	Name: string,
	Run: () -> (),
}

local INITIAL_STATE: GameState = "BOOT"
local STUDIO_COMBAT_TRANSITION_PATH: { GameState } = table.freeze({
	"MAIN_MENU",
	"DIFFICULTY_SELECT",
	"PLAY_MODE_SELECT",
	"AIRCRAFT_SELECT",
	"STAGE_SELECT",
	"COMBAT",
})
local Log = Logger.new("Bootstrap.Client")

local ClientStateMachine: StateMachine.StateMachine? = nil

local function persistResultProgress(resultData: SharedTypes.ResultPresentationData): ()
	SaveDataResultBridge.Process(
		resultData,
		StageSelectionController.GetSelectedStage(),
		DifficultyState.GetDifficulty()
	)
end

local InitializationSteps: { InitializationStep } = {
	{
		Name = "StateMachine",
		Run = function(): ()
			ClientStateMachine = StateMachine.new(INITIAL_STATE)
		end,
	},
	{
		Name = "SaveDataService",
		Run = function(): ()
			if not SaveDataService.Initialize() or not SaveDataService.Load() then
				error("SaveDataService initialization or Load failed.")
			end
		end,
	},
	{
		Name = "InputController",
		Run = function(): ()
			local stateMachine = ClientStateMachine
			if stateMachine == nil then
				error("StateMachine must be initialized before InputController.")
			end

			if not InputController.Initialize(stateMachine) then
				error("InputController initialization failed.")
			end
		end,
	},
	{
		Name = "BattleHUDController",
		Run = function(): ()
			local stateMachine = ClientStateMachine
			if stateMachine == nil then
				error("StateMachine must be initialized before BattleHUDController.")
			end

			BattleHUDController.Initialize(stateMachine)
		end,
	},
	{
		Name = "PresentationController",
		Run = function(): ()
			local stateMachine = ClientStateMachine
			if stateMachine == nil then
				error("StateMachine must be initialized before PresentationController.")
			end
			if not PresentationController.Initialize(stateMachine) then
				error("PresentationController initialization failed.")
			end
		end,
	},
	{
		Name = "SaveDataResultIntegration",
		Run = function(): ()
			PresentationController.OnResultDisplayed(persistResultProgress)
		end,
	},
	{
		Name = "DifficultySelectionController",
		Run = function(): ()
			local stateMachine = ClientStateMachine
			if stateMachine == nil then
				error("StateMachine must be initialized before DifficultySelectionController.")
			end
			if not DifficultySelectionController.Initialize(stateMachine) then
				error("DifficultySelectionController initialization failed.")
			end
		end,
	},
	{
		Name = "PlayModeSelectionController",
		Run = function(): ()
			local stateMachine = ClientStateMachine
			if stateMachine == nil then
				error("StateMachine must be initialized before PlayModeSelectionController.")
			end
			if not PlayModeSelectionController.Initialize(stateMachine) then
				error("PlayModeSelectionController initialization failed.")
			end
		end,
	},
	{
		Name = "AircraftSelectionController",
		Run = function(): ()
			local stateMachine = ClientStateMachine
			if stateMachine == nil then
				error("StateMachine must be initialized before AircraftSelectionController.")
			end
			if not AircraftSelectionController.Initialize(stateMachine) then
				error("AircraftSelectionController initialization failed.")
			end
		end,
	},
	{
		Name = "StageSelectionController",
		Run = function(): ()
			local stateMachine = ClientStateMachine
			if stateMachine == nil then
				error("StateMachine must be initialized before StageSelectionController.")
			end
			if not StageSelectionController.Initialize(stateMachine) then
				error("StageSelectionController initialization failed.")
			end
		end,
	},
	{
		Name = "PlayerSpawnController",
		Run = function(): ()
			local stateMachine = ClientStateMachine
			if stateMachine == nil then
				error("StateMachine must be initialized before PlayerSpawnController.")
			end
			local initialized = PlayerSpawnController.Initialize(stateMachine, function(sceneId: string): boolean
				TransitionController.Reset()
				return TransitionController.RequestTransition(sceneId)
			end)
			if not initialized then
				error("PlayerSpawnController initialization failed.")
			end
		end,
	},
	{
		Name = "MovementController",
		Run = function(): ()
			if not MovementController.Initialize(function(): Vector2
				return InputController.GetMoveVector()
			end) then
				error("MovementController initialization failed.")
			end
		end,
	},
	{
		Name = "RollController",
		Run = function(): ()
			if not RollController.Initialize() then
				error("RollController initialization failed.")
			end
		end,
	},
	{
		Name = "AircraftController",
		Run = function(): ()
			AircraftController.Initialize()
		end,
	},
	{
		Name = "WeaponPresentation",
		Run = function(): ()
			WeaponPresentation.Initialize()
		end,
	},
	{
		Name = "WeaponFireController",
		Run = function(): ()
			local stateMachine = ClientStateMachine
			if stateMachine == nil then
				error("StateMachine must be initialized before WeaponFireController.")
			end

			if not WeaponFireController.Initialize(stateMachine) then
				error("WeaponFireController initialization failed.")
			end
		end,
	},
	{
		Name = "ProjectileController",
		Run = function(): ()
			local stateMachine = ClientStateMachine
			if stateMachine == nil then
				error("StateMachine must be initialized before ProjectileController.")
			end
			if not ProjectileController.Initialize(stateMachine) then
				error("ProjectileController initialization failed.")
			end
		end,
	},
	{
		Name = "HitDetectionController",
		Run = function(): ()
			local stateMachine = ClientStateMachine
			if stateMachine == nil then
				error("StateMachine must be initialized before HitDetectionController.")
			end
			if not HitDetectionController.Initialize(stateMachine) then
				error("HitDetectionController initialization failed.")
			end
		end,
	},
	{
		Name = "DamageController",
		Run = function(): ()
			local stateMachine = ClientStateMachine
			if stateMachine == nil then
				error("StateMachine must be initialized before DamageController.")
			end
			if not DamageController.Initialize(stateMachine) then
				error("DamageController initialization failed.")
			end
		end,
	},
	{
		Name = "DestructionController",
		Run = function(): ()
			local stateMachine = ClientStateMachine
			if stateMachine == nil then
				error("StateMachine must be initialized before DestructionController.")
			end
			if not DestructionController.Initialize(stateMachine) then
				error("DestructionController initialization failed.")
			end
		end,
	},
	{
		Name = "HitFeedbackPresentation",
		Run = function(): ()
			HitFeedbackPresentation.Initialize()
		end,
	},
	{
		Name = "CameraController",
		Run = function(): ()
			if not CameraController.Initialize() then
				error("CameraController initialization failed.")
			end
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

local function transitionToStudioCombat(stateMachine: StateMachine.StateMachine): ()
	if not RunService:IsStudio() then
		return
	end

	for _, targetState in STUDIO_COMBAT_TRANSITION_PATH do
		if stateMachine:GetState() == targetState then
			continue
		end
		if targetState == "STAGE_SELECT" and not AircraftSelectionState.IsSelected() then
			AircraftSelectionState.SetAircraft("FANG")
		end
		if targetState == "PLAY_MODE_SELECT" and not DifficultyState.IsSelected() then
			DifficultyState.SetDifficulty("NORMAL")
		end
		if not stateMachine:Transition(targetState) then
			Log:Error(
				"Studio integration transition failed.",
				"CurrentState:",
				stateMachine:GetState(),
				"TargetState:",
				targetState
			)
			return
		end
		if targetState == "STAGE_SELECT" and not StageSelectionController.SelectStage("STAGE_01") then
			Log:Error("Studio integration Stage selection failed.")
			return
		end
	end

	Log:Info("Studio integration state transition completed.", "State:", stateMachine:GetState())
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
	transitionToStudioCombat(stateMachine)
end

initialize()
