--!strict

export type GameState = "Idle" | "Preparing" | "Playing" | "Completed" | "GameOver"

export type Runtime = {
	CurrentState: GameState,
	CurrentWaveId: string?,
	StartTimestamp: number?,
	ElapsedTime: number,
	IsGameClear: boolean,
	IsGameOver: boolean,
}

export type Snapshot = {
	CurrentState: GameState,
	CurrentWaveId: string?,
	StartTimestamp: number?,
	ElapsedTime: number,
	IsGameClear: boolean,
	IsGameOver: boolean,
}

local GameRuntime = {}

function GameRuntime.New(): Runtime
	return {
		CurrentState = "Idle",
		CurrentWaveId = nil,
		StartTimestamp = nil,
		ElapsedTime = 0,
		IsGameClear = false,
		IsGameOver = false,
	}
end

function GameRuntime.Reset(runtime: Runtime): ()
	runtime.CurrentState = "Idle"
	runtime.CurrentWaveId = nil
	runtime.StartTimestamp = nil
	runtime.ElapsedTime = 0
	runtime.IsGameClear = false
	runtime.IsGameOver = false
end

function GameRuntime.GetSnapshot(runtime: Runtime): Snapshot
	return table.freeze({
		CurrentState = runtime.CurrentState,
		CurrentWaveId = runtime.CurrentWaveId,
		StartTimestamp = runtime.StartTimestamp,
		ElapsedTime = runtime.ElapsedTime,
		IsGameClear = runtime.IsGameClear,
		IsGameOver = runtime.IsGameOver,
	})
end

return table.freeze(GameRuntime)
