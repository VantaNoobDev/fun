--!strict
--!native

const ReplicatedStorage = game:GetService("ReplicatedStorage")
const UI = ReplicatedStorage:WaitForChild("UI")

const TweenUtil = require(UI.Utility.TweenUtils)
const UITheme = require(UI.Utility.UIThemes)

-- Types --
export type ProgressBar = {
	SetProgress: (self: ProgressBar, progress: number, animated: boolean?) -> (),
	Destroy: (self: ProgressBar) -> (),
}

type ProgressBarData = {
	Container: Frame,
	Fill: Frame,
	CurrentProgress: number,
}

const ProgressBarModule = {}

function ProgressBarModule.NewProgressBar(container: Frame): ProgressBar
	const fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(0, 1)
	fill.BackgroundColor3 = UITheme.Colors.Success
	fill.BorderSizePixel = 0
	fill.Parent = container

	const corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 4)
	corner.Parent = fill

	const data: ProgressBarData = {
		Container = container,
		Fill = fill,
		CurrentProgress = 0,
	}

	const functions = {} :: any

	function functions:SetProgress(progress: number, animated: boolean?)
		assert(progress == progress, "Progress cannot be NaN")

		progress = math.clamp(progress, 0, 1)
		data.CurrentProgress = progress

		const target = {
			Size = UDim2.fromScale(progress, 1),
		}

		if animated then
			TweenUtil.Play(data.Fill, TweenInfo.new(UITheme.Animation.Normal + 0.05, Enum.EasingStyle.Quad), target)
		else
			data.Fill.Size = target.Size
		end
	end

	function functions:Destroy()
		data.Fill:Destroy()
	end

	return functions
end

return table.freeze(ProgressBarModule)
