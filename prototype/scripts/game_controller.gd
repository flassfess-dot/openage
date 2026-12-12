class_name RoRGameController

const RoRCommands = preload("res://scripts/commands.gd")
const FormationSelection := preload("res://scripts/formation_selection.gd")
const FormationGroup := preload("res://scripts/formation_group.gd")
const FormationCorridor := preload("res://scripts/formation_corridor.gd")
const FormationLifecycle := preload("res://scripts/formation_lifecycle.gd")
const ReplaySystem := preload("res://scripts/replay_system.gd")
const CommandResult := preload("res://scripts/command_result.gd")
const SimulationEventStream := preload("res://scripts/simulation_event_stream.gd")
const CombatAwarenessSystem := preload("res://scripts/combat_awareness_system.gd")
const WildlifeBehaviorSystem := preload("res://scripts/wildlife_behavior_system.gd")
const OrderPipeline := preload("res://scripts/order_pipeline.gd")
const StuckRecovery := preload("res://scripts/stuck_recovery.gd")
const LocalCommandInbox := preload("res://scripts/local_command_inbox.gd")

# Prototype-owned 20 Hz simulation step, independent of rendering and AI cadence.
# libopenage/time/clock.cpp clamps long clock gaps to 50 ms; it does not prescribe
# a 20 Hz simulation rate. Game-speed multipliers are documented in
# doc/reverse_engineering/networking/13-other.md.
const FIXED_STEP_SECONDS: float = 0.05
const GAME_SPEEDS := [1.0, 1.5, 2.0]
const MAX_STEPS_PER_FRAME: int = 4
const FRAME_SIMULATION_BUDGET_USEC: int = 16000
const MAX_RECOVERABLE_PREPARATION_WAIT_SECONDS := 0.5
# Preparation can span several rendered frames. Retain bounded time debt,
# executing at most four ordered steps in any rendered frame.
const MAX_ACCUMULATED_SECONDS: float = FIXED_STEP_SECONDS * (MAX_STEPS_PER_FRAME + 3)
const FORMATION_RECONCILE_INTERVAL_TICKS: int = 2
const QUEUEABLE_ORDERS := ["move", "formation_move", "attack_move", "gather", "return_resources", "build", "repair", "attack", "unload"]
const REPLACING_ORDERS := ["move", "formation_move", "attack_move", "attack", "attack_ground", "convert", "heal", "gather", "return_resources", "board", "unload", "trade", "build", "repair", "stop", "hold"]

var simulation_world
var tick_index: int = 0
var command_queue: Array = []
var next_command_sequence: int = 1
var command_results: Dictionary = {}
var maximum_command_results: int = 0
var event_stream := SimulationEventStream.new()
var combat_awareness := CombatAwarenessSystem.new()
var wildlife_behavior := WildlifeBehaviorSystem.new()
var accumulator_seconds: float = 0.0
var local_command_inbox: LocalCommandInbox
var local_publication_tick := -1
var preparation_waiting := false
var preparation_wait_seconds := 0.0
var preparation_preserved_debt := 0.0
var _render_deadline_usec := 0
var _deferred_ready_tick := -1
var speed_index: int = 1
var paused: bool = false
var formation_groups: Dictionary = {}
var next_formation_group_id: int = 1
var replay_recorder: Variant = null
var replay_source: Variant = null
var record_replay_state_hashes := true
var last_replay_mismatch: String = ""
var performance_probe: Variant = null
var fixed_tick_observer: Variant = null
var stage_observer: Variant = null
var profile_navigation_query_alternatives := "--profile-navigation-query-alternatives" in OS.get_cmdline_user_args()
var frame_simulation_budget_usec := FRAME_SIMULATION_BUDGET_USEC
var yield_ready_tick_for_presentation := true
var before_fixed_tick: Callable = Callable()
var queued_order_codec := ReplaySystem.new()
var queued_unit_ids: Dictionary = {}

func _init(world = null) -> void:
	simulation_world = world
	_rebuild_queued_unit_index()

func set_world(world) -> void:
	simulation_world = world
	_render_deadline_usec = 0
	_deferred_ready_tick = -1
	_rebuild_queued_unit_index()
	if simulation_world != null and simulation_world.has_method("set_performance_probe"):
		simulation_world.set_performance_probe(performance_probe)
	if simulation_world != null and simulation_world.has_method("set_formation_cohesion_active"):
		simulation_world.set_formation_cohesion_active(not formation_groups.is_empty())
	if simulation_world != null and simulation_world.has_method("set_formation_groups_view"):
		simulation_world.set_formation_groups_view(formation_groups)


func set_performance_probe(probe: Variant) -> void:
	performance_probe = probe
	if simulation_world != null and simulation_world.has_method("set_performance_probe"):
		simulation_world.set_performance_probe(probe)


func set_command_result_limit(limit: int) -> void:
	# Tests and replay verification retain complete history by default. The live
	# presentation only needs a bounded window of recent command acknowledgments.
	maximum_command_results = maxi(0, limit)
	_prune_command_results()


func _prune_command_results() -> void:
	if maximum_command_results <= 0 or command_results.size() <= maximum_command_results * 2:
		return
	var sequences: Array = command_results.keys()
	sequences.sort()
	for index in range(sequences.size() - maximum_command_results):
		command_results.erase(sequences[index])


func set_before_fixed_tick(callback: Callable) -> void:
	before_fixed_tick = callback

func enqueue_command(command, record: bool = true, issuer_id: int = 0) -> void:
	if command == null:
		return
	if int(command.sequence_id) <= 0:
		command.assign_envelope(issuer_id, next_command_sequence)
	else:
		# Replayed commands already own their original envelope.
		command.assign_envelope(int(command.issuer_id), int(command.sequence_id))
	next_command_sequence = maxi(next_command_sequence, int(command.sequence_id) + 1)
	command_queue.append(command)
	if record and replay_recorder != null:
		replay_recorder.record_command(command, tick_index)


func start_recording(seed_value: int = 1337, capture_state_hashes: bool = true):
	replay_recorder = ReplaySystem.new()
	replay_recorder.begin(seed_value)
	replay_source = null
	record_replay_state_hashes = capture_state_hashes
	if simulation_world != null:
		simulation_world.set_simulation_seed(seed_value)
	return replay_recorder


func stop_recording():
	var completed = replay_recorder
	replay_recorder = null
	return completed


func install_recording_history(replay_data: Dictionary, capture_state_hashes: bool = false) -> bool:
	var history := ReplaySystem.new()
	if not history.load_dictionary(replay_data):
		return false
	history.state_hashes.clear()
	history.playback_cursor = 0
	replay_recorder = history
	record_replay_state_hashes = capture_state_hashes
	return true


func load_replay(data: Variant) -> bool:
	var source = ReplaySystem.new()
	var loaded := source.load_dictionary(data) if data is Dictionary else source.load_json(String(data))
	if not loaded:
		return false
	replay_source = source
	replay_source.reset_playback()
	last_replay_mismatch = ""
	clear_queue()
	command_results.clear()
	event_stream.clear()
	next_command_sequence = 1
	_inject_replay_commands_for_current_tick()
	if simulation_world != null:
		simulation_world.set_simulation_seed(source.simulation_seed)
	return true

func clear_queue() -> void:
	command_queue.clear()
	local_publication_tick = -1

func reset_timing() -> void:
	_render_deadline_usec = 0
	_deferred_ready_tick = -1
	tick_index = 0
	accumulator_seconds = 0.0
	preparation_waiting = false
	preparation_wait_seconds = 0.0
	preparation_preserved_debt = 0.0
	next_command_sequence = 1
	clear_queue()
	command_results.clear()
	event_stream.clear()
	formation_groups.clear()
	next_formation_group_id = 1
	last_replay_mismatch = ""
	combat_awareness.reset()
	wildlife_behavior.reset()
	_rebuild_queued_unit_index()
	if replay_source != null:
		replay_source.reset_playback()

func set_paused(value: bool) -> void:
	paused = value

func toggle_paused() -> bool:
	paused = not paused
	return paused

func set_speed_multiplier(value: float) -> void:
	var nearest_index := 0
	var nearest_distance := INF
	for index in range(GAME_SPEEDS.size()):
		var distance: float = absf(float(GAME_SPEEDS[index]) - value)
		if distance < nearest_distance:
			nearest_distance = distance
			nearest_index = index
	speed_index = nearest_index

func cycle_speed(direction: int) -> float:
	speed_index = clampi(speed_index + direction, 0, GAME_SPEEDS.size() - 1)
	return get_speed_multiplier()

func get_speed_multiplier() -> float:
	return float(GAME_SPEEDS[speed_index])

func get_interpolation_alpha() -> float:
	return clampf(accumulator_seconds / FIXED_STEP_SECONDS, 0.0, 1.0)


func replay_until_tick(target_tick: int, player_team: int, enemy_team: int) -> bool:
	_render_deadline_usec = 0
	_deferred_ready_tick = -1
	if replay_source == null or simulation_world == null or target_tick < tick_index:
		return false
	var was_paused := paused
	paused = false
	while tick_index < target_tick:
		_run_fixed_tick(player_team, enemy_team)
	# A live player may issue a future command after the last completed tick and
	# save before another tick begins. Restore that pending queue as well.
	_inject_replay_commands_for_current_tick()
	paused = was_paused
	accumulator_seconds = 0.0
	preparation_waiting = false
	preparation_wait_seconds = 0.0
	preparation_preserved_debt = 0.0
	return tick_index == target_tick and last_replay_mismatch.is_empty()

func process_commands() -> void:
	command_queue.sort_custom(_command_less)
	var pending: Array = []
	for command in command_queue:
		if command.tick > tick_index:
			pending.append(command)
			continue
		var command_started := Time.get_ticks_usec() if performance_probe != null else 0
		var previous_tasks := _unit_task_states(command.unit_ids)
		var result: Dictionary = _dispatch_command(command)
		command_results[int(command.sequence_id)] = result
		var event_type := "command_accepted" if bool(result["accepted"]) else "command_rejected"
		event_stream.emit(tick_index, event_type, result)
		if bool(result["accepted"]):
			_emit_command_task_changes(command, previous_tasks)
		if performance_probe != null:
			performance_probe.observe_microseconds("controller.command." + String(command.command_type()), Time.get_ticks_usec() - command_started)
	command_queue = pending
	_prune_command_results()


