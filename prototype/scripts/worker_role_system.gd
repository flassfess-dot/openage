class_name RoRWorkerRoleSystem
extends RefCounted

const AnimationController := preload("res://scripts/animation_controller.gd")
const CombatRules := preload("res://scripts/combat_rules.gd")

var world_ref: WeakRef
var world:
	get:
		return world_ref.get_ref() if world_ref != null else null


func _init(simulation_world) -> void:
	world_ref = weakref(simulation_world)


func effects_for(worker: Dictionary) -> Array:
	if not bool(worker.get("technology_locked", false)):
		return world.technology_system.persistent_entity_effects(int(worker.get("team", 0)))
	if worker.has("captured_worker_effects"):
		return worker["captured_worker_effects"]
	# Older saves already record the source civilization and research at capture.
	var effects: Array = []
	var original_team := int(worker.get("conversion_origin_team", worker["team"]))
	if not world.full_tech_tree_enabled:
		var bonus_id := int(world.civilization_record(original_team).get("tech_tree_id", -1))
		effects.append_array(world.object_catalog_data.get("effect_bundles", {}).get(str(bonus_id), {}).get("commands", []))
	for tech in worker.get("components", {}).get("technology", {}).get("researched_ids", []):
		effects.append_array(world.technology_system.effect_commands(int(tech)))
	return effects


func restore_task_source(worker: Dictionary) -> void:
	var profile: Dictionary = worker.get("worker_role_profile", {})
	if profile.is_empty():
		return
	var backup: Dictionary = worker.get("_worker_base_task", {})
	if not backup.has("corpse_source_id"):
		# Older saves only switched the attack record when throwing a hunting spear.
		apply(worker, profile)
	else:
		var team := int(worker.get("team", 0))
		var source: Dictionary = world.object_record_by_id(int(profile.get("role_source_unit_id", -1)), team)
		if not source.is_empty():
			_apply_role_death(worker, source)


func _configure_harvest_multiplier(worker: Dictionary, component: Dictionary, commands: Array) -> float:
	for task in commands:
		var multiplier_id := int(task.get("resource_multiplier", -1))
		if int(task.get("type", -1)) == 5 and multiplier_id >= 0:
			var multiplier: float = world.technology_system.rule_resource_value(int(worker["team"]), multiplier_id, 1.0)
			component["harvest_multiplier"] = multiplier
			return multiplier
	return 1.0


func profile_for_resource(worker: Dictionary, resource: Dictionary) -> Dictionary:
	# Borrow configuration only for this synchronous lookup; the selected profile
	# below still owns a deep copy. Copying every task/resource profile first made
	# a burst of gather commands spend milliseconds cloning unrelated settings.
	var worker_runtime: Dictionary = world.data_repository.archetype(String(worker.get("kind", ""))).get("runtime", {})
	var resource_runtime: Dictionary = world.data_repository.archetype(String(resource.get("kind", ""))).get("runtime", {})
	var named_profile := String(resource_runtime.get("worker_profile", ""))
	if not named_profile.is_empty():
		var task_profile: Dictionary = worker_runtime.get("worker_task_profiles", {}).get(named_profile, {})
		if not task_profile.is_empty():
			return task_profile.duplicate(true)
	return profile_for_resource_type(worker, int(resource.get("resource_type_id", -1)))


func profile_for_resource_type(worker: Dictionary, resource_type_id: int) -> Dictionary:
	var worker_runtime: Dictionary = world.data_repository.archetype(String(worker.get("kind", ""))).get("runtime", {})
	return worker_runtime.get("worker_resource_profiles", {}).get(String.num_int64(resource_type_id), {}).duplicate(true)


func profile_for_source(kind: String, source_id: int) -> Dictionary:
	var runtime: Dictionary = world.data_repository.archetype(kind).get("runtime", {})
	for group in ["worker_resource_profiles", "worker_task_profiles"]:
		for profile: Dictionary in runtime.get(group, {}).values():
			if int(profile.get("role_source_unit_id", -1)) == source_id:
				return profile.duplicate(true)
	return {}


func profile_for_task(worker: Dictionary, task_name: String) -> Dictionary:
	var worker_runtime: Dictionary = world.data_repository.archetype(String(worker.get("kind", ""))).get("runtime", {})
	return worker_runtime.get("worker_task_profiles", {}).get(task_name, {}).duplicate(true)


