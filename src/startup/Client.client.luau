--!strict
--!native

const ReplicatedStorage = game:GetService("ReplicatedStorage")
const Players = game:GetService("Players")
const Player = Players.LocalPlayer

const Shared = ReplicatedStorage:WaitForChild("Shared")
const Modules = Shared:WaitForChild("Modules")

const ModuleLoader = require(Modules:WaitForChild("ModuleLoader"))
const Bootstrapper = require(Modules:WaitForChild("Bootstrapper"))

-- Packet namespaces must exist before any service or controller touches them.
ModuleLoader.loadDescendants(ReplicatedStorage:WaitForChild("Network"))

-- Initialize in dependency order: services, shared controllers, then UI controllers.
Bootstrapper.initAll(Shared:WaitForChild("Services"))
	:andThen(function()
		print("Client services initialized.")
		return Bootstrapper.initAll(Shared:WaitForChild("Controllers"))
	end)
	:andThen(function()
		print("Client controllers initialized.")

		const BuildingController = require(Shared.Controllers.BuildingController)

		BuildingController.SpawnResult:Connect(function(_RequestId, Success, ObjectId, Reason)
			if Success then
				print("Object spawned! ID:", ObjectId)
			else
				warn("Object spawn failed:", Reason)
			end
		end)

		const Character = Player.Character or Player.CharacterAdded:Wait()
		const Root = Character:WaitForChild("HumanoidRootPart") :: BasePart

		const SpawnPivot = Root.CFrame * CFrame.new(0, 0, -8)

		BuildingController.SpawnObject("WoodenCrate", SpawnPivot)

		return Bootstrapper.initAll(ReplicatedStorage:WaitForChild("UI"):WaitForChild("Controllers"))
	end)
	:andThen(function()
		print("Client UI initialized.")
	end)
	:catch(warn)
