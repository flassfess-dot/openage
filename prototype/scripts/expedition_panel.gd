extends Control

signal hero_requested(id: int, carrier: int, position: Vector2)
signal locate_requested(position: Vector2)
signal action_requested(id: int, action: String, details: Dictionary)

const Console := preload("res://scripts/expedition_console.gd")
const Layout := preload("res://scripts/interface_layout.gd")
const MinimapButton := preload("res://scripts/hud_minimap_button.gd")

var toggle := MinimapButton.new(MinimapButton.Emblem.HEROES, "Герои", "Герои и снаряжение · F2 выбирает следующего героя")
var menu := Console.new()
var roster: Array = []
# The unit selected on the battlefield is independent of the portrait inspected in the console.
var hero: Dictionary = {}
var loot: Array = []
var current_tick := 0
var last_focused := -1
var hud

func configure(controls, top_bar) -> void:
	hud = controls
	name = "ExpeditionPanel"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(toggle)
	toggle.toggle_mode = true
	toggle.toggled.connect(set_menu_open)
	add_child(menu)
	menu.configure(controls, top_bar)
	menu.requested.connect(_menu_order)
	menu.locate_requested.connect(func(pos: Vector2):
		set_menu_open(false)
		locate_requested.emit(pos))
	hud.resized.connect(layout_controls)
	layout_controls()
	hide()

func layout_controls() -> void:
	var layout := Layout.for_viewport(hud.size)
	var dock: Rect2 = layout.minimap_buttons.heroes
	toggle.position = dock.position
	toggle.size = dock.size
	menu.set_layout(layout)

func refresh(state: Dictionary, selected: Array[int], tick: int, blocked: bool) -> void:
	if blocked or not state.get("field_service_enabled", false):
		if visible:
			set_menu_open(false)
			hide()
		hero = {}
		roster = []
		loot = []
		return
	current_tick = tick
	roster = []
	hero = {}
	for row: Dictionary in state.get("service_heroes", []):
		if row.team != state.team: continue
		roster.append(row)
		if selected.size() == 1 and row.id == selected[0] and row.carrier < 0:
			hero = row
	loot = state.get("service_loot", [])
	show()
	if menu.visible: menu.refresh(roster, tick, not loot.is_empty())

func find_hero(id: int) -> Dictionary:
	for row: Dictionary in roster:
		if row.id == id: return row
	return {}

func set_menu_open(open: bool) -> void:
	toggle.set_pressed_no_signal(open)
	if open:
		menu.open(roster, current_tick, not loot.is_empty(), int(hero.get("id", -1)))
	else:
		menu.close()

func cycle_hero() -> void:
	if roster.is_empty(): return
	if menu.visible:
		menu.cycle()
		return
	var index := roster.find_custom(func(row): return row.id == hero.get("id", last_focused))
	var next: Dictionary = roster[(index + 1) % roster.size()]
	last_focused = next.id
	hero_requested.emit(next.id, next.carrier, next.pos)

func handle_shortcut(key: Key) -> bool:
	if key == KEY_F2:
		cycle_hero()
		return true
	if key == KEY_ESCAPE and menu.visible:
		if menu.kit_open: menu.change_page()
		else: set_menu_open(false)
		return true
	var subject: Dictionary = menu.officer if menu.visible else hero
	if subject.is_empty(): return false
	match key:
		KEY_J:
			if not menu.visible: set_menu_open(true)
			menu.change_page()
		KEY_E: _order(subject, "ability")
		KEY_C: _order(subject, "balm")
		KEY_F: _order(subject, "pickup")
		_: return false
	return true

func _menu_order(action: String, details: Dictionary) -> void:
	_order(menu.officer, action, details)

func _order(subject: Dictionary, action: String, details: Dictionary = {}) -> void:
	if subject.is_empty() or subject.carrier >= 0: return
	if action == "pickup":
		var nearest := -1
		var distance := INF
		for pile: Dictionary in loot:
			var d := Vector2(subject.pos).distance_squared_to(pile.pos)
			if d < distance or (d == distance and pile.id < nearest):
				distance = d
				nearest = pile.id
		if nearest < 0: return
		details = {"pile": nearest}
	action_requested.emit(subject.id, action, details)
