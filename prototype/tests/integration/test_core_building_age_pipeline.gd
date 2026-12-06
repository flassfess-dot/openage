extends SceneTree

const AiEconomicPlanner := preload("res://scripts/ai_economic_planner.gd")
const Checkpoint := preload("res://scripts/game_checkpoint.gd")
const Commands := preload("res://scripts/commands.gd")
const GameController := preload("res://scripts/game_controller.gd")
const ResourceCatalog := preload("res://scripts/resource_catalog.gd")
const SimulationSnapshot := preload("res://scripts/simulation_snapshot.gd")
const SimulationWorld := preload("res://scripts/simulation_world.gd")

var failures: Array[String] = []


func _initialize() -> void:
	var catalog = ResourceCatalog.new()
	catalog.load()
	verify_source_contracts_and_age_replacements(catalog)
	verify_completed_age_effects(catalog)
	verify_government_center_pipeline(catalog)
	if failures.is_empty():
		print("I12-015 core building age and Government Center pipeline tests passed")
		quit(0)
		return
	for failure in failures:
		push_error(failure)
	quit(1)


func verify_source_contracts_and_age_replacements(catalog) -> void:
	var world = configured_world(catalog)
	for resource_type in range(4):
		world.set_resource_amount(1, resource_type, 10000)
	world.set_population_cap(1, 50)
	world.set_population_housing(1, 50)

	assert_building_contract(world, "house", 70, 75.0, 20, 817, 86, 491, {1: 26})
	assert_building_contract(world, "barracks", 12, 350.0, 30, 13, 82, 492, {1: 106})
	assert_building_contract(world, "storage_pit", 103, 350.0, 30, 515, 82, 492, {1: 102})
	assert_building_contract(world, "town_center", 109, 600.0, 60, 598, 82, 492, {1: 170})

	var town_center: Dictionary = world.add_building(1100, "town_center", Vector2(6.0, 6.0), 1)
	var house: Dictionary = world.add_building(1101, "house", Vector2(14.0, 6.0), 1)
	var barracks: Dictionary = world.add_building(1102, "barracks", Vector2(6.0, 14.0), 1)
	var storage: Dictionary = world.add_building(1103, "storage_pit", Vector2(14.0, 14.0), 1)
	var worker: Dictionary = world.add_unit(1, "villager", Vector2(25.0, 25.0), false)
	var berries: Dictionary = world.add_resource("berries", Vector2(27.0, 25.0), 80)
	world.assign_command_gather([worker], int(berries["id"]))
	var worker_resource_id := int(worker.get("resource_id", -1))
	var housing_before: int = world.economy_system.get_population_housing(1)
	var town_center_id := int(town_center["id"])
	var house_id := int(house["id"])
	var barracks_id := int(barracks["id"])
	var storage_id := int(storage["id"])
	var rally_point := Vector2(22.0, 9.0)
	assert_true(world.set_rally_point(town_center_id, rally_point), "Town Center accepts a rally point before age replacement")
	var queued_villager: Variant = world.enqueue_unit_production(town_center_id, 1, "villager")
	assert_true(queued_villager != null, "Town Center accepts a normal production order before age replacement")
	var queued_order_id := int(queued_villager.get("id", -1)) if queued_villager != null else -1
	house["hp"] = 37.5
	house.get("components", {}).get("health", {})["current"] = 37.5
	var stone_center_projection: Dictionary = world.compact_render_projection(town_center)
	assert_equal(stone_center_projection.get("presentation_facing"), 1, "Stone Age applies the original Town Center graphic facet")

	world.grant_technology(1, 101)
	assert_equal(town_center.get("presentation_facing"), 2, "Roman Tool Age Town Center selects its Tool/RoR source facet")
	var tool_center_projection: Dictionary = world.compact_render_projection(town_center)
	assert_equal(tool_center_projection.get("presentation_facing"), 2, "render projection refreshes the Town Center Tool Age facet")
	assert_equal(tool_center_projection.get("source_unit_id"), 109, "render projection retains the Tool Age Town Center source identity")
	assert_equal(house.get("source_unit_id"), 154, "Tool Age replaces existing House 70 with source 154")
	assert_true(catalog.building_frame_info(house).get("composite_parts", []).all(func(part): return int(part.get("source_direction", -1)) == 0), "Tool Age House selects the first architecture-age facet")
	assert_equal(house.get("id"), house_id, "House replacement preserves entity ID")
	assert_float(float(house.get("hp", 0.0)), 37.5, "House replacement preserves health percentage")
	assert_equal(house.get("population_support"), 4, "House replacement preserves population support component")
	assert_equal(world.economy_system.get_population_housing(1), housing_before, "House replacement does not duplicate housing")
	var house_frame: Dictionary = catalog.building_frame_info(house)
	assert_equal(house_frame.get("graphic_id"), 869, "Tool Age House resolves Roman source graphic 869")
	assert_true(house_frame.get("composite_parts", []).any(func(part): return int(part.get("graphic_id", -1)) == 868 and String(part.get("asset_name", "")) == "graphic_868_p1"), "Tool Age House renders the available Roman composite base")
	var enemy_house: Dictionary = world.add_building(1105, "house", Vector2(32.0, 6.0), 2)
	world.grant_technology(2, 101)
	assert_true(catalog.building_frame_info(enemy_house).get("composite_parts", []).any(func(part): return String(part.get("asset_name", "")) == "graphic_868_p2"), "Tool Age House resolves player-two palette")

	world.grant_technology(1, 102)
	assert_equal(house.get("presentation_facing"), 1, "Bronze Age updates the existing House to its Bronze facet")
	assert_equal(town_center.get("source_unit_id"), 71, "Bronze Age replaces existing Town Center 109 with source 71")
	assert_equal(barracks.get("source_unit_id"), 132, "Bronze Age replaces existing Barracks 12 with source 132")
	assert_equal(storage.get("source_unit_id"), 105, "Bronze Age replaces existing Storage Pit 103 with source 105")
	assert_equal(town_center.get("id"), town_center_id, "Town Center replacement preserves entity ID")
	assert_equal(barracks.get("id"), barracks_id, "Barracks replacement preserves entity ID")
	assert_equal(storage.get("id"), storage_id, "Storage Pit replacement preserves entity ID")
	assert_equal(town_center.get("rally_point"), rally_point, "Town Center replacement preserves rally point")
	assert_true(town_center.get("production_queue", []).any(func(order): return int(order.get("id", -1)) == queued_order_id), "Town Center replacement preserves active production queue")
	assert_equal(worker.get("task"), "gather", "age replacements preserve unrelated worker orders")
	assert_equal(worker.get("resource_id"), worker_resource_id, "age replacements preserve worker targets")
	assert_true(world.dropoff_accepts_resource(storage, 1), "upgraded Storage Pit retains wood drop-site policy")
	assert_true(world.dropoff_accepts_resource(storage, 2), "upgraded Storage Pit retains stone drop-site policy")
	assert_true(world.dropoff_accepts_resource(storage, 3), "upgraded Storage Pit retains gold drop-site policy")
	assert_equal(catalog.building_frame_info(town_center).get("asset_name"), "graphic_885_p1", "Bronze Age Town Center resolves Roman graphic")
	assert_equal(catalog.building_frame_info(barracks).get("asset_name"), "graphic_857_p1", "Bronze Age Barracks resolves Roman graphic")
	assert_equal(catalog.building_frame_info(storage).get("asset_name"), "graphic_879_p1", "Bronze Age Storage Pit resolves Roman graphic")

	var future_house: Dictionary = world.add_building(1106, "house", Vector2(32.0, 14.0), 1)
	var future_barracks: Dictionary = world.add_building(1107, "barracks", Vector2(6.0, 32.0), 1)
	var future_storage: Dictionary = world.add_building(1108, "storage_pit", Vector2(14.0, 32.0), 1)
	var future_town_center: Dictionary = world.add_building(1109, "town_center", Vector2(32.0, 32.0), 1)
	assert_equal(future_house.get("source_unit_id"), 154, "future House inherits Tool Age source replacement")
	assert_equal(future_barracks.get("source_unit_id"), 132, "future Barracks inherits Bronze Age source replacement")
	assert_equal(future_storage.get("source_unit_id"), 105, "future Storage Pit inherits Bronze Age source replacement")
	assert_equal(future_town_center.get("source_unit_id"), 71, "future Town Center inherits Bronze Age source replacement")
	var canonical: Dictionary = SimulationSnapshot.canonical(world, 12)
	assert_equal(canonical_source_id(canonical, town_center_id), 71, "canonical snapshot records upgraded Town Center identity")
	assert_equal(canonical_source_id(canonical, house_id), 154, "canonical snapshot records upgraded House identity")
	assert_equal(canonical_source_id(canonical, barracks_id), 132, "canonical snapshot records upgraded Barracks identity")
	assert_equal(canonical_source_id(canonical, storage_id), 105, "canonical snapshot records upgraded Storage Pit identity")


