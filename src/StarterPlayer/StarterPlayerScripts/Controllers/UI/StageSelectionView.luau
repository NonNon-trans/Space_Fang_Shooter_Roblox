--!strict

local GuiService = game:GetService("GuiService")
local TweenService = game:GetService("TweenService")

local StageDatabase = require(game:GetService("ReplicatedStorage").Modules.StageDatabase)

type StageId = StageDatabase.StageId
type StageDefinition = StageDatabase.StageDefinition

local StageSelectionView = {}

local PANEL_TWEEN = TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local SELECTION_TWEEN = TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local NORMAL_COLOR = Color3.fromRGB(26, 40, 58)
local SELECTED_COLOR = Color3.fromRGB(55, 176, 218)
local LOCKED_COLOR = Color3.fromRGB(45, 49, 57)

local CurrentGui: ScreenGui? = nil
local CurrentPanel: Frame? = nil
local ConfirmButton: TextButton? = nil
local BackButton: TextButton? = nil
local StageButtons: { [StageId]: TextButton } = {}
local StageScales: { [StageId]: UIScale } = {}
local LockedStages: { [StageId]: boolean } = {}
local StageDefinitions: { [StageId]: StageDefinition } = {}
local PanelTween: Tween? = nil
local SelectionTweens: { Tween } = {}
local IsInitialized = false
local IsVisible = false
local ConfirmEnabled = false

local function addCorner(parent: Instance, radius: number): ()
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radius)
	corner.Parent = parent
end

local function addStroke(parent: Instance, color: Color3, transparency: number): ()
	local stroke = Instance.new("UIStroke")
	stroke.Color = color
	stroke.Transparency = transparency
	stroke.Thickness = 1
	stroke.Parent = parent
end

local function cancelTweens(): ()
	if PanelTween ~= nil then
		PanelTween:Cancel()
		PanelTween = nil
	end
	for _, tween in SelectionTweens do
		tween:Cancel()
	end
	table.clear(SelectionTweens)
end

local function cancelSelectionTweens(): ()
	for _, tween in SelectionTweens do
		tween:Cancel()
	end
	table.clear(SelectionTweens)
end

local function createStageButton(parent: Instance, definition: StageDefinition, unlocked: boolean): TextButton
	local button = Instance.new("TextButton")
	button.Name = `{definition.StageId}Button`
	button.LayoutOrder = definition.DisplayOrder
	button.Size = UDim2.new(1, 0, 0, 70)
	button.BackgroundColor3 = if unlocked then NORMAL_COLOR else LOCKED_COLOR
	button.AutoButtonColor = false
	button.BorderSizePixel = 0
	button.Font = Enum.Font.GothamBold
	button.Text = if unlocked then definition.DisplayName else `{definition.DisplayName}    LOCK`
	button.TextColor3 = if unlocked then Color3.fromRGB(225, 237, 247) else Color3.fromRGB(116, 124, 135)
	button.TextSize = 21
	button.Selectable = unlocked
	button.Active = unlocked
	button.SelectionOrder = definition.DisplayOrder
	button.Parent = parent
	addCorner(button, 10)
	addStroke(button, if unlocked then Color3.fromRGB(87, 132, 168) else Color3.fromRGB(74, 78, 86), 0.35)

	local scale = Instance.new("UIScale")
	scale.Scale = 1
	scale.Parent = button
	StageButtons[definition.StageId] = button
	StageScales[definition.StageId] = scale
	LockedStages[definition.StageId] = not unlocked
	StageDefinitions[definition.StageId] = definition
	return button
end

local function rebuildSelectionNavigation(): ()
	local ordered = StageDatabase.GetAllStages()
	local previousUnlocked: TextButton? = nil
	for _, definition in ordered do
		local button = StageButtons[definition.StageId]
		if button ~= nil then
			button.NextSelectionUp = nil
			button.NextSelectionDown = nil
		end
		if button ~= nil and not LockedStages[definition.StageId] then
			if previousUnlocked ~= nil then
				previousUnlocked.NextSelectionDown = button
				button.NextSelectionUp = previousUnlocked
			end
			previousUnlocked = button
		end
	end
	if BackButton ~= nil then
		BackButton.NextSelectionUp = previousUnlocked
	end
	if ConfirmButton ~= nil then
		ConfirmButton.NextSelectionUp = previousUnlocked
	end
	if previousUnlocked ~= nil and BackButton ~= nil then
		previousUnlocked.NextSelectionDown = BackButton
	end
end

