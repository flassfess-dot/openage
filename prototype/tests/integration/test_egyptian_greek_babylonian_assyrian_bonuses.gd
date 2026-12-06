extends SceneTree

const Catalog := preload("res://scripts/resource_catalog.gd")
const World := preload("res://scripts/simulation_world.gd")

# Reference: classic Rise of Rome data2/empires.dat, VER 3.7, effects 83/84/82/81.
var catalog = Catalog.new()
var world
var buildings := {}
var failures: Array[String] = []


func _initialize() -> void:
	catalog.load_generated_data()
	setup_civilization(1)
	egyptian()
	setup_civilization(2)
	greek()
	setup_civilization(3)
	babylonian()
	setup_civilization(4)
	assyrian()
	for message in failures:
		push_error(message)
	if failures.is_empty():
		print("Egyptian, Greek, Babylonian and Assyrian civilization bonuses passed")
	quit(0 if failures.is_empty() else 1)


func setup_civilization(civilization: int) -> void:
	world = World.new(Vector2i(128, 128))
	world.navigation_grid.configure_terrain(func(_cell): return "grass")
	world.set_gamespec(catalog.gamespec_data)
	world.set_object_catalog(catalog.object_catalog_data)
	world.set_runtime_catalog(catalog.runtime_catalog_data)
	world.set_team_civilization(1, civilization)
	for id in range(4):
		world.set_resource_amount(1, id, 100000)
	for age in [101, 102, 103]:
		world.grant_technology(1, age)
	buildings.clear()
	for kind in ["town_center", "granary", "storage_pit", "market", "government_center", "dock", "barracks", "archery_range", "stable", "academy", "temple"]:
		var number := buildings.size()
		buildings[kind] = world.add_building(800 + number, kind, Vector2(6 + number * 6, 6), 1)


func research(kind: String, id: int) -> void:
	var order: Variant = world.enqueue_research(buildings[kind].id, 1, id)
	if order == null:
		failures.append("Civilization %d could not research %d: %s" % [world.civilization_by_team[1], id, world.last_research_failure])
		return
	world.update_production(float(world.technology_system.technology(id).research_time))
	if world.last_completed_research_id != id:
		failures.append("Research %d did not finish" % id)


func unit(kind: String, source_id: int = -1) -> Dictionary:
	var index: int = world.units.size()
	var entity: Dictionary = world.add_unit(1, kind, Vector2(8 + 4 * (index % 16), 24 + 6 * (index / 16)), false)
	if source_id >= 0 and int(entity.source_unit_id) != source_id:
		world.apply_unit_upgrade_to_entity(entity, source_id)
	return entity


func check_miner(miner: Dictionary, resource: int, rate: float, capacity: int) -> void:
	world.worker_role_system.apply(miner, world.worker_role_system.profile_for_resource_type(miner, resource))
	near(miner.gather_interval, 1.0 / rate, "harvest interval for resource %d" % resource)
	var mine: Dictionary = world.add_resource("gold_mine" if resource == 3 else "stone_mine", Vector2(miner.pos) + Vector2.RIGHT, 100)
	for attempt in range(capacity + 2):
		world.gather(mine.id, miner)
	near(miner.carried_amount, capacity, "actual full load for resource %d" % resource)
	near(mine.amount, 100 - capacity, "ore remaining after a full load")
	var stock := int(world.get_resource_amount(1, resource))
	world.deposit_carried_resources(miner)
	near(world.get_resource_amount(1, resource), stock + capacity, "full load credited to the player's stockpile")


