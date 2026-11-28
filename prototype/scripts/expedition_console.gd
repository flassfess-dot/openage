extends Control

signal requested(action: String, details: Dictionary)
signal locate_requested(position: Vector2)

const HUD := preload("res://scripts/hud_status_panel.gd")
const Type := preload("res://scripts/hud_typography.gd")
const Grid := preload("res://scripts/interface_layout.gd")
const CommandButton := preload("res://scripts/hud_command_button.gd")
const Service := preload("res://scripts/expedition.gd")
const Inventory := preload("res://scripts/expedition_inventory.gd")
const HeroIcons := preload("res://scripts/expedition_icons.gd")
const FRAME_GAP := 8

var hud
var top_bar
var skin
var style_index := -1
var sheet: Texture2D
var recess: StyleBoxTexture
var heroes: Array = []
var officer: Dictionary = {}
var inspected := -1
var kit_open := false
var chosen_slot := 3
var list_width := 0
var current_tick := 0
var has_loot := false
var controls := {}
var vitals := {}
var ability_note: Label
var balm_note: Label
var structure: Array = []

func configure(controls_hud, bar) -> void:
	hud = controls_hud
	top_bar = bar
	name = "HeroConsole"
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	mouse_filter = Control.MOUSE_FILTER_STOP
	hide()

func set_layout(layout: Dictionary) -> void:
	var left := 136 if layout.viewport.x >= 960 else 4
	var right: float = layout.viewport.x - 6 if layout.narrow else layout.minimap_plane.position.x - FRAME_GAP
	position = Vector2(left + 2, layout.bottom.position.y + 4)
	size = Vector2(right - position.x, Grid.BOTTOM_HEIGHT - 8)
	if visible: refresh(heroes, current_tick, has_loot)

func open(rows: Array, tick: int, loot_available: bool, selected_id: int) -> void:
	if selected_id >= 0: inspected = selected_id
	kit_open = false
	chosen_slot = Inventory.GEAR.size()
	show()
	refresh(rows, tick, loot_available)

func close() -> void:
	hide()
	structure.clear()

func refresh(rows: Array, tick: int, loot_available: bool) -> void:
	heroes = rows
	current_tick = tick
	has_loot = loot_available
	var previous := officer
	officer = {}
	for row: Dictionary in rows:
		if row.id == inspected: officer = row
	if officer.is_empty() and not rows.is_empty(): officer = rows[0]
	inspected = int(officer.get("id", -1))
	if kit_open and not officer.is_empty():
		# Follow an equipped item only once its swap is visible in the authoritative snapshot.
		if inspected == previous.get("id", -1) and chosen_slot >= Inventory.GEAR.size():
			var old_item: String = previous.kit[chosen_slot].get("item", "")
			var worn := int(Inventory.ITEMS.get(old_item, {}).get("slot", -1))
			if worn >= 0 and officer.kit[worn].get("item") == old_item and officer.kit[chosen_slot].get("item") != old_item:
				chosen_slot = worn
		if officer.kit[chosen_slot].is_empty(): choose_default_slot()
	if style_index != hud.interface_style_index or skin != hud.interface_skin or recess != hud.status_panel.production_frame:
		style_index = hud.interface_style_index
		skin = hud.interface_skin
		sheet = skin.hud_shell(1024, style_index).get("bottom")
		recess = hud.status_panel.production_frame
		structure.clear()
	# Movement, health and cooldown ticks must leave pressed buttons and their tooltips in place.
	var layout_key := [size, inspected, kit_open, chosen_slot]
	for row: Dictionary in rows:
		layout_key.append([row.id, row.team, row.icon, row.name, row.role, Service.level(row.xp)])
	if not officer.is_empty(): layout_key.append(officer.kit if kit_open else balm_count())
	if layout_key != structure:
		structure = layout_key
		rebuild()
	if not officer.is_empty(): update_live()

