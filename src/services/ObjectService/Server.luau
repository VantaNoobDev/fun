--!strict
--!native

const Players = game:GetService("Players")
const ReplicatedStorage = game:GetService("ReplicatedStorage")
const RunService = game:GetService("RunService")

const Shared = ReplicatedStorage:WaitForChild("Shared")
const Modules = Shared:WaitForChild("Modules")

const Promise = require(ReplicatedStorage.Packages.Promise)
const Signal = require(ReplicatedStorage.Packages.Signal)
-- FIX: NumberUtil is no longer needed here (IsFiniteCFrame moved to Utils); TableUtil is used for cheap counting.
const TableUtil = require(Modules.TableUtil)
const RateLimiter = require(Modules.RateLimiter)
const Network = require(ReplicatedStorage.Network.ObjectPackets)
const Utils = require(Shared.Services.ObjectService.ObjectServiceUtils)
const StateMachine = require(Modules.StateMachine)

export type ObjectInfo = {
	Id: number,
	Name: string,
	Pivot: CFrame,
	Health: number,
	MaxHealth: number,
}

type StateMachineLike = {
	Start: (self: any, ...any) -> (),
	Transition: (self: any, To: string, ...any) -> boolean,
	Is: (self: any, Target: string) -> boolean,
	Destroy: (self: any) -> (),
}

type ObjectRuntime = {
	GrabbedStates: StateMachineLike,
	InteractableStates: StateMachineLike,
}

type SignalLike<T...> = {
	Connect: (self: SignalLike<T...>, Callback: (T...) -> ()) -> any,
	Once: (self: SignalLike<T...>, Callback: (T...) -> ()) -> any,
	Fire: (self: SignalLike<T...>, T...) -> (),
	Wait: (self: SignalLike<T...>) -> T...,
}

const INTERACT_DISTANCE = 15
-- FIX (duplicated constants): comes from Utils now, shared with the client and BuildingService.
const MAX_DROP_DISTANCE = Utils.MAX_DROP_DISTANCE
const MAX_DRAG_DISPLACEMENT = 80
const INTERACTION_COOLDOWN = 0.5

const Server = {
	ObjectGrabbed = Signal.new() :: SignalLike<Player, ObjectInfo>,
	ObjectReleased = Signal.new() :: SignalLike<Player, ObjectInfo>,
	ObjectBroken = Signal.new() :: SignalLike<Player, ObjectInfo>,
}

const _objects = setmetatable({} :: { [Player]: { [number]: ObjectInfo } }, { __mode = "k" })
const _runtimes = setmetatable({} :: { [Player]: { [number]: ObjectRuntime } }, { __mode = "k" })
const _heldObjects = setmetatable({} :: { [Player]: number }, { __mode = "k" })

-- Latest client-reported position while an object is being dragged.
const _dragPivots = setmetatable({} :: { [Player]: CFrame }, { __mode = "k" })

const _limiter = RateLimiter.new(Utils.INTERACT_RATE_CAPACITY, Utils.INTERACT_RATE_REFILL)

-- FIX (unthrottled drag packets): only BeginDrag was rate limited before. DragPosition and DropObject were free,
-- and a DropObject for an object that wasn't grabbed even made the server answer with a DragRejected packet per
-- request (an exploiter could use the server as an amplifier). They share one bucket, separate from BeginDrag's.
const _dragLimiter = RateLimiter.new(Utils.DRAG_RATE_CAPACITY, Utils.DRAG_RATE_REFILL)

-- FIX (initial sync): ClientReady triggers a full snapshot, so it must not be spammable either.
const _syncLimiter = RateLimiter.new(Utils.SYNC_RATE_CAPACITY, Utils.SYNC_RATE_REFILL)

-- Private states --
local _templates: Instance? = nil
local _nextObjectId = 0
local _initPromise: any = nil

const function snapshot(Object: ObjectInfo): ObjectInfo
	return table.clone(Object)
