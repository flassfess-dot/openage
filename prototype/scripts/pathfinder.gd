class_name RoRPathfinder
const NativeMovementTask := preload("res://scripts/native_movement_task.gd")
var native_batch_results: Dictionary = {}
var native_movement_jobs: Array = []
var native_movement_job_by_unit: Dictionary = {}
var native_movement_coordinator: Variant = null
var skip_unused_combined_batches_enabled := true
var owner_movement_dispatch_enabled := OS.get_environment("ROR_DIAGNOSTIC_OWNER_MOVEMENT_DISPATCH") != "0"
var profile_owner_movement_dispatch := "--profile-movement-dispatch-alternatives" in OS.get_cmdline_user_args()
var owner_movement_dispatch_sequence := 0
var owner_movement_dispatch_tick := false
var owner_movement_dispatch_counts := {"owner_only":0,"batch_scan":0}
var profile_movement_batch_alternatives := "--profile-movement-batch-alternatives" in OS.get_cmdline_user_args()
var movement_batch_profile_sequence := 0
const MAX_MOVEMENT_JOBS := 4
const PathBatchTask := preload("res://scripts/path_batch_task.gd")
const PerformanceProbe := preload("res://scripts/performance_probe.gd")
const NavigationTaskData := preload("res://scripts/navigation_task_data.gd")

const MobileCollision := preload("res://scripts/mobile_collision.gd")

const CARDINAL_COST: float = 1.0
const DIAGONAL_COST: float = 1.41421356237
const MAX_ROUTE_CACHE_ENTRIES: int = 2048
const DIRECTIONS := [
	Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1),
	Vector2i(-1, 0),                         Vector2i(1, 0),
	Vector2i(-1, 1),  Vector2i(0, 1),  Vector2i(1, 1),
]

var task_topology_source: Variant = null
var task_topology_revision := -1
var task_topology_epoch := -1
var task_topology: Dictionary = {}
var grid
var cache: Dictionary = {}
var cell_cache: Dictionary = {}
var smoothed_cell_cache: Dictionary = {}
var geometry_metadata: Dictionary = {"world": {}, "cells": {}, "smooth": {}}
var fallback_components: Dictionary = {}
var resolved_endpoints: Dictionary = {}
var endpoint_cache_revision := -1
var route_cache_epoch := 0
var profile_cache_eviction := "--profile-route-cache-eviction" in OS.get_cmdline_user_args()
var cache_eviction_stats := {"calls":0,"reference_checks":0,"mismatches":0,"iterator_us":0,"keys_us":0,"entries_avoided":0}
var cache_hits: int = 0
var route_cache_revision: int = -1
var performance_probe: Variant = null
var native_enabled: bool = true
var native_position_batch_enabled := OS.get_environment("ROR_DIAGNOSTIC_DISABLE_POSITION_BATCH") != "1"
static var native_world_smoothing_default := true
var native_world_smoothing_enabled := native_world_smoothing_default
var native_world_finish_enabled := OS.get_environment("ROR_DIAGNOSTIC_DISABLE_WORLD_FINISH") != "1"
var native_world_finish_support := -1
var fast_direct_checks_enabled := true
var native_direct_check_support := -1
var profile_world_finish_alternatives := "--profile-world-route-finish-alternatives" in OS.get_cmdline_user_args()
var world_finish_profile_sequence := 0
var native_region_grouping_enabled := true
var native_available: bool = false
var native_kernels: Dictionary = {}
var native_movement_kernels_by_unit_id: Dictionary = {}
var native_shared_movement_kernel: Variant = null
var incremental_movement_enabled := true
var last_movement_snapshot_stats: Dictionary = {}
var native_movement_delta_enabled := OS.get_environment("ROR_DIAGNOSTIC_NATIVE_MOVEMENT_DELTA") != "0"
var native_movement_delta_support := -1
var profile_movement_delta := "--profile-movement-delta-alternatives" in OS.get_cmdline_user_args()
var movement_delta_sequence := 0
var movement_delta_tick_native := false
var movement_delta_counts := {"native":0,"script":0,"fallbacks":0}
var movement_delta_us := {"native":0,"script":0}
var native_movement_ids := PackedInt32Array()
var native_movement_positions := PackedVector2Array()
var native_movement_radii := PackedFloat32Array()
var native_movement_clearances := PackedFloat32Array()
var native_movement_priorities := PackedInt32Array()
var native_movement_health := PackedFloat32Array()
var native_movement_solid_animals := PackedByteArray()
var observed_path_query_microseconds: int = 0


func _init(navigation_grid = null) -> void:
	grid = navigation_grid
	native_available = ClassDB.class_exists("RoRPathKernel")


func set_performance_probe(probe: Variant) -> void:
	performance_probe = probe


func reset_path_query_tick_observation() -> void:
	observed_path_query_microseconds = 0


func path_query_tick_microseconds() -> int:
	return observed_path_query_microseconds


func clear_cache() -> void:
	finish_native_movement_batch()
	movement_owner = null
	movement_cursor = -1
	movement_epoch = -1
	movement_kernels.clear()
	movement_configuration_by_id.clear()
	movement_kernels_by_configuration.clear()
	movement_unit_kernels.clear()
	clear_route_cache()
	fallback_components.clear()
	route_cache_revision = -1
	native_kernels.clear()
	native_movement_kernels_by_unit_id.clear()
	native_shared_movement_kernel = null


func clear_route_cache() -> void:
	route_cache_epoch += 1
	cache.clear()
	resolved_endpoints.clear()
	endpoint_cache_revision = -1
	cell_cache.clear()
	smoothed_cell_cache.clear()
	geometry_metadata = {"world": {}, "cells": {}, "smooth": {}}
	cache_hits = 0


func begin_recovery_routes() -> Dictionary:
	# A congested actor needs fresh geometry for every route it tries, including
	# detours and alternative berths. Keep the owner's other routes off to the
	# side by reference while this synchronous recovery runs.
	var saved := {"grid": grid, "epoch": route_cache_epoch, "revision": route_cache_revision, "endpoint_revision": endpoint_cache_revision, "world": cache, "cells": cell_cache, "smooth": smoothed_cell_cache, "geometry": geometry_metadata, "endpoints": resolved_endpoints}
	cache = {}
	cell_cache = {}
	smoothed_cell_cache = {}
	resolved_endpoints = {}
	geometry_metadata = {"world": {}, "cells": {}, "smooth": {}}
	endpoint_cache_revision = -1
	return saved


func finish_recovery_routes(saved: Dictionary, profile: bool = false) -> int:
	if saved["grid"] != grid or saved["epoch"] != route_cache_epoch or saved["revision"] != grid.revision:
		return saved["world"].size() + saved["cells"].size() + saved["smooth"].size() if profile else 0
	var replaced := 0
	for name in ["world", "cells", "smooth"]:
		var refreshed := _geometry_bucket(name)
		var original: Dictionary = saved[name]
		if profile:
			for key in refreshed:
				if original.has(key): replaced += 1
		original.merge(refreshed, true)
		saved["geometry"][name].merge(geometry_metadata[name], true)
	cache = saved["world"]
	cell_cache = saved["cells"]
	smoothed_cell_cache = saved["smooth"]
	geometry_metadata = saved["geometry"]
	for name in ["world", "cells", "smooth"]:
		while _geometry_bucket(name).size() > MAX_ROUTE_CACHE_ENTRIES: _trim_geometry_cache(name)
	if saved["endpoint_revision"] == grid.revision:
		var refreshed_endpoints := resolved_endpoints
		resolved_endpoints = saved["endpoints"]
		endpoint_cache_revision = grid.revision
		for key in refreshed_endpoints:
			if resolved_endpoints.has(key): resolved_endpoints[key] = refreshed_endpoints[key]
			else: _remember_endpoint(key, refreshed_endpoints[key])
	return replaced


func set_native_enabled(enabled: bool) -> void:
	native_enabled = enabled


func uses_native_kernel() -> bool:
	return native_enabled and native_available


func is_position_walkable(position: Vector2, radius: float, domain: String = "land", restriction: int = -1) -> bool:
	if uses_native_kernel():
		var kernel = _native_kernel_for(domain, restriction)
		if kernel.has_method("is_position_walkable"): return kernel.is_position_walkable(position, radius)
	return grid.is_position_walkable_for(position, radius, domain, restriction)

func local_recovery_position(origin: Vector2, radius: float, known: PackedByteArray, neighbors: Array, spatial: Array, domain: String = "land", restriction: int = -1) -> Dictionary:
	if get_script().resource_path != "res://scripts/pathfinder.gd" or not uses_native_kernel(): return {}
	var kernel = _native_kernel_for(domain, restriction)
	if kernel.get_script() != null or not kernel.has_method("local_recovery_position"): return {}
	return kernel.local_recovery_position(origin, radius, known, neighbors, spatial)


func position_walkability(positions: Array[Vector2], radius: float, domain: String = "land", restriction: int = -1) -> PackedByteArray:
	if positions.is_empty(): return PackedByteArray()
	# Work-slot geometry is checked together against one synchronized mask.
	# No command or world mutation occurs between the former scalar queries.
	if native_position_batch_enabled and uses_native_kernel() and positions.size() <= 256:
		var kernel = _native_kernel_for(domain, restriction)
		if kernel.has_method("positions_walkable"):
			var result: PackedByteArray = kernel.positions_walkable(positions, radius)
			if result.size() == positions.size():
				if performance_probe != null: performance_probe.increment("navigation.position_batch_calls")
				return result
	var result := PackedByteArray()
	result.resize(positions.size())
	for index in range(positions.size()): result[index] = int(is_position_walkable(positions[index], radius, domain, restriction))
	return result

