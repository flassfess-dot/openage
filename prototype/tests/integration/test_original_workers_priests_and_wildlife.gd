extends SceneTree

const Catalog := preload("res://scripts/resource_catalog.gd")
const World := preload("res://scripts/simulation_world.gd")
const Controller := preload("res://scripts/game_controller.gd")
const Checkpoint := preload("res://scripts/game_checkpoint.gd")

var catalog = Catalog.new()
var world
var failures: Array[String] = []


func _initialize() -> void:
	catalog.load_generated_data()
	world = World.new(Vector2i(64, 64))
	world.navigation_grid.configure_terrain(func(_cell): return "grass")
	world.set_gamespec(catalog.gamespec_data)
	world.set_object_catalog(catalog.object_catalog_data)
	world.set_graphics_catalog(catalog.graphics_catalog_data)
	world.set_runtime_catalog(catalog.runtime_catalog_data)
	world.set_team_civilization(1, 13)
	world.set_team_civilization(2, 1)
	verify_birds()
	verify_land_units()
	verify_worker_forms()
	verify_priests()
	verify_capture_and_discovery()
	if failures.is_empty():
		print("Original workers, priest variants, artifacts and wildlife passed")
		quit(0)
	else:
		for failure in failures:
			push_error(failure)
		quit(1)


func verify_birds() -> void:
	var renderer := preload("res://scripts/render_world.gd")
	for row: Array in [[95, 4, 0, 1.0], [96, 4, 10, 1.5], [396, 999, 0, 4.0]]:
		var source: Dictionary = world.object_record_by_id(row[0], 0)
		near(source.health, row[1], "Bird %d original health" % row[0])
		near(source.line_of_sight, row[2], "Bird %d original sight" % row[0])
		equal(int(source.commands[0].type), 10, "Bird %d has a flight task" % row[0])
		var bird := {"id": -147, "position": Vector2(20, 20), "map_size": Vector2(50, 50), "presentation_layer": "ambient_actor", "source_unit_id": row[0]}
		var start := renderer.ambient_actor_position(bird, 0.0)
		var finish := renderer.ambient_actor_position(bird, 20.0)
		near(start.distance_to(finish), row[3], "Bird %d flight distance in one simulation second" % row[0])


