--!strict

local Logger = require(script.Parent.Logger)
local SharedTypes = require(script.Parent.SharedTypes)

type AircraftId = SharedTypes.AircraftId

export type AircraftRole = "BALANCED" | "SPEED" | "HEAVY" | "SPECIAL"

export type AircraftDefinition = {
	AircraftId: AircraftId,
	Label: string,
	Role: AircraftRole,
	Description: string,
	HP: number,
	MoveSpeed: number,
	MaxSpeed: number,
	RollCooldown: number,
	RollDuration: number,
	MainDamage: number,
	MissileDamage: number,
	MissileReload: number,
	CriticalRate: number,
	MoveSpeedMultiplier: number,
	FireRateMultiplier: number,
	DamageMultiplier: number,
	RollCooldownMultiplier: number,
	RollDurationMultiplier: number,
	MissileLockMultiplier: number,
	MissileDamageMultiplier: number,
	MissileCooldownMultiplier: number,
	ItemLuckMultiplier: number,
	Color: Color3,
	AccentColor: Color3,
	BodyColor: Color3,
	WingColor: Color3,
	PanelColor: Color3,
	GlowColor: Color3,
	Scale: Vector3,
	WingSpan: number,
	WingDepth: number,
	BodyScale: Vector3,
	MuzzleLeft: Vector3,
	MuzzleRight: Vector3,
	EngineLeft: number,
	EngineRight: number,
	HitRadiusMultiplier: number,
}

export type AircraftDefinitionMap = { [AircraftId]: AircraftDefinition }

local Log = Logger.new("AircraftConfig")
local BASE_MAIN_DAMAGE = 1
local BASE_MISSILE_DAMAGE = 3
local BASE_ROLL_COOLDOWN = 0.82
local BASE_ROLL_DURATION = 0.48
local BASE_MISSILE_RELOAD = 1.4
local BASE_CRITICAL_RATE = 0
local BASE_MAX_SPEED = 60

local function createDefinition(raw: {
	AircraftId: AircraftId,
	Label: string,
	Role: AircraftRole,
	Description: string,
	HP: number,
	MoveSpeedMultiplier: number,
	FireRateMultiplier: number,
	DamageMultiplier: number,
	RollCooldownMultiplier: number,
	RollDurationMultiplier: number,
	MissileLockMultiplier: number,
	MissileDamageMultiplier: number,
	MissileCooldownMultiplier: number,
	ItemLuckMultiplier: number,
	Color: Color3,
	AccentColor: Color3,
	BodyColor: Color3,
	WingColor: Color3,
	PanelColor: Color3,
	GlowColor: Color3,
	Scale: Vector3,
	WingSpan: number,
	WingDepth: number,
	BodyScale: Vector3,
	MuzzleLeft: Vector3,
	MuzzleRight: Vector3,
	EngineLeft: number,
	EngineRight: number,
	HitRadiusMultiplier: number,
}): AircraftDefinition
	return table.freeze({
		AircraftId = raw.AircraftId,
		Label = raw.Label,
		Role = raw.Role,
		Description = raw.Description,
		HP = raw.HP,
		MoveSpeed = raw.MoveSpeedMultiplier,
		MaxSpeed = BASE_MAX_SPEED * raw.MoveSpeedMultiplier,
		RollCooldown = BASE_ROLL_COOLDOWN * raw.RollCooldownMultiplier,
		RollDuration = BASE_ROLL_DURATION * raw.RollDurationMultiplier,
		MainDamage = BASE_MAIN_DAMAGE * raw.DamageMultiplier,
		MissileDamage = BASE_MISSILE_DAMAGE * raw.MissileDamageMultiplier,
		MissileReload = BASE_MISSILE_RELOAD * raw.MissileCooldownMultiplier,
		CriticalRate = BASE_CRITICAL_RATE,
		MoveSpeedMultiplier = raw.MoveSpeedMultiplier,
		FireRateMultiplier = raw.FireRateMultiplier,
		DamageMultiplier = raw.DamageMultiplier,
		RollCooldownMultiplier = raw.RollCooldownMultiplier,
		RollDurationMultiplier = raw.RollDurationMultiplier,
		MissileLockMultiplier = raw.MissileLockMultiplier,
		MissileDamageMultiplier = raw.MissileDamageMultiplier,
		MissileCooldownMultiplier = raw.MissileCooldownMultiplier,
		ItemLuckMultiplier = raw.ItemLuckMultiplier,
		Color = raw.Color,
		AccentColor = raw.AccentColor,
		BodyColor = raw.BodyColor,
		WingColor = raw.WingColor,
		PanelColor = raw.PanelColor,
		GlowColor = raw.GlowColor,
		Scale = raw.Scale,
		WingSpan = raw.WingSpan,
		WingDepth = raw.WingDepth,
		BodyScale = raw.BodyScale,
		MuzzleLeft = raw.MuzzleLeft,
		MuzzleRight = raw.MuzzleRight,
		EngineLeft = raw.EngineLeft,
		EngineRight = raw.EngineRight,
		HitRadiusMultiplier = raw.HitRadiusMultiplier,
	})
