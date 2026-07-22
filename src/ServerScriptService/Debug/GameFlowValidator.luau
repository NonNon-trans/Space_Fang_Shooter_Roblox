--!strict

local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local Systems = ServerScriptService.Systems

local GameFlow = require(Systems.GameFlow)
local GameRuntime = require(Systems.GameRuntime)
local ValidationResult = require(script.Parent.ValidationResult)

export type ValidationResult = ValidationResult.ValidationResult

local GameFlowValidator = {}

function GameFlowValidator.Validate(): ValidationResult
	if not RunService:IsStudio() then
		return ValidationResult.Make(0, {}, {})
	end

	local total = 0
	local failures: { string } = {}
	local metrics: { [string]: number } = {}
	local function check(condition: boolean, id: string, message: string): ()
		total += 1
		if not condition then
			table.insert(failures, `{id}: {message}`)
		end
	end

	GameFlow.Destroy()
	local succeeded, failure = xpcall(function(): ()
		local preInitializeSafe = pcall(function(): ()
			GameFlow.Update(0.1)
			GameFlow.GetSnapshot()
			GameFlow.IsGameComplete()
		end)
		check(preInitializeSafe and not GameFlow.StartGame(), "GF-01", "pre-Initialize API was unsafe")
		check(GameFlow.Initialize() and GameFlow.Initialize(), "GF-02", "Initialize was not idempotent")

		local idle = GameFlow.GetSnapshot()
		check(
			idle.CurrentState == "Idle"
				and idle.CurrentWaveId == nil
				and idle.ElapsedTime == 0
				and not idle.IsGameClear
				and not idle.IsGameOver,
			"GF-03",
			"Initialize did not produce clean Idle state"
		)
		check(not GameFlow.StartGame("__MISSING_GAME__"), "GF-04", "unknown GameId was accepted")
		check(GameFlow.StartGame(), "GF-05", "default Game did not start")

		local preparing = GameFlow.GetSnapshot()
		check(
			preparing.CurrentState == "Preparing" and preparing.CurrentWaveId == "WAVE_01",
			"GF-06",
			"StartGame did not enter Preparing"
		)
		check(not GameFlow.StartGame(), "GF-07", "duplicate StartGame was accepted")

		local mutationSucceeded = pcall(function(): ()
			preparing.CurrentState = "Idle"
		end)
		check(
			table.isfrozen(preparing) and not mutationSucceeded and preparing ~= GameFlow.GetSnapshot(),
			"GF-08",
			"Snapshot was mutable or leaked a shared reference"
		)

		GameFlow.Update(0 / 0)
		local playing = GameFlow.GetSnapshot()
		check(playing.CurrentState == "Playing", "GF-09", "Preparing did not enter Playing")
		check(playing.ElapsedTime == 0, "GF-10", "NaN deltaTime was adopted")
		check(not GameFlow.IsGameComplete(), "GF-11", "Playing was reported complete")

		local gameOverRuntime = GameRuntime.New()
		gameOverRuntime.CurrentState = "GameOver"
		gameOverRuntime.IsGameOver = true
		local gameOverSnapshot = GameRuntime.GetSnapshot(gameOverRuntime)
		check(
			gameOverSnapshot.CurrentState == "GameOver"
				and gameOverSnapshot.IsGameOver
				and table.isfrozen(gameOverSnapshot),
			"GF-12",
			"GameOver terminal Runtime was not observable"
		)
		GameRuntime.Reset(gameOverRuntime)
		check(
			gameOverRuntime.CurrentState == "Idle" and not gameOverRuntime.IsGameOver,
			"GF-13",
			"GameOver Runtime did not reset to Idle"
		)

		GameFlow.Destroy()
		local destroyed = GameFlow.GetSnapshot()
		local postDestroySafe = pcall(function(): ()
			GameFlow.Update(0.1)
			GameFlow.IsGameComplete()
		end)
		check(
			postDestroySafe
				and destroyed.CurrentState == "Idle"
				and destroyed.CurrentWaveId == nil
				and not GameFlow.StartGame(),
			"GF-14",
			"Destroy left unsafe API or Runtime state"
		)
		check(GameFlow.Initialize(), "GF-15", "GameFlow could not be reinitialized")

		GameFlow.Destroy()
		local missingWaveConfig: any = {
			GameId = "MISSING_WAVE_GAME",
			DisplayName = "Missing Wave Game",
			FirstWaveId = "__MISSING_WAVE__",
			ClearCondition = "ALL_WAVES_COMPLETED",
			FailureCondition = "NONE",
		}
		check(
			GameFlow.Initialize(missingWaveConfig) and not GameFlow.StartGame(),
			"GF-16",
			"missing FirstWaveId was accepted"
		)
		metrics.ObservedGameStates = 5
		metrics.GameOverRuntimeTransition = 1
	end, debug.traceback)

	if not succeeded then
		total += 1
		table.insert(failures, `GF-UNEXPECTED: {failure}`)
	end

	local cleanupSucceeded, cleanupFailure = pcall(function(): ()
		GameFlow.Destroy()
	end)
	if not cleanupSucceeded then
		total += 1
		table.insert(failures, `GF-CLEANUP: {cleanupFailure}`)
	end

	return ValidationResult.Make(total, failures, metrics)
end

return table.freeze(GameFlowValidator)
