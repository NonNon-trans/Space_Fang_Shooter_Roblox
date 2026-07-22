--!strict

export type ResultPresentationState = "Idle" | "Requested" | "Processing" | "Completed"
export type SnapshotState = ResultPresentationState | "Destroyed"

export type Runtime = {
	BossInstance: Model?,
	State: ResultPresentationState,
	PresentationRequested: boolean,
	TransitionRequested: boolean,
	RewardRequested: boolean,
	Completed: boolean,
	Initialized: boolean,
	Destroyed: boolean,
}

export type Snapshot = {
	BossInstance: Model?,
	State: SnapshotState,
	PresentationRequested: boolean,
	TransitionRequested: boolean,
	RewardRequested: boolean,
	Completed: boolean,
	Initialized: boolean,
	Destroyed: boolean,
}

local ResultPresentationRuntime = {}

function ResultPresentationRuntime.New(): Runtime
	return {
		BossInstance = nil,
		State = "Idle",
		PresentationRequested = false,
		TransitionRequested = false,
		RewardRequested = false,
		Completed = false,
		Initialized = false,
		Destroyed = false,
	}
end

function ResultPresentationRuntime.Reset(runtime: Runtime): ()
	runtime.BossInstance = nil
	runtime.State = "Idle"
	runtime.PresentationRequested = false
	runtime.TransitionRequested = false
	runtime.RewardRequested = false
	runtime.Completed = false
	runtime.Initialized = false
	runtime.Destroyed = false
end

function ResultPresentationRuntime.GetSnapshot(runtime: Runtime): Snapshot
	local active = runtime.Initialized and not runtime.Destroyed
	return table.freeze({
		BossInstance = runtime.BossInstance,
		State = if runtime.Destroyed then "Destroyed" else runtime.State,
		PresentationRequested = active and runtime.PresentationRequested,
		TransitionRequested = active and runtime.TransitionRequested,
		RewardRequested = active and runtime.RewardRequested,
		Completed = active and runtime.Completed,
		Initialized = runtime.Initialized,
		Destroyed = runtime.Destroyed,
	})
end

return table.freeze(ResultPresentationRuntime)
