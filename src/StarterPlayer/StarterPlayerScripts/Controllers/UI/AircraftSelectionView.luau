--!strict

local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local AircraftConfig = require(ReplicatedStorage.Modules.AircraftConfig)
local SharedTypes = require(ReplicatedStorage.Modules.SharedTypes)

type AircraftDefinition = AircraftConfig.AircraftDefinition
type AircraftDefinitionMap = AircraftConfig.AircraftDefinitionMap
type AircraftId = SharedTypes.AircraftId
type AircraftSelectionAction = SharedTypes.AircraftSelectionAction

local AircraftSelectionView = {}

local AIRCRAFT_ORDER: { AircraftId } = table.freeze({ "FANG", "RAPTOR", "BUSTER", "PHANTOM" })
local PANEL_TWEEN_INFO = TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local SELECTION_TWEEN_INFO = TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local NORMAL_COLOR = Color3.fromRGB(24, 36, 53)
local NORMAL_TEXT_COLOR = Color3.fromRGB(220, 232, 243)

local CurrentGui: ScreenGui? = nil
local CurrentPanel: Frame? = nil
local NameLabel: TextLabel? = nil
local RoleLabel: TextLabel? = nil
local DescriptionLabel: TextLabel? = nil
local StatsLabel: TextLabel? = nil
local ConfirmButton: TextButton? = nil
local Buttons: { [AircraftSelectionAction]: TextButton } = {}
local Scales: { [AircraftId]: UIScale } = {}
local Strokes: { [AircraftId]: UIStroke } = {}
local Definitions: AircraftDefinitionMap? = nil
local PanelTween: Tween? = nil
local SelectionTweens: { Tween } = {}
local IsInitialized = false

local function addCorner(parent: Instance, radius: UDim): ()
	local corner = Instance.new("UICorner")
	corner.CornerRadius = radius
	corner.Parent = parent
end

local function addStroke(parent: Instance, color: Color3, transparency: number, thickness: number?): UIStroke
	local stroke = Instance.new("UIStroke")
	stroke.Color = color
	stroke.Transparency = transparency
	stroke.Thickness = thickness or 1
	stroke.Parent = parent
	return stroke
end

local function createLabel(
	parent: Instance,
	name: string,
	text: string,
	size: UDim2,
	position: UDim2
): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.Size = size
	label.Position = position
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.Gotham
	label.Text = text
	label.TextColor3 = Color3.fromRGB(226, 236, 246)
	label.TextSize = 18
	label.TextWrapped = true
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Center
	label.Parent = parent
	return label
end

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

local function createAircraftButton(
	parent: Instance,
	aircraftId: AircraftId,
	definition: AircraftDefinition,
	order: number
): TextButton
	local button = Instance.new("TextButton")
	button.Name = `{aircraftId}Button`
	button.LayoutOrder = order
	button.Size = UDim2.new(1, 0, 0, 76)
	button.BackgroundColor3 = NORMAL_COLOR
	button.AutoButtonColor = false
	button.BorderSizePixel = 0
	button.Font = Enum.Font.GothamBold
	button.Text = `{definition.Label}\n{definition.Role}`
	button.TextColor3 = NORMAL_TEXT_COLOR
	button.TextSize = 18
	button.TextWrapped = true
	button.Selectable = true
	button.SelectionOrder = order
	button.Parent = parent
	addCorner(button, UDim.new(0, 10))
	local stroke = addStroke(button, definition.AccentColor, 0.48, 1)

	local accent = Instance.new("Frame")
	accent.Name = "Accent"
	accent.Size = UDim2.new(0, 6, 1, -16)
	accent.Position = UDim2.new(0, 8, 0, 8)
	accent.BackgroundColor3 = definition.AccentColor
	accent.BorderSizePixel = 0
	accent.Parent = button
	addCorner(accent, UDim.new(1, 0))

	local scale = Instance.new("UIScale")
	scale.Scale = 1
	scale.Parent = button
	Buttons[aircraftId] = button
	Scales[aircraftId] = scale
	Strokes[aircraftId] = stroke
	return button
end

