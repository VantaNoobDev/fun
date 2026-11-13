--!strict
--!native

--// Services
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

--// Player
local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")

--// Dependencies
local Shared = ReplicatedStorage:WaitForChild("Shared")
local UI = ReplicatedStorage:WaitForChild("UI")

local ButtonClass = require(UI.Classes.ButtonClass)
local TweenUtil = require(UI.Utility.TweenUtils)
local UITheme = require(UI.Utility.UIThemes)

local BuildingController = require(Shared.Controllers.BuildingController)
local ExplorerController = require(UI.Controllers.ExplorerControllers.ExplorerControllers.ExplorerController)

--// Controller
local SpawnerController = {}

--// Configuration
local MAX_SPAWN_QUANTITY = 20
local SPAWN_INTERVAL = 0.5

local TOGGLE_BUTTON_ID = "ToggleSpawner"
local SPAWN_BUTTON_ID = "SpawnerUI"

--// Toggle positions
local TOGGLE_SPAWNER_SHOWN_POSITION = UDim2.fromScale(0.506, 0.059)
local TOGGLE_EXPLORER_SHOWN_POSITION = UDim2.fromScale(0.506, 0.168)

--// When the spawner UI is hidden, the toggles shift to X = 0.314
local TOGGLE_SPAWNER_SPAWNER_HIDDEN_POSITION = UDim2.fromScale(0.314, 0.059)
local TOGGLE_EXPLORER_SPAWNER_HIDDEN_POSITION = UDim2.fromScale(0.314, 0.168)

--// When the object explorer is hidden, the toggles shift to X = 0.214
local TOGGLE_SPAWNER_EXPLORER_HIDDEN_POSITION = UDim2.fromScale(0.214, 0.059)
local TOGGLE_EXPLORER_EXPLORER_HIDDEN_POSITION = UDim2.fromScale(0.214, 0.168)

local TOGGLE_SPAWNER_CORNER_POSITION = UDim2.new(0.06, -50, 0, 50)
local TOGGLE_EXPLORER_CORNER_POSITION = UDim2.new(0.06, -50, 0, 110)

--// Panel positions
local SPAWNER_PANEL_DEFAULT_POSITION = UDim2.fromOffset(399, 11)
local SPAWNER_PANEL_CORNER_POSITION = UDim2.fromOffset(8, 11)

--// Private state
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

--// Utilities
local function cancelTween(Tween: Tween?)
	if Tween then
		TweenUtil.Cancel(Tween)
	end
end

local function cancelVisibilityTween()
	cancelTween(_visibleTween)
	_visibleTween = nil

	if _visibilityConnection then
		_visibilityConnection:Disconnect()
		_visibilityConnection = nil
	end
end

local function getSpawnPivot(Index: number): CFrame?
	local Character = LocalPlayer.Character
	local Root = Character and Character:FindFirstChild("HumanoidRootPart")

	if not Root or not Root:IsA("BasePart") then
		return nil
	end

	local Column = (Index - 1) % 5
	local Row = math.floor((Index - 1) / 5)

	return Root.CFrame * CFrame.new((Column - 2) * 4, 2, -8 - Row * 4)
end

--// Visibility
local function updateTogglePositions()
	local Toggle = _toggle
	local ExplorerToggle = _explorerToggle
	local Spawner = _spawner

	if not Toggle or not ExplorerToggle then
		return
	end

	local ExplorerShown = ExplorerController.IsShown()
	local SpawnerShown = _shown
	local BothHidden = not SpawnerShown and not ExplorerShown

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

	--// When the explorer is hidden, the spawner panel takes its place in the corner
	if Spawner then
		_spawnerPanelTween = TweenUtil.Play(Spawner, TweenInfo.new(UITheme.Animation.Normal), {
			Position = if ExplorerShown then SPAWNER_PANEL_DEFAULT_POSITION else SPAWNER_PANEL_CORNER_POSITION,
		})
	end
end

local function setShown(Shown: boolean)
	local Spawner = _spawner
	local Toggle = _toggle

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

	local Tween = TweenUtil.Play(Spawner, TweenInfo.new(UITheme.Animation.Normal), {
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

--// Spawning
local function spawnObject(Index: number)
	local Pivot = getSpawnPivot(Index)

	if not Pivot then
		warn("[SpawnerController] Character is not available")
		return
	end

	local RequestId = BuildingController.SpawnObject(_selectedObjectName, Pivot)

	if not RequestId then
		warn("[SpawnerController] Failed to send spawn request")
	end
end

local function spawnBatch()
	if _spawning then
		return
	end

	local QuantityBox = _quantity

	if not QuantityBox then
		return
	end

	local Quantity = tonumber(QuantityBox.Text)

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

--// Buttons
local function connectToggle()
	local Toggle = _toggle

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

local function connectSpawnButton()
	local SpawnButton = _spawnButton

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

--// Public API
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

--// Initialization
function SpawnerController.init()
	if _initialized then
		return
	end

	local ScreenGui = PlayerGui:WaitForChild("Explorer") :: ScreenGui

	local Spawner = ScreenGui:WaitForChild("SpawnerUI") :: CanvasGroup
	local Toggle = ScreenGui:WaitForChild("ToggleSpawner") :: TextButton
	local ExplorerToggle = ScreenGui:WaitForChild("ToggleExplorer") :: TextButton

	local Quantity = Spawner:WaitForChild("Quantity") :: TextBox
	local SpawnButton = Spawner:WaitForChild("Spawn") :: TextButton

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
