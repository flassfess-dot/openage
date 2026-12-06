class_name RoRNativeTerrainMesh
extends RefCounted

const Terrain := preload("res://scripts/environment_terrain.gd")
const MATERIAL_HALO := Terrain.MATERIAL_HALO
const TerrainRules := preload("res://scripts/terrain_rules.gd")
const RiverSurface := preload("res://scripts/random_map_river_surface.gd")
static var native_cached_samples_enabled := true
static var compact_planar_base_enabled := OS.get_environment("ROR_DIAGNOSTIC_PLANAR_TERRAIN") != "0"

# Capture each terrain/height sample once, instead of crossing the script and
# dictionary boundary for every vertex of every material layer. The native
# kernel uses the same material footprint and coastline as the script renderer.
static func capture(bounds: Rect2i, seed: int, provider: Callable, elevation, pack, regions: Dictionary, atlas_size: Vector2, timings: Dictionary = {}, sample_cache: Variant = null, capture_kernel: Variant = null) -> Dictionary:
	if bounds.size.x <= 0 or bounds.size.y <= 0:
		return {}
	var started := Time.get_ticks_usec()
	var ids: Array = [0, 1, 4, 6, 15, 22]
	for material_id in pack.materials_by_id:
		if material_id not in ids: ids.append(material_id)
	ids.sort()
	var slots: Dictionary = {}
	var materials := PackedFloat32Array()
	for id in ids:
		var imported: bool = pack.has_material(int(id))
		var texture: Texture2D = pack.material_texture(int(id)) if imported else pack.legacy_textures.get(id)
		if texture == null: return {}
		var key := texture.resource_path if not texture.resource_path.is_empty() else str(texture.get_rid())
		var region: Rect2i = regions.get(key, Rect2i())
		if region.size == Vector2i.ZERO: return {}
		slots[id] = slots.size()
		var uv_origin := Vector2(region.position) / atlas_size
		var uv_size := Vector2(region.size) / atlas_size
		materials.append_array(PackedFloat32Array([
			Terrain._priority(int(id), pack), 1.0 if id in [1, 4, 15, 22] else 0.0,
			1.0 if imported else 0.0, uv_origin.x, uv_origin.y, uv_size.x, uv_size.y,
		]))
	var samples: Dictionary = sample_cache if sample_cache is Dictionary else {}
	var captured := _capture_samples(bounds, seed, provider, elevation, pack, slots, samples, capture_kernel)
	var cells: PackedInt32Array = captured["cells"]
	var heights: PackedFloat32Array = captured["heights"]
	var frames: PackedInt32Array = captured["frames"]
	var river := PackedFloat32Array()
	if not elevation.river_shape.is_empty():
		river.append_array(PackedFloat32Array([slots[0], slots[elevation.bank_silt], slots[1], slots[4], slots[elevation.ford_gravel], slots[22], slots[15]]))
		var field_samples := PackedFloat32Array()
		if capture_kernel != null and capture_kernel.has_method("capture_river_samples"):
			field_samples = capture_kernel.capture_river_samples(bounds, elevation.river_shape)
		if field_samples.is_empty():
			field_samples = capture_river_reference(bounds, elevation.river_shape)
		river.append_array(field_samples)
	timings["capture_us"] = Time.get_ticks_usec() - started
	return {"bounds": bounds, "cells": cells, "heights": heights, "frames": frames, "materials": materials, "seed": seed, "river": river, "compact_planar_base":compact_planar_base_enabled}


static func capture_river_reference(bounds: Rect2i, shape: Dictionary) -> PackedFloat32Array:
	var result := PackedFloat32Array()
	for y in range(bounds.size.y * 2 + 1):
		for x in range(bounds.size.x * 2 + 1):
			var field := RiverSurface.sample(shape, Vector2(bounds.position) + Vector2(x, y) * 0.5)
			result.append_array(PackedFloat32Array([field.x, field.y, field.z, field.w]))
	return result


static func build_arrays(kernel, bounds: Rect2i, seed: int, provider: Callable, elevation, pack, regions: Dictionary, atlas_size: Vector2, timings: Dictionary = {}) -> Array:
	return build_request(kernel, capture(bounds, seed, provider, elevation, pack, regions, atlas_size, timings, null, kernel), 16, timings)


static func build_request(kernel, request: Dictionary, subdivisions: int = 16, timings: Dictionary = {}) -> Array:
	if kernel == null or request.is_empty(): return []
	var started := Time.get_ticks_usec()
	var geometry: Dictionary
	if kernel.has_method("supports_planar_base_compaction"):
		geometry = kernel.build_mesh(request["bounds"], request["cells"], request["heights"], request["frames"], request["materials"], request["seed"], subdivisions, request.get("river", PackedFloat32Array()), bool(request.get("compact_planar_base", compact_planar_base_enabled)))
	else:
		geometry = kernel.build_mesh(request["bounds"], request["cells"], request["heights"], request["frames"], request["materials"], request["seed"], subdivisions, request.get("river", PackedFloat32Array()))
	timings["native_us"] = Time.get_ticks_usec() - started
	timings["unchanged_river_land_cells"] = int(geometry.get("unchanged_river_land_cells", 0))
	timings["discarded_transparent_triangles"] = int(geometry.get("discarded_transparent_triangles", 0))
	timings["avoided_vertices"] = int(geometry.get("avoided_vertices", 0))
	timings["planar_base_cells"] = int(geometry.get("planar_base_cells", 0))
	timings["planar_base_triangles_saved"] = int(geometry.get("planar_base_triangles_saved", 0))
	if geometry.is_empty(): return []
	if geometry["vertices"].is_empty():
		# A finite map may have rows with no drawable cells. An empty, valid
		# surface must not turn whole-map preparation into a failed job.
		timings["valid_empty_geometry"] = true
		return []
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = geometry["vertices"]
	arrays[Mesh.ARRAY_TEX_UV] = geometry["uvs"]
	arrays[Mesh.ARRAY_COLOR] = geometry["colors"]
	arrays[Mesh.ARRAY_INDEX] = geometry["indices"]
	return arrays


