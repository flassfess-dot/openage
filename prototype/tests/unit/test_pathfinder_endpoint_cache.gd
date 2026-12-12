extends SceneTree

const Finder := preload("res://scripts/pathfinder.gd")
class CountingGrid:
	extends "res://scripts/navigation_grid.gd"
	var checks := 0
	func is_walkable_for(cell: Vector2i, domain: String = "land", restriction: int = -1) -> bool:
		checks += 1
		return super.is_walkable_for(cell, domain, restriction)
var failures: Array[String] = []

func _initialize() -> void:
	for native in [false, true]:
		var grid = CountingGrid.new(Vector2i(40, 40))
		grid.configure_terrain(func(_cell): return "grass")
		var finder = Finder.new(grid)
		finder.set_native_enabled(native)
		var start := Vector2(10.5, 10.5)
		var goal := Vector2(15.5, 10.5)
		var key: String = finder._world_key(start, goal, "land", -1, 0)
		check(not finder.find_path(start, goal).is_empty() and finder.cache.has(key), "route is warm before a local edit")
		grid.occupy([Vector2i(1, 1), Vector2i(9, 9)], "building", 99)
		finder._sync_route_revision()
		check(not finder.cache.has(key), "positive corner of a multi-cell edit invalidates a touching route")
		grid.release_occupant([Vector2i(1, 1), Vector2i(9, 9)], "building", 99)
		var near_edge := Vector2(0.00001, 4.5)
		var adjacent := Vector2(0.0000100001, 4.5)
		check(near_edge != adjacent and finder._world_key(start, near_edge, "land", -1, 0) != finder._world_key(start, adjacent, "land", -1, 0), "distinct coordinates near the map edge keep distinct keys")
		grid.checks = 0
		check(finder.find_path(Vector2(3.5, 3.5), Vector2(30.5, 30.5), "water").is_empty(), "land-only water request has no endpoint")
		var initial_checks: int = grid.checks
		check(initial_checks <= 1600, "endpoint search visits map cells once without scanning every ring interior")
		check(finder.find_path(Vector2(3.5, 3.5), Vector2(30.5, 30.5), "water").is_empty() and grid.checks == initial_checks and finder.cache_hits == 1, "repeated failed requests skip endpoint normalization completely")
		grid.configure_terrain(func(_cell): return "water")
		check(not finder.find_path(Vector2(3.5, 3.5), Vector2(30.5, 30.5), "water").is_empty(), "changed terrain invalidates the cached endpoint failure")
		# Sub-1e-4 distinct goals must not share a cache entry built for another
		# exact endpoint (former %.4f key quantization).
		var near_goal := Vector2(30.50001, 30.5)
		var near_route: Array = finder.find_path(Vector2(3.5, 3.5), near_goal, "water")
		check(not near_route.is_empty() and near_route.back() == near_goal, "near-distinct goal receives its own exact endpoint (native=%s)" % native)
		grid.occupy([Vector2i(30, 30)], "building", 100)
		var first: Array = finder.find_path(Vector2(3.5, 3.5), Vector2(30.5, 30.5), "water")
		var before: int = grid.checks
		check(not first.is_empty() and first.back() != Vector2(30.5, 30.5), "blocked endpoint still selects a legal nearest cell")
		check(finder.find_path(Vector2(3.5, 3.5), Vector2(30.5, 30.5), "water") == first and grid.checks == before, "cached successful requests also avoid repeating endpoint correction")
	for failure in failures:
		push_error(failure)
	print("Rejected path cache: %d failures" % failures.size())
	quit(0 if failures.is_empty() else 1)

func check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