end

-- FIX (duplicated isFiniteCFrame): removed. Utils.IsFiniteCFrame is the single shared implementation.

const function getTemplate(Name: string): Model
	assert(_templates, "ObjectService is not initialized")

	const Template = _templates:FindFirstChild(Name)
	assert(Template and Template:IsA("Model"), `Invalid object template: {Name}`)

	return Template
end

const function getPlayerObjects(Player: Player): { [number]: ObjectInfo }
	const Objects = _objects[Player]
	assert(Objects, `No object registry for {Player.Name}`)

	return Objects
end

-- FIX (expensive counting): counts a player's objects WITHOUT cloning them. BuildingService used to call
-- getObjects(), which snapshots (table.clone) every single object, just to run `Count += 1` over the result.
const function countObjects(Player: Player): number
	-- `:: any` because Luau table indexers are invariant: { [number]: ObjectInfo } doesn't match { [unknown]: unknown }.
	return TableUtil.Count(getPlayerObjects(Player) :: any)
end

const function createObjectInfo(Name: string, Pivot: CFrame): ObjectInfo
	const Template = getTemplate(Name)
	const Health = Template:GetAttribute("Health")

	assert(Utils.IsPositiveFinite(Health), `Invalid Health attribute: {Name}`)

	_nextObjectId += 1

	return {
		Id = _nextObjectId,
		Name = Name,
		Pivot = Pivot,
		Health = Health :: number,
		MaxHealth = Health :: number,
	}
end

const function getRuntime(Player: Player, Id: number): ObjectRuntime?
	const Runtimes = _runtimes[Player]
	return Runtimes and Runtimes[Id]
end

const function getRoot(Player: Player): BasePart?
	const Character = Player.Character
	const Root = Character and Character:FindFirstChild("HumanoidRootPart")

	return if Root and Root:IsA("BasePart") then Root else nil
end

const function isInRange(Player: Player, Position: Vector3, Distance: number): boolean
	const Root = getRoot(Player)

	return Root ~= nil and (Root.Position - Position).Magnitude <= Distance
end

const function rejectDrag(Player: Player, Object: ObjectInfo, Reason: string)
	Network.packets.DragRejected.sendTo({
		Id = Object.Id,
		Reason = Reason,
		Pivot = Object.Pivot,
	}, Player)
end

-- Releases the currently held object and restores its last confirmed position.
const function releaseHeldObject(Player: Player, Object: ObjectInfo, Reason: string)
	const Runtime = getRuntime(Player, Object.Id)

	_heldObjects[Player] = nil
	_dragPivots[Player] = nil

	if Runtime and Runtime.GrabbedStates:Is("Grabbed") then
		Runtime.GrabbedStates:Transition("UnGrabbed")
	end

	Network.packets.ObjectState.sendTo({
		Id = Object.Id,
		Grabbed = false,
	}, Player)

	rejectDrag(Player, Object, Reason)

	Server.ObjectReleased:Fire(Player, snapshot(Object))
end

const function createRuntime(Player: Player, Object: ObjectInfo): ObjectRuntime
	const GrabbedStates = StateMachine.new({
		Initial = "UnGrabbed",

		States = {
			UnGrabbed = {
				Transitions = { "Grabbed" },
			},

			Grabbed = {
				Transitions = { "UnGrabbed" },

				Guard = function()
					return _objects[Player] ~= nil and _objects[Player][Object.Id] ~= nil
				end,

				OnEnter = function()
					Network.packets.ObjectState.sendTo({
						Id = Object.Id,
						Grabbed = true,
					}, Player)

					Server.ObjectGrabbed:Fire(Player, snapshot(Object))
				end,
			},
		},
	})

	const InteractableStates = StateMachine.new({
		Initial = "Available",

		States = {
			Available = {
				Transitions = { "Cooldown" },
			},

			Cooldown = {
				Transitions = { "Available" },

				Timeout = {
					Duration = INTERACTION_COOLDOWN,
					To = "Available",
				},
			},
		},
	})

	GrabbedStates:Start()
	InteractableStates:Start()

	return {
		GrabbedStates = GrabbedStates,
		InteractableStates = InteractableStates,
	}
