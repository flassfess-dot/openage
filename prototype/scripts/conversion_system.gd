class_name RoRConversionSystem
extends RefCounted

const AnimationController := preload("res://scripts/animation_controller.gd")
const CombatRules := preload("res://scripts/combat_rules.gd")
const EntityComponents := preload("res://scripts/entity_components.gd")
const OrderPipeline := preload("res://scripts/order_pipeline.gd")

const MONOTHEISM_TECHNOLOGY_ID: int = 19
const BASE_RECHARGE_RATE: float = 2.0
const MARTYRDOM_RESOURCE_ID: int = 57

var world_ref: WeakRef
var world:
	get:
		return world_ref.get_ref() if world_ref != null else null


func _init(simulation_world) -> void:
	world_ref = weakref(simulation_world)


func component(entity: Dictionary) -> Dictionary:
	return entity.get("components", {}).get("conversion", {})


func is_converter(entity: Dictionary) -> bool:
	return bool(component(entity).get("enabled", false))


func assign_command(selected: Array, target_id: int) -> String:
	var target: Variant = world.find_combat_target(target_id)
	if target == null or float(target.get("hp", 0.0)) <= 0.0:
		return "invalid_target"
	var resolved_count := 0
	var last_rejection := "no_eligible_converters"
	for unit in selected:
		if not is_converter(unit):
			continue
		var rejection := validate_target(unit, target)
		if not rejection.is_empty():
			last_rejection = rejection
			continue
		cancel(unit, "new_conversion")
		world.healing_system.cancel(unit, "new_conversion")
		world.release_resource_approach_slot(unit)
		world.release_building_approach_slot(unit)
		world.set_entity_field(unit, "resource_id", -1)
		world.set_entity_field(unit, "gather_stage", "none")
		world.set_entity_field(unit, "target_building_id", int(target_id) if world.find_building(target_id) != null else -1)
		world.set_entity_field(unit, "target_id", target_id)
		world.set_entity_field(unit, "task", "convert")
		world.set_entity_field(unit, "retaliation_target_id", -1)
		world.clear_combat_intent(unit)
		var target_direction: Vector2 = Vector2(target["pos"]) - Vector2(unit["pos"])
		if target_direction.length_squared() > 0.0001:
			world.set_entity_field(unit, "action_facing", world.facing_for_vector(target_direction))
		world.begin_entity_order(unit, "convert", target_id, target["pos"], true)
		rejection = begin(unit, target)
		if not rejection.is_empty():
			last_rejection = rejection
			world.halt_unit(unit, rejection)
			continue
		if is_in_range(unit, target):
			world.transition_entity_order(unit, OrderPipeline.PLAN_PATH)
			world.transition_entity_order(unit, OrderPipeline.MOVE_INTO_RANGE)
			world.transition_entity_order(unit, OrderPipeline.FACE_TARGET)
			resolved_count += 1
		else:
			var destination: Variant = conversion_destination(unit, target)
			if destination != null and world.assign_unit_destination(unit, destination, false):
				resolved_count += 1
			else:
				last_rejection = "target_unreachable"
				finish_conversion(unit, last_rejection)
	return "" if resolved_count > 0 else last_rejection


func conversion_destination(converter: Dictionary, target: Dictionary) -> Variant:
	if world.find_building(int(target.get("id", -1))) != null:
		converter["target_building_id"] = int(target.get("id", -1))
		return world.reserve_building_approach_slot(converter, target)
	return Vector2(target.get("pos", converter.get("pos", Vector2.ZERO)))


func finish_conversion(converter: Dictionary, reason: String) -> void:
	cancel(converter, reason)
	world.release_building_approach_slot(converter)
	world.release_unit_destination(converter)
	world.set_entity_field(converter, "target_id", -1)
	converter["target_building_id"] = -1
	world.set_entity_field(converter, "task", "idle")
	converter["diagnostic_reason"] = "conversion_complete:%s" % reason
	world.complete_entity_order(converter, reason)
	world.restore_formation_facing(converter)


