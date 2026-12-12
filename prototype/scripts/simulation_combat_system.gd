class_name RoRSimulationCombatSystem
extends RefCounted

const AnimationController := preload("res://scripts/animation_controller.gd")
const CombatRules := preload("res://scripts/combat_rules.gd")
const EntityComponents := preload("res://scripts/entity_components.gd")
const FormationCombat := preload("res://scripts/formation_combat.gd")
const Footprint := preload("res://scripts/footprint.gd")
const OrderPipeline := preload("res://scripts/order_pipeline.gd")
const ProjectileMotion := preload("res://scripts/projectile_motion.gd")
const Garrison := preload("res://scripts/tower_garrison.gd")

const MELEE_CONTACT_ALLOWANCE := 0.12
const MELEE_WINDUP_ALLOWANCE := 0.45
const PROJECTILE_WINDUP_ALLOWANCE := 0.9
const MELEE_PURSUIT_LOOKAHEAD := 0.25
const MELEE_PURSUIT_MAX_LEAD := 0.4

var world_ref: WeakRef
var world:
	get:
		return world_ref.get_ref() if world_ref != null else null
var projectiles: Array = []
var resolved_projectiles: Array = []
var projectile_research_by_team: Dictionary = {}
var ground_target_buffer := {
	"id": -1,
	"pos": Vector2.ZERO,
	"hp": 1.0,
	"footprint_radius": 0.0,
	"elevation": 0.0,
	"attack_ground": true,
}


func _init(simulation_world) -> void:
	world_ref = weakref(simulation_world)


func reset() -> void:
	projectiles.clear()
	resolved_projectiles.clear()
	projectile_research_by_team.clear()


func can_attack_ground(unit: Dictionary) -> bool:
	var combat: Dictionary = unit.get("components", {}).get("combat", {})
	return bool(unit.get("combat_enabled", false)) and int(combat.get("projectile_id", unit.get("projectile_id", -1))) >= 0 and float(combat.get("blast_range", unit.get("blast_range", 0.0))) > 0.0


func attack_ground_target(position: Vector2) -> Dictionary:
	return _ground_target(position).duplicate()


func _ground_target(position: Vector2) -> Dictionary:
	ground_target_buffer["pos"] = position
	ground_target_buffer["elevation"] = world.elevation_at(position)
	return ground_target_buffer


func assign_command_attack_ground(selected: Array, target: Vector2) -> bool:
	var ground_target := _ground_target(target)
	var resolved_count := 0
	for unit in selected:
		if not can_attack_ground(unit):
			continue
		world.conversion_system.cancel(unit, "new_order")
		world.healing_system.cancel(unit, "new_order")
		world.release_resource_approach_slot(unit)
		world.release_building_approach_slot(unit)
		world.set_entity_field(unit, "gather_stage", "none")
		world.set_entity_field(unit, "resource_id", -1)
		world.set_entity_field(unit, "target_building_id", -1)
		world.set_entity_field(unit, "task", "attack_ground")
		world.set_entity_field(unit, "target_id", -1)
		world.clear_combat_intent(unit)
		world.set_entity_field(unit, "combat_destination", FormationCombat.destination(unit, ground_target))
		world.set_entity_field(unit, "retaliation_target_id", -1)
		world.begin_entity_order(unit, "attack_ground", -1, target, true)
		if CombatRules.is_in_range(unit, ground_target):
			world.release_unit_destination(unit)
			world.transition_entity_order(unit, OrderPipeline.PLAN_PATH)
			world.transition_entity_order(unit, OrderPipeline.MOVE_INTO_RANGE)
			resolved_count += 1
		elif world.assign_unit_destination(unit, Vector2(unit["combat_destination"])):
			resolved_count += 1
		else:
			world.halt_unit(unit, "no_path")
	return resolved_count > 0


func assign_command_attack(selected: Array, target_id: int, policy: Dictionary = {}) -> bool:
	var target: Variant = world.find_combat_target(target_id)
	if target == null or target["hp"] <= 0.0:
		return false
	var huntable: bool = world.entity_has_behavior_tag(target, "huntable")
	for candidate in selected:
		if not world.entity_is_worker(candidate):
			continue
		if huntable:
			world.worker_role_system.apply(candidate, world.worker_role_system.profile_for_hunt(candidate, target), true)
			candidate["pending_hunt_target_id"] = target_id
			world.configure_unit_combat_awareness(candidate)
		else:
			world.worker_role_system.clear(candidate)
			candidate["pending_hunt_target_id"] = -1
	selected = selected.filter(func(entity): return bool(entity.get("combat_enabled", false)))
	var mobile_attackers: Array = selected.filter(func(entity): return not world.entity_is_static(entity))
	if not mobile_attackers.is_empty():
		FormationCombat.assign_slots(mobile_attackers, target)
	var resolved_count := 0
	for unit in selected:
		var static_attacker: bool = world.entity_is_static(unit)
		if not static_attacker:
			world.conversion_system.cancel(unit, "new_order")
			world.healing_system.cancel(unit, "new_order")
		var autonomous := bool(policy.get("autonomous", false))
		var previous_task := String(unit.get("task", "idle"))
		if autonomous and previous_task != "attack" and previous_task in ["move", "attack_move", "gather"]:
			world.notify_entity_changed(unit)
			unit["combat_resume"] = {
				"task": previous_task,
				"destination": unit.get("destination", unit.get("pos", Vector2.ZERO)),
			}
			if previous_task == "gather":
				# Capture the work state before the command clears it below.
				unit["combat_resume"]["resource_id"] = int(unit.get("resource_id", -1))
				unit["combat_resume"]["gather_stage"] = String(unit.get("gather_stage", ""))
				unit["combat_resume"]["target_building_id"] = int(unit.get("target_building_id", -1))
		elif not autonomous:
			world.set_entity_field(unit, "combat_resume", {})
			world.set_entity_field(unit, "combat_pursuit", not huntable and not static_attacker)
		world.set_entity_field(unit, "combat_unseen_ticks", 0)
		unit.erase("combat_target_memory")
		world.release_resource_approach_slot(unit)
		world.release_building_approach_slot(unit)
		world.set_entity_field(unit, "gather_stage", "none")
		world.set_entity_field(unit, "resource_id", -1)
		world.set_entity_field(unit, "target_building_id", -1)
		world.destination_reservations.release(int(unit["id"]))
		world.set_entity_field(unit, "reserved_destination", null)
		world.set_entity_field(unit, "task", "attack")
		world.set_entity_field(unit, "target_id", target_id)
		world.set_entity_field(unit, "attack_autonomous", autonomous)
		if int(unit.get("formation_group_id", -1)) >= 0:
			world.set_entity_field(unit, "formation_slot_mode", "released")
		world.set_entity_field(unit, "combat_leash_origin", Vector2(policy.get("leash_origin", unit.get("pos", Vector2.ZERO))))
		world.set_entity_field(unit, "chase_range", maxf(0.0, float(policy.get("chase_range", unit.get("chase_range", 0.0)))))
		world.set_entity_field(unit, "retaliation_target_id", -1)
		world.set_entity_field(unit, "diagnostic_reason", "target:%s" % String(policy.get("trigger", "explicit")))
		if static_attacker:
			world.set_entity_field(unit, "combat_destination", unit.get("pos", Vector2.ZERO))
		var target_direction: Vector2 = target["pos"] - unit["pos"]
		if not unit.has("master_turn_angle_count") and target_direction.length_squared() > 0.0001:
			world.set_entity_field(unit, "action_facing", world.facing_for_vector(target_direction))
		world.begin_entity_order(unit, "attack", target_id, target["pos"], true)
		if CombatRules.is_in_range(unit, target):
			world.transition_entity_order(unit, OrderPipeline.PLAN_PATH)
			world.transition_entity_order(unit, OrderPipeline.MOVE_INTO_RANGE)
			world.transition_entity_order(unit, OrderPipeline.FACE_TARGET)
			resolved_count += 1
		elif not static_attacker and _approach_attack_target(unit, target):
			resolved_count += 1
		else:
			finish_combat(unit, "target_unreachable")
	if resolved_count > 0 and world.capture_domain_events:
		world.emit_domain_event("target_acquired", {
			"target_id": target_id,
			"unit_ids": selected.map(func(unit): return int(unit.get("id", -1))),
			"autonomous": bool(policy.get("autonomous", false)),
			"trigger": String(policy.get("trigger", "explicit")),
		})
	return resolved_count > 0


