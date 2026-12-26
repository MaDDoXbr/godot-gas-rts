extends SceneTree

class MeteredHP extends AttributeData:
	var reads := 0

	func get_working_base() -> float:
		reads += 1
		return super.get_working_base()

class Stats extends AttributeSet:
	var hp := MeteredHP.new(100)
	var trace := []

	func pre_attribute_change(_name: String, value: float) -> float:
		trace.append(["pre", value])
		return maxf(0.0, value)

	func post_attribute_change(_actor: Node, _name: String, old: float, value: float) -> void:
		trace.append(["post", old, value])

func _initialize():
	var sim = preload("res://addons/GodotGAS/rts/scheduler.gd").new(0.01)
	var stats := Stats.new()
	var actor: AbilitySystemComponent = sim.register(1, stats)
	var mod := GameplayEffectModifier.new()
	mod.attribute_name = "hp"
	mod.magnitude = -3
	var burn := GameplayEffect.new()
	burn.modifiers.append(mod)
	burn.policy = GameplayEffect.DurationPolicy.DURATION
	burn.duration = 0.02
	burn.period = 0.01
	burn.event_tags.append(&"Pulse")
	burn.granted_tags.append(&"Burning")
	var active: ActiveGameplayEffect = sim.apply(1, burn)
	var trace := stats.trace
	actor.gameplay_event_received.connect(func(tag, spec):
		trace.append(tag)
		if stats.hp.current_value < 100: spec.mutated_magnitudes["hp"] = -110.0)
	actor.attribute_changed.connect(func(_name, old, value, spec):
		trace.append(["change", old, value, spec.calculated_deltas.hp]))
	actor.tag_removed.connect(func(tag): trace.append(tag))
	actor.active_effect_removed.connect(func(removed): trace.append(removed == active))
	stats.hp.reads = 0
	sim.advance(2)
	var expected := [
		&"Pulse", ["pre", 97.0], ["pre", 97.0], ["change", 100.0, 97.0, -3.0], ["post", 100.0, 97.0],
		&"Pulse", ["pre", -13.0], ["pre", 0.0], ["change", 97.0, 0.0, -110.0], ["post", 97.0, 0.0],
		&"Burning", true,
	]
	if trace != expected or active.spec.calculated_deltas != {"hp": -97.0} or stats.hp.runtime_delta != -100.0:
		print("FAIL pulse order or clamped result: ", trace, active.spec.calculated_deltas)
		quit(1)
		return
	# Per pulse: one target read and one post-clamp aggregation read, no duplicate preview work.
	if stats.hp.reads > 4:
		print("FAIL redundant working-base reads: ", stats.hp.reads)
		quit(1)
		return
	# A persistent modifier must still participate in both preview and commit.
	var other := Stats.new()
	var target: AbilitySystemComponent = sim.register(2, other)
	var boost := GameplayEffect.new()
	boost.policy = GameplayEffect.DurationPolicy.DURATION
	boost.duration = 0.03
	var scale := GameplayEffectModifier.new()
	scale.attribute_name = "hp"
	scale.operation = GameplayEffectModifier.Operation.MULTIPLY
	scale.magnitude = 2.0
	boost.modifiers.append(scale)
	sim.apply(2, boost)
	var previews := []
	target.attribute_changed.connect(func(_name, _old, _value, spec): previews.append(spec.calculated_deltas.hp))
	sim.apply(2, burn)
	sim.advance(4)
	if previews != [-6.0, -6.0] or other.hp.current_value != 188.0:
		print("FAIL pulse under multiplier: ", previews, other.hp.current_value)
		quit(1)
		return
	sim.advance(5)
	if other.hp.current_value != 94.0 or sim.scheduled_count() != 0:
		print("FAIL persistent expiry after pulses")
		quit(1)
		return
	print("PASS pulse hooks, preview, clamping, expiry and working-base reads: ", stats.hp.reads)
	quit(0)
