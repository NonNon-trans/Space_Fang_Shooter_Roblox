--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Logger = require(ReplicatedStorage.Modules.Logger)
local SharedTypes = require(ReplicatedStorage.Modules.SharedTypes)

type ResultPresentationData = SharedTypes.ResultPresentationData

local Log = Logger.new("ResultView")

local SCREEN_GUI_NAME = "ResultPresentationUI"
local ResultView = {}

local CurrentPlayerGui: PlayerGui? = nil
local ScreenGuiInstance: ScreenGui? = nil
local RootFrame: Frame? = nil
local StageLabel: TextLabel? = nil
local ScoreLabel: TextLabel? = nil
local KillsLabel: TextLabel? = nil
local ResultLabel: TextLabel? = nil
local StageClearLabel: TextLabel? = nil
local RewardContainer: Frame? = nil
local CreatedScreenGui: ScreenGui? = nil
local IsInitialized = false

local function addCorner(parent: Instance, radius: number): ()
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radius)
	corner.Parent = parent
end

local function addTextConstraint(parent: TextLabel, minimum: number, maximum: number): ()
	local constraint = Instance.new("UITextSizeConstraint")
	constraint.MinTextSize = minimum
	constraint.MaxTextSize = maximum
	constraint.Parent = parent
end

local function createLabel(name: string, text: string, color: Color3): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.BackgroundTransparency = 1
	label.BorderSizePixel = 0
	label.Font = Enum.Font.GothamBold
	label.Text = text
	label.TextColor3 = color
	label.TextScaled = true
	label.TextWrapped = false
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Center
	addTextConstraint(label, 14, 28)
	return label
end

local function clearReferences(): ()
	ScreenGuiInstance = nil
	RootFrame = nil
	StageLabel = nil
	ScoreLabel = nil
	KillsLabel = nil
	ResultLabel = nil
	StageClearLabel = nil
	RewardContainer = nil
	CreatedScreenGui = nil
end

local function isReady(): boolean
	local playerGui = CurrentPlayerGui
	local screenGui = ScreenGuiInstance
	return IsInitialized
		and playerGui ~= nil
		and playerGui.Parent ~= nil
		and screenGui ~= nil
		and screenGui.Parent == playerGui
		and RootFrame ~= nil
		and RootFrame.Parent ~= nil
		and StageLabel ~= nil
		and ScoreLabel ~= nil
		and KillsLabel ~= nil
		and ResultLabel ~= nil
		and StageClearLabel ~= nil
		and RewardContainer ~= nil
end

local function createView(playerGui: PlayerGui): ()
	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = SCREEN_GUI_NAME
	screenGui.DisplayOrder = 100
	screenGui.IgnoreGuiInset = true
	screenGui.ResetOnSpawn = false
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screenGui.Enabled = false

	local backdrop = Instance.new("Frame")
	backdrop.Name = "Backdrop"
	backdrop.Size = UDim2.fromScale(1, 1)
	backdrop.BackgroundColor3 = Color3.fromRGB(2, 8, 18)
	backdrop.BackgroundTransparency = 0.18
	backdrop.BorderSizePixel = 0
	backdrop.Parent = screenGui

	local card = Instance.new("Frame")
	card.Name = "ResultCard"
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.fromScale(0.5, 0.53)
	card.Size = UDim2.new(0.86, 0, 0.72, 0)
	card.BackgroundColor3 = Color3.fromRGB(8, 20, 39)
	card.BackgroundTransparency = 0.05
	card.BorderSizePixel = 0
	card.Parent = backdrop
	addCorner(card, 16)

	local sizeConstraint = Instance.new("UISizeConstraint")
	sizeConstraint.MinSize = Vector2.new(300, 420)
	sizeConstraint.MaxSize = Vector2.new(720, 540)
	sizeConstraint.Parent = card

	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(74, 191, 255)
	stroke.Transparency = 0.22
	stroke.Thickness = 2
	stroke.Parent = card

	local gradient = Instance.new("UIGradient")
	gradient.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(15, 48, 78)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(7, 17, 34)),
	})
	gradient.Rotation = 90
	gradient.Parent = card

	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, 24)
	padding.PaddingBottom = UDim.new(0, 24)
	padding.PaddingLeft = UDim.new(0, 28)
	padding.PaddingRight = UDim.new(0, 28)
	padding.Parent = card

	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Vertical
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 10)
	layout.Parent = card

	local title = createLabel("Title", "MISSION RESULT", Color3.fromRGB(106, 213, 255))
	title.LayoutOrder = 1
	title.Size = UDim2.new(1, 0, 0, 54)
	title.TextXAlignment = Enum.TextXAlignment.Center
	addTextConstraint(title, 24, 42)
	title.Parent = card

	local resultLabel = createLabel("ResultLabel", "CLEAR", Color3.fromRGB(255, 224, 103))
	resultLabel.LayoutOrder = 2
	resultLabel.Size = UDim2.new(1, 0, 0, 48)
	resultLabel.TextXAlignment = Enum.TextXAlignment.Center
	addTextConstraint(resultLabel, 24, 38)
	resultLabel.Parent = card

	local stats = Instance.new("Frame")
	stats.Name = "Stats"
	stats.LayoutOrder = 3
	stats.Size = UDim2.new(1, 0, 0, 132)
	stats.BackgroundColor3 = Color3.fromRGB(4, 13, 27)
	stats.BackgroundTransparency = 0.25
	stats.BorderSizePixel = 0
	stats.Parent = card
	addCorner(stats, 10)

	local statsPadding = Instance.new("UIPadding")
	statsPadding.PaddingTop = UDim.new(0, 8)
	statsPadding.PaddingBottom = UDim.new(0, 8)
	statsPadding.PaddingLeft = UDim.new(0, 18)
	statsPadding.PaddingRight = UDim.new(0, 18)
	statsPadding.Parent = stats

	local statsLayout = Instance.new("UIListLayout")
	statsLayout.SortOrder = Enum.SortOrder.LayoutOrder
	statsLayout.Padding = UDim.new(0, 2)
	statsLayout.Parent = stats

	local stageLabel = createLabel("StageLabel", "STAGE  --", Color3.fromRGB(225, 240, 255))
	stageLabel.LayoutOrder = 1
	stageLabel.Size = UDim2.new(1, 0, 0, 36)
	stageLabel.Parent = stats
	local scoreLabel = createLabel("ScoreLabel", "SCORE  0", Color3.fromRGB(255, 222, 113))
	scoreLabel.LayoutOrder = 2
	scoreLabel.Size = UDim2.new(1, 0, 0, 36)
	scoreLabel.Parent = stats
	local killsLabel = createLabel("KillsLabel", "KILLS  0", Color3.fromRGB(225, 240, 255))
	killsLabel.LayoutOrder = 3
	killsLabel.Size = UDim2.new(1, 0, 0, 36)
	killsLabel.Parent = stats

	local rewardContainer = Instance.new("Frame")
	rewardContainer.Name = "RewardContainer"
	rewardContainer.LayoutOrder = 4
	rewardContainer.Size = UDim2.new(1, 0, 0, 70)
	rewardContainer.BackgroundTransparency = 1
	rewardContainer.BorderSizePixel = 0
	rewardContainer.Visible = false
	rewardContainer.Parent = card

	local stageClearLabel = createLabel("StageClearLabel", "STAGE CLEAR", Color3.fromRGB(255, 232, 119))
	stageClearLabel.LayoutOrder = 5
	stageClearLabel.Size = UDim2.new(1, 0, 0, 64)
	stageClearLabel.TextXAlignment = Enum.TextXAlignment.Center
	stageClearLabel.TextTransparency = 1
	stageClearLabel.Visible = false
	addTextConstraint(stageClearLabel, 28, 48)
	stageClearLabel.Parent = card

	ScreenGuiInstance = screenGui
	RootFrame = card
	StageLabel = stageLabel
	ScoreLabel = scoreLabel
	KillsLabel = killsLabel
	ResultLabel = resultLabel
	StageClearLabel = stageClearLabel
	RewardContainer = rewardContainer
	CreatedScreenGui = screenGui
	screenGui.Parent = playerGui
