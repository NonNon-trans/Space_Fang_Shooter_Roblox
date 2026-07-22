--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Modules = ReplicatedStorage.Modules
local Logger = require(Modules.Logger)
local RemoteRegistry = require(Modules.RemoteRegistry)
local WeaponFireController = require(Modules.WeaponFireController)
local WeaponPresentation = require(script.Parent.WeaponPresentation)

local Log = Logger.new("WeaponFireBridge")

local Bridge = {}
local FireWeaponRemote: RemoteEvent? = nil
local FireDisconnect: (() -> ())? = nil
local DidLogStudioFireRequest = false
local DidWarnRemoteFailure = false

local function sendFireRequest(request: any): ()
	WeaponPresentation.PresentVulcanShot()
	local remote = FireWeaponRemote
	if remote == nil then
		return
	end
	local succeeded, failureReason = pcall(function(): ()
		remote:FireServer(request.WeaponType)
	end)
	if not succeeded then
		if not DidWarnRemoteFailure then
			DidWarnRemoteFailure = true
			Log:Warn("FireWeapon request failed.", failureReason)
		end
		return
	end
	if RunService:IsStudio() and not DidLogStudioFireRequest then
		DidLogStudioFireRequest = true
		Log:Debug("FireWeapon request sent.", "WeaponId:", request.WeaponType)
	end
end

function Bridge.Initialize(stateMachine: any): boolean
	if not WeaponFireController.Initialize(stateMachine) then
		return false
	end
	if FireDisconnect == nil then
		FireWeaponRemote = RemoteRegistry.GetRemote(RemoteRegistry.Names.FireWeapon)
		FireDisconnect = WeaponFireController.OnFireRequested(sendFireRequest)
	end
	return true
end

function Bridge.Destroy(): ()
	if FireDisconnect ~= nil then
		FireDisconnect()
		FireDisconnect = nil
	end
	FireWeaponRemote = nil
	DidLogStudioFireRequest = false
	DidWarnRemoteFailure = false
	WeaponFireController.Destroy()
end

setmetatable(Bridge, { __index = WeaponFireController })

return Bridge
