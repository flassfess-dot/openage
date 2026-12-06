extends SceneTree

const Catalog := preload("res://scripts/resource_catalog.gd")
const World := preload("res://scripts/simulation_world.gd")
const Combat := preload("res://scripts/combat_rules.gd")
const Checkpoint := preload("res://scripts/game_checkpoint.gd")
const Controller := preload("res://scripts/game_controller.gd")

# Reference: Rise of Rome data2/empires.dat (VER 3.7). These are literal
# expectations for the playable records, independent of the runtime effect list.
const INFANTRY := [73, 74, 75, 76, 77, 282]
const ACADEMY := [93, 94, 291]
const CAVALRY := [299, 37, 38, 283, 338, 40, 339]
const MOUNTED_BOWS := [39, 281, 41, 25]
const BOWS := [4, 5, 6]
const ELEPHANTS := [46, 345]
const TOWERS := [79, 199, 69, 278]
const GALLEYS := [19, 20, 21]
const CATAPULTS := [35, 36, 280]
const BOLT_THROWERS := [11, 279]
const SIEGE_SHIPS := [250, 277]
const NOBLE_HP := {299: 68, 37: 172, 38: 172, 283: 206, 338: 143, 40: 114, 339: 137, 39: 68, 281: 103, 41: 80}
const KINDS := {
	"clubman": [73, 74], "swordsman": [75, 76, 77, 282], "hoplite": ACADEMY,
	"scout": [299], "cavalry": [37, 38, 283], "camel_rider": [338], "chariot": [40, 339],
	"archer": [4], "improved_bowman": [5, 6], "horse_archer": [39, 281],
	"chariot_archer": [41], "elephant_archer": [25], "war_elephant": ELEPHANTS,
	"slinger": [347], "tower": TOWERS, "scout_ship": GALLEYS, "stone_thrower": CATAPULTS,
	"ballista": BOLT_THROWERS, "catapult_trireme": SIEGE_SHIPS, "fire_galley": [360],
	"villager": [293], "priest": [125],
}

var world
var roster := {}
var enemy: Dictionary
var enemy_archer: Dictionary
var hunter: Dictionary
var stone_miner: Dictionary
var wall: Dictionary
var failures: Array[String] = []
var completed := 0


func _initialize() -> void:
	var catalog = Catalog.new()
	catalog.load_generated_data()
	world = World.new(Vector2i(128, 128))
	world.full_tech_tree_enabled = true
	world.navigation_grid.configure_terrain(func(_cell): return "grass")
	world.set_gamespec(catalog.gamespec_data)
	world.set_object_catalog(catalog.object_catalog_data)
	world.set_runtime_catalog(catalog.runtime_catalog_data)
	world.reset_game(false)
	for id in range(4):
		world.set_resource_amount(1, id, 100000)
	for age in [101, 102, 103]:
		world.grant_technology(1, age)
	var pit: Dictionary = world.add_building(800, "storage_pit", Vector2(6, 6), 1)
	var market: Dictionary = world.add_building(801, "market", Vector2(14, 6), 1)
	var government: Dictionary = world.add_building(802, "government_center", Vector2(22, 6), 1)
	wall = world.add_building(803, "wall", Vector2(40, 40), 2)
	enemy = world.add_unit(2, "cavalry", Vector2(44, 44), false)
	enemy_archer = world.add_unit(2, "archer", Vector2(46, 44), false)
	for kind in KINDS:
		for id in KINDS[kind]:
			var position := Vector2(6 + (roster.size() % 15) * 5, 18 + (roster.size() / 15) * 5)
			var entity: Dictionary
			if kind == "tower":
				entity = world.add_building(2000 + id, kind, position, 1)
			else:
				entity = world.add_unit(1, kind, position, false)
			if int(entity.source_unit_id) != id:
				world.apply_unit_upgrade_to_entity(entity, id)
			roster[id] = entity
	hunter = world.add_unit(1, "villager", Vector2(44, 38), false)
	stone_miner = world.add_unit(1, "villager", Vector2(48, 38), false)
	world.worker_role_system.apply(stone_miner, world.worker_role_system.profile_for_resource_type(stone_miner, 2))

	for id in [40, 41, 42, 43, 44, 45, 46, 47, 48, 49, 50, 51, 52, 117, 122]:
		verify_order(pit, id)
	for id in [107, 32, 110, 109, 111]:
		verify_order(market, id)
	for id in [34, 35, 113, 121, 106, 37]:
		verify_order(government, id)
	verify_old_checkpoint(catalog)
	for message in failures:
		push_error(message)
	if failures.is_empty():
		print("%d military research orders verified against %d playable unit and tower records" % [completed, roster.size()])
	quit(0 if failures.is_empty() else 1)


