extends SceneTree

const Catalog := preload("res://scripts/resource_catalog.gd")
const World := preload("res://scripts/simulation_world.gd")

# Civ 13 records from the original RoR 3.7 empires.dat, including scenario and cheat forms.
# ID, runtime family, HP, speed, sight, search, collision, selection, capacity, training time,
# terrain restriction, minimum/maximum range, reload, splash, projectile, frame delay,
# displayed attack, attack classes, armor classes.
const FLEET_AND_SIEGE := [
	[11, "ballista", 55, 0.8, 11, 12, 0.45, 0.45, 0, 50, 7, 3, 9, 3, 0, 204, 6, 40, {0: 0, 3: 40}, {4: 0}],
	[279, "ballista", 55, 0.8, 12, 12, 0.45, 0.45, 0, 50, 7, 3, 10, 1.5, 0, 204, 6, 40, {0: 0, 3: 40}, {4: 0}],
	[337, "ballista", 500, 5, 14, 12, 1, 1, 0, 50, 0, 0, 14, 1, 0, 205, 1, 50, {3: 50}, {}],
	[13, "fishing_boat", 45, 1.4, 6, 8, 0.5, 0.5, 15, 40, 3, 0, 0, 0, 0, -1, 0, 0, {}, {4: 0}],
	[14, "fishing_boat", 75, 2, 6, 8, 0.5, 0.5, 20, 40, 3, 0, 0, 0, 0, -1, 0, 0, {}, {4: 0}],
	[15, "trade_boat", 200, 2, 4, 4, 0.5, 0.5, 20, 50, 3, 0, 0, 0, 0, -1, 0, 0, {}, {4: 0}],
	[16, "trade_boat", 250, 2.5, 4, 4, 0.5, 0.5, 20, 50, 3, 0, 0, 0, 0, -1, 0, 0, {}, {4: 0}],
	[17, "transport", 150, 1.4, 4, 4, 0.75, 0.75, 4, 75, 3, 0, 0, 0, 0, -1, 0, 0, {}, {4: 0}],
	[18, "transport", 200, 1.75, 5, 5, 0.75, 1, 8, 75, 3, 0, 0, 0, 0, -1, 0, 0, {}, {4: 0}],
	[292, "transport", 40, 1.5, 4, 4, 0.5, 0.5, 4, 40, 3, 0, 0, 0, 0, -1, 0, 0, {}, {}],
	[19, "scout_ship", 120, 1.75, 7, 7, 0.75, 1, 0, 60, 3, 0, 5, 1.5, 0, 9, 1, 5, {3: 5}, {4: 0}],
	[20, "scout_ship", 160, 1.75, 9, 9, 0.75, 1, 0, 60, 3, 0, 6, 1.7, 0, 9, 1, 8, {3: 8}, {4: 0}],
	[21, "scout_ship", 200, 1.75, 10, 11, 0.75, 1.2, 0, 60, 3, 0, 7, 1.8, 0, 204, 1, 12, {3: 12}, {4: 0}],
	[35, "stone_thrower", 75, 0.8, 13, 11, 0.48, 0.7, 0, 60, 7, 2, 10, 5, 0.5, 34, 2, 50, {6: 0, 4: 50}, {4: 0}],
	[36, "stone_thrower", 75, 0.8, 15, 13, 0.48, 1, 0, 60, 7, 2, 12, 5, 1.5, 34, 2, 60, {6: 0, 4: 60}, {4: 0}],
	[280, "stone_thrower", 150, 0.8, 16, 13, 0.48, 1, 0, 60, 7, 2, 13, 5, 1.5, 34, 2, 60, {6: 0, 4: 60}, {4: 0}],
	[235, "stone_thrower", 200, 0.8, 16, 13, 0.48, 1, 0, 60, 7, 2, 16, 5, 5, 34, 2, 65, {6: 0, 4: 65}, {4: 0}],
	[250, "catapult_trireme", 120, 1.35, 12, 13, 0.75, 1.2, 0, 90, 3, 0, 9, 5, 1, 368, 1, 35, {6: 35, 4: 0}, {4: 0}],
	[277, "catapult_trireme", 200, 1.35, 13, 13, 0.75, 1.2, 0, 90, 3, 0, 10, 5, 1.5, 368, 1, 35, {6: 35, 4: 0}, {4: 0}],
	[297, "catapult_trireme", 200, 1.4, 13, 13, 0.75, 1.2, 0, 75, 0, 0, 10, 5, 1.5, 368, 1, 40, {6: 40, 4: 0}, {4: 0}],
	[377, "catapult_trireme", 500, 2, 13, 13, 0.75, 1.2, 0, 90, 3, 0, 10, 3, 1.5, 368, 1, 60, {6: 0, 4: 60}, {}],
	[360, "fire_galley", 200, 2, 8, 7, 0.75, 1, 0, 45, 3, 0, 1, 1, 0, -1, 0, 24, {4: 24}, {0: -5, 6: -10, 4: 0}],
]
const SHOTS := {9: [8, 0.1], 34: [2.7, 0.01], 204: [4.5, 0.1], 205: [4.5, 0.1], 368: [2.7, 0.1]}
var failures: Array[String] = []
var catalog = Catalog.new()
var world


