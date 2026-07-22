--!strict

local Logger = require(script.Parent.Logger)
local StageDatabase = require(script.Parent.StageDatabase)
local StateMachineModule = require(script.Parent.StateMachine)
local UnlockProvider = require(script.Parent.UnlockProvider)

type StageId = StageDatabase.StageId
type StateMachine = StateMachineModule.StateMachine

local Log = Logger.new("StageSelectionService")
local StageSelectionService = {}

local CurrentStateMachine: StateMachine? = nil
local SelectedStage: StageId? = nil
local Initialized = false
local Enabled = false
local Destroyed = false

local function isFiniteNumber(value: number): boolean
	return value == value and value > -math.huge and value < math.huge
end

local function available(operation: string): boolean
	if not Initialized or Destroyed then
		Log:Warn(`Warning: {operation} was ignored because StageSelectionService is unavailable.`)
		return false
	end
	return true
end

function StageSelectionService.Initialize(stateMachine: StateMachine?): boolean
	if Initialized and not Destroyed then
		Log:Warn("Warning: StageSelectionService is already initialized.")
		return true
	end
	if stateMachine == nil then
		Log:Warn("Warning: GameState is not initialized.")
		return false
	end
	if not UnlockProvider.IsInitialized() and not UnlockProvider.Initialize(nil) then
		return false
	end
	CurrentStateMachine = stateMachine
	SelectedStage = nil
	Initialized = true
	Enabled = false
	Destroyed = false
	return true
end

function StageSelectionService.Enable(): boolean
	if not available("Enable") then
		return false
	end
	if Enabled then
		return true
	end
	Enabled = true
	return true
end

function StageSelectionService.Disable(): boolean
	if not available("Disable") then
		return false
	end
	if not Enabled then
		return true
	end
	Enabled = false
	return true
end

function StageSelectionService.Update(deltaTime: any): boolean
	if not available("Update") or not Enabled then
		return false
	end
	if typeof(deltaTime) ~= "number" or not isFiniteNumber(deltaTime) or deltaTime <= 0 or deltaTime > 0.25 then
		Log:Warn("Warning: Invalid Stage Selection deltaTime was rejected.", deltaTime)
		return false
	end
	return true
end

function StageSelectionService.SelectStage(stageId: any): boolean
	if not available("SelectStage") or not Enabled then
		return false
	end
	if not StageDatabase.IsValidStage(stageId) then
		Log:Warn("Warning: Unknown StageId was rejected.", stageId)
		return false
	end
	if not UnlockProvider.IsStageUnlocked(stageId) then
		Log:Warn("Warning: Locked Stage was rejected.", stageId)
		return false
	end
	SelectedStage = stageId :: StageId
	return true
end

function StageSelectionService.GetSelectedStage(): StageId?
	if not available("GetSelectedStage") then
		return nil
	end
	return SelectedStage
end

function StageSelectionService.IsUnlocked(stageId: any): boolean
	if not available("IsUnlocked") then
		return false
	end
	return UnlockProvider.IsStageUnlocked(stageId)
end

function StageSelectionService.Reset(): ()
	if not available("Reset") then
		return
	end
	SelectedStage = nil
end

function StageSelectionService.GetSnapshot(): { [string]: any }
	return table.freeze({
		Initialized = Initialized,
		Enabled = Enabled,
		Destroyed = Destroyed,
		SelectedStage = SelectedStage,
		GameState = if CurrentStateMachine ~= nil then CurrentStateMachine:GetState() else nil,
	})
end

function StageSelectionService.Destroy(): ()
	if Destroyed then
		Log:Warn("Warning: StageSelectionService is already destroyed.")
		return
	end
	UnlockProvider.Destroy()
	CurrentStateMachine = nil
	SelectedStage = nil
	Initialized = false
	Enabled = false
	Destroyed = true
end

return StageSelectionService
