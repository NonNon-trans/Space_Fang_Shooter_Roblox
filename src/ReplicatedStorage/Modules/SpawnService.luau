--!strict

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local AircraftConfig = require(script.Parent.AircraftConfig)
local Logger = require(script.Parent.Logger)
local SharedTypes = require(script.Parent.SharedTypes)

type AircraftDefinition = AircraftConfig.AircraftDefinition
type AircraftId = SharedTypes.AircraftId

export type SpawnResult = {
	Success: boolean,
	Aircraft: Model?,
	Reason: string?,
}

type ModelSnapshot = {
	Parent: Instance?,
	Pivot: CFrame,
	Attributes: { [string]: any },
	Colors: { [BasePart]: Color3 },
}

local Log = Logger.new("PlayerSpawnService")
local COMPATIBILITY_MODEL_NAME = "FANG"
local DEFAULT_SPAWN_CFRAME = CFrame.new(0, 25, 0)
local MAX_SPAWN_DISTANCE = 100000

local SpawnService = {}

local CurrentAircraft: Model? = nil
local ReusableAircraft: Model? = nil
local IsInitialized = false
local IsSpawning = false

local function succeeded(aircraft: Model): SpawnResult
	return { Success = true, Aircraft = aircraft }
end

local function rejected(reason: string): SpawnResult
	return { Success = false, Reason = reason }
end

local function isFiniteNumber(value: number): boolean
	return value == value and value > -math.huge and value < math.huge
end

local function isValidSpawnCFrame(value: any): boolean
	if typeof(value) ~= "CFrame" then
		return false
	end
	local cframe = value :: CFrame
	local components = { cframe:GetComponents() }
	for _, component in components do
		if not isFiniteNumber(component) then
			return false
		end
	end
	return cframe.Position.Magnitude <= MAX_SPAWN_DISTANCE
end

local function getOrCreateAircraftFolder(): Folder?
	local stageRoot = Workspace:FindFirstChild("StageRoot")
	if stageRoot == nil then
		stageRoot = Instance.new("Folder")
		stageRoot.Name = "StageRoot"
		stageRoot.Parent = Workspace
	end
	if not stageRoot:IsA("Folder") and not stageRoot:IsA("Model") then
		Log:Error("Spawn failed: Workspace.StageRoot has an invalid type.")
		return nil
	end

	local aircrafts = stageRoot:FindFirstChild("Aircrafts")
	if aircrafts == nil then
		aircrafts = Instance.new("Folder")
		aircrafts.Name = "Aircrafts"
		aircrafts.Parent = stageRoot
	end
	if not aircrafts:IsA("Folder") then
		Log:Error("Spawn failed: Workspace.StageRoot.Aircrafts is not a Folder.")
		return nil
	end
	return aircrafts
end

local function findSpawnObject(): Instance?
	local stageRoot = Workspace:FindFirstChild("StageRoot")
	if stageRoot == nil then
		return nil
	end
	local spawnPoints = stageRoot:FindFirstChild("SpawnPoints")
	for _, name in { "PlayerSpawn", "PLAYER_SPAWN", "PlayerSpawnPoint" } do
		local candidate = if spawnPoints ~= nil then spawnPoints:FindFirstChild(name) else nil
		if candidate == nil then
			candidate = stageRoot:FindFirstChild(name)
		end
		if candidate ~= nil then
			return candidate
		end
	end
	return nil
end

local function resolveSpawnCFrame(explicitCFrame: CFrame?, aircraft: Model?): CFrame?
	if explicitCFrame ~= nil then
		return if isValidSpawnCFrame(explicitCFrame) then explicitCFrame else nil
	end

	local spawnObject = findSpawnObject()
	if spawnObject ~= nil then
		local spawnCFrame: CFrame? = nil
		if spawnObject:IsA("BasePart") then
			spawnCFrame = spawnObject.CFrame
		elseif spawnObject:IsA("Attachment") then
			spawnCFrame = spawnObject.WorldCFrame
		else
			Log:Warn("Warning: Player spawn point has an invalid type.")
			return nil
		end
		return if isValidSpawnCFrame(spawnCFrame) then spawnCFrame else nil
	end

	if aircraft ~= nil and aircraft.Parent ~= nil then
		local pivot = aircraft:GetPivot()
		if isValidSpawnCFrame(pivot) then
			return pivot
		end
	end
	return DEFAULT_SPAWN_CFRAME
end

local function createPart(
	model: Model,
	name: string,
	size: Vector3,
	color: Color3,
	localCFrame: CFrame,
	transparency: number?
): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.Color = color
	part.CFrame = localCFrame
	part.Transparency = transparency or 0
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = transparency == nil
	part.Parent = model
	return part
end

