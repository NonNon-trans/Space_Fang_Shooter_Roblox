--!strict

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Modules = ReplicatedStorage.Modules

local EnemyConfig = require(Modules.EnemyConfig)
local Logger = require(Modules.Logger)
local SharedTypes = require(Modules.SharedTypes)
local WeaponConfig = require(Modules.WeaponConfig)

type EnemyDefinition = EnemyConfig.EnemyDefinition
type EnemyId = SharedTypes.EnemyId
type MuzzleInstance = BasePart | Attachment

local TARGET_ENEMY_ID: EnemyId = "TARGET_DRONE"
local ENEMY_TAG = "Enemy"
local ENEMIES_FOLDER_NAME = "Enemies"
local FANG_MODEL_NAME = "FANG"
local TARGET_DISTANCE_STUDS = 40
local FALLBACK_TARGET_CFRAME = CFrame.lookAt(Vector3.new(0, 20, -40), Vector3.new(0, 20, 0))
local HITBOX_TRANSPARENCY = 0.75

local Log = Logger.new("TargetEnemyService")

local TargetEnemyService = {}

local TargetModel: Model? = nil
local TargetDestroyingConnection: RBXScriptConnection? = nil
local EnemiesFolder: Folder? = nil
local OwnsTargetModel = false
local CreatedEnemiesFolder = false
local WarnedReasons: { [string]: boolean } = {}
local IsInitialized = false

local function clearTargetReference(target: Model): ()
	if TargetModel ~= target then
		return
	end

	TargetModel = nil
	OwnsTargetModel = false
	if TargetDestroyingConnection ~= nil then
		TargetDestroyingConnection:Disconnect()
		TargetDestroyingConnection = nil
	end
end

local function bindTargetReference(target: Model): ()
	if TargetDestroyingConnection ~= nil then
		TargetDestroyingConnection:Disconnect()
	end

	TargetModel = target
	TargetDestroyingConnection = target.Destroying:Connect(function(): ()
		clearTargetReference(target)
	end)
end

local function warnOnce(reason: string, message: string, ...: any): ()
	if WarnedReasons[reason] then
		return
	end

	WarnedReasons[reason] = true
	Log:Warn(message, ...)
end

local function isFinitePositive(value: number): boolean
	return value == value and value > 0 and value < math.huge
end

local function isFinitePositiveVector3(value: Vector3): boolean
	return isFinitePositive(value.X) and isFinitePositive(value.Y) and isFinitePositive(value.Z)
end

local function validateDefinition(definition: EnemyDefinition): boolean
	if definition.Id ~= TARGET_ENEMY_ID
		or definition.ModelName == ""
		or not isFinitePositive(definition.MaxHealth)
		or not isFinitePositiveVector3(definition.HitboxSize)
	then
		warnOnce("InvalidDefinition", "EnemyConfig TARGET_DRONE definition is invalid; target creation was skipped.")
		return false
	end

	return true
end

local function getOrCreateEnemiesFolder(stageRoot: Instance): Folder?
	local existing = stageRoot:FindFirstChild(ENEMIES_FOLDER_NAME)
	if existing ~= nil then
		if not existing:IsA("Folder") then
			warnOnce("InvalidEnemiesFolder", "Workspace.StageRoot.Enemies must be a Folder.")
			return nil
		end

		return existing
	end

	local folder = Instance.new("Folder")
	folder.Name = ENEMIES_FOLDER_NAME
	folder.Parent = stageRoot
	CreatedEnemiesFolder = true
	return folder
end

local function findFangMuzzle(): MuzzleInstance?
	local stageRoot = Workspace:FindFirstChild("StageRoot")
	local aircrafts = if stageRoot ~= nil then stageRoot:FindFirstChild("Aircrafts") else nil
	local fang = if aircrafts ~= nil then aircrafts:FindFirstChild(FANG_MODEL_NAME) else nil
	if fang == nil or not fang:IsA("Model") then
		return nil
	end

	local muzzleName = WeaponConfig.Weapons.VULCAN.Muzzle.PartName
	local muzzle = fang:FindFirstChild(muzzleName, true)
	if muzzle ~= nil and (muzzle:IsA("BasePart") or muzzle:IsA("Attachment")) then
		return muzzle
	end

	return nil
end

local function getMuzzleCFrame(muzzle: MuzzleInstance): CFrame
	if muzzle:IsA("Attachment") then
		return muzzle.WorldCFrame
	end

	return muzzle.CFrame
