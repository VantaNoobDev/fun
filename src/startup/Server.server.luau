--!strict
--!native

const Players = game:GetService("Players")
const ReplicatedStorage = game:GetService("ReplicatedStorage")
const ServerScriptService = game:GetService("ServerScriptService")

const Modules = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Modules")
const Shared = ReplicatedStorage:WaitForChild("Shared")

const ModuleLoader = require(Modules:WaitForChild("ModuleLoader"))
const Bootstrapper = require(Modules:WaitForChild("Bootstrapper"))

-- Data --
const _Data = require(Shared:WaitForChild("Data"):WaitForChild("Data")).server

const ObjectService = require(ServerScriptService.Services.ObjectService.ObjectServiceServer)

-- Packet namespaces must exist before any service touches them.
ModuleLoader.loadDescendants(ReplicatedStorage:WaitForChild("Network"))

local function spawnTestObject(Player: Player, Character: Model)
	const Root = Character:WaitForChild("HumanoidRootPart") :: BasePart
	const Pivot = Root.CFrame * CFrame.new(0, 0, -8)

	ObjectService.spawnObject(Player, "WoodenCrate", Pivot)
		:andThen(function(Info)
			print(`[Server] Spawned {Info.Name} for {Player.Name} (ID: {Info.Id})`)
		end)
		:catch(function(Err)
			warn(`[Server] Failed to spawn test object for {Player.Name}:`, Err)
		end)
end

local function setupPlayer(Player: Player)
	Player.CharacterAdded:Connect(function(Character)
		spawnTestObject(Player, Character)
	end)

	if Player.Character then
		task.spawn(spawnTestObject, Player, Player.Character)
	end
end

-- Initialize services before spawning objects.
Bootstrapper.initAll(ServerScriptService:WaitForChild("Services"))
	:andThen(function()
		print("Server services initialized")

		Players.PlayerAdded:Connect(setupPlayer)

		for _, Player in Players:GetPlayers() do
			setupPlayer(Player)
		end
	end)
	:catch(warn)
