class_name RoRGameCheckpoint
extends RefCounted

const EntityComponents := preload("res://scripts/entity_components.gd")
const Economy := preload("res://scripts/simulation_economy_system.gd")
const Snapshot := preload("res://scripts/simulation_snapshot.gd")
const Replay := preload("res://scripts/replay_system.gd")
const Formation := preload("res://scripts/formation_group.gd")
const KnowledgeGrid := preload("res://scripts/navigation_knowledge_grid.gd")
const Pathfinder := preload("res://scripts/pathfinder.gd")
const RiverSurface := preload("res://scripts/random_map_river_surface.gd")
const VERSION := 4
# A generated 400x400 forest already needs about 370 MiB before compression.
# Keep a finite bound with room for supported dense maps and a developed match.
const MAX_BYTES := 1_073_741_824
# Durable state is explicit. Catalogs, projections, spatial indices and native
# objects are reconstructed rather than serialized as implementation objects.
const WORLD_FIELDS := ["map_size", "map_terrain_ids", "map_reserved_foundation_cells", "forest_resource_counts", "terrain_revision", "units", "resource_nodes", "buildings", "static_obstructions", "civilization_by_team", "full_tech_tree_enabled", "resource_approach_slots", "building_approach_slots", "last_build_failure", "victory_objectives", "score_by_team", "conquest_counts_by_team", "conquest_tracked_by_id", "unit_removal_pending", "building_removal_pending", "kills", "battle_over", "battle_message", "simulation_seed"]
const LIST_INDICES := ["capturable_units", "dying_units", "dying_buildings", "decaying_resource_nodes", "falling_resource_nodes", "capturable_victory_objectives"]
const GRID_FIELDS := ["size", "terrain_cells", "terrain_ids", "occupied_cells", "elevation_cells", "slope_cells", "revision", "surface_revision", "_change_log"]
const FOG_FIELDS := ["map_size", "states_by_player", "personally_explored_by_player", "visible_counts_by_player", "revisions_by_player", "exploration_revisions_by_player", "newly_explored_cells_by_player", "newly_visible_cells_by_player", "allies_by_player", "shared_vision_by_player", "visibility_topology_dirty", "revision", "source_scan_generation", "path_dirty_by_player"]
const SYSTEM_FIELDS := {
	"gate_system": ["gate_ids", "policy_revision"],
	"economy_system": ["resource_stockpiles_by_team", "resource_ledger_by_team", "population_by_team", "population_points_by_team", "population_reserved_by_team", "population_cap_by_team", "population_limit_by_team", "population_housing_by_team", "population_housing_enabled_by_team"],
	"production_system": ["next_order_id", "last_production_failure", "last_research_failure", "last_research_message", "last_completed_research_id", "active_building_ids", "building_order_by_id", "next_building_order"],
	"combat_system": ["projectiles", "resolved_projectiles"],
	"technology_system": ["team_states", "revision_by_team"],
	"player_registry": ["players", "relations"],
	"ai_distress_system": ["next_sequence", "signals_by_target_id", "team_intents"],
	"transport_system": ["embarked_units", "last_failure"],
	"trade_system": ["trade_goods_by_team", "pool_policies_by_team", "last_failure"],
	"victory_system": ["rules", "allied_victory_enabled", "elapsed_seconds", "hold_seconds", "objective_summary", "tracked_objectives", "result"],
	"scenario_system": ["definition", "condition_states", "group_states", "result"],
	"visibility_system": ["movement_refresh_bucket"],
	"destination_reservations": ["reservations"],
	"terrain_elevation": ["vertex_levels", "river_shape"],
}

static func _capture_fields(owner, fields: Array, detached: bool = true) -> Dictionary:
	var result := {}
	for field in fields: result[field] = owner.get(field)
	if owner is Economy:
		result["farm_reseed_queues_by_team"] = owner.farm_reseed_queues_by_team
	return result.duplicate(true) if detached else result

static func _restore_fields(owner, values: Dictionary, fields: Array) -> void:
	if owner is Economy:
		owner.farm_reseed_queues_by_team = values.get("farm_reseed_queues_by_team", {}).duplicate(true)
	for field in fields:
		if field == "river_shape" and not values.has(field):
			owner.set(field, {})
			continue
		var current: Variant = owner.get(field)
		if current is Array and current.is_typed():
			current.assign(values[field])
		else:
			owner.set(field, values[field])

static func _entity_ids(source: Array) -> Array:
	var result := []
	for entity in source: result.append(int(entity["id"]))
	return result

static func _entity_refs(ids: Array, entities: Dictionary) -> Array:
	var result := []
	for id in ids:
		if entities.has(id): result.append(entities[id])
	return result

static func _capture_runtime(world, controller) -> Dictionary:
	# Wildlife has historical wake/bucket state that affects behavior. Activity,
	# combat and spatial indices are reconstructed from current source facts.
	var wildlife = controller.wildlife_behavior
	var animals := _capture_fields(wildlife, ["cached_unit_count", "cached_roster_tick", "cached_world_roster_revision"])
	animals["roster"] = _entity_ids(wildlife.cached_wildlife)
	animals["due"] = []
	for bucket in wildlife.cached_due_wildlife: animals["due"].append(_entity_ids(bucket))
	return {"open_movement_envelopes": world.open_movement_envelopes_by_id.duplicate(true), "wildlife": animals, "roster_revision": world.combat_roster_revision}

