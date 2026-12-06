extends SceneTree

const InputAdapter := preload("res://scripts/input_adapter.gd")
const PointerController := preload("res://scripts/pointer_controller.gd")

var failures: Array[String] = []


func _initialize() -> void:
	test_pointer_actions()
	test_double_click_and_middle_pan()
	test_keyboard_actions()
	test_outside_world_cancels_gesture()
	test_edge_scroll_direction()

	if failures.is_empty():
		print("I3-002 input adapter tests passed")
		quit(0)
		return
	for failure in failures:
		push_error(failure)
	quit(1)


func test_pointer_actions() -> void:
	var adapter = InputAdapter.new()
	var left_down := mouse_button(MOUSE_BUTTON_LEFT, true, Vector2(10, 10))
	assert_equal(adapter.translate(left_down)[0]["type"], "selection_started", "left press begins selection")
	var motion := InputEventMouseMotion.new()
	motion.position = Vector2(40, 30)
	adapter.translate(motion)
	assert_equal(adapter.selection_gesture()["is_box"], true, "motion exposes box preview")
	var selection := adapter.translate(mouse_button(MOUSE_BUTTON_LEFT, false, Vector2(40, 30)))[0]
	assert_equal(selection["type"], "selection_committed", "left release commits selection")
	assert_equal(selection["mode"], "select_box", "drag preserves semantic selection mode")

	adapter.translate(mouse_button(MOUSE_BUTTON_RIGHT, true, Vector2(70, 80)))
	motion.position = Vector2(100, 80)
	adapter.translate(motion)
	assert_true(not adapter.formation_gesture().is_empty(), "right drag exposes formation preview")
	var context := adapter.translate(mouse_button(MOUSE_BUTTON_RIGHT, false, Vector2(110, 80)))[0]
	assert_equal(context["type"], "context_committed", "right release commits context action")
	assert_equal(context["direction_end"], Vector2(110, 80), "direction endpoint retained")
	adapter.translate(mouse_button(MOUSE_BUTTON_RIGHT, true, Vector2(40, 40)))
	var shift_release := mouse_button(MOUSE_BUTTON_RIGHT, false, Vector2(40, 40))
	shift_release.shift_pressed = true
	assert_true(bool(adapter.translate(shift_release)[0].get("queue_order", false)), "Shift-right-click carries the deferred order policy")

	for use_shift in [true, false]:
		adapter.translate(mouse_button(MOUSE_BUTTON_LEFT, true, Vector2(40, 40)))
		var build_release := mouse_button(MOUSE_BUTTON_LEFT, false, Vector2(40, 40))
		build_release.shift_pressed = use_shift
		build_release.ctrl_pressed = not use_shift
		var placement: Dictionary = adapter.translate(build_release)[0]
		assert_equal(bool(placement.get("queue_order", false)), use_shift, "original Shift-left-click repeats construction; Ctrl does not")

	var zoom := adapter.translate(mouse_button(MOUSE_BUTTON_WHEEL_UP, true, Vector2(30, 40)))[0]
	assert_equal(zoom, {"type": "zoom", "position": Vector2(30, 40), "steps": 1}, "wheel maps to zoom intent")


func test_keyboard_actions() -> void:
	var adapter = InputAdapter.new()
	var formation := adapter.translate(key_event(KEY_F8))[0]
	assert_equal(formation, {"type": "set_formation", "formation": "WEDGE"}, "formation key is device mapping only")
	assert_equal(adapter.translate(key_event(KEY_F10)), [{"type": "open_game_menu"}], "F10 opens the game menu")
	assert_equal(adapter.translate(key_event(KEY_ESCAPE)), [{"type": "open_game_menu"}], "Escape opens the menu instead of quitting")
	assert_equal(adapter.translate(key_event(KEY_F1)), [{"type": "open_help"}], "F1 opens in-game help")
	var split := key_event(KEY_F9)
	split.shift_pressed = true
	assert_equal(adapter.translate(split), [{"type": "set_formation", "formation": "FLANK"}], "Shift+F9 retains split formation")
	var calibration := key_event(KEY_F10)
	calibration.ctrl_pressed = true
	assert_equal(adapter.translate(calibration), [{"type": "open_calibration"}], "Ctrl+F10 opens calibration without changing formation")
	var group_event := key_event(KEY_4)
	group_event.ctrl_pressed = true
	var group := adapter.translate(group_event)[0]
	assert_equal(group, {"type": "control_group", "number": 4, "assign": true, "additive": false}, "control group modifiers retained")
	var resign_event := key_event(KEY_R)
	resign_event.shift_pressed = true
	assert_equal(adapter.translate(resign_event), [], "Shift+R cannot accidentally resign")
	assert_equal(adapter.translate(key_event(KEY_R)), [], "R without repair context cannot reset the match")
	assert_equal(adapter.translate(key_event(KEY_DELETE))[0], {"type": "delete_context"}, "Delete defers Martyrdom-versus-deletion routing to current simulation state")
	assert_equal(adapter.translate(key_event(KEY_U))[0].get("type"), "unload", "U maps to the replayable unload intent")
	var shift_unload := key_event(KEY_U)
	shift_unload.shift_pressed = true
	assert_true(bool(adapter.translate(shift_unload)[0].get("queue_order", false)), "Shift+U can defer unloading")
	assert_equal(adapter.translate(key_event(KEY_Q))[0], {"type": "attack_move_mode"}, "Q enters attack-move targeting")
	assert_equal(adapter.translate(key_event(KEY_G))[0], {"type": "attack_ground_mode"}, "G enters ground-attack targeting")
	assert_equal(adapter.translate(key_event(KEY_X))[0], {"type": "stop"}, "X maps to the replayable stop intent")
	assert_equal(adapter.translate(key_event(KEY_H))[0], {"type": "hold"}, "H maps to hold-position intent")
	assert_equal(adapter.translate(key_event(KEY_V))[0], {"type": "cycle_stance"}, "V cycles the selected stance")
	for key in [KEY_T, KEY_Z, KEY_Y, KEY_K, KEY_L, KEY_N]:
		assert_equal(adapter.translate(key_event(key))[0], {"type": "train_shortcut", "hotkey": OS.get_keycode_string(key)}, "training keys address the selected building")
	var localized := key_event(KEY_UNKNOWN)
	localized.physical_keycode = KEY_T
	assert_equal(adapter.translate(localized)[0].get("hotkey"), "T", "training uses the same physical key on another layout")
	localized.ctrl_pressed = true
	assert_true(adapter.translate(localized).is_empty(), "modified keys do not order training")
	assert_equal(adapter.translate(key_event(KEY_F11))[0], {"type": "toggle_status_indicators"}, "F11 toggles compact indicators")
	assert_equal(adapter.translate(key_event(KEY_HOME))[0], {"type": "next_sound_cue"}, "Home cycles known positional alerts")


