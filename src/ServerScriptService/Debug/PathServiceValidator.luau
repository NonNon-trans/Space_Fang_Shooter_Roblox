--!strict

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local Modules = ReplicatedStorage.Modules
local Systems = ServerScriptService.Systems

local EnemyConfig = require(Modules.EnemyConfig)
local FormationConfig = require(Modules.FormationConfig)
local PathConfig = require(Modules.PathConfig)
local PathService = require(Systems.PathService)

type ActiveEnemy = PathService.ActiveEnemy

export type ValidationResult = {
	Passed: number,
	Failed: number,
	Total: number,
	Failures: { string },
	Metrics: { [string]: number },
}

local WAIT_SECONDS = 0.6
local DISTANCE_TOLERANCE = 2.5

local PathServiceValidator = {}

local function makeResult(total: number, failures: { string }, metrics: { [string]: number }): ValidationResult
	table.freeze(failures)
	table.freeze(metrics)
	return table.freeze({
		Passed = total - #failures,
		Failed = #failures,
		Total = total,
		Failures = failures,
		Metrics = metrics,
	})
end

local function createValidationFolder(): Folder
	local folder = Instance.new("Folder")
	folder.Name = `__PathServiceValidation_{HttpService:GenerateGUID(false)}`
	folder.Parent = Workspace
	return folder
end

local function createModel(folder: Folder, name: string, withPrimaryPart: boolean): Model
	local model = Instance.new("Model")
	model.Name = name

	local root = Instance.new("Part")
	root.Name = "Root"
	root.Anchored = true
	root.CanCollide = false
	root.CanTouch = false
	root.CanQuery = false
	root.Size = Vector3.new(2, 2, 2)
	root.Parent = model
	if withPrimaryPart then
		model.PrimaryPart = root
	end

	model.Parent = folder
	return model
end

local function makeActiveEnemy(
	model: Model,
	formation: FormationConfig.FormationDefinition,
	formationIndex: number,
	pathId: string?
): ActiveEnemy
	return {
		Model = model,
		EnemyId = formation.EnemyId,
		FormationId = formation.Id,
		FormationIndex = formationIndex,
		PathId = pathId or formation.PathId,
	}
end

