extends Node

# Run in two separate processes. This drives the real launcher's button signals,
# the ordinary minimap input path, and the in-match return-to-menu signal.
const MinimapProjection := preload("res://scripts/minimap_projection.gd")
var launcher
var role := "host"
var address := "127.0.0.1"
var port := 39841
var output := ""
var game
var report: Dictionary = {"passed": false, "stages": []}
var failed := false
var latency_probe := false
var check_online_cancel := false


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--lan-role="): role = arg.trim_prefix("--lan-role=")
		if arg.begins_with("--lan-address="): address = arg.trim_prefix("--lan-address=")
		if arg.begins_with("--lan-port="): port = int(arg.trim_prefix("--lan-port="))
		if arg.begins_with("--lan-output="): output = arg.trim_prefix("--lan-output=")
		if arg == "--lan-latency-probe": latency_probe = true
		if arg == "--check-online-cancel": check_online_cancel = true
	report["role"] = role
	report["release"] = not OS.has_feature("editor")
	Engine.max_fps = 60
	_run.call_deferred()


func _run() -> void:
	if output.is_empty(): fail("Pass --lan-output=<report.json>"); return
	launcher.screen_buttons["multiplayer"].pressed.emit()
	await get_tree().process_frame
	if not check(launcher.current_screen == "network", "network menu opens from the main button"): return
	report["online_mode"] = launcher.network_menu.uses_server()
	report["can_create_room"] = not launcher.network_menu.create_button.disabled
	launcher.network_menu.name_input.text = "Хост" if role == "host" else "Гость"
	launcher.network_menu.port_input.value = port
	launcher.network_menu.port_input.get_line_edit().text = str(port)
	await capture("entry")
	if role == "host":
		launcher.network_menu.create_button.pressed.emit()
		await get_tree().process_frame
		if not check(launcher._network_setup, "create opens network map settings"): return
		launcher._select_metadata(launcher.setting_controls["map_size_id"], "compact")
		launcher.setting_controls["seed"].value = 59137
		launcher.start_button.pressed.emit()
		if not await wait_until(func(): return launcher.current_screen == "network_room", 30): return
		if not check(launcher.current_screen == "network_room", "host creates a visible waiting room"): return
		if not check(launcher.network_room.port == port, "host uses the port entered in the menu"): return
		stage("room_created")
		if not await wait_until(func(): return launcher.network_room != null and launcher.network_room.can_start(), 45): return
		await get_tree().process_frame
		if not check(not launcher.network_menu.start_button.disabled, "ready guest enables Start"): return
		await capture("room")
		launcher.network_menu.start_button.pressed.emit()
	else:
		if check_online_cancel:
			if not check(launcher.network_menu.uses_server(), "cancel/retry uses the built-in server connection"): return
			launcher.network_menu.join_button.pressed.emit()
			if not check(launcher.online_relay != null, "Join owns a server connection immediately"): return
			var cancelled_pid: int = launcher.online_relay.process_pid
			launcher._join_network_room()
			if not check(launcher.online_relay.process_pid == cancelled_pid, "repeated Join cannot spawn a second tunnel"): return
			launcher._cancel_network_room()
			if not check(not OS.is_process_running(cancelled_pid), "Back closes the pending server connection"): return
			report["cancel_and_retry"] = true
			launcher.screen_buttons["multiplayer"].pressed.emit()
			await get_tree().process_frame
		# "default" exercises the shipped menu without entering an address.
		if address != "default": launcher.network_menu.address_input.text = address
		report["connection_address"] = launcher.network_menu.address_input.text
		launcher.network_menu.join_button.pressed.emit()
		if not await wait_until(func(): return launcher.current_screen == "network_room", 40): return
		if not check(launcher.network_room.local_team == 2, "guest owns the second player slot"): return
		if not check(launcher.network_room.port == port, "guest connects to the entered port"): return
		stage("joined_by_ip")
		launcher.network_menu.ready_button.button_pressed = true
		launcher.network_menu.ready_button.pressed.emit()
		await capture("room")
	stage("loading")
	if not await wait_until(func(): return is_instance_valid(get_tree().current_scene) and get_tree().current_scene != launcher and get_tree().current_scene.get("network_session") != null, 180): return
	game = get_tree().current_scene
	if game.online_relay != null:
		report["relay_run_directory"] = game.online_relay.run_directory
		report["relay_ssh_pid"] = int(game.online_relay.status.get("ssh_pid", 0))
		report["relay_ssh_application"] = String(game.online_relay.status.get("ssh_application", ""))
	if not await wait_until(func(): return game.network_session.phase == "running" and game.game_controller.tick_index >= 5, 30): return
	if not check(game.local_player_team == (1 if role == "host" else 2), "scene controls the assigned civilization"): return
	stage("playing")
	var key := InputEventKey.new()
	key.keycode = KEY_I
	key.pressed = true
	game._unhandled_input(key)
	var selected: Array = game.player_control_state.selected_ids()
	if not check(not selected.is_empty(), "idle-worker shortcut selects an own worker"): return
	var worker: Dictionary = game.simulation_world.find_unit(int(selected[0]))
	var initial: Vector2 = worker["pos"]
	var target := Vector2.INF
	for direction in [Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT, Vector2.UP, Vector2(1, 1).normalized(), Vector2(-1, -1).normalized()]:
		var candidate: Vector2 = initial + direction * 3.0
		if game.simulation_world.navigation_grid.is_segment_walkable_for(initial, candidate, 0.2):
			target = candidate
			break
	if not check(target != Vector2.INF, "worker has an accessible movement destination"): return
	var geometry: Dictionary = game.minimap_geometry()
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.position = MinimapProjection.world_to_minimap(target, geometry["center"], geometry["scale"])
	click.pressed = true
	report["command_latency_ms"] = []
	for probe in range(12 if latency_probe else 1):
		if latency_probe and not await wait_until(func(): return game.game_controller.tick_index >= 20 + probe * 16, 10): return
		click.pressed = true
		var issued_usec := Time.get_ticks_usec()
		game._unhandled_input(click)
		click.pressed = false
		game._unhandled_input(click)
		if not check(not game.pending_network_commands.is_empty(), "minimap order reaches the network queue"): return
		var submitted = game.pending_network_commands.back()
		if not await wait_until(func(): return int(submitted.sequence_id) > 0, 5): return
		report["command_latency_ms"].append(float(Time.get_ticks_usec() - issued_usec) / 1000.0)
	game.network_chat_input.text_submitted.emit("/all LAN " + role)
	if not await wait_until(func(): return game.game_controller.tick_index >= 240 or game.network_session.phase == "aborted", 45): return
	if not check(game.network_session.phase == "running", "network continues without a desync"): return
	var distance: float = Vector2(worker["pos"]).distance_to(initial)
	if not check(distance > 0.7, "worker actually moves after the player's minimap order"): return
	var commands: Array = game.game_controller.replay_recorder.command_records
	for team in [1, 2]:
		if not check(commands.any(func(command): return int(command.get("issuer_id", 0)) == team), "orders from player %d reach this simulation" % team): return
	var other := "client" if role == "host" else "host"
	if not check(game.network_session.chat_messages.any(func(packet): return packet.get("text", "") == "LAN " + other), "chat reaches the other process"): return
	if not await wait_until(func(): return game.network_session.remote_hashes.has(240) and game.network_session.local_hashes.has(240), 10): return
	report["hash_metrics"] = game.network_session.last_hash_metrics.duplicate()
	report["hash_240"] = game.network_session.local_hashes.get(240, "")
	report["worker_distance"] = distance
	report["command_count"] = commands.size()
	report["local_team"] = game.local_player_team
	await capture("game")
	stage("played")
	if role == "host":
		if not await wait_until(func(): return game.game_controller.tick_index >= 280, 15): return
	else:
		if not await wait_until(func(): return game.network_session.phase == "aborted", 20): return
		var stopped_tick: int = game.game_controller.tick_index
		await get_tree().create_timer(0.3).timeout
		if not check(game.game_controller.tick_index == stopped_tick and game.network_failure_announced, "host departure visibly stops the remote match"): return
	game._toggle_game_menu()
	game.hud_modal_overlay.launcher_button.pressed.emit()
	if not check(game.hud_modal_overlay.active_section == "confirm", "leaving a network match asks for confirmation"): return
	game.hud_modal_overlay.confirm_button.pressed.emit()
	if not await wait_until(func(): return is_instance_valid(get_tree().current_scene) and get_tree().current_scene != game and get_tree().current_scene.get("current_screen") == "main", 15): return
	stage("returned_to_menu")
	report["passed"] = true
	write_report()
	print("LAN menu-to-game-to-menu %s passed" % role)
	get_tree().quit(0)


func wait_until(predicate: Callable, seconds: float) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	while Time.get_ticks_msec() < end:
		if predicate.call(): return true
		if is_instance_valid(launcher) and launcher.network_room == null and launcher._online_action.is_empty() and launcher.current_screen == "network" and not launcher.status_label.text.is_empty():
			fail(launcher.status_label.text)
			return false
		await get_tree().process_frame
	fail("Timed out at stage %s" % report["stages"].back())
	return false


func check(value: bool, message: String) -> bool:
	if not value: fail(message)
	return value


func stage(value: String) -> void:
	report["stages"].append(value)
	write_report()


func write_report() -> void:
	var file := FileAccess.open(output, FileAccess.WRITE)
	if file != null: file.store_string(JSON.stringify(report, "\t"))


func capture(label: String) -> void:
	if DisplayServer.get_name() == "headless": return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(output.get_basename() + "-" + label + ".png")


func fail(message: String) -> void:
	if failed: return
	failed = true
	report["error"] = message
	write_report()
	push_error(message)
	get_tree().quit(1)
