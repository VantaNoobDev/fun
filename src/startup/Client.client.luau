--!strict
--!native

const ReplicatedStorage = game:GetService("ReplicatedStorage")

const Shared = ReplicatedStorage:WaitForChild("Shared")
const Modules = Shared:WaitForChild("Modules")

const ModuleLoader = require(Modules:WaitForChild("ModuleLoader"))
const Bootstrapper = require(Modules:WaitForChild("Bootstrapper"))

-- Packet namespaces must exist before any controller touches them.
ModuleLoader.loadDescendants(ReplicatedStorage:WaitForChild("Network"))

-- Every module under Shared.Services is required and its init() is called.
Bootstrapper.initAll(Shared:WaitForChild("Services"))
	:andThen(function()
		print("Client services initialized.")
	end)
	:catch(warn)

Bootstrapper.initAll(Shared:WaitForChild("UI"):WaitForChild("Controllers"))
	:andThen(function()
		print("Client UI initialized.")
	end)
	:catch(warn)
