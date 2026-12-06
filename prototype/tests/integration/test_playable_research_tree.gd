extends SceneTree

const ResourceCatalog := preload("res://scripts/resource_catalog.gd")
const World := preload("res://scripts/simulation_world.gd")
const Controller := preload("res://scripts/game_controller.gd")
const Commands := preload("res://scripts/commands.gd")
const Snapshot := preload("res://scripts/simulation_snapshot.gd")
const Hud := preload("res://scripts/hud_view_model.gd")

var failures: Array[String] = []
var exercised := {}
var orders := 0


func _initialize() -> void:
	var catalog = ResourceCatalog.new()
	catalog.load()
	var hud = Hud.new()
	hud.configure(catalog.runtime_catalog_data, catalog.localization, catalog.object_catalog_data)
	check_research_steps(catalog, hud)
	for civilization in catalog.object_catalog_data.civilizations:
		if int(civilization.civilization_id) > 0:
			play_tree(catalog, hud, civilization)
	if exercised.size() != 77:
		failures.append("Expected all 77 player researches from Rise of Rome, exercised %d" % exercised.size())
	for failure in failures:
		push_error(failure)
	if failures.is_empty():
		print("Completed %d research orders across 16 civilization trees (%d distinct researches)" % [orders, exercised.size()])
	quit(0 if failures.is_empty() else 1)


func check_research_steps(catalog, hud) -> void:
	var world := World.new(Vector2i(32, 32))
	world.set_gamespec(catalog.gamespec_data)
	world.set_object_catalog(catalog.object_catalog_data)
	world.set_runtime_catalog(catalog.runtime_catalog_data)
	world.set_team_civilization(1, 13)
	var storage := world.add_building(800, "storage_pit", Vector2(8, 8), 1)
	var controller := Controller.new(world)
	for resource in range(4):
		world.set_resource_amount(1, resource, 0)
	check_weapon_step(world, hud, storage, 46, "missing_prerequisites")
	world.grant_technology(1, 101)
	check_weapon_step(world, hud, storage, 46, "insufficient_resources")
	for resource in range(4):
		world.set_resource_amount(1, resource, 100000)
	check_weapon_step(world, hud, storage, 46, "")
	controller.enqueue_command(Commands.ResearchCommand.new(controller.tick_index, [int(storage.id)], "46"))
	controller.process_commands()
	check_weapon_step(world, hud, storage, 46, "already_researching")
	world.update_production(world.technology_system.research_time(1, 46))
	check_weapon_step(world, hud, storage, 51, "missing_prerequisites")
	world.grant_technology(1, 102)
	check_weapon_step(world, hud, storage, 51, "")
	controller.enqueue_command(Commands.ResearchCommand.new(controller.tick_index, [int(storage.id)], "51"))
	controller.process_commands()
	world.update_production(world.technology_system.research_time(1, 51))
	check_weapon_step(world, hud, storage, 52, "missing_prerequisites")
	world.grant_technology(1, 103)
	check_weapon_step(world, hud, storage, 52, "")
	world.shutdown_derived_state()


func check_weapon_step(world, hud, storage: Dictionary, expected_id: int, expected_reason: String) -> void:
	var selection: Array[int] = [int(storage.id)]
	var snapshot := Snapshot.with_queries(world, 0, 1, {"include_navigation": false, "include_build_sites": false})
	var model: Dictionary = hud.build(snapshot, selection, "RECTANGLE", "ru")
	var steps: Array = model.commands.filter(func(command):
		return command.get("type") == "research" and int(command.get("technology_id", -1)) in [46, 51, 52])
	if steps.size() != 1 or int(steps[0].technology_id) != expected_id or steps[0].reason != expected_reason or bool(steps[0].enabled) != expected_reason.is_empty():
		failures.append("Weapon research HUD expected only %d with reason %s, got %s" % [expected_id, expected_reason, steps])