func is_segment_walkable(start: Vector2, finish: Vector2, radius: float, domain: String = "land", restriction: int = -1) -> bool:
	if uses_native_kernel():
		var kernel = _native_kernel_for(domain, restriction)
		if kernel.has_method("is_segment_walkable"): return kernel.is_segment_walkable(start, finish, radius)
	return grid.is_segment_walkable_for(start, finish, radius, domain, restriction)

func detached_task_topology() -> Dictionary:
	if task_topology_source != grid or task_topology_revision != int(grid.revision) or task_topology_epoch != int(grid.cache_epoch):
		var started := Time.get_ticks_usec() if performance_probe != null else 0
		var previous := task_topology if task_topology_source == grid else {}
		task_topology = NavigationTaskData.capture(grid, previous)
		task_topology_source = grid
		task_topology_revision = int(grid.revision)
		task_topology_epoch = int(grid.cache_epoch)
		if performance_probe != null:
			performance_probe.observe_microseconds("navigation.task_topology.capture", Time.get_ticks_usec() - started)
	return task_topology

func create_task_context(topology: Dictionary, configurations: Array, route_snapshot: Dictionary = {}):
	var private_grid = NavigationTaskData.create_grid(topology)
	var planner = get_script().new(private_grid)
	planner.native_enabled = native_enabled
	planner.native_world_smoothing_enabled = native_world_smoothing_enabled
	planner.native_world_finish_enabled = native_world_finish_enabled
	planner.route_cache_revision = int(private_grid.revision)
	# Completed cache geometry is copied once by the owner, then shared read-only.
	# Each context owns the dictionaries it inserts into or trims.
	planner.cache = route_snapshot.get("cache", {}).duplicate()
	planner.cell_cache = route_snapshot.get("cells", {}).duplicate()
	planner.smoothed_cell_cache = route_snapshot.get("smoothed", {}).duplicate()
	for category in planner.geometry_metadata:
		planner.geometry_metadata[category] = route_snapshot.get("geometry", {}).get(category, {}).duplicate()
	if uses_native_kernel():
		for configuration in configurations:
			var domain := String(configuration[0])
			var restriction := int(configuration[1])
			var kernel = _native_kernel_for(domain, restriction)
			if kernel.has_method("create_search_context"):
				planner.native_kernels["%s:%d" % [domain, restriction]] = kernel.create_search_context()
	return planner

func detached_route_caches() -> Dictionary:
	var data := {"cache": cache, "cells": cell_cache, "smoothed": smoothed_cell_cache, "geometry": geometry_metadata}
	return RoRIsolatedTaskData.seal(RoRIsolatedTaskData.copy(data))


func detached_route_caches_for(requests: Array) -> Dictionary:
	# Select using the same lookup order as find_path: an exact world hit skips
	# endpoint resolution; misses consult cell geometry at the resolved endpoint.
	# Unrelated historical routes never enter worker preparation.
	_sync_route_revision()
	var data := {"cache": {}, "cells": {}, "smoothed": {}, "geometry": {"world": {}, "cells": {}, "smooth": {}}, "required_keys": {"world": {}, "cells": {}, "smooth": {}}}
	for request in requests:
		var start_world: Vector2 = request["start"]
		var goal_world: Vector2 = request["goal"]
		var start := Vector2i(start_world.floor())
		var domain := String(request["domain"])
		var restriction := int(request["restriction"])
		var radius := float(request["clearance"])
		var world_key := _world_key(start_world, goal_world, domain, restriction, radius)
		data["required_keys"]["world"][world_key] = true
		if cache.has(world_key):
			data["cache"][world_key] = cache[world_key]
			data["geometry"]["world"][world_key] = geometry_metadata["world"].get(world_key, {})
			continue
		var goal := nearest_walkable(Vector2i(goal_world.floor()), domain, restriction, radius)
		if goal.x < 0:
			continue
		var cell_key := _cell_key(start, goal, domain, restriction, radius)
		for category in ["cells", "smooth"]:
			data["required_keys"][category][cell_key] = true
			var bucket := _geometry_bucket(category)
			if not bucket.has(cell_key):
				continue
			var target: String = "cells" if category == "cells" else "smoothed"
			data[target][cell_key] = bucket[cell_key]
			data["geometry"][category][cell_key] = geometry_metadata[category].get(cell_key, {})
	return RoRIsolatedTaskData.seal(RoRIsolatedTaskData.copy(data))


func _batch_may_evict_required_geometry(route_snapshot: Dictionary) -> bool:
	# Sequential FIFO eviction can turn a later hit into a fresh route. Retained
	# geometry can legitimately differ from a new search after an off-route map
	# edit, so preserve sequential order whenever the batch might evict a key it
	# needs. Otherwise worker subsets cannot fill, and ordered delta merges retain
	# the same first-insertion order, including repeated keys across chunks.
	for category in ["world", "cells", "smooth"]:
		var required: Dictionary = route_snapshot["required_keys"][category]
		var bucket := _geometry_bucket(category)
		var possible_insertions := 0
		for key in required:
			if not bucket.has(key):
				possible_insertions += 1
		var possible_evictions := maxi(0, bucket.size() + possible_insertions - MAX_ROUTE_CACHE_ENTRIES)
		for key in bucket:
			if possible_evictions <= 0:
				break
			if required.has(key):
				return true
			possible_evictions -= 1
	return false


func prepare_native_kernels_for_units(units: Array) -> void:
	if not uses_native_kernel():
		return
	var configurations: Dictionary = {}
	for unit in units:
		var movement_domain := String(unit.get("movement_domain", "land"))
		var restriction_id := int(unit.get("terrain_restriction", -1))
		configurations["%s:%d" % [movement_domain, restriction_id]] = [movement_domain, restriction_id]
	var keys := configurations.keys()
	keys.sort()
	for key in keys:
		var configuration: Array = configurations[key]
		_native_kernel_for(String(configuration[0]), int(configuration[1]))


var movement_world_ref: WeakRef
var movement_cursor := -1
var movement_epoch := -1
var movement_owner: Variant = null
var movement_kernels: Array = []
var movement_configuration_by_id: Dictionary = {}
var movement_kernels_by_configuration: Dictionary = {}
var movement_unit_kernels: Dictionary = {}

func configure_entity_change_source(world) -> void:
	if movement_world_ref == null or movement_world_ref.get_ref() != world:
		movement_world_ref = weakref(world)
		movement_cursor = -1
		movement_epoch = -1
		movement_owner = null
		movement_kernels.clear()
		movement_configuration_by_id.clear()
		movement_kernels_by_configuration.clear()

func prepare_native_movement_snapshot(units: Array) -> void:
	movement_delta_tick_native = false
	native_batch_results.clear()
	native_shared_movement_kernel = null
	native_movement_kernels_by_unit_id = {}
	if not uses_native_kernel() or units.is_empty(): return
	if units.size() > 65536:
		# Capacity overflow uses the complete current scalar movement path.
		movement_owner = null
		movement_kernels.clear()
		movement_configuration_by_id.clear()
		movement_kernels_by_configuration.clear()
		movement_unit_kernels.clear()
		return
	var world: Variant = movement_world_ref.get_ref() if movement_world_ref != null else null
	if world == null:
		# Standalone planners own a complete input rather than a world journal.
		movement_owner = _native_kernel_for(String(units[0]["movement_domain"]), int(units[0]["terrain_restriction"]))
		_record_movement_snapshot_stats(movement_owner.configure_movement_entities(units))
		for unit in units:
			var kernel = _native_kernel_for(String(unit["movement_domain"]), int(unit["terrain_restriction"]))
			kernel.share_movement_snapshot(movement_owner)
			native_movement_kernels_by_unit_id[int(unit["id"])] = kernel
		return
	var journal = world.entity_changes
	var delta: Dictionary = journal.read_changes_since(movement_cursor if movement_epoch == journal.epoch else -1)
	var rebuild: bool = movement_owner == null or bool(delta["full"])
	var changed: Array = []
	var delta_started := Time.get_ticks_usec() if performance_probe != null or profile_movement_delta else 0
	if native_movement_delta_support < 0 and movement_owner != null: native_movement_delta_support = int(movement_owner.has_method("collect_movement_delta"))
	var native_delta: bool = native_movement_delta_enabled and native_movement_delta_support == 1 and movement_owner != null
	if profile_movement_delta:
		movement_delta_sequence += 1
		native_delta = native_delta and ((movement_delta_sequence * 1103515245 + 12345) & 0xffff) >= 32768
	# Release duplicate generation references before the owner patches its
	# numeric body table. A genuine worker reader still forces copy-on-write.
	for kernel in movement_kernels:
		if kernel != movement_owner: kernel.release_movement_snapshot()
	var applied: Dictionary = {}
	var fused_delta: bool = native_delta and not rebuild and not profile_movement_delta and movement_owner.has_method("apply_movement_journal")
	if fused_delta:
		applied = movement_owner.apply_movement_journal(delta, world.units_by_id)
		rebuild = applied.is_empty()
	elif native_delta:
		var movement_delta: Array = movement_owner.collect_movement_delta(delta, world.units_by_id, movement_configuration_by_id)
		if movement_delta.size() == 2:
			changed = movement_delta[0]
			rebuild = rebuild or bool(movement_delta[1])
		else:
			movement_delta_counts["fallbacks"] += 1
			native_delta = false
	if not native_delta:
		for id in delta["ids"]:
			var mask := int(delta["masks"][id])
			if mask & 1 and (world.units_by_id.has(id) or movement_configuration_by_id.has(id)): rebuild = true
			var unit: Variant = world.find_unit(int(id))
			if unit != null and mask & (2 | 4 | 8 | 128):
				changed.append(unit)
				var configuration := "%s:%d" % [String(unit["movement_domain"]), int(unit["terrain_restriction"])]
				if movement_configuration_by_id.get(int(id), "") != configuration: rebuild = true
	movement_delta_counts["native" if native_delta else "script"] += 1
	movement_delta_tick_native = native_delta
	if profile_movement_delta: movement_delta_us["native" if native_delta else "script"] += Time.get_ticks_usec() - delta_started
	if performance_probe != null: performance_probe.observe_microseconds("simulation.movement.delta.native" if native_delta else "simulation.movement.delta.script", Time.get_ticks_usec() - delta_started)
	# Direct world updates also use this entry point. Retained movement kernels
	# must observe removed resources and new buildings without another path query.
	for key in movement_kernels_by_configuration:
		var configuration := String(key).rsplit(":", true, 1)
		_native_kernel_for(configuration[0], int(configuration[1]))
	if rebuild:
		movement_configuration_by_id.clear()
		movement_kernels_by_configuration.clear()
		for unit in units:
			var key := "%s:%d" % [String(unit["movement_domain"]), int(unit["terrain_restriction"])]
			movement_configuration_by_id[int(unit["id"])] = key
			if not movement_kernels_by_configuration.has(key): movement_kernels_by_configuration[key] = _native_kernel_for(String(unit["movement_domain"]), int(unit["terrain_restriction"]))
		var keys: Array = movement_kernels_by_configuration.keys()
		keys.sort()
		movement_owner = movement_kernels_by_configuration[keys[0]]
		_record_movement_snapshot_stats(movement_owner.configure_movement_entities(units, false))
		movement_kernels = movement_kernels_by_configuration.values()
		movement_unit_kernels.clear()
		for id in movement_configuration_by_id: movement_unit_kernels[id] = movement_kernels_by_configuration[movement_configuration_by_id[id]]
	elif fused_delta:
		_record_movement_snapshot_stats(applied)
	else:
		_record_movement_snapshot_stats(movement_owner.update_movement_entities(changed))
	for kernel in movement_kernels:
		if kernel != movement_owner: kernel.share_movement_snapshot(movement_owner)
	if movement_kernels.size() == 1: native_shared_movement_kernel = movement_owner
	else:
		native_movement_kernels_by_unit_id = movement_unit_kernels
	movement_cursor = int(delta["revision"])
	movement_epoch = int(journal.epoch)