func verify_land_units() -> void:
	# From the original Gaia and Roman DAT masters. Each row is ID, kind, HP,
	# speed, LOS, work rate, carried/available resource, attack classes, corpse.
	var rows := [
		[1, "alligator", 20, 0.5, 5, 1, 100, {4: 4}, 85],
		[362, "alligator", 100, 1.5, 8, 1, 100, {12: 25}, 85],
		[48, "elephant", 45, 1, 4, 1, 300, {4: 10, 10: 0}, 335],
		[90, "elephant", 60, 1, 4, 1, 300, {4: 15, 10: 0}, 335],
		[65, "gazelle", 8, 1.1, 2, 1, 150, {4: 3}, 262],
		[384, "gazelle", 16, 3, 8, 1, 400, {4: 3}, 262],
		[126, "lion", 20, 1.1, 3, 4, 100, {12: 2}, 369],
		[89, "lion", 40, 1.1, 5, 4, 100, {12: 10}, 369],
		[157, "horse", 20, 2, 5, 1, 0, {}, 369],
		[60, "tame_lion", 20, 1.1, 4, 4, 0, {12: 3}, 369],
		[83, "villager", 25, 1.1, 4, 1, 0, {4: 3, 10: -150}, 43],
		[293, "villager", 25, 1.1, 4, 1, 0, {4: 3, 10: -150}, 43],
		[230, "villager", 150, 1.1, 4, 1, 0, {4: 9, 10: -150}, 43],
		[231, "villager", 100, 1.1, 4, 1, 0, {4: 6, 10: -150}, 43],
		[125, "priest", 25, 0.8, 12, 1, 10, {}, 222],
		[81, "priest", 150, 1, 14, 1, 10, {}, 222],
		[228, "priest", 25, 0, 0, 1, 10, {}, 222],
		[245, "priest", 180, 1, 14, 1, 10, {}, 222],
		[159, "artifact", 1, 1, 2, 1, 0, {}, -1],
		[108, "artifact", 1, 1, 2, 1, 0, {}, -1],
		[382, "archimedes", 25, 1, 4, 1, 10, {}, 222],
	]
	for row: Array in rows:
		var source_id := int(row[0])
		var team := 0 if row[1] in ["elephant", "alligator", "gazelle", "lion", "horse", "artifact"] else 1
		var unit: Dictionary = world.add_unit(team, row[1], Vector2(5 + (source_id % 40), 8), false, source_id)
		var label := "%s %d" % [row[1], source_id]
		equal(unit.source_unit_id, source_id, label + " identity")
		near(unit.hp, row[2], label + " hit points")
		near(unit.max_hp, row[2], label + " maximum health")
		near(unit.speed, row[3], label + " movement")
		near(unit.components.vision.range, row[4], label + " sight")
		near(unit.components.worker.work_rate, row[5], label + " action rate")
		near(unit.carry_capacity, row[6], label + " capacity")
		equal(classes(unit.components.combat.attacks), row[7], label + " attack classes")
		equal(unit.corpse_source_id, row[8], label + " corpse")
		if row[7].is_empty():
			near(unit.attack_damage, 0, label + " unarmed")
			equal(unit.combat_enabled, false, label + " cannot attack")
		if source_id in [108, 159]:
			near(unit.components.combat.base_armor, 100, label + " original armor")
		if source_id == 362:
			equal(classes(unit.components.combat.armors), {3: 3}, "Alligator King missile armor")
		if source_id == 125:
			equal(classes(unit.components.combat.armors), {7: -7}, "Priest armor against anti-priest damage")
		if source_id in [65, 384]:
			equal(classes(unit.components.combat.armors), {12: 2}, label + " predator armor")
			world.begin_entity_death(unit, {"is_worker": true, "team": 1})
			world.advance_death_only(20.0)
			var carcasses: Array = world.get_resources().filter(func(resource): return resource.get("origin_entity_id", -1) == unit.id)
			if carcasses.size() == 1:
				near(carcasses[0].amount, row[6], label + " actually harvestable food")
			else:
				failures.append(label + " failed to leave one carcass")


