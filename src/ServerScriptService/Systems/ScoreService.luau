--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Modules = ReplicatedStorage.Modules

local EnemyConfig = require(Modules.EnemyConfig)
local Logger = require(Modules.Logger)
local ScoreConfig = require(Modules.ScoreConfig)
local SharedTypes = require(Modules.SharedTypes)

type EnemyId = SharedTypes.EnemyId
type PlayerStats = SharedTypes.PlayerStats

export type EnemyDefeatContext = {
	EnemyId: EnemyId?,
}

export type ScoreAwardResult = {
	Applied: boolean,
	KillsAdded: number,
	ScoreAdded: number,
	TotalKills: number,
	TotalScore: number,
	Reason: string?,
}

local ENEMY_ID_ATTRIBUTE = "EnemyId"
local HEALTH_ATTRIBUTE = "Health"

local Log = Logger.new("ScoreService")

local ScoreService = {}

local PlayerStatsByPlayer: { [Player]: PlayerStats } = {}
local AttributeConnectionsByPlayer: { [Player]: { RBXScriptConnection } } = {}
local PlayerAddedConnection: RBXScriptConnection? = nil
local PlayerRemovingConnection: RBXScriptConnection? = nil
local WarnedReasons: { [string]: boolean } = {}
local IsInitialized = false

local function warnOnce(reason: string, message: string, ...: any): ()
	if WarnedReasons[reason] then
		return
	end

	WarnedReasons[reason] = true
	Log:Warn(message, ...)
end

local function isSafeNonNegativeInteger(value: number): boolean
	return value == value
		and value >= 0
		and value <= ScoreConfig.MaxSafeInteger
		and value < math.huge
		and math.floor(value) == value
end

local function copyStats(stats: PlayerStats): PlayerStats
	return {
		Kills = stats.Kills,
		Score = stats.Score,
	}
end

local function rejected(reason: string, stats: PlayerStats?): ScoreAwardResult
	return {
		Applied = false,
		KillsAdded = 0,
		ScoreAdded = 0,
		TotalKills = if stats ~= nil then stats.Kills else ScoreConfig.InitialValues.Kills,
		TotalScore = if stats ~= nil then stats.Score else ScoreConfig.InitialValues.Score,
		Reason = reason,
	}
end

local function writePlayerAttributes(player: Player, stats: PlayerStats): boolean
	local succeeded, failureReason = pcall(function(): ()
		player:SetAttribute(ScoreConfig.AttributeNames.Kills, stats.Kills)
		player:SetAttribute(ScoreConfig.AttributeNames.Score, stats.Score)
	end)
	if not succeeded then
		warnOnce("AttributeWriteFailure", "Player score Attributes could not be updated.", failureReason)
	end

	return succeeded
end

local function reconcilePlayerAttributes(player: Player): ()
	local stats = PlayerStatsByPlayer[player]
	if stats == nil or player.Parent ~= Players then
		return
	end

	if player:GetAttribute(ScoreConfig.AttributeNames.Kills) == stats.Kills
		and player:GetAttribute(ScoreConfig.AttributeNames.Score) == stats.Score
	then
		return
	end

	writePlayerAttributes(player, stats)
end

local function disconnectPlayerAttributeConnections(player: Player): ()
	local connections = AttributeConnectionsByPlayer[player]
	if connections == nil then
		return
	end

	for _, connection in connections do
		connection:Disconnect()
	end
	AttributeConnectionsByPlayer[player] = nil
end

local function bindPlayer(player: Player): ()
	if player.Parent ~= Players or PlayerStatsByPlayer[player] ~= nil then
		return
	end

	local initialStats: PlayerStats = {
		Kills = ScoreConfig.InitialValues.Kills,
		Score = ScoreConfig.InitialValues.Score,
	}
	if not writePlayerAttributes(player, initialStats) then
		return
	end

	PlayerStatsByPlayer[player] = initialStats
	AttributeConnectionsByPlayer[player] = {
		player:GetAttributeChangedSignal(ScoreConfig.AttributeNames.Kills):Connect(function(): ()
			reconcilePlayerAttributes(player)
		end),
		player:GetAttributeChangedSignal(ScoreConfig.AttributeNames.Score):Connect(function(): ()
			reconcilePlayerAttributes(player)
		end),
	}
end

local function unbindPlayer(player: Player): ()
	disconnectPlayerAttributeConnections(player)
	PlayerStatsByPlayer[player] = nil
end

local function readEnemyDefinition(enemyModel: Model): EnemyConfig.EnemyDefinition?
	local enemyIdValue = enemyModel:GetAttribute(ENEMY_ID_ATTRIBUTE)
	if typeof(enemyIdValue) ~= "string" then
		return nil
	end

	return EnemyConfig.Get(enemyIdValue :: EnemyId)
end

