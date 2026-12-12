extends SceneTree

# Regression B1/B3: a repeated move order in roughly the same direction keeps
# every member's relative slot (no reshuffle) and continues the moving cohesion
# frame instead of resetting it to the centroid ("gathering in the middle").

const Catalog := preload("res://scripts/resource_catalog.gd")
const Commands := preload("res://scripts/commands.gd")
const FormationGeometry := preload("res://scripts/formation_geometry.gd")
const GameController := preload("res://scripts/game_controller.gd")
const SimulationWorld := preload("res://scripts/simulation_world.gd")
var failures: Array[String] = []


func _initialize() -> void:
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
	var units: Array = []
	var ids: Array[int] = []
	for index in range(8):
		var unit: Dictionary = world.add_unit(1, "clubman", Vector2(6.0 + float(index % 4), 6.0 + float(index / 4)), false)
		unit["stance"] = "passive"
		unit["components"]["vision"]["range"] = 12.0
		units.append(unit)
		ids.append(int(unit["id"]))
	world.add_unit(2, "clubman", Vector2(60.0, 60.0), false)["stance"] = "passive"
	# A slower member breaks rigid shared motion so the march stretches and the
	# cohesion frame genuinely leads the centroid.
	units[0]["speed"] = float(units[0]["speed"]) * 0.55
	world.update_fog_of_war()
	var controller := GameController.new(world)
	controller.set_speed_multiplier(1.0)
	controller.enqueue_command(Commands.FormationMoveCommand.new(1, ids, Vector2(40.0, 6.0), FormationGeometry.LINE, Vector2(1, 0)), true, 1)
	controller.advance_frame(0.05, 1, 2)
	var group = controller.formation_groups[1]
	# March a while so the moving frame is live and ahead of the centroid.
	for tick in range(80):
		controller.advance_frame(0.05, 1, 2)
	var slots_before: Dictionary = {}
	for unit in units:
		slots_before[int(unit["id"])] = int(unit["formation_slot_id"])
	var frame_before: Vector2 = group.march_anchor
	var centroid := Vector2.ZERO
	for unit in units:
		centroid += Vector2(unit["pos"])
	centroid /= float(units.size())
	# A second order roughly the same way, a little further and slightly angled.
	var accepted := controller._assign_formation(units, Vector2(58.0, 8.0), FormationGeometry.LINE, Vector2(1.0, 0.06))
	assert_true(accepted, "B1: the repeated order is accepted")
	for unit in units:
		assert_equal(int(unit["formation_slot_id"]), int(slots_before[int(unit["id"])]), "B1: member %s keeps its relative slot" % unit["id"])
	# The moving frame continues from where it was, not reset to the centroid.
	assert_true(group.march_anchor.distance_to(frame_before) < 0.001, "B3: the cohesion frame is continuous across the repeated order")
	assert_true(frame_before.distance_to(centroid) > 0.05, "B3: the fixture frame differs from the centroid (reset would be observable)")
	world.task_coordinator.shutdown()
	if failures.is_empty():
		print("Re-click retention / frame continuity tests passed")
		quit(0)
		return
	for failure in failures:
		push_error(failure)
	quit(1)


func assert_equal(actual: Variant, expected: Variant, context: String) -> void:
	if actual != expected:
		failures.append("%s: expected %s, got %s" % [context, expected, actual])


func assert_true(value: bool, context: String) -> void:
	if not value:
		failures.append("%s: expected true" % context)