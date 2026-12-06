extends SceneTree
const Queue := preload("res://scripts/ai_decision_queue.gd")
const Task := preload("res://scripts/ai_planning_task.gd")
const Data := preload("res://scripts/isolated_task_data.gd")
const Coordinator := preload("res://scripts/isolated_task_coordinator.gd")
const Ai := preload("res://scripts/ai_player.gd")
const Replay := preload("res://scripts/replay_system.gd")
const Archive := preload("res://scripts/game_save_archive.gd")
const Checkpoint := preload("res://scripts/game_checkpoint.gd")
const World := preload("res://scripts/simulation_world.gd")
const Controller := preload("res://scripts/game_controller.gd")
var failures: Array[String] = []
var captures := 0

func _initialize() -> void:
	var ai := Ai.new({"team": 2})
	ai.source_city_plan.center = Vector2(3.141591375, 4.135798765)
	var coordinator := Coordinator.new()
	coordinator.enabled = false
	var queue := Queue.new()
	queue.begin([ai], 2, 10, Callable(self, "capture"))
	queue.records[0]["input"] = Data.seal(capture(ai, 10))
	var saved := queue.canonical_state()
	queue.poll(coordinator, 2, 1)
	var expected: Dictionary = queue.records[0]["output"]
	var codec := Replay.new()
	var world := World.new(Vector2i(12, 12))
	var controller := Controller.new(world)
	controller.tick_index = 5
	controller.start_recording(1337, false)
	var definition := {"players": [{"team": 2}]}
	var checkpoint := Checkpoint.pack(Checkpoint.capture(world, controller, definition, {"size": world.map_size}))
	var archive := Archive.create("fixture", definition, 5, String(checkpoint["sha256"]), controller.replay_recorder.to_dictionary(), [ai.canonical_state()], {}, {"ai_decisions": saved}, "Pending AI", checkpoint)
	check(Archive.validate(archive).is_empty(), "pending plan uses a valid current checkpoint archive")
	var persisted: Dictionary = JSON.parse_string(JSON.stringify(archive, "", true, true))
	var saved_ai := Ai.new({"team": 2})
	check(saved_ai.restore_state(codec.decode_variant(persisted["ai_states"])[0]) and saved_ai.canonical_state() == ai.canonical_state(), "AI archive preserves fractional state without hash quantization")
	var decoded: Dictionary = codec.decode_variant(persisted["controller_state"])["ai_decisions"]
	var restored := Queue.new()
	check(restored.restore_state(decoded, [saved_ai], 5, Callable(self, "capture")), "mid-calculation state survives JSON save encoding")
	check(restored.source_tick == 2 and restored.apply_tick == 10, "load preserves snapshot and application boundaries")
	var input: Dictionary = restored.records[0]["input"]
	check(input["snapshot"]["navigation"]["land"][0] == Vector2(3.125, 4.375), "binary payload preserves exact vector coordinates")
	check(input["snapshot"]["navigation"]["unit_regions"].get(7) == 3, "binary payload preserves integer dictionary keys")
	check(input["snapshot"]["fog_cells"] == PackedByteArray([0, 1, 2]), "packed fog array retains type and data")
	var count_before := captures
	var status := restored.poll(coordinator, 5, 2)
	check(status["ready"] and captures == count_before, "restored input is resubmitted without recapturing newer world facts")
	check(restored.records[0]["output"] == expected, "recalculation after loading preserves commands and AI state")
	check(restored.gate(status, 6)["ready"] and not restored.gate(status, 6)["planned"], "loading does not apply pending commands early")
	check(restored.gate(status, 10)["ready"], "loading retains the original deadline")
	var completed := Queue.new()
	check(completed.restore_state(queue.canonical_state(), [saved_ai], 5, Callable(self, "capture")), "a finished proposal can be saved without its observation")
	if completed.active:
		check(completed.records[0]["output"] == expected, "compact saves retain the already computed proposal")
	var invalid := saved.duplicate(true)
	invalid["records"][0]["input"] = Marshalls.raw_to_base64(var_to_bytes({"tick": 11, "definition": {"team": 2}, "state": ai.canonical_state(), "snapshot": {}}))
	check(not Queue.new().restore_state(invalid, [ai], 5, Callable(self, "capture")), "a payload with a different target tick is rejected")
	invalid = saved.duplicate(true)
	invalid["records"].append(invalid["records"][0])
	check(not Queue.new().restore_state(invalid, [ai], 5, Callable(self, "capture")), "duplicate player records cannot reorder or duplicate publication")
	check(not Queue.new().restore_state(saved, [ai], 10, Callable(self, "capture")), "an already expired target is rejected")
	var uncaptured := Queue.new()
	uncaptured.begin([ai], 2, 10, Callable(self, "capture"))
	check(Queue.new().restore_state(uncaptured.canonical_state(), [ai], 2, Callable(self, "capture")), "save during bounded capture can resume at its frozen boundary")
	check(not Queue.new().restore_state(uncaptured.canonical_state(), [ai], 5, Callable(self, "capture")), "missing older facts cannot be silently rebuilt from a newer world")
	check(Queue.new().restore_state({}, [ai], 5, Callable(self, "capture")), "a current save without a pending queue remains valid")
	var large_queue := Queue.new()
	large_queue.begin([ai], 2, 10, Callable(self, "capture"))
	var fog := PackedByteArray()
	fog.resize(65 * 1024 * 1024)
	fog[0] = 2
	fog[fog.size() - 1] = 1
	large_queue.records[0]["input"] = Task.capture(ai, {"tick": 2, "observer_team": ai.team, "fog_cells": fog}, 10)
	var large_state := large_queue.canonical_state()
	var large_restored := Queue.new()
	check(large_restored.restore_state(large_state, [ai], 5, Callable(self, "capture")), "compressed observations above 64 MiB can be restored")
	if large_restored.active:
		var restored_fog: PackedByteArray = large_restored.records[0]["input"]["snapshot"]["fog_cells"]
		check(restored_fog == fog and large_restored.apply_tick == 10, "large observations preserve all data and the pending deadline")
	queue.cancel(coordinator)
	restored.cancel(coordinator)
	coordinator.shutdown()
	world.shutdown_derived_state()
	for failure in failures: push_error(failure)
	quit(0 if failures.is_empty() else 1)

func capture(ai, tick: int) -> Dictionary:
	captures += 1
	return Task.capture(ai, {"tick": 2, "observer_team": ai.team, "map_size": Vector2i(12, 12), "player_state": {"team": ai.team, "allies": [ai.team]}, "units": [], "buildings": [], "resources": [], "navigation": {"land": [Vector2(3.125, 4.375)], "unit_regions": {7: 3}}, "fog_cells": PackedByteArray([0, 1, 2])}, tick)

func check(value: bool, message: String) -> void:
	if not value: failures.append(message)
