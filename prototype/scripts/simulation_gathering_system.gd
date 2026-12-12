class_name RoRSimulationGatheringSystem
extends RefCounted

const Coordinates := preload("res://scripts/coordinates.gd")
const EntityComponents := preload("res://scripts/entity_components.gd")
const OrderPipeline := preload("res://scripts/order_pipeline.gd")
const MAX_DROPOFF_ROSTERS := 64

var dropoff_rosters: Dictionary = {}
var native_recovery_enabled := true
var profile_gather_portions := "--profile-gather-portions" in OS.get_cmdline_user_args()
var profile_gather_continuations := "--profile-gather-continuations" in OS.get_cmdline_user_args()
var native_resource_queries_enabled := true
var profile_resource_query_alternatives := "--profile-resource-query-alternatives" in OS.get_cmdline_user_args()
var resource_query_profile_sequence := 0
var native_recovery_supported := false
var native_resource_queries_supported := false
var recovery_kernel: Variant = ClassDB.instantiate("RoRReadModelKernel") if ClassDB.class_exists("RoRReadModelKernel") else null:
	set(value):
		recovery_kernel = value
		_refresh_native_capabilities()
var dropoff_building_profiles: Dictionary = {}
var dropoff_roster_epoch := -1
var dropoff_roster_revision := -1
var dropoff_catalog_revision := -1
var cluster_route_checks: Dictionary = {}
var exhaustive_cluster_routes := OS.get_environment("ROR_DIAGNOSTIC_EXHAUSTIVE_CLUSTER_ROUTES") == "1"
var cluster_route_search_stats := {"checks":0,"queries":0,"sufficient_routes":0,"reviewed_routes_reused":0}
const GATHER_UPDATE_IDLE := 0
const GATHER_UPDATE_MOVE := 1
const GATHER_UPDATE_ACTION := 2
const GATHER_UPDATE_CARRY_IDLE := 3
const GATHER_UPDATE_CARRY_MOVE := 4
const GATHER_UPDATE_MOVE_IDLE := 5

var world_ref: WeakRef
var world:
	get:
		return world_ref.get_ref() if world_ref != null else null


func _init(simulation_world) -> void:
	world_ref = weakref(simulation_world)
	_refresh_native_capabilities()


func _refresh_native_capabilities() -> void:
	native_recovery_supported = recovery_kernel != null and recovery_kernel.has_method("advance_harvesting_at_target")
	native_resource_queries_supported = recovery_kernel != null and recovery_kernel.has_method("resources_in_radius")


func assign_command(selected: Array, target_id: int) -> void:
	var simulation_world = world
	var probe: Variant = simulation_world.tick_pipeline.performance_probe
	var portion_started := Time.get_ticks_usec() if probe != null else 0
	# Replace a group order atomically: old slots of later members must not
	# block the new assignments of earlier members on a repeated right-click.
	for unit in selected:
		if not simulation_world.entity_is_worker(unit): continue
		release_resource_approach_slot(unit)
		simulation_world.release_building_approach_slot(unit)
		simulation_world.release_unit_destination(unit)
	if probe != null: probe.observe_microseconds("simulation.gather.command.release", Time.get_ticks_usec() - portion_started)
	for unit in selected:
		if not simulation_world.entity_is_worker(unit):
			continue
		var worker_component: Dictionary = unit.get("components", {}).get("worker", {})
		if not bool(worker_component.get("enabled", false)):
			# Compatibility workers are normalized once at the command boundary so
			# the fixed-tick path can use the canonical component without fallbacks.
			worker_component["enabled"] = true
		simulation_world.conversion_system.cancel(unit, "new_order")
		simulation_world.healing_system.cancel(unit, "new_order")
		simulation_world.set_entity_field(unit, "target_building_id", -1)
		simulation_world.set_entity_field(unit, "task", "gather")
		simulation_world.set_entity_field(unit, "resource_id", target_id)
		var resource: Variant = simulation_world.find_resource(target_id)
		if resource != null and int(resource.get("amount", 0)) > 0 and simulation_world.resource_accessible_to_team(resource, int(unit.get("team", 0))) and simulation_world.resource_allows_worker(resource, unit):
			if probe != null: portion_started = Time.get_ticks_usec()
			simulation_world.worker_role_system.apply(unit, simulation_world.worker_role_system.profile_for_resource(unit, resource), false)
			if probe != null: probe.observe_microseconds("simulation.gather.command.role", Time.get_ticks_usec() - portion_started)
			simulation_world.set_entity_field(unit, "pending_hunt_target_id", -1)
			simulation_world.begin_entity_order(unit, "gather", target_id, resource["pos"], true)
			var carried_type := int(unit.get("carried_resource_type_id", -1))
			var target_type := int(resource.get("resource_type_id", -1))
			if float(unit.get("carried_amount", 0.0)) > 0.0 and carried_type != target_type:
				if not begin_resource_return(unit):
					finish_gather_order(unit, "no_dropoff")
			else:
				if probe != null: portion_started = Time.get_ticks_usec()
				var prepared := prepare_group_gather_approach(unit, resource)
				if probe != null: probe.observe_microseconds("simulation.gather.command.approach", Time.get_ticks_usec() - portion_started)
				if not prepared and not _wait_for_shared_resource(unit, resource):
					finish_gather_order(unit, "no_approach_slot")
		else:
			finish_gather_order(unit, "incompatible_gatherer" if resource != null and not simulation_world.resource_allows_worker(resource, unit) else "resource_unavailable")


func update_gather_order(worker: Dictionary, delta: float) -> int:
	# Active units own the complete runtime schema. Compatibility fallbacks stay
	# at load and command boundaries instead of repeating catalog checks here.
	var simulation_world = world
	var probe: Variant = simulation_world.tick_pipeline.performance_probe
	if probe == null and profile_gather_portions: probe = simulation_world.tick_pipeline.stage_observer
	var portion_started := 0
	var waiting_for_slot := String(worker["gather_stage"]) == "approaching" and not worker["resource_approach_slot"] is Vector2
	var reached_work_slot: bool=float(worker["work"])>0.0 and worker["resource_approach_slot"] is Vector2 and Vector2(worker["pos"]).distance_squared_to(Vector2(worker["resource_approach_slot"]))<=0.0144
	if (String(worker["gather_stage"])=="harvesting" or reached_work_slot) and (not worker["path"].is_empty() or Vector2(worker["actual_velocity"])!=Vector2.ZERO): simulation_world.movement_system.stop_unit_motion(worker,false)
	if not waiting_for_slot and native_recovery_enabled and native_recovery_supported:
		assert(simulation_world.read_generation_pins == 0, "Pinned observation generation is immutable")
		var native_started := Time.get_ticks_usec() if probe != null else 0
		var resource: Variant = simulation_world.find_resource(int(worker["resource_id"]))
		var changed_mask: int = recovery_kernel.advance_harvesting_at_target(worker, resource, simulation_world.resource_approach_slots) if resource != null else -1
		if probe != null: probe.observe_microseconds("simulation.gather.recovery.native_success" if changed_mask >= 0 else "simulation.gather.recovery.native_rejected", Time.get_ticks_usec() - native_started)
		if changed_mask >= 0:
			if changed_mask != 0: simulation_world.notify_entity_changed(worker, changed_mask)
			return GATHER_UPDATE_ACTION
	return _continue_gather_order(worker, delta, waiting_for_slot)


