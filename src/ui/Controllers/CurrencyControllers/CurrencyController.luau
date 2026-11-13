--!strict
--!native

const Players = game:GetService("Players")
const ReplicatedStorage = game:GetService("ReplicatedStorage")

const localPlayer = Players.LocalPlayer
const playerGui = localPlayer:WaitForChild("PlayerGui")

const Shared = ReplicatedStorage:WaitForChild("Shared")
const UI = ReplicatedStorage:WaitForChild("UI")

const Trove = require(ReplicatedStorage.Packages.Trove)
const ButtonClass = require(UI.Classes.ButtonClass)
const TweenUtil = require(UI.Utility.TweenUtils)
const UITheme = require(UI.Utility.UIThemes)
const Data = require(Shared.Data.Data).client

const CurrencyController = {}

-- Toggle positions --
local TOGGLE_SHOWN_POSITION = UDim2.fromOffset(417, 515)

--// Same corner the spawner and explorer toggles collapse to (stacked below them)
local TOGGLE_CORNER_POSITION = UDim2.fromOffset(30, 515)

-- Private states --
local _toggle: TextButton? = nil
local _currencies: CanvasGroup? = nil
local _shown = true
local _trove = Trove.new()
local _visibleTween: any = nil
local _hoverTween: any = nil
local _positionTween: any = nil

local function cancel(tween: any)
	if tween then
		TweenUtil.Cancel(tween)
	end
end

local function setShown(shown: boolean)
	local currencies = _currencies :: CanvasGroup
	local toggle = _toggle :: TextButton

	_shown = shown
	cancel(_visibleTween)
	cancel(_positionTween)

	toggle.Text = if shown then "Hide" else "Show"
	toggle.BackgroundColor3 = if shown then UITheme.Colors.Error else UITheme.Colors.Success

	_positionTween = TweenUtil.Play(
		toggle :: any,
		TweenInfo.new(UITheme.Animation.Normal),
		{ Position = if shown then TOGGLE_SHOWN_POSITION else TOGGLE_CORNER_POSITION }
	)

	if shown then
		currencies.Visible = true
	end

	local tween = TweenUtil.Play(
		currencies :: any,
		TweenInfo.new(UITheme.Animation.Normal),
		{ GroupTransparency = if shown then 0 else 1 }
	)
	_visibleTween = tween

	if not shown and tween then
		tween.Completed:Once(function(state)
			if state == Enum.PlaybackState.Completed and not _shown then
				currencies.Visible = false
			end
		end)
	end
end

function CurrencyController.init(): ()
	if _toggle then
		return
	end

	local screenGui = playerGui:WaitForChild("Currency") :: ScreenGui
	local toggle = screenGui:WaitForChild("Button") :: TextButton
	local currencies = screenGui:WaitForChild("Currencies") :: CanvasGroup
	local money = currencies:WaitForChild("Money") :: TextLabel

	_toggle = toggle
	_currencies = currencies

	money.TextColor3 = UITheme.Colors.Success
	toggle.Text = "Hide"
	toggle.BackgroundColor3 = UITheme.Colors.Error

	--money.Text = "Money: " .. Data.currency.Get() --
	_trove:Add(Data.currency.Changed(function(currency)
		money.Text = "Money: " .. tostring(currency)
	end))

	ButtonClass.NewButton(toggle, {
		Id = "CurrenciesToggleButton",
		FunctionNames = {
			Activated = function()
				setShown(not _shown)
			end,
			MouseEnter = function()
				cancel(_hoverTween)
				_hoverTween = TweenUtil.Play(
					toggle :: any,
					TweenInfo.new(UITheme.Animation.Fast),
					{ Size = UDim2.fromOffset(55, 55) }
				)
			end,
			MouseLeave = function()
				cancel(_hoverTween)
				_hoverTween = TweenUtil.Play(
					toggle :: any,
					TweenInfo.new(UITheme.Animation.Fast),
					{ Size = UDim2.fromOffset(50, 50) }
				)
			end,
		},
	})
end

function CurrencyController.Show(): ()
	setShown(true)
end

function CurrencyController.Close(): ()
	setShown(false)
end

function CurrencyController.Clean(): ()
	cancel(_visibleTween)
	cancel(_hoverTween)
	cancel(_positionTween)
	_trove:Clean()
	_toggle = nil
	_currencies = nil
end

return table.freeze(CurrencyController)
