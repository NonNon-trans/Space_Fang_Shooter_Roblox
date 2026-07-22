--!strict

local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Modules = ReplicatedStorage.Modules

local Logger = require(Modules.Logger)
local WeaponConfig = require(Modules.WeaponConfig)

type MuzzleInstance = BasePart | Attachment

local Log = Logger.new("WeaponPresentation")
local VULCAN: WeaponConfig.WeaponSettings = WeaponConfig.Weapons.VULCAN

local PRESENTATION_FOLDER_NAME = "SpaceFangWeaponPresentation"
local FIRE_SOUND_NAME = "FireSound"
local PROJECTILE_LIFETIME_SECONDS = 0.18
local PROJECTILE_LENGTH_STUDS = 3
local PROJECTILE_THICKNESS_STUDS = 0.18
local MUZZLE_FLASH_LIFETIME_SECONDS = 0.06
local MUZZLE_FLASH_SIZE_STUDS = 0.8
local CLEANUP_MARGIN_SECONDS = 0.05

local WeaponPresentation = {}

local FangModel: Model? = nil
local Muzzle: MuzzleInstance? = nil
local FireSound: Sound? = nil
local PresentationFolder: Folder? = nil
local Initialized = false
local Enabled = false
local DidWarnMissingMuzzle = false

local function isFinitePositive(value: number): boolean
	return value == value and value > 0 and value < math.huge
end

local function findFangModel(): Model?
	local stageRoot = Workspace:FindFirstChild("StageRoot")
	local aircrafts = if stageRoot ~= nil then stageRoot:FindFirstChild("Aircrafts") else nil
	local candidate = if aircrafts ~= nil then aircrafts:FindFirstChild("FANG") else nil

	if candidate == nil or not candidate:IsA("Model") then
		Log:Warn("Workspace.StageRoot.Aircrafts.FANGがModelとして見つかりません")
		return nil
	end

	if candidate.PrimaryPart == nil then
		Log:Warn("FANGのPrimaryPartが設定されていないため、発射演出を初期化できません")
		return nil
	end

	return candidate
end

local function findMuzzle(model: Model): MuzzleInstance?
	local muzzleName = VULCAN.Muzzle.PartName
	local candidate = model:FindFirstChild(muzzleName, true)
	if candidate == nil then
		candidate = model:WaitForChild(muzzleName, 5)
	end

	if candidate ~= nil and (candidate:IsA("BasePart") or candidate:IsA("Attachment")) then
		return candidate
	end

	Log:Warn(`FANG内の{muzzleName}がBasePartまたはAttachmentとして見つかりません。発射演出をスキップします`)
	DidWarnMissingMuzzle = true
	return nil
end

local function findFireSound(model: Model, muzzle: MuzzleInstance?): Sound?
	local candidate: Instance? = nil
	if muzzle ~= nil then
		candidate = muzzle:FindFirstChild(FIRE_SOUND_NAME)
	end

	if candidate == nil then
		candidate = model:FindFirstChild(FIRE_SOUND_NAME, true)
	end

	if candidate ~= nil and candidate:IsA("Sound") and candidate.SoundId ~= "" then
		return candidate
	end

	Log:Debug("有効なFireSoundが存在しないため、VULCAN発射音は無効です")
	return nil
end

local function createPresentationFolder(): Folder
	local folder = Instance.new("Folder")
	folder.Name = PRESENTATION_FOLDER_NAME
	folder.Parent = Workspace
	return folder
end

local function getMuzzleCFrame(muzzle: MuzzleInstance): CFrame
	if muzzle:IsA("Attachment") then
		return muzzle.WorldCFrame
	end

	return muzzle.CFrame
end

local function createVisualPart(name: string, color: Color3, size: Vector3, cframe: CFrame): Part?
	local folder = PresentationFolder
	if folder == nil or folder.Parent == nil then
		return nil
	end

	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = false
	part.Material = Enum.Material.Neon
	part.Color = color
	part.Size = size
	part.CFrame = cframe
	part.Parent = folder
	return part
end

