extends SceneTree

class Stats extends AttributeSet:
	var hp := AttributeData.new(100)

func _initialize():
	var path := "res://addons/GodotGAS/rts/scheduler.gd"
	if not ResourceLoader.exists(path):
		print("FAIL: no match scheduler")
		quit(1)
		return
	var sim = load(path).new(0.01)
	var stats := Stats.new()
	var actor = sim.register(17, stats)
	assert(not actor.is_inside_tree() and not actor.is_networked)
	var mod := GameplayEffectModifier.new()
	mod.attribute_name = "hp"
	mod.magnitude = -4
	var effect := GameplayEffect.new()
	effect.modifiers.append(mod)
	effect.policy = GameplayEffect.DurationPolicy.DURATION
	effect.duration = 0.06
	effect.period = 0.02
	effect.granted_tags.append(&"State.Burn")
	var active = sim.apply(17, effect)
	assert(active != null and actor.has_tag(&"State.Burn"))
	sim.advance(5)
	assert(stats.hp.current_value == 92 and actor.has_tag(&"State.Burn"))
	sim.advance(6)
	assert(stats.hp.current_value == 88 and not actor.has_tag(&"State.Burn"))
	assert(sim.scheduled_count() == 0)
	var boost := GameplayEffect.new()
	boost.modifiers.append(mod)
	boost.policy = GameplayEffect.DurationPolicy.DURATION
	boost.stacking_policy = GameplayEffect.StackingPolicy.REFRESH_DURATION
	boost.max_stacks = 2
	boost.duration = 0.03
	var first = sim.apply(17, boost, 81)
	sim.advance(8)
	assert(sim.apply(17, boost) == first)
	sim.advance(10)
	assert(stats.hp.current_value == 80 and sim.scheduled_count() == 1)
	sim.advance(11)
	assert(stats.hp.current_value == 88)
	var other := Stats.new()
	var source = sim.register(81, other)
	var burn = sim.apply(17, effect, 81)
	sim.unregister(81)
	sim.advance(13)
	assert(not is_instance_valid(source) and other.hp.current_value == 100)
	assert(stats.hp.current_value == 84)
	if burn.spec.context.get_meta("source_id", -1) != 81:
		print("FAIL: lost source id when shooter died")
		quit(1)
		return
	sim.unregister(17)
	assert(sim.scheduled_count() == 0 and not is_instance_valid(actor))
	sim.register(23, Stats.new())
	sim.apply(23, effect)
	var high := Stats.new()
	high.hp.base_value = 1000000
	var changed := []
	var large = sim.register(24, high)
	large.attribute_changed.connect(func(_a,_b,value,_s): changed.append(value))
	var hit := GameplayEffect.new()
	mod = GameplayEffectModifier.new()
	mod.attribute_name = "hp"
	mod.magnitude = -1
	hit.modifiers.append(mod)
	sim.apply(24,hit)
	if changed != [999999.0]:
		print("FAIL: one HP change suppressed at inspector limit")
		quit(1)
		return
	if not _check_clock(load(path)):
		print("FAIL: rounded deadlines or frozen remaining time")
		quit(1)
		return
	if not _check_callbacks(load(path), mod):
		print("FAIL: same-tick callbacks or pulse order")
		quit(1)
		return
	if not _check_retire(load(path), effect):
		print("FAIL: unregister during pulse")
		quit(1)
		return
	if not _check_retire_during_apply(load(path), effect):
		print("FAIL: retired actor timer remained eligible during apply")
		quit(1)
		return
	if not _check_refresh(load(path), mod):
		print("FAIL: refresh shifted pulse or suppressed tick accumulated")
		quit(1)
		return
	print("PASS scheduler")
	quit(0)

func _check_clock(scheduler: Script) -> bool:
	var sim = scheduler.new(0.01)
	var actor: AbilitySystemComponent = sim.register(1, Stats.new())
	var effect := GameplayEffect.new()
	effect.policy = GameplayEffect.DurationPolicy.DURATION
	effect.duration = 0.055
	effect.period = 0.025
	effect.granted_tags.append(&"State.Test")
	var active: ActiveGameplayEffect = sim.apply(1, effect)
	if not is_equal_approx(active.time_remaining, 0.06) or not is_equal_approx(active.time_until_next_tick, 0.03):
		return false
	sim.advance(4)
	if not is_equal_approx(actor.get_tag_duration_remaining(&"State.Test"), 0.02): return false
	actor.remove_active_effect(active)
	sim.advance(100)
	if not is_equal_approx(active.time_remaining, 0.02) or not is_equal_approx(active.time_until_next_tick, 0.02):
		return false
	# Without the scheduler, frame-driven ASCs retain mutable float countdowns.
	var scene := AbilitySystemComponent.new()
	var local := scene.apply_effect_spec(GameplayEffectSpec.new(effect, GameplayEffectContext.new(null)))
	scene._process(0.01)
	var ok := is_equal_approx(local.time_remaining, 0.045) and is_equal_approx(local.time_until_next_tick, 0.015)
	scene.free()
	return ok

