class_name RoRFormationAssignment

const Roles := preload("res://scripts/formation_roles.gd")

const RETENTION_BONUS: float = 4.0
const SIZE_PENALTY: float = 10000.0
const ROLE_WEIGHT: float = 25.0
# Tactical groups need a minimum-distance assignment when rotating; spatial
# ordering alone produces crossed paths inside a hundred-member block.
const EXACT_ASSIGNMENT_LIMIT: int = 128
# Comparators quantize floats to a fixed grid so equality is transitive (a strict
# weak order); is_equal_approx alone is not transitive at tolerance boundaries.
const ORDER_QUANTUM: float = 1024.0
const ROLE_ORDER := [
	Roles.PRIEST,
	Roles.SIEGE,
	Roles.CAVALRY,
	Roles.HEAVY_INFANTRY,
	Roles.LIGHT_INFANTRY,
	Roles.RANGED,
	Roles.CIVILIAN,
]


static func assign(units: Array, slots: Array, previous_assignments: Dictionary = {}) -> Dictionary:
	if units.is_empty() or slots.is_empty():
		return {}
	var ordered := units.duplicate()
	ordered.sort_custom(func(left, right): return int(left["id"]) < int(right["id"]))
	var count := mini(ordered.size(), slots.size())
	if count > EXACT_ASSIGNMENT_LIMIT:
		return _assign_scalable(ordered, slots, count, previous_assignments)
	var costs: Array = []
	var bounds := Roles.slot_bounds(slots)
	var role_costs: Dictionary = {}
	for row in range(count):
		var row_costs: Array[float] = []
		var unit: Dictionary = ordered[row]
		var role := Roles.unit_role(unit)
		if not role_costs.has(role):
			var prepared := PackedFloat64Array()
			for slot in slots:
				prepared.append(Roles.prepared_slot_cost(role, slot, bounds) * ROLE_WEIGHT)
			role_costs[role] = prepared
		for column in range(count):
			var slot: Dictionary = slots[column]
			var cost: float = unit["pos"].distance_squared_to(slot["world"])
			cost += role_costs[role][column]
			var radius := float(unit.get("footprint_radius", 0.3))
			var capacity := float(slot.get("capacity_radius", INF))
			if radius > capacity:
				cost += SIZE_PENALTY * (radius - capacity + 1.0)
			if int(previous_assignments.get(int(unit["id"]), -1)) == int(slot["slot_id"]) and radius <= capacity:
				cost -= RETENTION_BONUS
			row_costs.append(cost)
		costs.append(row_costs)
	var columns := _hungarian(costs)
	var result: Dictionary = {}
	for row in range(columns.size()):
		result[int(ordered[row]["id"])] = int(slots[columns[row]]["slot_id"])
	return result