# Entered after stop/recovery preparation, including from the native owner.
# A rejected recovery continues here rather than replaying gather's prelude.
func _continue_gather_order(worker: Dictionary, delta: float, waiting_for_slot: bool) -> int:
	var simulation_world = world
	var probe: Variant = simulation_world.tick_pipeline.performance_probe
	# This observer covers the domain continuation only. Unlike the legacy
	# portion probe, it does not change native gather admission/preparation.
	if probe == null and (profile_gather_portions or profile_gather_continuations): probe = simulation_world.tick_pipeline.stage_observer
	var portion_started := 0
	if not bool(worker["components"]["worker"]["enabled"]):
		finish_gather_order(worker, "not_a_worker")
		return GATHER_UPDATE_IDLE
	if String(worker["gather_stage"]) == "returning":
		if probe == null: return update_dropoff_order(worker, delta)
		var return_started := Time.get_ticks_usec()
		var result := update_dropoff_order(worker, delta)
		probe.observe_microseconds("simulation.gather.returning", Time.get_ticks_usec() - return_started)
		return result

	var capacity := maxf(0.0, float(worker["carry_capacity"]))
	var resource: Variant = simulation_world.find_resource(int(worker["resource_id"]))
	if resource == null or int(resource["amount"]) <= 0:
		release_resource_approach_slot(worker)
		if _continue_fishing(worker, resource):
			if capacity > 0.0 and float(worker["carried_amount"]) >= capacity - 0.0001:
				begin_resource_return(worker)
				return GATHER_UPDATE_CARRY_IDLE
			return GATHER_UPDATE_IDLE
		if float(worker["carried_amount"]) > 0.0:
			begin_resource_return(worker)
			return GATHER_UPDATE_CARRY_IDLE
		if resource != null and prepare_group_gather_approach(worker, resource):
			return GATHER_UPDATE_IDLE
		finish_gather_order(worker, "resource_unavailable")
		return GATHER_UPDATE_IDLE

	if capacity > 0.0 and float(worker["carried_amount"]) >= capacity - 0.0001:
		begin_resource_return(worker)
		return GATHER_UPDATE_CARRY_IDLE

	# A temporarily full shared resource keeps the player's order. Cargo and
	# depletion are handled first; retry slot allocation at most twice a second.
	if waiting_for_slot:
		if float(worker["work"]) > 0.0: return GATHER_UPDATE_IDLE
		if not prepare_group_gather_approach(worker, resource):
			if not _wait_for_shared_resource(worker, resource): finish_gather_order(worker, "no_approach_slot")
			return GATHER_UPDATE_IDLE
		resource = simulation_world.find_resource(int(worker["resource_id"]))

	# Keep separate work positions, but accept a clear position already in
	# reach. Collision avoidance need not land on the original slot exactly.
	if String(worker.get("gather_stage",""))=="approaching" and int(worker.get("path_index",0))==0 and worker.get("path",[]).size()>1:
		if probe != null: portion_started = Time.get_ticks_usec()
		var rerouted: Variant=_shorten_cluster_route(worker,resource)
		if probe != null: probe.observe_microseconds("simulation.gather.cluster_route", Time.get_ticks_usec() - portion_started)
		if rerouted!=null: resource=rerouted
	if int(worker.get("stuck_ticks",0))>=6 and String(worker.get("gather_stage",""))=="approaching":
		if probe != null: portion_started = Time.get_ticks_usec()
		var reached: Variant=_adopt_reached_cluster_resource(worker,resource)
		if probe != null: probe.observe_microseconds("simulation.gather.cluster_arrival", Time.get_ticks_usec() - portion_started)
		if reached!=null: resource=reached
	var range_started := Time.get_ticks_usec() if probe != null else 0
	var in_work_range: bool = _worker_in_resource_range(worker, resource)
	if not in_work_range and not worker["resource_approach_slot"] is Vector2:
		if not prepare_group_gather_approach(worker, resource):
			finish_gather_order(worker, "no_approach_slot")
			return GATHER_UPDATE_IDLE
		resource = simulation_world.find_resource(int(worker["resource_id"]))
	var slot: Variant = worker["resource_approach_slot"]
	if slot is Vector2:
		var at_slot: bool = Vector2(worker["pos"]).distance_squared_to(slot) <= 0.0144
		var reservations: Dictionary = simulation_world.resource_approach_slots.get(int(worker["resource_id"]), {})
		var minimum_distance := float(resource.get("footprint_radius", 0.2)) + float(worker.get("footprint_radius", 0.3)) + 0.12
		var clear_of_resource := Vector2(worker["pos"]).distance_squared_to(Vector2(resource["pos"])) >= minimum_distance * minimum_distance
		if not at_slot and in_work_range and clear_of_resource and reservations.size() > 1 and not simulation_world.approach_system.resource_slot_occupied(worker, worker["pos"],0.03):
			reservations[int(worker["id"])] = worker["pos"]
			simulation_world.set_entity_field(worker, "resource_approach_slot", worker["pos"])
			at_slot = true
		in_work_range = at_slot if reservations.size() > 1 else in_work_range or at_slot
	if probe != null: probe.observe_microseconds("simulation.gather.range_and_slots", Time.get_ticks_usec() - range_started)
	if not in_work_range:
		var approach: Vector2 = worker["resource_approach_slot"]
		simulation_world.set_entity_field(worker, "gather_stage", "approaching")
		if probe != null: portion_started = Time.get_ticks_usec()
		simulation_world.ensure_navigation_destination(worker, approach)
		if probe != null: probe.observe_microseconds("simulation.gather.ensure_destination", Time.get_ticks_usec() - portion_started)
		if probe != null: portion_started = Time.get_ticks_usec()
		var moving: bool = simulation_world.movement_system.move_unit(worker, delta)
		if probe != null: probe.observe_microseconds("simulation.gather.approach_move", Time.get_ticks_usec() - portion_started)
		return GATHER_UPDATE_MOVE if moving else GATHER_UPDATE_MOVE_IDLE

	return _perform_gather_action(worker, resource, capacity)


func _perform_gather_action(worker: Dictionary, resource: Dictionary, capacity: float) -> int:
	var simulation_world = world
	if not worker["path"].is_empty() or Vector2(worker["actual_velocity"])!=Vector2.ZERO: simulation_world.movement_system.stop_unit_motion(worker,false)
	simulation_world.set_entity_field(worker, "gather_stage", "harvesting")
	var recovering := float(worker["work"]) > 0.0
	var entering_recovery := recovering and OrderPipeline.phase(worker) != OrderPipeline.RECOVER
	if entering_recovery: simulation_world.transition_entity_order(worker, OrderPipeline.FACE_TARGET)
	simulation_world.movement_system.face_unit_toward(worker, resource["pos"])
	if recovering:
		if entering_recovery: simulation_world.transition_entity_order(worker, OrderPipeline.RECOVER)
		return GATHER_UPDATE_ACTION

	simulation_world.restart_entity_order(worker)
	simulation_world.transition_entity_order(worker, OrderPipeline.FACE_TARGET)
	simulation_world.transition_entity_order(worker, OrderPipeline.PERFORM_ACTION)
	gather(int(resource["id"]), worker)
	simulation_world.set_entity_field(worker, "work", maxf(0.05, float(worker["gather_interval"])))
	simulation_world.set_entity_field(worker, "gather_cycles", int(worker["gather_cycles"]) + 1)
	simulation_world.transition_entity_order(worker, OrderPipeline.RECOVER)
	var exhausted := int(resource.get("amount", 0)) <= 0
	var continued := exhausted and _continue_fishing(worker, resource)
	if (exhausted and not continued) or (capacity > 0.0 and float(worker.get("carried_amount", 0.0)) >= capacity - 0.0001):
		begin_resource_return(worker)
	return GATHER_UPDATE_ACTION


func _shorten_cluster_route(worker: Dictionary,requested: Dictionary) -> Variant:
	var simulation_world=world
	if String(worker.get("movement_domain","land"))!="land" or int(simulation_world.data_repository.runtime_field(String(requested["kind"]), "max_gatherers", 0))>0: return null
	# Route improvement is a decision about the assigned route, rather than a
	# periodic reaction to unrelated exploration elsewhere on the map. A new
	# order, resource, owner or replanned path permits another review. This
	# small decision record travels with the unit in checkpoints/replays.
	var review := _cluster_route_review(worker, requested)
	if not exhaustive_cluster_routes and worker.get("gather_route_review", []) == review:
		cluster_route_search_stats["reviewed_routes_reused"] += 1
		return null
	if not exhaustive_cluster_routes:
		simulation_world.set_entity_field(worker, "gather_route_review", review)
	var origin:=Vector2(worker["pos"]); var cursor:=origin; var current_cost:=0.0
	# The path keeps its visited prefix. Counting that prefix from the worker's
	# current position invents a return trip and repeatedly triggers new routes.
	var current_path: Array = worker["path"]
	for index in range(maxi(0, int(worker.get("path_index", 0))), current_path.size()):
		var point := Vector2(current_path[index])
		current_cost += cursor.distance_to(point)
		cursor = point
	if current_cost<=maxf(12.0,origin.distance_to(Vector2(requested["pos"]))*1.5): return null
	var planner=simulation_world.movement_system.knowledge.planner(simulation_world,int(worker["team"]))
	if exhaustive_cluster_routes:
		var key:=[int(worker["id"]),int(planner.grid.revision),int(requested["id"]),hash(worker["path"])]
		if cluster_route_checks.has(key): return null
		if cluster_route_checks.size()>=512: cluster_route_checks.erase(cluster_route_checks.keys()[0])
		cluster_route_checks[key]=true
	cluster_route_search_stats["checks"] += 1
	var best: Dictionary={}; var best_cost:=current_cost*0.85
	var sufficient_route := false
	var candidates: Array=_resources_near(Vector2(requested["pos"]),6.0).filter(func(r): return String(r.get("kind",""))==String(requested["kind"]) and int(r.get("amount",0))>0 and simulation_world.resource_accessible_to_team(r,int(worker["team"])) and simulation_world.resource_allows_worker(r,worker))
	candidates.sort_custom(func(a,b): return origin.distance_squared_to(Vector2(a["pos"]))<origin.distance_squared_to(Vector2(b["pos"])) if not is_equal_approx(origin.distance_squared_to(Vector2(a["pos"])),origin.distance_squared_to(Vector2(b["pos"]))) else int(a["id"])<int(b["id"]))
	for candidate in candidates.slice(0,8):
		var reservations: Dictionary=simulation_world.resource_approach_slots.get(int(candidate["id"]),{})
		var points: Array[Vector2]=simulation_world.approach_system.available_slots(worker,resource_approach_candidates(worker,candidate,simulation_world.data_repository.archetype(String(candidate["kind"])).get("runtime", {})),reservations,true)
		for point in points.slice(0,16):
			if origin.distance_to(point)>=best_cost: continue
			cluster_route_search_stats["queries"] += 1
			var route: Array[Vector2]=planner.find_path(origin,point,"land",int(worker["terrain_restriction"]),float(worker["footprint_radius"]))
			if route.is_empty() or route.back().distance_squared_to(point)>0.0144: continue
			cursor=origin; var cost:=0.0
			for waypoint in route: cost+=cursor.distance_to(waypoint); cursor=waypoint
			if cost<best_cost:
				best={"resource":candidate,"slot":point,"route":route}; best_cost=cost
				# A clear, short approach already improves the current detour by
				# at least 15%. Do not search every other tree/slot for a marginal
				# improvement while the whole simulation waits for this worker.
				if not exhaustive_cluster_routes and cost <= maxf(12.0, origin.distance_to(Vector2(candidate["pos"])) * 1.5):
					sufficient_route = true
					cluster_route_search_stats["sufficient_routes"] += 1
					break
		if sufficient_route: break
	if best.is_empty(): return null
	if not simulation_world.approach_system.resume(worker,best["slot"],best["route"]): return null
	release_resource_approach_slot(worker)
	var resource: Dictionary=best["resource"]
	simulation_world.set_entity_field(worker,"resource_id",int(resource["id"]))
	var reservations: Dictionary=simulation_world.resource_approach_slots.get(int(resource["id"]),{})
	reservations[int(worker["id"])]=best["slot"]; simulation_world.resource_approach_slots[int(resource["id"])]=reservations
	simulation_world.set_entity_field(worker,"resource_approach_slot",best["slot"])
	simulation_world.worker_role_system.apply(worker,simulation_world.worker_role_system.profile_for_resource(worker,resource),false)
	simulation_world.begin_entity_order(worker,"gather",int(resource["id"]),resource["pos"],true)
	if not exhaustive_cluster_routes:
		simulation_world.set_entity_field(worker, "gather_route_review", _cluster_route_review(worker, resource))
	return resource


