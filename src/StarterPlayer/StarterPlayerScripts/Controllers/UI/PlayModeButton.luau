--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SharedTypes = require(ReplicatedStorage.Modules.SharedTypes)

type PlayModeSelection = SharedTypes.PlayModeSelection
type ClickListener = (selection: PlayModeSelection) -> ()

local PlayModeButton = {}
PlayModeButton.__index = PlayModeButton

type PlayModeButtonData = {
	_button: TextButton?,
	_connection: RBXScriptConnection?,
	_selection: PlayModeSelection,
	_destroyed: boolean,
}

export type PlayModeButton = typeof(setmetatable({} :: PlayModeButtonData, PlayModeButton))

function PlayModeButton.new(
	button: TextButton,
	selection: PlayModeSelection,
	listener: ClickListener
): PlayModeButton
	local self = setmetatable({
		_button = button,
		_connection = nil,
		_selection = selection,
		_destroyed = false,
	}, PlayModeButton)

	self._connection = button.Activated:Connect(function(): ()
		if self._destroyed or button.Parent == nil then
			return
		end
		listener(selection)
	end)
	return self
end

function PlayModeButton.Destroy(self: PlayModeButton): ()
	if self._destroyed then
		return
	end
	self._destroyed = true

	local connection = self._connection
	if connection ~= nil then
		connection:Disconnect()
	end
	self._connection = nil
	self._button = nil
end

return PlayModeButton
