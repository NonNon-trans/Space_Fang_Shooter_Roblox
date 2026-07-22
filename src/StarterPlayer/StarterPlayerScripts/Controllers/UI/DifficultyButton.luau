--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SharedTypes = require(ReplicatedStorage.Modules.SharedTypes)

type Difficulty = SharedTypes.Difficulty
type ClickListener = (difficulty: Difficulty) -> ()

local DifficultyButton = {}
DifficultyButton.__index = DifficultyButton

type DifficultyButtonData = {
	_button: TextButton?,
	_connection: RBXScriptConnection?,
	_difficulty: Difficulty,
	_destroyed: boolean,
}

export type DifficultyButton = typeof(setmetatable({} :: DifficultyButtonData, DifficultyButton))

function DifficultyButton.new(button: TextButton, difficulty: Difficulty, listener: ClickListener): DifficultyButton
	local self = setmetatable({
		_button = button,
		_connection = nil,
		_difficulty = difficulty,
		_destroyed = false,
	}, DifficultyButton)

	self._connection = button.Activated:Connect(function(): ()
		if self._destroyed or button.Parent == nil then
			return
		end
		listener(difficulty)
	end)

	return self
end

function DifficultyButton.Destroy(self: DifficultyButton): ()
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

return DifficultyButton
