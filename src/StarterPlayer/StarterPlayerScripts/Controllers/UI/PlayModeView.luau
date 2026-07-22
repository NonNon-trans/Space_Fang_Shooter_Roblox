--!strict

local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local SharedTypes = require(ReplicatedStorage.Modules.SharedTypes)

type PlayModeSelection = SharedTypes.PlayModeSelection

local PlayModeView = {}

local SELECTIONS: { PlayModeSelection } = table.freeze({ "CAMPAIGN", "STAGE_SELECT", "BACK" })
local DISPLAY_NAMES: { [PlayModeSelection]: string } = table.freeze({
	CAMPAIGN = "CAMPAIGN",
	STAGE_SELECT = "STAGE SELECT",
	BACK = "BACK",
})
local SELECTED_COLORS: { [PlayModeSelection]: Color3 } = table.freeze({
	CAMPAIGN = Color3.fromRGB(70, 214, 245),
	STAGE_SELECT = Color3.fromRGB(175, 235, 82),
	BACK = Color3.fromRGB(240, 142, 75),
})
local NORMAL_COLOR = Color3.fromRGB(31, 43, 62)
local NORMAL_TEXT_COLOR = Color3.fromRGB(221, 232, 242)
local TWEEN_INFO = TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local CurrentGui: ScreenGui? = nil
local CurrentPanel: Frame? = nil
local Buttons: { [PlayModeSelection]: TextButton } = {}
local Scales: { [PlayModeSelection]: UIScale } = {}
local PanelTween: Tween? = nil
local SelectionTweens: { Tween } = {}
local IsInitialized = false

local function cancelPanelTween(): ()
	if PanelTween ~= nil then
		PanelTween:Cancel()
		PanelTween = nil
	end
end

local function cancelSelectionTweens(): ()
	for _, tween in SelectionTweens do
		tween:Cancel()
	end
	table.clear(SelectionTweens)
end

local function addCorner(parent: Instance, radius: UDim): ()
	local corner = Instance.new("UICorner")
	corner.CornerRadius = radius
	corner.Parent = parent
end

local function addStroke(parent: Instance, color: Color3, transparency: number): ()
	local stroke = Instance.new("UIStroke")
	stroke.Color = color
	stroke.Transparency = transparency
	stroke.Thickness = 1
	stroke.Parent = parent
end

local function createLabel(parent: Instance, name: string, text: string, size: UDim2, position: UDim2): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.Size = size
	label.Position = position
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.Text = text
	label.TextColor3 = Color3.fromRGB(235, 242, 250)
	label.TextScaled = true
	label.Parent = parent
	return label
end

local function createButton(parent: Instance, selection: PlayModeSelection, order: number): TextButton
	local button = Instance.new("TextButton")
	button.Name = `{selection}Button`
	button.LayoutOrder = order
	button.Size = UDim2.new(1, 0, 0, 64)
	button.BackgroundColor3 = NORMAL_COLOR
	button.AutoButtonColor = false
	button.BorderSizePixel = 0
	button.Font = Enum.Font.GothamBold
	button.Text = DISPLAY_NAMES[selection]
	button.TextColor3 = NORMAL_TEXT_COLOR
	button.TextSize = 22
	button.Selectable = true
	button.SelectionOrder = order
	button.Parent = parent
	addCorner(button, UDim.new(0, 10))
	addStroke(button, Color3.fromRGB(93, 118, 148), 0.35)

	local scale = Instance.new("UIScale")
	scale.Scale = 1
	scale.Parent = button
	Buttons[selection] = button
	Scales[selection] = scale
	return button
end

