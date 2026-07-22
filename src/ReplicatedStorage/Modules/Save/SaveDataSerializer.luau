--!strict

local HttpService = game:GetService("HttpService")

local Logger = require(script.Parent.Parent.Logger)

local Log = Logger.new("SaveDataSerializer")
local SaveDataSerializer = {}

function SaveDataSerializer.Serialize(value: any): string?
	if typeof(value) ~= "table" then
		Log:Warn("Warning: SaveData serialization rejected a non-table value.")
		return nil
	end
	local succeeded, result = pcall(function(): string
		return HttpService:JSONEncode(value)
	end)
	if not succeeded or typeof(result) ~= "string" then
		Log:Warn("Warning: SaveData serialization failed.", result)
		return nil
	end
	return result
end

function SaveDataSerializer.Deserialize(value: any): any
	if typeof(value) ~= "string" or value == "" then
		Log:Warn("Warning: SaveData deserialization rejected an invalid value.")
		return nil
	end
	local succeeded, result = pcall(function(): any
		return HttpService:JSONDecode(value)
	end)
	if not succeeded or typeof(result) ~= "table" then
		Log:Warn("Warning: SaveData deserialization failed.", result)
		return nil
	end
	return result
end

return table.freeze(SaveDataSerializer)