local function createAircraftModel(definition: AircraftDefinition): Model
	local model = Instance.new("Model")
	model.Name = COMPATIBILITY_MODEL_NAME

	local scale = definition.Scale
	local root = createPart(model, "Root", Vector3.new(4, 2, 10), definition.BodyColor, CFrame.identity, 1)
	local body = createPart(
		model,
		"Body",
		Vector3.new(5 * scale.X, 2.2 * scale.Y, 14 * scale.Z),
		definition.BodyColor,
		CFrame.identity
	)
	local wingSize = Vector3.new(definition.WingSpan * 0.45, 0.6 * scale.Y, definition.WingDepth * scale.Z)
	createPart(model, "LeftWing", wingSize, definition.WingColor, CFrame.new(-definition.WingSpan * 0.24, 0, 1))
	createPart(model, "RightWing", wingSize, definition.WingColor, CFrame.new(definition.WingSpan * 0.24, 0, 1))
	createPart(model, "Panel", Vector3.new(2.4, 0.5, 4.5), definition.PanelColor, CFrame.new(0, 1.2, -1))
	local glow = createPart(model, "EngineGlow", Vector3.new(2.4, 0.5, 1), definition.GlowColor, CFrame.new(0, 0, 7))
	glow.Material = Enum.Material.Neon

	local muzzle = createPart(model, "Muzzle", Vector3.new(0.35, 0.35, 0.8), definition.GlowColor, CFrame.new(0, -0.5, -7))
	muzzle.Material = Enum.Material.Neon
	local left = Instance.new("Attachment")
	left.Name = "MuzzleLeft"
	left.CFrame = CFrame.new(definition.MuzzleLeft)
	left.Parent = root
	local right = Instance.new("Attachment")
	right.Name = "MuzzleRight"
	right.CFrame = CFrame.new(definition.MuzzleRight)
	right.Parent = root

	model.PrimaryPart = root
	body.Massless = true
	model:SetAttribute("SpawnServiceOwned", true)
	return model
end

local function findReusableAircraft(folder: Folder): Model?
	local reusable = ReusableAircraft
	if reusable ~= nil and reusable.PrimaryPart ~= nil then
		return reusable
	end
	local compatibilityModel = folder:FindFirstChild(COMPATIBILITY_MODEL_NAME)
	if compatibilityModel ~= nil and compatibilityModel:IsA("Model") then
		local root = compatibilityModel:FindFirstChild("Root")
		if root ~= nil and root:IsA("BasePart") then
			compatibilityModel.PrimaryPart = root
			return compatibilityModel
		end
	end
	for _, child in folder:GetChildren() do
		if child:IsA("Model") and child:GetAttribute("IsPlayerAircraft") == true and child.PrimaryPart ~= nil then
			return child
		end
	end
	return nil
end

local function takeSnapshot(model: Model): ModelSnapshot
	local colors: { [BasePart]: Color3 } = {}
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") then
			colors[descendant] = descendant.Color
		end
	end
	return {
		Parent = model.Parent,
		Pivot = model:GetPivot(),
		Attributes = model:GetAttributes(),
		Colors = colors,
	}
end

local function restoreSnapshot(model: Model, snapshot: ModelSnapshot): ()
	for attributeName in model:GetAttributes() do
		model:SetAttribute(attributeName, nil)
	end
	for attributeName, value in snapshot.Attributes do
		model:SetAttribute(attributeName, value)
	end
	for part, color in snapshot.Colors do
		if part.Parent ~= nil then
			part.Color = color
		end
	end
	model.Parent = snapshot.Parent
	model:PivotTo(snapshot.Pivot)
end

local function getPartColor(part: BasePart, definition: AircraftDefinition): Color3
	local name = string.lower(part.Name)
	if string.find(name, "wing", 1, true) ~= nil then
		return definition.WingColor
	elseif string.find(name, "panel", 1, true) ~= nil then
		return definition.PanelColor
	elseif string.find(name, "glow", 1, true) ~= nil or string.find(name, "muzzle", 1, true) ~= nil then
		return definition.GlowColor
	end
	return definition.BodyColor
end

