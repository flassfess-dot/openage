class_name RoRTradeProfitPolicy
extends RefCounted

# EMPIRESX.EXE 00.01.6.1120, trade action 0x4B6F31–0x4B6FA4.
const POLICY_ID := "ror_squared_distance_v1"
const MEASUREMENT_MANIFEST := "res://data/parity/naval_executable_gate.json"
const MINIMUM_GOLD: int = 7
const MAXIMUM_GOLD: int = 75


static func profit_between(home: Vector2, target: Vector2, goods: int = 20, owner_multiplier: float = 1.0) -> float:
	var dx := float(home.x) - float(target.x)
	var dy := float(home.y) - float(target.y)
	var rate := (dx * dx + dy * dy) * 0.00025125627871602774 * 0.699999988079071 * owner_multiplier
	if rate < 0.35:
		rate = 0.3499999940395355
	# Cargo and the original player-resource transaction use a single-precision float.
	return PackedFloat32Array([minf(MAXIMUM_GOLD, rate * goods)])[0]


static func metadata() -> Dictionary:
	return {
		"id": POLICY_ID,
		"calibration_status": "executable_formula",
		"measurement_manifest": MEASUREMENT_MANIFEST,
		"minimum_gold": MINIMUM_GOLD,
		"maximum_gold": MAXIMUM_GOLD,
	}