func verify_completed_age_effects(catalog) -> void:
	var world = configured_world(catalog)
	for resource in range(4):
		world.set_resource_amount(1, resource, 10000)
	# Preplaced buildings provide the age prerequisites. Each age still has to
	# complete in the Town Center before its replacements and unlocks take effect.
	var structures := {}
	var kinds := ["town_center", "house", "granary", "storage_pit", "barracks", "dock", "stable",
		"market", "archery_range", "temple", "government_center"]
	for i in kinds.size():
		structures[kinds[i]] = world.add_building(1300 + i, kinds[i], Vector2(3 + 6 * (i % 6), 3 + 6 * floori(i / 6.0)), 1)
	var scout: Dictionary = world.add_unit(1, "scout", Vector2(16.5, 38.5), false)
	var rival: Dictionary = world.add_unit(2, "scout", Vector2(4.5, 21.5), false)
	var worker: Dictionary = world.add_unit(1, "villager", Vector2(3, 14), false)
	var visible_range := float(scout.components.vision.range)
	var rival_range := float(rival.components.vision.range)
	var unlocks := {101: [17, 19, 84, 87, 101, 347], 102: [0, 37, 49, 82, 104], 103: [276]}
	var center_icons := {100: 34, 101: 35, 102: 36, 103: 38}
	assert_equal(world._build_option(1, "town_center").get("icon_id"), center_icons[100], "Stone Age Town Center icon")
	for age in [101, 102, 103]:
		var before := int(world.get_current_age(1))
		var next_visible_cell: Vector2 = scout.pos + Vector2(visible_range + 2.0, 0)
		world.update_fog_of_war()
		assert_equal(world.get_fog_state_at(1, next_visible_cell), 0, "age %d scout sight starts short of the target cell" % age)
		for object_id in unlocks[age]:
			assert_true(not world.is_object_available(1, object_id), "object %d waits for age %d" % [object_id, age])
		var order: Variant = world.enqueue_research(1300, 1, age)
		assert_true(order != null, "age %d enters the Town Center queue" % age)
		if order == null:
			return
		world.update_production(float(order.duration) - 1.0)
		assert_equal(world.get_current_age(1), before, "the age waits until completion")
		world.update_production(1.0)
		assert_equal(world.get_current_age(1), age, "age %d completes" % age)
		assert_equal(world._build_option(1, "town_center").get("icon_id"), center_icons[age], "age %d Town Center icon" % age)
		assert_equal(world.get_resource_amount(1, 6), age - 99, "DAT current-age resource")
		assert_equal(world.get_resource_amount(1, 30), (age - 99) * 8, "DAT age building-limit counter")
		for object_id in unlocks[age]:
			assert_true(world.is_object_available(1, object_id), "age %d unlocks original object %d" % [age, object_id])
		visible_range += 2.0
		assert_float(scout.components.vision.range, visible_range, "age %d expands existing Scout sight" % age)
		var new_scout: Dictionary = world.add_unit(1, "scout", Vector2(4.5, 21.5), false)
		assert_float(new_scout.components.vision.range, visible_range, "age %d expands new Scout sight" % age)
		world.update_fog_of_war()
		assert_equal(world.get_fog_state_at(1, next_visible_cell), 2, "age %d reveals the outer ring of terrain" % age)
		assert_float(rival.components.vision.range, rival_range, "other players keep their original sight")
		assert_equal(world.get_current_age(2), 100, "other players remain in their own age")
		match age:
			101:
				assert_equal(structures.house.source_unit_id, 154, "Tool Age replaces Stone Age houses")
				assert_equal(structures.town_center.presentation_facing, 2, "Tool Age applies the Town Center graphic facet")
			102:
				var source_ids := {"dock": 133, "market": 116, "town_center": 71, "barracks": 132, "storage_pit": 105, "stable": 86}
				for kind in source_ids:
					assert_equal(structures[kind].source_unit_id, source_ids[kind], "Bronze Age replaces %s" % kind)
				assert_equal(structures.town_center.presentation_facing, 0, "Bronze Town Center uses the replacement master graphic")
				var new_center: Dictionary = world.add_building(1350, "town_center", Vector2(30, 15), 1)
				assert_equal(new_center.presentation_facing, 0, "new Bronze Town Center uses the same graphic")
				verify_legacy_bronze_center(world, catalog)
				assert_equal(structures.house.presentation_facing, 1, "Bronze Age applies the house graphic facet")
			103:
				for kind in ["temple", "archery_range", "government_center", "dock", "market", "storage_pit", "barracks", "granary", "town_center", "house"]:
					var facet := 2 if kind in ["town_center", "house"] else 1
					assert_equal(world.compact_render_projection(structures[kind]).get("presentation_facing"), facet, "Iron Age displays the %s graphic facet" % kind)
				assert_equal(worker.source_unit_id, 293, "Iron Age updates the existing villager record")
				var new_worker: Dictionary = world.add_unit(1, "villager", Vector2(5, 15), false)
				assert_equal(new_worker.source_unit_id, 293, "Iron Age updates new villagers")


