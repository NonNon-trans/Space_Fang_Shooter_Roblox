--!strict

local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Logger = require(script.Parent.Logger)

export type DeviceType = "KEYBOARD_MOUSE" | "GAMEPAD" | "TOUCH"
export type InputAction = "PRIMARY_FIRE" | "CONFIRM" | "BACK" | "PAUSE"
export type DeviceState = {
	MoveVector: Vector2,
	LookVector: Vector2,
	Actions: { [InputAction]: boolean },
}

local Log = Logger.new("InputService")
local GAMEPAD_DEADZONE = 0.18
local TOUCH_RADIUS = 80
local MOUSE_LOOK_SCALE = 24

local SupportedDevices: { [string]: boolean } = table.freeze({
	KEYBOARD_MOUSE = true,
	GAMEPAD = true,
	TOUCH = true,
})
local SupportedActions: { [string]: boolean } = table.freeze({
	PRIMARY_FIRE = true,
	CONFIRM = true,
	BACK = true,
	PAUSE = true,
})
local DirectionKeys = table.freeze({
	Up = table.freeze({ Enum.KeyCode.W, Enum.KeyCode.Up }),
	Down = table.freeze({ Enum.KeyCode.S, Enum.KeyCode.Down }),
	Left = table.freeze({ Enum.KeyCode.A, Enum.KeyCode.Left }),
	Right = table.freeze({ Enum.KeyCode.D, Enum.KeyCode.Right }),
})
local KeyActions: { [Enum.KeyCode]: InputAction } = table.freeze({
	[Enum.KeyCode.F] = "PRIMARY_FIRE",
	[Enum.KeyCode.Return] = "CONFIRM",
	[Enum.KeyCode.Space] = "CONFIRM",
	[Enum.KeyCode.Escape] = "BACK",
	[Enum.KeyCode.P] = "PAUSE",
})
local GamepadActions: { [Enum.KeyCode]: InputAction } = table.freeze({
	[Enum.KeyCode.ButtonR2] = "PRIMARY_FIRE",
	[Enum.KeyCode.ButtonA] = "CONFIRM",
	[Enum.KeyCode.ButtonB] = "BACK",
	[Enum.KeyCode.ButtonStart] = "PAUSE",
})

local InputService = {}

local DeviceStates: { [DeviceType]: DeviceState } = {
	KEYBOARD_MOUSE = { MoveVector = Vector2.zero, LookVector = Vector2.zero, Actions = {} },
	GAMEPAD = { MoveVector = Vector2.zero, LookVector = Vector2.zero, Actions = {} },
	TOUCH = { MoveVector = Vector2.zero, LookVector = Vector2.zero, Actions = {} },
}
local PressedKeys: { [Enum.KeyCode]: boolean } = {}
local MoveTouch: InputObject? = nil
local MoveTouchOrigin: Vector2? = nil
local LookTouch: InputObject? = nil
local LookTouchOrigin: Vector2? = nil
local Connections: { RBXScriptConnection } = {}
local IsInitialized = false
local IsEnabled = false
local MouseLookChangedSinceUpdate = false

local function isFiniteNumber(value: number): boolean
	return value == value and value > -math.huge and value < math.huge
end

local function isFiniteVector2(value: Vector2): boolean
	return isFiniteNumber(value.X) and isFiniteNumber(value.Y)
end

local function normalizeVector(value: Vector2, deadzone: number): Vector2
	if not isFiniteVector2(value) then
		return Vector2.zero
	end
	local magnitude = value.Magnitude
	if magnitude <= deadzone then
		return Vector2.zero
	end
	local normalizedMagnitude = math.clamp((magnitude - deadzone) / (1 - deadzone), 0, 1)
	return value.Unit * normalizedMagnitude
end

local function isDirectionPressed(keys: { Enum.KeyCode }): boolean
	for _, key in keys do
		if PressedKeys[key] then
			return true
		end
	end
	return false
end

local function updateKeyboardMove(): ()
	local left = isDirectionPressed(DirectionKeys.Left)
	local right = isDirectionPressed(DirectionKeys.Right)
	local up = isDirectionPressed(DirectionKeys.Up)
	local down = isDirectionPressed(DirectionKeys.Down)
	local horizontal = if left == right then 0 else if right then 1 else -1
	local vertical = if up == down then 0 else if up then 1 else -1
	local value = Vector2.new(horizontal, vertical)
	DeviceStates.KEYBOARD_MOUSE.MoveVector = if value.Magnitude > 1 then value.Unit else value
