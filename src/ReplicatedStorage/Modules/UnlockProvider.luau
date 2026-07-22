--!strict

local Logger = require(script.Parent.Logger)
local StageDatabase = require(script.Parent.StageDatabase)
local SaveDataService = require(script.Parent.Save.SaveDataService)

type StageId = StageDatabase.StageId
export type UnlockResolver = (stageId: StageId) -> any

local Log = Logger.new("UnlockProvider")
local UnlockProvider = {}

local Resolver: UnlockResolver? = nil
local Initialized = false
local Destroyed = false

local function fallback(stageId: StageId): boolean
	return stageId == "STAGE_01"
end

local function resolveFromSaveData(stageId: StageId): boolean
	if not SaveDataService.IsInitialized() then
		return fallback(stageId)
	end
	return SaveDataService.IsStageUnlocked(stageId)
end

function UnlockProvider.Initialize(resolver: UnlockResolver?): boolean
	if Initialized and not Destroyed then
		Log:Warn("Warning: UnlockProvider is already initialized.")
		return true
	end
	if resolver ~= nil and typeof(resolver) ~= "function" then
		Log:Warn("Warning: Invalid UnlockProvider resolver was rejected.")
		return false
	end
	Resolver = resolver
	Initialized = true
	Destroyed = false
	return true
end

function UnlockProvider.SetResolver(resolver: UnlockResolver?): boolean
	if not Initialized or Destroyed then
		Log:Warn("Warning: UnlockProvider is unavailable.")
		return false
	end
	if resolver ~= nil and typeof(resolver) ~= "function" then
		Log:Warn("Warning: Invalid UnlockProvider resolver was rejected.")
		return false
	end
	Resolver = resolver
	return true
end

function UnlockProvider.IsStageUnlocked(stageId: any): boolean
	if not Initialized or Destroyed then
		Log:Warn("Warning: UnlockProvider is unavailable.")
		return false
	end
	if not StageDatabase.IsValidStage(stageId) then
		Log:Warn("Warning: Unknown StageId was rejected.", stageId)
		return false
	end
	local validStageId = stageId :: StageId
	local resolver = Resolver
	if resolver == nil then
		return resolveFromSaveData(validStageId)
	end
	local succeeded, value = pcall(resolver, validStageId)
	if not succeeded or typeof(value) ~= "boolean" then
		Log:Warn("Warning: UnlockProvider returned an invalid value.", validStageId)
		return false
	end
	return value
end

function UnlockProvider.IsInitialized(): boolean
	return Initialized and not Destroyed
end

function UnlockProvider.Reset(): ()
	if not Initialized or Destroyed then
		return
	end
	Resolver = nil
end

function UnlockProvider.Destroy(): ()
	if Destroyed then
		Log:Warn("Warning: UnlockProvider is already destroyed.")
		return
	end
	Resolver = nil
	Initialized = false
	Destroyed = true
end

return UnlockProvider
