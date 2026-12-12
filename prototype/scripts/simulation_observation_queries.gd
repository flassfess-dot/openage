class_name RoRSimulationObservationQueries
extends RefCounted
const AiProfile := preload("res://scripts/ai_observation_profile.gd")
const Data := preload("res://scripts/isolated_task_data.gd")
const MAX_COMMAND_RULE_ENTRIES := 256
const MAX_COMMAND_RULE_BYTES := 2 * 1024 * 1024
static var compare_price_bounds := "--compare-command-price-bounds" in OS.get_cmdline_user_args()

# Explicit owner-thread queries. Snapshot projection never calls these services.
# Only IDs already present in an observer's legal read model may be enriched.
# Command/control rows are copied before decoration, so retained rows and live
# authoritative dictionaries are never modified by query results.
static func enrich(world, snapshot: Dictionary, options: Dictionary = {}) -> Dictionary:
	var result := snapshot.duplicate()
	var team := int(snapshot.get("observer_team", 0))
	if team <= 0:
		return result
	var tick := int(snapshot.get("tick", 0))
	var probe: Variant = options.get("performance_probe")
	var prefix := String(options.get("performance_prefix", "observation")) + ".queries"
	var started := Time.get_ticks_usec() if probe != null else 0
	var requested_kinds: Array = options.get("requested_build_site_kinds", [])
	var requested_options: Array = []
	var available_kinds: Array = []
	var worker_build_commands: Dictionary = {}
	if not requested_kinds.is_empty():
		var build_options: Array
		# The preparation owner pins one exact source generation and shares this
		# cache only among its small actor portions. Affordability/technology are
		# queried once for that generation, never retained across decisions.
		var cache: Dictionary = options.get("_ai_build_options_cache", {})
		if options.has("_ai_build_options_cache") and bool(cache.get("ready", false)):
			build_options = cache["options"]
		else:
			build_options = world.get_build_options_for_kinds(team, requested_kinds) if world.has_method("get_build_options_for_kinds") else world.get_build_options(team)
			if options.has("_ai_build_options_cache"):
				cache["options"] = build_options
				cache["ready"] = true
		if options.has("_ai_build_options_cache") and cache.has("worker_commands"):
			worker_build_commands = cache["worker_commands"]
			requested_options = worker_build_commands["build"]
			available_kinds = cache["available_kinds"]
			Data._retain_immutable(worker_build_commands)
		else:
			for option in build_options:
				var kind := String(option.get("kind", ""))
				if kind in requested_kinds:
					requested_options.append(option)
					if bool(option.get("accepted", false)):
						available_kinds.append(kind)
			worker_build_commands = {"build": requested_options}
			if options.has("_ai_build_options_cache"):
				# This producer owns the entire option graph for the pinned source.
				# Freeze it once instead of copying the same menu into every worker.
				worker_build_commands = Data.capture_frozen(worker_build_commands)
				requested_options = worker_build_commands["build"]
				cache["worker_commands"] = worker_build_commands
				cache["available_kinds"] = available_kinds
	var restricted := options.has("command_option_entity_ids")
	var command_ids: Dictionary = options.get("_scene_control_ids", {})
	if not options.has("_scene_control_ids"):
		for id in options.get("command_option_entity_ids", []):
			command_ids[int(id)] = true
	var keep_actors: bool = restricted and command_ids.is_empty()
	var replacements: Dictionary = {}
	var units: Array = []
	var worker_options: Array = []
	var worker_options_ready := false
	var include_builder_productivity: bool=bool(options.get("include_builder_productivity",false)) and not bool(options.get("tactical_only",false)) and not bool(snapshot.get("tactical_only",false))
	var builder_rates: Dictionary={}
	var profile_cache: Dictionary = options.get("_ai_profile_cache", {})
	if include_builder_productivity:
		var build_cache: Dictionary=options.get("_ai_build_options_cache",{})
		builder_rates=build_cache.get("builder_rates",{})
		if options.has("_ai_build_options_cache"): build_cache["builder_rates"]=builder_rates
	var select_in_view := bool(options.get("full_render_scene", false)) and options.has("_scene_control_ids")
	var scene_menu: Dictionary = options.get("_scene_worker_publication", {})
	var publish_ui_menus := not keep_actors and bool(scene_menu.get("publish_rows", false))
	if publish_ui_menus:
		if bool(snapshot.get("split_unit_metadata", false)):
			# The selected control record is assembled on the camera thread.
			# Every eligible own worker shares this exact generation's menu.
			units = snapshot["units"]
			options["_scene_controls"].seal_units(units)
			result["worker_command_options"] = scene_menu["commands"]
		else:
			units = options["_scene_controls"].publish_unit_menus(world, snapshot["units"], team, command_ids, scene_menu["commands"])
	var planner_unit_inputs: Dictionary = options.get("_planner_unit_inputs", {})
	if not planner_unit_inputs.is_empty():
		units = snapshot["units"]
		if not requested_options.is_empty():
			planner_unit_inputs["commands"] = worker_build_commands
		elif bool(options.get("include_worker_command_options", true)):
			planner_unit_inputs["commands"] = Data.capture_frozen({"build":world.get_build_options(team)})
		result["_planner_unit_facts"] = Data.freeze_owned(planner_unit_inputs)
	for row_value in ([] if keep_actors or publish_ui_menus or not planner_unit_inputs.is_empty() else snapshot.get("units", [])):
		var row: Dictionary = row_value
		if int(row.get("team", 0)) == team and (not restricted or command_ids.has(int(row.get("id", -1)))) and world.entity_is_worker(row):
			row = row.duplicate()
			if not requested_options.is_empty():
				row["command_options"] = worker_build_commands
			elif bool(options.get("include_worker_command_options", true)):
				if not worker_options_ready:
					var scene_worker: Dictionary = options.get("_scene_worker_publication", {})
					if scene_worker.has("commands"):
						worker_build_commands = scene_worker["commands"]
						worker_options = worker_build_commands["build"]
					else: worker_options = world.get_build_options(team)
					if options.has("_scene_worker_publication") and not scene_worker.has("commands"):
						worker_build_commands = Data.capture_frozen({"build":worker_options})
						options["_scene_worker_publication"]["commands"] = worker_build_commands
					worker_options_ready = true
				row["command_options"] = worker_build_commands if options.has("_scene_worker_publication") else {"build": worker_options}
			if include_builder_productivity and String(row.get("movement_domain","land"))=="land":
				var source_worker: Variant=world.find_unit(int(row.get("id",-1)))
				if source_worker!=null:
					var base_worker: Dictionary=source_worker.get("_worker_base_task",{}).get("worker_component",source_worker.get("components",{}).get("worker",{}))
					var rate_key: String=String(source_worker.get("kind",""))+":"+str(float(base_worker.get("work_rate",1.0)))
					if not builder_rates.has(rate_key): builder_rates[rate_key]=world.worker_role_system.expected_task_work_rate(source_worker,"build")
					row["construction_work_rate"]=float(builder_rates[rate_key])
			replacements[int(row.get("id", -1))] = row
		if bool(options.get("include_ai_profiles", false)) and not row.has("ai_profile") and (not restricted or command_ids.has(int(row.get("id", -1)))):
			row = row.duplicate()
			row["ai_profile"] = AiProfile.actor(world, row, team, profile_cache)
		units.append(row)
	if keep_actors: units = snapshot.get("units", [])
	if not publish_ui_menus and options.has("_scene_controls") and options.has("_scene_worker_publication") and not bool(options.get("include_ai_profiles", false)) and not include_builder_productivity:
		options["_scene_controls"].seal_units(units)
	result["units"] = units
	var buildings: Array = []
	var scene_building_fields: Dictionary = options.get("_scene_building_fields", {})
	var ready_buildings: Dictionary = options.get("_scene_ready_buildings", {})
	var all_buildings_ready: bool = options.has("_scene_ready_buildings") and ready_buildings.size() == snapshot["buildings"].size()
	var keep_buildings := all_buildings_ready or (keep_actors and scene_building_fields.is_empty())
	for row_value in ([] if keep_buildings else snapshot.get("buildings", [])):
		var row: Dictionary = row_value
		var building_id := int(row.get("id", -1))
		if ready_buildings.has(building_id):
			buildings.append(row)
			continue
		var deferred: Variant = scene_building_fields.get(building_id)
		if int(row.get("team", 0)) == team and not bool(row.get("last_known", false)) and (not restricted or command_ids.has(int(row.get("id", -1)))):
			var source: Variant = world.find_building(int(row.get("id", -1)))
			if source != null:
				var fields: Dictionary = deferred if deferred is Dictionary else row.duplicate()
				fields["builder_count"] = source.get("builders", {}).size()
				# Private own construction work is finer than visible HP/stages.
				# Long builds can remain below the first HP threshold for minutes.
				if String(source.get("state","complete"))=="foundation":
					fields["construction_progress"]=float(source.get("construction_progress",0.0))
					if include_builder_productivity: fields["construction_required"]=float(source.get("construction_required",1.0))
				if not bool(options.get("skip_builder_reachability_queries", false)) and not bool(options.get("tactical_only",false)) and String(source.get("state", "complete")) == "foundation" and (not bool(options.get("recover_abandoned_foundations_only", false)) or foundation_needs_recovery(source, options.get("foundation_units", units))):
					fields["reachable_builder_ids"] = world.reachable_builder_ids(source)
				if not bool(options.get("tactical_only",false)):
					fields["command_options"] = building_command_options(world,source,team,options,options.get("foundation_units",units),profile_cache)
				if bool(options.get("include_ai_profiles", false)):
					fields["ai_drop_site"] = world.entity_has_behavior_tag(source, "drop_site")
					if fields["ai_drop_site"] and source.get("footprint", {}).has("half_size"):
						fields["ai_drop_site_half_size"] = source["footprint"]["half_size"]
					var accepted: Array = []
					for type_id in range(4):
						if world.dropoff_accepts_resource(source, type_id): accepted.append(type_id)
					fields["ai_drop_resources"] = accepted
				if not deferred is Dictionary: row = fields
			replacements[int(row.get("id", -1))] = row
		if deferred is Dictionary:
			row = options["_scene_controls"].compose_building(row, deferred, buildings.size())
			replacements[building_id] = row
		if bool(options.get("include_ai_profiles", false)) and not row.has("ai_profile") and (not restricted or command_ids.has(int(row.get("id", -1)))):
			row = row.duplicate()
			row["ai_profile"] = AiProfile.actor(world, row, team, profile_cache)
		buildings.append(row)
	if keep_buildings: buildings = snapshot.get("buildings", [])
	if all_buildings_ready: buildings = options["_scene_controls"].seal_completed_buildings(buildings)
	elif options.has("_scene_controls"): buildings = options["_scene_controls"].seal_buildings(buildings)
	result["buildings"] = buildings
	for category in ([] if keep_actors or select_in_view else ["control_units", "control_buildings"]):
		if snapshot.has(category):
			var controls: Array = []
			for row in snapshot[category]:
				controls.append(replacements.get(int(row.get("id", -1)), row))
			result[category] = controls
	_observe(probe, prefix + ".commands", started)
	if bool(options.get("skip_spatial_queries", false)): return result
	started = Time.get_ticks_usec() if probe != null else 0
	var navigation: Dictionary = options.get("_published_navigation", {})
	if not options.has("_published_navigation") and bool(options.get("include_navigation", true)):
		navigation = world.ai_navigation_knowledge.snapshot(world, world.get_fog_of_war(), team, probe)
	result["navigation"] = navigation
	if bool(options.get("include_ai_profiles", false)):
		result["gatherer_limits_by_kind"] = world.data_repository.gatherer_limits_by_kind
		var visible: Dictionary = {}
		var fog = world.get_fog_of_war()
		for id in options.get("ai_memory_positions", {}):
			if fog.state_at_world(team, Vector2(options["ai_memory_positions"][id])) == 2: visible[int(id)] = true
		result["ai_visible_memory_locations"] = visible
	_observe(probe, prefix + ".navigation", started)
	started = Time.get_ticks_usec() if probe != null else 0
	var site_filter: Callable = options.get("build_site_filter", Callable())
	if site_filter.is_valid() and not available_kinds.is_empty():
		if bool(options.get("build_site_filter_in_worker", false)):
			# Demand depends only on these legal facts and the captured AI state.
			# Leave it to the existing planner worker instead of holding the source
			# tick while it scans resources and scores every production option.
			result["build_site_filter_in_worker"] = true
		elif bool(options.get("build_site_filter_snapshot", false)):
			available_kinds = site_filter.call(available_kinds, units, buildings, result.get("player_state", {}), navigation, result)
		elif bool(options.get("build_site_filter_navigation", false)):
			available_kinds = site_filter.call(available_kinds, units, buildings, result.get("player_state", {}), navigation)
		else:
			available_kinds = site_filter.call(available_kinds, units, buildings, result.get("player_state", {}))
	_observe(probe, prefix + ".demand_filter", started)
	started = Time.get_ticks_usec() if probe != null else 0
	var sites: Dictionary = {}
	if bool(options.get("defer_build_sites", false)) and world.has_method("capture_ai_build_site_queries"):
		if bool(options.get("defer_site_capture", false)): result["_pending_build_site_kinds"] = available_kinds
		else: result["build_site_queries"] = capture_deferred_sites(world, result, available_kinds, options)
		result["build_site_candidate_filter"] = options.get("build_site_candidate_filter", Callable()).is_valid()
	elif not requested_kinds.is_empty():
		sites = requested_build_sites(world, tick, team, available_kinds, options, units, buildings)
	elif bool(options.get("include_build_sites", true)):
		sites = world.get_mixed_domain_build_sites(team)
	result["build_sites"] = sites
	_observe(probe, prefix + ".build_sites", started)
	return result

