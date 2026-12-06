extends SceneTree

const Catalog := preload("res://scripts/resource_catalog.gd")
const World := preload("res://scripts/simulation_world.gd")
const BUILDINGS := {109: "town_center", 68: "granary", 12: "barracks", 101: "stable",
	87: "archery_range", 104: "temple", 45: "dock", 82: "government_center", 84: "market"}

var world
var failures: Array[String] = []


func _initialize() -> void:
	var catalog := Catalog.new()
	catalog.load_generated_data()
	world = World.new(Vector2i(64, 64))
	world.set_gamespec(catalog.gamespec_data)
	world.set_object_catalog(catalog.object_catalog_data)
	world.set_graphics_catalog(catalog.graphics_catalog_data)
	world.set_runtime_catalog(catalog.runtime_catalog_data)
	persian()
	shang()
	yamato()
	choson()
	for message in failures:
		push_error(message)
	if failures.is_empty():
		print("Persian, Shang, Yamato and Choson civilization bonuses passed")
	quit(0 if failures.is_empty() else 1)


func setup(civ: int) -> void:
	world.set_team_civilization(1, civ)
	world.set_team_civilization(2, 1)
	world.reset_game(false)
	world.navigation_grid.configure_terrain(func(cell): return "water" if cell.y >= 36 else "grass")
	world.rebuild_navigation_grid()
	if civ == 10:
		for i in range(4):
			near(world.get_resource_amount(1, i), [200, 200, 150, 0][i], "Shang DAT starting stock %d" % i)
	for i in range(4):
		world.set_resource_amount(1, i, 100000)
	world.set_population_cap(1, 200)
	world.set_population_housing(1, 200)
	var index := 0
	for location: int in BUILDINGS:
		var position := Vector2(4 + 7 * index, 6) if location != 45 else Vector2(8, 35)
		world.add_building(800 + location, BUILDINGS[location], position, 1)
		index += 1
	for id in [101, 102, 103]:
		world.grant_technology(1, id)


func research(id: int) -> void:
	var record: Dictionary = world.technology_system.technology(id)
	for requirement in record.required_technology_ids:
		if int(requirement) >= 0 and not world.technology_system.is_researched(1, requirement):
			world.grant_technology(1, requirement)
	var order: Variant = world.enqueue_research(800 + int(record.research_location_id), 1, id)
	if order == null:
		failures.append("Research %d refused at the source producer: %s" % [id, world.last_research_failure])
		return
	world.update_production(float(order.duration))
	check(world.last_completed_research_id == id, "paid research %d completed" % id)


func train(location: int, kind: String, expected_cost: Dictionary, expected_id: int) -> void:
	var before := []
	for resource in range(4):
		before.append(world.get_resource_amount(1, resource))
	var order: Variant = world.enqueue_unit_production(800 + location, 1, kind)
	if order == null:
		failures.append("Production of %s refused: %s" % [kind, world.last_production_failure])
		return
	for resource in range(4):
		near(before[resource] - world.get_resource_amount(1, resource), expected_cost.get(resource, 0), "paid %s #%d resource %d" % [kind, expected_id, resource])
	world.update_production(float(order.duration))
	for unit in world.get_units():
		if int(unit.get("production_order_id", -1)) == int(order.id):
			near(unit.source_unit_id, expected_id, "trained %s source" % kind)
			return
	failures.append("No completed %s #%d" % [kind, expected_id])


func actor(kind: String, team: int = 1) -> Dictionary:
	var water := int(world.object_record_for(kind, team).links.terrain_restriction) == 3
	return world.add_unit(team, kind, Vector2(32, 45 if water else 24), false)


func compare_walk(kind: String, expected_ratio: float) -> void:
	var origins := [Vector2(10.5, 15.5), Vector2(10.5, 25.5)]
	var walkers := []
	for i in range(2):
		var unit: Dictionary = world.add_unit(i + 1, kind, origins[i], false)
		walkers.append(unit)
		check(world.assign_command_move([unit], origins[i] + Vector2(12, 0)), "ordinary movement order for " + kind)
	for step in range(45):
		world.advance(0.05, 1, 2)
	var bonus_distance: float = origins[0].distance_to(walkers[0].pos)
	var ordinary_distance: float = origins[1].distance_to(walkers[1].pos)
	check(ordinary_distance > 1.0, "ordinary " + kind + " travels on its route")
	check(absf(bonus_distance - ordinary_distance * expected_ratio) < 0.1, "distance for %s on parallel routes: %f vs %f" % [kind, bonus_distance, ordinary_distance])


