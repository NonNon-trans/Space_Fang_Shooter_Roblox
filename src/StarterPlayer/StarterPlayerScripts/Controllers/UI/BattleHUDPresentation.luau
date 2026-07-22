--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Logger = require(ReplicatedStorage.Modules.Logger)

local Log = Logger.new("BattleHUDPresentation")

local SCREEN_GUI_NAME = "BattleHUD"
local STATUS_PANEL_NAME = "StatusPanel"
local HP_LABEL_NAME = "HPLabel"
local KILLS_LABEL_NAME = "KillsLabel"
local SCORE_LABEL_NAME = "ScoreLabel"

local DEFAULT_HP_TEXT = "HP -- / --"
local DEFAULT_KILLS_TEXT = "KILLS 0"
local DEFAULT_SCORE_TEXT = "SCORE 0"

local BattleHUDPresentation = {}

local CurrentPlayerGui: PlayerGui? = nil
local ScreenGuiInstance: ScreenGui? = nil
local HPLabel: TextLabel? = nil
local KillsLabel: TextLabel? = nil
local ScoreLabel: TextLabel? = nil
local CreatedScreenGui: ScreenGui? = nil
local CurrentHPText = DEFAULT_HP_TEXT
local CurrentKillsText = DEFAULT_KILLS_TEXT
local CurrentScoreText = DEFAULT_SCORE_TEXT
local IsVisible = false
local IsInitialized = false
local DidWarnInvalidExistingHud = false

local function clearHudReferences(): ()
	ScreenGuiInstance = nil
	HPLabel = nil
	KillsLabel = nil
	ScoreLabel = nil
	CreatedScreenGui = nil
end

local function isCurrentHudValid(): boolean
	local playerGui = CurrentPlayerGui
	local screenGui = ScreenGuiInstance
	local hpLabel = HPLabel
	local killsLabel = KillsLabel
	local scoreLabel = ScoreLabel

	return playerGui ~= nil
		and playerGui.Parent ~= nil
		and screenGui ~= nil
		and screenGui.Parent == playerGui
		and hpLabel ~= nil
		and hpLabel.Parent ~= nil
		and killsLabel ~= nil
		and killsLabel.Parent ~= nil
		and scoreLabel ~= nil
		and scoreLabel.Parent ~= nil
end

local function configureLabel(label: TextLabel, name: string, textColor: Color3): ()
	label.Name = name
	label.BackgroundTransparency = 1
	label.BorderSizePixel = 0
	label.Font = Enum.Font.GothamBold
	label.TextColor3 = textColor
	label.TextScaled = true
	label.TextWrapped = false
	label.TextXAlignment = Enum.TextXAlignment.Center
	label.TextYAlignment = Enum.TextYAlignment.Center
	label.Size = UDim2.fromScale(1, 1)
	label.ZIndex = 2

	local textSizeConstraint = Instance.new("UITextSizeConstraint")
	textSizeConstraint.Name = "TextSizeConstraint"
	textSizeConstraint.MinTextSize = 12
	textSizeConstraint.MaxTextSize = 22
	textSizeConstraint.Parent = label
end

local function createHud(playerGui: PlayerGui): ()
	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = SCREEN_GUI_NAME
	screenGui.DisplayOrder = 20
	screenGui.ResetOnSpawn = false
	screenGui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screenGui.Enabled = IsVisible

	local statusPanel = Instance.new("Frame")
	statusPanel.Name = STATUS_PANEL_NAME
	statusPanel.AnchorPoint = Vector2.new(0.5, 0)
	statusPanel.Position = UDim2.new(0.5, 0, 0, 12)
	statusPanel.Size = UDim2.new(1, -32, 0, 58)
	statusPanel.BackgroundColor3 = Color3.fromRGB(9, 19, 34)
	statusPanel.BackgroundTransparency = 0.15
	statusPanel.BorderSizePixel = 0
	statusPanel.Parent = screenGui

	local sizeConstraint = Instance.new("UISizeConstraint")
	sizeConstraint.Name = "SizeConstraint"
	sizeConstraint.MaxSize = Vector2.new(640, 58)
	sizeConstraint.Parent = statusPanel

	local corner = Instance.new("UICorner")
	corner.Name = "Corner"
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = statusPanel

	local stroke = Instance.new("UIStroke")
	stroke.Name = "Stroke"
	stroke.Color = Color3.fromRGB(72, 180, 255)
	stroke.Transparency = 0.35
	stroke.Thickness = 1
	stroke.Parent = statusPanel

	local padding = Instance.new("UIPadding")
	padding.Name = "Padding"
	padding.PaddingTop = UDim.new(0, 7)
	padding.PaddingBottom = UDim.new(0, 7)
	padding.PaddingLeft = UDim.new(0, 8)
	padding.PaddingRight = UDim.new(0, 8)
	padding.Parent = statusPanel

	local grid = Instance.new("UIGridLayout")
	grid.Name = "StatusLayout"
	grid.CellPadding = UDim2.fromOffset(8, 0)
	grid.CellSize = UDim2.new(1 / 3, -6, 1, 0)
	grid.FillDirection = Enum.FillDirection.Horizontal
	grid.FillDirectionMaxCells = 3
	grid.HorizontalAlignment = Enum.HorizontalAlignment.Center
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.VerticalAlignment = Enum.VerticalAlignment.Center
	grid.Parent = statusPanel

	local hpLabel = Instance.new("TextLabel")
	configureLabel(hpLabel, HP_LABEL_NAME, Color3.fromRGB(116, 224, 255))
	hpLabel.LayoutOrder = 1
	hpLabel.Text = CurrentHPText
	hpLabel.Parent = statusPanel

	local killsLabel = Instance.new("TextLabel")
	configureLabel(killsLabel, KILLS_LABEL_NAME, Color3.fromRGB(235, 243, 255))
	killsLabel.LayoutOrder = 2
	killsLabel.Text = CurrentKillsText
	killsLabel.Parent = statusPanel

	local scoreLabel = Instance.new("TextLabel")
	configureLabel(scoreLabel, SCORE_LABEL_NAME, Color3.fromRGB(255, 218, 92))
	scoreLabel.LayoutOrder = 3
	scoreLabel.Text = CurrentScoreText
	scoreLabel.Parent = statusPanel

	ScreenGuiInstance = screenGui
	HPLabel = hpLabel
	KillsLabel = killsLabel
	ScoreLabel = scoreLabel
	CreatedScreenGui = screenGui
	screenGui.Parent = playerGui
