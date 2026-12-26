## A tracked, runtime instance of a GameplayEffectSpec currently applied to an ASC.
##
## Manages the state, duration, and periodic ticks of an active effect.
##
## @meta_addon: GodotGAS
## @meta_author: YulRun (https://YulRun.Dev)
## @meta_license: MIT

@icon("res://addons/GodotGAS/icons/godot_gas_asc.svg")
class_name ActiveGameplayEffect extends RefCounted

## The live, wrapped instance of the effect being applied.
## This securely holds the Context, Target Data, Level, and the base Definition.
var spec: GameplayEffectSpec

## Each stack keeps the magnitudes evaluated when it was applied.
var stack_specs: Array[GameplayEffectSpec] = []

## Diagnostic snapshot of the most recent change to current values.
## Removal and suppression reaggregate from the remaining active effects.
## Format: { "attribute_name": amount_changed }
var applied_deltas: Dictionary = {}

# Detached effects share only the clock, never a reference back to the scheduler.
class FixedClock:
	var tick := 0
	var step: float

# Inline deadlines avoid a separate allocation per timed effect.
var _clock: FixedClock
var _actor: Node
var _sequence: int
var _period := 0
var _pulse := -1
var _expiry := -1
var _due := -1
var _duration := 0.0

## The remaining duration of the effect. The ASC writes the new duration
## immediately before emitting duration_refreshed, including dynamic specs.
var time_remaining: float:
	get:
		if _clock and _expiry >= 0:
			return (_expiry - _clock.tick) * _clock.step
		return _duration
	set(value):
		_duration = value

## The internal clock tracking the time until the next periodic tick.
var time_until_next_tick: float = 0.0:
	get:
		if _clock and _period > 0:
			return (_pulse - _clock.tick) * _clock.step
		return time_until_next_tick

## Indicates if the effect is currently suspended by an ongoing tag query.
var is_suppressed: bool = false

## The current number of stacks this effect has accumulated.
var stack_count: int = 1

## Holds references to any looping visual/audio cues tied to this effect's lifecycle.
var active_cues: Array[GameplayCueNotify] = []


# Freeze both values for callers holding a removed effect.
func _detach_timer() -> void:
	_duration = time_remaining
	var next := time_until_next_tick
	_clock = null
	_actor = null
	time_until_next_tick = next


#region Initialization
func _init(in_spec: GameplayEffectSpec) -> void:
	spec = in_spec
	stack_specs.append(in_spec)
	
	var effect = spec.effect_def
	if effect.policy == GameplayEffect.DurationPolicy.DURATION:
		time_remaining = spec.duration
		
	if spec.period > 0.0:
		time_until_next_tick = spec.period
#endregion


#region QoL Helpers
## Quickly access the base Resource definition.
func get_effect_def() -> GameplayEffect:
	return spec.effect_def if spec else null


## Quickly access the overarching Entity that cast this effect.
func get_instigator() -> Node:
	if spec and spec.context and spec.context.instigator:
		return spec.context.instigator
		
	return null


## Quickly retrieve the unique targets captured when this effect was fired.
func get_target_nodes() -> Array[Node]:
	if spec and spec.context and spec.context.target_data:
		return spec.context.target_data.get_target_nodes()
		
	return []
#endregion