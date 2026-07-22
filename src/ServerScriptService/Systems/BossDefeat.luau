--!strict

local ServerScriptService = game:GetService("ServerScriptService")

local BossHP = require(ServerScriptService.Systems.BossHP)
local BossService = require(ServerScriptService.Systems.BossService)
local DefeatRuntime = require(ServerScriptService.Systems.DefeatRuntime)

type Runtime = DefeatRuntime.Runtime

export type DefeatState = DefeatRuntime.DefeatState
export type Snapshot = DefeatRuntime.Snapshot

local BossDefeat = {}

local RuntimeState: Runtime = DefeatRuntime.New()

local function hasActiveBossInstance(): boolean
	local bossInstance = RuntimeState.BossInstance
	return bossInstance ~= nil
		and bossInstance.Parent ~= nil
		and BossService.GetBossInstance() == bossInstance
end

local function canCheckDefeat(): boolean
	return RuntimeState.Initialized
		and not RuntimeState.Destroyed
		and not RuntimeState.Defeated
		and hasActiveBossInstance()
end

local function requestBossRemoval(): ()
	-- Request state is exposed through the frozen Snapshot. Boss destruction is
	-- owned by BossService and will be connected by a later integration.
end

local function requestDefeatEffect(): ()
	-- The effect consumer is intentionally outside this Vertical Slice part.
end

local function requestResult(): ()
	-- LUA-047 consumes ResultRequested without BossDefeat owning presentation.
end

local function issueDefeatRequests(): ()
	requestBossRemoval()
	requestDefeatEffect()
	requestResult()
end

function BossDefeat.Initialize(): boolean
	if RuntimeState.Initialized and not RuntimeState.Destroyed then
		return hasActiveBossInstance()
	end

	local bossInstance = BossService.GetBossInstance()
	if bossInstance == nil
		or not bossInstance:IsA("Model")
		or bossInstance.Parent == nil
		or not BossHP.IsAlive()
	then
		return false
	end

	DefeatRuntime.Reset(RuntimeState)
	RuntimeState.BossInstance = bossInstance
	RuntimeState.Initialized = true
	return true
end

function BossDefeat.CheckDefeat(): boolean
	if RuntimeState.Defeated then
		return true
	end
	if not canCheckDefeat() or BossHP.IsAlive() then
		return false
	end

	RuntimeState.Defeated = true
	RuntimeState.DefeatCount += 1
	issueDefeatRequests()
	return true
end

function BossDefeat.Update(): boolean
	if not RuntimeState.Initialized or RuntimeState.Destroyed then
		return false
	end

	return BossDefeat.CheckDefeat()
end

function BossDefeat.IsDefeated(): boolean
	return RuntimeState.Initialized
		and not RuntimeState.Destroyed
		and RuntimeState.Defeated
end

function BossDefeat.GetSnapshot(): Snapshot
	return DefeatRuntime.GetSnapshot(RuntimeState)
end

function BossDefeat.Destroy(): ()
	DefeatRuntime.Reset(RuntimeState)
	RuntimeState.Destroyed = true
end

return table.freeze(BossDefeat)