end

function ResultView.Initialize(playerGui: PlayerGui): boolean
	if typeof(playerGui) ~= "Instance" or not playerGui:IsA("PlayerGui") or playerGui.Parent == nil then
		return false
	end
	if IsInitialized and CurrentPlayerGui == playerGui and isReady() then
		return true
	end

	ResultView.Destroy()
	CurrentPlayerGui = playerGui
	IsInitialized = true

	local existing = playerGui:FindFirstChild(SCREEN_GUI_NAME)
	if existing ~= nil then
		if not existing:IsA("ScreenGui") then
			Log:Warn("UI was not generated because an incompatible ResultPresentationUI exists.")
			return false
		end
		-- Never mutate an unknown, same-name UI hierarchy.
		Log:Warn("UI was not generated because ResultPresentationUI is not owned by this controller.")
		return false
	end

	local succeeded, failure = pcall(createView, playerGui)
	if not succeeded then
		Log:Error("Result UI generation failed.", failure)
		ResultView.Destroy()
		return false
	end
	return isReady()
end

function ResultView.Show(resultData: ResultPresentationData): boolean
	if not isReady() then
		Log:Warn("Result UI is unavailable.")
		return false
	end

	local stageLabel = StageLabel :: TextLabel
	local scoreLabel = ScoreLabel :: TextLabel
	local killsLabel = KillsLabel :: TextLabel
	local resultLabel = ResultLabel :: TextLabel
	local stageClearLabel = StageClearLabel :: TextLabel
	local screenGui = ScreenGuiInstance :: ScreenGui
	stageLabel.Text = `STAGE  {resultData.Stage}`
	scoreLabel.Text = `SCORE  {string.format("%.0f", resultData.Score or 0)}`
	killsLabel.Text = `KILLS  {string.format("%.0f", resultData.Kills or 0)}`
	resultLabel.Text = string.upper(resultData.Result)
	stageClearLabel.Visible = false
	stageClearLabel.TextTransparency = 1
	screenGui.Enabled = true
	return true
end

function ResultView.Hide(): ()
	local screenGui = ScreenGuiInstance
	if screenGui ~= nil and screenGui.Parent ~= nil then
		screenGui.Enabled = false
	end
end

function ResultView.GetRewardContainer(): Frame?
	return if isReady() then RewardContainer else nil
end

function ResultView.GetStageClearLabel(): TextLabel?
	return if isReady() then StageClearLabel else nil
end

function ResultView.Destroy(): ()
	local screenGui = CreatedScreenGui
	if screenGui ~= nil and screenGui.Parent ~= nil then
		screenGui:Destroy()
	end
	clearReferences()
	CurrentPlayerGui = nil
	IsInitialized = false
end

return ResultView