end

const function destroyRuntime(Player: Player, Id: number)
	const Runtimes = _runtimes[Player]
	const Runtime = Runtimes and Runtimes[Id]

	if not Runtime then
		return
	end

	Runtimes[Id] = nil
	Runtime.GrabbedStates:Destroy()
	Runtime.InteractableStates:Destroy()
end

const function addPlayer(Player: Player)
	if _objects[Player] then
		return
	end

	_objects[Player] = {}
	_runtimes[Player] = {}
end

const function removePlayer(Player: Player)
	const Runtimes = _runtimes[Player]

	if Runtimes then
		for Id in Runtimes do
			destroyRuntime(Player, Id)
		end
	end

	_objects[Player] = nil
	_runtimes[Player] = nil
	_heldObjects[Player] = nil
	_dragPivots[Player] = nil

	_limiter:Remove(Player)
	_dragLimiter:Remove(Player)
	_syncLimiter:Remove(Player)
end

const function onBeginDrag(Id: number, Player: Player?)
	if not Player or Player.Parent == nil then
		return
	end

	const Objects = _objects[Player]
	const Object = Objects and Objects[Id]
	const Runtime = getRuntime(Player, Id)

	if not Object or not Runtime then
		return
	end

	if not _limiter:Allow(Player) then
		rejectDrag(Player, Object, "Interaction rate limit reached")
		return
	end

	if not isInRange(Player, Object.Pivot.Position, INTERACT_DISTANCE) then
		rejectDrag(Player, Object, "Object is too far away")
		return
	end

	if _heldObjects[Player] ~= nil then
		rejectDrag(Player, Object, "You are already dragging an object")
		return
	end

	if not Runtime.InteractableStates:Is("Available") then
		rejectDrag(Player, Object, "Object is on cooldown")
		return
	end

	if Runtime.GrabbedStates:Is("Grabbed") or not Runtime.GrabbedStates:Transition("Grabbed") then
		rejectDrag(Player, Object, "Object is already grabbed")
		return
	end

	_heldObjects[Player] = Id
	_dragPivots[Player] = Object.Pivot

	Runtime.InteractableStates:Transition("Cooldown")
end

-- Receives the current local drag position from the client.
const function onDragPosition(Data: { Id: number, Pivot: CFrame }, Player: Player?)
	if not Player or Player.Parent == nil then
		return
	end

	-- FIX: rate limited. Silent on purpose: answering a flood would just move the spam to our outgoing traffic.
	if not _dragLimiter:Allow(Player) then
		return
	end

	const Objects = _objects[Player]
	const Object = Objects and Objects[Data.Id]
	const Runtime = getRuntime(Player, Data.Id)

	if not Object or not Runtime then
		return
	end

	if _heldObjects[Player] ~= Data.Id or not Runtime.GrabbedStates:Is("Grabbed") then
		return
	end

	if not Utils.IsFiniteCFrame(Data.Pivot) then
		releaseHeldObject(Player, Object, "Invalid drag position")
		return
	end

	const NewPosition = Data.Pivot.Position
	const Displacement = (NewPosition - Object.Pivot.Position).Magnitude

	if Displacement > MAX_DRAG_DISPLACEMENT then
		releaseHeldObject(Player, Object, "Maximum drag displacement exceeded")
		return
	end

	if not isInRange(Player, NewPosition, MAX_DROP_DISTANCE) then
		releaseHeldObject(Player, Object, "Dragged object is too far away")
		return
	end

	-- Keep this separate from Object.Pivot.
	-- Object.Pivot remains the last confirmed position until the object is dropped.
	_dragPivots[Player] = Data.Pivot
