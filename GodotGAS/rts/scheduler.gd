extends RefCounted
## One owner per simulation. Detached ASCs never process frames or create RPC peers.
## Register fresh attribute instances; do not share mutable sets across actors.
var tick := 0
var step: float
var _actors := {}
var _timers := {}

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
		actor.free()

func _notification(what: int):
	if what == NOTIFICATION_PREDELETE:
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
	return actor.apply_effect_spec(spec)

func _ticks(seconds: float) -> int:
	return maxi(1, ceili(seconds / step - 1e-9))

func _schedule(active: ActiveGameplayEffect, actor: AbilitySystemComponent):
	var policy := active.spec.effect_def.policy
	if policy == GameplayEffect.DurationPolicy.TURN_BASED: return
	var periodic := active.spec.period > 0
	if not periodic and policy != GameplayEffect.DurationPolicy.DURATION: return
	var period := _ticks(active.spec.period) if periodic else 0
	_timers[active] = {"actor":actor, "period":period, "next":tick + period, "end":-1}
	if policy == GameplayEffect.DurationPolicy.DURATION: _refresh(active)

func _refresh(active: ActiveGameplayEffect):
	if _timers.has(active):
		_timers[active].end = tick + _ticks(active.time_remaining)

func _forget(active: ActiveGameplayEffect):
	_timers.erase(active)

func scheduled_count() -> int:
	return _timers.size()

func advance(to_tick: int):
	# Snapshot handles: callbacks can purge a later effect or add a new one.
	while tick < to_tick:
		if _timers.is_empty():
			tick = to_tick
			return
		tick += 1
		for active in _timers.keys():
			if not _timers.has(active): continue
			var timer: Dictionary = _timers[active]
			if timer.period > 0:
				if timer.next == tick:
					timer.next += timer.period
					if not active.is_suppressed: timer.actor.execute_period(active)
				active.time_until_next_tick = (timer.next - tick) * step
			if timer.end >= 0 and _timers.has(active):
				active.time_remaining = (timer.end - tick) * step
				if timer.end <= tick: timer.actor.remove_active_effect(active)
