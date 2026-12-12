extends RefCounted

const Facing := preload("res://scripts/facing_convention.gd")


static func configure(unit: Dictionary, source: Dictionary, graphics: Dictionary) -> void:
	if float(source.get("turn_speed", 0.0)) <= 0.0:
		for key in ["master_turn_angle_count", "master_turn_angle", "master_turn_wait"]:
			unit.erase(key)
		return
	var graphic_id := int(source.get("graphics", {}).get("move", -1))
	var count := int(graphics.get("graphics", {}).get(str(graphic_id), {}).get("angle_count", 8))
	unit.master_turn_angle_count = maxi(1, count)
	if not unit.has("master_turn_angle"):
		unit.master_turn_angle = PI / 4.0 + TAU * float(unit.get("facing", 0)) / 8.0
		unit.master_turn_wait = 0.0


static func advance(unit: Dictionary, direction: Vector2, delta: float) -> bool:
	var remaining := maxf(0.0, float(unit.master_turn_wait)) - maxf(0.0, delta)
	var step := TAU / maxi(1, int(unit.master_turn_angle_count))
	# A degenerate (zero/negative) turn period from an old save must still pace
	# the turn one step per wait interval instead of snapping instantly.
	var period := float(unit.components.movement.turn_speed)
	if period <= 0.0:
		period = 0.05
		remaining = maxf(0.0, remaining)
	var angle := float(unit.master_turn_angle)
	var gap := angle_difference(angle, direction.angle())
	while not direction.is_zero_approx() and absf(gap) > step * 0.5 + 0.000001 and remaining <= 0.000001:
		angle = wrapf(angle + signf(gap) * step, -PI, PI)
		remaining += period
		gap = angle_difference(angle, direction.angle())
	unit.master_turn_angle = angle
	unit.master_turn_wait = maxf(0.0, remaining)
	unit.facing = Facing.logical_for_world(Vector2.from_angle(angle))
	unit.action_facing = unit.facing
	return direction.is_zero_approx() or absf(gap) <= step * 0.5 + 0.000001
