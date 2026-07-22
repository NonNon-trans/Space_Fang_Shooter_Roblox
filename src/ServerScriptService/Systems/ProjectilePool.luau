--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Logger = require(ReplicatedStorage.Modules.Logger)

export type Projectile = BasePart | Model

type ProjectileState = "Available" | "Active"
type ProjectileRecord = {
	Projectile: Projectile,
	ProjectileType: string,
	State: ProjectileState,
	BaselineInstances: { [Instance]: boolean },
	BaselineAttributes: { [Instance]: { [string]: any } },
	BaselineTransparency: { [Instance]: number },
	BaselineEnabled: { [Instance]: boolean },
}

local SETTINGS = table.freeze({
	InitialSize = 32,
	MaxSize = 128,
	DefaultProjectileType = "VULCAN",
})

local RUNTIME_FOLDER_NAME = "Runtime"
local PROJECTILES_FOLDER_NAME = "Projectiles"
local AVAILABLE_FOLDER_NAME = "Available"
local ACTIVE_FOLDER_NAME = "Active"
local STATE_ATTRIBUTE_NAME = "ProjectilePoolState"
local TYPE_ATTRIBUTE_NAME = "ProjectileType"
local WAITING_CFRAME = CFrame.new(0, -10_000, 0)

local Log = Logger.new("ProjectilePool")

local ProjectilePool = {}

local Records: { [Instance]: ProjectileRecord } = {}
local AvailableByType: { [string]: { Projectile } } = {}
local ManagedCount = 0
local AvailableCount = 0
local ActiveCount = 0

local RuntimeFolder: Folder? = nil
local ProjectilesFolder: Folder? = nil
local AvailableFolder: Folder? = nil
local ActiveFolder: Folder? = nil
local CreatedRuntimeFolder = false
local CreatedProjectilesFolder = false
local CreatedAvailableFolder = false
local CreatedActiveFolder = false
local DidWarnExhausted = false
local WarnedAssetTypes: { [string]: boolean } = {}
local DidWarnAcquireActivationFailure = false
local DidWarnReleaseResetFailure = false
local IsInitialized = false

local function getOrCreateFolder(parent: Instance, name: string): (Folder, boolean)
	local existing = parent:FindFirstChild(name)
	if existing ~= nil then
		if not existing:IsA("Folder") then
			error(`Expected {parent:GetFullName()}.{name} to be a Folder, found {existing.ClassName}`)
		end

		return existing, false
	end

	local folder = Instance.new("Folder")
	folder.Name = name
	folder.Parent = parent
	return folder, true
end

local function getDescendantsIncludingRoot(projectile: Projectile): { Instance }
	local instances = { projectile :: Instance }
	for _, descendant in projectile:GetDescendants() do
		table.insert(instances, descendant)
	end
	return instances
end

local function captureBaseline(projectile: Projectile): (
	{ [Instance]: boolean },
	{ [Instance]: { [string]: any } },
	{ [Instance]: number },
	{ [Instance]: boolean }
)
	local baselineInstances: { [Instance]: boolean } = {}
	local baselineAttributes: { [Instance]: { [string]: any } } = {}
	local baselineTransparency: { [Instance]: number } = {}
	local baselineEnabled: { [Instance]: boolean } = {}

	for _, instance in getDescendantsIncludingRoot(projectile) do
		baselineInstances[instance] = true
		baselineAttributes[instance] = instance:GetAttributes()

		if instance:IsA("BasePart") or instance:IsA("Decal") or instance:IsA("Texture") then
			baselineTransparency[instance] = instance.Transparency
		elseif instance:IsA("Trail")
			or instance:IsA("ParticleEmitter")
			or instance:IsA("Beam")
			or instance:IsA("PointLight")
			or instance:IsA("SpotLight")
			or instance:IsA("SurfaceLight")
		then
			baselineEnabled[instance] = instance.Enabled
		end
	end

	return baselineInstances, baselineAttributes, baselineTransparency, baselineEnabled
end

