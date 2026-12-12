extends SceneTree

const World := preload("res://scripts/simulation_world.gd")
const Catalog := preload("res://scripts/resource_catalog.gd")
const Checkpoint := preload("res://scripts/game_checkpoint.gd")
const Controller := preload("res://scripts/game_controller.gd")

# EMPIRESX 0x44CEB0, 0x44D019 and 0x44D081: time per graphic angle,
# linear movement along the current heading while the actor is turning.
const TURNS := {337: [36, 0.1], 372: [16, 0.05], 397: [16, 0.05], 398: [8, 0.05]}
var world
var failures: Array[String] = []


func _initialize() -> void:
	var catalog := Catalog.new()
	catalog.load_generated_data()
	world = World.new(Vector2i(64, 64))
	world.full_tech_tree_enabled = true
	world.set_gamespec(catalog.gamespec_data)
	world.set_object_catalog(catalog.object_catalog_data)
	world.set_graphics_catalog(catalog.graphics_catalog_data)
	world.set_runtime_catalog(catalog.runtime_catalog_data)
	for id in TURNS:
		check_turn(id, int(TURNS[id][0]), float(TURNS[id][1]))
	for invalid_period in [0.0, -0.01]:
		var old := {"master_turn_wait": 0.0, "master_turn_angle_count": 16, "master_turn_angle": 0.0, "components": {"movement": {"turn_speed": invalid_period}}}
		var ready := preload("res://scripts/unit_turn.gd").advance(old, Vector2.LEFT, 0.05)
		check(not ready and is_equal_approx(absf(old.master_turn_angle), TAU / 16), "malformed turn period advances one graphic angle")
	var ordinary: Dictionary = world.add_unit(1, "clubman", Vector2(6, 6), false)
	check(not ordinary.has("master_turn_angle_count"), "ordinary unit retains immediate facing")
	for failure in failures:
		push_error(failure)
	if failures.is_empty():
		print("Original turn rates, moving headings, attack delays and save continuation passed for 4 units")
	quit(0 if failures.is_empty() else 1)


func check_turn(id: int, count: int, period: float) -> void:
	world.reset_game(false)
	world.navigation_grid.configure_terrain(func(_cell): return "grass")
	world.rebuild_navigation_grid()
	var start := Vector2(30, 30)
	var unit: Dictionary = world.add_unit(1, world.data_repository.unit_kind_for_source(id), start, false, id)
	check(int(unit.get("master_turn_angle_count", -1)) == count, "%d original graphic directions" % id)
	check(is_equal_approx(float(unit.components.movement.turn_speed), period), "%d seconds per angle" % id)
	unit.master_turn_angle = 0.0
	unit.master_turn_wait = period
	check(world.assign_command_move([unit], start + Vector2.LEFT * 12.0), "%d move accepted" % id)
	world.update_units(period / 2.0, 1, 2)
	check(Vector2(unit.pos).x > start.x and is_equal_approx(float(unit.pos.y), start.y), "%d moved along old heading" % id)
	check(is_zero_approx(float(unit.master_turn_angle)), "%d holds angle for remaining time" % id)
	world.update_units(period / 2.0, 1, 2)
	check(is_equal_approx(absf(float(unit.master_turn_angle)), TAU / count), "%d moved exactly one angle" % id)
	var controller := Controller.new(world)
	var saved := Checkpoint.capture(world, controller, {}, {})
	var unit_id := int(unit.id)
	world.update_units(period, 1, 2)
	var expected_pos: Vector2 = unit.pos
	var expected_angle := float(unit.master_turn_angle)
	check(Checkpoint.restore(Checkpoint.unpack(Checkpoint.pack(saved)), world, controller), "%d restored mid-turn" % id)
	unit = world.find_unit(unit_id)
	world.update_units(period, 1, 2)
	check(Vector2(unit.pos).is_equal_approx(expected_pos) and is_equal_approx(float(unit.master_turn_angle), expected_angle), "%d resumed same heading and displacement" % id)
	var legacy := saved.duplicate(true)
	legacy.world.erase("unit_master_version")
	for actor in legacy.world.units:
		for key in ["master_turn_angle_count", "master_turn_angle", "master_turn_wait"]:
			actor.erase(key)
	check(Checkpoint.restore(Checkpoint.unpack(Checkpoint.pack(legacy)), world, controller), "%d restored old save" % id)
	unit = world.find_unit(unit_id)
	check(int(unit.master_turn_angle_count) == count and is_zero_approx(float(unit.master_turn_wait)), "%d legacy turn initialized" % id)
	unit.master_turn_angle = 0.0
	unit.master_turn_wait = period
	var range_min := float(unit.components.combat.range_min)
	var enemy: Dictionary = world.add_unit(2, "clubman", Vector2(unit.pos) + Vector2.LEFT * (range_min + 2.0), false)
	world.set_entity_fields(enemy, {"hp": 10000.0, "max_hp": 10000.0, "stance": "passive"})
	check(world.assign_command_attack([unit], int(enemy.id)), "%d attack accepted" % id)
	for step in range(count / 2 - 1):
		world.update_units(period, 1, 2)
		world.update_projectiles(100.0, 1)
		check(is_equal_approx(float(enemy.hp), 10000.0) and is_zero_approx(float(unit.cooldown)), "%d cannot fire before facing target, step %d" % [id, step])
	for tick in range(100):
		world.update_units(period, 1, 2)
		world.update_projectiles(100.0, 1)
		if float(enemy.hp) < 10000.0:
			break
	check(float(enemy.hp) < 10000.0, "%d hit after turning" % id)


func check(condition: bool, context: String) -> void:
	if not condition:
		failures.append(context)
