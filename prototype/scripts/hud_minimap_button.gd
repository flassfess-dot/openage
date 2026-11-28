extends Button

enum Emblem { HEROES, IDLE, SCORES }
const ART := preload("res://assets/ui/hud/minimap-buttons.png")
const CELL := 32
const ROWS := {DRAW_NORMAL: 0, DRAW_HOVER: 1, DRAW_PRESSED: 2, DRAW_HOVER_PRESSED: 3, DRAW_DISABLED: 4}

var emblem: Emblem

func _init(symbol: Emblem = Emblem.HEROES, label_text := "", hint := "") -> void:
	emblem = symbol
	accessibility_name = label_text
	tooltip_text = hint
	focus_mode = Control.FOCUS_NONE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	var empty := StyleBoxEmpty.new()
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		add_theme_stylebox_override(state, empty)

func _draw() -> void:
	var source := Rect2(emblem * CELL, int(ROWS[get_draw_mode()]) * CELL, CELL, CELL)
	draw_texture_rect_region(ART, Rect2(Vector2.ZERO, size), source)

func _has_point(point: Vector2) -> bool:
	var radius := minf(size.x, size.y) * 0.5
	return point.distance_squared_to(size * 0.5) < radius * radius