static func _assign_scalable(ordered_units: Array, slots: Array, count: int, previous_assignments: Dictionary) -> Dictionary:
	# Hungarian assignment is valuable for small tactical groups but cubic work
	# is not acceptable for the 500-member formations supported by the runtime.
	# Large groups retain valid slots, allocate role bands, then pair members and
	# slots in deterministic spatial order (O(N log N)).
	var slots_by_id: Dictionary = {}
	for slot in slots:
		slots_by_id[int(slot["slot_id"])] = slot
	var result: Dictionary = {}
	var used_slots: Dictionary = {}
	var remaining_units: Array = []
	for index in range(count):
		var unit: Dictionary = ordered_units[index]
		var entity_id := int(unit["id"])
		var previous_slot_id := int(previous_assignments.get(entity_id, -1))
		var previous_slot: Variant = slots_by_id.get(previous_slot_id)
		if previous_slot != null and not used_slots.has(previous_slot_id) and float(unit.get("footprint_radius", 0.3)) <= float(previous_slot.get("capacity_radius", INF)):
			result[entity_id] = previous_slot_id
			used_slots[previous_slot_id] = true
		else:
			remaining_units.append(unit)

	var available_slots: Array = []
	for slot in slots:
		if not used_slots.has(int(slot["slot_id"])):
			available_slots.append(slot)
	var role_units: Dictionary = {}
	for role in ROLE_ORDER:
		role_units[role] = []
	for unit in remaining_units:
		var role := Roles.unit_role(unit)
		if not role_units.has(role):
			role_units[role] = []
		role_units[role].append(unit)
	var middle_y := _slot_middle_y(slots)
	var forward: Vector2 = slots[0].get("forward", Vector2.DOWN)
	var right_axis := Vector2(forward.y, -forward.x)
	var spatial_keys: Dictionary = {}
	for unit in remaining_units:
		var position: Vector2 = unit.get("pos", Vector2.ZERO)
		spatial_keys[int(unit["id"])] = Vector2(position.dot(right_axis), position.dot(forward))
	for role in ROLE_ORDER:
		var members: Array = role_units.get(role, [])
		if members.is_empty():
			continue
		members.sort_custom(func(left, right):
			var left_id := int(left["id"])
			var right_id := int(right["id"])
			var a: Vector2 = spatial_keys[left_id]
			var b: Vector2 = spatial_keys[right_id]
			var ay := _q(a.y)
			var by := _q(b.y)
			if ay != by:
				return ay < by
			var ax := _q(a.x)
			var bx := _q(b.x)
			if ax != bx:
				return ax < bx
			return left_id < right_id)
		# If this role receives every remaining slot, ranking them by role and
		# immediately sorting them spatially again cannot change the assignment.
		if members.size() < available_slots.size():
			var role_keys: Dictionary = {}
			for slot in available_slots:
				var local: Vector2 = slot.get("local", slot.get("world", Vector2.ZERO))
				role_keys[int(slot["slot_id"])] = _layout_slot_key(role, slot, local, middle_y)
			available_slots.sort_custom(func(left, right):
				var a: Vector3 = role_keys[int(left["slot_id"])]
				var b: Vector3 = role_keys[int(right["slot_id"])]
				return _vector3_less(a, b) if a != b else int(left["slot_id"]) < int(right["slot_id"]))
		var take := mini(members.size(), available_slots.size())
		var selected_slots: Array = available_slots.slice(0, take)
		available_slots = available_slots.slice(take)
		selected_slots.sort_custom(_slot_spatial_less)
		for member_index in range(take):
			result[int(members[member_index]["id"])] = int(selected_slots[member_index]["slot_id"])
	# F16: guarantee a total bijection. Any member still unassigned (a role band
	# that ran out of slots, or a role outside ROLE_ORDER) takes the next free
	# slot in stable id order, so no member is left without a slot (eternal TRAVEL).
	var assigned_slot_ids: Dictionary = {}
	for slot_id in result.values():
		assigned_slot_ids[int(slot_id)] = true
	var free_slots: Array = []
	for slot in slots:
		if not assigned_slot_ids.has(int(slot["slot_id"])):
			free_slots.append(slot)
	free_slots.sort_custom(func(left, right): return int(left["slot_id"]) < int(right["slot_id"]))
	var leftover_units: Array = []
	for unit in ordered_units:
		if not result.has(int(unit["id"])):
			leftover_units.append(unit)
	leftover_units.sort_custom(func(left, right): return int(left["id"]) < int(right["id"]))
	for index in range(mini(leftover_units.size(), free_slots.size())):
		result[int(leftover_units[index]["id"])] = int(free_slots[index]["slot_id"])
	return result


static func _slot_middle_y(slots: Array) -> float:
	var minimum_y := INF
	var maximum_y := -INF
	for slot in slots:
		var local: Vector2 = slot.get("local", slot.get("world", Vector2.ZERO))
		minimum_y = minf(minimum_y, local.y)
		maximum_y = maxf(maximum_y, local.y)
	return (minimum_y + maximum_y) * 0.5 if not slots.is_empty() else 0.0


static func _role_slot_less(role: String, left: Dictionary, right: Dictionary, middle_y: float) -> bool:
	var left_local: Vector2 = left.get("local", left.get("world", Vector2.ZERO))
	var right_local: Vector2 = right.get("local", right.get("world", Vector2.ZERO))
	var left_key := _layout_slot_key(role, left, left_local, middle_y)
	var right_key := _layout_slot_key(role, right, right_local, middle_y)
	if left_key != right_key:
		return _vector3_less(left_key, right_key)
	return int(left["slot_id"]) < int(right["slot_id"])


static func _layout_slot_key(role: String, slot: Dictionary, local: Vector2, middle_y: float) -> Vector3:
	if bool(slot.get("protected_layout", false)):
		var depth := maxf(absf(local.x), absf(local.y - middle_y))
		return Vector3(depth if role in [Roles.PRIEST, Roles.SIEGE, Roles.CIVILIAN] else -depth, -local.y, local.x)
	return _role_slot_key(role, local, middle_y)


