--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Modules = ReplicatedStorage.Modules

local Logger = require(Modules.Logger)
local SharedTypes = require(Modules.SharedTypes)
local WeaponConfig = require(Modules.WeaponConfig)
local DamageService = require(script.Parent.DamageService)
local EnemyConfig = require(Modules.EnemyConfig)
local EnemyDestructionService = require(script.Parent.EnemyDestructionService)
local ProjectilePool = require(script.Parent.ProjectilePool)
local RemoteRegistry = require(Modules.RemoteRegistry)

type WeaponId = SharedTypes.WeaponId
type EnemyId = SharedTypes.EnemyId
type HitFeedbackPayload = SharedTypes.HitFeedbackPayload
type MuzzleInstance = BasePart | Attachment
type ActiveProjectile = {
	Instance: BasePart,
	Owner: Player,
	WeaponId: WeaponId,
	Direction: Vector3,
	Speed: number,
	TravelledDistance: number,
	MaxRange: number,
	SpawnTime: number,
	MaxLifetime: number,
	RaycastParams: RaycastParams,
	HitProcessed: boolean,
}
type ProjectileHit = {
	Owner: Player,
	WeaponId: WeaponId,
	HitInstance: Instance,
	HitPosition: Vector3,
	HitNormal: Vector3,
	Direction: Vector3,
	ProjectileInstance: BasePart,
}

local LIFETIME_SAFETY_MARGIN_SECONDS = 0.5

local Log = Logger.new("ProjectileService")

local ProjectileService = {}

local ActiveProjectiles: { [BasePart]: ActiveProjectile } = {}
local WarnedMissingAircraft: { [Player]: boolean } = {}
local WarnedMissingMuzzle: { [Player]: boolean } = {}
local WarnedInvalidConfig: { [WeaponId]: boolean } = {}
local DidWarnNonBasePartProjectile = false
local DidWarnReleaseFailure = false
local DidWarnRaycastFailure = false
local DidWarnDamageFailure = false
local DidWarnEnemyDestructionFailure = false
local HitFeedbackRemote: RemoteEvent? = nil
local HeartbeatConnection: RBXScriptConnection? = nil
local PlayerRemovingConnection: RBXScriptConnection? = nil
local IsInitialized = false

local function isFinitePositive(value: number): boolean
	return value == value and value > 0 and value < math.huge
end

local function isFiniteNumber(value: number): boolean
	return value == value and value > -math.huge and value < math.huge
end

local function isFiniteVector3(value: Vector3): boolean
	return value.X == value.X
		and value.X > -math.huge
		and value.X < math.huge
		and value.Y == value.Y
		and value.Y > -math.huge
		and value.Y < math.huge
		and value.Z == value.Z
		and value.Z > -math.huge
		and value.Z < math.huge
end

local function findCurrentAircraft(player: Player): Model?
	local stageRoot = Workspace:FindFirstChild("StageRoot")
	local aircrafts = if stageRoot ~= nil then stageRoot:FindFirstChild("Aircrafts") else nil
	local candidate = if aircrafts ~= nil then aircrafts:FindFirstChild("FANG") else nil

	-- The current combat prototype has one Rojo-unmanaged FANG model and no
	-- per-player aircraft registry yet. Ownership is still tracked per projectile.
	if candidate == nil or not candidate:IsA("Model") then
		if not WarnedMissingAircraft[player] then
			WarnedMissingAircraft[player] = true
			Log:Warn("Workspace.StageRoot.Aircrafts.FANG was not found; VULCAN fire was skipped.")
		end
		return nil
	end

	return candidate
end

local function findMuzzle(player: Player, aircraft: Model, muzzleName: string): MuzzleInstance?
	local candidate = aircraft:FindFirstChild(muzzleName, true)
	if candidate ~= nil and (candidate:IsA("BasePart") or candidate:IsA("Attachment")) then
		return candidate
	end

	if not WarnedMissingMuzzle[player] then
		WarnedMissingMuzzle[player] = true
		Log:Warn(`FANG.{muzzleName} was not found as a BasePart or Attachment; VULCAN fire was skipped.`)
	end
	return nil
end

local function getMuzzleCFrame(muzzle: MuzzleInstance): CFrame
	if muzzle:IsA("Attachment") then
		return muzzle.WorldCFrame
	end

	return muzzle.CFrame
