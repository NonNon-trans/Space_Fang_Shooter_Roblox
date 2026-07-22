--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local BossConfig = require(ReplicatedStorage.Modules.BossConfig)
local BossRuntime = require(ServerScriptService.Systems.BossRuntime)

type Runtime = BossRuntime.Runtime

export type Snapshot = BossRuntime.Snapshot

local BOSS_PREFABS_FOLDER_NAME = "Bosses"
local STAGE_ROOT_NAME = "StageRoot"

local BossService = {}

local RuntimeState: Runtime = BossRuntime.New()

local function destroyInstance(): ()
	local bossInstance = RuntimeState.Instance
	RuntimeState.Instance = nil
	if bossInstance ~= nil then
		pcall(function(): ()
			bossInstance:Destroy()
		end)
	end
end

local function resolvePrefab(prefabName: string): Model?
	local prefabsFolder = ServerStorage:FindFirstChild(BOSS_PREFABS_FOLDER_NAME)
	if prefabsFolder == nil or not prefabsFolder:IsA("Folder") then
		return nil
	end

	local prefab = prefabsFolder:FindFirstChild(prefabName)
	return if prefab ~= nil and prefab:IsA("Model") then prefab else nil
end

function BossService.Initialize(): boolean
	if RuntimeState.Initialized and not RuntimeState.Destroyed then
		return true
	end

	destroyInstance()
	BossRuntime.Reset(RuntimeState)
	if not BossConfig.Initialize() then
		return false
	end

	RuntimeState.Initialized = true
	return true
end

function BossService.Spawn(bossId: BossConfig.BossId): boolean
	if not RuntimeState.Initialized
		or RuntimeState.Destroyed
		or RuntimeState.Spawned
		or typeof(bossId) ~= "string"
		or bossId == ""
	then
		return false
	end

	local definition = BossConfig.Get(bossId)
	if definition == nil then
		return false
	end

	local prefab = resolvePrefab(definition.PrefabName)
	local stageRoot = Workspace:FindFirstChild(STAGE_ROOT_NAME)
	if prefab == nil or stageRoot == nil then
		return false
	end

	local clone: Model? = nil
	local succeeded = pcall(function(): ()
		clone = prefab:Clone()
		if clone == nil then
			error("Boss prefab clone returned nil")
		end
		clone:SetAttribute("BossId", definition.BossId)
		clone:SetAttribute("StageId", definition.StageId)
		clone.Parent = stageRoot
	end)
	if not succeeded or clone == nil then
		if clone ~= nil then
			clone:Destroy()
		end
		return false
	end

	RuntimeState.BossId = definition.BossId
	RuntimeState.StageId = definition.StageId
	RuntimeState.Instance = clone
	RuntimeState.Spawned = true
	RuntimeState.Alive = true
	return true
end

function BossService.GetSnapshot(): Snapshot
	return BossRuntime.GetSnapshot(RuntimeState)
end

function BossService.IsAlive(): boolean
	local bossInstance = RuntimeState.Instance
	return RuntimeState.Initialized
		and not RuntimeState.Destroyed
		and RuntimeState.Alive
		and bossInstance ~= nil
		and bossInstance.Parent ~= nil
end

function BossService.GetBossInstance(): Model?
	return if BossService.IsAlive() then RuntimeState.Instance else nil
end

function BossService.Destroy(): ()
	destroyInstance()
	BossConfig.Destroy()
	BossRuntime.Reset(RuntimeState)
	RuntimeState.Destroyed = true
end

return table.freeze(BossService)
