extends SceneTree

# Regression: a unit whose centre cell became occupied (a building raised over
# it) must receive an escape route instead of a cached "unreachable" empty path.
# Covers the exact-cell-centre origin, an off-centre origin in the same blocked
# cell, and the classic off-centre hull clipping a neighbouring obstacle.

const Finder := preload("res://scripts/pathfinder.gd")
var failures: Array[String] = []


func _initialize() -> void:
	for native in [false, true]:
		var grid = preload("res://scripts/navigation_grid.gd").new(Vector2i(40, 40))
		grid.configure_terrain(func(_cell): return "grass")
		var finder = Finder.new(grid)
		finder.set_native_enabled(native)
		var radius := 0.3
		var goal := Vector2(20.5, 20.5)

		# 1. Origin exactly at the centre of a cell that becomes occupied.
		grid.occupy([Vector2i(10, 10)], "building", 9001)
		var centre_origin := Vector2(10.5, 10.5)
		check(not grid.is_position_walkable_for(centre_origin, radius, "land", -1), "occupied centre is blocked")
		var centre_route: Array = finder.find_path(centre_origin, goal, "land", -1, radius)
		check(not centre_route.is_empty(), "blocked cell-centre origin escapes instead of no_path (native=%s)" % native)
		if not centre_route.is_empty():
			check(grid.is_position_walkable_for(centre_route[0], radius, "land", -1), "first escape waypoint is legal (native=%s)" % native)
			check(centre_route.back().distance_squared_to(goal) <= 0.0144, "escape route still reaches the goal (native=%s)" % native)
			var repeated: Array = finder.find_path(centre_origin, goal, "land", -1, radius)
			check(repeated == centre_route, "escape route is cached as a route, not as unreachable (native=%s)" % native)
		grid.release_occupant([Vector2i(10, 10)], "building", 9001)

		# 2. Off-centre origin inside the same occupied cell.
		grid.occupy([Vector2i(10, 10)], "building", 9002)
		var offcentre_origin := Vector2(10.2, 10.3)
		var offcentre_route: Array = finder.find_path(offcentre_origin, goal, "land", -1, radius)
		check(not offcentre_route.is_empty(), "off-centre origin in occupied cell escapes (native=%s)" % native)
		if not offcentre_route.is_empty():
			check(grid.is_position_walkable_for(offcentre_route[0], radius, "land", -1), "off-centre escape waypoint is legal (native=%s)" % native)
		grid.release_occupant([Vector2i(10, 10)], "building", 9002)

		# 3. Classic clipping: start cell legal, hull overlaps the neighbour.
		grid.occupy([Vector2i(11, 10)], "building", 9003)
		var clipping_origin := Vector2(10.95, 10.5)
		check(not grid.is_position_walkable_for(clipping_origin, radius, "land", -1), "clipping origin is blocked")
		var clipping_route: Array = finder.find_path(clipping_origin, goal, "land", -1, radius)
		check(not clipping_route.is_empty(), "clipping origin escapes through its cell centre (native=%s)" % native)
		if not clipping_route.is_empty():
			check(clipping_route[0].is_equal_approx(Vector2(10.5, 10.5)), "clipping escape retreats to the start cell centre (native=%s)" % native)
		grid.release_occupant([Vector2i(11, 10)], "building", 9003)

		# 4. A legal origin keeps the ordinary route semantics.
		var plain_route: Array = finder.find_path(Vector2(5.5, 5.5), goal, "land", -1, radius)
		check(not plain_route.is_empty() and plain_route.back().is_equal_approx(goal), "legal origin keeps exact goal (native=%s)" % native)
	for failure in failures:
		push_error(failure)
	print("Blocked-centre escape: %d failures" % failures.size())
	quit(0 if failures.is_empty() else 1)


func check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)