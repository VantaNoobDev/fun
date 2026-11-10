--!strict
--!native

const ReplicatedStorage = game:GetService("ReplicatedStorage")

const ByteNetMax = require(ReplicatedStorage:WaitForChild("Packages"):WaitForChild("ByteNetMax"))

-- Spawn requests are client -> server. Results are server -> requesting client.
return table.freeze(ByteNetMax.defineNamespace("Building", function()
	return {
		packets = {
			SpawnObject = ByteNetMax.definePacket({
				value = ByteNetMax.struct({
					RequestId = ByteNetMax.uint32,
					Name = ByteNetMax.string,
					Pivot = ByteNetMax.cframe,
				}),
			}),

			SpawnObjectResult = ByteNetMax.definePacket({
				value = ByteNetMax.struct({
					RequestId = ByteNetMax.uint32,
					Success = ByteNetMax.bool,
					ObjectId = ByteNetMax.uint32,
					Reason = ByteNetMax.string,
				}),
			}),
		},
	}
end))