func _approach_attack_target(unit: Dictionary, target: Dictionary) -> bool:
	var preferred: Vector2 = unit["combat_approach"]
	var index := int(unit["combat_slot_index"])
	var count := int(unit["combat_slot_count"])
	var direction: Variant = _reachable_attack_side(unit, target, preferred, index, count, true)
	if direction is Vector2 and direction != preferred:
		world.set_entity_field(unit, "combat_approach", direction)
		world.set_entity_field(unit, "combat_destination", FormationCombat.slot_destination(unit, target, direction, index, count))
	return world.assign_unit_destination(unit, unit["combat_destination"])


func can_retry_melee_contact(unit: Dictionary, target: Dictionary) -> bool:
	var approach := Vector2(unit["pos"]) - Vector2(target["pos"])
	return _reachable_attack_side(unit, target, approach.normalized(), 0, 1, false) != null


func _reachable_attack_side(unit: Dictionary, target: Dictionary, preferred: Vector2, index: int, count: int, check_occupants: bool) -> Variant:
	var planner = world.movement_system.knowledge.planner(world, int(unit.get("team", 0)))
	var origin := Vector2(unit["pos"])
	var domain := String(unit.get("movement_domain", "land"))
	var restriction := int(unit.get("terrain_restriction", -1))
	var radius := float(unit.get("footprint_radius", 0.3))
	var first := FormationCombat.slot_destination(unit, target, preferred, index, count)
	if planner.is_position_walkable(first, radius, domain, restriction) and planner.can_reach(origin, first, domain, restriction, radius):
		if not check_occupants or _attack_slot_is_free(unit, target, first, planner): return preferred
	var candidates: Array[Vector2] = []
	var directions: Array[Vector2] = []
	if preferred.is_zero_approx(): preferred = Vector2.LEFT
	# Keep the original combat ring and weapon stand-off. Only its facing
	# changes when the assigned contact lies in water, a building or a crowd.
	for step in range(1, 16):
		var direction := preferred.rotated(TAU * float(step) / 16.0)
		directions.append(direction)
		candidates.append(FormationCombat.slot_destination(unit, target, direction, index, count))
	var walkable: PackedByteArray = planner.position_walkability(candidates, radius, domain, restriction)
	var best_distance := INF
	var best: Variant = null
	for n in range(candidates.size()):
		var point := candidates[n]
		var distance := origin.distance_squared_to(point)
		if walkable[n] == 0 or distance >= best_distance: continue
		if not planner.can_reach(origin, point, domain, restriction, radius): continue
		if not check_occupants: return directions[n]
		if _attack_slot_is_free(unit, target, point, planner):
			best_distance = distance
			best = directions[n]
	return best


func _attack_slot_is_free(unit: Dictionary, target: Dictionary, point: Vector2, planner) -> bool:
	var radius := float(unit.get("footprint_radius", 0.3))
	var domain := String(unit.get("movement_domain", "land"))
	if not world.destination_reservations.can_reserve(int(unit["id"]), point, radius, planner.grid, domain, int(unit.get("terrain_restriction", -1))):
		return false
	var team := int(unit["team"])
	for other in world.query_units_near(point, radius + float(world.spatial_index.maximum_unit_radius) + float(world.spatial_index.maximum_unit_clearance)):
		var other_id := int(other["id"])
		if other_id == int(unit["id"]) or other_id == int(target["id"]): continue
		if float(other.get("hp", 0.0)) <= 0.0 or String(other.get("movement_domain", "land")) != domain: continue
		var distance := Footprint.separation_distance(unit, other)
		if point.distance_squared_to(Vector2(other["pos"])) < distance * distance:
			if int(other.get("team", 0)) == team or world.is_entity_visible_to(team, other): return false
	return true


