--!strict

local RunService = game:GetService("RunService")

local GameConfig = require(script.Parent.GameConfig)

local LogLevel = table.freeze({
	DEBUG = 10,
	INFO = 20,
	WARN = 30,
	ERROR = 40,
})

local ValidLogLevels: { [number]: boolean } = {}
for _, level in pairs(LogLevel) do
	ValidLogLevels[level] = true
end

local IS_STUDIO = RunService:IsStudio()

local function getEnvironmentMinimumLogLevel(): number
	if IS_STUDIO then
		return LogLevel.DEBUG
	end

	if GameConfig.Debug.Enabled then
		if GameConfig.Debug.VerboseLogging then
			return LogLevel.DEBUG
		end

		return LogLevel.INFO
	end

	return LogLevel.WARN
end

local EnvironmentMinimumLogLevel = getEnvironmentMinimumLogLevel()
local CurrentLogLevel = EnvironmentMinimumLogLevel

local Logger = {
	LogLevel = LogLevel,
}
Logger.__index = Logger

type LoggerData = {
	_tag: string,
}

export type Logger = typeof(setmetatable({} :: LoggerData, Logger))

local function normalizeTag(tag: string): string
	if string.match(tag, "^%b[]$") ~= nil then
		return tag
	end

	return `[{tag}]`
end

local function writeLog(self: Logger, level: number, levelName: string, ...: any): ()
	if level < CurrentLogLevel then
		return
	end

	local prefix = `[{levelName}]{self._tag}`
	if level >= LogLevel.WARN then
		warn(prefix, ...)
	else
		print(prefix, ...)
	end
end

function Logger.new(tag: string): Logger
	local self = setmetatable({
		_tag = normalizeTag(tag),
	}, Logger)

	return self
end

function Logger.Debug(self: Logger, ...: any): ()
	writeLog(self, LogLevel.DEBUG, "DEBUG", ...)
end

function Logger.Info(self: Logger, ...: any): ()
	writeLog(self, LogLevel.INFO, "INFO", ...)
end

function Logger.Warn(self: Logger, ...: any): ()
	writeLog(self, LogLevel.WARN, "WARN", ...)
end

function Logger.Error(self: Logger, ...: any): ()
	writeLog(self, LogLevel.ERROR, "ERROR", ...)
end

function Logger.SetLogLevel(level: number): ()
	if not ValidLogLevels[level] then
		warn("[ERROR][Logger] Invalid log level was ignored.", level)
		return
	end

	CurrentLogLevel = math.max(level, EnvironmentMinimumLogLevel)
end

function Logger.GetLogLevel(): number
	return CurrentLogLevel
end

return table.freeze(Logger)