static func capture_deferred_sites(world, snapshot: Dictionary, kinds: Array, options: Dictionary) -> Array:
	return world.capture_ai_build_site_queries(int(snapshot["observer_team"]), kinds, int(snapshot["tick"]), maxi(0, int(options.get("build_site_cache_ticks", 0))), maxi(1, int(options.get("maximum_build_sites_per_kind", 4))), maxi(1, int(options.get("build_site_search_radius", 12))), options.get("preferred_build_sites", {}), options.get("strict_preferred_build_site_kinds", []), maxf(0.0, float(options.get("minimum_structure_gap", 0.0))))


static func _observe(probe, metric: String, started: int) -> void:
	if probe != null:
		probe.observe_microseconds(metric, Time.get_ticks_usec() - started)


static func requested_production_options(world, building: Dictionary, team: int, requests: Array) -> Dictionary:
	var result := {"train": [], "research": []}
	var lineage: Array = building.get("unit_lineage", [int(building.get("source_unit_id", -1))])
	var building_id := int(building.get("id", -1))
	var seen_units: Dictionary = {}
	var seen_technologies: Dictionary = {}
	for request_value in requests:
		var request: Dictionary = request_value
		if not lineage.has(int(request.get("producer_source_unit_id", -1))):
			continue
		if String(request.get("type", "")) == "unit":
			var kind := String(request.get("runtime_alias", ""))
			if not kind.is_empty() and not seen_units.has(kind):
				result["train"].append(world.get_unit_production_availability(building_id, team, kind))
				seen_units[kind] = true
		elif String(request.get("type", "")) == "technology":
			var technology_id := int(request.get("source_id", -1))
			if technology_id >= 0 and not seen_technologies.has(technology_id):
				result["research"].append(world.get_research_availability(building_id, team, technology_id))
				seen_technologies[technology_id] = true
	return result


