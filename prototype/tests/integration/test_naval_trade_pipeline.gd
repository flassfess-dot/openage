extends SceneTree

const Commands := preload("res://scripts/commands.gd")
const ContextResolver := preload("res://scripts/context_resolver.gd")
const GameController := preload("res://scripts/game_controller.gd")
const ResourceCatalog := preload("res://scripts/resource_catalog.gd")
const SimulationSnapshot := preload("res://scripts/simulation_snapshot.gd")
const SimulationWorld := preload("res://scripts/simulation_world.gd")
const TradeProfitPolicy := preload("res://scripts/trade_profit_policy.gd")
const Checkpoint := preload("res://scripts/game_checkpoint.gd")
const PresentationProjection := preload("res://scripts/simulation_presentation_projection.gd")

var failures: Array[String] = []


func _initialize() -> void:
	var catalog = ResourceCatalog.new()
	catalog.load()
	verify_source_driven_trade_cycle(catalog)
	verify_shared_pool_waiting(catalog)
	verify_trade_profits(catalog)
	verify_return_dock_changes(catalog)
	if failures.is_empty():
		print("I12-019D naval trade pipeline tests passed")
		quit(0)
		return
	for failure in failures:
		push_error(failure)
	quit(1)


func verify_source_driven_trade_cycle(catalog) -> void:
	var fixture := trade_fixture(catalog, 22.5)
	var world = fixture["world"]
	var trader: Dictionary = fixture["trader"]
	var target: Dictionary = fixture["target"]
	var close_home: Dictionary = fixture["close_home"]
	var controller = GameController.new(world)
	var trade: Dictionary = trader.get("components", {}).get("trade", {})
	assert_true(bool(trade.get("enabled", false)), "source command 111 enables Trade Boat trade component")
	assert_equal(trade.get("target_building_source_id"), 45, "trade target comes from source Dock object 45")
	assert_equal(trade.get("source_input_resource_id"), 9, "source TRADE_GOODS resource ID remains evidence")
	assert_equal(trade.get("transaction_amount"), 20, "source capacity produces the original 20-resource transaction")
	assert_equal(ContextResolver.resolve([trader], target, Vector2.ZERO, 1), {"type": "trade", "target_id": int(target["id"])}, "foreign explored Dock resolves through contextual trade command")

	var choose = Commands.SetTradeResourceCommand.new(0, [int(trader["id"])], 2)
	controller.enqueue_command(choose, true, 1)
	controller.process_commands()
	assert_true(bool(controller.get_command_result(choose.sequence_id).get("accepted", false)), "trade resource selection crosses common command boundary")
	assert_equal(trade.get("selected_input_resource_type_id"), 2, "Trade Boat stores selected stone input")

	world.set_trade_resource([trader], 1)
	world.trade_system.set_trade_goods(2, 20.0)
	world.set_resource_amount(1, 1, 100)
	world.set_resource_amount(1, 3, 0)
	var target_resources_before := resource_vector(world, 2)
	var route = Commands.TradeCommand.new(0, [int(trader["id"])], int(target["id"]))
	controller.enqueue_command(route, true, 1)
	controller.process_commands()
	assert_true(bool(controller.get_command_result(route.sequence_id).get("accepted", false)), "TradeCommand crosses the common command boundary")
	assert_equal(trade.get("home_dock_id"), int(close_home["id"]), "route deterministically chooses own Dock nearest to foreign target")
	advance_until(world, func(): return int(trade.get("trip_count", 0)) >= 1, 2200)
	assert_equal(trade.get("trip_count"), 1, "Trade Boat completes target and return legs")
	assert_equal(world.get_resource_amount(1, 1), 80, "one voyage spends exactly 20 selected resources")
	assert_equal(world.get_resource_amount(1, 3), 7, "13-tile route deposits the original minimum of seven gold")
	assert_equal(resource_vector(world, 2), target_resources_before, "trade never mutates target player's ordinary stockpile")
	assert_equal(trade.get("cargo_gold"), 0, "gold cargo clears exactly at home Dock")
	assert_equal(trade.get("stage"), "to_target", "successful route repeats like RoR")
	var canonical: Dictionary = SimulationSnapshot.canonical(world, 0, controller)
	assert_true(canonical.get("world", {}).get("trade", {}).has("pools"), "canonical state includes deterministic shared trade-goods pools")
	var own_view := presentation_entity(SimulationSnapshot.presentation(world, 0, 1), int(trader["id"]))
	var enemy_view := presentation_entity(SimulationSnapshot.presentation(world, 0, 2), int(trader["id"]))
	var dock_view := presentation_entity(SimulationSnapshot.presentation(world, 0, 1), int(close_home["id"]))
	assert_equal(dock_view.get("target_domains"), ["land", "water"], "Dock presentation exposes source-derived mixed combat reachability to legal-knowledge AI")
	assert_true(own_view.get("components", {}).get("trade", {}).has("target_dock_id"), "owner presentation exposes route state")
	if not enemy_view.is_empty():
		assert_true(not enemy_view.get("components", {}).get("trade", {}).has("cargo_gold"), "enemy presentation does not leak trade cargo")


