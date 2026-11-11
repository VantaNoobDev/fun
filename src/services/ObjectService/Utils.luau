--!strict
--!native

const ReplicatedStorage = game:GetService("ReplicatedStorage")

const Modules = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Modules")

const NumberUtil = require(Modules:WaitForChild("NumberUtil"))
const RequireUtil = require(Modules:WaitForChild("RequireUtil"))

--[[
	Shared by ObjectServiceServer, ObjectServiceClient and BuildingServiceServer so every side agrees on
	where templates live, how values are validated, how fast clients may interact and which limits apply.
]]

const Utils = {}

--// Constants
Utils.TEMPLATE_PATH = table.freeze({ "Assets", "Objects" }) -- under ReplicatedStorage
Utils.CLIENT_POOL_WARM_COUNT = 5
Utils.INTERACT_RATE_CAPACITY = 5 -- burst size
Utils.INTERACT_RATE_REFILL = 2.5 -- interactions per second

-- refilling at 15/s never touches a legit player but stops anyone flooding DragPosition / DropObject.
Utils.DRAG_RATE_CAPACITY = 20
Utils.DRAG_RATE_REFILL = 15

Utils.SYNC_RATE_CAPACITY = 3
Utils.SYNC_RATE_REFILL = 0.5 -- one retry every 2 seconds

Utils.MAX_OBJECTS_PER_PLAYER = 100
Utils.MAX_DROP_DISTANCE = 20 -- how far (studs) a dragged/dropped object may be from the player's root. Server rule.

Utils.CLIENT_DRAG_MARGIN = 2

--// Validation
-- Health and damage must be real, positive, finite numbers (rejects NaN, inf, 0, negatives, non-numbers)
function Utils.IsPositiveFinite(Value: unknown): boolean
	return type(Value) == "number" and NumberUtil.IsFinite(Value) and Value > 0
end

function Utils.IsFiniteCFrame(Pivot: CFrame): boolean
	local X, Y, Z, R00, R01, R02, R10, R11, R12, R20, R21, R22 = Pivot:GetComponents()

	return NumberUtil.IsFinite(X)
		and NumberUtil.IsFinite(Y)
		and NumberUtil.IsFinite(Z)
		and NumberUtil.IsFinite(R00)
		and NumberUtil.IsFinite(R01)
		and NumberUtil.IsFinite(R02)
		and NumberUtil.IsFinite(R10)
		and NumberUtil.IsFinite(R11)
		and NumberUtil.IsFinite(R12)
		and NumberUtil.IsFinite(R20)
		and NumberUtil.IsFinite(R21)
		and NumberUtil.IsFinite(R22)
end

--// Lookup
-- Waits for ReplicatedStorage.Assets.Objects and errors with the full path if it is missing.
function Utils.GetTemplateFolder(): Instance
	return RequireUtil.WaitForPath(ReplicatedStorage, Utils.TEMPLATE_PATH)
end

return table.freeze(Utils)