func _initialize() -> void:
	catalog.load_generated_data()
	setup(13)
	world.full_tech_tree_enabled = true
	var target: Dictionary = world.add_unit(2, "cavalry", Vector2(30, 30), false)
	for row in FLEET_AND_SIEGE:
		var id: int = row[0]
		var unit: Dictionary = world.add_unit(1, row[1], Vector2(12, 12), false, id)
		var combat: Dictionary = unit.components.combat
		var values := [unit.max_hp, unit.speed, unit.components.vision.range,
			world.object_record_by_id(id, 1).combat.search_radius, unit.footprint_radius, unit.selection_radius.x,
			unit.carry_capacity, unit.components.production.creation_time, unit.terrain_restriction,
			unit.attack_range_min, unit.attack_range, unit.attack_period, unit.blast_range,
			unit.projectile_id, combat.frame_delay, unit.attack_damage]
		for i in values.size():
			expect_value(id, "field %d" % (i + 2), values[i], row[i + 2])
		for pair in [[combat.attacks, row[18]], [combat.armors, row[19]]]:
			var actual := {}
			for entry in pair[0]:
				actual[int(entry.type_id)] = int(entry.amount)
			if actual != pair[1]:
				failures.append("%d class table %s, expected %s" % [id, actual, pair[1]])
		expect_value(id, "base armor", combat.base_armor, 0)
		expect_value(id, "accuracy", combat.accuracy, 0 if row[18].is_empty() else 100)
		if row[15] >= 0:
			var shot: Dictionary = world.spawn_projectile(unit, target)
			expect_value(id, "live projectile", shot.projectile_unit_id, row[15])
			expect_value(id, "projectile speed", shot.speed, SHOTS[row[15]][0])
			expect_value(id, "projectile collision radius", shot.radius, SHOTS[row[15]][1])
		if int(row[10]) == 0:
			for cell in [Vector2i(12, 12), Vector2i(30, 12)]:
				if not world.navigation_grid.is_walkable_for(cell, unit.movement_domain, unit.terrain_restriction):
					failures.append("%d could not enter terrain %d" % [id, world.navigation_grid.terrain_id(cell)])
	verify_civilization_effects()
	verify_building_impacts()
	verify_scenario_blasts()
	for message in failures:
		push_error(message)
	if failures.is_empty():
		print("22 original fleet and siege records, scenario forms, weapon classes, missiles and civilization effects passed")
	quit(0 if failures.is_empty() else 1)


func setup(civ: int) -> void:
	world = World.new(Vector2i(48, 48))
	world.set_gamespec(catalog.gamespec_data)
	world.set_object_catalog(catalog.object_catalog_data)
	world.set_runtime_catalog(catalog.runtime_catalog_data)
	world.set_terrain_catalog(catalog.terrain_catalog_data)
	var terrain: Array[int] = []
	for y in range(48):
		for x in range(48):
			terrain.append(1 if x < 24 else 0)
	world.configure_map_data({"terrain_ids": terrain})
	world.set_team_civilization(1, civ)
	world.set_team_civilization(2, 1)


