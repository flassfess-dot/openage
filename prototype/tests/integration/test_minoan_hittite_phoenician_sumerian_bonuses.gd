extends SceneTree

const Catalog := preload("res://scripts/resource_catalog.gd")
const World := preload("res://scripts/simulation_world.gd")
const Combat := preload("res://scripts/combat_rules.gd")

# Classic RoR empires.dat VER 3.7, effects 86, 85, 88, 90. Expectations use
# the original values and targets, independent of the runtime effect interpreter.
var catalog = Catalog.new()
var world
var buildings: Dictionary
var failures: Array[String] = []
var paid_orders := 0
var sumerian_worker: Dictionary


func _initialize() -> void:
	catalog.load_generated_data()
	setup(5)
	check_minoans()
	setup(6)
	check_hittites()
	setup(7)
	check_phoenicians()
	setup(8)
	check_sumerians()
	for message in failures:
		push_error(message)
	if failures.is_empty():
		print("Minoan, Hittite, Phoenician and Sumerian bonuses passed with %d paid research/production orders" % paid_orders)
	quit(0 if failures.is_empty() else 1)


func setup(civ: int) -> void:
	world = World.new(Vector2i(64, 64))
	world.set_gamespec(catalog.gamespec_data)
	world.set_object_catalog(catalog.object_catalog_data)
	world.set_runtime_catalog(catalog.runtime_catalog_data)
	world.set_terrain_catalog(catalog.terrain_catalog_data)
	var terrain: Array[int] = []
	for y in range(64):
		for x in range(64):
			terrain.append(1 if x <= 6 else 2 if x == 7 else 0)
	world.configure_map_data({"terrain_ids": terrain})
	world.set_team_civilization(1, civ)
	world.set_team_civilization(2, 1)
	world.set_population_cap(1, 200)
	world.set_population_housing(1, 200)
	for id in range(4):
		world.set_resource_amount(1, id, 100000)
	buildings = {}
	for kind in ["dock", "market", "archery_range", "stable", "siege_workshop", "storage_pit", "government_center", "temple"]:
		buildings[kind] = world.add_building(1000 + buildings.size(), kind, Vector2(5.5 + buildings.size() * 5, 12.5), 1)
	if civ == 8:
		sumerian_worker = world.add_unit(1, "villager", Vector2(20, 30), false)
		near(sumerian_worker.max_hp, 40, "Sumerian Stone Age villager hit points")
		world.set_entity_field(sumerian_worker, "hp", 18.5)
	for age in [101, 102, 103]:
		world.grant_technology(1, age)


func research(kind: String, id: int) -> void:
	var order: Variant = world.enqueue_research(buildings[kind].id, 1, id)
	if order == null:
		failures.append("Civilization %d could not research %d: %s" % [world.civilization_by_team[1], id, world.last_research_failure])
		return
	world.update_production(float(world.technology_system.technology(id).research_time))
	check(world.last_completed_research_id == id, "paid research %d completed" % id)
	paid_orders += 1


func produce(building: String, kind: String, cost: Dictionary) -> Dictionary:
	var previous: Array = []
	for id in range(4):
		previous.append(world.get_resource_amount(1, id))
	var order: Variant = world.enqueue_unit_production(buildings[building].id, 1, kind)
	if order == null:
		failures.append("Civilization %d could not train %s" % [world.civilization_by_team[1], kind])
		return {}
	for id in range(4):
		near(previous[id] - world.get_resource_amount(1, id), cost.get(id, 0), "%s charged resource %d" % [kind, id])
	world.update_production(300.0)
	for unit in world.get_units():
		if int(unit.get("production_order_id", -1)) == int(order.id):
			paid_orders += 1
			return unit
	failures.append("No completed %s order" % kind)
	return {}


func check_minoans() -> void:
	for row in [["fishing_boat", 34], ["trade_boat", 69], ["transport", 104], ["scout_ship", 94]]:
		produce("dock", row[0], {1: row[1]})
	research("dock", 5)
	var galley := produce("dock", "scout_ship", {1: 94})
	check(galley.get("source_unit_id") == 20, "Minoan Galley uses its discounted upgraded record")
	research("dock", 7)
	research("dock", 9)
	produce("dock", "catapult_trireme", {1: 94, 3: 52})
	check(not world.is_object_available(1, 360), "Minoans cannot build Fire Galleys")
	research("archery_range", 56)
	var bow := produce("archery_range", "improved_bowman", {0: 40, 3: 20})
	if not bow.is_empty():
		ranges(bow, 6, 8, "Minoan Improved Bowman")
		research("archery_range", 57)
		ranges(bow, 9, 11, "Minoan Composite Bowman")
		research("market", 107)
		ranges(bow, 10, 12, "Composite Bowman after Woodworking")
		ranges(world.add_unit(1, "improved_bowman", Vector2(20, 32), false), 10, 12, "new Composite Bowman")
		ranges(world.add_unit(1, "archer", Vector2(22, 32), false), 6, 8, "ordinary Bowman after Woodworking")
	farms(310)


