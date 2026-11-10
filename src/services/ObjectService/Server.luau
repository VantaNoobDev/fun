--!strict
--!native

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Modules = Shared:WaitForChild("Modules")

local Promise = require(ReplicatedStorage.Packages.Promise)
local Signal = require(ReplicatedStorage.Packages.Signal)
local NumberUtil = require(Modules.NumberUtil)
local RateLimiter = require(Modules.RateLimiter)
local Network = require(ReplicatedStorage.Network.ObjectPackets)
local Utils = require(Shared.Services.ObjectService.ObjectServiceUtils)
local StateMachine = require(Modules.StateMachine)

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

local INTERACT_DISTANCE = 15
local MAX_DROP_DISTANCE = 40
local MAX_DRAG_DISPLACEMENT = 80
local INTERACTION_COOLDOWN = 0.5

local Server = {
	ObjectGrabbed = Signal.new() :: SignalLike<Player, ObjectInfo>,
	ObjectReleased = Signal.new() :: SignalLike<Player, ObjectInfo>,
	ObjectBroken = Signal.new() :: SignalLike<Player, ObjectInfo>,
}

local _objects = setmetatable({} :: { [Player]: { [number]: ObjectInfo } }, { __mode = "k" })
local _runtimes = setmetatable({} :: { [Player]: { [number]: ObjectRuntime } }, { __mode = "k" })
local _heldObjects = setmetatable({} :: { [Player]: number }, { __mode = "k" })
local _limiter = RateLimiter.new(Utils.INTERACT_RATE_CAPACITY, Utils.INTERACT_RATE_REFILL)

local _templates: Instance? = nil
local _nextObjectId = 0
local _initPromise: any = nil

local function snapshot(Object: ObjectInfo): ObjectInfo
	return table.clone(Object)
end

local function isFiniteCFrame(Pivot: CFrame): boolean
	local Components = { Pivot:GetComponents() }
	for _, Component in Components do
		if not NumberUtil.IsFinite(Component) then
			return false
		end
	end

	return true
end

local function getTemplate(Name: string): Model
	assert(_templates, "ObjectService is not initialized")

	local Template = _templates:FindFirstChild(Name)
	assert(Template and Template:IsA("Model"), `Invalid object template: {Name}`)

	return Template
end

local function getPlayerObjects(Player: Player): { [number]: ObjectInfo }
	local Objects = _objects[Player]
	assert(Objects, `No object registry for {Player.Name}`)

	return Objects
end

local function createObjectInfo(Name: string, Pivot: CFrame): ObjectInfo
	local Template = getTemplate(Name)
	local Health = Template:GetAttribute("Health")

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

local function getRuntime(Player: Player, Id: number): ObjectRuntime?
	local Runtimes = _runtimes[Player]
	return Runtimes and Runtimes[Id]
end

local function getRoot(Player: Player): BasePart?
	local Character = Player.Character
	local Root = Character and Character:FindFirstChild("HumanoidRootPart")

	return if Root and Root:IsA("BasePart") then Root else nil
end

local function isInRange(Player: Player, Position: Vector3, Distance: number): boolean
	local Root = getRoot(Player)
	return Root ~= nil and (Root.Position - Position).Magnitude <= Distance
end

local function rejectDrag(Player: Player, Object: ObjectInfo, Reason: string)
	Network.packets.DragRejected.sendTo({
		Id = Object.Id,
		Reason = Reason,
		Pivot = Object.Pivot,
	}, Player)
end