func finish_combat(unit: Dictionary, reason: String = "target_unavailable") -> void:
	var completed_target_id := int(unit.get("target_id", -1))
	var completed_target: Variant = world.find_combat_target(completed_target_id)
	if bool(unit.get("attack_autonomous", false)) and completed_target_id >= 0 and reason in ["target_lost", "leash_exceeded", "stand_ground_range"]:
		world.set_entity_field(unit, "combat_target_memory", {"target_id": completed_target_id, "until_tick": world.simulation_tick + CombatRules.TARGET_MEMORY_TICKS})
	var waiting_for_carcass: bool = world.entity_is_worker(unit) and int(unit.get("pending_hunt_target_id", -1)) == completed_target_id and completed_target != null and float(completed_target.get("hp", 0.0)) <= 0.0
	var resume: Dictionary = unit.get("combat_resume", {}).duplicate(true)
	world.complete_entity_order(unit, reason)
	world.set_entity_field(unit, "diagnostic_reason", "combat_complete:%s" % reason)
	if reason in ["target_became_allied", "target_unreachable"]:
		world.set_entity_field(unit, "combat_pursuit", false)
	world.set_entity_field(unit, "target_id", -1)
	world.set_entity_field(unit, "combat_role", "")
	world.set_entity_field(unit, "combat_slot_index", -1)
	world.set_entity_field(unit, "combat_slot_count", 0)
	world.set_entity_field(unit, "combat_destination", null)
	compact_attackers_of(completed_target_id)
	world.set_entity_field(unit, "attack_autonomous", false)
	world.set_entity_field(unit, "combat_resume", {})
	world.set_entity_field(unit, "combat_unseen_ticks", 0)
	if world.entity_is_static(unit):
		world.set_entity_field(unit, "task", "idle")
		EntityComponents.sync_dynamic(unit)
		return
	if waiting_for_carcass:
		world.set_entity_field(unit, "task", "idle")
		world.stop_unit_motion(unit)
		return
	if world.entity_is_worker(unit):
		world.set_entity_field(unit, "pending_hunt_target_id", -1)
		world.worker_role_system.clear(unit)
	if bool(unit.get("combat_pursuit", false)):
		world.set_entity_field(unit, "task", "idle")
		world.stop_unit_motion(unit)
		return
	if String(resume.get("task", "")) == "gather":
		# Interrupted work resumes through the authoritative gather command: it
		# re-applies the worker role, approach slot and carried-resource logic.
		var resume_resource_id := int(resume.get("resource_id", -1))
		var resume_resource: Variant = world.find_resource(resume_resource_id)
		if String(resume.get("gather_stage", "")) == "returning" and float(unit.get("carried_amount", 0.0)) > 0.0:
			if world.assign_command_return_resources([unit], int(resume.get("target_building_id", -1))):
				return
		if resume_resource != null and int(resume_resource.get("amount", 0)) > 0:
			world.assign_command_gather([unit], resume_resource_id)
			return
		# The resource is depleted or gone; fall through to idle.
	var formation_home: Variant = unit.get("formation_home")
	if formation_home is Vector2 and int(unit.get("formation_group_id", -1)) >= 0:
		var resume_task := String(resume.get("task", "move"))
		world.set_entity_field(unit, "task", resume_task if resume_task in ["move", "attack_move"] else "move")
		world.set_entity_field(unit, "formation_slot_mode", "soft")
		world.begin_entity_order(unit, unit["task"], -1, formation_home, false)
		# Return through the group's corridor when it compresses: a direct
		# beeline would push the survivor through gates the march reserved.
		# Only the corridor ahead of the survivor is used, never the marched
		# prefix behind it.
		var group: Variant = world.formation_groups_view.get(int(unit.get("formation_group_id", -1)))
		var assigned := false
		var corridor: Array[Vector2] = []
		if group != null and not group.route.is_empty() and bool(group.has_compression):
			var best_index := 0
			var best_distance := INF
			for index in range(group.route.size()):
				var distance := Vector2(unit["pos"]).distance_squared_to(Vector2(group.route[index]))
				if distance < best_distance:
					best_distance = distance
					best_index = index
			for index in range(best_index, group.route.size()):
				corridor.append(Vector2(group.route[index]))
		if not corridor.is_empty():
			assigned = world.assign_unit_waypoints(unit, corridor, formation_home)
		else:
			assigned = world.assign_unit_destination(unit, formation_home)
		if assigned and group != null:
			var slot: Dictionary = group.slot_for(int(unit["id"]))
			if not slot.is_empty():
				group.set_reserved_home(slot, unit["destination"])
				world.set_entity_field(unit, "formation_home", unit["destination"])
		if not assigned:
			world.restore_formation_facing(unit)
	elif String(resume.get("task", "")) in ["move", "attack_move"] and resume.get("destination") is Vector2:
		var resume_task := String(resume["task"])
		var resume_destination: Vector2 = resume["destination"]
		world.set_entity_field(unit, "task", resume_task)
		world.begin_entity_order(unit, resume_task, -1, resume_destination, false)
		if not world.assign_unit_destination(unit, resume_destination):
			world.set_entity_field(unit, "task", "idle")
			world.complete_entity_order(unit, "resume_unreachable")
	else:
		world.set_entity_field(unit, "task", "idle")
		world.stop_unit_motion(unit)
		world.restore_formation_facing(unit)


func release_finished_combat_reservations() -> void:
	for unit in world.unit_activity_registry.ordered_units():
		if String(unit.get("task", "")) != "attack":
			continue
		var target = world.find_combat_target(int(unit.get("target_id", -1)))
		if target == null or float(target.get("hp", 0.0)) <= 0.0:
			world.release_unit_destination(unit)


func compact_attackers_of(target_id: int) -> void:
	if target_id < 0:
		return
	var target: Variant = world.find_combat_target(target_id)
	if target == null or float(target.get("hp", 0.0)) <= 0.0:
		return
	var melee: Array = []
	var has_waiting_attacker := false
	for unit in world.unit_activity_registry.ordered_units():
		if unit.get("task") != "attack" or int(unit.get("target_id", -1)) != target_id or float(unit.get("hp", 0.0)) <= 0.0:
			continue
		if FormationCombat.role_for(unit) == "melee" and not world.entity_is_static(unit):
			melee.append(unit)
			has_waiting_attacker = has_waiting_attacker or int(unit.get("combat_slot_index", -1)) >= FormationCombat.MELEE_CONTACT_SLOTS
	# Only a melee attacker queued behind the contact ring needs the gap.
	if has_waiting_attacker:
		FormationCombat.assign_slots(melee, target)


func advance_projectiles(context: Dictionary) -> void:
	update_projectiles(float(context.get("delta", 0.0)), int(context.get("player_team", 0)))


func advance_static_combatants(context: Dictionary) -> void:
	update_static_combatants(float(context.get("delta", 0.0)), int(context.get("player_team", 0)))