end

local function resolveTargetCFrame(): CFrame
	local muzzle = findFangMuzzle()
	if muzzle == nil then
		warnOnce("MissingMuzzle", "FANG Muzzle was unavailable; TargetDrone uses its temporary fallback position.")
		return FALLBACK_TARGET_CFRAME
	end

	local succeeded, muzzleCFrameValue = pcall(getMuzzleCFrame, muzzle)
	if not succeeded or typeof(muzzleCFrameValue) ~= "CFrame" then
		warnOnce("InvalidMuzzle", "FANG Muzzle CFrame was unavailable; TargetDrone uses its temporary fallback position.")
		return FALLBACK_TARGET_CFRAME
	end

	local muzzleCFrame = muzzleCFrameValue :: CFrame
	local targetPosition = muzzleCFrame.Position + muzzleCFrame.LookVector * TARGET_DISTANCE_STUDS
	return CFrame.lookAt(targetPosition, muzzleCFrame.Position)
end

local function configureNonCollidingPart(part: BasePart): ()
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.Massless = true
end

local function getOrCreatePart(parent: Instance, name: string): Part?
	local existing = parent:FindFirstChild(name)
	if existing ~= nil then
		if not existing:IsA("Part") then
			return nil
		end

		return existing
	end

	local part = Instance.new("Part")
	part.Name = name
	part.Parent = parent
	return part
end

local function configureVisual(model: Model, targetCFrame: CFrame): boolean
	local visualInstance = model:FindFirstChild("Visual")
	local visual: Model
	if visualInstance == nil then
		visual = Instance.new("Model")
		visual.Name = "Visual"
		visual.Parent = model
	elseif visualInstance:IsA("Model") then
		visual = visualInstance
	else
		return false
	end

	local body = getOrCreatePart(visual, "Body")
	local leftWing = getOrCreatePart(visual, "LeftWing")
	local rightWing = getOrCreatePart(visual, "RightWing")
	if body == nil or leftWing == nil or rightWing == nil then
		return false
	end

	body.Shape = Enum.PartType.Ball
	body.Size = Vector3.new(3.5, 3.5, 2)
	body.Material = Enum.Material.Metal
	body.Color = Color3.fromRGB(95, 110, 135)
	body.CFrame = targetCFrame

	for _, wing in { leftWing, rightWing } do
		wing.Shape = Enum.PartType.Block
		wing.Size = Vector3.new(2.5, 0.45, 1.4)
		wing.Material = Enum.Material.Neon
		wing.Color = Color3.fromRGB(255, 90, 90)
	end
	leftWing.CFrame = targetCFrame * CFrame.new(-2.5, 0, 0)
	rightWing.CFrame = targetCFrame * CFrame.new(2.5, 0, 0)

	for _, part in { body, leftWing, rightWing } do
		configureNonCollidingPart(part)
		part.CanQuery = false
		part.CastShadow = false
	end

	return true
end

local function configureHitbox(model: Model, definition: EnemyDefinition, targetCFrame: CFrame): BasePart?
	local hitboxInstance = model:FindFirstChild("Hitbox")
	local hitbox: BasePart
	if hitboxInstance == nil then
		local part = Instance.new("Part")
		part.Name = "Hitbox"
		part.Parent = model
		hitbox = part
	elseif hitboxInstance:IsA("BasePart") then
		hitbox = hitboxInstance
	else
		return nil
	end

	hitbox.Size = definition.HitboxSize
	hitbox.CFrame = targetCFrame
	hitbox.Transparency = HITBOX_TRANSPARENCY
	hitbox.Material = Enum.Material.ForceField
	hitbox.Color = Color3.fromRGB(255, 190, 80)
	configureNonCollidingPart(hitbox)
	hitbox.CanQuery = true
	hitbox.CastShadow = false
	return hitbox
end

