--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local PathConfig = require(ReplicatedStorage.Modules.PathConfig)

export type ValidationResult = {
	Passed: number,
	Failed: number,
	Total: number,
	Failures: { string },
}

local PathConfigValidator = {}

local function makeResult(total: number, failures: { string }): ValidationResult
	table.freeze(failures)
	return table.freeze({
		Passed = total - #failures,
		Failed = #failures,
		Total = total,
		Failures = failures,
	})
end

function PathConfigValidator.Validate(): ValidationResult
	if not RunService:IsStudio() then
		return makeResult(0, {})
	end

	local total = 0
	local failures: { string } = {}
	local function check(condition: boolean, id: string, message: string): ()
		total += 1
		if not condition then
			table.insert(failures, `{id}: {message}`)
		end
	end

	local path = PathConfig.Get("STRAIGHT")
	check(path ~= nil, "PC-01", "STRAIGHT PathDefinition is unavailable")
	check(PathConfig.Get("__MISSING_PATH__") == nil, "PC-02", "unknown PathId did not return nil")

	if path == nil then
		for id = 3, 9 do
			check(false, `PC-{string.format("%02d", id)}`, "STRAIGHT PathDefinition is unavailable")
		end
	else
		check(table.isfrozen(path), "PC-03", "PathDefinition is not frozen")
		check(table.isfrozen(path.ControlPoints), "PC-04", "ControlPoints is not frozen")
		check(#path.ControlPoints >= 2, "PC-05", "STRAIGHT requires at least two ControlPoints")

		local allVector3 = true
		for _, controlPoint in path.ControlPoints do
			if typeof(controlPoint) ~= "Vector3" then
				allVector3 = false
				break
			end
		end
		check(allVector3, "PC-06", "ControlPoints contains a non-Vector3 value")
		check(path.Interpolation == "STRAIGHT", "PC-07", "Interpolation is not STRAIGHT")
		check(path.CompletionMode == "COMPLETE", "PC-08", "CompletionMode is not COMPLETE")

		local distinctEndpoints = false
		if #path.ControlPoints >= 2 then
			distinctEndpoints = (path.ControlPoints[#path.ControlPoints] - path.ControlPoints[1]).Magnitude > 0
		end
		check(distinctEndpoints, "PC-09", "start and end ControlPoints are identical")
	end

	local pathIds = PathConfig.GetAllIds()
	local idsAreSafe = table.isfrozen(pathIds) and #pathIds > 0
	for _, pathId in pathIds do
		if PathConfig.Get(pathId) == nil then
			idsAreSafe = false
		end
	end
	local mutationSucceeded = pcall(function(): ()
		table.insert(pathIds, "__MUTATION__")
	end)
	check(idsAreSafe and not mutationSucceeded, "PC-10", "PathId enumeration is not read-only or contains an invalid Id")

	return makeResult(total, failures)
end

return table.freeze(PathConfigValidator)