func _dispatch_command(command) -> Dictionary:
	var rejection_reason := "unsupported_command"
	var is_wall_plan: bool = command.command_type() == "build" and command.params.has("wall_cells")
	if int(command.issuer_id) > 0 and simulation_world.player_registry.status(int(command.issuer_id)) != "active":
		return CommandResult.rejected(command, tick_index, "player_not_active")
	if bool(command.params.get("queue_order", false)) and not is_wall_plan:
		rejection_reason = _queue_deferred_command(command)
		return CommandResult.accepted(command, tick_index) if rejection_reason.is_empty() else CommandResult.rejected(command, tick_index, rejection_reason)
	match command.command_type():
		"move":
			rejection_reason = _apply_move(command)
		"attack_move":
			rejection_reason = _apply_attack_move(command)
		"formation_move":
			rejection_reason = _apply_formation_move(command)
		"attack":
			rejection_reason = _apply_attack(command)
		"attack_ground":
			rejection_reason = _apply_attack_ground(command)
		"convert":
			rejection_reason = _apply_convert(command)
		"heal":
			rejection_reason = _apply_heal(command)
		"martyrdom":
			rejection_reason = _apply_martyrdom(command)
		"delete_entity":
			rejection_reason = _apply_delete_entity(command)
		"gather":
			rejection_reason = _apply_gather(command)
		"return_resources":
			rejection_reason = _apply_return_resources(command)
		"board":
			rejection_reason = _apply_board(command)
		"farm_reserve":
			var granary = simulation_world.find_building(int(command.unit_ids[0])) if command.unit_ids.size() == 1 else null
			if granary == null or (int(command.issuer_id) > 0 and int(granary.get("team", 0)) != int(command.issuer_id)):
				rejection_reason = "invalid_production_building"
			else:
				rejection_reason = preload("res://scripts/farm_reseed.gd").change(simulation_world, granary, int(command.params.get("amount", 0)))
		"unload":
			rejection_reason = _apply_unload(command)
		"set_trade_resource":
			rejection_reason = _apply_set_trade_resource(command)
		"trade":
			rejection_reason = _apply_trade(command)
		"build":
			rejection_reason = _apply_build(command)
		"repair":
			rejection_reason = _apply_repair(command)
		"tribute":
			rejection_reason = _apply_tribute(command)
		"team_intent":
			var recipient := int(command.params.get("target_team",-1))
			var kind := String(command.params.get("intent",""))
			var position := Vector2(command.params.get("target",Vector2.INF))
			if int(command.issuer_id)<=0 or recipient==int(command.issuer_id) or not simulation_world.are_teams_allied(int(command.issuer_id),recipient) or not simulation_world.are_teams_allied(recipient,int(command.issuer_id)):
				rejection_reason="tribute_requires_ally"
			elif kind not in ["cover","attack","resource","transport"] or not position.is_finite() or simulation_world.get_fog_of_war().state_at_world(int(command.issuer_id),position)==0 or int(command.params.get("resource_type_id",0)) not in [0,1,2,3] or int(command.params.get("amount",0))<0 or int(command.params.get("amount",0))>1000:
				rejection_reason="invalid_team_intent"
			else:
				simulation_world.ai_distress_system.team_intents[int(command.issuer_id)]={"sender":int(command.issuer_id),"recipient":recipient,"kind":kind,"position":position,"resource_type_id":int(command.params.get("resource_type_id",0)),"amount":int(command.params.get("amount",0)),"remaining_seconds":30.0}
				rejection_reason=""
		"set_rally_point":
			rejection_reason = _apply_set_rally_point(command)
		"train":
			rejection_reason = _apply_train(command)
		"research":
			rejection_reason = _apply_research(command)
		"cancel_production":
			rejection_reason = _apply_cancel_production(command)
		"gate_mode":
			rejection_reason = simulation_world.gate_system.set_mode(command.unit_ids, command.issuer_id, String(command.params.get("mode", "")))
		"stance":
			rejection_reason = _apply_stance(command)
		"field_service":
			rejection_reason = _apply_service(command)
		"stop", "hold":
			rejection_reason = _apply_halt(command)
		"diplomacy":
			rejection_reason = _apply_diplomacy(command)
		"resign":
			rejection_reason = _apply_resign(command)
		"population_limit":
			rejection_reason = _apply_population_limit(command)
	if rejection_reason.is_empty():
		if is_wall_plan:
			return CommandResult.accepted(command, tick_index)
		if command.command_type() in REPLACING_ORDERS and command.command_type() != "attack" and not bool(command.params.get("autonomous", false)):
			for unit_id in command.unit_ids:
				var unit = simulation_world.find_unit(int(unit_id))
				if unit != null and (int(command.issuer_id) <= 0 or int(unit.get("team", 0)) == int(command.issuer_id)): simulation_world.set_entity_field(unit, "combat_pursuit", false)
		if command.command_type() in REPLACING_ORDERS and command.command_type() not in ["board", "unload"]:
			for unit_id in command.unit_ids:
				var unit = simulation_world.find_unit(int(unit_id))
				if unit != null and (int(command.issuer_id) <= 0 or int(unit.get("team", 0)) == int(command.issuer_id)):
					simulation_world.transport_system.clear_pending_order(unit)
		if command.command_type() in REPLACING_ORDERS and not bool(command.params.get("queued_execution", false)) and not bool(command.params.get("autonomous", false)):
			for unit_id in command.unit_ids:
				var unit = simulation_world.find_unit(int(unit_id))
				if unit != null and (int(command.issuer_id) <= 0 or int(unit.get("team", 0)) == int(command.issuer_id)):
					simulation_world.clear_entity_queued_orders(unit)
					if simulation_world.field_service_enabled: simulation_world.expedition_field.pickup_orders.erase(unit.id)
					queued_unit_ids.erase(int(unit_id))
		return CommandResult.accepted(command, tick_index)
	return CommandResult.rejected(command, tick_index, rejection_reason)


func _queue_deferred_command(command) -> String:
	var command_type := String(command.command_type())
	if command_type not in QUEUEABLE_ORDERS:
		return "queue_unsupported"
	if command.unit_ids.is_empty():
		return "no_eligible_units"
	var units: Array = []
	var seen: Dictionary = {}
	for unit_id in command.unit_ids:
		if seen.has(int(unit_id)):
			continue
		seen[int(unit_id)] = true
		var unit = simulation_world.find_unit(int(unit_id))
		if unit == null or float(unit.get("hp", 0.0)) <= 0.0 or (int(command.issuer_id) > 0 and int(unit.get("team", 0)) != int(command.issuer_id)):
			return "no_eligible_units"
		if command_type in ["gather", "return_resources", "build", "repair"] and not simulation_world.entity_is_worker(unit):
			return "no_eligible_workers"
		if command_type == "attack" and not bool(unit.get("combat_enabled", false)):
			return "no_eligible_units"
		if command_type == "unload" and not bool(unit.get("components", {}).get("cargo", {}).get("enabled", false)):
			return "invalid_transport"
		if OrderPipeline.queued(unit).size() >= OrderPipeline.MAX_QUEUED_ORDERS:
			return "order_queue_full"
		units.append(unit)
	if command_type == "build" and int(command.params.get("planned_foundation_id", -1)) < 0:
		var team := int(units[0].get("team", 0)) if not units.is_empty() else int(command.issuer_id)
		var foundation: Variant = null
		for building_value in simulation_world.get_buildings():
			var building: Dictionary = building_value
			if int(building.get("team", 0)) == team and String(building.get("kind", "")) == String(command.building_type) and String(building.get("state", "complete")) == "foundation" and Vector2(building.get("pos", Vector2.ZERO)).distance_squared_to(Vector2(command.target)) < 0.01:
				foundation = building
				break
		if foundation == null:
			foundation = simulation_world.place_foundation(team, command.building_type, command.target, [], {"gate_axis": int(command.params.get("gate_axis", 0))})
		if foundation == null:
			return String(simulation_world.last_build_failure if not simulation_world.last_build_failure.is_empty() else "build_rejected")
		command.params["planned_foundation_id"] = int(foundation.get("id", -1))
	for unit in units:
		var entry := {
			"tick": tick_index,
			"issuer_id": int(command.issuer_id),
			"sequence_id": int(command.sequence_id),
			"type": command_type,
			"unit_ids": [int(unit.get("id", -1))],
			"params": queued_order_codec.encode_variant(command.params),
		}
		simulation_world.append_entity_queued_order(unit, entry)
		queued_unit_ids[int(unit.get("id", -1))] = true
	return ""


func _advance_deferred_orders() -> void:
	var active_ids: Array = queued_unit_ids.keys()
	active_ids.sort()
	# Gather each queue head once. Per-member copies/scans of an entire cohort
	# would turn a large group waiting at a waypoint into O(N^2) work and storage.
	var movement_cohorts: Dictionary = {}
	for unit_id in active_ids:
		var member = simulation_world.find_unit(int(unit_id))
		if member == null or float(member.get("hp", 0)) <= 0: continue
		var queued: Array = OrderPipeline.queued(member)
		if queued.is_empty() or String(queued[0].get("type", "")) not in ["move", "formation_move", "attack_move"]: continue
		var key := "%d:%d" % [int(queued[0].get("issuer_id", 0)), int(queued[0].get("sequence_id", -1))]
		if not movement_cohorts.has(key): movement_cohorts[key] = {"members": [], "ready": true}
		movement_cohorts[key]["members"].append(member)
		if String(member.get("task", "idle")) != "idle": movement_cohorts[key]["ready"] = false
	for unit_id in active_ids:
		var unit = simulation_world.find_unit(int(unit_id))
		if unit == null or float(unit.get("hp", 0.0)) <= 0.0 or OrderPipeline.queued(unit).is_empty():
			queued_unit_ids.erase(int(unit_id))
			continue
		if String(unit.get("task", "idle")) != "idle":
			continue
		for _attempt in range(OrderPipeline.MAX_QUEUED_ORDERS):
			if OrderPipeline.queued(unit).is_empty():
				break
			var next_entry: Dictionary = OrderPipeline.queued(unit)[0]
			var cohort: Array = []
			if String(next_entry.get("type", "")) in ["move", "formation_move", "attack_move"]:
				var key := "%d:%d" % [int(next_entry.get("issuer_id", 0)), int(next_entry.get("sequence_id", -1))]
				var batch: Dictionary = movement_cohorts.get(key, {})
				if batch.is_empty() or not bool(batch["ready"]): break
				cohort = batch["members"]
				batch["ready"] = false
			var entry: Dictionary = simulation_world.pop_entity_queued_order(unit)
			if not cohort.is_empty():
				entry = entry.duplicate(true)
				entry["unit_ids"] = []
				for member in cohort:
					entry["unit_ids"].append(int(member["id"]))
					if int(member["id"]) != int(unit_id): simulation_world.pop_entity_queued_order(member)
			var deferred = queued_order_codec.command_from_record(entry)
			if deferred == null:
				continue
			deferred.params["queue_order"] = false
			deferred.params["queued_execution"] = true
			var result: Dictionary = _dispatch_command(deferred)
			event_stream.emit(tick_index, "queued_order_started" if bool(result.get("accepted", false)) else "queued_order_rejected", result)
			if bool(result.get("accepted", false)) and String(unit.get("task", "idle")) != "idle":
				break
		if OrderPipeline.queued(unit).is_empty():
			queued_unit_ids.erase(int(unit_id))


func _rebuild_queued_unit_index() -> void:
	queued_unit_ids.clear()
	if simulation_world == null:
		return
	for unit in simulation_world.get_units():
		if float(unit.get("hp", 0.0)) > 0.0 and not OrderPipeline.queued(unit).is_empty():
			queued_unit_ids[int(unit.get("id", -1))] = true


func get_command_result(sequence_id: int) -> Dictionary:
	return command_results.get(sequence_id, {}).duplicate(true)


func events_after(sequence_id: int = 0) -> Array:
	return event_stream.events_after(sequence_id)


func _unit_task_states(unit_ids: Array[int]) -> Dictionary:
	var result: Dictionary = {}
	for unit_id in unit_ids:
		var unit = simulation_world.find_combat_target(unit_id)
		if unit != null:
			result[int(unit_id)] = String(unit.get("task", "idle"))
	return result


func _emit_command_task_changes(command, previous_tasks: Dictionary) -> void:
	var ids: Array = previous_tasks.keys()
	ids.sort()
	for unit_id_value in ids:
		var unit_id := int(unit_id_value)
		var unit = simulation_world.find_combat_target(unit_id)
		if unit == null:
			continue
		var previous_task := String(previous_tasks[unit_id])
		var current_task := String(unit.get("task", "idle"))
		if previous_task == current_task:
			continue
		event_stream.emit(tick_index, "task_changed", {
			"entity_id": unit_id,
			"previous_task": previous_task,
			"current_task": current_task,
			"issuer_id": int(command.issuer_id),
			"command_sequence_id": int(command.sequence_id),
		})


