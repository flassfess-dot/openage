extends SceneTree

const Catalog := preload("res://scripts/resource_catalog.gd")
const World := preload("res://scripts/simulation_world.gd")
const Commands := preload("res://scripts/commands.gd")
const Controller := preload("res://scripts/game_controller.gd")
const ContextResolver := preload("res://scripts/context_resolver.gd")
const OrderPipeline := preload("res://scripts/order_pipeline.gd")
var failures: Array[String] = []

func _initialize() -> void:
	var catalog := Catalog.new()
	catalog.load()
	test_continuous_delivery(catalog, false)
	test_continuous_delivery(catalog, true)
	test_full_cargo_remembers_next_shoal(catalog)
	test_crowded_dock_resumes_work(catalog)
	test_head_on_channel(catalog, false)
	test_head_on_channel(catalog, true)
	test_own_vision(catalog)
	test_extended_sight_and_ties(catalog)
	test_unreachable_shoal(catalog)
	test_player_orders(catalog)
	if failures.is_empty():
		print("Fishing boats automatically continue within their own sight: tests passed")
		quit(0)
	else:
		for failure in failures: push_error(failure)
		quit(1)

func fixture(catalog, with_dock: bool = true) -> Dictionary:
	var world := World.new(Vector2i(32, 32))
	world.set_gamespec(catalog.gamespec_data)
	world.set_object_catalog(catalog.object_catalog_data)
	world.set_graphics_catalog(catalog.graphics_catalog_data)
	world.set_runtime_catalog(catalog.runtime_catalog_data)
	world.set_terrain_catalog(catalog.terrain_catalog_data)
	var terrain: Array[int] = []
	for y in range(32):
		for x in range(32): terrain.append(1 if x < 24 else 2 if x == 24 else 0)
	var levels: Array[int] = []
	levels.resize(33*33)
	levels.fill(0)
	world.configure_map_data({"terrain_ids": terrain, "vertex_levels": levels})
	world.set_team_civilization(1, 13)
	world.set_team_civilization(2, 13)
	var enemy: Dictionary = world.add_unit(2, "clubman", Vector2(29.5,29.5), false)
	enemy["stance"] = "passive"
	if with_dock: world.add_building(1001, "dock", Vector2(23.5,10.5), 1)
	var boat: Dictionary = world.add_unit(1, "fishing_boat", Vector2(18.5,10.5), false)
	return {"world":world,"boat":boat}

func test_continuous_delivery(catalog, upgraded: bool) -> void:
	var f := fixture(catalog)
	var world = f["world"]
	var boat: Dictionary = f["boat"]
	if upgraded:
		world.grant_technology(1, 102)
		world.grant_technology(1, 4)
		check(boat["source_unit_id"] == 14, "fixture upgrades the boat to Fishing Ship")
	var first: Dictionary = world.add_resource("deep_fish", Vector2(19.5,10.5), 1)
	var second: Dictionary = world.add_resource("whale", Vector2(18.5,13.5), 2)
	var food_before: int = world.get_resource_amount(1,0)
	world.assign_command_gather([boat], first["id"])
	advance_until(world, func():return int(boat["resource_id"]) == int(second["id"]), 400)
	check(first["amount"] == 0, "first shoal is actually harvested")
	check(boat["resource_id"] == second["id"], "boat switches to a different fish kind without a new command")
	check(boat["carried_amount"] == 1.0 and boat["gather_stage"] != "returning", "partial cargo continues to the next shoal")
	advance_until(world, func():return world.get_resource_amount(1,0) == food_before+3 and boat["task"] == "idle", 2400)
	check(world.get_resource_amount(1,0) == food_before+3, "boat delivers both shoals exactly once")
	check(second["amount"] == 0 and boat["task"] == "idle", "boat rests when no fish remains in sight")

