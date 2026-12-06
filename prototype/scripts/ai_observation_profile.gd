class_name RoRAiObservationProfile
extends RefCounted
const Rules := preload("res://scripts/combat_rules.gd")
static var native_actor_enabled := true
static var actor_kernel: Variant = null
static var compare_actor_catalog := "--compare-ai-actor-catalog" in OS.get_cmdline_user_args()


static func from_record(source: Dictionary, entity: Dictionary = {}) -> Dictionary:
	var combat: Dictionary = source.get("combat", {})
	var live: Dictionary = entity.get("components", {}).get("combat", {})
	return {
		"attacks": live.get("attacks", combat.get("attacks", [])).duplicate(true),
		"armors": live.get("armors", combat.get("armors", [])).duplicate(true),
		"base_armor": float(live.get("base_armor", combat.get("base_armor", 0.0))),
		"damage": float(entity.get("attack_damage", Rules.primary_attack_damage(combat.get("attacks", []), 1.0))),
		"period": float(entity.get("attack_period", combat.get("attack_period", 2.0))),
		"range": float(entity.get("attack_range", combat.get("range_max", 0.0))),
		"speed": float(entity.get("speed", source.get("speed", 0.0))),
		"blast_range": float(entity.get("blast_range",combat.get("blast_range",0.0))),
		"max_hp": float(entity.get("max_hp", source.get("health", 1.0))),
		"enabled": bool(entity.get("combat_enabled", not combat.get("attacks", []).is_empty())),
		"transport": bool(entity.get("components", {}).get("cargo", {}).get("enabled", false))
	}


static func actor(world, row: Dictionary, team: int, generation_cache: Variant = null) -> Dictionary:
	# Enemy definitions are public estimates. Never look up a live foreign actor.
	if int(row.get("team", 0)) != team:
		var source: Dictionary = world.object_record_by_id(int(row.get("source_unit_id", -1)), int(row.get("team", 0)))
		return from_record(source, row)
	var live: Variant = (
		world.find_building(int(row.get("id", -1)))
		if String(row.get("entity_type", "")) == "building"
		else world.find_unit(int(row.get("id", -1)))
	)
	if live is Dictionary and native_actor_enabled and ClassDB.class_exists("RoRReadModelKernel"):
		if actor_kernel == null: actor_kernel = ClassDB.instantiate("RoRReadModelKernel")
		if actor_kernel.has_method("owned_ai_actor_profile"):
			var prepared: Dictionary = actor_kernel.owned_ai_actor_profile(live)
			if not prepared.is_empty():
				_owned_tactical(prepared,live,world,generation_cache)
				_compare_owned_catalog(prepared, live, world, generation_cache)
				return prepared
	var source: Dictionary = world.object_record_by_id(int(row.get("source_unit_id", -1)), int(row.get("team", 0)))
	var data := from_record(source, live if live is Dictionary else row)
	if live is Dictionary:
		_owned_tactical(data,live,world,generation_cache)
		data["carried_amount"] = float(live.get("carried_amount", 0.0))
		data["carried_resource_type_id"] = int(live.get("carried_resource_type_id", -1))
		data["gather_stage"] = String(live.get("gather_stage", ""))
		_compare_owned_catalog(data, live, world, generation_cache)
	return data

