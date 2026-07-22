--!strict

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Modules = ReplicatedStorage.Modules

local Logger = require(Modules.Logger)
local SharedTypes = require(Modules.SharedTypes)
local WeaponConfig = require(Modules.WeaponConfig)

type WeaponId = SharedTypes.WeaponId

export type ProjectileHitData = {
	Owner: Player,
	WeaponId: WeaponId,
	HitInstance: Instance,
	HitPosition: Vector3,
	HitNormal: Vector3,
	Direction: Vector3,
	ProjectileInstance: BasePart,
}

export type DamageResult = {
	Applied: boolean,
	Target: Model?,
	PreviousHealth: number?,
	CurrentHealth: number?,
	Damage: number?,
	Killed: boolean,
	Reason: string?,
}

local ENEMY_TAG = "Enemy"
local MAX_HEALTH_ATTRIBUTE = "MaxHealth"
local HEALTH_ATTRIBUTE = "Health"

local Log = Logger.new("DamageService")

local DamageService = {}

local DidWarnInvalidDamage = false
local DidWarnAttributeWriteFailure = false
local IsInitialized = false

local function isFinitePositive(value: number): boolean
	return value == value and value > 0 and value < math.huge
end

local function isFiniteNonNegative(value: number): boolean
	return value == value and value >= 0 and value < math.huge
end

local function rejected(reason: string, target: Model?): DamageResult
	return {
		Applied = false,
		Target = target,
		PreviousHealth = nil,
		CurrentHealth = nil,
		Damage = nil,
		Killed = false,
		Reason = reason,
	}
end

local function findEnemyModel(hitInstance: Instance): Model?
	local current: Instance? = hitInstance
	while current ~= nil and current ~= Workspace do
		if current:IsA("Model") and CollectionService:HasTag(current, ENEMY_TAG) then
			return current
		end
		current = current.Parent
	end

	return nil
end

local function isPlayerCharacter(target: Model): boolean
	for _, player in Players:GetPlayers() do
		local character = player.Character
		if character ~= nil and (target == character or target:IsDescendantOf(character)) then
			return true
		end
	end

	return false
end

local function isFangAircraft(target: Model): boolean
	local stageRoot = Workspace:FindFirstChild("StageRoot")
	local aircrafts = if stageRoot ~= nil then stageRoot:FindFirstChild("Aircrafts") else nil
	local fang = if aircrafts ~= nil then aircrafts:FindFirstChild("FANG") else nil
	return fang ~= nil and (target == fang or target:IsDescendantOf(fang))
end

local function getVulcanDamage(weaponId: WeaponId): number?
	if weaponId ~= "VULCAN" then
		return nil
	end

	local weaponSettings = WeaponConfig.Weapons[weaponId]
	if weaponSettings == nil or not isFinitePositive(weaponSettings.Damage) then
		if not DidWarnInvalidDamage then
			DidWarnInvalidDamage = true
			Log:Warn("WeaponConfig.Weapons.VULCAN.Damage is invalid; damage was skipped.")
		end
		return nil
	end

	return weaponSettings.Damage
end

function DamageService.Initialize(): ()
	if IsInitialized then
		return
	end

	IsInitialized = true
	Log:Info("Initialized.")
end

function DamageService.ApplyProjectileHit(hitData: ProjectileHitData?): DamageResult
	if not IsInitialized then
		return rejected("NOT_INITIALIZED", nil)
	end
	if hitData == nil then
		return rejected("INVALID_HIT_DATA", nil)
	end

	if typeof(hitData.Owner) ~= "Instance"
		or not hitData.Owner:IsA("Player")
		or hitData.Owner.Parent ~= Players
	then
		return rejected("OWNER_UNAVAILABLE", nil)
	end

	if typeof(hitData.HitInstance) ~= "Instance" or hitData.HitInstance.Parent == nil then
		return rejected("HIT_INSTANCE_UNAVAILABLE", nil)
	end

	local damage = getVulcanDamage(hitData.WeaponId)
	if damage == nil then
		return rejected("UNSUPPORTED_OR_INVALID_WEAPON", nil)
	end

	local target = findEnemyModel(hitData.HitInstance)
	if target == nil then
		return rejected("NOT_ENEMY", nil)
	end

	if isPlayerCharacter(target) then
		return rejected("PLAYER_CHARACTER", target)
	end

	if isFangAircraft(target) then
		return rejected("FANG_AIRCRAFT", target)
	end

	local maxHealthValue = target:GetAttribute(MAX_HEALTH_ATTRIBUTE)
	if typeof(maxHealthValue) ~= "number" or not isFinitePositive(maxHealthValue) then
		return rejected("INVALID_MAX_HEALTH", target)
	end
	local maxHealth = maxHealthValue :: number

	local healthValue = target:GetAttribute(HEALTH_ATTRIBUTE)
	local previousHealth: number
	if healthValue == nil then
		previousHealth = maxHealth
	elseif typeof(healthValue) ~= "number"
		or not isFiniteNonNegative(healthValue)
		or healthValue > maxHealth
	then
		return rejected("INVALID_HEALTH", target)
	else
		previousHealth = healthValue :: number
	end

	if previousHealth == 0 then
		return {
			Applied = false,
			Target = target,
			PreviousHealth = 0,
			CurrentHealth = 0,
			Damage = 0,
			Killed = false,
			Reason = "ALREADY_DEAD",
		}
	end

	local currentHealth = math.max(previousHealth - damage, 0)
	local appliedDamage = previousHealth - currentHealth
	local writeSucceeded, failureReason = pcall(function(): ()
		target:SetAttribute(HEALTH_ATTRIBUTE, currentHealth)
	end)
	if not writeSucceeded then
		if not DidWarnAttributeWriteFailure then
			DidWarnAttributeWriteFailure = true
			Log:Warn("Failed to update an Enemy Health Attribute; damage was skipped.", failureReason)
		end
		return rejected("HEALTH_WRITE_FAILED", target)
	end

	return {
		Applied = true,
		Target = target,
		PreviousHealth = previousHealth,
		CurrentHealth = currentHealth,
		Damage = appliedDamage,
		Killed = currentHealth == 0,
		Reason = nil,
	}
end

function DamageService.Destroy(): ()
	DidWarnInvalidDamage = false
	DidWarnAttributeWriteFailure = false
	IsInitialized = false
end

return DamageService