end

local FANG = createDefinition({
	AircraftId = "FANG",
	Label = "FANG",
	Role = "BALANCED",
	Description = "標準型",
	HP = 100,
	MoveSpeedMultiplier = 1,
	FireRateMultiplier = 1,
	DamageMultiplier = 1,
	RollCooldownMultiplier = 1,
	RollDurationMultiplier = 1,
	MissileLockMultiplier = 1,
	MissileDamageMultiplier = 1,
	MissileCooldownMultiplier = 1,
	ItemLuckMultiplier = 1,
	Color = Color3.fromRGB(78, 168, 255),
	AccentColor = Color3.fromRGB(255, 214, 90),
	BodyColor = Color3.fromRGB(184, 201, 216),
	WingColor = Color3.fromRGB(113, 134, 156),
	PanelColor = Color3.fromRGB(34, 50, 70),
	GlowColor = Color3.fromRGB(103, 243, 255),
	Scale = Vector3.new(1, 1, 1),
	WingSpan = 29,
	WingDepth = 4.8,
	BodyScale = Vector3.new(0.92, 1, 0.72),
	MuzzleLeft = Vector3.new(-1.6, -0.5, -12),
	MuzzleRight = Vector3.new(1.6, -0.5, -12),
	EngineLeft = -3.4,
	EngineRight = 3.4,
	HitRadiusMultiplier = 1,
})

local RAPTOR = createDefinition({
	AircraftId = "RAPTOR",
	Label = "RAPTOR",
	Role = "SPEED",
	Description = "高速型",
	HP = 75,
	MoveSpeedMultiplier = 1.35,
	FireRateMultiplier = 1,
	DamageMultiplier = 0.95,
	RollCooldownMultiplier = 0.72,
	RollDurationMultiplier = 1.15,
	MissileLockMultiplier = 1,
	MissileDamageMultiplier = 1,
	MissileCooldownMultiplier = 1,
	ItemLuckMultiplier = 1,
	Color = Color3.fromRGB(255, 77, 109),
	AccentColor = Color3.fromRGB(255, 255, 255),
	BodyColor = Color3.fromRGB(125, 16, 32),
	WingColor = Color3.fromRGB(199, 36, 56),
	PanelColor = Color3.fromRGB(230, 237, 245),
	GlowColor = Color3.fromRGB(255, 122, 140),
	Scale = Vector3.new(0.9, 0.86, 1.1),
	WingSpan = 34,
	WingDepth = 3.9,
	BodyScale = Vector3.new(0.72, 0.92, 0.58),
	MuzzleLeft = Vector3.new(-2.05, -0.5, -12),
	MuzzleRight = Vector3.new(2.05, -0.5, -12),
	EngineLeft = -2.9,
	EngineRight = 2.9,
	HitRadiusMultiplier = 0.95,
})

local BUSTER = createDefinition({
	AircraftId = "BUSTER",
	Label = "BUSTER",
	Role = "HEAVY",
	Description = "重装型",
	HP = 150,
	MoveSpeedMultiplier = 0.75,
	FireRateMultiplier = 0.9,
	DamageMultiplier = 1.2,
	RollCooldownMultiplier = 1.25,
	RollDurationMultiplier = 0.85,
	MissileLockMultiplier = 1,
	MissileDamageMultiplier = 1.15,
	MissileCooldownMultiplier = 1.05,
	ItemLuckMultiplier = 1,
	Color = Color3.fromRGB(58, 70, 90),
	AccentColor = Color3.fromRGB(255, 154, 61),
	BodyColor = Color3.fromRGB(58, 70, 90),
	WingColor = Color3.fromRGB(42, 51, 64),
	PanelColor = Color3.fromRGB(20, 27, 38),
	GlowColor = Color3.fromRGB(255, 154, 61),
	Scale = Vector3.new(1.12, 1.08, 0.98),
	WingSpan = 25,
	WingDepth = 6,
	BodyScale = Vector3.new(1.12, 1.1, 0.92),
	MuzzleLeft = Vector3.new(-2.1, -0.35, -12),
	MuzzleRight = Vector3.new(2.1, -0.35, -12),
	EngineLeft = -4,
	EngineRight = 4,
	HitRadiusMultiplier = 1.12,
})

