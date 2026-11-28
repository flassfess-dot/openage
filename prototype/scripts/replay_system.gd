class_name RoRReplaySystem
extends RefCounted

const Commands := preload("res://scripts/commands.gd")
const SimulationSnapshot := preload("res://scripts/simulation_snapshot.gd")
const FORMAT_VERSION: int = 5

var native_encoding_enabled := true
var encoding_kernel: Variant = null

var simulation_seed: int = 1
var command_records: Array = []
var state_hashes: Array = []
var playback_cursor: int = 0
var issuance_records: Array = []
var issuance_cursor: int = 0


func begin(seed_value: int) -> void:
	simulation_seed = seed_value
	command_records.clear()
	state_hashes.clear()
	playback_cursor = 0
	issuance_records.clear()
	issuance_cursor = 0


func record_command(command, issued_tick: int = 0) -> void:
	var record := {
		"tick": int(command.tick),
		"issued_tick": maxi(0, issued_tick),
		"issuer_id": int(command.issuer_id),
		"sequence_id": int(command.sequence_id),
		"type": String(command.command_type()),
		"unit_ids": command.unit_ids.duplicate(),
		# State hashes tolerate a micro-unit, but playback command inputs must
		# retain the exact live Vector2 values or formations drift over time.
		"params": encode_variant(command.params, false),
	}
	# Runtime commands already arrive with monotonically increasing issuance
	# ticks and sequence IDs. Preserve the two replay orderings incrementally;
	# sorting the entire history and duplicating it after every AI command made
	# long campaign sessions progressively more expensive.
	_insert_sorted(command_records, record, Callable(self, "_record_less"))
	_insert_sorted(issuance_records, record, Callable(self, "_issuance_record_less"))


func record_state(tick: int, world, controller = null) -> String:
	var digest := world_state_hash(world, tick, controller)
	state_hashes.append({"tick": tick, "sha256": digest})
	return digest


func commands_through_tick(tick: int) -> Array:
	var result: Array = []
	while playback_cursor < command_records.size() and int(command_records[playback_cursor]["tick"]) <= tick:
		result.append(command_from_record(command_records[playback_cursor]))
		playback_cursor += 1
	return result


func commands_issued_through_tick(tick: int) -> Array:
	var result: Array = []
	while issuance_cursor < issuance_records.size() and int(issuance_records[issuance_cursor].get("issued_tick", 0)) <= tick:
		result.append(command_from_record(issuance_records[issuance_cursor]))
		issuance_cursor += 1
	return result


func reset_playback() -> void:
	playback_cursor = 0
	issuance_cursor = 0


func expected_hash_at(tick: int) -> String:
	for item in state_hashes:
		if int(item.get("tick", -1)) == tick:
			return String(item.get("sha256", ""))
	return ""


func to_dictionary() -> Dictionary:
	return {
		"format_version": FORMAT_VERSION,
		"simulation_seed": simulation_seed,
		"commands": command_records.duplicate(true),
		"state_hashes": state_hashes.duplicate(true),
	}


func to_json() -> String:
	return JSON.stringify(to_dictionary(), "\t", true, true)


static func valid_dictionary(data: Dictionary) -> bool:
	if int(data.get("format_version", -1)) != FORMAT_VERSION: return false
	var commands: Variant = data.get("commands", [])
	if not commands is Array or not data.get("state_hashes", []) is Array: return false
	for record in commands:
		if not record is Dictionary or int(record.get("sequence_id", 0)) <= 0 or not record.has("issuer_id") or not record.has("issued_tick"): return false
	return true


func load_dictionary(data: Dictionary) -> bool:
	if not valid_dictionary(data): return false
	simulation_seed = int(data.get("simulation_seed", 1))
	command_records = data.get("commands", []).duplicate(true)
	state_hashes = data.get("state_hashes", []).duplicate(true)
	command_records.sort_custom(_record_less)
	_rebuild_issuance_records()
	playback_cursor = 0
	issuance_cursor = 0
	return true


func _record_less(left: Dictionary, right: Dictionary) -> bool:
	if int(left.get("tick", 0)) != int(right.get("tick", 0)):
		return int(left.get("tick", 0)) < int(right.get("tick", 0))
	if int(left.get("sequence_id", 0)) != int(right.get("sequence_id", 0)):
		return int(left.get("sequence_id", 0)) < int(right.get("sequence_id", 0))
	if int(left.get("issuer_id", 0)) != int(right.get("issuer_id", 0)):
		return int(left.get("issuer_id", 0)) < int(right.get("issuer_id", 0))
	return String(left.get("type", "")) < String(right.get("type", ""))


func _rebuild_issuance_records() -> void:
	issuance_records = command_records.duplicate(false)
	issuance_records.sort_custom(_issuance_record_less)


func _insert_sorted(records: Array, record: Dictionary, less: Callable) -> void:
	if records.is_empty() or not bool(less.call(record, records[records.size() - 1])):
		records.append(record)
		return
	var lower := 0
	var upper := records.size()
	while lower < upper:
		var middle := (lower + upper) / 2
		if bool(less.call(record, records[middle])):
			upper = middle
		else:
			lower = middle + 1
	records.insert(lower, record)


