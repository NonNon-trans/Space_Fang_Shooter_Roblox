--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SharedTypes = require(ReplicatedStorage.Modules.SharedTypes)

type AircraftSelectionAction = SharedTypes.AircraftSelectionAction
type ClickListener = (action: AircraftSelectionAction) -> ()

local AircraftButton = {}
AircraftButton.__index = AircraftButton

type AircraftButtonData = {
	_button: TextButton?,
	_connection: RBXScriptConnection?,
	_action: AircraftSelectionAction,
	_destroyed: boolean,
}

export type AircraftButton = typeof(setmetatable({} :: AircraftButtonData, AircraftButton))

function AircraftButton.new(
	button: TextButton,
	action: AircraftSelectionAction,
	listener: ClickListener
): AircraftButton
	local self = setmetatable({
		_button = button,
		_connection = nil,
		_action = action,
		_destroyed = false,
	}, AircraftButton)

	self._connection = button.Activated:Connect(function(): ()
		if self._destroyed or button.Parent == nil then
			return
		end
		listener(action)
	end)
	return self
end

function AircraftButton.Destroy(self: AircraftButton): ()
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

return AircraftButton