func verify_worker_forms() -> void:
	# ID, work rate, ordinary attack, attack period, accuracy, corpse, drop sites.
	var rows := [
		[118, 1.0, 0, 1.0, 0, 256, [109, -1]],
		[119, 0.6, 3, 1.0, 0, 253, [103, 109]],
		[120, 0.45, 3, 1.0, 0, 258, [109, 68]],
		[122, 0.45, 4, 1.5, 80, 255, [109, 103]],
		[123, 0.55, 3, 1.0, 100, 252, [109, 103]],
		[124, 0.45, 3, 1.0, 100, 254, [109, 103]],
		[127, 1.0, 0, 1.0, 0, 43, [109, -1]],
		[156, 0.4, 0, 1.0, 0, 256, [109, -1]],
		[251, 0.45, 3, 1.0, 0, 254, [109, 103]],
		[259, 0.45, 0, 1.0, 0, 257, [109, 68]],
	]
	var farmer: Dictionary = {}
	for row: Array in rows:
		var id := int(row[0])
		var unit: Dictionary = world.add_unit(1, "villager", Vector2(4 + id % 40, 23), false, id)
		var label := "Village task %d" % id
		equal(unit.worker_role_source_unit_id, id, label + " direct placement")
		near(unit.components.worker.work_rate, row[1], label + " rate")
		near(unit.carry_capacity, 10, label + " load")
		near(unit.attack_damage, row[2], label + " weapon")
		near(unit.attack_period, row[3], label + " reload")
		near(unit.components.combat.accuracy, row[4], label + " accuracy")
		equal(unit.corpse_source_id, row[5], label + " corpse")
		equal(PackedInt32Array(unit.components.worker.drop_site_ids), PackedInt32Array(row[6]), label + " permitted drop sites")
		near(unit.attack_range, 4 if id == 122 else 0, label + " range")
		equal(unit.projectile_id, 100 if id == 122 else -1, label + " projectile")
		if id == 259:
			farmer = unit
	var farmer_id := int(farmer.id)
	var controller = Controller.new(world)
	var checkpoint := Checkpoint.unpack(Checkpoint.pack(Checkpoint.capture(world, controller, {}, {})))
	if not Checkpoint.restore(checkpoint, world, controller):
		failures.append("Could not restore a farmer from the scenario")
		return
	farmer = world.find_unit(farmer_id)
	equal(farmer.corpse_source_id, 257, "Restored farmer retains its source corpse")
	world.grant_technology(1, 103)
	world.grant_technology(1, 23)
	near(farmer.hp, 65, "Jihad applies class health to a farmer")
	near(farmer.speed, 1.4, "Jihad applies class speed to a farmer")
	near(farmer.carry_capacity, 2, "Jihad applies class capacity to a farmer")
	near(farmer.attack_damage, 0, "Jihad only arms the ordinary villager master")
	var opponent: Dictionary = world.add_unit(2, "clubman", Vector2(25, 22), false)
	if not world.assign_command_attack([farmer], opponent.id):
		failures.append("Farmer rejected its ordinary melee order")
	equal(farmer.source_unit_id, 293, "Iron Age ordinary form after leaving the farm")
	equal(farmer.worker_role_source_unit_id, -1, "Melee order leaves the task form")
	near(farmer.carry_capacity, -8, "Iron Age ordinary form restores the signed Jihad capacity")
	near(farmer.attack_damage, 10, "Iron Age villager uses its improved weapon")
	equal(farmer.corpse_source_id, 43, "Melee villager restores its own death form")


func verify_priests() -> void:
	var priest: Dictionary = world.add_unit(2, "priest", Vector2(30, 30), false)
	var hero: Dictionary = world.add_unit(2, "priest", Vector2(31, 30), false, 81)
	var ally: Dictionary = world.add_unit(2, "villager", Vector2(30, 31), false)
	near(priest.attack_range, 13, "Egyptian Priest conversion range")
	near(hero.attack_range, 12, "Egyptian Amon Ra keeps his own range")
	world.grant_technology(2, 21)
	world.grant_technology(2, 22)
	world.grant_technology(2, 119)
	for healer: Dictionary in [priest, hero]:
		var ordinary := int(healer.source_unit_id) == 125
		near(healer.max_hp, 50 if ordinary else 150, "Mysticism's specific priest target")
		near(healer.components.worker.work_rate, 1.3 if ordinary else 1.0, "Astrology's specific master target")
		near(world.conversion_system.success_chance_for(healer, ally), 0.39 if ordinary else 0.30, "Conversion chance from the master's work rate")
		world.set_entity_field(ally, "hp", 1.0)
		equal(world.healing_system.begin(healer, ally), "", "Friendly unit accepts healing")
		world.healing_system.advance_healing(healer, ally, 0.5)
		near(ally.hp, 1.0 + (3 * 1.3 if ordinary else 10.0) * 3 * 0.5, "Medicine multiplies the actual healer's native task")
		world.healing_system.cancel(healer)