local function restoreAttributes(record: ProjectileRecord): ()
	for instance, baseline in record.BaselineAttributes do
		if instance.Parent == nil and instance ~= record.Projectile then
			continue
		end

		for attributeName in instance:GetAttributes() do
			if baseline[attributeName] == nil then
				instance:SetAttribute(attributeName, nil)
			end
		end

		for attributeName, value in baseline do
			instance:SetAttribute(attributeName, value)
		end
	end
end

local function removeTemporaryDescendants(record: ProjectileRecord): ()
	for _, descendant in record.Projectile:GetDescendants() do
		if not record.BaselineInstances[descendant] then
			descendant:Destroy()
		end
	end
end

local function configureBasePart(basePart: BasePart): ()
	basePart.Anchored = true
	basePart.CanCollide = false
	basePart.CanTouch = false
	basePart.CanQuery = false
	basePart.CastShadow = false
	basePart.Massless = true
	basePart.AssemblyLinearVelocity = Vector3.zero
	basePart.AssemblyAngularVelocity = Vector3.zero
end

local function resetToAvailable(record: ProjectileRecord): ()
	local projectile = record.Projectile

	removeTemporaryDescendants(record)
	restoreAttributes(record)
	projectile:PivotTo(WAITING_CFRAME)

	for _, instance in getDescendantsIncludingRoot(projectile) do
		if instance:IsA("BasePart") then
			configureBasePart(instance)
			instance.Transparency = 1
		elseif instance:IsA("Decal") or instance:IsA("Texture") then
			instance.Transparency = 1
		elseif instance:IsA("Trail") then
			instance.Enabled = false
			instance:Clear()
		elseif instance:IsA("ParticleEmitter") then
			instance.Enabled = false
			instance:Clear()
		elseif instance:IsA("Beam") then
			instance.Enabled = false
		elseif instance:IsA("PointLight") or instance:IsA("SpotLight") or instance:IsA("SurfaceLight") then
			instance.Enabled = false
		elseif instance:IsA("Sound") then
			instance:Stop()
			instance.TimePosition = 0
		end
	end

	projectile:SetAttribute(STATE_ATTRIBUTE_NAME, "Available")
	projectile:SetAttribute(TYPE_ATTRIBUTE_NAME, record.ProjectileType)

	local availableFolder = AvailableFolder
	if availableFolder == nil then
		error("ProjectilePool Available folder is unavailable")
	end
	projectile.Parent = availableFolder
	record.State = "Available"
end

local function activate(record: ProjectileRecord): ()
	local projectile = record.Projectile
	local activeFolder = ActiveFolder
	if activeFolder == nil then
		error("ProjectilePool Active folder is unavailable")
	end

	restoreAttributes(record)
	for instance, transparency in record.BaselineTransparency do
		if instance:IsA("BasePart") or instance:IsA("Decal") or instance:IsA("Texture") then
			instance.Transparency = transparency
		end
	end
	for instance, enabled in record.BaselineEnabled do
		if instance:IsA("Trail")
			or instance:IsA("ParticleEmitter")
			or instance:IsA("Beam")
			or instance:IsA("PointLight")
			or instance:IsA("SpotLight")
			or instance:IsA("SurfaceLight")
		then
			instance.Enabled = enabled
		end
	end

	projectile:SetAttribute(STATE_ATTRIBUTE_NAME, "Active")
	projectile:SetAttribute(TYPE_ATTRIBUTE_NAME, record.ProjectileType)
	projectile.Parent = activeFolder
	record.State = "Active"
end

local function createFallbackProjectile(projectileType: string): Part
	local projectile = Instance.new("Part")
	projectile.Name = `{projectileType}Projectile`
	projectile.Size = Vector3.new(0.25, 0.25, 2)
	projectile.Material = Enum.Material.Neon
	projectile.Color = Color3.fromRGB(120, 225, 255)
	projectile.Transparency = 0
	configureBasePart(projectile)
	return projectile
end