func update_static_combatants(delta: float, player_team: int) -> void:
	for building_value in world.get_buildings():
		var building: Dictionary = building_value
		if float(building.get("hp", 0.0)) <= 0.0:
			world.begin_building_destruction(building)
			continue
		if String(building.get("state", "complete")) != "complete" or not bool(building.get("combat_enabled", false)):
			continue
		world.set_entity_field(building, "cooldown", maxf(0.0, float(building.get("cooldown", 0.0)) - delta))
		var animation_state := AnimationController.IDLE
		var attack_target: Variant = null
		if String(building.get("task", "idle")) == "attack":
			var target = world.find_combat_target(int(building.get("target_id", -1)))
			if target == null or float(target.get("hp", 0.0)) <= 0.0:
				world.finish_combat(building)
			elif world.are_teams_allied(int(building.get("team", 0)), int(target.get("team", 0))):
				world.finish_combat(building, "target_became_allied")
			elif _wait_for_hidden_target(building, target):
				pass
			elif not CombatRules.is_in_range(building, target):
				world.finish_combat(building, "stand_ground_range")
			else:
				if OrderPipeline.phase(building) == OrderPipeline.RECOVER and float(building.get("cooldown", 0.0)) <= 0.0:
					world.restart_entity_order(building)
				world.face_unit_toward(building, Vector2(target.get("pos", building.get("pos", Vector2.ZERO))))
				if float(building.get("cooldown", 0.0)) <= 0.0:
					world.transition_entity_order(building, OrderPipeline.FACE_TARGET)
					world.transition_entity_order(building, OrderPipeline.PERFORM_ACTION)
					animation_state = AnimationController.ATTACK_WINDUP
					attack_target = target
				else:
					world.transition_entity_order(building, OrderPipeline.RECOVER)
					animation_state = AnimationController.ATTACK_RECOVER
		var restart_attack_clip := animation_state == AnimationController.ATTACK_WINDUP and String(building.get("anim_state", "")) == AnimationController.ATTACK_RECOVER
		world.advance_entity_animation(building, animation_state, delta, restart_attack_clip)
		if attack_target != null:
			apply_attack_frame_event(building, attack_target, player_team)
		EntityComponents.sync_dynamic(building)


func advance_unit_order(unit: Dictionary, delta: float, result: Dictionary) -> void:
	result["moving"] = false
	result["animation_state"] = AnimationController.IDLE
	result["attack_target"] = null
	if String(unit.get("task", "")) == "attack_ground":
		_advance_ground_attack_order(unit, delta, result)
	else:
		_advance_target_attack_order(unit, delta, result)


func _advance_ground_attack_order(unit: Dictionary, delta: float, result: Dictionary) -> void:
	var simulation_world = world
	var ground_position: Vector2 = OrderPipeline.current(unit).get("target_position", unit.get("pos", Vector2.ZERO))
	var ground_target := _ground_target(ground_position)
	if not can_attack_ground(unit):
		simulation_world.halt_unit(unit, "attack_ground_unavailable")
	elif not CombatRules.is_in_range(unit, ground_target):
		if String(unit.get("stance", "passive")) == "stand_ground":
			simulation_world.halt_unit(unit, "stand_ground_range")
		else:
			var ground_destination := FormationCombat.destination(unit, ground_target)
			simulation_world.set_entity_field(unit, "combat_destination", ground_destination)
			simulation_world.ensure_navigation_destination(unit, ground_destination)
			if unit.get("path", []).is_empty():
				simulation_world.halt_unit(unit, "no_path")
			else:
				result["moving"] = simulation_world.movement_system.move_unit(unit, delta)
	else:
		if not simulation_world.movement_system.face_unit_toward(unit, ground_position, delta):
			simulation_world.transition_entity_order(unit, OrderPipeline.FACE_TARGET)
			return
		if float(unit.get("cooldown", 0.0)) <= 0.0:
			simulation_world.transition_entity_order(unit, OrderPipeline.FACE_TARGET)
			simulation_world.transition_entity_order(unit, OrderPipeline.PERFORM_ACTION)
			result["animation_state"] = AnimationController.ATTACK_WINDUP
			result["attack_target"] = ground_target
		else:
			simulation_world.transition_entity_order(unit, OrderPipeline.RECOVER)
			result["animation_state"] = AnimationController.ATTACK_RECOVER


func _wait_for_hidden_target(unit: Dictionary, enemy: Dictionary) -> bool:
	if not bool(unit.get("attack_autonomous", false)):
		return false
	if world.is_entity_visible_to(int(unit.get("team", 0)), enemy):
		if int(unit.get("combat_unseen_ticks", 0)) != 0:
			world.set_entity_field(unit, "combat_unseen_ticks", 0)
		return false
	var unseen := int(unit.get("combat_unseen_ticks", 0)) + 1
	world.set_entity_field(unit, "combat_unseen_ticks", unseen)
	if unseen > CombatRules.VISIBILITY_GRACE_TICKS:
		world.finish_combat(unit, "target_lost")
	return true


