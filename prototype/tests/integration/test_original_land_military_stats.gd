extends SceneTree

const World := preload("res://scripts/simulation_world.gd")
const Catalog := preload("res://scripts/resource_catalog.gd")
const Bootstrap := preload("res://scripts/match_bootstrap.gd")
const Checkpoint := preload("res://scripts/game_checkpoint.gd")
const Controller := preload("res://scripts/game_controller.gd")
const Replay := preload("res://scripts/replay_system.gd")

# VER 3.7 mobile combatants in classes 0, 6, 12, 23–26, 28, 35, 36 and 39,
# plus the mounted artifact (class 1). The three records without an attack
# action still retain their original weapon/defense tables in the scenario.
const IDS := [4, 5, 6, 25, 37, 38, 39, 40, 41, 46, 58, 62, 63, 73, 74, 75, 76,
	77, 78, 93, 94, 227, 229, 233, 234, 236, 237, 239, 240, 241, 248, 274, 281,
	282, 283, 291, 298, 299, 338, 339, 345, 347, 372, 375, 376, 378, 379, 381,
	382, 386, 394, 397, 398]
const NO_ATTACK_ACTION := [233, 234, 382]

var world
var roster := {}
var failures: Array[String] = []


func _initialize() -> void:
	var catalog = Catalog.new()
	catalog.load_generated_data()
	world = World.new(Vector2i(128, 112))
	world.set_gamespec(catalog.gamespec_data)
	world.set_object_catalog(catalog.object_catalog_data)
	world.set_graphics_catalog(catalog.graphics_catalog_data)
	world.set_runtime_catalog(catalog.runtime_catalog_data)
	var entities := []
	for index in range(IDS.size()):
		var id: int = IDS[index]
		var kind: String = world.data_repository.unit_kind_for_source(id)
		if kind.is_empty():
			failures.append("scenario import has no archetype for %d" % id)
			continue
		entities.append({"category": "unit", "kind": kind, "team": 1, "source_unit_id": id,
			"position": Vector2(6 + index % 8 * 14, 8 + index / 8 * 14)})
	Bootstrap.apply(world, {"full_tech_tree": true, "entities": entities, "players": [
		{"team": 1, "civilization_id": 13}, {"team": 2, "civilization_id": 1}]}, {"seed": 1})
	for unit in world.get_units():
		var id := int(unit.scenario_source_unit_id)
		roster[id] = unit
		check_base(unit, world.object_record_by_id(id, 1))
	for id in roster:
		check_combat(roster[id], id)
	if roster.has(376) and roster.has(37):
		check_paid_upgrade()
	if roster.has(298):
		check_death_forms()
	if roster.has(241):
		equal(roster[241].victory_objective_id, -1, "mounted soldier has no artifact victory counter")
		equal(world.find_combat_target(roster[241].id) != null, true, "mounted soldier can be attacked")
		world.update_capturable_objectives()
		equal(roster[241].team, 2, "mounted artifact captured by its nearby enemy")
	check_civilization()
	check_legacy_checkpoint(catalog)
	for message in failures:
		push_error(message)
	if failures.is_empty():
		print("Verified %d original land military forms, their scenario commands, armor, hits and upgrades" % IDS.size())
	quit(0 if failures.is_empty() else 1)


func check_base(unit: Dictionary, source: Dictionary) -> void:
	var id := int(source.unit_id)
	var label := "source %d " % id
	equal(int(unit.source_unit_id), id, label + "actual master")
	equal(unit.unit_lineage, [id], label + "lineage")
	equal(unit.components.identity.source_key, source.key, label + "civilization record")
	equal(unit.hp, source.health, label + "current HP")
	equal(unit.max_hp, source.health, label + "maximum HP")
	equal(unit.speed, source.speed, label + "movement speed")
	equal(unit.components.movement.turn_speed, source.turn_speed, label + "turn speed")
	equal(unit.terrain_restriction, source.links.terrain_restriction, label + "terrain mask")
	equal(unit.components.vision.range, source.line_of_sight, label + "line of sight")
	equal(unit.display_graphic_id, source.graphics.idle, label + "idle graphic")
	equal(unit.corpse_source_id, source.links.dead_unit_id, label + "death object")
	equal(unit.footprint_radius, maxf(source.geometry.radius[0], source.geometry.radius[1]), label + "collision radius")
	equal(unit.selection_radius, Vector2(source.geometry.selection[0], source.geometry.selection[1]), label + "selection")
	equal(unit.selection_height, source.geometry.selection[2], label + "selection height")
	equal(unit.components.production.creation_time, source.production.creation_time, label + "training time")
	equal(unit.components.production.train_location_id, source.production.train_location_id, label + "production building")
	equal(unit.components.worker.commands, source.commands, label + "actions")
	var population := 0
	for cost in source.resources.cost:
		if int(cost.type_id) == 4:
			population = int(cost.amount)
	equal(unit.population_cost, population, label + "population")
	for key in ["attacks", "armors", "base_armor", "attack_period", "range_min", "range_max", "blast_range",
			"projectile_id", "accuracy", "frame_delay", "weapon_offset"]:
		equal(unit.components.combat[key], source.combat[key], label + key)
	equal(unit.combat_enabled, id not in NO_ATTACK_ACTION, label + "attack action")