func _all_unit_task_states() -> Array:
	# Combat awareness has already refreshed this stable live-reference roster
	# for the current fixed tick. Reuse it instead of scanning and sorting every
	# unit and building again solely for task-change bookkeeping.
	var result: Array = []
	for unit_value in combat_awareness.tracked_attackers():
		var unit: Dictionary = unit_value
		if float(unit.get("hp", 0.0)) <= 0.0:
			continue
		if simulation_world.entity_is_static(unit) and String(unit.get("state", "complete")) != "complete":
			continue
		result.append(unit)
		result.append(String(unit.get("task", "idle")))
	return result


func _emit_runtime_task_changes(previous_tasks: Array) -> void:
	for index in range(0, previous_tasks.size(), 2):
		var unit: Dictionary = previous_tasks[index]
		if bool(unit.get("removed", false)):
			continue
		var unit_id := int(unit.get("id", -1))
		var previous_task := String(previous_tasks[index + 1])
		var current_task := String(unit.get("task", "idle"))
		if previous_task == current_task:
			continue
		event_stream.emit(tick_index, "task_changed", {
			"entity_id": unit_id,
			"previous_task": previous_task,
			"current_task": current_task,
			"issuer_id": 0,
			"command_sequence_id": 0,
		})


func _forward_domain_events() -> void:
	for domain_event in simulation_world.drain_domain_events():
		if simulation_world.get("match_statistics") != null:
			simulation_world.match_statistics.consume(simulation_world, String(domain_event.get("type", "")), domain_event.get("payload", {}), tick_index)
		event_stream.emit(tick_index, String(domain_event.get("type", "unknown")), domain_event.get("payload", {}))


func _command_less(left, right) -> bool:
	if int(left.tick) != int(right.tick):
		return int(left.tick) < int(right.tick)
	if int(left.sequence_id) != int(right.sequence_id):
		return int(left.sequence_id) < int(right.sequence_id)
	if int(left.issuer_id) != int(right.issuer_id):
		return int(left.issuer_id) < int(right.issuer_id)
	return String(left.command_type()) < String(right.command_type())

func _apply_service(command) -> String:
	const Service := preload("res://scripts/expedition.gd")
	const Inventory := preload("res://scripts/expedition_inventory.gd")
	var world = simulation_world
	var selected := _units_for_ids(command.unit_ids, command.issuer_id)
	if command.issuer_id <= 0 or command.unit_ids.size() != 1 or selected.size() != 1 or selected[0].hp <= 0 or world.battle_over or not world.field_service_enabled:
		return "no_eligible_units"
	var hero: Dictionary = selected[0]
	var action := String(command.params.get("action", ""))
	if Service.ROLES.has(action): return Service.appoint(world, hero, action, String(command.params.get("name", "")))
	if not hero.has("service_role"): return "expedition_item_unavailable"
	match action:
		"search": return Service.search_shrine(world, hero)
		"rally": return _rally_service_group(hero)
		"ability": return Service.use_ability(world, hero, tick_index)
		"pickup":
			var reason: String = world.expedition_field.request_pickup(world, hero, int(command.params.get("pile", -1)))
			if reason.is_empty() and world.expedition_field.pickup_orders.has(hero.id):
				_detach_units_from_formations([hero])
				queued_unit_ids.erase(int(hero.id))
			return reason
		"activate", "drop":
			return Inventory.act(world, hero, int(command.params.get("slot", -1)), String(command.params.get("item", "")), action == "drop", tick_index)
		"balm":
			var slot := Inventory.balm_slot(hero)
			if slot < 0: return "expedition_no_balm"
			return Inventory.act(world, hero, slot, "balm", false, tick_index)
	return "expedition_item_unavailable"

func _apply_move(command) -> String:
	var target = command.target
	var selected = _units_for_ids(command.unit_ids, command.issuer_id)
	if selected.is_empty():
		return "no_eligible_units"
	if bool(command.params.get("preserve_formations", false)) or selected.any(func(unit): return int(unit.get("formation_group_id", -1)) >= 0):
		return "" if _move_preserving_formations(selected, target) else "no_path"
	return "" if simulation_world.assign_command_move(selected, target) else "no_path"

func _apply_attack_move(command) -> String:
	var selected = _units_for_ids(command.unit_ids, command.issuer_id)
	if selected.is_empty():
		return "no_eligible_units"
	return "" if _move_preserving_formations(selected, command.target, Vector2.ZERO, true) else "no_path"

func _apply_formation_move(command) -> String:
	var selected = _units_for_ids(command.unit_ids, command.issuer_id)
	if selected.is_empty():
		return "no_eligible_units"
	var target = command.target
	var formation_name := "RECTANGLE"
	var forward := Vector2.ZERO
	if command.params != null and command.params.has("formation"):
		formation_name = String(command.params["formation"])
	if command.params != null and command.params.has("forward"):
		forward = command.params["forward"]
	if bool(command.params.get("preserve_formations", false)):
		return "" if _move_preserving_formations(selected, target, forward) else "no_path"
	return "" if _assign_formation(selected, target, formation_name, forward) else "no_path"

func _apply_attack(command) -> String:
	var selected = _combat_entities_for_ids(command.unit_ids, command.issuer_id)
	var attackers: Array = selected.filter(func(unit): return bool(unit.get("combat_enabled", false)))
	if attackers.is_empty():
		return "no_eligible_units"
	var target = simulation_world.find_combat_target(command.target_entity_id)
	if target == null or float(target.get("hp", 0.0)) <= 0.0:
		return "invalid_target"
	if attackers.all(func(unit): return simulation_world.are_teams_allied(int(unit.get("team", 0)), int(target.get("team", 0)))):
		return "friendly_target"
	return "" if simulation_world.assign_command_attack(attackers, command.target_entity_id, command.params) else "unreachable_target"


func _apply_attack_ground(command) -> String:
	var selected = _units_for_ids(command.unit_ids, command.issuer_id)
	var attackers: Array = selected.filter(func(unit): return simulation_world.can_attack_ground(unit))
	if attackers.is_empty():
		return "attack_ground_unavailable"
	var target: Vector2 = command.target
	var map_size: Vector2i = simulation_world.get_map_size()
	if target.x < 0.0 or target.y < 0.0 or target.x >= float(map_size.x) or target.y >= float(map_size.y):
		return "invalid_ground_target"
	_detach_units_from_formations(attackers)
	return "" if simulation_world.assign_command_attack_ground(attackers, target) else "no_path"


func _apply_convert(command) -> String:
	var selected = _units_for_ids(command.unit_ids, command.issuer_id)
	var converters: Array = selected.filter(func(unit): return simulation_world.conversion_system.is_converter(unit))
	if converters.is_empty():
		return "no_eligible_converters"
	var target = simulation_world.find_combat_target(command.target_entity_id)
	if target == null or float(target.get("hp", 0.0)) <= 0.0:
		return "invalid_target"
	var rejection: String = simulation_world.conversion_system.validate_target(converters[0], target)
	if not rejection.is_empty():
		return rejection
	_detach_units_from_formations(converters)
	return simulation_world.assign_command_convert(converters, command.target_entity_id)


func _apply_heal(command) -> String:
	var selected = _units_for_ids(command.unit_ids, command.issuer_id)
	var healers: Array = selected.filter(func(unit): return simulation_world.healing_system.is_healer(unit))
	if healers.is_empty():
		return "no_eligible_healers"
	var target = simulation_world.find_unit(command.target_entity_id)
	if target == null or float(target.get("hp", 0.0)) <= 0.0:
		return "invalid_healing_target"
	var rejection: String = simulation_world.healing_system.validate_target(healers[0], target)
	if not rejection.is_empty():
		return rejection
	_detach_units_from_formations(healers)
	return simulation_world.assign_command_heal(healers, command.target_entity_id)


func _apply_martyrdom(command) -> String:
	var selected = _units_for_ids(command.unit_ids, command.issuer_id)
	if selected.is_empty():
		return "no_eligible_martyr"
	return simulation_world.apply_martyrdom(selected)


func _apply_delete_entity(command) -> String:
	if int(command.issuer_id) <= 0:
		return "invalid_issuer"
	if command.unit_ids.is_empty():
		return "no_eligible_entities"
	var selected: Array = []
	var selected_units: Array = []
	for entity_id in command.unit_ids:
		var entity = simulation_world.find_unit(int(entity_id))
		if entity != null:
			selected_units.append(entity)
		else:
			entity = simulation_world.find_building(int(entity_id))
		if entity == null or float(entity.get("hp", 0.0)) <= 0.0 or String(entity.get("death_phase", "alive")) != "alive":
			return "invalid_target"
		if int(entity.get("team", 0)) != int(command.issuer_id):
			return "issuer_team_mismatch"
		selected.append(entity)
	_detach_units_from_formations(selected_units)
	for entity in selected:
		simulation_world.begin_entity_death(entity, {"reason": "delete_entity", "issuer_id": int(command.issuer_id)})
	return ""

func _apply_gather(command) -> String:
	var selected = _units_for_ids(command.unit_ids, command.issuer_id)
	var workers: Array = selected.filter(func(unit): return simulation_world.entity_is_worker(unit))
	if workers.is_empty():
		return "no_eligible_workers"
	var resource = simulation_world.find_resource(command.resource_id)
	if resource == null or int(resource.get("amount", 0)) <= 0:
		return "resource_unavailable"
	if workers.any(func(worker): return not simulation_world.resource_accessible_to_team(resource, int(worker.get("team", 0)))):
		return "resource_not_owned"
	if workers.any(func(worker): return not simulation_world.resource_allows_worker(resource, worker)):
		return "incompatible_gatherer"
	_detach_units_from_formations(workers)
	simulation_world.assign_command_gather(workers, command.resource_id)
	return ""


func _apply_return_resources(command) -> String:
	var selected = _units_for_ids(command.unit_ids, command.issuer_id)
	var workers: Array = selected.filter(func(unit): return simulation_world.entity_is_worker(unit) and float(unit.get("carried_amount", 0.0)) > 0.0)
	if workers.is_empty():
		return "no_carried_resources"
	_detach_units_from_formations(workers)
	return "" if simulation_world.assign_command_return_resources(workers, int(command.target_building_id)) else "invalid_dropoff"


func _apply_board(command) -> String:
	var passengers := _units_for_ids(command.unit_ids, command.issuer_id)
	if int(command.issuer_id) > 0:
		for passenger_id in command.unit_ids:
			if passengers.any(func(passenger): return int(passenger.get("id", -1)) == int(passenger_id)):
				continue
			var artifact = simulation_world.find_unit(int(passenger_id))
			if artifact != null and int(artifact.get("team", -1)) == 0 and simulation_world.entity_has_behavior_tag(artifact, "capturable") and simulation_world.is_entity_visible_to(int(command.issuer_id), artifact):
				passengers.append(artifact)
	if passengers.is_empty():
		return "no_eligible_passengers"
	var transport = simulation_world.find_combat_target(int(command.transport_id))
	if transport == null or (int(command.issuer_id) > 0 and not simulation_world.are_teams_allied(int(command.issuer_id), int(transport.get("team", 0)))):
		return "invalid_transport"
	var rejection: String = simulation_world.transport_system.assign_board_order(passengers, transport)
	if rejection.is_empty():
		_detach_units_from_formations(passengers)
	return rejection


func _apply_unload(command) -> String:
	var transports := _combat_entities_for_ids(command.unit_ids, command.issuer_id)
	if transports.is_empty():
		return "invalid_transport"
	var rejection: String = simulation_world.transport_system.assign_unload_order(transports, command.target, command.passenger_ids)
	if rejection.is_empty():
		_detach_units_from_formations(transports)
	return rejection


