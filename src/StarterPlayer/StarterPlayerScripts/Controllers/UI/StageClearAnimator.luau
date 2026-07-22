--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Logger = require(ReplicatedStorage.Modules.Logger)

local Log = Logger.new("StageClearAnimator")
local ANIMATION_DURATION_SECONDS = 0.65

local StageClearAnimator = {}

local Label: TextLabel? = nil
local ActiveTween: Tween? = nil
local CompletedConnection: RBXScriptConnection? = nil
local Generation = 0
local IsPlaying = false

local function disconnectCompleted(): ()
	if CompletedConnection ~= nil then
		CompletedConnection:Disconnect()
		CompletedConnection = nil
	end
end

function StageClearAnimator.Initialize(label: TextLabel): boolean
	StageClearAnimator.Destroy()
	if typeof(label) ~= "Instance" or not label:IsA("TextLabel") or label.Parent == nil then
		return false
	end
	Label = label
	return true
end

function StageClearAnimator.Play(onFinished: () -> ()): boolean
	local label = Label
	if IsPlaying or label == nil or label.Parent == nil then
		return false
	end

	Generation += 1
	local generation = Generation
	IsPlaying = true
	label.Visible = true
	label.TextTransparency = 1
	label.TextStrokeTransparency = 1
	label.Position = UDim2.fromOffset(0, 10)

	local succeeded, tweenValue = pcall(function(): Tween
		return TweenService:Create(
			label,
			TweenInfo.new(ANIMATION_DURATION_SECONDS, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
			{
				TextTransparency = 0,
				TextStrokeTransparency = 0.6,
				Position = UDim2.fromOffset(0, 0),
			}
		)
	end)
	if not succeeded then
		IsPlaying = false
		label.TextTransparency = 0
		Log:Warn("Stage Clear animation could not start.")
		onFinished()
		return true
	end

	local tween = tweenValue
	ActiveTween = tween
	CompletedConnection = tween.Completed:Connect(function(): ()
		if generation ~= Generation then
			return
		end
		disconnectCompleted()
		ActiveTween = nil
		IsPlaying = false
		onFinished()
	end)
	tween:Play()
	return true
end

function StageClearAnimator.Cancel(): ()
	Generation += 1
	disconnectCompleted()
	if ActiveTween ~= nil then
		ActiveTween:Cancel()
		ActiveTween = nil
	end
	IsPlaying = false
	local label = Label
	if label ~= nil and label.Parent ~= nil then
		label.Visible = false
		label.TextTransparency = 1
	end
end

function StageClearAnimator.Destroy(): ()
	StageClearAnimator.Cancel()
	Label = nil
end

return StageClearAnimator