func apply_martyrdom(selected: Array) -> String:
	var completed := 0
	var last_rejection := "no_eligible_martyr"
	for unit in selected:
		if not is_converter(unit):
			continue
		var rejection := perform_martyrdom(unit)
		if rejection.is_empty():
			completed += 1
		else:
			last_rejection = rejection
	return "" if completed > 0 else last_rejection


func validate_target(converter: Dictionary, target: Variant, require_faith: bool = true) -> String:
	if not is_converter(converter):
		return "not_a_converter"
	if float(converter.get("hp", 0.0)) <= 0.0:
		return "converter_unavailable"
	var conversion := component(converter)
	if require_faith and float(conversion.get("faith", 0.0)) + 0.0001 < float(conversion.get("max_faith", 100.0)):
		return "faith_depleted"
	if not target is Dictionary or float(target.get("hp", 0.0)) <= 0.0:
		return "invalid_target"
	var converter_team := int(converter.get("team", 0))
	var target_team := int(target.get("team", 0))
	if target_team <= 0:
		return "unconvertible_gaia"
	if world.are_teams_allied(converter_team, target_team):
		return "friendly_target"
	var source_unit_id := int(target.get("source_unit_id", -1))
	# The original conversion command excludes walls, Town Centers, Wonders,
	# artifacts and ruins. The Bronze Town Center has its own DAT record.
	if source_unit_id in [71, 109, 158, 159, 163, 276] or String(target.get("kind", "")) == "wall" or world.entity_has_behavior_tag(target, "wonder"):
		return "conversion_immune"
	var target_is_building: bool = world.find_building(int(target.get("id", -1))) != null
	if (target_is_building or is_converter(target)) and not world.technology_system.is_researched(converter_team, MONOTHEISM_TECHNOLOGY_ID):
		return "monotheism_required"
	return ""


func range_for(converter: Dictionary, target: Dictionary) -> float:
	if world.find_building(int(target.get("id", -1))) != null:
		return maxf(0.0, float(component(converter).get("building_range", 1.0)))
	return maxf(0.0, float(converter.get("attack_range", 0.0)))


func is_in_range(converter: Dictionary, target: Dictionary) -> bool:
	return CombatRules.edge_distance(converter, target) <= range_for(converter, target) + 0.0001


func resistance_multiplier(_converter: Dictionary, target: Dictionary) -> float:
	var team := int(target.get("team", 0))
	# EMPIRESX checks the owner's civilization before the target's class.
	# The civilization ID is retained when the Full Tech Tree is selected.
	if int(world.civilization_by_team.get(team, 0)) == 16:
		return 0.25
	var resistance: Dictionary = target.get("components", {}).get("conversion_resistance", {})
	var source_id := int(target.get("source_unit_id", -1))
	if int(resistance.get("source_unit_id", -2)) == source_id:
		return maxf(0.0, float(resistance.get("chance_multiplier", 1.0))) * maxf(0.0, float(resistance.get("civilization_multiplier", 1.0)))
	# Pre-parity saves and upgraded units can carry the former class's policy.
	var source: Dictionary = world.object_record_by_id(source_id, team)
	return EntityComponents.conversion_class_multiplier(int(source.get("unit_class", -1)), target.get("behavior_tags", []), String(target.get("movement_domain", "land")))


func success_chance_for(converter: Dictionary, target: Dictionary) -> float:
	var conversion := component(converter)
	return clampf(float(conversion.get("base_success_chance", 0.30)) * float(conversion.get("chance_multiplier", 1.0)) * resistance_multiplier(converter, target), 0.0, 1.0)


func recharge_rate_for(converter: Dictionary) -> float:
	var team := int(converter.get("team", 0))
	return world.technology_system.rule_resource_value(team, 35, BASE_RECHARGE_RATE)