func _advance_target_attack_order(unit: Dictionary, delta: float, result: Dictionary) -> void:
	var simulation_world = world
	var enemy = simulation_world.find_combat_target(int(unit.get("target_id", -1)))
	if enemy == null or float(enemy.get("hp", 0.0)) <= 0.0:
		simulation_world.finish_combat(unit)
		return
	if simulation_world.are_teams_allied(int(unit.get("team", 0)), int(enemy.get("team", 0))):
		simulation_world.finish_combat(unit, "target_became_allied")
		return
	if _wait_for_hidden_target(unit, enemy):
		_hold_attack_position(unit)
		return
	var stand_ground := not bool(unit.get("combat_pursuit", false)) and String(unit.get("stance", "passive")) == "stand_ground"
	if stand_ground and not CombatRules.is_in_range(unit, enemy):
		simulation_world.finish_combat(unit, "stand_ground_range")
		return
	if bool(unit.get("attack_autonomous", false)) and Vector2(unit.get("combat_leash_origin", unit.get("pos", Vector2.ZERO))).distance_to(Vector2(enemy.get("pos", Vector2.ZERO))) > float(unit.get("chase_range", 0.0)) + 0.0001:
		simulation_world.finish_combat(unit, "leash_exceeded")
		return

	var projectile := int(unit.get("projectile_id", -1)) >= 0
	var mobile_target: bool = not simulation_world.entity_is_static(enemy)
	var melee_contact: bool = mobile_target and not projectile and FormationCombat.role_for(unit) == "melee" and unit.get("movement_domain") == enemy.get("movement_domain")
	var ready := float(unit.get("cooldown", 0.0)) <= 0.0
	var phase := OrderPipeline.phase(unit)
	var winding_up: bool = ready and phase == OrderPipeline.PERFORM_ACTION and unit.get("anim_state") == AnimationController.ATTACK_WINDUP
	var extra_reach := 0.0
	if not stand_ground:
		if melee_contact:
			extra_reach = MELEE_WINDUP_ALLOWANCE if winding_up else MELEE_CONTACT_ALLOWANCE
		elif projectile and mobile_target and winding_up:
			extra_reach = PROJECTILE_WINDUP_ALLOWANCE

	if not CombatRules.is_in_range(unit, enemy, extra_reach):
		var combat_destination := FormationCombat.destination(unit, enemy)
		if melee_contact:
			combat_destination = _melee_pursuit_destination(unit, enemy, combat_destination)
		simulation_world.set_entity_field(unit, "combat_destination", combat_destination)
		simulation_world.movement_system.ensure_navigation_destination(unit, combat_destination, melee_contact)
		if unit["task"] == "attack":
			result["moving"] = simulation_world.movement_system.move_unit(unit, delta)
		return

	_hold_attack_position(unit)
	var facing_target: bool = simulation_world.movement_system.face_unit_toward(unit, enemy["pos"], delta)
	# Small changes in bearing or range do not restart a committed shot or swing.
	if winding_up:
		result["animation_state"] = AnimationController.ATTACK_WINDUP
		result["attack_target"] = enemy
	elif not ready:
		simulation_world.transition_entity_order(unit, OrderPipeline.RECOVER)
		if unit.get("anim_state") in [AnimationController.ATTACK_WINDUP, AnimationController.ATTACK_RECOVER]:
			var duration := float(simulation_world.attack_animation_spec(unit)["duration"])
			if float(unit["anim"]) + delta < duration:
				result["animation_state"] = AnimationController.ATTACK_RECOVER
	else:
		if phase == OrderPipeline.RECOVER:
			simulation_world.restart_entity_order(unit)
		simulation_world.transition_entity_order(unit, OrderPipeline.FACE_TARGET)
		if facing_target:
			simulation_world.transition_entity_order(unit, OrderPipeline.PERFORM_ACTION)
			result["animation_state"] = AnimationController.ATTACK_WINDUP
			result["attack_target"] = enemy


func _hold_attack_position(unit: Dictionary) -> void:
	world.set_entity_field(unit, "actual_velocity", Vector2.ZERO)
	world.set_entity_field(unit, "desired_velocity", Vector2.ZERO)


func _melee_pursuit_destination(unit: Dictionary, target: Dictionary, contact: Vector2) -> Vector2:
	var velocity := Vector2(target.get("actual_velocity", Vector2.ZERO))
	var lead := (velocity * MELEE_PURSUIT_LOOKAHEAD).limit_length(MELEE_PURSUIT_MAX_LEAD)
	if lead.is_zero_approx():
		return contact
	var planner = world.movement_system.knowledge.planner(world, int(unit["team"]))
	var predicted_contact := contact + lead
	if planner.is_segment_walkable(contact, predicted_contact, float(unit["footprint_radius"]), String(unit["movement_domain"]), int(unit["terrain_restriction"])):
		return predicted_contact
	return contact


func apply_attack_frame_event(unit: Dictionary, enemy: Dictionary, player_team: int) -> void:
	if enemy["hp"] <= 0.0:
		return
	var attack_spec: Dictionary = world.attack_animation_spec(unit)
	var event_name := "projectile_release_frame" if unit["projectile_id"] >= 0 else "damage_frame"
	var event_frame := int(attack_spec.get(event_name, 0))
	var frame_duration := maxf(0.001, float(attack_spec.get("frame_rate", 0.1)))
	if not AnimationController.event_reached(unit, event_name, event_frame, frame_duration):
		return
	var damage := 0.0
	# Payload dictionaries are built at the call site, so gate the hot combat
	# emissions on the capture flag instead of relying on the emit-time early-out.
	if world.capture_domain_events:
		world.emit_domain_event("attack", {
			"attacker_id": int(unit["id"]),
			"target_id": int(enemy["id"]),
			"attack_state": unit.get("presentation_state_overrides", {}).get(AnimationController.ATTACK_WINDUP, "attack"),
			"ranged": int(unit.get("projectile_id", -1)) >= 0,
		})
	if int(unit.get("projectile_id", -1)) >= 0 or float(unit.get("attack_range", 0.0)) > 1.5:
		world.reveal_ranged_attacker(unit, enemy)
		world.notify_under_attack(unit, enemy)
	if int(unit.get("projectile_id", -1)) >= 0:
		var count := 1 + Garrison.extra_arrows(world, unit)
		for index in range(count):
			spawn_projectile(unit, enemy, (float(index) - float(count - 1) * 0.5) * 0.14)
	else:
		var combat: Dictionary = unit.get("components", {}).get("combat", {})
		var blast_range := maxf(0.0, float(combat.get("blast_range", unit.get("blast_range", 0.0))))
		_restore_damage_fields(unit)
		var source: Dictionary = {}
		if blast_range > 0.0:
			source = world.object_record_by_id(int(unit.get("source_unit_id", -1)), int(unit.get("team", 0)))
		var original_blast := float(source.get("combat", {}).get("blast_range", 0.0)) > 0.0
		var candidates: Array = [enemy]
		if original_blast:
			candidates = _blast_candidates(Vector2(enemy["pos"]), blast_range, int(source.combat.blast_level_offence))
		elif blast_range > 0.0:
			candidates = world.query_combat_entities_near(Vector2(enemy["pos"]), blast_range)
		var source_context: Dictionary = world.combat_source_context(unit)
		var friendly_fire := bool(combat.get("friendly_fire", false))
		for candidate_value in candidates:
			var candidate: Dictionary = candidate_value
			if float(candidate.get("hp", 0.0)) <= 0.0:
				continue
			if original_blast and candidate.id == unit.id:
				continue
			var owner_only := original_blast and int(combat.get("unit_class", -1)) in [24, 35]
			var protected: bool = candidate.team == unit.team if owner_only else world.are_teams_allied(int(unit.get("team", 0)), int(candidate.get("team", 0)))
			if not friendly_fire and protected:
				continue
			var impact_damage := CombatRules.entity_damage(unit, candidate, 1.0, _terrain_damage_multiplier(candidate))
			if unit.has("service_weapon"): impact_damage += preload("res://scripts/expedition.gd").bonus_damage(unit)
			impact_damage = _apply_impact_damage(candidate, impact_damage, source_context, -1, player_team)
			if int(candidate.get("id", -1)) == int(enemy.get("id", -2)):
				damage = impact_damage
	world.set_entity_field(unit, "cooldown", maxf(0.1, unit["attack_period"]))
	world.transition_entity_order(unit, OrderPipeline.RECOVER)
	world.set_entity_field(unit, "last_damage", damage)


