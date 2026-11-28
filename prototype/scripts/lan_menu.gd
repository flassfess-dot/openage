class_name RoRLanMenu
extends VBoxContainer

const Style := preload("res://scripts/launcher_theme.gd")
const Room := preload("res://scripts/lan_lobby_session.gd")

signal create_requested
signal join_requested
signal back_requested
signal ready_requested(ready: bool)
signal start_requested

var name_input: LineEdit
var address_input: LineEdit
var port_input: SpinBox
var mode_input: OptionButton
var _address_label: Label
var _port_label: Label
var _entry_hint: Label
var _server_host_available := false
var status_label: Label
var create_button: Button
var join_button: Button
var ready_button: Button
var start_button: Button
var slots: VBoxContainer
var _summary: Label
var _room_revision := -1


func build_entry(name: String, address: String, port: int, server_mode: bool = false, server_available: bool = false, server_host_available: bool = false) -> void:
	add_theme_constant_override("separation", 16)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 20)
	grid.add_theme_constant_override("v_separation", 14)
	add_child(grid)
	grid.add_child(_label("Ваше имя"))
	name_input = _make_input(name, "Игрок", 24)
	grid.add_child(name_input)
	grid.add_child(_label("Подключение"))
	mode_input = OptionButton.new()
	mode_input.add_item("Наш интернет-сервер")
	mode_input.add_item("LAN / Hamachi")
	mode_input.set_item_disabled(0, not server_available)
	mode_input.select(0 if server_mode and server_available else 1)
	Style.apply_option(mode_input, 320)
	grid.add_child(mode_input)
	_server_host_available = server_host_available
	_port_label = _label("Порт")
	grid.add_child(_port_label)
	port_input = SpinBox.new()
	port_input.min_value = 1
	port_input.max_value = 65535
	port_input.value = port
	Style.apply_spin_box(port_input, 320)
	grid.add_child(port_input)
	_address_label = _label("Адрес подключения")
	grid.add_child(_address_label)
	address_input = _make_input(address, "127.0.0.1", 45)
	grid.add_child(address_input)
	address_input.text_submitted.connect(func(_value): join_requested.emit())
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 16)
	add_child(actions)
	create_button = _button("СОЗДАТЬ МАТЧ", func(): create_requested.emit())
	join_button = _button("ПОДКЛЮЧИТЬСЯ", func(): join_requested.emit())
	actions.add_child(create_button)
	actions.add_child(join_button)
	_entry_hint = _label("", 14)
	_entry_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_entry_hint)
	status_label = _label("", 14)
	status_label.custom_minimum_size.y = 56
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(status_label)
	add_child(_button("НАЗАД", func(): back_requested.emit()))
	mode_input.item_selected.connect(func(_index): _refresh_connection_mode(true))
	_refresh_connection_mode(false)


func uses_server() -> bool:
	return mode_input != null and mode_input.selected == 0


func _refresh_connection_mode(reset_endpoint: bool) -> void:
	var online := uses_server()
	for control in [address_input, port_input, _address_label, _port_label]: control.visible = not online
	if online and reset_endpoint:
		address_input.text = "127.0.0.1"
		port_input.value = Room.DEFAULT_PORT
	if online: address_input.text = "127.0.0.1"
	create_button.disabled = online and not _server_host_available
	_entry_hint.text = ("Нажмите «Подключиться», чтобы войти в комнату.\nПодключение к серверу откроется автоматически." if not _server_host_available else "Создайте комнату или подключитесь к хозяину.\nПодключение к серверу откроется автоматически.") if online else "Укажите IP хозяина и порт.\nОба игрока должны быть в одной локальной сети или сети Hamachi."


