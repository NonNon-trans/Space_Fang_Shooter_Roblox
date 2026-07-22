--!strict

local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Modules = ReplicatedStorage.Modules

local EnemyConfig = require(Modules.EnemyConfig)
local Logger = require(Modules.Logger)
local SharedTypes = require(Modules.SharedTypes)
local WeaponConfig = require(Modules.WeaponConfig)
local ScoreService = require(script.Parent.ScoreService)

type EnemyId = SharedTypes.EnemyId
type WeaponId = SharedTypes.WeaponId

export type EnemyDestructionContext = {
	Player: Player?,
	Position: Vector3?,
	Normal: Vector3?,
	EnemyId: EnemyId?,
	Damage: number?,
	WeaponId: WeaponId?,
}

export type EnemyDestructionResult = {
	Applied: boolean,
	Reason: string?,
}

type ResolvedDestructionContext = {
	Player: Player?,
	Position: Vector3?,
	Normal: Vector3?,
	EnemyId: EnemyId?,
	Damage: number?,
	WeaponId: WeaponId?,
}

type EnemyDestructionRecord = {
	Enemy: Model,
	Context: ResolvedDestructionContext,
	Connections: { RBXScriptConnection },
	Tweens: { Tween },
	TemporaryInstances: { Instance },
	Completed: boolean,
	Cancelled: boolean,
	Generation: number,
}

type WorldFXRecord = {
	Part: Part,
	Tween: Tween,
	DestroyingConnection: RBXScriptConnection?,
}

local ENEMY_TAG = "Enemy"
local HEALTH_ATTRIBUTE = "Health"
local ENEMY_ID_ATTRIBUTE = "EnemyId"
local DESTROYED_ATTRIBUTE = "IsDestroyed"
local DESTRUCTION_DELAY_SECONDS = 0.35
local IMPACT_FLASH_DURATION_SECONDS = 0.08
local EXPLOSION_TWEEN_DURATION_SECONDS = 0.25
local EXPLOSION_LIFETIME_SECONDS = 0.60
local EFFECTS_FOLDER_NAME = "Effects"
local PRESENTATION_FOLDER_NAME = "SpaceFangEnemyDestruction"
local HITBOX_NAME = "Hitbox"
local EXPLOSION_START_SIZE = Vector3.new(1, 1, 1)
local EXPLOSION_END_SIZE = Vector3.new(7.5, 7.5, 7.5)
local DESTRUCTION_COLOR = Color3.new(1, 0.85, 0.35)
local ACTIVE_DESTRUCTION_DIAGNOSTIC_THRESHOLD = 256
local MAX_ACTIVE_DESTRUCTION_FX = 96

local Log = Logger.new("EnemyDestructionService")

local EnemyDestructionService = {}

local ActiveDestructions: { [Model]: EnemyDestructionRecord } = {}
local ActiveDestructionCount = 0
local ActiveWorldFX: { [Part]: WorldFXRecord } = {}
local ActiveWorldFXCount = 0
local EffectsFolder: Folder? = nil
local PresentationFolder: Folder? = nil
local CreatedEffectsFolder: Folder? = nil
local CreatedPresentationFolder: Folder? = nil
local Generation = 0
local WarnedReasons: { [string]: boolean } = {}
local DidWarnStateWriteFailure = false
local DidWarnBeginFailure = false
local DidWarnTagRemovalFailure = false
local DidWarnPartDisableFailure = false
local DidWarnModelDestroyFailure = false
local DidWarnScoreAwardFailure = false
local IsInitialized = false

local function warnOnce(reason: string, message: string, ...: any): ()
	if WarnedReasons[reason] then
		return
	end

	WarnedReasons[reason] = true
	Log:Warn(message, ...)
end

local function accepted(): EnemyDestructionResult
	return {
		Applied = true,
		Reason = nil,
	}
end

local function rejected(reason: string): EnemyDestructionResult
	return {
		Applied = false,
		Reason = reason,
	}
end

local function isFiniteNumber(value: number): boolean
	return value == value and value > -math.huge and value < math.huge
end

local function isFiniteVector3(value: Vector3): boolean
	return isFiniteNumber(value.X) and isFiniteNumber(value.Y) and isFiniteNumber(value.Z)
