extends SceneTree

# Regression R1: the native movement solver must read the same float64 physical
# scalars as the script reference. Former float32 snapshot packing quantized
# radii/clearances/hp and drifted avoidance velocities at ULP level, which the
# approximate tie-breaks could amplify into different routes in dense crowds.

const World := preload("res://scripts/simulation_world.gd")
const Pathfinder := preload("res://scripts/pathfinder.gd")
const LocalMovement := preload("res://scripts/local_movement.gd")
var failures: Array[String] = []


func _initialize() -> void:
	var world := World.new(Vector2i(48, 48))
	world.navigation_grid.configure_terrain(func(_cell): return "grass")
	# A dense crowd with the classic fractional radii/clearances: float32(0.3)
	# differs from float64(0.3), so any quantization shows up immediately.
	for i in range(24):
		var unit := world.add_unit(1, "clubman", Vector2(10.0 + float(i % 6) * 0.45, 10.0 + float(i / 6) * 0.45), false)
		unit["previous_pos"] = unit["pos"]
		unit["cohesion_speed_scale"] = 1.0
	var finder := Pathfinder.new(world.navigation_grid)
	if not finder.uses_native_kernel():
		print("Native movement parity: skipped (extension unavailable)")
		quit(0)
		return
	finder.prepare_native_movement_snapshot(world.units)
	var delta := 0.05
	var targets := [Vector2(20, 20), Vector2(5, 18), Vector2(10.2, 10.2), Vector2(30, 10)]
	for target in targets:
		# The native solver accumulates neighbors in entity-id order; give the
		# script reference the same ordered superset.
		var ordered: Array = world.units.duplicate()
		ordered.sort_custom(func(a, b): return int(a["id"]) < int(b["id"]))
		for unit in world.units:
			var native: Vector4 = finder.calculate_native_movement(unit, target, delta)
			var copy: Dictionary = unit.duplicate(true)
			var neighbors: Array = []
			for other in ordered:
				if int(other["id"]) != int(unit["id"]): neighbors.append(other)
			var reason: String = LocalMovement.calculate_runtime_unit_into(copy, target, neighbors, world.navigation_grid, delta, null)
			var script_velocity: Vector2 = copy["actual_velocity"]
			check(Vector2(native.x, native.y) == script_velocity, "native velocity matches script bit-for-bit (target=%s unit=%s native=%s script=%s)" % [target, unit["id"], Vector2(native.x, native.y), script_velocity])
			var native_state := int(native.z)
			var expected_state := 0 if reason.is_empty() else (1 if reason == "local_obstacle" else 2)
			check(native_state == expected_state, "native state matches script reason (unit=%s reason=%s state=%d)" % [unit["id"], reason, native_state])
	# A moved roster keeps parity through the incremental journal path as well.
	for i in range(6):
		world.units[i]["pos"] += Vector2(0.31, -0.17)
		world.units[i]["previous_pos"] = world.units[i]["pos"]
	finder.prepare_native_movement_snapshot(world.units)
	for unit in world.units:
		var native: Vector4 = finder.calculate_native_movement(unit, Vector2(20, 20), delta)
		var copy: Dictionary = unit.duplicate(true)
		var neighbors: Array = []
		for other in world.units:
			if int(other["id"]) != int(unit["id"]): neighbors.append(other)
		neighbors.sort_custom(func(a, b): return int(a["id"]) < int(b["id"]))
		LocalMovement.calculate_runtime_unit_into(copy, Vector2(20, 20), neighbors, world.navigation_grid, delta, null)
		check(Vector2(native.x, native.y) == copy["actual_velocity"], "incremental snapshot keeps bit parity (unit=%s)" % unit["id"])
	world.task_coordinator.shutdown()
	for failure in failures:
		push_error(failure)
	print("Native movement parity: %d failures" % failures.size())
	quit(0 if failures.is_empty() else 1)


func check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)