func rebuild() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	controls.clear()
	vitals.clear()
	list_width = 0
	queue_redraw()
	if heroes.is_empty():
		words("Герои", Rect2(12, 14, size.x - 24, 24), 16, true)
		var hint := words("Наберите бойцом 36 очков опыта и выберите «Назначить командира».", Rect2(12, 41, size.x - 24, 60), 14)
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		return
	list_width = maxi(108, heroes.size() * 80 + 12)
	if size.x - list_width < (470 if kit_open else 322):
		list_width = 0
	if list_width:
		draw_roster()
	var start := list_width + 5 + FRAME_GAP if list_width else 2 + FRAME_GAP
	var room := int(size.x) - start - 2 - FRAME_GAP
	var small := room < 395
	var switch_width := 92 if small else 112
	var jump_width := 69 if small else 80
	var switch_x := start + room - switch_width
	menu_key("mode", "Умения" if kit_open else "Снаряжение", Rect2(switch_x, FRAME_GAP, switch_width, 23), change_page)
	menu_key("locate", "К герою", Rect2(switch_x - jump_width - 4, FRAME_GAP, jump_width, 23), locate)
	var title_width := switch_x - jump_width - 10 - start
	if list_width:
		var rank := ["I", "II", "III"][Service.level(officer.xp) - 1] as String
		var role_and_rank := "%s · ур. %s" % [Service.ROLES[officer.role], rank]
		var heading := "%s  ·  %s" % [officer.name, role_and_rank]
		if Type.title_font().get_string_size(heading, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x > title_width:
			heading = role_and_rank
		words(heading, Rect2(start + 2, FRAME_GAP, title_width, 23), 16, true)
	else:
		var compact := String(officer.name)
		if title_width > 225: compact += "  ·  " + String(Service.ROLES[officer.role])
		if heroes.size() > 1:
			menu_key("cycle", compact + "  ›", Rect2(start, FRAME_GAP, title_width, 23), cycle)
			controls.cycle.tooltip_text = "Следующий герой отряда"
		else:
			words(compact, Rect2(start, FRAME_GAP, title_width, 23), 15, true)
	if kit_open: draw_kit(start, room)
	else: draw_actions(start, room)
	queue_redraw()

func _draw() -> void:
	if sheet == null:
		draw_rect(Rect2(Vector2.ZERO, size), Color("29271e"))
		return
	# Repaint just the console's footprint, phase-aligned with main.draw_source_hud_shell().
	var x := 0.0
	while x < size.x:
		var offset := fposmod(position.x + x - 136.0, 376.0)
		var w := minf(376.0 - offset, size.x - x)
		draw_texture_rect_region(sheet, Rect2(x, 0, w, size.y), Rect2(416 + offset, 5, w, size.y))
		x += w
	if list_width:
		draw_well(Rect2(2, 2, list_width - 3, size.y - 4))
	var body_x := list_width + 5 if list_width else 2
	draw_well(Rect2(body_x, 2, size.x - body_x - 2, size.y - 4))

func draw_well(rect: Rect2) -> void:
	draw_rect(rect, HUD.MASK)
	if recess != null: draw_style_box(recess, rect.grow(2))

func words(caption: String, rect: Rect2, font_size: int, strong := false, centered := false) -> Label:
	var label := Label.new()
	label.text = caption
	label.add_theme_font_override("font", Type.title_font() if strong else Type.body_font())
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", HUD.INK)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if centered else HORIZONTAL_ALIGNMENT_LEFT
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.clip_text = true
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(label)
	label.position = rect.position
	label.size = rect.size
	return label

func menu_key(key: String, caption: String, rect: Rect2, action: Callable) -> Button:
	var button: Button = top_bar.create_button(caption)
	top_bar.apply_source_style(button, rect.size.x > 85)
	button.add_theme_color_override("font_color", skin.text_color(style_index))
	button.add_theme_color_override("font_hover_color", skin.text_color(style_index))
	button.add_theme_color_override("font_pressed_color", skin.text_color(style_index))
	button.add_theme_font_size_override("font_size", 14)
	button.clip_text = true
	button.add_theme_stylebox_override("hover_pressed", button.get_theme_stylebox("pressed"))
	var inactive := button.get_theme_stylebox("normal").duplicate() as StyleBoxTexture
	if inactive != null:
		inactive.modulate_color = Color(0.72, 0.72, 0.72)
		button.add_theme_stylebox_override("disabled", inactive)
	add_child(button)
	button.position = rect.position
	button.size = rect.size
	button.pressed.connect(action)
	controls[key] = button
	return button

func tile(key: String, texture: Texture2D, rect: Rect2, tip: String, action: Callable, active := false) -> Button:
	var button := CommandButton.new()
	hud.apply_button_theme(button)
	hud.apply_source_command_theme(button)
	button.icon = texture
	button.expand_icon = true
	button.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.command_selected = active
	button.tooltip_text = tip
	button.focus_mode = Control.FOCUS_NONE
	button.position = rect.position
	button.size = rect.size
	if action.is_valid(): button.pressed.connect(action)
	else: button.disabled = true
	add_child(button)
	controls[key] = button
	return button

func chip(button: Button, caption: String, on_right := false) -> void:
	var label := Label.new()
	label.text = caption
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_stylebox_override("normal", hud.hotkey_chip)
	label.add_theme_color_override("font_color", Color("fff1bd"))
	label.add_theme_font_override("font", Type.body_font())
	label.add_theme_font_size_override("font_size", 11)
	button.add_child(label)
	label.position = Vector2(button.size.x - label.get_minimum_size().x - 2 if on_right else 2, button.size.y - label.get_minimum_size().y - 2)

func draw_roster() -> void:
	words("Герои", Rect2(10, 6, list_width - 58, 19), 15, true)
	words("%d / %d" % [heroes.size(), Service.LIMIT], Rect2(list_width - 47, 6, 38, 19), 13, false, true)
	for n in heroes.size():
		var h: Dictionary = heroes[n]
		var x := floori((list_width - heroes.size() * 80) * 0.5) + n * 80
		var portrait := HeroIcons.portrait(hud.icon_registry, h.icon, h.team)
		if portrait == null: portrait = HeroIcons.ABILITIES[h.role]
		tile("hero_%s" % h.role, portrait, Rect2(x + 15, 26, 50, 50), "%s · %s" % [h.name, Service.ROLES[h.role]], inspect_hero.bind(int(h.id)), h.id == inspected)
		var bar := TextureRect.new()
		bar.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		bar.stretch_mode = TextureRect.STRETCH_SCALE
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(bar)
		bar.position = Vector2(x + 15, 77)
		bar.size = Vector2(50, 5)
		words(h.name, Rect2(x, 82, 80, 17), 14, true, true)
		var health := words("", Rect2(x, 97, 80, 15), 12, false, true)
		vitals[h.id] = {"bar": bar, "health": health, "frame": -1}

func balm_count() -> int:
	var count := 0
	for stack in officer.kit:
		if stack.get("item") == "balm": count += int(stack.count)
	return count

func draw_actions(x: int, room: int) -> void:
	var role := String(officer.role)
	var half := floori(float(room) / 2)
	ability_note = ability_key("ability", x, half, Service.ABILITIES[role], HeroIcons.ABILITIES[role], "E", send_action.bind("ability"))
	balm_note = ability_key("balm", x + half + 3, room - half - 3, "Бальзам ×%d" % balm_count(), HeroIcons.ITEMS.balm, "C", send_action.bind("balm"))
	var pickup := menu_key("pickup", "Подобрать", Rect2(x + room - 107, 89, 107, 22), send_action.bind("pickup"))
	pickup.icon = HeroIcons.PICKUP
	pickup.expand_icon = true
	pickup.add_theme_constant_override("icon_max_width", 18)
	pickup.tooltip_text = "Подобрать ближайший видимый трофей · F"

func ability_key(key: String, x: int, w: int, title: String, icon: Texture2D, hotkey: String, action: Callable) -> Label:
	var button := tile(key, icon, Rect2(x, 37, 50, 50), title + " · " + hotkey, action)
	chip(button, hotkey)
	words(title, Rect2(x + 58, 38, w - 60, 23), 16, true)
	var detail := words("", Rect2(x + 58, 60, w - 60, 36), 13)
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	return detail

func update_live() -> void:
	for h: Dictionary in heroes:
		if not vitals.has(h.id): continue
		var widgets: Dictionary = vitals[h.id]
		var ratio := float(h.hp) / maxf(1.0, h.max_hp)
		var frame: int = skin.status_frame_index(ratio)
		if frame != widgets.frame:
			widgets.bar.texture = skin.status_frame(ratio)
			widgets.frame = frame
		widgets.health.text = "%d/%d" % [ceili(h.hp), ceili(h.max_hp)]
		var portrait: Button = controls["hero_%s" % h.role]
		portrait.tooltip_text = "%s · %s\nОпыт %.1f · %s" % [h.name, Service.ROLES[h.role], h.xp / 1000.0, "в укрытии" if h.carrier >= 0 else "в строю"]
	var guard: bool = officer.carrier >= 0
	var secs := ceili(maxi(0, int(officer.ready) - current_tick) / 20.0)
	if kit_open:
		if controls.has("apply"):
			var item: String = officer.kit[chosen_slot].item
			var pack_full := chosen_slot < Inventory.GEAR.size() and Inventory.pack_slot(officer.kit.slice(Inventory.GEAR.size()), item) < 0
			controls.apply.disabled = guard or pack_full or (item == "balm" and officer.hp >= officer.max_hp) or (item == "incense" and secs == 0)
			controls.apply.tooltip_text = "Освободите ячейку рюкзака" if pack_full else Inventory.ITEMS[item].effect
			controls.drop.disabled = guard
		return
	var role: String = officer.role
	var tier := Service.level(officer.xp)
	var detail := "Радиус %d клеток" % (9 + 2 * tier)
	if role == "medic": detail = "+%d ОЗ в радиусе 4 клеток" % (8 + 5 * tier)
	elif role == "captain": detail = "Защита +%d%% на 8 секунд" % (10 + 5 * tier)
	controls.ability.tooltip_text = Service.ability_detail(role, tier) + " · E"
	controls.ability.disabled = guard or secs > 0
	controls.balm.disabled = guard or balm_count() == 0 or officer.hp >= officer.max_hp
	controls.pickup.disabled = guard or not has_loot
	ability_note.text = "В укрытии" if guard else "Готовность через %d с" % secs if secs > 0 else detail
	balm_note.text = "Здоровье полное" if officer.hp >= officer.max_hp else "Восстановит до 18 ОЗ"

func draw_kit(x: int, room: int) -> void:
	var compact := room < 487
	var cell := 34 if compact else clampi(floori((room - 184) / 7.0) - 4, 36, 50)
	var step := cell + 4
	var y := 48
	var bag_x := x + 3 * step + 8
	words("Надето", Rect2(x + 1, 30, 3 * step, 18), 14, true)
	words("Рюкзак", Rect2(bag_x + 1, 30, 4 * step, 18), 14, true)
	for i in range(officer.kit.size()):
		var stack: Dictionary = officer.kit[i]
		var is_gear: bool = i < 3
		var pos_x: int = (x + i * step) if is_gear else (bag_x + (i - 3) * step)
		var tex: Texture2D
		var caption: String = Inventory.SLOT_NAMES[i] if is_gear else "Свободно"
		var callback := Callable()
		if not stack.is_empty():
			var def: Dictionary = Inventory.ITEMS[stack.item]
			tex = HeroIcons.ITEMS[stack.item]
			caption = "%s\n%s" % [def.name, def.effect]
			callback = choose_slot.bind(i)
		var button := tile("item_%d" % i, tex, Rect2(pos_x, y, cell, cell), caption, callback, chosen_slot == i and not stack.is_empty())
		if stack.get("count", 0) > 1: chip(button, "×%s" % stack.count, true)
		if is_gear and not compact:
			words(Inventory.SLOT_NAMES[i], Rect2(pos_x - 3, y + cell, step + 2, 14), 11, false, true)
	var stack: Dictionary = officer.kit[chosen_slot]
	if stack.is_empty(): return
	var item: Dictionary = Inventory.ITEMS[stack.item]
	var button_text := "Снять" if chosen_slot < 3 else "Надеть" if item.slot >= 0 else "Применить"
	var desc := String(item.effect)
	if item.has("attack") or item.has("guard"):
		var current: Dictionary = officer.kit[item.slot]
		var old: Dictionary = Inventory.ITEMS.get(current.get("item", ""), {})
		if item.has("attack"):
			var stat := "Лечение/с" if officer.role == "medic" else "Бонус к урону"
			desc = "%s +%d → +%d" % [stat, old.get("attack", 0), item.attack] if chosen_slot >= 3 else "%s +%d" % [stat, item.attack]
		else:
			desc = "Защита %d%% → %d%%" % [roundi(100 * old.get("guard", 0.0)), roundi(100 * item.guard)] if chosen_slot >= 3 else "Защита %d%%" % roundi(100 * item.guard)
	var info_x := bag_x + 4 * step + 7
	var info_w := x + room - info_x
	var actions_x := info_x
	var actions_y := 86
	var available := mini(196, info_w)
	if compact:
		available = 158
		actions_x = x + room - available
		var text_width := room - available - 6
		words(item.name, Rect2(x, 82, text_width, 16), 14, true)
		words(desc, Rect2(x, 98, text_width, 14), 12)
	else:
		words(item.name, Rect2(info_x, 32, info_w, 23), 15, true)
		var effect := words(desc, Rect2(info_x, 55, info_w, 30), 13)
		effect.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var first := floori((available - 4) / 2.0)
	menu_key("apply", button_text, Rect2(actions_x, actions_y, first, 23), item_action.bind("activate"))
	var drop := menu_key("drop", "Выложить", Rect2(actions_x + first + 4, actions_y, available - first - 4, 23), item_action.bind("drop"))
	drop.tooltip_text = "Положить один предмет у ног героя"

func inspect_hero(id: int) -> void:
	inspected = id
	chosen_slot = Inventory.GEAR.size()
	refresh(heroes, current_tick, has_loot)

func cycle() -> void:
	if heroes.is_empty(): return
	var n := heroes.find_custom(func(h): return h.id == inspected)
	inspect_hero(heroes[(n + 1) % heroes.size()].id)

func choose_default_slot() -> void:
	for i in [3, 4, 5, 6, 0, 1, 2]:
		if not officer.kit[i].is_empty():
			chosen_slot = i
			return

func choose_slot(n: int) -> void:
	chosen_slot = n
	refresh(heroes, current_tick, has_loot)

func change_page() -> void:
	kit_open = not kit_open
	if kit_open: choose_default_slot()
	refresh(heroes, current_tick, has_loot)

func locate() -> void:
	locate_requested.emit(officer.pos)

func send_action(action: String) -> void:
	requested.emit(action, {})

func item_action(action: String) -> void:
	var stack: Dictionary = officer.kit[chosen_slot]
	if not stack.is_empty():
		requested.emit(action, {"slot": chosen_slot, "item": stack.item})
