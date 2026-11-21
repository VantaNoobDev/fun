--!strict
--!native

const GuiService = game:GetService("GuiService")
const Players = game:GetService("Players")
const ReplicatedStorage = game:GetService("ReplicatedStorage")
const RunService = game:GetService("RunService")
const UserInputService = game:GetService("UserInputService")

const LocalPlayer = Players.LocalPlayer
const PlayerGui = LocalPlayer:WaitForChild("PlayerGui")

const Shared = ReplicatedStorage:WaitForChild("Shared")
const UI = ReplicatedStorage:WaitForChild("UI")

const Data = require(Shared.Data.Data)
const Signal = require(ReplicatedStorage.Packages.Signal)
const ObjectUtils = require(Shared.Services.ObjectService.ObjectServiceUtils)

const ButtonClass = require(UI.Classes.ButtonClass)
const TweenUtil = require(UI.Utility.TweenUtils)
const UITheme = require(UI.Utility.UIThemes)

-- Types --
type PreviewData = {
	Model: Model,
	BasePivot: CFrame,
	Angle: number,
}

const ExplorerController = {
	ObjectSelected = Signal.new(),
	VisibilityChanged = Signal.new(),
}

-- Private states --
local _explorer: CanvasGroup? = nil
local _toggle: TextButton? = nil
local _scrollingFrame: ScrollingFrame? = nil
local _tooltip: TextLabel? = nil

local _shown = true
local _initialized = false
local _selectedId: number? = nil
local _hoveredName: string? = nil

local _visibleTween: Tween? = nil
local _hoverTween: Tween? = nil
local _visibilityConnection: RBXScriptConnection? = nil
local _renderConnection: RBXScriptConnection? = nil

const _inventoryConnections: { () -> () } = {}
const _previewModels: { [number]: PreviewData } = {}
const _entryButtons: { [number]: TextButton } = {}

const BUTTON_ID = "ToggleExplorer"
const ENTRY_PREFIX = "InventoryEntry_"
const PREVIEW_ROTATION_SPEED = 1.1

const function cancelTween(Tween: Tween?)
	if Tween then
		TweenUtil.Cancel(Tween)
	end
end

const function cancelVisibilityTween()
	cancelTween(_visibleTween)
	_visibleTween = nil

	if _visibilityConnection then
		_visibilityConnection:Disconnect()
		_visibilityConnection = nil
	end
end

const function getTemplateForId(Id: number): Model?
	const Folder = ObjectUtils.GetTemplateFolder()

	for _, Child in Folder:GetChildren() do
		if not Child:IsA("Model") then
			continue
		end

		if Child:GetAttribute("InventoryId") == Id or Child:GetAttribute("Id") == Id then
			return Child
		end

		if tonumber(Child.Name) == Id then
			return Child
		end
	end

	if Id == 1 then
		const DefaultTemplate = Folder:FindFirstChild("WoodenCrate")

		if DefaultTemplate and DefaultTemplate:IsA("Model") then
			return DefaultTemplate
		end
	end

	return nil
end