func check_hittites() -> void:
	var target: Dictionary = world.add_unit(2, "villager", Vector2(18, 30), false)
	for row in [["archer", 4], ["chariot_archer", 5], ["horse_archer", 8], ["elephant_archer", 6], ["slinger", 2]]:
		var bow: Dictionary = world.add_unit(1, row[0], Vector2(16, 30), false)
		var shot: Dictionary = world.spawn_projectile(bow, target)
		near(Combat.damage_from_attacks(shot.attacks, target), row[1], "Hittite %s actual shot" % row[0])
	research("government_center", 37)
	var bow: Dictionary = world.add_unit(1, "archer", Vector2(16, 32), false)
	var shot: Dictionary = world.spawn_projectile(bow, target)
	near(shot.projectile_unit_id, 206, "Hittite burning arrow")
	near(Combat.damage_from_attacks(shot.attacks, target), 5, "Hittite archer attack with Alchemy")
	var ship: Dictionary = world.add_unit(1, "scout_ship", Vector2(5, 28), false)
	ranges(ship, 9, 11, "Hittite Scout Ship")
	research("dock", 5)
	ranges(ship, 10, 13, "Hittite Galley")
	research("market", 107)
	ranges(ship, 11, 14, "Hittite Galley after Woodworking")
	check(world.enqueue_research(buildings.dock.id, 1, 7) == null, "Hittite Trireme is unavailable")
	world.apply_unit_upgrade_to_entity(ship, 21)
	ranges(ship, 8, 11, "Hittite scenario Trireme receives only Woodworking")
	var naval_siege: Dictionary = world.add_unit(1, "catapult_trireme", Vector2(5, 32), false)
	ranges(naval_siege, 9, 12, "Hittite scenario siege ship")
	near(naval_siege.max_hp, 120, "ship is outside Hittite siege engine class")
	var siege: Dictionary = world.add_unit(1, "stone_thrower", Vector2(18, 32), false)
	near(siege.max_hp, 150, "Hittite Stone Thrower hit points")
	world.set_entity_field(siege, "hp", 73.5)
	research("siege_workshop", 54)
	near(siege.max_hp, 150, "Hittite Catapult hit points")
	research("market", 109)
	research("market", 111)
	research("siege_workshop", 36)
	near(siege.max_hp, 300, "Hittite Heavy Catapult hit points")
	near(siege.hp, 147, "Hittite wounded Heavy Catapult retains health fraction")
	check(world.enqueue_research(buildings.siege_workshop.id, 1, 58) == null, "Hittites cannot train Ballistae")
	near(world.add_unit(1, "ballista", Vector2(20, 35), false).max_hp, 110, "scenario Ballista still belongs to Hittite siege class")


func check_phoenicians() -> void:
	var worker: Dictionary = world.add_unit(1, "villager", Vector2(20, 32), false)
	world.worker_role_system.apply(worker, world.worker_role_system.profile_for_resource_type(worker, 1))
	near(worker.gather_interval, 1.0 / 0.75, "Phoenician lumberjack interval")
	near(worker.carry_capacity, 13, "Phoenician lumberjack load")
	research("market", 107)
	near(worker.gather_interval, 1.0 / 0.95, "active lumberjack interval with Woodworking")
	near(worker.carry_capacity, 15, "active lumberjack load with Woodworking")
	var tree: Dictionary = world.add_resource("tree", Vector2(22, 32), 50)
	world.set_entity_field(tree, "tree_phase", "felled")
	for step in range(16):
		world.gather(tree.id, worker)
	near(worker.carried_amount, 15, "lumberjack stops at the combined carrying limit")
	near(tree.amount, 35, "a full load removes fifteen wood")
	world.deposit_carried_resources(worker)
	world.worker_role_system.apply(worker, world.worker_role_system.profile_for_resource_type(worker, 2))
	near(worker.carry_capacity, 10, "Phoenician stone miner uses the unmodified load")
	produce("archery_range", "elephant_archer", {0: 135, 3: 45})
	produce("stable", "war_elephant", {0: 127, 3: 30})
	research("storage_pit", 47)
	research("storage_pit", 117)
	research("stable", 125)
	var armored := produce("stable", "war_elephant", {0: 127, 3: 30})
	check(armored.get("source_unit_id") == 345, "Phoenician Armored Elephant receives one discount")
	var siege: Dictionary = world.add_unit(1, "catapult_trireme", Vector2(4, 28), false)
	firing_period(siege, 2.9, "Phoenician Catapult Trireme")
	research("dock", 5)
	research("dock", 7)
	research("dock", 9)
	research("government_center", 35)
	research("dock", 25)
	firing_period(siege, 2.9, "Phoenician Juggernaught")
	firing_period(world.add_unit(1, "stone_thrower", Vector2(16, 35), false), 5.0, "Phoenician land siege")


