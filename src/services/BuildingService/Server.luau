--!strict
--!native

const Players = game:GetService("Players")
const ReplicatedStorage = game:GetService("ReplicatedStorage")
const ServerScriptService = game:GetService("ServerScriptService")

const Shared = ReplicatedStorage:WaitForChild("Shared")
const Modules = Shared:WaitForChild("Modules")

const NumberUtil = require(Modules.NumberUtil)
const RateLimiter = require(Modules.RateLimiter)
const Signal = require(ReplicatedStorage.Packages.Signal)
const Network = require(ReplicatedStorage.Network.BuildingPackets)
const ObjectUtils = require(Shared.Services.ObjectService.ObjectServiceUtils)
const ObjectService = require(ServerScriptService.Services.ObjectService.ObjectServiceServer)

-- This service only authorizes and creates placeable objects.
-- Dragging itself is handled by DragDetector in the client ObjectService.

type ObjectInfo = ObjectService.ObjectInfo

type SpawnRequest = {
	RequestId: number,
	Name: string,
	Pivot: CFrame,
}

type SignalLike<T...> = {
	Connect: (self: SignalLike<T...>, Callback: (T...) -> ()) -> any,
	Once: (self: SignalLike<T...>, Callback: (T...) -> ()) -> any,
	Fire: (self: SignalLike<T...>, T...) -> (),
	Wait: (self: SignalLike<T...>) -> T...,
}

const MAX_SPAWN_DISTANCE = 40
const MAX_OBJECTS_PER_PLAYER = 100
const SPAWN_RATE_CAPACITY = 5
const SPAWN_RATE_REFILL = 2

const BuildingService = {
	ObjectSpawned = Signal.new() :: SignalLike<Player, ObjectInfo>,
}

const _limiter = RateLimiter.new(SPAWN_RATE_CAPACITY, SPAWN_RATE_REFILL)

-- Private states --
local _templates: Instance? = nil
local _initPromise: any = nil

const function isFiniteCFrame(Pivot: CFrame): boolean
	const Components = { Pivot:GetComponents() }
	for _, Component in Components do
		if not NumberUtil.IsFinite(Component) then
			return false
		end
	end

	return true
end

const function sendResult(Player: Player, RequestId: number, Success: boolean, ObjectId: number?, Reason: string?)
	Network.packets.SpawnObjectResult.sendTo({
		RequestId = RequestId,
		Success = Success,
		ObjectId = ObjectId or 0,
		Reason = Reason or "",
	}, Player)
end

const function getPlaceableTemplate(Name: string): Model?
	const Template = _templates and _templates:FindFirstChild(Name)

	if Template and Template:IsA("Model") and Template:GetAttribute("Placeable") == true then
		return Template
	end

	return nil
end

const function isInRange(Player: Player, Position: Vector3): boolean
	const Character = Player.Character
	const Root = Character and Character:FindFirstChild("HumanoidRootPart")

	if not Root or not Root:IsA("BasePart") then
		return false
	end

	return (Root.Position - Position).Magnitude <= MAX_SPAWN_DISTANCE
end

const function onSpawnObject(Request: SpawnRequest, Player: Player?)
	if not Player or Player.Parent == nil then
		return
	end

	if not _limiter:Allow(Player) then
		sendResult(Player, Request.RequestId, false, nil, "Spawn rate limit reached")
		return
	end

	if Request.RequestId == 0 or Request.Name == "" or not isFiniteCFrame(Request.Pivot) then
		sendResult(Player, Request.RequestId, false, nil, "Invalid spawn request")
		return
	end

	const Template = getPlaceableTemplate(Request.Name)

	if not Template then
		sendResult(Player, Request.RequestId, false, nil, "Object is not placeable")
		return
	end

	if not isInRange(Player, Request.Pivot.Position) then
		sendResult(Player, Request.RequestId, false, nil, "Spawn position is too far away")
		return
	end

	const Objects = ObjectService.getObjects(Player)
	local Count = 0

	for _ in Objects do
		Count += 1
	end

	if Count >= MAX_OBJECTS_PER_PLAYER then
		sendResult(Player, Request.RequestId, false, nil, "Object limit reached")
		return
	end

	ObjectService.spawnObject(Player, Request.Name, Request.Pivot)
		:andThen(function(Info: ObjectInfo)
			BuildingService.ObjectSpawned:Fire(Player, Info)
			sendResult(Player, Request.RequestId, true, Info.Id, nil)
		end)
		:catch(function(Error: any)
			warn(`[BuildingService] Failed to spawn {Request.Name} for {Player.Name}: {tostring(Error)}`)
			sendResult(Player, Request.RequestId, false, nil, "Failed to spawn object")
		end)
end

const function removePlayer(Player: Player)
	_limiter:Remove(Player)
end

function BuildingService.removeObject(Player: Player, Id: number): ()
	ObjectService.despawnObject(Player, Id)
end

function BuildingService.getSpawnedCount(Player: Player): number
	const Objects = ObjectService.getObjects(Player)
	local Count = 0

	for _ in Objects do
		Count += 1
	end

	return Count
end

function BuildingService.init()
	if _initPromise then
		return _initPromise
	end

	_initPromise = ObjectService.init():andThen(function()
		_templates = ObjectUtils.GetTemplateFolder()

		Network.packets.SpawnObject.listen(onSpawnObject)
		Players.PlayerRemoving:Connect(removePlayer)
	end)

	return _initPromise
end

return table.freeze(BuildingService)
