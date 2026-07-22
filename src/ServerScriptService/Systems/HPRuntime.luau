--!strict

export type HPState = "Alive" | "Dead"

export type Runtime = {
	BossInstance: Model?,
	MaxHP: number,
	CurrentHP: number,
	Alive: boolean,
	Initialized: boolean,
	Destroyed: boolean,
}

export type Snapshot = {
	BossInstance: Model?,
	MaxHP: number,
	CurrentHP: number,
	IsAlive: boolean,
	State: HPState,
	Initialized: boolean,
	Destroyed: boolean,
}

local HPRuntime = {}

function HPRuntime.New(): Runtime
	return {
		BossInstance = nil,
		MaxHP = 0,
		CurrentHP = 0,
		Alive = false,
		Initialized = false,
		Destroyed = false,
	}
end

function HPRuntime.Reset(runtime: Runtime): ()
	runtime.BossInstance = nil
	runtime.MaxHP = 0
	runtime.CurrentHP = 0
	runtime.Alive = false
	runtime.Initialized = false
	runtime.Destroyed = false
end

function HPRuntime.GetSnapshot(runtime: Runtime): Snapshot
	local isAlive = runtime.Initialized
		and not runtime.Destroyed
		and runtime.CurrentHP > 0
	return table.freeze({
		BossInstance = runtime.BossInstance,
		MaxHP = runtime.MaxHP,
		CurrentHP = runtime.CurrentHP,
		IsAlive = isAlive,
		State = if isAlive then "Alive" else "Dead",
		Initialized = runtime.Initialized,
		Destroyed = runtime.Destroyed,
	})
end

return table.freeze(HPRuntime)