func _check_callbacks(scheduler: Script, damage: GameplayEffectModifier) -> bool:
	var sim = scheduler.new(0.01)
	var clock := weakref(sim) as WeakRef
	var log := []
	for id in range(1, 5):
		var actor: AbilitySystemComponent = sim.register(id, Stats.new())
		actor.attribute_changed.connect(func(_a, _b, _c, _d): log.append([clock.get_ref().tick, id, "pulse"]))
		actor.active_effect_removed.connect(func(_active): log.append([clock.get_ref().tick, id, "end"]))
	var fast := GameplayEffect.new()
	fast.modifiers.append(damage)
	fast.policy = GameplayEffect.DurationPolicy.DURATION
	fast.stacking_policy = GameplayEffect.StackingPolicy.REFRESH_DURATION
	fast.max_stacks = 2
	fast.duration = 0.04
	fast.period = 0.02
	var slow := fast.duplicate() as GameplayEffect
	slow.period = 0.04
	var first: ActiveGameplayEffect = sim.apply(1, fast)
	sim.apply(2, slow)
	sim.apply(3, slow)
	sim.get_actor(1).attribute_changed.connect(func(_a, _b, _c, _d):
		var owner = clock.get_ref()
		if owner.tick == 4:
			owner.unregister(3)
			owner.apply(1, fast)
			owner.apply(4, slow)
			# Reentrant catch-up must not skip actor 2 or run the new effect early.
			owner.advance(8)
	)
	sim.advance(3)
	if not is_equal_approx(first.time_until_next_tick, 0.01): return false
	sim.advance(4)
	var expected := [[2, 1, "pulse"], [4, 1, "pulse"], [4, 3, "end"],
		[4, 2, "pulse"], [4, 2, "end"], [6, 1, "pulse"], [8, 1, "pulse"],
		[8, 1, "end"], [8, 4, "pulse"], [8, 4, "end"]]
	if log != expected: print("Observed events: ", log)
	return log == expected and sim.tick == 8 and sim.scheduled_count() == 0


func _check_retire(scheduler: Script, effect: GameplayEffect) -> bool:
	var sim = scheduler.new(0.01)
	var clock := weakref(sim) as WeakRef
	var actor: AbilitySystemComponent = sim.register(1, Stats.new())
	var log := []
	actor.attribute_changed.connect(func(_a, _b, _c, _d):
		clock.get_ref().unregister(1)
		log.append(clock.get_ref().get_actor(1) == null and is_instance_valid(actor))
	)
	sim.apply(1, effect)
	sim.advance(10)
	return log == [true] and not is_instance_valid(actor) and sim.scheduled_count() == 0

func _check_retire_during_apply(scheduler: Script, effect: GameplayEffect) -> bool:
	var sim = scheduler.new(0.01)
	var clock := weakref(sim) as WeakRef
	var stats := Stats.new()
	var actor: AbilitySystemComponent = sim.register(1, stats)
	var counts := []
	actor.active_effect_added.connect(func(_active):
		var owner = clock.get_ref()
		owner.unregister(1)
		counts.append(owner.scheduled_count())
		owner.advance(2)
	)
	sim.apply(1, effect)
	return stats.hp.current_value == 100 and counts == [0] and sim.tick == 2 and not is_instance_valid(actor)

func _check_refresh(scheduler: Script, damage: GameplayEffectModifier) -> bool:
	var sim = scheduler.new(0.01)
	var stats := Stats.new()
	sim.register(1, stats)
	var effect := GameplayEffect.new()
	effect.modifiers.append(damage)
	effect.policy = GameplayEffect.DurationPolicy.DURATION
	effect.stacking_policy = GameplayEffect.StackingPolicy.REFRESH_DURATION
	effect.max_stacks = 2
	effect.duration = 0.05
	effect.period = 0.03
	var active: ActiveGameplayEffect = sim.apply(1, effect)
	active.is_suppressed = true
	sim.advance(4)
	active.is_suppressed = false
	# The old expiry at 5 was queued ahead of the next pulse at 6.
	if sim.apply(1, effect) != active: return false
	sim.advance(5)
	if stats.hp.current_value != 100 or not is_equal_approx(active.time_remaining, 0.04): return false
	sim.advance(6)
	if stats.hp.current_value != 99: return false
	sim.advance(1000000)
	return stats.hp.current_value == 98 and sim.scheduled_count() == 0
