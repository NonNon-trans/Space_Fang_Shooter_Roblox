--!strict

local ServerScriptService = game:GetService("ServerScriptService")

local AttackRuntime = require(ServerScriptService.Systems.AttackRuntime)
local BossService = require(ServerScriptService.Systems.BossService)

type Runtime = AttackRuntime.Runtime

export type AttackState = AttackRuntime.AttackState

local DEFAULT_ATTACK_COOLDOWN_SECONDS = 1

local BossAttack = {}

local RuntimeState: Runtime = AttackRuntime.New()

local function isValidDeltaTime(deltaTime: any): boolean
	return typeof(deltaTime) == "number"
		and deltaTime == deltaTime
		and deltaTime ~= math.huge
		and deltaTime ~= -math.huge
		and deltaTime >= 0
end

local function refreshBossInstance(): Model?
	local bossInstance = RuntimeState.BossInstance
	if bossInstance ~= nil and bossInstance.Parent ~= nil then
		return bossInstance
	end

	bossInstance = BossService.GetBossInstance()
	RuntimeState.BossInstance = bossInstance
	return bossInstance
end

local function requestProjectileSpawn(bossInstance: Model): boolean
	-- ProjectileService currently exposes only player-owned weapon fire. This
	-- boundary records an accepted boss projectile request without creating or
	-- simulating a projectile; the dedicated consumer is a later integration.
	return bossInstance.Parent ~= nil
end

function BossAttack.Initialize(): boolean
	if RuntimeState.Initialized and not RuntimeState.Destroyed then
		refreshBossInstance()
		return true
	end

	AttackRuntime.Reset(RuntimeState)
	RuntimeState.BossInstance = BossService.GetBossInstance()
	RuntimeState.Initialized = true
	return true
end

function BossAttack.CanAttack(): boolean
	if not RuntimeState.Initialized
		or RuntimeState.Destroyed
		or RuntimeState.AttackState ~= "Idle"
		or RuntimeState.CooldownRemaining > 0
	then
		return false
	end

	local bossInstance = refreshBossInstance()
	return bossInstance ~= nil
		and bossInstance.Parent ~= nil
end

function BossAttack.PerformAttack(): boolean
	if not BossAttack.CanAttack() then
		return false
	end

	local bossInstance = RuntimeState.BossInstance
	if bossInstance == nil then
		return false
	end

	RuntimeState.AttackState = "Attacking"
	local requestSucceeded, requestAccepted = pcall(requestProjectileSpawn, bossInstance)
	if not requestSucceeded or not requestAccepted then
		RuntimeState.AttackState = "Idle"
		RuntimeState.CooldownRemaining = 0
		return false
	end

	RuntimeState.AttackCount += 1
	RuntimeState.CooldownRemaining = DEFAULT_ATTACK_COOLDOWN_SECONDS
	RuntimeState.AttackState = "Cooldown"
	return true
end

function BossAttack.Update(deltaTime: number): ()
	if not RuntimeState.Initialized or RuntimeState.Destroyed or not isValidDeltaTime(deltaTime) then
		return
	end

	if RuntimeState.AttackState == "Cooldown" then
		RuntimeState.CooldownRemaining = math.max(0, RuntimeState.CooldownRemaining - deltaTime)
		if RuntimeState.CooldownRemaining <= 0 then
			RuntimeState.CooldownRemaining = 0
			RuntimeState.AttackState = "Idle"
		end
		return
	end

	if RuntimeState.AttackState == "Attacking" then
		return
	end

	if BossAttack.CanAttack() then
		BossAttack.PerformAttack()
	end
end

function BossAttack.GetState(): AttackState
	return RuntimeState.AttackState
end

function BossAttack.Destroy(): ()
	AttackRuntime.Reset(RuntimeState)
	RuntimeState.Destroyed = true
end

return table.freeze(BossAttack)
