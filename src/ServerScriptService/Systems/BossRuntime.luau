--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BossConfig = require(ReplicatedStorage.Modules.BossConfig)

export type Runtime = {
	BossId: BossConfig.BossId?,
	StageId: BossConfig.StageId?,
	Instance: Model?,
	Alive: boolean,
	Spawned: boolean,
	Initialized: boolean,
	Destroyed: boolean,
}

export type Snapshot = {
	BossId: BossConfig.BossId?,
	StageId: BossConfig.StageId?,
	Alive: boolean,
	Spawned: boolean,
}

local BossRuntime = {}

function BossRuntime.New(): Runtime
	return {
		BossId = nil,
		StageId = nil,
		Instance = nil,
		Alive = false,
		Spawned = false,
		Initialized = false,
		Destroyed = false,
	}
end

function BossRuntime.Reset(runtime: Runtime): ()
	runtime.BossId = nil
	runtime.StageId = nil
	runtime.Instance = nil
	runtime.Alive = false
	runtime.Spawned = false
	runtime.Initialized = false
	runtime.Destroyed = false
end

function BossRuntime.GetSnapshot(runtime: Runtime): Snapshot
	return table.freeze({
		BossId = runtime.BossId,
		StageId = runtime.StageId,
		Alive = runtime.Alive,
		Spawned = runtime.Spawned,
	})
end

return table.freeze(BossRuntime)
