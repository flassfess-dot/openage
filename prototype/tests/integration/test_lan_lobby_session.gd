extends SceneTree

const Room := preload("res://scripts/lan_lobby_session.gd")
const Lobby := preload("res://scripts/multiplayer_lobby.gd")
var failures: Array[String] = []
var rooms: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var lobby := Lobby.new()
	check(lobby.configure(3, {"map_size_id": "standard", "seed": 59137}).is_empty(), "three human slots configure")
	var host := Room.new()
	var port := 39820
	while port < 39830:
		if host.host(lobby.settings, port, "Хост").is_empty(): break
		port += 1
	check(port < 39830, "a TCP listening port is available")
	if port >= 39830: finish(); return
	rooms.append(host)
	check(not host.can_start(), "host cannot start before other players arrive")
	var invalid := Room.new()
	check(invalid.join("not-an-ip", port, "bad") == "address_invalid", "invalid IP has a useful error")
	var busy := Room.new()
	check(busy.host(lobby.settings, port, "busy") == "relay_listen_failed", "occupied port is reported")
	var first := Room.new()
	check(first.join("127.0.0.1", port, "Первый").is_empty(), "first guest connects by IP")
	rooms.append(first)
	await until(func(): return first.phase == "waiting")
	check(first.local_team == 2 and host.members.size() == 2, "host assigns the first free slot")
	var second := Room.new()
	check(second.join("127.0.0.1", port, "Второй").is_empty(), "second guest joins later")
	rooms.append(second)
	await until(func(): return second.phase == "waiting" and first.members.size() == 3)
	check(second.local_team == 3, "staggered arrival gets a distinct slot")
	check(int(second.settings.seed) == 59137, "host settings arrive without copying an invitation")
	first.set_ready(true)
	second.set_ready(true)
	await until(func(): return host.can_start() and first.can_start() and second.can_start())
	check(host.can_start(), "all ready players unlock host start")
	first.close()
	await until(func(): return host.members.size() == 2 and second.members.size() == 2)
	check(not host.can_start(), "leaving the room disables start")
	var replacement := Room.new()
	replacement.join("127.0.0.1", port, "Замена")
	rooms.append(replacement)
	await until(func(): return replacement.phase == "waiting")
	check(replacement.local_team == 2, "vacated slot can be joined again")
	replacement.set_ready(true)
	await until(func(): return host.can_start() and replacement.can_start() and second.can_start())
	var full := Room.new()
	full.join("127.0.0.1", port, "Лишний")
	rooms.append(full)
	await until(func(): return full.phase == "failed")
	check(full.phase == "failed", "full room refuses an additional player")
	check(full.last_error == "room_full", "full-room error retains its specific explanation")
	check(host.start_match(), "only the ready host starts the match")
	await until(func(): return replacement.phase == "loading" and second.phase == "loading")
	host.mark_loaded("same-world")
	replacement.mark_loaded("same-world")
	await pump_for(100)
	check(host.phase == "loading", "fast peers wait for the slowest map load")
	second.mark_loaded("same-world")
	await until(func(): return host.phase == "playable" and replacement.phase == "playable" and second.phase == "playable")
	check(host.phase == "playable", "matching worlds cross the load barrier")
	var original = host.relay
	var transport = host.take_transport()
	check(transport == original and transport.connected_teams() == [2, 3], "game keeps the established TCP connections")
	transport.close()
	for room in rooms: room.close()
	rooms.clear()
	# A second attempt uses fresh connections and rejects different map states.
	host = Room.new()
	lobby.configure(2, {"map_size_id": "compact"})
	check(host.host(lobby.settings, port, "Хост").is_empty(), "closed host releases its port")
	var client := Room.new()
	client.join("127.0.0.1", port, "Клиент")
	rooms = [host, client]
	await until(func(): return client.phase == "waiting")
	client.set_ready(true)
	await until(func(): return host.can_start() and client.can_start())
	host.start_match()
	await until(func(): return client.phase == "loading")
	host.mark_loaded("world-a")
	client.mark_loaded("world-b")
	await until(func(): return host.phase == "failed" and client.phase == "failed")
	check(host.last_error == "world_mismatch", "different initial worlds never enter gameplay")
	for room in rooms: room.close()
	finish()


func until(predicate: Callable) -> void:
	var deadline := Time.get_ticks_msec() + 5000
	while not predicate.call() and Time.get_ticks_msec() < deadline:
		for room in rooms: room.poll()
		await create_timer(0.005).timeout
	check(predicate.call(), "network transition completes before its deadline")


func pump_for(milliseconds: int) -> void:
	var deadline := Time.get_ticks_msec() + milliseconds
	while Time.get_ticks_msec() < deadline:
		for room in rooms: room.poll()
		await create_timer(0.005).timeout


func check(value: bool, context: String) -> void:
	if not value: failures.append(context)


func finish() -> void:
	for failure in failures: push_error(failure)
	if failures.is_empty(): print("LAN room IP, slots, readiness, load barrier and failure tests passed")
	quit(0 if failures.is_empty() else 1)
