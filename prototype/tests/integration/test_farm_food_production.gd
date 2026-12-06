extends SceneTree

const Catalog := preload("res://scripts/resource_catalog.gd")
const World := preload("res://scripts/simulation_world.gd")
const Controller := preload("res://scripts/game_controller.gd")
const Checkpoint := preload("res://scripts/game_checkpoint.gd")

var catalog = Catalog.new()
var world
var controller
var failures: Array[String] = []


func _initialize() -> void:
	catalog.load_generated_data()
	setup_match()
	var roman: Dictionary = world.add_building(820, "farm", Vector2(9, 12), 1)
	var palmyran: Dictionary = world.add_building(821, "farm", Vector2(29, 12), 2)
	var roman_worker: Dictionary = farmer(1, roman)
	var palmyran_worker: Dictionary = farmer(2, palmyran)
	near(world.gather(roman.id, roman_worker), 0.0, "fresh Roman farm starts growing its first crop")
	near(world.gather(palmyran.id, palmyran_worker), 0.0, "fresh Palmyran farm starts growing its first crop")
	advance(10)
	near(drain(roman, roman_worker), 4, "Roman farm yields four food after ten seconds")
	near(drain(palmyran, palmyran_worker), 6, "Palmyran farm yields six food after ten seconds")
	near(roman.amount, 246, "Roman field retains 246 food")
	near(palmyran.amount, 244, "Palmyran field retains 244 food")
	advance(32)
	near(drain(roman, roman_worker), 12.8, "ordinary farm accumulates fractional growth")
	near(drain(palmyran, palmyran_worker), 15, "unworked Palmyran farm stores at most 15 ripe food")
	advance(2)
	near(world.gather(palmyran.id, palmyran_worker), 1.0, "partially available crop is harvested")
	advance(0.5)
	var checkpoint := Checkpoint.unpack(Checkpoint.pack(Checkpoint.capture(world, controller, {}, {})))
	var farm_id: int = palmyran.id
	var worker_id: int = palmyran_worker.id
	var prior_stock: int = world.get_resource_amount(2, 0)
	if Checkpoint.restore(checkpoint.duplicate(true), world, controller):
		palmyran = world.find_building(farm_id)
		palmyran_worker = world.find_unit(worker_id)
		near(world.gather(farm_id, palmyran_worker), 0.5, "save/load preserves the growing and partially harvested crop")
		world.deposit_carried_resources(palmyran_worker)
		near(world.get_resource_amount(2, 0), prior_stock + 1, "deposited fraction is credited to the player's ledger")
	else:
		failures.append("Farm checkpoint failed to restore")

	var market: Dictionary = world.find_building(802)
	var order: Variant = world.enqueue_research(market.id, 2, 81)
	if order == null:
		failures.append("Domestication was rejected")
	else:
		world.update_production(40)
	near(palmyran.max_amount, 250, "Domestication preserves the yield of the existing planting")
	# Consume the remaining yield before a paid reseed.
	while int(palmyran.amount) > 0 and not world.battle_over:
		advance(40)
		if drain(palmyran, palmyran_worker) <= 0.0:
			failures.append("Mature farm stopped yielding before depletion")
			break
	near(palmyran.amount, 0, "farm exhausts its recorded planting")
	if world.foundation_system.reseed_harvestable_building(palmyran, [palmyran_worker]) == null:
		failures.append("Depleted field could not be reseeded")
	else:
		world.complete_foundation(palmyran)
		near(palmyran.max_amount, 325, "Domestication adds 75 food to the new planting")
		near(world.gather(palmyran.id, palmyran_worker), 0.0, "reseed also clears the ripe crop")
		world.finish_gather_order(palmyran_worker, "reseed_verified")
		world.worker_role_system.apply(palmyran_worker, world.worker_role_system.profile_for_resource(palmyran_worker, palmyran))
		advance(5)
		near(drain(palmyran, palmyran_worker), 3.0, "reseeded Palmyran field keeps its original growth rate")

	# Old checkpoints knew only the total. Preserve it and allow one mature
	# buffer before normal production continues.
	for row in checkpoint.world.buildings:
		if int(row.id) == farm_id:
			row.erase("farm_ripe_food")
			row.erase("farm_growth_time")
	if Checkpoint.restore(checkpoint, world, controller):
		palmyran = world.find_building(farm_id)
		palmyran_worker = world.find_unit(worker_id)
		world.deposit_carried_resources(palmyran_worker)
		near(drain(palmyran, palmyran_worker), 15.0, "older partially harvested farm starts with one mature buffer")
	else:
		failures.append("Older farm checkpoint failed to restore")
	verify_harvesting_orders()
	for message in failures: push_error(message)
	if failures.is_empty(): print("Farm food growth, Palmyran bonus, Domestication, reseed and checkpoints passed")
	quit(0 if failures.is_empty() else 1)


