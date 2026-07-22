--!strict

local AircraftConfig = require(script.Parent.AircraftConfig)
local SharedTypes = require(script.Parent.SharedTypes)

type AircraftId = SharedTypes.AircraftId

local AircraftSelectionState = {}

local SelectedAircraft: AircraftId? = nil

function AircraftSelectionState.SetAircraft(value: any): boolean
	if not AircraftConfig.IsValidAircraft(value) then
		return false
	end
	SelectedAircraft = value :: AircraftId
	return true
end

function AircraftSelectionState.GetAircraft(): AircraftId?
	return SelectedAircraft
end

function AircraftSelectionState.Clear(): ()
	SelectedAircraft = nil
end

function AircraftSelectionState.IsSelected(): boolean
	return SelectedAircraft ~= nil
end

return table.freeze(AircraftSelectionState)
