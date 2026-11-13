--!strict
--!native

const Players = game:GetService("Players")
const ReplicatedStorage = game:GetService("ReplicatedStorage")

const UI = ReplicatedStorage:WaitForChild("UI")
const TweenUtil = require(UI.Utility.TweenUtils)
const UITheme = require(UI.Utility.UIThemes)

export type NotificationType = "Success" | "Warning" | "Error" | "Info"

export type NotificationOptions = {
	Title: string,
	Message: string,
	Duration: number?,
	Type: NotificationType?,
}

const MAX_VISIBLE = 5
const DEFAULT_DURATION = 3
const STYLE = {
	CardColor = Color3.fromRGB(30, 30, 35),
	TitleColor = Color3.new(1, 1, 1),
	MessageColor = Color3.fromRGB(190, 190, 195),
	CornerRadius = UDim.new(0, 8),
	Width = 320,
}

const Notification = {}
Notification.__index = Notification

type Fields = {
	_screenGui: ScreenGui,
	_container: Frame,
	_active: { CanvasGroup }, -- oldest first
	_destroyed: boolean,
}
export type Notification = typeof(setmetatable({} :: Fields, Notification))

local function makeLabel(
	parent: Instance,
	name: string,
	text: string,
	size: number,
	font: Enum.Font,
	color: Color3,
	order: number
): TextLabel
	const label = Instance.new("TextLabel")
	label.Name = name
	label.LayoutOrder = order
	label.Size = UDim2.fromScale(1, 0)
	label.AutomaticSize = Enum.AutomaticSize.Y
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextSize = size
	label.Font = font
	label.TextColor3 = color
	label.TextWrapped = true
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Top
	label.Parent = parent
	return label
end

function Notification.new(): Notification
	const playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	assert(not playerGui:FindFirstChild("Notifications"), "Notifications already exists")

	const screenGui = Instance.new("ScreenGui")
	screenGui.Name = "Notifications"
	screenGui.ResetOnSpawn = false
	screenGui.Parent = playerGui

	const container = Instance.new("Frame")
	container.Name = "Container"
	container.AnchorPoint = Vector2.new(1, 0)
	container.Position = UDim2.new(1, -20, 0, 20)
	container.Size = UDim2.new(0, STYLE.Width, 1, -40)
	container.BackgroundTransparency = 1
	container.Parent = screenGui

	const layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 10)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = container

	const fields: Fields = {
		_screenGui = screenGui,
		_container = container,
		_active = {},
		_destroyed = false,
	}
	return setmetatable(fields, Notification)
end

function Notification.Show(self: Notification, options: NotificationOptions)
	assert(not self._destroyed, "Notification has been destroyed")

	if #self._active >= MAX_VISIBLE then
		self:_dismiss(self._active[1])
	end

	const card = Instance.new("CanvasGroup")
	card.Name = "Notification"
	card.Size = UDim2.fromScale(1, 0)
	card.AutomaticSize = Enum.AutomaticSize.Y
	card.BackgroundColor3 = STYLE.CardColor
	card.BorderSizePixel = 0
	card.GroupTransparency = 1
	card.Parent = self._container

	const corner = Instance.new("UICorner")
	corner.CornerRadius = STYLE.CornerRadius
	corner.Parent = card

	const accent = Instance.new("Frame")
	accent.Name = "Accent"
	accent.Size = UDim2.new(0, 4, 1, 0)
	accent.BackgroundColor3 = UITheme.Colors[options.Type or "Info"]
	accent.BorderSizePixel = 0
	accent.Parent = card

	const content = Instance.new("Frame")
	content.Name = "Content"
	content.Size = UDim2.fromScale(1, 0)
	content.AutomaticSize = Enum.AutomaticSize.Y
	content.BackgroundTransparency = 1
	content.Parent = card

	const padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0, 16)
	padding.PaddingRight = UDim.new(0, 10)
	padding.PaddingTop = UDim.new(0, 10)
	padding.PaddingBottom = UDim.new(0, 10)
	padding.Parent = content

	const list = Instance.new("UIListLayout")
	list.Padding = UDim.new(0, 4)
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Parent = content

	makeLabel(content, "Title", options.Title, 16, Enum.Font.GothamBold, STYLE.TitleColor, 1)
	makeLabel(content, "Message", options.Message, 13, Enum.Font.Gotham, STYLE.MessageColor, 2)

	table.insert(self._active, card)

	TweenUtil.Play(
		card,
		TweenInfo.new(UITheme.Animation.Normal + 0.05, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
		{ GroupTransparency = 0 }
	)

	task.delay(options.Duration or DEFAULT_DURATION, function()
		self:_dismiss(card)
	end)
end

function Notification._dismiss(self: Notification, card: CanvasGroup)
	const index = table.find(self._active, card)
	if not index then
		return -- already dismissed or controller destroyed
	end
	table.remove(self._active, index)

	const tween = TweenUtil.Play(
		card,
		TweenInfo.new(UITheme.Animation.Normal, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
		{ GroupTransparency = 1 }
	)
	if tween then
		tween.Completed:Once(function()
			card:Destroy()
		end)
	else
		card:Destroy()
	end
end

function Notification.Destroy(self: Notification)
	if self._destroyed then
		return
	end
	self._destroyed = true
	table.clear(self._active)
	self._screenGui:Destroy()
end

return Notification
