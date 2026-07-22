--!strict

local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Modules = ReplicatedStorage.Modules

local Logger = require(Modules.Logger)
local RemoteRegistry = require(Modules.RemoteRegistry)
local SharedTypes = require(Modules.SharedTypes)

type HitFeedbackPayload = SharedTypes.HitFeedbackPayload
type ImpactRecord = {
	Tween: Tween,
	CompletedConnection: RBXScriptConnection?,
	DestroyingConnection: RBXScriptConnection?,
}
type HighlightRecord = {
	Highlight: Highlight,
	Tween: Tween,
	CompletedConnection: RBXScriptConnection?,
	DestroyingConnection: RBXScriptConnection?,
	Token: number,
}

local EFFECTS_FOLDER_NAME = "Effects"
local PRESENTATION_FOLDER_NAME = "SpaceFangHitFeedback"
local FLASH_DURATION_SECONDS = 0.12
local FLASH_START_SIZE = Vector3.new(0.8, 0.8, 0.8)
local FLASH_END_SIZE = Vector3.new(0.05, 0.05, 0.05)
local HIGHLIGHT_DURATION_SECONDS = 0.1
local HIGHLIGHT_FILL_TRANSPARENCY = 0.45
local MAX_ACTIVE_IMPACT_FX = 64
local CLEANUP_MARGIN_SECONDS = 0.1
local NORMAL_EPSILON = 1e-4

local Log = Logger.new("HitFeedbackPresentation")

local HitFeedbackPresentation = {}

local ActiveImpacts: { [Part]: ImpactRecord } = {}
local ActiveImpactCount = 0
local ActiveHighlights: { [Model]: HighlightRecord } = {}
local EffectsFolder: Folder? = nil
local PresentationFolder: Folder? = nil
local CreatedEffectsFolder: Folder? = nil
local CreatedPresentationFolder: Folder? = nil
local RemoteConnection: RBXScriptConnection? = nil
local IsInitialized = false

local function isFinitePositive(value: number): boolean
	return value == value and value > 0 and value < math.huge
end

local function isFiniteVector3(value: Vector3): boolean
	return value.X == value.X
		and value.X > -math.huge
		and value.X < math.huge
		and value.Y == value.Y
		and value.Y > -math.huge
		and value.Y < math.huge
		and value.Z == value.Z
		and value.Z > -math.huge
		and value.Z < math.huge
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

		return nil
	end
	if presentationFolder ~= nil and CreatedPresentationFolder == presentationFolder then
		CreatedPresentationFolder = nil
	end
	PresentationFolder = nil

	local cachedEffectsFolder = EffectsFolder
	if cachedEffectsFolder ~= nil and cachedEffectsFolder.Parent == nil then
		if CreatedEffectsFolder == cachedEffectsFolder then
			CreatedEffectsFolder = nil
		end
		EffectsFolder = nil
	end

	local effectsInstance = Workspace:FindFirstChild(EFFECTS_FOLDER_NAME)
	local effectsFolder: Folder
	if effectsInstance == nil then
		effectsFolder = Instance.new("Folder")
		effectsFolder.Name = EFFECTS_FOLDER_NAME
		effectsFolder.Parent = Workspace
		CreatedEffectsFolder = effectsFolder
	elseif effectsInstance:IsA("Folder") then
		effectsFolder = effectsInstance
	else
		return nil
	end

	local existingPresentation = effectsFolder:FindFirstChild(PRESENTATION_FOLDER_NAME)
	if existingPresentation ~= nil then
		if not existingPresentation:IsA("Folder") then
			return nil
		end
		presentationFolder = existingPresentation
	else
		presentationFolder = Instance.new("Folder")
		presentationFolder.Name = PRESENTATION_FOLDER_NAME
		presentationFolder.Parent = effectsFolder
		CreatedPresentationFolder = presentationFolder
	end

	EffectsFolder = effectsFolder
	PresentationFolder = presentationFolder
	return presentationFolder
end

local function removeImpact(part: Part, destroyPart: boolean): ()
	local record = ActiveImpacts[part]
	if record == nil then
		return
	end

	ActiveImpacts[part] = nil
	ActiveImpactCount -= 1
	if record.CompletedConnection ~= nil then
		record.CompletedConnection:Disconnect()
	end
	if record.DestroyingConnection ~= nil then
		record.DestroyingConnection:Disconnect()
	end
	if destroyPart then
		part:Destroy()
	end
end