local PHANTOM = createDefinition({
	AircraftId = "PHANTOM",
	Label = "PHANTOM",
	Role = "SPECIAL",
	Description = "特殊型",
	HP = 90,
	MoveSpeedMultiplier = 1,
	FireRateMultiplier = 0.85,
	DamageMultiplier = 0.9,
	RollCooldownMultiplier = 0.95,
	RollDurationMultiplier = 1,
	MissileLockMultiplier = 1.4,
	MissileDamageMultiplier = 1.15,
	MissileCooldownMultiplier = 0.82,
	ItemLuckMultiplier = 1,
	Color = Color3.fromRGB(23, 18, 31),
	AccentColor = Color3.fromRGB(176, 92, 255),
	BodyColor = Color3.fromRGB(23, 18, 31),
	WingColor = Color3.fromRGB(36, 22, 51),
	PanelColor = Color3.fromRGB(10, 7, 16),
	GlowColor = Color3.fromRGB(176, 92, 255),
	Scale = Vector3.new(1, 0.84, 1.04),
	WingSpan = 32,
	WingDepth = 4.2,
	BodyScale = Vector3.new(0.88, 0.92, 0.62),
	MuzzleLeft = Vector3.new(-1.95, -0.5, -12),
	MuzzleRight = Vector3.new(1.95, -0.5, -12),
	EngineLeft = -3.3,
	EngineRight = 3.3,
	HitRadiusMultiplier = 0.98,
})

local AircraftConfigs: AircraftDefinitionMap = table.freeze({
	FANG = FANG,
	RAPTOR = RAPTOR,
	BUSTER = BUSTER,
	PHANTOM = PHANTOM,
})

local RequiredFields: { [string]: string } = table.freeze({
	AircraftId = "string",
	Label = "string",
	Role = "string",
	Description = "string",
	HP = "number",
	MoveSpeed = "number",
	MaxSpeed = "number",
	RollCooldown = "number",
	RollDuration = "number",
	MainDamage = "number",
	MissileDamage = "number",
	MissileReload = "number",
	CriticalRate = "number",
	MoveSpeedMultiplier = "number",
	FireRateMultiplier = "number",
	DamageMultiplier = "number",
	RollCooldownMultiplier = "number",
	RollDurationMultiplier = "number",
	MissileLockMultiplier = "number",
	MissileDamageMultiplier = "number",
	MissileCooldownMultiplier = "number",
	ItemLuckMultiplier = "number",
	Color = "Color3",
	AccentColor = "Color3",
	BodyColor = "Color3",
	WingColor = "Color3",
	PanelColor = "Color3",
	GlowColor = "Color3",
	Scale = "Vector3",
	WingSpan = "number",
	WingDepth = "number",
	BodyScale = "Vector3",
	MuzzleLeft = "Vector3",
	MuzzleRight = "Vector3",
	EngineLeft = "number",
	EngineRight = "number",
	HitRadiusMultiplier = "number",
})

local function validateDefinition(id: AircraftId, definition: any): boolean
	if typeof(definition) ~= "table" then
		Log:Error("Aircraft data is missing.", "AircraftId:", id)
		return false
	end
	for fieldName, expectedType in RequiredFields do
		if typeof(definition[fieldName]) ~= expectedType then
			Log:Error(
				"Aircraft data type mismatch.",
				"AircraftId:",
				id,
				"Field:",
				fieldName,
				"Expected:",
				expectedType
			)
			return false
		end
	end
	if definition.AircraftId ~= id then
		Log:Error("AircraftId does not match its map key.", "AircraftId:", id)
		return false
	end
	if definition.HP <= 0 or definition.MoveSpeed <= 0 or definition.MaxSpeed <= 0 or definition.MainDamage <= 0 then
		Log:Error("Aircraft data contains a non-positive core parameter.", "AircraftId:", id)
		return false
	end
	if definition.CriticalRate < 0 or definition.CriticalRate > 1 then
		Log:Error("Aircraft CriticalRate is outside 0..1.", "AircraftId:", id)
		return false
	end
	if not table.isfrozen(definition) then
		Log:Error("Aircraft definition is not frozen.", "AircraftId:", id)
		return false
	end
	return true
end

local AIRCRAFT_IDS: { AircraftId } = table.freeze({ "FANG", "RAPTOR", "BUSTER", "PHANTOM" })
local AllDefinitionsValid = true
for _, aircraftId in AIRCRAFT_IDS do
	if not validateDefinition(aircraftId, AircraftConfigs[aircraftId]) then
		AllDefinitionsValid = false
	end
end

local AircraftConfig = {}

function AircraftConfig.GetAircraftConfig(id: any): AircraftDefinition?
	if not AircraftConfig.IsValidAircraft(id) then
		Log:Warn("Invalid AircraftId.", id)
		return nil
	end
	return AircraftConfigs[id :: AircraftId]
end

function AircraftConfig.GetAllAircraftConfigs(): AircraftDefinitionMap
	return AircraftConfigs
end

function AircraftConfig.IsValidAircraft(id: any): boolean
	return typeof(id) == "string" and AircraftConfigs[id :: AircraftId] ~= nil
end

if AllDefinitionsValid then
	Log:Info("AircraftConfig initialized.", "Count:", #AIRCRAFT_IDS)
else
	Log:Error("AircraftConfig initialization detected invalid data.")
end

return table.freeze(AircraftConfig)