end

local function readModelPosition(enemy: Model, contextPosition: unknown): Vector3?
	if typeof(contextPosition) == "Vector3" and isFiniteVector3(contextPosition) then
		return contextPosition
	end

	local primaryPartSucceeded, primaryPart = pcall(function(): BasePart?
		return enemy.PrimaryPart
	end)
	if primaryPartSucceeded and primaryPart ~= nil then
		local position = primaryPart.Position
		if isFiniteVector3(position) then
			return position
		end
	end

	local pivotSucceeded, pivotValue = pcall(function(): CFrame
		return enemy:GetPivot()
	end)
	if pivotSucceeded and typeof(pivotValue) == "CFrame" and isFiniteVector3(pivotValue.Position) then
		return pivotValue.Position
	end

	local descendantsSucceeded, descendants = pcall(function(): { Instance }
		return enemy:GetDescendants()
	end)
	if descendantsSucceeded then
		for _, descendant in descendants do
			if descendant:IsA("BasePart") and isFiniteVector3(descendant.Position) then
				return descendant.Position
			end
		end
	end

	warnOnce("MissingModelPosition", "An Enemy had no usable destruction position; world FX was skipped.")
	return nil
end

local function readEnemyId(enemy: Model): EnemyId?
	local readSucceeded, enemyIdValue = pcall(function(): unknown
		return enemy:GetAttribute(ENEMY_ID_ATTRIBUTE)
	end)
	if not readSucceeded then
		return nil
	end
	if typeof(enemyIdValue) ~= "string" then
		return nil
	end

	local enemyId = enemyIdValue :: EnemyId
	local definition = EnemyConfig.Get(enemyId)
	return if definition ~= nil then definition.Id else nil
end

local function readContext(contextValue: unknown, enemy: Model): ResolvedDestructionContext
	local rawContext: { [string]: unknown } = {}
	if typeof(contextValue) == "table" then
		rawContext = contextValue :: { [string]: unknown }
	end

	local playerValue = rawContext.Player
	local player: Player? = nil
	if typeof(playerValue) == "Instance" and playerValue:IsA("Player") then
		player = playerValue
	end

	local normalValue = rawContext.Normal
	local normal: Vector3? = nil
	if typeof(normalValue) == "Vector3"
		and isFiniteVector3(normalValue)
		and normalValue.Magnitude > 0
	then
		normal = normalValue
	end

	local damageValue = rawContext.Damage
	local damage: number? = nil
	if typeof(damageValue) == "number" and isFiniteNumber(damageValue) and damageValue >= 0 then
		damage = damageValue
	end

	local weaponIdValue = rawContext.WeaponId
	local weaponId: WeaponId? = nil
	if typeof(weaponIdValue) == "string"
		and WeaponConfig.Weapons[weaponIdValue :: WeaponId] ~= nil
	then
		weaponId = weaponIdValue :: WeaponId
	end

	return {
		Player = player,
		Position = readModelPosition(enemy, rawContext.Position),
		Normal = normal,
		EnemyId = readEnemyId(enemy),
		Damage = damage,
		WeaponId = weaponId,
	}
end

