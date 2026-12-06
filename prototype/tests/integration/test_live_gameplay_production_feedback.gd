extends SceneTree
const Ready := preload("res://tests/support/match_ready.gd")
const MATCH_PATH := "res://tests/fixtures/e3_save_state_matrix_match.json"
var failures: Array[String] = []

func create_game() -> Node:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var scene: PackedScene = load("res://main.tscn")
	var game = scene.instantiate()
	game.match_path = MATCH_PATH
	viewport.add_child(game)
	if not await Ready.wait_for_ready(self, game):
		failures.append("fixture navigation loading did not finish")
	game.set_process(false)
	game.sync_world_state()
	return game

func advance_tick(game) -> void:
	game.game_controller.advance_frame(game.game_controller.FIXED_STEP_SECONDS, 1, 2)
	game.sync_world_state()
	game.process_presentation_events()

func _initialize() -> void:
	var game = await create_game()
	if not failures.is_empty():
		game.free()
		finish("Live gameplay fixture")
		return
	verify_training_hotkey(game)
	var producer: Dictionary = {}
	var technology := -1
	for building in game.simulation_world.get_buildings():
		if int(building.get("team", 0)) != 1: continue
		for option in game.simulation_world.get_research_options(int(building["id"]), 1):
			if bool(option.get("accepted", false)):
				producer = building
				technology = int(option["technology_id"])
				break
		if technology >= 0: break
	check(technology >= 0, "fixture provides an enabled research")
	if technology >= 0:
		var producer_ids: Array[int] = [int(producer["id"])]
		game.player_control_state.replace_or_add(producer_ids, false)
		game.sync_world_state()
		game.command_marker_presentation.reset()
		game.resource_feedback_time = 0.0
		game.hud_controls.research_requested.emit(technology, int(producer["id"]))
		var record: Dictionary = game.game_controller.replay_recorder.command_records[-1]
		check(record["type"] == "research", "HUD emits an ordinary research command")
		check(game.command_feedback_router.pending[int(record["sequence_id"])]["marker"] == null, "research gesture registers no world marker")
		advance_tick(game)
		check(bool(game.game_controller.get_command_result(int(record["sequence_id"])).get("accepted", false)), "research is accepted authoritatively")
		check(producer["production_queue"].any(func(order): return int(order.get("technology_id", -1)) == technology), "research enters the producer queue")
		check(game.command_marker_presentation.snapshot().is_empty(), "accepted research does not show red arrows")
		check(game.resource_feedback_time == 0.0, "research does not flash a target selection")
		await verify_notices(game)
		# Guard the presentation boundary too, even if another UI caller supplies a marker.
		game.command_marker_presentation.reset()
		game.cancel_production_from_hud(int(producer["id"]), 0)
		var cancel: Dictionary = game.game_controller.replay_recorder.command_records[-1]
		game.command_feedback_router.pending[int(cancel["sequence_id"])]["marker"] = producer["pos"]
		advance_tick(game)
		check(bool(game.game_controller.get_command_result(int(cancel["sequence_id"])).get("accepted", false)), "cancelled research uses the public command boundary")
		check(game.command_marker_presentation.snapshot().is_empty(), "quiet queue commands suppress accidental positional markers")
	game.free()
	finish("Live gameplay production feedback")

func verify_training_hotkey(game) -> void:
	var center: Dictionary = game.simulation_world.get_buildings().filter(func(building): return building.team == 1 and building.kind == "town_center").front()
	game.simulation_world.set_resource_amount(1, 0, 1000)
	var ids: Array[int] = [center.id]
	game.player_control_state.replace_or_add(ids, false)
	game.sync_world_state()
	game.refresh_hud_model()
	var key := InputEventKey.new()
	key.keycode = KEY_T
	key.pressed = true
	game._unhandled_input(key)
	advance_tick(game)
	check(center.production_queue.any(func(order): return order.get("kind") == "villager"), "T at the selected Town Center actually queues a Villager")
	if not center.production_queue.is_empty():
		game.cancel_production_from_hud(center.id, center.production_queue.size() - 1)
		advance_tick(game)


func verify_notices(game) -> void:
	var viewport: SubViewport = game.get_viewport()
	var indicator = game.save_progress_indicator
	var hud = game.hud_controls
	game.refresh_hud_model()
	game.game_message = "Исследование добавлено в очередь"
	game.message_time = 3.0
	hud.score_button.button_pressed = true
	for width in [1280, 800, 640, 360]:
		viewport.size = Vector2i(width, 720)
		game.center_initial_view(false)
		indicator.set_save_progress({"kind":"auto", "stage":"writing", "completed":42, "total":100})
		await process_frame
		var layout: Dictionary = hud.current_layout
		var save_rect: Rect2 = indicator.get_global_rect()
		var queue_icon: Button = hud.status_panel.global_buttons[0]
		check(queue_icon.is_visible_in_tree(), "global research icon is visible")
		check(layout["notice_strip"].encloses(save_rect), "save fits status strip at %d" % width)
		check(not layout["command_notice"].intersects(save_rect), "messages and save are separate at %d" % width)
		for control in [queue_icon, hud.score_panel]:
			check(not control.get_global_rect().intersects(save_rect), "save leaves visible HUD controls clear at %d" % width)
		if width == 1280 and "--capture-notices" in OS.get_cmdline_user_args():
			game.queue_redraw()
			await RenderingServer.frame_post_draw
			var dir := ProjectSettings.globalize_path("res://qa/hud-notices")
			DirAccess.make_dir_recursive_absolute(dir)
			check(viewport.get_texture().get_image().save_png(dir.path_join("research-and-autosave.png")) == OK, "capture simultaneous notices")
	game.hud_modal_overlay.show_menu()
	await process_frame
	check(indicator.get_parent() == game.hud_modal_overlay.save_progress_host and indicator._details.visible, "menu shows detailed progress")
	game.hud_modal_overlay.close()
	await process_frame
	check(indicator.get_parent() == game and indicator._compact.visible, "return to match restores compact status")
	indicator.set_save_progress({})

func finish(label: String) -> void:
	if failures.is_empty():
		print(label + " passed")
		quit(0)
		return
	for failure in failures: push_error(failure)
	quit(1)

func check(value: bool, context: String) -> void:
	if not value: failures.append(context)