func check_combat(unit: Dictionary, id: int) -> void:
	var source: Dictionary = world.object_record_by_id(id, 1)
	var separation := 0.3 + float(unit.footprint_radius) + float(source.combat.range_min)
	var enemy: Dictionary = world.add_unit(2, "clubman", Vector2(unit.pos) + Vector2(separation, 0), false)
	world.set_entity_fields(enemy, {"hp": 10000.0, "max_hp": 10000.0})
	var accepted: bool = world.assign_command_attack([unit], int(enemy.id))
	equal(accepted, id not in NO_ATTACK_ACTION, "%d explicit attack" % id)
	if not accepted:
		equal(unit.task, "idle", "%d unchanged order" % id)
		return
	unit.anim = 100.0
	world.apply_attack_frame_event(unit, enemy, 1)
	if int(source.combat.projectile_id) >= 0:
		if world.projectiles.is_empty():
			failures.append("source %d failed to release projectile %d" % [id, source.combat.projectile_id])
			return
		equal(world.projectiles.back().projectile_unit_id, source.combat.projectile_id, "%d actual projectile" % id)
		world.update_projectiles(10000.0, 1)
	# Original Clubman #73 has -5 vs class 9, zero vs melee/pierce and
	# base armor zero for attack classes without an armor entry.
	var damage := 0.0
	for attack in source.combat.attacks:
		var armor := -5.0 if int(attack.type_id) == 9 else 0.0
		damage += maxf(0.0, float(attack.amount) - armor)
	equal(10000.0 - float(enemy.hp), maxf(1.0, damage), "%d real hit" % id)


func check_paid_upgrade() -> void:
	for resource in range(4):
		world.set_resource_amount(1, resource, 100000)
	world.set_population_cap(1, 200)
	world.set_population_housing(1, 200)
	world.add_building(8001, "town_center", Vector2(2, 103), 1)
	world.add_building(8002, "stable", Vector2(8, 103), 1)
	for age in [101, 102, 103]:
		world.grant_technology(1, age)
	for id in world.technology_system.technology(71).required_technology_ids:
		if int(id) >= 0:
			world.grant_technology(1, int(id))
	var order = world.enqueue_research(8002, 1, 71)
	if order == null:
		failures.append("Heavy Cavalry rejected: %s" % world.last_research_failure)
		return
	world.update_production(float(order.duration))
	equal(roster[37].source_unit_id, 38, "paid Heavy Cavalry upgraded the standard line")
	equal(roster[376].source_unit_id, 376, "paid Heavy Cavalry retained Julius Caesar")
	equal(roster[376].max_hp, 350, "Julius Caesar HP after Heavy Cavalry")
	var arrival: Dictionary = world.add_unit(1, "cavalry", Vector2(12, 103), false, 376)
	equal(arrival.unit_lineage, [376], "Julius Caesar after paid upgrade")
	equal(arrival.max_hp, 350, "new Julius Caesar HP")
	var training = world.enqueue_unit_production(8002, 1, "cavalry")
	if training == null:
		failures.append("training cavalry rejected: %s" % world.last_production_failure)
		return
	world.update_production(float(training.duration))
	var trained: Array = world.get_units().filter(func(unit): return int(unit.get("production_order_id", -1)) == int(training.id))
	equal(trained.size(), 1, "trained unit count")
	if not trained.is_empty():
		equal(trained[0].source_unit_id, 38, "new paid cavalry source")


func check_death_forms() -> void:
	var current: Dictionary = roster[298]
	for id in [237, 36]:
		var previous_count: int = world.get_units().size()
		world.begin_death(current)
		world.advance_death_only(float(current.death_duration) + 1.0)
		var candidates: Array = world.get_units().filter(func(unit):
			return int(unit.source_unit_id) == id and unit.pos == current.pos and unit.hp > 0)
		equal(candidates.size(), 1, "Medusa death successor %d" % id)
		if candidates.size() != 1:
			return
		equal(candidates[0].team, current.team, "successor ownership")
		equal(candidates[0].hp, world.object_record_by_id(id, 1).health, "successor fully alive")
		equal(current.removed, true, "old form removed")
		equal(world.get_units().size() <= previous_count + 1, true, "only one successor")
		current = candidates[0]


