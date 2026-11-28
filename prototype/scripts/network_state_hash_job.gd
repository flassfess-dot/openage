extends RefCounted

const ReplaySystem := preload("res://scripts/replay_system.gd")

var tick := 0
var snapshot: Dictionary = {}
var digest := ""
var task_id := -1
var capture_usec := 0
var worker_usec := 0


func run() -> void:
	var started := Time.get_ticks_usec()
	# The codec and its native encoder belong exclusively to this worker.
	var codec := ReplaySystem.new()
	digest = codec.snapshot_state_hash(snapshot)
	# Release the large snapshot on the worker as well, before the completion
	# barrier. Collecting the result on the game thread only transfers a string.
	snapshot.clear()
	worker_usec = Time.get_ticks_usec() - started