func setup_match() -> void:
	world = World.new(Vector2i(64, 64))
	world.navigation_grid.configure_terrain(func(_cell): return "grass")
	world.set_gamespec(catalog.gamespec_data)
	world.set_object_catalog(catalog.object_catalog_data)
	world.set_runtime_catalog(catalog.runtime_catalog_data)
	world.set_team_civilization(1, 13)
	world.set_team_civilization(2, 15)
	for team in [1, 2]:
		world.set_resource_amount(team, 0, 1000)
		world.set_resource_amount(team, 1, 1000)
		world.grant_technology(team, 101)
		world.add_building(790 + team, "town_center", Vector2(9 + (team - 1) * 20, 7), team)
		world.add_building(800 + team, "market", Vector2(16 + (team - 1) * 20, 6), team)
	controller = Controller.new(world)


func farmer(team: int, farm: Dictionary) -> Dictionary:
	var worker: Dictionary = world.add_unit(team, "villager", Vector2(farm.pos) + Vector2(-1, 0), false)
	world.worker_role_system.apply(worker, world.worker_role_system.profile_for_resource(worker, farm))
	near(worker.gather_interval, 1.0 / 0.45, "Farmer 259 keeps its own harvesting rate")
	return worker


func drain(farm: Dictionary, worker: Dictionary) -> float:
	var collected := 0.0
	for attempt in 17:
		if float(worker.carried_amount) >= float(worker.carry_capacity) - 0.00001:
			world.deposit_carried_resources(worker)
		var amount: float = world.gather(farm.id, worker)
		collected += amount
		if amount <= 0.00001: break
	world.deposit_carried_resources(worker)
	return collected


func advance(seconds: float) -> void:
	world.advance(seconds, 1, 2)


func verify_harvesting_orders() -> void:
	setup_match()
	var delivered: Array[int] = []
	for team in [1, 2]:
		var farm: Dictionary = world.add_building(820 + team, "farm", Vector2(9 + (team - 1) * 20, 12), team)
		var worker := farmer(team, farm)
		world.assign_command_gather([worker], farm.id)
	for tick in 2400:
		world.advance(0.05, 1, 2)
	for team in [1, 2]:
		delivered.append(int(world.get_resource_amount(team, 0)) - 1000)
	if delivered[0] <= 0 or delivered[1] <= 0:
		failures.append("Farmers failed to harvest, return and deposit food: %s" % [delivered])
	var roman: Dictionary = world.find_building(821)
	var palmyran: Dictionary = world.find_building(822)
	if float(roman.amount) <= float(palmyran.amount):
		failures.append("Equivalent harvest orders failed to collect more Palmyran food (%s, %s remaining)" % [roman.amount, palmyran.amount])


func near(actual: float, expected: float, context: String) -> void:
	if absf(actual - expected) > 0.0001:
		failures.append("%s: expected %s, got %s" % [context, expected, actual])
