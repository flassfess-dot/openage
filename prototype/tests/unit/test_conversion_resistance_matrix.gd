extends SceneTree

const ResourceCatalog := preload("res://scripts/resource_catalog.gd")
const SimulationWorld := preload("res://scripts/simulation_world.gd")

var failures: Array[String] = []


func _initialize() -> void:
	var catalog = ResourceCatalog.new()
	catalog.load_generated_data()
	var world = SimulationWorld.new(Vector2i(24, 24))
	world.set_gamespec(catalog.gamespec_data)
	world.set_object_catalog(catalog.object_catalog_data)
	world.set_runtime_catalog(catalog.runtime_catalog_data)
	world.set_team_civilization(1, 1)
	world.set_team_civilization(3, 16)
	var priest: Dictionary = world.add_unit(1, "priest", Vector2(4, 4), false)
	var ordinary: Dictionary = world.add_unit(2, "clubman", Vector2(6, 4), false)
	var ship: Dictionary = world.add_unit(2, "scout_ship", Vector2(6, 6), false)
	world.apply_unit_upgrade_to_entity(ship, 20, false)
	var chariot: Dictionary = world.add_unit(2, "chariot", Vector2(6, 8), false)
	assert_equal(String(ordinary["components"]["conversion_resistance"]["class"]), "ordinary", "ordinary target owns its normalized conversion class")
	assert_equal(String(ship["components"]["conversion_resistance"]["class"]), "ship", "ship target owns its normalized conversion class")
	assert_equal(int(ship.get("source_unit_id", -1)), 20, "War Galley fixture uses the upgraded source unit")
	assert_equal(String(chariot["components"]["conversion_resistance"]["class"]), "chariot", "chariot target owns its normalized conversion class")
	assert_near(world.conversion_system.resistance_multiplier(priest, ordinary), 1.0, "ordinary target keeps neutral resistance")
	var macedonian_chariot: Dictionary = world.add_unit(3, "chariot", Vector2(9, 8), false)
	var macedonian_ship: Dictionary = world.add_unit(3, "scout_ship", Vector2(10, 8), false)
	var macedonian_clubman: Dictionary = world.add_unit(3, "clubman", Vector2(11, 8), false)
	var targets := [[ordinary, 1.0], [ship, 0.5], [chariot, 0.125], [macedonian_chariot, 0.25], [macedonian_ship, 0.25], [macedonian_clubman, 0.25]]
	for kind in ["priest", "fishing_boat", "trade_boat", "transport", "chariot_archer"]:
		var target: Dictionary = world.add_unit(2, kind, Vector2(6, 9), false)
		targets.append([target, 0.125 if kind == "chariot_archer" else 0.5])
	for pair in targets:
		assert_near(world.conversion_system.success_chance_for(priest, pair[0]), 0.3 * float(pair[1]), "base conversion against %s of player %d" % [pair[0].kind, pair[0].team])
	world.grant_technology(1, 102)
	var temple: Dictionary = world.add_building(900, "temple", Vector2(12, 12), 1)
	world.set_resource_amount(1, 3, 1000)
	assert_equal(world.enqueue_research(temple.id, 1, 22) != null, true, "Astrology entered the Temple queue")
	world.update_production(50)
	assert_equal(world.get_researched_technologies(1).has(22), true, "Astrology completed")
	for pair in targets:
		assert_near(world.conversion_system.success_chance_for(priest, pair[0]), 0.39 * float(pair[1]), "Astrology conversion against %s of player %d" % [pair[0].kind, pair[0].team])
	chariot.components.conversion_resistance.erase("source_unit_id")
	chariot.components.conversion_resistance.chance_multiplier = 0.25
	assert_near(world.conversion_system.success_chance_for(priest, chariot), 0.39 / 8.0, "pre-parity save resolves the original chariot resistance")
	var full_world = SimulationWorld.new(Vector2i(16, 16))
	full_world.full_tech_tree_enabled = true
	full_world.set_gamespec(catalog.gamespec_data)
	full_world.set_object_catalog(catalog.object_catalog_data)
	full_world.set_runtime_catalog(catalog.runtime_catalog_data)
	full_world.set_team_civilization(2, 16)
	var full_priest: Dictionary = full_world.add_unit(1, "priest", Vector2(4, 4), false)
	var full_chariot: Dictionary = full_world.add_unit(2, "chariot", Vector2(6, 4), false)
	assert_near(full_world.conversion_system.success_chance_for(full_priest, full_chariot), 0.3 / 4.0, "Full Tech Tree retains the original Macedonian resistance override")
	if failures.is_empty():
		print("P03 target conversion resistance policy tests passed")
		quit(0)
		return
	for failure in failures:
		push_error(failure)
	quit(1)


func assert_equal(actual: Variant, expected: Variant, context: String) -> void:
	if actual != expected:
		failures.append("%s: expected %s, got %s" % [context, expected, actual])


func assert_near(actual: float, expected: float, context: String) -> void:
	if absf(actual - expected) > 0.0001:
		failures.append("%s: expected %s, got %s" % [context, expected, actual])
