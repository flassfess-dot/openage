class_name RoRLanLobbySession
extends RefCounted

const Lobby := preload("res://scripts/multiplayer_lobby.gd")
const Relay := preload("res://scripts/lockstep_tcp_relay.gd")
const Lockstep := preload("res://scripts/lockstep_session.gd")
const Replay := preload("res://scripts/replay_system.gd")
const PROTOCOL_VERSION := 1
const DEFAULT_PORT := 39741
const CONNECT_TIMEOUT_MS := 10000
const PEER_TIMEOUT_MS := 15000
const LOAD_TIMEOUT_MS := 180000

var relay
var phase := "closed"
var is_host := false
var local_team := 0
var address := ""
var port := DEFAULT_PORT
var player_name := "Игрок"
var settings: Dictionary = {}
var members: Dictionary = {}
var last_error := ""
var revision := 0
var _joined := false
var _started_at := 0
var _last_host_packet := 0
var _next_ping := 0
var _seen: Dictionary = {}
var _loaded: Dictionary = {}
var _game_events: Array[Dictionary] = []
var _compatibility := ""


func host(requested_settings: Dictionary, requested_port: int, name: String) -> String:
	if phase != "closed": return "relay_configuration_invalid"
	var lobby := Lobby.new()
	var error := lobby.configure_from_skirmish(requested_settings)
	if not error.is_empty(): return error
	relay = Relay.new()
	error = relay.start_server(requested_port, lobby.participant_teams(), 1, "0.0.0.0")
	if not error.is_empty():
		relay = null
		return error
	relay.lobby_registration = true
	relay.accepting_lobby_players = true
	is_host = true
	local_team = 1
	port = requested_port
	player_name = clean_name(name)
	settings = lobby.settings.duplicate(true)
	members = {1: {"team": 1, "name": player_name, "ready": true}}
	_enter("waiting")
	return ""


func join(host_address: String, requested_port: int, name: String) -> String:
	if phase != "closed": return "relay_configuration_invalid"
	address = host_address.strip_edges()
	if not address.is_valid_ip_address() or address.contains(":"):
		return "address_invalid"
	relay = Relay.new()
	var error: String = relay.connect_client(address, requested_port)
	if not error.is_empty():
		relay = null
		return error
	port = requested_port
	player_name = clean_name(name)
	_enter("connecting")
	return ""


func _enter(next_phase: String) -> void:
	phase = next_phase
	_started_at = Time.get_ticks_msec()
	_last_host_packet = _started_at
	_compatibility = "%d:%d:%d:%s" % [PROTOCOL_VERSION, Lockstep.PROTOCOL_VERSION, Replay.FORMAT_VERSION, FileAccess.get_sha256("res://assets/generated/gamespec-prototype.json")]
	revision += 1


func poll() -> void:
	if relay == null or phase in ["closed", "failed", "transferred"]: return
	var now := Time.get_ticks_msec()
	if not is_host and not _joined and relay.connection_ready():
		_joined = true
		if not relay.send_packet({"kind": "lobby_join", "sender_team": 0, "compatibility": _compatibility, "name": player_name}).is_empty():
			fail("relay_connect_failed")
			return
	for event in relay.poll_events():
		if phase == "failed": break
		match String(event.get("kind", "")):
			"packet":
				var packet: Dictionary = event["packet"]
				if not String(packet.get("kind", "")).begins_with("lobby_"):
					_game_events.append(event)
					continue
				if is_host: _receive_client(packet, now)
				else: _receive_host(packet, now)
			"disconnected":
				var team := int(event.get("team", -1))
				if not is_host: fail("host_disconnected", false)
				elif members.has(team):
					if phase == "waiting":
						members.erase(team)
						_seen.erase(team)
						_broadcast_state()
					else: fail("player_disconnected")
			"transport_error":
				if not is_host: fail("relay_packet_invalid", false)
	if phase in ["failed", "playable"]: return
	if phase == "connecting" and now - _started_at > CONNECT_TIMEOUT_MS:
		fail("connect_timeout")
		return
	if phase == "loading" and now - _started_at > LOAD_TIMEOUT_MS:
		fail("load_timeout")
		return
	var timeout := LOAD_TIMEOUT_MS if phase == "loading" else PEER_TIMEOUT_MS
	if not is_host and phase != "connecting" and now - _last_host_packet > timeout:
		fail("host_timeout")
		return
	if is_host:
		for team in _seen.keys():
			if now - int(_seen[team]) > timeout:
				if phase == "waiting": relay.disconnect_team(int(team))
				else: fail("player_timeout")
	if phase == "failed": return
	if now >= _next_ping and (is_host or local_team > 0):
		_next_ping = now + 1000
		relay.send_packet({"kind": "lobby_ping", "sender_team": local_team})


