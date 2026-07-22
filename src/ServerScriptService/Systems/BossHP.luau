--!strict

local ServerScriptService = game:GetService("ServerScriptService")

local BossService = require(ServerScriptService.Systems.BossService)
local HPRuntime = require(ServerScriptService.Systems.HPRuntime)

type Runtime = HPRuntime.Runtime

export type HPState = HPRuntime.HPState
export type Snapshot = HPRuntime.Snapshot

local BossHP = {}

local RuntimeState: Runtime = HPRuntime.New()

local function isFiniteNumber(value: any): boolean
	return typeof(value) == "number"
		and value == value
		and value ~= math.huge
		and value ~= -math.huge
end

local function hasActiveBossInstance(): boolean
	local bossInstance = RuntimeState.BossInstance
	return bossInstance ~= nil
		and bossInstance.Parent ~= nil
		and BossService.GetBossInstance() == bossInstance
end

local function canReadRuntime(): boolean
	return RuntimeState.Initialized
		and not RuntimeState.Destroyed
		and hasActiveBossInstance()
end

function BossHP.Initialize(maxHP: number): boolean
	if not isFiniteNumber(maxHP) or maxHP <= 0 then
		return false
	end

	if RuntimeState.Initialized and not RuntimeState.Destroyed then
		return hasActiveBossInstance()
	end

	local bossInstance = BossService.GetBossInstance()
	if bossInstance == nil or not bossInstance:IsA("Model") or bossInstance.Parent == nil then
		return false
	end

	HPRuntime.Reset(RuntimeState)
	RuntimeState.BossInstance = bossInstance
	RuntimeState.MaxHP = maxHP
	RuntimeState.CurrentHP = maxHP
	RuntimeState.Alive = true
	RuntimeState.Initialized = true
	return true
end

function BossHP.ApplyDamage(amount: number): boolean
	if not canReadRuntime() or not isFiniteNumber(amount) or amount < 0 then
		return false
	end

	RuntimeState.CurrentHP = math.max(0, RuntimeState.CurrentHP - amount)
	RuntimeState.Alive = RuntimeState.CurrentHP > 0
	return true
end

function BossHP.GetCurrentHP(): number
	return if canReadRuntime() then RuntimeState.CurrentHP else 0
end

function BossHP.GetMaxHP(): number
	return if canReadRuntime() then RuntimeState.MaxHP else 0
end

function BossHP.IsAlive(): boolean
	return canReadRuntime() and RuntimeState.CurrentHP > 0
end

function BossHP.GetSnapshot(): Snapshot
	if not canReadRuntime() and not RuntimeState.Destroyed then
		return HPRuntime.GetSnapshot(HPRuntime.New())
	end

	return HPRuntime.GetSnapshot(RuntimeState)
end

function BossHP.Destroy(): ()
	HPRuntime.Reset(RuntimeState)
	RuntimeState.Destroyed = true
end

return table.freeze(BossHP)