func _cluster_route_review(worker: Dictionary, resource: Dictionary) -> Array:
	var route: Array = worker["path"]
	var request := int(worker.get("path_request_id", -1))
	var route_id := request if request > 0 else -1 - route.hash()
	return [int(resource["id"]), int(worker["team"]), int(worker.get("components", {}).get("order", {}).get("revision", 0)), route_id, route.back() if not route.is_empty() else null]


func _adopt_reached_cluster_resource(worker: Dictionary, requested: Dictionary) -> Variant:
	# The clicked node identifies a local cluster. An arrived worker must not
	# queue behind a miner to reach a different node while already beside legal
	# work. Actual occupants retain priority over reservations of distant units.
	var simulation_world=world
	var position:=Vector2(worker["pos"])
	if String(worker.get("movement_domain","land"))!="land": return null
	# Candidates must be within 1.5 of the worker and 6 of the requested node.
	# The broad rejection includes a small margin for Vector2 rounding.
	if position.distance_squared_to(Vector2(requested["pos"])) > 7.501 * 7.501: return null
	var candidates: Array=_resources_near(position,1.5).filter(func(r): return String(r.get("kind",""))==String(requested.get("kind","")) and int(r.get("amount",0))>0 and Vector2(r["pos"]).distance_squared_to(Vector2(requested["pos"]))<=36.0)
	if candidates.is_empty() or not simulation_world.pathfinder.is_position_walkable(position,float(worker["footprint_radius"]),"land",int(worker["terrain_restriction"])): return null
	if simulation_world.spatial_index.has_live_overlap(worker,1.5): return null
	candidates.sort_custom(func(a,b): return int(a["id"])<int(b["id"]))
	for candidate in candidates:
		if not _worker_in_resource_range(worker,candidate) or not simulation_world.resource_accessible_to_team(candidate,int(worker["team"])) or not simulation_world.resource_allows_worker(candidate,worker): continue
		if int(simulation_world.data_repository.runtime_field(String(candidate["kind"]), "max_gatherers", 0))>0: continue
		var displaced: Array=[]
		var occupied:=false
		for nearby in _resources_near(position,3.0):
			var slots: Dictionary=simulation_world.resource_approach_slots.get(int(nearby["id"]),{})
			for other_id in slots:
				if int(other_id)==int(worker["id"]): continue
				var other: Variant=simulation_world.find_unit(int(other_id))
				if other==null: continue
				var separation:=float(worker["footprint_radius"])+float(other["footprint_radius"])+0.06
				if position.distance_squared_to(Vector2(slots[other_id]))>=separation*separation: continue
				if String(other.get("gather_stage",""))=="harvesting" or Vector2(other["pos"]).distance_squared_to(Vector2(slots[other_id]))<=0.0144: occupied=true; break
				displaced.append(other)
			if occupied: break
		if occupied: continue
		return _complete_cluster_adoption(worker, candidate, position, displaced)
	return null


func _complete_cluster_adoption(worker: Dictionary, candidate: Dictionary, position: Vector2, displaced: Array) -> Dictionary:
	var simulation_world = world
	for other in displaced: release_resource_approach_slot(other)
	release_resource_approach_slot(worker)
	simulation_world.set_entity_field(worker,"resource_id",int(candidate["id"]))
	var slots: Dictionary=simulation_world.resource_approach_slots.get(int(candidate["id"]),{})
	slots[int(worker["id"])]=position
	simulation_world.resource_approach_slots[int(candidate["id"])]=slots
	simulation_world.set_entity_field(worker,"resource_approach_slot",position)
	simulation_world.worker_role_system.apply(worker,simulation_world.worker_role_system.profile_for_resource(worker,candidate),false)
	simulation_world.begin_entity_order(worker,"gather",int(candidate["id"]),candidate["pos"],true)
	simulation_world.movement_system.stop_unit_motion(worker,false)
	return candidate


func _worker_in_resource_range(worker: Dictionary, resource: Dictionary) -> bool:
	# A unit can be hand-placed inside a resource's blocked navigation cell in
	# scenarios and imported maps. It must step onto a free neighbouring cell
	# before harvesting or its first loaded return trip can become trapped.
	var position: Vector2 = worker["pos"]
	var cell := Vector2i(position)
	var cell_offset := position - Vector2(cell)
	if String(worker.get("movement_domain", "land")) != "water" and (cell == Vector2i(Vector2(resource["pos"])) or cell_offset.x < 0.12 or cell_offset.x > 0.88 or cell_offset.y < 0.12 or cell_offset.y > 0.88):
		return false
	var reach := maxf(0.5, float(resource.get("footprint_radius", 0.2))) + float(worker.get("footprint_radius", 0.3)) + 0.32
	return position.distance_squared_to(Vector2(resource["pos"])) <= reach * reach


func update_dropoff_order(worker: Dictionary, delta: float) -> int:
	var simulation_world = world
	if float(worker["carried_amount"]) <= 0.0:
		var empty_resource: Variant = simulation_world.find_resource(int(worker["resource_id"]))
		if empty_resource != null and prepare_group_gather_approach(worker, empty_resource):
			simulation_world.restart_entity_order(worker)
			return GATHER_UPDATE_IDLE
		if empty_resource != null and _wait_for_shared_resource(worker, empty_resource):
			simulation_world.restart_entity_order(worker)
			return GATHER_UPDATE_IDLE
		finish_gather_order(worker, "cycle_complete")
		return GATHER_UPDATE_IDLE

	var dropoff: Variant = simulation_world.find_building(int(worker["dropoff_id"]))
	if dropoff == null or float(dropoff["hp"]) <= 0.0:
		if not begin_resource_return(worker):
			finish_gather_order(worker, "no_dropoff")
			return GATHER_UPDATE_IDLE
		dropoff = simulation_world.find_building(int(worker["dropoff_id"]))
	var destination: Variant = worker["dropoff_position"]
	if not destination is Vector2:
		destination = dropoff_approach_position(worker, dropoff)
		simulation_world.set_entity_field(worker, "dropoff_position", destination)
		if not destination is Vector2:
			return GATHER_UPDATE_CARRY_IDLE
	if worker["pos"].distance_squared_to(destination) > 0.0144 and not _worker_in_dropoff_range(worker, dropoff):
		simulation_world.ensure_navigation_destination(worker, destination)
		return GATHER_UPDATE_CARRY_MOVE if simulation_world.movement_system.move_unit(worker, delta) else GATHER_UPDATE_CARRY_IDLE

	return _complete_resource_deposit(worker, dropoff)


