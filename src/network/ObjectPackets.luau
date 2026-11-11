--!strict
--!native

const ReplicatedStorage = game:GetService("ReplicatedStorage")

const ByteNetMax = require(ReplicatedStorage:WaitForChild("Packages"):WaitForChild("ByteNetMax"))

-- Packet directions:
-- SpawnObject       server -> client
-- UpdateObject      server -> client
-- RemoveObject      server -> client
-- ObjectState       server -> client
-- ObjectPosition    server -> client
-- DragRejected      server -> client
-- SyncComplete      server -> client
-- BeginDrag         client -> server
-- DropObject        client -> server
-- DragPosition      client -> server
-- ClientReady       client -> server

return table.freeze(ByteNetMax.defineNamespace("Objects", function()
	return {
		packets = {
			SpawnObject = ByteNetMax.definePacket({
				value = ByteNetMax.struct({
					Id = ByteNetMax.uint32,
					Name = ByteNetMax.string,
					Pivot = ByteNetMax.cframe,
					Health = ByteNetMax.float32,
				}),
			}),

			UpdateObject = ByteNetMax.definePacket({
				value = ByteNetMax.struct({
					Id = ByteNetMax.uint32,
					Health = ByteNetMax.float32,
					Broken = ByteNetMax.bool,
				}),
			}),

			RemoveObject = ByteNetMax.definePacket({
				value = ByteNetMax.uint32,
			}),

			ObjectState = ByteNetMax.definePacket({
				value = ByteNetMax.struct({
					Id = ByteNetMax.uint32,
					Grabbed = ByteNetMax.bool,
				}),
			}),

			ObjectPosition = ByteNetMax.definePacket({
				value = ByteNetMax.struct({
					Id = ByteNetMax.uint32,
					Pivot = ByteNetMax.cframe,
				}),
			}),

			DragRejected = ByteNetMax.definePacket({
				value = ByteNetMax.struct({
					Id = ByteNetMax.uint32,
					Reason = ByteNetMax.string,
					Pivot = ByteNetMax.cframe,
				}),
			}),

			BeginDrag = ByteNetMax.definePacket({
				value = ByteNetMax.uint32,
			}),

			DropObject = ByteNetMax.definePacket({
				value = ByteNetMax.struct({
					Id = ByteNetMax.uint32,
					Pivot = ByteNetMax.cframe,
				}),
			}),

			DragPosition = ByteNetMax.definePacket({
				value = ByteNetMax.struct({
					Id = ByteNetMax.uint32,
					Pivot = ByteNetMax.cframe,
				}),
			}),

			ClientReady = ByteNetMax.definePacket({
				value = ByteNetMax.nothing,
			}),

			SyncComplete = ByteNetMax.definePacket({
				value = ByteNetMax.nothing,
			}),
		},
	}
end))
