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

local FORMATION_INSTANCE_COUNT = 2
local MOVEMENT_WAIT_SECONDS = 0.75
local DISTANCE_TOLERANCE = 2.5
local POSITION_TOLERANCE = 0.01
local SPACING_TOLERANCE = 0.01
local LOOK_DOT_TOLERANCE = 0.999

local PathIntegrationValidator = {}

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

local function createModel(folder: Folder, name: string): Model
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
	model.PrimaryPart = root
	model.Parent = folder
	return model
end

local function makeActiveEnemy(
	model: Model,
	formation: FormationConfig.FormationDefinition,
	formationIndex: number
): ActiveEnemy
	return {
		Model = model,
		EnemyId = formation.EnemyId,
		FormationId = formation.Id,
		FormationIndex = formationIndex,
		PathId = formation.PathId,
	}
end

local function expectedPathCFrame(
	formation: FormationConfig.FormationDefinition,
	path: PathConfig.PathDefinition,
	distance: number
): CFrame
	local startPoint = path.ControlPoints[1]
	local endPoint = path.ControlPoints[#path.ControlPoints]
	local direction = (endPoint - startPoint).Unit
	local localPosition = startPoint + direction * distance
	return formation.SpawnCFrame * CFrame.lookAt(localPosition, localPosition + direction)
end

function PathIntegrationValidator.Validate(): ValidationResult
	if not RunService:IsStudio() then
		return makeResult(0, {}, {})
	end

	local total = 0
	local failures: { string } = {}
	local metrics: { [string]: number } = {}
	local validationFolder: Folder? = nil
	local externalFolder: Folder? = nil
	local externalSentinel: Model? = nil

	local function check(condition: boolean, id: string, message: string): ()
		total += 1
		if not condition then
			table.insert(failures, `{id}: {message}`)
		end
	end

	PathService.Destroy()

	local succeeded, failure = xpcall(function(): ()
		local folder = Instance.new("Folder")
		folder.Name = `__PathIntegrationValidation_{HttpService:GenerateGUID(false)}`
		folder.Parent = Workspace
		validationFolder = folder

		local sentinelFolder = Instance.new("Folder")
		sentinelFolder.Name = `__PathIntegrationExternal_{HttpService:GenerateGUID(false)}`
		sentinelFolder.Parent = Workspace
		externalFolder = sentinelFolder

		local sentinel = Instance.new("Model")
		sentinel.Name = `__PathExternalSentinel_{HttpService:GenerateGUID(false)}`
		sentinel.Parent = sentinelFolder
		externalSentinel = sentinel

		local formationIds = FormationConfig.GetAllIds()
		local formation = FormationConfig.Get(formationIds[1])
		assert(formation ~= nil, "FormationConfig has no usable definition")
		local enemyDefinition = EnemyConfig.Get(formation.EnemyId)
		assert(enemyDefinition ~= nil, "EnemyConfig has no matching definition")
		local path = PathConfig.Get(formation.PathId)
		assert(path ~= nil, "PathConfig has no matching definition")

		local groups: { { Model } } = {}
		PathService.Initialize()
		PathService.Initialize()

		for formationInstance = 1, FORMATION_INSTANCE_COUNT do
			local group: { Model } = {}
			for formationIndex = 1, formation.UnitCount do
				local model = createModel(folder, `Formation{formationInstance}_Enemy{formationIndex}`)
				table.insert(group, model)
				local registerResult = PathService.RegisterEnemy(makeActiveEnemy(model, formation, formationIndex))
				if not registerResult.Success then
					table.insert(failures, `INT-SETUP: failed to register {model.Name}: {registerResult.Reason or "UNKNOWN"}`)
				end
			end
			table.insert(groups, group)
		end

		local expectedEnemyCount = FORMATION_INSTANCE_COUNT * formation.UnitCount
		metrics.FormationCount = FORMATION_INSTANCE_COUNT
		metrics.EnemyCount = expectedEnemyCount
		check(
			expectedEnemyCount >= 6 and #PathService.GetFollowers() == expectedEnemyCount,
			"INT-01",
			"two Formation instances with at least six Followers were not registered"
		)

		local offsetsValid = true
		for _, group in groups do
			for formationIndex, model in group do
				local snapshot = PathService.GetFollower(model)
				if snapshot == nil then
					offsetsValid = false
				else
					offsetsValid = offsetsValid
						and snapshot.FormationIndex == formationIndex
						and snapshot.LocalOffset == formation.UnitSpacing * (formationIndex - 1)
				end
			end
		end
		check(offsetsValid, "INT-02", "FormationIndex or LocalOffset was not preserved")

		local startedAt = os.clock()
		task.wait(MOVEMENT_WAIT_SECONDS)
		local elapsed = os.clock() - startedAt
		local expectedDistance = enemyDefinition.MoveSpeed * elapsed
		local distanceSum = 0
		local maxDistanceError = 0
		local maxPositionError = 0
		local maxSpacingError = 0
		local allMoved = true
		local allLookVectorsValid = true
		local allPositionsValid = true

		for _, group in groups do
			for _, model in group do
				local snapshot = PathService.GetFollower(model)
				if snapshot == nil then
					allMoved = false
					allPositionsValid = false
				else
					distanceSum += snapshot.Distance
					allMoved = allMoved and snapshot.Distance > 0
					maxDistanceError = math.max(maxDistanceError, math.abs(snapshot.Distance - expectedDistance))

					local pathCFrame = expectedPathCFrame(formation, path, snapshot.Distance)
					local expectedFinalCFrame = pathCFrame * CFrame.new(snapshot.LocalOffset)
					local actualCFrame = model:GetPivot()
					local positionError = (actualCFrame.Position - expectedFinalCFrame.Position).Magnitude
					maxPositionError = math.max(maxPositionError, positionError)
					allPositionsValid = allPositionsValid and positionError <= POSITION_TOLERANCE
					allLookVectorsValid = allLookVectorsValid
						and actualCFrame.LookVector:Dot(pathCFrame.LookVector) >= LOOK_DOT_TOLERANCE
				end
			end

			for index = 2, #group do
				local actualSpacing = (group[index]:GetPivot().Position - group[index - 1]:GetPivot().Position).Magnitude
				local spacingError = math.abs(actualSpacing - formation.UnitSpacing.Magnitude)
				maxSpacingError = math.max(maxSpacingError, spacingError)
			end
		end

		metrics.WaitSeconds = elapsed
		metrics.ExpectedDistance = expectedDistance
		metrics.AverageDistance = if expectedEnemyCount > 0 then distanceSum / expectedEnemyCount else 0
		metrics.MaxDistanceError = maxDistanceError
		metrics.MaxPositionError = maxPositionError
		metrics.MaxSpacingError = maxSpacingError
		check(allMoved, "INT-03", "one or more Followers did not move forward")
		check(maxDistanceError <= DISTANCE_TOLERANCE, "INT-04", "Path distance did not match MoveSpeed * elapsed time")
		check(maxSpacingError <= SPACING_TOLERANCE, "INT-05", "Formation spacing changed during movement")
		check(allPositionsValid, "INT-06", "FinalCFrame did not match PathCFrame * LocalOffset")
		check(allLookVectorsValid, "INT-07", "LookVector did not match the Path direction")

		local destroyedModel = groups[1][1]
		destroyedModel:Destroy()
		task.wait()
		local secondFormationIntact = true
		for _, model in groups[2] do
			secondFormationIntact = secondFormationIntact and PathService.GetFollower(model) ~= nil
		end
		check(
			PathService.GetFollower(destroyedModel) == nil
				and #PathService.GetFollowers() == expectedEnemyCount - 1
				and secondFormationIntact,
			"INT-08",
			"Destroying one Formation member affected unrelated Followers"
		)

		local pathLength = (path.ControlPoints[#path.ControlPoints] - path.ControlPoints[1]).Magnitude
		local remainingSeconds = math.max(0, (pathLength - metrics.AverageDistance) / enemyDefinition.MoveSpeed)
		task.wait(remainingSeconds + 0.35)
		local survivingModelsRemain = true
		for _, group in groups do
			for _, model in group do
				if model ~= destroyedModel then
					survivingModelsRemain = survivingModelsRemain and model.Parent == folder
				end
			end
		end
		check(
			#PathService.GetFollowers() == 0 and survivingModelsRemain,
			"INT-09",
			"completed Followers were not released or PathService destroyed their Models"
		)

		local destroySucceeded = pcall(function(): ()
			PathService.Destroy()
			PathService.Destroy()
		end)
		check(destroySucceeded and #PathService.GetFollowers() == 0, "INT-10", "Service Destroy left integration state behind")

		PathService.Initialize()
		local reuseModel = createModel(folder, "Reuse")
		local reuseResult = PathService.RegisterEnemy(makeActiveEnemy(reuseModel, formation, 1))
		check(reuseResult.Success, "INT-11", "PathService could not be reused after Destroy")
		PathService.Destroy()
		check(sentinel.Parent == sentinelFolder, "INT-12", "PathService modified an unregistered external Model")
	end, debug.traceback)

	if not succeeded then
		total += 1
		table.insert(failures, `INT-UNEXPECTED: {failure}`)
	end

	local cleanupSucceeded, cleanupFailure = pcall(function(): ()
		PathService.Destroy()
		local folder = validationFolder
		if folder ~= nil then
			folder:Destroy()
		end
		local sentinelFolder = externalFolder
		if sentinelFolder ~= nil then
			sentinelFolder:Destroy()
		else
			local sentinel = externalSentinel
			if sentinel ~= nil then
				sentinel:Destroy()
			end
		end
	end)
	if not cleanupSucceeded then
		total += 1
		table.insert(failures, `INT-CLEANUP: {cleanupFailure}`)
	end

	return makeResult(total, failures, metrics)
end

return table.freeze(PathIntegrationValidator)