end

local function setAction(device: DeviceType, action: InputAction, pressed: boolean): ()
	DeviceStates[device].Actions[action] = if pressed then true else nil
end

local function getViewportWidth(): number
	local camera = Workspace.CurrentCamera
	if camera == nil or camera.ViewportSize.X <= 0 then
		return 1
	end
	return camera.ViewportSize.X
end

local function onInputBegan(input: InputObject, processed: boolean): ()
	if not IsEnabled or processed then
		return
	end
	if input.UserInputType == Enum.UserInputType.Keyboard then
		PressedKeys[input.KeyCode] = true
		updateKeyboardMove()
		local action = KeyActions[input.KeyCode]
		if action ~= nil then
			setAction("KEYBOARD_MOUSE", action, true)
		end
	elseif input.UserInputType == Enum.UserInputType.MouseButton1 then
		setAction("KEYBOARD_MOUSE", "PRIMARY_FIRE", true)
	elseif input.UserInputType.Name:find("Gamepad") ~= nil then
		local action = GamepadActions[input.KeyCode]
		if action ~= nil then
			setAction("GAMEPAD", action, true)
		end
	elseif input.UserInputType == Enum.UserInputType.Touch then
		local position = Vector2.new(input.Position.X, input.Position.Y)
		if position.X <= getViewportWidth() * 0.5 and MoveTouch == nil then
			MoveTouch = input
			MoveTouchOrigin = position
		elseif LookTouch == nil then
			LookTouch = input
			LookTouchOrigin = position
			setAction("TOUCH", "PRIMARY_FIRE", true)
		end
	end
end

local function onInputChanged(input: InputObject): ()
	if not IsEnabled then
		return
	end
	if input.UserInputType.Name:find("Gamepad") ~= nil then
		local value = Vector2.new(input.Position.X, -input.Position.Y)
		if input.KeyCode == Enum.KeyCode.Thumbstick1 then
			DeviceStates.GAMEPAD.MoveVector = normalizeVector(value, GAMEPAD_DEADZONE)
		elseif input.KeyCode == Enum.KeyCode.Thumbstick2 then
			DeviceStates.GAMEPAD.LookVector = normalizeVector(value, GAMEPAD_DEADZONE)
		end
	elseif input.UserInputType == Enum.UserInputType.MouseMovement then
		DeviceStates.KEYBOARD_MOUSE.LookVector = normalizeVector(
			Vector2.new(input.Delta.X, -input.Delta.Y) / MOUSE_LOOK_SCALE,
			0
		)
		MouseLookChangedSinceUpdate = true
	elseif input == MoveTouch and MoveTouchOrigin ~= nil then
		local delta = Vector2.new(input.Position.X, input.Position.Y) - MoveTouchOrigin
		DeviceStates.TOUCH.MoveVector = normalizeVector(Vector2.new(delta.X, -delta.Y) / TOUCH_RADIUS, 0)
	elseif input == LookTouch and LookTouchOrigin ~= nil then
		local delta = Vector2.new(input.Position.X, input.Position.Y) - LookTouchOrigin
		DeviceStates.TOUCH.LookVector = normalizeVector(Vector2.new(delta.X, -delta.Y) / TOUCH_RADIUS, 0)
	end
end

local function onInputEnded(input: InputObject): ()
	if input.UserInputType == Enum.UserInputType.Keyboard then
		PressedKeys[input.KeyCode] = nil
		updateKeyboardMove()
		local action = KeyActions[input.KeyCode]
		if action ~= nil then
			setAction("KEYBOARD_MOUSE", action, false)
		end
	elseif input.UserInputType == Enum.UserInputType.MouseButton1 then
		setAction("KEYBOARD_MOUSE", "PRIMARY_FIRE", false)
	elseif input.UserInputType.Name:find("Gamepad") ~= nil then
		local action = GamepadActions[input.KeyCode]
		if action ~= nil then
			setAction("GAMEPAD", action, false)
		end
	elseif input == MoveTouch then
		MoveTouch = nil
		MoveTouchOrigin = nil
		DeviceStates.TOUCH.MoveVector = Vector2.zero
	elseif input == LookTouch then
		LookTouch = nil
		LookTouchOrigin = nil
		DeviceStates.TOUCH.LookVector = Vector2.zero
		setAction("TOUCH", "PRIMARY_FIRE", false)
	end