end

local function createRaycastParams(aircraft: Model, projectile: BasePart): RaycastParams?
	local activeFolder = projectile.Parent
	local projectilesFolder = if activeFolder ~= nil then activeFolder.Parent else nil
	if projectilesFolder == nil or not projectilesFolder:IsA("Folder") or projectilesFolder.Name ~= "Projectiles" then
		return nil
	end

	local raycastParams = RaycastParams.new()
	raycastParams.FilterType = Enum.RaycastFilterType.Exclude
	raycastParams.FilterDescendantsInstances = {
		aircraft,
		projectile,
		projectilesFolder,
	}
	raycastParams.IgnoreWater = true
	return raycastParams
end

local function getEnemyId(target: Model): EnemyId?
	local enemyIdValue = target:GetAttribute("EnemyId")
	if typeof(enemyIdValue) ~= "string" then
		return nil
	end

	local definition = EnemyConfig.Get(enemyIdValue :: EnemyId)
	return if definition ~= nil then definition.Id else nil
end

local function sendHitFeedback(
	activeProjectile: ActiveProjectile,
	raycastResult: RaycastResult,
	damageResult: DamageService.DamageResult
): ()
	local remote = HitFeedbackRemote
	local target = damageResult.Target
	local damage = damageResult.Damage
	if remote == nil
		or activeProjectile.Owner.Parent ~= Players
		or not damageResult.Applied
		or target == nil
		or target.Parent == nil
		or damage == nil
		or not isFinitePositive(damage)
		or not isFiniteVector3(raycastResult.Position)
		or not isFiniteVector3(raycastResult.Normal)
		or not isFinitePositive(raycastResult.Normal.Magnitude)
	then
		return
	end

	local payload: HitFeedbackPayload = {
		Position = raycastResult.Position,
		Normal = raycastResult.Normal,
		Damage = damage,
		Killed = damageResult.Killed,
		EnemyId = getEnemyId(target),
		Target = target,
	}

	pcall(function(): ()
		remote:FireClient(activeProjectile.Owner, payload)
	end)
end

local function handleHit(activeProjectile: ActiveProjectile, raycastResult: RaycastResult): ()
	if activeProjectile.HitProcessed then
		return
	end
	activeProjectile.HitProcessed = true

	local projectileHit: ProjectileHit = {
		Owner = activeProjectile.Owner,
		WeaponId = activeProjectile.WeaponId,
		HitInstance = raycastResult.Instance,
		HitPosition = raycastResult.Position,
		HitNormal = raycastResult.Normal,
		Direction = activeProjectile.Direction,
		ProjectileInstance = activeProjectile.Instance,
	}
	local damageSucceeded, damageResult = pcall(DamageService.ApplyProjectileHit, projectileHit)
	if not damageSucceeded then
		if not DidWarnDamageFailure then
			DidWarnDamageFailure = true
			Log:Warn("DamageService.ApplyProjectileHit failed; projectile release will continue.", damageResult)
		end
		return
	end

	sendHitFeedback(activeProjectile, raycastResult, damageResult)

	local target = damageResult.Target
	if damageResult.Killed and target ~= nil then
		local enemyId = getEnemyId(target)
		local destructionSucceeded, destructionFailure = pcall(
			EnemyDestructionService.TryDestroyEnemy,
			target,
			{
				Player = activeProjectile.Owner,
				Position = raycastResult.Position,
				Normal = raycastResult.Normal,
				EnemyId = enemyId,
				Damage = damageResult.Damage,
				WeaponId = activeProjectile.WeaponId,
			}
		)
		if not destructionSucceeded and not DidWarnEnemyDestructionFailure then
			DidWarnEnemyDestructionFailure = true
			Log:Warn("EnemyDestructionService.TryDestroyEnemy failed; projectile release will continue.", destructionFailure)
		end
	end
end

local function releaseProjectile(projectile: BasePart): ()
	if ActiveProjectiles[projectile] == nil then
		return
	end

	ActiveProjectiles[projectile] = nil
	local succeeded, failureReason = pcall(ProjectilePool.Release, projectile)
	if not succeeded and not DidWarnReleaseFailure then
		DidWarnReleaseFailure = true
		Log:Warn("ProjectilePool.Release failed; the projectile was removed from active updates.", failureReason)
	end
