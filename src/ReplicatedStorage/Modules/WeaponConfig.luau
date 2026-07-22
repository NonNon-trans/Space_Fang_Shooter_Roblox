--!strict

local SharedTypes = require(script.Parent.SharedTypes)

type WeaponId = SharedTypes.WeaponId

export type MuzzleSettings = {
	PartName: string,
}

export type WeaponSettings = {
	WeaponId: WeaponId,
	Damage: number,
	FireInterval: number,
	ProjectileSpeed: number,
	Range: number,
	Muzzle: MuzzleSettings,
}

export type WeaponSettingsMap = { [WeaponId]: WeaponSettings }

-- TEMPORARY: LUA-019時点の戦闘試作用暫定値。正式なPC版ゲームバランス値ではない。
-- PC版の確定仕様を確認後、このConfig内の値だけを調整する。
local VulcanMuzzle: MuzzleSettings = table.freeze({
	-- FANG Model直下にある発射基準Partの名前。
	PartName = "Muzzle",
})

local Vulcan: WeaponSettings = table.freeze({
	WeaponId = "VULCAN",
	Damage = 10, -- 1発あたりのダメージ
	FireInterval = 0.1, -- seconds
	ProjectileSpeed = 240, -- studs/second
	Range = 300, -- studs
	Muzzle = VulcanMuzzle,
})

local Weapons: WeaponSettingsMap = table.freeze({
	VULCAN = Vulcan,
})

local WeaponConfig = table.freeze({
	Weapons = Weapons,
})

return WeaponConfig
