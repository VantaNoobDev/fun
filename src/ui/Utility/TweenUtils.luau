--!strict
--!native

const TweenService = game:GetService("TweenService")

const TweenUtil = {}

function TweenUtil.Create(instance: Instance, tweenInfo: TweenInfo, properties: { [string]: any }): Tween
	return TweenService:Create(instance, tweenInfo, properties)
end

function TweenUtil.Play(instance: Instance, tweenInfo: TweenInfo, properties: { [string]: any }): Tween
	const tween = TweenUtil.Create(instance, tweenInfo, properties)
	tween:Play()

	return tween
end

function TweenUtil.Cancel(tween: Tween): ()
	tween:Cancel()
end

function TweenUtil.PlayAndWait(
	instance: Instance,
	tweenInfo: TweenInfo,
	properties: { [string]: any }
): Enum.PlaybackState
	const tween = TweenUtil.Create(instance, tweenInfo, properties)

	tween:Play()

	const playbackState = tween.Completed:Wait()
	tween:Destroy()

	return playbackState
end

return table.freeze(TweenUtil)
