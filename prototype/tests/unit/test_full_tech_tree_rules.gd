extends SceneTree

const ResourceCatalog := preload("res://scripts/resource_catalog.gd")
const SimulationWorld := preload("res://scripts/simulation_world.gd")

var failures: Array[String] = []


func _initialize() -> void:
	var catalog = ResourceCatalog.new()
	catalog.load_generated_data()
	var ordinary = new_world(catalog, false)
	var full_tree = new_world(catalog, true)
	assert_true(ordinary.technology_system.is_technology_disabled(1, 37), "ordinary Roman tree retains its source technology exclusion")
	assert_true(not full_tree.technology_system.is_technology_disabled(1, 37), "Full Tech Tree lifts the civilization technology exclusion")
	assert_true(not full_tree.is_object_available(1, 360), "Fire Galley remains excluded even under Full Tech Tree")
	full_tree.grant_technology(1, 118)
	assert_true(not full_tree.is_object_available(1, 360), "Fire Galley cannot be restored by its automatic availability technology")
	assert_equal(ordinary.building_cost("town_center", 1), {1: 170}, "ordinary Rome applies the Roman building discount")
	assert_equal(full_tree.building_cost("town_center", 1), {1: 200}, "Full Tech Tree charges the base Town Center cost")
	for world in [ordinary, full_tree]:
		world.set_team_civilization(1, 15)
	assert_equal(ordinary.technology_system.tribute_tax(1), 0.0, "ordinary Palmyra has free tribute")
	assert_equal(full_tree.technology_system.tribute_tax(1), 0.25, "Full Tech Tree uses the common DAT tribute resource")
	assert_equal(full_tree.technology_system.trade_profit_multiplier(1), 2.0, "Full Tech Tree preserves the Palmyran ship owner's trade multiplier")
	assert_equal(full_tree.unit_resource_cost("villager", 1), {0: 50}, "Full Tech Tree charges the base villager price")
	for world in [ordinary, full_tree]:
		world.set_team_civilization(1, 16)
	var full_villager: Dictionary = full_tree.add_unit(1, "villager", Vector2(6, 6), false)
	assert_equal(full_villager["components"]["ownership"]["civilization_id"], 16, "Full Tech Tree preserves Macedonian unit identity and artwork")
	assert_equal(full_villager["components"]["vision"]["range"], full_tree.object_record_by_id(83, 1)["line_of_sight"], "Full Tech Tree removes the Macedonian sight bonus")
	assert_true(int(ordinary.unit_resource_cost("stone_thrower", 1)[1]) < int(full_tree.unit_resource_cost("stone_thrower", 1)[1]), "only ordinary Macedonia discounts siege units")
	assert_true(not full_tree.technology_system.is_technology_disabled(1, 17), "Macedonians have access to the Temple under Full Tech Tree")
	if failures.is_empty():
		print("P09 Full Tech Tree rule tests passed")
		quit(0)
		return
	for failure in failures:
		push_error(failure)
	quit(1)


func new_world(catalog, full_tech_tree: bool):
	var world = SimulationWorld.new(Vector2i(20, 20))
	world.full_tech_tree_enabled = full_tech_tree
	world.set_gamespec(catalog.gamespec_data)
	world.set_object_catalog(catalog.object_catalog_data)
	world.set_graphics_catalog(catalog.graphics_catalog_data)
	world.set_runtime_catalog(catalog.runtime_catalog_data)
	world.reset_game()
	return world


func assert_true(value: bool, context: String) -> void:
	if not value:
		failures.append("%s: expected true" % context)


func assert_equal(actual: Variant, expected: Variant, context: String) -> void:
	if actual != expected:
		failures.append("%s: expected %s, got %s" % [context, expected, actual])
