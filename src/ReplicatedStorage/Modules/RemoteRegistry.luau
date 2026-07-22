--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local REMOTES_FOLDER_NAME = "Remotes"

local RemoteNames = table.freeze({
	InputAction = "InputAction",
	FireWeapon = "FireWeapon",
	ActivateSpecial = "ActivateSpecial",
	CombatFeedback = "CombatFeedback",
	HitFeedback = "HitFeedback",
	GameState = "GameState",
	UpgradeChoice = "UpgradeChoice",
	ResultReady = "ResultReady",
})

local ValidRemoteNames: { [string]: boolean } = {}
for _, remoteName in pairs(RemoteNames) do
	ValidRemoteNames[remoteName] = true
end

local function assertValidRemoteName(remoteName: string): ()
	if not ValidRemoteNames[remoteName] then
		error(`Unknown RemoteEvent name: {remoteName}`, 3)
	end
end

local function getOrCreateRemotesFolder(): Folder
	local existing = ReplicatedStorage:FindFirstChild(REMOTES_FOLDER_NAME)
	if existing ~= nil then
		if not existing:IsA("Folder") then
			error(
				`Expected ReplicatedStorage.{REMOTES_FOLDER_NAME} to be a Folder, found {existing.ClassName}`,
				3
			)
		end

		return existing
	end

	local remotesFolder = Instance.new("Folder")
	remotesFolder.Name = REMOTES_FOLDER_NAME
	remotesFolder.Parent = ReplicatedStorage

	return remotesFolder
end

local function findRemote(remotesFolder: Folder, remoteName: string): RemoteEvent?
	local foundRemote: RemoteEvent? = nil

	for _, child in remotesFolder:GetChildren() do
		if child.Name == remoteName then
			if not child:IsA("RemoteEvent") then
				error(
					`Expected ReplicatedStorage.{REMOTES_FOLDER_NAME}.{remoteName} to be a RemoteEvent, found {child.ClassName}`,
					3
				)
			end

			if foundRemote ~= nil then
				error(
					`Multiple RemoteEvents named ReplicatedStorage.{REMOTES_FOLDER_NAME}.{remoteName} already exist`,
					3
				)
			end

			foundRemote = child
		end
	end

	return foundRemote
end

local RemoteRegistry = {
	Names = RemoteNames,
}

function RemoteRegistry.InitializeServer(): ()
	if not RunService:IsServer() then
		error("RemoteRegistry.InitializeServer can only be called on the server", 2)
	end

	local remotesFolder = getOrCreateRemotesFolder()

	for _, remoteName in pairs(RemoteNames) do
		if findRemote(remotesFolder, remoteName) == nil then
			local remote = Instance.new("RemoteEvent")
			remote.Name = remoteName
			remote.Parent = remotesFolder
		end
	end
end

function RemoteRegistry.GetRemote(remoteName: string): RemoteEvent
	assertValidRemoteName(remoteName)

	local remotesFolder = ReplicatedStorage:WaitForChild(REMOTES_FOLDER_NAME)
	if not remotesFolder:IsA("Folder") then
		error(
			`Expected ReplicatedStorage.{REMOTES_FOLDER_NAME} to be a Folder, found {remotesFolder.ClassName}`,
			2
		)
	end

	local remote = remotesFolder:WaitForChild(remoteName)
	if not remote:IsA("RemoteEvent") then
		error(
			`Expected ReplicatedStorage.{REMOTES_FOLDER_NAME}.{remoteName} to be a RemoteEvent, found {remote.ClassName}`,
			2
		)
	end

	return remote
end

return table.freeze(RemoteRegistry)