func _complete_resource_deposit(worker: Dictionary, dropoff: Dictionary) -> int:
	var simulation_world = world
	simulation_world.transition_entity_order(worker, OrderPipeline.FACE_TARGET)
	simulation_world.movement_system.face_unit_toward(worker, dropoff["pos"])
	simulation_world.transition_entity_order(worker, OrderPipeline.PERFORM_ACTION)
	deposit_carried_resources(worker)
	simulation_world.set_entity_field(worker, "deposit_cycles", int(worker["deposit_cycles"]) + 1)
	if String(OrderPipeline.current(worker).get("type", "")) == "return_resources":
		finish_gather_order(worker, "resources_returned")
		return GATHER_UPDATE_IDLE
	simulation_world.transition_entity_order(worker, OrderPipeline.RECOVER)
	var resource: Variant = simulation_world.find_resource(int(worker["resource_id"]))
	if resource != null and (_resume_productive_site(worker, resource) or prepare_group_gather_approach(worker, resource)):
		simulation_world.restart_entity_order(worker)
		return GATHER_UPDATE_IDLE
	if resource != null and _wait_for_shared_resource(worker, resource):
		simulation_world.restart_entity_order(worker)
		return GATHER_UPDATE_IDLE
	finish_gather_order(worker, "resource_depleted")
	return GATHER_UPDATE_IDLE


func _resume_productive_site(worker: Dictionary, resource: Dictionary) -> bool:
	var previous: Array = worker.get("previous_gather_site", [])
	if previous.size() != 3 or previous[0] != resource["id"] or previous[1] != resource["pos"]:
		return false
	var simulation_world = world
	if int(resource.get("amount", 0)) <= 0 or not simulation_world.resource_accessible_to_team(resource, int(worker["team"])) or not simulation_world.resource_allows_worker(resource, worker):
		return false
	var reservations: Dictionary = simulation_world.resource_approach_slots.get(int(resource["id"]), {})
	var capacity := int(simulation_world.data_repository.runtime_field(String(resource["kind"]), "max_gatherers", 0))
	if capacity > 0 and reservations.size() >= capacity: return false
	# The berth is a preference for the next trip. It remains free while its
	# previous user carries cargo, and the ordinary live occupancy checks apply.
	var candidate: Array[Vector2] = [previous[2]]
	if simulation_world.approach_system.available_slots(worker, candidate, reservations, true).is_empty(): return false
	if not simulation_world.approach_system.resume(worker, candidate[0]): return false
	reservations[int(worker["id"])] = candidate[0]
	simulation_world.resource_approach_slots[int(resource["id"])] = reservations
	simulation_world.set_entity_field(worker, "gather_stage", "approaching")
	simulation_world.set_entity_field(worker, "resource_approach_slot", candidate[0])
	return true


func _worker_in_dropoff_range(worker: Dictionary, building: Dictionary) -> bool:
	# Any clear point on the same perimeter can service a delivery. An exact
	# berth is a navigation aid, not exclusive ownership of a drop site.
	var half_size := Vector2(building.get("footprint", {}).get("half_size", Vector2(0.5, 0.5)))
	var offset := (Vector2(worker["pos"]) - Vector2(building["pos"])).abs()
	var outside := Vector2(maxf(0.0, offset.x - half_size.x), maxf(0.0, offset.y - half_size.y))
	var radius := float(worker.get("footprint_radius", 0.3))
	var reach := radius + 0.55 + 0.12
	return outside.length_squared() <= reach * reach and world.navigation_grid.is_position_walkable_for(worker["pos"], radius, String(worker.get("movement_domain", "land")), int(worker.get("terrain_restriction", -1)))


func _wait_for_shared_resource(worker: Dictionary, resource: Dictionary) -> bool:
	if int(resource.get("amount", 0)) <= 0 or int(world.data_repository.runtime_field(String(resource.get("kind", "")), "max_gatherers", 0)) > 0:
		return false
	if world.resource_approach_slots.get(int(resource["id"]), {}).is_empty(): return false
	world.movement_system.stop_unit_motion(worker)
	world.set_entity_field(worker, "gather_stage", "approaching")
	world.set_entity_field(worker, "work", 0.5)
	return true


func gather(resource_id: int, worker: Dictionary) -> float:
	var simulation_world = world
	var resource: Variant = simulation_world.find_resource(resource_id)
	if resource == null or int(resource["amount"]) <= 0:
		return 0.0
	if String(resource.get("kind", "")) == "tree" and String(resource.get("tree_phase", "standing")) != "felled":
		chop_tree(resource, worker)
		return 0.0
	var capacity := maxf(0.0, float(worker["carry_capacity"]))
	var remaining_capacity := maxf(0.0, capacity - float(worker["carried_amount"]))
	if remaining_capacity <= 0.0:
		return 0.0
	var resource_type_id: int
	if resource.has("resource_type_id"):
		resource_type_id = int(resource["resource_type_id"])
	else:
		# Compatibility for old saves and narrow hand-written fixtures only.
		var resource_kind := String(resource.get("kind", ""))
		resource_type_id = simulation_world.resource_type_for(resource_kind, simulation_world.resource_stats(resource_kind))
	var carried_type := int(worker["carried_resource_type_id"])
	if carried_type >= 0 and carried_type != resource_type_id and float(worker["carried_amount"]) > 0.0:
		return 0.0
	var amount_before := int(resource["amount"])
	var yield_factor := float(worker["components"]["worker"].get("harvest_multiplier", 1.0))
	if yield_factor <= 0.0:
		return 0.0
	var available := float(amount_before) - float(resource.get("fraction_harvested", 0.0))
	var taken := minf(1.0, minf(available, remaining_capacity / yield_factor))
	if String(resource.get("kind", "")) == "farm":
		var ripe := ripe_farm_food(resource, available)
		taken = minf(taken, ripe)
		if taken <= 0.0:
			return 0.0
		simulation_world.set_entity_field(resource, "farm_ripe_food", ripe - taken)
		simulation_world.set_entity_field(resource, "farm_growth_time", simulation_world.victory_system.elapsed_seconds)
	var amount := taken * yield_factor
	var left := maxf(0.0, available - taken)
	var remaining := ceili(snappedf(left, 0.000001))
	simulation_world.set_entity_field(resource, "amount", remaining)
	if left != float(remaining) or resource.has("fraction_harvested"):
		simulation_world.set_entity_field(resource, "fraction_harvested", maxf(0.0, float(remaining) - left))
	simulation_world.set_entity_field(worker, "carried_amount", float(worker["carried_amount"]) + amount)
	simulation_world.set_entity_field(worker, "carried_resource_type_id", resource_type_id)
	if simulation_world.capture_domain_events:
		simulation_world.emit_domain_event("resource_gathered", {
			"team": int(worker.get("team", 0)),
			"worker_id": int(worker["id"]),
			"resource_id": int(resource["id"]),
			"resource_type_id": resource_type_id,
			"amount": amount,
			"remaining": int(resource["amount"]),
			"carried": float(worker["carried_amount"]),
		})
	simulation_world.update_resource_state(resource)
	EntityComponents.sync_resource_carrier(worker)
	return amount


func ripe_farm_food(farm: Dictionary, remaining: float) -> float:
	var source: Dictionary = world.object_record_by_id(int(farm.get("source_unit_id", 50)), int(farm.get("team", 0)))
	var buffer_limit := minf(remaining, float(source.get("resources", {}).get("capacity", 15)))
	if not farm.has("farm_growth_time"):
		# Older saves recorded the unharvested total without a growth timestamp.
		return buffer_limit
	var elapsed := maxf(0.0, float(world.victory_system.elapsed_seconds) - float(farm.farm_growth_time))
	var rate := float(farm.get("components", {}).get("worker", {}).get("work_rate", source.get("work_rate", 0.4)))
	for command in source.get("commands", []):
		if int(command.get("type", -1)) == 21:
			rate *= float(command.get("work_value1", 1.0))
			break
	return clampf(float(farm.get("farm_ripe_food", 0.0)) + elapsed * rate, 0.0, buffer_limit)


func chop_tree(tree: Dictionary, worker: Dictionary) -> void:
	if String(tree.get("tree_phase", "standing")) in ["falling", "stump"]:
		return
	# Original trees have their own HP. Wood is harvested only after felling.
	var damage := maxf(1.0, float(worker.get("attack_damage", 3.0)))
	world.set_entity_field(tree, "hp", maxf(0.0, float(tree.get("hp", 25.0)) - damage))
	world.set_entity_field(tree, "tree_phase", "chopping" if float(tree["hp"]) > 0.0 else "falling")
	if float(tree["hp"]) <= 0.0:
		world.set_entity_field(tree, "tree_fall_elapsed", 0.0)
		world.falling_resource_nodes.append(tree)
		world.emit_domain_event("tree_felled", {"resource_id": int(tree["id"]), "worker_id": int(worker["id"])})
	EntityComponents.sync_dynamic(tree)
	world.mark_known_resource_dirty(tree)


func advance_falling_trees(delta: float) -> void:
	for index in range(world.falling_resource_nodes.size() - 1, -1, -1):
		var tree: Dictionary = world.falling_resource_nodes[index]
		world.set_entity_field(tree, "tree_fall_elapsed", float(tree.get("tree_fall_elapsed", 0.0)) + maxf(0.0, delta))
		if float(tree["tree_fall_elapsed"]) >= float(tree.get("tree_fall_duration", 0.65)):
			world.set_entity_field(tree, "tree_phase", "felled" if int(tree.get("amount", 0)) > 0 else "stump")
			world.falling_resource_nodes.remove_at(index)
		world.mark_known_resource_dirty(tree)