func _apply_set_trade_resource(command) -> String:
	var selected := _units_for_ids(command.unit_ids, command.issuer_id)
	var traders: Array = selected.filter(func(unit): return simulation_world.trade_system.is_trader(unit))
	if traders.is_empty() or traders.size() != selected.size():
		return "no_eligible_traders"
	return simulation_world.set_trade_resource(traders, int(command.resource_type_id))


func _apply_trade(command) -> String:
	var selected := _units_for_ids(command.unit_ids, command.issuer_id)
	var traders: Array = selected.filter(func(unit): return simulation_world.trade_system.is_trader(unit))
	if traders.is_empty() or traders.size() != selected.size():
		return "no_eligible_traders"
	var target = simulation_world.find_building(int(command.target_dock_id))
	if target == null:
		return "invalid_trade_dock"
	_detach_units_from_formations(traders)
	return simulation_world.assign_command_trade(traders, target)


func _apply_build(command) -> String:
	var selected = _units_for_ids(command.unit_ids, command.issuer_id)
	var workers: Array = selected.filter(func(unit): return simulation_world.entity_is_worker(unit))
	if workers.is_empty():
		return "no_eligible_workers"
	if command.params.has("wall_cells"):
		return _apply_wall_line(command, workers)
	if command.params.has("planned_foundation_ids"):
		if command.building_type != "wall" or not command.params["planned_foundation_ids"] is Array:
			return "invalid_wall_plan"
		return _start_planned_wall_line(command, workers, command.params["planned_foundation_ids"])
	var planned_foundation_id := int(command.params.get("planned_foundation_id", -1))
	if planned_foundation_id >= 0:
		var planned_foundation = simulation_world.find_building(planned_foundation_id)
		if planned_foundation == null or String(planned_foundation.get("state", "complete")) != "foundation" or int(planned_foundation.get("team", 0)) != int(command.issuer_id):
			return "planned_foundation_unavailable"
		_detach_units_from_formations(workers)
		simulation_world.assign_workers_to_building(workers, planned_foundation, "build")
		return ""
	if bool(command.params.get("plan_only", false)):
		if command.building_type == "gate" and workers.any(func(worker): return OrderPipeline.queued(worker).size() >= OrderPipeline.MAX_QUEUED_ORDERS):
			return "order_queue_full"
		var team := int(workers[0].get("team", 0))
		var foundation = simulation_world.place_foundation(team, command.building_type, command.target, [], {"gate_axis": int(command.params.get("gate_axis", 0))})
		if foundation == null:
			return String(simulation_world.last_build_failure if not simulation_world.last_build_failure.is_empty() else "build_rejected")
		command.params.erase("plan_only")
		command.params["planned_foundation_id"] = int(foundation.get("id", -1))
		command.params["queue_order"] = true
		var queue_reason := _queue_deferred_command(command)
		command.params["queue_order"] = false
		if not queue_reason.is_empty():
			simulation_world.cancel_foundation(int(foundation.get("id", -1)))
			return queue_reason
		return ""
	_detach_units_from_formations(workers)
	var foundation = simulation_world.assign_command_build(workers, command.building_type, command.target, {"gate_axis": int(command.params.get("gate_axis", 0))})
	return "" if foundation != null else String(simulation_world.last_build_failure if not simulation_world.last_build_failure.is_empty() else "build_rejected")


func _apply_wall_line(command, workers: Array) -> String:
	if command.building_type != "wall" or not command.params["wall_cells"] is Array:
		return "invalid_wall_plan"
	var team := int(workers[0].get("team", 0))
	var queued := bool(command.params.get("queue_order", false))
	if queued:
		for worker in workers:
			if OrderPipeline.queued(worker).size() >= OrderPipeline.MAX_QUEUED_ORDERS:
				return "order_queue_full"
	var cells: Array[Vector2i] = []
	for value in command.params["wall_cells"]:
		if not value is Vector2i:
			return "invalid_wall_plan"
		var cell: Vector2i = value
		if cell.x < 0 or cell.y < 0 or cell.x >= simulation_world.map_size.x or cell.y >= simulation_world.map_size.y:
			return "invalid_wall_plan"
		cells.append(cell)
	if cells.is_empty() or cells.size() > maxi(simulation_world.map_size.x, simulation_world.map_size.y):
		return "invalid_wall_plan"
	var plan: Dictionary = simulation_world.plan_wall_line(team, cells)
	var foundation_ids: Array = []
	var rejection := "build_rejected"
	simulation_world.begin_bulk_load()
	for entry in plan["entries"]:
		if not bool(entry["valid"]):
			rejection = String(entry["reason"])
			continue
		if String(entry["status"]) == "existing":
			continue
		var foundation = simulation_world.find_building(int(entry["building_id"])) if String(entry["status"]) == "reuse" else simulation_world.foundation_system.reserve_planned_wall(team, entry["position"])
		if foundation != null:
			foundation_ids.append(int(foundation["id"]))
	simulation_world.end_bulk_load(false)
	if foundation_ids.is_empty():
		return "" if plan["entries"].any(func(entry): return String(entry["status"]) == "existing") else rejection
	if queued:
		_queue_wall_continuation(command, workers, foundation_ids, false)
	else:
		for worker in workers:
			simulation_world.clear_entity_queued_orders(worker)
			queued_unit_ids.erase(int(worker["id"]))
			simulation_world.transport_system.clear_pending_order(worker)
			simulation_world.set_entity_field(worker, "combat_pursuit", false)
		return _start_planned_wall_line(command, workers, foundation_ids)
	return ""


func _start_planned_wall_line(command, workers: Array, ids: Array) -> String:
	var pending := ids.duplicate()
	if pending.size() > 1 and not workers.is_empty():
		var first = simulation_world.find_building(int(pending.front()))
		var last = simulation_world.find_building(int(pending.back()))
		if first != null and last != null:
			var worker_center := Vector2.ZERO
			for worker in workers:
				worker_center += Vector2(worker["pos"])
			worker_center /= float(workers.size())
			# Start at the work front nearest the builders, rather
			# than walking the entire line to the mouse-down end first.
			if worker_center.distance_squared_to(Vector2(last["pos"])) < worker_center.distance_squared_to(Vector2(first["pos"])):
				pending.reverse()
	while not pending.is_empty():
		var foundation = simulation_world.find_building(int(pending.pop_front()))
		if foundation == null or float(foundation.get("hp", 0.0)) <= 0.0 or String(foundation.get("state", "")) != "foundation" or String(foundation.get("kind", "")) != "wall" or int(foundation.get("team", 0)) != int(workers[0].get("team", 0)):
			continue
		_detach_units_from_formations(workers)
		simulation_world.assign_workers_to_building(workers, foundation, "build")
		if not pending.is_empty():
			_queue_wall_continuation(command, workers, pending, true)
		return ""
	return "planned_foundation_unavailable"


func _queue_wall_continuation(command, workers: Array, ids: Array, prepend: bool) -> void:
	# One queue slot holds the rest of a gesture, independently of its length.
	# The ordinary BuildCommand codec keeps this plan in checkpoints and replay.
	var params: Dictionary = queued_order_codec.encode_variant({
		"building_type": "wall", "target": Vector2.ZERO,
		"planned_foundation_ids": ids, "queue_order": true,
	})
	for worker in workers:
		var entry := {
			"tick": tick_index, "issuer_id": int(command.issuer_id),
			"sequence_id": int(command.sequence_id), "type": "build",
			"unit_ids": [int(worker["id"])], "params": params,
		}
		if prepend:
			simulation_world.prepend_entity_queued_order(worker, entry)
		else:
			simulation_world.append_entity_queued_order(worker, entry)
		queued_unit_ids[int(worker["id"])] = true


func _apply_repair(command) -> String:
	var selected = _units_for_ids(command.unit_ids, command.issuer_id)
	var workers: Array = selected.filter(func(unit): return simulation_world.entity_is_worker(unit))
	if workers.is_empty():
		return "no_eligible_workers"
	_detach_units_from_formations(workers)
	return "" if simulation_world.assign_command_repair(workers, command.target_building_id) else "repair_rejected"

func _apply_train(command) -> String:
	if int(command.issuer_id) > 0 and int(command.team) != int(command.issuer_id):
		return "issuer_team_mismatch"
	if not command.unit_ids.is_empty():
		var building = simulation_world.find_building(int(command.unit_ids[0]))
		if building == null or float(building.get("hp", 0.0)) <= 0.0:
			return "invalid_production_building"
		if int(command.issuer_id) > 0 and int(building.get("team", 0)) != int(command.issuer_id):
			return "issuer_team_mismatch"
		var order = simulation_world.enqueue_unit_production(int(building["id"]), int(command.team), String(command.unit_type))
		return "" if order != null else String(simulation_world.last_production_failure if not simulation_world.last_production_failure.is_empty() else "train_rejected")
	return "" if simulation_world.train_unit(command.team, command.unit_type, command.target) else String(simulation_world.last_production_failure if not simulation_world.last_production_failure.is_empty() else "train_rejected")


func _apply_set_rally_point(command) -> String:
	var producers: Array = []
	for entity_id in command.unit_ids:
		var building = simulation_world.find_building(int(entity_id))
		if building == null or float(building.get("hp", 0.0)) <= 0.0 or String(building.get("state", "")) != "complete":
			return "invalid_production_building"
		if int(command.issuer_id) > 0 and int(building.get("team", 0)) != int(command.issuer_id):
			return "issuer_team_mismatch"
		if simulation_world.get_unit_production_options(int(entity_id), int(building.get("team", 0))).is_empty():
			return "invalid_production_building"
		producers.append(building)
	if producers.is_empty():
		return "invalid_production_building"
	for building in producers:
		simulation_world.set_rally_point(int(building["id"]), command.target)
	return ""


func _apply_research(command) -> String:
	if command.unit_ids.is_empty():
		return "missing_research_building"
	var building = simulation_world.find_building(int(command.unit_ids[0]))
	if building == null:
		return "invalid_research_building"
	if int(command.issuer_id) > 0 and int(building.get("team", 0)) != int(command.issuer_id):
		return "issuer_team_mismatch"
	var order = simulation_world.enqueue_research(int(building["id"]), int(building.get("team", 0)), int(command.technology))
	return "" if order != null else String(simulation_world.last_research_failure if not simulation_world.last_research_failure.is_empty() else "research_rejected")


func _apply_cancel_production(command) -> String:
	if command.unit_ids.is_empty():
		return "invalid_production_building"
	var building = simulation_world.find_building(int(command.unit_ids[0]))
	if building == null or float(building.get("hp", 0.0)) <= 0.0:
		return "invalid_production_building"
	if int(command.issuer_id) > 0 and int(building.get("team", 0)) != int(command.issuer_id):
		return "issuer_team_mismatch"
	return "" if simulation_world.cancel_production(int(building["id"]), int(command.queue_index)) else "invalid_queue_item"


func _apply_halt(command) -> String:
	var selected = _units_for_ids(command.unit_ids, command.issuer_id)
	var buildings: Array = []
	if command.command_type() == "stop":
		for entity_id in command.unit_ids:
			var building = simulation_world.find_building(int(entity_id))
			if building != null and float(building.get("hp", 0.0)) > 0.0 and String(building.get("state", "complete")) == "complete" and (int(command.issuer_id) <= 0 or int(building.get("team", 0)) == int(command.issuer_id)):
				buildings.append(building)
	if selected.is_empty() and buildings.is_empty():
		return "no_eligible_units"
	_detach_units_from_formations(selected)
	for unit in selected:
		if unit == null:
			continue
		simulation_world.halt_unit(unit, command.command_type())
		if command.command_type() == "hold":
			simulation_world.set_entity_field(unit, "stance", "stand_ground")
			simulation_world.set_entity_field(unit, "diagnostic_reason", "hold_position")
	for building in buildings:
		simulation_world.stop_waiting_production(int(building.get("id", -1)))
	return ""


