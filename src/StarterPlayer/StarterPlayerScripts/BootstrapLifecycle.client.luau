--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Logger = require(ReplicatedStorage.Modules.Logger)
local PlayerSpawnController = require(ReplicatedStorage.Modules.PlayerSpawnController)
local MovementController = require(ReplicatedStorage.Modules.MovementController)
local RollController = require(ReplicatedStorage.Modules.RollController)
local CameraController = require(ReplicatedStorage.Modules.CameraController)
local InputController = require(ReplicatedStorage.Modules.InputController)
local ProjectileController = require(ReplicatedStorage.Modules.ProjectileController)
local HitDetectionController = require(ReplicatedStorage.Modules.HitDetectionController)
local DamageController = require(ReplicatedStorage.Modules.DamageController)
local DestructionController = require(ReplicatedStorage.Modules.DestructionController)
local SaveDataService = require(ReplicatedStorage.Modules.Save.SaveDataService)
local BattleHUDController = require(script.Parent.Controllers.UI.BattleHUDController)
local PresentationController = require(script.Parent.Controllers.UI.PresentationController)
local DifficultySelectionController = require(script.Parent.Controllers.UI.DifficultySelectionController)
local PlayModeSelectionController = require(script.Parent.Controllers.UI.PlayModeSelectionController)
local AircraftSelectionController = require(script.Parent.Controllers.UI.AircraftSelectionController)
local StageSelectionController = require(script.Parent.Controllers.UI.StageSelectionController)
local AircraftController = require(script.Parent.Controllers.Aircraft.AircraftController)
local WeaponPresentation = require(script.Parent.Controllers.Combat.WeaponPresentation)
local WeaponFireController = require(script.Parent.Controllers.Combat.WeaponFireController)
local HitFeedbackPresentation = require(script.Parent.Controllers.Combat.HitFeedbackPresentation)
local AspectRatioController = require(script.Parent.Controllers.Camera.AspectRatioController)

local Log = Logger.new("BootstrapLifecycle.Client")

local HasDestroyed = false

local function destroy(): ()
	if HasDestroyed then
		return
	end
	HasDestroyed = true

	-- Tear down in the reverse order of Bootstrap initialization.
	AspectRatioController.Destroy()
	CameraController.Destroy()
	HitFeedbackPresentation.Destroy()
	DestructionController.Destroy()
	DamageController.Destroy()
	HitDetectionController.Destroy()
	ProjectileController.Destroy()
	WeaponFireController.Destroy()
	WeaponPresentation.Destroy()
	AircraftController.Destroy()
	RollController.Destroy()
	MovementController.Destroy()
	PlayerSpawnController.Destroy()
	StageSelectionController.Destroy()
	AircraftSelectionController.Destroy()
	PlayModeSelectionController.Destroy()
	DifficultySelectionController.Destroy()
	PresentationController.Destroy()
	BattleHUDController.Destroy()
	InputController.Destroy()
	SaveDataService.Destroy()

	Log:Info("Foundation destroyed after Bootstrap removal.")
end

local bootstrap = script.Parent:WaitForChild("Bootstrap")
bootstrap.Destroying:Connect(destroy)
