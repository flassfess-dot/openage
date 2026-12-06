class_name RoRTechnologySystem
extends RefCounted

const AGE_TECHNOLOGY_IDS: Array[int] = [100, 101, 102, 103]

enum PrerequisiteMode { COMPLETED, NEXT_STEP, REACHABLE }
const TRIBUTE_TAX_RESOURCE_ID := 46
const WRITING_TECHNOLOGY_ID := 114

var catalog: Dictionary = {}
var team_states: Dictionary = {}
var revision_by_team: Dictionary = {}
var building_facets_by_age_mask: Dictionary = {}


func configure(object_catalog: Dictionary) -> void:
	catalog = object_catalog
	building_facets_by_age_mask.clear()
	team_states.clear()
	revision_by_team.clear()


func reset() -> void:
	team_states.clear()
	revision_by_team.clear()


func reset_team(team: int) -> void:
	team_states.erase(team)
	revision_by_team.erase(team)


func initialize_team(team: int) -> Array:
	var state := _state(team)
	if state["researched"].has(100):
		return []
	return complete_research(team, 100)


func initialize_rule_resources(team: int, source_values: Array) -> void:
	var values: Dictionary = {}
	for resource_id in range(source_values.size()):
		values[resource_id] = float(source_values[resource_id])
	_state(team)["rule_resources"] = values
	_touch_team(team)


func rule_resource_value(team: int, resource_id: int, fallback: float = 0.0) -> float:
	return float(_state(team)["rule_resources"].get(resource_id, fallback))


func tribute_tax(team: int) -> float:
	return clampf(rule_resource_value(team, TRIBUTE_TAX_RESOURCE_ID, 0.25), 0.0, 1.0)


func trade_profit_multiplier(team: int) -> float:
	# The original trade action checks the ship owner's identity even in Full Tech Tree.
	var state := _state(team)
	return 2.0 if int(state.get("civilization_id", -1)) == 15 else 1.0


func set_team_civilization(team: int, civilization_id: int, bonuses_enabled: bool = true) -> void:
	var state := _state(team)
	state["civilization_id"] = civilization_id
	if bonuses_enabled:
		state.erase("civilization_bonuses_enabled")
	else:
		state["civilization_bonuses_enabled"] = false
	_touch_team(team)


func grants_shared_vision(team: int) -> bool:
	return is_researched(team, WRITING_TECHNOLOGY_ID)


func apply_rule_resource_effect(team: int, resource_id: int, operator: int, value: float) -> float:
	var state := _state(team)
	var current := float(state["rule_resources"].get(resource_id, 0.0))
	var updated := _apply_operator(current, operator, value)
	state["rule_resources"][resource_id] = updated
	_touch_team(team)
	return updated


func technology(technology_id: int) -> Dictionary:
	return catalog.get("technologies", {}).get(String.num_int64(technology_id), {})


func is_player_research(record: Dictionary) -> bool:
	return int(record.get("research_location_id", -1)) >= 0 and int(record.get("research_time", 0)) > 0 and int(record.get("language", {}).get("name_id", 0)) > 0


func effect_commands(technology_id: int) -> Array:
	var record := technology(technology_id)
	var bundle_id := int(record.get("effect_bundle_id", -1))
	if bundle_id < 0:
		return []
	return catalog.get("effect_bundles", {}).get(String.num_int64(bundle_id), {}).get("commands", []).duplicate(true)


func apply_effect_bundle(team: int, effect_bundle_id: int) -> Array:
	if effect_bundle_id < 0:
		return []
	var commands: Array = catalog.get("effect_bundles", {}).get(String.num_int64(effect_bundle_id), {}).get("commands", []).duplicate(true)
	for command_value in commands:
		_register_persistent_effect(team, command_value)
	return commands


func is_researched(team: int, technology_id: int) -> bool:
	return _state(team)["researched"].has(technology_id)


func is_researching(team: int, technology_id: int) -> bool:
	return _state(team)["researching"].has(technology_id)


func prerequisites_met(team: int, technology_id: int) -> bool:
	return _requirement_satisfied(team, technology_id, {})


func direct_prerequisites_met(team: int, technology_id: int) -> bool:
	var record := technology(technology_id)
	return not record.is_empty() and _requirements_met(team, record, {})


func research_predecessors_met(team: int, technology_id: int) -> bool:
	# A missing age or building can lock the next icon. A preceding research
	# must finish before the HUD shows the step that depends on it.
	var record := technology(technology_id)
	return not record.is_empty() and _requirements_met(team, record, {}, PrerequisiteMode.NEXT_STEP)