func egyptian() -> void:
	var miner := unit("villager")
	check_miner(miner, 3, 0.65, 12)
	check_miner(miner, 2, 0.45, 10)
	research("market", 108)
	check_miner(miner, 3, 0.95, 15)
	var priest := unit("priest")
	var hero := unit("priest", 394)
	var target: Dictionary = world.add_unit(2, "clubman", Vector2(priest.pos) + Vector2(15, 0), false)
	if world.conversion_system.is_in_range(priest, target):
		failures.append("Egyptian Priest could reach the distant target before Afterlife")
	for converter in [priest, hero]:
		near(world.conversion_system.range_for(converter, target), 13, "Egyptian conversion range")
		near(converter.components.vision.range, 15, "Egyptian priest vision")
	research("temple", 18)
	for converter in [priest, hero]:
		near(world.conversion_system.range_for(converter, target), 16, "Afterlife and Egyptian conversion range")
		near(converter.components.vision.range, 18, "Afterlife and Egyptian priest vision")
	if not world.conversion_system.is_in_range(priest, target):
		failures.append("Egyptian Priest lost the extra conversion range after Afterlife")
	var enemy_house: Dictionary = world.add_building(902, "house", Vector2(43, 41), 2)
	near(world.conversion_system.range_for(priest, enemy_house), 1, "Egyptian priests still need close contact for buildings")
	research("market", 28)
	var chariot := unit("chariot")
	var bow := unit("chariot_archer")
	near(chariot.hp, 133, "Egyptian chariot hit points")
	near(bow.hp, 93, "Egyptian chariot archer hit points")
	near(unit("scout").hp, 60, "Egyptian scout receives no chariot bonus")
	research("government_center", 34)
	near(chariot.hp, 152, "Egyptian chariot after Nobility")
	near(bow.hp, 106, "Egyptian chariot archer after Nobility")
	research("stable", 126)
	near(chariot.source_unit_id, 339, "Egyptian Scythe Chariot upgrade replaces an existing chariot")
	near(chariot.hp, 182, "Egyptian Scythe Chariot after Nobility")
	near(unit("chariot").hp, 182, "fresh Egyptian Scythe Chariot after Nobility")


func greek() -> void:
	var hoplite := unit("hoplite")
	near(hoplite.speed, 1.2, "Greek Hoplite speed")
	world.assign_command_move([hoplite], Vector2(hoplite.pos) + Vector2(15, 0))
	var position: Vector2 = hoplite.pos
	world.move_unit(hoplite, 0.5)
	near(position.distance_to(hoplite.pos), 0.6, "Greek Hoplite movement in half a second")
	research("academy", 73)
	near(hoplite.source_unit_id, 94, "Greek Phalanx upgrade")
	near(hoplite.speed, 1.2, "Greek Phalanx speed")
	research("government_center", 113)
	near(hoplite.speed, 1.45, "Greek Phalanx after Aristocracy")
	research("academy", 79)
	near(hoplite.source_unit_id, 291, "Greek Centurion upgrade")
	near(hoplite.speed, 1.45, "Greek Centurion after Aristocracy")
	near(unit("hoplite").speed, 1.45, "new Greek Centurion")
	var warship := unit("scout_ship")
	near(warship.speed, 2.05, "Greek Scout Ship")
	research("dock", 5)
	near(warship.speed, 2.05, "Greek War Galley")
	research("dock", 7)
	near(warship.speed, 2.05, "Greek Trireme")
	for pair in [[250, 1.65], [277, 1.65], [297, 1.7], [360, 2.3], [377, 2.3]]:
		near(unit("scout_ship", pair[0]).speed, pair[1], "Greek warship record %d" % pair[0])
	for pair in [["fishing_boat", 1.4], ["trade_boat", 2.0], ["transport", 1.4], ["clubman", 1.2]]:
		near(unit(pair[0]).speed, pair[1], "unaffected Greek %s" % pair[0])


