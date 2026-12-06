extends SceneTree

const Catalog := preload("res://scripts/resource_catalog.gd")
const World := preload("res://scripts/simulation_world.gd")

var world
var market: Dictionary
var government: Dictionary
var temple: Dictionary
var failures: Array[String] = []


func _initialize() -> void:
	var catalog = Catalog.new()
	catalog.load_generated_data()
	world = World.new(Vector2i(64, 64))
	world.navigation_grid.configure_terrain(func(_cell): return "grass")
	world.full_tech_tree_enabled = true
	world.set_gamespec(catalog.gamespec_data)
	world.set_object_catalog(catalog.object_catalog_data)
	world.set_runtime_catalog(catalog.runtime_catalog_data)
	world.reset_game(false)
	for id in range(4):
		world.set_resource_amount(1, id, 100000)
	for age in [101, 102, 103]:
		world.grant_technology(1, age)
	market = world.add_building(800, "market", Vector2(6, 6), 1)
	government = world.add_building(801, "government_center", Vector2(14, 6), 1)
	temple = world.add_building(802, "temple", Vector2(20, 6), 1)
	world.add_building(803, "archery_range", Vector2(26, 6), 1)
	world.add_building(804, "stable", Vector2(32, 6), 1)

	verify_land_and_mining()
	verify_farming_and_architecture()
	verify_writing()
	verify_priests()
	for message in failures:
		push_error(message)
	if failures.is_empty():
		print("Economic, government and Temple research effects passed after 21 paid research orders")
	quit(0 if failures.is_empty() else 1)


func research(building: Dictionary, id: int) -> void:
	var order: Variant = world.enqueue_research(building.id, 1, id)
	if order == null:
		failures.append("Research %d at %s rejected: %s" % [id, building.kind, world.last_research_failure])
		return
	world.update_production(float(world.technology_system.technology(id).research_time))
	check(world.last_completed_research_id == id, "research %d completed" % id)


func verify_land_and_mining() -> void:
	var worker: Dictionary = world.add_unit(1, "villager", Vector2(6, 14), false)
	var old_speed := float(worker.speed)
	check(not world.is_object_available(1, 41) and not world.is_object_available(1, 40), "chariots await Wheel")
	research(market, 28)
	near(worker.speed, old_speed + 0.7, "Wheel increases villager movement speed")
	check(world.is_object_available(1, 41) and world.is_object_available(1, 40), "Wheel opens both chariot lines in completed producers")

	use_resource_role(worker, 1)
	for id in [107, 32, 110]:
		var former_rate := float(worker.components.worker.work_rate)
		var former_capacity := float(worker.carry_capacity)
		research(market, id)
		near(worker.gather_interval, 1.0 / (former_rate + 0.2), "research %d shortens the lumberjack's actual gather interval" % id)
		near(worker.carry_capacity, former_capacity + 2.0, "research %d increases the lumberjack's load" % id)

	for resource_and_tech in [[2, 109], [3, 108]]:
		use_resource_role(worker, resource_and_tech[0])
		var former_rate := float(worker.components.worker.work_rate)
		var former_capacity := float(worker.carry_capacity)
		research(market, resource_and_tech[1])
		near(worker.gather_interval, 1.0 / (former_rate + 0.3), "research %d shortens mining intervals" % resource_and_tech[1])
		near(worker.carry_capacity, former_capacity + 3.0, "research %d increases the miner's load" % resource_and_tech[1])
	research(market, 30)
	var mine: Dictionary = world.add_resource("gold_mine", Vector2(8, 14), 4)
	for cycle in 4:
		world.gather(mine.id, worker)
	near(mine.amount, 0, "Coinage exhausts four units of ore")
	near(worker.carried_amount, 5, "Coinage yields five units of gold")
	var stock := int(world.get_resource_amount(1, 3))
	world.deposit_carried_resources(worker)
	near(world.get_resource_amount(1, 3), stock + 5, "the owner receives the full mined yield")
	world.set_alliance(1, 2, true)
	var recipient_stock := int(world.get_resource_amount(2, 3))
	check(world.pay_tribute(1, 2, 3, 100) == "", "Coinage tribute accepted")
	near(world.get_resource_amount(2, 3), recipient_stock + 100, "ally receives the entire tribute")
	world.set_alliance(1, 2, false)


func verify_farming_and_architecture() -> void:
	var farm: Dictionary = world.add_building(810, "farm", Vector2(8, 20), 1)
	world.set_entity_field(farm, "amount", int(farm.amount) - 25)
	var expected_yield := int(farm.max_amount)
	var remaining_food := int(farm.amount)
	var position := Vector2(8, 24)
	for id in [81, 31, 80]:
		var planting: Dictionary = world.add_building(1000 + id, "farm", position, 1, false)
		research(market, id)
		expected_yield += 75
		near(farm.max_amount, 250, "research %d preserves the yield of a seeded farm" % id)
		near(farm.amount, remaining_food, "research %d preserves the food left in a partially harvested farm" % id)
		near(planting.amount, 0, "research %d leaves the foundation unharvestable" % id)
		world.complete_foundation(planting)
		near(planting.amount, expected_yield, "a farm completed after research %d yields the additional 75 food" % id)
		position.x += 5
	var next_farm: Dictionary = world.add_building(811, "farm", Vector2(14, 20), 1)
	near(next_farm.amount, expected_yield, "new farms start with the researched capacity")

	var house: Dictionary = world.add_building(812, "house", Vector2(20, 20), 1, false)
	var wall: Dictionary = world.add_building(813, "wall", Vector2(26, 20), 1)
	var builder: Dictionary = world.add_unit(1, "villager", Vector2(21.5, 20), false)
	world.assign_workers_to_building([builder], house, "build")
	world.update_building_order(builder, 1)
	var first_second := float(house.construction_progress)
	check(first_second > 0, "builder has started the foundation")
	var house_hp := float(house.max_hp)
	var wall_hp := float(wall.max_hp)
	research(government, 112)
	world.update_building_order(builder, 1)
	near(house.construction_progress - first_second, first_second * 1.5, "Architecture accelerates the existing builder")
	near(house.max_hp, house_hp * 1.2, "Architecture strengthens a foundation")
	near(wall.max_hp, wall_hp * 1.2, "Architecture strengthens a completed wall")


