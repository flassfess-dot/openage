class_name RoRFormationGroup
extends RefCounted

const Geometry := preload("res://scripts/formation_geometry.gd")
const Assignment := preload("res://scripts/formation_assignment.gd")

var group_id: int
var member_ids: Array[int] = []
var anchor: Vector2
var forward: Vector2
var formation_type: String
var preferred_formation_type: String
var spacing: float
var slots: Array = []
var assignments: Dictionary = {}
var state: String = "ASSEMBLE"
var state_ticks: int = 0
var hold_until_tick: int = -1
var lifecycle_revision: int = 0
var last_transition_reason: String = "created"
var slot_constraint_mode: String = "soft"
var maximum_slot_error: float = INF
var policy: Dictionary = {"orientation": "route"}
var engagement_forward: Vector2 = Vector2.ZERO
var route: Array[Vector2] = []
var corridor_modes: Array[String] = []
var required_corridor_width: int = 1
var has_compression: bool = false
var march_anchor: Vector2 = Vector2.ZERO
var march_speed: float = 0.0
var order_kind: String = "move"
var deployed_columns: int = 0


func _init(id: int, members: Array[int], world_anchor: Vector2, world_forward: Vector2, type: String, slot_spacing: float = 1.0) -> void:
	group_id = id
	member_ids = members.duplicate()
	member_ids.sort()
	anchor = world_anchor
	march_anchor = world_anchor
	forward = world_forward.normalized() if world_forward.length_squared() > 0.0001 else Vector2(0.0, -1.0)
	engagement_forward = forward
	formation_type = type if Geometry.ALL.has(type) else Geometry.BLOCK
	preferred_formation_type = formation_type
	spacing = maxf(0.1, slot_spacing)
	rebuild_slots()


func rebuild_slots() -> void:
	slots.clear()
	assignments.clear()
	var local := Geometry.local_slots(member_ids.size(), formation_type, spacing)
	var world := Geometry.world_slots(local, anchor, forward)
	for index in range(member_ids.size()):
		var slot := {"slot_id": index, "local": local[index], "world": world[index], "capacity_radius": spacing * 0.5, "protected_layout": formation_type == Geometry.BLOCK, "forward": forward}
		slots.append(slot)
		assignments[member_ids[index]] = index


func assign_units(units: Array, previous_assignments: Dictionary = {}) -> void:
	assignments = Assignment.assign(units, slots, previous_assignments)


func slot_for(entity_id: int) -> Dictionary:
	var index := int(assignments.get(entity_id, -1))
	return slots[index] if index >= 0 and index < slots.size() else {}


func set_reserved_home(slot: Dictionary, position: Vector2) -> void:
	var axis: Vector2 = slot.get("forward", forward)
	var right := Vector2(axis.y, -axis.x)
	var local := Vector2(slot["local"])
	if slot["world"] == position and position.is_equal_approx(anchor + right * local.x + axis * local.y): return
	var offset := position - anchor
	slot["world"] = position
	slot["local"] = Vector2(offset.dot(right), offset.dot(axis))


func exchange_assignments(first_id: int, second_id: int) -> void:
	assert(assignments.has(first_id) and assignments.has(second_id))
	var first_slot := int(assignments[first_id])
	assignments[first_id] = assignments[second_id]
	assignments[second_id] = first_slot
	lifecycle_revision += 1
