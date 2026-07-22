--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Modules = ReplicatedStorage.Modules

local SharedTypes = require(Modules.SharedTypes)
local _GameConfig = require(Modules.GameConfig)
local _DifficultyConfig = require(Modules.DifficultyConfig)
local Logger = require(Modules.Logger)
local RemoteRegistry = require(Modules.RemoteRegistry)
local StateMachine = require(Modules.StateMachine)
local CharacterService = require(script.Parent.Systems.CharacterService)
local ScoreService = require(script.Parent.Systems.ScoreService)
local ProjectilePool = require(script.Parent.Systems.ProjectilePool)
local DamageService = require(script.Parent.Systems.DamageService)
local TargetEnemyService = require(script.Parent.Systems.TargetEnemyService)
local EnemyDestructionService = require(script.Parent.Systems.EnemyDestructionService)
local ProjectileService = require(script.Parent.Systems.ProjectileService)
local CombatService = require(script.Parent.Systems.CombatService)

type GameState = SharedTypes.GameState
type InitializationStep = {
	Name: string,
	Run: () -> (),
}

local INITIAL_STATE: GameState = "BOOT"
local Log = Logger.new("Bootstrap.Server")

local ServerStateMachine: StateMachine.StateMachine? = nil

local InitializationSteps: { InitializationStep } = {
	{
		Name = "RemoteRegistry",
		Run = function(): ()
			RemoteRegistry.InitializeServer()
		end,
	},
	{
		Name = "StateMachine",
		Run = function(): ()
			ServerStateMachine = StateMachine.new(INITIAL_STATE)
		end,
	},
	{
		Name = "CharacterService",
		Run = function(): ()
			CharacterService.Initialize()
		end,
	},
	{
		Name = "ScoreService",
		Run = function(): ()
			ScoreService.Initialize()
		end,
	},
	{
		Name = "ProjectilePool",
		Run = function(): ()
			ProjectilePool.Initialize()
		end,
	},
	{
		Name = "DamageService",
		Run = function(): ()
			DamageService.Initialize()
		end,
	},
	{
		Name = "TargetEnemyService",
		Run = function(): ()
			TargetEnemyService.Initialize()
		end,
	},
	{
		Name = "EnemyDestructionService",
		Run = function(): ()
			EnemyDestructionService.Initialize()
		end,
	},
	{
		Name = "ProjectileService",
		Run = function(): ()
			ProjectileService.Initialize()
		end,
	},
	{
		Name = "CombatService",
		Run = function(): ()
			CombatService.Initialize()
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

	local stateMachine = ServerStateMachine
	if stateMachine == nil then
		Log:Error("Foundation initialization failed: StateMachine is unavailable.")
		return
	end

	Log:Info("Foundation initialization completed.", "InitialState:", stateMachine:GetState())
end

initialize()