# Read-only forecast of the same role source and own persistent attribute-13
# effects applied below. Querying a future task must not change a live worker.
func expected_task_work_rate(worker: Dictionary, task_name: String) -> float:
	var base: Dictionary=worker.get("_worker_base_task",{}).get("worker_component",worker.get("components",{}).get("worker",{}))
	var fallback:=maxf(0.01,float(base.get("work_rate",1.0)))
	var profile:=profile_for_task(worker,task_name)
	var source_id:=int(profile.get("role_source_unit_id",-1))
	if source_id<0: return fallback
	var source: Dictionary=world.object_record_by_id(source_id,int(worker.get("team",0)))
	if source.is_empty(): return fallback
	var rate:=maxf(0.01,float(source.get("work_rate",1.0)))
	var resolved_id:=int(source.get("unit_id",-1))
	for effect_value in effects_for(worker):
		var effect: Dictionary=effect_value
		if int(effect.get("attr_c",-1))!=13 or not _effect_matches_source(effect,source,resolved_id): continue
		var raw:=int(effect.get("type_id",-1))
		var operation:=raw%10 if raw>=10 and raw<30 else raw
		rate=maxf(0.01,_apply_effect_operator(rate,operation,float(effect.get("attr_d",0.0))))
	return rate


func profile_for_hunt(worker: Dictionary, target: Dictionary) -> Dictionary:
	var target_runtime: Dictionary = world.data_repository.archetype(String(target.get("kind", ""))).get("runtime", {})
	var profile_name := String(target_runtime.get("worker_profile", "hunt"))
	return world.data_repository.archetype(String(worker.get("kind", ""))).get("runtime", {}).get("worker_task_profiles", {}).get(profile_name, {}).duplicate(true)


func apply(worker: Dictionary, profile: Dictionary, _combat_role: bool = false) -> bool:
	return bool(world.mutate_entity(worker, _mutate_apply.bind(worker, profile)))


func _mutate_apply(worker: Dictionary, profile: Dictionary) -> bool:
	if profile.is_empty():
		clear(worker)
		return false
	clear(worker)
	var role_source_id := int(profile.get("role_source_unit_id", -1))
	var role_source: Dictionary = world.object_record_by_id(role_source_id, int(worker.get("team", 0))) if role_source_id >= 0 else {}
	if not role_source.is_empty():
		_apply_task_source(worker, role_source)
	world.set_entity_field(worker, "worker_role_source_unit_id", role_source_id)
	world.set_entity_field(worker, "worker_role_name", String(profile.get("role_name", "")))
	world.set_entity_field(worker, "worker_role_profile", profile.duplicate(true))
	world.set_entity_field(worker, "presentation_state_overrides", _presentation_overrides(profile))
	var identity: Dictionary = worker.get("components", {}).get("identity", {})
	identity["task_source_unit_id"] = role_source_id
	identity["task_source_key"] = String(role_source.get("key", ""))
	if not role_source.is_empty():
		_apply_combat_source(worker, role_source)
	return true


func clear(worker: Dictionary) -> void:
	world.mutate_entity(worker, _mutate_clear.bind(worker))


func _mutate_clear(worker: Dictionary) -> void:
	var previous_combat_enabled := bool(worker.get("combat_enabled", false))
	if worker.has("_worker_base_combat"):
		var backup: Dictionary = worker["_worker_base_combat"]
		for field in ["attack_damage", "attack_period", "attack_range_min", "attack_range", "blast_range", "projectile_id", "combat_enabled", "stance", "acquisition_range", "chase_range"]:
			if backup.has(field):
				world.set_entity_field(worker, String(field), backup[field])
		worker.get("components", {})["combat"] = backup.get("component", {}).duplicate(true)
		worker.erase("_worker_base_combat")
	if worker.has("_worker_base_task"):
		var task_backup: Dictionary = worker["_worker_base_task"]
		world.set_entity_field(worker, "gather_interval", task_backup.get("gather_interval", worker.get("gather_interval", 1.0)))
		world.set_entity_field(worker, "carry_capacity", task_backup.get("carry_capacity", worker.get("carry_capacity", 0.0)))
		for field in ["corpse_source_id", "corpse_duration", "death_duration"]:
			if task_backup.has(field):
				world.set_entity_field(worker, field, task_backup[field])
		var components: Dictionary = worker.get("components", {})
		components["worker"] = task_backup.get("worker_component", {}).duplicate(true)
		components["resource_carrier"] = task_backup.get("carrier_component", {}).duplicate(true)
		worker.erase("_worker_base_task")
	world.set_entity_field(worker, "worker_role_source_unit_id", -1)
	world.set_entity_field(worker, "worker_role_name", "")
	world.set_entity_field(worker, "worker_role_profile", {})
	world.set_entity_field(worker, "presentation_state_overrides", {})
	var identity: Dictionary = worker.get("components", {}).get("identity", {})
	identity.erase("task_source_unit_id")
	identity.erase("task_source_key")
	if bool(worker.get("combat_enabled", false)) != previous_combat_enabled and world != null:
		world.mark_combat_roster_dirty()


