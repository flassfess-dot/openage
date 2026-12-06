class_name RoRSimulationVisibilitySystem
extends RefCounted

const FogOfWar := preload("res://scripts/fog_of_war.gd")
const MOVEMENT_REFRESH_BUCKETS := 4

var fog: FogOfWar
var units_provider: Callable
var buildings_provider: Callable
var movement_refresh_bucket := 0
var world_ref: WeakRef
var source_cursor := -1
var source_epoch := -1
var pending_motion: Dictionary = {}


func _init(world_size: Vector2i, source_units: Callable = Callable(), source_buildings: Callable = Callable()) -> void:
	fog = FogOfWar.new(world_size)
	units_provider = source_units
	buildings_provider = source_buildings


func configure_source(world) -> void:
	if world_ref == null or world_ref.get_ref() != world:
		world_ref = weakref(world)
		source_cursor = -1
		source_epoch = -1
		pending_motion.clear()

# Rebase journal cursors after checkpoint replacement. Cached source positions
# preserve deferred motion; a full refresh here would advance fog early.
func restore_source_tracking(world) -> void:
	world_ref = weakref(world)
	world.entity_changes.flush()
	source_cursor = world.entity_changes.revision
	source_epoch = world.entity_changes.epoch
	pending_motion.clear()
	var inactive_foundations: Array = []
	for key in fog.vision_sources:
		var entity: Dictionary = fog.vision_sources[key].get("entity", {})
		if String(entity.get("state", "complete")) == "foundation":
			inactive_foundations.append(key)
			continue
		if int(key) & 1: continue
		var source: Dictionary = fog.vision_sources[key]
		var unit: Variant = world.find_unit(int(key) >> 1)
		if unit != null and not Vector2(source["center"]).is_equal_approx(Vector2(unit["pos"])):
			pending_motion[int(unit["id"])] = true
	# Older checkpoints may retain the erroneous foundation source. Remove its
	# current sight without undoing durable exploration or advancing unit motion.
	if not inactive_foundations.is_empty(): fog.apply_entity_changes([], [], inactive_foundations)
	var restored_objectives: Array = []
	for entity: Dictionary in world.victory_objectives:
		if _objective_emits_vision(entity) and not fog.vision_sources.has((int(entity.id) << 1) | 1):
			restored_objectives.append(entity)
	if not restored_objectives.is_empty():
		fog.apply_entity_changes([], restored_objectives, [])


func _objective_emits_vision(entity: Dictionary) -> bool:
	return entity.get("active", true) and entity.get("completed", true) and FogOfWar.can_emit_vision(entity)