func can_research(team: int, technology_id: int, research_location_id: int = -1) -> String:
	var record := technology(technology_id)
	if record.is_empty():
		return "unknown_technology"
	if is_researched(team, technology_id):
		return "already_researched"
	if is_researching(team, technology_id):
		return "already_researching"
	if bool(_state(team)["disabled_technologies"].get(technology_id, false)):
		return "technology_disabled"
	var expected_location := int(record.get("research_location_id", -1))
	if research_location_id >= 0 and expected_location >= 0 and research_location_id != expected_location:
		return "wrong_research_location"
	if not _requirements_met(team, record, {}):
		if is_player_research(record) and not _requirements_met(team, record, {}, PrerequisiteMode.REACHABLE):
			return "technology_disabled"
		return "missing_prerequisites"
	return ""


func is_technology_disabled(team: int, technology_id: int) -> bool:
	return bool(_state(team)["disabled_technologies"].get(technology_id, false))


func disable_technology(team: int, technology_id: int) -> void:
	if technology_id >= 0 and not bool(_state(team)["disabled_technologies"].get(technology_id, false)):
		_state(team)["disabled_technologies"][technology_id] = true
		_touch_team(team)


func mark_researching(team: int, technology_id: int) -> void:
	if not _state(team)["researching"].has(technology_id):
		_state(team)["researching"][technology_id] = true
		_touch_team(team)


func cancel_research(team: int, technology_id: int) -> void:
	if _state(team)["researching"].erase(technology_id):
		_touch_team(team)


func complete_research(team: int, technology_id: int) -> Array:
	var state := _state(team)
	state["researching"].erase(technology_id)
	if state["researched"].has(technology_id):
		return []
	state["researched"][technology_id] = true
	_touch_team(team)
	if technology_id in AGE_TECHNOLOGY_IDS:
		state["current_age"] = technology_id
	var commands := effect_commands(technology_id)
	for command_value in commands:
		_register_persistent_effect(team, command_value)
	return commands


func research_cost(team: int, technology_id: int) -> Dictionary:
	var result: Dictionary = {}
	for cost_value in technology(technology_id).get("resource_costs", []):
		var cost: Dictionary = cost_value
		if bool(cost.get("enabled", false)) and int(cost.get("type_id", -1)) >= 0:
			result[int(cost["type_id"])] = int(cost.get("amount", 0))
	for resource_id in _state(team)["technology_cost_modifiers"].get(technology_id, {}):
		var operations: Array = _state(team)["technology_cost_modifiers"][technology_id][resource_id]
		var value := float(result.get(resource_id, 0))
		for operation in operations:
			value = _apply_operator(value, int(operation["operator"]), float(operation["value"]))
		result[resource_id] = maxi(0, roundi(value))
	return result


func research_time(team: int, technology_id: int) -> float:
	var value := float(technology(technology_id).get("research_time", 0.0))
	for operation in _state(team)["technology_time_modifiers"].get(technology_id, []):
		value = _apply_operator(value, int(operation["operator"]), float(operation["value"]))
	return maxf(0.05, value)


func available_technology_ids(team: int, research_location_id: int = -1) -> Array[int]:
	var result: Array[int] = []
	for key in catalog.get("technologies", {}):
		var technology_id := int(key)
		var record: Dictionary = catalog["technologies"][key]
		if not is_player_research(record):
			continue
		if research_location_id >= 0 and int(record.get("research_location_id", -1)) != research_location_id:
			continue
		if can_research(team, technology_id, research_location_id) == "":
			result.append(technology_id)
	result.sort()
	return result


func available_automatic_technology_ids(team: int) -> Array[int]:
	var result: Array[int] = []
	for key in catalog.get("technologies", {}):
		var technology_id := int(key)
		var record: Dictionary = catalog["technologies"][key]
		if not _is_automatic_connector(record, technology_id):
			continue
		if can_research(team, technology_id) == "":
			result.append(technology_id)
	result.sort()
	return result