func deposit_carried_resources(worker: Dictionary) -> int:
	var cargo := maxf(0.0, float(worker["carried_amount"]))
	var amount := 0
	var team := int(worker["team"])
	var resource_type_id := int(worker["carried_resource_type_id"])
	if resource_type_id >= 0:
		var previous: int = world.economy_system.get_resource_amount(team, resource_type_id)
		amount = world.economy_system.change_resource_amount(team, resource_type_id, cargo, "income") - previous
	if amount > 0 and world.capture_domain_events:
		world.emit_domain_event("resources_deposited", {
			"worker_id": int(worker["id"]),
			"team": team,
			"resource_type_id": resource_type_id,
			"amount": amount,
			"stockpile": world.economy_system.get_resource_amount(team, resource_type_id),
		})
	world.set_entity_field(worker, "carried_amount", 0.0)
	world.set_entity_field(worker, "carried_resource_type_id", -1)
	world.set_entity_field(worker, "dropoff_id", -1)
	world.set_entity_field(worker, "dropoff_position", null)
	world.release_building_approach_slot(worker)
	world.set_entity_field(worker, "target_building_id", -1)
	EntityComponents.sync_resource_carrier(worker)
	return amount


func prepare_resource_approach(worker: Dictionary, resource: Dictionary, intermediate: bool = false, maximum_travel: float = INF) -> bool:
	var simulation_world = world
	simulation_world.set_entity_field(worker, "gather_stage", "approaching")
	simulation_world.set_entity_field(worker, "dropoff_id", -1)
	simulation_world.set_entity_field(worker, "dropoff_position", null)
	if worker.get("resource_approach_slot") is Vector2:
		if simulation_world.approach_system.resume(worker, worker["resource_approach_slot"]):
			return true
		release_resource_approach_slot(worker)
	var resource_id := int(resource["id"])
	var reservations: Dictionary = simulation_world.resource_approach_slots.get(resource_id, {})
	# Only read approach settings here; no configuration escapes into the worker.
	var runtime_metadata: Dictionary = simulation_world.data_repository.archetype(String(resource.get("kind", ""))).get("runtime", {})
	var maximum_gatherers := maxi(0, int(runtime_metadata.get("max_gatherers", 0)))
	if maximum_gatherers > 0 and reservations.size() >= maximum_gatherers:
		return false
	if intermediate and (reservations.is_empty() or runtime_metadata.get("approach_mode", "perimeter") == "interior"):
		return false
	var candidates := resource_approach_candidates(worker, resource, runtime_metadata, intermediate)
	var slot: Variant = simulation_world.approach_system.assign_reachable_slot(worker, candidates, reservations, true, maximum_travel)
	if not slot is Vector2:
		return false
	reservations[int(worker["id"])] = slot
	simulation_world.resource_approach_slots[resource_id] = reservations
	simulation_world.set_entity_field(worker, "resource_approach_slot", slot)
	return true


func replan_work_approach(worker: Dictionary) -> bool:
	if String(worker.get("gather_stage", "")) == "returning":
		var dropoff: Variant = world.find_building(int(worker.get("dropoff_id", -1)))
		if dropoff == null: return false
		var previous: Variant = worker.get("dropoff_position")
		var delivery := _reserve_dropoff_route(worker, dropoff, previous)
		if delivery.is_empty(): return false
		world.set_entity_field(worker, "dropoff_position", delivery["position"])
		return _assign_delivery_route(worker, delivery)
	var resource: Variant = world.find_resource(int(worker.get("resource_id", -1)))
	var previous: Variant = worker.get("resource_approach_slot")
	if resource == null or not previous is Vector2 or int(resource.get("amount", 0)) <= 0: return false
	var reservations: Dictionary = world.resource_approach_slots.get(int(resource["id"]), {})
	reservations.erase(int(worker["id"]))
	var candidates := resource_approach_candidates(worker, resource, world.data_repository.archetype(String(resource.get("kind", ""))).get("runtime", {}))
	candidates.assign(candidates.filter(func(point): return point.distance_squared_to(previous) > 0.0625))
	var slot: Variant = world.approach_system.assign_reachable_slot(worker, candidates, reservations, true)
	if not slot is Vector2:
		reservations[int(worker["id"])] = previous
		return false
	reservations[int(worker["id"])] = slot
	world.set_entity_field(worker, "resource_approach_slot", slot)
	return true


func prepare_group_gather_approach(worker: Dictionary, requested_resource: Dictionary) -> bool:
	# A group click addresses a local resource cluster. Spread new approaches
	# across its less occupied nodes before the nearest node becomes a ring of
	# stationary bodies. A single isolated resource still accepts every legal
	# slot, and source-defined exclusive gatherers keep their original rules.
	var current_load: int=world.resource_approach_slots.get(int(requested_resource["id"]),{}).size()
	var exclusive: bool=int(world.data_repository.runtime_field(String(requested_resource.get("kind","")), "max_gatherers", 0))>0
	if current_load>=2 and not exclusive and String(worker.get("movement_domain","land"))=="land":
		var alternatives: Array=[]
		for candidate in _resources_near(Vector2(requested_resource["pos"]),6.0):
			if int(candidate["id"])==int(requested_resource["id"]) or String(candidate.get("kind",""))!=String(requested_resource.get("kind","")) or int(candidate.get("amount",0))<=0: continue
			if world.resource_approach_slots.get(int(candidate["id"]),{}).size()>=current_load or not world.resource_accessible_to_team(candidate,int(worker.get("team",0))) or not world.resource_allows_worker(candidate,worker): continue
			alternatives.append(candidate)
		alternatives.sort_custom(func(a,b):
			var al: int=world.resource_approach_slots.get(int(a["id"]),{}).size(); var bl: int=world.resource_approach_slots.get(int(b["id"]),{}).size()
			if al!=bl: return al<bl
			var ad:=Vector2(worker["pos"]).distance_squared_to(Vector2(a["pos"])); var bd:=Vector2(worker["pos"]).distance_squared_to(Vector2(b["pos"]))
			return ad<bd if not is_equal_approx(ad,bd) else int(a["id"])<int(b["id"]))
		for candidate in alternatives:
			if not prepare_resource_approach(worker,candidate): continue
			var cursor:=Vector2(worker["pos"]); var travel:=0.0
			for point in worker.get("path",[]): travel+=cursor.distance_to(Vector2(point)); cursor=point
			if travel>maxf(12.0,Vector2(worker["pos"]).distance_to(Vector2(candidate["pos"]))*2.5):
				var slots: Dictionary=world.resource_approach_slots.get(int(candidate["id"]),{})
				slots.erase(int(worker["id"]))
				world.set_entity_field(worker,"resource_approach_slot",null)
				continue
			world.set_entity_field(worker,"resource_id",int(candidate["id"]))
			world.worker_role_system.apply(worker,world.worker_role_system.profile_for_resource(worker,candidate),false)
			world.begin_entity_order(worker,"gather",int(candidate["id"]),candidate["pos"],true)
			return true
	if int(requested_resource.get("amount", 0)) > 0 and prepare_resource_approach(worker, requested_resource):
		return true
	if String(worker.get("movement_domain", "land")) == "water":
		return _continue_fishing(worker, requested_resource)
	var neighbors: Array = []
	var requested_position := Vector2(requested_resource["pos"])
	for candidate_value in _resources_near(requested_position, 6.0):
		var candidate: Dictionary = candidate_value
		if int(candidate.get("id", -1)) == int(requested_resource["id"]) or String(candidate.get("kind", "")) != String(requested_resource.get("kind", "")):
			continue
		if int(candidate.get("amount", 0)) <= 0 or requested_position.distance_squared_to(Vector2(candidate["pos"])) > 36.0:
			continue
		if not world.resource_accessible_to_team(candidate, int(worker.get("team", 0))) or not world.resource_allows_worker(candidate, worker):
			continue
		neighbors.append(candidate)
	neighbors.sort_custom(func(left: Dictionary, right: Dictionary):
		var left_distance := Vector2(worker["pos"]).distance_squared_to(Vector2(left["pos"]))
		var right_distance := Vector2(worker["pos"]).distance_squared_to(Vector2(right["pos"]))
		if not is_equal_approx(left_distance, right_distance):
			return left_distance < right_distance
		return int(left["id"]) < int(right["id"])
	)
	for intermediate in [false, true]:
		# Try the usual approaches across the entire cluster first. Once all
		# are taken, narrow faces can still fit a worker between samples.
		var maximum_travel := INF
		if intermediate:
			if exclusive: break
			maximum_travel = maxf(12.0, Vector2(worker["pos"]).distance_to(requested_position) * 1.5)
			if int(requested_resource["amount"]) > 0 and prepare_resource_approach(worker, requested_resource, true, maximum_travel): return true
		for candidate in neighbors:
			if not prepare_resource_approach(worker, candidate, intermediate, maximum_travel):
				continue
			world.set_entity_field(worker, "resource_id", int(candidate["id"]))
			world.worker_role_system.apply(worker, world.worker_role_system.profile_for_resource(worker, candidate), false)
			world.begin_entity_order(worker, "gather", int(candidate["id"]), candidate["pos"], true)
			return true
	return false