local function showMuzzleFlash(muzzleCFrame: CFrame): ()
	local forward = muzzleCFrame.LookVector
	local flashPosition = muzzleCFrame.Position + forward * (MUZZLE_FLASH_SIZE_STUDS * 0.5)
	local flash = createVisualPart(
		"VulcanMuzzleFlash",
		Color3.fromRGB(255, 225, 120),
		Vector3.one * MUZZLE_FLASH_SIZE_STUDS,
		CFrame.new(flashPosition)
	)
	if flash == nil then
		return
	end

	flash.Shape = Enum.PartType.Ball
	local tween = TweenService:Create(
		flash,
		TweenInfo.new(MUZZLE_FLASH_LIFETIME_SECONDS, Enum.EasingStyle.Linear),
		{
			Size = Vector3.one * 0.1,
			Transparency = 1,
		}
	)
	tween:Play()
	Debris:AddItem(flash, MUZZLE_FLASH_LIFETIME_SECONDS + CLEANUP_MARGIN_SECONDS)
end

local function showTemporaryProjectile(muzzleCFrame: CFrame): ()
	local forward = muzzleCFrame.LookVector
	local startPosition = muzzleCFrame.Position + forward * (PROJECTILE_LENGTH_STUDS * 0.5)
	local startCFrame = CFrame.lookAt(startPosition, startPosition + forward)
	local projectile = createVisualPart(
		"VulcanVisualProjectile",
		Color3.fromRGB(120, 225, 255),
		Vector3.new(PROJECTILE_THICKNESS_STUDS, PROJECTILE_THICKNESS_STUDS, PROJECTILE_LENGTH_STUDS),
		startCFrame
	)
	if projectile == nil then
		return
	end

	local travelDistance = math.min(VULCAN.Range, VULCAN.ProjectileSpeed * PROJECTILE_LIFETIME_SECONDS)
	local targetPosition = startPosition + forward * travelDistance
	local targetCFrame = CFrame.lookAt(targetPosition, targetPosition + forward)
	local tween = TweenService:Create(
		projectile,
		TweenInfo.new(PROJECTILE_LIFETIME_SECONDS, Enum.EasingStyle.Linear),
		{
			CFrame = targetCFrame,
			Transparency = 1,
		}
	)
	tween:Play()
	Debris:AddItem(projectile, PROJECTILE_LIFETIME_SECONDS + CLEANUP_MARGIN_SECONDS)
end

local function presentVulcanShot(): boolean
	if not Initialized or not Enabled then
		return false
	end

	local muzzle = Muzzle
	if muzzle == nil or muzzle.Parent == nil then
		if not DidWarnMissingMuzzle then
			DidWarnMissingMuzzle = true
			Log:Warn("VULCANのMuzzleが失われたため、発射演出をスキップします")
		end
		return false
	end

	local readSucceeded, muzzleCFrameValue = pcall(getMuzzleCFrame, muzzle)
	if not readSucceeded or typeof(muzzleCFrameValue) ~= "CFrame" then
		return false
	end
	local muzzleCFrame = muzzleCFrameValue :: CFrame
	showMuzzleFlash(muzzleCFrame)
	showTemporaryProjectile(muzzleCFrame)

	local sound = FireSound
	if sound ~= nil and sound.Parent ~= nil and sound.SoundId ~= "" then
		sound:Play()
	end

	return true
end

function WeaponPresentation.Initialize(): ()
	if Initialized then
		return
	end

	if not isFinitePositive(VULCAN.ProjectileSpeed)
		or not isFinitePositive(VULCAN.Range)
	then
		Log:Warn("WeaponConfig.Weapons.VULCANのPresentation用設定値が不正です")
		return
	end

	local model = findFangModel()
	if model == nil then
		return
	end

	FangModel = model
	Muzzle = findMuzzle(model)
	FireSound = findFireSound(model, Muzzle)
	PresentationFolder = createPresentationFolder()
	Enabled = true
	Initialized = true

	Log:Debug("VULCAN発射演出を初期化しました")
end

function WeaponPresentation.PresentVulcanShot(): boolean
	return presentVulcanShot()
end

function WeaponPresentation.SetEnabled(enabled: boolean): ()
	if not enabled then
		Enabled = false
		return
	end

	if Enabled then
		return
	end

	if not Initialized then
		WeaponPresentation.Initialize()
		return
	end

	Enabled = true
end

function WeaponPresentation.Destroy(): ()
	local folder = PresentationFolder
	if folder ~= nil then
		folder:Destroy()
	end

	FangModel = nil
	Muzzle = nil
	FireSound = nil
	PresentationFolder = nil
	Enabled = false
	Initialized = false
	DidWarnMissingMuzzle = false

	Log:Debug("VULCAN発射演出を破棄しました")
end

return WeaponPresentation