static func _restore_runtime(runtime: Dictionary, world, controller, entities: Dictionary) -> void:
	world.open_movement_envelopes_by_id = runtime["open_movement_envelopes"].duplicate(true)
	world.combat_roster_revision = int(runtime["roster_revision"])
	world.unit_activity_registry.synchronize(world)
	controller.combat_awareness.reset()
	var saved: Dictionary = runtime["wildlife"]
	var wildlife = controller.wildlife_behavior
	_restore_fields(wildlife, saved, ["cached_unit_count", "cached_roster_tick", "cached_world_roster_revision"])
	wildlife.cached_wildlife = _entity_refs(saved["roster"], entities)
	wildlife.cached_due_wildlife.clear()
	for bucket in saved["due"]: wildlife.cached_due_wildlife.append(_entity_refs(bucket, entities))

# detached=false is a temporary read view: the caller must exclusively own
# the frozen world until synchronous encoding finishes. Async/manual snapshots
# retain the default detached copies.
static func capture(world, controller, definition: Dictionary, map: Dictionary, detached: bool = true) -> Dictionary:
	var systems := {}
	for name in SYSTEM_FIELDS: systems[name] = _capture_fields(world.get(name), SYSTEM_FIELDS[name], detached)
	var indices := {}
	for name in LIST_INDICES:
		indices[name] = []
		for entity in world.get(name): indices[name].append(int(entity["id"]))
	var fog := _capture_fields(world.fog_of_war, FOG_FIELDS, detached)
	fog["transient_visible_by_player"] = world.fog_of_war.transient_visible_by_player.duplicate(true) if detached else world.fog_of_war.transient_visible_by_player
	fog["sources"] = {}
	for key in world.fog_of_war.vision_sources:
		var source: Dictionary = world.fog_of_war.vision_sources[key].duplicate(false)
		source["entity_id"] = int(source.get("entity", {}).get("id", -1))
		source.erase("entity")
		fog["sources"][key] = source.duplicate(true) if detached else source
	var knowledge := {}
	for team in world.movement_system.knowledge.entries:
		var entry: Dictionary = world.movement_system.knowledge.entries[team]
		var grid := _capture_fields(entry["grid"], GRID_FIELDS, detached)
		grid["learned"] = entry["grid"].learned.duplicate() if detached else entry["grid"].learned
		knowledge[team] = {"grid": grid, "source_revision": entry["source_revision"], "fog_revision": entry.get("fog_revision", -1), "gate_revision": entry.get("gate_revision", -1)}
	var world_state := _capture_fields(world, WORLD_FIELDS, detached)
	world_state["military_research_version"] = 1
	world_state["unit_master_version"] = 1
	if world.field_service_enabled:
		world_state["field_service_enabled"] = true
		var field: Dictionary = world.expedition_field.capture()
		if not field.is_empty(): world_state["expedition_field"] = field
	if not detached: world_state["units"] = world.units.duplicate(false)
	for index in range(world_state["units"].size()):
		var unit: Dictionary = world_state["units"][index]
		if not unit.has("_formation_path_cache") and not unit.has("formation_steering_target"): continue
		if not detached:
			unit = unit.duplicate(false)
			world_state["units"][index] = unit
		unit.erase("_formation_path_cache")
		unit.erase("formation_steering_target")
	var buildings: Dictionary = world.last_known_buildings_by_player
	var memory := {"buildings":buildings.duplicate(true) if detached else buildings, "resources":world.known_resource_memory_state(detached)}
	return {"version": VERSION, "match_statistics": world.match_statistics.state(), "runtime": _capture_runtime(world, controller), "observation_memory": memory, "match_definition": definition.duplicate(true), "map_definition": map.duplicate(true) if detached else map, "world": world_state, "systems": systems, "indices": indices, "fog": fog, "grid": _capture_fields(world.navigation_grid, GRID_FIELDS, detached), "knowledge": knowledge, "controller": Snapshot._controller_state(controller), "rng_state": world.simulation_rng.state, "next_entity_id": world.entity_id_sequence.peek(), "next_path_request": world.navigation_service.next_request_id, "event_sequence": controller.event_stream.latest_sequence(), "wildlife_homes": controller.wildlife_behavior.coastal_homes.duplicate(true) if detached else controller.wildlife_behavior.coastal_homes}

static func _digest(bytes: PackedByteArray) -> String:
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_SHA256)
	hashing.update(bytes)
	return hashing.finish().hex_encode()

static func pack(checkpoint: Dictionary, progress: Callable = Callable()) -> Dictionary:
	if progress.is_valid(): progress.call("encoding", 0, 0)
	var bytes := var_to_bytes(checkpoint)
	if checkpoint.has("landscape_v1"):
		var landscape: Dictionary = checkpoint["landscape_v1"]
		if landscape["compressed"].is_empty() or int(landscape["size"]) > MAX_BYTES: return {}
		if bytes.size() - landscape["compressed"].size() + int(landscape["size"]) > MAX_BYTES:
			# A nearly fully replaced landscape can have a larger patch than
			# the complete world. Keep the ordinary archive limit in that case.
			bytes = PackedByteArray()
			if not _restore_landscape(checkpoint): return {}
			bytes = var_to_bytes(checkpoint)
	if bytes.is_empty() or bytes.size() > MAX_BYTES: return {}
	var size := bytes.size()
	if progress.is_valid(): progress.call("hashing", 0, 0)
	var sha256 := _digest(bytes)
	var profile_memory := "--profile-save-memory" in OS.get_cmdline_user_args()
	if profile_memory: print("CHECKPOINT encoded bytes=", size, " heap=", OS.get_static_memory_usage(), " memory=", OS.get_memory_info())
	if progress.is_valid(): progress.call("compressing", 0, 0)
	var compressed := bytes.compress(FileAccess.COMPRESSION_ZSTD)
	# The raw checkpoint can exceed 370 MiB. Release it before constructing
	# the base64 string and archive, rather than retaining all three buffers.
	bytes = PackedByteArray()
	if compressed.is_empty(): return {}
	if profile_memory: print("CHECKPOINT compressed bytes=", compressed.size(), " heap=", OS.get_static_memory_usage(), " memory=", OS.get_memory_info())
	if progress.is_valid(): progress.call("encoding_checkpoint", 0, 0)
	var encoded := Marshalls.raw_to_base64(compressed)
	if encoded.is_empty(): return {}
	if profile_memory: print("CHECKPOINT base64 chars=", encoded.length(), " heap=", OS.get_static_memory_usage())
	return {"version": VERSION, "size": size, "sha256": sha256, "data": encoded}

