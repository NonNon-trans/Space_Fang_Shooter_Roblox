--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Logger = require(ReplicatedStorage.Modules.Logger)

local DirectionKeys = table.freeze({
	Up = table.freeze({ Enum.KeyCode.W, Enum.KeyCode.Up }),
	Down = table.freeze({ Enum.KeyCode.S, Enum.KeyCode.Down }),
	Left = table.freeze({ Enum.KeyCode.A, Enum.KeyCode.Left }),
	Right = table.freeze({ Enum.KeyCode.D, Enum.KeyCode.Right }),
})

local TrackedKeys: { [Enum.KeyCode]: boolean } = {}
for _, keyCodes in pairs(DirectionKeys) do
	for _, keyCode in keyCodes do
		TrackedKeys[keyCode] = true
	end
end

local Log = Logger.new("InputController")

local InputController = {}

local PressedKeys: { [Enum.KeyCode]: boolean } = {}
local CurrentMoveVector = Vector2.zero
local Enabled = false
local IsInitialized = false

local InputBeganConnection: RBXScriptConnection? = nil
local InputEndedConnection: RBXScriptConnection? = nil
local WindowFocusReleasedConnection: RBXScriptConnection? = nil

local function disconnect(connection: RBXScriptConnection?): ()
	if connection ~= nil then
		connection:Disconnect()
	end
end

local function isDirectionPressed(keyCodes: { Enum.KeyCode }): boolean
	for _, keyCode in keyCodes do
		if PressedKeys[keyCode] then
			return true
		end
	end

	return false
end

local function calculateAxis(negativePressed: boolean, positivePressed: boolean): number
	if negativePressed == positivePressed then
		return 0
	end

	return if positivePressed then 1 else -1
end

local function calculateMoveVector(): Vector2
	if not Enabled then
		return Vector2.zero
	end

	local leftPressed = isDirectionPressed(DirectionKeys.Left)
	local rightPressed = isDirectionPressed(DirectionKeys.Right)
	local upPressed = isDirectionPressed(DirectionKeys.Up)
	local downPressed = isDirectionPressed(DirectionKeys.Down)

	local horizontal = calculateAxis(leftPressed, rightPressed)
	local vertical = calculateAxis(downPressed, upPressed)
	local moveVector = Vector2.new(horizontal, vertical)

	if moveVector.Magnitude > 1 then
		return moveVector.Unit
	end

	return moveVector
end

local function updateMoveVector(): ()
	local nextMoveVector = calculateMoveVector()
	if nextMoveVector == CurrentMoveVector then
		return
	end

	CurrentMoveVector = nextMoveVector
	Log:Debug("MoveVector changed.", CurrentMoveVector)
end

local function clearInputState(): ()
	PressedKeys = {}
	updateMoveVector()
end

local function onInputBegan(input: InputObject, gameProcessedEvent: boolean): ()
	if not Enabled or gameProcessedEvent or input.UserInputType ~= Enum.UserInputType.Keyboard then
		return
	end

	local keyCode = input.KeyCode
	if not TrackedKeys[keyCode] or PressedKeys[keyCode] then
		return
	end

	PressedKeys[keyCode] = true
	updateMoveVector()
end

local function onInputEnded(input: InputObject, _gameProcessedEvent: boolean): ()
	if input.UserInputType ~= Enum.UserInputType.Keyboard then
		return
	end

	local keyCode = input.KeyCode
	if not TrackedKeys[keyCode] or not PressedKeys[keyCode] then
		return
	end

	-- A tracked release must always clear its key to prevent a stuck input state.
	PressedKeys[keyCode] = nil
	updateMoveVector()
end

function InputController.Initialize(): ()
	if IsInitialized then
		return
	end

	IsInitialized = true
	Enabled = true
	clearInputState()

	InputBeganConnection = UserInputService.InputBegan:Connect(onInputBegan)
	InputEndedConnection = UserInputService.InputEnded:Connect(onInputEnded)
	WindowFocusReleasedConnection = UserInputService.WindowFocusReleased:Connect(clearInputState)

	Log:Debug("Initialized.")
end

function InputController.GetMoveVector(): Vector2
	if not Enabled then
		return Vector2.zero
	end

	return CurrentMoveVector
end

function InputController.SetEnabled(enabled: boolean): ()
	if Enabled == enabled then
		if not enabled then
			clearInputState()
		end

		return
	end

	Enabled = enabled
	if not enabled then
		clearInputState()
	else
		updateMoveVector()
	end

	Log:Debug("Enabled changed.", Enabled)
end

function InputController.IsEnabled(): boolean
	return Enabled
end

function InputController.Destroy(): ()
	disconnect(InputBeganConnection)
	disconnect(InputEndedConnection)
	disconnect(WindowFocusReleasedConnection)

	InputBeganConnection = nil
	InputEndedConnection = nil
	WindowFocusReleasedConnection = nil
	IsInitialized = false
	Enabled = false
	clearInputState()

	Log:Debug("Destroyed.")
end

return InputController