local function createActionButton(parent: Instance, name: string, text: string, color: Color3): TextButton
	local button = Instance.new("TextButton")
	button.Name = name
	button.Size = UDim2.new(0.48, 0, 0, 54)
	button.BackgroundColor3 = color
	button.AutoButtonColor = false
	button.BorderSizePixel = 0
	button.Font = Enum.Font.GothamBold
	button.Text = text
	button.TextColor3 = Color3.fromRGB(8, 18, 28)
	button.TextSize = 19
	button.Selectable = true
	button.Parent = parent
	addCorner(button, 10)
	addStroke(button, Color3.fromRGB(210, 230, 244), 0.45)
	return button
end

function StageSelectionView.Initialize(
	playerGui: PlayerGui,
	definitions: { StageDefinition },
	isUnlocked: (StageId) -> boolean
): boolean
	StageSelectionView.Destroy()
	if typeof(playerGui) ~= "Instance" or not playerGui:IsA("PlayerGui") or playerGui.Parent == nil then
		return false
	end
	if typeof(definitions) ~= "table" or #definitions == 0 or typeof(isUnlocked) ~= "function" then
		return false
	end

	local existing = playerGui:FindFirstChild("StageSelectionUI")
	if existing ~= nil then
		existing:Destroy()
	end

	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "StageSelectionUI"
	screenGui.DisplayOrder = 84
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
	panel.Size = UDim2.new(0.88, 0, 0, 500)
	panel.BackgroundColor3 = Color3.fromRGB(11, 22, 38)
	panel.BorderSizePixel = 0
	panel.Parent = backdrop
	addCorner(panel, 18)
	addStroke(panel, Color3.fromRGB(70, 171, 216), 0.25)

	local constraint = Instance.new("UISizeConstraint")
	constraint.MaxSize = Vector2.new(720, 500)
	constraint.MinSize = Vector2.new(290, 420)
	constraint.Parent = panel

	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.Position = UDim2.new(0, 24, 0, 18)
	title.Size = UDim2.new(1, -48, 0, 42)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.GothamBold
	title.Text = "SELECT STAGE"
	title.TextColor3 = Color3.fromRGB(235, 243, 250)
	title.TextSize = 29
	title.Parent = panel

	local subtitle = Instance.new("TextLabel")
	subtitle.Name = "Subtitle"
	subtitle.Position = UDim2.new(0, 24, 0, 62)
	subtitle.Size = UDim2.new(1, -48, 0, 28)
	subtitle.BackgroundTransparency = 1
	subtitle.Font = Enum.Font.Gotham
	subtitle.Text = "Locked stages become available through future progress data"
	subtitle.TextColor3 = Color3.fromRGB(139, 164, 186)
	subtitle.TextSize = 14
	subtitle.TextWrapped = true
	subtitle.Parent = panel

	local list = Instance.new("Frame")
	list.Name = "StageList"
	list.Position = UDim2.new(0, 34, 0, 110)
	list.Size = UDim2.new(1, -68, 0, 250)
	list.BackgroundTransparency = 1
	list.Parent = panel

	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Vertical
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 12)
	layout.Parent = list

	for _, definition in definitions do
		createStageButton(list, definition, isUnlocked(definition.StageId))
	end

	local actions = Instance.new("Frame")
	actions.Name = "Actions"
	actions.Position = UDim2.new(0, 34, 1, -88)
	actions.Size = UDim2.new(1, -68, 0, 54)
	actions.BackgroundTransparency = 1
	actions.Parent = panel

	BackButton = createActionButton(actions, "BackButton", "BACK", Color3.fromRGB(116, 139, 160))
	BackButton.Position = UDim2.fromScale(0, 0)
	ConfirmButton = createActionButton(actions, "ConfirmButton", "CONFIRM", Color3.fromRGB(55, 69, 82))
	ConfirmButton.Position = UDim2.fromScale(0.52, 0)
	BackButton.NextSelectionRight = ConfirmButton
	ConfirmButton.NextSelectionLeft = BackButton

	rebuildSelectionNavigation()

	screenGui.Parent = playerGui
	CurrentGui = screenGui
	CurrentPanel = panel
	IsInitialized = true
	IsVisible = false
	StageSelectionView.SetConfirmEnabled(false)
	return true
end

function StageSelectionView.GetStageButton(stageId: StageId): TextButton?
	return StageButtons[stageId]
end

function StageSelectionView.GetConfirmButton(): TextButton?
	return ConfirmButton
end

function StageSelectionView.GetBackButton(): TextButton?
	return BackButton
end