# Collect only owner-private facts here. Foreign units use their visible rows
# and public catalog records. Worker roles and depot rules are resolved once
# per distinct kind/resource/rate, then expanded by the isolated planner.
static func capture_unit_inputs(world, team: int, units: Array, options: Dictionary) -> Dictionary:
	if not bool(options.get("include_ai_profiles", false)) or compare_actor_catalog or not native_actor_enabled or not ClassDB.class_exists("RoRReadModelKernel"):
		return {}
	if actor_kernel == null: actor_kernel = ClassDB.instantiate("RoRReadModelKernel")
	if not actor_kernel.has_method("capture_ai_unit_profile_inputs"): return {}
	var rates := bool(options.get("include_builder_productivity",false)) and not bool(options.get("tactical_only",false))
	var inputs: Dictionary = actor_kernel.capture_ai_unit_profile_inputs(units, world.units_by_id, team, rates)
	if inputs.is_empty(): return {}
	var public_types: Dictionary = inputs["public_types"]
	for key: Vector2i in public_types:
		var source: Dictionary = world.object_record_by_id(key.y, key.x)
		var combat: Dictionary = source.get("combat", {})
		public_types[key] = {
			"speed":source.get("speed",0.0), "health":source.get("health",1.0),
			"combat":{"attacks":combat.get("attacks",[]).duplicate(true), "armors":combat.get("armors",[]).duplicate(true),
				"base_armor":combat.get("base_armor",0.0), "attack_period":combat.get("attack_period",2.0),
				"range_max":combat.get("range_max",0.0), "blast_range":combat.get("blast_range",0.0)}}
	var carriers: Dictionary = inputs["carriers"]
	for kind in carriers:
		for type in carriers[kind]:
			var carrier: Dictionary = world.units_by_id[carriers[kind][type]]
			var role: Dictionary = world.worker_role_system.profile_for_resource_type(carrier, type)
			var role_id := int(role.get("role_source_unit_id", -1))
			var source: Dictionary = world.object_record_by_id(role_id, team) if role_id >= 0 else {}
			var allowed: Variant = source.get("resources", {}).get("drop_site_ids")
			carriers[kind][type] = allowed.duplicate() if allowed is Array else null
	var builders: Dictionary = inputs["builders"]
	for kind in builders:
		for rate in builders[kind]:
			var builder: Dictionary = world.units_by_id[builders[kind][rate]]
			builders[kind][rate] = world.worker_role_system.expected_task_work_rate(builder, "build")
	var depots := {}
	for kind in ["town_center","granary","storage_pit","dock"]:
		depots[kind] = int(world.object_record_for(kind, team).get("unit_id", -2))
	inputs["depots"] = depots
	return inputs

static func materialize_units(snapshot: Dictionary) -> Array:
	var inputs: Dictionary = snapshot["_planner_unit_facts"]
	var profiles: Array = inputs["profiles"]
	var units: Array = snapshot["units"]
	var decorated: Array = []
	decorated.resize(units.size())
	var depot_rules := {}
	for index in units.size():
		var row: Dictionary = units[index].duplicate()
		var kind: String = row.get("kind", "")
		if profiles[index] == null:
			var public_type := Vector2i(int(row.get("team",0)),int(row.get("source_unit_id",-1)))
			row["ai_profile"] = from_record(inputs["public_types"][public_type], row)
		else:
			var profile: Dictionary = profiles[index].duplicate()
			if profile.has("_drop_site_ids"):
				var allowed: Array = profile["_drop_site_ids"]
				var delivery: Variant = inputs["carriers"].get(kind, {}).get(profile.get("_delivery_resource")) if profile.has("_delivery_resource") else null
				profile["drop_site_kinds"] = _depot_kinds(allowed, inputs["depots"], depot_rules)
				profile["delivery_drop_site_kinds"] = _depot_kinds(delivery if delivery is Array else allowed, inputs["depots"], depot_rules)
				profile.erase("_drop_site_ids")
				profile.erase("_delivery_resource")
			if profile.has("_base_build_rate"):
				row["construction_work_rate"] = inputs["builders"][kind][profile["_base_build_rate"]]
				profile.erase("_base_build_rate")
			if inputs.has("commands") and preload("res://scripts/entity_components.gd").is_worker(row):
				row["command_options"] = inputs["commands"]
			row["ai_profile"] = profile
		decorated[index] = row
	return decorated

static func _depot_kinds(allowed: Array, catalog: Dictionary, cache: Dictionary) -> Array:
	if cache.has(allowed): return cache[allowed]
	var result: Array = []
	for kind in ["town_center","granary","storage_pit","dock"]:
		for id in allowed:
			if int(id) == int(catalog[kind]):
				result.append(kind)
				break
	cache[allowed] = result
	return result

static func _compare_owned_catalog(data: Dictionary, actor: Dictionary, world, generation_cache: Variant) -> void:
	if not compare_actor_catalog or not data.has("drop_site_kinds") or not generation_cache is Dictionary: return
	var stats: Dictionary = generation_cache.get("_catalog_stats", {})
	if stats.is_empty() or int(stats["comparisons"]) >= 128: return
	var reference := data.duplicate(true)
	_owned_tactical(reference, actor, world)
	stats["comparisons"] += 1
	if reference != data:
		stats["mismatches"] += 1
		push_error("AI worker catalog reuse changed actor profile: id=%d" % int(actor.get("id", -1)))

