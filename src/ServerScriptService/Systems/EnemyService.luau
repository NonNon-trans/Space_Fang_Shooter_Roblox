--!strict

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Modules = ReplicatedStorage.Modules

local EnemyConfig = require(Modules.EnemyConfig)
local FormationConfig = require(Modules.FormationConfig)
local Logger = require(Modules.Logger)
local SharedTypes = require(Modules.SharedTypes)

type EnemyDefinition = EnemyConfig.EnemyDefinition
type EnemyId = SharedTypes.EnemyId
type FormationId = SharedTypes.FormationId
type FormationDefinition = FormationConfig.FormationDefinition

export type ActiveEnemy = {
	Model: Model,
	EnemyId: EnemyId,
	FormationId: FormationId,
	FormationIndex: number,
	PathId: FormationConfig.PathId,
	AttackStart: FormationConfig.AttackStartCondition,
	SpawnSequence: number,
}

export type SpawnFormationResult = {
	Success: boolean,
	FormationId: FormationId,
	Enemies: { ActiveEnemy },
	Reason: string?,
}

type ActiveEnemyRecord = ActiveEnemy & {
	DestroyingConnection: RBXScriptConnection?,
}

local ENEMY_TAG = "Enemy"
local ENEMIES_FOLDER_NAME = "Enemies"
local STAGE_ROOT_NAME = "StageRoot"
local TARGET_DRONE_ID: EnemyId = "TARGET_DRONE"
local HITBOX_TRANSPARENCY = 0.75

local Log = Logger.new("EnemyService")

local EnemyService = {}

local ActiveEnemiesByModel: { [Model]: ActiveEnemyRecord } = {}
local OwnedEnemiesFolder: Folder? = nil
local SpawnSequence = 0
local IsInitialized = false

local function makeActiveEnemySnapshot(record: ActiveEnemyRecord): ActiveEnemy
	return table.freeze({
		Model = record.Model,
		EnemyId = record.EnemyId,
		FormationId = record.FormationId,
		FormationIndex = record.FormationIndex,
		PathId = record.PathId,
		AttackStart = record.AttackStart,
		SpawnSequence = record.SpawnSequence,
	})
end

local function makeFailure(formationId: FormationId, reason: string): SpawnFormationResult
	return table.freeze({
		Success = false,
		FormationId = formationId,
		Enemies = table.freeze({}),
		Reason = reason,
	})
end

local function forgetEnemy(enemy: Model): ()
	local record = ActiveEnemiesByModel[enemy]
	if record == nil then
		return
	end

	ActiveEnemiesByModel[enemy] = nil
	local connection = record.DestroyingConnection
	if connection ~= nil then
		connection:Disconnect()
		record.DestroyingConnection = nil
	end
end

local function registerEnemy(record: ActiveEnemyRecord): ()
	ActiveEnemiesByModel[record.Model] = record
	record.DestroyingConnection = record.Model.Destroying:Connect(function(): ()
		forgetEnemy(record.Model)
	end)
end

local function resolveEnemiesFolder(): (Folder?, string?)
	local stageRoot = Workspace:FindFirstChild(STAGE_ROOT_NAME)
	if stageRoot == nil then
		return nil, "STAGE_ROOT_NOT_FOUND"
	end

	local existing = stageRoot:FindFirstChild(ENEMIES_FOLDER_NAME)
	if existing ~= nil then
		if not existing:IsA("Folder") then
			return nil, "INVALID_ENEMIES_FOLDER"
		end

		return existing, nil
	end

	local folder = Instance.new("Folder")
	folder.Name = ENEMIES_FOLDER_NAME
	local parentSucceeded = pcall(function(): ()
		folder.Parent = stageRoot
	end)
	if not parentSucceeded then
		folder:Destroy()
		return nil, "MODEL_PARENT_FAILED"
	end

	OwnedEnemiesFolder = folder
	return folder, nil
end

local function configureNonCollidingPart(part: BasePart): ()
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.Massless = true
	part.CastShadow = false
end

