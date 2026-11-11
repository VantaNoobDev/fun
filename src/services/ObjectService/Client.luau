--!strict
--!native

const Players = game:GetService("Players")
const ReplicatedStorage = game:GetService("ReplicatedStorage")
const RunService = game:GetService("RunService")

const Shared = ReplicatedStorage:WaitForChild("Shared")
const Modules = Shared:WaitForChild("Modules")
const Signal = require(ReplicatedStorage.Packages.Signal)
const ObjectPoolModule = require(Modules.ObjectPool)
const Network = require(ReplicatedStorage.Network.ObjectPackets)
--const Promise = require(ReplicatedStorage.Packages.Promise) -- Will be used later. --
const Utils = require(Shared.Services.ObjectService.ObjectServiceUtils)
const StateMachine = require(Modules.StateMachine)

type ModelPool = ObjectPoolModule.ObjectPool<Model>

type ClientObject = {
	Id: number,
	Name: string,
	Model: Model,
	Health: number,
	DragDetector: DragDetector,
	DragConnections: { RBXScriptConnection },
	GrabbedStates: any,
	OriginalCollision: { [BasePart]: boolean }?,
}

type SpawnObjectData = {
	Id: number,
	Name: string,
	Pivot: CFrame,
	Health: number,
}

type UpdateObjectData = {
	Id: number,
	Health: number,
	Broken: boolean,
}

type ObjectPositionData = {
	Id: number,
	Pivot: CFrame,
}

type DragRejectedData = {
	Id: number,
	Reason: string,
	Pivot: CFrame,
}

-- Constants --
-- It is a little SMALLER than the server's limit, so the client ends the drag first and the server (which has the
-- final say) only rejects cheaters or really laggy connections, not honest players standing right at the edge.
const MAX_DRAG_DISTANCE = Utils.MAX_DROP_DISTANCE - Utils.CLIENT_DRAG_MARGIN

-- Attempts are spaced wider than the server's limiter refill (one per 2s), so a retry is never rate limited.
const SYNC_MAX_ATTEMPTS = 5
const SYNC_RETRY_SECONDS = 2.5

const Controller = {
	ObjectSpawned = Signal.new(),
	ObjectRemoved = Signal.new(),
	DragRejected = Signal.new(),
}

const _objects: { [number]: ClientObject } = {}
const _Pools: { [string]: ModelPool } = {}

-- Private states --
local _templates: Instance? = nil
local _folder: Folder? = nil
local _initialized = false
local _activeDrag: ClientObject? = nil
local _dragOrigin: Vector3? = nil
local _dragUpdateElapsed: number = 0

const _objectLimit = Utils.MAX_OBJECTS_PER_PLAYER
local _currentObjects = 0

const function disableObjectCollision(Object: ClientObject)
	local OriginalCollision: { [BasePart]: boolean } = {}

	for _, Instance in Object.Model:GetDescendants() do
		if not Instance:IsA("BasePart") then
			continue
		end

		OriginalCollision[Instance] = Instance.CanCollide
		Instance.CanCollide = false
	end

	Object.OriginalCollision = OriginalCollision
end

const function restoreObjectCollision(Object: ClientObject)
	const OriginalCollision = Object.OriginalCollision

	if not OriginalCollision then
		return
	end

	for Part, CanCollide in OriginalCollision do
		if Part.Parent then
			Part.CanCollide = CanCollide
		end
	end

	Object.OriginalCollision = nil
end

const function createPool(Name: string): ModelPool
	assert(_templates, "ObjectService client is not initialized")

	const Template = _templates:FindFirstChild(Name)
	assert(Template and Template:IsA("Model"), `Missing client object template: {Name}`)

	return ObjectPoolModule.new(function()
		return Template:Clone()
	end, function(Model: Model)
		Model.Parent = nil
		Model:PivotTo(CFrame.identity)
		Model:SetAttribute("Id", nil)
		Model:SetAttribute("Health", Template:GetAttribute("Health"))
		Model:SetAttribute("Grabbed", false)

		const Detector = Model:FindFirstChildOfClass("DragDetector") :: DragDetector?
		if Detector then
			Detector.Enabled = false
		end
	end, function(Model: Model)
		Model:Destroy()
	end)
end

const function getPool(Name: string): ModelPool
	const Pool = _Pools[Name]

	if Pool then
		return Pool
	end

	const NewPool = createPool(Name)
	NewPool:Warm(Utils.CLIENT_POOL_WARM_COUNT)
	_Pools[Name] = NewPool

	return NewPool
