# GodotGAS-RTS

Local adaptation of https://github.com/MaDDoXbr/godot-gas-rts from https://github.com/yulrun/godot-gas commit 466b877d368c9fb817586992756fc8e8bbc4f67d. Retain LICENSE.

Copy GodotGAS to res://addons/GodotGAS excluding demos and utilities/testing. One rts/scheduler.gd per simulation. Register fresh sets by unique nonzero ID, unregister on despawn. Detached ASCs do not run frame callbacks or use networking. No plugin or autoload needed. Advance to absolute simulation ticks. Positive periods and durations round up, minimum one tick; pulse before expiry. Refresh extends expiry without shifting the pulse. Only active timers are visited. Source and target IDs survive in context metadata. Scene-based tasks and RPCs are outside the RTS contract.

ASC changes: reusable periodic execution, refresh notification, optional cue lookup, source validity checks and absolute change tolerance. Overflow uses a Resource array with inspector hint and runtime check to avoid a Godot 4.8 recursive script leak.

To retest, copy the addon as above and fork tests/ into an empty Godot 4.8 project. Run --headless --editor --quit, then --headless --script res://tests/test_scheduler.gd and res://tests/bench_scheduler.gd separately. Stress timings are not a frame budget guarantee.