func _apply_resign(command) -> String:
	if int(command.issuer_id) <= 0:
		return "invalid_issuer"
	return "" if simulation_world.resign_team(int(command.issuer_id)) else "player_not_active"


func _apply_population_limit(command) -> String:
	# The lobby host is team 1. A network session only accepts this command in
	# that participant's frame; the ordinary command path enforces the same
	# authority during replay and direct controller use.
	if int(command.issuer_id) != 1:
		return "host_only_command"
	var limit := int(command.limit)
	if limit < 1 or limit > 500:
		return "population_limit_invalid"
	var player_teams: Array = simulation_world.player_registry.players.keys()
	player_teams.sort()
	for team_value in player_teams:
		simulation_world.economy_system.set_population_cap(int(team_value), limit)
	return ""


func _apply_diplomacy(command) -> String:
	var issuer := int(command.issuer_id)
	if issuer <= 0:
		return "invalid_issuer"
	if int(command.target_team) == issuer:
		return "diplomacy_self_target"
	if not simulation_world.player_registry.players.has(int(command.target_team)):
		return "diplomacy_player_missing"
	if not RoRCommands.is_valid_diplomacy_relation(String(command.relation)):
		return "diplomacy_relation_invalid"
	return "" if simulation_world.set_diplomacy_relation(issuer, int(command.target_team), String(command.relation)) else "diplomacy_rejected"


func _apply_tribute(command) -> String:
	return simulation_world.pay_tribute(int(command.issuer_id), int(command.target_team), int(command.resource_type_id), int(command.amount))


func _apply_stance(command) -> String:
	var selected = _units_for_ids(command.unit_ids, command.issuer_id)
	if selected.is_empty():
		return "no_eligible_units"
	var stance := String(command.params.get("stance", ""))
	if not RoRCommands.is_valid_stance(stance):
		return "invalid_stance"
	for unit in selected:
		simulation_world.set_entity_field(unit, "stance", stance)
		simulation_world.set_entity_field(unit, "combat_pursuit", false)
		simulation_world.set_entity_field(unit, "diagnostic_reason", "stance:%s" % stance)
	return ""

func _units_for_ids(unit_ids: Array[int], issuer_id: int = 0) -> Array:
	var selected: Array = []
	for id in unit_ids:
		var unit = simulation_world.find_unit(id)
		if unit != null and (issuer_id <= 0 or int(unit.get("team", 0)) == issuer_id):
			selected.append(unit)
	return selected


func _combat_entities_for_ids(entity_ids: Array[int], issuer_id: int = 0) -> Array:
	var selected: Array = []
	for entity_id in entity_ids:
		var entity = simulation_world.find_combat_target(entity_id)
		if entity != null and (issuer_id <= 0 or int(entity.get("team", 0)) == issuer_id):
			selected.append(entity)
	return selected

func _move_preserving_formations(selected: Array, target: Vector2, forward: Vector2 = Vector2.ZERO, attack_move: bool = false) -> bool:
	# All selected members leave their old destinations together. Reserving one
	# batch at a time against the next batch's stale slots creates phantom gaps.
	for unit in selected: simulation_world.release_unit_destination(unit)
	var batches: Dictionary = {}
	var center := Vector2.ZERO
	var independent: Array = []
	for unit in selected:
		center += Vector2(unit["pos"])
		if simulation_world.entity_is_worker(unit) and int(unit.get("formation_group_id", -1)) < 0:
			independent.append(unit)
			continue
		var key := "%d:%s" % [int(unit.get("formation_group_id", -1)), FormationSelection.type_for(unit, formation_groups)]
		if not batches.has(key): batches[key] = []
		batches[key].append(unit)
	center /= float(maxi(1, selected.size()))
	var resolved := false
	var keys := batches.keys()
	keys.sort()
	for key in keys:
		var members: Array = batches[key]
		var group_center := Vector2.ZERO
		for member in members: group_center += Vector2(member["pos"])
		group_center /= float(members.size())
		var destination := target + group_center - center if batches.size() > 1 else target
		var accepted := _assign_formation(members, destination, FormationSelection.type_for(members[0], formation_groups), forward)
		resolved = accepted or resolved
		if accepted and attack_move:
			for member in members:
				if String(member.get("task", "")) != "move": continue
				simulation_world.set_entity_field(member, "task", "attack_move")
				member["attack_move_destination"] = member["destination"]
				simulation_world.begin_entity_order(member, "attack_move", -1, member["destination"], false)
				var group = formation_groups.get(int(member["formation_group_id"]))
				if group != null: group.order_kind = "attack_move"
	if not independent.is_empty():
		var accepted: bool = simulation_world.assign_command_attack_move(independent, target) if attack_move else simulation_world.assign_command_move(independent, target)
		resolved = accepted or resolved
	return resolved


func _assign_formation(selected: Array, anchor: Vector2, formation_name: String, requested_forward: Vector2 = Vector2.ZERO, partition: bool = true) -> bool:
	if selected.is_empty():
		return false
	if partition:
		var partitions := _formation_partitions(selected)
		if partitions.size() > 1:
			for unit in selected: simulation_world.release_unit_destination(unit)
			var resolved := false
			for members in partitions: resolved = _assign_formation(members, anchor, formation_name, requested_forward, false) or resolved
			return resolved
	var formation_probe_started := Time.get_ticks_usec() if performance_probe != null else 0
	var clamped_anchor := anchor
	clamped_anchor.x = clampf(clamped_anchor.x, 1.0, simulation_world.get_map_size().x - 1.0)
	clamped_anchor.y = clampf(clamped_anchor.y, 1.0, simulation_world.get_map_size().y - 1.0)

	var center := Vector2.ZERO
	for unit in selected:
		center += unit["pos"]
	center /= float(selected.size())

	# A short RMB move keeps the group's current front. Only an explicit drag
	# rotates it; a new group without a front initially faces along its route.
	var forward := requested_forward.normalized() if requested_forward.length_squared() > 0.0001 else Vector2.ZERO
	if forward == Vector2.ZERO:
		var existing_forward: Vector2 = selected[0].get("formation_forward", Vector2.ZERO)
		if existing_forward.length_squared() > 0.0001 and center.distance_to(clamped_anchor) <= 8.0:
			forward = existing_forward.normalized()
	if forward == Vector2.ZERO:
		forward = (clamped_anchor - center).normalized()
	if forward == Vector2.ZERO:
		forward = Vector2(0.0, -1.0)
	var formation_facing: int = simulation_world.facing_for_vector(forward)
	var ordered := selected.duplicate()
	ordered.sort_custom(func(left, right): return int(left["id"]) < int(right["id"]))
	var member_ids: Array[int] = []
	var previous_assignments: Dictionary = {}
	var previous_group_id := -1
	var resolved_count := 0
	for unit in ordered:
		member_ids.append(int(unit["id"]))
		var unit_group_id := int(unit.get("formation_group_id", -1))
		if previous_group_id < 0:
			previous_group_id = unit_group_id
		elif previous_group_id != unit_group_id:
			previous_group_id = -2
	var previous_group = formation_groups.get(previous_group_id)
	if previous_group != null and previous_group.formation_type == formation_name and previous_group.member_ids == member_ids:
		for unit in ordered:
			if int(unit.get("formation_slot_id", -1)) >= 0:
				previous_assignments[int(unit["id"])] = int(unit["formation_slot_id"])
	var replaced_group_ids: Dictionary = {}
	for unit in ordered:
		var replaced_group_id := int(unit.get("formation_group_id", -1))
		if replaced_group_id >= 0:
			replaced_group_ids[replaced_group_id] = true
	var spacing := 1.0
	for unit in ordered:
		spacing = maxf(spacing, float(unit.get("footprint_radius", 0.3)) * 2.0 + float(unit.get("minimum_clearance", 0.0)) + 0.08)
	var reuse: bool = previous_group != null and previous_group.member_ids == member_ids
	var same_layout: bool = reuse and previous_group.formation_type == formation_name and previous_group.forward.is_equal_approx(forward) and is_equal_approx(previous_group.spacing, spacing) and previous_group.deployed_columns == 0 and previous_group.slots.size() == ordered.size()
	# A repeated order keeps each member's relative slot even when the front
	# rotates a little; only a formation-type change reshuffles the roster.
	var retain_assignments: bool = reuse and previous_group.formation_type == formation_name
	var group = previous_group if reuse else FormationGroup.new(next_formation_group_id, member_ids, clamped_anchor, forward, formation_name, spacing)
	if not reuse:
		next_formation_group_id += 1
		# A fresh moving frame starts at the group's centre. A reused group keeps
		# its frame so a repeated order translates the march instead of pulling
		# everyone back to the centroid ("gathering in the middle").
		group.march_anchor = center
	group.anchor = clamped_anchor
	group.order_kind = "move"
	group.forward = forward
	group.spacing = spacing
	group.formation_type = formation_name
	group.preferred_formation_type = formation_name
	group.deployed_columns = 0
	group.rebuild_slots()
	group.policy["orientation"] = "command" if requested_forward.length_squared() > 0.0001 else "route"
	if performance_probe != null:
		performance_probe.observe_microseconds("formation.group_setup", Time.get_ticks_usec() - formation_probe_started)
		formation_probe_started = Time.get_ticks_usec()
	var corridor_plan := _configure_group_route(group, ordered, center)
	if performance_probe != null:
		performance_probe.observe_microseconds("formation.corridor", Time.get_ticks_usec() - formation_probe_started)
		formation_probe_started = Time.get_ticks_usec()
	if same_layout and group.deployed_columns == 0 and previous_assignments.size() == ordered.size():
		group.assignments = previous_assignments
	else:
		group.assign_units(ordered, previous_assignments if retain_assignments else {})
	if performance_probe != null:
		performance_probe.observe_microseconds("formation.assignment", Time.get_ticks_usec() - formation_probe_started)
		formation_probe_started = Time.get_ticks_usec()
	formation_groups[group.group_id] = group
	var member_waypoint_sets := FormationCorridor.member_waypoint_sets(corridor_plan, ordered.size(), formation_name, group.spacing, forward)
	var route_envelope := _formation_route_envelope(ordered, member_waypoint_sets, group.assignments)
	var prevalidated_direct_routes := bool(route_envelope.get("open", false))
	var intent_microseconds := 0
	var route_microseconds := 0
	for unit in ordered: simulation_world.release_unit_destination(unit)
	for unit in ordered:
		var member_started := Time.get_ticks_usec() if performance_probe != null else 0
		var assigned_slot: Dictionary = group.slot_for(int(unit["id"]))
		simulation_world.conversion_system.cancel(unit, "new_order")
		simulation_world.healing_system.cancel(unit, "new_order")
		simulation_world.release_resource_approach_slot(unit)
		simulation_world.release_building_approach_slot(unit)
		simulation_world.clear_combat_intent(unit)
		if simulation_world.entity_is_worker(unit):
			simulation_world.worker_role_system.clear(unit)
			simulation_world.set_entity_field(unit, "pending_hunt_target_id", -1)
		simulation_world.set_entity_fields(unit, {
			"target_building_id": -1, "gather_stage": "none", "task": "move", "target_id": -1, "resource_id": -1,
			"preferred_formation": formation_name, "formation_group_id": group.group_id,
			"formation_slot_id": assigned_slot["slot_id"], "formation_slot_capacity": assigned_slot["capacity_radius"],
			"formation_forward": forward, "formation_facing": formation_facing,
			"formation_home": assigned_slot["world"], "formation_slot_mode": "soft",
		})
		var member_waypoints: Array[Vector2] = []
		var slot_id := int(assigned_slot["slot_id"])
		if slot_id >= 0 and slot_id < member_waypoint_sets.size():
			member_waypoints.assign(member_waypoint_sets[slot_id])
		# A command replaces intent even when the previous task was also move.
		# Route refreshes inside recovery keep their existing order and budget.
		simulation_world.begin_entity_order(unit, "move", -1, assigned_slot["world"], false)
		StuckRecovery.reset(unit)
		if performance_probe != null:
			intent_microseconds += Time.get_ticks_usec() - member_started
			member_started = Time.get_ticks_usec()
		if simulation_world.assign_unit_waypoints(unit, member_waypoints, assigned_slot["world"], prevalidated_direct_routes, route_envelope):
			simulation_world.set_entity_field(unit, "formation_home", unit["destination"])
			group.set_reserved_home(assigned_slot, unit["destination"])
			resolved_count += 1
		if performance_probe != null: route_microseconds += Time.get_ticks_usec() - member_started
	if performance_probe != null:
		performance_probe.observe_microseconds("formation.member_intents", intent_microseconds)
		performance_probe.observe_microseconds("formation.path_publication", route_microseconds)
		performance_probe.observe_microseconds("formation.member_routes", Time.get_ticks_usec() - formation_probe_started)
	_set_group_lifecycle_state(group, FormationLifecycle.TRAVEL if resolved_count > 0 else FormationLifecycle.ASSEMBLE, "formation_command" if resolved_count > 0 else "route_blocked")
	for replaced_group_id in replaced_group_ids.keys():
		if int(replaced_group_id) != group.group_id:
			_reconcile_formation_group(int(replaced_group_id))
	return resolved_count > 0

