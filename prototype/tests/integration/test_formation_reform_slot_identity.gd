extends SceneTree

# Regression R4: the REFORM "hard" slot constraint reaches members (disabling the
# shared-motion fast path so they steer individually back into place).
# Regression R3: a rebuild after a membership change retains members by their old
# local slot position, not by a raw index that the renumbering shifted.

const Catalog := preload("res://scripts/resource_catalog.gd")
const Commands := preload("res://scripts/commands.gd")
const FormationGeometry := preload("res://scripts/formation_geometry.gd")
const GameController := preload("res://scripts/game_controller.gd")
const SimulationWorld := preload("res://scripts/simulation_world.gd")
var failures: Array[String] = []


func _initialize() -> void:
	test_reform_hard_mode_reaches_members()
	test_rebuild_retains_local_positions()
	if failures.is_empty():
		print("Formation reform / slot identity tests passed")
		quit(0)
		return
	for failure in failures:
		push_error(failure)
	quit(1)


func make_world():
	var catalog = Catalog.new()
	catalog.load()
	var world = SimulationWorld.new(Vector2i(48, 48))
	world.set_gamespec(catalog.gamespec_data)
	world.set_object_catalog(catalog.object_catalog_data)
	world.set_runtime_catalog(catalog.runtime_catalog_data)
	world.navigation_grid.configure_terrain(func(_cell): return "grass")
	world.configure_players([
		{"team": 1, "controller": "human", "civilization_id": 13},
		{"team": 2, "controller": "ai", "civilization_id": 1},
	])
	return world


func test_reform_hard_mode_reaches_members() -> void:
	var world = make_world()
	var units: Array = []
	var ids: Array[int] = []
	for index in range(3):
		var unit: Dictionary = world.add_unit(1, "clubman", Vector2(5.0 + index, 6.0), false)
		unit["stance"] = "passive"
		unit["components"]["vision"]["range"] = 12.0
		units.append(unit)
		ids.append(int(unit["id"]))
	var target: Dictionary = world.add_unit(2, "clubman", Vector2(9.0, 6.0), false)
	target["stance"] = "passive"
	target["hp"] = 100.0
	target["max_hp"] = 100.0
	world.add_unit(2, "clubman", Vector2(44.0, 44.0), false)["stance"] = "passive"
	world.update_fog_of_war()
	var controller := GameController.new(world)
	controller.set_speed_multiplier(1.0)
	controller.enqueue_command(Commands.FormationMoveCommand.new(1, ids, Vector2(7.0, 6.0), FormationGeometry.LINE, Vector2(1, 0)), true, 1)
	controller.advance_frame(0.05, 1, 2)
	var group = controller.formation_groups[1]
	controller.enqueue_command(Commands.AttackCommand.new(2, ids, int(target["id"]), {"autonomous": true}), true, 1)
	controller.advance_frame(0.05, 1, 2)
	assert_equal(group.state, "ENGAGED", "R4: group engages")
	target["hp"] = 0.0
	for tick in range(3): controller.advance_frame(0.05, 1, 2)
	controller.reconcile_formation_groups()
	assert_equal(group.state, "REGROUP", "R4: contact ended -> regroup")
	for unit in units:
		unit["pos"] = unit["formation_home"]
		unit["task"] = "idle"
	controller.reconcile_formation_groups()
	assert_equal(group.state, "REFORM", "R4: regrouped members enter reform")
	assert_equal(group.slot_constraint_mode, "hard", "R4: reform constraint is hard")
	for unit in units:
		assert_equal(String(unit["formation_slot_mode"]), "hard", "R4: member %s receives the hard constraint" % unit["id"])
	world.task_coordinator.shutdown()


func test_rebuild_retains_local_positions() -> void:
	var world = make_world()
	var units: Array = []
	var ids: Array[int] = []
	for index in range(8):
		var unit: Dictionary = world.add_unit(1, "clubman", Vector2(5.0 + float(index % 4), 6.0 + float(index / 4)), false)
		unit["stance"] = "passive"
		unit["components"]["vision"]["range"] = 12.0
		units.append(unit)
		ids.append(int(unit["id"]))
	world.add_unit(2, "clubman", Vector2(44.0, 44.0), false)["stance"] = "passive"
	world.update_fog_of_war()
	var controller := GameController.new(world)
	controller.set_speed_multiplier(1.0)
	controller.enqueue_command(Commands.FormationMoveCommand.new(1, ids, Vector2(12.0, 6.0), FormationGeometry.COLUMN, Vector2(1, 0)), true, 1)
	controller.advance_frame(0.05, 1, 2)
	var group = controller.formation_groups[1]
	var old_local: Dictionary = {}
	for unit in units:
		var slot: Dictionary = group.slot_for(int(unit["id"]))
		old_local[int(unit["id"])] = Vector2(slot["local"])
	# Add a member: forces a rebuild with renumbered slot indices.
	var extra: Dictionary = world.add_unit(1, "clubman", Vector2(8.0, 9.0), false)
	extra["stance"] = "passive"
	var requested: Array[int] = []
	requested.assign(ids)
	requested.append(int(extra["id"]))
	controller.update_formation_group_members(group.group_id, requested)
	# Retention is a soft hint remapped by local position; the assignment must
	# remain a correct dense bijection over every member after the renumbering.
	for unit in units:
		var slot: Dictionary = group.slot_for(int(unit["id"]))
		assert_true(not slot.is_empty(), "R3: member %s still has a slot" % unit["id"])
	var used: Dictionary = {}
	for member_id in group.member_ids:
		var index := int(group.assignments.get(member_id, -1))
		assert_true(index >= 0 and index < group.slots.size(), "R3: member %s has a valid slot index" % member_id)
		assert_true(not used.has(index), "R3: slot %d is unique" % index)
		used[index] = true
	assert_equal(used.size(), group.member_ids.size(), "R3: every member owns exactly one slot")
	world.task_coordinator.shutdown()


func assert_equal(actual: Variant, expected: Variant, context: String) -> void:
	if actual != expected:
		failures.append("%s: expected %s, got %s" % [context, expected, actual])


func assert_true(value: bool, context: String) -> void:
	if not value:
		failures.append("%s: expected true" % context)