local function findProjectileAsset(projectileType: string): Projectile?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local projectiles = if assets ~= nil then assets:FindFirstChild("Projectiles") else nil
	local asset = if projectiles ~= nil then projectiles:FindFirstChild(projectileType) else nil
	if asset == nil then
		return nil
	end

	if not asset:IsA("BasePart") and not asset:IsA("Model") then
		if not WarnedAssetTypes[projectileType] then
			WarnedAssetTypes[projectileType] = true
			Log:Warn(`Projectile asset {asset:GetFullName()} must be a BasePart or Model; using fallback Part.`)
		end
		return nil
	end

	local cloned = asset:Clone()
	return cloned :: Projectile
end

local function createProjectile(projectileType: string): Projectile?
	if ManagedCount >= SETTINGS.MaxSize then
		return nil
	end

	local projectile = findProjectileAsset(projectileType)
	if projectile == nil then
		projectile = createFallbackProjectile(projectileType)
	end

	local baselineInstances, baselineAttributes, baselineTransparency, baselineEnabled = captureBaseline(projectile)
	local record: ProjectileRecord = {
		Projectile = projectile,
		ProjectileType = projectileType,
		State = "Available",
		BaselineInstances = baselineInstances,
		BaselineAttributes = baselineAttributes,
		BaselineTransparency = baselineTransparency,
		BaselineEnabled = baselineEnabled,
	}

	Records[projectile] = record
	ManagedCount += 1
	AvailableCount += 1

	local available = AvailableByType[projectileType]
	if available == nil then
		available = {}
		AvailableByType[projectileType] = available
	end
	table.insert(available, projectile)
	resetToAvailable(record)

	return projectile
end

local function createRuntimeFolders(): ()
	local runtimeFolder, createdRuntime = getOrCreateFolder(Workspace, RUNTIME_FOLDER_NAME)
	local projectilesFolder, createdProjectiles = getOrCreateFolder(runtimeFolder, PROJECTILES_FOLDER_NAME)
	local availableFolder, createdAvailable = getOrCreateFolder(projectilesFolder, AVAILABLE_FOLDER_NAME)
	local activeFolder, createdActive = getOrCreateFolder(projectilesFolder, ACTIVE_FOLDER_NAME)

	RuntimeFolder = runtimeFolder
	ProjectilesFolder = projectilesFolder
	AvailableFolder = availableFolder
	ActiveFolder = activeFolder
	CreatedRuntimeFolder = createdRuntime
	CreatedProjectilesFolder = createdProjectiles
	CreatedAvailableFolder = createdAvailable
	CreatedActiveFolder = createdActive
end

local function assertInitialized(): ()
	if not IsInitialized then
		error("ProjectilePool must be initialized before use", 3)
	end
end

function ProjectilePool.Initialize(): ()
	if IsInitialized then
		return
	end

	if SETTINGS.InitialSize < 0 or SETTINGS.InitialSize > SETTINGS.MaxSize then
		error("ProjectilePool InitialSize must be between zero and MaxSize")
	end

	createRuntimeFolders()
	IsInitialized = true

	local succeeded, failureReason = pcall(function(): ()
		for _ = 1, SETTINGS.InitialSize do
			if createProjectile(SETTINGS.DefaultProjectileType) == nil then
				error("ProjectilePool failed to create its initial projectiles")
			end
		end
	end)
	if not succeeded then
		ProjectilePool.Destroy()
		error(`ProjectilePool initialization failed: {failureReason}`)
	end

	Log:Info("Initialized.", "InitialSize:", SETTINGS.InitialSize, "MaxSize:", SETTINGS.MaxSize)
end