func advance(context: Dictionary = {}) -> void:
	var probe: Variant = fog.performance_probe
	var phase_started := Time.get_ticks_usec() if probe != null else 0
	fog.advance_transient_visibility(float(context.get("delta", 0.0)))
	var world: Variant = world_ref.get_ref() if world_ref != null else null
	if world == null:
		fog.update(units_provider.call() if units_provider.is_valid() else [], buildings_provider.call() if buildings_provider.is_valid() else [])
		return
	var journal = world.entity_changes
	var delta: Dictionary = journal.read_changes_since(source_cursor if source_epoch == journal.epoch else -1)
	if probe != null:
		probe.observe_microseconds("simulation.fog.delta.journal", Time.get_ticks_usec() - phase_started)
		phase_started = Time.get_ticks_usec()
	var full_refresh := bool(context.get("force", false)) or bool(delta["full"]) or fog.visibility_topology_dirty
	if full_refresh:
		if probe != null: probe.increment("fog.source_refresh.full")
		pending_motion.clear()
		var objectives: Array = world.victory_objectives.filter(_objective_emits_vision)
		var buildings: Array = world.get_buildings()
		fog.update(world.get_units(), buildings if objectives.is_empty() else buildings + objectives, 1, 0)
	elif fog.uses_native_source_journal():
		if probe != null: probe.increment("fog.source_refresh.delta")
		fog.apply_source_journal(delta, world.units_by_id, world.buildings_by_id, pending_motion, MOVEMENT_REFRESH_BUCKETS, movement_refresh_bucket)
	else:
		if probe != null: probe.increment("fog.source_refresh.delta")
		var changed: Dictionary = {}
		for id in delta["ids"]:
			var mask := int(delta["masks"][id])
			# Lifecycle, ownership and capability/life changes are immediate.
			# Sprite facing, elevation and desired velocity also mark APPEARANCE,
			# but do not change sight. Let their POSITION event use the motion lane.
			# Capability replacement and technology mutations publish COMBAT.
			if mask & (1 | 8 | 128): changed[id] = true
			elif mask & 2: pending_motion[id] = true
		for id in pending_motion.keys():
			if posmod(int(id), MOVEMENT_REFRESH_BUCKETS) == movement_refresh_bucket:
				changed[id] = true
				pending_motion.erase(id)
		var units: Array = []
		var buildings: Array = []
		var removed: Array = []
		var ids: Array = changed.keys()
		ids.sort()
		for id in ids:
			var row: Variant = world.find_unit(int(id))
			var category := 0
			if row == null:
				row = world.find_building(int(id))
				category = 1
			if row == null:
				removed.append(int(id) << 1)
				removed.append((int(id) << 1) | 1)
				continue
			if not FogOfWar.can_emit_vision(row):
				removed.append((int(id) << 1) | category)
			elif category == 0: units.append(row)
			else: buildings.append(row)
		if probe != null: probe.observe_microseconds("simulation.fog.delta.roster", Time.get_ticks_usec() - phase_started)
		fog.apply_entity_changes(units, buildings, removed)
	# Stationary victory objects use the structure source key but live outside
	# the structure roster used by the native and script journals.
	if not full_refresh and not delta["ids"].is_empty():
		var objectives: Array = []
		var retired: Array = []
		for entity: Dictionary in world.victory_objectives:
			if not entity.has("components") or not delta["masks"].has(entity.id):
				continue
			if _objective_emits_vision(entity):
				objectives.append(entity)
			else:
				retired.append((int(entity.id) << 1) | 1)
		if not objectives.is_empty() or not retired.is_empty():
			fog.apply_entity_changes([], objectives, retired)
	source_cursor = int(delta["revision"])
	source_epoch = int(journal.epoch)
	movement_refresh_bucket = posmod(movement_refresh_bucket + 1, MOVEMENT_REFRESH_BUCKETS)


func set_performance_probe(probe: Variant) -> void:
	fog.set_performance_probe(probe)


func set_native_enabled(enabled: bool) -> void:
	fog.set_native_enabled(enabled)


func uses_native_kernel() -> bool:
	return fog.uses_native_kernel()


func reset() -> void:
	fog.reset()
	source_cursor = -1
	source_epoch = -1
	pending_motion.clear()
	movement_refresh_bucket = 0


func set_alliance(first_team: int, second_team: int, allied: bool = true) -> void:
	fog.set_alliance(first_team, second_team, allied)


func set_relation(observer_team: int, source_team: int, allied: bool = true) -> void:
	fog.set_relation(observer_team, source_team, allied)


func set_shared_vision(observer_team: int, source_team: int, enabled: bool) -> void:
	fog.set_shared_vision(observer_team, source_team, enabled)


func state_at_world(team: int, position: Vector2) -> int:
	return fog.state_at_world(team, position)


func state_name(state: int) -> String:
	return fog.state_name(state)


func is_entity_visible(team: int, entity: Dictionary, allow_explored_static: bool = false) -> bool:
	# Gaia has no player-owned fog buffer. Its autonomous actors acquire targets
	# through their own perception systems, so a target already admitted by that
	# system must not be cancelled by a nonexistent team-0 visibility map.
	if team <= 0:
		return true
	var owner := int(entity.get("team", 0))
	if owner == team:
		return true
	var state := state_at_world(team, Vector2(entity.get("pos", Vector2.ZERO)))
	return state == FogOfWar.VISIBLE or (allow_explored_static and state == FogOfWar.EXPLORED)


func get_fog() -> FogOfWar:
	return fog
