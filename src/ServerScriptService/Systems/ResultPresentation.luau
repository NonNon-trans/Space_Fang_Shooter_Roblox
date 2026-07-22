--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local RemoteRegistry = require(ReplicatedStorage.Modules.RemoteRegistry)
local Result = require(ServerScriptService.Systems.Result)
local ResultPresentationRuntime = require(ServerScriptService.Systems.ResultPresentationRuntime)

type Runtime = ResultPresentationRuntime.Runtime

export type ResultPresentationState = ResultPresentationRuntime.ResultPresentationState
export type Snapshot = ResultPresentationRuntime.Snapshot

local ResultPresentation = {}

local RuntimeState: Runtime = ResultPresentationRuntime.New()
local DidWarnMissingResultRemote = false

local function getValidResultSnapshot(): Result.Snapshot?
	local snapshot = Result.GetSnapshot()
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

local function requestPresentation(): boolean
	-- ResultPresentation only publishes the result-ready notification. LUA-049 owns
	-- all UI, animation, reward display, fade, and scene-transition behavior.
	local remotesFolder = ReplicatedStorage:FindFirstChild("Remotes")
	local remote = if remotesFolder ~= nil
		then remotesFolder:FindFirstChild(RemoteRegistry.Names.ResultReady)
		else nil
	if remote == nil or not remote:IsA("RemoteEvent") then
		if not DidWarnMissingResultRemote then
			DidWarnMissingResultRemote = true
			warn("[ResultPresentation] ResultReady RemoteEvent is unavailable; notification was skipped.")
		end
		-- Preserve the existing request lifecycle even when presentation transport is
		-- unavailable (for example, isolated server validators).
		return true
	end

	local bossInstance = RuntimeState.BossInstance
	local stageValue = if bossInstance ~= nil then bossInstance:GetAttribute("StageId") else nil
	local stage = if typeof(stageValue) == "string" and stageValue ~= "" then stageValue else "UNKNOWN"
	local sent, failure = pcall(function(): ()
		remote:FireAllClients({
			Stage = stage,
			Result = "CLEAR",
			RewardData = nil,
			IsBossClear = true,
			TransitionSceneId = "MAIN_MENU",
		})
	end)
	if not sent then
		warn("[ResultPresentation] ResultReady notification failed:", failure)
	end
	return true
end

local function requestTransition(): boolean
	-- Screen transition ownership remains outside ResultPresentation.
	return true
end

local function requestReward(): boolean
	-- Reward calculation and persistence remain outside ResultPresentation.
	return true
end

function ResultPresentation.Initialize(): boolean
	if RuntimeState.Initialized and not RuntimeState.Destroyed then
		local snapshot = getValidResultSnapshot()
		return snapshot ~= nil and snapshot.BossInstance == RuntimeState.BossInstance
	end

	local snapshot = getValidResultSnapshot()
	if snapshot == nil then
		return false
	end

	ResultPresentationRuntime.Reset(RuntimeState)
	RuntimeState.BossInstance = snapshot.BossInstance
	RuntimeState.Initialized = true
	return true
end

function ResultPresentation.CheckRequests(): boolean
	if RuntimeState.Completed then
		return true
	end
	if not RuntimeState.Initialized or RuntimeState.Destroyed then
		return false
	end

	local snapshot = getValidResultSnapshot()
	if snapshot == nil
		or snapshot.BossInstance ~= RuntimeState.BossInstance
		or not snapshot.ResultStarted
	then
		return false
	end

	local hasIncomingRequest = snapshot.ResultUIRequested
		or snapshot.ScreenTransitionRequested
		or snapshot.RewardProcessingRequested
	if not hasIncomingRequest then
		return false
	end

	RuntimeState.State = "Requested"
	RuntimeState.State = "Processing"
	local processedAny = false

	if snapshot.ResultUIRequested and not RuntimeState.PresentationRequested then
		if requestPresentation() then
			RuntimeState.PresentationRequested = true
			processedAny = true
		end
	end
	if snapshot.ScreenTransitionRequested and not RuntimeState.TransitionRequested then
		if requestTransition() then
			RuntimeState.TransitionRequested = true
			processedAny = true
		end
	end
	if snapshot.RewardProcessingRequested and not RuntimeState.RewardRequested then
		if requestReward() then
			RuntimeState.RewardRequested = true
			processedAny = true
		end
	end

	RuntimeState.Completed = RuntimeState.PresentationRequested
		and RuntimeState.TransitionRequested
		and RuntimeState.RewardRequested
	if RuntimeState.Completed then
		RuntimeState.State = "Completed"
	end

	return processedAny or RuntimeState.Completed
end

function ResultPresentation.Update(): boolean
	if not RuntimeState.Initialized or RuntimeState.Destroyed then
		return false
	end

	return ResultPresentation.CheckRequests()
end

function ResultPresentation.IsCompleted(): boolean
	return RuntimeState.Initialized
		and not RuntimeState.Destroyed
		and RuntimeState.Completed
end

function ResultPresentation.GetSnapshot(): Snapshot
	return ResultPresentationRuntime.GetSnapshot(RuntimeState)
end

function ResultPresentation.Destroy(): ()
	ResultPresentationRuntime.Reset(RuntimeState)
	RuntimeState.Destroyed = true
	DidWarnMissingResultRemote = false
end

return table.freeze(ResultPresentation)
