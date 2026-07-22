--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Modules = ReplicatedStorage.Modules

local Logger = require(Modules.Logger)
local ScoreConfig = require(Modules.ScoreConfig)
local StateMachineModule = require(Modules.StateMachine)
local BattleHUDPresentation = require(script.Parent.BattleHUDPresentation)

type StateMachine = StateMachineModule.StateMachine

local Log = Logger.new("BattleHUDController")

local WAITING_HP_TEXT = "HP -- / --"

local BattleHUDController = {}

local LocalPlayer = Players.LocalPlayer
local CurrentCharacter: Model? = nil
local CurrentHumanoid: Humanoid? = nil
local CharacterAddedConnection: RBXScriptConnection? = nil
local CharacterRemovingConnection: RBXScriptConnection? = nil
local CharacterChildAddedConnection: RBXScriptConnection? = nil
local HumanoidHealthConnection: RBXScriptConnection? = nil
local HumanoidMaxHealthConnection: RBXScriptConnection? = nil
local HumanoidDestroyingConnection: RBXScriptConnection? = nil
local KillsAttributeConnection: RBXScriptConnection? = nil
local ScoreAttributeConnection: RBXScriptConnection? = nil
local PlayerChildAddedConnection: RBXScriptConnection? = nil
local DisconnectStateChanged: (() -> ())? = nil
local Generation = 0
local IsInitialized = false

local function disconnect(connection: RBXScriptConnection?): ()
	if connection ~= nil then
		connection:Disconnect()
	end
end

local function isFiniteNumber(value: number): boolean
	return value == value and value > -math.huge and value < math.huge
end

local function readPlayerStat(attributeName: string, fallback: number): number
	local value = LocalPlayer:GetAttribute(attributeName)
	if typeof(value) ~= "number"
		or not isFiniteNumber(value)
		or value < 0
		or math.floor(value) ~= value
		or value > ScoreConfig.MaxSafeInteger
	then
		return fallback
	end

	return value
end

local function updateKills(): ()
	local kills = readPlayerStat(ScoreConfig.AttributeNames.Kills, ScoreConfig.InitialValues.Kills)
	BattleHUDPresentation.SetKillsText(`KILLS {string.format("%.0f", kills)}`)
end

local function updateScore(): ()
	local score = readPlayerStat(ScoreConfig.AttributeNames.Score, ScoreConfig.InitialValues.Score)
	BattleHUDPresentation.SetScoreText(`SCORE {string.format("%.0f", score)}`)
end

local function updateHealth(): ()
	local humanoid = CurrentHumanoid
	if humanoid == nil or humanoid.Parent == nil then
		BattleHUDPresentation.SetHPText(WAITING_HP_TEXT)
		return
	end

	local health = humanoid.Health
	local maxHealth = humanoid.MaxHealth
	if not isFiniteNumber(health) or not isFiniteNumber(maxHealth) then
		BattleHUDPresentation.SetHPText(WAITING_HP_TEXT)
		return
	end

	local displayedHealth = math.floor(math.max(health, 0))
	local displayedMaxHealth = math.floor(math.max(maxHealth, 0))
	BattleHUDPresentation.SetHPText(`HP {displayedHealth} / {displayedMaxHealth}`)
end

local function disconnectHumanoid(): ()
	disconnect(HumanoidHealthConnection)
	disconnect(HumanoidMaxHealthConnection)
	disconnect(HumanoidDestroyingConnection)
	HumanoidHealthConnection = nil
	HumanoidMaxHealthConnection = nil
	HumanoidDestroyingConnection = nil
	CurrentHumanoid = nil
end

local function bindHumanoid(humanoid: Humanoid, generation: number): ()
	local character = CurrentCharacter
	if not IsInitialized
		or generation ~= Generation
		or character == nil
		or not humanoid:IsDescendantOf(character)
	then
		return
	end
	if CurrentHumanoid == humanoid then
		return
	end

	disconnectHumanoid()
	CurrentHumanoid = humanoid
	HumanoidHealthConnection = humanoid.HealthChanged:Connect(function(): ()
		if IsInitialized and generation == Generation and CurrentHumanoid == humanoid then
			updateHealth()
		end
	end)
	HumanoidMaxHealthConnection = humanoid:GetPropertyChangedSignal("MaxHealth"):Connect(function(): ()
		if IsInitialized and generation == Generation and CurrentHumanoid == humanoid then
			updateHealth()
		end
	end)
	HumanoidDestroyingConnection = humanoid.Destroying:Connect(function(): ()
		if not IsInitialized or generation ~= Generation or CurrentHumanoid ~= humanoid then
			return
		end

		disconnectHumanoid()
		updateHealth()
	end)
	updateHealth()
