--!strict
--!native

const ReplicatedStorage = game:GetService("ReplicatedStorage")

const Network = require(ReplicatedStorage:WaitForChild("Network"):WaitForChild("BuildingPackets"))

const BuildingService = {}

-- Private states --
local _initialized = false
local _requestId = 0

const _placementResult = Instance.new("BindableEvent")

BuildingService.PlacementResult = _placementResult.Event

function BuildingService.PlaceObject(Name: string, Pivot: CFrame): number?
	if not _initialized then
		warn("[BuildingService] Service has not been initialized.")
		return nil
	end

	if Name == "" then
		warn("[BuildingService] Object name cannot be empty.")
		return nil
	end

	_requestId = (_requestId % 4294967295) + 1

	const RequestId = _requestId

	Network.packets.SpawnObject.send({
		RequestId = RequestId,
		Name = Name,
		Pivot = Pivot,
	})

	return RequestId
end

function BuildingService.Init()
	if _initialized then
		return
	end

	_initialized = true

	Network.packets.SpawnObjectResult.listen(function(Data)
		_placementResult:Fire(Data.RequestId, Data.Success, Data.Reason)
	end)
end

return BuildingService