func _is_automatic_connector(record: Dictionary, technology_id: int) -> bool:
	# RoR expresses both invisible building connectors and named zero-time unit
	# availability entries as technologies. Neither is a player research action:
	# the entire effect bundle only enables objects once its prerequisites exist.
	# Classifying the source semantics keeps this independent of internal type IDs.
	if float(record.get("research_time", 0.0)) > 0.0:
		return false
	if int(record.get("required_technology_count", 0)) <= 0:
		return false
	var commands := effect_commands(technology_id)
	if commands.is_empty():
		return false
	for command_value in commands:
		var command: Dictionary = command_value
		if int(command.get("type_id", -1)) != 2 or int(command.get("attr_a", -1)) < 0:
			return false
	return true


func set_object_enabled(team: int, object_id: int, enabled: bool) -> void:
	var state := _state(team)
	if bool(state["object_availability"].get(object_id, not enabled)) != enabled or not state["object_availability"].has(object_id):
		state["object_availability"][object_id] = enabled
		_touch_team(team)


func disable_scenario_object(team: int, object_id: int) -> void:
	if object_id >= 0 and not bool(_state(team)["scenario_disabled_objects"].get(object_id, false)):
		_state(team)["scenario_disabled_objects"][object_id] = true
		_touch_team(team)


func revision(team: int) -> int:
	_state(team)
	return int(revision_by_team.get(team, 0))


func is_object_enabled(team: int, object_id: int, catalog_default: bool = true) -> bool:
	if bool(_state(team)["scenario_disabled_objects"].get(object_id, false)):
		return false
	return bool(_state(team)["object_availability"].get(object_id, catalog_default))


func starting_technology_ids(team: int, maximum_completed_age: int) -> Array[int]:
	var result: Array[int] = []
	var satisfied := {}
	var pending: Array[int] = []
	for key in catalog.get("technologies", {}):
		var technology_id := int(key)
		if is_technology_disabled(team, technology_id):
			continue
		var record: Dictionary = catalog["technologies"][key]
		if technology_id in AGE_TECHNOLOGY_IDS:
			if technology_id <= maximum_completed_age:
				satisfied[technology_id] = true
		elif int(record.get("research_location_id", -1)) < 0 and int(record.get("required_technology_count", 0)) == 0:
			# Prior-age research is granted even when its building has yet to be constructed.
			satisfied[technology_id] = true
		elif int(record.get("language", {}).get("name_id", 0)) > 0 and int(record.get("research_location_id", -1)) >= 0:
			pending.append(technology_id)
	pending.sort()
	while not pending.is_empty():
		var remaining: Array[int] = []
		for technology_id in pending:
			var record := technology(technology_id)
			var count := 0
			for requirement in record.get("required_technology_ids", []):
				if satisfied.has(int(requirement)):
					count += 1
			if count < int(record.get("required_technology_count", 0)):
				remaining.append(technology_id)
				continue
			satisfied[technology_id] = true
			result.append(technology_id)
		if remaining.size() == pending.size():
			break
		pending = remaining
	return result


func current_age(team: int) -> int:
	return int(_state(team).get("current_age", 100))


func researched_ids(team: int) -> Array[int]:
	var result: Array[int] = []
	for value in _state(team)["researched"].keys():
		result.append(int(value))
	result.sort()
	return result


func persistent_entity_effects(team: int) -> Array:
	return _state(team)["entity_effects"].duplicate(true)


func resolved_unit_id(team: int, source_id: int) -> int:
	var upgrades: Dictionary = _state(team)["unit_upgrades"]
	var resolved := source_id
	var visited: Dictionary = {}
	while upgrades.has(resolved) and not visited.has(resolved):
		visited[resolved] = true
		resolved = int(upgrades[resolved])
	return resolved


func building_graphic_facet(source_id: int, researched) -> int:
	# Only the four age bundles change building facets in RoR. The original
	# replaces the source slot with the target master, including its current
	# facet. A later command can address the same source slot again.
	var mask := 0
	for i in AGE_TECHNOLOGY_IDS.size():
		if researched.has(AGE_TECHNOLOGY_IDS[i]):
			mask |= 1 << i
	if not building_facets_by_age_mask.has(mask):
		var facets := {}
		for i in AGE_TECHNOLOGY_IDS.size():
			if (mask & (1 << i)) == 0:
				continue
			for effect in effect_commands(AGE_TECHNOLOGY_IDS[i]):
				var slot := int(effect.attr_a)
				if int(effect.type_id) == 3 and (facets.has(slot) or facets.has(int(effect.attr_b))):
					facets[slot] = facets.get(int(effect.attr_b), 0)
				elif int(effect.attr_c) == 17:
					facets[slot] = roundi(_apply_operator(float(facets.get(slot, 0)), int(effect.type_id), float(effect.attr_d)))
		building_facets_by_age_mask[mask] = facets
	return int(building_facets_by_age_mask[mask].get(source_id, -1))


