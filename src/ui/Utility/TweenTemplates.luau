--!strict
--!native

const TweenTemplates = {
	Back = {
		Duration = 0.35,
		EasingStyle = Enum.EasingStyle.Back,
		EasingDirection = Enum.EasingDirection.Out,
	},

	Bounce = {
		Duration = 0.5,
		EasingStyle = Enum.EasingStyle.Bounce,
		EasingDirection = Enum.EasingDirection.Out,
	},

	Elastic = {
		Duration = 0.6,
		EasingStyle = Enum.EasingStyle.Elastic,
		EasingDirection = Enum.EasingDirection.Out,
	},

	Smooth = {
		Duration = 0.3,
		EasingStyle = Enum.EasingStyle.Quint,
		EasingDirection = Enum.EasingDirection.Out,
	},

	Linear = {
		Duration = 0.25,
		EasingStyle = Enum.EasingStyle.Linear,
		EasingDirection = Enum.EasingDirection.Out,
	},
}

return table.freeze(TweenTemplates)
