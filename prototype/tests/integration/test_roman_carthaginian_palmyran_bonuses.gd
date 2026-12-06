extends SceneTree

const Catalog := preload("res://scripts/resource_catalog.gd")
const World := preload("res://scripts/simulation_world.gd")
const Combat := preload("res://scripts/combat_rules.gd")
const ROMAN_WOOD := {"academy": 170, "barracks": 106, "archery_range": 127,
	"siege_workshop": 170, "stable": 127, "temple": 170, "dock": 85,
	"government_center": 148, "farm": 63, "granary": 102, "house": 25,
	"market": 127, "storage_pit": 102, "town_center": 170}

var catalog = Catalog.new()
var world
var buildings: Dictionary
var failures: Array[String] = []


func _initialize() -> void:
	catalog.load_generated_data()
	setup(13)
	check_rome()
	setup(14)
	check_carthage()
	setup(15)
	check_palmyra()
	for message in failures:
		push_error(message)
	if failures.is_empty():
		print("Roman, Carthaginian and Palmyran bonuses and research combinations passed")
	quit(0 if failures.is_empty() else 1)


func setup(civ: int) -> void:
	world = World.new(Vector2i(96, 96))
	world.navigation_grid.configure_terrain(func(_cell): return "grass")
	world.set_gamespec(catalog.gamespec_data)
	world.set_object_catalog(catalog.object_catalog_data)
	world.set_runtime_catalog(catalog.runtime_catalog_data)
	world.set_team_civilization(1, civ)
	world.set_team_civilization(2, 1)
	world.set_population_cap(1, 150)
	world.set_population_housing(1, 150)
	for id in range(4):
		world.set_resource_amount(1, id, 100000)
	buildings = {}
	for kind in ["town_center", "barracks", "storage_pit", "granary", "market", "academy", "stable", "dock", "government_center", "temple", "archery_range"]:
		buildings[kind] = world.add_building(800 + buildings.size(), kind, Vector2(6 + buildings.size() * 7, 6), 1)


func research(kind: String, id: int) -> void:
	if world.enqueue_research(buildings[kind].id, 1, id) == null:
		failures.append("Research %d at %s rejected: %s" % [id, kind, world.last_research_failure])
		return
	world.update_production(float(world.technology_system.technology(id).research_time))
	check(world.last_completed_research_id == id, "research %d completed" % id)


func iron_age() -> void:
	for id in [101, 102, 103]:
		world.grant_technology(1, id)


func check_rome() -> void:
	for age in [100, 101, 102, 103]:
		if age != 100:
			world.grant_technology(1, age)
		for kind in ROMAN_WOOD:
			check(world.building_cost(kind, 1) == {1: ROMAN_WOOD[kind]}, "Roman %s in age %d" % [kind, age])
		check(world.building_cost("wall", 1) == {2: 5}, "Roman Wall pays its full price")
		check(world.building_cost("wonder", 1) == world.building_cost("wonder", 2), "Roman Wonder pays its full price")
	research("granary", 16)
	check(world.building_cost("tower", 1) == {2: 75}, "Roman Watch Tower costs 75 stone")
	research("granary", 12)
	check(world.building_cost("tower", 1) == {2: 75}, "Roman Sentry Tower costs 75 stone after the upgrade")
	var enemy: Dictionary = world.add_unit(2, "war_elephant", Vector2(30, 30), false)
	var club: Dictionary = world.add_unit(1, "clubman", Vector2(30, 29), false)
	strike(club, enemy, 1.5)
	research("barracks", 63)
	strike(club, enemy, 1.5)
	research("barracks", 64)
	var sword: Dictionary = world.add_unit(1, "swordsman", Vector2(31, 30), false)
	strike(sword, enemy, 1.0)
	research("storage_pit", 46)
	for id in [65, 66, 77]:
		if id == 77:
			research("temple", 20)
		research("barracks", id)
		strike(sword, enemy, 1.0)
	var new_legion: Dictionary = world.add_unit(1, "swordsman", Vector2(32, 30), false)
	check(new_legion.source_unit_id == 282, "new Roman Legion takes the researched form")
	strike(new_legion, enemy, 1.0)


func strike(attacker: Dictionary, target: Dictionary, period: float) -> void:
	var before := float(target.hp)
	world.set_entity_field(attacker, "anim", 100.0)
	attacker.animation_events_fired = {}
	world.combat_system.apply_attack_frame_event(attacker, target, 1)
	check(target.hp < before, "Roman infantry %d hits its opponent" % attacker.source_unit_id)
	near(attacker.cooldown, period, "Roman infantry %d next strike" % attacker.source_unit_id)


