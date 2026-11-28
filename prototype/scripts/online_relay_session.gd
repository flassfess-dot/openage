extends RefCounted

# The native process owner places SSH in a private Windows job. Closing the game
# also closes the job, even after a crash. No shell or external helper is used.
var phase := "closed"
var role := ""
var last_error := ""
var process_pid := -1
var ssh_application := ""
var run_directory := ""
var status: Dictionary = {}
var _started_at := 0
var _next_poll := 0
var _kernel
var _log_offset := 0
var _log_tail := ""
var _authenticated := false
var _forwarded := false
var _interactive := false
var _local_port := 0


static func bundle_directory() -> String:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--online-directory="):
			return argument.trim_prefix("--online-directory=")
	return OS.get_executable_path().get_base_dir().path_join("online")


static func has_role(requested_role: String) -> bool:
	if OS.get_name() != "Windows" or requested_role not in ["host", "guest"]: return false
	var directory := bundle_directory()
	for name in [requested_role + "/connection.json", requested_role + "/known_hosts", requested_role + "/" + requested_role + "_id_ed25519"]:
		if not FileAccess.file_exists(directory.path_join(name)): return false
	return true


func start(requested_role: String, local_port: int) -> String:
	if phase != "closed": return "already_started"
	if not has_role(requested_role): return "invitation_missing"
	if local_port < 1 or local_port > 65535: return "port_invalid"
	if not ClassDB.class_exists("RoRSaveFileKernel"): return "helper_start_failed"
	_kernel = ClassDB.instantiate("RoRSaveFileKernel")
	if not _kernel.has_method("start_game_relay"): return "helper_start_failed"
	role = requested_role
	_local_port = local_port
	var invitation := bundle_directory().path_join(role)
	var config: Variant = JSON.parse_string(FileAccess.get_file_as_string(invitation.path_join("connection.json")))
	if not config is Dictionary: return "configuration_invalid"
	var root := ProjectSettings.globalize_path("user://online-relay")
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--relay-run-root="): root = argument.trim_prefix("--relay-run-root=")
	run_directory = root.path_join(Crypto.new().generate_random_bytes(12).hex_encode())
	if DirAccess.make_dir_recursive_absolute(run_directory) != OK: return "state_unwritable"
	var started: Dictionary = _kernel.start_game_relay(String(config.get("server", "")), int(config.get("relay_port", 0)), local_port, role, invitation, run_directory)
	if int(started.get("error", ERR_UNAVAILABLE)) != OK: return String(started.get("detail", "helper_start_failed"))
	process_pid = int(started.get("pid", -1))
	ssh_application = String(started.get("application", ""))
	phase = "connecting"
	_started_at = Time.get_ticks_msec()
	_write_status()
	return ""


func poll() -> void:
	if phase not in ["connecting", "ready"]: return
	var now := Time.get_ticks_msec()
	if now < _next_poll: return
	_next_poll = now + 100
	var log_part: Dictionary = _kernel.read_game_relay_output(_log_offset)
	var bytes: PackedByteArray = log_part.get("bytes", PackedByteArray())
	_log_offset = int(log_part.get("offset", _log_offset))
	var combined := _log_tail + bytes.get_string_from_ascii()
	_authenticated = _authenticated or combined.contains("Authenticated to ") or combined.contains("Authentication succeeded")
	_forwarded = _forwarded or combined.contains("remote forward success" if role == "host" else "Local forwarding listening on")
	_interactive = _interactive or combined.contains("Entering interactive session.")
	_log_tail = combined.right(8192)
	if not _kernel.background_process_running():
		_fail(_failure_from_log())
	elif phase == "connecting" and _authenticated and _forwarded and (role == "host" or _interactive):
		phase = "ready"
		_write_status()
	elif phase == "connecting" and now - _started_at > 20000:
		_fail("server_unavailable")


func stop() -> void:
	if _kernel != null: _kernel.stop_background_process()
	phase = "closed"
	_write_status()


func _fail(reason: String) -> void:
	_kernel.stop_background_process()
	last_error = reason
	phase = "failed"
	_write_status()


func _failure_from_log() -> String:
	if _log_tail.contains("Host key verification failed") or _log_tail.contains("REMOTE HOST IDENTIFICATION HAS CHANGED"): return "server_key_changed"
	if _log_tail.contains("remote port forwarding failed"): return "room_in_use"
	if _log_tail.contains("Address already in use") or _log_tail.contains("cannot listen to port") or _log_tail.contains("Could not request local forwarding"): return "port_in_use"
	if _log_tail.contains("Permission denied") or _log_tail.contains("invalid format") or _log_tail.contains("bad permissions"): return "invitation_rejected"
	return "server_unavailable"


func _write_status() -> void:
	status = {"phase": phase, "error": last_error, "role": role, "ssh_pid": process_pid, "ssh_application": ssh_application, "owner_pid": OS.get_process_id(), "local_port": _local_port}
	if run_directory.is_empty(): return
	var file := FileAccess.open(run_directory.path_join("status.json"), FileAccess.WRITE)
	if file != null: file.store_string(JSON.stringify(status))
	var log := FileAccess.open(run_directory.path_join("connection.log"), FileAccess.WRITE)
	if log != null: log.store_string(_log_tail)


static func error_message(code: String) -> String:
	match code:
		"invitation_missing": return "В этом комплекте нет доступа для выбранного действия. Используйте подходящий игровой архив."
		"ssh_bundle_missing": return "В игровом комплекте отсутствует файл подключения. Распакуйте архив целиком вместе с папкой online и повторите."
		"invitation_rejected": return "Приглашение к серверу не принято. Нужен обновлённый игровой комплект."
		"server_key_changed": return "Сервер не прошёл проверку подлинности. Нужен обновлённый игровой комплект."
		"port_in_use": return "Подключение уже открыто другой копией игры или окном Join/Host. Закройте прежнее подключение и повторите."
		"room_in_use": return "На сервере уже открыта комната. Подключитесь к ней или дождитесь, пока её хозяин выйдет."
		"state_unwritable": return "Не удалось создать файлы подключения в папке данных игры."
		"configuration_invalid": return "Файлы доступа к серверу повреждены. Распакуйте игровой архив заново."
		_: return "Не удалось подключиться к игровому серверу. Проверьте интернет и попробуйте ещё раз."