func presentation_state(unit: Dictionary, default_state: String) -> String:
	var overrides: Dictionary = unit.get("presentation_state_overrides", {})
	return String(overrides.get(String(unit.get("anim_state", AnimationController.IDLE)), default_state))


func _presentation_overrides(profile: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	var idle_state := String(profile.get("idle_state", ""))
	var move_state := String(profile.get("move_state", ""))
	var attack_state := String(profile.get("attack_state", ""))
	var work_state := String(profile.get("work_state", ""))
	var carry_state := String(profile.get("carry_state", ""))
	var build_state := String(profile.get("build_state", ""))
	var repair_state := String(profile.get("repair_state", ""))
	var death_state := String(profile.get("death_state", ""))
	var corpse_state := String(profile.get("corpse_state", ""))
	if not idle_state.is_empty(): result[AnimationController.IDLE] = idle_state
	if not move_state.is_empty(): result[AnimationController.MOVE] = move_state
	if not attack_state.is_empty():
		result[AnimationController.ATTACK_WINDUP] = attack_state
		result[AnimationController.ATTACK_RECOVER] = attack_state
	if not work_state.is_empty(): result[AnimationController.GATHER] = work_state
	if not carry_state.is_empty(): result[AnimationController.CARRY] = carry_state
	if not build_state.is_empty(): result[AnimationController.BUILD] = build_state
	if not repair_state.is_empty(): result[AnimationController.REPAIR] = repair_state
	if not death_state.is_empty(): result[AnimationController.DIE] = death_state
	if not corpse_state.is_empty(): result[AnimationController.DECAY] = corpse_state
	return result


func _apply_task_source(worker: Dictionary, source: Dictionary) -> void:
	world.mutate_entity(worker, _mutate_apply_task_source.bind(worker, source))


func _mutate_apply_task_source(worker: Dictionary, source: Dictionary) -> void:
	var components: Dictionary = worker.get("components", {})
	var worker_component: Dictionary = components.get("worker", {})
	var carrier_component: Dictionary = components.get("resource_carrier", {})
	worker["_worker_base_task"] = {
		"gather_interval": worker.get("gather_interval", 1.0),
		"carry_capacity": worker.get("carry_capacity", 0.0),
		"corpse_source_id": worker.get("corpse_source_id", -1),
		"corpse_duration": worker.get("corpse_duration", 0.0),
		"death_duration": worker.get("death_duration", 0.1),
		"worker_component": worker_component.duplicate(true),
		"carrier_component": carrier_component.duplicate(true),
	}
	_apply_role_death(worker, source)
	var role_source_id := int(source.get("unit_id", -1))
	var work_rate := maxf(0.01, float(source.get("work_rate", 1.0)))
	var capacity := maxf(0.0, float(source.get("resources", {}).get("capacity", 0.0)))
	for command_value in effects_for(worker):
		var command: Dictionary = command_value
		if not _effect_matches_source(command, source, role_source_id):
			continue
		var raw_type := int(command.get("type_id", -1))
		var effect_type := raw_type % 10 if raw_type >= 10 and raw_type < 30 else raw_type
		match int(command.get("attr_c", -1)):
			13: work_rate = maxf(0.01, _apply_effect_operator(work_rate, effect_type, float(command.get("attr_d", 0.0))))
			14: capacity = maxf(0.0, _apply_effect_operator(capacity, effect_type, float(command.get("attr_d", 0.0))))
	capacity *= _configure_harvest_multiplier(worker, worker_component, source.get("commands", []))
	world.set_entity_field(worker, "gather_interval", 1.0 / work_rate)
	world.set_entity_field(worker, "carry_capacity", capacity)
	worker_component["work_rate"] = work_rate
	worker_component["commands"] = source.get("commands", []).duplicate(true)
	worker_component["task_group"] = int(source.get("links", {}).get("task_group", 0))
	worker_component["drop_site_ids"] = source.get("resources", {}).get("drop_site_ids", []).duplicate()
	carrier_component["capacity"] = capacity


func _apply_role_death(worker: Dictionary, source: Dictionary) -> void:
	world.set_entity_field(worker, "corpse_source_id", int(source.get("links", {}).get("dead_unit_id", -1)))
	world.set_entity_field(worker, "corpse_duration", world.corpse_animation_duration(source, int(worker["team"])))
	world.set_entity_field(worker, "death_duration", world.source_death_animation_duration(source, float(worker.get("death_duration", 0.1))))


func _effect_matches_source(command: Dictionary, source: Dictionary, source_id: int) -> bool:
	var unit_id := int(command.get("attr_a", -1))
	if unit_id >= 0:
		return unit_id == source_id
	var class_id := int(command.get("attr_b", -1))
	return class_id >= 0 and int(source.get("unit_class", -2)) == class_id


func _apply_effect_operator(current: float, effect_type: int, value: float) -> float:
	match effect_type:
		0: return value
		4: return current + value
		5: return current * value
		_: return current


func _apply_combat_source(worker: Dictionary, source: Dictionary) -> void:
	world.mutate_entity(worker, _mutate_apply_combat_source.bind(worker, source))


func _mutate_apply_combat_source(worker: Dictionary, source: Dictionary) -> void:
	if source.is_empty():
		return
	var previous_combat_enabled := bool(worker.get("combat_enabled", false))
	var component: Dictionary = worker.get("components", {}).get("combat", {})
	worker["_worker_base_combat"] = {
		"attack_damage": worker.get("attack_damage", 0.0),
		"attack_period": worker.get("attack_period", 0.0),
		"attack_range_min": worker.get("attack_range_min", 0.0),
		"attack_range": worker.get("attack_range", 0.0),
		"blast_range": worker.get("blast_range", 0.0),
		"projectile_id": worker.get("projectile_id", -1),
		"combat_enabled": worker.get("combat_enabled", false),
		"stance": worker.get("stance", "passive"),
		"acquisition_range": worker.get("acquisition_range", 0.0),
		"chase_range": worker.get("chase_range", 0.0),
		"component": component.duplicate(true),
	}
	var source_combat: Dictionary = source.get("combat", {})
	var attacks: Array = source_combat.get("attacks", []).duplicate(true)
	world.set_entity_field(worker, "attack_damage", CombatRules.primary_attack_damage(attacks))
	world.set_entity_field(worker, "attack_period", float(source_combat.get("attack_period", 0.0)))
	world.set_entity_field(worker, "attack_range_min", float(source_combat.get("range_min", 0.0)))
	world.set_entity_field(worker, "attack_range", float(source_combat.get("range_max", 0.0)))
	world.set_entity_field(worker, "blast_range", float(source_combat.get("blast_range", 0.0)))
	world.set_entity_field(worker, "projectile_id", int(source_combat.get("projectile_id", -1)))
	world.set_entity_field(worker, "combat_enabled", previous_combat_enabled or not attacks.is_empty())
	component["attacks"] = attacks
	component["armors"] = source_combat.get("armors", []).duplicate(true)
	component["base_armor"] = float(source_combat.get("base_armor", 0.0))
	component["attack_period"] = worker["attack_period"]
	component["range_min"] = worker["attack_range_min"]
	component["range_max"] = worker["attack_range"]
	component["blast_range"] = worker["blast_range"]
	component["accuracy"] = int(source_combat.get("accuracy", 0))
	component["projectile_id"] = worker["projectile_id"]
	component["frame_delay"] = int(source_combat.get("frame_delay", 0))
	component["weapon_offset"] = source_combat.get("weapon_offset", [0.0, 0.0, 0.0]).duplicate()
	for command in effects_for(worker):
		var attribute := int(command.get("attr_c", -1))
		if attribute not in [8, 9, 10, 11, 12, 15, 16] or not _effect_matches_source(command, source, int(source["unit_id"])):
			continue
		world.apply_matched_attribute_effect(worker, command)
	if bool(worker.get("combat_enabled", false)) != previous_combat_enabled and world != null:
		world.mark_combat_roster_dirty()
