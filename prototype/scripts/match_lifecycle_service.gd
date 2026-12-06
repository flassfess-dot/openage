class_name RoRMatchLifecycleService
extends RefCounted
const Archive := preload("res://scripts/game_save_archive.gd")
const Checkpoint := preload("res://scripts/game_checkpoint.gd")
const Controller := preload("res://scripts/game_controller.gd")
const Decisions := preload("res://scripts/ai_decision_queue.gd")
const SoundHistory := preload("res://scripts/sound_cue_history.gd")
const Data := preload("res://scripts/isolated_task_data.gd")

func restore(path: String, new_world: Callable, new_players: Callable, configure_cadence: Callable, capture_ai: Callable, inspected: Dictionary = {}, progress: Callable = Callable()) -> Dictionary:
	if not _progress(progress, 0.02, "Чтение сохранения"): return {"error": "load_cancelled"}
	var loaded: Dictionary = Archive.read(path) if inspected.is_empty() else inspected
	if not bool(loaded.get("valid", false)): return {"error": String(loaded.get("error", "archive_invalid"))}
	var archive: Dictionary = loaded["archive"]
	var blob: Dictionary = archive["checkpoint"]
	if String(archive["state_sha256"]) != String(blob["sha256"]): return {"error": "checkpoint_invalid"}
	if not _progress(progress, 0.15, "Распаковка сохранения"): return {"error": "load_cancelled"}
	var checkpoint: Dictionary = Checkpoint.unpack(blob)
	if checkpoint.is_empty(): return {"error": "checkpoint_invalid"}
	var definition: Dictionary = checkpoint["match_definition"]
	var map: Dictionary = checkpoint["map_definition"]
	if Archive.fingerprint(definition) != String(archive["match_fingerprint"]): return {"error": "match_fingerprint_mismatch"}
	var repaired_crossings := Checkpoint.repair_legacy_crossings(checkpoint)
	if not _progress(progress, 0.36, "Создание мира"): return {"error": "load_cancelled"}
	var world = new_world.call(map["size"])
	var controller = Controller.new(world)
	if not _progress(progress, 0.45, "Восстановление мира"): return _failed(world, "load_cancelled")
	if not Checkpoint.restore(checkpoint, world, controller, repaired_crossings) or int(controller.tick_index) != int(archive["tick"]): return _failed(world, "checkpoint_invalid")
	if not _progress(progress, 0.68, "Восстановление приказов"): return _failed(world, "load_cancelled")
	if not controller.install_recording_history(archive["replay"], false): return _failed(world, "recording_history_invalid")
	if not _progress(progress, 0.78, "Восстановление игроков"): return _failed(world, "load_cancelled")
	var players: Array = new_players.call(definition)
	configure_cadence.call(players)
	var states := {}
	for state in archive["ai_states"]: states[int(state["team"])] = state
	for ai in players:
		if not states.has(int(ai.team)) or not ai.restore_state(states[int(ai.team)]): return _failed(world, "ai_state_invalid:%d" % int(ai.team))
	var decisions := Decisions.new()
	var saved_controller: Dictionary = archive["controller_state"]
	var expected_feedback: Dictionary = {}
	for ai in players:
		for entry in ai.strategy.pending: expected_feedback[int(entry["sequence"])] = int(ai.team)
	var saved_feedback: Variant = saved_controller.get("ai_feedback_results", [])
	if not saved_feedback is Array or saved_feedback.size() > expected_feedback.size(): return _failed(world, "ai_feedback_invalid")
	for result in saved_feedback:
		if not result is Dictionary: return _failed(world, "ai_feedback_invalid")
		var sequence := int(result.get("sequence_id", -1))
		if not expected_feedback.has(sequence) or int(result.get("issuer_id", -1)) != int(expected_feedback[sequence]) or int(result.get("applied_tick", -1)) < 0 or int(result.get("applied_tick", -1)) > controller.tick_index or controller.command_results.has(sequence): return _failed(world, "ai_feedback_invalid")
		controller.command_results[sequence] = result.duplicate(true)
	if not _progress(progress, 0.88, "Восстановление планов игроков"): return _failed(world, "load_cancelled")
	if not saved_controller.get("ai_decisions", {}) is Dictionary or not decisions.restore_state(saved_controller.get("ai_decisions", {}), players, controller.tick_index, capture_ai): return _failed(world, "ai_decision_state_invalid")
	var sound_history := SoundHistory.new()
	if not sound_history.restore_state(archive["view_state"]["sound_cue_history"], int(archive["tick"])): return _failed(world, "sound_cue_history_invalid")
	return {"error": "", "archive": archive, "world": world, "controller": controller, "definition": definition, "map": map, "players": players, "decisions": decisions, "sound_history": sound_history}


func _progress(callback: Callable, value: float, stage: String) -> bool:
	return bool(callback.call(value, stage)) if callback.is_valid() else true

func retire_runtime(world, ai_runtime, render_snapshot_source, decisions, coordinator, release_derived_state: bool = true) -> void:
	# Join/cancel producers before retiring the world they can still reference.
	# Exiting only closes tasks; reset/load also discard derived world caches.
	ai_runtime.shutdown()
	render_snapshot_source.clear()
	decisions.cancel(coordinator)
	coordinator.shutdown()
	if world != null:
		if release_derived_state:
			world.shutdown_derived_state()
		else:
			world.task_coordinator.shutdown()


func _failed(world, error: String) -> Dictionary:
	world.shutdown_derived_state()
	return {"error": error}

func capture_save(world, controller, players: Array, decisions, path: String, slot_name: String, match_path: String, definition: Dictionary, map: Dictionary, view: Dictionary, runtime: Dictionary) -> Dictionary:
	var input := capture_save_header(controller, players, decisions, path, slot_name, match_path, definition, view, runtime)
	input["checkpoint"] = Checkpoint.capture(world, controller, definition, map)
	return input

func capture_save_header(controller, players: Array, decisions, path: String, slot_name: String, match_path: String, definition: Dictionary, view: Dictionary, runtime: Dictionary, include_replay: bool = true) -> Dictionary:
	var ai_states: Array = []
	for ai in players: ai_states.append(ai.canonical_state())
	runtime = Data.copy(runtime)
	runtime["_ai_decision_view"] = decisions.save_view()
	var feedback: Array = []
	for ai in players:
		for entry in ai.strategy.pending:
			var result: Dictionary = controller.get_command_result(int(entry["sequence"]))
			if not result.is_empty() and int(result.get("issuer_id", -1)) == int(ai.team): feedback.append(result)
	runtime["ai_feedback_results"] = Data.copy(feedback)
	# Capture one detached checkpoint at the completed source boundary. Its
	# checksum, compression and archive encoding belong to the save worker.
	return {"path": path, "slot_name": slot_name, "match_path": match_path, "definition": Data.copy(definition), "tick": controller.tick_index, "state_hash": "", "replay": controller.replay_recorder.to_dictionary() if include_replay else {}, "ai_states": Data.copy(ai_states), "view": Data.copy(view), "controller": runtime}