func _record_movement_snapshot_stats(stats: Dictionary) -> void:
	last_movement_snapshot_stats = stats
	if performance_probe != null:
		for key in stats:
			performance_probe.increment("movement.snapshot." + String(key), int(stats[key]))


func has_native_movement_for(unit_id: int) -> bool:
	# Snapshot preparation clears both stores whenever native execution is
	# unavailable, so the hot per-unit query needs no repeated capability checks.
	return native_shared_movement_kernel != null or native_movement_kernels_by_unit_id.has(unit_id)


func prepare_native_movement_batch(units: Array, delta: float, coordinator, excluded_ids: Dictionary = {}, combined_motion: bool = false) -> void:
	var skip_combined := combined_motion and skip_unused_combined_batches_enabled
	owner_movement_dispatch_tick = skip_combined and owner_movement_dispatch_enabled
	if profile_owner_movement_dispatch:
		owner_movement_dispatch_sequence += 1
		owner_movement_dispatch_tick = owner_movement_dispatch_tick and ((owner_movement_dispatch_sequence * 1103515245 + 12345) & 0xffff) >= 32768
	if profile_movement_batch_alternatives and performance_probe != null:
		movement_batch_profile_sequence += 1
		skip_combined = skip_combined and movement_batch_profile_sequence % 2 == 0
	var started := Time.get_ticks_usec() if performance_probe != null else 0
	_prepare_native_movement_batch(units, delta, coordinator, excluded_ids, skip_combined, owner_movement_dispatch_tick)
	owner_movement_dispatch_counts["owner_only" if owner_movement_dispatch_tick else "batch_scan"] += 1
	if performance_probe != null:
		performance_probe.observe_microseconds("simulation.movement.batch_prepare.%s" % ("combined" if skip_combined else "legacy"), Time.get_ticks_usec() - started)


func _prepare_native_movement_batch(units: Array, delta: float, coordinator, excluded_ids: Dictionary, combined_motion: bool, owner_dispatch_only: bool = false) -> void:
	finish_native_movement_batch()
	native_batch_results.clear()
	# The combined ordered actor pass owns movement for this tick. Its scalar
	# fallbacks call the same pure velocity kernel directly if needed; the batch
	# pre-scan duplicates work even when it ends up submitting no worker jobs.
	# Join/discard the previous generation above, then skip the entire pre-scan.
	if owner_dispatch_only: return
	if not coordinator.is_enabled("movement") or units.size() < 64:
		return
	var groups: Dictionary = {}
	var skipped_combined := 0
	for unit in units:
		var unit_id := int(unit["id"])
		# The combined owner-thread step never consumes a batch velocity. Avoid
		# capturing and calculating that same movement a second time. If its
		# later eligibility changes, calculate_native_movement still falls back
		# to the unchanged pure kernel on the owner.
		if combined_motion and int(unit.get("stuck_ticks", 0)) < 29:
			skipped_combined += 1
			continue
		if unit.get("path", []).is_empty() or float(unit.get("hp", 0.0)) <= 0.0 or bool(unit.get("formation_shared_motion", false)) or int(unit.get("formation_group_id", -1)) >= 0 or excluded_ids.has(unit_id) or Vector2(unit["target"]).distance_squared_to(Vector2(unit["pos"])) < 0.001225:
			continue
		var kernel = native_shared_movement_kernel if native_shared_movement_kernel != null else native_movement_kernels_by_unit_id.get(unit_id)
		# Older extensions keep the safe owner-thread calculation.
		if kernel == null or not kernel.has_method("create_movement_context") or not kernel.has_method("calculate_movement_from"):
			continue
		var key: int = kernel.get_instance_id()
		if not groups.has(key):
			groups[key] = {"kernel": kernel, "requests": []}
		groups[key]["requests"].append({"id": unit_id, "pos": unit["pos"], "target": unit["target"], "speed": unit["speed"], "scale": unit["cohesion_speed_scale"], "delta": delta, "revision": kernel.get_revision()})
	var candidate_count := 0
	if performance_probe != null: performance_probe.increment("movement.batch_combined_skipped", skipped_combined)
	for group in groups.values():
		candidate_count += group["requests"].size()
	if candidate_count < 64:
		return
	native_movement_coordinator = coordinator
	for group in groups.values():
		var context = group["kernel"].create_movement_context()
		var chunk_size := maxi(32, ceili(float(group["requests"].size()) / 4.0))
		# The original ordered loop calculates the first chunk on the owner
		# while workers prepare later units. This gives jobs useful headroom.
		for first in range(chunk_size, group["requests"].size(), chunk_size):
			if native_movement_jobs.size() >= MAX_MOVEMENT_JOBS:
				return
			var job := NativeMovementTask.new()
			job.kernel = context
			var input := {"requests": group["requests"].slice(first, mini(first + chunk_size, group["requests"].size()))}
			var request_id: int = coordinator.submit("movement", input, job.run, -1, -1, {}, true)
			if request_id < 0:
				continue
			var record := {"request_id": request_id, "requests": input["requests"], "collected": false}
			native_movement_jobs.append(record)
			for request in input["requests"]:
				native_movement_job_by_unit[int(request["id"])] = record


func _poll_native_movement(unit_id: int) -> void:
	var job: Dictionary = native_movement_job_by_unit.get(unit_id, {})
	if job.is_empty() or bool(job["collected"]) or native_movement_coordinator == null:
		return
	var collected: Dictionary = native_movement_coordinator.collect(int(job["request_id"]), false)
	if collected.is_empty():
		return
	job["collected"] = true
	var output: Array = collected["data"].get("results", [])
	if output.size() != job["requests"].size():
		return
	for index in range(output.size()):
		var request: Dictionary = job["requests"][index]
		native_batch_results[int(request["id"])] = {"request": request, "result": output[index]}


func finish_native_movement_batch() -> void:
	if native_movement_coordinator != null:
		for job in native_movement_jobs:
			if not bool(job["collected"]):
				native_movement_coordinator.discard(int(job["request_id"]))
	native_movement_jobs.clear()
	native_movement_job_by_unit.clear()
	native_batch_results.clear()
	native_movement_coordinator = null


func calculate_native_movement(unit: Dictionary, target: Vector2, delta: float) -> Vector4:
	_poll_native_movement(int(unit["id"]))
	var batch: Dictionary = native_batch_results.get(int(unit["id"]), {})
	if not batch.is_empty():
		var request: Dictionary = batch["request"]
		var current_kernel = native_shared_movement_kernel if native_shared_movement_kernel != null else native_movement_kernels_by_unit_id.get(int(unit["id"]))
		if current_kernel != null and int(request["revision"]) == int(current_kernel.get_revision()) and request["pos"] == unit["pos"] and request["target"] == target and float(request["speed"]) == float(unit["speed"]) and float(request["scale"]) == float(unit["cohesion_speed_scale"]) and float(request["delta"]) == delta:
			return batch["result"]
	var kernel = native_shared_movement_kernel
	if kernel == null:
		kernel = native_movement_kernels_by_unit_id.get(int(unit["id"]))
	if kernel == null:
		return Vector4(0.0, 0.0, -1.0, 0.0)
	if kernel.has_method("calculate_movement_from"):
		return kernel.calculate_movement_from(int(unit["id"]), unit["pos"], target, float(unit["speed"]), float(unit["cohesion_speed_scale"]), delta)
	return kernel.calculate_movement(
		int(unit["id"]),
		target,
		float(unit["speed"]),
		float(unit["cohesion_speed_scale"]),
		delta
	)