end

const function createGrabbedStateMachine(Object: ClientObject)
	return StateMachine.new({
		Initial = "UnGrabbed",

		States = {
			UnGrabbed = {
				Transitions = { "Grabbed" },
				OnEnter = function()
					Object.Model:SetAttribute("Grabbed", false)
				end,
			},

			Grabbed = {
				Transitions = { "UnGrabbed" },
				OnEnter = function()
					Object.Model:SetAttribute("Grabbed", true)
				end,
			},
		},
	})
end

const function setGrabbed(Id: number, Grabbed: boolean)
	const Object = _objects[Id]

	if not Object then
		return
	end

	const TargetState = if Grabbed then "Grabbed" else "UnGrabbed"
	Object.GrabbedStates:Transition(TargetState)
end

const function finishDrag(Object: ClientObject, Force: boolean?)
	if _activeDrag ~= Object then
		return
	end

	_activeDrag = nil
	_dragUpdateElapsed = 0

	restoreObjectCollision(Object)

	if Force then
		Object.DragDetector.Enabled = false
	end

	Network.packets.DropObject.send({
		Id = Object.Id,
		Pivot = Object.Model:GetPivot(),
	})
end

const function createDragDetector(Object: ClientObject): DragDetector
	const Existing = Object.Model:FindFirstChildOfClass("DragDetector") :: DragDetector?
	const Detector = (Existing or Instance.new("DragDetector")) :: DragDetector

	Detector.Name = "ObjectDragDetector"
	Detector.RunLocally = true
	Detector.DragStyle = Enum.DragDetectorDragStyle.TranslateViewPlane
	Detector.ResponseStyle = Enum.DragDetectorResponseStyle.Geometric
	Detector.Enabled = true
	Detector.PermissionPolicy = Enum.DragDetectorPermissionPolicy.Scriptable

	Detector:SetPermissionPolicyFunction(function(Player)
		return Player == Players.LocalPlayer
	end)

	Detector.Parent = Object.Model

	return Detector
end

const function connectDragEvents(Object: ClientObject)
	table.insert(
		Object.DragConnections,
		Object.DragDetector.DragStart:Connect(function()
			if _objects[Object.Id] ~= Object then
				return
			end

			if _activeDrag then
				return
			end

			_activeDrag = Object
			_dragUpdateElapsed = 0
			_dragOrigin = Object.Model:GetPivot().Position

			disableObjectCollision(Object)

			Network.packets.BeginDrag.send(Object.Id)
		end)
	)

	table.insert(
		Object.DragConnections,
		Object.DragDetector.DragEnd:Connect(function()
			if _objects[Object.Id] ~= Object then
				return
			end

			finishDrag(Object)
		end)
	)
end

const function spawnObject(Data: SpawnObjectData)
	if _objects[Data.Id] then
		return
	end

	assert(_folder, "ObjectService client is not initialized")

	if _currentObjects >= _objectLimit then
		warn(`Object limit of {_objectLimit} reached, ignoring {Data.Name} (Id {Data.Id})`)
		return
	end

	const Pool = getPool(Data.Name)
	const Model = Pool:Acquire()

	Model:SetAttribute("Id", Data.Id)
	Model:SetAttribute("Health", Data.Health)
	Model:SetAttribute("Grabbed", false)
	Model:PivotTo(Data.Pivot)
	Model.Parent = _folder

	const OldPrompt = Model:FindFirstChild("Grab", true)
	if OldPrompt and OldPrompt:IsA("ProximityPrompt") then
		OldPrompt.Enabled = false
	end

	const Object: ClientObject = {
		Id = Data.Id,
		Name = Data.Name,
		Model = Model,
		Health = Data.Health,
		DragDetector = nil :: any,
		DragConnections = {},
		GrabbedStates = nil,
	}

	_objects[Data.Id] = Object
	_currentObjects += 1

	Object.GrabbedStates = createGrabbedStateMachine(Object)
	Object.GrabbedStates:Start()

	Object.DragDetector = createDragDetector(Object)
	connectDragEvents(Object)

	Controller.ObjectSpawned:Fire(Object)
end

const function updateObject(Data: UpdateObjectData)
	const Object = _objects[Data.Id]

	if not Object then
		return
	end

	Object.Health = Data.Health
	Object.Model:SetAttribute("Health", Data.Health)

	if Data.Broken then
		Controller.despawnObject(Data.Id)
	end