local function configureAttributesAndTag(model: Model, definition: EnemyDefinition): boolean
	local attributesSucceeded, attributeFailure = pcall(function(): ()
		model:SetAttribute("EnemyId", definition.Id)
		model:SetAttribute("MaxHealth", definition.MaxHealth)
		model:SetAttribute("Health", definition.MaxHealth)
		model:SetAttribute("DisplayName", definition.DisplayName)
		model:SetAttribute("Score", definition.Score)
		model:SetAttribute("Experience", definition.Experience)
	end)
	if not attributesSucceeded then
		warnOnce("AttributeFailure", "TargetDrone Attributes could not be configured.", attributeFailure)
		return false
	end

	local tagSucceeded, tagFailure = pcall(CollectionService.AddTag, CollectionService, model, ENEMY_TAG)
	if not tagSucceeded then
		warnOnce("TagFailure", "TargetDrone Enemy tag could not be configured.", tagFailure)
		return false
	end

	return true
end

local function configureTarget(model: Model, definition: EnemyDefinition, targetCFrame: CFrame): boolean
	if not configureVisual(model, targetCFrame) then
		warnOnce("InvalidVisual", "TargetDrone.Visual could not be configured.")
		return false
	end

	local hitbox = configureHitbox(model, definition, targetCFrame)
	if hitbox == nil then
		warnOnce("InvalidHitbox", "TargetDrone.Hitbox could not be configured.")
		return false
	end

	if not configureAttributesAndTag(model, definition) then
		return false
	end

	model.PrimaryPart = hitbox
	return true
end

local function createOrReuseTarget(enemiesFolder: Folder, definition: EnemyDefinition): Model?
	local existing = enemiesFolder:FindFirstChild(definition.ModelName)
	local model: Model
	if existing == nil then
		model = Instance.new("Model")
		model.Name = definition.ModelName
		OwnsTargetModel = true
	elseif existing:IsA("Model") then
		model = existing
		OwnsTargetModel = false
	else
		warnOnce("InvalidExistingTarget", `Workspace.StageRoot.Enemies.{definition.ModelName} must be a Model.`)
		return nil
	end

	local configured = configureTarget(model, definition, resolveTargetCFrame())
	if not configured then
		if OwnsTargetModel then
			model:Destroy()
			OwnsTargetModel = false
		end
		return nil
	end

	if model.Parent == nil then
		local parentSucceeded, parentFailure = pcall(function(): ()
			model.Parent = enemiesFolder
		end)
		if not parentSucceeded then
			warnOnce("ParentFailure", "TargetDrone could not be parented to Workspace.StageRoot.Enemies.", parentFailure)
			model:Destroy()
			OwnsTargetModel = false
			return nil
		end
	end

	return model
end

function TargetEnemyService.Initialize(): ()
	if IsInitialized then
		return
	end

	local definition = EnemyConfig.Get(TARGET_ENEMY_ID)
	if definition == nil then
		warnOnce("MissingDefinition", "EnemyConfig TARGET_DRONE definition was not found; target creation was skipped.")
		return
	end
	if not validateDefinition(definition) then
		return
	end

	local stageRoot = Workspace:FindFirstChild("StageRoot")
	if stageRoot == nil then
		warnOnce("MissingStageRoot", "Workspace.StageRoot was not found; TargetDrone creation was skipped.")
		return
	end

	local enemiesFolder = getOrCreateEnemiesFolder(stageRoot)
	if enemiesFolder == nil then
		return
	end
	EnemiesFolder = enemiesFolder

	local target = createOrReuseTarget(enemiesFolder, definition)
	if target ~= nil then
		bindTargetReference(target)
		IsInitialized = true
		Log:Info("Initialized.", "Target:", target:GetFullName())
	end
end

function TargetEnemyService.GetTarget(): Model?
	local target = TargetModel
	if target ~= nil and target.Parent ~= nil then
		return target
	end
	if target ~= nil then
		warnOnce("StaleTargetReference", "A stale TargetDrone reference was cleared.")
		clearTargetReference(target)
	end

	return nil
end

function TargetEnemyService.Destroy(): ()
	local target = TargetModel
	if TargetDestroyingConnection ~= nil then
		TargetDestroyingConnection:Disconnect()
		TargetDestroyingConnection = nil
	end
	if OwnsTargetModel and target ~= nil then
		pcall(function(): ()
			target:Destroy()
		end)
	end

	local enemiesFolder = EnemiesFolder
	if CreatedEnemiesFolder and enemiesFolder ~= nil and #enemiesFolder:GetChildren() == 0 then
		enemiesFolder:Destroy()
	end

	TargetModel = nil
	EnemiesFolder = nil
	OwnsTargetModel = false
	CreatedEnemiesFolder = false
	WarnedReasons = {}
	IsInitialized = false
end

return TargetEnemyService
