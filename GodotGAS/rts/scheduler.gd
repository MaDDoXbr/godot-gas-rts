extends RefCounted
## One owner per simulation. Detached ASCs never process frames or create RPC peers.
## Register fresh attribute instances; do not share mutable sets across actors.
var _clock := ActiveGameplayEffect.FixedClock.new()
var tick: int:
	get: return _clock.tick
	set(value): _clock.tick = value
var step: float:
	get: return _clock.step
	set(value): _clock.step = value
var _actors := {}
# Each timer occupies exactly one bucket, at its earliest deadline.
var _buckets := {}
var _sequence := 0
var _count := 0
var _target := -1
# A Node emitting a signal cannot be freed until its method returns.
var _busy: Array[AbilitySystemComponent] = []
var _retired: Array[AbilitySystemComponent] = []

func _init(seconds_per_tick: float):
	assert(seconds_per_tick > 0)
	step = seconds_per_tick

func register(id: int, stats: AttributeSet) -> AbilitySystemComponent:
	if _actors.has(id): return null
	var actor := AbilitySystemComponent.new()
	actor.attribute_sets.append(stats)
	actor.is_networked = false
	actor.set_process(false)
	actor.active_effect_added.connect(_schedule.bind(actor))
	actor.active_effect_removed.connect(_forget)
	actor.duration_refreshed.connect(_refresh)
	_actors[id] = actor
	return actor

func get_actor(id: int) -> AbilitySystemComponent:
	return _actors.get(id)

func unregister(id: int):
	var actor := get_actor(id)
	if actor:
		_actors.erase(id)
		if actor in _busy:
			_retired.append(actor)
			# Only destruction is deferred: callbacks can advance before _finish_call().
			actor.active_effect_added.disconnect(_schedule)
			for active in actor._active_effects: _forget(active)
		else:
			actor.free()

func _finish_call():
	_busy.pop_back()
	if _busy.is_empty():
		while not _retired.is_empty(): _retired.pop_back().free()

func _notification(what: int):
	if what == NOTIFICATION_PREDELETE:
		# Cleanup emits removal signals even during scheduler destruction.
		_buckets.clear()
		for actor in _actors.values(): actor.free()

func apply(id: int, effect: GameplayEffect, source_id: int = 0, magnitudes: Dictionary = {}) -> ActiveGameplayEffect:
	var actor := get_actor(id)
	if not actor or not effect: return null
	var context := GameplayEffectContext.new(get_actor(source_id))
	context.set_meta("source_id", source_id)
	context.set_meta("target_id", id)
	var spec := GameplayEffectSpec.new(effect, context)
	spec.application_time = tick * step
	for key in magnitudes: spec.set_set_by_caller_magnitude(key, magnitudes[key])
	_busy.append(actor)
	var result := actor.apply_effect_spec(spec)
	_finish_call()
	return result

func _ticks(seconds: float) -> int:
	return maxi(1, ceili(seconds / step - 1e-9))

func _schedule(active: ActiveGameplayEffect, actor: AbilitySystemComponent):
	var policy := active.spec.effect_def.policy
	if policy == GameplayEffect.DurationPolicy.TURN_BASED: return
	if active.spec.period <= 0 and policy != GameplayEffect.DurationPolicy.DURATION: return
	active._actor = actor
	active._clock = _clock
	active._sequence = _sequence
	_sequence += 1
	_count += 1
	if active.spec.period > 0:
		active._period = _ticks(active.spec.period)
		active._pulse = tick + active._period
	if policy == GameplayEffect.DurationPolicy.DURATION:
		active._expiry = tick + _ticks(active.time_remaining)
	_queue(active)

func _queue(active: ActiveGameplayEffect):
	var due := active._expiry
	if active._period > 0 and (due < 0 or active._pulse < due): due = active._pulse
	if active._due == due: return
	_dequeue(active)
	active._due = due
	if not _buckets.has(due): _buckets[due] = {}
	_buckets[due][active._sequence] = active

func _dequeue(active: ActiveGameplayEffect):
	# The current bucket was detached before invoking any callbacks.
	if active._due > tick:
		var bucket: Dictionary = _buckets[active._due]
		bucket.erase(active._sequence)
		if bucket.is_empty(): _buckets.erase(active._due)

func _refresh(active: ActiveGameplayEffect):
	if not active._clock: return
	active._expiry = tick + _ticks(active._duration)
	_queue(active)

func _forget(active: ActiveGameplayEffect):
	if not active._clock: return
	if not _buckets.is_empty(): _dequeue(active)
	_count -= 1
	active._detach_timer()

func scheduled_count() -> int:
	return _count

func advance(to_tick: int):
	if to_tick <= _clock.tick: return
	# A callback may request more time, but finish this bucket first.
	if _target >= 0:
		_target = maxi(_target, to_tick)
		return
	if _buckets.is_empty():
		_clock.tick = to_tick
		return
	_target = to_tick
	while _clock.tick < _target:
		var now := _clock.tick + 1
		# Ordinary steps need just one lookup. Skip long sparse gaps on catch-up.
		if _target > now and not _buckets.has(now):
			if _buckets.is_empty():
				_clock.tick = _target
				break
			if _target - now > _buckets.size():
				now = mini(_target, _buckets.keys().min())
		_clock.tick = now
		if not _buckets.has(now): continue
		var bucket: Dictionary = _buckets[now]
		_buckets.erase(now)
		# Requeued pulses can meet newer effects already waiting in the bucket.
		var order := bucket.keys()
		order.sort()
		for sequence in order:
			var active: ActiveGameplayEffect = bucket[sequence]
			if not active._clock or active._due != now: continue
			if active._pulse == now:
				active._pulse += active._period
				if not active.is_suppressed:
					_busy.append(active._actor)
					active._actor.execute_period(active)
					_finish_call()
				if not active._clock: continue
			if active._expiry == now:
				_busy.append(active._actor)
				active._actor.remove_active_effect(active)
				_finish_call()
			else:
				_queue(active)
	_target = -1