local function createRuntime(Player: Player, Object: ObjectInfo): ObjectRuntime
	local GrabbedStates = StateMachine.new({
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

	local InteractableStates = StateMachine.new({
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

local function destroyRuntime(Player: Player, Id: number)
	local Runtimes = _runtimes[Player]
	local Runtime = Runtimes and Runtimes[Id]

	if not Runtime then
		return
	end

	Runtimes[Id] = nil
	Runtime.GrabbedStates:Destroy()
	Runtime.InteractableStates:Destroy()
end

local function addPlayer(Player: Player)
	if _objects[Player] then
		return
	end

	_objects[Player] = {}
	_runtimes[Player] = {}
end

local function removePlayer(Player: Player)
	local Runtimes = _runtimes[Player]

	if Runtimes then
		for Id in Runtimes do
			destroyRuntime(Player, Id)
		end
	end

	_objects[Player] = nil
	_runtimes[Player] = nil
	_heldObjects[Player] = nil
	_limiter:Remove(Player)
end

local function onBeginDrag(Id: number, Player: Player?)
	if not Player or Player.Parent == nil then
		return
	end

	local Objects = _objects[Player]
	local Object = Objects and Objects[Id]
	local Runtime = getRuntime(Player, Id)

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
	Runtime.InteractableStates:Transition("Cooldown")
end

local function onDropObject(Data: { Id: number, Pivot: CFrame }, Player: Player?)
	if not Player or Player.Parent == nil then
		return
	end

	local Objects = _objects[Player]
	local Object = Objects and Objects[Data.Id]
	local Runtime = getRuntime(Player, Data.Id)

	if not Object or not Runtime then
		return
	end

	if not Runtime.GrabbedStates:Is("Grabbed") or _heldObjects[Player] ~= Data.Id then
		rejectDrag(Player, Object, "Object is not currently grabbed")
		return
	end

	if not isFiniteCFrame(Data.Pivot) then
		rejectDrag(Player, Object, "Invalid drop position")
		_heldObjects[Player] = nil
		Runtime.GrabbedStates:Transition("UnGrabbed")
		Network.packets.ObjectState.sendTo({ Id = Object.Id, Grabbed = false }, Player)
		return
	end

	local NewPosition = Data.Pivot.Position
	local Displacement = (NewPosition - Object.Pivot.Position).Magnitude

	if Displacement > MAX_DRAG_DISPLACEMENT or not isInRange(Player, NewPosition, MAX_DROP_DISTANCE) then
		rejectDrag(Player, Object, "Drop position is out of range")
		_heldObjects[Player] = nil
		Runtime.GrabbedStates:Transition("UnGrabbed")
		Network.packets.ObjectState.sendTo({ Id = Object.Id, Grabbed = false }, Player)
		return
	end

	Object.Pivot = Data.Pivot
	_heldObjects[Player] = nil
	Runtime.GrabbedStates:Transition("UnGrabbed")

	Network.packets.ObjectState.sendTo({ Id = Object.Id, Grabbed = false }, Player)
	Network.packets.ObjectPosition.sendTo({ Id = Object.Id, Pivot = Object.Pivot }, Player)

	Server.ObjectReleased:Fire(Player, snapshot(Object))
end

function Server.getObject(Player: Player, Id: number): ObjectInfo?
	local Objects = _objects[Player]
	local Object = Objects and Objects[Id]
	return if Object then snapshot(Object) else nil
end

function Server.getObjects(Player: Player): { [number]: ObjectInfo }
	local Objects = getPlayerObjects(Player)
	local Result = {}

	for Id, Object in Objects do
		Result[Id] = snapshot(Object)
	end

	return Result
end

function Server.isObjectGrabbed(Player: Player, Id: number): boolean
	local Runtime = getRuntime(Player, Id)
	return Runtime ~= nil and Runtime.GrabbedStates:Is("Grabbed")
end

function Server.spawnObject(Player: Player, Name: string, Pivot: CFrame)
	return Promise.try(function()
		local Objects = getPlayerObjects(Player)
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
	local Objects = _objects[Player]

	if not Objects or not Objects[Id] then
		return
	end

	destroyRuntime(Player, Id)
	Objects[Id] = nil
	if _heldObjects[Player] == Id then
		_heldObjects[Player] = nil
	end
	Network.packets.RemoveObject.sendTo(Id, Player)
end

function Server.damageObject(Player: Player, Id: number, Amount: number)
	return Promise.try(function()
		assert(Utils.IsPositiveFinite(Amount), "Invalid damage amount")

		local Objects = getPlayerObjects(Player)
		local Object = Objects[Id]
		assert(Object, `Object {Id} does not exist`)

		Object.Health = math.max(0, Object.Health - Amount)
		local Broken = Object.Health <= 0

		Network.packets.UpdateObject.sendTo({
			Id = Object.Id,
			Health = Object.Health,
			Broken = Broken,
		}, Player)

		if Broken then
			destroyRuntime(Player, Id)
			Objects[Id] = nil
			if _heldObjects[Player] == Id then
				_heldObjects[Player] = nil
			end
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
		Network.packets.DropObject.listen(onDropObject)

		Players.PlayerAdded:Connect(addPlayer)
		Players.PlayerRemoving:Connect(removePlayer)

		for _, Player in Players:GetPlayers() do
			addPlayer(Player)
		end
	end)

	return _initPromise
end

return table.freeze(Server)
