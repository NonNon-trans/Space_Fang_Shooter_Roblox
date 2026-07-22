--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CameraSystem = require(ReplicatedStorage.Modules.CameraController)

export type WorldBounds = CameraSystem.WorldBounds

local CameraController = {}

function CameraController.Initialize(): ()
	CameraSystem.Initialize()
end

function CameraController.SetFollowTarget(target: any): boolean
	return CameraSystem.SetFollowTarget(target)
end

function CameraController.SetOffset(offset: any): boolean
	return CameraSystem.SetOffset(offset)
end

function CameraController.Update(deltaTime: any): boolean
	return CameraSystem.Update(deltaTime)
end

function CameraController.Enable(): boolean
	return CameraSystem.Enable()
end

function CameraController.Disable(): boolean
	return CameraSystem.Disable()
end

function CameraController.SetEnabled(enabled: boolean): ()
	if enabled then
		CameraSystem.Enable()
	else
		CameraSystem.Disable()
	end
end

function CameraController.IsEnabled(): boolean
	return CameraSystem.IsEnabled()
end

function CameraController.GetCurrentCameraCFrame(): CFrame?
	return CameraSystem.GetCurrentCameraCFrame()
end

function CameraController.SetDisplayAdjustment(distanceScale: any, fieldOfViewOffset: any): boolean
	return CameraSystem.SetDisplayAdjustment(distanceScale, fieldOfViewOffset)
end

function CameraController.GetSafeAircraftBounds(): WorldBounds?
	return CameraSystem.GetSafeAircraftBounds()
end

function CameraController.Reset(): ()
	CameraSystem.Reset()
end

function CameraController.Destroy(): ()
	CameraSystem.Destroy()
end

return CameraController
