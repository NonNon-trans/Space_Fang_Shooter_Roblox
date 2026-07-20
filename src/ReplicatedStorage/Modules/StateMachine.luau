--!strict

local SharedTypes = require(script.Parent.SharedTypes)
local GameConfig = require(script.Parent.GameConfig)

type GameState = SharedTypes.GameState

local StateMachine = {}
StateMachine.__index = StateMachine

type StateMachineData = {
	_initialState: GameState,
	_state: GameState,
}

export type StateMachine = typeof(setmetatable({} :: StateMachineData, StateMachine))

local function setState(self: StateMachine, state: GameState): ()
	self._state = state
end

function StateMachine.new(initialState: GameState): StateMachine
	local self = setmetatable({
		_initialState = initialState,
		_state = initialState,
	}, StateMachine)

	return self
end

function StateMachine.GetState(self: StateMachine): GameState
	return self._state
end

function StateMachine.CanTransition(self: StateMachine, targetState: GameState): boolean
	local allowedDestinations = GameConfig.StateTransitions[self._state]
	if allowedDestinations == nil then
		return false
	end

	return allowedDestinations[targetState] == true
end

function StateMachine.Transition(self: StateMachine, targetState: GameState): boolean
	if not self:CanTransition(targetState) then
		return false
	end

	setState(self, targetState)
	return true
end

function StateMachine.ForceState(self: StateMachine, state: GameState): ()
	setState(self, state)
end

function StateMachine.Reset(self: StateMachine): ()
	setState(self, self._initialState)
end

return StateMachine