func find_paths_batch(requests: Array, coordinator) -> Array:
	if requests.size() < 4 or requests.size() >= MAX_ROUTE_CACHE_ENTRIES or not coordinator.is_enabled("navigation_paths") or not uses_native_kernel():
		var sequential: Array = []
		for request in requests:
			sequential.append(find_path(request["start"], request["goal"], String(request["domain"]), int(request["restriction"]), float(request["clearance"])))
		return sequential
	_sync_route_revision()
	# Limit the base A* arrays across all requested domain/restriction contexts.
	# Frontier and bounded connectivity caches are additional allocations.
	var cells: int = grid.size.x * grid.size.y
	var configurations: Dictionary = {}
	for request in requests:
		configurations["%s:%d" % [request["domain"], request["restriction"]]] = true
	var arrays_per_worker := maxi(1, configurations.size())
	var width := mini(4, mini(maxi(1, OS.get_processor_count() - 2), maxi(1, int(67108864 / maxi(1, cells * 16 * arrays_per_worker)))))
	if width <= 1 or cells * 16 * arrays_per_worker > 67108864:
		var sequential: Array = []
		for request in requests:
			sequential.append(find_path(request["start"], request["goal"], String(request["domain"]), int(request["restriction"]), float(request["clearance"])))
		return sequential
	var batch_started := Time.get_ticks_usec() if performance_probe != null else 0
	var previous_observed := observed_path_query_microseconds
	var route_snapshot := detached_route_caches_for(requests)
	if _batch_may_evict_required_geometry(route_snapshot):
		var sequential: Array = []
		for request in requests:
			sequential.append(find_path(request["start"], request["goal"], String(request["domain"]), int(request["restriction"]), float(request["clearance"])))
		return sequential
	var topology := detached_task_topology()
	var chunks: Array = []
	var ids: Array[int] = []
	var jobs: Array = []
	var chunk_size := maxi(1, ceili(float(requests.size()) / float(width)))
	for first in range(0, requests.size(), chunk_size):
		var input := {"requests": requests.slice(first, mini(requests.size(), first + chunk_size))}
		var needed: Dictionary = {}
		for request in input["requests"]:
			needed["%s:%d" % [request["domain"], request["restriction"]]] = [request["domain"], request["restriction"]]
		var private_planner = create_task_context(topology, needed.values(), route_snapshot)
		if performance_probe != null:
			private_planner.set_performance_probe(PerformanceProbe.new(performance_probe.sample_limit))
		var job := PathBatchTask.new()
		job.planner = private_planner
		jobs.append(job)
		chunks.append(input)
		# Reserve the last chunk for the owner instead of idling at the barrier.
		ids.append(coordinator.submit("navigation_paths", input, job.run, -1, -1, {"topology": grid.revision}, true) if first + chunk_size < requests.size() else -1)
	var owner_index := jobs.size() - 1
	var owner_output: Dictionary = jobs[owner_index].run(chunks[owner_index])
	var result: Array = []
	for index in range(ids.size()):
		var collected: Dictionary = {"data": owner_output} if index == owner_index else (coordinator.collect(ids[index], true, {"topology": grid.revision}) if ids[index] >= 0 else {})
		var output: Dictionary = collected.get("data", {})
		if output.is_empty():
			var fallback: Array = []
			for request in chunks[index]["requests"]:
				fallback.append(find_path(request["start"], request["goal"], String(request["domain"]), int(request["restriction"]), float(request["clearance"])))
			result.append_array(fallback)
			continue
		result.append_array(output["paths"])
		cache_hits += int(output.get("hits", 0))
		cache.merge(output["cache"], true)
		cell_cache.merge(output["cells"], true)
		smoothed_cell_cache.merge(output["smoothed"], true)
		for category in geometry_metadata:
			geometry_metadata[category].merge(output["geometry"][category], true)
			while _geometry_bucket(String(category)).size() > MAX_ROUTE_CACHE_ENTRIES:
				_trim_geometry_cache(String(category))
		if performance_probe != null:
			# Only detached numbers cross the barrier. Workers never update the
			# owner's probe; merge individual observations in request order.
			for metric in output.get("samples", {}):
				for duration in output["samples"][metric]:
					performance_probe.observe_microseconds(String(metric), int(duration))
			for counter in output.get("counters", {}):
				performance_probe.increment(String(counter), int(output["counters"][counter]))
			performance_probe.observe_microseconds("navigation.path_batch.worker", int(collected.get("worker_us", 0)))
	if performance_probe != null:
		# Tick accounting uses elapsed owner time, not concurrent CPU sums.
		observed_path_query_microseconds = previous_observed + Time.get_ticks_usec() - batch_started
	return result

func find_path(start_world: Vector2, goal_world: Vector2, movement_domain: String = "land", restriction_id: int = -1, clearance_radius: float = 0.0) -> Array[Vector2]:
	var started := Time.get_ticks_usec() if performance_probe != null else 0
	if performance_probe != null:
		performance_probe.increment("navigation.path_queries")
	# Keep valid geometry across unrelated map edits; failed routes depend on
	# global connectivity and are invalidated on every topology change.
	_sync_route_revision()
	var start := Vector2i(floori(start_world.x), floori(start_world.y))
	var requested_goal := Vector2i(floori(goal_world.x), floori(goal_world.y))
	# Resolving a blocked endpoint can visit the entire map. The requested
	# endpoint and topology already determine that result, including failure.
	var key := _world_key(start_world, goal_world, movement_domain, restriction_id, clearance_radius)
	if cache.has(key):
		cache_hits += 1
		var cached_path: Array[Vector2] = []
		cached_path.assign(cache[key])
		if performance_probe != null: performance_probe.observe_microseconds("navigation.world_cache_hit", Time.get_ticks_usec() - started)
		return _finish_path_observation(started, cached_path, true)
	# Keys include exact world-space endpoints. In a long, otherwise static
	# match most routes are unique; topology revision alone cannot bound them.
	# Keep the last full cache until after its final possible hit.
	_trim_geometry_cache("world")
	var stage_started := Time.get_ticks_usec() if performance_probe != null else 0
	var goal := nearest_walkable(requested_goal, movement_domain, restriction_id, clearance_radius)
	if performance_probe != null: performance_probe.observe_microseconds("navigation.world_endpoint", Time.get_ticks_usec() - stage_started)
	if goal.x < 0:
		cache[key] = []
		_record_geometry("world", key, [], start, requested_goal, clearance_radius)
		return _finish_path_observation(started, [], false)
	var smoothed: Array[Vector2i]
	var direct_path := false
	stage_started = Time.get_ticks_usec() if performance_probe != null else 0
	if uses_native_kernel():
		var native_result := _find_native_smoothed_cell_path(start, goal, movement_domain, restriction_id, clearance_radius)
		smoothed = native_result["path"]
		direct_path = bool(native_result["direct"])
	else:
		var cells := direct_cell_path(start, goal, movement_domain, restriction_id, clearance_radius)
		direct_path = not cells.is_empty()
		if not direct_path:
			cells = find_cell_path(start, goal, movement_domain, restriction_id, clearance_radius)
		if direct_path and cells.size() > 1:
			smoothed = [cells[0], cells[cells.size() - 1]]
		else:
			smoothed = smooth_cells(cells, movement_domain, restriction_id, clearance_radius)
	if performance_probe != null: performance_probe.observe_microseconds("navigation.world_cell_route", Time.get_ticks_usec() - stage_started)
	if smoothed.is_empty():
		cache[key] = []
		_record_geometry("world", key, [], start, requested_goal, clearance_radius)
		return _finish_path_observation(started, [], false)
	if direct_path and performance_probe != null:
		performance_probe.increment("navigation.direct_path_hits")
	stage_started = Time.get_ticks_usec() if performance_probe != null else 0
	var use_native_finish: bool = native_world_finish_enabled and native_world_smoothing_enabled and uses_native_kernel() and native_world_finish_support == 1
	if profile_world_finish_alternatives and performance_probe != null:
		world_finish_profile_sequence += 1
		use_native_finish = use_native_finish and world_finish_profile_sequence % 2 == 0
	var result: Array[Vector2] = []
	var finish_started := Time.get_ticks_usec() if performance_probe != null else 0
	if use_native_finish:
		var kernel = _native_kernel_for(movement_domain, restriction_id)
		var packed: PackedVector2Array = kernel.finish_world_path(start_world, goal_world, goal, smoothed, clearance_radius)
		for point in packed: result.append(point)
	else:
		result = _finish_world_path_script(start_world, goal_world, start, goal, requested_goal, smoothed, clearance_radius, movement_domain, restriction_id)
	if performance_probe != null: performance_probe.observe_microseconds("navigation.world_finish.native" if use_native_finish else "navigation.world_finish.script", Time.get_ticks_usec() - finish_started)
	cache[key] = result.duplicate()
	_record_geometry("world", key, result, start, requested_goal, clearance_radius)
	# Opening a closer endpoint can occur outside the previous route bounds.
	geometry_metadata["world"][key]["global"] = goal != requested_goal
	if performance_probe != null: performance_probe.observe_microseconds("navigation.world_finish", Time.get_ticks_usec() - stage_started)
	return _finish_path_observation(started, result, false)