static func unpack(blob: Dictionary) -> Dictionary:
	if int(blob.get("version", -1)) != VERSION or int(blob.get("size", 0)) <= 0 or int(blob["size"]) > MAX_BYTES: return {}
	var bytes := Marshalls.base64_to_raw(String(blob.get("data", ""))).decompress(int(blob["size"]), FileAccess.COMPRESSION_ZSTD)
	if bytes.size() != int(blob["size"]) or _digest(bytes) != String(blob.get("sha256", "")): return {}
	var decoded: Variant = bytes_to_var(bytes)
	if decoded is Dictionary and decoded.has("landscape_v1"):
		var landscape: Variant = decoded["landscape_v1"]
		if not landscape is Dictionary or not landscape.get("compressed") is PackedByteArray or not landscape.get("size") is int: return {}
		if landscape["size"] <= 0 or landscape["size"] > MAX_BYTES - bytes.size() + landscape["compressed"].size(): return {}
		bytes = PackedByteArray()
		if not _restore_landscape(decoded): return {}
	return decoded if decoded is Dictionary and validate(decoded) else {}


static func _restore_landscape(checkpoint: Dictionary) -> bool:
	if not checkpoint.get("world") is Dictionary: return false
	var patch: Variant = checkpoint["world"].get("resource_nodes")
	if not patch is Dictionary or not patch.get("ids") is PackedInt64Array or not patch.get("changed") is Dictionary: return false
	var landscape: Dictionary = checkpoint["landscape_v1"]
	var raw: PackedByteArray = landscape["compressed"].decompress(landscape["size"], FileAccess.COMPRESSION_ZSTD)
	if raw.size() != landscape["size"]: return false
	var base: Variant = bytes_to_var(raw)
	if not base is Array or base.size() != 2 or not base[0] is Dictionary or not base[1] is Array: return false
	var rows: Array = base[1]
	var by_id := {}
	for row in rows:
		if not row is Dictionary or not row.get("id") is int: return false
		by_id[row["id"]] = row
	var ids: PackedInt64Array = patch["ids"]
	rows.resize(ids.size())
	var changes: Dictionary = patch["changed"]
	for index in range(ids.size()):
		var id := ids[index]
		var row: Variant = changes.get(id, by_id.get(id))
		if not row is Dictionary or row.get("id") != id: return false
		rows[index] = row
	checkpoint["world"]["resource_nodes"] = rows
	checkpoint["map_definition"] = base[0]
	checkpoint.erase("landscape_v1")
	return true

