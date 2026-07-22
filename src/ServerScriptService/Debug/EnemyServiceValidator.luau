--!strict

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local Modules = ReplicatedStorage.Modules
local Systems = ServerScriptService.Systems

local EnemyConfig = require(Modules.EnemyConfig)
local FormationConfig = require(Modules.FormationConfig)
local EnemyService = require(Systems.EnemyService)

type ActiveEnemy = EnemyService.ActiveEnemy

export type ValidationResult = {
	Passed: boolean,
	CheckCount: number,
	Errors: { string },
}

local ENEMY_TAG = "Enemy"
local FORMATION_ID = "TARGET_DRONE_LINE"

local EnemyServiceValidator = {}

local function validateActiveEnemy(
	activeEnemy: ActiveEnemy,
	formation: FormationConfig.FormationDefinition,
	enemiesFolder: Folder,
	check: (boolean, string) -> ()
): ()
	local definition = EnemyConfig.Get(formation.EnemyId)
	check(definition ~= nil, `EnemyConfig is missing {formation.EnemyId}`)
	if definition == nil then
		return
	end

	local expectedPosition = (
		formation.SpawnCFrame * CFrame.new(formation.UnitSpacing * (activeEnemy.FormationIndex - 1))
	).Position
	local primaryPart = activeEnemy.Model.PrimaryPart

	check(activeEnemy.Model.Parent == enemiesFolder, `{activeEnemy.Model.Name} is not parented to StageRoot.Enemies`)
	check(primaryPart ~= nil, `{activeEnemy.Model.Name} has no PrimaryPart`)
	if primaryPart ~= nil then
		check(
			(primaryPart.Position - expectedPosition).Magnitude < 0.001,
			`{activeEnemy.Model.Name} is not at its FormationConfig position`
		)
	end

	check(activeEnemy.EnemyId == definition.Id, `{activeEnemy.Model.Name} has an invalid EnemyId snapshot`)
	check(activeEnemy.FormationId == formation.Id, `{activeEnemy.Model.Name} has an invalid FormationId snapshot`)
	check(activeEnemy.PathId == formation.PathId, `{activeEnemy.Model.Name} has an invalid PathId snapshot`)
	check(activeEnemy.AttackStart == formation.AttackStart, `{activeEnemy.Model.Name} has an invalid AttackStart snapshot`)
	check(activeEnemy.Model:GetAttribute("EnemyId") == definition.Id, `{activeEnemy.Model.Name} has an invalid EnemyId Attribute`)
	check(activeEnemy.Model:GetAttribute("FormationId") == formation.Id, `{activeEnemy.Model.Name} has an invalid FormationId Attribute`)
	check(
		activeEnemy.Model:GetAttribute("FormationIndex") == activeEnemy.FormationIndex,
		`{activeEnemy.Model.Name} has an invalid FormationIndex Attribute`
	)
	check(activeEnemy.Model:GetAttribute("Health") == definition.MaxHealth, `{activeEnemy.Model.Name} has an invalid Health Attribute`)
	check(activeEnemy.Model:GetAttribute("PathId") == formation.PathId, `{activeEnemy.Model.Name} has an invalid PathId Attribute`)
	check(CollectionService:HasTag(activeEnemy.Model, ENEMY_TAG), `{activeEnemy.Model.Name} has no Enemy tag`)
end

