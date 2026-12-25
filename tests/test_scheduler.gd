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
	print("PASS scheduler")
	quit(0)
