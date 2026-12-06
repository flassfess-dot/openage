extends SceneTree

const Catalog := preload("res://scripts/resource_catalog.gd")
const World := preload("res://scripts/simulation_world.gd")
const Components := preload("res://scripts/entity_components.gd")
const Checkpoint := preload("res://scripts/game_checkpoint.gd")
const Controller := preload("res://scripts/game_controller.gd")
const Replay := preload("res://scripts/replay_system.gd")

# RoR 1.1 player research -> production line, resulting DAT object. Follow
# prerequisite research on the same line so second and third upgrades also
# exercise objects already upgraded once.
const UPGRADES := {
	2: ["tower", 278], 4: ["fishing_boat", 14], 5: ["scout_ship", 20],
	6: ["trade_boat", 16], 7: ["scout_ship", 21], 8: ["transport", 18],
	12: ["tower", 199], 13: ["wall", 117], 14: ["wall", 155], 15: ["tower", 69],
	25: ["catapult_trireme", 277], 27: ["ballista", 279], 36: ["stone_thrower", 280],
	38: ["horse_archer", 281], 54: ["stone_thrower", 36], 57: ["improved_bowman", 6],
	63: ["clubman", 74], 65: ["swordsman", 76], 66: ["swordsman", 77],
	71: ["cavalry", 38], 73: ["hoplite", 94], 77: ["swordsman", 282],
	78: ["cavalry", 283], 79: ["hoplite", 291], 125: ["war_elephant", 345],
	126: ["chariot", 339],
}
const UNLOCKS := {9: ["catapult_trireme", 250], 11: ["wall", 72], 16: ["tower", 79],
	56: ["improved_bowman", 5], 64: ["swordsman", 75]}
const PRODUCERS := {0: "academy", 12: "barracks", 45: "dock", 49: "siege_workshop",
	68: "granary", 82: "government_center", 87: "archery_range", 101: "stable"}

var world
var failures: Array[String] = []


func _initialize() -> void:
	var catalog = Catalog.new()
	catalog.load_generated_data()
	world = World.new(Vector2i(48, 48))
	world.full_tech_tree_enabled = true
	world.set_gamespec(catalog.gamespec_data)
	world.set_object_catalog(catalog.object_catalog_data)
	world.set_graphics_catalog(catalog.graphics_catalog_data)
	world.set_runtime_catalog(catalog.runtime_catalog_data)
	var expected := UPGRADES.keys() + UNLOCKS.keys() + [37]
	var in_dat := []
	for record in catalog.object_catalog_data.technologies.values():
		var id := int(record.technology_id)
		if id in [100, 101, 102, 103] or record.research_location_id < 0 or record.research_time <= 0:
			continue
		for effect in world.technology_system.effect_commands(id):
			if int(effect.type_id) in [2, 3]:
				in_dat.append(id)
				break
	expected.sort()
	in_dat.sort()
	equal(in_dat, expected, "covered DAT research")
	for id in UPGRADES:
		check_upgrade(id)
	for id in UNLOCKS:
		check_unlock(id)
	check_alchemy()
	check_upgraded_checkpoint()
	check_wounded_carthaginian_elephant()
	for message in failures:
		push_error(message)
	if failures.is_empty():
		print("Verified %d roster and projectile researches against their DAT targets" % expected.size())
	quit(0 if failures.is_empty() else 1)


func setup_world() -> void:
	world.reset_game(false)
	world.navigation_grid.configure_terrain(func(cell): return "water" if cell.y >= 28 else "grass")
	world.rebuild_navigation_grid()
	for resource in range(4):
		world.set_resource_amount(1, resource, 100000)
	world.set_population_cap(1, 200)
	world.set_population_housing(1, 200)
	world.add_building(800, "town_center", Vector2(4, 4), 1)


func create(kind: String, team: int, index: int) -> Dictionary:
	var pos := Vector2(8 + 5 * index, 14)
	if world.data_repository.category(kind) == "building":
		return world.add_building(810 + index, kind, pos, team)
	if int(world.object_record_for(kind, team).links.terrain_restriction) == 3:
		pos.y = 34
	return world.add_unit(team, kind, pos, false)


func option(kind: String, team: int) -> Dictionary:
	if world.data_repository.category(kind) == "building":
		var options: Array = world.get_build_options_for_kinds(team, [kind])
		return {} if options.is_empty() else options[0]
	return world.get_unit_production_availability(801, team, kind)


func add_producer(kind: String) -> void:
	if world.data_repository.category(kind) == "building":
		return
	var location := int(world.object_record_for(kind, 1).production.train_location_id)
	world.add_building(801, PRODUCERS[location], Vector2(22, 27), 1)


func produce(kind: String, context: String) -> Dictionary:
	if world.data_repository.category(kind) == "building":
		var site := Vector2(31, 10)
		world.fog_of_war.reveal_explored_cell(1, Vector2i(site))
		var foundation = world.place_foundation(1, kind, site)
		if foundation != null:
			return foundation
		failures.append(context + " placement failed: " + world.last_build_failure)
	else:
		var order = world.enqueue_unit_production(801, 1, kind)
		if order != null:
			world.update_production(float(order.duration))
			for unit in world.get_units():
				if int(unit.get("production_order_id", -1)) == int(order.id):
					return unit
		failures.append(context + " training failed: " + world.last_production_failure)
	return {}


