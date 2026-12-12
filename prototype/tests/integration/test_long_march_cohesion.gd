extends SceneTree

# Regression B4: a long diagonal march across open terrain keeps cohesion even
# when scattered obstacles sit inside the route's bounding box but off every
# member's path. Before the fix the single map-spanning AABB rejected the open
# envelope, disabling shared motion/steering and letting the formation fan out.

const Catalog := preload("res://scripts/resource_catalog.gd")
const Commands := preload("res://scripts/commands.gd")
const FormationGeometry := preload("res://scripts/formation_geometry.gd")
const GameController := preload("res://scripts/game_controller.gd")
const SimulationWorld := preload("res://scripts/simulation_world.gd")
var failures: Array[String] = []


func _initialize() -> void:
	test_assigned_lanes()
	var catalog = Catalog.new()
	catalog.load()
	var world = SimulationWorld.new(Vector2i(64, 64))
	world.set_gamespec(catalog.gamespec_data)
	world.set_object_catalog(catalog.object_catalog_data)
	world.set_runtime_catalog(catalog.runtime_catalog_data)
	world.navigation_grid.configure_terrain(func(_cell): return "grass")
	world.configure_players([
		{"team": 1, "controller": "human", "civilization_id": 13},
		{"team": 2, "controller": "ai", "civilization_id": 1},
	])
	# Obstacles inside the march bounding box but far off the x==y diagonal.
	world.navigation_grid.occupy([Vector2i(10, 50), Vector2i(11, 50), Vector2i(10, 51)], "building", 7001)
	world.navigation_grid.occupy([Vector2i(50, 10), Vector2i(51, 10), Vector2i(50, 11)], "building", 7002)
	var units: Array = []
	var ids: Array[int] = []
	for index in range(10):
		var unit: Dictionary = world.add_unit(1, "clubman", Vector2(6.0 + float(index % 5), 6.0 + float(index / 5)), false)
		unit["stance"] = "passive"
		unit["components"]["vision"]["range"] = 14.0
		units.append(unit)
		ids.append(int(unit["id"]))
	world.add_unit(2, "clubman", Vector2(60.0, 4.0), false)["stance"] = "passive"
	world.update_fog_of_war()
	var controller := GameController.new(world)
	controller.set_speed_multiplier(1.0)
	controller.enqueue_command(Commands.FormationMoveCommand.new(1, ids, Vector2(56.0, 56.0), FormationGeometry.LINE, Vector2(1, 1).normalized()), true, 1)
	var steering_seen := false
	var envelope_count := 0
	var detached := 0
	var arrived := 0
	for tick in range(2400):
		controller.advance_frame(0.05, 1, 2)
		for unit in units:
			if unit.get("formation_steering_target") != null:
				steering_seen = true
		if tick == 60:
			for unit in units:
				if world.open_movement_envelopes_by_id.has(int(unit["id"])):
					envelope_count += 1
		if tick % 40 == 0:
			arrived = 0
			detached = 0
			for unit in units:
				if int(unit.get("formation_group_id", -1)) < 0:
					detached += 1
				if String(unit.get("task", "")) == "idle" and Vector2(unit["pos"]).distance_to(Vector2(unit.get("formation_home", unit["pos"]))) < 0.5:
					arrived += 1
			if arrived == units.size():
				break
	assert_equal(envelope_count, units.size(), "B4: the long open march keeps an open envelope despite off-path obstacles in the box")
	assert_true(steering_seen, "B4: cohesion steering engages on the long march")
	assert_equal(detached, 0, "B4: no member detaches during the long march")
	assert_equal(arrived, units.size(), "B4: the whole formation arrives")
	# Final spread stays within the formation's own width (no fan-out).
	var maximum_distance := 0.0
	for a in units:
		for b in units:
			maximum_distance = maxf(maximum_distance, Vector2(a["pos"]).distance_to(Vector2(b["pos"])))
	assert_true(maximum_distance < 12.0, "B4: the arrived formation stays compact (spread=%s)" % maximum_distance)
	world.task_coordinator.shutdown()
	if failures.is_empty():
		print("Long march cohesion tests passed")
		quit(0)
		return
	for failure in failures:
		push_error(failure)
	quit(1)


func assert_equal(actual: Variant, expected: Variant, context: String) -> void:
	if actual != expected:
		failures.append("%s: expected %s, got %s" % [context, expected, actual])


func test_assigned_lanes() -> void:
	var world = SimulationWorld.new(Vector2i(16, 16))
	world.navigation_grid.configure_terrain(func(_cell): return "grass")
	world.navigation_grid.occupy([Vector2i(7, 5)], "building", 7001)
	var controller := GameController.new(world)
	var members := [{"id": 1, "pos": Vector2(3.5, 3.5)}, {"id": 2, "pos": Vector2(3.5, 7.5)}]
	var paths := [[Vector2(11.5, 3.5)], [Vector2(11.5, 7.5)]]
	var parallel := controller._formation_route_envelope(members, paths, {1: 0, 2: 1})
	assert_true(parallel.open and not parallel.rectangle_open, "two clear lanes do not certify the obstacle between them")
	assert_true(not preload("res://scripts/local_movement.gd")._inside_open_envelope(Vector2(7.5, 5.5), parallel), "local avoidance must check terrain when it leaves a proven lane")
	assert_true(not controller._formation_route_envelope(members, paths, {1: 1, 2: 0}).open, "crossing assignments must check their actual swept paths")
	world.task_coordinator.shutdown()


func assert_true(value: bool, context: String) -> void:
	if not value:
		failures.append("%s: expected true" % context)