func test_head_on_channel(catalog, take_control: bool) -> void:
	var f := fixture(catalog)
	var world = f.world
	var carrier: Dictionary = f.boat
	var terrain: Array[int] = []
	for y in range(32):
		for x in range(32):
			var channel := x >= 14 and x <= 17
			var wet := x < 24 and (not channel or y == 10)
			terrain.append(1 if wet else 2 if x == 24 else 0)
	world.configure_map_data({"terrain_ids": terrain})
	var start := Vector2(13.4, 10.5)
	for field in ["pos", "previous_pos", "target", "destination"]:
		world.set_entity_field(carrier, field, start)
	var incoming: Dictionary = world.add_unit(1, "fishing_boat", Vector2(18.5, 10.5), false)
	var shoal: Dictionary = world.add_resource("deep_fish", Vector2(11.5, 10.5), 500)
	world.rebuild_spatial_index(false)
	var controller := Controller.new(world)
	for boat in [carrier, incoming]:
		world.set_entity_field(boat, "carry_capacity", 2.0)
		var ids: Array[int] = [boat.id]
		controller.enqueue_command(Commands.GatherCommand.new(0, ids, shoal.id), true, 1)
	controller.process_commands()
	world.set_entity_field(carrier, "carried_amount", 2.0)
	world.set_entity_field(carrier, "carried_resource_type_id", 0)
	var food_before: int = world.get_resource_amount(1, 0)
	var hulls: float = carrier.footprint_radius + incoming.footprint_radius
	var closest := INF
	var ordered := false
	var manual_target := Vector2(12.5, 7.5)
	for unused in range(2600):
		world.advance(0.05, 1, 2)
		var gap := Vector2(carrier.pos).distance_to(incoming.pos)
		closest = minf(closest, gap)
		if take_control and not ordered and gap < hulls + 0.35:
			var intent := ContextResolver.resolve([incoming], null, manual_target, 1)
			check(intent.type == "move", "right-clicking water gives the fishing boat a move order")
			var ids: Array[int] = [incoming.id]
			var move := Commands.FormationMoveCommand.new(controller.tick_index, ids, intent.target, "LINE", Vector2.ZERO)
			move.params["preserve_formations"] = true
			controller.enqueue_command(move, true, 1)
			controller.process_commands()
			ordered = true
		if take_control:
			if ordered and incoming.task == "idle" and carrier.deposit_cycles >= 2: break
		elif carrier.deposit_cycles >= 2 and incoming.deposit_cycles >= 2:
			break
	check(closest < hulls + 0.35 and closest >= hulls - 0.02, "the hulls meet in the channel and stay separated")
	if take_control:
		check(ordered and incoming.task == "idle" and Vector2(incoming.pos).distance_to(manual_target) < 0.13, "manual movement takes the boat through the bottleneck to the clicked water")
		check(carrier.deposit_cycles >= 2, "the other boat still delivers food after the manual order")
	else:
		check(carrier.deposit_cycles >= 2 and incoming.deposit_cycles >= 2, "both boats repeatedly deliver through a single-file channel")
	check(world.get_resource_amount(1, 0) >= food_before + (4 if take_control else 8), "the dock receives the delivered fish")
	world.task_coordinator.shutdown()

func test_full_cargo_remembers_next_shoal(catalog) -> void:
	var f := fixture(catalog)
	var world = f["world"]
	var boat: Dictionary = f["boat"]
	boat["carry_capacity"] = 1.0
	var food_before: int = world.get_resource_amount(1,0)
	var first: Dictionary = world.add_resource("deep_fish", Vector2(19.5,10.5), 1)
	var next: Dictionary = world.add_resource("shore_fish", Vector2(18.5,13.5), 2)
	world.assign_command_gather([boat], first["id"])
	advance_until(world, func():return first["amount"] == 0, 400)
	check(boat["resource_id"] == next["id"] and boat["gather_stage"] == "returning", "full cargo remembers the next shoal before sailing to Dock")
	advance_until(world, func():return next["amount"] == 0 and boat["task"] == "idle", 3000)
	check(world.get_resource_amount(1,0) == food_before+3, "boat resumes its selected shoal after every delivery")