func persian() -> void:
	setup(9)
	compare_walk("war_elephant", 1.4 / 0.9)
	var gazelle := actor("gazelle", 0)
	var carcass: Dictionary = world.add_resource("gazelle_carcass", Vector2(33, 24), 40)
	for team in [1, 2]:
		var hunter := actor("villager", team)
		check(world.assign_command_attack([hunter], gazelle.id), "order to hunt for player %d" % team)
		near(hunter.worker_role_source_unit_id, 122, "DAT hunter role")
		near(hunter.gather_interval, 1.0 / (0.75 if team == 1 else 0.45), "hunting gathering interval")
		for i in range(15):
			world.gather(carcass.id, hunter)
		near(hunter.carried_amount, 13 if team == 1 else 10, "hunted food carried")
	var forager := actor("villager")
	world.worker_role_system.apply(forager, world.worker_role_system.profile_for_resource_type(forager, 0))
	near(forager.carry_capacity, 10, "Persian forager carries ordinary food load")
	var elephant := actor("war_elephant")
	near(elephant.speed, 1.4, "Persian War Elephant speed")
	near(actor("elephant_archer").speed, 1.4, "Persian Elephant Archer speed")
	near(actor("war_elephant", 2).speed, 0.9, "ordinary elephant speed")
	near(actor("cavalry").speed, 2.0, "Persian cavalry speed")
	research(125)
	near(elephant.source_unit_id, 345, "paid Armored Elephant")
	near(elephant.speed, 1.4, "upgraded Persian elephant speed")
	near(actor("war_elephant").speed, 1.4, "new Persian Armored Elephant speed")
	var galley := actor("scout_ship")
	near(galley.attack_period, 1.5, "Persian Scout Ship cadence")
	research(5)
	near(galley.attack_period, 1.7, "Persian War Galley cadence")
	research(7)
	var target := actor("transport", 2)
	world.combat_system.apply_attack_frame_event(galley, target, 1)
	near(galley.cooldown, 1.3, "live Persian Trireme shot recovery")
	near(actor("scout_ship").attack_period, 1.3, "new Persian Trireme cadence")
	near(actor("catapult_trireme").attack_period, 5.0, "Catapult Trireme excluded from cadence bonus")


func shang() -> void:
	setup(10)
	train(109, "villager", {0: 35}, 293)
	near(world.unit_resource_cost("villager", 2).get(0), 50, "ordinary villager price")
	var wall: Dictionary = world.add_building(1100, "wall", Vector2(16, 20), 1)
	var house: Dictionary = world.add_building(1101, "house", Vector2(21, 20), 1)
	near(wall.max_hp, 400, "Shang Small Wall")
	near(house.max_hp, 75, "house excluded from double wall HP")
	world.set_entity_field(wall, "hp", 100.0)
	for row in [[13, 600], [14, 800]]:
		research(row[0])
		near(wall.max_hp, row[1], "Shang upgraded wall maximum")
		near(wall.hp, row[1] / 4.0, "Shang upgraded wounded wall")
		var fresh: Dictionary = world.add_building(1110 + row[0], "wall", Vector2(28 + row[0], 24), 1)
		near(fresh.hp, row[1], "new Shang wall")
	var enemy_wall: Dictionary = world.add_building(1200, "wall", Vector2(48, 24), 2)
	near(enemy_wall.max_hp, 200, "ordinary Small Wall")
	research(112)
	near(wall.max_hp, 960, "paid Architecture multiplies Shang Fortification HP")
	near(wall.hp, 240, "Architecture on a wounded Shang Fortification")