static func append_planning_research_options(world, presentation_building: Dictionary, source_building: Dictionary, team: int, technology_ids: Array) -> void:
	var command_options: Dictionary = presentation_building.get("command_options", {})
	var research_options: Array = command_options.get("research", [])
	var known: Dictionary = {}
	for option_value in research_options:
		known[int(option_value.get("technology_id", -1))] = true
	for technology_id_value in technology_ids:
		var technology_id := int(technology_id_value)
		if technology_id <= 0 or known.has(technology_id):
			continue
		var option: Dictionary = world.get_research_availability(int(source_building.get("id", -1)), team, technology_id)
		if String(option.get("reason", "")) in ["wrong_research_location", "invalid_research_building", "technology_disabled", "already_researched", "already_researching"]:
			continue
		research_options.append(option)
		known[technology_id] = true
	command_options["research"] = research_options
	presentation_building["command_options"] = command_options


static func foundation_needs_recovery(building: Dictionary, units: Array) -> bool:
	if not building.get("builders", {}).is_empty():
		return false
	var building_id := int(building.get("id", -1))
	var team := int(building.get("team", 0))
	return not units.any(func(unit): return int(unit.get("team", 0)) == team and float(unit.get("hp", 0.0)) > 0.0 and String(unit.get("task", "")) == "build" and int(unit.get("target_building_id", -1)) == building_id)