end

const function onDropObject(Data: { Id: number, Pivot: CFrame }, Player: Player?)
	if not Player or Player.Parent == nil then
		return
	end

	-- FIX: rate limited, and silent (no DragRejected reply) when over the limit so it can't be used as an amplifier.
	-- A legit client sends at most one drop per drag, so it never reaches this. If a drop is ever swallowed the
	-- Heartbeat distance check in updateHeldObjects still releases the object, so nothing stays grabbed forever.
	if not _dragLimiter:Allow(Player) then
		return
	end

	const Objects = _objects[Player]
	const Object = Objects and Objects[Data.Id]
	const Runtime = getRuntime(Player, Data.Id)

	if not Object or not Runtime then
		return
	end

	if not Runtime.GrabbedStates:Is("Grabbed") or _heldObjects[Player] ~= Data.Id then
		rejectDrag(Player, Object, "Object is not currently grabbed")
		return
	end

	if not Utils.IsFiniteCFrame(Data.Pivot) then
		releaseHeldObject(Player, Object, "Invalid drop position")
		return
	end

	const NewPosition = Data.Pivot.Position
	const Displacement = (NewPosition - Object.Pivot.Position).Magnitude

	if Displacement > MAX_DRAG_DISPLACEMENT then
		releaseHeldObject(Player, Object, "Maximum drag displacement exceeded")
		return
	end

	if not isInRange(Player, NewPosition, MAX_DROP_DISTANCE) then
		releaseHeldObject(Player, Object, "Drop position is out of range")
		return
	end

	Object.Pivot = Data.Pivot

	_heldObjects[Player] = nil
	_dragPivots[Player] = nil

	Runtime.GrabbedStates:Transition("UnGrabbed")

	Network.packets.ObjectState.sendTo({
		Id = Object.Id,
		Grabbed = false,
	}, Player)

	Network.packets.ObjectPosition.sendTo({
		Id = Object.Id,
		Pivot = Object.Pivot,
	}, Player)

	Server.ObjectReleased:Fire(Player, snapshot(Object))
end

