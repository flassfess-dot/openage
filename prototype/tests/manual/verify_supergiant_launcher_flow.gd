extends SceneTree

var failures: Array[String] = []


func _initialize() -> void:
	var scene: PackedScene = load("res://launcher.tscn")
	var launcher = scene.instantiate()
	root.add_child(launcher)
	await process_frame

	launcher.screen_buttons["single_player"].pressed.emit()
	await process_frame
	launcher.screen_buttons["random_map"].pressed.emit()
	await process_frame

	var map_size: OptionButton = launcher.setting_controls["map_size_id"]
	var population: OptionButton = launcher.setting_controls["population_limit"]
	_assert_equal(map_size.get_item_metadata(map_size.selected), "supergiant", "supergiant map is selected")
	_assert_equal(population.get_item_metadata(population.selected), 500, "population limit 500 is selected")

	if "--compact" in OS.get_cmdline_user_args():
		launcher._select_metadata(map_size, "compact")
	launcher.start_button.pressed.emit()
	var loading_was_drawn := false
	var maximum_progress := 0.0
	var last_reported_bucket := -1
	var progress_id := 0
	var continuous_bar := true
	var fully_ready_at_100 := false
	var simulation_stopped := true
	var stages := {}
	var covered_frame := false
	var baseline: Image
	var graphical := DisplayServer.get_name() != "headless"
	var deadline := Time.get_ticks_msec() + 600000
	while Time.get_ticks_msec() < deadline and is_instance_valid(launcher):
		await process_frame
		if not is_instance_valid(launcher):
			break
		if launcher.current_screen == "loading" and launcher.generation_progress_bar != null:
			loading_was_drawn = true
			var bar: ProgressBar = launcher.generation_progress_bar
			if progress_id == 0: progress_id = bar.get_instance_id()
			continuous_bar = continuous_bar and bar.get_instance_id() == progress_id and bar.value >= maximum_progress
			maximum_progress = maxf(maximum_progress, bar.value)
			var stage: String = launcher.status_label.text.get_slice("  ·  ", 0)
			stages[stage] = true
			var game = root.get_node_or_null("RiseOfRomePrototype")
			if is_instance_valid(game):
				simulation_stopped = simulation_stopped and game.process_mode == Node.PROCESS_MODE_DISABLED and (game.game_controller == null or game.game_controller.tick_index == 0)
				if bar.value == 100.0: fully_ready_at_100 = not game.navigation_loading.is_loading()
			if graphical and (baseline == null or (is_instance_valid(game) and game.visible and not covered_frame)):
				await RenderingServer.frame_post_draw
				var image := root.get_texture().get_image()
				if baseline == null:
					baseline = image
				else:
					# The first real game frame is drawn behind the same opaque menu.
					for point in [Vector2i(16,16), Vector2i(image.get_width()-20,16), Vector2i(24,image.get_height()-24), Vector2i(image.get_width()-25,image.get_height()-25)]:
						_assert_equal(image.get_pixelv(point), baseline.get_pixelv(point), "launcher covers game frame at %s" % point)
					covered_frame = true
			var bucket := floori(maximum_progress / 10.0)
			if bucket > last_reported_bucket:
				last_reported_bucket = bucket
				print("Supergiant launcher generation: %d%%" % roundi(maximum_progress))

	_assert_true(loading_was_drawn, "loading screen is rendered before generation finishes")
	_assert_true(maximum_progress > 0.0, "loading screen receives generation progress")
	_assert_true(continuous_bar and fully_ready_at_100, "one monotonic progress bar reaches 100 only after preparation")
	_assert_true(stages.has("Подготовка первого кадра") and stages.has("Игра готова"), "bar includes the first world frame and completion")
	_assert_true(simulation_stopped, "new match waits for handover before taking input or simulating")
	if graphical: _assert_true(covered_frame, "first game frame was covered by the launcher")
	_assert_true(current_scene != null, "generated match becomes the current scene")
	if current_scene != null:
		_assert_true(not current_scene.navigation_loading.is_loading() and not current_scene.navigation_loading_label.visible, "game appears with terrain, environment and navigation ready")
		var play_deadline := Time.get_ticks_msec() + 30000
		while current_scene.game_controller.tick_index == 0 and Time.get_ticks_msec() < play_deadline:
			await process_frame
		_assert_true(current_scene.game_controller.tick_index > 0, "revealed match advances through ordinary play")

	_finish()


func _assert_true(value: bool, context: String) -> void:
	if not value:
		failures.append("%s: expected true" % context)


func _assert_equal(actual: Variant, expected: Variant, context: String) -> void:
	if actual != expected:
		failures.append("%s: expected %s, got %s" % [context, expected, actual])


func _finish() -> void:
	if failures.is_empty():
		print("Supergiant launcher flow passed")
		quit(0)
		return
	for failure in failures:
		push_error(failure)
	quit(1)