function StageSelectionView.Show(): boolean
	local gui = CurrentGui
	local panel = CurrentPanel
	if not IsInitialized or gui == nil or gui.Parent == nil or panel == nil then
		return false
	end
	gui.Enabled = true
	IsVisible = true
	panel.Position = UDim2.fromScale(0.5, 0.52)
	cancelTweens()
	PanelTween = TweenService:Create(panel, PANEL_TWEEN, { Position = UDim2.fromScale(0.5, 0.5) })
	PanelTween:Play()
	for stageId, button in StageButtons do
		if not LockedStages[stageId] then
			GuiService.SelectedObject = button
			break
		end
	end
	return true
end

function StageSelectionView.Hide(): ()
	cancelTweens()
	local gui = CurrentGui
	if gui ~= nil and gui.Parent ~= nil then
		gui.Enabled = false
	end
	if gui ~= nil and GuiService.SelectedObject ~= nil and GuiService.SelectedObject:IsDescendantOf(gui) then
		GuiService.SelectedObject = nil
	end
	IsVisible = false
end

function StageSelectionView.SetSelected(selectedStage: StageId?): boolean
	if not IsInitialized or (selectedStage ~= nil and (StageButtons[selectedStage] == nil or LockedStages[selectedStage])) then
		return false
	end
	cancelSelectionTweens()
	for stageId, button in StageButtons do
		local scale = StageScales[stageId]
		if button.Parent == nil or scale == nil then
			return false
		end
		local selected = selectedStage == stageId
		local locked = LockedStages[stageId]
		local color = if locked then LOCKED_COLOR else if selected then SELECTED_COLOR else NORMAL_COLOR
		local textColor = if locked
			then Color3.fromRGB(116, 124, 135)
			else if selected then Color3.fromRGB(7, 20, 30) else Color3.fromRGB(225, 237, 247)
		local colorTween = TweenService:Create(button, SELECTION_TWEEN, {
			BackgroundColor3 = color,
			TextColor3 = textColor,
		})
		local scaleTween = TweenService:Create(scale, SELECTION_TWEEN, { Scale = if selected then 1.025 else 1 })
		table.insert(SelectionTweens, colorTween)
		table.insert(SelectionTweens, scaleTween)
		colorTween:Play()
		scaleTween:Play()
	end
	StageSelectionView.SetConfirmEnabled(selectedStage ~= nil)
	return true
end

function StageSelectionView.SetStageUnlocked(stageId: StageId, unlocked: boolean): boolean
	local button = StageButtons[stageId]
	local definition = StageDefinitions[stageId]
	if not IsInitialized or button == nil or button.Parent == nil or definition == nil then
		return false
	end
	LockedStages[stageId] = not unlocked
	button.Active = unlocked
	button.Selectable = unlocked
	button.Text = if unlocked then definition.DisplayName else `{definition.DisplayName}    LOCK`
	button.BackgroundColor3 = if unlocked then NORMAL_COLOR else LOCKED_COLOR
	button.TextColor3 = if unlocked then Color3.fromRGB(225, 237, 247) else Color3.fromRGB(116, 124, 135)
	local stroke = button:FindFirstChildOfClass("UIStroke")
	if stroke ~= nil then
		stroke.Color = if unlocked then Color3.fromRGB(87, 132, 168) else Color3.fromRGB(74, 78, 86)
	end
	rebuildSelectionNavigation()
	return true
end

function StageSelectionView.SetConfirmEnabled(enabled: boolean): ()
	local button = ConfirmButton
	ConfirmEnabled = enabled
	if button == nil or button.Parent == nil then
		return
	end
	button.Active = enabled
	button.Selectable = enabled
	button.BackgroundColor3 = if enabled then Color3.fromRGB(82, 210, 232) else Color3.fromRGB(55, 69, 82)
	button.TextColor3 = if enabled then Color3.fromRGB(8, 17, 27) else Color3.fromRGB(135, 148, 160)
end

function StageSelectionView.GetSnapshot(): { [string]: any }
	local locked: { [string]: boolean } = {}
	for stageId, value in LockedStages do
		locked[stageId] = value
	end
	return {
		Initialized = IsInitialized,
		Visible = IsVisible,
		ConfirmEnabled = ConfirmEnabled,
		StageCount = #StageDatabase.GetAllStages(),
		LockedStages = locked,
	}
end

function StageSelectionView.Destroy(): ()
	cancelTweens()
	local gui = CurrentGui
	if gui ~= nil and gui.Parent ~= nil then
		gui:Destroy()
	end
	CurrentGui = nil
	CurrentPanel = nil
	ConfirmButton = nil
	BackButton = nil
	table.clear(StageButtons)
	table.clear(StageScales)
	table.clear(LockedStages)
	table.clear(StageDefinitions)
	IsInitialized = false
	IsVisible = false
	ConfirmEnabled = false
end

return StageSelectionView
