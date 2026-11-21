--!strict
--!native

const Players = game:GetService("Players")
const ReplicatedStorage = game:GetService("ReplicatedStorage")

const LocalPlayer = Players.LocalPlayer
const PlayerGui = LocalPlayer:WaitForChild("PlayerGui")

const Shared = ReplicatedStorage:WaitForChild("Shared")
const UI = ReplicatedStorage:WaitForChild("UI")

const ButtonClass = require(UI.Classes.ButtonClass)
const TweenUtil = require(UI.Utility.TweenUtils)
const UITheme = require(UI.Utility.UIThemes)

const BuildingController = require(Shared.Controllers.BuildingController)
const ExplorerController = require(UI.Controllers.ExplorerControllers.ExplorerControllers.ExplorerController)

const SpawnerController = {}

-- Configuration --
const MAX_SPAWN_QUANTITY = 20
const SPAWN_INTERVAL = 0.5

const TOGGLE_BUTTON_ID = "ToggleSpawner"
const SPAWN_BUTTON_ID = "SpawnerUI"

const TOGGLE_SPAWNER_SHOWN_POSITION = UDim2.fromScale(0.506, 0.059)
const TOGGLE_EXPLORER_SHOWN_POSITION = UDim2.fromScale(0.506, 0.168)

const TOGGLE_SPAWNER_SPAWNER_HIDDEN_POSITION = UDim2.fromScale(0.314, 0.059)
const TOGGLE_EXPLORER_SPAWNER_HIDDEN_POSITION = UDim2.fromScale(0.314, 0.168)

const TOGGLE_SPAWNER_EXPLORER_HIDDEN_POSITION = UDim2.fromScale(0.214, 0.059)
const TOGGLE_EXPLORER_EXPLORER_HIDDEN_POSITION = UDim2.fromScale(0.214, 0.168)

const TOGGLE_SPAWNER_CORNER_POSITION = UDim2.new(0.06, -50, 0, 50)
const TOGGLE_EXPLORER_CORNER_POSITION = UDim2.new(0.06, -50, 0, 110)

const SPAWNER_PANEL_DEFAULT_POSITION = UDim2.fromOffset(399, 11)
const SPAWNER_PANEL_CORNER_POSITION = UDim2.fromOffset(8, 11)

-- Private states --
local _spawner: CanvasGroup? = nil
local _toggle: TextButton? = nil
local _explorerToggle: TextButton? = nil
local _quantity: TextBox? = nil
local _spawnButton: TextButton? = nil

local _shown = true
local _initialized = false
local _spawning = false

local _selectedObjectName = "WoodenCrate"

local _visibleTween: Tween? = nil
local _hoverTween: Tween? = nil
local _toggleTween: Tween? = nil
local _explorerToggleTween: Tween? = nil
local _spawnerPanelTween: Tween? = nil

local _visibilityConnection: RBXScriptConnection? = nil
local _explorerVisibilityConnection: RBXScriptConnection? = nil
local _spawnResultConnection: any = nil
local _selectionConnection: any = nil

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

const function getSpawnPivot(Index: number): CFrame?
	const Character = LocalPlayer.Character
	const Root = Character and Character:FindFirstChild("HumanoidRootPart")

	if not Root or not Root:IsA("BasePart") then
		return nil
	end

	const Column = (Index - 1) % 5
	const Row = math.floor((Index - 1) / 5)

	return Root.CFrame * CFrame.new((Column - 2) * 4, 2, -8 - Row * 4)
end

