class_name RoRRandomMapRiverSurface
extends RefCounted

const RESOLUTION := 2
const STRIDE := 4 # bank distance, influence, water depth, gravel fraction
const SILT := 1004
const GRAVEL := 1005

# One bed field supplies the visible shore, exposed bars and navigation classes.
# Depth is measured below the water surface; negative values are exposed bed.
static func build(size: Vector2i, original: Array[int], rivers: Dictionary, lakes: Array, fords: Array = []) -> Dictionary:
	var grid := size*RESOLUTION+Vector2i.ONE
	var samples := PackedFloat32Array()
	samples.resize(grid.x*grid.y*STRIDE)
	# Bank deposits can emerge along the margins, while developed reaches
	# keep a continuous strip of water under the shared terrain and render field.
	var flow_floor := PackedFloat32Array()
	flow_floor.resize(grid.x*grid.y)
	flow_floor.fill(-0.5)
	for i in range(grid.x*grid.y):
		samples[i*STRIDE] = -8.0
		samples[i*STRIDE+2] = 2.0
	for channel in rivers["channels"]:
		var points: PackedVector2Array = channel["points"]
		var stream: bool = channel.get("river_role", "") == "tributary"
		var trunk: bool = channel.get("river_role", "") == "main"
		var rockiness: PackedFloat32Array = channel.get("rockiness", PackedFloat32Array())
		for i in range(0,points.size(),2):
			var point := points[i]
			var radius: float = channel["radii"][i]
			var tangent := (points[mini(points.size()-1,i+6)]-points[maxi(0,i-6)]).normalized()
			var normal := Vector2(-tangent.y,tangent.x)
			var bend := float(channel["bends"][i])
			var rocky := rockiness[i] if not rockiness.is_empty() else 0.0
			var developed := smoothstep(1.0, 2.2, radius)
			var flow_radius := lerpf(minf(0.35, radius * 0.22), radius * 0.76, developed)
			var flow_depth := lerpf(0.10, 0.72, developed)
			if stream: flow_depth = 0.22
			var thalweg := -signf(bend) * minf(0.38, absf(bend) * 0.7)
			var margin := maxf(0.0, radius - flow_radius - 0.20)
			var flow_center := point + normal * clampf(thalweg * radius, -margin, margin)
			var reach := ceili((radius+1.8)*RESOLUTION)
			var center := Vector2i(point*RESOLUTION)
			for y in range(maxi(0,center.y-reach),mini(grid.y,center.y+reach+1)):
				for x in range(maxi(0,center.x-reach),mini(grid.x,center.x+reach+1)):
					var sample_point := Vector2(x,y)/RESOLUTION
					var delta := sample_point - point
					var distance := delta.length()
					var at := y*grid.x+x
					if distance < radius:
						var flow_distance := sample_point.distance_to(flow_center)
						if flow_distance < flow_radius + 0.5:
							var bed := lerpf(flow_depth, -0.5, smoothstep(flow_radius, flow_radius + 0.5, flow_distance))
							flow_floor[at] = maxf(flow_floor[at], bed)
					# Confluences are a union of wet sections. A narrow tributary
					# must not pinch the surface of a larger receiving channel.
					if radius-distance <= samples[at*STRIDE]: continue
					var crosswise := delta.dot(normal)/radius
					# The deep thread shifts toward the eroding outer bank.
					var section := maxf(0.0,1.0-pow(absf(crosswise-thalweg)/(1.0+absf(thalweg)),1.7))
					var depth := 0.12+section*lerpf(1.10,1.65,rocky)
					if stream:
						depth = 0.10 + section * 0.22
					elif trunk:
						depth = lerpf(0.25, depth, developed)
					var index := at*STRIDE
					samples[index] = radius-distance
					samples[index+1] = 1.0-smoothstep(0.9,1.8,distance-radius)
					samples[index+2] = depth
					samples[index+3] = rocky
	for bar in rivers.get("shoals",[]): _bar(samples,grid,bar)
	for i in range(flow_floor.size()): samples[i*STRIDE+2] = maxf(samples[i*STRIDE+2],flow_floor[i])
	for ford in fords: _riffle(samples,grid,ford)
	var excluded := PackedByteArray()
	excluded.resize(original.size())
	for i in range(original.size()): excluded[i] = int(original[i] != 0 or rivers["mouth_mask"][i] != 0)
	for lake in lakes:
		for i in lake["cells"]: excluded[i] = 1
	for y in range(grid.y):
		for x in range(grid.x):
			var index := (y*grid.x+x)*STRIDE
			if samples[index+1] <= 0.0: continue
			var cell := Vector2i(x/RESOLUTION,y/RESOLUTION)
			for dy in range(-1,2):
				for dx in range(-1,2):
					var at := cell+Vector2i(dx,dy)
					if at.x >= 0 and at.y >= 0 and at.x < size.x and at.y < size.y and excluded[at.y*size.x+at.x] != 0: samples[index+1] = 0.0
	return {"size":grid,"resolution":RESOLUTION,"stride":STRIDE,"samples":samples,"model_version":2}