func prepare_research(id: int, kind: String = "") -> void:
	for value in world.technology_system.technology(id).required_technology_ids:
		var required := int(value)
		if required < 0 or world.technology_system.is_researched(1, required):
			continue
		if UPGRADES.has(required) and UPGRADES[required][0] == kind:
			prepare_research(required, kind)
		world.grant_technology(1, required)


func research(id: int) -> void:
	var location := int(world.technology_system.technology(id).research_location_id)
	var building_id := 802
	if world.find_building(801) != null and world.find_building(801).unit_lineage.has(location):
		building_id = 801
	else:
		world.add_building(building_id, PRODUCERS[location], Vector2(30, 20), 1)
	var order: Variant = world.enqueue_research(building_id, 1, id)
	if order == null:
		failures.append("research %d rejected at %s: %s" % [id, PRODUCERS[location], world.last_research_failure])
		return
	world.update_production(float(order.duration))
	equal(world.last_completed_research_id, id, "paid research %d completion" % id)


func check_upgrade(id: int) -> void:
	setup_world()
	var kind := String(UPGRADES[id][0])
	var target := int(UPGRADES[id][1])
	add_producer(kind)
	prepare_research(id, kind)
	var base := int(world.data_repository.identifiers(kind).source_unit_id)
	world.technology_system.set_object_enabled(1, base, true)
	var existing := create(kind, 1, 0)
	var enemy := create(kind, 2, 1)
	var original_enemy := int(enemy.source_unit_id)
	equal(int(existing.source_unit_id) != target, true, "research %d starts on prior tier" % id)
	var initial_hp := float(existing.max_hp) * 0.4375
	world.set_entity_field(existing, "hp", initial_hp)
	world.set_entity_field(existing, "stance", "passive")
	research(id)
	var future := produce(kind, "research %d" % id)
	var record: Dictionary = world.object_record_by_id(target, 1).duplicate(true)
	# These mandatory prerequisites change the expected destination master.
	match id:
		25: # Engineering
			record.line_of_sight += 2
			record.combat.range_max += 2
		38: # Chain Mail Archers
			record.combat.armors[0].amount = int(record.combat.armors[0].amount) + 2
		78: # Metallurgy
			record.combat.attacks[1].amount = int(record.combat.attacks[1].amount) + 3
		79: # Aristocracy
			record.speed += 0.25
		126: # Nobility
			record.health = floorf(record.health * 1.149999976158142)
	check_record(existing, record, "research %d existing" % id)
	if not future.is_empty():
		check_record(future, record, "research %d future" % id)
	equal(is_equal_approx(float(existing.hp), float(existing.max_hp) * 0.4375), true, "research %d wounded unit" % id)
	equal(existing.stance, "passive", "research %d player stance" % id)
	equal(int(enemy.source_unit_id), original_enemy, "research %d opposing line" % id)
	var command := option(kind, 1)
	equal(int(command.get("source_unit_id", -1)), target, "research %d production command" % id)


func check_record(actor: Dictionary, source: Dictionary, context: String) -> void:
	equal(actor.source_unit_id, source.unit_id, context + " identity")
	equal(actor.max_hp, source.health, context + " HP")
	equal(actor.speed, source.speed, context + " speed")
	var combat := Components.component_view(actor, "combat")
	for key in ["attacks", "armors", "attack_period", "range_min", "range_max", "blast_range", "accuracy", "projectile_id", "frame_delay", "weapon_offset"]:
		equal(combat[key], source.combat[key], context + " combat." + key)
	equal(actor.components.vision.range, source.line_of_sight, context + " sight")
	equal(actor.carry_capacity, source.resources.capacity, context + " capacity")
	equal(int(actor.corpse_source_id), int(source.links.dead_unit_id), context + " death object")
	var graphics: Dictionary = world.graphics_catalog_data.get("graphics", {})
	var death: Dictionary = graphics.get(str(int(source.graphics.death)), {})
	if not death.is_empty():
		equal(actor.death_duration, maxf(0.05, float(death.frames_per_angle) * float(death.frame_rate)), context + " death animation")
	if world.data_repository.category(actor.kind) == "unit":
		var corpse: Dictionary = world.object_record_by_id(int(source.links.dead_unit_id), 1)
		var corpse_graphic: Dictionary = graphics.get(str(int(corpse.get("graphics", {}).get("idle", -1))), {})
		if not corpse_graphic.is_empty():
			equal(actor.corpse_duration, float(corpse_graphic.frames_per_angle) * float(corpse_graphic.frame_rate), context + " corpse duration")
		var selection: Array = source.geometry.selection
		var radius := maxf(float(selection[0]), float(selection[1]))
		equal(actor.selection_radius, Vector2(radius, radius), context + " selection radius")
		equal(actor.selection_height, selection[2], context + " selection height")
		equal(actor.components.worker.commands, source.commands, context + " unit actions")
	if actor.kind == "transport":
		equal(actor.components.cargo.capacity, source.resources.capacity, context + " passenger slots")
	if actor.kind == "trade_boat":
		for task in source.commands:
			if int(task.type) == 111:
				equal(actor.components.trade.source_work_value, task.work_value1, context + " trade action")