func check_sumerians() -> void:
	var worker := sumerian_worker
	near(worker.source_unit_id, 293, "Sumerian villager changes to the Iron Age combat record")
	near(worker.max_hp, 40, "Sumerian Iron Age villager hit points")
	near(worker.hp, 18.5, "advance to Iron preserves Sumerian villager's fractional wounds")
	world.worker_role_system.apply(worker, world.worker_role_system.profile_for_resource_type(worker, 1))
	var former_speed := float(worker.speed)
	research("market", 28)
	near(worker.speed, former_speed + 0.7, "Wheel increases Sumerian villager speed with the HP bonus active")
	research("market", 107)
	near(worker.max_hp, 40, "Sumerian working villager retains the bonus across research")
	near(worker.hp, 18.5, "task form and Woodworking preserve fractional wounds")
	near(world.add_unit(1, "priest", Vector2(23, 30), false).max_hp, 25, "Sumerian priest outside villager class")
	check(world.enqueue_research(buildings.temple.id, 1, 23) == null, "Jihad is disabled for Sumerians")
	var siege: Dictionary = world.add_unit(1, "stone_thrower", Vector2(20, 35), false)
	firing_period(siege, 3.5, "Sumerian Stone Thrower")
	research("siege_workshop", 54)
	firing_period(siege, 3.5, "Sumerian Catapult")
	research("market", 109)
	research("market", 111)
	research("siege_workshop", 36)
	firing_period(siege, 3.5, "Sumerian Heavy Catapult")
	check(world.enqueue_research(buildings.siege_workshop.id, 1, 58) == null, "Sumerians cannot train Ballistae")
	var scenario_ballista: Dictionary = world.add_unit(1, "ballista", Vector2(22, 35), false)
	firing_period(scenario_ballista, 3.5, "Sumerian scenario Ballista")
	world.apply_unit_upgrade_to_entity(scenario_ballista, 279)
	firing_period(scenario_ballista, 3.5, "Sumerian scenario Helepolis")
	firing_period(world.add_unit(1, "catapult_trireme", Vector2(4, 34), false), 5.0, "Sumerian scenario siege ship")
	farms(500)


func farms(initial_yield: int) -> void:
	var first: Dictionary = world.add_building(2000, "farm", Vector2(20, 42), 1)
	var worker: Dictionary = world.add_unit(1, "villager", Vector2(20, 44), false)
	near(first.amount, initial_yield, "civilization's planted farm")
	near(world.gather(first.id, worker), 0.0, "freshly planted food has yet to ripen")
	world.advance(3.0, 1, 2)
	world.assign_command_gather([worker], first.id)
	near(world.gather(first.id, worker), 1.0, "one unit of mature food collected")
	near(first.amount, initial_yield - 1, "farm after one harvest")
	for index in range(3):
		var planting: Dictionary = world.add_building(2001 + index, "farm", Vector2(26 + index * 6, 42), 1, false)
		research("market", [81, 31, 80][index])
		world.complete_foundation(planting)
		near(planting.amount, initial_yield + 75 * (index + 1), "new farm stacks market research")
		near(first.amount, initial_yield - 1, "market research preserves seed already planted")
	near(world.add_building(2010, "farm", Vector2(46, 42), 2).amount, 250, "other civilization's plain farm")


func firing_period(attacker: Dictionary, expected: float, context: String) -> void:
	var target: Dictionary = world.add_unit(2, "clubman", Vector2(19, 38), false)
	world.set_entity_field(attacker, "anim", 100.0)
	attacker.animation_events_fired = {}
	var before: int = world.projectiles.size()
	world.apply_attack_frame_event(attacker, target, 1)
	check(world.projectiles.size() == before + 1, "%s fires a projectile" % context)
	near(attacker.cooldown, expected, "%s time until the next attack" % context)


func ranges(entity: Dictionary, reach: float, sight: float, context: String) -> void:
	near(entity.attack_range, reach, "%s attack reach" % context)
	near(entity.components.vision.range, sight, "%s sight" % context)
	near(entity.acquisition_range, sight, "%s target acquisition" % context)


func near(actual: float, expected: float, context: String) -> void:
	if not is_equal_approx(actual, expected):
		failures.append("%s: expected %s, got %s" % [context, expected, actual])


func check(value: bool, context: String) -> void:
	if not value:
		failures.append(context)