function EnemyServiceValidator.Validate(): ValidationResult
	if not RunService:IsStudio() then
		return table.freeze({
			Passed = false,
			CheckCount = 0,
			Errors = table.freeze({ "EnemyServiceValidator is available only in Studio" }),
		})
	end

	local errors: { string } = {}
	local checkCount = 0

	local function check(condition: boolean, failureMessage: string): ()
		checkCount += 1
		if not condition then
			table.insert(errors, failureMessage)
		end
	end

	-- The validator owns no persistent EnemyService state. Always begin and end cleanly.
	EnemyService.Destroy()

	local validationSucceeded, validationFailure = xpcall(function(): ()
		local formation = FormationConfig.Get(FORMATION_ID)
		check(formation ~= nil, `FormationConfig is missing {FORMATION_ID}`)
		if formation == nil then
			return
		end

		local definition = EnemyConfig.Get(formation.EnemyId)
		check(definition ~= nil, `EnemyConfig is missing {formation.EnemyId}`)
		if definition == nil then
			return
		end

		local stageRoot = Workspace:FindFirstChild("StageRoot")
		check(stageRoot ~= nil, "Workspace.StageRoot is missing")
		if stageRoot == nil then
			return
		end

		local existingEnemiesFolder = stageRoot:FindFirstChild("Enemies")
		local externalTarget = if existingEnemiesFolder ~= nil then existingEnemiesFolder:FindFirstChild("TargetDrone") else nil

		local notInitialized = EnemyService.SpawnFormation(FORMATION_ID)
		check(notInitialized.Success == false and notInitialized.Reason == "NOT_INITIALIZED", "SpawnFormation must reject use before Initialize")

		EnemyService.Initialize()
		EnemyService.Initialize()

		local invalidFormation = EnemyService.SpawnFormation("INVALID_FORMATION")
		check(
			invalidFormation.Success == false and invalidFormation.Reason == "FORMATION_NOT_FOUND",
			"SpawnFormation must reject an invalid FormationId"
		)
		check(#invalidFormation.Enemies == 0, "Invalid FormationId returned Enemy snapshots")
		check(#EnemyService.GetActiveEnemies() == 0, "Invalid FormationId changed ActiveEnemies")

		local singleEnemy = EnemyService.SpawnEnemy(FORMATION_ID, 1)
		check(singleEnemy ~= nil, "SpawnEnemy failed")
		if singleEnemy ~= nil then
			check(#EnemyService.GetActiveEnemies() == 1, "SpawnEnemy was not registered in ActiveEnemies")
			check(EnemyService.DestroyEnemy(singleEnemy.Model), "DestroyEnemy rejected a registered Model")
			check(singleEnemy.Model.Parent == nil, "DestroyEnemy did not destroy its registered Model")
			check(#EnemyService.GetActiveEnemies() == 0, "DestroyEnemy did not release ActiveEnemies")
		end

		local spawnResult = EnemyService.SpawnFormation(FORMATION_ID)
		check(spawnResult.Success, `SpawnFormation failed: {spawnResult.Reason or "UNKNOWN"}`)
		check(#spawnResult.Enemies == formation.UnitCount, "SpawnFormation returned an invalid Enemy count")
		check(table.isfrozen(spawnResult) and table.isfrozen(spawnResult.Enemies), "SpawnFormation result must be frozen")

		local secondSpawnResult = EnemyService.SpawnFormation(FORMATION_ID)
		check(secondSpawnResult.Success, `Second SpawnFormation failed: {secondSpawnResult.Reason or "UNKNOWN"}`)
		check(#secondSpawnResult.Enemies == formation.UnitCount, "Second SpawnFormation returned an invalid Enemy count")

		local enemiesFolderInstance = stageRoot:FindFirstChild("Enemies")
		check(enemiesFolderInstance ~= nil and enemiesFolderInstance:IsA("Folder"), "StageRoot.Enemies was not created as a Folder")
		if enemiesFolderInstance == nil or not enemiesFolderInstance:IsA("Folder") then
			return
		end
		local enemiesFolder = enemiesFolderInstance :: Folder

		local activeEnemies = EnemyService.GetActiveEnemies()
		check(#activeEnemies == formation.UnitCount * 2, "GetActiveEnemies did not retain both Formations")
		check(table.isfrozen(activeEnemies), "GetActiveEnemies result must be frozen")
		local previousSpawnSequence = 0
		for activeIndex, activeEnemy in activeEnemies do
			local expectedFormationIndex = ((activeIndex - 1) % formation.UnitCount) + 1
			check(activeEnemy.FormationIndex == expectedFormationIndex, "FormationIndex did not restart for each Formation")
			check(activeEnemy.SpawnSequence > previousSpawnSequence, "GetActiveEnemies is not ordered by SpawnSequence")
			previousSpawnSequence = activeEnemy.SpawnSequence
			validateActiveEnemy(activeEnemy, formation, enemiesFolder, check)
		end

		if externalTarget ~= nil and externalTarget:IsA("Model") then
			check(not EnemyService.DestroyEnemy(externalTarget), "DestroyEnemy accepted an externally owned TargetDrone")
			check(externalTarget.Parent == enemiesFolder, "DestroyEnemy destroyed an externally owned TargetDrone")
		end

		local spawnedModels: { Model } = {}
		for _, activeEnemy in activeEnemies do
			table.insert(spawnedModels, activeEnemy.Model)
		end

		EnemyService.DestroyAll()
		check(#EnemyService.GetActiveEnemies() == 0, "DestroyAll did not release ActiveEnemies")
		for _, model in spawnedModels do
			check(model.Parent == nil, `DestroyAll did not destroy {model.Name}`)
		end

		if existingEnemiesFolder == nil then
			check(stageRoot:FindFirstChild("Enemies") == nil, "DestroyAll left its empty owned Enemies Folder")
		else
			check(stageRoot:FindFirstChild("Enemies") == existingEnemiesFolder, "DestroyAll replaced or removed the shared Enemies Folder")
		end
	end, debug.traceback)

	if not validationSucceeded then
		table.insert(errors, `EnemyService validator raised unexpectedly: {validationFailure}`)
	end

	local cleanupSucceeded, cleanupFailure = pcall(EnemyService.Destroy)
	if not cleanupSucceeded then
		table.insert(errors, `EnemyService validator cleanup failed: {cleanupFailure}`)
	end

	return table.freeze({
		Passed = #errors == 0,
		CheckCount = checkCount,
		Errors = table.freeze(errors),
	})
end

return table.freeze(EnemyServiceValidator)
