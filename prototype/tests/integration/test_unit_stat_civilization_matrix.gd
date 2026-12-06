extends SceneTree

const Catalog := preload("res://scripts/resource_catalog.gd")
const World := preload("res://scripts/simulation_world.gd")
const Controller := preload("res://scripts/game_controller.gd")
const Checkpoint := preload("res://scripts/game_checkpoint.gd")
const ATTRIBUTES := {0: "health", 1: "sight", 5: "speed", 10: "reload", 11: "accuracy",
	12: "range", 13: "work", 14: "capacity", 15: "default_armor", 16: "projectile"}
var checks := 0
var failures := 0
var catalog = Catalog.new()


func _initialize() -> void:
	catalog.load_generated_data()
	for civ in range(1, 17):
		check_civilization(civ)
	check_replacement_and_save()
	print("Checked %d unit states across 16 civilizations. Mismatches: %d" % [checks, failures])
	quit(0 if failures == 0 else 1)


func check_replacement_and_save() -> void:
	var world = World.new(Vector2i(32, 32))
	world.navigation_grid.configure_terrain(func(_cell): return "grass")
	world.set_gamespec(catalog.gamespec_data)
	world.set_object_catalog(catalog.object_catalog_data)
	world.set_runtime_catalog(catalog.runtime_catalog_data)
	world.set_team_civilization(1, 13)
	var dock: Dictionary = world.add_building(590, "dock", Vector2(6, 6), 1)
	for res in range(4):
		world.set_resource_amount(1, res, 1000)
	world.set_starting_age(1, 103, true)
	# Flying Dutchman replaces both trireme slots in classic effect bundle 129.
	world.apply_technology_commands(1, world.technology_system.apply_effect_bundle(1, 129))
	var queued: Dictionary = world.get_unit_production_availability(dock.id, 1, "catapult_trireme")
	if not queued.accepted or not is_equal_approx(float(queued.duration), 75.0):
		failures += 1
		push_error("Replacement ship must take 75 seconds at the dock: %s" % queued)
	var ship: Dictionary = world.add_unit(1, "catapult_trireme", Vector2(8, 8), false, 297)
	var artifact: Dictionary = world.add_unit(1, "artifact", Vector2(12, 12), false, 159)
	var priest: Dictionary = world.add_unit(1, "priest", Vector2(14, 14), false)
	var controller = Controller.new(world)
	var saved := Checkpoint.capture(world, controller, {}, {})
	saved.world.erase("unit_master_version")
	for unit in saved.world.units:
		if unit.id == ship.id:
			unit.attack_damage = 0.0
		elif unit.id == artifact.id:
			unit.components.combat.base_armor = 0.0
			unit.attack_damage = 3.0
		elif unit.id == priest.id:
			unit.attack_damage = 7.0
	if not Checkpoint.restore(Checkpoint.unpack(Checkpoint.pack(saved)), world, controller):
		push_error("Pre-audit unit checkpoint could not be restored")
		failures += 1
		return
	var restored: Dictionary = world.find_unit(artifact.id)
	if world.find_unit(ship.id).attack_damage != ship.attack_damage or restored.components.combat.base_armor != 100.0 or restored.attack_damage != 0.0 or world.find_unit(priest.id).attack_damage != 7.0:
		push_error("Wrong restored attack or default armor for a ship, artifact or customized priest")
		failures += 1