end

function Controller.getObject(Id: number): ClientObject?
	return _objects[Id]
end

function Controller.getObjects(): { [number]: ClientObject }
	return _objects
end

function Controller.setGrabbed(Id: number, Grabbed: boolean): ()
	setGrabbed(Id, Grabbed)
end

function Controller.despawnObject(Id: number): ()
	const Object = _objects[Id]

	if not Object then
		return
	end

	if _activeDrag == Object then
		_activeDrag = nil
	end

	_objects[Id] = nil
	_currentObjects = math.max(0, _currentObjects - 1)

	for _, Connection in Object.DragConnections do
		Connection:Disconnect()
	end
	table.clear(Object.DragConnections)

	Object.GrabbedStates:Destroy()
	restoreObjectCollision(Object)
	Object.DragDetector.Enabled = false

	const Pool = _Pools[Object.Name]

	if Pool then
		Pool:Release(Object.Model)
	else
		Object.Model:Destroy()
	end

	Controller.ObjectRemoved:Fire(Id)
end

function Controller.init(): ()
	if _initialized then
		return
	end

	_templates = Utils.GetTemplateFolder()

	const folder = Instance.new("Folder")
	folder.Name = "LocalObjects"
	folder.Parent = workspace
	_folder = folder

	Network.packets.SpawnObject.listen(spawnObject)
	Network.packets.UpdateObject.listen(updateObject)

	Network.packets.RemoveObject.listen(function(Id: number)
		Controller.despawnObject(Id)
	end)

	Network.packets.ObjectState.listen(function(Data)
		setGrabbed(Data.Id, Data.Grabbed)
	end)

	Network.packets.ObjectPosition.listen(function(Data: ObjectPositionData)
		const Object = _objects[Data.Id]

		if Object then
			Object.Model:PivotTo(Data.Pivot)
			Object.DragDetector.Enabled = true
		end
	end)

	Network.packets.DragRejected.listen(function(Data: DragRejectedData)
		const Object = _objects[Data.Id]

		if not Object then
			return
		end

		if _activeDrag == Object then
			_activeDrag = nil
			_dragUpdateElapsed = 0
		end

		restoreObjectCollision(Object)
		Object.DragDetector.Enabled = false
		Object.Model:PivotTo(Data.Pivot)

		setGrabbed(Data.Id, false)

		task.defer(function()
			if _objects[Data.Id] == Object then
				Object.DragDetector.Enabled = true
			end
		end)

		Controller.DragRejected:Fire(Data.Id, Data.Reason)
	end)

	local Synced = false

	Network.packets.SyncComplete.listen(function()
		Synced = true
	end)

	task.spawn(function()
		for _ = 1, SYNC_MAX_ATTEMPTS do
			Network.packets.ClientReady.send(nil)

			local Waited = 0

			while not Synced and Waited < SYNC_RETRY_SECONDS do
				Waited += task.wait(0.1)
			end

			if Synced then
				return
			end
		end

		warn("[ObjectService] Server never answered ClientReady; objects spawned before now may be missing")
	end)

	-- Continuously validate drag distance, even when the mouse is stationary.
	RunService.Heartbeat:Connect(function(deltaTime)
		const Object = _activeDrag

		if not Object then
			_dragUpdateElapsed = 0
			return
		end

		_dragUpdateElapsed += deltaTime

		if _dragUpdateElapsed >= 0.1 then
			_dragUpdateElapsed = 0

			Network.packets.DragPosition.send({
				Id = Object.Id,
				Pivot = Object.Model:GetPivot(),
			})
		end

		if _objects[Object.Id] ~= Object then
			_activeDrag = nil
			return
		end

		const character = Players.LocalPlayer.Character
		const root = character and character:FindFirstChild("HumanoidRootPart")

		if not root or not root:IsA("BasePart") then
			finishDrag(Object, true)
			return
		end

		const distance = (root.Position - Object.Model:GetPivot().Position).Magnitude

		const OriginDistance = if _dragOrigin then (root.Position - _dragOrigin).Magnitude else 0

		if distance > MAX_DRAG_DISTANCE or OriginDistance > MAX_DRAG_DISTANCE then
			finishDrag(Object, true)
		end
	end)

	_initialized = true
end

return table.freeze(Controller)
