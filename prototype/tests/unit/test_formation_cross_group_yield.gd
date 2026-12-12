extends SceneTree

# R8: local backsteps resolve traffic inside one roster. Opposing rosters
# cooperate through a passing place (integration/test_two_groups_gate.gd).

const SimulationWorld := preload("res://scripts/simulation_world.gd")
var failures: Array[String] = []


func _initialize() -> void:
	var world = SimulationWorld.new(Vector2i(32, 32))
	world.navigation_grid.configure_terrain(func(_cell): return "grass")
	var movement = world.movement_system
	var unit := make_unit(10, 1, Vector2(15.0, 15.0), Vector2(20.0, 15.0), 2)
	# A stuck friendly lower-id member of a DIFFERENT group blocks the way.
	var cross_group_blocker := make_unit(5, 1, Vector2(15.8, 15.0), Vector2(10.0, 15.0), 1)
	cross_group_blocker["stuck_ticks"] = 8
	var velocity = movement._formation_yield_velocity_script(unit, [cross_group_blocker], 0.05)
	assert_true(velocity == null, "R8: a lower entity id cannot reverse group right-of-way")
	cross_group_blocker["formation_group_id"] = 2
	assert_true(movement._formation_yield_velocity_script(unit, [cross_group_blocker], 0.05) != null, "R8: lower-id members still get a local backstep")
	# A higher-id friendly unit does not get right-of-way over this unit.
	var higher := make_unit(20, 1, Vector2(15.8, 15.0), Vector2(10.0, 15.0), 2)
	higher["stuck_ticks"] = 8
	assert_true(movement._formation_yield_velocity_script(unit, [higher], 0.05) == null, "R8: does not yield to a higher-id unit")
	# An enemy never gets right-of-way.
	var enemy := make_unit(3, 2, Vector2(15.8, 15.0), Vector2(10.0, 15.0), 2)
	enemy["stuck_ticks"] = 8
	assert_true(movement._formation_yield_velocity_script(unit, [enemy], 0.05) == null, "R8: does not yield to an enemy")
	# A non-stuck friendly unit is not a yield trigger.
	var moving := make_unit(4, 1, Vector2(15.8, 15.0), Vector2(10.0, 15.0), 2)
	moving["stuck_ticks"] = 0
	assert_true(movement._formation_yield_velocity_script(unit, [moving], 0.05) == null, "R8: does not yield to a freely moving unit")
	world.task_coordinator.shutdown()
	if failures.is_empty():
		print("Cross-group yield right-of-way tests passed")
		quit(0)
		return
	for failure in failures:
		push_error(failure)
	quit(1)


func make_unit(id: int, team: int, pos: Vector2, destination: Vector2, group: int) -> Dictionary:
	return {
		"id": id, "team": team, "pos": pos, "previous_pos": pos,
		"destination": destination, "target": destination,
		"formation_group_id": group, "stuck_ticks": 6,
		"speed": 1.2, "cohesion_speed_scale": 1.0,
		"footprint_radius": 0.3, "minimum_clearance": 0.08,
		"movement_domain": "land", "terrain_restriction": -1,
		"push_priority": 2, "hp": 20.0,
		"navigation_progress": {"formation_yield_ticks": 0},
	}


func assert_true(value: bool, context: String) -> void:
	if not value:
		failures.append("%s: expected true" % context)
