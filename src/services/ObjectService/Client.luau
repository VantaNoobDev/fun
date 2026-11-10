--!strict
--!native

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Modules = Shared:WaitForChild("Modules")
local Signal = require(ReplicatedStorage.Packages.Signal)
local ObjectPoolModule = require(Modules.ObjectPool)
local Network = require(ReplicatedStorage.Network.ObjectPackets)
local Utils = require(Shared.Services.ObjectService.ObjectServiceUtils)
local StateMachine = require(Modules.StateMachine)

type ModelPool = ObjectPoolModule.ObjectPool<Model>

type ClientObject = {
	Id: number,
	Name: string,
	Model: Model,
	Health: number,
	DragDetector: DragDetector,
	DragConnections: { RBXScriptConnection },
	GrabbedStates: any,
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

local Controller = {
	ObjectSpawned = Signal.new(),
	ObjectRemoved = Signal.new(),
	DragRejected = Signal.new(),
}

local _objects: { [number]: ClientObject } = {}
local _pools: { [string]: ModelPool } = {}

local _templates: Instance? = nil
local _folder: Folder? = nil
local _initialized = false

local _objectLimit = 100
local _currentObjects = 0

local function createPool(Name: string): ModelPool
	assert(_templates, "ObjectService client is not initialized")

	local Template = _templates:FindFirstChild(Name)
	assert(Template and Template:IsA("Model"), `Missing client object template: {Name}`)

	return ObjectPoolModule.new(function()
		return Template:Clone()
	end, function(Model: Model)
		Model.Parent = nil
		Model:PivotTo(CFrame.identity)
		Model:SetAttribute("Id", nil)
		Model:SetAttribute("Health", Template:GetAttribute("Health"))
		Model:SetAttribute("Grabbed", false)

		local Detector = Model:FindFirstChildOfClass("DragDetector") :: DragDetector?
		if Detector then
			Detector.Enabled = false
		end
	end, function(Model: Model)
		Model:Destroy()
	end)
end

local function getPool(Name: string): ModelPool
	local Pool = _pools[Name]

	if Pool then
		return Pool
	end

	local NewPool = createPool(Name)
	NewPool:Warm(Utils.CLIENT_POOL_WARM_COUNT)
	_pools[Name] = NewPool

	return NewPool
end

local function createGrabbedStateMachine(Object: ClientObject)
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

local function setGrabbed(Id: number, Grabbed: boolean)
	local Object = _objects[Id]

	if not Object then
		return
	end

	local TargetState = if Grabbed then "Grabbed" else "UnGrabbed"
	Object.GrabbedStates:Transition(TargetState)
end

local function createDragDetector(Object: ClientObject): DragDetector
	local Existing = Object.Model:FindFirstChildOfClass("DragDetector") :: DragDetector?
	local Detector = (Existing or Instance.new("DragDetector")) :: DragDetector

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

local function connectDragEvents(Object: ClientObject)
	local Detector = Object.DragDetector

	table.insert(
		Object.DragConnections,
		Detector.DragStart:Connect(function()
			if _objects[Object.Id] ~= Object then
				return
			end

			Network.packets.BeginDrag.send(Object.Id)
		end)
	)

	table.insert(
		Object.DragConnections,
		Detector.DragEnd:Connect(function()
			if _objects[Object.Id] ~= Object then
				return
			end

			local Pivot = Object.Model:GetPivot()
			Network.packets.DropObject.send({
				Id = Object.Id,
				Pivot = Pivot,
			})
		end)
	)
end

local function spawnObject(Data: SpawnObjectData)
	if _objects[Data.Id] then
		return
	end

	assert(_folder, "ObjectService client is not initialized")

	if _currentObjects >= _objectLimit then
		warn(`Object limit of {_objectLimit} reached, ignoring {Data.Name} (Id {Data.Id})`)
		return
	end

	local Pool = getPool(Data.Name)
	local Model = Pool:Acquire()

	Model:SetAttribute("Id", Data.Id)
	Model:SetAttribute("Health", Data.Health)
	Model:SetAttribute("Grabbed", false)
	Model:PivotTo(Data.Pivot)
	Model.Parent = _folder

	-- Old templates may still contain the ProximityPrompt used by the previous interaction system.
	local OldPrompt = Model:FindFirstChild("Grab", true)
	if OldPrompt and OldPrompt:IsA("ProximityPrompt") then
		OldPrompt.Enabled = false
	end

	local Object: ClientObject = {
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

local function updateObject(Data: UpdateObjectData)
	local Object = _objects[Data.Id]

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
	local Object = _objects[Id]

	if not Object then
		return
	end

	_objects[Id] = nil
	_currentObjects = math.max(0, _currentObjects - 1)

	for _, Connection in Object.DragConnections do
		Connection:Disconnect()
	end
	table.clear(Object.DragConnections)

	Object.GrabbedStates:Destroy()
	Object.DragDetector.Enabled = false

	local Pool = _pools[Object.Name]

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

	local Folder = Instance.new("Folder")
	Folder.Name = "LocalObjects"
	Folder.Parent = workspace
	_folder = Folder

	Network.packets.SpawnObject.listen(spawnObject)
	Network.packets.UpdateObject.listen(updateObject)

	Network.packets.RemoveObject.listen(function(Id: number)
		Controller.despawnObject(Id)
	end)

	Network.packets.ObjectState.listen(function(Data)
		setGrabbed(Data.Id, Data.Grabbed)
	end)

	Network.packets.ObjectPosition.listen(function(Data: ObjectPositionData)
		local Object = _objects[Data.Id]
		if Object then
			Object.Model:PivotTo(Data.Pivot)
		end
	end)

	Network.packets.DragRejected.listen(function(Data: DragRejectedData)
		local Object = _objects[Data.Id]
		if not Object then
			return
		end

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

	_initialized = true
end

return table.freeze(Controller)
