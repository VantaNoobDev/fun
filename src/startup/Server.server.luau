--!strict
--!native

const Players = game:GetService("Players")
const ReplicatedStorage = game:GetService("ReplicatedStorage")
const ServerScriptService = game:GetService("ServerScriptService")

const Modules = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Modules")
const Shared = ReplicatedStorage:WaitForChild("Shared")

const ModuleLoader = require(Modules:WaitForChild("ModuleLoader"))
const Bootstrapper = require(Modules:WaitForChild("Bootstrapper"))
const ObjectService = require(ServerScriptService.Services.ObjectService.ObjectServiceServer)

-- Data --
const _Data = require(Shared:WaitForChild("Data"):WaitForChild("Data")).server

-- Packet namespaces must exist before any service touches them. Loading the whole
-- folder means new packet files are picked up without editing this script.
ModuleLoader.loadDescendants(ReplicatedStorage:WaitForChild("Network"))

-- Every module under ServerScriptService.Services is required and its init() is called.
Bootstrapper.initAll(ServerScriptService:WaitForChild("Services"))
	:andThen(function()
		print("Server services initialized")
	end)
	:catch(warn)

const function spawnTestObject(player: Player, character: Model)
	const root = character:WaitForChild("HumanoidRootPart") :: BasePart

	ObjectService.spawnObject(player, "WoodenCrate", root.CFrame * CFrame.new(0, 0, -8)):catch(warn)
end

const function setupPlayer(player: Player)
	player.CharacterAdded:Connect(function(character: Model)
		spawnTestObject(player, character)
	end)

	if player.Character then
		task.spawn(spawnTestObject, player, player.Character)
	end
end

Players.PlayerAdded:Connect(function(_player: Player)
	for _, Player in Players:GetPlayers() do
		setupPlayer(Player)
	end
end)
