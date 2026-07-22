--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Modules = ReplicatedStorage.Modules

local Logger = require(Modules.Logger)
local RemoteRegistry = require(Modules.RemoteRegistry)
local SharedTypes = require(Modules.SharedTypes)
local WeaponConfig = require(Modules.WeaponConfig)
local ProjectileService = require(script.Parent.ProjectileService)

type WeaponId = SharedTypes.WeaponId

local Log = Logger.new("CombatService")

local CombatService = {}

local LastAcceptedFireTimes: { [Player]: { [WeaponId]: number } } = {}
local FireWeaponConnection: RBXScriptConnection? = nil
local PlayerRemovingConnection: RBXScriptConnection? = nil
local IsInitialized = false

local function isFinitePositive(value: number): boolean
	return value == value and value > 0 and value < math.huge
end

local function getWeaponSettings(value: unknown): WeaponConfig.WeaponSettings?
	if typeof(value) ~= "string" then
		return nil
	end

	return WeaponConfig.Weapons[value :: WeaponId]
end

local function canAcceptFire(player: Player, weaponSettings: WeaponConfig.WeaponSettings, now: number): boolean
	local playerFireTimes = LastAcceptedFireTimes[player]
	if playerFireTimes == nil then
		playerFireTimes = {}
		LastAcceptedFireTimes[player] = playerFireTimes
	end

	local lastAcceptedTime = playerFireTimes[weaponSettings.WeaponId]
	if lastAcceptedTime ~= nil and now - lastAcceptedTime < weaponSettings.FireInterval then
		return false
	end

	playerFireTimes[weaponSettings.WeaponId] = now
	return true
end

local function onFireWeapon(player: Player, weaponIdValue: unknown): ()
	local weaponSettings = getWeaponSettings(weaponIdValue)
	if weaponSettings == nil then
		Log:Debug("Rejected an invalid FireWeapon request.", "Player:", player.UserId)
		return
	end

	if not canAcceptFire(player, weaponSettings, os.clock()) then
		return
	end

	ProjectileService.Fire(player, weaponSettings)
	Log:Debug("Accepted FireWeapon request.", "Player:", player.UserId, "Weapon:", weaponSettings.WeaponId)
end

local function clearPlayerState(player: Player): ()
	LastAcceptedFireTimes[player] = nil
end

local function validateWeaponConfig(): ()
	for weaponId, weaponSettings in WeaponConfig.Weapons do
		if weaponSettings.WeaponId ~= weaponId then
			error(`WeaponConfig key {weaponId} does not match WeaponId {weaponSettings.WeaponId}`)
		end

		if not isFinitePositive(weaponSettings.FireInterval) then
			error(`WeaponConfig.Weapons.{weaponId}.FireInterval must be a finite positive number`)
		end
	end
end

function CombatService.Initialize(): ()
	if IsInitialized then
		return
	end

	validateWeaponConfig()

	local fireWeaponRemote = RemoteRegistry.GetRemote(RemoteRegistry.Names.FireWeapon)
	FireWeaponConnection = fireWeaponRemote.OnServerEvent:Connect(onFireWeapon)
	PlayerRemovingConnection = Players.PlayerRemoving:Connect(clearPlayerState)
	IsInitialized = true

	Log:Info("Initialized.")
end

function CombatService.Destroy(): ()
	if FireWeaponConnection ~= nil then
		FireWeaponConnection:Disconnect()
		FireWeaponConnection = nil
	end

	if PlayerRemovingConnection ~= nil then
		PlayerRemovingConnection:Disconnect()
		PlayerRemovingConnection = nil
	end

	LastAcceptedFireTimes = {}
	IsInitialized = false
end

return CombatService