func restore_captured_projectile(attacker: Dictionary) -> void:
	if not bool(attacker.get("technology_locked", false)) or attacker.has("captured_projectile_rules"):
		return
	var projectile_id := int(attacker.get("projectile_id", -1))
	if projectile_id < 0:
		return
	# Pre-existing saves kept the upgrades known at capture on the unit.
	# Rebuild the projectile replacement and guidance independently of the
	# former owner's subsequent research.
	var smart_modes: Dictionary = {}
	for technology_id in attacker.get("components", {}).get("technology", {}).get("researched_ids", []):
		for effect in world.technology_system.effect_commands(int(technology_id)):
			var source_id := int(effect["attr_a"])
			if int(effect["type_id"]) == 3 and source_id == projectile_id:
				projectile_id = int(effect["attr_b"])
			elif int(effect["attr_c"]) == 19:
				smart_modes[source_id] = float(effect["attr_d"]) > 0.0
	attacker["captured_projectile_rules"] = {"unit_id": projectile_id, "predictive": smart_modes.get(projectile_id, false)}


func projectile_research(attacker: Dictionary) -> Dictionary:
	var base_id := int(attacker.get("projectile_id", -1))
	var team := int(attacker.get("team", 0))
	var revision: int = world.technology_system.revision(team)
	var state: Dictionary = world.technology_system.team_states[team]
	var cached: Dictionary = projectile_research_by_team.get(team, {})
	if cached.is_empty() or cached["revision"] != revision or not is_same(cached["state"], state):
		var smart_modes: Dictionary = {}
		for effect in state["entity_effects"]:
			if int(effect.get("attr_c", -1)) == 19:
				smart_modes[int(effect["attr_a"])] = float(effect["attr_d"]) > 0.0
		cached = {"revision": revision, "state": state, "smart_modes": smart_modes, "by_id": {}}
		projectile_research_by_team[team] = cached
	if bool(attacker.get("technology_locked", false)):
		restore_captured_projectile(attacker)
		var captured: Dictionary = attacker.get("captured_projectile_rules", {})
		var retained_id := int(captured.get("unit_id", base_id))
		return {"unit_id": retained_id, "predictive": bool(captured.get("predictive", false)) or bool(cached["smart_modes"].get(retained_id, false))}
	if not cached["by_id"].has(base_id):
		var resolved_id: int = world.technology_system.resolved_unit_id(team, base_id)
		cached["by_id"][base_id] = {"unit_id": resolved_id, "predictive": cached["smart_modes"].get(resolved_id, false)}
	return cached["by_id"][base_id]


func spawn_projectile(attacker: Dictionary, target: Dictionary, lateral_offset: float = 0.0) -> Dictionary:
	var researched := projectile_research(attacker)
	var projectile_unit_id := int(researched["unit_id"])
	var projectile_source: Dictionary = world.object_record_by_id(projectile_unit_id, int(attacker.get("team", 0)))
	var projectile_entity_id: int = world.entity_id_sequence.next()
	var combat: Dictionary = attacker.get("components", {}).get("combat", {})
	var projectile_spec: Dictionary = projectile_source.get("projectile", {})
	var speed := maxf(0.001, float(projectile_source.get("speed", 8.0)))
	var accuracy := int(combat.get("accuracy", 100))
	var weapon_offset: Array = combat.get("weapon_offset", [0.0, 0.0, 0.0])
	var spawn := ProjectileMotion.spawn_position(attacker, target["pos"], weapon_offset)
	if lateral_offset != 0.0:
		var forward := (Vector2(target["pos"]) - Vector2(attacker["pos"])).normalized()
		spawn += Vector2(-forward.y, forward.x) * lateral_offset
	var ground_attack := bool(target.get("attack_ground", false))
	var predictive_aim := bool(projectile_spec.get("smart_mode", false)) or bool(researched["predictive"]) or bool(combat.get("ballistics", false))
	var aim: Dictionary = {"position": Vector2(target["pos"]), "roll": 0, "accurate": true} if ground_attack else ProjectileMotion.aim_position(int(attacker.get("id", -1)), spawn, target, speed, predictive_aim, accuracy, projectile_entity_id)
	var destination: Vector2 = aim["position"]
	var launch_height := float(weapon_offset[2]) if weapon_offset.size() > 2 else 0.0
	var projectile_radius := 0.1
	var radius_values: Array = projectile_source.get("geometry", {}).get("radius", [])
	if not radius_values.is_empty():
		projectile_radius = maxf(float(radius_values[0]), float(radius_values[1]) if radius_values.size() > 1 else 0.0)
	var attacker_source: Dictionary = world.object_record_by_id(int(attacker.get("source_unit_id", -1)), int(attacker.get("team", 0)))
	var source_blast_level := int(attacker_source.get("combat", {}).get("blast_level_offence", 3))
	var original_blast := float(attacker_source.get("combat", {}).get("blast_range", 0.0)) > 0.0
	var projectile := {
		"id": projectile_entity_id,
		"kind": "projectile",
		"projectile_unit_id": projectile_unit_id,
		"team": int(attacker.get("team", 0)),
		"source_id": int(attacker.get("id", -1)),
		"building_damage_floor": CombatRules.building_damage_floor(int(attacker.get("source_unit_id", -1)), int(attacker_source.get("unit_class", -1))),
		"source_is_worker": world.entity_is_worker(attacker),
		"target_id": int(target.get("id", -1)),
		"attack_ground": ground_attack,
		"pos": spawn,
		"previous_pos": spawn,
		"origin": spawn,
		"target_position": destination,
		"initial_target_position": target["pos"],
		"origin_elevation": float(attacker.get("elevation", world.elevation_at(attacker["pos"]))),
		"target_elevation": float(target.get("elevation", world.elevation_at(target["pos"]))),
		"elevation": float(attacker.get("elevation", 0.0)) + launch_height,
		"visual_height": launch_height,
		"launch_height": launch_height,
		"speed": speed,
		"arc": float(projectile_spec.get("arc", 0.0)),
		"smart_mode": predictive_aim,
		"source_smart_mode": bool(projectile_spec.get("smart_mode", false)),
		"guidance": "predictive" if predictive_aim else "ballistic",
		"accuracy": accuracy,
		"accuracy_roll": int(aim["roll"]),
		"accurate": bool(aim["accurate"]),
		"attacks": combat.get("attacks", []).duplicate(true),
		"base_damage": float(attacker.get("attack_damage", 1.0)),
		"blast_range": maxf(0.0, float(combat.get("blast_range", attacker.get("blast_range", 0.0)))),
		"friendly_fire": bool(combat.get("friendly_fire", false)),
		"blast_level": source_blast_level if original_blast else -1,
		"blast_falloff": String(combat.get("blast_falloff", "none")),
		# Resolve from the projectile DAT, including upgrades and old saves whose
		# combat component predates impact presentation metadata.
		"impact_effect_graphic_id": int(projectile_source.get("graphics", {}).get("death", combat.get("impact_effect_graphic_id", -1))),
		"damages_trees": source_blast_level <= 1 and float(attacker.get("blast_range", 0.0)) > 0.0,
		"radius": projectile_radius,
		"total_distance": spawn.distance_to(destination),
		"elapsed": 0.0,
		"active": true,
		"hit": false,
		"direct_hit": false,
		"hit_target_ids": [],
		"damage": 0.0,
	}
	if world.field_service_enabled and attacker.get("kind") == "tower":
		projectile["service_crew"] = preload("res://scripts/expedition.gd").garrison_shooters(world, attacker)
	if attacker.has("service_weapon"):
		projectile["service_damage"] = preload("res://scripts/expedition.gd").bonus_damage(attacker)
	projectiles.append(projectile)
	world.emit_domain_event("entity_created", {
		"entity_id": projectile_entity_id,
		"entity_category": "projectile",
		"kind": "projectile",
		"team": int(attacker.get("team", 0)),
		"source_id": int(attacker.get("id", -1)),
	})
	return projectile