func _issuance_record_less(left: Dictionary, right: Dictionary) -> bool:
	if int(left.get("issued_tick", 0)) != int(right.get("issued_tick", 0)):
		return int(left.get("issued_tick", 0)) < int(right.get("issued_tick", 0))
	if int(left.get("sequence_id", 0)) != int(right.get("sequence_id", 0)):
		return int(left.get("sequence_id", 0)) < int(right.get("sequence_id", 0))
	return _record_less(left, right)


func load_json(text: String) -> bool:
	var parsed = JSON.parse_string(text)
	return parsed is Dictionary and load_dictionary(parsed)


func command_from_record(record: Dictionary):
	var tick := int(record.get("tick", 0))
	var ids: Array[int] = []
	for value in record.get("unit_ids", []):
		ids.append(int(value))
	var params: Dictionary = decode_variant(record.get("params", {}))
	var command = null
	match String(record.get("type", "")):
		"move":
			command = Commands.MoveCommand.new(tick, ids, params.get("target", Vector2.ZERO))
		"formation_move":
			command = Commands.FormationMoveCommand.new(tick, ids, params.get("target", Vector2.ZERO), String(params.get("formation", "RECTANGLE")), params.get("forward", Vector2.ZERO))
			# The constructor normalizes live input. The recorded vector is already
			# normalized; normalizing it a second time changes its last float bits.
			command.forward = params.get("forward", Vector2.ZERO)
			command.params["forward"] = command.forward
		"attack_move":
			command = Commands.AttackMoveCommand.new(tick, ids, params.get("target", Vector2.ZERO))
		"attack":
			command = Commands.AttackCommand.new(tick, ids, int(params.get("target_entity_id", params.get("target_unit_id", -1))), params)
		"attack_ground":
			command = Commands.AttackGroundCommand.new(tick, ids, params.get("target", Vector2.ZERO))
		"convert":
			command = Commands.ConvertCommand.new(tick, ids, int(params.get("target_entity_id", -1)))
		"heal":
			command = Commands.HealCommand.new(tick, ids, int(params.get("target_entity_id", -1)))
		"martyrdom":
			command = Commands.MartyrdomCommand.new(tick, ids)
		"delete_entity":
			command = Commands.DeleteEntityCommand.new(tick, ids)
		"gather":
			command = Commands.GatherCommand.new(tick, ids, int(params.get("resource_id", -1)))
		"return_resources":
			command = Commands.ReturnResourcesCommand.new(tick, ids, int(params.get("target_building_id", -1)))
		"board":
			command = Commands.BoardCommand.new(tick, ids, int(params.get("transport_id", -1)))
		"farm_reserve":
			command = Commands.FarmReserveCommand.new(tick, ids, int(params.get("amount", 0)))
		"unload":
			var passenger_ids: Array[int] = []
			for passenger_id in params.get("passenger_ids", []):
				passenger_ids.append(int(passenger_id))
			command = Commands.UnloadCommand.new(tick, ids, params.get("target", Vector2.ZERO), passenger_ids)
		"set_trade_resource":
			command = Commands.SetTradeResourceCommand.new(tick, ids, int(params.get("resource_type_id", -1)))
		"trade":
			command = Commands.TradeCommand.new(tick, ids, int(params.get("target_dock_id", -1)))
		"build":
			command = Commands.BuildCommand.new(tick, ids, String(params.get("building_type", "")), params.get("target", Vector2.ZERO))
			for key in ["wall_cells", "planned_foundation_ids", "planned_foundation_id", "gate_axis"]:
				if params.has(key): command.params[key] = params[key]
		"set_rally_point":
			command = Commands.SetRallyPointCommand.new(tick, ids, params.get("target", Vector2.ZERO))
		"train":
			command = Commands.TrainCommand.new(tick, ids, String(params.get("unit_type", "")), int(params.get("team", 1)), params.get("target", Vector2.ZERO))
		"research":
			command = Commands.ResearchCommand.new(tick, ids, String(params.get("technology", "")))
		"cancel_production":
			command = Commands.CancelProductionCommand.new(tick, ids, int(params.get("queue_index", 0)))
		"repair":
			command = Commands.RepairCommand.new(tick, ids, int(params.get("target_building_id", -1)))
		"tribute":
			command = Commands.TributeCommand.new(tick, int(params.get("target_team", -1)), int(params.get("resource_type_id", -1)), int(params.get("amount", 0)))
		"team_intent":
			command = Commands.TeamIntentCommand.new(tick,int(params.get("target_team",-1)),String(params.get("intent","")),params.get("target",Vector2.ZERO),int(params.get("resource_type_id",0)),int(params.get("amount",0)))
		"gate_mode":
			command = Commands.GateModeCommand.new(tick, ids, String(params.get("mode", "auto")))
		"stance":
			command = Commands.StanceCommand.new(tick, ids, String(params.get("stance", "passive")))
		"field_service":
			command = Commands.ServiceCommand.new(tick, ids, String(params.get("action", "")), String(params.get("name", "")), params)
		"hold":
			command = Commands.HoldCommand.new(tick, ids)
		"stop":
			command = Commands.StopCommand.new(tick, ids)
		"diplomacy":
			command = Commands.DiplomacyCommand.new(tick, int(params.get("target_team", -1)), String(params.get("relation", "enemy")))
		"resign":
			command = Commands.ResignCommand.new(tick)
		"population_limit":
			command = Commands.PopulationLimitCommand.new(tick, int(params.get("limit", 0)))
	if command != null:
		if bool(params.get("plan_only", false)):
			command.params["plan_only"] = true
		if bool(params.get("queue_order", false)):
			command.params["queue_order"] = true
		if bool(params.get("preserve_formations", false)):
			command.params["preserve_formations"] = true
		command.assign_envelope(int(record.get("issuer_id", 0)), int(record.get("sequence_id", 0)))
	return command


