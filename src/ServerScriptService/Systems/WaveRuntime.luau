--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local WaveConfig = require(ReplicatedStorage.Modules.WaveConfig)

type WaveId = WaveConfig.WaveId

export type WaveState = "Idle" | "Preparing" | "Spawning" | "WaitingForClear" | "Completed"

export type Runtime = {
	CurrentWaveId: WaveId?,
	CurrentState: WaveState,
	RemainingSpawnRequests: number,
	RemainingEnemies: number,
	StartTimestamp: number?,
}

export type Snapshot = {
	CurrentWaveId: WaveId?,
	CurrentState: WaveState,
	RemainingSpawnRequests: number,
	RemainingEnemies: number,
	StartTimestamp: number?,
}

local WaveRuntime = {}

function WaveRuntime.New(): Runtime
	return {
		CurrentWaveId = nil,
		CurrentState = "Idle",
		RemainingSpawnRequests = 0,
		RemainingEnemies = 0,
		StartTimestamp = nil,
	}
end

function WaveRuntime.Reset(runtime: Runtime): ()
	runtime.CurrentWaveId = nil
	runtime.CurrentState = "Idle"
	runtime.RemainingSpawnRequests = 0
	runtime.RemainingEnemies = 0
	runtime.StartTimestamp = nil
end

function WaveRuntime.GetSnapshot(runtime: Runtime): Snapshot
	return table.freeze({
		CurrentWaveId = runtime.CurrentWaveId,
		CurrentState = runtime.CurrentState,
		RemainingSpawnRequests = runtime.RemainingSpawnRequests,
		RemainingEnemies = runtime.RemainingEnemies,
		StartTimestamp = runtime.StartTimestamp,
	})
end

return table.freeze(WaveRuntime)