local function ensurePresentationFolder(): Folder?
	local presentationFolder = PresentationFolder
	if presentationFolder ~= nil and presentationFolder.Parent ~= nil then
		local effectsFolder = EffectsFolder
		if presentationFolder.Name == PRESENTATION_FOLDER_NAME
			and effectsFolder ~= nil
			and presentationFolder.Parent == effectsFolder
			and effectsFolder.Name == EFFECTS_FOLDER_NAME
			and effectsFolder.Parent == Workspace
		then
			return presentationFolder
		end

		warnOnce("PresentationFolderMoved", "The destruction presentation Folder changed unexpectedly; world FX was skipped.")
		return nil
	end
	if presentationFolder ~= nil and CreatedPresentationFolder == presentationFolder then
		CreatedPresentationFolder = nil
	end
	PresentationFolder = nil

	local effectsFolder = EffectsFolder
	if effectsFolder ~= nil and effectsFolder.Parent == nil then
		if CreatedEffectsFolder == effectsFolder then
			CreatedEffectsFolder = nil
		end
		EffectsFolder = nil
	end

	local effectsInstance = Workspace:FindFirstChild(EFFECTS_FOLDER_NAME)
	if effectsInstance == nil then
		effectsFolder = Instance.new("Folder")
		effectsFolder.Name = EFFECTS_FOLDER_NAME
		effectsFolder.Parent = Workspace
		CreatedEffectsFolder = effectsFolder
	elseif effectsInstance:IsA("Folder") then
		effectsFolder = effectsInstance
	else
		warnOnce("InvalidEffectsFolder", "Workspace.Effects must be a Folder; destruction world FX was skipped.")
		return nil
	end

	local presentationInstance = effectsFolder:FindFirstChild(PRESENTATION_FOLDER_NAME)
	if presentationInstance == nil then
		presentationFolder = Instance.new("Folder")
		presentationFolder.Name = PRESENTATION_FOLDER_NAME
		presentationFolder.Parent = effectsFolder
		CreatedPresentationFolder = presentationFolder
	elseif presentationInstance:IsA("Folder") then
		presentationFolder = presentationInstance
	else
		warnOnce(
			"InvalidPresentationFolder",
			"Workspace.Effects.SpaceFangEnemyDestruction must be a Folder; destruction world FX was skipped."
		)
		return nil
	end

	EffectsFolder = effectsFolder
	PresentationFolder = presentationFolder
	return presentationFolder
end

local function removeWorldFX(part: Part, destroyPart: boolean): ()
	local worldFXRecord = ActiveWorldFX[part]
	if worldFXRecord == nil then
		return
	end

	ActiveWorldFX[part] = nil
	ActiveWorldFXCount -= 1
	if worldFXRecord.DestroyingConnection ~= nil and worldFXRecord.DestroyingConnection.Connected then
		worldFXRecord.DestroyingConnection:Disconnect()
	end
	pcall(function(): ()
		worldFXRecord.Tween:Cancel()
	end)
	if destroyPart then
		pcall(function(): ()
			part:Destroy()
		end)
	end
end

local function cleanupRecord(record: EnemyDestructionRecord): ()
	if ActiveDestructions[record.Enemy] == record then
		ActiveDestructions[record.Enemy] = nil
		ActiveDestructionCount -= 1
	end

	for _, connection in record.Connections do
		if connection.Connected then
			connection:Disconnect()
		end
	end
	table.clear(record.Connections)

	for _, tween in record.Tweens do
		pcall(function(): ()
			tween:Cancel()
		end)
	end
	table.clear(record.Tweens)

	for _, temporaryInstance in record.TemporaryInstances do
		pcall(function(): ()
			temporaryInstance:Destroy()
		end)
	end
	table.clear(record.TemporaryInstances)
end

local function destroyEnemyModel(enemy: Model): ()
	if enemy.Parent == nil then
		return
	end

	local succeeded, failureReason = pcall(function(): ()
		enemy:Destroy()
	end)
	if not succeeded and not DidWarnModelDestroyFailure then
		DidWarnModelDestroyFailure = true
		Log:Warn("Failed to destroy an Enemy Model after its destruction lifetime ended.", failureReason)
	end
end

local function completeDestruction(record: EnemyDestructionRecord): ()
	if record.Completed
		or record.Cancelled
		or record.Generation ~= Generation
		or not IsInitialized
		or ActiveDestructions[record.Enemy] ~= record
	then
		return
	end

	record.Completed = true
	cleanupRecord(record)
	destroyEnemyModel(record.Enemy)
end

local function createTrackedTween(
	record: EnemyDestructionRecord,
	instance: Instance,
	tweenInfo: TweenInfo,
	goals: { [string]: any }
): Tween?
	local tweenSucceeded, tweenValue = pcall(function(): Tween
		return TweenService:Create(instance, tweenInfo, goals)
	end)
	if not tweenSucceeded or typeof(tweenValue) ~= "Instance" or not tweenValue:IsA("Tween") then
		return nil
	end

	local tween = tweenValue
	table.insert(record.Tweens, tween)
	local playSucceeded = pcall(function(): ()
		tween:Play()
	end)
	return if playSucceeded then tween else nil
end