func verify_order(building: Dictionary, tech: int) -> void:
	if tech == 34:
		world.set_entity_field(roster[37], "hp", 73.75)
	var before := {}
	for id in roster:
		before[id] = measure(roster[id], tech)
	var enemy_before := measure(enemy, tech)
	var miner_rate := float(stone_miner.components.worker.work_rate)
	var miner_capacity := float(stone_miner.carry_capacity)
	var marcher: Dictionary
	var old_step := 0.0
	if tech == 113:
		marcher = world.add_unit(1, "hoplite", Vector2(90, 90), false)
		world.assign_command_move([marcher], Vector2(104, 90))
		old_step = movement_step(marcher)
	var enemy_shot: Dictionary
	var hunting_shot: Dictionary
	if tech in [106, 37]:
		# Select the active hunting form, whose spear (100) is outside both lists.
		world.worker_role_system.apply(hunter, world.worker_role_system.profile_for_task(hunter, "hunt"), true)
		enemy_shot = measure(enemy_archer, tech)
		hunting_shot = measure(hunter, tech)
		if hunting_shot.get("projectile") != 100:
			failures.append("Hunter did not use original spear 100")
	var population: int = world.get_population_points(1)
	var order: Variant = world.enqueue_research(building.id, 1, tech)
	if order == null:
		failures.append("Research %d at %s rejected: %s" % [tech, building.kind, world.last_research_failure])
		return
	world.update_production(float(world.technology_system.technology(tech).research_time))
	if world.last_completed_research_id != tech:
		failures.append("Research %d did not finish" % tech)
		return
	completed += 1
	for id in roster:
		var expected: Dictionary = expected_after(before[id], id, tech)
		compare(measure(roster[id], tech), expected, tech, id)
	compare(measure(enemy, tech), enemy_before, tech, enemy.source_unit_id)
	if tech in [109, 111]:
		compare({"interval": stone_miner.gather_interval, "capacity": stone_miner.carry_capacity},
			{"interval": 1.0 / (miner_rate + 0.3), "capacity": miner_capacity + 3.0}, tech, 124)
	if tech == 113:
		compare({"distance": movement_step(marcher)}, {"distance": old_step + 0.25 * 0.5}, tech, 93)
	if tech in [106, 37]:
		compare(measure(enemy_archer, tech), enemy_shot, tech, enemy_archer.source_unit_id)
		compare(measure(hunter, tech), hunting_shot, tech, 122)
	if tech == 34:
		var future: Dictionary = world.add_unit(1, "cavalry", Vector2(60, 36), false)
		compare({"hp": future.hp, "max": future.max_hp}, {"hp": 172.0, "max": 172.0}, tech, 37)
	if tech == 121:
		# Each of the six infantry records and the slinger now takes half a slot.
		compare({"points": world.get_population_points(1)}, {"points": population - INFANTRY.size() - 1}, tech, 347)
		var before_new: int = world.get_population_points(1)
		world.add_unit(1, "slinger", Vector2(62, 36), false)
		compare({"cost": world.get_population_points(1) - before_new}, {"cost": 1}, tech, 347)


func movement_step(unit: Dictionary) -> float:
	var position: Vector2 = unit.pos
	world.move_unit(unit, 0.5)
	return position.distance_to(unit.pos)