func check_carthage() -> void:
	iron_age()
	var transport: Dictionary = world.add_unit(1, "transport", Vector2(20, 20), false)
	near(transport.speed, 1.75, "Carthaginian Light Transport")
	research("dock", 8)
	near(transport.speed, 2.5, "Carthaginian Heavy Transport")
	near(world.add_unit(1, "transport", Vector2(22, 20), false).speed, 2.5, "new Heavy Transport")
	var ship: Dictionary = world.add_unit(1, "fire_galley", Vector2(30, 20), false)
	var target: Dictionary = world.add_unit(2, "scout_ship", Vector2(33, 20), false)
	shot_damage(ship, target, 30)
	research("government_center", 37)
	shot_damage(ship, target, 36)
	var hoplite: Dictionary = world.add_unit(1, "hoplite", Vector2(30, 32), false)
	near(hoplite.max_hp, 150, "Carthaginian Hoplite")
	world.set_entity_field(hoplite, "hp", 75)
	research("academy", 73)
	near(hoplite.max_hp, 150, "Carthaginian Phalanx")
	research("government_center", 113)
	research("academy", 79)
	near(hoplite.max_hp, 200, "Carthaginian Centurion")
	near(hoplite.hp, 100, "wounded Centurion")
	near(world.add_unit(1, "hoplite", Vector2(32, 32), false).max_hp, 200, "new Centurion")
	var elephant: Dictionary = world.add_unit(1, "war_elephant", Vector2(36, 32), false)
	var bow: Dictionary = world.add_unit(1, "elephant_archer", Vector2(40, 32), false)
	near(elephant.max_hp, 750, "Carthaginian War Elephant")
	near(bow.max_hp, 750, "Carthaginian Elephant Archer")
	research("storage_pit", 47)
	research("storage_pit", 117)
	research("stable", 125)
	near(elephant.max_hp, 750, "Carthaginian Armored Elephant")
	near(world.add_unit(1, "war_elephant", Vector2(42, 32), false).max_hp, 750, "new Armored Elephant")
	near(world.add_unit(1, "cavalry", Vector2(44, 32), false).max_hp, 150, "ordinary Carthaginian Cavalry")


func shot_damage(ship: Dictionary, target: Dictionary, expected: float) -> void:
	var shot: Dictionary = world.spawn_projectile(ship, target)
	near(Combat.damage_from_attacks(shot.attacks, target), expected, "damage of a Carthaginian Fire Galley projectile")


func check_palmyra() -> void:
	iron_age()
	var stock := int(world.get_resource_amount(1, 0))
	check(world.enqueue_unit_production(buildings.town_center.id, 1, "villager") != null, "Palmyran villager training order")
	near(world.get_resource_amount(1, 0), stock - 75, "Palmyran villager payment")
	var worker: Dictionary = world.add_unit(1, "villager", Vector2(20, 25), false)
	for role in [["fish", 0.8], ["hunt", 0.65], ["build", 1.0], ["repair", 0.4], ["farm", 0.45]]:
		world.worker_role_system.apply(worker, world.worker_role_system.profile_for_task(worker, role[0]))
		near(worker.components.worker.work_rate, role[1], "Palmyran worker role %s" % role[0])
	for type in range(4):
		world.worker_role_system.apply(worker, world.worker_role_system.profile_for_resource_type(worker, type))
		near(worker.components.worker.work_rate, [0.65, 0.75, 0.65, 0.65][type], "Palmyran resource %d rate" % type)
	for entry in [[1, 107, 0.95], [1, 32, 1.15], [2, 109, 0.95], [3, 108, 0.95]]:
		world.worker_role_system.apply(worker, world.worker_role_system.profile_for_resource_type(worker, entry[0]))
		research("market", entry[1])
		near(worker.gather_interval, 1.0 / float(entry[2]), "Palmyran active gather interval after %d" % entry[1])
	research("market", 28)
	for armor_class in [3, 4]:
		near(Combat.damage_from_attacks([{"type_id": armor_class, "amount": 6}], worker), 5, "Palmyran base armor vs %d" % armor_class)
	research("temple", 23)
	near(Combat.damage_from_attacks([{"type_id": 4, "amount": 6}], worker), 5, "Jihad retains worker armor")
	near(worker.speed, 2.1, "Wheel and Jihad on Palmyran villager")
	var camel: Dictionary = world.add_unit(1, "camel_rider", Vector2(24, 25), false)
	near(camel.speed, 2.5, "Palmyran camel speed")
	research("government_center", 34)
	near(camel.max_hp, 143, "Nobility on a Palmyran camel")
	near(camel.speed, 2.5, "Nobility preserves camel speed")
	for type in range(4):
		var before := int(world.get_resource_amount(2, type))
		world.set_alliance(1, 2, true)
		check(world.pay_tribute(1, 2, type, 37) == "", "Palmyran tribute sent")
		near(world.get_resource_amount(2, type), before + 37, "Palmyran tribute received")


func near(actual: float, expected: float, context: String) -> void:
	if not is_equal_approx(actual, expected):
		failures.append("%s expected %s, got %s" % [context, expected, actual])


func check(value: bool, context: String) -> void:
	if not value:
		failures.append(context)
