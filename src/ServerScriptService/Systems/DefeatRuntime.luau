--!strict

export type DefeatState = "Alive" | "Defeated"

export type Runtime = {
	BossInstance: Model?,
	Defeated: boolean,
	Initialized: boolean,
	Destroyed: boolean,
	DefeatCount: number,
}

export type Snapshot = {
	BossInstance: Model?,
	State: DefeatState,
	Defeated: boolean,
	Initialized: boolean,
	Destroyed: boolean,
	DefeatCount: number,
	BossRemovalRequested: boolean,
	DefeatEffectRequested: boolean,
	ResultRequested: boolean,
}

local DefeatRuntime = {}

function DefeatRuntime.New(): Runtime
	return {
		BossInstance = nil,
		Defeated = false,
		Initialized = false,
		Destroyed = false,
		DefeatCount = 0,
	}
end

function DefeatRuntime.Reset(runtime: Runtime): ()
	runtime.BossInstance = nil
	runtime.Defeated = false
	runtime.Initialized = false
	runtime.Destroyed = false
	runtime.DefeatCount = 0
end

function DefeatRuntime.GetSnapshot(runtime: Runtime): Snapshot
	local defeated = runtime.Initialized
		and not runtime.Destroyed
		and runtime.Defeated
	return table.freeze({
		BossInstance = runtime.BossInstance,
		State = if defeated then "Defeated" else "Alive",
		Defeated = defeated,
		Initialized = runtime.Initialized,
		Destroyed = runtime.Destroyed,
		DefeatCount = runtime.DefeatCount,
		BossRemovalRequested = defeated,
		DefeatEffectRequested = defeated,
		ResultRequested = defeated,
	})
end

return table.freeze(DefeatRuntime)
