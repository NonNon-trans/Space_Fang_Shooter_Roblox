--!strict

export type ResultState = "Idle" | "Requested" | "Started"

export type Runtime = {
	BossInstance: Model?,
	ResultRequested: boolean,
	ResultStarted: boolean,
	Initialized: boolean,
	Destroyed: boolean,
}

export type Snapshot = {
	BossInstance: Model?,
	State: ResultState,
	ResultRequested: boolean,
	ResultStarted: boolean,
	Initialized: boolean,
	Destroyed: boolean,
	ResultUIRequested: boolean,
	ScreenTransitionRequested: boolean,
	RewardProcessingRequested: boolean,
}

local ResultRuntime = {}

function ResultRuntime.New(): Runtime
	return {
		BossInstance = nil,
		ResultRequested = false,
		ResultStarted = false,
		Initialized = false,
		Destroyed = false,
	}
end

function ResultRuntime.Reset(runtime: Runtime): ()
	runtime.BossInstance = nil
	runtime.ResultRequested = false
	runtime.ResultStarted = false
	runtime.Initialized = false
	runtime.Destroyed = false
end

function ResultRuntime.GetSnapshot(runtime: Runtime): Snapshot
	local requested = runtime.Initialized
		and not runtime.Destroyed
		and runtime.ResultRequested
	local started = requested and runtime.ResultStarted
	local state: ResultState = if started
		then "Started"
		elseif requested then "Requested"
		else "Idle"

	return table.freeze({
		BossInstance = runtime.BossInstance,
		State = state,
		ResultRequested = requested,
		ResultStarted = started,
		Initialized = runtime.Initialized,
		Destroyed = runtime.Destroyed,
		ResultUIRequested = started,
		ScreenTransitionRequested = started,
		RewardProcessingRequested = started,
	})
end

return table.freeze(ResultRuntime)
