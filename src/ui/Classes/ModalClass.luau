--!strict
--!native

const Players = game:GetService("Players")
const ReplicatedStorage = game:GetService("ReplicatedStorage")
const UI = ReplicatedStorage:WaitForChild("UI")

local UIThemes = require(ReplicatedStorage.UI.Utility.UIThemes)
const TweenUtil = require(UI.Utility.TweenUtils)
const UITheme = require(UI.Utility.UIThemes)

-- Types --
type ModalOptions = {
	Title: string,
	Message: string,
	ConfirmText: string?,
	CancelText: string?,
	OnConfirm: (() -> ())?,
	OnCancel: (() -> ())?,
}

const ModalClass = {}

-- Private states --
local _screenGui: ScreenGui? = nil
local _activeModal: Frame? = nil

function ModalClass.Init(): ()
	if _screenGui then
		return
	end

	const screenGui = Instance.new("ScreenGui")
	screenGui.Name = "Modals"
	screenGui.ResetOnSpawn = false
	screenGui.DisplayOrder = 100
	screenGui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

	_screenGui = screenGui
end

function ModalClass.Close(): ()
	const modal = _activeModal

	if not modal then
		return
	end

	_activeModal = nil

	const tween = TweenUtil.Play(modal, TweenInfo.new(UIThemes.Animation.Normal - 0.05), {
		BackgroundTransparency = 1,
	})

	tween.Completed:Wait()

	modal:Destroy()
end

function ModalClass.Show(options: ModalOptions): ()
	assert(_screenGui, "ModalController is not initialized")

	if _activeModal then
		ModalClass.Close()
	end

	const overlay = Instance.new("Frame")
	overlay.Name = "Modal"
	overlay.Size = UDim2.fromScale(1, 1)
	overlay.BackgroundColor3 = Color3.new(0, 0, 0)
	overlay.BackgroundTransparency = 1
	overlay.Parent = _screenGui

	_activeModal = overlay

	const dialog = Instance.new("Frame")
	dialog.Name = "Dialog"
	dialog.AnchorPoint = Vector2.new(0.5, 0.5)
	dialog.Position = UDim2.fromScale(0.5, 0.5)
	dialog.Size = UDim2.fromOffset(360, 190)
	dialog.BackgroundColor3 = UITheme.Colors.Background
	dialog.BorderSizePixel = 0
	dialog.Parent = overlay

	const corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 10)
	corner.Parent = dialog

	const title = Instance.new("TextLabel")
	title.Position = UDim2.fromOffset(16, 12)
	title.Size = UDim2.new(1, -32, 0, 32)
	title.BackgroundTransparency = 1
	title.Text = options.Title
	title.TextColor3 = UITheme.Colors.Text
	title.Font = UITheme.Fonts.Bold
	title.TextSize = UITheme.Sizes.Large
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.Parent = dialog

	const message = Instance.new("TextLabel")
	message.Position = UDim2.fromOffset(16, 50)
	message.Size = UDim2.new(1, -32, 0, 65)
	message.BackgroundTransparency = 1
	message.Text = options.Message
	message.TextColor3 = UITheme.Colors.SubText
	message.Font = UITheme.Fonts.Primary
	message.TextSize = UITheme.Sizes.Medium
	message.TextWrapped = true
	message.TextXAlignment = Enum.TextXAlignment.Left
	message.Parent = dialog

	local function createButton(name: string, text: string, position: UDim2, color: Color3, callback: (() -> ())?)
		const button = Instance.new("TextButton")
		button.Name = name
		button.Position = position
		button.Size = UDim2.fromOffset(145, 38)
		button.BackgroundColor3 = color
		button.Text = text
		button.TextColor3 = UITheme.Colors.Text
		button.Font = UITheme.Fonts.Bold
		button.TextSize = UITheme.Sizes.Medium
		button.AutoButtonColor = true
		button.Parent = dialog

		const buttonCorner = Instance.new("UICorner")
		buttonCorner.CornerRadius = UDim.new(0, 6)
		buttonCorner.Parent = button

		button.Activated:Connect(function()
			if _activeModal ~= overlay then
				return
			end

			ModalClass.Close()

			if callback then
				callback()
			end
		end)
	end

	createButton(
		"Cancel",
		options.CancelText or "Cancel",
		UDim2.new(0, 16, 1, -52),
		UITheme.Colors.Secondary,
		options.OnCancel
	)

	createButton(
		"Confirm",
		options.ConfirmText or "Confirm",
		UDim2.new(1, -161, 1, -52),
		UITheme.Colors.Primary,
		options.OnConfirm
	)

	TweenUtil.Play(overlay, TweenInfo.new(UITheme.Animation.Normal), { BackgroundTransparency = 0.4 })
end

return table.freeze(ModalClass)
