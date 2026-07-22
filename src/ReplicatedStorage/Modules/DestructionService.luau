--!strict

local Workspace = game:GetService("Workspace")

local DamageService = require(script.Parent.DamageService)
local Logger = require(script.Parent.Logger)

type DamageResult = DamageService.DamageResult

export type DestroyRequest = {
	Target: Instance,
	DamageResult: DamageResult?,
}

export type DestroyResult = {
	Target: Instance,
	Source: Instance?,
	ProjectileId: string?,
	ProjectileType: string?,
	DestroyedAt: number,
	Timestamp: number,
}

export type DestroyState = {
	IsDestroyed: boolean,
	DestroyedAt: number?,
	LastDestroySource: Instance?,
}

export type DestroyCompletedListener = (result: DestroyResult) -> ()

local Log = Logger.new("DestructionService")
local MAX_DELTA_TIME = 0.25
local MAX_HISTORY = 4096

local DestructionService = {}

local DestroyStates: { [Instance]: DestroyState } = {}
local DestroyResults: { [Instance]: DestroyResult } = {}
local DestroyHistory: { DestroyResult } = {}
local CompletedListeners: { [number]: DestroyCompletedListener } = {}
local NextListenerId = 0
local Initialized = false
local Enabled = false
local Destroyed = false

local function isFiniteNumber(value: number): boolean
	return value == value and value > -math.huge and value < math.huge
end

local function isValidTarget(target: any): boolean
	return typeof(target) == "Instance" and target ~= Workspace and target.Parent ~= nil
end

local function snapshotResult(result: DestroyResult): DestroyResult
	return table.freeze({
		Target = result.Target,
		Source = result.Source,
		ProjectileId = result.ProjectileId,
		ProjectileType = result.ProjectileType,
		DestroyedAt = result.DestroyedAt,
		Timestamp = result.Timestamp,
	})
end

local function snapshotState(state: DestroyState): DestroyState
	return table.freeze({
		IsDestroyed = state.IsDestroyed,
		DestroyedAt = state.DestroyedAt,
		LastDestroySource = state.LastDestroySource,
	})
end

local function subscribe<T>(listeners: { [number]: T }, listener: T): () -> ()
	NextListenerId += 1
	local listenerId = NextListenerId
	local connected = true
	listeners[listenerId] = listener
	return function(): ()
		if connected then
			connected = false
			listeners[listenerId] = nil
		end
	end
end

local function notifyCompleted(result: DestroyResult): ()
	local resultSnapshot = snapshotResult(result)
	local listeners: { DestroyCompletedListener } = {}
	for _, listener in CompletedListeners do
		table.insert(listeners, listener)
	end
	for _, listener in listeners do
		local succeeded, failureReason = pcall(listener, resultSnapshot)
		if not succeeded then
			Log:Warn("Warning: DestroyCompleted listener failed.", failureReason)
		end
	end
end

local function isValidDamageResult(target: Instance, damageResult: any): boolean
	if damageResult == nil then
		return true
	end
	return type(damageResult) == "table"
		and damageResult.Target == target
		and typeof(damageResult.Source) == "Instance"
		and damageResult.Source.Parent ~= nil
		and typeof(damageResult.ProjectileId) == "string"
		and damageResult.ProjectileId ~= ""
		and typeof(damageResult.ProjectileType) == "string"
		and damageResult.ProjectileType ~= ""
		and typeof(damageResult.CurrentHealth) == "number"
		and isFiniteNumber(damageResult.CurrentHealth)
		and damageResult.CurrentHealth == 0
		and damageResult.WasDestroyed == true
		and typeof(damageResult.Timestamp) == "number"
		and isFiniteNumber(damageResult.Timestamp)
end

function DestructionService.Initialize(): boolean
	if Initialized then
		Log:Warn("Warning: DestructionService is already initialized.")
		return true
	end
	Initialized = true
	Enabled = false
	Destroyed = false
	table.clear(DestroyStates)
	table.clear(DestroyResults)
	table.clear(DestroyHistory)
	return true
end