# Retarget only an existing fishing order. Stop/move and queued player orders
# retain priority, and the search uses this boat's sight rather than allied fog.
func _continue_fishing(worker: Dictionary, previous_resource: Variant = null) -> bool:
	if String(worker.get("movement_domain", "land")) != "water" or not bool(worker.get("components", {}).get("worker", {}).get("enabled", false)) or not OrderPipeline.queued(worker).is_empty():
		return false
	var sight := maxf(0.0, float(worker.get("components", {}).get("vision", {}).get("range", 0.0)))
	if sight <= 0.0:
		return false
	var origin := Vector2(worker["pos"])
	var previous_id := int(previous_resource.get("id", -1)) if previous_resource is Dictionary else -1
	var candidates: Array = []
	# Resource cells are indexed at creation. The cost depends on the sight
	# radius, so depleted shoals do not scan a whole supergiant map.
	for y in range(maxi(0, floori(origin.y - sight)), mini(world.map_size.y, floori(origin.y + sight) + 1)):
		for x in range(maxi(0, floori(origin.x - sight)), mini(world.map_size.x, floori(origin.x + sight) + 1)):
			for candidate in world.resource_nodes_by_cell.get(y * world.map_size.x + x, []):
				if int(candidate.get("id", -1)) == previous_id or int(candidate.get("amount", 0)) <= 0:
					continue
				if int(candidate.get("resource_type_id", -1)) != 0 or String(candidate.get("kind", "")) not in ["deep_fish", "shore_fish", "whale"]:
					continue
				if origin.distance_squared_to(Vector2(candidate["pos"])) > sight * sight:
					continue
				if world.resource_accessible_to_team(candidate, int(worker["team"])) and world.resource_allows_worker(candidate, worker):
					candidates.append(candidate)
	candidates.sort_custom(func(left: Dictionary, right: Dictionary):
		var left_distance := origin.distance_squared_to(Vector2(left["pos"]))
		var right_distance := origin.distance_squared_to(Vector2(right["pos"]))
		return left_distance < right_distance if not is_equal_approx(left_distance, right_distance) else int(left["id"]) < int(right["id"]))
	release_resource_approach_slot(worker)
	for candidate in candidates:
		if not prepare_resource_approach(worker, candidate):
			continue
		world.set_entity_field(worker, "resource_id", int(candidate["id"]))
		world.worker_role_system.apply(worker, world.worker_role_system.profile_for_resource(worker, candidate), false)
		world.begin_entity_order(worker, "gather", int(candidate["id"]), candidate["pos"], true)
		return true
	return false


func resource_approach_candidates(worker: Dictionary, resource: Dictionary, runtime_metadata: Dictionary = {}, intermediate: bool = false) -> Array[Vector2]:
	var result: Array[Vector2] = []
	var world_size: Vector2i = world.map_size
	if String(runtime_metadata.get("approach_mode", "perimeter")) == "interior":
		var half_size: Vector2 = resource.get("footprint", {}).get("half_size", Vector2(0.5, 0.5))
		var margin := float(worker.get("footprint_radius", 0.3)) + 0.08
		var extent := Vector2(maxf(0.0, half_size.x - margin), maxf(0.0, half_size.y - margin))
		for offset in [Vector2.ZERO, Vector2(-0.65, -0.65), Vector2(0.65, -0.65), Vector2(0.65, 0.65), Vector2(-0.65, 0.65), Vector2(0.0, -0.75), Vector2(0.75, 0.0), Vector2(0.0, 0.75), Vector2(-0.75, 0.0)]:
			result.append(Coordinates.clamp_world(Vector2(resource["pos"]) + offset * extent, world_size))
		return result
	# Navigation blocks the whole resource cell, so sprite-radius clearance alone
	# is not sufficient for a usable perimeter slot.
	var worker_radius := float(worker.get("footprint_radius", 0.3))
	# Use the outer part of work reach. The old tight ring left only a few
	# usable approaches around the blocked resource cell and trapped arriving
	# or loaded workers between that cell and their neighbours.
	var reach := maxf(0.5, float(resource.get("footprint_radius", 0.2))) + worker_radius + 0.32
	var distance := maxf(float(resource.get("footprint_radius", 0.2)) + worker_radius + 0.12, reach - 0.06)
	for slot_index in range(16):
		var angle := PI + TAU * (float(slot_index) + (0.5 if intermediate else 0.0)) / 16.0
		result.append(Coordinates.clamp_world(Vector2(resource["pos"]) + Vector2(cos(angle), sin(angle)) * distance, world_size))
	if String(worker.get("movement_domain", "land")) == "water":
		var center := Vector2i(Vector2(resource["pos"]).floor())
		var minimum_distance := float(resource.get("footprint_radius", 0.2)) + worker_radius + 0.12
		for y in range(center.y - 2, center.y + 3):
			for x in range(center.x - 2, center.x + 3):
				var berth := Vector2(x + 0.5, y + 0.5)
				var squared := berth.distance_squared_to(Vector2(resource["pos"]))
				if squared <= reach * reach and squared >= minimum_distance * minimum_distance:
					result.append(berth)
	return result


func release_resource_approach_slot(worker: Dictionary) -> void:
	var simulation_world = world
	var resource_id := int(worker.get("resource_id", -1))
	if simulation_world.resource_approach_slots.has(resource_id):
		var reservations: Dictionary = simulation_world.resource_approach_slots[resource_id]
		reservations.erase(int(worker.get("id", -1)))
		if reservations.is_empty():
			simulation_world.resource_approach_slots.erase(resource_id)
		else:
			simulation_world.resource_approach_slots[resource_id] = reservations
	simulation_world.set_entity_field(worker, "resource_approach_slot", null)


func begin_resource_return(worker: Dictionary) -> bool:
	if worker.get("resource_approach_slot") is Vector2 and String(worker.get("gather_stage", "")) == "harvesting":
		var resource: Variant = world.find_resource(int(worker["resource_id"]))
		if resource != null and int(resource.get("amount", 0)) > 0:
			var site := [worker["resource_id"], resource["pos"], worker["resource_approach_slot"]]
			if worker.get("previous_gather_site", []) != site:
				world.set_entity_field(worker, "previous_gather_site", site)
	release_resource_approach_slot(worker)
	var delivery := _reachable_dropoff(worker)
	if delivery.is_empty(): return false
	var dropoff: Dictionary = delivery["building"]
	world.set_entity_field(worker, "gather_stage", "returning")
	world.set_entity_field(worker, "dropoff_id", int(dropoff["id"]))
	world.set_entity_field(worker, "dropoff_position", delivery["position"])
	if not worker["dropoff_position"] is Vector2:
		world.set_entity_field(worker, "gather_stage", "approaching")
		return false
	if Vector2(worker["pos"]).distance_squared_to(Vector2(worker["dropoff_position"])) <= 0.0144:
		# A worker already at the deposit slot has no route to request. An empty
		# same-position route is arrival, not an unreachable automatic return.
		world.set_entity_field(worker, "path", [])
		world.set_entity_field(worker, "path_index", 0)
		world.set_entity_field(worker, "target", worker["pos"])
		world.set_entity_field(worker, "destination", worker["dropoff_position"])
		world.set_entity_field(worker, "path_status", "idle")
		world.set_entity_field(worker, "diagnostic_reason", "")
		return true
	return _assign_delivery_route(worker, delivery)


func _resources_near(origin: Vector2, radius: float) -> Array:
	var resources: Array = []
	var simulation_world = world
	var probe: Variant = simulation_world.tick_pipeline.performance_probe
	var started := Time.get_ticks_usec() if probe != null else 0
	var native_query: bool = native_resource_queries_enabled and radius >= 0.0 and radius <= 32.0 and native_resource_queries_supported
	if profile_resource_query_alternatives and probe != null:
		resource_query_profile_sequence += 1
		native_query = native_query and resource_query_profile_sequence % 2 == 0
	if native_query:
		resources = recovery_kernel.resources_in_radius(simulation_world.resource_nodes_by_cell, simulation_world.map_size, origin, radius)
		if probe != null: probe.observe_microseconds("simulation.gather.resources_near.native", Time.get_ticks_usec() - started)
		return resources
	for y in range(maxi(0, floori(origin.y - radius)), mini(simulation_world.map_size.y, floori(origin.y + radius) + 1)):
		for x in range(maxi(0, floori(origin.x - radius)), mini(simulation_world.map_size.x, floori(origin.x + radius) + 1)):
			for resource in simulation_world.resource_nodes_by_cell.get(y * simulation_world.map_size.x + x, []):
				if origin.distance_squared_to(Vector2(resource["pos"])) <= radius * radius:
					resources.append(resource)
	# Retain the old global roster order before the existing distance ranking.
	resources.sort_custom(func(left, right): return int(left["id"]) < int(right["id"]))
	if probe != null: probe.observe_microseconds("simulation.gather.resources_near.script", Time.get_ticks_usec() - started)
	return resources


