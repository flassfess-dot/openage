extends SceneTree

# Regression R10: a formation member returning from combat follows the group's
# compressed corridor ahead of it instead of beelining through reserved gates.

const Catalog := preload("res://scripts/resource_catalog.gd")
const Commands := preload("res://scripts/commands.gd")
const FormationGeometry := preload("res://scripts/formation_geometry.gd")
const GameController := preload("res://scripts/game_controller.gd")
const SimulationWorld := preload("res://scripts/simulation_world.gd")
var failures: Array[String] = []


func _initialize() -> void:
	var catalog = Catalog.new()
	catalog.load()
	var world = SimulationWorld.new(Vector2i(32, 32))
	world.set_gamespec(catalog.gamespec_data)
	world.set_object_catalog(catalog.object_catalog_data)
	world.set_runtime_catalog(catalog.runtime_catalog_data)
	world.navigation_grid.configure_terrain(func(_cell): return "grass")
	world.configure_players([
		{"team": 1, "controller": "human", "civilization_id": 13},
		{"team": 2, "controller": "ai", "civilization_id": 1},
	])
	var wall: Array = []
	for y in range(32):
		if y != 16:
			wall.append(Vector2i(15, y))
	world.navigation_grid.occupy(wall, "building", 5000)
	var units: Array = []
	var ids: Array[int] = []
	for index in range(6):
		var unit: Dictionary = world.add_unit(1, "clubman", Vector2(4.0 + float(index), 16.0), false)
		unit["stance"] = "passive"
		unit["components"]["vision"]["range"] = 12.0
		units.append(unit)
		ids.append(int(unit["id"]))
	# The enemy exists from the first tick so the victory system keeps the match
	# live; it waits off the march corridor.
	var enemy: Dictionary = world.add_unit(2, "clubman", Vector2(8.0, 18.0), false)
	enemy["stance"] = "passive"
	enemy["hp"] = 50.0
	enemy["max_hp"] = 50.0
	world.update_fog_of_war()
	var controller := GameController.new(world)
	controller.set_speed_multiplier(1.0)
	controller.enqueue_command(Commands.FormationMoveCommand.new(1, ids, Vector2(24.0, 16.0), FormationGeometry.LINE, Vector2(1, 0)), true, 1)
	controller.advance_frame(0.05, 1, 2)
	var group = controller.formation_groups[1]
	assert_true(group.has_compression, "R10: the gate corridor compresses")
	assert_true(not group.route.is_empty(), "R10: the group has a corridor route")
	# Place the member beside the enemy so it engages on the next tick.
	var fighter: Dictionary = units[2]
	fighter["pos"] = Vector2(7.2, 18.0)
	fighter["previous_pos"] = fighter["pos"]
	world.update_fog_of_war()
	controller.enqueue_command(Commands.AttackCommand.new(2, [int(fighter["id"])], int(enemy["id"]), {"autonomous": true}), true, 1)
	controller.advance_frame(0.05, 1, 2)
	assert_equal(String(fighter["task"]), "attack", "R10: the member engages")
	enemy["hp"] = 0.0
	controller.advance_frame(0.05, 1, 2)
	assert_equal(String(fighter["task"]), "move", "R10: the survivor returns to its slot")
	assert_true(fighter["path"].size() > 1, "R10: the return follows corridor waypoints, not a single beeline segment")
	assert_equal(String(fighter.get("diagnostic_reason", "")), "group_corridor", "R10: the return is marked as corridor travel")
	world.task_coordinator.shutdown()
	if failures.is_empty():
		print("Combat corridor return tests passed")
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