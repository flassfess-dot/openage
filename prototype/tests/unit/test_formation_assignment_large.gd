extends SceneTree

# Regression R14/F16/R21: the scalable (>128) assignment branch is covered.
# Pins a total bijection, determinism, role bands and retention for large groups.

const Assignment := preload("res://scripts/formation_assignment.gd")
const Geometry := preload("res://scripts/formation_geometry.gd")
var failures: Array[String] = []


func _initialize() -> void:
	for count in [150, 300, 500]:
		for formation_type in [Geometry.LINE, Geometry.BLOCK, Geometry.WEDGE]:
			check_large_assignment(count, formation_type)
	check_more_units_than_slots()
	check_retention_large()
	if failures.is_empty():
		print("Large formation assignment tests passed")
		quit(0)
		return
	for failure in failures:
		push_error(failure)
	quit(1)


func make_slots(count: int, formation_type: String) -> Array:
	var spacing := 1.0
	var anchor := Vector2(60, 60)
	var forward := Vector2(0, -1)
	var local := Geometry.local_slots(count, formation_type, spacing)
	var world := Geometry.world_slots(local, anchor, forward)
	var slots: Array = []
	for index in range(count):
		slots.append({"slot_id": index, "local": local[index], "world": world[index], "capacity_radius": spacing * 0.5, "protected_layout": formation_type == Geometry.BLOCK, "forward": forward})
	return slots


func make_units(count: int) -> Array:
	var kinds := ["clubman", "archer", "cavalry", "priest", "catapult", "villager", "swordsman"]
	var units: Array = []
	for index in range(count):
		units.append({
			"id": index + 1,
			"kind": kinds[index % kinds.size()],
			"pos": Vector2(20.0 + float(index % 25) * 0.9, 20.0 + float(index / 25) * 0.9),
			"footprint_radius": 0.3,
		})
	return units


func check_large_assignment(count: int, formation_type: String) -> void:
	var units := make_units(count)
	var slots := make_slots(count, formation_type)
	var result := Assignment.assign(units, slots, {})
	assert_equal(result.size(), count, "R14: %d/%s assigns every member" % [count, formation_type])
	var used: Dictionary = {}
	for unit in units:
		var slot_id := int(result.get(int(unit["id"]), -1))
		assert_true(slot_id >= 0 and slot_id < slots.size(), "R14: member %s has a valid slot" % unit["id"])
		assert_true(not used.has(slot_id), "R14: slot %d unique (%d/%s)" % [slot_id, count, formation_type])
		used[slot_id] = true
	if formation_type == Geometry.LINE:
		var rear_melee := INF
		var front_archer := -INF
		for unit in units:
			var depth := Vector2(slots[result[unit.id]].local).y
			if unit.kind == "swordsman": rear_melee = minf(rear_melee, depth)
			if unit.kind == "archer": front_archer = maxf(front_archer, depth)
		assert_true(rear_melee >= front_archer, "R14: the front line shields the archers (%d)" % count)
	units.reverse()
	var again := Assignment.assign(units, slots, {})
	assert_true(again == result, "R14: %d/%s assignment is deterministic" % [count, formation_type])


func check_more_units_than_slots() -> void:
	var units := make_units(200)
	units[0]["formation_role"] = "legacy_role"
	var slots := make_slots(150, Geometry.LINE)
	var result := Assignment.assign(units, slots, {})
	# count = min(units, slots): every slot is filled exactly once, no crash.
	assert_equal(result.size(), 150, "F16: more units than slots fills every slot")
	assert_true(result.has(1), "unknown role receives the remaining slot in stable member order")
	var used: Dictionary = {}
	for slot_id in result.values():
		assert_true(not used.has(int(slot_id)), "F16: slot %d unique in overflow" % int(slot_id))
		used[int(slot_id)] = true


func check_retention_large() -> void:
	var units := make_units(200)
	var slots := make_slots(200, Geometry.BLOCK)
	var first := Assignment.assign(units, slots, {})
	# Re-assign with the previous result as retention hints: stable members keep
	# their slots when positions are unchanged.
	var second := Assignment.assign(units, slots, first)
	var kept := 0
	for unit in units:
		if int(first[int(unit["id"])]) == int(second[int(unit["id"])]):
			kept += 1
	assert_true(kept >= 190, "R14: retention keeps almost all large-group slots (kept=%d)" % kept)


func assert_equal(actual: Variant, expected: Variant, context: String) -> void:
	if actual != expected:
		failures.append("%s: expected %s, got %s" % [context, expected, actual])


func assert_true(value: bool, context: String) -> void:
	if not value:
		failures.append("%s: expected true" % context)
