--!strict

local ServerScriptService = game:GetService("ServerScriptService")

local BossDefeat = require(ServerScriptService.Systems.BossDefeat)
local ResultRuntime = require(ServerScriptService.Systems.ResultRuntime)

type Runtime = ResultRuntime.Runtime

export type ResultState = ResultRuntime.ResultState
export type Snapshot = ResultRuntime.Snapshot

local Result = {}

local RuntimeState: Runtime = ResultRuntime.New()

local function getValidDefeatSnapshot(): BossDefeat.Snapshot?
	local snapshot = BossDefeat.GetSnapshot()
	local bossInstance = snapshot.BossInstance
	if not snapshot.Initialized
		or snapshot.Destroyed
		or bossInstance == nil
		or not bossInstance:IsA("Model")
		or bossInstance.Parent == nil
	then
		return nil
	end

	return snapshot
end

local function requestResultUI(): ()
	-- LUA-048 consumes ResultUIRequested from the frozen Snapshot.
end

local function requestScreenTransition(): ()
	-- Screen transition ownership remains outside Result.
end

local function requestRewardProcessing(): ()
	-- Reward processing ownership remains outside Result.
end

local function issueResultStartRequests(): ()
	requestResultUI()
	requestScreenTransition()
	requestRewardProcessing()
end

function Result.Initialize(): boolean
	if RuntimeState.Initialized and not RuntimeState.Destroyed then
		local snapshot = getValidDefeatSnapshot()
		return snapshot ~= nil and snapshot.BossInstance == RuntimeState.BossInstance
	end

	local snapshot = getValidDefeatSnapshot()
	if snapshot == nil then
		return false
	end

	ResultRuntime.Reset(RuntimeState)
	RuntimeState.BossInstance = snapshot.BossInstance
	RuntimeState.Initialized = true
	return true
end

function Result.CheckResultRequest(): boolean
	if RuntimeState.ResultStarted then
		return true
	end
	if not RuntimeState.Initialized or RuntimeState.Destroyed then
		return false
	end

	local snapshot = getValidDefeatSnapshot()
	if snapshot == nil
		or snapshot.BossInstance ~= RuntimeState.BossInstance
		or not snapshot.ResultRequested
	then
		return false
	end

	RuntimeState.ResultRequested = true
	issueResultStartRequests()
	RuntimeState.ResultStarted = true
	return true
end

function Result.Update(): boolean
	if not RuntimeState.Initialized or RuntimeState.Destroyed then
		return false
	end

	return Result.CheckResultRequest()
end

function Result.HasStarted(): boolean
	return RuntimeState.Initialized
		and not RuntimeState.Destroyed
		and RuntimeState.ResultStarted
end

function Result.GetSnapshot(): Snapshot
	return ResultRuntime.GetSnapshot(RuntimeState)
end

function Result.Destroy(): ()
	ResultRuntime.Reset(RuntimeState)
	RuntimeState.Destroyed = true
end

return table.freeze(Result)