func _finish_world_path_script(start_world: Vector2, goal_world: Vector2, start: Vector2i, goal: Vector2i, requested_goal: Vector2i, smoothed: Array[Vector2i], clearance_radius: float, movement_domain: String, restriction_id: int) -> Array[Vector2]:
	var result: Array[Vector2] = []
	for index in range(1, smoothed.size()):
		var cell: Vector2i = smoothed[index]
		result.append(Vector2(cell) + Vector2(0.5, 0.5))
	if result.is_empty():
		var same_cell_destination := goal_world if goal == requested_goal else Vector2(goal) + Vector2(0.5, 0.5)
		if start_world.distance_squared_to(same_cell_destination) > 0.0001:
			result.append(same_cell_destination)
	if goal == requested_goal and not result.is_empty() and is_position_walkable(goal_world, clearance_radius, movement_domain, restriction_id):
		var before_goal := result[result.size() - 2] if result.size() > 1 else start_world
		if result[-1].is_equal_approx(goal_world) or is_segment_walkable(before_goal, goal_world, clearance_radius, movement_domain, restriction_id):
			result[result.size() - 1] = goal_world
		elif not result[-1].is_equal_approx(goal_world):
			result.append(goal_world)
	# Cell smoothing assumes a centred origin. A worker leaving its off-centre
	# work slot can otherwise cut through the obstacle beside its starting cell.
	var start_center := Vector2(start) + Vector2(0.5, 0.5)
	if not result.is_empty() and not start_world.is_equal_approx(start_center) and not is_segment_walkable(start_world, result[0], clearance_radius, movement_domain, restriction_id):
		result.push_front(start_center)
	if not result.is_empty() and not _world_route_is_clear(start_world, result, clearance_radius, movement_domain, restriction_id):
		var swept_started := Time.get_ticks_usec() if performance_probe != null else 0
		result = _swept_world_route(start_world, result.back(), start, goal, clearance_radius, movement_domain, restriction_id)
		if performance_probe != null: performance_probe.observe_microseconds("navigation.world_swept", Time.get_ticks_usec() - swept_started)
	return result


func _world_route_is_clear(origin: Vector2, route: Array[Vector2], radius: float, domain: String, restriction: int) -> bool:
	var cursor := origin
	var escaped_start := not is_position_walkable(origin, radius, domain, restriction)
	for index in range(route.size()):
		# Legacy overlapping starts retain the existing gradual escape to their
		# cell centre. Every subsequent segment must fit the complete footprint.
		if not (index == 0 and escaped_start) and not is_segment_walkable(cursor, route[index], radius, domain, restriction):
			return false
		cursor = route[index]
	return true


func _swept_world_route(origin: Vector2, destination: Vector2, start: Vector2i, goal: Vector2i, radius: float, domain: String, restriction: int) -> Array[Vector2]:
	# Grid-line smoothing can miss a circle clipping the edge of a one-cell
	# passage. Reuse the cell route and smooth its actual world-space segments,
	# with the same swept-footprint predicate used by movement and corner skips.
	var cells: Array[Vector2i] = find_cell_path(start, goal, domain, restriction, radius)
	var candidates: Array[Vector2] = []
	if cells.is_empty(): return candidates
	var origin_blocked := not is_position_walkable(origin, radius, domain, restriction)
	var start_center := Vector2(start) + Vector2(0.5, 0.5)
	# A blocked origin escapes to the first legal candidate. When the start cell
	# itself is occupied (a building raised over the unit), its centre is not a
	# legal escape point; the route leaves through the next cell instead.
	if not origin.is_equal_approx(start_center) and (not origin_blocked or is_position_walkable(start_center, radius, domain, restriction)):
		candidates.append(start_center)
	for index in range(1, cells.size()): candidates.append(Vector2(cells[index]) + Vector2(0.5, 0.5))
	if candidates.is_empty() or not candidates.back().is_equal_approx(destination): candidates.append(destination)
	var result: Array[Vector2] = []
	if native_world_smoothing_enabled and uses_native_kernel():
		var kernel = _native_kernel_for(domain, restriction)
		if kernel.has_method("smooth_swept_world_path"):
			var packed: PackedVector2Array = kernel.smooth_swept_world_path(origin, PackedVector2Array(candidates), radius, start_center)
			for point in packed: result.append(point)
			return result
	var cursor := origin
	var first := 0
	if origin_blocked:
		# Mirror _world_route_is_clear: the first leg from an overlapped origin
		# is an escape hop. Its endpoint must itself be legal; later legs keep
		# the complete swept-footprint requirement.
		if candidates.is_empty() or not is_position_walkable(candidates[0], radius, domain, restriction): return []
		result.append(candidates[0])
		cursor = candidates[0]
		first = 1
	while first < candidates.size():
		var selected := -1
		for index in range(candidates.size() - 1, first - 1, -1):
			if is_segment_walkable(cursor, candidates[index], radius, domain, restriction):
				selected = index
				break
		if selected < 0: return []
		cursor = candidates[selected]
		result.append(cursor)
		first = selected + 1
	return result


func _finish_path_observation(started: int, path: Array[Vector2], cache_hit: bool) -> Array[Vector2]:
	if performance_probe != null:
		var elapsed := Time.get_ticks_usec() - started
		observed_path_query_microseconds += elapsed
		performance_probe.observe_microseconds("navigation.path_query", elapsed)
		if cache_hit:
			performance_probe.increment("navigation.path_cache_hits")
		if path.is_empty():
			performance_probe.increment("navigation.path_unreachable")
	return path


func _geometry_bucket(name: String) -> Dictionary:
	return cache if name == "world" else (cell_cache if name == "cells" else smoothed_cell_cache)


func _sync_route_revision() -> void:
	if grid.revision == route_cache_revision:
		return
	var revision_started := Time.get_ticks_usec() if performance_probe != null else 0
	var changed: Variant = grid.changed_cells_since(route_cache_revision) if route_cache_revision >= 0 and grid.has_method("changed_cells_since") else null
	# Localized edits invalidate only intersecting routes. A union rect rejects
	# the overwhelming majority of records in O(1) before the per-cell scan.
	var changed_rect := Rect2i()
	var changed_blocks: Dictionary = {}
	if changed != null:
		var first := true
		for cell_value in changed:
			var cell: Vector2i = cell_value
			if first:
				changed_rect = Rect2i(cell, Vector2i.ONE)
				first = false
			else:
				changed_rect = changed_rect.merge(Rect2i(cell, Vector2i.ONE))
			changed_blocks[Vector2i(cell.x >> 2, cell.y >> 2)] = true
	for name in ["world", "cells", "smooth"]:
		var bucket := _geometry_bucket(name)
		var metadata: Dictionary = geometry_metadata[name]
		for key in bucket.keys():
			var record: Dictionary = metadata.get(key, {})
			var invalid: bool = changed == null or record.is_empty() or bool(record.get("empty", true)) or bool(record.get("global", false))
			if not invalid:
				var bounds: Rect2i = record["bounds"]
				if not bounds.intersects(changed_rect):
					continue
				var overlap := bounds.intersection(changed_rect)
				var block_minimum := Vector2i(overlap.position.x >> 2, overlap.position.y >> 2)
				var block_maximum := Vector2i((overlap.end.x - 1) >> 2, (overlap.end.y - 1) >> 2)
				var block_hit := false
				for by in range(block_minimum.y, block_maximum.y + 1):
					for bx in range(block_minimum.x, block_maximum.x + 1):
						if changed_blocks.has(Vector2i(bx, by)):
							block_hit = true
							break
					if block_hit: break
				if block_hit:
					for cell in changed:
						if bounds.has_point(cell):
							invalid = true
							break
			if invalid:
				bucket.erase(key)
				metadata.erase(key)
	fallback_components.clear()
	route_cache_revision = grid.revision
	if performance_probe != null: performance_probe.observe_microseconds("navigation.geometry_revision_sync", Time.get_ticks_usec() - revision_started)


func _trim_geometry_cache(name: String) -> void:
	var bucket := _geometry_bucket(name)
	if profile_cache_eviction: cache_eviction_stats["peak_" + name] = maxi(int(cache_eviction_stats.get("peak_" + name, 0)), bucket.size())
	if bucket.size() >= MAX_ROUTE_CACHE_ENTRIES:
		var oldest: Variant
		if profile_cache_eviction:
			cache_eviction_stats["calls"] += 1
			cache_eviction_stats["entries_avoided"] += bucket.size()
		if profile_cache_eviction and int(cache_eviction_stats["reference_checks"]) < 1024:
			var legacy: Variant
			var started := Time.get_ticks_usec()
			if int(cache_eviction_stats["reference_checks"]) % 2 == 0:
				legacy = bucket.keys()[0]
				cache_eviction_stats["keys_us"] += Time.get_ticks_usec() - started
				started = Time.get_ticks_usec()
				for key in bucket: oldest = key; break
				cache_eviction_stats["iterator_us"] += Time.get_ticks_usec() - started
			else:
				for key in bucket: oldest = key; break
				cache_eviction_stats["iterator_us"] += Time.get_ticks_usec() - started
				started = Time.get_ticks_usec()
				legacy = bucket.keys()[0]
				cache_eviction_stats["keys_us"] += Time.get_ticks_usec() - started
			cache_eviction_stats["reference_checks"] += 1
			if oldest != legacy:
				cache_eviction_stats["mismatches"] += 1
				oldest = legacy
		else:
			# Dictionary iteration and keys() share insertion order. Finish the
			# iterator before erasing, and avoid allocating all 2048 keys.
			for key in bucket: oldest = key; break
		bucket.erase(oldest)
		geometry_metadata[name].erase(oldest)


