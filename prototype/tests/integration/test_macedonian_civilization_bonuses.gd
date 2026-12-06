extends SceneTree

const Catalog := preload("res://scripts/resource_catalog.gd")
const World := preload("res://scripts/simulation_world.gd")
const Bootstrap := preload("res://scripts/match_bootstrap.gd")

# One source object for each LOS class in RoR DAT effect bundle 206.
# The Tame Lion is a scenario variant. Both it and Archimedes can belong
# to players in imported scenarios.
const SIGHT := [
	["archimedes", 382, 25, 4], ["lion", 60, 29, 4], ["war_elephant", 46, 24, 5],
	["clubman", 73, 6, 4], ["cavalry", 37, 12, 4], ["hoplite", 93, 28, 4],
	["villager", 293, 4, 4], ["fishing_boat", 13, 21, 6], ["trade_boat", 15, 2, 4],
	["transport", 17, 20, 4],
]

var world
var failures: Array[String] = []


func _initialize() -> void:
	var catalog := Catalog.new()
	catalog.load_generated_data()
	world = World.new(Vector2i(128, 128))
	world.set_gamespec(catalog.gamespec_data)
	world.set_object_catalog(catalog.object_catalog_data)
	world.set_graphics_catalog(catalog.graphics_catalog_data)
	world.set_runtime_catalog(catalog.runtime_catalog_data)
	for full_tree in [false, true]:
		setup(full_tree)
		vision(full_tree)
		academy(full_tree)
		siege(full_tree)
		conversion()
	for message in failures:
		push_error(message)
	if failures.is_empty():
		print("Macedonian LOS, Academy armor, siege and conversion including Full Tech Tree passed")
	quit(0 if failures.is_empty() else 1)


func setup(full_tree: bool) -> void:
	world.full_tech_tree_enabled = full_tree
	world.set_team_civilization(1, 16)
	world.set_team_civilization(2, 1)
	world.set_team_civilization(3, 1)
	world.reset_game(false)
	world.navigation_grid.configure_terrain(func(cell): return "water" if cell.y >= 88 else "grass")
	world.rebuild_navigation_grid()
	for team in [1, 2]:
		for i in range(4):
			world.set_resource_amount(team, i, 100000)
		world.set_population_cap(team, 200)
		world.set_population_housing(team, 200)
		world.add_building(800 + team, "town_center", Vector2(6, 5 + 6 * team), team)
		for age in [101, 102, 103]:
			world.grant_technology(team, age)
	world.add_building(810, "academy", Vector2(13, 6), 1)
	world.add_building(811, "storage_pit", Vector2(20, 6), 1)
	world.add_building(812, "siege_workshop", Vector2(27, 6), 1)
	world.add_building(813, "temple", Vector2(34, 6), 2)


func research(team: int, building_id: int, id: int) -> void:
	for requirement in world.technology_system.technology(id).required_technology_ids:
		if int(requirement) >= 0 and not world.technology_system.is_researched(team, requirement):
			world.grant_technology(team, requirement)
	var order: Variant = world.enqueue_research(building_id, team, id)
	if order == null:
		failures.append("Research %d at building %d refused: %s" % [id, building_id, world.last_research_failure])
		return
	world.update_production(float(order.duration))
	check(world.last_completed_research_id == id, "paid research %d completed" % id)


func vision(full_tree: bool) -> void:
	for i in range(SIGHT.size()):
		var row: Array = SIGHT[i]
		var position := Vector2(12.5 + 21 * (i % 5), (95.5 if i >= 7 else 38.5 + 22 * floori(i / 5.0)))
		for team in [1, 2]:
			var unit: Dictionary = world.add_unit(team, row[0], position, false)
			if int(row[1]) == 60:
				Bootstrap._apply_source_identity(world, unit, {"category": "unit", "source_unit_id": 60})
			near(unit.source_unit_id, row[1], "sight probe source")
			near(world.object_record_by_id(row[1], team).unit_class, row[2], "sight probe DAT class")
			near(unit.components.vision.range, row[3] + (2 if team == 1 and not full_tree else 0), "sight of class %d for team %d" % [row[2], team])
		world.update_fog_of_war()
		var sample := position + Vector2(row[3] + 1, 0)
		check((world.get_fog_state_at(1, sample) == 2) == (not full_tree), "actual fog one cell beyond ordinary sight for class %d" % row[2])
		check(world.get_fog_state_at(2, sample) != 2, "ordinary player cannot see the bonus strip for class %d" % row[2])
	for row in [["archer", 7], ["elephant_archer", 8], ["scout_ship", 7], ["ballista", 11]]:
		var position := Vector2(74.5, 96.5 if row[0] == "scout_ship" else 14.5)
		var unit: Dictionary = world.add_unit(1, row[0], position, false)
		near(unit.components.vision.range, row[1], "excluded sight class " + row[0])


func shot(shooter: Dictionary, defender: Dictionary, expected_damage: float) -> void:
	var before := float(defender.max_hp)
	world.set_entity_field(defender, "hp", before)
	var projectile: Dictionary = world.spawn_projectile(shooter, defender)
	world.update_projectiles(100, 2)
	check(projectile.direct_hit, "ballista bolt hit its stationary target")
	near(before - float(defender.hp), expected_damage, "%s #%d HP lost to a 40-pierce bolt" % [defender.kind, defender.source_unit_id])