static func _owned_tactical(data: Dictionary, actor: Dictionary, world, generation_cache: Variant = null) -> void:
	if String(actor.get("entity_type", "")) == "building":
		data["footprint_half_size"] = Vector2(actor.get("footprint", {}).get("half_size", Vector2(0.5, 0.5)))
	data["cooldown"] = float(actor.get("cooldown",0.0))
	data["action_phase"] = String(actor.get("components",{}).get("order",{}).get("phase",""))
	data["blast_range"] = float(actor.get("blast_range",actor.get("components",{}).get("combat",{}).get("blast_range",0.0)))
	data["conversion"] = actor.get("components",{}).get("conversion",{}).duplicate(true)
	var worker: Dictionary=actor.get("components",{}).get("worker",{})
	if bool(worker.get("enabled",false)):
		data["waiting_for_resource_slot"] = actor.get("task") == "gather" and actor.get("gather_stage") == "approaching" and not actor.get("resource_approach_slot") is Vector2
		var allowed: Array=worker.get("drop_site_ids",[])
		var delivery_allowed: Array = allowed
		# ReturnResources restores a generic carrier's resource task before
		# checking its depots. Publish that prospective own rule without
		# applying a role or mutating reservations during observation.
		if float(actor.get("carried_amount", 0.0)) > 0.0 and int(actor.get("worker_role_source_unit_id", -1)) < 0:
			var delivery_role: Dictionary = world.worker_role_system.profile_for_resource_type(actor, int(actor.get("carried_resource_type_id", -1)))
			var role_source: Dictionary = world.object_record_by_id(int(delivery_role.get("role_source_unit_id", -1)), int(actor.get("team", 0))) if int(delivery_role.get("role_source_unit_id", -1)) >= 0 else {}
			if not role_source.is_empty(): delivery_allowed = role_source.get("resources", {}).get("drop_site_ids", allowed)
		data["drop_site_kinds"]=[]
		data["delivery_drop_site_kinds"]=[]
		# This cache belongs to one pinned observation, or one synchronous
		# presentation capture. Catalog/civilization rules cannot change inside
		# that generation. Resolve its four public definitions once per owner,
		# rather than once for every worker. Only numeric IDs are retained.
		var owner := int(actor.get("team", 0))
		var catalogs: Dictionary = generation_cache.get("_drop_site_catalog", {}) if generation_cache is Dictionary else {}
		if generation_cache is Dictionary: generation_cache["_drop_site_catalog"] = catalogs
		var catalog: Dictionary = catalogs.get(owner, {})
		var stats: Dictionary = generation_cache.get("_catalog_stats", {}) if generation_cache is Dictionary else {}
		if catalog.is_empty():
			for kind in ["town_center","granary","storage_pit","dock"]:
				catalog[kind] = int(world.object_record_for(kind, owner).get("unit_id", -2))
			if generation_cache is Dictionary: catalogs[owner] = catalog
			if not stats.is_empty(): stats["lookups"] += 4
		elif not stats.is_empty(): stats["worker_reuses"] += 1
		for kind in ["town_center","granary","storage_pit","dock"]:
			if allowed.any(func(id): return int(id)==int(catalog[kind])): data["drop_site_kinds"].append(kind)
			if delivery_allowed.any(func(id): return int(id)==int(catalog[kind])): data["delivery_drop_site_kinds"].append(kind)


