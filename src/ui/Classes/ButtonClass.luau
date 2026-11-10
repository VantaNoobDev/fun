--!strict
--!native

const ReplicatedStorage = game:GetService("ReplicatedStorage")

const Packages = ReplicatedStorage:WaitForChild("Packages")

const Signal = require(Packages:WaitForChild("Signal"))

-- Types

type SignalLike<T...> = {
	Connect: (self: SignalLike<T...>, Callback: (T...) -> ()) -> any,
	Once: (self: SignalLike<T...>, Callback: (T...) -> ()) -> any,
	Fire: (self: SignalLike<T...>, T...) -> (),
	Wait: (self: SignalLike<T...>) -> T...,
	Destroy: (self: SignalLike<T...>) -> (),
}

type ButtonEvent = "Activated" | "MouseButton1Click" | "MouseButton2Click" | "MouseEnter" | "MouseLeave"

type ButtonSignals = {
	[string]: SignalLike<...any>,
}

type ButtonConnections = {
	[string]: RBXScriptConnection,
}

type ButtonData = {
	Button: GuiButton,
	Signals: ButtonSignals,
	Connections: ButtonConnections,
}

type NewButton = {
	Id: string,
	FunctionNames: { ButtonEvent },
}

-- Private state

local _buttons: { [string]: ButtonData } = {}

-- Button Class

local ButtonClass = {}

function ButtonClass.NewButton(button: GuiButton, buttonInformation: NewButton): ButtonSignals
	assert(not _buttons[buttonInformation.Id], `Button already registered: {buttonInformation.Id}`)
	assert(button:IsA("GuiButton"), "Expected a GuiButton")

	const buttonSignals: ButtonSignals = {}
	const buttonConnections: ButtonConnections = {}

	for _, functionName in buttonInformation.FunctionNames do
		assert(not buttonSignals[functionName], `Duplicate button event: {functionName}`)

		const customSignal = Signal.new() :: SignalLike<...any>
		buttonSignals[functionName] = customSignal

		const connection = button[functionName]:Connect(function(...)
			customSignal:Fire(...)
		end)

		buttonConnections[functionName] = connection
	end

	_buttons[buttonInformation.Id] = {
		Button = button,
		Signals = buttonSignals,
		Connections = buttonConnections,
	}

	return buttonSignals
end

function ButtonClass.GetButton(id: string): ButtonData?
	return _buttons[id]
end

function ButtonClass.RemoveButton(id: string): ()
	const buttonData = _buttons[id]

	if not buttonData then
		return
	end

	_buttons[id] = nil

	for _, connection in buttonData.Connections do
		connection:Disconnect()
	end

	for _, signal in buttonData.Signals do
		signal:Destroy()
	end
end

function ButtonClass.DestroyAll(): ()
	for id in _buttons do
		ButtonClass.RemoveButton(id)
	end
end

return table.freeze(ButtonClass)
