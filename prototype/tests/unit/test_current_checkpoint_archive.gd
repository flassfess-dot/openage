extends SceneTree
const World := preload("res://scripts/simulation_world.gd")
const Controller := preload("res://scripts/game_controller.gd")
const Archive := preload("res://scripts/game_save_archive.gd")
const Checkpoint := preload("res://scripts/game_checkpoint.gd")
const Delta := preload("res://scripts/checkpoint_delta.gd")
const Replay := preload("res://scripts/replay_system.gd")
var failures: Array[String] = []
func _initialize() -> void:
	for version in [1, 2, 3, 4]: check(Archive.validate({"format_version": version}) == "unsupported_version", "old save %d is rejected before restoration" % version)
	for version in [1, 2, 3]: check(not Replay.new().load_dictionary({"format_version": version}), "old replay %d is rejected" % version)
	var world := World.new(Vector2i(24, 24))
	var controller := Controller.new(world)
	controller.start_recording(1, false)
	var definition := {"players": [], "map": {"size": Vector2i(24, 24)}}
	var map := {"size": Vector2i(24, 24)}
	var checkpoint := Checkpoint.capture(world, controller, definition, map)
	check(checkpoint.has("observation_memory") and not checkpoint["runtime"].has("activity"), "current checkpoints separate durable fog memory from derived actor indices")
	var incomplete := checkpoint.duplicate(true)
	incomplete.erase("observation_memory")
	check(not Checkpoint.validate(incomplete), "current checkpoints require complete durable observation memory")
	var packed := Checkpoint.pack(checkpoint)
	var archive := Archive.create("res://data/current-fixture.json", definition, 0, "", controller.replay_recorder.to_dictionary(), [], {}, {"ai_decisions": {}}, "Текущий формат", packed)
	check(Archive.validate(archive).is_empty(), "only the current checkpoint archive is valid")
	check(archive["state_sha256"] == packed["sha256"], "archive integrity uses the checkpoint digest without rehashing a live world")
	check(not Checkpoint.unpack(packed).is_empty(), "current checkpoint has a complete restoration contract")
	var oversized := packed.duplicate()
	oversized["size"] = Checkpoint.MAX_BYTES + 1
	check(Checkpoint.unpack(oversized).is_empty(), "large-map support retains a finite decompression limit")
	var corrupted := packed.duplicate()
	corrupted["sha256"] = "0".repeat(64)
	check(Checkpoint.unpack(corrupted).is_empty(), "large-map support still rejects a corrupted checkpoint digest")
	var stale := archive.duplicate(true)
	stale["checkpoint"]["version"] = 1
	check(Archive.validate(stale) == "checkpoint_invalid", "old checkpoint blobs cannot enter a current archive")
	check_landscape_roster(checkpoint)
	world.shutdown_derived_state()
	for failure in failures: push_error(failure)
	print("Current checkpoint archive: %d failures" % failures.size())
	quit(0 if failures.is_empty() else 1)

func check_landscape_roster(checkpoint: Dictionary) -> void:
	var old := checkpoint.duplicate(true)
	var kept := {"id": 1, "pos": Vector2(8, 8), "amount": 90}
	var edited := {"id": 2, "pos": Vector2(9, 8), "amount": 80}
	var removed := {"id": 3, "pos": Vector2(10, 8), "amount": 70}
	old.world.resource_nodes.assign([kept, edited, removed])
	var compact := old.duplicate(true)
	compact.landscape_v1 = Delta.base_state(old).landscape_v1
	compact.map_definition = null
	var depleted := edited.merged({"amount": 0}, true)
	var added := {"id": 4, "pos": Vector2(11, 8), "amount": 50}
	compact.world.resource_nodes = {"ids": PackedInt64Array([4, 1, 2]), "changed": {4: added, 2: depleted}}
	var restored := Checkpoint.unpack(Checkpoint.pack(compact))
	check(restored.get("map_definition") == old.map_definition, "compact save restores the original landscape")
	check(restored.get("world", {}).get("resource_nodes") == [added, kept, depleted], "added, removed, depleted and unchanged resources retain their exact order")
	if restored.is_empty(): return
	compact.landscape_v1 = Delta.base_state(restored).landscape_v1
	compact.world.resource_nodes = {"ids": PackedInt64Array([4, 1, 2]), "changed": {}}
	check(Checkpoint.unpack(Checkpoint.pack(compact)) == restored, "a loaded compact save can seed the next snapshot")
	compact.world.resource_nodes.ids.append(999)
	check(Checkpoint.unpack(Checkpoint.pack(compact)).is_empty(), "missing resource reference rejects the snapshot")

func check(value: bool, message: String) -> void:
	if not value: failures.append(message)
