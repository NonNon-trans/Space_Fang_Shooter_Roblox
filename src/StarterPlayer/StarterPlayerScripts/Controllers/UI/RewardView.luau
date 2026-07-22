--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Logger = require(ReplicatedStorage.Modules.Logger)
local SharedTypes = require(ReplicatedStorage.Modules.SharedTypes)

type RewardData = SharedTypes.RewardData

local Log = Logger.new("RewardView")
local ANIMATION_DURATION_SECONDS = 0.35

local RewardView = {}

local Container: Frame? = nil
local RewardLabel: TextLabel? = nil
local ActiveTween: Tween? = nil
local CompletedConnection: RBXScriptConnection? = nil
local Generation = 0

local function disconnectCompleted(): ()
	if CompletedConnection ~= nil then
		CompletedConnection:Disconnect()
		CompletedConnection = nil
	end
end

local function buildText(rewardData: RewardData): string?
	local parts: { string } = {}
	local label = rewardData.Label
	if typeof(label) == "string" and label ~= "" then
		table.insert(parts, label)
	end
	local amount = rewardData.Amount
	if typeof(amount) == "number" and amount == amount and amount >= 0 and amount < math.huge then
		table.insert(parts, `+{string.format("%.0f", amount)}`)
	end
	local items = rewardData.Items
	if typeof(items) == "table" then
		for _, item in items do
			if typeof(item) == "string" and item ~= "" then
				table.insert(parts, item)
			end
		end
	end
	return if #parts > 0 then `REWARD  {table.concat(parts, "  •  ")}` else nil
end

function RewardView.Initialize(container: Frame): boolean
	RewardView.Destroy()
	if typeof(container) ~= "Instance" or not container:IsA("Frame") or container.Parent == nil then
		return false
	end

	local label = Instance.new("TextLabel")
	label.Name = "RewardLabel"
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.Position = UDim2.fromScale(0.5, 0.58)
	label.Size = UDim2.new(1, 0, 0, 54)
	label.BackgroundColor3 = Color3.fromRGB(38, 80, 107)
	label.BackgroundTransparency = 0.35
	label.BorderSizePixel = 0
	label.Font = Enum.Font.GothamBold
	label.TextColor3 = Color3.fromRGB(153, 238, 255)
	label.TextScaled = true
	label.TextWrapped = true
	label.TextTransparency = 1
	label.Visible = false
	label.Parent = container

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = label
	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0, 12)
	padding.PaddingRight = UDim.new(0, 12)
	padding.Parent = label
	local constraint = Instance.new("UITextSizeConstraint")
	constraint.MinTextSize = 12
	constraint.MaxTextSize = 24
	constraint.Parent = label

	Container = container
	RewardLabel = label
	return true
end

function RewardView.Show(rewardData: RewardData?, onFinished: () -> ()): boolean
	RewardView.Hide()
	local container = Container
	local label = RewardLabel
	if rewardData == nil then
		onFinished()
		return true
	end
	if container == nil or container.Parent == nil or label == nil or label.Parent ~= container then
		Log:Warn("Reward UI is unavailable.")
		onFinished()
		return false
	end

	local text = buildText(rewardData)
	if text == nil then
		onFinished()
		return true
	end

	Generation += 1
	local generation = Generation
	container.Visible = true
	label.Visible = true
	label.Text = text
	label.TextTransparency = 1
	label.Position = UDim2.fromScale(0.5, 0.62)

	local succeeded, tweenValue = pcall(function(): Tween
		return TweenService:Create(
			label,
			TweenInfo.new(ANIMATION_DURATION_SECONDS, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
			{ TextTransparency = 0, Position = UDim2.fromScale(0.5, 0.5) }
		)
	end)
	if not succeeded then
		label.TextTransparency = 0
		onFinished()
		return false
	end

	local tween = tweenValue
	ActiveTween = tween
	CompletedConnection = tween.Completed:Connect(function(): ()
		if generation ~= Generation then
			return
		end
		disconnectCompleted()
		ActiveTween = nil
		onFinished()
	end)
	tween:Play()
	return true
end

function RewardView.Hide(): ()
	Generation += 1
	disconnectCompleted()
	if ActiveTween ~= nil then
		ActiveTween:Cancel()
		ActiveTween = nil
	end
	local container = Container
	if container ~= nil and container.Parent ~= nil then
		container.Visible = false
	end
	local label = RewardLabel
	if label ~= nil and label.Parent ~= nil then
		label.Visible = false
	end
end

function RewardView.Destroy(): ()
	RewardView.Hide()
	local label = RewardLabel
	if label ~= nil and label.Parent ~= nil then
		label:Destroy()
	end
	Container = nil
	RewardLabel = nil
end

return RewardView