static func _role_slot_key(role: String, local: Vector2, middle_y: float) -> Vector3:
	match role:
		Roles.HEAVY_INFANTRY, Roles.CAVALRY:
			return Vector3(-local.y, absf(local.x), local.x)
		Roles.RANGED:
			return Vector3(local.y, absf(local.x), local.x)
		Roles.PRIEST:
			return Vector3(absf(local.x), absf(local.y - middle_y), local.y)
		Roles.SIEGE:
			return Vector3(local.y, absf(local.x), local.x)
		Roles.CIVILIAN:
			return Vector3(absf(local.y - middle_y), absf(local.x), local.x)
		_:
			return Vector3(absf(local.y - middle_y), absf(local.x), local.x)


static func _q(value: float) -> int:
	return roundi(value * ORDER_QUANTUM)


static func _vector3_less(left: Vector3, right: Vector3) -> bool:
	var lx := _q(left.x)
	var rx := _q(right.x)
	if lx != rx:
		return lx < rx
	var ly := _q(left.y)
	var ry := _q(right.y)
	if ly != ry:
		return ly < ry
	return _q(left.z) < _q(right.z)


static func _unit_spatial_less(left: Dictionary, right: Dictionary, forward: Vector2 = Vector2.DOWN) -> bool:
	var right_axis := Vector2(forward.y, -forward.x)
	var left_world: Vector2 = left.get("pos", Vector2.ZERO)
	var right_world: Vector2 = right.get("pos", Vector2.ZERO)
	var left_position := Vector2(left_world.dot(right_axis), left_world.dot(forward))
	var right_position := Vector2(right_world.dot(right_axis), right_world.dot(forward))
	var ly := _q(left_position.y)
	var ry := _q(right_position.y)
	if ly != ry:
		return ly < ry
	var lx := _q(left_position.x)
	var rx := _q(right_position.x)
	if lx != rx:
		return lx < rx
	return int(left["id"]) < int(right["id"])


static func _slot_spatial_less(left: Dictionary, right: Dictionary) -> bool:
	var left_position: Vector2 = left.get("local", left.get("world", Vector2.ZERO))
	var right_position: Vector2 = right.get("local", right.get("world", Vector2.ZERO))
	var ly := _q(left_position.y)
	var ry := _q(right_position.y)
	if ly != ry:
		return ly < ry
	var lx := _q(left_position.x)
	var rx := _q(right_position.x)
	if lx != rx:
		return lx < rx
	return int(left["slot_id"]) < int(right["slot_id"])


static func total_distance_squared(units: Array, slots: Array, assignments: Dictionary) -> float:
	var slots_by_id: Dictionary = {}
	for slot in slots:
		slots_by_id[int(slot["slot_id"])] = slot
	var total := 0.0
	for unit in units:
		var entity_id := int(unit["id"])
		if assignments.has(entity_id):
			total += unit["pos"].distance_squared_to(slots_by_id[int(assignments[entity_id])]["world"])
	return total


static func _hungarian(costs: Array) -> Array[int]:
	var count := costs.size()
	var u: Array[float] = []
	var v: Array[float] = []
	var p: Array[int] = []
	var way: Array[int] = []
	for _index in range(count + 1):
		u.append(0.0)
		v.append(0.0)
		p.append(0)
		way.append(0)
	for row in range(1, count + 1):
		p[0] = row
		var column0 := 0
		var minimum: Array[float] = []
		var used: Array[bool] = []
		for _column in range(count + 1):
			minimum.append(INF)
			used.append(false)
		while true:
			used[column0] = true
			var row0 := p[column0]
			var delta := INF
			var column1 := 0
			for column in range(1, count + 1):
				if used[column]:
					continue
				var current: float = float(costs[row0 - 1][column - 1]) - u[row0] - v[column]
				if current < minimum[column]:
					minimum[column] = current
					way[column] = column0
				if minimum[column] < delta:
					delta = minimum[column]
					column1 = column
			for column in range(count + 1):
				if used[column]:
					u[p[column]] += delta
					v[column] -= delta
				else:
					minimum[column] -= delta
			column0 = column1
			if p[column0] == 0:
				break
		while true:
			var previous_column := way[column0]
			p[column0] = p[previous_column]
			column0 = previous_column
			if column0 == 0:
				break
	var result: Array[int] = []
	for _row in range(count):
		result.append(-1)
	for column in range(1, count + 1):
		if p[column] > 0:
			result[p[column] - 1] = column - 1
	return result