func check_civilization() -> void:
	world.full_tech_tree_enabled = false
	world.set_team_civilization(3, 16)
	var ordinary: Dictionary = world.add_unit(3, "cavalry", Vector2(20, 103), false)
	var caesar: Dictionary = world.add_unit(3, "cavalry", Vector2(21, 103), false, 376)
	var rider: Dictionary = world.add_unit(3, "horse_archer", Vector2(22, 103), false, 237)
	for unit in [ordinary, caesar, rider]:
		var source: Dictionary = world.object_record_by_id(int(unit.source_unit_id), 3)
		var expected := float(source.line_of_sight) + (2.0 if int(source.unit_class) == 12 else 0.0)
		equal(unit.components.vision.range, expected, "%d Macedonian class bonus" % source.unit_id)


func check_legacy_checkpoint(catalog) -> void:
	world = World.new(Vector2i(32, 32))
	world.full_tech_tree_enabled = true
	world.set_gamespec(catalog.gamespec_data)
	world.set_object_catalog(catalog.object_catalog_data)
	world.set_graphics_catalog(catalog.graphics_catalog_data)
	world.set_runtime_catalog(catalog.runtime_catalog_data)
	world.reset_game(false)
	world.grant_technology(1, 71)
	var caesar: Dictionary = world.add_unit(1, "cavalry", Vector2(6, 8), false)
	caesar.scenario_source_unit_id = 376
	caesar.unit_lineage = [37, 376, 38]
	world.set_entity_field(caesar, "hp", float(caesar.max_hp) / 4.0)
	equal(world.transfer_entity_ownership(caesar, 2), true, "captured old Caesar")
	world.grant_technology(1, 34)
	var hunter: Dictionary = world.add_unit(1, "villager", Vector2(9, 8), false)
	world.apply_unit_upgrade_to_entity(hunter, 123)
	hunter.scenario_source_unit_id = 123
	var car: Dictionary = world.add_unit(1, "horse_archer", Vector2(12, 8), false, 372)
	var medusa: Dictionary = world.add_unit(1, "swordsman", Vector2(16, 8), false, 298)
	world.begin_death(medusa)
	var controller := Controller.new(world)
	var replay := Replay.new()
	var current := Checkpoint.capture(world, controller, {}, {})
	var current_hash := replay.world_state_hash(world, 0, controller)
	equal(Checkpoint.restore(Checkpoint.unpack(Checkpoint.pack(current)), world, controller), true, "current save restore")
	equal(replay.world_state_hash(world, 0, controller), current_hash, "current save hash unchanged")
	var legacy := current.duplicate(true)
	legacy.world.erase("unit_master_version")
	for row in legacy.world.units:
		if int(row.id) == int(car.id):
			row.footprint_radius = 1.0
			row.footprint.movement_radius = 1.0
			row.components.footprint.movement_radius = 1.0
		if int(row.id) == int(medusa.id):
			row.death_phase = "corpse"
			row.death_complete = true
	equal(Checkpoint.restore(Checkpoint.unpack(Checkpoint.pack(legacy)), world, controller), true, "legacy save restore")
	caesar = world.find_unit(caesar.id)
	equal(caesar.source_unit_id, 376, "captured Caesar original master restored")
	equal(caesar.unit_lineage, [376], "captured Caesar retained only his own slot")
	equal(caesar.hp, 87.5, "old Caesar's wounds and capture-time research preserved")
	equal(caesar.technology_locked, true, "old Caesar remains converted")
	hunter = world.find_unit(hunter.id)
	equal(hunter.source_unit_id, 83, "old scenario hunter underlying villager")
	equal(hunter.worker_role_source_unit_id, 123, "old scenario hunter task")
	equal(world.find_unit(car.id).footprint_radius, 0.45, "old car physical radius")
	world.advance_death_only(0.01)
	equal(world.get_units().any(func(unit): return int(unit.source_unit_id) == 237 and unit.pos == medusa.pos), true, "saved Medusa corpse produced its living successor")
	var ship: Dictionary = world.add_unit(1, "catapult_trireme", Vector2(20, 8), false, 250)
	world.apply_unit_upgrade_to_entity(ship, 297)
	equal(ship.movement_domain, "land", "Flying Dutchman can cross land")
	equal(ship.terrain_restriction, 0, "Flying Dutchman terrain mask")
	equal(ship.components.movement.terrain_restriction, 0, "Flying Dutchman movement component")
	var villager: Dictionary = world.add_unit(1, "villager", Vector2(22, 8), false)
	var population: int = world.get_population_points(1)
	var old_cost := int(villager.population_points_cost)
	world.apply_unit_upgrade_to_entity(villager, 248)
	equal(villager.population_cost, 0, "Photon Man consumes no population")
	equal(villager.components.production.population_cost, 0, "Photon Man population component")
	equal(world.get_population_points(1), population - old_cost, "Photon Man releases the villager's population")
	equal(world.entity_is_worker(villager), false, "Photon Man cannot gather")


func equal(actual: Variant, expected: Variant, context: String) -> void:
	if (actual is int or actual is float) and (expected is int or expected is float):
		if is_equal_approx(float(actual), float(expected)):
			return
	elif actual == expected:
		return
	failures.append("%s: expected %s, got %s" % [context, expected, actual])