local function startEnemyVisualPresentation(record: EnemyDestructionRecord): ()
	local completionTween: Tween? = nil
	local visualPartCount = 0
	local descendantsSucceeded, descendants = pcall(function(): { Instance }
		return record.Enemy:GetDescendants()
	end)
	if not descendantsSucceeded then
		warnOnce("InvalidEnemyStructure", "An Enemy Model could not be inspected; its destruction continued without visual fade.")
		return
	end

	for _, descendant in descendants do
		if descendant:IsA("BasePart") and descendant.Name ~= HITBOX_NAME then
			visualPartCount += 1
			local originalColor = descendant.Color
			pcall(function(): ()
				descendant.Material = Enum.Material.Neon
				descendant.Color = DESTRUCTION_COLOR
			end)

			createTrackedTween(
				record,
				descendant,
				TweenInfo.new(IMPACT_FLASH_DURATION_SECONDS, Enum.EasingStyle.Linear),
				{ Color = originalColor }
			)
			local tween = createTrackedTween(
				record,
				descendant,
				TweenInfo.new(DESTRUCTION_DELAY_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
				{ Transparency = 1 }
			)
			if completionTween == nil and tween ~= nil then
				completionTween = tween
			end
		end
	end
	if visualPartCount == 0 then
		warnOnce("MissingEnemyVisual", "An Enemy Model had no visual BaseParts; its destruction continued without visual fade.")
	end

	if completionTween ~= nil then
		local completedConnection = completionTween.Completed:Connect(function(): ()
			completeDestruction(record)
		end)
		table.insert(record.Connections, completedConnection)
	end
end

local function createExplosionFX(record: EnemyDestructionRecord): ()
	if ActiveWorldFXCount >= MAX_ACTIVE_DESTRUCTION_FX then
		return
	end
	local position = record.Context.Position
	if position == nil then
		return
	end

	local presentationFolder = ensurePresentationFolder()
	if presentationFolder == nil then
		return
	end

	local explosionPart = Instance.new("Part")
	explosionPart.Name = "EnemyDestructionFX"
	explosionPart.Shape = Enum.PartType.Ball
	explosionPart.Anchored = true
	explosionPart.CanCollide = false
	explosionPart.CanTouch = false
	explosionPart.CanQuery = false
	explosionPart.CastShadow = false
	explosionPart.Massless = true
	explosionPart.Material = Enum.Material.Neon
	explosionPart.Color = DESTRUCTION_COLOR
	explosionPart.Transparency = 0.15
	explosionPart.Size = EXPLOSION_START_SIZE
	explosionPart.CFrame = CFrame.new(position)
	explosionPart.Parent = presentationFolder

	local tween = createTrackedTween(
		record,
		explosionPart,
		TweenInfo.new(EXPLOSION_TWEEN_DURATION_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{
			Size = EXPLOSION_END_SIZE,
			Transparency = 1,
		}
	)
	if tween == nil then
		explosionPart:Destroy()
		return
	end

	local worldFXRecord: WorldFXRecord = {
		Part = explosionPart,
		Tween = tween,
		DestroyingConnection = nil,
	}
	ActiveWorldFX[explosionPart] = worldFXRecord
	ActiveWorldFXCount += 1
	worldFXRecord.DestroyingConnection = explosionPart.Destroying:Connect(function(): ()
		removeWorldFX(explosionPart, false)
	end)

	pcall(Debris.AddItem, Debris, explosionPart, EXPLOSION_LIFETIME_SECONDS)
	task.delay(EXPLOSION_LIFETIME_SECONDS, function(): ()
		removeWorldFX(explosionPart, true)
	end)
end

local function disableEnemyParts(enemy: Model): ()
	local succeeded, failureReason = pcall(function(): ()
		for _, descendant in enemy:GetDescendants() do
			if descendant:IsA("BasePart") then
				descendant.CanQuery = false
				descendant.CanTouch = false
				descendant.CanCollide = false
			end
		end
	end)
	if not succeeded and not DidWarnPartDisableFailure then
		DidWarnPartDisableFailure = true
		Log:Warn("Failed to disable one or more destroyed Enemy BaseParts.", failureReason)
	end
end

local function removeEnemyTag(enemy: Model): ()
	local tagRemovalSucceeded, tagRemovalFailure = pcall(
		CollectionService.RemoveTag,
		CollectionService,
		enemy,
		ENEMY_TAG
	)
	if not tagRemovalSucceeded and not DidWarnTagRemovalFailure then
		DidWarnTagRemovalFailure = true
		Log:Warn("Failed to remove the Enemy tag from a destroyed Enemy.", tagRemovalFailure)
	end
end

local function beginDestruction(record: EnemyDestructionRecord): ()
	local enemy = record.Enemy

	local destroyingConnection = enemy.Destroying:Connect(function(): ()
		if record.Completed then
			return
		end

		record.Completed = true
		cleanupRecord(record)
	end)
	table.insert(record.Connections, destroyingConnection)

	removeEnemyTag(enemy)
	disableEnemyParts(enemy)
	local visualSucceeded, visualFailure = pcall(startEnemyVisualPresentation, record)
	if not visualSucceeded then
		warnOnce("EnemyVisualFailure", "Enemy visual destruction presentation failed; finalization will continue.", visualFailure)
	end
	local fxSucceeded, fxFailure = pcall(createExplosionFX, record)
	if not fxSucceeded then
		warnOnce("WorldFXFailure", "Enemy destruction world FX failed; finalization will continue.", fxFailure)
	end

	task.delay(DESTRUCTION_DELAY_SECONDS, function(): ()
		completeDestruction(record)
	end)
end

local function awardEnemyDefeat(record: EnemyDestructionRecord): ()
	local player = record.Context.Player
	if player == nil then
		return
	end

	local awardSucceeded, awardResult = pcall(
		ScoreService.RecordEnemyDefeat,
		player,
		record.Enemy,
		{
			EnemyId = record.Context.EnemyId,
		}
	)
	if not awardSucceeded then
		if not DidWarnScoreAwardFailure then
			DidWarnScoreAwardFailure = true
			Log:Warn("ScoreService.RecordEnemyDefeat failed; Enemy destruction will continue.", awardResult)
		end
		return
	end
	if not awardResult.Applied then
		return
	end

	if RunService:IsStudio() then
		Log:Debug(
			"Enemy score awarded.",
			"Player:",
			player.UserId,
			"EnemyId:",
			record.Context.EnemyId,
			"ScoreAdded:",
			awardResult.ScoreAdded,
			"TotalKills:",
			awardResult.TotalKills,
			"TotalScore:",
			awardResult.TotalScore
		)
	end
end

function EnemyDestructionService.Initialize(): ()
	if IsInitialized then
		return
	end

	Generation += 1
	IsInitialized = true
	Log:Info("Initialized.")
end

function EnemyDestructionService.TryDestroyEnemy(
	enemyInstance: unknown,
	contextValue: unknown
): EnemyDestructionResult
	if not IsInitialized then
		return rejected("NOT_INITIALIZED")
	end
	if typeof(enemyInstance) ~= "Instance" or not enemyInstance:IsA("Model") then
		return rejected("INVALID_ENEMY")
	end

	local enemy = enemyInstance
	if ActiveDestructions[enemy] ~= nil then
		return rejected("ALREADY_DESTROYING")
	end
	local destroyedReadSucceeded, destroyedValue = pcall(function(): unknown
		return enemy:GetAttribute(DESTROYED_ATTRIBUTE)
	end)
	if destroyedReadSucceeded and destroyedValue == true then
		return rejected("ALREADY_DESTROYING")
	end
	if enemy.Parent == nil then
		return rejected("ENEMY_UNAVAILABLE")
	end

	local hasTagSucceeded, hasEnemyTag = pcall(CollectionService.HasTag, CollectionService, enemy, ENEMY_TAG)
	if not hasTagSucceeded or not hasEnemyTag then
		return rejected("NOT_ENEMY")
	end

	local healthReadSucceeded, healthValue = pcall(function(): unknown
		return enemy:GetAttribute(HEALTH_ATTRIBUTE)
	end)
	if not healthReadSucceeded
		or typeof(healthValue) ~= "number"
		or not isFiniteNumber(healthValue)
		or healthValue > 0
	then
		return rejected("ENEMY_NOT_DEAD")
	end

	-- Capture every value needed by delayed work before registering the record.
	-- Context fields are advisory and cannot block the authoritative Health <= 0 lifecycle.
	local contextSucceeded, contextValueResolved = pcall(readContext, contextValue, enemy)
	local context: ResolvedDestructionContext
	if contextSucceeded then
		context = contextValueResolved
	else
		warnOnce("InvalidContext", "Enemy destruction context could not be read; generic destruction was used.")
		local fallbackPositionSucceeded, fallbackPosition = pcall(readModelPosition, enemy, nil)
		context = {
			Player = nil,
			Position = if fallbackPositionSucceeded then fallbackPosition else nil,
			Normal = nil,
			EnemyId = nil,
			Damage = nil,
			WeaponId = nil,
		}
	end
	local record: EnemyDestructionRecord = {
		Enemy = enemy,
		Context = context,
		Connections = {},
		Tweens = {},
		TemporaryInstances = {},
		Completed = false,
		Cancelled = false,
		Generation = Generation,
	}

	ActiveDestructions[enemy] = record
	ActiveDestructionCount += 1
	if ActiveDestructionCount > ACTIVE_DESTRUCTION_DIAGNOSTIC_THRESHOLD then
		warnOnce(
			"HighActiveDestructionCount",
			"Enemy destruction concurrency exceeded the diagnostic threshold; all lifecycles will continue.",
			ActiveDestructionCount
		)
	end
	local stateWriteSucceeded, stateWriteFailure = pcall(function(): ()
		enemy:SetAttribute(DESTROYED_ATTRIBUTE, true)
	end)
	if not stateWriteSucceeded then
		cleanupRecord(record)
		if enemy.Parent == nil then
			return accepted()
		end
		if not DidWarnStateWriteFailure then
			DidWarnStateWriteFailure = true
			Log:Warn("Failed to mark an Enemy as destroyed; destruction was skipped.", stateWriteFailure)
		end
		return rejected("STATE_WRITE_FAILED")
	end
	awardEnemyDefeat(record)
	local beginSucceeded, beginFailure = pcall(beginDestruction, record)
	if not beginSucceeded then
		if not DidWarnBeginFailure then
			DidWarnBeginFailure = true
			Log:Warn("Failed to start Enemy destruction presentation; the Enemy will be destroyed immediately.", beginFailure)
		end
		record.Completed = true
		cleanupRecord(record)
		destroyEnemyModel(enemy)
	end
	return accepted()
end

function EnemyDestructionService.Destroy(): ()
	if not IsInitialized then
		return
	end

	Generation += 1
	IsInitialized = false

	local records: { EnemyDestructionRecord } = {}
	for _, record in ActiveDestructions do
		table.insert(records, record)
	end
	for _, record in records do
		record.Cancelled = true
		cleanupRecord(record)
		destroyEnemyModel(record.Enemy)
	end

	local worldFXParts: { Part } = {}
	for part in ActiveWorldFX do
		table.insert(worldFXParts, part)
	end
	for _, part in worldFXParts do
		removeWorldFX(part, true)
	end

	local presentationFolder = PresentationFolder
	if CreatedPresentationFolder == presentationFolder
		and presentationFolder ~= nil
		and presentationFolder.Parent ~= nil
		and #presentationFolder:GetChildren() == 0
	then
		pcall(function(): ()
			presentationFolder:Destroy()
		end)
	end
	local effectsFolder = EffectsFolder
	if CreatedEffectsFolder == effectsFolder
		and effectsFolder ~= nil
		and effectsFolder.Parent ~= nil
		and #effectsFolder:GetChildren() == 0
	then
		pcall(function(): ()
			effectsFolder:Destroy()
		end)
	end

	ActiveDestructions = {}
	ActiveDestructionCount = 0
	ActiveWorldFX = {}
	ActiveWorldFXCount = 0
	EffectsFolder = nil
	PresentationFolder = nil
	CreatedEffectsFolder = nil
	CreatedPresentationFolder = nil
	WarnedReasons = {}
	DidWarnStateWriteFailure = false
	DidWarnBeginFailure = false
	DidWarnTagRemovalFailure = false
	DidWarnPartDisableFailure = false
	DidWarnModelDestroyFailure = false
	DidWarnScoreAwardFailure = false
end

return EnemyDestructionService
