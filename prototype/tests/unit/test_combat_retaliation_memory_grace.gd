extends SceneTree

# Regression A1-A4: classic order semantics for combat awareness.
# A1: units on a move order retaliate against their attacker (and resume after).
# A2: workers interrupted while gathering resume their work after combat.
# A3: a free unit prefers its unfinished target (target memory).
# A4: a briefly fogged target stays engaged during the visibility grace window.

const CombatAwarenessSystem := preload("res://scripts/combat_awareness_system.gd")
const SimulationWorld := preload("res://scripts/simulation_world.gd")
const CombatRules := preload("res://scripts/combat_rules.gd")
var failures: Array[String] = []


func _initialize() -> void:
	test_move_retaliation_and_resume()
	test_gather_retaliation_and_resume()
	test_target_memory()
	test_visibility_grace()
	if failures.is_empty():
		print("Combat retaliation/memory/grace tests passed")
		quit(0)
		return
	for failure in failures:
		push_error(failure)
	quit(1)


func open_world():
	var world = SimulationWorld.new(Vector2i(24, 24))
	world.navigation_grid.configure_terrain(func(_cell): return "grass")
	return world


func configure(unit: Dictionary, world, stance: String, sight: float) -> void:
	world.set_entity_field(unit, "combat_enabled", true)
	world.set_entity_field(unit, "stance", stance)
	world.set_entity_field(unit, "acquisition_range", sight)
	world.set_entity_field(unit, "chase_range", sight * 2.0)
	unit["components"]["vision"]["range"] = sight
	unit["components"]["vision"]["enabled"] = true


func test_move_retaliation_and_resume() -> void:
	var world = open_world()
	var marcher: Dictionary = world.add_unit(1, "clubman", Vector2(4.0, 4.0), false)
	var raider: Dictionary = world.add_unit(2, "clubman", Vector2(5.0, 4.0), false)
	configure(marcher, world, "aggressive", 6.0)
	configure(raider, world, "passive", 6.0)
	world.set_entity_field(marcher, "task", "move")
	world.set_entity_field(marcher, "destination", Vector2(20.0, 4.0))
	world.update_fog_of_war()
	var awareness := CombatAwarenessSystem.new()
	awareness.compare_native_awareness = true
	assert_equal(awareness.collect_commands(world, 1).size(), 0, "A1: a move order does not freely acquire enemies")
	# The raider hits the marcher: the journal publishes the retaliation fact.
	world.set_entity_field(marcher, "retaliation_target_id", int(raider["id"]))
	var commands := awareness.collect_commands(world, 2)
	assert_equal(commands.size(), 1, "A1: an attacked marching unit retaliates")
	if commands.is_empty():
		return
	assert_equal(int(commands[0].target_unit_id), int(raider["id"]), "A1: retaliation targets the attacker")
	assert_equal(String(commands[0].params.get("trigger", "")), "retaliation", "A1: trigger is retaliation")
	world.combat_system.assign_command_attack([marcher], int(raider["id"]), commands[0].params)
	assert_equal(String(marcher.get("combat_resume", {}).get("task", "")), "move", "A1: the move order is remembered")
	assert_equal(String(marcher["task"]), "attack", "A1: the march is interrupted")
	world.set_entity_field(raider, "hp", 0.0)
	world.combat_system.advance_unit_order(marcher, 0.05, {})
	assert_equal(String(marcher["task"]), "move", "A1: the march resumes after combat")
	assert_equal(Vector2(marcher["destination"]), Vector2(20.0, 4.0), "A1: the original destination is restored")
	assert_equal(awareness.native_awareness_mismatches, 0, "A1: native/script awareness parity")
	world.task_coordinator.shutdown()


func test_gather_retaliation_and_resume() -> void:
	var world = open_world()
	var worker: Dictionary = world.add_unit(1, "villager", Vector2(4.0, 4.0), false)
	var raider: Dictionary = world.add_unit(2, "clubman", Vector2(5.0, 4.0), false)
	var tree: Dictionary = world.add_resource("tree", Vector2(4.6, 4.0), 100)
	configure(worker, world, "defensive", 6.0)
	configure(raider, world, "passive", 6.0)
	world.set_entity_field(worker, "task", "gather")
	world.set_entity_field(worker, "resource_id", int(tree["id"]))
	world.set_entity_field(worker, "gather_stage", "harvesting")
	world.update_fog_of_war()
	var awareness := CombatAwarenessSystem.new()
	awareness.compare_native_awareness = true
	assert_equal(awareness.collect_commands(world, 1).size(), 0, "A2: a gathering worker does not freely acquire")
	world.set_entity_field(worker, "retaliation_target_id", int(raider["id"]))
	var commands := awareness.collect_commands(world, 2)
	assert_equal(commands.size(), 1, "A2: an attacked worker fights back")
	if commands.is_empty():
		return
	world.combat_system.assign_command_attack([worker], int(raider["id"]), commands[0].params)
	var resume: Dictionary = worker.get("combat_resume", {})
	assert_equal(String(resume.get("task", "")), "gather", "A2: the gather order is remembered")
	assert_equal(int(resume.get("resource_id", -1)), int(tree["id"]), "A2: the resource is remembered")
	world.set_entity_field(raider, "hp", 0.0)
	world.combat_system.advance_unit_order(worker, 0.05, {})
	assert_equal(String(worker["task"]), "gather", "A2: gathering resumes after combat")
	assert_equal(int(worker["resource_id"]), int(tree["id"]), "A2: the same resource is gathered again")
	assert_equal(awareness.native_awareness_mismatches, 0, "A2: native/script awareness parity")
	world.task_coordinator.shutdown()