const function clearEntries()
	const ScrollingFrame = _scrollingFrame

	if not ScrollingFrame then
		return
	end

	for _, Child in ScrollingFrame:GetChildren() do
		if Child.Name:sub(1, #ENTRY_PREFIX) == ENTRY_PREFIX then
			Child:Destroy()
		end
	end

	table.clear(_previewModels)
	table.clear(_entryButtons)
end

const function updateSelectionVisuals()
	for Id, Button in _entryButtons do
		const Stroke = Button:FindFirstChildOfClass("UIStroke")

		if Stroke then
			Stroke.Color = if Id == _selectedId then UITheme.Colors.Primary else UITheme.Colors.Secondary
			Stroke.Thickness = if Id == _selectedId then 2 else 1
		end

		Button.BackgroundColor3 = if Id == _selectedId then Color3.fromRGB(48, 62, 92) else UITheme.Colors.Surface
	end
end

const function createPreview(Viewport: ViewportFrame, Template: Model, Id: number)
	const World = Instance.new("WorldModel")
	World.Parent = Viewport

	const PreviewModel = Template:Clone()
	PreviewModel.Name = "PreviewModel"

	for _, Descendant in PreviewModel:GetDescendants() do
		if Descendant:IsA("Script") or Descendant:IsA("LocalScript") then
			Descendant:Destroy()
		elseif Descendant:IsA("BasePart") then
			Descendant.Anchored = true
			Descendant.CanCollide = false
			Descendant.CanTouch = false
			Descendant.CanQuery = false
		elseif Descendant:IsA("ProximityPrompt") or Descendant:IsA("DragDetector") then
			(Descendant :: DragDetector).Enabled = false
		end
	end

	PreviewModel.Parent = World

	const BoundingCFrame, BoundingSize = PreviewModel:GetBoundingBox()
	const BoundingOffset = PreviewModel:GetPivot():ToObjectSpace(BoundingCFrame)

	PreviewModel:PivotTo(BoundingOffset:Inverse())

	const LargestDimension = math.max(BoundingSize.X, BoundingSize.Y, BoundingSize.Z, 1)

	const Distance = LargestDimension * 1.8

	const Camera = Instance.new("Camera")
	Camera.Name = "PreviewCamera"
	Camera.FieldOfView = 38
	Camera.CFrame = CFrame.lookAt(Vector3.new(Distance, Distance * 0.55, Distance), Vector3.zero)
	Camera.Parent = Viewport

	Viewport.CurrentCamera = Camera

	_previewModels[Id] = {
		Model = PreviewModel,
		BasePivot = PreviewModel:GetPivot(),
		Angle = 0,
	}
end

const function showTooltip(Name: string)
	const Tooltip = _tooltip

	if not Tooltip then
		return
	end

	_hoveredName = Name
	Tooltip.Text = Name
	Tooltip.Visible = true
end

const function hideTooltip()
	_hoveredName = nil

	if _tooltip then
		_tooltip.Visible = false
	end
end

const function createEntry(Id: number, Template: Model?, Amount: number)
	const ScrollingFrame = _scrollingFrame

	if not ScrollingFrame then
		return
	end

	const ObjectName = if Template then Template.Name else `Unknown item #{Id}`

	const Button = Instance.new("TextButton")
	Button.Name = ENTRY_PREFIX .. tostring(Id)
	Button.Size = UDim2.fromOffset(88, 88)
	Button.BackgroundColor3 = UITheme.Colors.Surface
	Button.BorderSizePixel = 0
	Button.AutoButtonColor = false
	Button.Text = ""
	Button.LayoutOrder = Id
	Button.ZIndex = 2
	Button.Parent = ScrollingFrame

	const Corner = Instance.new("UICorner")
	Corner.CornerRadius = UDim.new(0, 8)
	Corner.Parent = Button

	const Stroke = Instance.new("UIStroke")
	Stroke.Color = UITheme.Colors.Secondary
	Stroke.Thickness = 1
	Stroke.Parent = Button

	const Viewport = Instance.new("ViewportFrame")
	Viewport.Name = "ObjectViewport"
	Viewport.BackgroundTransparency = 1
	Viewport.Position = UDim2.fromOffset(4, 4)
	Viewport.Size = UDim2.new(1, -8, 1, -8)
	Viewport.ZIndex = 3
	Viewport.Parent = Button

	if Template then
		createPreview(Viewport, Template, Id)
	end

	if Amount > 1 then
		const Quantity = Instance.new("TextLabel")
		Quantity.Name = "Quantity"
		Quantity.AnchorPoint = Vector2.new(1, 1)
		Quantity.Position = UDim2.new(1, -5, 1, -5)
		Quantity.Size = UDim2.fromOffset(28, 18)
		Quantity.BackgroundColor3 = Color3.fromRGB(20, 20, 25)
		Quantity.BackgroundTransparency = 0.1
		Quantity.Font = UITheme.Fonts.Bold
		Quantity.TextSize = 11
		Quantity.TextColor3 = UITheme.Colors.Text
		Quantity.Text = `x{Amount}`
		Quantity.ZIndex = 5
		Quantity.Parent = Button

		const QuantityCorner = Instance.new("UICorner")
		QuantityCorner.CornerRadius = UDim.new(0, 5)
		QuantityCorner.Parent = Quantity
	end

	Button.Activated:Connect(function()
		_selectedId = Id
		updateSelectionVisuals()
		ExplorerController.ObjectSelected:Fire(ObjectName, Id)
	end)

	Button.MouseEnter:Connect(function()
		showTooltip(ObjectName)
	end)

	Button.MouseLeave:Connect(hideTooltip)

	_entryButtons[Id] = Button
end

const function refreshInventory()
	const ScrollingFrame = _scrollingFrame

	if not ScrollingFrame then
		return
	end

	clearEntries()

	const Inventory = Data.client.inventory()
	const TemplateCounts: { [Model]: number } = {}

	for _, Id in Inventory do
		const Template = getTemplateForId(Id)

		if Template then
			TemplateCounts[Template] = (TemplateCounts[Template] or 0) + 1
		end
	end

	const Folder = ObjectUtils.GetTemplateFolder()
	local Id = 0

	for _, Child in Folder:GetChildren() do
		if not Child:IsA("Model") then
			continue
		end

		Id += 1
		createEntry(Id, Child, TemplateCounts[Child] or 0)
	end

	updateSelectionVisuals()
end

const function connectInventory()
	const Inventory = Data.client.inventory

	table.insert(
		_inventoryConnections,
		Inventory.OnInsert(function()
			refreshInventory()
		end)
	)

	table.insert(
		_inventoryConnections,
		Inventory.OnRemove(function()
			refreshInventory()
		end)
	)

	refreshInventory()
end

const function disconnectInventory()
	for _, Disconnect in _inventoryConnections do
		Disconnect()
	end

	table.clear(_inventoryConnections)
end

const function setShown(Shown: boolean)
	const Explorer = _explorer
	const Toggle = _toggle

	if not Explorer or not Toggle then
		return
	end

	_shown = Shown

	Toggle.Text = if Shown then "Hide" else "Show"
	Toggle.BackgroundColor3 = if Shown then UITheme.Colors.Error else UITheme.Colors.Success

	cancelVisibilityTween()

	if Shown then
		Explorer.Visible = true
	end

	const Tween = TweenUtil.Play(Explorer, TweenInfo.new(UITheme.Animation.Normal), {
		GroupTransparency = if Shown then 0 else 1,
	})

	_visibleTween = Tween

	ExplorerController.VisibilityChanged:Fire(Shown)

	if not Shown then
		_visibilityConnection = Tween.Completed:Connect(function()
			if _visibleTween ~= Tween or _shown then
				return
			end

			Explorer.Visible = false
			_visibleTween = nil

			if _visibilityConnection then
				_visibilityConnection:Disconnect()
				_visibilityConnection = nil
			end
		end)
	end
end

const function connectToggle()
	const Toggle = _toggle

	if not Toggle then
		return
	end

	ButtonClass.NewButton(Toggle, {
		Id = BUTTON_ID,

		FunctionNames = {
			Activated = function()
				setShown(not _shown)
			end,

			MouseEnter = function()
				cancelTween(_hoverTween)

				_hoverTween = TweenUtil.Play(Toggle, TweenInfo.new(UITheme.Animation.Fast), {
					Size = UDim2.fromOffset(55, 55),
				})
			end,

			MouseLeave = function()
				cancelTween(_hoverTween)

				_hoverTween = TweenUtil.Play(Toggle, TweenInfo.new(UITheme.Animation.Fast), {
					Size = UDim2.fromOffset(50, 50),
				})
			end,
		},
	})
end

const function updatePreviews(DeltaTime: number)
	for Id, Preview in _previewModels do
		if not Preview.Model.Parent then
			_previewModels[Id] = nil
			continue
		end

		Preview.Angle = (Preview.Angle + DeltaTime * PREVIEW_ROTATION_SPEED) % (math.pi * 2)

		Preview.Model:PivotTo(CFrame.Angles(0, Preview.Angle, 0) * Preview.BasePivot)
	end

	if _hoveredName and _tooltip and _tooltip.Visible then
		const MousePosition = UserInputService:GetMouseLocation()
		const GuiInset = GuiService:GetGuiInset()

		_tooltip.Position =
			UDim2.fromOffset(MousePosition.X - GuiInset.X + 14, math.max(0, MousePosition.Y - GuiInset.Y - 30))
	end
end

function ExplorerController.Show()
	setShown(true)
end

function ExplorerController.Hide()
	setShown(false)
end

function ExplorerController.Toggle()
	setShown(not _shown)
end

function ExplorerController.IsShown(): boolean
	return _shown
end

function ExplorerController.RefreshInventory()
	refreshInventory()
end

function ExplorerController.Clean()
	cancelVisibilityTween()
	cancelTween(_hoverTween)

	_hoverTween = nil

	if _renderConnection then
		_renderConnection:Disconnect()
		_renderConnection = nil
	end

	disconnectInventory()
	clearEntries()
	hideTooltip()

	ButtonClass.RemoveButton(BUTTON_ID)

	_initialized = false
end

function ExplorerController.init()
	if _initialized then
		return
	end

	const ScreenGui = PlayerGui:WaitForChild("Explorer") :: ScreenGui
	const Explorer = ScreenGui:WaitForChild("ExplorerUI") :: CanvasGroup
	const Toggle = ScreenGui:WaitForChild("ToggleExplorer") :: TextButton
	const ScrollingFrame = Explorer:WaitForChild("ScrollingFrame") :: ScrollingFrame

	_explorer = Explorer
	_toggle = Toggle
	_scrollingFrame = ScrollingFrame

	ScrollingFrame.AutomaticCanvasSize = Enum.AutomaticSize.Y
	ScrollingFrame.CanvasSize = UDim2.fromOffset(0, 0)

	const Tooltip = Instance.new("TextLabel")
	Tooltip.Name = "ExplorerObjectTooltip"
	Tooltip.AnchorPoint = Vector2.zero
	Tooltip.AutomaticSize = Enum.AutomaticSize.XY
	Tooltip.BackgroundColor3 = Color3.fromRGB(18, 18, 22)
	Tooltip.BackgroundTransparency = 0.05
	Tooltip.BorderSizePixel = 0
	Tooltip.Font = UITheme.Fonts.Bold
	Tooltip.TextSize = 12
	Tooltip.TextColor3 = UITheme.Colors.Text
	Tooltip.TextXAlignment = Enum.TextXAlignment.Center
	Tooltip.TextYAlignment = Enum.TextYAlignment.Center
	Tooltip.Size = UDim2.fromOffset(0, 0)
	Tooltip.Position = UDim2.fromOffset(0, 0)
	Tooltip.Visible = false
	Tooltip.ZIndex = 100
	Tooltip.Parent = PlayerGui:WaitForChild("Explorer")

	const TooltipPadding = Instance.new("UIPadding")
	TooltipPadding.PaddingLeft = UDim.new(0, 8)
	TooltipPadding.PaddingRight = UDim.new(0, 8)
	TooltipPadding.PaddingTop = UDim.new(0, 4)
	TooltipPadding.PaddingBottom = UDim.new(0, 4)
	TooltipPadding.Parent = Tooltip

	const TooltipCorner = Instance.new("UICorner")
	TooltipCorner.CornerRadius = UDim.new(0, 5)
	TooltipCorner.Parent = Tooltip

	_tooltip = Tooltip

	Explorer.Visible = true
	Explorer.GroupTransparency = 0
	_shown = true

	connectToggle()
	connectInventory()

	_renderConnection = RunService.RenderStepped:Connect(updatePreviews)

	setShown(true)

	_initialized = true
end

return table.freeze(ExplorerController)
