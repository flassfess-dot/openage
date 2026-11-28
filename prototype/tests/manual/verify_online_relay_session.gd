extends SceneTree

const OnlineRelay := preload("res://scripts/online_relay_session.gd")
var relay
var output := ""
var stop_path := ""
var reported_phase := ""


func _initialize() -> void:
	_start.call_deferred()


func _start() -> void:
	var role := "guest"
	var port := 39922
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--session-role="): role = argument.trim_prefix("--session-role=")
		if argument.begins_with("--session-port="): port = int(argument.trim_prefix("--session-port="))
		if argument.begins_with("--session-output="): output = argument.trim_prefix("--session-output=")
		if argument.begins_with("--session-stop="): stop_path = argument.trim_prefix("--session-stop=")
	relay = OnlineRelay.new()
	var error: String = relay.start(role, port)
	if not error.is_empty():
		relay.phase = "failed"
		relay.last_error = error
		report()
		quit(1)


func _process(_delta: float) -> bool:
	if relay == null: return false
	if not stop_path.is_empty() and FileAccess.file_exists(stop_path):
		relay.stop()
		report()
		quit(0)
		return false
	relay.poll()
	if relay.phase != reported_phase: report()
	if relay.phase == "failed": quit(1)
	return false


func report() -> void:
	reported_phase = relay.phase
	var result: Dictionary = relay.status.duplicate()
	result.merge({"phase": relay.phase, "error": relay.last_error, "run_directory": relay.run_directory}, true)
	result["log_bytes_read"] = relay._log_offset
	result["authenticated_seen"] = relay._authenticated
	result["forwarding_seen"] = relay._forwarded
	var file := FileAccess.open(output, FileAccess.WRITE)
	if file != null: file.store_string(JSON.stringify(result))