end

local function releasePlayerProjectiles(player: Player): ()
	local projectilesToRelease: { BasePart } = {}
	for projectile, activeProjectile in ActiveProjectiles do
		if activeProjectile.Owner == player then
			table.insert(projectilesToRelease, projectile)
		end
	end

	for _, projectile in projectilesToRelease do
		releaseProjectile(projectile)
	end

	WarnedMissingAircraft[player] = nil
	WarnedMissingMuzzle[player] = nil
end

local function update(deltaTime: number): ()
	if not isFinitePositive(deltaTime) then
		return
	end

	local now = os.clock()
	local projectilesToRelease: { BasePart } = {}

	for projectile, activeProjectile in ActiveProjectiles do
		if activeProjectile.Owner.Parent ~= Players
			or projectile.Parent == nil
			or now - activeProjectile.SpawnTime >= activeProjectile.MaxLifetime
		then
			table.insert(projectilesToRelease, projectile)
			continue
		end

		if not isFiniteVector3(activeProjectile.Direction)
			or not isFinitePositive(activeProjectile.Direction.Magnitude)
			or not isFinitePositive(activeProjectile.Speed)
			or not isFinitePositive(activeProjectile.MaxRange)
			or not isFinitePositive(activeProjectile.MaxLifetime)
			or not isFiniteNumber(activeProjectile.SpawnTime)
			or not isFiniteNumber(activeProjectile.TravelledDistance)
			or activeProjectile.TravelledDistance < 0
		then
			table.insert(projectilesToRelease, projectile)
			continue
		end

		local remainingDistance = activeProjectile.MaxRange - activeProjectile.TravelledDistance
		if remainingDistance <= 0 then
			table.insert(projectilesToRelease, projectile)
			continue
		end

		local castDistance = math.min(activeProjectile.Speed * deltaTime, remainingDistance)
		if not isFinitePositive(castDistance) then
			table.insert(projectilesToRelease, projectile)
			continue
		end

		local startPosition = projectile.Position
		local moveVector = activeProjectile.Direction * castDistance
		local raycastSucceeded, raycastResult = pcall(function(): RaycastResult?
			return Workspace:Raycast(startPosition, moveVector, activeProjectile.RaycastParams)
		end)
		if not raycastSucceeded then
			if not DidWarnRaycastFailure then
				DidWarnRaycastFailure = true
				Log:Warn("Projectile Raycast failed; the affected projectile was released.", raycastResult)
			end
			table.insert(projectilesToRelease, projectile)
			continue
		end

		if raycastResult ~= nil then
			local hitDistance = (raycastResult.Position - startPosition).Magnitude
			activeProjectile.TravelledDistance += hitDistance
			pcall(function(): ()
				projectile.CFrame = CFrame.lookAt(
					raycastResult.Position,
					raycastResult.Position + activeProjectile.Direction
				)
			end)
			handleHit(activeProjectile, raycastResult)
			table.insert(projectilesToRelease, projectile)
			continue
		end

		local moved = pcall(function(): ()
			projectile.CFrame = projectile.CFrame + moveVector
		end)
		if not moved then
			table.insert(projectilesToRelease, projectile)
			continue
		end

		activeProjectile.TravelledDistance += castDistance
		if activeProjectile.TravelledDistance >= activeProjectile.MaxRange then
			table.insert(projectilesToRelease, projectile)
		end
	end

	for _, projectile in projectilesToRelease do
		releaseProjectile(projectile)
	end
end

function ProjectileService.Initialize(): ()
	if IsInitialized then
		return
	end

	local remoteSucceeded, remoteValue = pcall(RemoteRegistry.GetRemote, RemoteRegistry.Names.HitFeedback)
	if remoteSucceeded and typeof(remoteValue) == "Instance" and remoteValue:IsA("RemoteEvent") then
		HitFeedbackRemote = remoteValue
	else
		Log:Warn("HitFeedback RemoteEvent was unavailable; projectile simulation will continue without feedback.")
	end

	HeartbeatConnection = RunService.Heartbeat:Connect(update)
	PlayerRemovingConnection = Players.PlayerRemoving:Connect(releasePlayerProjectiles)
	IsInitialized = true

	Log:Info("Initialized.")
end