local function createActionButton(
	parent: Instance,
	action: AircraftSelectionAction,
	text: string,
	position: UDim2,
	color: Color3
): TextButton
	local button = Instance.new("TextButton")
	button.Name = `{action}Button`
	button.AnchorPoint = Vector2.new(0, 1)
	button.Position = position
	button.Size = UDim2.new(0.48, 0, 0, 54)
	button.BackgroundColor3 = color
	button.AutoButtonColor = false
	button.BorderSizePixel = 0
	button.Font = Enum.Font.GothamBold
	button.Text = text
	button.TextColor3 = Color3.fromRGB(8, 17, 27)
	button.TextSize = 19
	button.Selectable = true
	button.Parent = parent
	addCorner(button, UDim.new(0, 10))
	addStroke(button, Color3.fromRGB(214, 234, 246), 0.45, 1)
	Buttons[action] = button
	return button
end

function AircraftSelectionView.Initialize(playerGui: PlayerGui, definitions: AircraftDefinitionMap): boolean
	AircraftSelectionView.Destroy()
	if typeof(playerGui) ~= "Instance" or not playerGui:IsA("PlayerGui") or playerGui.Parent == nil then
		return false
	end
	if typeof(definitions) ~= "table" then
		return false
	end
	for _, aircraftId in AIRCRAFT_ORDER do
		if definitions[aircraftId] == nil then
			return false
		end
	end

	local existing = playerGui:FindFirstChild("AircraftSelectionUI")
	if existing ~= nil then
		existing:Destroy()
	end

	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "AircraftSelectionUI"
	screenGui.DisplayOrder = 83
	screenGui.IgnoreGuiInset = true
	screenGui.ResetOnSpawn = false
	screenGui.Enabled = false
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	local backdrop = Instance.new("Frame")
	backdrop.Name = "Backdrop"
	backdrop.Size = UDim2.fromScale(1, 1)
	backdrop.BackgroundColor3 = Color3.fromRGB(4, 10, 20)
	backdrop.BackgroundTransparency = 0.08
	backdrop.BorderSizePixel = 0
	backdrop.Parent = screenGui

	local panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.fromScale(0.5, 0.5)
	panel.Size = UDim2.new(0.94, 0, 0.86, 0)
	panel.BackgroundColor3 = Color3.fromRGB(11, 21, 36)
	panel.BackgroundTransparency = 0.03
	panel.BorderSizePixel = 0
	panel.Parent = backdrop
	addCorner(panel, UDim.new(0, 18))
	addStroke(panel, Color3.fromRGB(70, 171, 216), 0.28, 1)

	local sizeConstraint = Instance.new("UISizeConstraint")
	sizeConstraint.MaxSize = Vector2.new(1080, 650)
	sizeConstraint.MinSize = Vector2.new(300, 430)
	sizeConstraint.Parent = panel

	local title = createLabel(panel, "Title", "SELECT AIRCRAFT", UDim2.new(1, -48, 0, 42), UDim2.new(0, 24, 0, 16))
	title.Font = Enum.Font.GothamBold
	title.TextSize = 28
	title.TextXAlignment = Enum.TextXAlignment.Center

	local listPanel = Instance.new("Frame")
	listPanel.Name = "AircraftList"
	listPanel.Position = UDim2.new(0, 24, 0, 72)
	listPanel.Size = UDim2.new(0.38, -32, 1, -96)
	listPanel.BackgroundTransparency = 1
	listPanel.Parent = panel

	local listLayout = Instance.new("UIListLayout")
	listLayout.FillDirection = Enum.FillDirection.Vertical
	listLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.Padding = UDim.new(0, 10)
	listLayout.Parent = listPanel

	for index, aircraftId in AIRCRAFT_ORDER do
		createAircraftButton(listPanel, aircraftId, definitions[aircraftId], index)
	end
	for index, aircraftId in AIRCRAFT_ORDER do
		local button = Buttons[aircraftId]
		button.NextSelectionUp = Buttons[AIRCRAFT_ORDER[math.max(1, index - 1)]]
		button.NextSelectionDown = Buttons[AIRCRAFT_ORDER[math.min(#AIRCRAFT_ORDER, index + 1)]]
	end

	local details = Instance.new("Frame")
	details.Name = "AircraftDetails"
	details.Position = UDim2.new(0.38, 0, 0, 72)
	details.Size = UDim2.new(0.62, -24, 1, -96)
	details.BackgroundColor3 = Color3.fromRGB(16, 29, 47)
	details.BorderSizePixel = 0
	details.Parent = panel
	addCorner(details, UDim.new(0, 14))
	addStroke(details, Color3.fromRGB(81, 111, 141), 0.5, 1)

	NameLabel = createLabel(details, "AircraftName", "SELECT AN AIRCRAFT", UDim2.new(1, -40, 0, 46), UDim2.new(0, 20, 0, 18))
	NameLabel.Font = Enum.Font.GothamBold
	NameLabel.TextSize = 27
	RoleLabel = createLabel(details, "AircraftRole", "", UDim2.new(1, -40, 0, 28), UDim2.new(0, 20, 0, 64))
	RoleLabel.Font = Enum.Font.GothamBold
	RoleLabel.TextSize = 15
	DescriptionLabel = createLabel(details, "Description", "Choose one of four aircraft.", UDim2.new(1, -40, 0, 58), UDim2.new(0, 20, 0, 96))
	DescriptionLabel.TextColor3 = Color3.fromRGB(165, 185, 204)
	DescriptionLabel.TextSize = 17
	DescriptionLabel.TextYAlignment = Enum.TextYAlignment.Top
	StatsLabel = createLabel(details, "MajorStats", "", UDim2.new(1, -40, 0, 220), UDim2.new(0, 20, 0, 162))
	StatsLabel.Font = Enum.Font.RobotoMono
	StatsLabel.TextColor3 = Color3.fromRGB(211, 225, 238)
	StatsLabel.TextSize = 17
	StatsLabel.TextYAlignment = Enum.TextYAlignment.Top

	local backButton = createActionButton(details, "BACK", "BACK", UDim2.new(0, 0, 1, 0), Color3.fromRGB(115, 137, 159))
	ConfirmButton = createActionButton(details, "CONFIRM", "CONFIRM", UDim2.new(0.52, 0, 1, 0), Color3.fromRGB(82, 210, 232))
	backButton.NextSelectionRight = ConfirmButton
	ConfirmButton.NextSelectionLeft = backButton
	Buttons.PHANTOM.NextSelectionDown = backButton
	backButton.NextSelectionUp = Buttons.PHANTOM
	ConfirmButton.NextSelectionUp = Buttons.PHANTOM

	screenGui.Parent = playerGui
	Definitions = definitions
	CurrentGui = screenGui
	CurrentPanel = panel
	IsInitialized = true
	AircraftSelectionView.SetConfirmEnabled(false)
	return true
end

function AircraftSelectionView.GetButton(action: AircraftSelectionAction): TextButton?
	return Buttons[action]
end

function AircraftSelectionView.Show(): boolean
	local screenGui = CurrentGui
	local panel = CurrentPanel
	if not IsInitialized or screenGui == nil or screenGui.Parent == nil or panel == nil then
		return false
	end

	screenGui.Enabled = true
	panel.Position = UDim2.fromScale(0.5, 0.52)
	cancelPanelTween()
	local tween = TweenService:Create(panel, PANEL_TWEEN_INFO, { Position = UDim2.fromScale(0.5, 0.5) })
	PanelTween = tween
	tween:Play()
	GuiService.SelectedObject = Buttons.FANG
	return true
end

function AircraftSelectionView.Hide(): ()
	cancelPanelTween()
	cancelSelectionTweens()
	local screenGui = CurrentGui
	if screenGui ~= nil and screenGui.Parent ~= nil then
		screenGui.Enabled = false
	end
	if screenGui ~= nil and GuiService.SelectedObject ~= nil and GuiService.SelectedObject:IsDescendantOf(screenGui) then
		GuiService.SelectedObject = nil
	end
end

function AircraftSelectionView.SetSelected(aircraftId: AircraftId?): boolean
	if not IsInitialized then
		return false
	end
	local definitions = Definitions
	local definition = if aircraftId ~= nil and definitions ~= nil then definitions[aircraftId] else nil
	if aircraftId ~= nil and definition == nil then
		return false
	end

	cancelSelectionTweens()
	for _, currentId in AIRCRAFT_ORDER do
		local button = Buttons[currentId]
		local scale = Scales[currentId]
		local stroke = Strokes[currentId]
		local currentDefinition = if definitions ~= nil then definitions[currentId] else nil
		if button == nil or button.Parent == nil or scale == nil or stroke == nil or currentDefinition == nil then
			return false
		end
		local isSelected = currentId == aircraftId
		local buttonTween = TweenService:Create(button, SELECTION_TWEEN_INFO, {
			BackgroundColor3 = if isSelected
				then currentDefinition.Color:Lerp(currentDefinition.AccentColor, 0.22)
				else NORMAL_COLOR,
			TextColor3 = if isSelected then Color3.fromRGB(255, 255, 255) else NORMAL_TEXT_COLOR,
		})
		local scaleTween = TweenService:Create(scale, SELECTION_TWEEN_INFO, { Scale = if isSelected then 1.035 else 1 })
		local strokeTween = TweenService:Create(stroke, SELECTION_TWEEN_INFO, {
			Transparency = if isSelected then 0 else 0.48,
			Thickness = if isSelected then 2 else 1,
		})
		table.insert(SelectionTweens, buttonTween)
		table.insert(SelectionTweens, scaleTween)
		table.insert(SelectionTweens, strokeTween)
		buttonTween:Play()
		scaleTween:Play()
		strokeTween:Play()
	end

	if definition ~= nil and NameLabel ~= nil and RoleLabel ~= nil and DescriptionLabel ~= nil and StatsLabel ~= nil then
		NameLabel.Text = definition.Label
		NameLabel.TextColor3 = definition.AccentColor
		RoleLabel.Text = definition.Role
		RoleLabel.TextColor3 = definition.AccentColor
		DescriptionLabel.Text = definition.Description
		StatsLabel.Text = string.format(
			"HP             %d\nMOVE SPEED     %.2fx\nMAIN DAMAGE    %.2f\nMISSILE DAMAGE %.2f\nMISSILE RELOAD %.2fs\nROLL COOLDOWN  %.2fs",
			definition.HP,
			definition.MoveSpeed,
			definition.MainDamage,
			definition.MissileDamage,
			definition.MissileReload,
			definition.RollCooldown
		)
	elseif NameLabel ~= nil and RoleLabel ~= nil and DescriptionLabel ~= nil and StatsLabel ~= nil then
		NameLabel.Text = "SELECT AN AIRCRAFT"
		NameLabel.TextColor3 = Color3.fromRGB(226, 236, 246)
		RoleLabel.Text = ""
		DescriptionLabel.Text = "Choose one of four aircraft."
		StatsLabel.Text = ""
	end
	AircraftSelectionView.SetConfirmEnabled(definition ~= nil)
	return true
end

function AircraftSelectionView.SetConfirmEnabled(enabled: boolean): ()
	local button = ConfirmButton
	if button == nil or button.Parent == nil then
		return
	end
	button.Active = enabled
	button.Selectable = enabled
	button.BackgroundColor3 = if enabled then Color3.fromRGB(82, 210, 232) else Color3.fromRGB(55, 69, 82)
	button.TextColor3 = if enabled then Color3.fromRGB(8, 17, 27) else Color3.fromRGB(135, 148, 160)
end

function AircraftSelectionView.Destroy(): ()
	cancelPanelTween()
	cancelSelectionTweens()
	local screenGui = CurrentGui
	if screenGui ~= nil and screenGui.Parent ~= nil then
		screenGui:Destroy()
	end
	CurrentGui = nil
	CurrentPanel = nil
	NameLabel = nil
	RoleLabel = nil
	DescriptionLabel = nil
	StatsLabel = nil
	ConfirmButton = nil
	Definitions = nil
	table.clear(Buttons)
	table.clear(Scales)
	table.clear(Strokes)
	IsInitialized = false
end

return AircraftSelectionView