static func validate(data: Dictionary) -> bool:
	if int(data.get("version", -1)) != VERSION: return false
	if data.has("match_statistics") and not preload("res://scripts/match_statistics.gd").valid_state(data["match_statistics"]): return false
	for name in ["runtime", "observation_memory", "match_definition", "map_definition", "world", "systems", "fog", "grid", "knowledge", "controller", "indices"]:
		if not data.get(name) is Dictionary: return false
	var memory: Dictionary = data["observation_memory"]
	if not memory.get("buildings") is Dictionary or not memory.get("resources") is Dictionary: return false
	for observer in memory["buildings"]:
		if not observer is int or not memory["buildings"][observer] is Dictionary: return false
		for id in memory["buildings"][observer]:
			var record: Variant = memory["buildings"][observer][id]
			if not id is int or not record is Dictionary or not record.get("pos") is Vector2: return false
	for observer in memory["resources"]:
		if not observer is int or not memory["resources"][observer] is Array: return false
		for record in memory["resources"][observer]:
			if not record is Dictionary or not record.get("id") is int or not record.get("pos") is Vector2: return false
	var runtime: Dictionary = data["runtime"]
	if not runtime.get("open_movement_envelopes") is Dictionary or not runtime.get("roster_revision") is int or not runtime.get("wildlife") is Dictionary: return false
	for field in ["cached_unit_count", "cached_roster_tick", "cached_world_roster_revision"]:
		if not runtime["wildlife"].get(field) is int: return false
	for field in ["roster", "due"]:
		if not runtime["wildlife"].get(field) is Array: return false
	for bucket in runtime["wildlife"]["due"]:
		if not bucket is Array: return false
	for field in WORLD_FIELDS:
		if not data["world"].has(field): return false
	var size: Variant = data["world"]["map_size"]
	if not size is Vector2i or size.x <= 0 or size.y <= 0 or size.x > 1024 or size.y > 1024: return false
	if data.world.has("expedition_field") and not preload("res://scripts/expedition_field.gd").valid_state(data.world.expedition_field, size): return false
	for group in ["units", "resource_nodes", "buildings", "static_obstructions"]:
		if not data["world"][group] is Array: return false
		for entity in data["world"][group]:
			if not entity is Dictionary: return false
			if group == "units" and entity.has("service_pack") and not preload("res://scripts/expedition_inventory.gd").valid_pack(entity.service_pack): return false
			if group == "static_obstructions":
				if not entity.get("pos") is Vector2 and not entity.get("occupied_cells") is Array: return false
			elif not entity.get("pos") is Vector2: return false
	var all_ids := {}
	for group in ["units", "resource_nodes", "buildings"]:
		for entity in data["world"][group]:
			if not entity.get("id") is int or int(entity["id"]) < 0 or all_ids.has(entity["id"]): return false
			all_ids[entity["id"]] = true
	for system in SYSTEM_FIELDS:
		if not data["systems"].get(system) is Dictionary: return false
		for field in SYSTEM_FIELDS[system]:
			if system == "terrain_elevation" and field == "river_shape": continue # Optional in checkpoints predating curved river banks.
			if not data["systems"][system].has(field): return false
	if data.world.get("field_service_enabled", false):
		var passengers: Variant = data.systems.transport_system.embarked_units
		if not passengers is Dictionary: return false
		for unit in passengers.values():
			if not unit is Dictionary or (unit.has("service_pack") and not preload("res://scripts/expedition_inventory.gd").valid_pack(unit.service_pack)): return false
	var farm_reserves: Variant = data["systems"]["economy_system"].get("farm_reseed_queues_by_team", {})
	var intents: Variant=data["systems"]["ai_distress_system"].get("team_intents")
	if not intents is Dictionary or intents.size()>16: return false
	for sender in intents:
		if not sender is int or int(sender)<=0 or not intents[sender] is Dictionary: return false
		var intent: Dictionary=intents[sender]
		if int(intent.get("sender",-1))!=sender or int(intent.get("recipient",0))<=0 or String(intent.get("kind","")) not in ["cover","attack","resource","transport"]: return false
		if not intent.get("position") is Vector2 or not Vector2(intent["position"]).is_finite() or float(intent.get("remaining_seconds",-1))<0.0 or float(intent.get("remaining_seconds",-1))>30.0: return false
	var ledgers: Variant = data["systems"]["economy_system"].get("resource_ledger_by_team")
	if not ledgers is Dictionary or ledgers.size() > 16: return false
	for owner in ledgers:
		if not owner is int or int(owner) <= 0 or not ledgers[owner] is Dictionary: return false
		var ledger: Dictionary = ledgers[owner]
		if not ledger.get("sequence") is int or int(ledger["sequence"]) < 0: return false
		var categories: Variant=ledger.get("categories",{})
		if not categories is Dictionary or categories.size()>Economy.LEDGER_CATEGORIES.size(): return false
		for category in categories:
			if category not in Economy.LEDGER_CATEGORIES or not categories[category] is Array or categories[category].size()!=4: return false
			for amount in categories[category]:
				if not amount is int or int(amount)<0: return false
		for field in ["income","spent","refund","other_in","other_out"]:
			if not ledger.get(field) is Array or ledger[field].size() != 4: return false
			for amount in ledger[field]:
				if not amount is int or int(amount) < 0: return false
	if not farm_reserves is Dictionary: return false
	for team in farm_reserves:
		if not team is int or int(team) <= 0 or not farm_reserves[team] is Array or farm_reserves[team].size() > 40: return false
		for cost in farm_reserves[team]:
			if not cost is Dictionary: return false
			for resource in cost:
				if not resource is int or int(resource) not in [0,1,2,3] or not cost[resource] is int or int(cost[resource]) < 0: return false
	for section in [["grid", GRID_FIELDS], ["fog", FOG_FIELDS]]:
		for field in section[1]:
			if not data[section[0]].has(field): return false
	if data["grid"]["size"] != size or data["fog"]["map_size"] != size or data["map_definition"].get("size", size) != size: return false
	var map: Dictionary = data["map_definition"]
	if map.has("climate_surfaces"):
		if not map["climate_surfaces"] is PackedInt32Array or map["climate_surfaces"].size() != size.x * size.y: return false
		if not map.get("terrain_ids") is Array or map["terrain_ids"].size() != size.x * size.y: return false
		if int(map.get("bank_silt", 1004)) not in [1004, 1100] or int(map.get("ford_gravel", 1005)) not in [1005, 1103]: return false
	if not data["fog"].get("sources") is Dictionary: return false
	for team in data["fog"]["states_by_player"]:
		var states: Variant = data["fog"]["states_by_player"][team]
		if not states is PackedByteArray or states.size() != size.x * size.y: return false
	for name in LIST_INDICES:
		if not data["indices"].get(name) is Array: return false
	for field in ["tick", "next_command_sequence", "next_formation_group_id"]:
		if not data["controller"].get(field) is int or int(data["controller"][field]) < 0: return false
	for field in ["pending_commands", "formation_groups"]:
		if not data["controller"].get(field) is Array: return false
	var replay := Replay.new()
	for record in data["controller"]["pending_commands"]:
		if not record is Dictionary or replay.command_from_record(record) == null: return false
	for field in ["rng_state", "next_entity_id", "next_path_request", "event_sequence"]:
		if not data.get(field) is int: return false
	if not data.get("wildlife_homes") is Dictionary: return false
	return true

