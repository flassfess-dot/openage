extends SceneTree

# Regression R15: the native raw-route cache invalidates by bounds, mirroring the
# script geometry journal. An off-route edit keeps warm routes; an on-route edit
# drops exactly the affected routes. The single-entry last-search cache follows
# the same rule.

const Grid := preload("res://scripts/navigation_grid.gd")
const Pathfinder := preload("res://scripts/pathfinder.gd")
var failures: Array[String] = []


func _initialize() -> void:
	if not ClassDB.class_exists("RoRPathKernel"):
		print("Native cache invalidation: skipped (extension unavailable)")
		quit(0)
		return
	var grid := Grid.new(Vector2i(32, 24))
	grid.configure_terrain(func(_cell): return "grass")
	var wall: Array = []
	for y in range(24):
		if y != 4:
			wall.append(Vector2i(15, y))
	grid.occupy(wall, "building", 1000)
	var finder := Pathfinder.new(grid)
	var kernel = finder._native_kernel_for("land", -1)
	kernel.configure_route_cache(true, true, false)
	var start := Vector2i(10, 12)
	var goal := Vector2i(20, 12)
	var old_path: PackedInt32Array = kernel.find_cell_path(start, goal, 0.0)
	check(not old_path.is_empty(), "fixture route exists through the upper gate")
	# Warm the single-entry cache with a repeat query.
	check(kernel.find_cell_path(start, goal, 0.0) == old_path, "repeat query hits the cached route")
	var stats: Dictionary = kernel.route_cache_stats()
	var invalidations_before := int(stats["invalidations"])
	# Off-route edit: open a shorter passage far from the old route's bounds.
	grid.release_occupant([Vector2i(15, 15)], "building", 1000)
	finder._native_kernel_for("land", -1)
	var retained: PackedInt32Array = kernel.find_cell_path(start, goal, 0.0)
	check(retained == old_path, "off-route edit retains the warm native route")
	stats = kernel.route_cache_stats()
	check(int(stats["invalidations"]) == invalidations_before, "off-route edit does not count a cache invalidation")
	check(int(stats["single_hits"]) >= 2, "single-entry cache survives the off-route edit")
	# A genuinely fresh kernel may use the new shortcut; the retained route stays valid.
	var fresh := Pathfinder.new(grid)
	var fresh_kernel = fresh._native_kernel_for("land", -1)
	var fresh_path: PackedInt32Array = fresh_kernel.find_cell_path(start, goal, 0.0)
	check(fresh_path != old_path, "fresh search uses the opened shortcut")
	check(not retained.is_empty(), "retained route is still a complete route")
	# On-route edit: block an early cell the old route actually traverses (not
	# the gate itself, so the goal stays reachable and the replan is meaningful).
	var route_cells: Array[Vector2i] = []
	for i in range(0, old_path.size(), 2):
		route_cells.append(Vector2i(old_path[i], old_path[i + 1]))
	var blocked_cell: Vector2i = route_cells[mini(2, route_cells.size() - 1)]
	grid.occupy([blocked_cell], "building", 2000)
	finder._native_kernel_for("land", -1)
	var replanned: PackedInt32Array = kernel.find_cell_path(start, goal, 0.0)
	check(not replanned.is_empty() and replanned != old_path, "on-route edit invalidates the affected native route")
	var still_valid := true
	for i in range(0, replanned.size(), 2):
		if Vector2i(replanned[i], replanned[i + 1]) == blocked_cell:
			still_valid = false
	check(still_valid, "replanned route avoids the newly occupied cell")
	stats = kernel.route_cache_stats()
	check(int(stats["invalidations"]) > invalidations_before, "on-route edit counts an invalidation")
	for failure in failures:
		push_error(failure)
	print("Native cache invalidation: %d failures" % failures.size())
	quit(0 if failures.is_empty() else 1)


func check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)