func technology_name_id(technology_id: int) -> int:
	return int(technology(technology_id).get("language", {}).get("name_id", 0))


func _requirement_satisfied(team: int, technology_id: int, visiting: Dictionary, mode: PrerequisiteMode = PrerequisiteMode.COMPLETED) -> bool:
	if is_researched(team, technology_id):
		return true
	if visiting.has(technology_id) or is_technology_disabled(team, technology_id):
		return false
	var record := technology(technology_id)
	# Only an empty-effect logical connector (e.g. two Stone Age buildings)
	# can be inferred. A building's completion technology must actually fire.
	if record.is_empty():
		return false
	if mode == PrerequisiteMode.COMPLETED and (int(record.get("technology_type", -1)) != 0 or int(record.get("effect_bundle_id", -1)) >= 0):
		return false
	if mode == PrerequisiteMode.NEXT_STEP and technology_id not in AGE_TECHNOLOGY_IDS and is_player_research(record):
		return false
	visiting[technology_id] = true
	var met := _requirements_met(team, record, visiting, mode)
	visiting.erase(technology_id)
	return met


func _requirements_met(team: int, record: Dictionary, visiting: Dictionary, mode: PrerequisiteMode = PrerequisiteMode.COMPLETED) -> bool:
	var required_count := maxi(0, int(record.get("required_technology_count", 0)))
	if required_count == 0:
		return true
	var satisfied := 0
	for value in record.get("required_technology_ids", []):
		var child_id := int(value)
		if child_id >= 0 and _requirement_satisfied(team, child_id, visiting, mode):
			satisfied += 1
			if satisfied >= required_count:
				return true
	return false


func _register_persistent_effect(team: int, command_value: Variant) -> void:
	var command: Dictionary = command_value
	var state := _state(team)
	var raw_type := int(command.get("type_id", -1))
	var effect_type := raw_type
	var changed := true
	if effect_type in [10, 11, 12, 13, 14, 15, 16]:
		effect_type -= 10
	elif effect_type in [20, 21, 22, 23, 24, 25, 26]:
		effect_type -= 20
	match effect_type:
		0, 4, 5:
			state["entity_effects"].append(command.duplicate(true))
		2:
			state["object_availability"][int(command.get("attr_a", -1))] = int(command.get("attr_b", 0)) != 0
		3:
			state["unit_upgrades"][int(command.get("attr_a", -1))] = int(command.get("attr_b", -1))
		101:
			var technology_id := int(command.get("attr_a", -1))
			var resource_id := int(command.get("attr_b", -1))
			if not state["technology_cost_modifiers"].has(technology_id):
				state["technology_cost_modifiers"][technology_id] = {}
			if not state["technology_cost_modifiers"][technology_id].has(resource_id):
				state["technology_cost_modifiers"][technology_id][resource_id] = []
			state["technology_cost_modifiers"][technology_id][resource_id].append({"operator": 0 if int(command.get("attr_c", 0)) == 0 else 4, "value": float(command.get("attr_d", 0.0))})
		102:
			state["disabled_technologies"][int(command.get("attr_d", -1))] = true
		103:
			var technology_id := int(command.get("attr_a", -1))
			if not state["technology_time_modifiers"].has(technology_id):
				state["technology_time_modifiers"][technology_id] = []
			state["technology_time_modifiers"][technology_id].append({"operator": 0 if int(command.get("attr_c", 0)) == 0 else 4, "value": float(command.get("attr_d", 0.0))})
		_:
			changed = false
	if changed:
		_touch_team(team)


func _state(team: int) -> Dictionary:
	if not team_states.has(team):
		team_states[team] = {
			"researched": {},
			"researching": {},
			"current_age": 100,
			"object_availability": {},
			"scenario_disabled_objects": {},
			"disabled_technologies": {},
			"unit_upgrades": {},
			"entity_effects": [],
			"technology_cost_modifiers": {},
			"technology_time_modifiers": {},
			"rule_resources": {},
		}
		revision_by_team[team] = 0
	return team_states[team]


func _touch_team(team: int) -> void:
	revision_by_team[team] = int(revision_by_team.get(team, 0)) + 1


func _apply_operator(current: float, operator: int, value: float) -> float:
	match operator:
		0:
			return value
		4:
			return current + value
		5:
			return current * value
	return current