func check_unlock(id: int) -> void:
	setup_world()
	var kind := String(UNLOCKS[id][0])
	var target := int(UNLOCKS[id][1])
	add_producer(kind)
	prepare_research(id, kind)
	var before := option(kind, 1)
	equal(before.get("accepted", false), false, "research %d locked command" % id)
	var existing := create(kind, 1, 0)
	var unaffected := create("archer", 1, 1)
	research(id)
	var after := option(kind, 1)
	equal(after.get("accepted"), true, "research %d unlocked command" % id)
	equal(int(after.get("source_unit_id", -1)), target, "research %d command identity" % id)
	equal(world.is_object_available(2, target), false, "research %d other team still locked" % id)
	equal(int(existing.source_unit_id), target, "research %d existing scenario object unchanged" % id)
	equal(int(unaffected.source_unit_id), 4, "research %d unrelated Bowman unchanged" % id)
	var future := produce(kind, "research %d" % id)
	equal(int(future.get("source_unit_id", -1)), target, "research %d new object" % id)


func check_alchemy() -> void:
	setup_world()
	prepare_research(37)
	var target := create("cavalry", 2, 0)
	var lines := {"archer": [9, 206], "ballista": [204, 205], "stone_thrower": [34, 329]}
	var units := {}
	for kind in lines:
		units[kind] = create(kind, 1, units.size() + 1)
		equal(world.combat_system.spawn_projectile(units[kind], target).projectile_unit_id, lines[kind][0], "before Alchemy " + kind)
	var enemy := create("archer", 2, 4)
	research(37)
	for kind in lines:
		for shooter in [units[kind], create(kind, 1, 5)]:
			equal(world.combat_system.spawn_projectile(shooter, target).projectile_unit_id, lines[kind][1], "after Alchemy " + kind)
	equal(world.combat_system.spawn_projectile(enemy, units.archer).projectile_unit_id, 9, "Alchemy opposing projectile")


func check_upgraded_checkpoint() -> void:
	setup_world()
	world.set_team_civilization(2, 1)
	var fishing := create("fishing_boat", 1, 0)
	var merchant := create("trade_boat", 1, 1)
	var siege := create("stone_thrower", 1, 2)
	var prior := {}
	for unit in [fishing, merchant, siege]:
		prior[unit.id] = unit.duplicate(true)
	for id in [4, 6, 54]:
		world.grant_technology(1, id)
	equal(world.transfer_entity_ownership(merchant, 2), true, "checkpoint with converted merchant")
	world.set_entity_field(merchant, "hp", 37.25)
	world.set_entity_field(merchant, "stance", "passive")
	var controller := Controller.new(world)
	var replay := Replay.new()
	var current_hash := replay.world_state_hash(world, 0, controller)
	var current := Checkpoint.capture(world, controller, {}, {})
	var legacy := current.duplicate(true)
	for row in legacy.world.units:
		var before: Dictionary = prior[row.id]
		row.components.worker.commands = before.components.worker.commands
		row.components.trade.source_work_value = before.components.trade.source_work_value
		for field in ["death_duration", "corpse_duration", "selection_radius", "selection_height"]:
			row[field] = before[field]
		for field in ["selection_radius", "selection_height"]:
			row.footprint[field] = before.footprint[field]
			row.components.footprint[field] = before.components.footprint[field]
	for checkpoint in [current, legacy]:
		var restored := Checkpoint.restore(Checkpoint.unpack(Checkpoint.pack(checkpoint)), world, controller)
		equal(restored, true, "upgraded ships and siege checkpoint accepted")
		if restored:
			equal(replay.world_state_hash(world, 0, controller), current_hash, "upgraded units restore all source fields and preserve live state")


func check_wounded_carthaginian_elephant() -> void:
	setup_world()
	world.full_tech_tree_enabled = false
	world.set_team_civilization(1, 14)
	var elephant := create("war_elephant", 1, 0)
	var old_max := float(elephant.max_hp)
	world.set_entity_field(elephant, "hp", 37.25)
	world.grant_technology(1, 125)
	var fresh := create("war_elephant", 1, 1)
	equal(int(elephant.source_unit_id), 345, "wounded Carthaginian Armored Elephant")
	equal(elephant.max_hp, fresh.max_hp, "Carthaginian Armored Elephant effective maximum")
	var expected := 37.25 / old_max * float(fresh.max_hp)
	equal(is_equal_approx(elephant.hp, expected), true, "type 3 keeps fractional HP with a civilization modifier, expected %f got %f" % [expected, elephant.hp])


func equal(actual: Variant, expected: Variant, context: String) -> void:
	if actual != expected:
		failures.append("%s: expected %s, got %s" % [context, expected, actual])