func verify_legacy_bronze_center(world, catalog) -> void:
	var checkpoint := Checkpoint.capture(world, GameController.new(world), {}, {})
	for building in checkpoint.world.buildings:
		if building.kind == "town_center":
			building.presentation_facing = 2
			building.graphic_angle_count = 2
	for id in [6, 30]:
		checkpoint.systems.economy_system.resource_stockpiles_by_team[1].erase(id)
		checkpoint.systems.technology_system.team_states[1].rule_resources[id] = 0.0
	var restored = configured_world(catalog)
	assert_true(Checkpoint.restore(checkpoint, restored, GameController.new(restored)), "old Bronze Age checkpoint loads")
	assert_equal(restored.get_resource_amount(1, 6), 3, "old save restores Bronze Age resource")
	assert_equal(restored.get_resource_amount(1, 30), 24, "old save restores accumulated age counter")
	for building in restored.buildings:
		if building.kind == "town_center":
			assert_equal(building.presentation_facing, 0, "restored Bronze Town Center uses its correct graphic")


func verify_government_center_pipeline(catalog) -> void:
	var world = configured_world(catalog)
	for resource_type in range(4):
		world.set_resource_amount(1, resource_type, 10000)
	world.set_population_cap(1, 50)
	world.set_population_housing(1, 50)
	world.add_building(1200, "town_center", Vector2(5.0, 5.0), 1)
	world.add_building(1201, "granary", Vector2(5.0, 13.0), 1)
	var worker: Dictionary = world.add_unit(1, "villager", Vector2(23.0, 19.0), false)
	var distant_enemy: Dictionary = world.add_unit(2, "clubman", Vector2(44.0, 44.0), false)
	distant_enemy["stance"] = "passive"
	var controller = GameController.new(world)
	controller.set_speed_multiplier(1.0)
	var government_position := Vector2(20.0, 20.0)

	var runtime: Dictionary = catalog.runtime_catalog_data.get("archetypes", {}).get("government_center", {}).get("runtime", {})
	assert_equal(runtime.get("required_technology_id"), 93, "Government Center uses original Bronze Age plus Market connector 93")
	assert_true(not world.is_object_available(1, 82), "Government Center begins unavailable")
	var locked_command = Commands.BuildCommand.new(0, [int(worker["id"])], "government_center", government_position)
	controller.enqueue_command(locked_command, true, 1)
	controller.process_commands()
	assert_equal(controller.get_command_result(locked_command.sequence_id).get("reason"), "building_unavailable", "normal BuildCommand rejects Government Center before its connector")

	world.grant_technology(1, 101)
	assert_true(world.get_researched_technologies(1).has(94), "Tool Age and Granary resolve Market connector 94")
	var market: Dictionary = world.add_building(1202, "market", Vector2(13.0, 5.0), 1)
	assert_true(world.get_researched_technologies(1).has(26), "completed Market supplies Government Center prerequisite 26")
	world.grant_technology(1, 102)
	assert_true(world.get_researched_technologies(1).has(93), "Bronze Age and Market resolve Government Center connector 93")
	assert_true(world.is_object_available(1, 82), "Government Center becomes available through original object-enable effect")
	var source: Dictionary = world.object_record_by_id(82, 1)
	assert_equal(source.get("health"), 350.0, "Government Center uses original 350 hit points")
	assert_equal(source.get("production", {}).get("creation_time"), 60, "Government Center uses original 60 second construction time")
	assert_equal(source.get("graphics", {}).get("idle"), 861, "Government Center uses Roman expansion graphic 861")
	assert_equal(source.get("production", {}).get("research_id"), 33, "Government Center keeps original completion technology 33")
	assert_equal(world.building_cost("government_center", 1), {1: 149}, "Roman building discount applies to Government Center 175 wood cost")

	var wood_before: int = world.get_resource_amount(1, 1)
	var build_command = Commands.BuildCommand.new(controller.tick_index, [int(worker["id"])], "government_center", government_position)
	controller.enqueue_command(build_command, true, 1)
	controller.process_commands()
	assert_true(bool(controller.get_command_result(build_command.sequence_id).get("accepted", false)), "normal BuildCommand places Government Center")
	var candidates: Array = world.get_buildings().filter(func(building): return String(building.get("kind", "")) == "government_center")
	assert_equal(candidates.size(), 1, "one Government Center foundation is created")
	if candidates.is_empty():
		return
	var government: Dictionary = candidates[0]
	assert_equal(world.get_resource_amount(1, 1), wood_before - 149, "Government Center reserves discounted Roman wood cost")
	assert_equal(government.get("state"), "foundation", "Government Center begins as ordinary foundation")
	assert_equal(catalog.building_frame_info(government).get("graphic_id"), 82, "Government Center construction uses original 3x3 construction graphic")
	advance_until(controller, func(): return String(government.get("state", "")) == "complete", 2600)
	assert_equal(government.get("state"), "complete", "Government Center completes through ordinary worker construction (progress=%.3f worker_task=%s pos=%s slot=%s destination=%s path_status=%s reason=%s)" % [float(government.get("construction_progress", 0.0)), String(worker.get("task", "")), str(worker.get("pos", Vector2.ZERO)), str(worker.get("building_approach_slot", null)), str(worker.get("destination", null)), String(worker.get("path_status", "")), String(worker.get("diagnostic_reason", ""))])
	if String(government.get("state", "")) != "complete":
		return
	assert_true(world.get_researched_technologies(1).has(33), "completed Government Center applies original completion technology")
	assert_equal(catalog.building_frame_info(government).get("asset_name"), "graphic_861_p1", "Government Center resolves player-one Roman palette")
	var enemy_government: Dictionary = world.add_building(1203, "government_center", Vector2(38.0, 38.0), 2)
	assert_equal(catalog.building_frame_info(enemy_government).get("asset_name"), "graphic_861_p2", "Government Center resolves player-two Roman palette")

	var research_ids: Array = world.get_research_options(int(government["id"]), 1).map(func(option): return int(option.get("technology_id", -1)))
	for technology_id in [34, 112, 114, 121]:
		assert_true(research_ids.has(technology_id), "Government Center exposes allowed Bronze Age technology %d" % technology_id)
	assert_true(not research_ids.has(37), "Roman disabled technology 37 is absent from Government Center palette")
	var presentation: Dictionary = SimulationSnapshot.with_queries(world, controller.tick_index, 1)
	var ai_commands: Array = AiEconomicPlanner.plan(presentation, controller.tick_index + 1, 1)
	assert_true(ai_commands.any(func(command): return command.command_type() == "research" and command.unit_ids.has(int(government["id"]))), "AI discovers Government Center research only through legal presentation options")

	var cavalry: Dictionary = world.add_unit(1, "cavalry", Vector2(28.0, 20.0), false)
	cavalry["hp"] = 75.0
	cavalry.get("components", {}).get("health", {})["current"] = 75.0
	var food_before: int = world.get_resource_amount(1, 0)
	var gold_before: int = world.get_resource_amount(1, 3)
	var nobility: Variant = world.enqueue_research(int(government["id"]), 1, 34)
	assert_true(nobility != null, "Nobility enters the normal Government Center research queue")
	if nobility != null:
		assert_equal(world.get_resource_amount(1, 0), food_before - 175, "Nobility reserves original food cost")
		assert_equal(world.get_resource_amount(1, 3), gold_before - 120, "Nobility reserves original gold cost")
		world.update_production(70.0)
	assert_true(world.get_researched_technologies(1).has(34), "Nobility completes after original research time")
	assert_float(float(cavalry.get("max_hp", 0.0)), 172.0, "Nobility updates existing Cavalry maximum health")
	assert_float(float(cavalry.get("hp", 0.0)), 86.0, "Nobility scales and truncates wounded Cavalry health")
	var future_cavalry: Dictionary = world.add_unit(1, "cavalry", Vector2(30.0, 20.0), false)
	assert_float(float(future_cavalry.get("max_hp", 0.0)), 172.0, "future Cavalry inherits persistent Nobility class effect")
	var architecture: Variant = world.enqueue_research(int(government["id"]), 1, 37)
	assert_true(architecture == null, "Roman technology tree rejects disabled Government Center technology 37")
	assert_equal(world.last_research_failure, "technology_disabled", "disabled Government Center research reports source technology-tree reason")
	var canonical: Dictionary = SimulationSnapshot.canonical(world, controller.tick_index, controller)
	assert_equal(canonical_source_id(canonical, int(government["id"])), 82, "canonical snapshot retains Government Center source identity")
	assert_true(canonical.get("world", {}).get("technology_team_states", {}).get(1, {}).get("researched", {}).has(34), "canonical snapshot retains Government Center research state")