end

function InputService.Initialize(): boolean
	if IsInitialized then
		Log:Warn("Warning: InputService is already initialized.")
		return true
	end
	table.insert(Connections, UserInputService.InputBegan:Connect(onInputBegan))
	table.insert(Connections, UserInputService.InputChanged:Connect(onInputChanged))
	table.insert(Connections, UserInputService.InputEnded:Connect(onInputEnded))
	table.insert(Connections, UserInputService.WindowFocusReleased:Connect(function(): ()
		InputService.Reset()
	end))
	IsInitialized = true
	return true
end

function InputService.SetEnabled(enabled: boolean): ()
	IsEnabled = enabled
	if not enabled then
		InputService.Reset()
	end
end

function InputService.SetDeviceState(deviceType: any, moveVector: any, lookVector: any, actions: any): boolean
	if typeof(deviceType) ~= "string" or not SupportedDevices[deviceType] then
		Log:Warn("Warning: Unsupported input device was rejected.", deviceType)
		return false
	end
	if typeof(moveVector) ~= "Vector2"
		or typeof(lookVector) ~= "Vector2"
		or not isFiniteVector2(moveVector)
		or not isFiniteVector2(lookVector)
		or type(actions) ~= "table"
	then
		Log:Warn("Warning: Invalid device input state was rejected.")
		return false
	end
	local normalizedActions: { [InputAction]: boolean } = {}
	for action, pressed in actions do
		if typeof(action) ~= "string" or not SupportedActions[action] or typeof(pressed) ~= "boolean" then
			Log:Warn("Warning: Invalid input action was rejected.", action)
			return false
		end
		if pressed then
			normalizedActions[action :: InputAction] = true
		end
	end
	DeviceStates[deviceType :: DeviceType] = {
		MoveVector = normalizeVector(moveVector, 0),
		LookVector = normalizeVector(lookVector, 0),
		Actions = normalizedActions,
	}
	if deviceType == "KEYBOARD_MOUSE" then
		MouseLookChangedSinceUpdate = true
	end
	return true
end

local function selectStrongest(field: "MoveVector" | "LookVector"): Vector2
	if not IsEnabled then
		return Vector2.zero
	end
	local strongest = Vector2.zero
	for _, state in DeviceStates do
		local candidate = state[field]
		if candidate.Magnitude > strongest.Magnitude then
			strongest = candidate
		end
	end
	return strongest
end

function InputService.GetMoveVector(): Vector2
	return selectStrongest("MoveVector")
end

function InputService.GetLookVector(): Vector2
	return selectStrongest("LookVector")
end

function InputService.IsActionPressed(action: any): boolean
	if not IsEnabled or typeof(action) ~= "string" or not SupportedActions[action] then
		return false
	end
	for _, state in DeviceStates do
		if state.Actions[action :: InputAction] then
			return true
		end
	end
	return false
end

function InputService.Update(deltaTime: any): boolean
	if not IsInitialized or not IsEnabled then
		return false
	end
	if typeof(deltaTime) ~= "number" or not isFiniteNumber(deltaTime) or deltaTime <= 0 or deltaTime > 0.25 then
		Log:Warn("Warning: Invalid input deltaTime was rejected.", deltaTime)
		return false
	end
	if not MouseLookChangedSinceUpdate then
		DeviceStates.KEYBOARD_MOUSE.LookVector = Vector2.zero
	end
	MouseLookChangedSinceUpdate = false
	return true
end

function InputService.Reset(): ()
	PressedKeys = {}
	MoveTouch = nil
	MoveTouchOrigin = nil
	LookTouch = nil
	LookTouchOrigin = nil
	MouseLookChangedSinceUpdate = false
	for _, state in DeviceStates do
		state.MoveVector = Vector2.zero
		state.LookVector = Vector2.zero
		table.clear(state.Actions)
	end
end

function InputService.Destroy(): ()
	for _, connection in Connections do
		connection:Disconnect()
	end
	table.clear(Connections)
	InputService.Reset()
	IsInitialized = false
	IsEnabled = false
end

return InputService
