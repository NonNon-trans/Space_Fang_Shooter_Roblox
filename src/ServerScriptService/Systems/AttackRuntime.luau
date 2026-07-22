--!strict

export type AttackState = "Idle" | "Attacking" | "Cooldown"

export type Runtime = {
	BossInstance: Model?,
	AttackState: AttackState,
	CooldownRemaining: number,
	Initialized: boolean,
	Destroyed: boolean,
	AttackCount: number,
}

local AttackRuntime = {}

function AttackRuntime.New(): Runtime
	return {
		BossInstance = nil,
		AttackState = "Idle",
		CooldownRemaining = 0,
		Initialized = false,
		Destroyed = false,
		AttackCount = 0,
	}
end

function AttackRuntime.Reset(runtime: Runtime): ()
	runtime.BossInstance = nil
	runtime.AttackState = "Idle"
	runtime.CooldownRemaining = 0
	runtime.Initialized = false
	runtime.Destroyed = false
	runtime.AttackCount = 0
end

return table.freeze(AttackRuntime)