func test_crowded_dock_resumes_work(catalog) -> void:
	var f := fixture(catalog,false)
	var world = f["world"]
	var boat: Dictionary = f["boat"]
	# Only the east side of this coast Dock is navigable. Two idle boats cover
	# the four old samples, but leave a real, reachable berth at its north end.
	var terrain: Array[int] = []
	for y in range(32):
		for x in range(32): terrain.append(1 if x >= 12 else 2 if x == 11 else 0)
	world.configure_map_data({"terrain_ids":terrain})
	var dock: Dictionary = world.add_building(1002,"dock",Vector2(10,10),1)
	world.add_unit(1,"fishing_boat",Vector2(12.55,9.625),false)
	world.add_unit(1,"fishing_boat",Vector2(12.55,11.125),false)
	boat["pos"] = Vector2(17.5,8.5)
	boat["previous_pos"] = boat["pos"]
	boat["target"] = boat["pos"]
	boat["destination"] = boat["pos"]
	world.rebuild_spatial_index(false)
	var old_slots: Array[Vector2] = world.available_approach_slots(boat,world.building_perimeter_candidates(boat,dock),{},true)
	check(old_slots.is_empty(),"crowded coast fixture blocks all four original water berths")
	var fish: Dictionary = world.add_resource("deep_fish",Vector2(18.5,8.5),40)
	world.assign_command_gather([boat],fish["id"])
	world.set_entity_field(boat,"carried_amount",float(boat["carry_capacity"]))
	world.set_entity_field(boat,"carried_resource_type_id",0)
	var food_before: int = world.get_resource_amount(1,0)
	world.advance(.05,1,2)
	check(boat["gather_stage"]=="returning" and boat["dropoff_id"]==dock["id"],"full boat immediately selects the clear end of its crowded Dock")
	advance_until(world,func():return int(boat["deposit_cycles"])>0,700)
	check(int(boat["deposit_cycles"])>0,"full boat actually deposits past stationary boats at its Dock")
	check(world.get_resource_amount(1,0)==food_before+int(boat["carry_capacity"]),"crowded Dock receives the full cargo exactly once")
	advance_until(world,func():return boat["anim_state"]=="Gather" and float(boat["carried_amount"])>0.0,700)
	check(boat["anim_state"]=="Gather","boat resumes its fishing pose after unloading")
	var info: Dictionary = catalog.unit_frame_info(boat,preload("res://scripts/animation_controller.gd").clip_for_state(boat["anim_state"]))
	check(info.get("graphic_id")==43 and not info.get("composite_parts",[]).is_empty(),"resumed actual fishing state displays both net and hull")
	world.task_coordinator.shutdown()

func test_own_vision(catalog) -> void:
	var f := fixture(catalog)
	var world = f["world"]
	var boat: Dictionary = f["boat"]
	boat["components"]["vision"]["range"] = 2.0
	var food_before: int = world.get_resource_amount(1,0)
	var first: Dictionary = world.add_resource("deep_fish", Vector2(19.5,10.5), 1)
	var outside: Dictionary = world.add_resource("deep_fish", Vector2(18.5,14.5), 2)
	world.add_unit(1, "scout_ship", outside["pos"]+Vector2(1,0), false)
	world.update_fog_of_war()
	check(world.is_entity_visible_to(1,outside), "another ship reveals the distant shoal")
	world.assign_command_gather([boat], first["id"])
	advance_until(world, func():return boat["task"] == "idle", 2000)
	check(outside["amount"] == 2, "allied sight does not grant automatic fishing outside this boat's vision")
	check(world.get_resource_amount(1,0) == food_before+1, "out-of-sight fallback still delivers remaining cargo")