const function updateTogglePositions()
	const Toggle = _toggle
	const ExplorerToggle = _explorerToggle
	const Spawner = _spawner

	if not Toggle or not ExplorerToggle then
		return
	end

	const ExplorerShown = ExplorerController.IsShown()
	const SpawnerShown = _shown
	const BothHidden = not SpawnerShown and not ExplorerShown

	local SpawnerPosition, ExplorerPosition

	if BothHidden then
		SpawnerPosition = TOGGLE_SPAWNER_CORNER_POSITION
		ExplorerPosition = TOGGLE_EXPLORER_CORNER_POSITION
	elseif not SpawnerShown then
		SpawnerPosition = TOGGLE_SPAWNER_SPAWNER_HIDDEN_POSITION
		ExplorerPosition = TOGGLE_EXPLORER_SPAWNER_HIDDEN_POSITION
	elseif not ExplorerShown then
		SpawnerPosition = TOGGLE_SPAWNER_EXPLORER_HIDDEN_POSITION
		ExplorerPosition = TOGGLE_EXPLORER_EXPLORER_HIDDEN_POSITION
	else
		SpawnerPosition = TOGGLE_SPAWNER_SHOWN_POSITION
		ExplorerPosition = TOGGLE_EXPLORER_SHOWN_POSITION
	end

	cancelTween(_toggleTween)
	cancelTween(_explorerToggleTween)
	cancelTween(_spawnerPanelTween)

	_toggleTween = TweenUtil.Play(Toggle, TweenInfo.new(UITheme.Animation.Normal), {
		Position = SpawnerPosition,
	})

	_explorerToggleTween = TweenUtil.Play(ExplorerToggle, TweenInfo.new(UITheme.Animation.Normal), {
		Position = ExplorerPosition,
	})

	if Spawner then
		_spawnerPanelTween = TweenUtil.Play(Spawner, TweenInfo.new(UITheme.Animation.Normal), {
			Position = if ExplorerShown then SPAWNER_PANEL_DEFAULT_POSITION else SPAWNER_PANEL_CORNER_POSITION,
		})
	end
end

const function setShown(Shown: boolean)
	const Spawner = _spawner
	const Toggle = _toggle

	if not Spawner or not Toggle then
		return
	end

	_shown = Shown

	Toggle.Text = if Shown then "Hide" else "Show"
	Toggle.BackgroundColor3 = if Shown then UITheme.Colors.Error else UITheme.Colors.Success

	cancelVisibilityTween()

	if Shown then
		Spawner.Visible = true
	end

	const Tween = TweenUtil.Play(Spawner, TweenInfo.new(UITheme.Animation.Normal), {
		GroupTransparency = if Shown then 0 else 1,
	})

	_visibleTween = Tween

	updateTogglePositions()

	if not Shown then
		_visibilityConnection = Tween.Completed:Connect(function()
			if _visibleTween ~= Tween or _shown then
				return
			end

			Spawner.Visible = false
			_visibleTween = nil

			if _visibilityConnection then
				_visibilityConnection:Disconnect()
				_visibilityConnection = nil
			end
		end)
	end
end

const function spawnObject(Index: number)
	const Pivot = getSpawnPivot(Index)

	if not Pivot then
		warn("[SpawnerController] Character is not available")
		return
	end

	const RequestId = BuildingController.SpawnObject(_selectedObjectName, Pivot)

	if not RequestId then
		warn("[SpawnerController] Failed to send spawn request")
	end
end

const function spawnBatch()
	if _spawning then
		return
	end

	const QuantityBox = _quantity

	if not QuantityBox then
		return
	end

	const Quantity = tonumber(QuantityBox.Text)

	if not Quantity or Quantity % 1 ~= 0 then
		warn("[SpawnerController] Quantity must be a valid integer")
		return
	end

	if Quantity < 1 or Quantity > MAX_SPAWN_QUANTITY then
		warn(`[SpawnerController] Quantity must be between 1 and {MAX_SPAWN_QUANTITY}`)
		return
	end

	_spawning = true

	task.spawn(function()
		for Index = 1, Quantity do
			spawnObject(Index)

			if Index < Quantity then
				task.wait(SPAWN_INTERVAL)
			end
		end

		_spawning = false
	end)
end