-- FIX (initial sync gap): the client says "my listeners are registered". We re-send every object we already have
-- (the SpawnObject packets that may have been lost because the client wasn't listening yet) and then acknowledge.
-- It is safe to run more than once: the client ignores SpawnObject for Ids it already has, so the client's
-- retry loop can't create duplicates.
const function onClientReady(_Data: any, Player: Player?)
	if not Player or Player.Parent == nil then
		return
	end

	if not _syncLimiter:Allow(Player) then
		return
	end

	const Objects = _objects[Player]

	if not Objects then
		return -- addPlayer hasn't run yet; the client will retry
	end

	for _, Object in Objects do
		Network.packets.SpawnObject.sendTo({
			Id = Object.Id,
			Name = Object.Name,
			Pivot = Object.Pivot,
			Health = Object.Health,
		}, Player)
	end

	Network.packets.SyncComplete.sendTo(nil, Player)
end

-- Continuously checks the latest client-reported drag position.
const function updateHeldObjects()
	for Player, Id in _heldObjects :: any do -- Any because it errors inside vscode --
		const Objects = _objects[Player]
		const Object = Objects and Objects[Id]

		if not Object then
			_heldObjects[Player] = nil
			_dragPivots[Player] = nil
			continue
		end

		const DragPivot = _dragPivots[Player] or Object.Pivot

		-- Judged by the position the client REPORTS for the held object (what the player sees), not by where the
		-- server last confirmed it, so a crate carried next to the player stays held while they walk.
		if not isInRange(Player, DragPivot.Position, MAX_DROP_DISTANCE) then
			releaseHeldObject(Player, Object, "You moved too far away from the object")
		end
	end
end

function Server.getObject(Player: Player, Id: number): ObjectInfo?
	const Objects = _objects[Player]
	const Object = Objects and Objects[Id]

	return if Object then snapshot(Object) else nil
end

function Server.getObjects(Player: Player): { [number]: ObjectInfo }
	const Objects = getPlayerObjects(Player)
	const Result = {}

	for Id, Object in Objects do
		Result[Id] = snapshot(Object)
	end

	return Result
end

-- FIX (expensive counting): cheap count, no cloning. Used by BuildingService instead of getObjects().
function Server.getObjectCount(Player: Player): number
	return countObjects(Player)
end

function Server.isObjectGrabbed(Player: Player, Id: number): boolean
	const Runtime = getRuntime(Player, Id)

	return Runtime ~= nil and Runtime.GrabbedStates:Is("Grabbed")
end

function Server.spawnObject(Player: Player, Name: string, Pivot: CFrame)
	return Promise.try(function()
		local Objects = getPlayerObjects(Player)

		-- Enforce the per-player object limit.
		if countObjects(Player) >= Utils.MAX_OBJECTS_PER_PLAYER then
			local OldestId: number? = nil

			-- Object IDs increase monotonically, so the lowest ID
			-- belonging to this player is their oldest object.
			for Id in Objects do
				if OldestId == nil or Id < OldestId then
					OldestId = Id
				end
			end

			if OldestId ~= nil then
				Server.despawnObject(Player, OldestId)
			end
		end

		-- Create the new object after removing the oldest one.
		local Object = createObjectInfo(Name, Pivot)

		Objects[Object.Id] = Object
		_runtimes[Player][Object.Id] = createRuntime(Player, Object)

		Network.packets.SpawnObject.sendTo({
			Id = Object.Id,
			Name = Object.Name,
			Pivot = Object.Pivot,
			Health = Object.Health,
		}, Player)

		return snapshot(Object)
	end)
end

function Server.despawnObject(Player: Player, Id: number): ()
	const Objects = _objects[Player]

	if not Objects or not Objects[Id] then
		return
	end

	if _heldObjects[Player] == Id then
		_heldObjects[Player] = nil
		_dragPivots[Player] = nil
	end

	destroyRuntime(Player, Id)
	Objects[Id] = nil

	Network.packets.RemoveObject.sendTo(Id, Player)
end

function Server.damageObject(Player: Player, Id: number, Amount: number)
	return Promise.try(function()
		assert(Utils.IsPositiveFinite(Amount), "Invalid damage amount")

		const Objects = getPlayerObjects(Player)
		const Object = Objects[Id]

		assert(Object, `Object {Id} does not exist`)

		Object.Health = math.max(0, Object.Health - Amount)

		const Broken = Object.Health <= 0

		Network.packets.UpdateObject.sendTo({
			Id = Object.Id,
			Health = Object.Health,
			Broken = Broken,
		}, Player)

		if Broken then
			if _heldObjects[Player] == Id then
				_heldObjects[Player] = nil
				_dragPivots[Player] = nil
			end

			destroyRuntime(Player, Id)
			Objects[Id] = nil

			Server.ObjectBroken:Fire(Player, snapshot(Object))
		end

		return Object.Health
	end)
end

function Server.init()
	if _initPromise then
		return _initPromise
	end

	_initPromise = Promise.try(function()
		_templates = Utils.GetTemplateFolder()

		Network.packets.BeginDrag.listen(onBeginDrag)
		Network.packets.DragPosition.listen(onDragPosition)
		Network.packets.DropObject.listen(onDropObject)
		Network.packets.ClientReady.listen(onClientReady) -- FIX: initial sync handshake

		RunService.Heartbeat:Connect(updateHeldObjects)

		Players.PlayerAdded:Connect(addPlayer)
		Players.PlayerRemoving:Connect(removePlayer)

		for _, Player in Players:GetPlayers() do
			addPlayer(Player)
		end
	end)

	return _initPromise
end

return table.freeze(Server)