func _refresh_dropoff_building(id: int, building: Variant) -> void:
	var profile: Dictionary = dropoff_building_profiles.get(id, {})
	if building == null or String(building.get("state", "complete")) != "complete" or float(building.get("hp", 0.0)) <= 0.0:
		if profile.is_empty(): return
		dropoff_building_profiles.erase(id)
	else:
		var team := int(building.get("team", 0))
		var kind := String(building.get("kind", ""))
		var accepts_generic: bool = world.entity_has_behavior_tag(building, "drop_site")
		var lineage: Array = building.get("unit_lineage", [int(building.get("components", {}).get("identity", {}).get("source_unit_id", -1))])
		if not profile.is_empty() and is_same(profile["building"], building) and profile["team"] == team and profile["kind"] == kind and profile["generic"] == accepts_generic and profile["lineage"] == lineage: return
		# Lineage can grow in place during a technology upgrade.
		dropoff_building_profiles[id] = {"building": building, "team": team, "kind": kind, "generic": accepts_generic, "lineage": lineage.duplicate()}
	# A deposit only depends on this building's eligibility for a given worker.
	# Farm food, production queues, positive HP changes and animation never
	# reach this update. A conversion removes it from one team and adds it to the other.
	for roster: Dictionary in dropoff_rosters.values():
		if building != null and int(building.get("team", 0)) == int(roster["team"]) and dropoff_accepts_resource(building, int(roster["resource"]), roster["allowed"]):
			roster["members"][id] = building
		else:
			roster["members"].erase(id)


func _dropoff_candidates(team: int, resource_type: int, allowed: Dictionary) -> Array:
	var simulation_world = world
	var journal = simulation_world.entity_changes
	var catalog_revision: int = simulation_world.data_repository.revision
	if catalog_revision != dropoff_catalog_revision:
		dropoff_rosters.clear()
		dropoff_catalog_revision = catalog_revision
	var delta: Dictionary = journal.read_changes_since(dropoff_roster_revision if dropoff_roster_epoch == journal.epoch else -1)
	if bool(delta["full"]):
		dropoff_rosters.clear()
		dropoff_building_profiles.clear()
		for building in simulation_world.get_buildings(): _refresh_dropoff_building(int(building["id"]), building)
	else:
		for id in delta["ids"]:
			var building: Variant = simulation_world.buildings_by_id.get(id)
			if building != null or dropoff_building_profiles.has(id): _refresh_dropoff_building(int(id), building)
	dropoff_roster_epoch = journal.epoch
	dropoff_roster_revision = int(delta["revision"])
	var source_ids: Array = allowed.keys()
	source_ids.sort()
	var key := str([team, resource_type, source_ids])
	if not dropoff_rosters.has(key):
		var members := {}
		for profile: Dictionary in dropoff_building_profiles.values():
			var building: Dictionary = profile["building"]
			if int(profile["team"]) == team and dropoff_accepts_resource(building, resource_type, allowed):
				members[int(building["id"])] = building
		if dropoff_rosters.size() >= MAX_DROPOFF_ROSTERS:
			dropoff_rosters.erase(dropoff_rosters.keys()[0])
		dropoff_rosters[key] = {"team": team, "resource": resource_type, "allowed": allowed, "members": members}
	return dropoff_rosters[key]["members"].values()


func nearest_dropoff(worker: Dictionary) -> Variant:
	var drop_site_ids: Array = worker.get("components", {}).get("worker", {}).get("drop_site_ids", [])
	var carried_resource_type := int(worker.get("carried_resource_type_id", -1))
	var allowed: Dictionary = {}
	for value in drop_site_ids:
		if int(value) >= 0:
			allowed[int(value)] = true
	var nearest: Variant = null
	var nearest_distance := INF
	var nearest_id := 2147483647
	for building_value in _dropoff_candidates(int(worker.get("team", 0)), carried_resource_type, allowed):
		var building: Dictionary = building_value
		var distance: float = worker["pos"].distance_squared_to(building["pos"])
		var building_id := int(building["id"])
		if (distance < nearest_distance and not is_equal_approx(distance, nearest_distance)) or (is_equal_approx(distance, nearest_distance) and building_id < nearest_id):
			nearest = building
			nearest_distance = distance
			nearest_id = building_id
	return nearest


func dropoff_accepts_resource(building: Dictionary, resource_type_id: int, worker_allowed_source_ids: Dictionary = {}) -> bool:
	if building == null or String(building.get("state", "complete")) != "complete" or float(building.get("hp", 0.0)) <= 0.0:
		return false
	var source_id := int(building.get("components", {}).get("identity", {}).get("source_unit_id", -1))
	# A task form's original drop-site list is more specific than the building's
	# generic stockpile categories (Hunter food is delivered to Storage Pit).
	if not worker_allowed_source_ids.is_empty():
		var lineage: Array = building.get("unit_lineage", [source_id])
		for value in lineage:
			if worker_allowed_source_ids.has(int(value)): return true
		return false
	var accepted: Variant = world.data_repository.dropoff_resource_ids.get(building.get("kind", ""))
	if accepted is Dictionary: return accepted.has(resource_type_id)
	return world.entity_has_behavior_tag(building, "drop_site")


func assign_command_return_resources(selected: Array, target_building_id: int = -1) -> bool:
	var assigned := 0
	for worker in selected:
		if not world.entity_is_worker(worker) or float(worker.get("carried_amount", 0.0)) <= 0.0:
			continue
		if int(worker.get("worker_role_source_unit_id", -1)) < 0:
			world.worker_role_system.apply(worker, world.worker_role_system.profile_for_resource_type(worker, int(worker.get("carried_resource_type_id", -1))), false)
		var drop_site_ids: Array = worker.get("components", {}).get("worker", {}).get("drop_site_ids", [])
		var allowed: Dictionary = {}
		for value in drop_site_ids:
			if int(value) >= 0:
				allowed[int(value)] = true
		var delivery: Dictionary = {} if target_building_id >= 0 else _reachable_dropoff(worker)
		var dropoff: Variant = world.find_building(target_building_id) if target_building_id >= 0 else delivery.get("building")
		if dropoff == null or int(dropoff.get("team", 0)) != int(worker.get("team", 0)) or not dropoff_accepts_resource(dropoff, int(worker.get("carried_resource_type_id", -1)), allowed):
			continue
		release_resource_approach_slot(worker)
		if target_building_id >= 0: world.release_building_approach_slot(worker)
		world.release_unit_destination(worker)
		world.set_entity_field(worker, "task", "gather")
		# A manual deposit ends here; automatic harvesting keeps its resource ID.
		world.set_entity_field(worker, "resource_id", -1)
		world.set_entity_field(worker, "target_building_id", int(dropoff["id"]))
		world.set_entity_field(worker, "pending_hunt_target_id", -1)
		world.set_entity_field(worker, "gather_stage", "returning")
		world.set_entity_field(worker, "dropoff_id", int(dropoff["id"]))
		if target_building_id >= 0: delivery = _reserve_dropoff_route(worker, dropoff)
		world.set_entity_field(worker, "dropoff_position", delivery.get("position"))
		if not worker["dropoff_position"] is Vector2:
			finish_gather_order(worker, "no_dropoff_slot")
			continue
		world.begin_entity_order(worker, "return_resources", int(dropoff["id"]), worker["dropoff_position"], false)
		_assign_delivery_route(worker, delivery)
		assigned += 1
	return assigned > 0


func dropoff_approach_position(worker: Dictionary, building: Dictionary, avoid: Variant = null) -> Variant:
	return _reserve_dropoff_route(worker, building, avoid).get("position")


func _assign_delivery_route(worker: Dictionary, delivery: Dictionary) -> bool:
	var route: Array[Vector2] = delivery["route"]
	if route.is_empty(): return world.assign_unit_destination(worker, delivery["position"], false)
	return world.approach_system.assign_resolved_route(worker, delivery["position"], route)