# A worker owns its result until the main thread joins the completed task.
# Its input contains only detached numeric arrays, never the changing world.
var kernel: Variant
var request: Dictionary
var result: Array = []
var result_chunks: Array = []
var timings: Dictionary = {}
var subdivisions := 16
var split_result := true

class RetiredBuffers extends RefCounted:
	var chunks: Array = []
	var elapsed_us := 0
	var chunk_count := 0

	func run() -> void:
		var started := Time.get_ticks_usec()
		chunks.clear()
		elapsed_us = Time.get_ticks_usec() - started

func run() -> void:
	result = build_request(kernel, request, subdivisions, timings)
	if split_result and not result.is_empty() and kernel.has_method("split_mesh_arrays"):
		var started := Time.get_ticks_usec()
		result_chunks = kernel.split_mesh_arrays(result, 16384)
		timings["split_us"] = Time.get_ticks_usec()-started
		if not result_chunks.is_empty(): result = []


static func _capture_samples(bounds: Rect2i, seed: int, provider: Callable, elevation, pack, slots: Dictionary, samples: Dictionary, kernel: Variant) -> Dictionary:
	if native_cached_samples_enabled and kernel != null and kernel.has_method("capture_cached_sample_arrays"):
		var state: Dictionary = kernel.capture_cached_sample_arrays(bounds, samples)
		if not state.is_empty():
			var cells: PackedInt32Array = state["cells"]
			var cell_bounds := bounds.grow(MATERIAL_HALO)
			var heights: PackedFloat32Array = state["heights"]
			var frames: PackedInt32Array = state["frames"]
			# Sample only missing strips/invalidated cells in script. Native code
			# packs retained scalar samples and prunes the cache to this request.
			for value in state["missing_cells"]:
				var cell := Vector2i(value)
				var id := int(provider.call(cell))
				var slot := -1 if id < 0 else int(slots[Terrain._material_id(id, pack)])
				var local := cell - cell_bounds.position
				cells[local.y * cell_bounds.size.x + local.x] = slot
			for value in state["missing_heights"]:
				var cell := Vector2i(value)
				var height: float = elevation.vertex_elevation(cell)
				heights[(cell.y - bounds.position.y) * (bounds.size.x + 1) + cell.x - bounds.position.x] = height
			for value in state["missing_frames"]:
				var cell := Vector2i(value)
				var frame := TerrainRules.tile_variant(cell, "terrain", seed, 9)
				frames[(cell.y - bounds.position.y) * bounds.size.x + cell.x - bounds.position.x] = frame
			samples["bounds"] = bounds
			samples["cells"] = cells
			samples["heights"] = heights
			samples["frames"] = frames
			return {"cells": cells, "heights": heights, "frames": frames}
	if not samples.get("cells", {}) is Dictionary: samples.clear()
	return _capture_samples_reference(bounds, seed, provider, elevation, pack, slots, samples)


static func _capture_samples_reference(bounds: Rect2i, seed: int, provider: Callable, elevation, pack, slots: Dictionary, samples: Dictionary) -> Dictionary:
	var prior_cells: Dictionary = samples.get("cells", {})
	var prior_heights: Dictionary = samples.get("heights", {})
	var prior_frames: Dictionary = samples.get("frames", {})
	var next_cells: Dictionary = {}
	var next_heights: Dictionary = {}
	var next_frames: Dictionary = {}
	var cells := PackedInt32Array()
	var cell_bounds := bounds.grow(MATERIAL_HALO)
	cells.resize(cell_bounds.get_area())
	var index := 0
	for y in range(cell_bounds.position.y, cell_bounds.end.y):
		for x in range(cell_bounds.position.x, cell_bounds.end.x):
			var cell := Vector2i(x, y)
			var slot := int(prior_cells.get(cell, -2))
			if slot == -2:
				var id := int(provider.call(cell))
				slot = -1 if id < 0 else int(slots[Terrain._material_id(id, pack)])
			cells[index] = slot
			next_cells[cell] = slot
			index += 1
	var heights := PackedFloat32Array()
	heights.resize((bounds.size.x + 1) * (bounds.size.y + 1))
	index = 0
	for y in range(bounds.position.y, bounds.end.y + 1):
		for x in range(bounds.position.x, bounds.end.x + 1):
			var cell := Vector2i(x, y)
			var height: float = float(prior_heights[cell]) if prior_heights.has(cell) else elevation.vertex_elevation(cell)
			heights[index] = height
			next_heights[cell] = height
			index += 1
	var frames := PackedInt32Array()
	frames.resize(bounds.size.x * bounds.size.y)
	index = 0
	for y in range(bounds.position.y, bounds.end.y):
		for x in range(bounds.position.x, bounds.end.x):
			var cell := Vector2i(x, y)
			var frame := int(prior_frames.get(cell, -1))
			if frame < 0: frame = TerrainRules.tile_variant(cell, "terrain", seed, 9)
			frames[index] = frame
			next_frames[cell] = frame
			index += 1
	samples["cells"] = next_cells
	samples["heights"] = next_heights
	samples["frames"] = next_frames
	return {"cells": cells, "heights": heights, "frames": frames}