static func _restore_legacy_scenario_line(world, unit: Dictionary) -> void:
	var scenario_id := int(unit.get("scenario_source_unit_id", -1))
	var lineage: Array = unit.get("unit_lineage", [])
	if scenario_id < 0 or lineage.size() < 2 or int(lineage.front()) == scenario_id or not lineage.has(scenario_id):
		return
	var origin := int(unit.get("conversion_origin_team", unit.team))
	var source: Dictionary = world.object_record_by_id(scenario_id, origin)
	if source.is_empty():
		return
	var original_role: Dictionary = world.worker_role_system.profile_for_source(unit.kind, scenario_id)
	var slot := scenario_id if original_role.is_empty() else 83
	var known: Array = unit.components.technology.researched_ids
	var upgrades := {}
	for technology in known:
		for command in world.technology_system.effect_commands(int(technology)):
			if int(command.type_id) == 3:
				var target := int(command.attr_b)
				if not upgrades.has(target):
					upgrades[target] = []
				upgrades[target].append(int(command.attr_a))
	# Only retain replacements of the placed slot, in their saved order.
	var repaired := [slot]
	for candidate in lineage.slice(lineage.find(scenario_id) + 1):
		if not repaired.has(candidate) and upgrades.get(int(candidate), []).any(func(from): return repaired.has(from)):
			repaired.append(int(candidate))
	if slot == 83 and 103 in known and not repaired.has(293):
		repaired.append(293)
	unit.unit_lineage = repaired
	var target_id := int(repaired.back())
	if int(unit.source_unit_id) == target_id:
		return
	var ratio := clampf(float(unit.hp) / maxf(0.001, float(unit.max_hp)), 0.0, 1.0)
	var profile: Dictionary = unit.get("worker_role_profile", {}).duplicate(true)
	if not profile.is_empty():
		world.worker_role_system.clear(unit)
	elif unit.get("task") == "idle" and int(unit.components.order.get("revision", 0)) == 0:
		profile = original_role
	var effects: Array = world.worker_role_system.effects_for(unit)
	var owner := int(unit.team)
	var locked := bool(unit.get("technology_locked", false))
	var accounted := bool(unit.get("population_accounted", false))
	var points := int(unit.population_points_cost)
	# Rebuild from the former owner's known master and captured research. The
	# economy is reconciled against the current owner's ledger after restore.
	unit.team = origin
	if locked:
		unit.technology_locked = false
	unit.population_accounted = false
	world.apply_unit_upgrade_to_entity(unit, target_id, false)
	for effect in effects:
		if int(effect.type_id) in [0, 4, 5] and world.technology_effect_matches_entity(unit, effect):
			world.apply_matched_attribute_effect(unit, effect)
	unit.team = owner
	if locked:
		unit.technology_locked = true
		unit.erase("captured_projectile_rules")
	unit.population_accounted = accounted
	unit.population_points_cost = points
	unit.hp = float(unit.max_hp) * ratio
	if not profile.is_empty():
		world.worker_role_system.apply(unit, profile)


static func _restore_legacy_unit_master(world, unit: Dictionary) -> void:
	_restore_legacy_scenario_line(world, unit)
	var origin := int(unit.get("conversion_origin_team", unit.team))
	var source: Dictionary = world.object_record_by_id(int(unit.get("source_unit_id", -1)), origin)
	if source.is_empty():
		return
	world.apply_unit_master_geometry(unit, source)
	world.apply_unit_master_population(unit, source)
	world.reconcile_unit_population_points(unit)
	world.configure_entity_combat_awareness(unit, false)
	if unit.get("death_phase") == "corpse" and int(world.object_record_by_id(int(unit.get("corpse_source_id", -1)), origin).get("unit_type", -1)) == 70:
		# Old saves treated Medusa's living successor as a decaying corpse.
		unit.death_phase = "dying"
		unit.anim_state = preload("res://scripts/animation_controller.gd").DIE
		unit.anim = float(unit.death_duration)
		unit.death_complete = false


static func _restore_legacy_unit_stats(world, unit: Dictionary) -> void:
	var components: Dictionary = unit.get("components", {})
	var source: Dictionary = world.object_catalog_data.get("objects", {}).get(components.get("identity", {}).get("source_key", ""), {})
	if source.is_empty() or int(source.unit_id) != int(unit.get("source_unit_id", -1)):
		return
	if int(source.unit_id) in [83, 230, 231, 293] and 23 in components.get("technology", {}).get("researched_ids", []):
		var base: Dictionary = unit.get("_worker_base_task", unit)
		if float(base.get("carry_capacity", 0.0)) == 0.0:
			base["carry_capacity"] = -8.0
			var carrier: Dictionary = base.get("carrier_component", components.get("resource_carrier", {}))
			carrier["capacity"] = -8.0
	var combat: Dictionary = components.get("combat", {})
	var master_armor := float(source.get("combat", {}).get("base_armor", 0.0))
	# All classic masters with positive default armor were previously loaded with zero.
	if master_armor > 0.0 and float(combat.get("base_armor", 0.0)) == 0.0:
		combat["base_armor"] = master_armor
	var attacks: Array = combat.get("attacks", [])
	var damage := preload("res://scripts/combat_rules.gd").primary_attack_damage(attacks)
	var old_damage := 3.0 if attacks.is_empty() else damage
	for entry: Dictionary in attacks:
		if int(entry.type_id) == 4:
			old_damage = float(entry.amount)
			break
	if float(unit.get("attack_damage", 0.0)) == old_damage:
		unit["attack_damage"] = damage