static func economic_production_options(world, building: Dictionary, team: int) -> Dictionary:
	var empty := {"train": [], "research": []}
	if String(building.get("state", "complete")) != "complete" or not world.data_repository.is_configured():
		return empty
	var queue: Array = building.get("production_queue", [])
	if queue.size() >= 2 or (not queue.is_empty() and (String(queue[0].get("order_type", "unit")) != "unit" or String(queue[0].get("status", "")) == "blocked_population")):
		return empty
	var building_id := int(building.get("id", -1))
	if not queue.is_empty():
		# The economic planner can only extend a unit queue with the same kind.
		var option: Dictionary = world.get_unit_production_availability(building_id, team, String(queue[0].get("kind", "")))
		return {"train": [option] if String(option.get("reason", "")) != "unit_unavailable" else [], "research": []}
	return {"train": world.get_unit_production_options(building_id, team), "research": world.get_research_options(building_id, team)}


static func requested_build_sites(world, tick: int, team: int, kinds: Array, options: Dictionary, units: Array = [], buildings: Array = []) -> Dictionary:
	if kinds.is_empty():
		return {}
	var maximum := maxi(1, int(options.get("maximum_build_sites_per_kind", 4)))
	var radius := maxi(1, int(options.get("build_site_search_radius", 12)))
	var age := maxi(0, int(options.get("build_site_cache_ticks", 0)))
	var preferred: Dictionary = options.get("preferred_build_sites", {})
	var strict: Array = options.get("strict_preferred_build_site_kinds", [])
	var gap := maxf(0.0, float(options.get("minimum_structure_gap", 0.0)))
	var candidate_filter: Callable = options.get("build_site_candidate_filter", Callable())
	if not candidate_filter.is_valid():
		return world.get_cached_local_build_sites(team, kinds, tick, age, maximum, radius, preferred, strict, gap) if age > 0 and world.has_method("get_cached_local_build_sites") else world.get_local_build_sites(team, kinds, maximum, radius, preferred, strict, gap)
	var result: Dictionary = {}
	for kind_value in kinds:
		var kind := String(kind_value)
		var sites: Dictionary = world.get_cached_local_build_sites(team, [kind], tick, age, maximum, radius, preferred, strict, gap) if age > 0 and world.has_method("get_cached_local_build_sites") else world.get_local_build_sites(team, [kind], maximum, radius, preferred, strict, gap)
		if sites.has(kind):
			result[kind] = sites[kind]
			if bool(candidate_filter.call(kind, sites[kind], units, buildings)):
				break
	return result