local function createTargetDroneModel(
	definition: EnemyDefinition,
	spawnCFrame: CFrame,
	formationId: FormationId,
	formationIndex: number,
	pathId: FormationConfig.PathId,
	spawnSequence: number
): (Model?, string?)
	if definition.Id ~= TARGET_DRONE_ID then
		return nil, "MODEL_CREATION_FAILED"
	end

	local model = Instance.new("Model")
	model.Name = `{definition.ModelName}_{spawnSequence}`

	local succeeded, failure = pcall(function(): ()
		local visual = Instance.new("Model")
		visual.Name = "Visual"
		visual.Parent = model

		local body = Instance.new("Part")
		body.Name = "Body"
		body.Shape = Enum.PartType.Ball
		body.Size = Vector3.new(3.5, 3.5, 2)
		body.Material = Enum.Material.Metal
		body.Color = Color3.fromRGB(95, 110, 135)
		body.CFrame = spawnCFrame
		configureNonCollidingPart(body)
		body.CanQuery = false
		body.Parent = visual

		local leftWing = Instance.new("Part")
		leftWing.Name = "LeftWing"
		leftWing.Size = Vector3.new(2.5, 0.45, 1.4)
		leftWing.Material = Enum.Material.Neon
		leftWing.Color = Color3.fromRGB(255, 90, 90)
		leftWing.CFrame = spawnCFrame * CFrame.new(-2.5, 0, 0)
		configureNonCollidingPart(leftWing)
		leftWing.CanQuery = false
		leftWing.Parent = visual

		local rightWing = leftWing:Clone()
		rightWing.Name = "RightWing"
		rightWing.CFrame = spawnCFrame * CFrame.new(2.5, 0, 0)
		rightWing.Parent = visual

		local hitbox = Instance.new("Part")
		hitbox.Name = "Hitbox"
		hitbox.Size = definition.HitboxSize
		hitbox.CFrame = spawnCFrame
		hitbox.Transparency = HITBOX_TRANSPARENCY
		hitbox.Material = Enum.Material.ForceField
		hitbox.Color = Color3.fromRGB(255, 190, 80)
		configureNonCollidingPart(hitbox)
		hitbox.CanQuery = true
		hitbox.Parent = model
		model.PrimaryPart = hitbox

		model:SetAttribute("EnemyId", definition.Id)
		model:SetAttribute("FormationId", formationId)
		model:SetAttribute("FormationIndex", formationIndex)
		model:SetAttribute("MaxHealth", definition.MaxHealth)
		model:SetAttribute("Health", definition.MaxHealth)
		model:SetAttribute("DisplayName", definition.DisplayName)
		model:SetAttribute("Score", definition.Score)
		model:SetAttribute("Experience", definition.Experience)
		model:SetAttribute("PathId", pathId)

		CollectionService:AddTag(model, ENEMY_TAG)
	end)
	if not succeeded then
		model:Destroy()
		Log:Warn("Enemy Model configuration failed.", failure)
		return nil, "MODEL_CONFIGURATION_FAILED"
	end

	return model, nil
end

local function spawnEnemyInternal(
	enemiesFolder: Folder,
	formation: FormationDefinition,
	definition: EnemyDefinition,
	formationIndex: number
): (ActiveEnemyRecord?, string?)
	SpawnSequence += 1
	local spawnSequence = SpawnSequence
	local offset = formation.UnitSpacing * (formationIndex - 1)
	local spawnCFrame = formation.SpawnCFrame * CFrame.new(offset)
	local model, createFailure = createTargetDroneModel(
		definition,
		spawnCFrame,
		formation.Id,
		formationIndex,
		formation.PathId,
		spawnSequence
	)
	if model == nil then
		return nil, createFailure or "MODEL_CREATION_FAILED"
	end

	local parentSucceeded, parentFailure = pcall(function(): ()
		model.Parent = enemiesFolder
	end)
	if not parentSucceeded then
		model:Destroy()
		Log:Warn("Enemy Model could not be parented.", parentFailure)
		return nil, "MODEL_PARENT_FAILED"
	end

	local record: ActiveEnemyRecord = {
		Model = model,
		EnemyId = definition.Id,
		FormationId = formation.Id,
		FormationIndex = formationIndex,
		-- EnemyService only transports Path metadata. LUA-035 PathService owns interpretation and movement.
		PathId = formation.PathId,
		AttackStart = formation.AttackStart,
		SpawnSequence = spawnSequence,
		DestroyingConnection = nil,
	}
	registerEnemy(record)
	return record, nil
end

local function resolveSpawnDefinitions(formationId: FormationId): (FormationDefinition?, EnemyDefinition?, string?)
	local formation = FormationConfig.Get(formationId)
	if formation == nil then
		return nil, nil, "FORMATION_NOT_FOUND"
	end

	local definition = EnemyConfig.Get(formation.EnemyId)
	if definition == nil then
		return nil, nil, "ENEMY_DEFINITION_NOT_FOUND"
	end

	return formation, definition, nil
end

local function rollback(records: { ActiveEnemyRecord }): ()
	for index = #records, 1, -1 do
		local model = records[index].Model
		forgetEnemy(model)
		pcall(function(): ()
			model:Destroy()
		end)
	end
end

local function destroyOwnedFolderIfEmpty(releaseOwnership: boolean): ()
	local folder = OwnedEnemiesFolder
	if folder == nil then
		return
	end

	local stageRoot = Workspace:FindFirstChild(STAGE_ROOT_NAME)
	if folder.Parent == stageRoot
		and stageRoot ~= nil
		and stageRoot:FindFirstChild(ENEMIES_FOLDER_NAME) == folder
		and #folder:GetChildren() == 0
	then
		folder:Destroy()
		OwnedEnemiesFolder = nil
	elseif releaseOwnership then
		OwnedEnemiesFolder = nil
	end