func _receive_client(packet: Dictionary, now: int) -> void:
	var team := int(packet.get("sender_team", -1))
	var kind := String(packet.get("kind", ""))
	if kind == "lobby_join":
		if phase != "waiting" or String(packet.get("compatibility", "")) != _compatibility:
			relay.send_to_team(team, {"kind": "lobby_refused", "reason": "version_mismatch"})
			relay.disconnect_team(team)
			return
		members[team] = {"team": team, "name": clean_name(String(packet.get("name", ""))), "ready": false}
		_seen[team] = now
		relay.send_to_team(team, {"kind": "lobby_welcome", "sender_team": 1, "team": team, "compatibility": _compatibility})
		_broadcast_state()
		return
	if not members.has(team): return
	_seen[team] = now
	match kind:
		"lobby_ready":
			if phase == "waiting":
				members[team]["ready"] = bool(packet.get("ready", false))
				_broadcast_state()
		"lobby_loaded":
			if phase == "loading":
				_loaded[team] = String(packet.get("signature", ""))
				_try_play()
		"lobby_failed": fail("peer_load_failed")
		"lobby_leave": relay.disconnect_team(team)


func _receive_host(packet: Dictionary, now: int) -> void:
	var kind := String(packet.get("kind", ""))
	if kind == "lobby_refused":
		fail(String(packet.get("reason", "host_disconnected")), false)
		return
	if int(packet.get("sender_team", -1)) != 1: return
	_last_host_packet = now
	match kind:
		"lobby_welcome":
			if phase != "connecting" or String(packet.get("compatibility", "")) != _compatibility:
				fail("version_mismatch")
				return
			local_team = int(packet.get("team", 0))
			if local_team < 2 or local_team > 8: fail("room_invalid")
		"lobby_state":
			if phase not in ["connecting", "waiting"] or local_team < 2: return
			var lobby := Lobby.new()
			var options: Variant = packet.get("settings")
			var rows: Variant = packet.get("members")
			if not options is Dictionary or not rows is Array or not lobby.configure_from_skirmish(options).is_empty():
				fail("room_invalid")
				return
			settings = lobby.settings
			members.clear()
			for row in rows:
				if row is Dictionary: members[int(row.get("team", 0))] = row.duplicate(true)
			phase = "waiting"
			revision += 1
		"lobby_start":
			if phase == "waiting" and can_start(): _begin_loading()
			else: fail("room_invalid")
		"lobby_play":
			if phase == "loading" and _loaded.has(local_team):
				phase = "playable"
				revision += 1
			else: fail("room_invalid")


func _broadcast_state() -> void:
	revision += 1
	relay.send_packet({"kind": "lobby_state", "sender_team": 1, "settings": settings, "members": members.values()})


func set_ready(ready: bool) -> void:
	if phase != "waiting" or is_host or not members.has(local_team): return
	relay.send_packet({"kind": "lobby_ready", "sender_team": local_team, "ready": ready})


func participant_teams() -> Array[int]:
	var teams: Array[int] = []
	for slot in settings.get("players", []):
		if bool(slot.get("enabled", false)): teams.append(int(slot["team"]))
	teams.sort()
	return teams


func can_start() -> bool:
	var teams := participant_teams()
	return phase == "waiting" and teams.size() >= 2 and teams.all(func(team): return members.has(team) and bool(members[team].get("ready", false)))