func update_formation_group_members(group_id: int, requested_member_ids: Array[int]) -> void:
	if not formation_groups.has(group_id):
		return
	var requested: Dictionary = {}
	var affected_groups: Dictionary = {}
	for member_id in requested_member_ids:
		requested[int(member_id)] = true
	for member_id in formation_groups[group_id].member_ids:
		if requested.has(member_id): continue
		var unit = simulation_world.find_unit(member_id)
		if unit != null and int(unit.get("formation_group_id", -1)) == group_id:
			_clear_unit_formation(unit)
	var new_ids: Array = requested.keys()
	new_ids.sort()
	for member_id in new_ids:
		var unit = simulation_world.find_unit(member_id)
		if unit == null or float(unit.get("hp", 0.0)) <= 0.0: continue
		var current_group_id := int(unit.get("formation_group_id", -1))
		if current_group_id >= 0 and current_group_id != group_id:
			affected_groups[current_group_id] = true
		simulation_world.set_entity_field(unit, "formation_group_id", group_id)
	_reconcile_formation_group(group_id, new_ids)
	var old_ids: Array = affected_groups.keys()
	old_ids.sort()
	for affected_group_id in old_ids:
		_reconcile_formation_group(int(affected_group_id))

func reconcile_formation_groups() -> void:
	var group_ids: Array = formation_groups.keys()
	group_ids.sort()
	for group_id in group_ids:
		_reconcile_formation_group(int(group_id))

func _reconcile_formation_group(group_id: int, requested_member_ids: Variant = null) -> void:
	if not formation_groups.has(group_id):
		return
	var group = formation_groups[group_id]
	var members: Array = []
	var candidate_ids: Array = group.member_ids
	if requested_member_ids is Array:
		candidate_ids = requested_member_ids.duplicate()
		candidate_ids.sort()
	for member_id_value in candidate_ids:
		var unit = simulation_world.find_unit(int(member_id_value))
		if unit == null:
			continue
		if int(unit.get("formation_group_id", -1)) != group_id:
			continue
		if float(unit.get("hp", 0.0)) <= 0.0:
			_clear_unit_formation(unit)
		else:
			members.append(unit)
	if members.is_empty():
		_set_group_lifecycle_state(group, FormationLifecycle.DISBAND, "no_members")
		formation_groups.erase(group_id)
		return
	var current_ids: Array[int] = []
	var occupied := {}
	var valid_slots := true
	for unit in members:
		current_ids.append(int(unit["id"]))
		var slot_index := int(group.assignments.get(unit["id"], -1))
		if slot_index < 0 or slot_index >= group.slots.size() or occupied.has(slot_index):
			valid_slots = false
		occupied[slot_index] = true
	if valid_slots and current_ids == group.member_ids:
		_update_group_lifecycle(group, members)
		return
	# Casualties and detached members leave holes until the next explicit march
	# or reform. Surviving routes and occupied slots remain stable during combat.
	if valid_slots:
		var retained: Dictionary = {}
		for id in current_ids: retained[id] = true
		for id in group.member_ids:
			if not retained.has(id): group.assignments.erase(id)
		group.member_ids = current_ids
		_update_group_lifecycle(group, members)
		return
	var previous_assignments: Dictionary = group.assignments.duplicate(true)
	# Slot ids are dense indices: a rebuild after casualties renumbers them, so a
	# raw old index would point at a different position. Retain by matching each
	# member's old local slot position to the nearest new slot instead.
	var old_local_by_unit: Dictionary = {}
	for unit_id in previous_assignments:
		var old_slot_index := int(previous_assignments[unit_id])
		if old_slot_index >= 0 and old_slot_index < group.slots.size():
			old_local_by_unit[unit_id] = Vector2(group.slots[old_slot_index]["local"])
	group.member_ids = current_ids
	group.rebuild_slots()
	var center := Vector2.ZERO
	for unit in members:
		center += unit["pos"]
	center /= float(members.size())
	var corridor_plan := _configure_group_route(group, members, center)
	var remapped_assignments: Dictionary = {}
	for unit_id in old_local_by_unit:
		var old_local: Vector2 = old_local_by_unit[unit_id]
		var best_index := -1
		var best_distance := INF
		for index in range(group.slots.size()):
			var distance := Vector2(group.slots[index]["local"]).distance_squared_to(old_local)
			if distance < best_distance:
				best_distance = distance
				best_index = index
		if best_index >= 0:
			remapped_assignments[unit_id] = best_index
	group.assign_units(members, remapped_assignments)
	var formation_facing: int = simulation_world.facing_for_vector(group.forward)
	var member_waypoint_sets := FormationCorridor.member_waypoint_sets(corridor_plan, members.size(), group.formation_type, group.spacing, group.forward)
	for unit in members: simulation_world.release_unit_destination(unit)
	for unit in members:
		var assigned_slot: Dictionary = group.slot_for(int(unit["id"]))
		simulation_world.set_entity_field(unit, "formation_slot_id", assigned_slot["slot_id"])
		simulation_world.set_entity_field(unit, "formation_slot_capacity", assigned_slot["capacity_radius"])
		simulation_world.set_entity_field(unit, "formation_forward", group.forward)
		simulation_world.set_entity_field(unit, "formation_facing", formation_facing)
		simulation_world.set_entity_field(unit, "formation_home", assigned_slot["world"])
		if String(unit.get("task", "idle")) in ["idle", "move"]:
			simulation_world.set_entity_field(unit, "task", "move")
			var member_waypoints: Array[Vector2] = []
			var slot_index := int(assigned_slot["slot_id"])
			if slot_index < member_waypoint_sets.size():
				member_waypoints.assign(member_waypoint_sets[slot_index])
			if simulation_world.assign_unit_waypoints(unit, member_waypoints, assigned_slot["world"]):
				group.set_reserved_home(assigned_slot, unit["destination"])
				simulation_world.set_entity_field(unit, "formation_home", unit["destination"])
	_update_group_lifecycle(group, members)


func _update_group_lifecycle(group, members: Array) -> void:
	var stranded: Array = []
	var captain_present := false
	for unit in members:
		if unit.get("service_role") == "captain": captain_present = true
		if String(unit.get("task", "")) == "idle" and unit.get("diagnostic_reason") in ["no_path", "no_group_route"]:
			stranded.append(unit)
	if not stranded.is_empty():
		simulation_world.movement_system.resume_failed_formation_members(group, stranded)
	var transition: Dictionary = FormationLifecycle.evaluate(group, members, tick_index, Callable(simulation_world, "find_combat_target"))
	# Apply per-unit slot modes AFTER evaluate so the freshly computed group
	# constraint reaches members on the transition tick itself. REFORM holds
	# slots strictly ("hard"), disabling the shared-motion fast path so members
	# steer individually back into place instead of translating past their slots.
	for unit in members:
		var task := String(unit.get("task", ""))
		var slot_mode := "released" if task == "attack" else ("hard" if String(group.slot_constraint_mode) == "hard" else "soft")
		if unit.get("formation_slot_mode") != slot_mode:
			simulation_world.set_entity_field(unit, "formation_slot_mode", slot_mode)
	if bool(transition["changed"]):
		if captain_present and transition["current"] == FormationLifecycle.REGROUP:
			for unit in members:
				# Wake only stragglers without a player order to resume.
				var home: Variant = unit.get("formation_home")
				if unit.task == "idle" and unit.get("order_queue", []).is_empty() and home is Vector2 and Vector2(unit.pos).distance_squared_to(home) > 0.25:
					simulation_world.assign_command_move([unit], home)
		event_stream.emit(tick_index, "formation_state_changed", {
			"group_id": int(group.group_id),
			"previous_state": String(transition["previous"]),
			"current_state": String(transition["current"]),
			"reason": String(transition["reason"]),
			"revision": int(group.lifecycle_revision),
		})


func _rally_service_group(officer: Dictionary) -> String:
	var group = formation_groups.get(int(officer.get("formation_group_id", -1)))
	if group == null or officer.get("service_role") != "captain":
		return "expedition_no_formation"
	var members: Array = _units_for_ids(group.member_ids, int(officer.team)).filter(func(unit):
		return unit.hp > 0 and unit.formation_group_id == group.group_id)
	if members.size() < 2: return "expedition_no_formation"
	return "" if _assign_formation(members, officer.pos, group.preferred_formation_type, group.forward) else "no_path"


func _set_group_lifecycle_state(group, state: String, reason: String) -> void:
	var transition: Dictionary = FormationLifecycle.transition(group, state, reason)
	group.slot_constraint_mode = FormationLifecycle.slot_mode_for(state)
	if bool(transition["changed"]):
		event_stream.emit(tick_index, "formation_state_changed", {
			"group_id": int(group.group_id),
			"previous_state": String(transition["previous"]),
			"current_state": String(transition["current"]),
			"reason": reason,
			"revision": int(group.lifecycle_revision),
		})

func _formation_partitions(members: Array) -> Array:
	var maximums := {}
	for unit in members:
		var config := "%d:%s:%d" % [int(unit.get("team", 0)), String(unit.get("movement_domain", "land")), int(unit.get("terrain_restriction", -1))]
		maximums[config] = maxf(float(maximums.get(config, 0)), float(unit.get("footprint_radius", 0.3)))
	var groups := {}
	for unit in members:
		var team := int(unit.get("team", 0))
		var domain := String(unit.get("movement_domain", "land"))
		var restriction := int(unit.get("terrain_restriction", -1))
		var config := "%d:%s:%d" % [team, domain, restriction]
		var planner = simulation_world.movement_system.knowledge.planner(simulation_world, team)
		var region: int = planner.component_id(Vector2i(Vector2(unit["pos"]).floor()), domain, restriction, maximums[config])
		var key := "%s:%d" % [config, region] if region >= 0 else "unit:%d" % int(unit["id"])
		if not groups.has(key): groups[key] = []
		groups[key].append(unit)
	var keys := groups.keys()
	keys.sort()
	var result := []
	for key in keys: result.append(groups[key])
	return result