func verify_old_checkpoint(catalog) -> void:
	world = World.new(Vector2i(32, 32))
	world.full_tech_tree_enabled = true
	world.set_gamespec(catalog.gamespec_data)
	world.set_object_catalog(catalog.object_catalog_data)
	world.set_runtime_catalog(catalog.runtime_catalog_data)
	world.reset_game(false)
	world.grant_technology(1, 34)
	world.grant_technology(1, 37)
	world.grant_technology(1, 112)
	var controller = Controller.new(world)
	var cavalry: Dictionary = world.add_unit(1, "cavalry", Vector2(4, 4), false)
	var hero: Dictionary = world.add_unit(1, "cavalry", Vector2(6, 4), false)
	var custom: Dictionary = world.add_unit(1, "cavalry", Vector2(8, 4), false)
	var ship: Dictionary = world.add_unit(1, "catapult_trireme", Vector2(10, 4), false)
	var custom_ship: Dictionary = world.add_unit(1, "fire_galley", Vector2(12, 4), false)
	var house: Dictionary = world.add_building(1210, "house", Vector2(16, 8), 1)
	world.set_entity_field(cavalry, "hp", 51.375)
	world.set_entity_field(hero, "service_role", "captain")
	world.transfer_entity_ownership(ship, 2)
	var checkpoint := Checkpoint.capture(world, controller, {}, {})
	# All five have exact pre-fix data apart from the marked custom attack/max.
	var old_max := 150.0 * 1.149999976158142
	var old_house_max := 75.0 * 1.2000000476837158
	for row in checkpoint.world.buildings:
		if row.id == house.id:
			row.max_hp = old_house_max
			row.hp = old_house_max
	for row in checkpoint.world.units:
		if row.id in [cavalry.id, hero.id, custom.id]:
			row.max_hp = old_max if row.id != custom.id else 173.125
		elif row.id in [ship.id, custom_ship.id]:
			row.components.combat.attacks.append({"type_id": 3, "amount": 1})
			if row.id == custom_ship.id:
				row.components.combat.attacks[0].amount = 32
	for legacy in [false, true]:
		if legacy:
			checkpoint.world.erase("military_research_version")
		if not Checkpoint.restore(Checkpoint.unpack(Checkpoint.pack(checkpoint)), world, controller):
			failures.append("Military checkpoint restore failed")
			return
		var restored: Dictionary = world.find_unit(cavalry.id)
		var restored_house: Dictionary = world.find_building(house.id)
		var house_limit := 90.0 if legacy else old_house_max
		if float(restored_house.max_hp) != house_limit or float(restored_house.hp) != house_limit:
			failures.append("Architecture maximum and full health did not round-trip exactly")
		compare({"max": restored.max_hp, "hp": restored.hp},
			{"max": 172.0 if legacy else old_max, "hp": 51.375}, 34, 37)
		compare({"max": world.find_unit(hero.id).max_hp, "custom": world.find_unit(custom.id).max_hp},
			{"max": old_max, "custom": 173.125}, 34, 37)
		var attacks: Array = world.find_unit(ship.id).components.combat.attacks
		compare({"classes": attacks.size(), "siege": attacks[0].amount},
			{"classes": 2 if legacy else 3, "siege": 36}, 37, 250)
		compare({"classes": world.find_unit(custom_ship.id).components.combat.attacks.size()}, {"classes": 2}, 37, 360)
	# Loading a save written after migration must never apply a second bonus.
	var migrated := Checkpoint.capture(world, controller, {}, {})
	if not Checkpoint.restore(Checkpoint.unpack(Checkpoint.pack(migrated)), world, controller):
		failures.append("Re-saved military checkpoint restore failed")
		return
	compare({"max": world.find_unit(cavalry.id).max_hp, "hp": world.find_unit(cavalry.id).hp,
		"siege": world.find_unit(ship.id).components.combat.attacks[0].amount}, {"max": 172.0, "hp": 51.375, "siege": 36}, 37, 250)


