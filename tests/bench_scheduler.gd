extends SceneTree

class Stats extends AttributeSet:
	var hp := AttributeData.new(100)

func _initialize():
	for count in [100, 500, 1000, 2000]: measure(count)
	print("PASS scale smoke")
	quit(0)

func measure(count: int):
	var sim = preload("res://addons/GodotGAS/rts/scheduler.gd").new(0.01)
	var mod := GameplayEffectModifier.new()
	mod.attribute_name = "hp"
	mod.magnitude = -3
	var effect := GameplayEffect.new()
	effect.modifiers.append(mod)
	effect.policy = GameplayEffect.DurationPolicy.DURATION
	effect.duration = 0.1
	effect.period = 0.05
	var mem := OS.get_static_memory_usage()
	for id in range(1,count+1): sim.register(id,Stats.new())
	var bytes := OS.get_static_memory_usage()-mem
	var start := Time.get_ticks_usec()
	for i in 1000: sim.advance(i+1)
	var idle := Time.get_ticks_usec()-start
	for id in range(1,count+1): sim.apply(id,effect)
	var peak := 0
	for i in 10:
		start = Time.get_ticks_usec()
		sim.advance(1001+i)
		peak = maxi(peak,Time.get_ticks_usec()-start)
	assert(sim.scheduled_count()==0)
	for id in range(1,count+1): assert(sim.get_actor(id).get_attribute("hp").current_value == 94)
	print(count," actors bytes=",bytes," idle1000_us=",idle," periodic_peak_us=",peak)
