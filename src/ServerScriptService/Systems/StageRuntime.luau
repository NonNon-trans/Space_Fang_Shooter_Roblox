--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local StageConfig = require(ReplicatedStorage.Modules.StageConfig)

type StageId = StageConfig.StageId
type WaveId = StageConfig.WaveId

export type StageState = "Idle" | "WaveRunning" | "WaitingForClear" | "BossTransition" | "StageCompleted"

export type Runtime = {
	StageId: StageId?,
	CurrentState: StageState,
	CurrentWaveIndex: number,
	CurrentWaveId: WaveId?,
	BossStarted: boolean,
	StageCompleted: boolean,
	Running: boolean,
}

export type Snapshot = {
	StageId: StageId?,
	CurrentState: StageState,
	CurrentWaveIndex: number,
	CurrentWaveId: WaveId?,
	TotalWaveCount: number,
	BossStarted: boolean,
	StageCompleted: boolean,
}

local StageRuntime = {}

function StageRuntime.New(): Runtime
	return {
		StageId = nil,
		CurrentState = "Idle",
		CurrentWaveIndex = 0,
		CurrentWaveId = nil,
		BossStarted = false,
		StageCompleted = false,
		Running = false,
	}
end

function StageRuntime.Reset(runtime: Runtime): ()
	runtime.StageId = nil
	runtime.CurrentState = "Idle"
	runtime.CurrentWaveIndex = 0
	runtime.CurrentWaveId = nil
	runtime.BossStarted = false
	runtime.StageCompleted = false
	runtime.Running = false
end

function StageRuntime.GetSnapshot(runtime: Runtime, totalWaveCount: number): Snapshot
	return table.freeze({
		StageId = runtime.StageId,
		CurrentState = runtime.CurrentState,
		CurrentWaveIndex = runtime.CurrentWaveIndex,
		CurrentWaveId = runtime.CurrentWaveId,
		TotalWaveCount = totalWaveCount,
		BossStarted = runtime.BossStarted,
		StageCompleted = runtime.StageCompleted,
	})
end

return table.freeze(StageRuntime)