func start_match() -> bool:
	if not is_host or not can_start(): return false
	if not relay.send_packet({"kind": "lobby_start", "sender_team": 1}).is_empty():
		fail("relay_send_failed")
		return false
	_begin_loading()
	return true


func _begin_loading() -> void:
	phase = "loading"
	_started_at = Time.get_ticks_msec()
	if is_host: relay.accepting_lobby_players = false
	revision += 1


func mark_loaded(signature: String) -> void:
	if phase != "loading": return
	_loaded[local_team] = signature
	if is_host: _try_play()
	else: relay.send_packet({"kind": "lobby_loaded", "sender_team": local_team, "signature": signature})


func _try_play() -> void:
	if not participant_teams().all(func(team): return _loaded.has(team)): return
	var expected := String(_loaded[1])
	if expected.is_empty() or _loaded.values().any(func(value): return String(value) != expected):
		fail("world_mismatch")
		return
	if not relay.send_packet({"kind": "lobby_play", "sender_team": 1}).is_empty():
		fail("relay_send_failed")
		return
	phase = "playable"
	revision += 1


func take_transport():
	if phase != "playable": return null
	var result = relay
	result.pending_events.append_array(_game_events)
	_game_events.clear()
	relay = null
	phase = "transferred"
	return result


func fail(reason: String, notify_peers: bool = true) -> void:
	if phase in ["closed", "failed", "transferred"]: return
	last_error = reason
	if relay != null:
		if notify_peers:
			relay.send_packet({"kind": "lobby_refused" if is_host else "lobby_failed", "sender_team": local_team, "reason": reason})
		relay.close()
	phase = "failed"
	revision += 1


func close() -> void:
	if relay != null:
		relay.send_packet({"kind": "lobby_refused" if is_host else "lobby_leave", "sender_team": local_team, "reason": "room_closed"})
		relay.close()
	relay = null
	phase = "closed"


static func clean_name(value: String) -> String:
	var result := value.strip_edges().replace("\n", " ").replace("\r", " ").left(24)
	return "Игрок" if result.is_empty() else result


static func error_message(reason: String) -> String:
	return {
		"address_invalid": "Введите IPv4-адрес хоста, например 192.168.1.10.",
		"relay_configuration_invalid": "Проверьте адрес и порт (от 1 до 65535).",
		"relay_listen_failed": "Не удалось открыть порт. Возможно, другая игра уже использует его. Выберите другой порт.",
		"relay_connect_failed": "Не удалось подключиться. Проверьте IP, порт и запущена ли комната у хоста.",
		"connect_timeout": "Хост не ответил. Проверьте IP, порт, общую локальную сеть и доступ игры в брандмауэре.",
		"host_disconnected": "Соединение с хостом закрыто. Можно подключиться снова или создать свою игру.",
		"host_timeout": "Хост перестал отвечать. Соединение закрыто.",
		"player_timeout": "Один из игроков перестал отвечать. Матч остановлен.",
		"player_disconnected": "Игрок отключился во время загрузки. Создайте матч заново.",
		"room_full": "Все места в комнате заняты.",
		"match_started": "Этот матч уже начался. Подключение возможно только до старта.",
		"room_closed": "Хост закрыл комнату.",
		"version_mismatch": "Версии игры или игровые данные различаются. Запустите одинаковую сборку на обоих компьютерах.",
		"world_mismatch": "Начальные состояния матча различаются. Проверьте, что у всех одинаковая сборка игры.",
		"room_invalid": "Получены несовместимые настройки комнаты.",
		"load_timeout": "Не все игроки успели загрузить карту. Попробуйте карту меньшего размера.",
		"peer_load_failed": "Другому игроку не удалось загрузить матч.",
		"relay_packet_invalid": "Соединение передало некорректные данные и было закрыто.",
		"relay_send_failed": "Не удалось отправить данные. Соединение закрыто.",
		"match_stalled": "Игрок не отвечает. Сетевой матч остановлен; можно вернуться в главное меню.",
		"cancelled": "Запуск сетевого матча отменён.",
	}.get(reason, "Сетевая игра остановлена: %s" % reason)