function ProjectilePool.Acquire(projectileType: string?): Projectile?
	assertInitialized()

	local resolvedType = projectileType or SETTINGS.DefaultProjectileType
	local available = AvailableByType[resolvedType]
	local projectile = if available ~= nil then table.remove(available) else nil

	if projectile == nil then
		projectile = createProjectile(resolvedType)
		if projectile ~= nil then
			available = AvailableByType[resolvedType]
			if available ~= nil then
				table.remove(available)
			end
		end
	end

	if projectile == nil then
		if not DidWarnExhausted then
			DidWarnExhausted = true
			Log:Warn(`ProjectilePool reached MaxSize ({SETTINGS.MaxSize}); Acquire returned nil.`)
		end
		return nil
	end

	local record = Records[projectile]
	if record == nil or record.State ~= "Available" then
		Log:Warn("ProjectilePool found an inconsistent Available entry; Acquire returned nil.")
		return nil
	end

	local activateSucceeded, activateFailure = pcall(activate, record)
	if not activateSucceeded then
		Records[projectile] = nil
		ManagedCount -= 1
		AvailableCount -= 1
		pcall(function(): ()
			projectile:Destroy()
		end)
		if not DidWarnAcquireActivationFailure then
			DidWarnAcquireActivationFailure = true
			Log:Warn("An invalid Projectile could not be activated and was discarded.", activateFailure)
		end
		return nil
	end

	AvailableCount -= 1
	ActiveCount += 1
	return projectile
end

function ProjectilePool.Release(projectile: Instance): boolean
	if not IsInitialized then
		Log:Debug("Ignored Release before ProjectilePool initialization.")
		return false
	end

	local record = Records[projectile]
	if record == nil then
		Log:Debug("Ignored Release for an unmanaged Instance.")
		return false
	end

	if record.State == "Available" then
		Log:Debug("Ignored duplicate Projectile release.", "Projectile:", projectile.Name)
		return false
	end

	local resetSucceeded, failureReason = pcall(resetToAvailable, record)
	if not resetSucceeded then
		Records[projectile] = nil
		ManagedCount -= 1
		ActiveCount -= 1
		pcall(function(): ()
			projectile:Destroy()
		end)
		if not DidWarnReleaseResetFailure then
			DidWarnReleaseResetFailure = true
			Log:Warn("A destroyed or invalid Projectile could not be reset and was discarded.", failureReason)
		end
		return false
	end
	local available = AvailableByType[record.ProjectileType]
	if available == nil then
		available = {}
		AvailableByType[record.ProjectileType] = available
	end
	table.insert(available, record.Projectile)

	ActiveCount -= 1
	AvailableCount += 1
	return true
end

function ProjectilePool.IsManaged(projectile: Instance): boolean
	return Records[projectile] ~= nil
end

function ProjectilePool.GetActiveCount(): number
	return ActiveCount
end

function ProjectilePool.GetAvailableCount(): number
	return AvailableCount
end

function ProjectilePool.Destroy(): ()
	for projectile in Records do
		projectile:Destroy()
	end

	local activeFolder = ActiveFolder
	if CreatedActiveFolder and activeFolder ~= nil and #activeFolder:GetChildren() == 0 then
		activeFolder:Destroy()
	end

	local availableFolder = AvailableFolder
	if CreatedAvailableFolder and availableFolder ~= nil and #availableFolder:GetChildren() == 0 then
		availableFolder:Destroy()
	end

	local projectilesFolder = ProjectilesFolder
	if CreatedProjectilesFolder and projectilesFolder ~= nil and #projectilesFolder:GetChildren() == 0 then
		projectilesFolder:Destroy()
	end

	local runtimeFolder = RuntimeFolder
	if CreatedRuntimeFolder and runtimeFolder ~= nil and #runtimeFolder:GetChildren() == 0 then
		runtimeFolder:Destroy()
	end

	Records = {}
	AvailableByType = {}
	ManagedCount = 0
	AvailableCount = 0
	ActiveCount = 0
	RuntimeFolder = nil
	ProjectilesFolder = nil
	AvailableFolder = nil
	ActiveFolder = nil
	CreatedRuntimeFolder = false
	CreatedProjectilesFolder = false
	CreatedAvailableFolder = false
	CreatedActiveFolder = false
	DidWarnExhausted = false
	WarnedAssetTypes = {}
	DidWarnAcquireActivationFailure = false
	DidWarnReleaseResetFailure = false
	IsInitialized = false
end

return ProjectilePool
