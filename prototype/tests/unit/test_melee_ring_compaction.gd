extends SceneTree

# Regression R7: melee contact rings compact when a front-rank attacker falls.
# Before the fix the 9th+ attacker waited in ring 1 (out of melee reach) forever
# while the front rank lived, because slot indices were frozen at command time.

const SimulationWorld := preload("res://scripts/simulation_world.gd")
const FormationCombat := preload("res://scripts/formation_combat.gd")
var failures: Array[String] = []


func _initialize() -> void:
	var world = SimulationWorld.new(Vector2i(32, 32))
	world.navigation_grid.configure_terrain(func(_cell): return "grass")
	var target: Dictionary = world.add_unit(2, "clubman", Vector2(16.0, 16.0), false)
	target["hp"] = 100000.0
	target["max_hp"] = 100000.0
	world.set_entity_field(target, "combat_enabled", true)
	world.set_entity_field(target, "stance", "passive")
	var attackers: Array = []
	for i in range(12):
		var angle := TAU * float(i) / 12.0
		var unit: Dictionary = world.add_unit(1, "clubman", Vector2(16.0, 16.0) + Vector2.from_angle(angle) * 3.0, false)
		world.set_entity_field(unit, "combat_enabled", true)
		world.set_entity_field(unit, "stance", "aggressive")
		attackers.append(unit)
	world.update_fog_of_war()
	world.combat_system.assign_command_attack(attackers, int(target["id"]), {})
	for unit in attackers:
		world.refresh_unit_activity(unit)
	# The melee ring holds 8 contacts; index 8+ stands in the second ring.
	var ninth: Dictionary = attackers[8]
	assert_equal(int(ninth["combat_slot_index"]), 8, "R7: the ninth attacker starts in ring 1")
	var ring1_distance := Vector2(ninth["combat_destination"]).distance_to(Vector2(target["pos"]))
	var ring0_distance := Vector2(attackers[0]["combat_destination"]).distance_to(Vector2(target["pos"]))
	assert_true(ring1_distance > ring0_distance + 0.3, "R7: ring 1 stands farther than ring 0")
	# A front-rank attacker falls: the ring must compact, pulling the ninth in.
	world.begin_entity_death(attackers[0], {"entity_id": int(target["id"]), "team": 2})
	assert_equal(int(ninth["combat_slot_index"]), 7, "R7: the ninth attacker compacts into the freed contact")
	var compacted_distance := Vector2(ninth["combat_destination"]).distance_to(Vector2(target["pos"]))
	assert_true(compacted_distance < ring1_distance - 0.3, "R7: the compacted destination moves into melee reach")
	assert_true(absf(compacted_distance - ring0_distance) < 0.05, "R7: the compacted slot matches the front-ring radius")
	# Indices stay a dense bijection over the survivors.
	var indices: Array = []
	for unit in attackers:
		if float(unit["hp"]) > 0.0:
			indices.append(int(unit["combat_slot_index"]))
	indices.sort()
	for expected_index in range(indices.size()):
		assert_equal(indices[expected_index], expected_index, "R7: survivor indices are dense at %d" % expected_index)
	world.task_coordinator.shutdown()
	if failures.is_empty():
		print("Melee ring compaction tests passed")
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