func encode_variant(value: Variant, quantize_numbers: bool = true) -> Variant:
	if native_encoding_enabled and ClassDB.class_exists("RoRReadModelKernel"):
		if encoding_kernel == null: encoding_kernel = ClassDB.instantiate("RoRReadModelKernel")
		if encoding_kernel.has_method("encode_replay_variant"):
			var encoded: Dictionary = encoding_kernel.encode_replay_variant(value, quantize_numbers)
			if bool(encoded.get("valid", false)): return encoded["value"]
	return encode_variant_reference(value, quantize_numbers)


func encode_variant_reference(value: Variant, quantize_numbers: bool = true) -> Variant:
	if value is Vector2:
		return {"__vector2": [quantize(value.x) if quantize_numbers else value.x, quantize(value.y) if quantize_numbers else value.y]}
	if value is Vector2i:
		return {"__vector2i": [value.x, value.y]}
	if value is Dictionary:
		var result: Dictionary = {}
		var keys: Array = value.keys()
		keys.sort_custom(func(left, right): return str(left) < str(right))
		for key in keys:
			result[str(key)] = encode_variant_reference(value[key], quantize_numbers)
		return result
	if value is Array:
		var result: Array = []
		for item in value:
			result.append(encode_variant_reference(item, quantize_numbers))
		return result
	if value is float:
		return quantize(value) if quantize_numbers else value
	return value


# AI pending plans compare whole nested Variants, including numeric types and
# dictionary keys. JSON numbers alone cannot preserve that contract.
func encode_exact_variant(value: Variant) -> Dictionary:
	var bytes := var_to_bytes(value)
	if bytes.size() > 64 * 1024 * 1024:
		return {}
	return {"__exact_variant_v1": Marshalls.raw_to_base64(bytes)}


func decode_variant(value: Variant) -> Variant:
	if value is Dictionary:
		if value.has("__exact_variant_v1"):
			var encoded: Variant = value["__exact_variant_v1"]
			if value.size() != 1 or not encoded is String or encoded.length() > 64 * 1024 * 1024 * 4 / 3 + 4:
				return null
			var bytes := Marshalls.base64_to_raw(encoded)
			if bytes.is_empty() or bytes.size() > 64 * 1024 * 1024:
				return null
			# bytes_to_var defaults to disallowing object deserialization.
			return bytes_to_var(bytes)
		if value.has("__vector2"):
			return Vector2(float(value["__vector2"][0]), float(value["__vector2"][1]))
		if value.has("__vector2i"):
			return Vector2i(int(value["__vector2i"][0]), int(value["__vector2i"][1]))
		var result: Dictionary = {}
		for key in value:
			result[key] = decode_variant(value[key])
		return result
	if value is Array:
		var result: Array = []
		for item in value:
			result.append(decode_variant(item))
		return result
	return value


func world_state_hash(world, tick: int, controller = null, checkpoint_groups: Variant = null) -> String:
	var snapshot := world_snapshot(world, tick, controller)
	# Validate old checkpoint hashes in their original schema before continuing
	# with the new movement state. Never bypass the saved checksum itself.
	if checkpoint_groups is Array and snapshot.has("controller"):
		var saved_by_id: Dictionary = {}
		for record in checkpoint_groups: saved_by_id[int(record["group_id"])] = record
		for record in snapshot["controller"]["formation_groups"]:
			var saved: Dictionary = saved_by_id.get(int(record["group_id"]), {})
			for field in ["march_anchor", "march_speed", "order_kind", "deployed_columns"]:
				if not saved.has(field): record.erase(field)
	return snapshot_state_hash(snapshot)


# The caller owns this detached canonical snapshot. This keeps the existing
# replay/save/network checksum format while allowing an isolated worker to hash it.
func snapshot_state_hash(snapshot: Dictionary) -> String:
	var canonical := JSON.stringify(encode_variant(snapshot))
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_SHA256)
	hashing.update(canonical.to_utf8_buffer())
	return hashing.finish().hex_encode()


func world_snapshot(world, tick: int, controller = null) -> Dictionary:
	return SimulationSnapshot.canonical(world, tick, controller)


func quantize(value: float) -> float:
	return snappedf(value, 0.000001)
