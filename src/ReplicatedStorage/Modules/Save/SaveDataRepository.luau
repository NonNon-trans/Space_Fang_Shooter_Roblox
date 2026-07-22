--!strict

local Logger = require(script.Parent.Parent.Logger)

export type StorageProvider = {
	Save: (key: string, value: string) -> boolean,
	Load: (key: string) -> string?,
	Delete: (key: string) -> boolean,
	Exists: (key: string) -> boolean,
}

local Log = Logger.new("SaveDataRepository")
local SaveDataRepository = {}

local MemoryStorage: { [string]: string } = {}
local Provider: StorageProvider? = nil
local Initialized = false
local Destroyed = false

local MockProvider: StorageProvider = table.freeze({
	Save = function(key: string, value: string): boolean
		MemoryStorage[key] = value
		return true
	end,
	Load = function(key: string): string?
		return MemoryStorage[key]
	end,
	Delete = function(key: string): boolean
		MemoryStorage[key] = nil
		return true
	end,
	Exists = function(key: string): boolean
		return MemoryStorage[key] ~= nil
	end,
})

local function isProvider(value: any): boolean
	return typeof(value) == "table"
		and typeof(value.Save) == "function"
		and typeof(value.Load) == "function"
		and typeof(value.Delete) == "function"
		and typeof(value.Exists) == "function"
end

local function available(operation: string): StorageProvider?
	if not Initialized or Destroyed or Provider == nil then
		Log:Warn(`Warning: Repository {operation} was ignored because it is unavailable.`)
		return nil
	end
	return Provider
end

function SaveDataRepository.Initialize(provider: StorageProvider?): boolean
	if Initialized and not Destroyed then
		Log:Warn("Warning: SaveDataRepository is already initialized.")
		return true
	end
	if provider ~= nil and not isProvider(provider) then
		Log:Warn("Warning: Invalid Storage Provider was rejected.")
		return false
	end
	Provider = provider or MockProvider
	Initialized = true
	Destroyed = false
	return true
end

function SaveDataRepository.Save(key: any, value: any): boolean
	local provider = available("Save")
	if provider == nil or typeof(key) ~= "string" or key == "" or typeof(value) ~= "string" then
		Log:Warn("Warning: Repository Save rejected invalid input.")
		return false
	end
	local succeeded, result = pcall(provider.Save, key, value)
	if not succeeded or result ~= true then
		Log:Warn("Warning: Repository Save failed.", result)
		return false
	end
	return true
end

function SaveDataRepository.Load(key: any): (boolean, string?)
	local provider = available("Load")
	if provider == nil or typeof(key) ~= "string" or key == "" then
		Log:Warn("Warning: Repository Load rejected invalid input.")
		return false, nil
	end
	local succeeded, result = pcall(provider.Load, key)
	if not succeeded or (result ~= nil and typeof(result) ~= "string") then
		Log:Warn("Warning: Repository Load failed.", result)
		return false, nil
	end
	return true, result
end

function SaveDataRepository.Delete(key: any): boolean
	local provider = available("Delete")
	if provider == nil or typeof(key) ~= "string" or key == "" then
		Log:Warn("Warning: Repository Delete rejected invalid input.")
		return false
	end
	local succeeded, result = pcall(provider.Delete, key)
	return succeeded and result == true
end

function SaveDataRepository.Exists(key: any): boolean
	local provider = available("Exists")
	if provider == nil or typeof(key) ~= "string" or key == "" then
		return false
	end
	local succeeded, result = pcall(provider.Exists, key)
	return succeeded and result == true
end

function SaveDataRepository.Destroy(): ()
	if Destroyed then
		Log:Warn("Warning: SaveDataRepository is already destroyed.")
		return
	end
	Provider = nil
	Initialized = false
	Destroyed = true
end

return SaveDataRepository