func update_projectiles(delta: float, player_team: int) -> void:
	var active_projectiles: Array = []
	for projectile in projectiles:
		if not bool(projectile.get("active", true)):
			continue
		if not ProjectileMotion.advance(projectile, delta):
			active_projectiles.append(projectile)
			continue
		var target: Variant = world.find_combat_target(int(projectile.get("target_id", -1)))
		var candidates := _impact_candidates(projectile, target)
		for candidate_value in candidates:
			var candidate: Dictionary = candidate_value
			if not _can_damage(projectile, candidate):
				continue
			var impact_damage := _damage_at_impact(projectile, candidate)
			projectile["hit"] = true
			projectile["direct_hit"] = bool(projectile.get("direct_hit", false)) or int(candidate.get("id", -1)) == int(projectile.get("target_id", -2))
			projectile["hit_target_ids"].append(int(candidate.get("id", -1)))
			impact_damage = _apply_impact_damage(candidate, impact_damage, {
				"entity_id": int(projectile.get("source_id", -1)),
				"team": int(projectile.get("team", 0)),
				"is_worker": bool(projectile.get("source_is_worker", false)),
			}, int(projectile["id"]), player_team, projectile.get("service_crew", []))
			projectile["damage"] = float(projectile.get("damage", 0.0)) + impact_damage
		_destroy_trees_at_impact(projectile)
		projectile["impact_position"] = Vector2(projectile["pos"])
		if world.capture_domain_events:
			var source: Dictionary = world.object_record_by_id(int(projectile.get("projectile_unit_id", -1)), int(projectile.get("team", 0)))
			world.emit_domain_event("projectile_impact", {
				"projectile_id": int(projectile["id"]),
				"source_id": int(projectile.get("source_id", -1)),
				"team": int(projectile.get("team", 0)),
				"position": Vector2(projectile["pos"]),
				"elevation": float(projectile.get("target_elevation", 0.0)),
				"impact_effect_graphic_id": int(projectile.get("impact_effect_graphic_id", -1)),
				"flight_graphic_id": int(source.get("graphics", {}).get("idle", -1)),
				"blast_range": float(projectile.get("blast_range", 0.0)),
				"hit_target_ids": projectile.get("hit_target_ids", []).duplicate(),
			})
		projectile["active"] = false
		resolved_projectiles.append(projectile)
		if resolved_projectiles.size() > 100:
			resolved_projectiles.pop_front()
	projectiles.assign(active_projectiles)


func _destroy_trees_at_impact(projectile: Dictionary) -> void:
	if not bool(projectile.get("damages_trees", false)):
		return
	var radius := maxf(0.0, float(projectile.get("blast_range", 0.0)))
	var position := Vector2(projectile["pos"])
	# The cell index contains authoritative resources, including unexplored
	# forest. Work scales with the blast footprint, not the entire map.
	var lower := Vector2i(floori(position.x - radius - 1), floori(position.y - radius - 1))
	var upper := Vector2i(floori(position.x + radius + 1), floori(position.y + radius + 1))
	var source: Dictionary = world.resource_stats("tree")
	for y in range(maxi(0, lower.y), mini(world.map_size.y - 1, upper.y) + 1):
		for x in range(maxi(0, lower.x), mini(world.map_size.x - 1, upper.x) + 1):
			for resource in world.resource_nodes_by_cell.get(y * world.map_size.x + x, []):
				if String(resource.get("kind", "")) != "tree" or int(resource.get("amount", 0)) <= 0:
					continue
				if not _within_original_blast(resource, source, position, radius, int(projectile.get("blast_level", 1))):
					continue
				world.set_entity_field(resource, "amount", 0)
				world.update_resource_state(resource)
				world.emit_domain_event("tree_destroyed", {"resource_id": int(resource["id"]), "projectile_id": int(projectile["id"])})