function PathServiceValidator.Validate(): ValidationResult
	if not RunService:IsStudio() then
		return makeResult(0, {}, {})
	end

	local total = 0
	local failures: { string } = {}
	local metrics: { [string]: number } = {}
	local folder: Folder? = nil

	local function check(condition: boolean, id: string, message: string): ()
		total += 1
		if not condition then
			table.insert(failures, `{id}: {message}`)
		end
	end

	PathService.Destroy()

	local succeeded, failure = xpcall(function(): ()
		folder = createValidationFolder()

		local formationIds = FormationConfig.GetAllIds()
		local formation = FormationConfig.Get(formationIds[1])
		assert(formation ~= nil, "FormationConfig has no usable definition")
		local enemyDefinition = EnemyConfig.Get(formation.EnemyId)
		assert(enemyDefinition ~= nil, "EnemyConfig has no matching definition")
		local path = PathConfig.Get(formation.PathId)
		assert(path ~= nil, "PathConfig has no matching definition")

		local initializeSucceeded = pcall(PathService.Initialize)
		check(initializeSucceeded, "PS-01", "Initialize raised unexpectedly")
		local secondInitializeSucceeded = pcall(PathService.Initialize)

		local movingModel = createModel(folder :: Folder, "Moving", true)
		local activeEnemy = makeActiveEnemy(movingModel, formation, 1, nil)
		local registerResult = PathService.RegisterEnemy(activeEnemy)
		check(registerResult.Success and #PathService.GetFollowers() == 1, "PS-03", "valid registration failed")

		local duplicateResult = PathService.RegisterEnemy(activeEnemy)
		check(
			not duplicateResult.Success
				and duplicateResult.Reason == "ALREADY_REGISTERED"
				and #PathService.GetFollowers() == 1,
			"PS-04",
			"duplicate registration did not preserve the existing Follower"
		)

		local invalidPathModel = createModel(folder :: Folder, "InvalidPath", true)
		local invalidPathResult = PathService.RegisterEnemy(makeActiveEnemy(invalidPathModel, formation, 1, "__MISSING_PATH__"))
		check(
			not invalidPathResult.Success and invalidPathResult.Reason == "PATH_ID_MISMATCH",
			"PS-05",
			"invalid PathId was not rejected safely"
		)

		local noPrimaryPartModel = createModel(folder :: Folder, "NoPrimaryPart", false)
		local noPrimaryPartResult = PathService.RegisterEnemy(makeActiveEnemy(noPrimaryPartModel, formation, 1, nil))
		check(
			not noPrimaryPartResult.Success and noPrimaryPartResult.Reason == "PRIMARY_PART_NOT_FOUND",
			"PS-06",
			"Model without PrimaryPart was not rejected safely"
		)

		local snapshot = PathService.GetFollower(movingModel)
		check(
			snapshot ~= nil
				and table.isfrozen(snapshot)
				and snapshot.Model == movingModel
				and snapshot.FormationIndex == 1
				and snapshot.LocalOffset == Vector3.zero,
			"PS-07",
			"GetFollower returned an invalid Snapshot"
		)

		local snapshots = PathService.GetFollowers()
		local allSnapshotsFrozen = table.isfrozen(snapshots) and #snapshots == 1
		for _, followerSnapshot in snapshots do
			allSnapshotsFrozen = allSnapshotsFrozen and table.isfrozen(followerSnapshot)
		end
		check(allSnapshotsFrozen, "PS-08", "GetFollowers did not return frozen Snapshots")

		local mutationSucceeded = false
		if snapshot ~= nil then
			mutationSucceeded = pcall(function(): ()
				snapshot.Distance = 999
			end)
		end
		local unchangedSnapshot = PathService.GetFollower(movingModel)
		check(
			not mutationSucceeded and unchangedSnapshot ~= nil and unchangedSnapshot.Distance < 999,
			"PS-09",
			"Snapshot mutation changed or exposed internal state"
		)

		local startedAt = os.clock()
		task.wait(WAIT_SECONDS)
		local elapsed = os.clock() - startedAt
		local movedSnapshot = PathService.GetFollower(movingModel)
		local expectedDistance = enemyDefinition.MoveSpeed * elapsed
		local actualDistance = if movedSnapshot ~= nil then movedSnapshot.Distance else 0
		local distanceError = math.abs(actualDistance - expectedDistance)
		metrics.WaitSeconds = elapsed
		metrics.ExpectedDistance = expectedDistance
		metrics.ActualDistance = actualDistance
		metrics.DistanceError = distanceError
		check(
			secondInitializeSucceeded and actualDistance < expectedDistance * 1.5,
			"PS-02",
			"Initialize was not idempotent or movement speed was multiplied"
		)
		check(distanceError <= DISTANCE_TOLERANCE, "PS-10", "distance did not approximately match MoveSpeed * elapsed time")

		check(
			PathService.UnregisterEnemy(movingModel) and PathService.GetFollower(movingModel) == nil,
			"PS-11",
			"explicit UnregisterEnemy did not release the Follower"
		)

		local destroyedModel = createModel(folder :: Folder, "Destroyed", true)
		local destroyedRegistration = PathService.RegisterEnemy(makeActiveEnemy(destroyedModel, formation, 1, nil))
		destroyedModel:Destroy()
		task.wait()
		check(
			destroyedRegistration.Success and PathService.GetFollower(destroyedModel) == nil,
			"PS-12",
			"external Model Destroy did not release the Follower"
		)

		local unparentedModel = createModel(folder :: Folder, "Unparented", true)
		local unparentedRegistration = PathService.RegisterEnemy(makeActiveEnemy(unparentedModel, formation, 1, nil))
		unparentedModel.Parent = nil
		task.wait(0.15)
		check(
			unparentedRegistration.Success and PathService.GetFollower(unparentedModel) == nil,
			"PS-13",
			"Parent=nil did not release the Follower"
		)
		unparentedModel:Destroy()

		local completionModel = createModel(folder :: Folder, "Completion", true)
		local completionRegistration = PathService.RegisterEnemy(makeActiveEnemy(completionModel, formation, 1, nil))
		local pathLength = (path.ControlPoints[#path.ControlPoints] - path.ControlPoints[1]).Magnitude
		task.wait(pathLength / enemyDefinition.MoveSpeed + 0.25)
		check(
			completionRegistration.Success and PathService.GetFollower(completionModel) == nil,
			"PS-14",
			"Path completion did not release the Follower"
		)

		local destroyModel = createModel(folder :: Folder, "ServiceDestroy", true)
		PathService.RegisterEnemy(makeActiveEnemy(destroyModel, formation, 1, nil))
		local destroySucceeded = pcall(function(): ()
			PathService.Destroy()
			PathService.Destroy()
		end)
		check(destroySucceeded and #PathService.GetFollowers() == 0, "PS-15", "Destroy was not idempotent")

		local reinitializeModel = createModel(folder :: Folder, "Reinitialize", true)
		local reinitializeSucceeded = pcall(PathService.Initialize)
		local reinitializeResult = PathService.RegisterEnemy(makeActiveEnemy(reinitializeModel, formation, 1, nil))
		check(
			reinitializeSucceeded and reinitializeResult.Success and #PathService.GetFollowers() == 1,
			"PS-16",
			"PathService did not recover after Destroy"
		)
	end, debug.traceback)

	if not succeeded then
		total += 1
		table.insert(failures, `PS-UNEXPECTED: {failure}`)
	end

	local cleanupSucceeded, cleanupFailure = pcall(function(): ()
		PathService.Destroy()
		local validationFolder = folder
		if validationFolder ~= nil then
			validationFolder:Destroy()
		end
	end)
	if not cleanupSucceeded then
		total += 1
		table.insert(failures, `PS-CLEANUP: {cleanupFailure}`)
	end

	return makeResult(total, failures, metrics)
end

return table.freeze(PathServiceValidator)
