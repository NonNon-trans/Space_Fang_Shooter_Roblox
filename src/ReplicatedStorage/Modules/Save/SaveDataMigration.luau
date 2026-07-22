--!strict

local SaveDataMigration = {}

function SaveDataMigration.Migrate(value: any, _targetVersion: number): any
	return value
end

return table.freeze(SaveDataMigration)
