--!strict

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

-- Private states --
local _toggle: TextButton? = nil
local _currencies: CanvasGroup? = nil
local _shown = true
local _trove = Trove.new()
local _visibleTween: any = nil
local _hoverTween: any = nil

local function cancel(tween: any)
	if tween then
		TweenUtil.Cancel(tween)
	end
end

local function setShown(shown: boolean)
	const currencies = _currencies :: CanvasGroup
	const toggle = _toggle :: TextButton

	_shown = shown
	cancel(_visibleTween)

	toggle.Text = if shown then "Hide" else "Show"

	if shown then
		(_toggle :: TextButton).BackgroundColor3 = UITheme.Colors.Success
		currencies.Visible = true
	else
		(_toggle :: TextButton).BackgroundColor3 = UITheme.Colors.Error
	end

	local tween = TweenUtil.Play(
		currencies :: any,
		TweenInfo.new(UITheme.Animation.Normal),
		{ GroupTransparency = if shown then 0 else 1 }
	)

	TweenUtil.Play(
		currencies:WaitForChild("UIStroke"),
		TweenInfo.new(UITheme.Animation.Normal),
		{ Transparency = if shown then 0 else 1 }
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

	const screenGui = playerGui:WaitForChild("Currency") :: ScreenGui
	const toggle = screenGui:WaitForChild("Button") :: TextButton
	const currencies = screenGui:WaitForChild("Currencies") :: CanvasGroup
	const money = currencies:WaitForChild("Money") :: TextLabel

	_toggle = toggle
	_currencies = currencies

	money.TextColor3 = UITheme.Colors.Success
	toggle.Text = "Hide"
	toggle.BackgroundColor3 = UITheme.Colors.Success

	_trove:Add(Data.currency.Changed(function(currency)
		money.Text = "Money: " .. currency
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
	_trove:Clean()
	_toggle = nil
	_currencies = nil
end

return table.freeze(CurrencyController)