func verify_capture_and_discovery() -> void:
	var position := Vector2(49.5, 50.5)
	var ruin: Dictionary = world.add_victory_object("ruin", position, 0, true, 163)
	var ordinary_ruin: Dictionary = world.add_victory_object("ruin", position + Vector2(0, 0.1), 0, true, 158)
	var discovery: Dictionary = world.add_victory_object("discovery", position, 0, true, 10)
	var artifact: Dictionary = world.add_unit(0, "artifact", position, false, 108)
	for objective in [ruin, ordinary_ruin, discovery]:
		near(objective.hp, 1, "Stationary source objective HP")
		near(objective.components.combat.base_armor, 100, "Stationary source objective armor")
		near(objective.components.vision.range, 4, "Stationary source objective sight")
		near(objective.speed, 0, "Stationary source objective movement")
	near(ruin.graphic_id, 9, "Second ruin uses its surviving original sprite")
	var first: Dictionary = world.add_unit(1, "villager", position + Vector2(1, 1), false)
	var second: Dictionary = world.add_unit(2, "villager", position, false)
	world.update_capturable_objectives()
	equal(ruin.team, 0, "Two visitors from different players contest the ruin")
	equal(artifact.team, 0, "Being closer does not decide a contested War Chest")
	equal(discovery.team, 0, "Discovery stays neutral")
	for team in [1, 2]:
		equal(discovery.discovered_by.has(team), true, "Discovery marks each visiting side")
		near(world.technology_system.rule_resource_value(team, 13), 1.0, "Each player gains one discovery")
	var first_flag_id: int = discovery.discovered_by[1]
	var flags: Array = world.victory_objectives.filter(func(item): return item.get("category") == "discovery_flag")
	equal(flags.size(), 2, "Each player receives one flag")
	for flag: Dictionary in flags:
		equal(flag.source_unit_id, 162, "Double Pole Flag uses the original master")
		equal(flag.pos, first.pos if flag.team == 1 else second.pos, "Flag appears at the first visitor")
	var controller = Controller.new(world)
	var checkpoint := Checkpoint.unpack(Checkpoint.pack(Checkpoint.capture(world, controller, {}, {})))
	if not Checkpoint.restore(checkpoint, world, controller):
		failures.append("Could not restore a discovered objective")
		return
	world.update_capturable_objectives()
	near(world.technology_system.rule_resource_value(1, 13), 1.0, "Reload doesn't duplicate discovery")
	var saved: Dictionary = world.victory_objectives.filter(func(item): return item.id == discovery.id)[0]
	equal(saved.discovered_by[1], first_flag_id, "The original discovery flag survives reload")
	first = world.find_unit(first.id)
	world.set_entity_field(first, "pos", Vector2(41, 47))
	world.rebuild_spatial_index(false)
	world.update_capturable_objectives()
	ruin = world.victory_objectives.filter(func(item): return item.id == ruin.id)[0]
	equal(ruin.team, 2, "Sole remaining player takes the ruin")
	equal(world.find_unit(artifact.id).team, 2, "Sole remaining player takes the chest")
	world.set_entity_field(world.find_unit(second.id), "pos", Vector2(32, 32))
	world.set_entity_field(world.find_unit(artifact.id), "pos", Vector2(32, 32))
	world.update_fog_of_war()
	const Fog := preload("res://scripts/fog_of_war.gd")
	var outside_flag := position + Vector2(3, 0)
	equal(world.visibility_system.state_at_world(2, outside_flag), Fog.VISIBLE, "Captured ruin independently lights four tiles")
	for objective in [ruin, ordinary_ruin]:
		world.set_victory_object_owner(int(objective.id), 1)
	world.refresh_changed_fog_of_war()
	equal(world.visibility_system.state_at_world(2, outside_flag), Fog.EXPLORED, "Former owner retains only exploration")
	equal(world.visibility_system.state_at_world(1, outside_flag), Fog.VISIBLE, "New owner immediately gains ruin sight")
	equal(world.fog_of_war.vision_sources.has((first_flag_id << 1) | 1), true, "Owned discovery flag independently grants sight")



func classes(entries: Array) -> Dictionary:
	var result := {}
	for entry: Dictionary in entries:
		result[int(entry.type_id)] = int(entry.amount)
	return result


func equal(actual: Variant, expected: Variant, label: String) -> void:
	if actual != expected:
		failures.append("%s expected %s, got %s" % [label, expected, actual])


func near(actual: float, expected: float, label: String) -> void:
	if not is_equal_approx(actual, expected):
		failures.append("%s expected %s, got %s" % [label, expected, actual])
