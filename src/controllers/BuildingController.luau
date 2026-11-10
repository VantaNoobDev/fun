--!strict
--!native

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Network = require(ReplicatedStorage:WaitForChild("Network"):WaitForChild("BuildingPackets"))
local Signal = require(ReplicatedStorage:WaitForChild("Packages"):WaitForChild("Signal"))

local BuildingController = {
	SpawnResult = Signal.new(),
}

local _initialized = false
local _requestId = 0

function BuildingController.SpawnObject(Name: string, Pivot: CFrame): number?
	if not _initialized then
		warn("[BuildingController] Controller has not been initialized")
		return nil
	end

	if Name == "" then
		warn("[BuildingController] Object name cannot be empty")
		return nil
	end

	_requestId = (_requestId % 4294967295) + 1

	local RequestId = _requestId

	Network.packets.SpawnObject.send({
		RequestId = RequestId,
		Name = Name,
		Pivot = Pivot,
	})

	return RequestId
end

function BuildingController.init(): ()
	if _initialized then
		return
	end

	_initialized = true

	Network.packets.SpawnObjectResult.listen(function(Data)
		BuildingController.SpawnResult:Fire(Data.RequestId, Data.Success, Data.ObjectId, Data.Reason)
	end)
end

return table.freeze(BuildingController)