func advance_faith(converter: Dictionary, delta: float) -> void:
	if not is_converter(converter):
		return
	var conversion := component(converter)
	var rate: float
	if conversion.has("recharge_rate"):
		rate = maxf(0.0, float(conversion["recharge_rate"]))
	else:
		# Compatibility for older save records. Current entities are initialized
		# and refreshed at technology-change boundaries by SimulationWorld.
		rate = recharge_rate_for(converter)
		conversion["recharge_rate"] = rate
	if bool(conversion.get("active", false)):
		return
	var maximum := float(conversion.get("max_faith", 100.0))
	var faith := minf(maximum, float(conversion.get("faith", 0.0)) + maxf(0.0, delta) * rate)
	var faith_changed := not conversion.has("faith") or typeof(conversion["faith"]) != TYPE_FLOAT or faith != float(conversion["faith"])
	conversion["faith"] = faith
	if faith_changed:
		world.entity_mutations.mark_ui_control_changed(world, converter)


func advance_unit_order(converter: Dictionary, delta: float, result: Dictionary) -> void:
	result["moving"] = false
	result["animation_state"] = AnimationController.IDLE
	result["attack_target"] = null
	var target = world.find_combat_target(int(converter.get("target_id", -1)))
	var rejection := validate_target(converter, target, false)
	if not rejection.is_empty():
		finish_conversion(converter, rejection)
	elif not world.is_entity_visible_to(int(converter.get("team", 0)), target):
		finish_conversion(converter, "target_lost")
	elif not is_in_range(converter, target):
		var destination: Variant = conversion_destination(converter, target)
		if destination == null:
			finish_conversion(converter, "target_unreachable")
		else:
			world.ensure_navigation_destination(converter, destination)
			result["moving"] = world.move_unit(converter, delta)
	else:
		world.release_unit_destination(converter)
		world.transition_entity_order(converter, OrderPipeline.FACE_TARGET)
		world.face_unit_toward(converter, Vector2(target.get("pos", converter.get("pos", Vector2.ZERO))))
		world.transition_entity_order(converter, OrderPipeline.PERFORM_ACTION)
		result["animation_state"] = AnimationController.CONVERT
		var conversion_result := advance_conversion(converter, target, delta)
		if conversion_result == "success":
			finish_conversion(converter, "conversion_succeeded")
		elif conversion_result != "pending":
			finish_conversion(converter, conversion_result)


func begin(converter: Dictionary, target: Dictionary) -> String:
	var rejection := validate_target(converter, target)
	if not rejection.is_empty():
		return rejection
	var conversion := component(converter)
	conversion["active"] = true
	conversion["target_id"] = int(target.get("id", -1))
	conversion["chant_elapsed"] = 0.0
	conversion["chants"] = 0
	world.emit_domain_event("conversion_started", {
		"converter_id": int(converter.get("id", -1)),
		"target_id": int(target.get("id", -1)),
		"team": int(converter.get("team", 0)),
	})
	return ""