function DestructionService.SetEnabled(enabled: boolean): boolean
	if not Initialized or Destroyed then
		return false
	end
	Enabled = enabled
	return true
end

function DestructionService.CreateDestroyRequest(target: any, damageResult: DamageResult?): DestroyRequest?
	if not Initialized or Destroyed or not isValidTarget(target) then
		Log:Warn("Warning: Invalid destruction Target was rejected.")
		return nil
	end
	if not isValidDamageResult(target, damageResult) then
		Log:Warn("Warning: Invalid DamageResult was rejected by DestructionService.")
		return nil
	end
	return table.freeze({
		Target = target,
		DamageResult = damageResult,
	})
end

function DestructionService.DestroyTarget(request: DestroyRequest?): DestroyResult?
	if not Initialized or Destroyed or not Enabled or request == nil then
		return nil
	end
	local target = request.Target
	if not isValidTarget(target) or not isValidDamageResult(target, request.DamageResult) then
		Log:Warn("Warning: Invalid DestroyRequest was rejected.")
		return nil
	end
	local existingState = DestroyStates[target]
	if existingState ~= nil and existingState.IsDestroyed then
		return nil
	end
	local damageResult = request.DamageResult
	local timestamp = os.clock()
	local source = if damageResult ~= nil then damageResult.Source else nil
	local result: DestroyResult = {
		Target = target,
		Source = source,
		ProjectileId = if damageResult ~= nil then damageResult.ProjectileId else nil,
		ProjectileType = if damageResult ~= nil then damageResult.ProjectileType else nil,
		DestroyedAt = timestamp,
		Timestamp = timestamp,
	}
	DestroyStates[target] = {
		IsDestroyed = true,
		DestroyedAt = timestamp,
		LastDestroySource = source,
	}
	local storedResult = snapshotResult(result)
	DestroyResults[target] = storedResult
	if #DestroyHistory >= MAX_HISTORY then
		table.remove(DestroyHistory, 1)
	end
	table.insert(DestroyHistory, storedResult)
	notifyCompleted(result)
	return snapshotResult(result)
end

function DestructionService.IsDestroyed(target: any): boolean
	if not Initialized or Destroyed or not isValidTarget(target) then
		return false
	end
	local state = DestroyStates[target]
	return state ~= nil and state.IsDestroyed
end

function DestructionService.GetDestroyResult(target: any): DestroyResult?
	if not Initialized or Destroyed or not isValidTarget(target) then
		return nil
	end
	local result = DestroyResults[target]
	return if result ~= nil then snapshotResult(result) else nil
end

function DestructionService.GetDestroyState(target: any): DestroyState?
	if not Initialized or Destroyed or not isValidTarget(target) then
		return nil
	end
	local state = DestroyStates[target]
	return if state ~= nil then snapshotState(state) else nil
end

function DestructionService.GetDestroyHistory(): { DestroyResult }
	local history: { DestroyResult } = {}
	if not Initialized or Destroyed then
		return history
	end
	for _, result in DestroyHistory do
		table.insert(history, snapshotResult(result))
	end
	return history
end

function DestructionService.Update(deltaTime: any): boolean
	if not Initialized or Destroyed or not Enabled then
		return false
	end
	if typeof(deltaTime) ~= "number"
		or not isFiniteNumber(deltaTime)
		or deltaTime <= 0
		or deltaTime > MAX_DELTA_TIME
	then
		Log:Warn("Warning: Invalid destruction deltaTime was rejected.", deltaTime)
		return false
	end
	return true
end

function DestructionService.OnDestroyCompleted(listener: DestroyCompletedListener): () -> ()
	return subscribe(CompletedListeners, listener)
end

function DestructionService.Reset(): ()
	if not Initialized or Destroyed then
		return
	end
	table.clear(DestroyStates)
	table.clear(DestroyResults)
	table.clear(DestroyHistory)
end

function DestructionService.Destroy(): ()
	if Destroyed then
		return
	end
	DestructionService.Reset()
	Destroyed = true
	Initialized = false
	Enabled = false
	table.clear(CompletedListeners)
end

return DestructionService