func _record_geometry(name: String, key: String, path: Array, start: Vector2i, goal: Vector2i, radius: float) -> void:
	var minimum := Vector2i(mini(start.x, goal.x), mini(start.y, goal.y))
	var maximum := Vector2i(maxi(start.x, goal.x), maxi(start.y, goal.y))
	for point in path:
		var cell := Vector2i(floori(point.x), floori(point.y))
		minimum = Vector2i(mini(minimum.x, cell.x), mini(minimum.y, cell.y))
		maximum = Vector2i(maxi(maximum.x, cell.x), maxi(maximum.y, cell.y))
	var margin := Vector2i.ONE * (ceili(radius) + 1)
	geometry_metadata[name][key] = {"bounds": Rect2i(minimum - margin, maximum - minimum + Vector2i.ONE + margin * 2), "empty": path.is_empty()}


func _cell_key(start: Vector2i, goal: Vector2i, domain: String, restriction: int, radius: float) -> String:
	return "%s:%d:%.8f:%d:%d:%d:%d" % [domain, restriction, radius, start.x, start.y, goal.x, goal.y]


func _world_key(start: Vector2, goal: Vector2, domain: String, restriction: int, radius: float) -> String:
	# Preserve distinct Vector2 endpoints even where decimal rounding collapses
	# adjacent coordinates near the origin.
	return "%s:%d:%.8f:%s" % [domain, restriction, radius, PackedVector2Array([start, goal]).to_byte_array().hex_encode()]


func find_cell_path(start: Vector2i, goal: Vector2i, movement_domain: String = "land", restriction_id: int = -1, clearance_radius: float = 0.0) -> Array[Vector2i]:
	_sync_route_revision()
	var key := _cell_key(start, goal, movement_domain, restriction_id, clearance_radius)
	if cell_cache.has(key):
		if performance_probe != null: performance_probe.increment("navigation.cell_cache_hits")
		var cached: Array[Vector2i] = []
		cached.assign(cell_cache[key])
		return cached
	var path := _search_cell_path(start, goal, movement_domain, restriction_id, clearance_radius)
	_trim_geometry_cache("cells")
	cell_cache[key] = path.duplicate()
	_record_geometry("cells", key, path, start, goal, clearance_radius)
	return path


func component_id(cell: Vector2i, domain: String = "land", restriction: int = -1, radius: float = 0.0) -> int:
	if grid == null or not grid.contains(cell): return -1
	if uses_native_kernel(): return int(_native_kernel_for(domain, restriction).component_id(cell, radius))
	_sync_route_revision()
	var key := "%s:%d:%.8f" % [domain, restriction, radius]
	if not fallback_components.has(key):
		if fallback_components.size() >= 16: fallback_components.clear()
		var labels := PackedInt32Array()
		labels.resize(grid.size.x * grid.size.y)
		labels.fill(-1)
		for index in range(labels.size()):
			var origin := Vector2i(index % grid.size.x, index / grid.size.x)
			if labels[index] >= 0 or not _cell_walkable(origin, domain, restriction, radius): continue
			var queue: Array[Vector2i] = [origin]
			labels[index] = index
			var cursor := 0
			while cursor < queue.size():
				var current := queue[cursor]
				cursor += 1
				for direction in DIRECTIONS:
					var next: Vector2i = current + direction
					if not grid.contains(next): continue
					var next_index: int = next.y * grid.size.x + next.x
					if labels[next_index] >= 0 or not _can_step(current, next, domain, restriction, radius): continue
					labels[next_index] = index
					queue.append(next)
		fallback_components[key] = labels
	return int(fallback_components[key][cell.y * grid.size.x + cell.x])


# Distinct outlets of a wharf can belong to separate bodies of water. Only
# inspect map-wide areas if the hull's connectivity labels actually differ.
func component_sizes_at(cells: Array[Vector2i], domain: String, restriction: int, radius: float) -> Dictionary:
	var labels_by_cell := {}
	var sizes := {}
	for cell in cells:
		var label := component_id(cell, domain, restriction, radius)
		labels_by_cell[cell] = label
		if label >= 0: sizes[label] = 0
	if sizes.size() < 2: return {}
	var labels: PackedInt32Array
	if uses_native_kernel():
		labels = _native_kernel_for(domain, restriction).connectivity_labels(radius)
	else:
		labels = fallback_components["%s:%d:%.8f" % [domain, restriction, radius]]
	# One counting pass over the map instead of labels.count() per distinct label.
	var counts: Dictionary = {}
	for label_value in labels:
		var label := int(label_value)
		if label >= 0 and sizes.has(label): counts[label] = int(counts.get(label, 0)) + 1
	for label in sizes: sizes[label] = int(counts.get(label, 0))
	var result := {}
	for cell in cells: result[cell] = int(sizes.get(labels_by_cell[cell], 0))
	return result


func can_reach(start_world: Vector2, goal_world: Vector2, domain: String = "land", restriction: int = -1, radius: float = 0.0) -> bool:
	if grid == null:
		return false
	_sync_route_revision()
	var start := Vector2i(floori(start_world.x), floori(start_world.y))
	if not grid.contains(start):
		return false
	var goal := nearest_walkable(Vector2i(floori(goal_world.x), floori(goal_world.y)), domain, restriction, radius)
	if goal.x < 0:
		return false
	if uses_native_kernel() or fallback_components.has("%s:%d:%.8f" % [domain, restriction, radius]):
		return cells_connected(start, goal, domain, restriction, radius)
	# Avoid a cold full-map GDScript flood for one local reference query.
	return not find_path(start_world, goal_world, domain, restriction, radius).is_empty()


func cells_connected(start: Vector2i, goal: Vector2i, domain: String = "land", restriction: int = -1, radius: float = 0.0) -> bool:
	if grid == null or not grid.contains(start) or not grid.contains(goal): return false
	if uses_native_kernel(): return bool(_native_kernel_for(domain, restriction).cells_connected(start, goal, radius))
	var target := component_id(goal, domain, restriction, radius)
	if target < 0: return false
	var origin := component_id(start, domain, restriction, radius)
	if origin >= 0: return origin == target
	for direction in DIRECTIONS:
		var next: Vector2i = start + direction
		if _can_step(start, next, domain, restriction, radius) and component_id(next, domain, restriction, radius) == target: return true
	return false


func _search_cell_path(start: Vector2i, goal: Vector2i, movement_domain: String = "land", restriction_id: int = -1, clearance_radius: float = 0.0) -> Array[Vector2i]:
	if grid == null or not grid.contains(start) or not grid.contains(goal) or not _cell_walkable(goal, movement_domain, restriction_id, clearance_radius):
		return []
	if uses_native_kernel():
		return _find_native_cell_path(start, goal, movement_domain, restriction_id, clearance_radius)
	# Without the native module, a cold full-map component scan costs more
	# than A* for a short reachable request. Reuse an existing region index,
	# otherwise let the reference search resolve the local query directly.
	var configuration := "%s:%d:%.8f" % [movement_domain, restriction_id, clearance_radius]
	if fallback_components.has(configuration) and not cells_connected(start, goal, movement_domain, restriction_id, clearance_radius):
		return []
	var expanded_nodes := 0
	var frontier: Array = []
	_frontier_push(frontier, {"cell": start, "score": 0.0, "cost": 0.0})
	var came_from: Dictionary = {start: start}
	var cost_so_far: Dictionary = {start: 0.0}
	while not frontier.is_empty():
		var current_entry: Dictionary = _frontier_pop(frontier)
		expanded_nodes += 1
		var current: Vector2i = current_entry["cell"]
		if float(current_entry["cost"]) > float(cost_so_far.get(current, INF)) + 0.000001:
			continue
		if current == goal:
			break
		for direction in DIRECTIONS:
			var next: Vector2i = current + direction
			if not _can_step(current, next, movement_domain, restriction_id, clearance_radius):
				continue
			var step_cost := DIAGONAL_COST if direction.x != 0 and direction.y != 0 else CARDINAL_COST
			var next_cost: float = float(cost_so_far[current]) + step_cost
			if not cost_so_far.has(next) or next_cost < float(cost_so_far[next]):
				cost_so_far[next] = next_cost
				came_from[next] = current
				_frontier_push(frontier, {"cell": next, "score": next_cost + _heuristic(next, goal), "cost": next_cost})
	if not came_from.has(goal):
		if performance_probe != null:
			performance_probe.increment("navigation.expanded_nodes", expanded_nodes)
		return []
	var reversed: Array[Vector2i] = [goal]
	var current := goal
	while current != start:
		current = came_from[current]
		reversed.append(current)
	reversed.reverse()
	if performance_probe != null:
		performance_probe.increment("navigation.expanded_nodes", expanded_nodes)
	return reversed


func _find_native_cell_path(start: Vector2i, goal: Vector2i, movement_domain: String, restriction_id: int, clearance_radius: float) -> Array[Vector2i]:
	var kernel = _native_kernel_for(movement_domain, restriction_id)
	var native_started := Time.get_ticks_usec() if performance_probe != null else 0
	var packed: PackedInt32Array = kernel.find_cell_path(start, goal, clearance_radius)
	if performance_probe != null:
		performance_probe.observe_microseconds("navigation.native_search", Time.get_ticks_usec() - native_started)
		performance_probe.increment("navigation.native_path_queries")
		performance_probe.increment("navigation.expanded_nodes", int(kernel.get_last_expanded_nodes()))
	var result: Array[Vector2i] = []
	result.resize(packed.size() / 2)
	var result_index := 0
	for packed_index in range(0, packed.size(), 2):
		result[result_index] = Vector2i(packed[packed_index], packed[packed_index + 1])
		result_index += 1
	return result