local function applyDefinition(model: Model, definition: AircraftDefinition, spawnCFrame: CFrame): ()
	local root = model.PrimaryPart
	if root == nil or root.Parent ~= model then
		error("Aircraft PrimaryPart is unavailable.")
	end
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.Anchored = true
			descendant.CanCollide = false
			descendant.CanTouch = false
			descendant.CanQuery = false
			if descendant.Transparency < 1 then
				descendant.Color = getPartColor(descendant, definition)
			end
		end
	end

	model.Name = COMPATIBILITY_MODEL_NAME
	model:SetAttribute("IsPlayerAircraft", true)
	model:SetAttribute("AircraftId", definition.AircraftId)
	model:SetAttribute("AircraftLabel", definition.Label)
	model:SetAttribute("HP", definition.HP)
	model:SetAttribute("MaxHP", definition.HP)
	model:SetAttribute("MoveSpeed", definition.MoveSpeed)
	model:SetAttribute("MaxSpeed", definition.MaxSpeed)
	model:SetAttribute("RollCooldown", definition.RollCooldown)
	model:SetAttribute("RollDuration", definition.RollDuration)
	model:SetAttribute("MainDamage", definition.MainDamage)
	model:SetAttribute("MissileDamage", definition.MissileDamage)
	model:SetAttribute("MissileReload", definition.MissileReload)
	model:SetAttribute("CriticalRate", definition.CriticalRate)
	model:SetAttribute("MoveSpeedMultiplier", definition.MoveSpeedMultiplier)
	model:SetAttribute("FireRateMultiplier", definition.FireRateMultiplier)
	model:SetAttribute("DamageMultiplier", definition.DamageMultiplier)
	model:SetAttribute("RollCooldownMultiplier", definition.RollCooldownMultiplier)
	model:SetAttribute("RollDurationMultiplier", definition.RollDurationMultiplier)
	model:SetAttribute("MissileLockMultiplier", definition.MissileLockMultiplier)
	model:SetAttribute("MissileDamageMultiplier", definition.MissileDamageMultiplier)
	model:SetAttribute("MissileCooldownMultiplier", definition.MissileCooldownMultiplier)
	model:SetAttribute("ItemLuckMultiplier", definition.ItemLuckMultiplier)
	model:SetAttribute("HitRadiusMultiplier", definition.HitRadiusMultiplier)
	model:SetAttribute("AircraftScale", definition.Scale)
	model:SetAttribute("AircraftColor", definition.Color)
	model:SetAttribute("AircraftAccentColor", definition.AccentColor)
	model:SetAttribute("Spawned", true)
	local player = Players.LocalPlayer
	if player ~= nil then
		model:SetAttribute("OwnerUserId", player.UserId)
	end
	model:PivotTo(spawnCFrame)
	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
end

function SpawnService.Initialize(): boolean
	if IsInitialized then
		Log:Warn("Warning: Player SpawnService is already initialized.")
		return true
	end
	IsInitialized = true
	Log:Info("Initialize.")
	return true
end

function SpawnService.SpawnAircraft(value: any, explicitCFrame: CFrame?): SpawnResult
	if not IsInitialized then
		Log:Warn("Warning: Player SpawnService is not initialized.")
		return rejected("NOT_INITIALIZED")
	end
	if IsSpawning or (CurrentAircraft ~= nil and CurrentAircraft.Parent ~= nil) then
		Log:Warn("Warning: Duplicate player aircraft spawn was rejected.")
		return rejected("ALREADY_SPAWNED")
	end
	if not AircraftConfig.IsValidAircraft(value) then
		Log:Warn("Warning: Invalid AircraftId was rejected.", value)
		return rejected("INVALID_AIRCRAFT_ID")
	end
	local aircraftId = value :: AircraftId
	local definition = AircraftConfig.GetAircraftConfig(aircraftId)
	if definition == nil then
		Log:Error("Spawn failed: AircraftConfig is unavailable.", "AircraftId:", aircraftId)
		return rejected("AIRCRAFT_CONFIG_UNAVAILABLE")
	end

	IsSpawning = true
	local folder = getOrCreateAircraftFolder()
	if folder == nil then
		IsSpawning = false
		return rejected("AIRCRAFT_FOLDER_UNAVAILABLE")
	end
	local aircraft = findReusableAircraft(folder)
	local isNewAircraft = aircraft == nil
	if aircraft == nil then
		aircraft = createAircraftModel(definition)
	end
	local spawnCFrame = resolveSpawnCFrame(explicitCFrame, aircraft)
	if spawnCFrame == nil then
		if isNewAircraft then
			aircraft:Destroy()
		end
		IsSpawning = false
		Log:Warn("Warning: Invalid player spawn position was rejected.")
		return rejected("INVALID_SPAWN_POSITION")
	end

	local snapshot = takeSnapshot(aircraft)
	local configured, failureReason = pcall(function(): ()
		aircraft.Parent = folder
		applyDefinition(aircraft, definition, spawnCFrame)
	end)
	if not configured then
		if isNewAircraft then
			aircraft:Destroy()
		else
			restoreSnapshot(aircraft, snapshot)
		end
		IsSpawning = false
		Log:Error("Spawn failed and was rolled back.", failureReason)
		return rejected("SPAWN_FAILED")
	end

	CurrentAircraft = aircraft
	ReusableAircraft = aircraft
	IsSpawning = false
	Log:Info("Spawn Completed.", "AircraftId:", aircraftId)
	return succeeded(aircraft)
end

function SpawnService.Despawn(): boolean
	local aircraft = CurrentAircraft
	if aircraft == nil then
		return false
	end
	aircraft:SetAttribute("Spawned", false)
	aircraft.Parent = nil
	CurrentAircraft = nil
	return true
end

function SpawnService.GetCurrentAircraft(): Model?
	local aircraft = CurrentAircraft
	if aircraft == nil or aircraft.Parent == nil then
		return nil
	end
	return aircraft
end

function SpawnService.IsSpawned(): boolean
	return SpawnService.GetCurrentAircraft() ~= nil
end

function SpawnService.Destroy(): ()
	SpawnService.Despawn()
	local reusable = ReusableAircraft
	if reusable ~= nil and reusable:GetAttribute("SpawnServiceOwned") == true then
		reusable:Destroy()
	end
	CurrentAircraft = nil
	ReusableAircraft = nil
	IsSpawning = false
	IsInitialized = false
end

return SpawnService