end

local function adoptExistingHud(screenGui: ScreenGui): boolean
	local statusPanel = screenGui:FindFirstChild(STATUS_PANEL_NAME)
	if statusPanel == nil or not statusPanel:IsA("Frame") then
		return false
	end

	local hpLabel = statusPanel:FindFirstChild(HP_LABEL_NAME)
	local killsLabel = statusPanel:FindFirstChild(KILLS_LABEL_NAME)
	local scoreLabel = statusPanel:FindFirstChild(SCORE_LABEL_NAME)
	if hpLabel == nil
		or not hpLabel:IsA("TextLabel")
		or killsLabel == nil
		or not killsLabel:IsA("TextLabel")
		or scoreLabel == nil
		or not scoreLabel:IsA("TextLabel")
	then
		return false
	end

	ScreenGuiInstance = screenGui
	HPLabel = hpLabel
	KillsLabel = killsLabel
	ScoreLabel = scoreLabel
	CreatedScreenGui = nil
	screenGui.Enabled = IsVisible
	hpLabel.Text = CurrentHPText
	killsLabel.Text = CurrentKillsText
	scoreLabel.Text = CurrentScoreText
	return true
end

local function findExistingScreenGui(playerGui: PlayerGui): ScreenGui?
	for _, child in playerGui:GetChildren() do
		if child.Name == SCREEN_GUI_NAME and child:IsA("ScreenGui") then
			return child
		end
	end

	return nil
end

local function ensureHud(): boolean
	if not IsInitialized then
		return false
	end
	if isCurrentHudValid() then
		return true
	end

	local invalidOwnedScreenGui = CreatedScreenGui
	if invalidOwnedScreenGui ~= nil and invalidOwnedScreenGui.Parent ~= nil then
		invalidOwnedScreenGui:Destroy()
	end
	clearHudReferences()
	local playerGui = CurrentPlayerGui
	if playerGui == nil or playerGui.Parent == nil then
		return false
	end

	-- Select by both stable name and class so unrelated same-name Instances never block the HUD.
	local existing = findExistingScreenGui(playerGui)
	if existing ~= nil then
		if adoptExistingHud(existing) then
			return true
		end

		if not DidWarnInvalidExistingHud then
			DidWarnInvalidExistingHud = true
			Log:Warn("An incompatible BattleHUD already exists in PlayerGui; HUD creation was skipped.")
		end
		return false
	end

	createHud(playerGui)
	return true
end

function BattleHUDPresentation.Initialize(playerGui: PlayerGui): ()
	if IsInitialized and CurrentPlayerGui == playerGui then
		ensureHud()
		return
	end

	local createdScreenGui = CreatedScreenGui
	if createdScreenGui ~= nil and createdScreenGui.Parent ~= nil then
		createdScreenGui:Destroy()
	end

	clearHudReferences()
	CurrentPlayerGui = playerGui
	IsInitialized = true
	ensureHud()
end

function BattleHUDPresentation.SetVisible(visible: boolean): ()
	IsVisible = visible
	if not ensureHud() then
		return
	end

	local screenGui = ScreenGuiInstance
	if screenGui ~= nil and screenGui.Enabled ~= visible then
		screenGui.Enabled = visible
	end
end

function BattleHUDPresentation.SetHPText(text: string): ()
	if not ensureHud() then
		CurrentHPText = text
		return
	end

	CurrentHPText = text
	local label = HPLabel
	if label ~= nil and label.Text ~= text then
		label.Text = text
	end
end

function BattleHUDPresentation.SetKillsText(text: string): ()
	if not ensureHud() then
		CurrentKillsText = text
		return
	end

	CurrentKillsText = text
	local label = KillsLabel
	if label ~= nil and label.Text ~= text then
		label.Text = text
	end
end

function BattleHUDPresentation.SetScoreText(text: string): ()
	if not ensureHud() then
		CurrentScoreText = text
		return
	end

	CurrentScoreText = text
	local label = ScoreLabel
	if label ~= nil and label.Text ~= text then
		label.Text = text
	end
end

function BattleHUDPresentation.Destroy(): ()
	local createdScreenGui = CreatedScreenGui
	if createdScreenGui ~= nil and createdScreenGui.Parent ~= nil then
		createdScreenGui:Destroy()
	end

	clearHudReferences()
	CurrentPlayerGui = nil
	CurrentHPText = DEFAULT_HP_TEXT
	CurrentKillsText = DEFAULT_KILLS_TEXT
	CurrentScoreText = DEFAULT_SCORE_TEXT
	IsVisible = false
	IsInitialized = false
	DidWarnInvalidExistingHud = false
end

return BattleHUDPresentation
