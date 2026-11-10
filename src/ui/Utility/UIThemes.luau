--!strict
--!native

const UITheme = {
	Colors = {
		Primary = Color3.fromRGB(80, 120, 255),
		Secondary = Color3.fromRGB(45, 45, 55),

		Background = Color3.fromRGB(25, 25, 32),
		Surface = Color3.fromRGB(35, 35, 45),

		Text = Color3.fromRGB(245, 245, 250),
		SubText = Color3.fromRGB(170, 170, 180),

		Success = Color3.fromRGB(65, 190, 115),
		Warning = Color3.fromRGB(235, 180, 65),
		Error = Color3.fromRGB(225, 75, 75),
		Info = Color3.fromRGB(75, 145, 225),
	},

	Fonts = {
		Primary = Enum.Font.Gotham,
		Bold = Enum.Font.GothamBold,
		Mono = Enum.Font.RobotoMono,
	},

	Sizes = {
		Small = 12,
		Medium = 16,
		Large = 22,
		Title = 28,
	},

	Animation = {
		Fast = 0.15,
		Normal = 0.25,
		Slow = 0.4,
	},
}

return table.freeze(UITheme)
