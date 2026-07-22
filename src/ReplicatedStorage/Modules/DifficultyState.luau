--!strict

local SharedTypes = require(script.Parent.SharedTypes)

type Difficulty = SharedTypes.Difficulty

local VALID_DIFFICULTIES: { [string]: boolean } = table.freeze({
	EASY = true,
	NORMAL = true,
	HARD = true,
})

local DifficultyState = {}

local CurrentDifficulty: Difficulty? = nil

function DifficultyState.IsValidDifficulty(value: any): boolean
	return typeof(value) == "string" and VALID_DIFFICULTIES[value] == true
end

function DifficultyState.SetDifficulty(value: any): boolean
	if not DifficultyState.IsValidDifficulty(value) then
		return false
	end

	CurrentDifficulty = value :: Difficulty
	return true
end

function DifficultyState.GetDifficulty(): Difficulty?
	return CurrentDifficulty
end

function DifficultyState.Clear(): ()
	CurrentDifficulty = nil
end

function DifficultyState.IsSelected(): boolean
	return CurrentDifficulty ~= nil
end

return table.freeze(DifficultyState)