static func decorate_options(world, options: Dictionary, team: int, units: Array, generation_cache: Variant = null) -> Dictionary:
	var result := options.duplicate(true)
	# This cache belongs to one pinned observer generation, never to live team
	# state. All producers use the same researched rules and owned army counts.
	var retained: Dictionary = generation_cache if generation_cache is Dictionary else {}
	if not retained.has("train"): retained["train"] = {}
	if not retained.has("research"): retained["research"] = {}
	if not result.get("train", []).is_empty() and not retained.has("effects"):
		retained["effects"] = world.technology_system.persistent_entity_effects(team)
	for option in result.get("train", []):
		var source_id := int(option.get("source_unit_id", -1))
		var profile_key := "%d:%s:%s" % [source_id, String(option.get("kind", "")), str("transport" in option.get("behavior_tags", []))]
		if retained["train"].has(profile_key):
			var previous: Dictionary = retained["train"][profile_key]
			option["ai_profile"] = previous["profile"].duplicate(true)
			option["population_points_cost"] = previous["population"]
			continue
		var source: Dictionary = world.object_record_by_id(source_id, team)
		if source.is_empty():
			source = world.object_record_for(String(option.get("kind", "")), team)
		var data: Dictionary = from_record(source)
		var probe := {"source_unit_id": int(source.get("unit_id", source_id)), "team": team}
		# Apply the owner's already researched public modifiers to a detached
		# estimate using the same pure operators as authoritative combat.
		for effect in retained["effects"]:
			if not world.technology_effect_matches_entity(probe, effect):
				continue
			var raw := int(effect.get("type_id", -1))
			var operator := raw % 10 if raw >= 10 and raw < 30 else raw
			var value := float(effect.get("attr_d", 0.0))
			match int(effect.get("attr_c", -1)):
				0:
					data["max_hp"] = maxf(1.0, floorf(world.apply_effect_operator(float(data["max_hp"]), operator, value)))
				5:
					data["speed"] = maxf(0.0, world.apply_effect_operator(float(data["speed"]), operator, value))
				8:
					world.modify_combat_class_value(data["armors"], operator, value)
				9:
					world.modify_combat_class_value(data["attacks"], operator, value)
				10:
					data["period"] = maxf(0.1, world.apply_effect_operator(float(data["period"]), operator, value))
				12:
					data["range"] = maxf(0.0, world.apply_effect_operator(float(data["range"]), operator, value))
				15:
					data["base_armor"] = world.apply_effect_operator(float(data["base_armor"]), operator, value)
		data["damage"] = Rules.primary_attack_damage(data["attacks"], float(data["damage"]))
		data["transport"] = "transport" in option.get("behavior_tags", [])
		option["ai_profile"] = data
		option["population_points_cost"] = world.unit_population_points_cost(String(option.get("kind", "")), team)
		if retained["train"].size() < 256:
			retained["train"][profile_key] = {"profile": data.duplicate(true), "population": option["population_points_cost"]}
	if not retained.has("counts"):
		var owned_counts := {}
		for unit in units:
			if int(unit.get("team", 0)) == team and float(unit.get("hp", 0.0)) > 0.0:
				var id := int(unit.get("source_unit_id", -1))
				owned_counts[id] = int(owned_counts.get(id, 0)) + 1
		var owned_ids: Array = owned_counts.keys()
		owned_ids.sort()
		retained["counts"] = owned_counts
		retained["ids"] = owned_ids
	var counts: Dictionary = retained["counts"]
	var ids: Array = retained["ids"]
	for option in result.get("research", []):
		var technology_id := int(option.get("technology_id", -1))
		if retained["research"].has(technology_id):
			var previous: Array = retained["research"][technology_id]
			option["ai_relevance"] = previous[0]
			option["ai_economic"] = previous[1]
			continue
		var relevance := 0.0
		var economic := false
		for effect in world.technology_system.effect_commands(int(option.get("technology_id", -1))):
			var raw := int(effect.get("type_id", -1))
			var type_id := raw % 10 if raw >= 10 and raw < 30 else raw
			var attribute := int(effect.get("attr_c", -1))
			for id in ids:
				var probe := {"source_unit_id": int(id), "team": team}
				var matches: bool = (
					world.technology_effect_matches_entity(probe, effect)
					if type_id in [0, 4, 5]
					else (type_id == 3 and int(effect.get("attr_a", -1)) == int(id))
				)
				if not matches or (type_id != 3 and attribute not in [0, 5, 8, 9, 10, 12, 13, 14, 15]):
					continue
				var magnitude := absf(float(effect.get("attr_d", 0.0)))
				if type_id == 5:
					magnitude = absf(magnitude - 1.0) * 10.0
				relevance += float(counts[id]) * clampf(magnitude, 0.25, 3.0)
				if attribute in [13, 14]:
					economic = true
		option["ai_relevance"] = relevance
		option["ai_economic"] = economic
		if retained["research"].size() < 512: retained["research"][technology_id] = [relevance, economic]
	return result