# The actor/queue key is shared by a pinned capture and its private rule cache.
# The preparation owner invalidates rules on catalog, technology, army or request
# changes. Current stock is always repriced; UI callers never receive this cache.
static func building_command_options(world, source: Dictionary, team: int, options: Dictionary, units: Array, profile_cache: Dictionary) -> Dictionary:
	var cache: Dictionary = options.get("_ai_command_options_cache",{})
	var queue: Array = source.get("production_queue",[])
	var first: Dictionary = queue[0] if not queue.is_empty() else {}
	var key := [String(source.get("kind","")),int(source.get("team",0)),String(source.get("state","complete")),float(source.get("hp",0.0)) > 0.0,source.get("unit_lineage",[int(source.get("source_unit_id",-1))]),queue.size(),first.get("kind",""),first.get("order_type","unit"),first.get("status","")]
	if options.has("_ai_command_options_cache") and cache.has(key):
		if options.has("_scene_rule_counters"):
			var counts: Dictionary = options["_scene_rule_counters"]
			counts["generation_hits"] = int(counts.get("generation_hits", 0)) + 1
		var retained: Dictionary = cache[key]
		Data._retain_immutable(retained)
		return retained
	var rules: Dictionary = options.get("_ai_command_rule_cache",{})
	if not rules.is_empty() and rules["entries"].has(key):
		if options.has("_scene_rule_counters"):
			var counts: Dictionary = options["_scene_rule_counters"]
			counts["retained_hits"] = int(counts.get("retained_hits", 0)) + 1
		var previous: Dictionary = rules["entries"][key]
		var certificate: Dictionary = rules.get("price_bounds", {}).get(key, {})
		var priced := _price_command_rules(world,team,previous,certificate)
		if not is_same(priced,previous): _remember_command_rules(rules,key,priced)
		if options.has("_ai_command_options_cache") and cache.size() < MAX_COMMAND_RULE_ENTRIES: cache[key] = priced
		Data._retain_immutable(priced)
		return priced
	var result: Dictionary
	if options.has("_scene_rule_counters"):
		var counts: Dictionary = options["_scene_rule_counters"]
		counts["rule_captures"] = int(counts.get("rule_captures", 0)) + 1
	if bool(options.get("requested_production_only",false)):
		result = requested_production_options(world,source,team,options.get("production_requests",[]))
	elif bool(options.get("economic_production_options_only",false)):
		result = economic_production_options(world,source,team)
	else:
		var building_id := int(source["id"])
		var include_locked := not bool(options.get("include_ai_profiles", false))
		result = {"train": world.get_unit_production_options(building_id, team), "research": world.get_research_options(building_id, team, include_locked)}
	var technologies: Array = options.get("planning_technology_ids",[])
	if not technologies.is_empty():
		var row := {"command_options":result}
		append_planning_research_options(world,row,source,team,technologies)
		result = row["command_options"]
	if bool(options.get("include_ai_profiles",false)):
		result = AiProfile.decorate_options(world,result,team,units,profile_cache)
	if (options.has("_ai_command_options_cache") and cache.size() < MAX_COMMAND_RULE_ENTRIES) or not rules.is_empty():
		result = Data.capture_frozen(result)
		if options.has("_ai_command_options_cache") and cache.size() < MAX_COMMAND_RULE_ENTRIES: cache[key] = result
		if not rules.is_empty() and not result.is_empty(): _remember_command_rules(rules,key,result)
	return result