func _configure_group_route(group, members: Array, start_center: Vector2) -> Dictionary:
	var route_stage := Time.get_ticks_usec() if performance_probe != null else 0
	var maximum_radius := 0.0
	var movement_domain := String(members[0].get("movement_domain", "land")) if not members.is_empty() else "land"
	var restriction_id := int(members[0].get("terrain_restriction", -1)) if not members.is_empty() else -1
	var homogeneous_movement := not members.is_empty()
	for unit in members:
		maximum_radius = maxf(maximum_radius, float(unit.get("footprint_radius", 0.3)))
		if String(unit.get("movement_domain", "land")) != movement_domain or int(unit.get("terrain_restriction", -1)) != restriction_id:
			homogeneous_movement = false
	var corridor_plan := {"route": [], "modes": [], "required_width": 1, "has_compression": false}
	if homogeneous_movement:
		var planner = simulation_world.movement_system.knowledge.planner(simulation_world, int(members[0].get("team", 0)))
		var start_cell := Vector2i(start_center.floor())
		var region: int = planner.component_id(Vector2i(Vector2(members[0]["pos"]).floor()), movement_domain, restriction_id, maximum_radius)
		if region < 0 or planner.component_id(start_cell, movement_domain, restriction_id, maximum_radius) != region:
			var best := INF
			for member in members:
				var position := Vector2(member["pos"])
				var distance := position.distance_squared_to(start_center)
				if distance < best:
					best = distance
					start_cell = Vector2i(position.floor())
			start_center = Vector2(start_cell) + Vector2(0.5, 0.5)
		if performance_probe != null:
			performance_probe.observe_microseconds("formation.corridor.knowledge", Time.get_ticks_usec() - route_stage)
			route_stage = Time.get_ticks_usec()
		corridor_plan = FormationCorridor.plan(start_center, group.anchor, group.formation_type, members.size(), group.spacing, maximum_radius, planner, planner.grid, movement_domain, restriction_id)
		if performance_probe != null:
			performance_probe.observe_microseconds("formation.corridor.plan", Time.get_ticks_usec() - route_stage)
			route_stage = Time.get_ticks_usec()
	if not corridor_plan["route"].is_empty():
		group.anchor = corridor_plan["route"][-1]
		# Tail clearance controls travel, not the final deployment. A long army
		# can finish crossing a short passage and then assemble in the open area.
		# Keeping the corridor's last column count here produced enormous final
		# columns extending beyond the map even when the preferred shape fitted.
		var deployed := 0
		var deployment_forward: Vector2 = group.forward
		var geometry = FormationGroup.Geometry
		var local: Array[Vector2] = geometry.local_slots(members.size(), group.formation_type, group.spacing)
		var planner = simulation_world.movement_system.knowledge.planner(simulation_world, int(members[0].get("team", 0)))
		var preferred_positions: Array[Vector2] = geometry.world_slots(local, group.anchor, deployment_forward)
		if not preferred_positions.all(func(position): return planner.is_position_walkable(position, maximum_radius, movement_domain, restriction_id)):
			deployment_forward = FormationCorridor._world_route_direction(corridor_plan["route"], corridor_plan["route"].size() - 1)
			for width in range(geometry.line_width(members.size()), 0, -1):
				deployed = width
				local = geometry.ranks(members.size(), width, group.spacing)
				var candidate_positions: Array[Vector2] = geometry.world_slots(local, group.anchor, deployment_forward)
				if candidate_positions.all(func(position): return planner.is_position_walkable(position, maximum_radius, movement_domain, restriction_id)): break
		group.deployed_columns = deployed
		corridor_plan["deployment_local"] = local
		corridor_plan["deployment_forward"] = deployment_forward
		var positions: Array[Vector2] = geometry.world_slots(local, group.anchor, deployment_forward)
		for index in range(group.slots.size()):
			group.slots[index]["local"] = local[index]
			group.slots[index]["world"] = positions[index]
			group.slots[index]["forward"] = deployment_forward
			group.slots[index]["protected_layout"] = group.formation_type == geometry.BLOCK and deployed == 0
	group.route.assign(corridor_plan["route"])
	group.corridor_modes.assign(corridor_plan["modes"])
	group.required_corridor_width = int(corridor_plan["required_width"])
	group.has_compression = bool(corridor_plan["has_compression"])
	if performance_probe != null: performance_probe.observe_microseconds("formation.corridor.deployment", Time.get_ticks_usec() - route_stage)
	return corridor_plan


func _formation_route_envelope(members: Array, waypoint_sets: Array, assignments: Dictionary) -> Dictionary:
	if members.is_empty() or waypoint_sets.size() != members.size():
		return {"open": false}
	var movement_domain := String(members[0].get("movement_domain", "land"))
	var restriction_id := int(members[0].get("terrain_restriction", -1))
	var minimum := Vector2(INF, INF)
	var maximum := Vector2(-INF, -INF)
	var maximum_radius := 0.0
	for member in members:
		if String(member.get("movement_domain", "land")) != movement_domain or int(member.get("terrain_restriction", -1)) != restriction_id:
			return {"open": false}
		var position: Vector2 = member.get("pos", Vector2.ZERO)
		minimum = Vector2(minf(minimum.x, position.x), minf(minimum.y, position.y))
		maximum = Vector2(maxf(maximum.x, position.x), maxf(maximum.y, position.y))
		maximum_radius = maxf(maximum_radius, float(member.get("footprint_radius", 0.3)))
	for waypoints in waypoint_sets:
		if waypoints.is_empty():
			return {"open": false}
		for waypoint in waypoints:
			minimum = Vector2(minf(minimum.x, waypoint.x), minf(minimum.y, waypoint.y))
			maximum = Vector2(maxf(maximum.x, waypoint.x), maxf(maximum.y, waypoint.y))
	var open: bool = simulation_world.navigation_grid.is_world_rect_walkable_for(minimum, maximum, maximum_radius, movement_domain, restriction_id)
	var rectangle_open := open
	# Prove openness per path segment for straight open marches: a long diagonal
	# move across open terrain stays a valid open envelope even when scattered
	# obstacles sit inside the bounding box but off every member's actual line.
	# Routes with intermediate gates/bends keep the conservative whole-box proof,
	# because rigid translation cannot safely reshape through a turn.
	var has_intermediate_gates := false
	for waypoints in waypoint_sets:
		if waypoints.size() > 1:
			has_intermediate_gates = true
			break
	if not open and not has_intermediate_gates:
		# Straight open march: prove the swept path strip itself, not its bounding
		# box. A diagonal line's box spans far-off corners; obstacles there must
		# not reject an otherwise clear march and disable cohesion.
		open = true
		for member in members:
			var cursor: Vector2 = member.get("pos", Vector2.ZERO)
			var point: Vector2 = waypoint_sets[int(assignments[member["id"]])][0]
			if not simulation_world.navigation_grid.is_segment_walkable_for(cursor, point, maximum_radius, movement_domain, restriction_id):
				open = false
				break
	return {
		"open": open,
		"rectangle_open": rectangle_open,
		"minimum": minimum,
		"maximum": maximum,
		"grid_revision": simulation_world.navigation_grid.revision,
	}

func _detach_units_from_formations(selected: Array) -> void:
	var affected_groups: Dictionary = {}
	for unit in selected:
		var group_id := int(unit.get("formation_group_id", -1))
		if group_id >= 0:
			affected_groups[group_id] = true
		_clear_unit_formation(unit)
	for group_id in affected_groups.keys():
		_reconcile_formation_group(int(group_id))

func _clear_unit_formation(unit: Dictionary) -> void:
	simulation_world.set_entity_fields(unit, {
		"preferred_formation": FormationSelection.type_for(unit, formation_groups),
		"formation_group_id": -1, "formation_slot_id": -1, "formation_slot_capacity": 0.0,
		"formation_forward": Vector2.ZERO, "formation_home": null, "formation_slot_mode": "none",
		"formation_shared_motion": false, "formation_shared_isolated": false, "cohesion_speed_scale": 1.0,
	})
	simulation_world.erase_entity_field(unit, "formation_steering_target")
	unit.erase("_formation_path_cache")

func advance_frame(frame_delta: float, player_team: int, enemy_team: int, maximum_steps: int = MAX_STEPS_PER_FRAME) -> String:
	if paused or simulation_world == null:
		return simulation_world.get_last_battle_message() if simulation_world != null else ""

	var elapsed := maxf(0.0, minf(frame_delta, 0.25))
	if preparation_waiting:
		preparation_wait_seconds += elapsed
		if preparation_wait_seconds > MAX_RECOVERABLE_PREPARATION_WAIT_SECONDS:
			# Long jobs retain the previous freeze-clock protection. They never
			# cause an unlimited burst of catch-up work after the barrier clears.
			accumulator_seconds = preparation_preserved_debt
		else:
			accumulator_seconds = minf(MAX_ACCUMULATED_SECONDS, accumulator_seconds + elapsed * get_speed_multiplier())
	else:
		accumulator_seconds = minf(MAX_ACCUMULATED_SECONDS, accumulator_seconds + elapsed * get_speed_multiplier())

	var frame_started := Time.get_ticks_usec()
	var frame_budget := frame_simulation_budget_usec
	_render_deadline_usec = frame_started + frame_budget
	var steps := 0
	while accumulator_seconds + 0.000001 >= FIXED_STEP_SECONDS and steps < clampi(maximum_steps,1,MAX_STEPS_PER_FRAME):
		# Complete at least one whole tick, then return time to input/rendering.
		if steps > 0 and Time.get_ticks_usec() - frame_started >= frame_budget:
			break
		if not _run_fixed_tick(player_team, enemy_team):
			if not preparation_waiting:
				preparation_wait_seconds = 0.0
				preparation_preserved_debt = accumulator_seconds
			preparation_waiting = true
			break
		preparation_waiting = false
		preparation_wait_seconds = 0.0
		preparation_preserved_debt = 0.0
		accumulator_seconds -= FIXED_STEP_SECONDS
		steps += 1
		# Publish the first authoritative step of a player order before
		# spending the rest of this owner slice on catch-up ticks.
		if local_publication_tick >= 0 and tick_index >= local_publication_tick:
			local_publication_tick = -1
			break
	_render_deadline_usec = 0
	return simulation_world.get_last_battle_message()