func build_room(room, catalog: Dictionary, server_mode: bool = false) -> void:
	add_theme_constant_override("separation", 10)
	var addresses: Array[String] = []
	if room.is_host:
		for value in IP.get_local_addresses():
			if value.is_valid_ip_address() and not value.contains(":") and not value.begins_with("127.") and not value.begins_with("169.254.") and value not in addresses: addresses.append(value)
	var endpoint: String = ", ".join(addresses) if room.is_host else room.address
	if endpoint.is_empty(): endpoint = "127.0.0.1"
	var endpoint_label := _label("Наш интернет-сервер" if server_mode else "%s: %s   •   Порт: %d" % ["Ваш IP" if room.is_host else "Хост", endpoint, room.port], 15)
	endpoint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(endpoint_label)
	_summary = _label("", 14)
	_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_summary)
	slots = VBoxContainer.new()
	slots.add_theme_constant_override("separation", 6)
	add_child(slots)
	status_label = _label("", 14)
	status_label.custom_minimum_size.y = 42
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(status_label)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	add_child(actions)
	actions.add_child(_button("ВЫЙТИ", func(): back_requested.emit()))
	if room.is_host:
		start_button = _button("НАЧАТЬ ИГРУ", func(): start_requested.emit())
		actions.add_child(start_button)
	else:
		ready_button = _button("ГОТОВ", func(): ready_requested.emit(ready_button.button_pressed))
		ready_button.toggle_mode = true
		actions.add_child(ready_button)
	refresh_room(room, catalog)


func refresh_room(room, catalog: Dictionary) -> void:
	if _room_revision == int(room.revision): return
	_room_revision = int(room.revision)
	_summary.text = "%s · %s · Население %d · Seed %d" % [_catalog_name(catalog, "map_types", room.settings.get("map_type_id", "")), _catalog_name(catalog, "map_sizes", room.settings.get("map_size_id", "")), int(room.settings.get("population_limit", 0)), int(room.settings.get("seed", 0))]
	for child in slots.get_children():
		slots.remove_child(child)
		child.queue_free()
	for slot in room.settings.get("players", []):
		if not bool(slot.get("enabled", false)): continue
		var team := int(slot["team"])
		var member: Dictionary = room.members.get(team, {})
		var state := "Ожидание игрока" if member.is_empty() else ("Готов" if member.get("ready", false) else "Не готов")
		var name := String(member.get("name", "Свободно")) + (" (вы)" if team == room.local_team else "")
		var row := _label("%d. %s — %s · Союз %d · %s" % [team, name, _catalog_name(catalog, "civilizations", slot.get("civilization_id", 0)), int(slot.get("alliance_id", team)), state], 15)
		row.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		row.clip_text = true
		row.tooltip_text = row.text
		slots.add_child(row)
	if start_button != null: start_button.disabled = not room.can_start()
	if ready_button != null:
		ready_button.set_pressed_no_signal(bool(room.members.get(room.local_team, {}).get("ready", false)))
		ready_button.text = "НЕ ГОТОВ" if ready_button.button_pressed else "ГОТОВ"
	status_label.text = "Все игроки готовы. Хост может начать матч." if room.can_start() else "Ожидание игроков. Каждый участник должен нажать «Готов»."


func _make_input(value: String, placeholder: String, limit: int) -> LineEdit:
	var result := LineEdit.new()
	result.text = value
	result.placeholder_text = placeholder
	result.max_length = limit
	Style.apply_line_edit(result, 320)
	return result


func _button(title: String, callback: Callable) -> Button:
	var result := Button.new()
	result.text = title
	result.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	result.custom_minimum_size.y = 42
	Style.apply_secondary_button(result, 16)
	result.pressed.connect(callback)
	return result


func _label(value: String, size: int = 16) -> Label:
	var result := Label.new()
	result.text = value
	Style.body(result, size)
	return result


func _catalog_name(catalog: Dictionary, category: String, id: Variant) -> String:
	for entry in catalog.get(category, []):
		if entry.get("id") == id or str(entry.get("id", "")) == str(id): return str(entry.get("name", id))
	return str(id)