function ProjectileService.Fire(player: Player, weaponSettings: WeaponConfig.WeaponSettings): boolean
	if not IsInitialized or player.Parent ~= Players then
		return false
	end

	if weaponSettings.WeaponId ~= "VULCAN" then
		return false
	end

	if not isFinitePositive(weaponSettings.ProjectileSpeed) or not isFinitePositive(weaponSettings.Range) then
		if not WarnedInvalidConfig[weaponSettings.WeaponId] then
			WarnedInvalidConfig[weaponSettings.WeaponId] = true
			Log:Warn("WeaponConfig.Weapons.VULCAN has an invalid ProjectileSpeed or Range.")
		end
		return false
	end

	local aircraft = findCurrentAircraft(player)
	if aircraft == nil then
		return false
	end

	local muzzle = findMuzzle(player, aircraft, weaponSettings.Muzzle.PartName)
	if muzzle == nil then
		return false
	end

	local readMuzzleSucceeded, muzzleCFrameValue = pcall(getMuzzleCFrame, muzzle)
	if not readMuzzleSucceeded or typeof(muzzleCFrameValue) ~= "CFrame" then
		return false
	end
	local muzzleCFrame = muzzleCFrameValue :: CFrame
	local direction = muzzleCFrame.LookVector
	if not isFiniteVector3(direction) or not isFinitePositive(direction.Magnitude) then
		return false
	end
	direction = direction.Unit

	local acquireSucceeded, acquiredProjectile = pcall(ProjectilePool.Acquire, weaponSettings.WeaponId)
	if not acquireSucceeded or acquiredProjectile == nil then
		return false
	end

	if not acquiredProjectile:IsA("BasePart") then
		ProjectilePool.Release(acquiredProjectile)
		if not DidWarnNonBasePartProjectile then
			DidWarnNonBasePartProjectile = true
			Log:Warn("VULCAN Projectile must be a BasePart; the acquired projectile was returned to the pool.")
		end
		return false
	end

	local projectile = acquiredProjectile
	local raycastParams = createRaycastParams(aircraft, projectile)
	if raycastParams == nil then
		ProjectilePool.Release(projectile)
		return false
	end

	local spawnCFrame = CFrame.lookAt(muzzleCFrame.Position, muzzleCFrame.Position + direction)
	local placed = pcall(function(): ()
		projectile.Anchored = true
		projectile.CanCollide = false
		projectile.CanTouch = false
		projectile.CanQuery = false
		projectile.AssemblyLinearVelocity = Vector3.zero
		projectile.AssemblyAngularVelocity = Vector3.zero
		projectile.CFrame = spawnCFrame
	end)
	if not placed then
		ProjectilePool.Release(projectile)
		return false
	end

	ActiveProjectiles[projectile] = {
		Instance = projectile,
		Owner = player,
		WeaponId = weaponSettings.WeaponId,
		Direction = direction,
		Speed = weaponSettings.ProjectileSpeed,
		TravelledDistance = 0,
		MaxRange = weaponSettings.Range,
		SpawnTime = os.clock(),
		MaxLifetime = weaponSettings.Range / weaponSettings.ProjectileSpeed + LIFETIME_SAFETY_MARGIN_SECONDS,
		RaycastParams = raycastParams,
		HitProcessed = false,
	}

	return true
end

function ProjectileService.Destroy(): ()
	if HeartbeatConnection ~= nil then
		HeartbeatConnection:Disconnect()
		HeartbeatConnection = nil
	end

	if PlayerRemovingConnection ~= nil then
		PlayerRemovingConnection:Disconnect()
		PlayerRemovingConnection = nil
	end

	local projectilesToRelease: { BasePart } = {}
	for projectile in ActiveProjectiles do
		table.insert(projectilesToRelease, projectile)
	end
	for _, projectile in projectilesToRelease do
		releaseProjectile(projectile)
	end

	ActiveProjectiles = {}
	WarnedMissingAircraft = {}
	WarnedMissingMuzzle = {}
	WarnedInvalidConfig = {}
	DidWarnNonBasePartProjectile = false
	DidWarnReleaseFailure = false
	DidWarnRaycastFailure = false
	DidWarnDamageFailure = false
	DidWarnEnemyDestructionFailure = false
	HitFeedbackRemote = nil
	IsInitialized = false
end

return ProjectileService
