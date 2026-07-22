--!strict

local SharedTypes = require(script.Parent.SharedTypes)

type PlayMode = SharedTypes.PlayMode

local VALID_PLAY_MODES: { [string]: boolean } = table.freeze({
	CAMPAIGN = true,
	STAGE_SELECT = true,
})

local PlayModeState = {}

local CurrentPlayMode: PlayMode? = nil

function PlayModeState.IsValidPlayMode(value: any): boolean
	return typeof(value) == "string" and VALID_PLAY_MODES[value] == true
end

function PlayModeState.SetMode(value: any): boolean
	if not PlayModeState.IsValidPlayMode(value) then
		return false
	end
	CurrentPlayMode = value :: PlayMode
	return true
end

function PlayModeState.GetMode(): PlayMode?
	return CurrentPlayMode
end

function PlayModeState.Clear(): ()
	CurrentPlayMode = nil
end

function PlayModeState.IsSelected(): boolean
	return CurrentPlayMode ~= nil
end

-- 第1部のAPI名との互換エイリアス。
PlayModeState.SetPlayMode = PlayModeState.SetMode
PlayModeState.GetPlayMode = PlayModeState.GetMode

return table.freeze(PlayModeState)
