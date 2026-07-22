--!strict

local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local BossAIRuntime = require(ServerScriptService.Systems.BossAIRuntime)
local BossAttack = require(ServerScriptService.Systems.BossAttack)
local BossDefeat = require(ServerScriptService.Systems.BossDefeat)
local BossService = require(ServerScriptService.Systems.BossService)
local Result = require(ServerScriptService.Systems.Result)
local ResultPresentation = require(ServerScriptService.Systems.ResultPresentation)

type Runtime = BossAIRuntime.Runtime

export type AIState = BossAIRuntime.AIState

local BossAI = {}

local RuntimeState: Runtime = BossAIRuntime.New()

local function disconnectHeartbeat(): ()
	local connection = RuntimeState.HeartbeatConnection
	RuntimeState.HeartbeatConnection = nil
	if connection ~= nil then
		pcall(function(): ()
			connection:Disconnect()
		end)
	end
end

local function isValidDeltaTime(deltaTime: any): boolean
	return typeof(deltaTime) == "number"
		and deltaTime == deltaTime
		and deltaTime ~= math.huge
		and deltaTime ~= -math.huge
		and deltaTime >= 0
end

function BossAI.Initialize(): boolean
	if RuntimeState.Initialized and not RuntimeState.Destroyed then
		return true
	end

	disconnectHeartbeat()
	BossAIRuntime.Reset(RuntimeState)
	if not BossAttack.Initialize() then
		return false
	end
	-- BossHP may be initialized after BossAI in existing callers. BossDefeat is
	-- therefore a best-effort dependency here and can be initialized again later.
	BossDefeat.Initialize()
	-- Result follows the same best-effort initialization rule and never owns the
	-- Heartbeat connection used to drive its Update method.
	Result.Initialize()
	-- Presentation is another best-effort consumer and cannot prevent BossAI from
	-- initializing when the upstream Result lifecycle is not ready yet.
	ResultPresentation.Initialize()
	RuntimeState.Initialized = true
	return true
end

function BossAI.Start(): boolean
	if not RuntimeState.Initialized
		or RuntimeState.Destroyed
		or RuntimeState.Running
		or RuntimeState.HeartbeatConnection ~= nil
	then
		return false
	end

	local bossInstance = BossService.GetBossInstance()
	if bossInstance == nil or not bossInstance:IsA("Model") or bossInstance.Parent == nil then
		return false
	end

	local heartbeatConnection: RBXScriptConnection? = nil
	local connected = pcall(function(): ()
		heartbeatConnection = RunService.Heartbeat:Connect(function(deltaTime: number): ()
			BossAI.Update(deltaTime)
		end)
	end)
	if not connected or heartbeatConnection == nil then
		if heartbeatConnection ~= nil then
			heartbeatConnection:Disconnect()
		end
		return false
	end

	RuntimeState.BossInstance = bossInstance
	RuntimeState.State = "Active"
	RuntimeState.Running = true
	RuntimeState.HeartbeatConnection = heartbeatConnection
	return true
end

function BossAI.Stop(): ()
	if RuntimeState.Destroyed then
		return
	end

	disconnectHeartbeat()
	RuntimeState.Running = false
	RuntimeState.BossInstance = nil
	if RuntimeState.Initialized then
		RuntimeState.State = "Stopped"
	end
end

function BossAI.Update(deltaTime: number): ()
	if not RuntimeState.Initialized
		or RuntimeState.Destroyed
		or not RuntimeState.Running
		or RuntimeState.State ~= "Active"
		or RuntimeState.HeartbeatConnection == nil
		or not isValidDeltaTime(deltaTime)
	then
		return
	end

	local bossInstance = RuntimeState.BossInstance
	if bossInstance == nil or bossInstance.Parent == nil then
		BossAI.Stop()
		return
	end

	RuntimeState.UpdateCount += 1
	BossAttack.Update(deltaTime)
	BossDefeat.Update()
	Result.Update()
	ResultPresentation.Update()
end

function BossAI.GetState(): AIState
	return RuntimeState.State
end

function BossAI.IsRunning(): boolean
	local connection = RuntimeState.HeartbeatConnection
	local bossInstance = RuntimeState.BossInstance
	return RuntimeState.Initialized
		and not RuntimeState.Destroyed
		and RuntimeState.Running
		and RuntimeState.State == "Active"
		and connection ~= nil
		and connection.Connected
		and bossInstance ~= nil
		and bossInstance.Parent ~= nil
end

function BossAI.Destroy(): ()
	disconnectHeartbeat()
	BossAttack.Destroy()
	ResultPresentation.Destroy()
	Result.Destroy()
	BossDefeat.Destroy()
	BossAIRuntime.Reset(RuntimeState)
	RuntimeState.State = "Stopped"
	RuntimeState.Destroyed = true
end

return table.freeze(BossAI)