func verify_civilization_effects() -> void:
	for civ in [2, 6, 7, 8, 9, 11, 14, 16]:
		setup(civ)
		var roster := {}
		for row in FLEET_AND_SIEGE:
			var id: int = row[0]
			var unit: Dictionary = world.add_unit(1, row[1], Vector2(12, 12), false, id)
			roster[id] = unit
			var siege: bool = row[1] in ["stone_thrower", "ballista"]
			var warship: bool = row[1] in ["scout_ship", "catapult_trireme", "fire_galley"]
			var hp := float(row[2])
			var speed := float(row[3])
			var sight := float(row[4])
			var reach := float(row[12])
			var reload := float(row[13])
			if civ == 2 and warship: speed += 0.3
			if civ == 6 and siege: hp *= 2
			if civ == 6 and id in [19, 20]:
				sight += 4
				reach += 4
			if civ == 7 and id in [250, 277]: reload = 2.9
			if civ == 8 and siege: reload = 3.5
			if civ == 9 and id == 21: reload = 1.3
			if civ == 11 and not siege:
				var factor := 1.3300000429153442 if row[1] == "fishing_boat" else 1.2999999523162842
				hp = floor(hp * factor)
			if civ == 14 and id in [17, 18]: speed += 0.35 if id == 17 else 0.75
			if civ == 16 and not siege and not warship: sight += 2
			for pair in [["HP", unit.max_hp, hp], ["speed", unit.speed, speed], ["sight", unit.components.vision.range, sight], ["range", unit.attack_range, reach], ["reload", unit.attack_period, reload]]:
				expect_value(id, "%s for civ %d" % [pair[0], civ], pair[1], pair[2])
			var attack: float = row[17] + (6 if civ == 14 and id == 360 else 0)
			expect_value(id, "attack for civ %d" % civ, unit.attack_damage, attack)
		if civ == 6:
			for tech in [107, 32, 110, 35, 106, 37]:
				world.grant_technology(1, tech)
			var target: Dictionary = world.add_unit(2, "cavalry", Vector2(30, 30), false)
			for row in FLEET_AND_SIEGE:
				var id: int = row[0]
				var unit: Dictionary = roster[id]
				var extra_range := 3 if id in [19, 20, 21] else 2 if row[1] in ["stone_thrower", "ballista"] or id in [250, 277] else 0
				if id in [19, 20]: extra_range += 4
				expect_value(id, "researched range", unit.attack_range, row[12] + extra_range)
				expect_value(id, "researched sight", unit.components.vision.range, row[4] + extra_range)
				var additional_attack := 2 if id in [11, 279] else 6 if id == 360 else 1 if id in [19, 20, 21, 35, 36, 280, 250, 277] else 0
				expect_value(id, "researched attack", unit.attack_damage, row[17] + additional_attack)
				if row[15] >= 0:
					var shot: Dictionary = world.spawn_projectile(unit, target)
					expect_value(id, "Alchemy projectile", shot.projectile_unit_id, {9: 206, 34: 329, 204: 205}.get(row[15], row[15]))
					if not shot.smart_mode:
						failures.append("%d did not use Ballistics when firing" % id)


func verify_building_impacts() -> void:
	setup(13)
	var tower: Dictionary = world.add_building(5000, "tower", Vector2(30, 25), 2)
	var ship: Dictionary = world.add_unit(1, "catapult_trireme", Vector2(20, 25), false)
	var archer: Dictionary = world.add_unit(1, "archer", Vector2(26, 25), false)
	var previous: float = tower.hp
	var source_armor: Array = tower.components.combat.armors
	var shot: Dictionary = world.spawn_projectile(ship, tower)
	world.update_projectiles(30.0, 1)
	expect_value(250, "land tower damage (35 + 50) / 5", previous - float(tower.hp), 17.0)
	if not shot.direct_hit: failures.append("The ship's rock missed the test tower")
	# Field damage restrictions are read at impact. An original tower over water
	# has a zero modifier. Check both shooter-dependent minima and an old shot.
	world.navigation_grid.set_terrain_id(Vector2i(tower.pos.floor()), 1)
	previous = tower.hp
	world.spawn_projectile(ship, tower)
	world.update_projectiles(30.0, 1)
	expect_value(250, "naval floor against tower on water", previous - float(tower.hp), 1.0)
	previous = tower.hp
	shot = world.spawn_projectile(archer, tower)
	shot.erase("building_damage_floor")
	tower.components.combat.erase("terrain_defense_restriction")
	world.update_projectiles(30.0, 1)
	expect_value(4, "legacy arrow floor against tower on water", previous - float(tower.hp), 0.1)
	if source_armor != tower.components.combat.armors:
		failures.append("Weapon impacts changed the target's armor table")
	var hero_tower: Dictionary = world.add_unit(2, "archer", Vector2(32, 30), false, 236)
	previous = hero_tower.hp
	world.spawn_projectile(ship, hero_tower)
	world.update_projectiles(30.0, 1)
	expect_value(236, "mobile Hero Tower uses terrain defense 4", previous - float(hero_tower.hp), 17.0)
	world.apply_unit_upgrade_to_entity(tower, 51)
	world.navigation_grid.set_terrain_id(Vector2i(tower.pos.floor()), 0)
	world.set_entity_field(tower, "hp", tower.max_hp)
	previous = tower.hp
	world.spawn_projectile(ship, tower)
	world.update_projectiles(30.0, 1)
	expect_value(51, "wooden fence has no terrain defense", previous - float(tower.hp), 35.0)


