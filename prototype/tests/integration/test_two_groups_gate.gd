extends SceneTree

const World := preload("res://scripts/simulation_world.gd")
const Controller := preload("res://scripts/game_controller.gd")
const Commands := preload("res://scripts/commands.gd")

var failures: Array[String] = []


func _initialize() -> void:
	for native in [false, true]:
		cross_gate(native)
	for failure in failures: push_error(failure)
	print("Two formations crossing a gate: %d failures" % failures.size())
	quit(0 if failures.is_empty() else 1)


func cross_gate(native: bool) -> void:
	var world = World.new(Vector2i(32, 24))
	world.pathfinder.set_native_enabled(native)
	world.navigation_grid.configure_terrain(func(cell): return "water" if cell.x in [15, 16, 17] and cell.y != 12 else "grass")
	var eastbound: Array[int] = []
	var westbound: Array[int] = []
	# Interleave entity ids and give the earlier formation to the later unit.
	for row in range(2):
		var west: Dictionary = world.add_unit(1, "clubman", Vector2(23.5 + row, 12.5), false)
		var east: Dictionary = world.add_unit(1, "clubman", Vector2(9.5 - row, 12.5), false)
		west.stance = "passive"
		east.stance = "passive"
		westbound.append(west.id)
		eastbound.append(east.id)
	world.add_unit(2, "clubman", Vector2(29, 21), false).stance = "passive"
	for y in range(world.map_size.y):
		for x in range(world.map_size.x): world.fog_of_war.reveal_explored_cell(1, Vector2i(x, y))
	var controller = Controller.new(world)
	controller.set_speed_multiplier(1.0)
	controller.enqueue_command(Commands.FormationMoveCommand.new(1, eastbound, Vector2(26.5, 12.5), "COLUMN", Vector2.RIGHT))
	controller.enqueue_command(Commands.FormationMoveCommand.new(1, westbound, Vector2(6.5, 12.5), "COLUMN", Vector2.LEFT))
	controller.advance_frame(0.05, 1, 2)
	var ids := eastbound + westbound
	var groups := {}
	for id in ids: groups[id] = world.find_unit(id).formation_group_id
	if groups[eastbound[0]] < 0 or groups[westbound[0]] < 0 or groups[eastbound[0]] == groups[westbound[0]]:
		failures.append("native=%s orders must create two distinct formations" % native)
	for tick in range(1200):
		controller.advance_frame(0.05, 1, 2)
		if ids.all(func(id): return world.find_unit(id).task == "idle"): break
	for id in ids:
		var unit: Dictionary = world.find_unit(id)
		var beyond_gate: bool = unit.pos.x > 23 if id in eastbound else unit.pos.x < 10
		if not beyond_gate or unit.task != "idle" or unit.formation_home == null or unit.pos.distance_to(unit.formation_home) > 0.04 or unit.formation_group_id != groups[id]:
			failures.append("native=%s member=%d group=%s pos=%s home=%s reason=%s" % [native, id, unit.formation_group_id, unit.pos, unit.formation_home, unit.diagnostic_reason])
	world.task_coordinator.shutdown()