func _impact_candidates(projectile: Dictionary, target: Variant) -> Array:
	var blast_range := maxf(0.0, float(projectile.get("blast_range", 0.0)))
	if blast_range > 0.0:
		if not projectile.has("blast_level"):
			var shooter = world.find_combat_target(int(projectile.get("source_id", -1)))
			if shooter is Dictionary:
				var source: Dictionary = world.object_record_by_id(int(shooter.get("source_unit_id", -1)), int(shooter.get("team", 0)))
				if float(source.get("combat", {}).get("blast_range", 0.0)) > 0.0:
					projectile["blast_level"] = int(source.combat.blast_level_offence)
		var level := int(projectile.get("blast_level", -1))
		if level >= 0:
			return _blast_candidates(Vector2(projectile["pos"]), blast_range, level)
		return world.query_combat_entities_near(Vector2(projectile["pos"]), blast_range)
	if target == null or float(target.get("hp", 0.0)) <= 0.0 or not bool(projectile.get("accurate", false)):
		return []
	var collision_radius := float(projectile.get("radius", 0.1)) + float(target.get("footprint_radius", 0.3)) + 0.08
	return [target] if Vector2(projectile["pos"]).distance_to(Vector2(target["pos"])) <= collision_radius else []


func _blast_candidates(center: Vector2, radius: float, level: int) -> Array:
	var result: Array = []
	var bounds := Rect2(center - Vector2.ONE * radius, Vector2.ONE * (2.0 * radius))
	for candidate in world.spatial_index.query_aabb(bounds):
		if float(candidate.get("hp", 0)) <= 0 or candidate.has("amount"):
			continue
		var source: Dictionary = world.object_record_by_id(int(candidate.get("source_unit_id", -1)), int(candidate.get("team", 0)))
		if _within_original_blast(candidate, source, center, radius, level):
			result.append(candidate)
	result.sort_custom(func(a, b): return int(a.id) < int(b.id))
	return result


func _within_original_blast(target: Dictionary, source: Dictionary, center: Vector2, radius: float, level: int) -> bool:
	if int(source.get("combat", {}).get("blast_defense_level", 3)) < level:
		return false
	var half_size := Vector2.ONE * float(target.get("footprint_radius", 0.0))
	var dimensions: Array = source.get("geometry", {}).get("radius", [])
	if dimensions.size() >= 2:
		half_size = Vector2(float(dimensions[0]), float(dimensions[1]))
	var offset := ((Vector2(target.pos) - center).abs() - half_size).max(Vector2.ZERO)
	return offset.length_squared() < radius * radius


func _apply_impact_damage(target: Dictionary, damage: float, source_context: Dictionary, projectile_id: int, player_team: int, crew: Array = []) -> float:
	var source_id := int(source_context.get("entity_id", -1))
	var source_team := int(source_context.get("team", 0))
	if world.field_service_enabled:
		if target.has("service_xp"):
			damage = preload("res://scripts/expedition.gd").incoming_damage(target, damage, world.expedition_field.clock_tick)
		preload("res://scripts/expedition.gd").credit_hit(world, target, damage, source_id, source_team, crew)
	world.set_entity_field(target, "hp", target["hp"] - (damage))
	world.set_entity_field(target, "retaliation_target_id", source_id)
	world.refresh_unit_activity(target)
	world.record_attack_distress({"id": source_id, "team": source_team}, target)
	if world.capture_domain_events:
		world.emit_domain_event("hit", {
			"source_id": source_id,
			"target_id": int(target["id"]),
			"projectile_id": projectile_id,
		})
		var damage_payload := {
			"source_id": source_id,
			"target_id": int(target["id"]),
			"amount": damage,
			"remaining_hp": maxf(0.0, float(target["hp"])),
		}
		if projectile_id >= 0:
			damage_payload["projectile_id"] = projectile_id
		world.emit_domain_event("damage", damage_payload)
	if damage > 0.0 and float(target["hp"]) <= 0.0:
		world.begin_entity_death(target, source_context)
		if source_team == player_team and not world.are_teams_allied(source_team, int(target.get("team", 0))):
			world.kills += 1
	EntityComponents.sync_dynamic(target)
	return damage


func _can_damage(projectile: Dictionary, candidate: Dictionary) -> bool:
	if float(candidate.get("hp", 0.0)) <= 0.0:
		return false
	if int(projectile.get("blast_level", -1)) >= 0 and int(candidate.id) == int(projectile.get("source_id", -1)):
		return false
	if bool(projectile.get("friendly_fire", false)):
		return true
	return not world.are_teams_allied(int(projectile.get("team", 0)), int(candidate.get("team", 0)))


func _damage_at_impact(projectile: Dictionary, target: Dictionary) -> float:
	var multiplier := 1.5 if float(target.get("elevation", 0.0)) < float(projectile.get("origin_elevation", 0.0)) else 1.0
	var attacks: Array = projectile.get("attacks", [])
	if not projectile.has("building_damage_floor"):
		var shooter = world.find_combat_target(int(projectile.get("source_id", -1)))
		if shooter is Dictionary:
			_restore_damage_fields(shooter)
			projectile["building_damage_floor"] = CombatRules.building_damage_floor(int(shooter.get("source_unit_id", -1)), int(shooter.components.combat.get("unit_class", -1)))
	var base := CombatRules.damage_from_attacks(attacks, target, multiplier, float(projectile.get("base_damage", 1.0)), float(projectile.get("building_damage_floor", 1.0)), _terrain_damage_multiplier(target))
	return base + float(projectile.get("service_damage", 0.0))


func _restore_damage_fields(entity: Dictionary) -> void:
	var combat: Dictionary = entity.get("components", {}).get("combat", {})
	if combat.has("terrain_defense_restriction") and combat.has("unit_class"):
		return
	var source: Dictionary = world.object_record_by_id(int(entity.get("source_unit_id", -1)), int(entity.get("team", 0)))
	combat["unit_class"] = int(source.get("unit_class", -1))
	combat["terrain_defense_restriction"] = int(source.get("combat", {}).get("terrain_defense_restriction", -2))


func _terrain_damage_multiplier(target: Dictionary) -> float:
	_restore_damage_fields(target)
	var restriction := int(target.get("components", {}).get("combat", {}).get("terrain_defense_restriction", -2))
	if restriction == -1:
		return 1.0
	var grid = world.navigation_grid
	if restriction < 0 or restriction >= grid.terrain_restrictions.size():
		return -1.0
	var terrain_id: int = grid.terrain_id(Vector2i(Vector2(target["pos"]).floor()))
	var factors: Array = grid.terrain_restrictions[restriction].get("accessible_damage_multiplier", [])
	return float(factors[terrain_id]) if terrain_id >= 0 and terrain_id < factors.size() else 1.0