func yamato() -> void:
	setup(11)
	compare_walk("villager", 1.3 / 1.1)
	train(101, "scout", {0: 75}, 299)
	train(101, "cavalry", {0: 52, 3: 60}, 37)
	research(71)
	train(101, "cavalry", {0: 52, 3: 60}, 38)
	research(78)
	train(101, "cavalry", {0: 52, 3: 60}, 283)
	train(87, "horse_archer", {0: 37, 3: 52}, 39)
	research(38)
	train(87, "horse_archer", {0: 37, 3: 52}, 281)
	near(world.unit_resource_cost("camel_rider", 1)[0], 70, "Yamato Camel Rider ordinary food cost")
	near(world.unit_resource_cost("camel_rider", 1)[3], 60, "Yamato Camel Rider ordinary gold cost")
	var worker := actor("villager")
	near(worker.speed, 1.3, "Yamato villager speed")
	world.worker_role_system.apply(worker, world.worker_role_system.profile_for_resource_type(worker, 1))
	near(worker.speed, 1.3, "Yamato lumberjack movement")
	near(worker.gather_interval, 1.0 / 0.55, "worker movement bonus does not increase gather rate")
	near(actor("villager", 2).speed, 1.1, "ordinary villager speed")
	research(28)
	near(worker.speed, 2.0, "paid Wheel combines with Yamato worker speed")
	near(actor("villager").speed, 2.0, "new Yamato worker after Wheel")
	var ships := {}
	for row in [["fishing_boat", 59], ["trade_boat", 259], ["transport", 194], ["scout_ship", 155], ["catapult_trireme", 155], ["fire_galley", 259]]:
		ships[row[0]] = actor(row[0])
		near(ships[row[0]].max_hp, row[1], "Yamato initial " + row[0])
	near(actor("transport", 2).max_hp, 150, "ordinary Light Transport")
	for row in [[4, "fishing_boat", 99], [6, "trade_boat", 324], [8, "transport", 259], [5, "scout_ship", 207], [7, "scout_ship", 259], [25, "catapult_trireme", 259]]:
		research(row[0])
		near(ships[row[1]].max_hp, row[2], "Yamato upgraded " + row[1])
		near(actor(row[1]).max_hp, row[2], "Yamato new " + row[1])
	near(actor("priest").max_hp, 25, "Yamato land unit HP control")


func choson() -> void:
	setup(12)
	train(104, "priest", {3: 85}, 125)
	near(world.unit_resource_cost("priest", 2)[3], 125, "ordinary Priest gold cost")
	check(not world.is_object_available(1, 394), "scenario priest variant 394 remains disabled")
	var sword := actor("swordsman")
	near(sword.max_hp, 60, "Choson Short Swordsman")
	research(65)
	near(sword.max_hp, 70, "Choson Broad Swordsman")
	world.set_entity_field(sword, "hp", 35.0)
	for row in [[66, 160], [77, 240]]:
		research(row[0])
		near(sword.max_hp, row[1], "Choson upgraded swordsman max HP")
		near(sword.hp, row[1] * 0.5, "Choson wounded swordsman")
		near(actor("swordsman").hp, row[1], "new Choson swordsman HP")
	var tower: Dictionary = world.add_building(1220, "tower", Vector2(23, 24), 1)
	var enemy_tower: Dictionary = world.add_building(1221, "tower", Vector2(23, 30), 2)
	near(enemy_tower.attack_range, 5, "ordinary Watch Tower range")
	near(enemy_tower.components.vision.range, 8, "ordinary Watch Tower sight")
	for row in [[-1, 7, 10], [12, 8, 11], [15, 9, 12], [2, 9, 12]]:
		if row[0] >= 0:
			research(row[0])
		near(tower.attack_range, row[1], "Choson tower attack range")
		near(tower.components.vision.range, row[2], "Choson tower sight")
		var target := actor("clubman", 2)
		world.set_entity_field(target, "pos", Vector2(tower.pos) + Vector2(row[1], 0))
		check(world.is_unit_in_attack_range(tower, target), "Choson tower can engage at bonus range")
		world.set_entity_field(target, "pos", Vector2(tower.pos) + Vector2(row[1] + 4, 0))
		check(not world.is_unit_in_attack_range(tower, target), "Choson tower limited to upgraded range")
	research(107)
	near(tower.attack_range, 10, "Woodworking adds to Choson Ballista Tower range")
	near(tower.components.vision.range, 13, "Woodworking adds to Choson Ballista Tower sight")


func near(value: float, expected: float, label: String) -> void:
	if not is_equal_approx(value, expected):
		failures.append("%s: expected %s, got %s" % [label, expected, value])


func check(condition: bool, label: String) -> void:
	if not condition:
		failures.append(label)
