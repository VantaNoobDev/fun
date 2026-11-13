--!strict
--!native

const TweenService = game:GetService("TweenService")

const TweenUtil = {}

type Properties = { [string]: any }

const _active: { [Instance]: { [string]: Tween } } = setmetatable({}, { __mode = "k" }) :: any

function TweenUtil.Create(instance: Instance, tweenInfo: TweenInfo, properties: Properties): Tween
	return TweenService:Create(instance, tweenInfo, properties)
end

function TweenUtil.Play(instance: Instance, tweenInfo: TweenInfo, properties: Properties): Tween
	local perInstance = _active[instance]
	if not perInstance then
		perInstance = {}
		_active[instance] = perInstance
	end
	const running = perInstance :: { [string]: Tween }

	-- Cancel anything already animating these properties --
	for property in properties do
		const previous = running[property]
		if previous then
			previous:Cancel()
		end
	end

	const tween = TweenUtil.Create(instance, tweenInfo, properties)
	for property in properties do
		running[property] = tween
	end

	tween.Completed:Once(function()
		for property in properties do
			if running[property] == tween then
				running[property] = nil
			end
		end
	end)

	tween:Play()
	return tween
end

function TweenUtil.Cancel(tween: Tween?): ()
	if tween then
		tween:Cancel()
	end
end

function TweenUtil.PlayAndWait(instance: Instance, tweenInfo: TweenInfo, properties: Properties): Enum.PlaybackState
	const tween = TweenUtil.Play(instance, tweenInfo, properties)

	const thread = coroutine.running()
	const timeout = task.delay(tweenInfo.Time + tweenInfo.DelayTime + 1, function()
		task.spawn(thread, Enum.PlaybackState.Cancelled)
	end)

	const state = tween.Completed:Wait()
	task.cancel(timeout)
	return state
end

return table.freeze(TweenUtil)