const function connectToggle()
	const Toggle = _toggle

	if not Toggle then
		return
	end

	ButtonClass.NewButton(Toggle, {
		Id = TOGGLE_BUTTON_ID,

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

const function connectSpawnButton()
	const SpawnButton = _spawnButton

	if not SpawnButton then
		return
	end

	ButtonClass.NewButton(SpawnButton, {
		Id = SPAWN_BUTTON_ID,

		FunctionNames = {
			Activated = spawnBatch,

			MouseEnter = function()
				cancelTween(_hoverTween)

				_hoverTween = TweenUtil.Play(SpawnButton, TweenInfo.new(UITheme.Animation.Fast), {
					Size = UDim2.fromOffset(220, 55),
				})
			end,

			MouseLeave = function()
				cancelTween(_hoverTween)

				_hoverTween = TweenUtil.Play(SpawnButton, TweenInfo.new(UITheme.Animation.Fast), {
					Size = UDim2.fromOffset(200, 50),
				})
			end,
		},
	})
end

function SpawnerController.Show()
	setShown(true)
end

function SpawnerController.Hide()
	setShown(false)
end

function SpawnerController.Toggle()
	setShown(not _shown)
end

function SpawnerController.IsShown(): boolean
	return _shown
end

function SpawnerController.Clean()
	cancelVisibilityTween()
	cancelTween(_hoverTween)
	cancelTween(_toggleTween)
	cancelTween(_explorerToggleTween)
	cancelTween(_spawnerPanelTween)

	_hoverTween = nil
	_toggleTween = nil
	_explorerToggleTween = nil
	_spawnerPanelTween = nil
	_spawning = false

	ButtonClass.RemoveButton(TOGGLE_BUTTON_ID)
	ButtonClass.RemoveButton(SPAWN_BUTTON_ID)

	if _spawnResultConnection then
		_spawnResultConnection:Disconnect()
		_spawnResultConnection = nil
	end

	if _selectionConnection then
		_selectionConnection:Disconnect()
		_selectionConnection = nil
	end

	if _explorerVisibilityConnection then
		_explorerVisibilityConnection:Disconnect()
		_explorerVisibilityConnection = nil
	end

	_initialized = false
end

function SpawnerController.init()
	if _initialized then
		return
	end

	const ScreenGui = PlayerGui:WaitForChild("Explorer") :: ScreenGui

	const Spawner = ScreenGui:WaitForChild("SpawnerUI") :: CanvasGroup
	const Toggle = ScreenGui:WaitForChild("ToggleSpawner") :: TextButton
	const ExplorerToggle = ScreenGui:WaitForChild("ToggleExplorer") :: TextButton

	const Quantity = Spawner:WaitForChild("Quantity") :: TextBox
	const SpawnButton = Spawner:WaitForChild("Spawn") :: TextButton

	_spawner = Spawner
	_toggle = Toggle
	_explorerToggle = ExplorerToggle
	_quantity = Quantity
	_spawnButton = SpawnButton

	Spawner.Visible = true
	Spawner.GroupTransparency = 0

	_shown = true

	_spawnResultConnection = BuildingController.SpawnResult:Connect(function(RequestId, Success, ObjectId, Reason)
		if not Success then
			warn(`[SpawnerController] Spawn request {RequestId} failed: {Reason}`)
			return
		end

		print(`[SpawnerController] Spawned object with ID {ObjectId}`)
	end)

	_selectionConnection = ExplorerController.ObjectSelected:Connect(function(Name: string)
		_selectedObjectName = Name

		if _spawnButton then
			_spawnButton.Text = `Spawn {Name}`
		end
	end)

	if SpawnButton.Text == "" then
		SpawnButton.Text = `Spawn {_selectedObjectName}`
	end

	_explorerVisibilityConnection = ExplorerController.VisibilityChanged:Connect(function()
		updateTogglePositions()
	end)

	connectToggle()
	connectSpawnButton()

	setShown(true)

	_initialized = true
end

return table.freeze(SpawnerController)
