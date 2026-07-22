--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Logger = require(ReplicatedStorage.Modules.Logger)

-- StreamingEnabled時もプレイヤーのストリーミング中心をステージ付近に保つ。
-- Character自体は透明・Anchored・非衝突のため、ステージ直下を安全な待機位置とする。
local WAITING_CFRAME = CFrame.new(0, -30, 0)

local Log = Logger.new("CharacterService")

type PlayerState = {
	Character: Model?,
	CharacterAddedConnection: RBXScriptConnection?,
	DescendantAddedConnection: RBXScriptConnection?,
}

local CharacterService = {}

local PlayerStates: { [Player]: PlayerState } = {}
local PlayerAddedConnection: RBXScriptConnection? = nil
local PlayerRemovingConnection: RBXScriptConnection? = nil
local IsInitialized = false

local function disconnect(connection: RBXScriptConnection?): ()
	if connection ~= nil then
		connection:Disconnect()
	end
end

local function hideBasePart(basePart: BasePart): ()
	basePart.Transparency = 1
	basePart.CanCollide = false
	basePart.CanTouch = false
	basePart.CanQuery = false
end

local function configureHumanoid(humanoid: Humanoid): ()
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid.NameDisplayDistance = 0
	humanoid.HealthDisplayDistance = 0
end

local function lockRootPart(character: Model, rootPart: BasePart): ()
	rootPart.Anchored = true
	character:PivotTo(WAITING_CFRAME)
	rootPart.AssemblyLinearVelocity = Vector3.zero
	rootPart.AssemblyAngularVelocity = Vector3.zero
end

local function configureCharacterDescendant(character: Model, descendant: Instance): ()
	if descendant:IsA("BasePart") then
		hideBasePart(descendant)

		if descendant.Name == "HumanoidRootPart" and descendant.Parent == character then
			lockRootPart(character, descendant)
		end
	elseif descendant:IsA("Decal") or descendant:IsA("Texture") then
		descendant.Transparency = 1
	elseif descendant:IsA("ForceField") then
		descendant.Visible = false
	elseif descendant:IsA("Humanoid") then
		configureHumanoid(descendant)
	end
end

local function configureCharacter(player: Player, character: Model): ()
	local state = PlayerStates[player]
	if state == nil then
		return
	end

	disconnect(state.DescendantAddedConnection)
	state.Character = character
	state.DescendantAddedConnection = character.DescendantAdded:Connect(function(descendant: Instance): ()
		configureCharacterDescendant(character, descendant)
	end)

	for _, descendant in character:GetDescendants() do
		configureCharacterDescendant(character, descendant)
	end

	Log:Debug("Standard character isolated.", "Player:", player.UserId)
end

local function bindPlayer(player: Player): ()
	if PlayerStates[player] ~= nil then
		return
	end

	local state: PlayerState = {}
	PlayerStates[player] = state

	state.CharacterAddedConnection = player.CharacterAdded:Connect(function(character: Model): ()
		configureCharacter(player, character)
	end)

	local currentCharacter = player.Character
	if currentCharacter ~= nil then
		configureCharacter(player, currentCharacter)
	end
end

local function unbindPlayer(player: Player): ()
	local state = PlayerStates[player]
	if state == nil then
		return
	end

	disconnect(state.CharacterAddedConnection)
	disconnect(state.DescendantAddedConnection)
	PlayerStates[player] = nil
end

function CharacterService.Initialize(): ()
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

function CharacterService.Destroy(): ()
	if not IsInitialized then
		return
	end

	IsInitialized = false
	disconnect(PlayerAddedConnection)
	disconnect(PlayerRemovingConnection)
	PlayerAddedConnection = nil
	PlayerRemovingConnection = nil

	local boundPlayers: { Player } = {}
	for player in PlayerStates do
		table.insert(boundPlayers, player)
	end
	for _, player in boundPlayers do
		unbindPlayer(player)
	end

	PlayerStates = {}
	Log:Debug("Destroyed.")
end

return CharacterService
