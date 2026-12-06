extends SceneTree

const HudViewModel := preload("res://scripts/hud_view_model.gd")
const ResourceCatalog := preload("res://scripts/resource_catalog.gd")
const SimulationSnapshot := preload("res://scripts/simulation_snapshot.gd")
const SimulationWorld := preload("res://scripts/simulation_world.gd")

var failures: Array[String] = []


func _initialize() -> void:
	var catalog = ResourceCatalog.new()
	catalog.load()
	var world = SimulationWorld.new(Vector2i(20, 20))
	world.set_gamespec(catalog.gamespec_data)
	world.set_object_catalog(catalog.object_catalog_data)
	world.set_graphics_catalog(catalog.graphics_catalog_data)
	world.set_runtime_catalog(catalog.runtime_catalog_data)
	world.navigation_grid.configure_terrain(func(_cell): return "grass")
	var barracks: Dictionary = world.add_building(80, "barracks", Vector2(10.0, 10.0), 1)
	var view_model = HudViewModel.new()
	view_model.configure(catalog.runtime_catalog_data, catalog.localization, catalog.object_catalog_data)

	var snapshot := SimulationSnapshot.with_queries(world, 7, 1)
	var model: Dictionary = view_model.build(snapshot, [80], "RECTANGLE", "ru")
	assert_equal(model["resources"]["food"], 180, "resources come from presentation snapshot")
	assert_equal(model["age"]["label"], "Каменный век", "age has localized display model")
	assert_equal(model["selection"]["leader"]["name"], "Казармы", "selected entity name comes from localization catalog")
	assert_equal(model["selection"]["leader"]["civilization_name"], "Римляне", "selection card resolves the source civilization label")
	assert_equal(model["selection"]["leader"]["icon_kind"], "building_4", "Roman building selection uses the source Roman architecture icon sheet")
	assert_true(model["selection"]["leader"].has("attack") and model["selection"]["leader"].has("armor"), "selection card receives authoritative combat values")
	assert_true(not bool(model["selection"]["leader"]["show_combat_stats"]), "ordinary building card hides irrelevant attack and armor")
	var train: Dictionary = first_command(model["commands"], "train", "clubman")
	assert_true(not train.is_empty(), "Barracks exposes its data-driven train command")
	assert_true(bool(train["enabled"]), "authoritative availability enables affordable Clubman")
	assert_equal(train["cost"], {0: 50}, "command shows authoritative modified cost")
	assert_equal(train["cost_text"], "50 FOOD", "command formats cost without changing it")
	assert_equal(train["icon_kind"], "unit", "train command identifies the unit icon sheet")
	assert_equal(train["icon_id"], 2, "train command preserves Clubman DAT icon ID")

	world.set_resource_amount(1, 0, 0)
	model = view_model.build(SimulationSnapshot.with_queries(world, 8, 1), [80], "RECTANGLE", "ru")
	train = first_command(model["commands"], "train", "clubman")
	assert_true(not bool(train["enabled"]), "unaffordable command is visibly disabled")
	assert_equal(train["reason"], "insufficient_resources", "disabled reason comes from production system")

	world.set_resource_amount(1, 0, 100)
	assert_true(world.enqueue_unit_production(int(barracks["id"]), 1, "clubman") != null, "fixture enters authoritative queue")
	model = view_model.build(SimulationSnapshot.with_queries(world, 9, 1), [80], "RECTANGLE", "ru")
	assert_equal(model["queue"].size(), 1, "selected building queue is exposed")
	assert_equal(model["queue"][0]["label"], "Воин с палицей", "queue item is localized")
	assert_equal(float(model["queue"][0]["progress"]), 0.0, "queued item progress is normalized")
	world.set_resource_amount(1, 0, 150)
	assert_true(world.enqueue_unit_production(int(barracks["id"]), 1, "clubman") != null, "second matching unit enters the selected queue")
	assert_true(world.enqueue_unit_production(int(barracks["id"]), 1, "clubman") != null, "third matching unit enters the selected queue")
	world.set_population_cap(1, 0)
	world.update_production(26.0)
	var blocked_snapshot := SimulationSnapshot.with_queries(world, 10, 1)
	assert_equal(int(blocked_snapshot["player_state"].get("blocked_population_queues", 0)), 1, "presentation counts every own ready queue blocked by housing")
	model = view_model.build(blocked_snapshot, [80], "RECTANGLE", "ru")
	train = first_command(model["commands"], "train", "clubman")
	assert_equal(int(train.get("queue_count", 0)), 3, "unit button exposes the count of its queued line")
	assert_equal(int(train.get("cancel_queue_index", -1)), 2, "unit context action targets one waiting instance")
	assert_equal(String(model["queue"][0].get("status", "")), "blocked_population", "HUD queue exposes completion-time population block")
	assert_true(bool(model["status_indicators"].get("blocked", false)), "compact indicator follows the authoritative blocked ready queue")
	assert_equal(int(first_command(model["commands"], "cancel_production", "cancel_0").get("queue_index", -1)), 2, "separate cancel action also removes one waiting instance")
	assert_true(not first_command(model["commands"], "unit_action", "stop").is_empty(), "selected producer exposes Stop while orders are waiting")

	var town_center: Dictionary = world.add_building(81, "town_center", Vector2(15.0, 10.0), 1)
	world.add_building(82, "granary", Vector2(15.0, 15.0), 1)
	world.set_resource_amount(1, 0, 500)
	model = view_model.build(SimulationSnapshot.with_queries(world, 10, 1), [int(town_center["id"])], "RECTANGLE", "ru")
	var tool_age: Dictionary = first_command(model["commands"], "research", "101")
	assert_true(not tool_age.is_empty(), "Town Center exposes currently reachable age research")
	assert_true(bool(tool_age["enabled"]), "research availability includes authoritative prerequisites and resources")
	assert_equal(tool_age["label"], "Неолит", "research command uses original localized technology name")
	assert_equal(tool_age["icon_kind"], "technology", "research command identifies the technology icon sheet")
	assert_equal(tool_age["icon_id"], 65, "research command preserves Tool Age DAT icon ID")
	var residence: Dictionary = world.add_building(84, "house", Vector2(10.0, 15.0), 1)
	world.set_population_cap(1, 12)
	var residence_snapshot := SimulationSnapshot.with_queries(world, 10, 1)
	model = view_model.build(residence_snapshot, [int(residence["id"])], "RECTANGLE", "ru")
	assert_true(bool(model["selection"]["leader"].get("show_population", false)), "single selected House requests the population readout")
	assert_equal(int(model["selection"]["leader"].get("population_current", -1)), int(residence_snapshot["player_state"].get("population", -2)), "House card shows current population")
	assert_equal(int(model["selection"]["leader"].get("population_cap", -1)), int(residence_snapshot["player_state"].get("population_cap", -2)), "House card shows the authoritative population limit")

	var worker: Dictionary = world.add_unit(1, "villager", Vector2(7.0, 7.0), false)
	var tree: Dictionary = world.add_resource("tree", Vector2(7.5, 9.5), 75)
	var resource_snapshot := SimulationSnapshot.with_queries(world, 10, 1)
	model = view_model.build(resource_snapshot, [int(tree["id"])], "RECTANGLE", "ru")
	assert_equal(model["selection"]["category"], "resource", "neutral resource can be inspected without becoming player-owned")
	assert_equal(model["selection"]["leader"]["resource_amount"], 75, "resource card shows remaining gatherable amount")
	assert_true(int(model["selection"]["leader"]["max_hp"]) > 0, "resource card shows source object health")
	assert_true(bool(model["selection"]["leader"]["show_hp"]), "tree inspection retains its health bar")
	assert_true(model["commands"].is_empty(), "neutral resource inspection does not grant commands")
	for resource_kind in ["berries", "shore_fish", "deep_fish"]:
		var node: Dictionary = world.add_scenario_resource(resource_kind, Vector2(6.5, 8.5), 75)
		model = view_model.build(SimulationSnapshot.with_queries(world, 10, 1), [int(node["id"])], "RECTANGLE", "ru")
		assert_true(not bool(model["selection"]["leader"].get("show_hp", true)), "%s hides meaningless health" % resource_kind)
		assert_equal(int(model["selection"]["leader"].get("resource_amount", -1)), 75, "%s still shows remaining resource" % resource_kind)
	var tower: Dictionary = world.add_building(83, "tower", Vector2(3.5, 16.5), 1)
	model = view_model.build(SimulationSnapshot.with_queries(world, 10, 1), [int(tower["id"])], "RECTANGLE", "ru")
	assert_true(bool(model["selection"]["leader"].get("show_combat_stats", false)), "tower keeps its combat information")
	model = view_model.build(SimulationSnapshot.with_queries(world, 10, 1), [int(worker["id"])], "RECTANGLE", "ru")
	var house: Dictionary = first_command(model["commands"], "build", "house")
	assert_equal(model["command_title"], "BUILD", "single worker opens the build palette")
	assert_true(not house.is_empty() and bool(house.get("enabled", false)), "worker exposes affordable House construction")
	assert_equal(house.get("icon_kind"), "building_4", "Roman worker uses the source Roman building icon sheet")
	assert_equal(model["commands"].filter(func(command): return command["type"] == "unit_action").size(), 6, "worker exposes ordinary actions, deletion and separate repair")
	var repair := first_command(model["commands"], "unit_action", "repair")
	assert_true(bool(repair.get("enabled", false)), "worker exposes explicit repair targeting")
	assert_equal(repair.get("icon_id"), 0, "Repair uses the original second command icon")
	assert_equal(repair.get("hotkey"), "R", "Repair preserves the original worker shortcut")
	assert_equal(first_command(model["commands"], "unit_action", "delete").get("icon_id"), 10, "Delete uses the original red cross")
	assert_equal(house.get("icon_id"), 15, "build command preserves House DAT icon ID")
	assert_equal(house.get("source_unit_id"), 70, "build command preserves resolved source object ID")
	assert_true(first_command(model["commands"], "build", "government_center").is_empty(), "locked future building is absent from worker palette")

	var first: Dictionary = world.add_unit(1, "clubman", Vector2(4.0, 4.0), false)
	var second: Dictionary = world.add_unit(1, "clubman", Vector2(5.0, 4.0), false)
	model = view_model.build(SimulationSnapshot.with_queries(world, 11, 1), [int(first["id"]), int(second["id"])], "WEDGE", "ru")
	assert_equal(model["commands"].filter(func(command): return command["type"] == "formation").size(), 6, "mobile group receives formation palette")
	assert_true(bool(first_command(model["commands"], "formation", "WEDGE")["active"]), "current formation is marked active")
	assert_equal(first_command(model["commands"], "formation", "FLANK").get("hotkey"), "Shift+F9", "flank tooltip matches its actual shortcut, not the game-menu key")
	assert_equal(model["commands"].filter(func(command): return command["type"] == "unit_action").size(), 5, "military units expose ordinary actions and deletion")
	assert_equal(first_command(model["commands"], "unit_action", "attack_move").get("icon_kind"), "command_custom", "attack-move uses a dedicated directional symbol")
	assert_equal(first_command(model["commands"], "unit_action", "stop").get("icon_id"), 3, "stop uses the source raised-hand glyph")
	assert_equal(first_command(model["commands"], "unit_action", "hold").get("icon_id"), 12, "hold-position uses the source guarded-stance glyph")
	assert_equal(first_command(model["commands"], "unit_action", "hold").get("icon_kind"), "command", "unit orders identify the source command glyph sheet")
	assert_equal(first_command(model["commands"], "unit_action", "stance").get("icon_kind"), "command_custom", "stance cycling uses an icon for its actual mode")
	assert_equal(first_command(model["commands"], "unit_action", "stance").get("stance"), "defensive", "stance action derives the next mode from authoritative selection state")
	assert_equal(model["selection"]["leader"].get("stance"), "aggressive", "selection presentation exposes the authoritative stance")
	var siege: Dictionary = world.add_unit(1, "stone_thrower", Vector2(8.0, 7.0), false)
	model = view_model.build(SimulationSnapshot.with_queries(world, 12, 1), [int(siege["id"])], "RECTANGLE", "ru")
	assert_true(not first_command(model["commands"], "unit_action", "attack_ground").is_empty(), "source siege unit exposes Attack Ground in the command palette")
	model = view_model.build(SimulationSnapshot.with_queries(world, 12, 1), [int(first["id"]), int(worker["id"])], "RECTANGLE", "ru")
	assert_true(not first_command(model["commands"], "build", "house").is_empty(), "mixed unit selection exposes construction when it contains a worker")
	assert_equal(model["commands"].filter(func(command): return command["type"] == "build" and command["id"] == "house").size(), 1, "mixed worker selection does not duplicate the construction palette")
	assert_true(not first_command(model["commands"], "unit_action", "repair").is_empty(), "mixed worker selection retains the separate repair action")

	var fishing_boat: Dictionary = world.add_unit(1, "fishing_boat", Vector2(5.5, 5.5), false)
	model = view_model.build(SimulationSnapshot.with_queries(world, 12, 1), [int(fishing_boat["id"])], "RECTANGLE", "ru")
	assert_true(first_command(model["commands"], "unit_action", "repair").is_empty(), "fishing workers do not acquire the land Repair command")
	model = view_model.build(SimulationSnapshot.with_queries(world, 12, 1), [int(fishing_boat["id"]), int(worker["id"])], "RECTANGLE", "ru")
	assert_true(not first_command(model["commands"], "unit_action", "repair").is_empty() and not first_command(model["commands"], "build", "house").is_empty(), "land worker capabilities remain available in a mixed naval selection")
	var trader: Dictionary = world.add_unit(1, "trade_boat", Vector2(5.5, 5.5), false)
	model = view_model.build(SimulationSnapshot.with_queries(world, 12, 1), [int(trader["id"])], "RECTANGLE", "ru")
	assert_equal(model["command_title"], "TRADE", "Trade Boat opens the trade resource palette")
	assert_true(first_command(model["commands"], "unit_action", "repair").is_empty(), "boats do not acquire the villager repair action")
	assert_equal(model["commands"].filter(func(command): return command["type"] == "trade_resource").size(), 3, "Trade Boat can choose food, wood, or stone")
	assert_true(bool(first_command(model["commands"], "trade_resource", "1")["active"]), "source default trade resource is wood")
	assert_true(bool(model["selection"]["leader"]["trade_enabled"]), "selection model exposes own Trade Boat state")

	var hidden_snapshot := SimulationSnapshot.with_queries(world, 13, 1)
	var hidden_building := presentation_entity(hidden_snapshot.get("buildings", []), int(barracks["id"]))
	var hidden_options: Dictionary = hidden_building.get("command_options", {})
	hidden_options.get("train", []).append({"kind": "locked_test_unit", "accepted": false, "reason": "unit_unavailable"})
	hidden_options.get("train", []).append({"kind": "swordsman", "button_id": 2, "accepted": true, "reason": ""})
	hidden_options.get("train", []).append({"kind": "scout", "button_id": 1, "accepted": true, "reason": ""})
	model = view_model.build(hidden_snapshot, [int(barracks["id"])], "RECTANGLE", "ru")
	assert_true(first_command(model["commands"], "train", "locked_test_unit").is_empty(), "technology-locked units are absent instead of translucent")
	var locked_research := first_command(model["commands"], "research", "63")
	assert_true(not locked_research.is_empty() and not locked_research.get("enabled", true) and locked_research.get("reason") == "missing_prerequisites", "Barracks displays the locked Axeman upgrade")
	assert_equal(first_command(model["commands"], "train", "swordsman").get("hotkey"), "Z", "Swordsman source shortcut is exposed on its real command")
	assert_equal(first_command(model["commands"], "train", "scout").get("hotkey"), "T", "Scout source shortcut is exposed on its real command")

	var center: Dictionary = world.add_building(600, "town_center", Vector2(17, 5), 1)
	world.set_resource_amount(1, 0, 0)
	for age in range(100, 104):
		if age > 100: world.grant_technology(1, age)
		model = view_model.build(SimulationSnapshot.with_queries(world, 20 + age, 1), [int(center["id"])], "RECTANGLE", "ru")
		for candidate in range(101, 104):
			var age_button := first_command(model["commands"], "research", str(candidate))
			assert_equal(not age_button.is_empty(), candidate == age + 1, "age %d displays only its next advance" % age)
			if candidate == age + 1:
				assert_true(not age_button.get("enabled", true), "locked or unaffordable age advance stays inactive")

	var producer_id := 700
	for kind in ["town_center", "barracks", "archery_range", "stable", "academy", "siege_workshop", "temple", "dock"]:
		var producer: Dictionary = world.add_building(producer_id, kind, Vector2(5, 5), 1)
		model = view_model.build(SimulationSnapshot.with_queries(world, 130, 1), [producer.id], "RECTANGLE", "ru")
		var keys := {}
		for command in model.commands:
			if command.type != "train": continue
			var shortcut := String(command.hotkey)
			assert_true(not shortcut.is_empty() and not keys.has(shortcut), "%s has its own training shortcut in %s" % [command.id, kind])
			keys[shortcut] = true
		assert_true(keys.size() >= (3 if kind == "dock" else 1), "%s shows its available unit lines" % kind)
		producer_id += 1

	if failures.is_empty():
		print("I10-001 HUD view model tests passed")
		quit(0)
		return
	for failure in failures:
		push_error(failure)
	quit(1)


func first_command(commands: Array, command_type: String, command_id: String) -> Dictionary:
	for command_value in commands:
		var command: Dictionary = command_value
		if String(command.get("type", "")) == command_type and String(command.get("id", "")) == command_id:
			return command
	return {}


func presentation_entity(entities: Array, entity_id: int) -> Dictionary:
	for entity_value in entities:
		var entity: Dictionary = entity_value
		if int(entity.get("id", -1)) == entity_id:
			return entity
	return {}


func assert_true(value: bool, context: String) -> void:
	if not value:
		failures.append("%s: expected true" % context)


func assert_equal(actual: Variant, expected: Variant, context: String) -> void:
	if actual != expected:
		failures.append("%s: expected %s, got %s" % [context, expected, actual])