static func _restore_legacy_military_research(world, unit: Dictionary) -> void:
	# Scenario objects and field-service heroes can carry authored attributes.
	if unit.has("scenario_object_id") or unit.has("service_role") or unit.get("kind") == "gate":
		return
	var known: Array = unit.get("components", {}).get("technology", {}).get("researched_ids", [])
	var source_id := int(unit.get("source_unit_id", -1))
	var fix_ship := 37 in known and source_id in [250, 277, 360]
	var saved_max := float(unit.get("max_hp", 0.0))
	var fix_hp := saved_max != floorf(saved_max) and (34 in known or 112 in known)
	if not fix_ship and not fix_hp:
		return
	var key := String(unit.components.identity.get("source_key", ""))
	var source: Dictionary = world.object_catalog_data.get("objects", {}).get(key, {})
	if int(source.get("unit_id", -1)) != source_id:
		return
	var origin := int(unit.get("conversion_origin_team", unit.team))
	var civ: Dictionary = world.civilization_record(origin)
	if int(source.civilization_id) != int(civ.get("civilization_id", -1)):
		return
	var effects: Array = []
	if not world.full_tech_tree_enabled:
		effects.append_array(world.object_catalog_data.effect_bundles.get(str(int(civ.tech_tree_id)), {}).get("commands", []))
	for tech in known:
		effects.append_array(world.technology_system.effect_commands(int(tech)))
	var noble := 34 in known and int(source.unit_class) in [12, 35, 36, 23]
	var architecture := 112 in known and int(source.unit_class) in [3, 27]
	if fix_hp and (noble or architecture):
		var legacy_max := float(source.health)
		var corrected_max := legacy_max
		for effect in effects:
			if int(effect.attr_c) != 0 or not world.technology_effect_matches_entity(unit, effect):
				continue
			legacy_max = world.apply_effect_operator(legacy_max, int(effect.type_id), float(effect.attr_d))
			corrected_max = floorf(world.apply_effect_operator(corrected_max, int(effect.type_id), float(effect.attr_d)))
		if float(unit.max_hp) == legacy_max:
			unit.max_hp = corrected_max
			unit.hp = minf(float(unit.hp), corrected_max)
	if fix_ship:
		_restore_legacy_ship_attack(world, unit, source, effects)


static func _restore_legacy_ship_attack(world, unit: Dictionary, source: Dictionary, effects: Array) -> void:
	var saved: Array = unit.components.combat.attacks
	var expected: Array = source.combat.attacks.duplicate(true)
	if saved.size() != expected.size() + 1:
		return
	var last: Dictionary = saved.back()
	if last.get("type_id") != 3 or last.get("amount") != 1:
		return
	for effect in effects:
		if int(effect.attr_c) == 9 and world.technology_effect_matches_entity(unit, effect):
			world.modify_combat_class_value(expected, int(effect.type_id), float(effect.attr_d))
	# An old Alchemy append always follows all genuine weapon classes. Keep
	# nonstandard weapon lists, even when they happen to end in +1 pierce.
	for i in expected.size():
		if saved[i].get("type_id") != expected[i].type_id or saved[i].get("amount") != expected[i].amount:
			return
	saved.pop_back()


static func repair_legacy_crossings(decoded: Dictionary) -> Dictionary:
	var map: Dictionary = decoded["map_definition"]
	var indices := RiverSurface.repair_legacy_crossings(map)
	var changed := {}
	if indices.is_empty(): return changed
	var width: int = map["size"].x
	var climate: PackedInt32Array = map.get("climate_surfaces", PackedInt32Array())
	var terrain: Dictionary = decoded["world"]["map_terrain_ids"]
	var grid: Dictionary = decoded["grid"]
	for index in indices:
		var cell := Vector2i(index % width, index / width)
		if not climate.is_empty() and climate[index] == 4:
			climate[index] = 1
		if int(terrain.get(cell, -1)) == 4:
			terrain[cell] = 1
		if int(grid["terrain_ids"].get(cell, -1)) == 4:
			_set_repaired_water(grid, cell)
			changed[cell] = true
	if not climate.is_empty():
		map["climate_surfaces"] = climate
	if changed.is_empty():
		return changed
	_bump_crossing_grid(grid)
	for entry: Dictionary in decoded["knowledge"].values():
		var learned_grid: Dictionary = entry["grid"]
		var updated := false
		for cell in changed:
			# Preserve the cells each player has actually learned.
			if int(learned_grid["terrain_ids"].get(cell, -1)) != 4: continue
			_set_repaired_water(learned_grid, cell)
			updated = true
		if updated:
			_bump_crossing_grid(learned_grid)
	return changed


static func _set_repaired_water(grid: Dictionary, cell: Vector2i) -> void:
	grid["terrain_ids"][cell] = 1
	grid["terrain_cells"][cell] = "water"


static func _bump_crossing_grid(grid: Dictionary) -> void:
	grid["revision"] += 1
	grid["surface_revision"] += 1
	grid["_change_log"].clear()


static func _recover_land_units_on_repaired_water(world, changed: Dictionary, changed_sight: Array) -> void:
	for unit: Dictionary in world.units:
		var cell := Vector2i(Vector2(unit.pos).floor())
		if not changed.has(cell) or unit.hp <= 0.0 or unit.movement_domain != "land":
			continue
		var restriction := int(unit.terrain_restriction)
		if world.navigation_grid.surface_accessible(cell, "land", restriction):
			continue
		var safe: Vector2i = world.pathfinder.nearest_walkable(cell, "land", restriction, float(unit.footprint_radius))
		if safe.x < 0: continue
		unit.pos = Vector2(safe) + Vector2(0.5, 0.5)
		unit.previous_pos = unit.pos
		unit.elevation = world.elevation_at(unit.pos)
		EntityComponents.sync_dynamic(unit)
		changed_sight.append(unit)