# Potential reachability after every available building and research is complete.
# Read the DAT prerequisite thresholds and civilization bans independently of the
# runtime unlock logic. Unused rows have no dependents among playable researches.
func reachable_researches(data: Dictionary, civilization: Dictionary) -> Dictionary:
	var banned := {}
	for effect in data.effect_bundles[str(int(civilization.tech_tree_id))].commands:
		if int(effect.type_id) == 102:
			banned[int(effect.attr_d)] = true
	var reachable := {}
	var changed := true
	while changed:
		changed = false
		for record in data.technologies.values():
			var id := int(record.technology_id)
			if reachable.has(id) or banned.has(id):
				continue
			var met := 0
			for requirement in record.required_technology_ids:
				if reachable.has(int(requirement)):
					met += 1
			if met >= int(record.required_technology_count):
				reachable[id] = true
				changed = true
	var result := {}
	for id in reachable:
		var tech: Dictionary = data.technologies[str(id)]
		if int(tech.research_location_id) >= 0 and int(tech.research_time) > 0 and int(tech.language.name_id) > 0:
			result[id] = true
	return result


func play_tree(catalog, hud, civilization: Dictionary) -> void:
	var civ := int(civilization.civilization_id)
	var world = World.new(Vector2i(48, 48))
	world.set_gamespec(catalog.gamespec_data)
	world.set_object_catalog(catalog.object_catalog_data)
	world.set_runtime_catalog(catalog.runtime_catalog_data)
	world.set_team_civilization(1, civ)
	for resource in range(4):
		world.set_resource_amount(1, resource, 100000)
	var controller = Controller.new(world)
	var center: Dictionary = world.add_building(800, "town_center", Vector2(4, 4), 1)
	var buildings := {"town_center": center}
	var expected := reachable_researches(catalog.object_catalog_data, civilization)
	var completed := {}
	var progress := true
	while progress:
		progress = false
		for option in world.get_build_options(1):
			var kind := String(option.kind)
			if buildings.has(kind) or not option.accepted or world.data_repository.completion_technology_id(kind, civ) < 0:
				continue
			var index := buildings.size()
			buildings[kind] = world.add_building(800 + index, kind, Vector2(4 + 8 * (index % 5), 4 + 8 * floori(index / 5.0)), 1)
			progress = true
		var snapshot := Snapshot.with_queries(world, orders, 1, {"include_navigation": false, "include_build_sites": false})
		for building in buildings.values():
			var selection: Array[int] = [int(building.id)]
			var model: Dictionary = hud.build(snapshot, selection, "RECTANGLE", "ru")
			for button in model.commands:
				if button.type != "research":
					continue
				var id := int(button.technology_id)
				var record: Dictionary = catalog.object_catalog_data.technologies[str(id)]
				var context := "civilization %d, research %d" % [civ, id]
				if not expected.has(id) or not building.unit_lineage.has(int(record.research_location_id)):
					failures.append("%s: unexpected research at %s" % [context, building.kind])
					return
				if not button.enabled:
					continue
				if completed.has(id):
					failures.append("%s: completed research was offered again" % context)
					return
				var cost := {}
				for entry in record.resource_costs:
					if entry.enabled:
						cost[int(entry.type_id)] = int(entry.amount)
				if cost != button.cost or float(record.research_time) != float(button.duration):
					failures.append("%s: HUD cost/time differ from DAT" % context)
				var balances: Array[int] = []
				for resource in range(4):
					balances.append(world.get_resource_amount(1, resource))
				controller.enqueue_command(Commands.ResearchCommand.new(controller.tick_index, selection, str(id)))
				controller.process_commands()
				if not world.technology_system.is_researching(1, id):
					failures.append("%s: enabled command rejected" % context)
					return
				for resource in range(4):
					if balances[resource] - world.get_resource_amount(1, resource) != cost.get(resource, 0):
						failures.append("%s: incorrect charge for resource %d" % [context, resource])
				var previous_count: int = world.get_resource_amount(1, 21)
				world.update_production(float(record.research_time))
				if not world.technology_system.is_researched(1, id):
					failures.append("%s: did not finish in DAT time" % context)
					return
				# Every player research except Phalanx has a +1 effect on resource 21.
				var expected_count := previous_count + (0 if id == 73 else 1)
				world.match_statistics.update_scores(world)
				if world.get_resource_amount(1, 21) != expected_count or world.match_statistics.teams[1].research != expected_count:
					failures.append("%s: standings differ from the original technology count" % context)
				completed[id] = true
				exercised[id] = true
				orders += 1
				progress = true
	for id in expected:
		if not completed.has(id):
			failures.append("civilization %d: research %d unreachable from Stone Age" % [civ, id])