func academy(full_tree: bool) -> void:
	var attacker: Dictionary = world.add_unit(2, "ballista", Vector2(51, 15), false)
	var hoplite: Dictionary = world.add_unit(1, "hoplite", Vector2(58, 15), false)
	var swordsman: Dictionary = world.add_unit(1, "swordsman", Vector2(58, 19), false)
	var armor := 0 if full_tree else 2
	shot(attacker, hoplite, 40 - armor)
	shot(attacker, swordsman, 40)
	for step in [[47, 811, 93, 1], [73, 810, 94, 1], [117, 811, 94, 2], [79, 810, 291, 2], [122, 811, 291, 3]]:
		research(1, step[1], step[0])
		near(hoplite.source_unit_id, step[2], "paid shield or Academy upgrade")
		shot(attacker, hoplite, 40 - armor - int(step[3]))
		var fresh: Dictionary = world.add_unit(1, "hoplite", Vector2(58, 17), false)
		shot(attacker, fresh, 40 - armor - int(step[3]))
	shot(attacker, swordsman, 37)
	var elephant: Dictionary = world.add_unit(2, "war_elephant", Vector2(58, 16), false)
	var before := float(hoplite.hp)
	world.combat_system.apply_attack_frame_event(elephant, hoplite, 2)
	near(before - float(hoplite.hp), 7, "15 melee attack against 8 Centurion melee armor ignores pierce shields")


func siege(full_tree: bool) -> void:
	for row in [["ballista", 100, 11], ["stone_thrower", 180, 35]]:
		var wood := int(world.get_resource_amount(1, 1))
		var gold := int(world.get_resource_amount(1, 3))
		var order: Variant = world.enqueue_unit_production(812, 1, row[0])
		if order == null:
			failures.append("Siege order refused: " + world.last_production_failure)
			continue
		near(wood - world.get_resource_amount(1, 1), row[1] if full_tree else int(row[1]) / 2.0, row[0] + " wood spent")
		near(gold - world.get_resource_amount(1, 3), 80 if full_tree else 40, row[0] + " gold spent")
		world.update_production(float(order.duration))
		check(world.get_units().any(func(unit): return unit.get("production_order_id") == order.id and int(unit.source_unit_id) == int(row[2])), "paid Macedonian siege delivered")
	for id in [27, 36, 54]:
		check(world.technology_system.is_technology_disabled(1, id) == (not full_tree), "siege upgrade %d eligibility" % id)
	near(world.unit_resource_cost("catapult_trireme", 1)[1], 135, "naval siege excluded from workshop discount")


func conversion() -> void:
	var converter: Dictionary = world.add_unit(2, "priest", Vector2(58, 75), false)
	var ordinary: Dictionary = world.add_unit(3, "clubman", Vector2(60, 75), false)
	var macedonian: Dictionary = world.add_unit(1, "clubman", Vector2(62, 75), false)
	var macedonian_chariot: Dictionary = world.add_unit(1, "chariot", Vector2(63, 75), false)
	var ordinary_chariot: Dictionary = world.add_unit(3, "chariot", Vector2(64, 75), false)
	for astrology in [false, true]:
		if astrology:
			research(2, 813, 22)
		var base := 0.39 if astrology else 0.30
		near(world.conversion_system.success_chance_for(converter, ordinary), base, "ordinary conversion probability")
		near(world.conversion_system.success_chance_for(converter, macedonian), base / 4.0, "Macedonian conversion probability")
		near(world.conversion_system.success_chance_for(converter, macedonian_chariot), base / 4.0, "Macedonian owner overrides chariot probability")
		near(world.conversion_system.success_chance_for(converter, ordinary_chariot), base / 8.0, "ordinary chariot probability")
	# Repeat the first eligible chant with an identical roll between 9.75% and 39%.
	var probe := RandomNumberGenerator.new()
	var chosen_seed := 0
	for seed_value in range(1, 1000):
		probe.seed = seed_value
		var roll := probe.randf()
		if roll > 0.10 and roll < 0.38:
			chosen_seed = seed_value
			break
	check(chosen_seed > 0, "conversion fixture found an intermediate roll")
	for target in [macedonian, ordinary]:
		world.set_simulation_seed(chosen_seed)
		check(world.conversion_system.begin(converter, target) == "", "conversion begins")
		var rule: Dictionary = converter.components.conversion
		var result: String = world.conversion_system.advance_conversion(converter, target, float(rule.chant_interval) * int(rule.min_chants))
		check(result == ("pending" if target == macedonian else "success"), "conversion outcome at identical roll")
		world.conversion_system.cancel(converter)
	near(macedonian.team, 1, "resistant Macedonian keeps its owner")
	near(ordinary.team, 2, "successful conversion transfers the ordinary target")


func near(value: float, expected: float, label: String) -> void:
	if not is_equal_approx(value, expected):
		failures.append("%s: expected %s, got %s" % [label, expected, value])


func check(condition: bool, label: String) -> void:
	if not condition:
		failures.append(label)