static func _bar(samples: PackedFloat32Array, grid: Vector2i, bar: Dictionary) -> void:
	var points: PackedVector2Array = bar["points"]
	for i in range(0,points.size(),2):
		var width: float = bar["widths"][i]
		if width < 0.05: continue
		var point := points[i]
		var center := Vector2i(point*RESOLUTION)
		var feather := clampf(width*0.35,0.12,0.35)
		var reach := ceili((width+feather)*RESOLUTION)
		for y in range(maxi(0,center.y-reach),mini(grid.y,center.y+reach+1)):
			for x in range(maxi(0,center.x-reach),mini(grid.x,center.x+reach+1)):
				var distance := Vector2(x,y).distance_to(point*RESOLUTION)/RESOLUTION
				var amount := 1.0-smoothstep(width*0.45,width+feather,distance)
				if amount <= 0.0: continue
				var at := (y*grid.x+x)*STRIDE
				var bed := lerpf(1.3,float(bar.get("crest_depth",-0.10)),amount)
				samples[at+2] = minf(samples[at+2],bed)
				samples[at+3] = lerpf(samples[at+3],float(bar.get("gravel",0.0)),amount)

static func _riffle(samples: PackedFloat32Array, grid: Vector2i, ford: Dictionary) -> void:
	var a: Vector2 = ford["bank_a"]
	var b: Vector2 = ford["bank_b"]
	var half_width := float(ford.get("half_width",clampf(a.distance_to(b)*0.16,0.55,1.35)))
	for y in range(maxi(0,floori(minf(a.y,b.y)*2)-4),mini(grid.y,ceili(maxf(a.y,b.y)*2)+5)):
		for x in range(maxi(0,floori(minf(a.x,b.x)*2)-4),mini(grid.x,ceili(maxf(a.x,b.x)*2)+5)):
			var point := Vector2(x,y)*0.5
			var distance := point.distance_to(Geometry2D.get_closest_point_to_segment(point,a,b))
			var amount := 1.0-smoothstep(half_width*0.6,half_width+0.45,distance)
			var at := (y*grid.x+x)*STRIDE
			# A continuous water film over a gravel ridge; no dry sand bridge.
			samples[at+2] = lerpf(samples[at+2],0.12,amount)
			samples[at+3] = maxf(samples[at+3],amount*0.8)

static func classify(size: Vector2i, rivers: Dictionary, lakes: Array, fords: Array, legacy_shelves: bool = false) -> void:
	var shape: Dictionary = rivers["surface"]
	var protected := _protected_water_cells(size.x, lakes, fords)
	var types: PackedInt32Array = rivers["terrain_types"]
	for i in range(size.x*size.y):
		if rivers["mask"][i] == 0 or types[i] < 0 or rivers["mouth_mask"][i] != 0 or protected.has(i): continue
		var point := Vector2(i%size.x,i/size.x)+Vector2.ONE*0.5
		var field := sample(shape,point)
		if field.y < 0.9:
			if not legacy_shelves and types[i] == 4: types[i] = 1
		elif field.z < -0.045:
			types[i] = GRAVEL if field.w > 0.5 else SILT
		elif legacy_shelves and field.z < 0.65 and _level_shelf(size, i, rivers["surface_levels"]):
			# Version 6 included level shallow shelves in the published map hash.
			types[i] = 4
		else:
			# Navigable water can be visually shallow. Tile 4 is reserved for
			# crossings with graded approaches, recorded explicitly in fords.
			types[i] = 22 if field.z > 1.40 else 1
	rivers["terrain_types"] = types


static func _level_shelf(size: Vector2i, index: int, levels: PackedInt32Array) -> bool:
	var center := Vector2i(index % size.x, index / size.x)
	for y in range(maxi(0, center.y - 1), mini(size.y, center.y + 2)):
		for x in range(maxi(0, center.x - 1), mini(size.x, center.x + 2)):
			var level := levels[y * size.x + x]
			if level >= 0 and level != levels[index]: return false
	return true