func _run_fixed_tick(player_team: int, enemy_team: int) -> bool:
	var recovery_queries = simulation_world.ai_navigation_knowledge
	if recovery_queries.profile_native_recovery:
		recovery_queries.recovery_tick_native = (((tick_index + 1) * 1103515245 + 12345) & 0xffff) >= 32768
	var recovery_native: bool = recovery_queries.recovery_tick_native
	var activity = simulation_world.unit_activity_registry
	activity.refresh_last_native = false
	if activity.profile_refresh_alternatives:
		activity.refresh_tick_native = (((tick_index + 1) * 1103515245 + 12345) & 0xffff) >= 32768
	if activity.profile_order_alternatives:
		activity.order_tick_native = activity.native_order_enabled and activity.native_order_supported and (((tick_index + 1) * 1103515245 + 12345) & 0xffff) >= 32768
	var fast_navigation_queries := true
	if profile_navigation_query_alternatives:
		fast_navigation_queries = (((tick_index + 1) * 1103515245 + 12345) & 0xffff) >= 32768
		simulation_world.set_fast_navigation_queries(fast_navigation_queries)
	var tick_observer: Variant = fixed_tick_observer
	if tick_observer == null and (simulation_world.spatial_index.profile_sync_alternatives or activity.profile_order_alternatives or activity.profile_refresh_alternatives or recovery_queries.profile_native_recovery): tick_observer = performance_probe
	if tick_observer == null: return _run_fixed_tick_internal(player_team, enemy_team)
	var fog = simulation_world.fog_of_war
	var fog_serial: int = fog.owned_buffer_application_serial if fog.profile_owned_buffer_alternatives else -1
	var spatial = simulation_world.spatial_index
	var spatial_serial: int = spatial.synchronization_serial if spatial.profile_sync_alternatives else -1
	var started := Time.get_ticks_usec()
	var advanced := _run_fixed_tick_internal(player_team, enemy_team)
	var elapsed := Time.get_ticks_usec() - started
	tick_observer.observe_microseconds("controller.fixed_tick.total" if advanced else "controller.preparation_only.total", elapsed)
	if advanced and simulation_world.pathfinder.profile_owner_movement_dispatch:
		tick_observer.observe_microseconds("controller.fixed_tick.owner_dispatch" if simulation_world.pathfinder.owner_movement_dispatch_tick else "controller.fixed_tick.batch_dispatch", elapsed)
	if advanced and simulation_world.movement_system.profile_scoped_resource_digest:
		tick_observer.observe_microseconds("controller.fixed_tick.scoped_digest" if simulation_world.movement_system.scoped_resource_digest_tick else "controller.fixed_tick.global_digest_guard", elapsed)
	if advanced and simulation_world.movement_system.profile_ordered_gather_controller:
		tick_observer.observe_microseconds("controller.fixed_tick.gather_controller_native" if simulation_world.movement_system.ordered_gather_controller_tick else "controller.fixed_tick.gather_controller_reference", elapsed)
	if advanced and combat_awareness.profile_native_awareness:
		tick_observer.observe_microseconds("controller.fixed_tick.awareness_comparison" if combat_awareness.native_awareness_comparison_tick else "controller.fixed_tick.awareness_native" if combat_awareness.native_awareness_tick_executed else "controller.fixed_tick.awareness_reference", elapsed)
	if advanced and combat_awareness.profile_classification_deltas and combat_awareness.native_awareness_tick_executed:
		tick_observer.observe_microseconds("controller.fixed_tick.classification_delta" if combat_awareness.classification_shortcut_tick else "controller.fixed_tick.classification_full", elapsed)
	if recovery_queries.profile_native_recovery: tick_observer.observe_microseconds(("controller.fixed_tick.ai_recovery_" if advanced else "controller.preparation_only.ai_recovery_") + ("native" if recovery_native else "script"), elapsed)
	if advanced and spatial_serial >= 0:
		var updates: int = spatial.synchronization_serial - spatial_serial
		var implementation := "unused" if updates == 0 else "mixed" if updates > 1 else "native" if spatial.synchronization_tick_native else "script"
		tick_observer.observe_microseconds("controller.fixed_tick.spatial_sync_" + implementation, elapsed)
	if advanced and simulation_world.movement_system.profile_unit_span:
		tick_observer.observe_microseconds("controller.fixed_tick.unit_span_native" if simulation_world.movement_system.unit_span_tick_native else "controller.fixed_tick.unit_span_script", elapsed)
	if advanced and fog_serial >= 0:
		var applications: int = fog.owned_buffer_application_serial - fog_serial
		var implementation := "unused" if applications == 0 else "mixed" if applications > 1 else "native" if fog.owned_buffer_tick_native else "script"
		tick_observer.observe_microseconds("controller.fixed_tick.owned_fog_" + implementation, elapsed)
	if advanced and profile_navigation_query_alternatives:
		tick_observer.observe_microseconds("controller.fixed_tick.navigation_fast" if fast_navigation_queries else "controller.fixed_tick.navigation_script", elapsed)
	if advanced and simulation_world.movement_system.profile_work_traffic:
		tick_observer.observe_microseconds("controller.fixed_tick.work_traffic_native" if simulation_world.movement_system.work_traffic_tick_native else "controller.fixed_tick.work_traffic_reference", elapsed)
	if advanced and simulation_world.movement_system.profile_full_actor_pipeline:
		tick_observer.observe_microseconds("controller.fixed_tick.full_actor_pipeline" if simulation_world.movement_system.full_actor_pipeline_tick_native else "controller.fixed_tick.reference_actor_pipeline", elapsed)
	if advanced and simulation_world.movement_system.profile_common_movement_pipeline:
		tick_observer.observe_microseconds("controller.fixed_tick.common_movement_pipeline" if simulation_world.movement_system.common_movement_pipeline_tick_native else "controller.fixed_tick.reference_movement", elapsed)
	if advanced and simulation_world.movement_system.profile_checked_moves:
		tick_observer.observe_microseconds("controller.fixed_tick.checked_move_native" if simulation_world.movement_system.checked_move_tick_native else "controller.fixed_tick.checked_move_script", elapsed)
	if advanced and activity.profile_refresh_alternatives:
		tick_observer.observe_microseconds("controller.fixed_tick.activity_refresh_native" if activity.refresh_last_native else "controller.fixed_tick.activity_refresh_script", elapsed)
	if advanced and activity.profile_order_alternatives:
		tick_observer.observe_microseconds("controller.fixed_tick.activity_order_native" if activity.order_tick_native else "controller.fixed_tick.activity_order_script", elapsed)
	return advanced


func _run_fixed_tick_internal(player_team: int, enemy_team: int) -> bool:
	var observer: Variant = performance_probe if performance_probe != null else stage_observer
	var fixed_tick_started := Time.get_ticks_usec() if observer != null else 0
	if replay_source == null and before_fixed_tick.is_valid():
		var preparation: Variant = before_fixed_tick.call(tick_index + 1)
		if observer != null: observer.observe_microseconds("controller.preparation", Time.get_ticks_usec() - fixed_tick_started)
		# Legacy boolean callbacks are informational. An explicit readiness
		# envelope may yield before tick/state/command queues are consumed.
		if preparation is Dictionary and not bool(preparation.get("ready", false)):
			if observer != null:
				observer.increment("controller.preparation_yields")
			return false
		# Only explicitly repeatable preparation may yield here. A callback that
		# commits AI state/commands must proceed to its target tick exactly once.
		# Allow the same ready boundary through on its next attempt, so an
		# unusually expensive readiness callback cannot starve simulation.
		if yield_ready_tick_for_presentation and preparation is Dictionary and bool(preparation.get("can_defer", false)) and _render_deadline_usec > 0 and Time.get_ticks_usec() >= _render_deadline_usec and _deferred_ready_tick != tick_index + 1:
			_deferred_ready_tick = tick_index + 1
			return false
	_deferred_ready_tick = -1
	if local_command_inbox != null and replay_source == null:
		local_command_inbox.receive_on_owner(self, player_team)
	_inject_replay_commands_for_current_tick()
	tick_index += 1
	simulation_world.simulation_tick = tick_index
	if simulation_world.field_service_enabled: simulation_world.expedition_field.clock_tick = tick_index
	if simulation_world.get("match_statistics") != null:
		simulation_world.match_statistics.begin(simulation_world, tick_index - 1)
	simulation_world.begin_event_capture()
	var command_started := Time.get_ticks_usec() if observer != null else 0
	process_commands()
	var command_microseconds := Time.get_ticks_usec() - command_started if observer != null else 0
	var autonomy_started := Time.get_ticks_usec() if observer != null else 0
	var wildlife_started := autonomy_started
	for wildlife_command in wildlife_behavior.collect_commands(simulation_world, tick_index):
		enqueue_command(wildlife_command, false, 0)
	var wildlife_microseconds := Time.get_ticks_usec() - wildlife_started if observer != null else 0
	var awareness_started := Time.get_ticks_usec() if observer != null else 0
	for autonomous_command in combat_awareness.collect_commands(simulation_world, tick_index):
		var attacker = simulation_world.find_combat_target(int(autonomous_command.unit_ids[0]))
		if attacker != null:
			enqueue_command(autonomous_command, false, int(attacker.get("team", 0)))
	var awareness_microseconds := Time.get_ticks_usec() - awareness_started if observer != null else 0
	if observer != null and combat_awareness.profile_native_awareness:
		observer.observe_microseconds("controller.autonomy.combat.comparison" if combat_awareness.native_awareness_comparison_tick else "controller.autonomy.combat.native" if combat_awareness.native_awareness_tick_executed else "controller.autonomy.combat.reference", awareness_microseconds)
	if observer != null and combat_awareness.profile_classification_deltas and combat_awareness.native_awareness_tick_executed:
		observer.observe_microseconds("controller.autonomy.combat.classification_delta" if combat_awareness.classification_shortcut_tick else "controller.autonomy.combat.classification_full", awareness_microseconds)
	var autonomy_microseconds := Time.get_ticks_usec() - autonomy_started if observer != null else 0
	command_started = Time.get_ticks_usec() if observer != null else 0
	process_commands()
	if observer != null:
		command_microseconds += Time.get_ticks_usec() - command_started
	simulation_world.begin_runtime_task_capture()
	var world_started := Time.get_ticks_usec() if observer != null else 0
	if simulation_world.has_method("set_formation_cohesion_active"):
		simulation_world.set_formation_cohesion_active(not formation_groups.is_empty())
	if simulation_world.has_method("set_formation_groups_view"):
		simulation_world.set_formation_groups_view(formation_groups)
	simulation_world.advance(FIXED_STEP_SECONDS, player_team, enemy_team)
	if simulation_world.field_service_enabled and not simulation_world.expedition_field.pickup_orders.is_empty():
		simulation_world.expedition_field.advance_pickups(simulation_world)
	_advance_deferred_orders()
	var world_microseconds := Time.get_ticks_usec() - world_started if observer != null else 0
	var formation_started := Time.get_ticks_usec() if observer != null else 0
	if posmod(tick_index, FORMATION_RECONCILE_INTERVAL_TICKS) == 0:
		reconcile_formation_groups()
	var formation_microseconds := Time.get_ticks_usec() - formation_started if observer != null else 0
	var event_started := Time.get_ticks_usec() if observer != null else 0
	simulation_world.end_event_capture()
	_forward_domain_events()
	if simulation_world.get("match_statistics") != null:
		simulation_world.match_statistics.sample(simulation_world, tick_index, simulation_world.battle_over)
	for change in simulation_world.end_runtime_task_capture():
		event_stream.emit(tick_index, "task_changed", change)
	if replay_recorder != null and record_replay_state_hashes:
		replay_recorder.record_state(tick_index, simulation_world, self)
	if replay_source != null:
		var expected: String = replay_source.expected_hash_at(tick_index)
		if not expected.is_empty():
			var actual: String = replay_source.world_state_hash(simulation_world, tick_index, self)
			if actual != expected:
				last_replay_mismatch = "tick:%d expected:%s actual:%s" % [tick_index, expected, actual]
	if observer != null:
		observer.observe_microseconds("controller.commands", command_microseconds)
		observer.observe_microseconds("controller.autonomy", autonomy_microseconds)
		observer.observe_microseconds("controller.autonomy.wildlife", wildlife_microseconds)
		observer.observe_microseconds("controller.autonomy.combat", awareness_microseconds)
		observer.observe_microseconds("controller.world_advance", world_microseconds)
		observer.observe_microseconds("controller.formation_reconcile", formation_microseconds)
		observer.observe_microseconds("controller.events_replay", Time.get_ticks_usec() - event_started)
		observer.observe_microseconds("controller.fixed_tick", Time.get_ticks_usec() - fixed_tick_started)
	return true


func _inject_replay_commands_for_current_tick() -> void:
	if replay_source == null:
		return
	for replay_command in replay_source.commands_issued_through_tick(tick_index):
		enqueue_command(replay_command, false)
