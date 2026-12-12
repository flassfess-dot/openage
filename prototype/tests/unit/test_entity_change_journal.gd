extends SceneTree
const Journal := preload("res://scripts/entity_change_journal.gd")
const Probe := preload("res://scripts/performance_probe.gd")
var failures: Array[String] = []
func _initialize() -> void:
	check_native_motion_masks()
	var journal := Journal.new()
	journal.mark(7, Journal.ALL)
	journal.flush()
	var cursor := journal.revision
	journal.mark(7, Journal.POSITION)
	journal.mark(7, Journal.POSITION | Journal.COMBAT)
	journal.mark(8, Journal.CONTROL)
	var first := journal.changes_since(cursor)
	check(first["ids"] == [7, 8] and first["masks"][7] == (Journal.POSITION | Journal.COMBAT), "repeated writes coalesce by ID and group")
	check(journal.changes_since(cursor) == first, "independent consumers read identical non-consuming deltas")
	var edited_delta := journal.changes_since(cursor)
	edited_delta["ids"].clear()
	edited_delta["masks"].clear()
	edited_delta["removed_ids"].append(999)
	edited_delta["stamp"] = {"revision": -1}
	check(journal.changes_since(cursor) == first, "a consumer cannot mutate another reader\u0027s cached delta")
	check(journal.revision == cursor + 1, "one publication has one revision")
	var second_cursor := journal.revision
	journal.mark(7, Journal.POSITION)
	check(journal.changes_since(second_cursor)["ids"] == [7], "a write after publication in the same tick remains visible")
	check(first["masks"][7] == (Journal.POSITION | Journal.COMBAT), "old delta remains detached from later batches")
	var removed_cursor := journal.revision
	journal.remove(7)
	check(journal.changes_since(removed_cursor)["removed_ids"] == [7], "deletion tombstone survives publication")
	check(journal.revision_for(7) == -1, "removed versions do not accumulate")
	for index in range(Journal.MAX_BATCHES + 1):
		journal.mark(8, Journal.POSITION)
		journal.flush()
	check(journal.history.size() <= Journal.MAX_BATCHES and journal.changes_since(second_cursor)["reason"] == "history_overflow", "lagging consumers request full synchronization")
	journal.reset()
	check(journal.delta_cache.is_empty(), "reset releases derived cached deltas")
	for id in range(Journal.MAX_PENDING_IDS + 1): journal.mark(id, Journal.POSITION)
	check(journal.pending.size() <= Journal.MAX_PENDING_IDS, "pending IDs have a hard limit")
	check(journal.changes_since(0)["reason"] == "pending_overflow", "large batches have an explicit full-sync fallback")
	check(journal.revision_for(Journal.MAX_PENDING_IDS, Journal.POSITION) > 0, "overflow does not discard live entity versions")
	journal.reset()
	var entity := {"id": 1, "pos": Vector2.ZERO, "task": "idle", "hp": 10.0, "team": 1}
	journal.mark(1, Journal.ALL)
	journal.flush()
	journal.set_comparison_enabled(true, [entity])
	entity["pos"] = Vector2.ONE
	check(not journal.compare([entity]).is_empty(), "debug oracle catches a missing position notification")
	journal.mark(1, Journal.POSITION)
	journal.flush()
	entity["pos"] = Vector2(2, 2)
	journal.mark(1, Journal.POSITION)
	journal.flush()
	check(journal.compare([entity]).is_empty(), "debug oracle accepts explicit changes")
	var stats := Probe.summarize([0, 50000, 50001, 100001, 200001])
	check(stats["p99"] == 200001 and stats["over_50ms"] == 3 and stats["over_100ms"] == 2 and stats["over_200ms"] == 1, "tail statistics include strict threshold exceedances")
	for failure in failures: push_error(failure)
	print("Entity change journal: %d failures" % failures.size())
	quit(0 if failures.is_empty() else 1)
func check(value: bool, message: String) -> void:
	if not value: failures.append(message)


func check_native_motion_masks() -> void:
	if not ClassDB.class_exists("RoRReadModelKernel"): return
	var kernel = ClassDB.instantiate("RoRReadModelKernel")
	var actor := {"pos": Vector2(2, 2), "target": Vector2(4, 2), "desired_velocity": Vector2.ZERO, "actual_velocity": Vector2.ZERO, "elevation": 0.0}
	for velocities in [[Vector2.RIGHT, Vector2.ZERO], [Vector2.RIGHT, Vector2.RIGHT], [Vector2.DOWN, Vector2.DOWN], [Vector2.DOWN, Vector2.DOWN]]:
		var before := actor.duplicate()
		var mask: int = kernel.set_motion_velocities(actor, velocities[0], velocities[1])
		check(mask == changed_mask(before, actor), "native velocity publication matches script field masks")
	var before := actor.duplicate()
	var mask: int = kernel.integrate_unit_motion(actor, 0.05, Vector2i(16, 16), {}, "local_obstacle")
	check(mask == changed_mask(before, actor), "native pose, facing and diagnostics publish the same union as script")


func changed_mask(before: Dictionary, after: Dictionary) -> int:
	var mask := 0
	for field in after:
		if before.get(field) != after[field]: mask |= Journal.field_mask(field)
	return mask