static func _price_command_rules(world, team: int, template: Dictionary, certificate: Variant = null) -> Dictionary:
	return price_command_rules(world, team, template, ["train", "research"], certificate)


static func price_command_rules(world, team: int, template: Dictionary, categories: Array, certificate: Variant = null) -> Dictionary:
	var stocks: Dictionary = world.economy_system.resource_stockpiles_by_team.get(team, {})
	if certificate is Dictionary and is_same(certificate.get("template"), template) and int(certificate.get("team", -1)) == team and certificate.get("categories", []) == categories:
		var valid := true
		for resource_id in certificate["lower"]:
			if int(stocks.get(resource_id, 0)) < int(certificate["lower"][resource_id]): valid = false; break
		if valid:
			for resource_id in certificate["upper"]:
				if int(stocks.get(resource_id, 0)) >= int(certificate["upper"][resource_id]): valid = false; break
		if valid:
			certificate["hits"] = int(certificate.get("hits", 0)) + 1
			if compare_price_bounds and int(certificate.get("comparisons", 0)) < 128 and int(certificate["hits"]) % 16 == 0:
				certificate["comparisons"] = int(certificate.get("comparisons", 0)) + 1
				if price_command_rules(world, team, template, categories) != template:
					certificate["mismatches"] = int(certificate.get("mismatches", 0)) + 1
					push_error("Command affordability changed inside retained price bounds")
			return template
	var result := template.duplicate()
	var changed := false
	for category in categories:
		var next: Array = []
		var category_changed := false
		for previous in template.get(category,[]):
			var option: Dictionary = previous
			# Queue shape is part of the retained key. Technology/building failures
			# retain their original precedence; only affordability changes here.
			if String(previous.get("reason","")) in ["","insufficient_resources"]:
				var accepted: bool = world.economy_system.can_afford(team,previous.get("cost",{}))
				var reason := "" if accepted else "insufficient_resources"
				if accepted != bool(previous.get("accepted",false)) or reason != String(previous.get("reason","")):
					option = previous.duplicate()
					option["accepted"] = accepted
					option["reason"] = reason
					option.make_read_only()
					category_changed = true
			next.append(option)
		if category_changed:
			next.make_read_only()
			result[category] = next
			changed = true
	if not changed:
		result = template
	else:
		# Original children belong to a validated immutable template. New
		# children change scalar flags only.
		result.make_read_only()
		Data._retain_immutable(result)
	if certificate is Dictionary:
		_certify_price_bounds(result, categories, stocks, team, certificate)
	return result