func verify_shared_pool_waiting(catalog) -> void:
	var fixture := trade_fixture(catalog, 13.5)
	var world = fixture["world"]
	var trader: Dictionary = fixture["trader"]
	var target: Dictionary = fixture["target"]
	var trade: Dictionary = trader["components"]["trade"]
	world.set_resource_amount(1, 1, 100)
	world.trade_system.set_trade_goods(2, 0.0, 100.0, 1.0)
	assert_equal(world.assign_command_trade([trader], target), "", "valid route starts with an empty target trade-goods pool")
	advance_until(world, func(): return String(trade.get("stage", "")) == "waiting_goods", 250)
	assert_equal(trade.get("stage"), "waiting_goods", "trader waits at foreign Dock while shared goods are unavailable (pos=%s approach=%s destination=%s path=%s reason=%s goods=%s)" % [trader.get("pos"), trade.get("approach_position"), trader.get("destination"), trader.get("path_status"), trader.get("diagnostic_reason"), world.get_trade_goods(2)])
	assert_equal(world.get_resource_amount(1, 1), 100, "waiting does not spend selected resource early")
	advance_until(world, func(): return int(trade.get("cargo_gold", 0)) > 0, 500)
	assert_true(int(trade.get("cargo_gold", 0)) > 0, "shared target-player goods recover and release the waiting trader")
	assert_equal(world.get_resource_amount(1, 1), 80, "resource is spent only when a full 20-good batch loads")


func verify_trade_profits(catalog) -> void:
	assert_equal(TradeProfitPolicy.metadata().get("calibration_status"), "executable_formula", "formula has executable evidence")
	# Expected float32 cargo for 20 goods, from the RoR 1.1 trade action.
	for sample in [[13, 7.0, 7.0], [35, 7.0, 8.61809063], [50, 8.79396915, 17.58793831],
			[100, 35.1758766, 70.3517532], [150, 75.0, 75.0]]:
		var distance := int(sample[0])
		for mode in [[13, false], [15, false], [15, true]]:
			var owner := int(mode[0])
			var full_tree := bool(mode[1])
			var expected := float(sample[2] if owner == 15 else sample[1])
			var fixture := trade_fixture(catalog, 9.5 + distance, owner, full_tree)
			var world = fixture.world
			var trade: Dictionary = fixture.trader.components.trade
			var context := "%d tiles, civilization %d, full tree %s" % [distance, owner, full_tree]
			assert_equal(trade.profit_policy, TradeProfitPolicy.POLICY_ID, "%s uses the catalog's current policy" % context)
			# The ordinary trader goes to a Palmyran port; the two Palmyran
			# traders visit a Roman port. Only the ship owner's identity matters.
			world.set_resource_amount(1, 2, 100)
			world.set_resource_amount(1, 3, 0)
			world.set_trade_resource([fixture.trader], 2)
			world.trade_system.set_trade_goods(2, 40.0, 40.0, 0.0)
			var target_stocks := resource_vector(world, 2)
			var route: String = world.assign_command_trade([fixture.trader], fixture.target)
			assert_equal(route, "", "%s accepts the route" % context)
			if route != "":
				continue
			var trips := 2 if distance == 50 else 1
			for trip in range(1, trips + 1):
				sail_until(fixture, "to_home", distance)
				assert_equal(trade.stage, "to_home", "%s loaded at the foreign port" % context)
				assert_equal(trade.cargo_goods, 20, "%s loads twenty goods" % context)
				assert_close(trade.cargo_gold, expected, "%s cargo" % context)
				assert_equal(world.get_resource_amount(1, 2), 100 - 20 * trip, "%s pays twenty stone per departure" % context)
				assert_equal(world.trade_system.trade_goods(2), 40.0 - 20.0 * trip, "%s consumes the foreign goods pool" % context)
				assert_close(world.resource_stockpiles_by_team[1][3], expected * (trip - 1), "%s earns gold only on returning" % context)
				if distance == 50 and trip == 1:
					world.grant_technology(1, 101)
					world.grant_technology(1, 102)
					var order: Variant = world.enqueue_research(fixture.close_home.id, 1, 6)
					assert_true(order != null, "%s pays for Merchant Ship" % context)
					if order != null:
						world.update_production(60.0)
						assert_equal(fixture.trader.source_unit_id, 16, "%s existing loaded ship upgrades" % context)
						assert_close(trade.cargo_gold, expected, "%s Merchant Ship retains its fractional cargo" % context)
				sail_until(fixture, "to_target", distance)
				assert_equal(trade.trip_count, trip, "%s reaches its home dock" % context)
				assert_close(world.resource_stockpiles_by_team[1][3], expected * trip, "%s exact gold deposited" % context)
				assert_equal(trade.cargo_gold, 0, "%s unloads its entire cargo" % context)
				assert_equal(resource_vector(world, 2), target_stocks, "%s keeps foreign ordinary resources intact" % context)


