--!strict

local SharedTypes = require(script.Parent.SharedTypes)
local GameConfig = require(script.Parent.GameConfig)

type GameState = SharedTypes.GameState
export type StateChangedListener = (state: GameState, previousState: GameState) -> ()

local StateMachine = {}
StateMachine.__index = StateMachine

type StateMachineData = {
	_initialState: GameState,
	_state: GameState,
	_stateChangedListeners: { [number]: StateChangedListener },
	_nextListenerId: number,
}

export type StateMachine = typeof(setmetatable({} :: StateMachineData, StateMachine))

local function setState(self: StateMachine, state: GameState): ()
	local previousState = self._state
	if previousState == state then
		return
	end

	self._state = state

	-- Copy first so listeners may unsubscribe safely while a notification is running.
	local listeners: { StateChangedListener } = {}
	for _, listener in self._stateChangedListeners do
		table.insert(listeners, listener)
	end

	for _, listener in listeners do
		local succeeded, failureReason = pcall(listener, state, previousState)
		if not succeeded then
			warn("[StateMachine] State change listener failed:", failureReason)
		end
	end
end

function StateMachine.new(initialState: GameState): StateMachine
	local self = setmetatable({
		_initialState = initialState,
		_state = initialState,
		_stateChangedListeners = {},
		_nextListenerId = 0,
	}, StateMachine)

	return self
end

function StateMachine.GetState(self: StateMachine): GameState
	return self._state
end

function StateMachine.OnStateChanged(self: StateMachine, listener: StateChangedListener): () -> ()
	self._nextListenerId += 1
	local listenerId = self._nextListenerId
	local isConnected = true

	self._stateChangedListeners[listenerId] = listener

	return function(): ()
		if not isConnected then
			return
		end

		isConnected = false
		self._stateChangedListeners[listenerId] = nil
	end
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