func advance_conversion(converter: Dictionary, target: Dictionary, delta: float) -> String:
	var rejection := validate_target(converter, target, false)
	if not rejection.is_empty():
		return rejection
	var conversion := component(converter)
	if not bool(conversion.get("active", false)) or int(conversion.get("target_id", -1)) != int(target.get("id", -1)):
		return "conversion_not_active"
	if int(conversion.get("chants", 0)) == 0 and float(conversion.get("chant_elapsed", 0.0)) == 0.0:
		world.reveal_ranged_attacker(converter, target)
		world.notify_under_attack(converter, target)
	conversion["chant_elapsed"] = float(conversion.get("chant_elapsed", 0.0)) + maxf(0.0, delta)
	var interval := maxf(0.1, float(conversion.get("chant_interval", 1.5)))
	while float(conversion.get("chant_elapsed", 0.0)) + 0.0001 >= interval:
		conversion["chant_elapsed"] = float(conversion["chant_elapsed"]) - interval
		conversion["chants"] = int(conversion.get("chants", 0)) + 1
		var chant_count := int(conversion["chants"])
		world.reveal_ranged_attacker(converter, target)
		world.notify_under_attack(converter, target)
		world.emit_domain_event("conversion_chant", {
			"converter_id": int(converter.get("id", -1)),
			"target_id": int(target.get("id", -1)),
			"chant": chant_count,
		})
		var minimum := maxi(1, int(conversion.get("min_chants", 3)))
		if chant_count < minimum:
			continue
		var maximum := maxi(minimum, int(conversion.get("max_chants", 100)))
		var chance := success_chance_for(converter, target)
		if chant_count < maximum and world.simulation_rng.randf() >= chance:
			continue
		var old_team := int(target.get("team", 0))
		var new_team := int(converter.get("team", 0))
		if not world.transfer_entity_ownership(target, new_team, int(converter.get("id", -1))):
			return "ownership_transfer_failed"
		conversion["faith"] = 0.0
		world.entity_mutations.mark_ui_control_changed(world, converter)
		complete(converter)
		world.emit_domain_event("conversion_succeeded", {
			"converter_id": int(converter.get("id", -1)),
			"target_id": int(target.get("id", -1)),
			"old_team": old_team,
			"new_team": new_team,
			"chants": chant_count,
			"chance": chance,
		})
		return "success"
	return "pending"


func complete(converter: Dictionary) -> void:
	var conversion := component(converter)
	conversion["active"] = false
	conversion["target_id"] = -1
	conversion["chant_elapsed"] = 0.0
	conversion["chants"] = 0


func cancel(converter: Dictionary, reason: String = "cancelled") -> void:
	if not is_converter(converter):
		return
	var conversion := component(converter)
	var was_active := bool(conversion.get("active", false))
	var target_id := int(conversion.get("target_id", -1))
	complete(converter)
	if was_active:
		world.emit_domain_event("conversion_cancelled", {
			"converter_id": int(converter.get("id", -1)),
			"target_id": target_id,
			"reason": reason,
		})


func validate_martyrdom(converter: Dictionary) -> String:
	if not is_converter(converter) or float(converter.get("hp", 0.0)) <= 0.0:
		return "no_eligible_martyr"
	if world.get_resource_amount(int(converter.get("team", 0)), MARTYRDOM_RESOURCE_ID) <= 0:
		return "martyrdom_not_researched"
	var conversion := component(converter)
	if String(converter.get("task", "")) != "convert" or not bool(conversion.get("active", false)):
		return "martyrdom_requires_conversion"
	if OrderPipeline.phase(converter) != OrderPipeline.PERFORM_ACTION:
		return "martyrdom_conversion_not_started"
	var target = world.find_unit(int(conversion.get("target_id", -1)))
	if target == null or float(target.get("hp", 0.0)) <= 0.0:
		return "invalid_martyrdom_target"
	if is_converter(target):
		return "martyrdom_priest_immune"
	var rejection := validate_target(converter, target, false)
	if not rejection.is_empty():
		return rejection
	if not is_in_range(converter, target):
		return "martyrdom_conversion_not_started"
	return ""


func perform_martyrdom(converter: Dictionary) -> String:
	var rejection := validate_martyrdom(converter)
	if not rejection.is_empty():
		return rejection
	var conversion := component(converter)
	var target: Dictionary = world.find_unit(int(conversion.get("target_id", -1)))
	var converter_id := int(converter.get("id", -1))
	var old_team := int(target.get("team", 0))
	var new_team := int(converter.get("team", 0))
	if not world.transfer_entity_ownership(target, new_team, converter_id):
		return "ownership_transfer_failed"
	complete(converter)
	world.emit_domain_event("martyrdom_succeeded", {
		"converter_id": converter_id,
		"target_id": int(target.get("id", -1)),
		"old_team": old_team,
		"new_team": new_team,
	})
	world.set_entity_field(converter, "hp", 0.0)
	world.begin_death(converter)
	return ""