func babylonian() -> void:
	var miner := unit("villager")
	check_miner(miner, 2, 0.65, 13)
	check_miner(miner, 3, 0.45, 10)
	research("market", 109)
	check_miner(miner, 2, 0.95, 16)
	var priest := unit("priest")
	priest.components.conversion.faith = 0.0
	world.conversion_system.advance_faith(priest, 4)
	near(priest.components.conversion.faith, 11, "Babylonian faith gain in four seconds")
	research("temple", 20)
	world.conversion_system.advance_faith(priest, 4)
	near(priest.components.conversion.faith, 28, "Babylonian faith gain after Fanaticism")
	research("granary", 11)
	research("granary", 16)
	var wall: Dictionary = world.add_building(900, "wall", Vector2(40, 42), 1)
	var tower: Dictionary = world.add_building(901, "tower", Vector2(44, 42), 1)
	var house: Dictionary = world.add_building(902, "house", Vector2(48, 42), 1)
	near(house.hp, 75, "Babylonian houses retain the original building HP")
	near(wall.hp, 400, "Babylonian small wall")
	near(tower.hp, 200, "Babylonian watch tower")
	research("granary", 13)
	research("granary", 12)
	near(wall.hp, 600, "Babylonian medium wall")
	near(tower.hp, 300, "Babylonian sentry tower")
	research("granary", 14)
	research("granary", 15)
	near(wall.hp, 800, "Babylonian fortification")
	near(tower.hp, 400, "Babylonian guard tower")
	research("government_center", 106)
	research("granary", 2)
	near(tower.source_unit_id, 278, "Babylonian ballista tower upgrade")
	near(tower.hp, 400, "Babylonian ballista tower")
	research("government_center", 112)
	near(wall.hp, 960, "Babylonian fortification after Architecture")
	near(tower.hp, 480, "Babylonian ballista tower after Architecture")


func assyrian() -> void:
	var worker := unit("villager")
	near(worker.speed, 1.3, "Assyrian Villager speed")
	research("market", 28)
	near(worker.speed, 2.0, "Assyrian Villager after Wheel")
	world.assign_command_move([worker], Vector2(worker.pos) + Vector2(15, 0))
	var position: Vector2 = worker.pos
	world.move_unit(worker, 0.5)
	near(position.distance_to(worker.pos), 1.0, "Assyrian Villager movement after Wheel in half a second")
	for role in [0, 1, 2, 3]:
		world.worker_role_system.apply(worker, world.worker_role_system.profile_for_resource_type(worker, role))
		near(worker.speed, 2.0, "Assyrian working Villager after Wheel")
	for source in [83, 118, 119, 120, 122, 123, 124, 127, 156, 230, 231, 251, 259, 293]:
		near(unit("villager", source).speed, 2.0, "Assyrian Villager record %d after Wheel" % source)
	var target: Dictionary = world.add_unit(2, "clubman", Vector2(72, 32), false)
	for pair in [["archer", 4], ["improved_bowman", 5], ["improved_bowman", 6], ["horse_archer", 39], ["chariot_archer", 41], ["horse_archer", 281], ["archer", 234], ["archer", 236]]:
		var archer := unit(pair[0], pair[1])
		var animation: Dictionary = world.attack_animation_spec(archer)
		world.set_entity_field(archer, "anim", float(animation.projectile_release_frame + 1) * float(animation.frame_rate))
		world.apply_attack_frame_event(archer, target, 1)
		near(archer.cooldown, 1.1, "Assyrian record %d cooldown after releasing a shot" % pair[1])
	research("market", 107)
	var archer := unit("archer")
	near(archer.attack_range, 6, "Assyrian bow range after Woodworking")
	world.apply_attack_frame_event(archer, target, 1)
	near(archer.cooldown, 1.1, "Assyrian bow reload after Woodworking")
	for pair in [["slinger", 1.5], ["elephant_archer", 1.5], ["scout_ship", 1.5]]:
		near(unit(pair[0]).attack_period, pair[1], "unaffected Assyrian %s" % pair[0])


func near(actual: float, expected: float, context: String) -> void:
	if not is_equal_approx(actual, expected):
		failures.append("%s: expected %s, got %s" % [context, expected, actual])