func assert_building_contract(world, alias: String, source_id: int, health: float, creation_time: int, idle_graphic: int, construction_graphic: int, death_graphic: int, expected_cost: Dictionary) -> void:
	var source: Dictionary = world.object_record_by_id(source_id, 1)
	assert_equal(source.get("unit_id"), source_id, "%s source identity" % alias)
	assert_equal(source.get("health"), health, "%s source health" % alias)
	assert_equal(source.get("production", {}).get("creation_time"), creation_time, "%s source construction time" % alias)
	assert_equal(source.get("graphics", {}).get("idle"), idle_graphic, "%s source idle graphic" % alias)
	assert_equal(source.get("graphics", {}).get("construction"), construction_graphic, "%s source construction graphic" % alias)
	assert_equal(source.get("graphics", {}).get("death"), death_graphic, "%s source death graphic" % alias)
	assert_equal(world.building_cost(alias, 1), expected_cost, "%s Roman discounted source cost" % alias)


func canonical_source_id(snapshot: Dictionary, entity_id: int) -> int:
	for building_value in snapshot.get("world", {}).get("buildings", []):
		var building: Dictionary = building_value
		if int(building.get("id", -1)) == entity_id:
			return int(building.get("source_unit_id", -1))
	return -1


func configured_world(catalog):
	var world = SimulationWorld.new(Vector2i(48, 48))
	world.navigation_grid.configure_terrain(func(_cell): return "grass")
	world.set_gamespec(catalog.gamespec_data)
	world.set_object_catalog(catalog.object_catalog_data)
	world.set_graphics_catalog(catalog.graphics_catalog_data)
	world.set_runtime_catalog(catalog.runtime_catalog_data)
	world.set_team_civilization(1, 13)
	world.set_team_civilization(2, 13)
	return world


func advance_until(controller, condition: Callable, maximum_ticks: int) -> void:
	for unused in range(maximum_ticks):
		controller.advance_frame(0.05, 1, 2)
		if condition.call():
			return


func assert_float(actual: float, expected: float, context: String) -> void:
	if not is_equal_approx(actual, expected):
		failures.append("%s: expected %s, got %s" % [context, expected, actual])


func assert_true(value: bool, context: String) -> void:
	if not value:
		failures.append("%s: expected true" % context)


func assert_equal(actual: Variant, expected: Variant, context: String) -> void:
	if actual != expected:
		failures.append("%s: expected %s, got %s" % [context, expected, actual])