static func repair_legacy_crossings(map: Dictionary) -> PackedInt32Array:
	var repaired := PackedInt32Array()
	var rivers: Dictionary = map.get("rivers", {})
	if int(rivers.get("surface", {}).get("model_version", 0)) < 2:
		return repaired
	var size: Vector2i = map["size"]
	var terrain: Array = map["terrain_ids"]
	var types: PackedInt32Array = rivers.get("terrain_types", PackedInt32Array())
	var mouth_mask: PackedByteArray = rivers.get("mouth_mask", PackedByteArray())
	if terrain.size() != types.size() or mouth_mask.size() != types.size():
		return repaired
	var protected := _protected_water_cells(size.x, map.get("lakes", []), map.get("fords", []))
	for i in types.size():
		if types[i] == 4 and terrain[i] == 4 and mouth_mask[i] == 0 and not protected.has(i):
			terrain[i] = 1
			types[i] = 1
			repaired.append(i)
	rivers["terrain_types"] = types
	return repaired


static func _protected_water_cells(width: int, lakes: Array, fords: Array) -> Dictionary:
	var result := {}
	for lake in lakes:
		for i in lake["cells"]: result[int(i)] = true
	for ford in fords:
		for cell in ford["cells"]: result[cell.y * width + cell.x] = true
	return result

static func sediment(field: Vector4) -> float:
	return 1.0-smoothstep(0.1,0.9,field.z)

static func sample(shape: Dictionary, point: Vector2) -> Vector4:
	if shape.is_empty(): return Vector4(-8,0,2,0)
	var grid: Vector2i = shape["size"]
	var at := (point*int(shape["resolution"])).clamp(Vector2.ZERO,Vector2(grid-Vector2i.ONE))
	var origin := Vector2i(at.floor())
	var next := (origin+Vector2i.ONE).min(grid-Vector2i.ONE)
	var fraction := at-Vector2(origin)
	var data: PackedFloat32Array = shape["samples"]
	var result := Vector4.ZERO
	for component in range(STRIDE):
		result[component] = lerpf(lerpf(data[(origin.y*grid.x+origin.x)*STRIDE+component],data[(origin.y*grid.x+next.x)*STRIDE+component],fraction.x),lerpf(data[(next.y*grid.x+origin.x)*STRIDE+component],data[(next.y*grid.x+next.x)*STRIDE+component],fraction.x),fraction.y)
	return result

static func blend(weights: Dictionary, field: Vector4, silt_id: int = SILT, gravel_id: int = GRAVEL) -> Dictionary:
	var influence := field.y
	if influence <= 0.0: return weights
	var land := 0.0
	var water := 0.0
	for id in weights:
		if id in [1, 4, 15, 22]: water += weights[id]
		else: land += weights[id]
	var ford_fraction := float(weights.get(4, 0.0)) / maxf(water, 0.000001)
	var wet := smoothstep(-0.08,0.10,field.x)*smoothstep(-0.035,0.10,field.z)
	var target_land := lerpf(land,1.0-wet,influence)
	var target_water := 1.0-target_land
	var river_water := target_water * influence
	var retained_water := target_water - river_water
	var exposed := target_land*influence*smoothstep(-0.8,0.1,field.x)
	var wet_edge := target_land*influence*(1.0-smoothstep(0.15,0.8,-field.x))*0.65
	var bed_land := maxf(exposed,wet_edge)
	var gravel := clampf(field.w,0.0,1.0)
	for id in weights:
		if id in [1, 4, 15, 22]:
			weights[id] *= retained_water / water if water > 0.0 else 0.0
		else:
			weights[id] *= (target_land-bed_land)/land if land > 0.0 else 0.0
	if land <= 0.0: weights[0] = target_land-bed_land
	weights[silt_id] = float(weights.get(silt_id,0.0))+bed_land*(1.0-gravel)
	weights[gravel_id] = float(weights.get(gravel_id,0.0))+bed_land*gravel
	var bed := river_water*(1.0-smoothstep(0.10,0.95,field.z))*0.85
	var shallow := bed * ford_fraction
	var deep := river_water*smoothstep(0.95,1.65,field.z)*0.55
	var ordinary := river_water - bed - deep + (retained_water if water <= 0.0 else 0.0)
	weights[1] = float(weights.get(1, 0.0)) + ordinary
	weights[4] = float(weights.get(4, 0.0)) + shallow
	weights[15] = float(weights.get(15, 0.0)) + bed - shallow
	weights[22] = float(weights.get(22, 0.0)) + deep
	return weights