func test_extended_sight_and_ties(catalog) -> void:
	var f := fixture(catalog)
	var world = f["world"]
	var boat: Dictionary = f["boat"]
	boat["components"]["vision"]["range"] = 8.0
	var first: Dictionary = world.add_resource("deep_fish", Vector2(19.5,10.5), 1)
	var next: Dictionary = world.add_resource("whale", Vector2(18.5,17.5), 10)
	world.assign_command_gather([boat],first["id"])
	first["amount"] = 0
	world.gathering_system.update_gather_order(boat,.05)
	check(boat["resource_id"] == next["id"], "search follows actual sight beyond the former six-cell radius")
	f = fixture(catalog)
	world = f["world"]
	boat = f["boat"]
	first = world.add_resource("deep_fish", Vector2(19.5,10.5), 1)
	var lower_id: Dictionary = world.add_resource("whale", Vector2(18.5,13.5), 10)
	world.add_resource("shore_fish", Vector2(18.5,7.5), 10)
	world.assign_command_gather([boat],first["id"])
	first["amount"] = 0
	world.gathering_system.update_gather_order(boat,.05)
	check(boat["resource_id"] == lower_id["id"], "equally close shoals have a deterministic ID tie-break")

func test_unreachable_shoal(catalog) -> void:
	var f := fixture(catalog)
	var world = f["world"]
	var boat: Dictionary = f["boat"]
	var terrain: Array[int] = []
	for y in range(32):
		for x in range(32): terrain.append(1 if x < 14 or (x >=16 and x <=18 and y >=8 and y <=12) else 0)
	world.configure_map_data({"terrain_ids":terrain})
	boat["pos"] = Vector2(12.5,10.5)
	boat["components"]["vision"]["range"] = 8.0
	var first: Dictionary = world.add_resource("deep_fish", Vector2(13.5,10.5), 1)
	world.add_resource("deep_fish", Vector2(16.5,10.5), 10)
	var reachable: Dictionary = world.add_resource("whale", Vector2(12.5,16.5), 10)
	world.assign_command_gather([boat],first["id"])
	first["amount"] = 0
	world.gathering_system.update_gather_order(boat,.05)
	check(boat["resource_id"] == reachable["id"], "boat skips nearer fish in a disconnected pond")

func test_player_orders(catalog) -> void:
	var f := fixture(catalog)
	var world = f["world"]
	var boat: Dictionary = f["boat"]
	var first: Dictionary = world.add_resource("deep_fish",Vector2(19.5,10.5),1)
	var next: Dictionary = world.add_resource("whale",Vector2(18.5,13.5),10)
	world.assign_command_gather([boat],first["id"])
	var controller := Controller.new(world)
	controller.set_speed_multiplier(1.0)
	var ids: Array[int] = [int(boat["id"])]
	var move := Commands.MoveCommand.new(0,ids,Vector2(15.5,10.5))
	move.params["queue_order"] = true
	controller.enqueue_command(move,true,1)
	controller.process_commands()
	check(OrderPipeline.queued(boat).size() == 1, "explicit movement is queued")
	for unused in range(2000):
		controller.advance_frame(.05,1,2)
		if OrderPipeline.current(boat)["type"] == "move": break
	check(OrderPipeline.current(boat)["type"] == "move" and next["amount"] == 10, "queued movement takes priority over automatic fishing")
	world.assign_command_gather([boat],next["id"])
	controller.enqueue_command(Commands.StopCommand.new(0,ids),true,1)
	controller.process_commands()
	for unused in range(30): world.advance(.05,1,2)
	check(boat["task"] == "idle" and next["amount"] == 10, "Stop keeps a boat idle even with fish in sight")

func advance_until(world, condition: Callable, ticks: int) -> void:
	for unused in range(ticks):
		world.advance(.05,1,2)
		if condition.call(): return

func check(value: bool, message: String) -> void:
	if not value: failures.append(message)