func sail_until(fixture: Dictionary, stage: String, distance: int) -> void:
	# Advance the normal trade order and its movement along the generated water
	# path. The full controller loop is also exercised by the short-route test.
	var trade: Dictionary = fixture.trader.components.trade
	for tick in range(80 + distance * 10):
		if trade.stage == stage:
			return
		fixture.world.trade_system.advance_unit(fixture.trader, 0.25)


func verify_return_dock_changes(catalog) -> void:
	# Cargo is purchased 50 tiles from the initial home dock. Its replacement
	# is 100 tiles from the same purchase point, even when the new route points
	# to a different foreign dock only five tiles away from the replacement.
	for example in [[13, false, false], [15, false, false], [15, true, false], [15, false, true]]:
		var owner := int(example[0])
		var change_route := bool(example[1])
		var legacy := bool(example[2])
		var fixture := trade_fixture(catalog, 109.5, owner)
		var world = fixture.world
		var original_home: Dictionary = world.add_building(1503, "dock", Vector2(5.5, 59.5), 1)
		var next_target: Dictionary = world.add_building(1504, "dock", Vector2(5.5, 15.5), 2)
		if change_route:
			world.add_unit(1, "scout", Vector2(9.5, 15.5), false)
			world.update_fog_of_war()
		var original_quote := 17.58793831 if owner == 15 else 8.79396915
		var new_quote := 70.3517532 if owner == 15 else 35.1758766
		var expected := original_quote if legacy else new_quote
		var context := "owner %d, redirected %s, legacy %s" % [owner, change_route, legacy]
		world.set_resource_amount(1, 3, 0)
		world.trade_system.set_trade_goods(2, 20.0, 20.0, 0.0)
		assert_equal(world.assign_command_trade([fixture.trader], fixture.target), "", "%s initial route" % context)
		sail_until(fixture, "to_home", 100)
		var trade: Dictionary = fixture.trader.components.trade
		assert_equal(trade.home_dock_id, original_home.id, "%s initial home" % context)
		assert_close(trade.cargo_gold, original_quote, "%s quote at purchase" % context)
		assert_equal(PresentationProjection._presentation_entity(fixture.trader, 1).components.trade.purchase_position,
			fixture.target.pos, "%s owner can inspect the loaded cargo" % context)
		assert_true(not PresentationProjection._presentation_entity(fixture.trader, 2).components.trade.has("purchase_position"),
			"%s foreign observer cannot inspect the purchase dock" % context)
		for i in range(10):
			world.trade_system.advance_unit(fixture.trader, 0.25)
		var controller = GameController.new(world)
		var save := Checkpoint.capture(world, controller, {}, {})
		if legacy:
			for unit in save.world.units:
				if unit.id == fixture.trader.id:
					unit.components.trade.erase("purchase_position")
		if not Checkpoint.restore(Checkpoint.unpack(Checkpoint.pack(save)), world, controller):
			failures.append("%s in-flight checkpoint restore failed" % context)
			continue
		fixture.trader = world.find_unit(fixture.trader.id)
		trade = fixture.trader.components.trade
		if not legacy:
			assert_equal(trade.get("purchase_position"), fixture.target.pos, "%s purchase point survives restore" % context)
		if change_route:
			assert_equal(world.assign_command_trade([fixture.trader], world.find_building(next_target.id)), "", "%s new route while carrying goods" % context)
		else:
			world.begin_building_destruction(world.find_building(original_home.id))
		world.begin_building_destruction(world.find_building(fixture.target.id))
		world.trade_system.advance_unit(fixture.trader, 0.25)
		assert_equal(trade.home_dock_id, fixture.close_home.id, "%s selects the replacement dock" % context)
		assert_close(trade.cargo_gold, expected, "%s updated cargo estimate" % context)
		var replacement_approach: Vector2 = trade.approach_position
		assert_true(replacement_approach.distance_to(fixture.close_home.pos) < 4.0, "%s steers to the actual receiving dock" % context)
		assert_equal(world.get_resource_amount(1, 3), 0, "%s gold stays on board in transit" % context)
		sail_until(fixture, "to_target" if change_route else "idle", 100)
		assert_equal(trade.trip_count, 1, "%s delivery after destruction of the purchase dock" % context)
		assert_true(Vector2(fixture.trader.pos).distance_to(replacement_approach) <= 0.12, "%s arrived before crediting gold" % context)
		assert_close(world.resource_stockpiles_by_team[1][3], expected, "%s delivered gold" % context)
		assert_equal(world.get_resource_amount(1, 1), 980, "%s pays for the goods only once" % context)
		assert_true(not trade.has("purchase_position"), "%s unloads the purchase record" % context)