static func _certify_price_bounds(template: Dictionary, categories: Array, stocks: Dictionary, team: int, certificate: Dictionary) -> void:
	# Above the lower bounds all accepted commands stay affordable. For each
	# rejected command one deficient resource supplies an exclusive upper
	# bound. Stock changes inside this region cannot change any result.
	var lower: Dictionary = {}
	var upper: Dictionary = {}
	for category in categories:
		for option in template.get(category, []):
			if String(option.get("reason", "")) not in ["", "insufficient_resources"]: continue
			var cost: Dictionary = option.get("cost", {})
			if bool(option.get("accepted", false)):
				for resource_id in cost:
					var id := int(resource_id)
					lower[id] = maxi(int(lower.get(id, 0)), int(cost[resource_id]))
			else:
				var witness := false
				for resource_id in cost:
					var id := int(resource_id)
					var required := int(cost[resource_id])
					if int(stocks.get(id, 0)) < required:
						upper[id] = mini(int(upper.get(id, required)), required)
						witness = true
						break
				if not witness:
					certificate.clear()
					return
	certificate["template"] = template
	certificate["categories"] = categories.duplicate()
	certificate["team"] = team
	certificate["lower"] = lower
	certificate["upper"] = upper
	certificate["captures"] = int(certificate.get("captures", 0)) + 1

static func _remember_command_rules(cache: Dictionary, key: Array, value: Dictionary) -> void:
	var bytes := var_to_bytes(value).size() + var_to_bytes(key).size() + 96
	if bytes > MAX_COMMAND_RULE_BYTES: return
	if cache["entries"].has(key):
		cache["bytes"] -= cache["sizes"][key]
		cache["entries"].erase(key)
		cache["sizes"].erase(key)
	while not cache["entries"].is_empty() and (cache["entries"].size() >= MAX_COMMAND_RULE_ENTRIES or int(cache["bytes"]) + bytes > MAX_COMMAND_RULE_BYTES):
		var expired = cache["entries"].keys()[0]
		cache["bytes"] -= cache["sizes"][expired]
		cache["entries"].erase(expired)
		cache["sizes"].erase(expired)
		cache.get("price_bounds", {}).erase(expired)
	# A lineage array in the live actor can change on upgrade. Dictionary keys
	# must own their immutable copy rather than retain that mutable array.
	var frozen_key: Array = Data.capture_frozen({"key":key})["key"]
	cache["entries"][frozen_key] = value
	cache["sizes"][frozen_key] = bytes
	if not cache.has("price_bounds"): cache["price_bounds"] = {}
	if not cache["price_bounds"].has(frozen_key): cache["price_bounds"][frozen_key] = {}
	cache["bytes"] += bytes
	Data._retain_immutable(value)
