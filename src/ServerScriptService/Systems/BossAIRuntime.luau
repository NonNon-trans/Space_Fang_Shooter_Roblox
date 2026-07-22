--!strict

export type AIState = "Idle" | "Active" | "Stopped"

export type Runtime = {
	BossInstance: Model?,
	State: AIState,
	Initialized: boolean,
	Running: boolean,
	HeartbeatConnection: RBXScriptConnection?,
	Destroyed: boolean,
	UpdateCount: number,
}

local BossAIRuntime = {}

function BossAIRuntime.New(): Runtime
	return {
		BossInstance = nil,
		State = "Idle",
		Initialized = false,
		Running = false,
		HeartbeatConnection = nil,
		Destroyed = false,
		UpdateCount = 0,
	}
end

function BossAIRuntime.Reset(runtime: Runtime): ()
	runtime.BossInstance = nil
	runtime.State = "Idle"
	runtime.Initialized = false
	runtime.Running = false
	runtime.HeartbeatConnection = nil
	runtime.Destroyed = false
	runtime.UpdateCount = 0
end

return table.freeze(BossAIRuntime)