# Same deterministic direct-path/A* and smoothing order as the reference path.
# Shared by ordinary movement and formation corridor bend detection.
func find_smoothed_cell_path(start: Vector2i, goal: Vector2i, movement_domain: String = "land", restriction_id: int = -1, clearance_radius: float = 0.0) -> Array[Vector2i]:
	if uses_native_kernel():
		return _find_native_smoothed_cell_path(start, goal, movement_domain, restriction_id, clearance_radius)["path"]
	var direct := direct_cell_path(start, goal, movement_domain, restriction_id, clearance_radius)
	if not direct.is_empty():
		return [direct[0], direct[-1]] if direct.size() > 1 else direct
	return smooth_cells(find_cell_path(start, goal, movement_domain, restriction_id, clearance_radius), movement_domain, restriction_id, clearance_radius)


func _find_native_smoothed_cell_path(start: Vector2i, goal: Vector2i, movement_domain: String, restriction_id: int, clearance_radius: float) -> Dictionary:
	_sync_route_revision()
	var key := _cell_key(start, goal, movement_domain, restriction_id, clearance_radius)
	if smoothed_cell_cache.has(key):
		if performance_probe != null: performance_probe.increment("navigation.cell_cache_hits")
		return smoothed_cell_cache[key].duplicate(true)
	var result := _search_native_smoothed_cell_path(start, goal, movement_domain, restriction_id, clearance_radius)
	_trim_geometry_cache("smooth")
	smoothed_cell_cache[key] = result.duplicate(true)
	_record_geometry("smooth", key, result["path"], start, goal, clearance_radius)
	return result


func _search_native_smoothed_cell_path(start: Vector2i, goal: Vector2i, movement_domain: String, restriction_id: int, clearance_radius: float) -> Dictionary:
	var kernel = _native_kernel_for(movement_domain, restriction_id)
	var native_started := Time.get_ticks_usec() if performance_probe != null else 0
	var packed: PackedInt32Array = kernel.find_smoothed_cell_path(start, goal, clearance_radius)
	if performance_probe != null:
		performance_probe.observe_microseconds("navigation.native_smoothing", Time.get_ticks_usec() - native_started)
		performance_probe.increment("navigation.native_path_queries")
		performance_probe.increment("navigation.expanded_nodes", int(kernel.get_last_expanded_nodes()))
	var result: Array[Vector2i] = []
	result.resize(packed.size() / 2)
	var result_index := 0
	for packed_index in range(0, packed.size(), 2):
		result[result_index] = Vector2i(packed[packed_index], packed[packed_index + 1])
		result_index += 1
	var direct := bool(kernel.get_last_path_was_direct())
	if movement_domain == "water" and clearance_radius > 0.0:
		# Sampled cell visibility can cut a ship's hull across a shoal corner.
		# Re-smooth only unsafe water routes using the swept-circle geometry
		# also used by actual movement. Detached batch planners share this path.
		for index in range(1, result.size()):
			if not is_segment_walkable(Vector2(result[index - 1]) + Vector2.ONE * 0.5, Vector2(result[index]) + Vector2.ONE * 0.5, clearance_radius, movement_domain, restriction_id):
				result = smooth_cells(_find_native_cell_path(start, goal, movement_domain, restriction_id, clearance_radius), movement_domain, restriction_id, clearance_radius)
				direct = false
				break
	return {"path": result, "direct": direct}


func configure_native_route_cache(kernel) -> void:
	if kernel.has_method("configure_route_cache"):
		kernel.configure_route_cache(OS.get_environment("ROR_DIAGNOSTIC_DISABLE_RAW_ROUTE_CACHE") != "1", "--profile-native-raw-route-cache" in OS.get_cmdline_user_args(), "--profile-native-raw-route-reference" in OS.get_cmdline_user_args())


func _native_kernel_for(movement_domain: String, restriction_id: int):
	var key := "%s:%d" % [movement_domain, restriction_id]
	var kernel = native_kernels.get(key)
	if kernel == null:
		kernel = ClassDB.instantiate("RoRPathKernel")
		native_kernels[key] = kernel
		configure_native_route_cache(kernel)
	if native_world_finish_support < 0: native_world_finish_support = 1 if kernel.has_method("finish_world_path") else 0
	if native_direct_check_support < 0: native_direct_check_support = 1 if kernel.has_method("has_direct_cell_path") else 0
	if int(kernel.get_revision()) == int(grid.revision) and bool(kernel.is_configured()):
		return kernel
	var started := Time.get_ticks_usec() if performance_probe != null else 0
	if bool(kernel.is_configured()) and kernel.has_method("update_walkable"):
		var changed: Variant = grid.changed_cells_since(int(kernel.get_revision()))
		if changed != null:
			var indices := PackedInt32Array()
			var values := PackedByteArray()
			for cell_value in changed:
				var cell: Vector2i = cell_value
				indices.append(cell.y * grid.size.x + cell.x)
				values.append(1 if grid.is_walkable_for(cell, movement_domain, restriction_id) else 0)
			if bool(kernel.update_walkable(grid.revision, indices, values)):
				if performance_probe != null:
					performance_probe.increment("navigation.native_mask_updates")
					performance_probe.increment("navigation.native_mask_updated_cells", indices.size())
					performance_probe.observe_microseconds("navigation.native_mask_update", Time.get_ticks_usec() - started)
				return kernel
	var mask: PackedByteArray = grid.native_walkability_mask(movement_domain, restriction_id, performance_probe)
	kernel.configure(grid.size.x, grid.size.y, grid.revision, mask)
	if performance_probe != null:
		performance_probe.increment("navigation.native_mask_rebuilds")
		performance_probe.observe_microseconds("navigation.native_mask_rebuild", Time.get_ticks_usec() - started)
	return kernel


func patch_native_masks(changed_cells: Array[Vector2i]) -> void:
	# Exploration can reveal thousands of cells at once, exceeding the bounded
	# grid journal. Apply that exact batch directly instead of rebuilding a map.
	if changed_cells.is_empty():
		return
	for key in native_kernels:
		var kernel = native_kernels[key]
		var kernel_revision := int(kernel.get_revision())
		if not bool(kernel.is_configured()) or kernel_revision >= grid.revision:
			continue
		var patch_cells: Array[Vector2i] = changed_cells
		if kernel_revision != grid.revision - 1:
			# Several revisions passed since this kernel's last sync. Merge the
			# journal delta when it still covers the gap; otherwise leave the
			# kernel to the regular rebuild path in _native_kernel_for.
			var missed: Variant = grid.changed_cells_since(kernel_revision)
			if missed == null:
				continue
			var merged: Dictionary = {}
			for cell_value in missed:
				merged[Vector2i(cell_value)] = true
			for cell_value in changed_cells:
				merged[Vector2i(cell_value)] = true
			patch_cells = []
			for cell_value in merged.keys():
				patch_cells.append(Vector2i(cell_value))
		var configuration := String(key).split(":")
		var domain := String(configuration[0])
		var restriction := int(configuration[1])
		var started := Time.get_ticks_usec() if performance_probe != null else 0
		var indices := PackedInt32Array()
		var values := PackedByteArray()
		indices.resize(patch_cells.size())
		values.resize(patch_cells.size())
		for index in range(patch_cells.size()):
			var cell: Vector2i = patch_cells[index]
			indices[index] = cell.y * grid.size.x + cell.x
			values[index] = 1 if grid.is_walkable_for(cell, domain, restriction) else 0
		if bool(kernel.update_walkable(grid.revision, indices, values)) and performance_probe != null:
			performance_probe.increment("navigation.native_mask_updates")
			performance_probe.increment("navigation.native_mask_updated_cells", indices.size())
			performance_probe.observe_microseconds("navigation.native_mask_update", Time.get_ticks_usec() - started)


func _frontier_push(frontier: Array, entry: Dictionary) -> void:
	frontier.append(entry)
	var index := frontier.size() - 1
	while index > 0:
		var parent := (index - 1) / 2
		if not _frontier_less(frontier[index], frontier[parent]):
			break
		var temporary: Variant = frontier[parent]
		frontier[parent] = frontier[index]
		frontier[index] = temporary
		index = parent


func _frontier_pop(frontier: Array) -> Dictionary:
	var first: Dictionary = frontier[0]
	var last: Dictionary = frontier.pop_back()
	if frontier.is_empty():
		return first
	frontier[0] = last
	var index := 0
	while true:
		var left := index * 2 + 1
		if left >= frontier.size():
			break
		var right := left + 1
		var best := left
		if right < frontier.size() and _frontier_less(frontier[right], frontier[left]):
			best = right
		if not _frontier_less(frontier[best], frontier[index]):
			break
		var temporary: Variant = frontier[index]
		frontier[index] = frontier[best]
		frontier[best] = temporary
		index = best
	return first


func _frontier_less(left: Dictionary, right: Dictionary) -> bool:
	var left_score := float(left["score"])
	var right_score := float(right["score"])
	if not is_equal_approx(left_score, right_score):
		return left_score < right_score
	var left_cell: Vector2i = left["cell"]
	var right_cell: Vector2i = right["cell"]
	return left_cell.y < right_cell.y or (left_cell.y == right_cell.y and left_cell.x < right_cell.x)