func _reserve_dropoff_route(worker: Dictionary, building: Dictionary, avoid: Variant = null) -> Dictionary:
	world.release_building_approach_slot(worker)
	var building_id := int(building["id"])
	var reservations: Dictionary = world.building_approach_slots.get(building_id, {})
	# An older interrupted return can leave its own berth without an owner.
	# Reclaim only this carrier's entry; all other reservations remain solid.
	reservations.erase(int(worker["id"]))
	var candidates: Array[Vector2] = world.available_approach_slots(worker, world.building_perimeter_candidates(worker, building), reservations, true)
	if candidates.is_empty() and String(worker.get("movement_domain", "land")) == "water":
		# A shore Dock can have only one navigable side. Its four fractional
		# perimeter samples may all be covered by one idle boat and a returning
		# carrier, even though a clear berth remains at the end of that side.
		# Include nearby cell centres inside the ordinary deposit reach; the same
		# footprint, reservation and route checks below still decide eligibility.
		var center := Vector2(building["pos"])
		var half_size := Vector2(building.get("footprint", {}).get("half_size", Vector2(0.5, 0.5)))
		var reach := float(worker.get("footprint_radius", 0.3)) + 0.55 + 0.12
		var extent := half_size + Vector2.ONE * reach
		var perimeter: Array[Vector2] = []
		for y in range(maxi(0, floori(center.y - extent.y)), mini(world.map_size.y, ceili(center.y + extent.y))):
			for x in range(maxi(0, floori(center.x - extent.x)), mini(world.map_size.x, ceili(center.x + extent.x))):
				var point := Vector2(x + 0.5, y + 0.5)
				var offset := (point - center).abs() - half_size
				var outside := Vector2(maxf(0.0, offset.x), maxf(0.0, offset.y))
				if outside.length_squared() > 0.0 and outside.length_squared() <= reach * reach:
					perimeter.append(point)
		candidates = world.available_approach_slots(worker, perimeter, reservations, true)
	if avoid is Vector2:
		candidates.assign(candidates.filter(func(point): return point.distance_squared_to(avoid) > 0.0625))
	var best: Variant = null
	var best_length := INF
	var best_route: Array[Vector2] = []
	var origin := Vector2(worker["pos"])
	var planner = world.movement_system.knowledge.planner(world, int(worker.get("team", 0)))
	for candidate in candidates:
		# Euclidean distance bounds every route, so a direct nearest slot ends the search.
		if origin.distance_to(candidate) >= best_length:
			break
		if origin.distance_squared_to(candidate) <= 0.0144:
			best = candidate
			best_length = 0.0
			best_route = []
			break
		var route: Array[Vector2] = planner.find_path(origin, candidate, String(worker.get("movement_domain", "land")), int(worker.get("terrain_restriction", -1)), float(worker.get("footprint_radius", 0.3)))
		if route.is_empty() and origin.distance_squared_to(candidate) > 0.0144:
			continue
		if not route.is_empty() and route.back().distance_squared_to(candidate) > 0.0144:
			continue
		var length := 0.0
		var cursor := origin
		for point in route:
			length += cursor.distance_to(point)
			cursor = point
		if length < best_length:
			best_length = length
			best = candidate
			best_route = route
	if best is Vector2:
		reservations[int(worker["id"])] = best
		world.building_approach_slots[building_id] = reservations
		world.set_entity_field(worker, "target_building_id", building_id)
		world.set_entity_field(worker, "building_approach_slot", best)
		return {"building": building, "position": best, "route": best_route}
	return {}


func finish_gather_order(worker: Dictionary, reason: String) -> void:
	if reason in ["resource_depleted", "resource_unavailable", "cycle_complete"] and preload("res://scripts/farm_reseed.gd").try_reseed(world, worker):
		return
	release_resource_approach_slot(worker)
	world.release_building_approach_slot(worker)
	world.set_entity_field(worker, "target_building_id", -1)
	world.release_unit_destination(worker)
	world.set_entity_field(worker, "task", "idle")
	world.set_entity_field(worker, "resource_id", -1)
	world.set_entity_field(worker, "gather_stage", "none")
	world.set_entity_field(worker, "dropoff_id", -1)
	world.set_entity_field(worker, "dropoff_position", null)
	world.set_entity_field(worker, "pending_hunt_target_id", -1)
	world.worker_role_system.clear(worker)
	world.complete_entity_order(worker, reason)
	EntityComponents.sync_dynamic(worker)


func update_resource_state(resource: Dictionary) -> void:
	if world.resource_digest_job != null: world.resource_digest_job.before_change(int(resource.get("id", -1)))
	var amount := int(resource.get("amount", 0))
	var maximum := maxi(1, int(resource.get("max_amount", amount)))
	var harvestable_building := bool(resource.get("harvestable", false))
	var state_key := "resource_state" if harvestable_building else "state"
	var stage_key := "resource_depletion_stage" if harvestable_building else "depletion_stage"
	var previous_state := String(resource.get(state_key, ""))
	if amount <= 0:
		if String(resource.get("kind", "")) == "tree":
			world.set_entity_field(resource, "tree_phase", "stump")
			world.set_entity_field(resource, "hp", 0.0)
		resource[state_key] = "depleted"
		resource[stage_key] = 2
	elif float(amount) / float(maximum) <= 0.5:
		resource[state_key] = "low"
		resource[stage_key] = 1
	else:
		resource[state_key] = "available"
		resource[stage_key] = 0
	EntityComponents.sync_resource_amount(resource)
	if world.resource_nodes_by_id.has(int(resource.get("id", -1))):
		world.mark_known_resource_dirty(resource)
	if previous_state != "depleted" and String(resource.get(state_key, "")) == "depleted":
		if not harvestable_building:
			world.unregister_forest_resource(resource)
			world.navigation_grid.release_occupant(resource.get("footprint", {}).get("occupied_cells", []), "resource", int(resource.get("id", -1)))
		world.emit_domain_event("resource_depleted", {
			"resource_id": int(resource.get("id", -1)),
			"kind": String(resource.get("kind", "")),
			"building": harvestable_building,
		})


func advance_resource_lifecycle(delta: float) -> void:
	advance_falling_trees(delta)
	var expired_count := 0
	for resource in world.decaying_resource_nodes:
		if int(resource.get("amount", 0)) <= 0:
			expired_count += 1
			continue
		var decay_rate := maxf(0.0, float(resource.get("decay_rate", 0.0)))
		if decay_rate <= 0.0:
			continue
		var previous_age := float(resource.get("decay_elapsed", 0.0))
		world.set_entity_field(resource, "decay_elapsed", previous_age + maxf(0.0, delta))
		# Publish the slow corpse animation even when no whole food unit decays.
		if floori(previous_age) != floori(float(resource["decay_elapsed"])):
			world.mark_known_resource_dirty(resource)
		var accumulator := float(resource.get("decay_accumulator", 0.0)) + decay_rate * maxf(0.0, delta)
		var lost := mini(int(resource.get("amount", 0)), floori(accumulator))
		world.set_entity_field(resource, "decay_accumulator", accumulator - float(lost))
		if lost <= 0:
			continue
		var amount_before := int(resource["amount"])
		world.set_entity_field(resource, "amount", maxi(0, amount_before - lost))
		# update_resource_state releases the depleted footprint incrementally.
		update_resource_state(resource)
		if world.capture_domain_events:
			world.emit_domain_event("resource_decayed", {
				"resource_id": int(resource.get("id", -1)),
				"amount": lost,
				"remaining": int(resource.get("amount", 0)),
			})
		if int(resource.get("amount", 0)) <= 0:
			expired_count += 1
	if expired_count <= 0:
		return
	var active: Array = []
	var retired_ids: Dictionary = {}
	for resource in world.decaying_resource_nodes:
		if int(resource.get("amount", 0)) > 0:
			active.append(resource)
		elif not bool(resource.get("visible_when_depleted", false)):
			retired_ids[int(resource.get("id", -1))] = resource
	world.decaying_resource_nodes = active
	if retired_ids.is_empty():
		return
	# Carcasses are invisible after depletion. Keeping every old corpse in the
	# authoritative roster makes every resource snapshot grow for the match.
	var retained_resources: Array = []
	for resource in world.resource_nodes:
		if not retired_ids.has(int(resource.get("id", -1))):
			retained_resources.append(resource)
	world.resource_nodes = retained_resources
	for resource_id_value in retired_ids.keys():
		var resource_id := int(resource_id_value)
		var retired: Dictionary = retired_ids[resource_id]
		world.mark_known_resource_dirty(retired)
		world.render_entity_projection_cache.erase(resource_id)
		world.resource_nodes_by_id.erase(resource_id)
		var position: Vector2 = retired.get("pos", Vector2.ZERO)
		var cell_index: int = floori(position.y) * world.map_size.x + floori(position.x)
		var cell_resources: Array = world.resource_nodes_by_cell.get(cell_index, [])
		cell_resources.erase(retired)
		if cell_resources.is_empty():
			world.resource_nodes_by_cell.erase(cell_index)


func _reachable_dropoff(worker: Dictionary) -> Dictionary:
	# A nearer compatible depot can be enclosed or have all approaches occupied.
	# Keep the ordinary distance/ID order, then try the next reachable depot.
	var allowed: Dictionary = {}
	for id in worker.get("components", {}).get("worker", {}).get("drop_site_ids", []):
		if int(id) >= 0: allowed[int(id)] = true
	var candidates: Array = _dropoff_candidates(int(worker["team"]), int(worker["carried_resource_type_id"]), allowed)
	var origin := Vector2(worker["pos"])
	candidates.sort_custom(func(a, b):
		var ad := origin.distance_squared_to(a["pos"])
		var bd := origin.distance_squared_to(b["pos"])
		return ad < bd if not is_equal_approx(ad, bd) else int(a["id"]) < int(b["id"]))
	for building in candidates:
		var delivery := _reserve_dropoff_route(worker, building)
		if not delivery.is_empty(): return delivery
	return {}