func verify_writing() -> void:
	var scout: Dictionary = world.add_unit(2, "scout", Vector2(56, 56), false)
	world.set_alliance(1, 2, true)
	world.update_fog_of_war()
	check(world.get_fog_state_at(1, scout.pos) == 0, "ally's distant scout is outside own sight")
	research(government, 114)
	world.update_fog_of_war()
	check(world.get_fog_state_at(1, scout.pos) == 2, "Writing reveals the ally's scout area")
	world.set_alliance(1, 2, false)
	check(world.get_fog_state_at(1, scout.pos) == 1, "ended alliance leaves explored terrain")


func verify_priests() -> void:
	var priest: Dictionary = world.add_unit(1, "priest", Vector2(7, 30), false)
	var foe: Dictionary = world.add_unit(2, "clubman", Vector2(9, 30), false)
	var rival: Dictionary = world.add_unit(2, "priest", Vector2(8, 32), false)
	var enemy_house: Dictionary = world.add_building(820, "house", Vector2(9, 34), 2)
	var old_reach := float(world.conversion_system.range_for(priest, foe))
	var old_sight := float(priest.components.vision.range)
	research(temple, 18)
	near(world.conversion_system.range_for(priest, foe), old_reach + 3, "Afterlife reaches more distant units")
	near(priest.components.vision.range, old_sight + 3, "Afterlife expands priest sight")
	check(world.conversion_system.validate_target(priest, rival) == "monotheism_required", "enemy priest is initially immune")
	research(temple, 19)
	check(world.conversion_system.validate_target(priest, rival) == "", "Monotheism permits enemy priests")
	check(world.conversion_system.validate_target(priest, enemy_house) == "", "Monotheism permits enemy houses")
	near(world.conversion_system.range_for(priest, enemy_house), 1, "buildings still need close contact")
	research(temple, 20)
	priest.components.conversion.faith = 0.0
	world.conversion_system.advance_faith(priest, 10.0)
	near(priest.components.conversion.faith, 35, "Fanaticism restores 35 faith in ten seconds")
	priest.components.conversion.faith = 100.0
	var old_hp := float(priest.max_hp)
	research(temple, 21)
	near(priest.max_hp, old_hp * 2, "Mysticism doubles priest health")
	var old_chance := float(world.conversion_system.success_chance_for(priest, foe))
	research(temple, 22)
	near(world.conversion_system.success_chance_for(priest, foe), old_chance * 1.3, "Astrology increases conversion success per chant")
	var old_speed := float(priest.speed)
	research(temple, 24)
	near(priest.speed, old_speed * 1.4, "Polytheism accelerates priests")

	var worker: Dictionary = world.add_unit(1, "villager", Vector2(8, 30), false)
	use_resource_role(worker, 1)
	var attack := float(worker.attack_damage)
	var capacity := float(worker.carry_capacity)
	old_speed = float(worker.speed)
	old_hp = float(worker.max_hp)
	world.set_entity_field(worker, "hp", 11.75)
	research(temple, 23)
	near(worker.attack_damage, attack, "Jihad leaves the lumberjack form's own weapon unchanged")
	near(worker.carry_capacity, capacity - 8, "Jihad reduces the active villager load")
	near(worker.speed, old_speed + 0.3, "Jihad increases villager speed")
	near(worker.max_hp, old_hp + 40, "Jihad adds 40 villager hit points")
	near(worker.hp, floorf((old_hp + 40.0) * 11.75 / old_hp), "Jihad truncates the restored hit points of a wounded villager")
	world.worker_role_system.clear(worker)
	near(worker.attack_damage, attack + 7, "Jihad strengthens the villager's ordinary melee attack")

	world.set_entity_field(worker, "hp", 1.0)
	research(temple, 119)
	check(world.healing_system.begin(priest, worker) == "", "healer accepts wounded ally")
	world.healing_system.advance_healing(priest, worker, 1)
	near(worker.hp, 1.0 + 3.0 * 1.3 * 3.0, "Medicine triples healing including Astrology")
	world.healing_system.cancel(priest)
	research(temple, 120)
	check(world.conversion_system.assign_command([priest], foe.id) == "", "priest begins conversion")
	world.update_units(0.05, 1, 2)
	check(world.conversion_system.perform_martyrdom(priest) == "", "Martyrdom resolves the conversion")
	near(priest.hp, 0, "Martyrdom sacrifices the priest")
	check(foe.team == 1, "Martyrdom delivers the target to the new owner")


func use_resource_role(worker: Dictionary, type: int) -> void:
	world.worker_role_system.apply(worker, world.worker_role_system.profile_for_resource_type(worker, type))


func near(actual: float, expected: float, context: String) -> void:
	if not is_equal_approx(actual, expected):
		failures.append("%s: expected %s, got %s" % [context, expected, actual])


func check(condition: bool, context: String) -> void:
	if not condition:
		failures.append(context)