func trade_fixture(catalog, target_y: float, owner: int = 13, full_tree: bool = false) -> Dictionary:
	var world = configured_world(catalog, maxi(28, ceili(target_y) + 6), owner, full_tree)
	var far_home: Dictionary = world.add_building(1500, "dock", Vector2(5.5, 4.5), 1)
	var close_home: Dictionary = world.add_building(1501, "dock", Vector2(5.5, 9.5), 1)
	var target: Dictionary = world.add_building(1502, "dock", Vector2(5.5, target_y), 2)
	var trader: Dictionary = world.add_unit(1, "trade_boat", Vector2(5.5, target_y + 2.5), false)
	world.update_fog_of_war()
	trader["pos"] = Vector2(5.5, 18.5 if target_y < 16.0 else 6.5)
	world.sync_all_components()
	world.rebuild_spatial_index()
	world.update_fog_of_war()
	return {"world": world, "far_home": far_home, "close_home": close_home, "target": target, "trader": trader}


func configured_world(catalog, height: int, owner: int, full_tree: bool):
	var world = SimulationWorld.new(Vector2i(28, height))
	world.full_tech_tree_enabled = full_tree
	world.set_gamespec(catalog.gamespec_data)
	world.set_object_catalog(catalog.object_catalog_data)
	world.set_graphics_catalog(catalog.graphics_catalog_data)
	world.set_runtime_catalog(catalog.runtime_catalog_data)
	world.set_terrain_catalog(catalog.terrain_catalog_data)
	var terrain_ids: Array[int] = []
	for y in range(height):
		for x in range(28):
			terrain_ids.append(1 if x <= 6 else 2 if x == 7 else 0)
	var vertex_levels: Array[int] = []
	vertex_levels.resize(29 * (height + 1))
	vertex_levels.fill(0)
	world.configure_map_data({"terrain_ids": terrain_ids, "vertex_levels": vertex_levels})
	world.set_team_civilization(1, owner)
	world.set_team_civilization(2, 15 if owner != 15 else 13)
	for team in [1, 2]:
		world.set_population_cap(team, 100)
		world.set_population_housing(team, 100)
		for resource_type in range(4):
			world.set_resource_amount(team, resource_type, 1000)
	return world


func advance_until(world, condition: Callable, maximum_ticks: int) -> void:
	for unused in range(maximum_ticks):
		world.advance(0.05, 1, 2)
		if condition.call():
			return


func resource_vector(world, team: int) -> Array[int]:
	return [world.get_resource_amount(team, 0), world.get_resource_amount(team, 1), world.get_resource_amount(team, 2), world.get_resource_amount(team, 3)]


func presentation_entity(snapshot: Dictionary, entity_id: int) -> Dictionary:
	for collection_name in ["units", "buildings", "resources"]:
		for entity_value in snapshot.get(collection_name, []):
			var entity: Dictionary = entity_value
			if int(entity.get("id", -1)) == entity_id:
				return entity
	return {}


func assert_true(value: bool, context: String) -> void:
	if not value:
		failures.append("%s: expected true" % context)


func assert_close(actual: float, expected: float, context: String) -> void:
	if absf(actual - expected) > 0.000001:
		failures.append("%s: expected %.8f, got %.8f" % [context, expected, actual])


func assert_equal(actual: Variant, expected: Variant, context: String) -> void:
	if actual != expected:
		failures.append("%s: expected %s, got %s" % [context, expected, actual])