func check_civilization(civ: int) -> void:
	var world = World.new(Vector2i(32, 32))
	world.navigation_grid.configure_terrain(func(_cell): return "grass")
	world.set_gamespec(catalog.gamespec_data)
	world.set_object_catalog(catalog.object_catalog_data)
	world.set_runtime_catalog(catalog.runtime_catalog_data)
	world.set_team_civilization(1, civ)
	world.begin_bulk_load()
	var units := {}
	var data: Dictionary = catalog.object_catalog_data
	for record: Dictionary in data.objects.values():
		if int(record.civilization_id) != civ or int(record.unit_type) != 70:
			continue
		var id := int(record.unit_id)
		var kind: String = world.data_repository.unit_kind_for_source(id)
		if kind.is_empty() or not world.worker_role_system.profile_for_source(kind, id).is_empty():
			continue
		units[id] = world.add_unit(1, kind, Vector2(12, 12), false, id)
	if units.size() < 65:
		push_error("Missing unit families for civilization %d" % civ)
		failures += 1
	for stage in ["stone", "post-iron"]:
		if stage == "post-iron":
			world.set_starting_age(1, 103, true)
		# Take only completed research IDs from the match. Read every modifier and
		# upgrade from the original bundles in completion order, including civ bonuses.
		var effects: Array = data.effect_bundles[str(int(data.civilizations[civ].tech_tree_id))].commands.duplicate()
		for tech in world.technology_system.team_states[1].researched:
			var bundle := str(int(data.technologies[str(tech)].effect_bundle_id))
			effects.append_array(data.effect_bundles.get(bundle, {}).get("commands", []))
		var upgrades := {}
		for effect in effects:
			if int(effect.type_id) == 3:
				upgrades[int(effect.attr_a)] = int(effect.attr_b)
		for original: int in units:
			var id := original
			var visited := {}
			while upgrades.has(id) and not visited.has(id):
				visited[id] = true
				id = int(upgrades[id])
			var master: Dictionary = data.objects.get("%d:%d" % [civ, id], data.objects.get("0:%d" % id, {}))
			var expected := master_stats(master, effects)
			check_unit(units[original], expected, "%d/%d/%s/existing" % [civ, original, stage])
			if stage == "post-iron":
				var fresh: Dictionary = world.add_unit(1, units[original].kind, Vector2(12, 12), false, original)
				check_unit(fresh, expected, "%d/%d/%s/new" % [civ, original, stage])
	world.end_bulk_load(false)


func amounts(rows: Array) -> Dictionary:
	var result := {}
	for row in rows:
		result[int(row.type_id)] = int(row.amount)
	return result


func calculate(current: float, operator: int, value: float) -> float:
	match operator:
		4: return current + value
		5: return current * value
	return value


func master_stats(master: Dictionary, effects: Array) -> Dictionary:
	var combat: Dictionary = master.combat
	var id := int(master.unit_id)
	var expected := {"id": id, "health": master.health, "sight": master.line_of_sight, "speed": master.speed,
		"reload": combat.attack_period, "accuracy": combat.accuracy, "range": combat.range_max,
		"work": master.work_rate, "capacity": master.resources.capacity, "default_armor": combat.base_armor,
		"projectile": combat.projectile_id, "attacks": amounts(combat.attacks), "armors": amounts(combat.armors)}
	for effect in effects:
		var op := int(effect.type_id)
		if op not in [0, 4, 5]:
			continue
		var target := int(effect.attr_a)
		if target >= 0:
			if target != id and not (target == 83 and id == 293):
				continue
		elif int(effect.attr_b) != int(master.unit_class):
			continue
		var attribute := int(effect.attr_c)
		var value := float(effect.attr_d)
		if attribute in [8, 9]:
			var classes: Dictionary = expected.armors if attribute == 8 else expected.attacks
			var class_id := int(value) >> 8
			if classes.has(class_id):
				classes[class_id] = int(calculate(classes[class_id], op, int(value) & 255))
		elif ATTRIBUTES.has(attribute):
			var name: String = ATTRIBUTES[attribute]
			var updated := calculate(expected[name], op, value)
			expected[name] = floorf(updated) if attribute == 0 else updated
	return expected


func check_unit(unit: Dictionary, expected: Dictionary, context: String) -> void:
	checks += 1
	var combat: Dictionary = unit.components.combat
	var actual := {"id": unit.source_unit_id, "health": unit.max_hp, "sight": unit.components.vision.range,
		"speed": unit.speed, "reload": unit.attack_period, "accuracy": combat.accuracy, "range": unit.attack_range,
		"work": unit.components.worker.work_rate, "capacity": unit.carry_capacity, "default_armor": combat.base_armor,
		"projectile": unit.projectile_id, "attacks": amounts(combat.attacks), "armors": amounts(combat.armors)}
	for key in expected:
		var equal: bool
		if expected[key] is Dictionary:
			equal = expected[key] == actual[key]
		else:
			equal = is_equal_approx(float(expected[key]), float(actual[key]))
		if not equal:
			failures += 1
			if failures <= 35:
				push_error("%s %s: expected %s, got %s" % [context, key, expected[key], actual[key]])