static func restore(data: Dictionary, world, controller, repaired_crossings: Dictionary = {}) -> bool:
	if not validate(data) or world.map_size != data["world"]["map_size"]: return false
	world.resource_component_pool.clear()
	_restore_fields(world, data["world"], WORLD_FIELDS)
	world.field_service_enabled = bool(data["world"].get("field_service_enabled", false))
	# Derived cache cursors never survive a state replacement, including a
	# restore into the same objects with coincident saved revisions.
	world.cache_epoch += 1
	world.terrain_change_history.clear()
	world.navigation_grid.cache_epoch += 1
	world.terrain_elevation.cache_epoch += 1
	for name in SYSTEM_FIELDS: _restore_fields(world.get(name), data["systems"][name], SYSTEM_FIELDS[name])
	# Generated surfaces already live in the immutable map stored by the checkpoint.
	world.terrain_elevation.configure_climate(data["map_definition"])
	# Reconnect shared records: serialized values never retain object aliases.
	world.destination_reservations.restore_state(world.destination_reservations.reservations)
	world.population_by_team = world.economy_system.population_by_team
	world.population_reserved_by_team = world.economy_system.population_reserved_by_team
	world.population_cap_by_team = world.economy_system.population_cap_by_team
	world.resource_stockpiles_by_team = world.economy_system.resource_stockpiles_by_team
	world.projectiles = world.combat_system.projectiles
	world.resolved_projectiles = world.combat_system.resolved_projectiles
	var changed_unit_sight: Array = []
	for unit in world.get_all_units_including_embarked():
		world.restore_upgraded_source_fields(unit)
		if not data["world"].has("military_research_version"):
			_restore_legacy_military_research(world, unit)
		if not data["world"].has("unit_master_version"):
			var saved_sight := float(unit.components.vision.range)
			_restore_legacy_unit_master(world, unit)
			_restore_legacy_unit_stats(world, unit)
			if not is_equal_approx(saved_sight, float(unit.components.vision.range)) and unit.get("cargo_state", "deployed") != "embarked":
				changed_unit_sight.append(unit)
		world.worker_role_system.restore_task_source(unit)
		world.combat_system.restore_captured_projectile(unit)
	for building in world.buildings:
		world.restore_upgraded_source_fields(building)
		if not data["world"].has("military_research_version"):
			_restore_legacy_military_research(world, building)
		world.combat_system.restore_captured_projectile(building)
	# Older checkpoints omitted the age, building-limit and research counters.
	# Only rebuild missing counters, using the original assignment/addition order.
	for team in world.technology_system.team_states:
		var stocks: Dictionary = world.resource_stockpiles_by_team.get(team, {})
		if stocks.has(6) and stocks.has(21) and stocks.has(30):
			continue
		var counters := {}
		for technology_id in world.technology_system.researched_ids(team):
			for effect in world.technology_system.effect_commands(technology_id):
				var id := int(effect.attr_a)
				if int(effect.type_id) == 1 and id in [6, 21, 30] and not stocks.has(id):
					counters[id] = int(effect.attr_d) + (int(counters.get(id, 0)) if int(effect.attr_b) == 1 else 0)
		for id in counters:
			world.technology_system.team_states[team]["rule_resources"][id] = float(counters[id])
			world.set_resource_amount(team, id, counters[id])
	world.units_by_id.clear()
	world.buildings_by_id.clear()
	world.resource_nodes_by_id.clear()
	world.resource_nodes_by_cell.clear()
	var entities := {}
	for pair in [[world.units, world.units_by_id], [world.buildings, world.buildings_by_id], [world.resource_nodes, world.resource_nodes_by_id]]:
		for entity in pair[0]:
			EntityComponents.sync_dynamic(entity)
			var id := int(entity["id"])
			pair[1][id] = entity
			entities[id] = entity
	for entity in world.get_embarked_units():
		EntityComponents.sync_dynamic(entity)
	for entity in world.victory_objectives:
		if entity.get("category") in ["ruin", "discovery", "discovery_flag"] and not entity.get("components", {}).get("vision", {}).has("enabled"):
			world.restore_objective_master(entity, int(entity.get("source_unit_id", -1)))
		if not entities.has(int(entity["id"])): entities[int(entity["id"])] = entity
	for resource in world.resource_nodes:
		world.resource_component_pool.intern(resource)
		var index: int = world._resource_cell_index(resource)
		if not world.resource_nodes_by_cell.has(index): world.resource_nodes_by_cell[index] = []
		world.resource_nodes_by_cell[index].append(resource)
	for name in LIST_INDICES:
		var list: Array = world.get(name)
		list.clear()
		for id in data["indices"].get(name, []):
			if entities.has(id): list.append(entities[id])
	world.production_system.town_centers.clear()
	for building in world.buildings:
		world.sync_building_age_presentation(building)
		world.production_system.track_town_center(building)
		building["components"]["production"]["queue"] = building["production_queue"]
		if preload("res://scripts/tower_garrison.gd").is_tower(building):
			preload("res://scripts/tower_garrison.gd").configure(building["components"])
	world.building_navigation_cells_by_id.clear()
	world.foundation_system.pending_clearance.clear()
	for building in world.buildings:
		world.building_navigation_cells_by_id[int(building["id"])] = world._building_navigation_cells(building)
	world.open_movement_envelopes_by_id.clear()
	world.known_resources_by_player.clear()
	world.known_ai_resources_by_player.clear()
	world.last_known_buildings_by_player.clear()
	world.ai_navigation_knowledge.clear()
	world.local_build_site_cache.clear()
	world.local_build_site_cache_bytes = 0
	world.build_query_scopes.clear()
	world.build_query_scope_bytes = 0
	world.ai_build_capture_cache.clear()
	world.render_entity_projection_cache.clear()
	world.rebuild_entity_change_tracking()
	# Connectivity is derived from owner and source type. Older checkpoints
	# may contain masks computed across different wall levels.
	world.refresh_building_connectivity()
	world.terrain_elevation.revision += 1
	world.terrain_elevation.nonzero_vertex_count = 0
	world.terrain_elevation.maximum_vertex_level = 0
	for level in world.terrain_elevation.vertex_levels.values():
		if int(level) != 0: world.terrain_elevation.nonzero_vertex_count += 1
		world.terrain_elevation.maximum_vertex_level = maxi(world.terrain_elevation.maximum_vertex_level, int(level))
	world.terrain_elevation.maximum_vertex_level_dirty = false
	world.unit_activity_registry.clear()
	world.mark_combat_roster_dirty()
	_restore_fields(world.navigation_grid, data["grid"], GRID_FIELDS)
	world.navigation_grid.surface_component_cache.clear()
	world.pathfinder.clear_cache()
	if not repaired_crossings.is_empty():
		_recover_land_units_on_repaired_water(world, repaired_crossings, changed_unit_sight)
	world.rebuild_spatial_index(false)
	for building in world.buildings:
		var id := int(building["id"])
		if building.has("clearance_slots"):
			world.foundation_system.pending_clearance[id] = building
		elif building.get("kind") == "farm" and float(building.get("hp", 0.0)) > 0:
			# Old checkpoints saved a completely traversable field, including the hut.
			var hut: Array = world._building_navigation_cells(building)
			if not world.navigation_grid.occupants(hut[0]).has({"category": "building", "id": id}):
				var nearby: Array = world.query_units_near(Vector2(hut[0]) + Vector2(0.5, 0.5), 3.0)
				if nearby.any(func(unit): return world.foundation_system._overlaps(unit, hut)):
					building["clearance_slots"] = {}
					world.foundation_system.pending_clearance[id] = building
					world.building_navigation_cells_by_id.erase(id)
				else:
					world.navigation_grid.occupy(hut, "building", id)
	world.movement_system.knowledge.clear()
	var fog = world.fog_of_war
	fog.cache_epoch += 1
	fog.visibility_change_history.clear()
	fog.exploration_change_history.clear()
	_restore_fields(fog, data["fog"], FOG_FIELDS)
	fog.transient_visible_by_player = data["fog"].get("transient_visible_by_player", {}).duplicate(true)
	fog.vision_sources.clear()
	for key in data["fog"]["sources"]:
		var source: Dictionary = data["fog"]["sources"][key].duplicate(true)
		if entities.has(int(source["entity_id"])):
			source["entity"] = entities[int(source["entity_id"])]
			fog.vision_sources[key] = source
	# Projection cursors are new consumers and need fresh tracking journals.
	fog.navigation_newly_explored_by_player.clear()
	fog.presentation_dirty_tracked_players.clear()
	for team in data["knowledge"]:
		fog.track_path_knowledge(int(team))
		var saved: Dictionary = data["knowledge"][team]
		var grid := KnowledgeGrid.new(world.map_size)
		_restore_fields(grid, saved["grid"], GRID_FIELDS)
		grid.learned = saved["grid"]["learned"]
		grid.terrain_restrictions = world.navigation_grid.terrain_restrictions
		grid.discard_unexplored_cells(fog.states_by_player[int(team)])
		var planner := Pathfinder.new(grid)
		planner.set_native_enabled(world.pathfinder.native_enabled)
		# Recheck visible passages under the current gate policy after loading.
		world.movement_system.knowledge.entries[team] = {"source": world.navigation_grid, "grid": grid, "planner": planner, "source_revision": saved["source_revision"], "fog_revision": saved["fog_revision"], "gate_revision": -1}
	world.simulation_rng.state = int(data["rng_state"])
	world.entity_id_sequence.reset(int(data["next_entity_id"]))
	world.navigation_service.reset()
	world.navigation_service.next_request_id = int(data["next_path_request"])
	controller.reset_timing()
	var saved: Dictionary = data["controller"]
	controller.tick_index = int(saved["tick"])
	world.simulation_tick = controller.tick_index
	if world.field_service_enabled:
		world.expedition_field.restore(world, data["world"].get("expedition_field", {}))
		world.expedition_field.clock_tick = controller.tick_index
	controller.next_command_sequence = int(saved["next_command_sequence"])
	controller.next_formation_group_id = int(saved["next_formation_group_id"])
	controller.formation_groups.clear()
	for record in saved["formation_groups"]:
		var members: Array[int] = []
		members.assign(record["member_ids"])
		var group := Formation.new(int(record["group_id"]), members, record["anchor"], record["forward"], record["formation_type"], record["spacing"])
		_restore_fields(group, record, record.keys())
		# Older reservations could move the world home without updating its
		# slot offset. Keep the saved destination and recover its local frame.
		for slot in group.slots: group.set_reserved_home(slot, slot["world"])
		group.policy.erase("cohesion")
		group.policy.erase("engagement")
		controller.formation_groups[group.group_id] = group
	controller.command_queue.clear()
	var codec := Replay.new()
	for record in saved["pending_commands"]:
		var command = codec.command_from_record(record)
		if command == null: return false
		controller.command_queue.append(command)
	controller._rebuild_queued_unit_index()
	controller.set_world(world)
	controller.event_stream._events.clear()
	controller.event_stream._next_sequence = int(data["event_sequence"]) + 1
	controller.event_stream._first_sequence = controller.event_stream._next_sequence
	controller.wildlife_behavior.coastal_homes = data["wildlife_homes"]
	world.restore_last_known_buildings(data["observation_memory"]["buildings"])
	world.restore_known_resource_memory(data["observation_memory"]["resources"])
	_restore_runtime(data["runtime"], world, controller, entities)
	if not repaired_crossings.is_empty():
		world.open_movement_envelopes_by_id.clear()
	if not changed_unit_sight.is_empty():
		world.fog_of_war.apply_entity_changes(changed_unit_sight, [], [])
	world.visibility_system.restore_source_tracking(world)
	world.match_statistics.restore(data.get("match_statistics", {}))
	if not world.match_statistics.initialized:
		world.match_statistics.begin(world, controller.tick_index, controller.tick_index > 0)
	elif world.player_registry.all_teams().any(func(team):
		var row: Dictionary = world.match_statistics.teams.get(team, {})
		return not row.has("score") or row.get("research", 0) != world.get_resource_amount(team, 21)):
		world.match_statistics.update_scores(world)
	return true