func test_double_click_and_middle_pan() -> void:
	var adapter = InputAdapter.new()
	var second_press := mouse_button(MOUSE_BUTTON_LEFT, true, Vector2(30, 30))
	second_press.double_click = true
	adapter.translate(second_press)
	var selection := adapter.translate(mouse_button(MOUSE_BUTTON_LEFT, false, Vector2(30, 30)))[0]
	assert_equal(selection["mode"], "select_double_click", "second click retains double-click selection intent")
	adapter.translate(mouse_button(MOUSE_BUTTON_LEFT, true, Vector2(30, 30)))
	selection = adapter.translate(mouse_button(MOUSE_BUTTON_LEFT, false, Vector2(30, 30)))[0]
	assert_equal(selection["mode"], "select_click", "double-click intent does not leak to a later click")
	adapter.translate(mouse_button(MOUSE_BUTTON_MIDDLE, true, Vector2(20, 20)))
	var motion := InputEventMouseMotion.new()
	motion.position = Vector2(45, 30)
	assert_equal(adapter.translate(motion)[0]["pan_delta"], Vector2(25, 10), "middle-button panning remains active")
	adapter.translate(mouse_button(MOUSE_BUTTON_MIDDLE, false, Vector2(45, 30)))


func test_outside_world_cancels_gesture() -> void:
	var adapter = InputAdapter.new()
	adapter.translate(mouse_button(MOUSE_BUTTON_LEFT, true, Vector2(10, 10)))
	var outside := adapter.translate(mouse_button(MOUSE_BUTTON_RIGHT, true, Vector2(2, 2)), false)
	assert_equal(outside[0]["type"], "consume_outside_world", "HUD press is consumed")
	assert_true(adapter.selection_gesture().is_empty(), "HUD press cancels pending world gesture")


func test_edge_scroll_direction() -> void:
	var viewport := Vector2(1280, 752)
	assert_equal(PointerController.edge_scroll_direction(Vector2(0, 400), viewport), Vector2.RIGHT, "left edge moves the world right")
	assert_equal(PointerController.edge_scroll_direction(Vector2(1279, 400), viewport), Vector2.LEFT, "right edge moves the world left")
	assert_equal(PointerController.edge_scroll_direction(Vector2(600, 0), viewport), Vector2.DOWN, "top edge moves the world down")
	assert_equal(PointerController.edge_scroll_direction(Vector2(600, 751), viewport), Vector2.UP, "bottom edge moves the world up")
	assert_equal(PointerController.edge_scroll_direction(Vector2(600, 300), viewport), Vector2.ZERO, "central pointer leaves the camera still")
	assert_equal(PointerController.edge_scroll_direction(Vector2(-1, 300), viewport), Vector2.ZERO, "pointer outside the window cannot scroll")
	assert_equal(PointerController.edge_scroll_direction(Vector2(600, 32), viewport), Vector2.ZERO, "HUD boundary inside window cannot scroll")
	assert_equal(PointerController.edge_scroll_direction(Vector2(600, 623), viewport), Vector2.ZERO, "world/HUD boundary cannot scroll")
	assert_equal(PointerController.edge_scroll_direction(Vector2(600, 751), viewport), Vector2.UP, "bottom window edge scrolls even over HUD")
	assert_equal(PointerController.edge_scroll_direction(Vector2(0, 12), viewport), Vector2(1,1), "window corner scrolls diagonally over top bar")
	var window := Rect2(200, 100, 1280, 752)
	assert_equal(PointerController.window_edge_scroll_direction(Vector2(800, 851), window), Vector2.UP, "screen coordinates use the whole window bottom")
	assert_equal(PointerController.window_edge_scroll_direction(Vector2(800, 723), window), Vector2.ZERO, "inner viewport bottom cannot become a window edge")
	assert_equal(PointerController.window_edge_scroll_direction(Vector2(199, 400), window), Vector2.ZERO, "pointer outside the moved window cannot scroll")



func mouse_button(button: MouseButton, pressed: bool, position: Vector2) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	event.position = position
	return event


func key_event(keycode: Key) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.pressed = true
	return event


func assert_equal(actual: Variant, expected: Variant, context: String) -> void:
	if actual != expected:
		failures.append("%s: expected %s, got %s" % [context, expected, actual])


func assert_true(value: bool, context: String) -> void:
	if not value:
		failures.append("%s: expected true" % context)