function ScoreService.Initialize(): ()
	if IsInitialized then
		return
	end

	IsInitialized = true
	PlayerAddedConnection = Players.PlayerAdded:Connect(bindPlayer)
	PlayerRemovingConnection = Players.PlayerRemoving:Connect(unbindPlayer)

	for _, player in Players:GetPlayers() do
		bindPlayer(player)
	end

	Log:Info("Initialized.")
end

function ScoreService.RecordEnemyDefeat(
	player: Player,
	enemyModel: Model,
	_context: EnemyDefeatContext?
): ScoreAwardResult
	if not IsInitialized then
		return rejected("NOT_INITIALIZED", nil)
	end
	if typeof(player) ~= "Instance" or not player:IsA("Player") or player.Parent ~= Players then
		return rejected("PLAYER_UNAVAILABLE", nil)
	end

	local currentStats = PlayerStatsByPlayer[player]
	if currentStats == nil then
		return rejected("PLAYER_NOT_TRACKED", nil)
	end
	if typeof(enemyModel) ~= "Instance" or not enemyModel:IsA("Model") or enemyModel.Parent == nil then
		return rejected("INVALID_ENEMY", currentStats)
	end

	local definition = readEnemyDefinition(enemyModel)
	if definition == nil then
		return rejected("INVALID_ENEMY_ID", currentStats)
	end

	local healthValue = enemyModel:GetAttribute(HEALTH_ATTRIBUTE)
	if typeof(healthValue) ~= "number"
		or healthValue ~= healthValue
		or healthValue == math.huge
		or healthValue == -math.huge
		or healthValue > 0
	then
		return rejected("ENEMY_NOT_DEFEATED", currentStats)
	end

	local scoreToAdd = definition.Score
	if not isSafeNonNegativeInteger(scoreToAdd) then
		warnOnce("InvalidEnemyScore", "EnemyConfig contains an invalid Score; the score award was rejected.")
		return rejected("INVALID_ENEMY_SCORE", currentStats)
	end
	if not isSafeNonNegativeInteger(ScoreConfig.KillsPerEnemyDefeat) then
		warnOnce("InvalidKillsIncrement", "ScoreConfig.KillsPerEnemyDefeat is invalid; the score award was rejected.")
		return rejected("INVALID_KILLS_INCREMENT", currentStats)
	end

	local nextKills = currentStats.Kills + ScoreConfig.KillsPerEnemyDefeat
	local nextScore = currentStats.Score + scoreToAdd
	if not isSafeNonNegativeInteger(nextKills) or not isSafeNonNegativeInteger(nextScore) then
		warnOnce("ScoreOverflow", "A Player score update exceeded the configured safe integer range.")
		return rejected("SCORE_LIMIT_EXCEEDED", currentStats)
	end

	local nextStats: PlayerStats = {
		Kills = nextKills,
		Score = nextScore,
	}
	PlayerStatsByPlayer[player] = nextStats
	if not writePlayerAttributes(player, nextStats) then
		PlayerStatsByPlayer[player] = currentStats
		writePlayerAttributes(player, currentStats)
		return rejected("ATTRIBUTE_WRITE_FAILED", currentStats)
	end

	return {
		Applied = true,
		KillsAdded = ScoreConfig.KillsPerEnemyDefeat,
		ScoreAdded = scoreToAdd,
		TotalKills = nextKills,
		TotalScore = nextScore,
		Reason = nil,
	}
end

function ScoreService.GetKills(player: Player): number
	local stats = PlayerStatsByPlayer[player]
	return if stats ~= nil then stats.Kills else ScoreConfig.InitialValues.Kills
end

function ScoreService.GetScore(player: Player): number
	local stats = PlayerStatsByPlayer[player]
	return if stats ~= nil then stats.Score else ScoreConfig.InitialValues.Score
end

function ScoreService.GetPlayerStats(player: Player): PlayerStats?
	local stats = PlayerStatsByPlayer[player]
	return if stats ~= nil then copyStats(stats) else nil
end

function ScoreService.Destroy(): ()
	if not IsInitialized then
		return
	end

	IsInitialized = false
	if PlayerAddedConnection ~= nil then
		PlayerAddedConnection:Disconnect()
		PlayerAddedConnection = nil
	end
	if PlayerRemovingConnection ~= nil then
		PlayerRemovingConnection:Disconnect()
		PlayerRemovingConnection = nil
	end

	local playersWithAttributeConnections: { Player } = {}
	for player in AttributeConnectionsByPlayer do
		table.insert(playersWithAttributeConnections, player)
	end
	for _, player in playersWithAttributeConnections do
		disconnectPlayerAttributeConnections(player)
	end
	PlayerStatsByPlayer = {}
	AttributeConnectionsByPlayer = {}
	WarnedReasons = {}
end

return ScoreService
