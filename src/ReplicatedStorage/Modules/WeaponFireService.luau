--!strict

local Logger = require(script.Parent.Logger)

export type WeaponFireConfig = {
	WeaponType: string,
	FireInterval: number,
	AllowHoldToFire: boolean,
	InitialDelay: number,
}
export type FireRequest = {
	WeaponType: string,
	FireMode: "PRIMARY",
	Timestamp: number,
	Source: "PLAYER_INPUT",
}
export type FireState = {
	Initialized: boolean,
	Enabled: boolean,
	IsFiring: boolean,
	IsPrimaryHeld: boolean,
	CooldownRemaining: number,
	LastFireTime: number?,
}
export type FireRequestedListener = (request: FireRequest) -> ()
export type FireStateListener = () -> ()

local Log = Logger.new("WeaponFireService")
local MIN_FIRE_INTERVAL = 1 / 120
local MAX_FIRE_INTERVAL = 60
local MAX_DELTA_TIME = 0.25

local WeaponFireService = {}

local CurrentConfig: WeaponFireConfig? = nil
local FireRequestedListeners: { [number]: FireRequestedListener } = {}
local FireStartedListeners: { [number]: FireStateListener } = {}
local FireStoppedListeners: { [number]: FireStateListener } = {}
local NextListenerId = 0
local Initialized = false
local Enabled = false
local Destroyed = false
local IsFiring = false
local IsPrimaryHeld = false
local CooldownRemaining = 0
local LastFireTime: number? = nil

local function isFiniteNumber(value: number): boolean
	return value == value and value > -math.huge and value < math.huge
end

local function isValidConfig(config: any): boolean
	return type(config) == "table"
		and typeof(config.WeaponType) == "string"
		and config.WeaponType ~= ""
		and typeof(config.FireInterval) == "number"
		and isFiniteNumber(config.FireInterval)
		and config.FireInterval >= MIN_FIRE_INTERVAL
		and config.FireInterval <= MAX_FIRE_INTERVAL
		and typeof(config.AllowHoldToFire) == "boolean"
		and typeof(config.InitialDelay) == "number"
		and isFiniteNumber(config.InitialDelay)
		and config.InitialDelay >= 0
		and config.InitialDelay <= MAX_FIRE_INTERVAL
end

local function notify<T>(listeners: { [number]: T }, ...: any): ()
	local snapshot: { T } = {}
	for _, listener in listeners do
		table.insert(snapshot, listener)
	end
	for _, listener in snapshot do
		local succeeded, failureReason = pcall(listener :: any, ...)
		if not succeeded then
			Log:Warn("Warning: Weapon fire listener failed.", failureReason)
		end
	end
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

local function stopFiring(): ()
	if not IsFiring then
		return
	end
	IsFiring = false
	Log:Info("FireStopped.")
	notify(FireStoppedListeners)
end

local function startFiring(): ()
	if IsFiring then
		return
	end
	IsFiring = true
	Log:Info("FireStarted.")
	notify(FireStartedListeners)
end

function WeaponFireService.Initialize(config: WeaponFireConfig?): boolean
	if Initialized then
		Log:Warn("Warning: WeaponFireService is already initialized.")
		return true
	end
	if not isValidConfig(config) then
		Log:Error("Error: Invalid WeaponFireConfig was rejected.")
		return false
	end
	CurrentConfig = table.freeze(table.clone(config :: WeaponFireConfig))
	Initialized = true
	Destroyed = false
	Enabled = false
	IsFiring = false
	IsPrimaryHeld = false
	CooldownRemaining = (CurrentConfig :: WeaponFireConfig).InitialDelay
	LastFireTime = nil
	return true
end

function WeaponFireService.SetEnabled(enabled: boolean): boolean
	if not Initialized or Destroyed then
		return false
	end
	Enabled = enabled
	if not enabled then
		WeaponFireService.Reset()
	end
	return true
end

function WeaponFireService.CanFire(): boolean
	return Initialized
		and not Destroyed
		and Enabled
		and CurrentConfig ~= nil
		and CooldownRemaining <= 0
end

function WeaponFireService.RequestPrimaryFire(): boolean
	if not WeaponFireService.CanFire() then
		return false
	end
	local config = CurrentConfig
	if config == nil then
		return false
	end
	LastFireTime = os.clock()
	CooldownRemaining += config.FireInterval
	local request: FireRequest = table.freeze({
		WeaponType = config.WeaponType,
		FireMode = "PRIMARY",
		Timestamp = LastFireTime,
		Source = "PLAYER_INPUT",
	})
	notify(FireRequestedListeners, request)
	return true
end

function WeaponFireService.SetPrimaryFireHeld(isHeld: any): boolean
	if not Initialized or Destroyed then
		return false
	end
	if typeof(isHeld) ~= "boolean" then
		Log:Warn("Warning: Invalid Primary Fire input was rejected.", isHeld)
		return false
	end
	if IsPrimaryHeld == isHeld then
		return true
	end
	IsPrimaryHeld = isHeld
	if not isHeld then
		stopFiring()
		return true
	end
	if not Enabled then
		return true
	end
	startFiring()
	if CooldownRemaining <= 0 then
		WeaponFireService.RequestPrimaryFire()
	end
	return true
end

function WeaponFireService.Update(deltaTime: any): boolean
	if not Initialized or Destroyed or not Enabled then
		return false
	end
	if typeof(deltaTime) ~= "number"
		or not isFiniteNumber(deltaTime)
		or deltaTime <= 0
		or deltaTime > MAX_DELTA_TIME
	then
		Log:Warn("Warning: Invalid weapon fire deltaTime was rejected.", deltaTime)
		return false
	end
	CooldownRemaining = math.max(CooldownRemaining - deltaTime, -MAX_FIRE_INTERVAL)
	local config = CurrentConfig
	if config == nil or not IsPrimaryHeld or not IsFiring or not config.AllowHoldToFire then
		return true
	end
	if CooldownRemaining <= 0 then
		WeaponFireService.RequestPrimaryFire()
	end
	return true
end

function WeaponFireService.GetFireState(): FireState
	return {
		Initialized = Initialized,
		Enabled = Enabled,
		IsFiring = IsFiring,
		IsPrimaryHeld = IsPrimaryHeld,
		CooldownRemaining = math.max(CooldownRemaining, 0),
		LastFireTime = LastFireTime,
	}
end

function WeaponFireService.OnFireRequested(listener: FireRequestedListener): () -> ()
	return subscribe(FireRequestedListeners, listener)
end

function WeaponFireService.OnFireStarted(listener: FireStateListener): () -> ()
	return subscribe(FireStartedListeners, listener)
end

function WeaponFireService.OnFireStopped(listener: FireStateListener): () -> ()
	return subscribe(FireStoppedListeners, listener)
end

function WeaponFireService.Reset(): ()
	if Destroyed then
		return
	end
	stopFiring()
	IsPrimaryHeld = false
	local config = CurrentConfig
	CooldownRemaining = if config ~= nil then config.InitialDelay else 0
	LastFireTime = nil
end

function WeaponFireService.Destroy(): ()
	if Destroyed then
		return
	end
	WeaponFireService.Reset()
	Destroyed = true
	Initialized = false
	Enabled = false
	CurrentConfig = nil
	table.clear(FireRequestedListeners)
	table.clear(FireStartedListeners)
	table.clear(FireStoppedListeners)
end

return WeaponFireService
