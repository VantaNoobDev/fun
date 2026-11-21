--!strict
--!native

const ReplicatedStorage = game:GetService("ReplicatedStorage")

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
		return Bootstrapper.initAll(ReplicatedStorage:WaitForChild("UI"):WaitForChild("Controllers"))
	end)
	:andThen(function()
		print("Client UI initialized.")
	end)
	:catch(warn)