func smooth_cells(path: Array[Vector2i], movement_domain: String = "land", restriction_id: int = -1, clearance_radius: float = 0.0) -> Array[Vector2i]:
	if path.size() <= 2:
		return path.duplicate()
	var result: Array[Vector2i] = [path[0]]
	var anchor := 0
	while anchor < path.size() - 1:
		var furthest := anchor + 1
		for candidate in range(path.size() - 1, anchor, -1):
			if has_direct_cell_path(path[anchor], path[candidate], movement_domain, restriction_id, clearance_radius):
				furthest = candidate
				break
		result.append(path[furthest])
		anchor = furthest
	return result


func line_walkable(start: Vector2i, goal: Vector2i, movement_domain: String = "land", restriction_id: int = -1, clearance_radius: float = 0.0) -> bool:
	return not direct_cell_path(start, goal, movement_domain, restriction_id, clearance_radius).is_empty()


func has_direct_cell_path(start: Vector2i, goal: Vector2i, movement_domain: String = "land", restriction_id: int = -1, clearance_radius: float = 0.0) -> bool:
	if not fast_direct_checks_enabled or not uses_native_kernel():
		return not direct_cell_path(start, goal, movement_domain, restriction_id, clearance_radius).is_empty()
	if grid == null or not grid.contains(start) or not grid.contains(goal): return false
	if movement_domain == "water" and clearance_radius > 0.0 and not is_segment_walkable(Vector2(start) + Vector2.ONE * 0.5, Vector2(goal) + Vector2.ONE * 0.5, clearance_radius, movement_domain, restriction_id): return false
	var kernel = _native_kernel_for(movement_domain, restriction_id)
	if native_direct_check_support == 1: return kernel.has_direct_cell_path(start, goal, clearance_radius)
	return not direct_cell_path(start, goal, movement_domain, restriction_id, clearance_radius).is_empty()


func direct_cell_path(start: Vector2i, goal: Vector2i, movement_domain: String = "land", restriction_id: int = -1, clearance_radius: float = 0.0) -> Array[Vector2i]:
	if grid == null or not grid.contains(start) or not grid.contains(goal):
		return []
	if movement_domain == "water" and clearance_radius > 0.0 and not is_segment_walkable(Vector2(start) + Vector2.ONE * 0.5, Vector2(goal) + Vector2.ONE * 0.5, clearance_radius, movement_domain, restriction_id):
		return []
	if uses_native_kernel():
		var kernel = _native_kernel_for(movement_domain, restriction_id)
		if kernel.has_method("direct_cell_path"):
			var packed: PackedInt32Array = kernel.direct_cell_path(start, goal, clearance_radius)
			var cells: Array[Vector2i] = []
			for i in range(0, packed.size(), 2): cells.append(Vector2i(packed[i], packed[i + 1]))
			return cells
	if not _cell_walkable(start, movement_domain, restriction_id, clearance_radius) or not _cell_walkable(goal, movement_domain, restriction_id, clearance_radius):
		return []
	var result: Array[Vector2i] = [start]
	if start == goal:
		return result
	var difference := goal - start
	var steps := maxi(absi(difference.x), absi(difference.y))
	var previous := start
	for index in range(1, steps + 1):
		var ratio := float(index) / float(steps)
		var current := Vector2i(roundi(lerpf(start.x, goal.x, ratio)), roundi(lerpf(start.y, goal.y, ratio)))
		if current == previous:
			continue
		if not _can_step(previous, current, movement_domain, restriction_id, clearance_radius):
			return []
		result.append(current)
		previous = current
	return result


func nearest_reachable(start: Vector2i, requested: Vector2i, movement_domain: String = "land", restriction_id: int = -1, clearance_radius: float = 0.0) -> Vector2i:
	_sync_route_revision()
	if endpoint_cache_revision != int(grid.revision):
		resolved_endpoints.clear()
		endpoint_cache_revision = int(grid.revision)
	var region := component_id(start, movement_domain, restriction_id, clearance_radius)
	if region < 0: return Vector2i(-1, -1)
	var key := "reachable:%d:%d:%d:%s:%d:%.8f" % [region, requested.x, requested.y, movement_domain, restriction_id, clearance_radius]
	if resolved_endpoints.has(key): return resolved_endpoints[key]
	var best := Vector2i(-1, -1)
	if uses_native_kernel() and _native_kernel_for(movement_domain, restriction_id).has_method("nearest_reachable"):
		best = _native_kernel_for(movement_domain, restriction_id).nearest_reachable(start, requested, clearance_radius)
	else:
		var distance := 9223372036854775807
		for y in range(grid.size.y):
			for x in range(grid.size.x):
				var cell := Vector2i(x, y)
				if component_id(cell, movement_domain, restriction_id, clearance_radius) != region: continue
				var candidate := cell.distance_squared_to(requested)
				if candidate < distance:
					distance = candidate
					best = cell
	_remember_endpoint(key, best)
	return best


func nearest_walkable(requested: Vector2i, movement_domain: String = "land", restriction_id: int = -1, clearance_radius: float = 0.0) -> Vector2i:
	if uses_native_kernel():
		var kernel = _native_kernel_for(movement_domain, restriction_id)
		if kernel.has_method("nearest_walkable"): return kernel.nearest_walkable(requested, clearance_radius)
	if grid.contains(requested) and _cell_walkable(requested, movement_domain, restriction_id, clearance_radius):
		return requested
	if endpoint_cache_revision != int(grid.revision):
		resolved_endpoints.clear()
		endpoint_cache_revision = int(grid.revision)
	var key := "%d,%d:%s:%d:%.8f" % [requested.x, requested.y, movement_domain, restriction_id, clearance_radius]
	if resolved_endpoints.has(key):
		return resolved_endpoints[key]
	var maximum_radius := maxi(grid.size.x, grid.size.y)
	for radius in range(1, maximum_radius + 1):
		var candidates: Array[Vector2i] = []
		for y in range(requested.y - radius, requested.y + radius + 1):
			var columns: Array = range(requested.x - radius, requested.x + radius + 1) if absi(y - requested.y) == radius else [requested.x - radius, requested.x + radius]
			for x in columns:
				var cell := Vector2i(x, y)
				if grid.contains(cell) and _cell_walkable(cell, movement_domain, restriction_id, clearance_radius):
					candidates.append(cell)
		if not candidates.is_empty():
			candidates.sort_custom(func(left, right):
				var left_distance: int = left.distance_squared_to(requested)
				var right_distance: int = right.distance_squared_to(requested)
				return left_distance < right_distance or (left_distance == right_distance and (left.y < right.y or (left.y == right.y and left.x < right.x))))
			_remember_endpoint(key, candidates[0])
			return candidates[0]
	_remember_endpoint(key, Vector2i(-1, -1))
	return Vector2i(-1, -1)


func _remember_endpoint(key: String, cell: Vector2i) -> void:
	if resolved_endpoints.size() >= MAX_ROUTE_CACHE_ENTRIES:
		var oldest: Variant
		for endpoint_key in resolved_endpoints: oldest = endpoint_key; break
		resolved_endpoints.erase(oldest)
	resolved_endpoints[key] = cell


func _can_step(current: Vector2i, next: Vector2i, movement_domain: String = "land", restriction_id: int = -1, clearance_radius: float = 0.0) -> bool:
	if next == current:
		return true
	if not grid.contains(next) or not _cell_walkable(next, movement_domain, restriction_id, clearance_radius):
		return false
	var direction := next - current
	if direction.x != 0 and direction.y != 0:
		return _cell_walkable(current + Vector2i(direction.x, 0), movement_domain, restriction_id, clearance_radius) and _cell_walkable(current + Vector2i(0, direction.y), movement_domain, restriction_id, clearance_radius)
	return true


func _cell_walkable(cell: Vector2i, movement_domain: String, restriction_id: int, clearance_radius: float) -> bool:
	if clearance_radius <= 0.0001:
		return grid.is_walkable_for(cell, movement_domain, restriction_id)
	return grid.is_position_walkable_for(Vector2(cell) + Vector2(0.5, 0.5), clearance_radius, movement_domain, restriction_id)


func _heuristic(left: Vector2i, right: Vector2i) -> float:
	var dx := absi(left.x - right.x)
	var dy := absi(left.y - right.y)
	return float(maxi(dx, dy)) + (DIAGONAL_COST - 1.0) * float(mini(dx, dy))

# Detached point lists only. One owner-thread call replaces per-point Variant
# calls and repeated kernel synchronization; reference ordering stays available.
# A lawful planner's mask version changes only when actual access changes.
func connectivity_dependency_stamp(domain: String, restriction: int) -> Array:
	if uses_native_kernel():
		var kernel = _native_kernel_for(domain, restriction)
		if kernel.has_method("get_walkability_version"):
			return [kernel.get_instance_id(), kernel.get_walkability_version()]
	return [grid.get_instance_id(), grid.revision]

func group_points_by_component(points: Array, domain: String = "land", restriction: int = -1, radius: float = 0.0) -> Dictionary:
	if grid == null or points.is_empty(): return {}
	if uses_native_kernel() and native_region_grouping_enabled:
		var kernel = _native_kernel_for(domain, restriction)
		if kernel.has_method("group_points_by_component"):
			var typed_points: Array[Vector2] = []
			typed_points.assign(points)
			return kernel.group_points_by_component(typed_points, radius)
	var result: Dictionary = {}
	for point in points:
		var region := component_id(Vector2i(point), domain, restriction, radius)
		if region < 0: continue
		if not result.has(region):
			var bucket: Array[Vector2] = []
			result[region] = bucket
		result[region].append(point)
	return result