function PlayModeView.Initialize(playerGui: PlayerGui): boolean
	PlayModeView.Destroy()
	if typeof(playerGui) ~= "Instance" or not playerGui:IsA("PlayerGui") or playerGui.Parent == nil then
		return false
	end

	local existing = playerGui:FindFirstChild("PlayModeSelectionUI")
	if existing ~= nil then
		existing:Destroy()
	end

	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "PlayModeSelectionUI"
	screenGui.DisplayOrder = 82
	screenGui.IgnoreGuiInset = true
	screenGui.ResetOnSpawn = false
	screenGui.Enabled = false
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	local backdrop = Instance.new("Frame")
	backdrop.Name = "Backdrop"
	backdrop.Size = UDim2.fromScale(1, 1)
	backdrop.BackgroundColor3 = Color3.fromRGB(5, 11, 22)
	backdrop.BackgroundTransparency = 0.12
	backdrop.BorderSizePixel = 0
	backdrop.Parent = screenGui

	local panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.fromScale(0.5, 0.5)
	panel.Size = UDim2.new(0.86, 0, 0, 354)
	panel.BackgroundColor3 = Color3.fromRGB(12, 22, 38)
	panel.BackgroundTransparency = 0.05
	panel.BorderSizePixel = 0
	panel.Parent = backdrop
	addCorner(panel, UDim.new(0, 18))
	addStroke(panel, Color3.fromRGB(78, 176, 215), 0.25)

	local sizeConstraint = Instance.new("UISizeConstraint")
	sizeConstraint.MaxSize = Vector2.new(580, 354)
	sizeConstraint.MinSize = Vector2.new(280, 330)
	sizeConstraint.Parent = panel

	createLabel(panel, "Title", "SELECT PLAY MODE", UDim2.new(1, -40, 0, 44), UDim2.new(0, 20, 0, 22))
	local subtitle = createLabel(
		panel,
		"Subtitle",
		"Choose how to begin your sortie",
		UDim2.new(1, -40, 0, 24),
		UDim2.new(0, 20, 0, 70)
	)
	subtitle.Font = Enum.Font.Gotham
	subtitle.TextColor3 = Color3.fromRGB(137, 162, 185)
	subtitle.TextSize = 14
	subtitle.TextScaled = false

	local list = Instance.new("Frame")
	list.Name = "PlayModeList"
	list.Position = UDim2.new(0, 32, 0, 112)
	list.Size = UDim2.new(1, -64, 0, 226)
	list.BackgroundTransparency = 1
	list.Parent = panel

	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Vertical
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 10)
	layout.Parent = list

	for index, selection in SELECTIONS do
		createButton(list, selection, index)
	end
	for index, selection in SELECTIONS do
		local button = Buttons[selection]
		button.NextSelectionUp = Buttons[SELECTIONS[math.max(1, index - 1)]]
		button.NextSelectionDown = Buttons[SELECTIONS[math.min(#SELECTIONS, index + 1)]]
	end

	screenGui.Parent = playerGui
	CurrentGui = screenGui
	CurrentPanel = panel
	IsInitialized = true
	return true
end

function PlayModeView.GetButton(selection: PlayModeSelection): TextButton?
	return Buttons[selection]
end

function PlayModeView.Show(): boolean
	local screenGui = CurrentGui
	local panel = CurrentPanel
	if not IsInitialized or screenGui == nil or screenGui.Parent == nil or panel == nil then
		return false
	end

	screenGui.Enabled = true
	panel.Position = UDim2.fromScale(0.5, 0.52)
	cancelPanelTween()
	local tween = TweenService:Create(panel, TWEEN_INFO, { Position = UDim2.fromScale(0.5, 0.5) })
	PanelTween = tween
	tween:Play()

	local selected = Buttons.CAMPAIGN
	if selected ~= nil then
		GuiService.SelectedObject = selected
	end
	return true
end

function PlayModeView.Hide(): ()
	cancelPanelTween()
	cancelSelectionTweens()
	local screenGui = CurrentGui
	if screenGui ~= nil and screenGui.Parent ~= nil then
		screenGui.Enabled = false
	end
	if
		screenGui ~= nil
		and GuiService.SelectedObject ~= nil
		and GuiService.SelectedObject:IsDescendantOf(screenGui)
	then
		GuiService.SelectedObject = nil
	end
end

function PlayModeView.SetSelected(selected: PlayModeSelection?): boolean
	if not IsInitialized then
		return false
	end

	cancelSelectionTweens()
	for _, selection in SELECTIONS do
		local button = Buttons[selection]
		local scale = Scales[selection]
		if button == nil or button.Parent == nil or scale == nil then
			return false
		end

		local isSelected = selected == selection
		local color = if isSelected then SELECTED_COLORS[selection] else NORMAL_COLOR
		local textColor = if isSelected then Color3.fromRGB(8, 18, 28) else NORMAL_TEXT_COLOR
		local targetScale = if isSelected then 1.035 else 1
		local buttonTween = TweenService:Create(button, TWEEN_INFO, {
			BackgroundColor3 = color,
			TextColor3 = textColor,
		})
		local scaleTween = TweenService:Create(scale, TWEEN_INFO, { Scale = targetScale })
		table.insert(SelectionTweens, buttonTween)
		table.insert(SelectionTweens, scaleTween)
		buttonTween:Play()
		scaleTween:Play()
	end
	return true
end

function PlayModeView.Destroy(): ()
	cancelPanelTween()
	cancelSelectionTweens()
	local screenGui = CurrentGui
	if screenGui ~= nil and screenGui.Parent ~= nil then
		screenGui:Destroy()
	end
	CurrentGui = nil
	CurrentPanel = nil
	table.clear(Buttons)
	table.clear(Scales)
	IsInitialized = false
end

return PlayModeView
