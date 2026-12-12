extends SceneTree
const World := preload("res://scripts/simulation_world.gd")
const Coordinator := preload("res://scripts/isolated_task_coordinator.gd")
var failures: Array[String] = []
func check(value: bool, message: String) -> void:
	if not value: failures.append(message)
func finish() -> void:
	for failure in failures: push_error(failure)
	quit(0 if failures.is_empty() else 1)

func _initialize() -> void:
	call_deferred("_run")
func _run() -> void:
	var world = World.new(Vector2i(128, 128))
	world.navigation_grid.configure_terrain(func(_cell): return "grass")
	for index in range(80):
		var unit: Dictionary = world.add_unit(1, "villager", Vector2(4 + index % 10, 4 + index / 10), false)
		unit["task"] = "move"
		unit["target"] = unit["pos"] + Vector2(10, 8)
		var route: Array[Vector2] = [unit["target"]]
		unit["path"] = route
		unit["formation_group_id"] = -1
		unit["formation_shared_motion"] = false
	var planner = world.pathfinder
	planner.prepare_native_movement_snapshot(world.units)
	var coordinator := Coordinator.new()
	var expected: Array = []
	for unit in world.units: expected.append(planner.calculate_native_movement(unit, unit["target"], 0.05))
	var before_requests := coordinator.next_request_id
	planner.prepare_native_movement_batch(world.units, 0.05, coordinator)
	check(coordinator.next_request_id > before_requests, "movement test dispatches actual background jobs")
	for index in range(world.units.size()):
		var unit: Dictionary = world.units[index]
		check(planner.calculate_native_movement(unit, unit["target"], 0.05) == expected[index], "velocity, state and neighbor count match exactly")
		var changed_target: Vector2 = unit["target"] + Vector2(3, 1)
		var kernel = planner.native_shared_movement_kernel
		if kernel != null:
			check(planner.calculate_native_movement(unit, changed_target, 0.05) == kernel.calculate_movement(int(unit["id"]), changed_target, float(unit["speed"]), float(unit["cohesion_speed_scale"]), 0.05), "changed target bypasses speculative result")
	planner.finish_native_movement_batch()
	# A correction after capture changes the actor's origin. The owner still
	# reads its neighbors from the frozen snapshot, including on a batch miss.
	var moved: Dictionary = world.units.back()
	var old_pos: Vector2 = moved.pos
	moved.pos = moved.target + Vector2(3, 0)
	var fresh: Vector4 = planner.calculate_native_movement(moved, moved.target, 0.05)
	check(fresh.x < 0 and is_zero_approx(fresh.y), "owner recomputes from the corrected position")
	var kernel = planner.native_shared_movement_kernel
	if kernel == null: kernel = planner.native_movement_kernels_by_unit_id[moved.id]
	planner.native_batch_results[moved.id] = {"request": {"pos": old_pos, "target": moved.target, "revision": kernel.get_revision(), "speed": moved.speed, "scale": moved.cohesion_speed_scale, "delta": 0.05}, "result": expected.back()}
	check(planner.calculate_native_movement(moved, moved.target, 0.05) == fresh, "stale speculative velocity is discarded after a position correction")
	planner.finish_native_movement_batch()
	coordinator.shutdown()
	check(coordinator.pending.is_empty(), "finished movement jobs are released")
	finish()