func test_target_memory() -> void:
	var world = open_world()
	var hunter: Dictionary = world.add_unit(1, "clubman", Vector2(4.0, 4.0), false)
	var prey: Dictionary = world.add_unit(2, "clubman", Vector2(5.0, 4.0), false)
	var bystander: Dictionary = world.add_unit(2, "clubman", Vector2(4.4, 4.0), false)
	configure(hunter, world, "aggressive", 6.0)
	configure(prey, world, "passive", 6.0)
	configure(bystander, world, "passive", 6.0)
	world.set_entity_field(hunter, "task", "attack_move")
	world.set_entity_field(hunter, "attack_move_destination", Vector2(20.0, 4.0))
	world.set_entity_field(hunter, "destination", Vector2(20.0, 4.0))
	world.update_fog_of_war()
	var awareness := CombatAwarenessSystem.new()
	awareness.compare_native_awareness = true
	var first := awareness.collect_commands(world, 1)
	assert_equal(first.size(), 1, "A3: attack-move acquires")
	if first.is_empty():
		return
	var chosen := int(first[0].target_unit_id)
	world.combat_system.assign_command_attack([hunter], chosen, first[0].params)
	# Awareness observes the engaged state on its own tick before the combat
	# ends, exactly as the per-tick production cadence does.
	awareness.collect_commands(world, 2)
	# The chosen target kites beyond the leash; the attack ends unfinished.
	var chosen_unit: Dictionary = prey if chosen == int(prey["id"]) else bystander
	var other_unit: Dictionary = bystander if chosen == int(prey["id"]) else prey
	world.set_entity_field(chosen_unit, "pos", Vector2(23.0, 4.0))
	world.update_fog_of_war()
	world.combat_system.advance_unit_order(hunter, 0.05, {})
	assert_equal(String(hunter["task"]), "attack_move", "A3: the attack-move resumes after the leash")
	# Bring the unfinished target back next to the hunter; the bystander stays
	# closer, but memory must prefer the unfinished fight.
	world.set_entity_field(chosen_unit, "pos", Vector2(5.0, 4.0))
	world.set_entity_field(other_unit, "pos", Vector2(4.3, 4.0))
	world.update_fog_of_war()
	var second := awareness.collect_commands(world, 3)
	assert_equal(second.size(), 1, "A3: the free unit reacquires")
	if not second.is_empty():
		assert_equal(int(second[0].target_unit_id), chosen, "A3: memory prefers the unfinished target over a closer fresh one")
	assert_equal(awareness.native_awareness_mismatches, 0, "A3: native/script awareness parity")
	world.task_coordinator.shutdown()


func test_visibility_grace() -> void:
	var world = open_world()
	var attacker: Dictionary = world.add_unit(1, "clubman", Vector2(4.0, 4.0), false)
	var enemy: Dictionary = world.add_unit(2, "clubman", Vector2(5.0, 4.0), false)
	configure(attacker, world, "aggressive", 6.0)
	configure(enemy, world, "passive", 6.0)
	world.update_fog_of_war()
	var awareness := CombatAwarenessSystem.new()
	var commands := awareness.collect_commands(world, 1)
	assert_equal(commands.size(), 1, "A4: fixture acquires")
	if commands.is_empty():
		return
	world.combat_system.assign_command_attack([attacker], int(enemy["id"]), commands[0].params)
	assert_equal(String(attacker["task"]), "attack", "A4: attack engaged")
	# Fog the target without moving it out of weapon range: shrink vision only.
	attacker["components"]["vision"]["range"] = 0.5
	world.update_fog_of_war()
	assert_true(not world.is_entity_visible_to(1, enemy), "A4: target is fogged")
	for tick in range(CombatRules.VISIBILITY_GRACE_TICKS):
		world.combat_system.advance_unit_order(attacker, 0.05, {})
		assert_equal(String(attacker["task"]), "attack", "A4: grace keeps the engagement at tick %d" % tick)
	world.combat_system.advance_unit_order(attacker, 0.05, {})
	assert_equal(String(attacker["task"]), "idle", "A4: the engagement ends after the grace window")
	# Visibility restored resets the counter for a fresh engagement.
	attacker["components"]["vision"]["range"] = 6.0
	world.update_fog_of_war()
	world.combat_system.assign_command_attack([attacker], int(enemy["id"]), {"autonomous": true})
	attacker["components"]["vision"]["range"] = 0.5
	world.update_fog_of_war()
	world.combat_system.advance_unit_order(attacker, 0.05, {})
	assert_equal(int(attacker.get("combat_unseen_ticks", -1)), 1, "A4: the counter restarts from zero")
	world.task_coordinator.shutdown()


func assert_equal(actual: Variant, expected: Variant, context: String) -> void:
	if actual != expected:
		failures.append("%s: expected %s, got %s" % [context, expected, actual])


func assert_true(value: bool, context: String) -> void:
	if not value:
		failures.append("%s: expected true" % context)