local function showImpact(position: Vector3, normal: Vector3): ()
	if ActiveImpactCount >= MAX_ACTIVE_IMPACT_FX then
		return
	end

	local folder = ensurePresentationFolder()
	if folder == nil then
		return
	end

	local flash = Instance.new("Part")
	flash.Name = "VulcanImpactFlash"
	flash.Shape = Enum.PartType.Ball
	flash.Size = FLASH_START_SIZE
	flash.Material = Enum.Material.Neon
	flash.Color = Color3.fromRGB(255, 225, 120)
	flash.Transparency = 0.05
	flash.Anchored = true
	flash.CanCollide = false
	flash.CanTouch = false
	flash.CanQuery = false
	flash.CastShadow = false
	flash.Massless = true
	flash.CFrame = CFrame.lookAt(position + normal * 0.05, position + normal)
	flash.Parent = folder

	local tweenSucceeded, tweenValue = pcall(function(): Tween
		return TweenService:Create(
			flash,
			TweenInfo.new(FLASH_DURATION_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{
				Size = FLASH_END_SIZE,
				Transparency = 1,
			}
		)
	end)
	if not tweenSucceeded or typeof(tweenValue) ~= "Instance" or not tweenValue:IsA("Tween") then
		flash:Destroy()
		return
	end

	local tween = tweenValue
	local record: ImpactRecord = {
		Tween = tween,
		CompletedConnection = nil,
		DestroyingConnection = nil,
	}
	ActiveImpacts[flash] = record
	ActiveImpactCount += 1
	record.CompletedConnection = tween.Completed:Connect(function(): ()
		removeImpact(flash, true)
	end)
	record.DestroyingConnection = flash.Destroying:Connect(function(): ()
		removeImpact(flash, false)
	end)

	tween:Play()
	pcall(Debris.AddItem, Debris, flash, FLASH_DURATION_SECONDS + CLEANUP_MARGIN_SECONDS)
end

local function removeHighlight(target: Model, token: number, destroyHighlight: boolean): ()
	local record = ActiveHighlights[target]
	if record == nil or record.Token ~= token then
		return
	end

	ActiveHighlights[target] = nil
	if record.CompletedConnection ~= nil then
		record.CompletedConnection:Disconnect()
	end
	if record.DestroyingConnection ~= nil then
		record.DestroyingConnection:Disconnect()
	end
	if destroyHighlight then
		pcall(function(): ()
			record.Highlight:Destroy()
		end)
	end
end

local function showTargetReaction(target: Model): ()
	if target.Parent == nil then
		return
	end

	local folder = ensurePresentationFolder()
	if folder == nil then
		return
	end

	local record = ActiveHighlights[target]
	local highlight: Highlight
	local token = 1
	if record ~= nil and record.Highlight.Parent ~= nil then
		if record.CompletedConnection ~= nil then
			record.CompletedConnection:Disconnect()
		end
		if record.DestroyingConnection ~= nil then
			record.DestroyingConnection:Disconnect()
		end
		record.Tween:Cancel()
		highlight = record.Highlight
		token = record.Token + 1
	else
		if record ~= nil then
			if record.CompletedConnection ~= nil then
				record.CompletedConnection:Disconnect()
			end
			if record.DestroyingConnection ~= nil then
				record.DestroyingConnection:Disconnect()
			end
			record.Tween:Cancel()
			ActiveHighlights[target] = nil
			token = record.Token + 1
		end
		highlight = Instance.new("Highlight")
		highlight.Name = "HitReaction"
		highlight.Adornee = target
		highlight.DepthMode = Enum.HighlightDepthMode.Occluded
		highlight.FillColor = Color3.fromRGB(255, 245, 175)
		highlight.OutlineTransparency = 1
		highlight.Parent = folder
	end

	highlight.FillTransparency = HIGHLIGHT_FILL_TRANSPARENCY
	local tweenSucceeded, tweenValue = pcall(function(): Tween
		return TweenService:Create(
			highlight,
			TweenInfo.new(HIGHLIGHT_DURATION_SECONDS, Enum.EasingStyle.Linear),
			{ FillTransparency = 1 }
		)
	end)
	if not tweenSucceeded or typeof(tweenValue) ~= "Instance" or not tweenValue:IsA("Tween") then
		highlight:Destroy()
		ActiveHighlights[target] = nil
		return
	end

	local tween = tweenValue
	local nextRecord: HighlightRecord = {
		Highlight = highlight,
		Tween = tween,
		CompletedConnection = nil,
		DestroyingConnection = nil,
		Token = token,
	}
	ActiveHighlights[target] = nextRecord
	nextRecord.CompletedConnection = tween.Completed:Connect(function(): ()
		removeHighlight(target, token, true)
	end)
	nextRecord.DestroyingConnection = highlight.Destroying:Connect(function(): ()
		removeHighlight(target, token, false)
	end)
	tween:Play()
end

local function parsePayload(payloadValue: unknown): HitFeedbackPayload?
	if typeof(payloadValue) ~= "table" then
		return nil
	end

	local payload = payloadValue :: any
	if typeof(payload.Position) ~= "Vector3"
		or not isFiniteVector3(payload.Position)
		or typeof(payload.Normal) ~= "Vector3"
		or not isFiniteVector3(payload.Normal)
		or typeof(payload.Damage) ~= "number"
		or not isFinitePositive(payload.Damage)
		or typeof(payload.Killed) ~= "boolean"
		or (payload.EnemyId ~= nil and typeof(payload.EnemyId) ~= "string")
	then
		return nil
	end

	local target: Model? = nil
	if payload.Target ~= nil then
		if typeof(payload.Target) ~= "Instance" or not payload.Target:IsA("Model") then
			return nil
		end
		target = payload.Target
	end

	local normal = payload.Normal :: Vector3
	if not isFinitePositive(normal.Magnitude) or normal.Magnitude < NORMAL_EPSILON then
		normal = Vector3.yAxis
	else
		normal = normal.Unit
	end

	return {
		Position = payload.Position,
		Normal = normal,
		Damage = payload.Damage,
		Killed = payload.Killed,
		EnemyId = payload.EnemyId,
		Target = target,
	}
end

local function onHitFeedback(payloadValue: unknown): ()
	local payload = parsePayload(payloadValue)
	if payload == nil then
		return
	end

	showImpact(payload.Position, payload.Normal)
	local target = payload.Target
	if target ~= nil and target.Parent ~= nil then
		showTargetReaction(target)
	end
end

function HitFeedbackPresentation.Initialize(): ()
	if IsInitialized then
		return
	end

	local remoteSucceeded, remoteValue = pcall(RemoteRegistry.GetRemote, RemoteRegistry.Names.HitFeedback)
	if not remoteSucceeded or typeof(remoteValue) ~= "Instance" or not remoteValue:IsA("RemoteEvent") then
		Log:Warn("HitFeedback RemoteEvent was unavailable; hit feedback was not initialized.")
		return
	end

	RemoteConnection = remoteValue.OnClientEvent:Connect(onHitFeedback)
	IsInitialized = true
	Log:Debug("Initialized.")
end

function HitFeedbackPresentation.Destroy(): ()
	if RemoteConnection ~= nil then
		RemoteConnection:Disconnect()
		RemoteConnection = nil
	end

	local impacts: { Part } = {}
	for part in ActiveImpacts do
		table.insert(impacts, part)
	end
	for _, part in impacts do
		local record = ActiveImpacts[part]
		if record ~= nil then
			removeImpact(part, false)
			record.Tween:Cancel()
			part:Destroy()
		end
	end

	for target, record in ActiveHighlights do
		if record.CompletedConnection ~= nil then
			record.CompletedConnection:Disconnect()
		end
		if record.DestroyingConnection ~= nil then
			record.DestroyingConnection:Disconnect()
		end
		record.Tween:Cancel()
		record.Highlight:Destroy()
		ActiveHighlights[target] = nil
	end

	local presentationFolder = PresentationFolder
	if CreatedPresentationFolder == presentationFolder
		and presentationFolder ~= nil
		and presentationFolder.Parent ~= nil
		and #presentationFolder:GetChildren() == 0
	then
		presentationFolder:Destroy()
	end
	local effectsFolder = EffectsFolder
	if CreatedEffectsFolder == effectsFolder
		and effectsFolder ~= nil
		and effectsFolder.Parent ~= nil
		and #effectsFolder:GetChildren() == 0
	then
		effectsFolder:Destroy()
	end

	ActiveImpacts = {}
	ActiveImpactCount = 0
	ActiveHighlights = {}
	EffectsFolder = nil
	PresentationFolder = nil
	CreatedEffectsFolder = nil
	CreatedPresentationFolder = nil
	IsInitialized = false
end

return HitFeedbackPresentation
