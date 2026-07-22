--!strict

local RunService = game:GetService("RunService")

-- Keep the active spawn/destroy checks out of published server execution.
if not RunService:IsStudio() then
	return
end

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Logger = require(ReplicatedStorage.Modules.Logger)
local EnemyServiceValidator = require(script.Parent.EnemyServiceValidator)

local Log = Logger.new("EnemyServiceValidation")

local function validate(): ()
	local result = EnemyServiceValidator.Validate()
	if not result.Passed then
		for _, validationError in result.Errors do
			Log:Error(validationError)
		end
		error(`EnemyService validation failed with {#result.Errors} error(s)`)
	end

	Log:Info(
		"EnemyService integration checks passed.",
		"FormationId:",
		"TARGET_DRONE_LINE",
		"Checks:",
		result.CheckCount
	)
end

-- Let the synchronous server Bootstrap establish the shared TargetDrone first.
-- The validator then proves that EnemyService leaves that external Model untouched.
task.defer(function(): ()
	RunService.Heartbeat:Wait()
	validate()
end)
