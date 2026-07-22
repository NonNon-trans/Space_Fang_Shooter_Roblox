--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Logger = require(ReplicatedStorage.Modules.Logger)
local CharacterService = require(script.Parent.Systems.CharacterService)
local ScoreService = require(script.Parent.Systems.ScoreService)
local ProjectilePool = require(script.Parent.Systems.ProjectilePool)
local DamageService = require(script.Parent.Systems.DamageService)
local TargetEnemyService = require(script.Parent.Systems.TargetEnemyService)
local EnemyDestructionService = require(script.Parent.Systems.EnemyDestructionService)
local ProjectileService = require(script.Parent.Systems.ProjectileService)
local CombatService = require(script.Parent.Systems.CombatService)

local Log = Logger.new("BootstrapLifecycle.Server")

local HasDestroyed = false

local function destroy(): ()
	if HasDestroyed then
		return
	end
	HasDestroyed = true

	CombatService.Destroy()
	ProjectileService.Destroy()
	EnemyDestructionService.Destroy()
	TargetEnemyService.Destroy()
	DamageService.Destroy()
	ProjectilePool.Destroy()
	ScoreService.Destroy()
	CharacterService.Destroy()

	Log:Info("Foundation destroyed.")
end

game:BindToClose(destroy)

local bootstrap = script.Parent:WaitForChild("Bootstrap")
bootstrap.Destroying:Connect(destroy)