func measure(entity: Dictionary, tech: int) -> Dictionary:
	var combat: Dictionary = entity.components.combat
	match tech:
		40, 41, 42, 43, 44, 45, 48, 49, 50, 47, 117, 122:
			var armor_class := 3 if tech in [47, 117, 122] else 4
			return {"incoming": Combat.damage_from_attacks([{"type_id": armor_class, "amount": 60}], entity)}
		46, 51, 52:
			return {"melee": Combat.entity_damage(entity, enemy)}
		34:
			return {"hp": entity.get("hp"), "max": entity.get("max_hp")}
		113:
			return {"speed": entity.get("speed", 0.0)}
		121:
			return {"points": entity.get("population_points_cost", 0)}
		106, 37:
			var result := {"attacks": combat.attacks.duplicate(true)}
			if int(entity.get("projectile_id", -1)) >= 0:
				var shot: Dictionary = world.spawn_projectile(entity, enemy)
				result["projectile"] = shot.projectile_unit_id
				result["smart"] = shot.smart_mode
				result["attacks"] = shot.attacks
			return result
	var ranges := {"range": entity.get("attack_range", 0.0), "sight": entity.components.vision.range}
	if tech in [109, 111]:
		ranges["attacks"] = combat.attacks.duplicate(true)
		if entity.kind == "villager":
			ranges["wall_damage"] = Combat.entity_damage(entity, wall)
	return ranges


func expected_after(previous: Dictionary, id: int, tech: int) -> Dictionary:
	var expected := previous.duplicate(true)
	match tech:
		40, 43, 48:
			if id in INFANTRY or id in ACADEMY:
				expected.incoming -= 2
		41, 44, 49:
			if id in BOWS or id in MOUNTED_BOWS:
				expected.incoming -= 2
		42, 45, 50:
			if id in CAVALRY or id in ELEPHANTS:
				expected.incoming -= 2
		47, 117, 122:
			if id in INFANTRY or id in ACADEMY or id == 347:
				expected.incoming -= 1
		46, 51, 52:
			if id in INFANTRY or id in ACADEMY or id in CAVALRY:
				expected.melee += 3 if tech == 52 else 2
		107, 32, 110:
			if id in BOWS or id in MOUNTED_BOWS or id in TOWERS or id in GALLEYS:
				expected.range += 1
				if tech != 32 or id not in MOUNTED_BOWS:
					expected.sight += 1
		109, 111:
			if id == 347:
				expected.range += 1
				expected.sight += 1
				increase_attack(expected.attacks, 3, 1)
			if tech == 111 and id == 293:
				increase_attack(expected.attacks, 10, 150)
				# Civilian attack 3 and the wall's class-10 weakness 80 share
				# the terrain factor before the one-point minimum is applied.
				expected.wall_damage = (3.0 + 80.0) * 0.2
		34:
			if NOBLE_HP.has(id):
				expected.max = float(NOBLE_HP[id])
				expected.hp = 84.0 if id == 37 else expected.max
		35:
			if id in CATAPULTS or id in BOLT_THROWERS or id in SIEGE_SHIPS:
				expected.range += 2
				expected.sight += 2
		113:
			if id in ACADEMY:
				expected.speed += 0.25
		121:
			if id in INFANTRY or id == 347:
				expected.points = 1
		106:
			if expected.get("projectile", -1) in [9, 204, 205, 206, 249, 368, 361, 34, 329]:
				expected.smart = true
		37:
			if expected.has("projectile"):
				expected.projectile = {9: 206, 204: 205, 34: 329}.get(expected.projectile, expected.projectile)
			if id in BOWS or id in MOUNTED_BOWS or id in TOWERS or id in GALLEYS or id == 347:
				increase_attack(expected.attacks, 3, 1)
			elif id in BOLT_THROWERS:
				increase_attack(expected.attacks, 3, 2)
			elif id in CATAPULTS:
				increase_attack(expected.attacks, 4, 1)
			elif id in SIEGE_SHIPS:
				increase_attack(expected.attacks, 6, 1)
			elif id == 360:
				increase_attack(expected.attacks, 4, 6)
	return expected


func increase_attack(entries: Array, attack_class: int, amount: int) -> void:
	for entry in entries:
		if int(entry.type_id) == attack_class:
			entry.amount = int(entry.amount) + amount
			return
	failures.append("Expected original attack class %d is missing" % attack_class)


func compare(actual: Dictionary, expected: Dictionary, tech: int, unit_id: int) -> void:
	for field in expected:
		if actual[field] is float and is_equal_approx(actual[field], expected[field]):
			continue
		if actual[field] != expected[field]:
			failures.append("Research %d, record %d, %s: expected %s, got %s" % [tech, unit_id, field, expected[field], actual[field]])