end

local function disconnectCharacter(): ()
	disconnectHumanoid()
	disconnect(CharacterChildAddedConnection)
	CharacterChildAddedConnection = nil
	CurrentCharacter = nil
end

local function bindCharacter(character: Model): ()
	Generation += 1
	local generation = Generation
	disconnectCharacter()
	CurrentCharacter = character
	BattleHUDPresentation.SetHPText(WAITING_HP_TEXT)

	CharacterChildAddedConnection = character.ChildAdded:Connect(function(child: Instance): ()
		if IsInitialized
			and generation == Generation
			and CurrentCharacter == character
			and child:IsA("Humanoid")
		then
			bindHumanoid(child, generation)
		end
	end)

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid ~= nil then
		bindHumanoid(humanoid, generation)
	end
end

local function onCharacterRemoving(character: Model): ()
	if CurrentCharacter ~= character then
		return
	end

	Generation += 1
	disconnectCharacter()
	BattleHUDPresentation.SetHPText(WAITING_HP_TEXT)
end

local function bindPlayerGui(playerGui: PlayerGui): ()
	if not IsInitialized or playerGui.Parent ~= LocalPlayer then
		return
	end

	BattleHUDPresentation.Initialize(playerGui)
	updateKills()
	updateScore()
	updateHealth()
end

function BattleHUDController.Initialize(stateMachine: StateMachine): ()
	if IsInitialized then
		return
	end

	Generation += 1
	IsInitialized = true

	KillsAttributeConnection = LocalPlayer:GetAttributeChangedSignal(
		ScoreConfig.AttributeNames.Kills
	):Connect(updateKills)
	ScoreAttributeConnection = LocalPlayer:GetAttributeChangedSignal(
		ScoreConfig.AttributeNames.Score
	):Connect(updateScore)
	CharacterAddedConnection = LocalPlayer.CharacterAdded:Connect(bindCharacter)
	CharacterRemovingConnection = LocalPlayer.CharacterRemoving:Connect(onCharacterRemoving)
	PlayerChildAddedConnection = LocalPlayer.ChildAdded:Connect(function(child: Instance): ()
		if child:IsA("PlayerGui") then
			bindPlayerGui(child)
		end
	end)
	DisconnectStateChanged = stateMachine:OnStateChanged(function(state): ()
		BattleHUDPresentation.SetVisible(state == "COMBAT")
	end)

	local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
	if playerGui ~= nil then
		bindPlayerGui(playerGui)
	end

	updateKills()
	updateScore()
	BattleHUDPresentation.SetVisible(stateMachine:GetState() == "COMBAT")

	local character = LocalPlayer.Character
	if character ~= nil then
		bindCharacter(character)
	else
		BattleHUDPresentation.SetHPText(WAITING_HP_TEXT)
	end

	Log:Debug("Initialized.")
end

function BattleHUDController.Destroy(): ()
	if not IsInitialized then
		return
	end

	IsInitialized = false
	Generation += 1
	disconnect(CharacterAddedConnection)
	disconnect(CharacterRemovingConnection)
	disconnect(KillsAttributeConnection)
	disconnect(ScoreAttributeConnection)
	disconnect(PlayerChildAddedConnection)
	CharacterAddedConnection = nil
	CharacterRemovingConnection = nil
	KillsAttributeConnection = nil
	ScoreAttributeConnection = nil
	PlayerChildAddedConnection = nil
	if DisconnectStateChanged ~= nil then
		DisconnectStateChanged()
		DisconnectStateChanged = nil
	end

	disconnectCharacter()
	BattleHUDPresentation.Destroy()
	Log:Debug("Destroyed.")
end

return BattleHUDController
