--!strict
--!native

const Players = game:GetService("Players")
const ReplicatedStorage = game:GetService("ReplicatedStorage")

const UI = ReplicatedStorage:WaitForChild("UI")

const TweenUtil = require(UI.Utility.TweenUtils)
const UITheme = require(UI.Utility.UIThemes)

-- Types --
export type NotificationType = "Success" | "Warning" | "Error" | "Info"

export type NotificationOptions = {
	Title: string,
	Message: string,
	Duration: number?,
	Type: NotificationType?,
}

type NotificationController = {
	_screenGui: ScreenGui,
	_container: Frame,
	_destroyed: boolean,

	Show: (self: NotificationController, options: NotificationOptions) -> (),
	Destroy: (self: NotificationController) -> (),
}

const Notification = {}
Notification.__index = Notification

function Notification.new(): NotificationController
	const player = Players.LocalPlayer
	assert(player, "NotificationController must be initialized on the client")

	const playerGui = player:WaitForChild("PlayerGui")

	const screenGui = Instance.new("ScreenGui")
	screenGui.Name = "Notifications"
	screenGui.ResetOnSpawn = false
	screenGui.Parent = playerGui

	const container = Instance.new("Frame")
	container.Name = "Container"
	container.AnchorPoint = Vector2.new(1, 0)
	container.Position = UDim2.new(1, -20, 0, 20)
	container.Size = UDim2.fromOffset(320, 500)
	container.BackgroundTransparency = 1
	container.Parent = screenGui

	const layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 10)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = container

	const self = setmetatable({
		_screenGui = screenGui,
		_container = container,
		_destroyed = false,
	}, Notification)

	return self :: any
end

function Notification.Show(self: NotificationController, options: NotificationOptions)
	assert(not self._destroyed, "NotificationController has been destroyed")

	const notificationType = options.Type or "Info"
	const duration = options.Duration or 3

	const frame = Instance.new("Frame")
	frame.Name = "Notification"
	frame.Size = UDim2.new(1, 0, 0, 80)
	frame.BackgroundColor3 = Color3.fromRGB(30, 30, 35)
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.Parent = self._container

	const corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = frame

	const accent = Instance.new("Frame")
	accent.Name = "Accent"
	accent.Size = UDim2.new(0, 4, 1, 0)
	accent.BackgroundColor3 = UITheme.Colors[notificationType]
	accent.BorderSizePixel = 0
	accent.Parent = frame

	const title = Instance.new("TextLabel")
	title.Name = "Title"
	title.Position = UDim2.fromOffset(16, 10)
	title.Size = UDim2.new(1, -26, 0, 22)
	title.BackgroundTransparency = 1
	title.Text = options.Title
	title.TextColor3 = Color3.new(1, 1, 1)
	title.TextSize = 16
	title.Font = Enum.Font.GothamBold
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.Parent = frame

	const message = Instance.new("TextLabel")
	message.Name = "Message"
	message.Position = UDim2.fromOffset(16, 34)
	message.Size = UDim2.new(1, -26, 0, 36)
	message.BackgroundTransparency = 1
	message.Text = options.Message
	message.TextColor3 = Color3.fromRGB(190, 190, 195)
	message.TextSize = 13
	message.Font = Enum.Font.Gotham
	message.TextWrapped = true
	message.TextXAlignment = Enum.TextXAlignment.Left
	message.TextYAlignment = Enum.TextYAlignment.Top
	message.Parent = frame

	TweenUtil.Play(
		frame,
		TweenInfo.new(UITheme.Animation.Normal + 0.05, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
		{ BackgroundTransparency = 0 }
	)

	task.delay(duration, function()
		if not frame.Parent then
			return
		end

		TweenUtil.PlayAndWait(
			frame,
			TweenInfo.new(UITheme.Animation.Normal, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
			{ BackgroundTransparency = 1 }
		)

		frame:Destroy()
	end)
end

function Notification.Destroy(self: NotificationController)
	if self._destroyed then
		return
	end

	self._destroyed = true
	self._screenGui:Destroy()
end

return Notification