end

function EnemyService.Initialize(): ()
	if IsInitialized then
		return
	end

	IsInitialized = true
	Log:Info("Initialized.")
end

function EnemyService.SpawnEnemy(formationId: FormationId, formationIndex: number): ActiveEnemy?
	if not IsInitialized then
		Log:Warn("SpawnEnemy was rejected because EnemyService is not initialized.")
		return nil
	end

	local formation, definition, resolveFailure = resolveSpawnDefinitions(formationId)
	if formation == nil or definition == nil then
		Log:Warn("SpawnEnemy could not resolve its definition.", resolveFailure)
		return nil
	end
	if formationIndex % 1 ~= 0 or formationIndex < 1 or formationIndex > formation.UnitCount then
		Log:Warn("SpawnEnemy received an invalid FormationIndex.", formationIndex)
		return nil
	end

	local enemiesFolder, folderFailure = resolveEnemiesFolder()
	if enemiesFolder == nil then
		Log:Warn("SpawnEnemy could not resolve Workspace.StageRoot.Enemies.", folderFailure)
		return nil
	end

	local record, spawnFailure = spawnEnemyInternal(enemiesFolder, formation, definition, formationIndex)
	if record == nil then
		Log:Warn("SpawnEnemy failed.", spawnFailure)
		return nil
	end

	return makeActiveEnemySnapshot(record)
end

function EnemyService.SpawnFormation(formationId: FormationId): SpawnFormationResult
	if not IsInitialized then
		return makeFailure(formationId, "NOT_INITIALIZED")
	end

	local formation, definition, resolveFailure = resolveSpawnDefinitions(formationId)
	if formation == nil or definition == nil then
		return makeFailure(formationId, resolveFailure or "FORMATION_NOT_FOUND")
	end

	local enemiesFolder, folderFailure = resolveEnemiesFolder()
	if enemiesFolder == nil then
		return makeFailure(formationId, folderFailure or "STAGE_ROOT_NOT_FOUND")
	end

	local records: { ActiveEnemyRecord } = {}
	for formationIndex = 1, formation.UnitCount do
		local record, spawnFailure = spawnEnemyInternal(enemiesFolder, formation, definition, formationIndex)
		if record == nil then
			rollback(records)
			destroyOwnedFolderIfEmpty(false)
			return makeFailure(formationId, spawnFailure or "MODEL_CREATION_FAILED")
		end
		table.insert(records, record)
	end

	local snapshots: { ActiveEnemy } = {}
	for _, record in records do
		table.insert(snapshots, makeActiveEnemySnapshot(record))
	end
	table.freeze(snapshots)

	return table.freeze({
		Success = true,
		FormationId = formationId,
		Enemies = snapshots,
	})
end

function EnemyService.DestroyEnemy(enemy: Model): boolean
	if ActiveEnemiesByModel[enemy] == nil then
		return false
	end

	local succeeded, failure = pcall(function(): ()
		enemy:Destroy()
	end)
	if not succeeded then
		Log:Warn("Enemy Model could not be destroyed.", failure)
		return false
	end

	forgetEnemy(enemy)
	return true
end

function EnemyService.DestroyAll(): ()
	local enemies: { Model } = {}
	for model in ActiveEnemiesByModel do
		table.insert(enemies, model)
	end

	for _, model in enemies do
		EnemyService.DestroyEnemy(model)
	end

	destroyOwnedFolderIfEmpty(false)
end

function EnemyService.GetActiveEnemies(): { ActiveEnemy }
	local staleEnemies: { Model } = {}
	for model in ActiveEnemiesByModel do
		if model.Parent == nil then
			table.insert(staleEnemies, model)
		end
	end
	for _, model in staleEnemies do
		forgetEnemy(model)
	end

	local records: { ActiveEnemyRecord } = {}
	for _, record in ActiveEnemiesByModel do
		table.insert(records, record)
	end
	table.sort(records, function(left: ActiveEnemyRecord, right: ActiveEnemyRecord): boolean
		return left.SpawnSequence < right.SpawnSequence
	end)

	local snapshots: { ActiveEnemy } = {}
	for _, record in records do
		table.insert(snapshots, makeActiveEnemySnapshot(record))
	end
	table.freeze(snapshots)
	return snapshots
end

function EnemyService.Destroy(): ()
	EnemyService.DestroyAll()

	local remainingEnemies: { Model } = {}
	for model in ActiveEnemiesByModel do
		table.insert(remainingEnemies, model)
	end
	for _, model in remainingEnemies do
		forgetEnemy(model)
	end
	destroyOwnedFolderIfEmpty(true)

	SpawnSequence = 0
	IsInitialized = false
	Log:Info("Destroyed.")
end

return table.freeze(EnemyService)