func expect_value(id: int, field: String, actual: float, expected: float) -> void:
	if not is_equal_approx(actual, expected):
		failures.append("%d %s = %s, expected %s" % [id, field, actual, expected])


func verify_scenario_blasts() -> void:
	# EMPIRESX 0x4B05C8–0x4B0715 filters candidates and tests distance
	# against their DAT collision rectangle, independently of diplomacy.
	for spec in [[236, "archer", 3.0, 0], [248, "archer", 2.5, 1],
			[372, "horse_archer", 2.5, 2], [394, "archer", 0.5, 0],
			[397, "horse_archer", 1.0, 2]]:
		setup(13)
		var id: int = spec[0]
		var radius: float = spec[2]
		var center := Vector2(12, 12)
		var shooter: Dictionary = world.add_unit(1, spec[1], center + Vector2.UP * 0.25, false, id)
		var target: Dictionary = world.add_unit(2, "fishing_boat", center, false)
		var friendly: Dictionary = world.add_unit(1, "fishing_boat", center + Vector2.RIGHT * (radius + 0.375), false)
		var ally: Dictionary = world.add_unit(3, "fishing_boat", center + Vector2.DOWN * 0.25, false)
		if not world.set_diplomacy_relation(1, 3, "ally") or not world.are_teams_allied(1, 3):
			failures.append("Could not establish alliance for the blast test")
		var edge: Dictionary = world.add_unit(2, "fishing_boat", center + Vector2.RIGHT * (radius + 0.5), false)
		var tree: Dictionary = world.entity_factory.add_resource("tree", center + Vector2.LEFT * 0.25, 100, false)
		var shot: Dictionary = world.spawn_projectile(shooter, target)
		world.update_projectiles(30, 1)
		for victim in [target, friendly, ally]:
			if victim.hp >= victim.max_hp:
				failures.append("%d missed blast target from player %d" % [id, victim.team])
		expect_value(id, "own launcher excluded", shooter.hp, shooter.max_hp)
		expect_value(id, "target touching outer blast boundary", edge.hp, edge.max_hp)
		expect_value(id, "tree eligibility", tree.amount, 0 if spec[3] <= 1 else 100)
		expect_value(id, "original blast level", shot.blast_level, spec[3])
	for spec in [[339, "chariot"], [46, "war_elephant"], [375, "war_elephant"]]:
		setup(13)
		var id: int = spec[0]
		var center := Vector2(30, 30)
		var attacker: Dictionary = world.add_unit(1, spec[1], center - Vector2.RIGHT * 0.5, false, id)
		var enemy: Dictionary = world.add_unit(2, "cavalry", center, false)
		var friendly: Dictionary = world.add_unit(1, "cavalry", center + Vector2.DOWN * 0.25, false)
		var ally: Dictionary = world.add_unit(3, "cavalry", center + Vector2.UP * 0.25, false)
		world.set_diplomacy_relation(1, 3, "ally")
		world.set_entity_field(attacker, "anim", 100.0)
		world.apply_attack_frame_event(attacker, enemy, 1)
		if enemy.hp >= enemy.max_hp or ally.hp >= ally.max_hp:
			failures.append("%d area melee missed enemy or allied player" % id)
		expect_value(id, "area melee protects same owner", friendly.hp, friendly.max_hp)
		expect_value(id, "area melee protects attacker", attacker.hp, attacker.max_hp)
