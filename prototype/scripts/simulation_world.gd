class_name RoRSimulationWorld
const SimulationEntityMutations := preload("res://scripts/simulation_entity_mutations.gd")
var entity_mutations := SimulationEntityMutations.new()
const ResourceComponentPool := preload("res://scripts/resource_component_pool.gd")
var resource_component_pool := ResourceComponentPool.new()
var resource_digest_job: Variant:
	get: return entity_mutations.resource_digest_job
	set(value): entity_mutations.resource_digest_job = value
const SimulationBuildQueries := preload("res://scripts/simulation_build_queries.gd")
var build_queries := SimulationBuildQueries.new()
const SimulationObserverMemory := preload("res://scripts/simulation_observer_memory.gd")
var observer_memory := SimulationObserverMemory.new()
const SimulationEntityStore := preload("res://scripts/simulation_entity_store.gd")
var entity_store := SimulationEntityStore.new()
const BuildSiteTask := preload("res://scripts/build_site_task.gd")
const TaskData := preload("res://scripts/isolated_task_data.gd")
const TaskCoordinator := preload("res://scripts/isolated_task_coordinator.gd")
var task_coordinator := TaskCoordinator.new()

const ApproachGeometry := preload("res://scripts/building_approach_geometry.gd")
const Coordinates := preload("res://scripts/coordinates.gd")
const FacingConvention := preload("res://scripts/facing_convention.gd")
const EntityIds := preload("res://scripts/entity_id.gd")
const SpatialHash := preload("res://scripts/spatial_hash.gd")
const AnimationController := preload("res://scripts/animation_controller.gd")
const GateSystem := preload("res://scripts/gate_system.gd")
const Footprint := preload("res://scripts/footprint.gd")
const NavigationGrid := preload("res://scripts/navigation_grid.gd")
const Pathfinder := preload("res://scripts/pathfinder.gd")
const NavigationService := preload("res://scripts/navigation_service.gd")
const LocalMovement := preload("res://scripts/local_movement.gd")
const DestinationReservations := preload("res://scripts/destination_reservations.gd")
const StuckRecovery := preload("res://scripts/stuck_recovery.gd")
const FormationCohesion := preload("res://scripts/formation_cohesion.gd")
const FormationCombat := preload("res://scripts/formation_combat.gd")
const TerrainElevation := preload("res://scripts/terrain_elevation.gd")
const TerrainRules := preload("res://scripts/terrain_rules.gd")
const EntityComponents := preload("res://scripts/entity_components.gd")
const EntityChangeJournal := preload("res://scripts/entity_change_journal.gd")
const EntityReadIndex := preload("res://scripts/entity_read_index.gd")
const ChangeJournal := preload("res://scripts/cell_change_journal.gd")
const CacheDependency := preload("res://scripts/cache_dependency.gd")
const EntityReadContract := preload("res://scripts/entity_read_contract.gd")
const ResourcePublication := preload("res://scripts/immutable_resource_publication.gd")
const OrderPipeline := preload("res://scripts/order_pipeline.gd")
const CombatRules := preload("res://scripts/combat_rules.gd")
const FogOfWar := preload("res://scripts/fog_of_war.gd")
const SimulationVisibilitySystem := preload("res://scripts/simulation_visibility_system.gd")
const RenderEntityProjectionCache := preload("res://scripts/render_entity_projection_cache.gd")
const SimulationGatheringSystem := preload("res://scripts/simulation_gathering_system.gd")
const SimulationConstructionSystem := preload("res://scripts/simulation_construction_system.gd")
const SimulationBuildingPlacementSystem := preload("res://scripts/simulation_building_placement_system.gd")
const SimulationFoundationSystem := preload("res://scripts/simulation_foundation_system.gd")
const SimulationMovementSystem := preload("res://scripts/simulation_movement_system.gd")
const SimulationDeathSystem := preload("res://scripts/simulation_death_system.gd")
const SimulationApproachSystem := preload("res://scripts/simulation_approach_system.gd")
const SimulationEntityFactory := preload("res://scripts/simulation_entity_factory.gd")
const WallPlacement := preload("res://scripts/wall_placement.gd")

const GATHER_UPDATE_IDLE := SimulationGatheringSystem.GATHER_UPDATE_IDLE
const GATHER_UPDATE_MOVE := SimulationGatheringSystem.GATHER_UPDATE_MOVE
const GATHER_UPDATE_ACTION := SimulationGatheringSystem.GATHER_UPDATE_ACTION
const GATHER_UPDATE_CARRY_IDLE := SimulationGatheringSystem.GATHER_UPDATE_CARRY_IDLE
const GATHER_UPDATE_CARRY_MOVE := SimulationGatheringSystem.GATHER_UPDATE_CARRY_MOVE
const GATHER_UPDATE_MOVE_IDLE := SimulationGatheringSystem.GATHER_UPDATE_MOVE_IDLE
# One presentation result schema for script and native actor stages.
const GATHER_VISUALS := {
	GATHER_UPDATE_IDLE: [false, AnimationController.IDLE],
	GATHER_UPDATE_MOVE: [true, AnimationController.MOVE],
	GATHER_UPDATE_ACTION: [false, AnimationController.GATHER],
	GATHER_UPDATE_CARRY_IDLE: [false, AnimationController.CARRY],
	GATHER_UPDATE_CARRY_MOVE: [true, AnimationController.CARRY],
	GATHER_UPDATE_MOVE_IDLE: [false, AnimationController.MOVE],
}
const SimulationEconomySystem := preload("res://scripts/simulation_economy_system.gd")
const SimulationProductionSystem := preload("res://scripts/simulation_production_system.gd")
const SimulationCombatSystem := preload("res://scripts/simulation_combat_system.gd")
const AiDistressSystem := preload("res://scripts/ai_distress_system.gd")
const WorkerRoleSystem := preload("res://scripts/worker_role_system.gd")
const ConversionSystem := preload("res://scripts/conversion_system.gd")
const HealingSystem := preload("res://scripts/healing_system.gd")
const TransportSystem := preload("res://scripts/transport_system.gd")
const TradeSystem := preload("res://scripts/trade_system.gd")
const DataRepository := preload("res://scripts/ror_data_repository.gd")
const TechnologySystem := preload("res://scripts/technology_system.gd")
const VictorySystem := preload("res://scripts/victory_system.gd")
const ScenarioSystem := preload("res://scripts/scenario_system.gd")
const PlayerRegistry := preload("res://scripts/player_registry.gd")
const SimulationTickPipeline := preload("res://scripts/simulation_tick_pipeline.gd")
const AiNavigationKnowledge := preload("res://scripts/ai_navigation_knowledge.gd")
const SimulationActivityRegistry := preload("res://scripts/simulation_activity_registry.gd")
const SimulationSpatialSyncSystem := preload("res://scripts/simulation_spatial_sync_system.gd")

var map_size: Vector2i = Vector2i(24, 24)
var map_terrain_ids: Dictionary = {}
var map_reserved_foundation_cells: Dictionary = {}
var forest_resource_counts: Dictionary = {}
const MAX_TERRAIN_CHANGE_HISTORY := 256
var cache_epoch := 0
const MAX_POPULATION_COST_ENTRIES := 128
var population_cost_cache_enabled := true
var population_cost_cache: Dictionary = {}
const MAX_PRICE_TEAMS := 9
const MAX_PRICE_KINDS := 256
var resource_prices: Dictionary = {}
var entity_changes: EntityChangeJournal:
	get:
		return entity_mutations.entity_changes
	set(value):
		entity_mutations.entity_changes = value
var entity_read_index := EntityReadIndex.new()
# The event contract is mandatory; direct external mutation is unsupported.
var read_generation_pins: int:
	get:
		return entity_mutations.read_generation_pins
	set(value):
		entity_mutations.read_generation_pins = value
var runtime_task_capture: bool:
	get:
		return entity_mutations.runtime_task_capture
	set(value):
		entity_mutations.runtime_task_capture = value
var runtime_previous_tasks: Dictionary:
	get:
		return entity_mutations.runtime_previous_tasks
	set(value):
		entity_mutations.runtime_previous_tasks = value
var runtime_actor_eligibility: Dictionary:
	get:
		return entity_mutations.runtime_actor_eligibility
	set(value):
		entity_mutations.runtime_actor_eligibility = value
var terrain_revision: int = 0
# Raw map terrain changes only on map replacement. Forest visibility and
# navigation edits also advance terrain_revision during ordinary play.
var map_data_revision := 0
var terrain_change_history: Array = []
var units: Array:
	get:
		return entity_store.units
	set(value):
		entity_store.units = value
var units_by_id: Dictionary:
	get:
		return entity_store.units_by_id
	set(value):
		entity_store.units_by_id = value
var unit_activity_registry: SimulationActivityRegistry:
	get:
		return entity_store.unit_activity_registry
	set(value):
		entity_store.unit_activity_registry = value
var capturable_units: Array[Dictionary]:
	get:
		return entity_store.capturable_units
	set(value):
		entity_store.capturable_units = value
var dying_units: Array[Dictionary]:
	get:
		return entity_store.dying_units
	set(value):
		entity_store.dying_units = value
var dying_buildings: Array[Dictionary]:
	get:
		return entity_store.dying_buildings
	set(value):
		entity_store.dying_buildings = value
var unit_removal_pending: bool:
	get:
		return entity_store.unit_removal_pending
	set(value):
		entity_store.unit_removal_pending = value
var building_removal_pending: bool:
	get:
		return entity_store.building_removal_pending
	set(value):
		entity_store.building_removal_pending = value
var resource_nodes: Array:
	get:
		return entity_store.resource_nodes
	set(value):
		entity_store.resource_nodes = value
var resource_nodes_by_id: Dictionary:
	get:
		return entity_store.resource_nodes_by_id
	set(value):
		entity_store.resource_nodes_by_id = value
var resource_nodes_by_cell: Dictionary:
	get:
		return entity_store.resource_nodes_by_cell
	set(value):
		entity_store.resource_nodes_by_cell = value
var decaying_resource_nodes: Array:
	get:
		return entity_store.decaying_resource_nodes
	set(value):
		entity_store.decaying_resource_nodes = value
var falling_resource_nodes: Array:
	get:
		return entity_store.falling_resource_nodes
	set(value):
		entity_store.falling_resource_nodes = value
var known_resources_by_player: Dictionary:
	get:
		return observer_memory.known_resources_by_player
	set(value):
		observer_memory.known_resources_by_player = value
var ai_navigation_knowledge: AiNavigationKnowledge:
	get:
		return observer_memory.ai_navigation_knowledge
	set(value):
		observer_memory.ai_navigation_knowledge = value
var known_ai_resources_by_player: Dictionary:
	get:
		return observer_memory.known_ai_resources_by_player
	set(value):
		observer_memory.known_ai_resources_by_player = value
const RESOURCE_MEMORY_CHUNK_SIZE := 8
const MAX_MINIMAP_RESOURCE_CHANGES := 4096
var last_known_buildings_by_player: Dictionary:
	get:
		return observer_memory.last_known_buildings_by_player
	set(value):
		observer_memory.last_known_buildings_by_player = value
var local_build_site_cache: Dictionary:
	get:
		return build_queries.local_build_site_cache
	set(value):
		build_queries.local_build_site_cache = value
var build_query_scopes: Dictionary:
	get:
		return build_queries.build_query_scopes
	set(value):
		build_queries.build_query_scopes = value
var ai_build_capture_cache: Dictionary:
	get:
		return build_queries.ai_build_capture_cache
	set(value):
		build_queries.ai_build_capture_cache = value
var build_query_scope_bytes: int:
	get:
		return build_queries.build_query_scope_bytes
	set(value):
		build_queries.build_query_scope_bytes = value
const MAX_BUILD_QUERY_SCOPE_BYTES := 4 * 1024 * 1024
var local_build_site_cache_bytes: int:
	get:
		return build_queries.local_build_site_cache_bytes
	set(value):
		build_queries.local_build_site_cache_bytes = value
const MAX_LOCAL_BUILD_SITE_CACHE_BYTES := 4 * 1024 * 1024
const MAX_LOCAL_BUILD_SITE_CACHE_ENTRIES := 64
var build_option_catalog_cache: Dictionary:
	get:
		return build_queries.build_option_catalog_cache
	set(value):
		build_queries.build_option_catalog_cache = value
var render_entity_projection_cache := RenderEntityProjectionCache.new()
var native_render_resource_queries_enabled := true
var static_obstructions: Array:
	get:
		return entity_store.static_obstructions
	set(value):
		entity_store.static_obstructions = value
var buildings: Array:
	get:
		return entity_store.buildings
	set(value):
		entity_store.buildings = value
var buildings_by_id: Dictionary:
	get:
		return entity_store.buildings_by_id
	set(value):
		entity_store.buildings_by_id = value
# Capability changes can invalidate a roster without changing its entity count.
var combat_roster_revision: int = 0
var projectiles: Array:
	get:
		return entity_store.projectiles
	set(value):
		entity_store.projectiles = value
var resolved_projectiles: Array:
	get:
		return entity_store.resolved_projectiles
	set(value):
		entity_store.resolved_projectiles = value
var movement_neighbor_query_microseconds: int = 0
var movement_local_calculation_microseconds: int = 0
var movement_integration_microseconds: int = 0
var movement_arrival_microseconds: int = 0
var movement_native_unit_updates: int = 0
var movement_native_neighbor_candidates: int = 0
var formation_cohesion_active: bool = true
var movement_neighbor_buffer: Array = []
var open_movement_envelopes_by_id: Dictionary = {}
var building_navigation_cells_by_id: Dictionary = {}

var entity_id_sequence: EntityIds:
	get:
		return entity_store.entity_id_sequence
	set(value):
		entity_store.entity_id_sequence = value
var spatial_index := SpatialHash.new(2.0)
var spatial_sync_system := SimulationSpatialSyncSystem.new()
var formation_groups_view: Dictionary = {}
var navigation_grid: NavigationGrid
var pathfinder
var navigation_service: NavigationService
var destination_reservations := DestinationReservations.new()
var terrain_elevation: TerrainElevation
# Compatibility alias for canonical snapshots and old tests. New code uses
# visibility_system through the SimulationWorld query facade.
var fog_of_war: FogOfWar
var visibility_system: SimulationVisibilitySystem
var economy_system: SimulationEconomySystem
var production_system: SimulationProductionSystem
var combat_system: SimulationCombatSystem
var gathering_system: SimulationGatheringSystem
var construction_system: SimulationConstructionSystem
var building_placement_system: SimulationBuildingPlacementSystem
var foundation_system: SimulationFoundationSystem
var movement_system: SimulationMovementSystem
var death_system: SimulationDeathSystem
var approach_system: SimulationApproachSystem
var gate_system: GateSystem
var entity_factory: SimulationEntityFactory
var ai_distress_system := AiDistressSystem.new()
var worker_role_system: WorkerRoleSystem
var conversion_system: ConversionSystem
var healing_system: HealingSystem
var transport_system: TransportSystem
var trade_system: TradeSystem
var data_repository := DataRepository.new()
var technology_system := TechnologySystem.new()
var victory_system := VictorySystem.new()
var scenario_system := ScenarioSystem.new()
var player_registry := PlayerRegistry.new()
var simulation_seed: int = 1337
var simulation_tick := 0
var simulation_rng := RandomNumberGenerator.new()
var tick_pipeline := SimulationTickPipeline.new()
var capture_domain_events: bool = false
var pending_domain_events: Array[Dictionary] = []
var match_statistics := preload("res://scripts/match_statistics.gd").new()
var bulk_load_depth: int = 0

var gamespec_data: Dictionary = {}
var object_catalog_data: Dictionary = {}
var graphics_catalog_data: Dictionary = {}
var attack_animation_spec_cache: Dictionary = {}
var civilization_by_team: Dictionary = {1: 13, 2: 13}
var full_tech_tree_enabled := false
var field_service_enabled := false
var expedition_field := preload("res://scripts/expedition_field.gd").new()
var population_by_team: Dictionary = {}
var population_reserved_by_team: Dictionary = {}
var population_cap_by_team: Dictionary = {}
var resource_approach_slots: Dictionary:
	get:
		return entity_store.resource_approach_slots
	set(value):
		entity_store.resource_approach_slots = value
var building_approach_slots: Dictionary:
	get:
		return entity_store.building_approach_slots
	set(value):
		entity_store.building_approach_slots = value
var last_build_failure: String = ""
var last_production_failure: String:
	get: return production_system.last_production_failure if production_system != null else ""
	set(value):
		if production_system != null: production_system.last_production_failure = value
var last_research_failure: String:
	get: return production_system.last_research_failure if production_system != null else ""
	set(value):
		if production_system != null: production_system.last_research_failure = value
var last_research_message: String:
	get: return production_system.last_research_message if production_system != null else ""
	set(value):
		if production_system != null: production_system.last_research_message = value
var last_completed_research_id: int:
	get: return production_system.last_completed_research_id if production_system != null else -1
	set(value):
		if production_system != null: production_system.last_completed_research_id = value
var next_production_order_id: int:
	get: return production_system.next_order_id if production_system != null else 1
	set(value):
		if production_system != null: production_system.next_order_id = value
var resource_stockpiles_by_team: Dictionary = {}
var victory_objectives: Array = []
var capturable_victory_objectives: Array[Dictionary] = []
var conquest_counts_by_team: Dictionary = {}
var conquest_tracked_by_id: Dictionary = {}
var score_by_team: Dictionary = {}

var food: int:
	get:
		return economy_system.get_resource_amount(1, 0) if economy_system != null else 180
	set(value):
		if economy_system != null:
			economy_system.set_resource_amount(1, 0, value)
var wood: int:
	get:
		return economy_system.get_resource_amount(1, 1) if economy_system != null else 120
	set(value):
		if economy_system != null:
			economy_system.set_resource_amount(1, 1, value)
var kills: int = 0
var battle_over: bool = false
var battle_message: String = ""

func _init(world_size: Vector2i = Vector2i(24, 24), restoring_checkpoint: bool = false) -> void:
	map_size = Vector2i(world_size.x, world_size.y)
	# A checkpoint supplies every terrain cell and elevation vertex. Do not
	# allocate a throwaway full map on the recovery thread before replacing it.
	terrain_elevation = TerrainElevation.new(map_size, not restoring_checkpoint)
	economy_system = SimulationEconomySystem.new()
	economy_system.reset()
	production_system = SimulationProductionSystem.new(self)
	combat_system = SimulationCombatSystem.new(self)
	gathering_system = SimulationGatheringSystem.new(self)
	construction_system = SimulationConstructionSystem.new(self)
	building_placement_system = SimulationBuildingPlacementSystem.new(self)
	foundation_system = SimulationFoundationSystem.new(self)
	movement_system = SimulationMovementSystem.new(self)
	death_system = SimulationDeathSystem.new(self)
	approach_system = SimulationApproachSystem.new(self)
	gate_system = GateSystem.new(self)
	entity_factory = SimulationEntityFactory.new(self)
	worker_role_system = WorkerRoleSystem.new(self)
	conversion_system = ConversionSystem.new(self)
	healing_system = HealingSystem.new(self)
	transport_system = TransportSystem.new(self)
	trade_system = TradeSystem.new(self)
	projectiles = combat_system.projectiles
	resolved_projectiles = combat_system.resolved_projectiles
	population_by_team = economy_system.population_by_team
	population_reserved_by_team = economy_system.population_reserved_by_team
	population_cap_by_team = economy_system.population_cap_by_team
	resource_stockpiles_by_team = economy_system.resource_stockpiles_by_team
	visibility_system = SimulationVisibilitySystem.new(map_size, Callable(self, "get_units"), Callable(self, "get_buildings"))
	fog_of_war = visibility_system.get_fog()
	navigation_grid = NavigationGrid.new(map_size, not restoring_checkpoint)
	if not restoring_checkpoint: navigation_grid.configure_elevation(Callable(self, "terrain_profile_at"))
	pathfinder = Pathfinder.new(navigation_grid)
	navigation_service = NavigationService.new(pathfinder)
	simulation_rng.seed = simulation_seed
	_configure_tick_pipeline()


func set_simulation_seed(value: int) -> void:
	simulation_seed = value
	simulation_rng.seed = simulation_seed


func set_performance_probe(probe: Variant) -> void:
	entity_changes.performance_probe = probe
	spatial_index.performance_probe = probe
	tick_pipeline.set_performance_probe(probe)
	pathfinder.set_performance_probe(probe)
	visibility_system.set_performance_probe(probe)

func set_gamespec(data: Dictionary) -> void:
	local_build_site_cache.clear()
	local_build_site_cache_bytes = 0
	build_query_scopes.clear()
	build_query_scope_bytes = 0
	ai_build_capture_cache.clear()
	building_placement_system.invalidate_site_cache()
	gamespec_data = data
	data_repository.configure_compatibility_gamespec(data)
	production_system.invalidate_option_catalogs()
	attack_animation_spec_cache.clear()


func set_terrain_catalog(data: Dictionary, refresh_cells: bool = true) -> void:
	navigation_grid.configure_restrictions(data.get("restrictions", []))
	if refresh_cells: navigation_grid.configure_terrain_ids(Callable(self, "terrain_id_at_cell"))
	pathfinder.clear_cache()
	navigation_service.clear_observations()


func set_object_catalog(data: Dictionary) -> void:
	local_build_site_cache.clear()
	building_placement_system.invalidate_site_cache()
	object_catalog_data = data
	data_repository.configure_objects(data)
	production_system.invalidate_option_catalogs()
	technology_system.configure(data)
	attack_animation_spec_cache.clear()
	for team in civilization_by_team.keys():
		initialize_team_rules(int(team))


func set_graphics_catalog(data: Dictionary) -> void:
	graphics_catalog_data = data
	# Attack timing uses animation frame events from this catalog.
	data_repository.rule_fingerprints["graphics"] = JSON.stringify(data, "", true, true).sha256_text()
	attack_animation_spec_cache.clear()


func set_runtime_catalog(data: Dictionary) -> void:
	local_build_site_cache.clear()
	building_placement_system.invalidate_site_cache()
	data_repository.configure_runtime(data)
	production_system.invalidate_option_catalogs()
	attack_animation_spec_cache.clear()
	var trade_policy: Dictionary = data_repository.runtime_metadata("trade_boat").get("trade", {})
	for team in civilization_by_team.keys():
		trade_system.initialize_team(int(team), trade_policy)


func set_team_civilization(team: int, civilization_id: int) -> void:
	player_registry.set_civilization(team, civilization_id)
	civilization_by_team[team] = civilization_id
	technology_system.set_team_civilization(team, civilization_id, not full_tech_tree_enabled)
	attack_animation_spec_cache.clear()
	trade_system.initialize_team(team, data_repository.runtime_metadata("trade_boat").get("trade", {}))
	if not object_catalog_data.is_empty():
		technology_system.reset_team(team)
		initialize_team_rules(team)


func set_alliance(first_team: int, second_team: int, allied: bool = true) -> void:
	player_registry.set_mutual_relation(first_team, second_team, "ally" if allied else "enemy")
	visibility_system.set_alliance(first_team, second_team, allied)
	_sync_shared_vision(first_team)
	_sync_shared_vision(second_team)
	if allied:
		_reveal_allied_town_centers(first_team, second_team)
		_reveal_allied_town_centers(second_team, first_team)
	if not allied:
		for transport in units + buildings:
			if transport_system.is_transport(transport) and int(transport.get("team", 0)) in [first_team, second_team]:
				transport_system.reconcile_ownership(transport)
	if not is_bulk_loading():
		update_fog_of_war()


func set_diplomacy_relation(source_team: int, target_team: int, relation: String) -> bool:
	if source_team <= 0 or target_team <= 0 or source_team == target_team:
		return false
	if not player_registry.players.has(source_team) or not player_registry.players.has(target_team):
		return false
	if relation not in PlayerRegistry.VALID_RELATIONS:
		return false
	player_registry.set_relation(source_team, target_team, relation)
	visibility_system.set_relation(source_team, target_team, relation == PlayerRegistry.ALLY)
	_sync_shared_vision(source_team)
	if relation == PlayerRegistry.ALLY:
		_reveal_allied_town_centers(source_team, target_team)
	if relation != PlayerRegistry.ALLY:
		for transport in units + buildings:
			if transport_system.is_transport(transport) and int(transport.get("team", 0)) in [source_team, target_team]:
				transport_system.reconcile_ownership(transport)
	if not is_bulk_loading():
		update_fog_of_war()
		_emit_domain_event("diplomacy_changed", {"source_team": source_team, "target_team": target_team, "relation": relation})
	return true


func _sync_shared_vision(observer_team: int) -> void:
	if observer_team <= 0:
		return
	for source_team_value in player_registry.all_teams():
		var source_team := int(source_team_value)
		if source_team > 0 and source_team != observer_team:
			visibility_system.set_shared_vision(observer_team, source_team, are_teams_allied(observer_team, source_team) and technology_system.grants_shared_vision(observer_team))


func _reveal_allied_town_centers(observer_team: int, ally_team: int) -> void:
	if observer_team <= 0 or ally_team <= 0:
		return
	var memory: Dictionary = last_known_buildings_by_player.get(observer_team, {})
	for building_value in buildings:
		var building: Dictionary = building_value
		if int(building.get("team", 0)) != ally_team or String(building.get("kind", "")) != "town_center" or float(building.get("hp", 0.0)) <= 0.0:
			continue
		var position := Vector2(building.get("pos", Vector2.ZERO))
		fog_of_war.reveal_explored_cell(observer_team, Vector2i(floori(position.x), floori(position.y)))
		if memory.has(int(building.get("id", -1))):
			continue
		memory[int(building.get("id", -1))] = {
			"id": int(building.get("id", -1)),
			"team": ally_team,
			"kind": "town_center",
			"entity_type": "building",
			"pos": position,
			"hp": 1.0,
			"max_hp": 1.0,
			"health_unknown": true,
			"location_only": true,
		}
	last_known_buildings_by_player[observer_team] = memory


func reveal_allied_town_centers(observer_team: int, ally_team: int) -> void:
	_reveal_allied_town_centers(observer_team, ally_team)


func restore_last_known_buildings(encoded: Dictionary) -> void:
	observer_memory.restore_last_known_buildings(self, encoded)


func configure_players(definitions: Array) -> void:
	player_registry.configure(definitions)
	civilization_by_team.clear()
	for player_value in definitions:
		var player: Dictionary = player_value
		var team := int(player.get("team", 0))
		if team > 0:
			civilization_by_team[team] = int(player.get("civilization_id", 13))
			trade_system.initialize_team(team, data_repository.runtime_metadata("trade_boat").get("trade", {}))

func reset_game(include_legacy_default: bool = true, preserve_bulk_load: bool = false) -> void:
	field_service_enabled = false
	expedition_field = preload("res://scripts/expedition_field.gd").new()
	shutdown_derived_state()
	entity_mutations.reset()
	cache_epoch += 1
	if not preserve_bulk_load:
		bulk_load_depth = 0
	foundation_system.pending_clearance.clear()
	entity_store.clear_units()
	entity_store.clear_resources()
	observer_memory.reset()
	local_build_site_cache.clear()
	build_option_catalog_cache.clear()
	render_entity_projection_cache.clear()
	static_obstructions.clear()
	movement_system.knowledge.clear()
	forest_resource_counts.clear()
	gate_system.reset()
	entity_store.clear_buildings()
	mark_combat_roster_dirty()
	combat_system.reset()
	ai_distress_system.reset()
	pending_domain_events.clear()
	capture_domain_events = false
	match_statistics.reset()
	entity_id_sequence.reset(1)
	spatial_index.clear()
	spatial_sync_system.reset()
	simulation_rng.seed = simulation_seed
	economy_system.reset()
	kills = 0
	battle_over = false
	battle_message = ""
	entity_store.clear_approaches()
	open_movement_envelopes_by_id.clear()
	building_navigation_cells_by_id.clear()
	last_build_failure = ""
	production_system.reset()
	transport_system.reset()
	trade_system.reset()
	victory_objectives.clear()
	capturable_victory_objectives.clear()
	conquest_counts_by_team.clear()
	conquest_tracked_by_id.clear()
	score_by_team.clear()
	victory_system.reset()
	player_registry.reset_match()
	technology_system.reset()
	for team in civilization_by_team.keys():
		trade_system.initialize_team(int(team), data_repository.runtime_metadata("trade_boat").get("trade", {}))
		apply_civilization_starting_resources(int(team))
		initialize_team_rules(int(team))
	visibility_system.reset()
	pathfinder.clear_cache()
	navigation_service.reset()
	destination_reservations.clear()
	if include_legacy_default:
		add_building(0, "town_center", Coordinates.clamp_world(Vector2(12.0, 12.0), map_size), 0)


func begin_bulk_load() -> void:
	bulk_load_depth += 1


func end_bulk_load(rebuild_grid: bool = true) -> void:
	if bulk_load_depth <= 0:
		push_error("end_bulk_load called without matching begin_bulk_load")
		return
	bulk_load_depth -= 1
	if bulk_load_depth > 0:
		return
	refresh_building_connectivity()
	if rebuild_grid:
		rebuild_spatial_index()
		pathfinder.prepare_native_kernels_for_units(units)
	update_fog_of_war()


func is_bulk_loading() -> bool:
	return bulk_load_depth > 0



func _record_terrain_change(cell: Vector2i = Vector2i(-1, -1)) -> void:
	if cell.x < 0 or cell.y < 0:
		ChangeJournal.record_full(terrain_change_history, terrain_revision, terrain_revision + 1, MAX_TERRAIN_CHANGE_HISTORY)
	else:
		ChangeJournal.record_cell(terrain_change_history, terrain_revision, cell, MAX_TERRAIN_CHANGE_HISTORY)
	terrain_revision += 1

func terrain_changed_cells_since(previous_revision: int) -> Variant:
	var change := cache_changes(CacheDependency.TERRAIN_SURFACE, previous_revision)
	return change["cells"] if not bool(change["full"]) and bool(change["exact"]) else null


func cache_stamp(domain: String, observer_team: int = 0) -> Dictionary:
	return CacheDependency.stamp(self, domain, observer_team)


func cache_changes(domain: String, previous: Variant, observer_team: int = 0) -> Dictionary:
	return CacheDependency.changes(self, domain, previous, observer_team)

func configure_map_data(map_data: Dictionary) -> void:
	map_data_revision += 1
	_record_terrain_change()
	map_terrain_ids.clear()
	map_reserved_foundation_cells.clear()
	for cell_value in map_data.get("reserved_foundation_cells", []):
		map_reserved_foundation_cells[Vector2i(cell_value)] = true
	var terrain_ids: Array = map_data.get("terrain_ids", [])
	for y in range(map_size.y):
		for x in range(map_size.x):
			var index := y * map_size.x + x
			if index < terrain_ids.size():
				map_terrain_ids[Vector2i(x, y)] = int(terrain_ids[index])
	terrain_elevation.clear()
	terrain_elevation.river_shape = map_data.get("rivers", {}).get("surface", {})
	terrain_elevation.configure_climate(map_data)
	var vertex_levels: Array = map_data.get("vertex_levels", [])
	var vertex_width := map_size.x + 1
	for y in range(map_size.y + 1):
		for x in range(map_size.x + 1):
			var index := y * vertex_width + x
			if index < vertex_levels.size():
				terrain_elevation.set_vertex(Vector2i(x, y), int(vertex_levels[index]))
	navigation_grid.configure_terrain(Callable(self, "terrain_kind_at_cell"))
	navigation_grid.configure_terrain_ids(Callable(self, "terrain_id_at_cell"))
	navigation_grid.configure_elevation(Callable(self, "terrain_profile_at"))
	pathfinder.clear_cache()
	navigation_service.clear_observations()
	sync_entity_elevations()
	if not is_bulk_loading():
		rebuild_navigation_grid()


func configure_static_obstructions(obstructions: Array) -> void:
	static_obstructions = obstructions.duplicate(true)
	if not is_bulk_loading():
		rebuild_navigation_grid()


func begin_event_capture() -> void:
	pending_domain_events.clear()
	capture_domain_events = true


func end_event_capture() -> void:
	capture_domain_events = false


func drain_domain_events() -> Array:
	var result: Array = pending_domain_events.duplicate(true)
	pending_domain_events.clear()
	return result


func _emit_domain_event(event_type: String, payload: Dictionary = {}) -> void:
	if not capture_domain_events:
		return
	pending_domain_events.append({
		"type": event_type,
		"payload": payload.duplicate(true),
	})


func emit_domain_event(event_type: String, payload: Dictionary = {}) -> void:
	_emit_domain_event(event_type, payload)


func record_attack_distress(attacker: Dictionary, target: Dictionary) -> void:
	if are_teams_allied(int(attacker.get("team", 0)), int(target.get("team", 0))):
		return
	notify_under_attack(attacker, target)
	ai_distress_system.record(attacker, target)


func notify_under_attack(attacker: Dictionary, target: Dictionary) -> void:
	var target_team := int(target.get("team", 0))
	if target_team <= 0 or are_teams_allied(int(attacker.get("team", 0)), target_team): return
	if capture_domain_events:
		emit_domain_event("under_attack", {"target_id": int(target.get("id", -1)), "target_team": target_team, "position": Vector2(target.get("pos", Vector2.ZERO))})


func reveal_ranged_attacker(attacker: Dictionary, target: Dictionary) -> void:
	var target_team := int(target.get("team", 0))
	if target_team <= 0 or are_teams_allied(int(attacker.get("team", 0)), target_team): return
	var fog := get_fog_of_war()
	fog.ensure_player(target_team)
	var cell := Vector2i(Vector2(attacker.get("pos", Vector2.ZERO)).floor())
	for observer in fog.states_by_player:
		if int(observer) == target_team or bool(fog.shared_vision_by_player.get(observer, {}).get(target_team, false)):
			fog.flash_visible_cell(int(observer), cell, 1.0)


func get_attack_distress_signals(team: int) -> Array:
	return ai_distress_system.presentation_for_team(team)

func add_unit(team: int, kind: String, position: Vector2, selected: bool, source_unit_id: int = -1) -> Dictionary:
	return entity_factory.add_unit(team, kind, position, selected, source_unit_id)

func add_resource(kind: String, position: Vector2, amount: int) -> Dictionary:
	return entity_factory.add_resource(kind, position, amount, true)


func add_scenario_resource(kind: String, position: Vector2, amount: int) -> Dictionary:
	return entity_factory.add_resource(kind, Coordinates.clamp_world(position, map_size), amount, false)


func _add_resource(kind: String, position: Vector2, amount: int, resolve_placement: bool) -> Dictionary:
	return entity_factory.add_resource(kind, position, amount, resolve_placement)

func resource_stats(kind: String) -> Dictionary:
	if data_repository.has_archetype(kind):
		return data_repository.object_record(kind, 0)
	var unit_id := 144 if kind == "tree" else 59 if kind == "berries" else -1
	return object_catalog_data.get("objects", {}).get("0:%d" % unit_id, {})


func resource_type_for(kind: String, source: Dictionary) -> int:
	var configured_type := int(data_repository.runtime_metadata(kind).get("resource_type_id", -1))
	if configured_type >= 0:
		return configured_type
	for storage_value in source.get("resources", {}).get("storage", []):
		var storage: Dictionary = storage_value
		if int(storage.get("type", -1)) >= 0 and float(storage.get("amount", 0.0)) > 0.0:
			return int(storage["type"])
	return 0 if kind == "berries" else 1 if kind == "tree" else -1


func find_resource_placement(desired: Vector2, radius: float, movement_domain: String = "land", restriction_id: int = -1) -> Vector2:
	return entity_factory.find_resource_placement(desired, radius, movement_domain, restriction_id)

func add_building(id: int, kind: String, position: Vector2, team: int = 1, completed: bool = true, placement_options: Dictionary = {}) -> Dictionary:
	return entity_factory.add_building(id, kind, position, team, completed, placement_options)

func remove_selection_for(team: int) -> void:
	for unit in units:
		if unit["team"] == team:
			set_entity_field(unit, "selected", false)

func get_selected_units(team: int) -> Array:
	var selected: Array = []
	for unit in units:
		if unit["team"] == team and unit["selected"] and unit["hp"] > 0.0:
			selected.append(unit)
	selected.sort_custom(func(left, right): return left["id"] < right["id"])
	return selected

func unit_stats(kind: String) -> Dictionary:
	return data_repository.simulation_stats(kind)


func building_placement_stats(kind: String, axis: int = 0) -> Dictionary:
	return GateSystem.placement_stats(unit_stats(kind), axis) if kind == "gate" else unit_stats(kind)


func apply_archetype_identity(entity: Dictionary, kind: String) -> void:
	var identifiers := data_repository.identifiers(kind)
	if identifiers.is_empty():
		return
	set_entity_field(entity, "internal_id", String(identifiers.get("internal_id", kind)))
	if int(entity.get("source_unit_id", -1)) < 0:
		set_entity_field(entity, "source_unit_id", int(identifiers.get("source_unit_id", -1)))
	set_entity_field(entity, "presentation_id", String(identifiers.get("presentation_id", kind)))
	set_entity_field(entity, "behavior_tags", data_repository.behavior_tags(kind))
	var identity: Dictionary = entity.get("components", {}).get("identity", {})
	identity["internal_id"] = entity["internal_id"]
	identity["source_unit_id"] = entity["source_unit_id"]
	identity["presentation_id"] = entity["presentation_id"]
	identity["behavior_tags"] = entity["behavior_tags"].duplicate()


func entity_has_behavior_tag(entity: Dictionary, tag: String) -> bool:
	if tag in entity.get("behavior_tags", []):
		return true
	# Compatibility for tests and old saves created before runtime-catalog v1.
	return tag == "drop_site" and String(entity.get("kind", "")) == "town_center"


func entity_is_worker(entity: Dictionary) -> bool:
	return EntityComponents.is_worker(entity)


func combat_source_context(entity: Dictionary) -> Dictionary:
	return {
		"entity_id": int(entity.get("id", -1)),
		"team": int(entity.get("team", 0)),
		"is_worker": entity_is_worker(entity),
	}


func configure_entity_combat_awareness(entity: Dictionary, initialize_stance: bool = true) -> void:
	var previous_combat_enabled := bool(entity.get("combat_enabled", false))
	var combat: Dictionary = entity.get("components", {}).get("combat", {})
	var attacks: Array = combat.get("attacks", [])
	var compatibility_kind := String(entity.get("kind", "")) in ["villager", "clubman", "archer", "enemy_clubman", "enemy_archer", "test_melee"]
	var source := object_record_by_id(int(entity.get("source_unit_id", -1)), int(entity.get("team", 0)))
	var combat_enabled := false
	if source.has("commands"):
		var commands: Array = entity.get("components", {}).get("worker", {}).get("commands", source.commands)
		combat_enabled = not attacks.is_empty() and commands.any(func(command): return int(command.get("type", -1)) in [7, 110])
	else:
		var conversion_enabled := conversion_system != null and conversion_system.is_converter(entity)
		combat_enabled = not attacks.is_empty() or (float(combat.get("attack_period", 0.0)) > 0.0 and not conversion_enabled) or compatibility_kind
	set_entity_field(entity, "combat_enabled", combat_enabled)
	if initialize_stance:
		var configured_stance := String(data_repository.runtime_metadata(String(entity.get("kind", ""))).get("combat_stance", ""))
		var default_stance := "stand_ground" if entity_is_static(entity) else ("defensive" if entity_is_worker(entity) else ("aggressive" if combat_enabled else "passive"))
		set_entity_field(entity, "stance", configured_stance if not configured_stance.is_empty() else default_stance)
	_refresh_combat_ranges(entity)
	if previous_combat_enabled != combat_enabled:
		mark_combat_roster_dirty()


func _refresh_combat_ranges(entity: Dictionary) -> void:
	var vision_range := maxf(0.0, float(entity.get("components", {}).get("vision", {}).get("range", 0.0)))
	if vision_range <= 0.0 and bool(entity.get("combat_enabled", false)):
		vision_range = 6.0
	set_entity_field(entity, "acquisition_range", vision_range)
	set_entity_field(entity, "chase_range", maxf(vision_range, maxf(0.85, float(entity.get("attack_range", 0.0)))) * 2.0)


func mark_combat_roster_dirty() -> void:
	combat_roster_revision += 1


func configure_unit_combat_awareness(unit: Dictionary) -> void:
	# Compatibility facade for tests and older callers. Combat capability is now
	# an entity component and therefore applies to mobile and static entities.
	configure_entity_combat_awareness(unit)


func entity_is_static(entity: Dictionary) -> bool:
	return String(entity.get("components", {}).get("movement", {}).get("domain", entity.get("movement_domain", "land"))) == "static"


func combat_target_domains(entity: Dictionary) -> Array[String]:
	if not entity_is_static(entity):
		var movement_domain := String(entity.get("movement_domain", entity.get("components", {}).get("movement", {}).get("domain", "land")))
		return [movement_domain] if movement_domain in ["land", "water"] else ["land"]
	var kind: String = entity.get("kind", "")
	if data_repository.target_domains_by_kind.has(kind): return data_repository.target_domains_by_kind[kind]
	return ["land"]


func refresh_building_connectivity() -> void:
	var occupied: Dictionary = {}
	for building_value in buildings:
		var building: Dictionary = building_value
		var group := String(data_repository.runtime_metadata(String(building.get("kind", ""))).get("connectivity_group", ""))
		set_entity_field(building, "connectivity_group", group)
		if group.is_empty() or float(building.get("hp", 0.0)) <= 0.0 or String(building.get("state", "complete")) == "destroyed":
			continue
		for cell_value in WallPlacement.connection_cells(building):
			var cell: Vector2i = cell_value
			occupied["%s:%d:%d" % [WallPlacement.connectivity_key(building), cell.x, cell.y]] = true
	var offsets := [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]
	for building_value in buildings:
		var building: Dictionary = building_value
		var group := String(building.get("connectivity_group", ""))
		var next_mask := 0
		if not group.is_empty() and float(building.get("hp", 0.0)) > 0.0 and String(building.get("state", "complete")) != "destroyed":
			for direction in range(offsets.size()):
				for cell_value in WallPlacement.connection_cells(building):
					var neighbor: Vector2i = Vector2i(cell_value) + offsets[direction]
					var key := "%s:%d:%d" % [WallPlacement.connectivity_key(building), neighbor.x, neighbor.y]
					if occupied.has(key):
						next_mask |= 1 << direction
						break
		if int(building.get("connection_mask", 0)) != next_mask:
			set_entity_field(building, "connection_mask", next_mask)
			set_entity_field(building, "connection_revision", int(building.get("connection_revision", 0)) + 1)


func plan_wall_line(team: int, cells: Array[Vector2i]) -> Dictionary:
	return WallPlacement.plan(self, team, cells)


func register_building_victory_objective(building: Dictionary) -> void:
	var category := String(data_repository.runtime_metadata(String(building.get("kind", ""))).get("victory_objective_category", ""))
	if category.is_empty() or int(building.get("victory_objective_id", -1)) >= 0:
		return
	var objective := add_victory_object(category, Vector2(building.get("pos", Vector2.ZERO)), int(building.get("team", 0)), String(building.get("state", "complete")) == "complete")
	set_entity_field(objective, "source_entity_id", int(building.get("id", -1)))
	set_entity_field(building, "victory_objective_id", int(objective["id"]))


func register_unit_victory_objective(unit: Dictionary) -> void:
	var metadata := data_repository.runtime_metadata(String(unit.get("kind", "")))
	var category := String(metadata.get("victory_objective_category", ""))
	if category.is_empty() or int(unit.get("victory_objective_id", -1)) >= 0:
		return
	var objective := add_victory_object(category, Vector2(unit.get("pos", Vector2.ZERO)), int(unit.get("team", 0)), true)
	set_entity_field(objective, "source_entity_id", int(unit.get("id", -1)))
	set_entity_field(objective, "logical_only", true)
	set_entity_field(unit, "victory_objective_id", int(objective["id"]))


func track_conquest_entity(entity: Dictionary) -> void:
	var entity_id := int(entity.get("id", -1))
	if entity_id < 0:
		return
	var old_team := int(conquest_tracked_by_id.get(entity_id, 0))
	var team := int(entity.get("team", 0))
	var is_building := buildings_by_id.has(entity_id)
	var qualifies := bool(entity.get("counts_for_conquest", true))
	if not is_building:
		qualifies = not entity_has_behavior_tag(entity, "noncombat_target") and (not entity_has_behavior_tag(entity, "capturable") or bool(entity.get("combat_enabled", false)))
	var new_team := team if team > 0 and float(entity.get("hp", 0.0)) > 0.0 and qualifies else 0
	if old_team == new_team:
		return
	if old_team > 0:
		conquest_counts_by_team[old_team] = maxi(0, int(conquest_counts_by_team.get(old_team, 0)) - 1)
	if new_team > 0:
		conquest_counts_by_team[new_team] = int(conquest_counts_by_team.get(new_team, 0)) + 1
		conquest_tracked_by_id[entity_id] = new_team
	else:
		conquest_tracked_by_id.erase(entity_id)


func rebuild_conquest_presence() -> void:
	conquest_counts_by_team.clear()
	conquest_tracked_by_id.clear()
	for unit in get_all_units_including_embarked():
		track_conquest_entity(unit)
	for building in buildings:
		track_conquest_entity(building)


func sync_unit_victory_objective(unit: Dictionary) -> void:
	var objective_id := int(unit.get("victory_objective_id", -1))
	if objective_id < 0:
		return
	for objective in victory_objectives:
		if int(objective.get("id", -1)) == objective_id:
			set_entity_field(objective, "team", int(unit.get("team", 0)))
			set_entity_field(objective, "completed", float(unit.get("hp", 0.0)) > 0.0)
			set_entity_field(objective, "active", float(unit.get("hp", 0.0)) > 0.0 and not bool(unit.get("removed", false)) and String(unit.get("cargo_state", "deployed")) != "embarked")
			set_entity_field(objective, "pos", Vector2(unit.get("pos", Vector2.ZERO)))
			victory_system.track_objective(objective)
			return


func update_capturable_objectives(delta: float = 3.0) -> void:
	for unit: Dictionary in capturable_units:
		if float(unit.get("hp", 0.0)) <= 0.0 or not entity_has_behavior_tag(unit, "capturable"):
			continue
		if _capture_scan_due(unit, delta):
			var teams := _objective_visitors(unit)
			if teams.size() == 1 and not teams.has(int(unit.get("team", 0))):
				transfer_entity_ownership(unit, int(teams.keys()[0]), -1, "proximity_capture", true)
		sync_unit_victory_objective(unit)
	for objective in capturable_victory_objectives:
		if not bool(objective.get("active", true)) or not _capture_scan_due(objective, delta):
			continue
		var discovery: bool = objective.get("category") == "discovery"
		var teams := _objective_visitors(objective, discovery)
		if discovery:
			var discovered: Dictionary = objective.get("discovered_by", {})
			for team: int in teams:
				if discovered.has(team) or team == int(objective.get("team", 0)):
					continue
				var flag := add_victory_object("discovery_flag", teams[team].pos, team, true, 162)
				discovered[team] = int(flag.id)
				technology_system.apply_rule_resource_effect(team, 13, 4, 1)
				emit_domain_event("discovery_found", {"objective_id": objective.id, "team": team, "flag_id": flag.id})
			if not discovered.is_empty():
				set_entity_field(objective, "discovered_by", discovered)
		elif teams.size() == 1 and not teams.has(int(objective.get("team", 0))):
			set_victory_object_owner(int(objective.id), int(teams.keys()[0]))


func _capture_scan_due(entity: Dictionary, delta: float) -> bool:
	# Both original actions recheck after three simulation seconds.
	var remaining := float(entity.get("capture_scan_remaining", 0.0)) - maxf(0.0, delta)
	if remaining > 0.00001:
		entity["capture_scan_remaining"] = remaining
		return false
	entity["capture_scan_remaining"] = 3.0
	return true


func _objective_visitors(objective: Dictionary, discovery: bool = false) -> Dictionary:
	var source_id := int(objective.get("source_unit_id", 158 if objective.get("category") == "ruin" else -1))
	var source := object_record_by_id(source_id, int(objective.get("team", 0)))
	# Capture 107 and discovery 108 enumerate whole map tiles within the
	# master's collision extents plus one tile in both directions.
	var radius: Array = source.get("geometry", {}).get("radius", [0.0, 0.0])
	var extents := Vector2(float(radius[0]), float(radius[1])) + Vector2.ONE
	var position := Vector2(objective.pos)
	var minimum := (position - extents).floor()
	var maximum := (position + extents).floor() + Vector2.ONE
	var tiles := Rect2(minimum, maximum - minimum)
	var visitors := {}
	var candidates: Array = spatial_index.query_aabb(tiles)
	if discovery:
		candidates.append_array(victory_objectives)
	for candidate: Dictionary in candidates:
		var team := int(candidate.get("team", 0))
		if team <= 0 or visitors.has(team) or not tiles.has_point(Vector2(candidate.pos)):
			continue
		if candidate.get("id") == objective.id or candidate.get("logical_only", false):
			continue
		if not discovery:
			if float(candidate.get("hp", 0.0)) <= 0.0 or candidate.get("state", "complete") != "complete":
				continue
			var other := object_record_by_id(int(candidate.get("source_unit_id", -1)), team)
			if int(other.get("unit_class", -1)) in [1, 11, 30] or entity_has_behavior_tag(candidate, "capturable"):
				continue
		visitors[team] = candidate
	return visitors


func sync_building_victory_objective(building: Dictionary) -> void:
	var objective_id := int(building.get("victory_objective_id", -1))
	if objective_id < 0:
		return
	for objective in victory_objectives:
		if int(objective.get("id", -1)) == objective_id:
			set_entity_field(objective, "team", int(building.get("team", 0)))
			set_entity_field(objective, "completed", String(building.get("state", "complete")) == "complete" and float(building.get("hp", 0.0)) > 0.0)
			set_entity_field(objective, "active", float(building.get("hp", 0.0)) > 0.0 and String(building.get("state", "complete")) != "destroyed")
			set_entity_field(objective, "pos", Vector2(building.get("pos", Vector2.ZERO)))
			victory_system.track_objective(objective)
			return


func deactivate_building_victory_objective(building: Dictionary) -> void:
	var objective_id := int(building.get("victory_objective_id", -1))
	if objective_id >= 0:
		remove_victory_object(objective_id)


func object_record_for(kind: String, team: int) -> Dictionary:
	if data_repository.has_archetype(kind):
		return data_repository.object_record(kind, int(civilization_by_team.get(team, 13)))
	var stats := unit_stats(kind)
	var unit_id := int(stats.get("unit_id", -1))
	if unit_id < 0:
		return {}
	return object_record_by_id(unit_id, team)


func object_record_by_id(unit_id: int, team: int) -> Dictionary:
	var objects: Dictionary = object_catalog_data.get("objects", {})
	var civilization_id := int(civilization_by_team.get(team, 13))
	var direct: Dictionary = objects.get("%d:%d" % [civilization_id, unit_id], {})
	if not direct.is_empty():
		return direct
	return objects.get("0:%d" % unit_id, {})


func civilization_record(team: int, common_rules: bool = false) -> Dictionary:
	# The first playable DAT row has the common pre-bonus resources. Gaia's
	# table is zeroed and Palmyra's already includes its tribute exemption.
	var civilization_id := 1 if common_rules else int(civilization_by_team.get(team, 13))
	for value in object_catalog_data.get("civilizations", []):
		var record: Dictionary = value
		if int(record.get("civilization_id", -1)) == civilization_id:
			return record
	return {}


func initialize_team_rules(team: int) -> void:
	var civilization := civilization_record(team, full_tech_tree_enabled)
	technology_system.set_team_civilization(team, int(civilization_by_team.get(team, 13)), not full_tech_tree_enabled)
	technology_system.initialize_rule_resources(team, civilization.get("resources", []))
	apply_technology_commands(team, technology_system.initialize_team(team), false)
	if full_tech_tree_enabled:
		technology_system.disable_scenario_object(team, 360)
	else:
		apply_technology_commands(team, technology_system.apply_effect_bundle(team, int(civilization.get("tech_tree_id", -1))), false)
	resolve_automatic_technologies(team)
	_sync_shared_vision(team)


func apply_civilization_starting_resources(team: int) -> void:
	var source: Array = civilization_record(team, full_tech_tree_enabled).get("resources", [])
	for resource_id in range(mini(4, source.size())):
		set_resource_amount(team, resource_id, roundi(float(source[resource_id])))

func _configure_tick_pipeline() -> void:
	tick_pipeline.clear()
	tick_pipeline.add_active("capture_previous_positions", Callable(self, "_tick_capture_previous_positions"))
	tick_pipeline.add_active("ai_distress", Callable(ai_distress_system, "advance"))
	tick_pipeline.add_active("trade_goods", Callable(trade_system, "advance_goods"))
	tick_pipeline.add_active("gates", Callable(self, "_tick_gates"))
	tick_pipeline.add_active("unit_orders", Callable(self, "_tick_unit_orders"))
	tick_pipeline.add_active("capturable_objectives", Callable(self, "_tick_capturable_objectives"))
	tick_pipeline.add_active("static_combat", Callable(combat_system, "advance_static_combatants"))
	tick_pipeline.add_active("death_lifecycle", Callable(self, "_tick_death_lifecycle"))
	tick_pipeline.add_active("resource_lifecycle", Callable(self, "_tick_resource_lifecycle"))
	tick_pipeline.add_active("production", Callable(production_system, "advance"))
	tick_pipeline.add_active("projectiles", Callable(combat_system, "advance_projectiles"))
	tick_pipeline.add_active("victory", Callable(self, "_tick_victory"))
	tick_pipeline.add_active("purge", Callable(self, "_tick_purge"))
	tick_pipeline.add_active("spatial_index", Callable(self, "_tick_spatial_index"))
	tick_pipeline.add_active("fog", Callable(self, "_tick_fog"))
	tick_pipeline.add_active("component_sync", Callable(self, "_tick_component_sync"))

	tick_pipeline.add_completed("death_lifecycle", Callable(self, "_tick_death_lifecycle"))
	tick_pipeline.add_completed("resource_lifecycle", Callable(self, "_tick_resource_lifecycle"))
	tick_pipeline.add_completed("projectiles", Callable(combat_system, "advance_projectiles"))
	tick_pipeline.add_completed("purge", Callable(self, "_tick_purge"))
	tick_pipeline.add_completed("spatial_index", Callable(self, "_tick_spatial_index"))
	tick_pipeline.add_completed("fog", Callable(self, "_tick_fog"))
	tick_pipeline.add_completed("component_sync", Callable(self, "_tick_component_sync"))


func advance(delta: float, player_team: int, enemy_team: int) -> String:
	assert(read_generation_pins == 0, "AI capture must finish at its fixed source boundary")
	var context := {
		"delta": delta,
		"player_team": player_team,
		"enemy_team": enemy_team,
	}
	tick_pipeline.run(battle_over, context)
	entity_changes.flush()
	if entity_changes.comparison_enabled:
		var missed: Array = entity_changes.compare(_entity_change_comparison_roster())
		assert(missed.is_empty(), "Untracked entity writes: " + str(missed))
	return battle_message


func tick_system_order(match_completed: bool = false) -> Array[String]:
	return tick_pipeline.system_order(match_completed)


func _tick_gates(context: Dictionary) -> void:
	gate_system.advance(maxf(0.0, float(context.get("delta", 0.0))))


func _tick_capture_previous_positions(context: Dictionary) -> void:
	var observer: Variant = tick_pipeline.stage_observer
	var started := Time.get_ticks_usec() if observer != null else 0
	var native_calls: int = unit_activity_registry.native_refresh_calls
	unit_activity_registry.synchronize(self)
	if observer != null: observer.observe_microseconds("simulation.activity.synchronize.native" if unit_activity_registry.native_refresh_calls > native_calls else "simulation.activity.synchronize.script", Time.get_ticks_usec() - started)
	unit_activity_registry.begin_tick(units, maxf(0.0, float(context.get("delta", 0.0))), tick_pipeline.stage_observer)
	if tick_pipeline.performance_probe != null:
		tick_pipeline.performance_probe.increment("entities.activity_scanned", units.size())


func _tick_unit_orders(context: Dictionary) -> void:
	update_units(float(context["delta"]), int(context["player_team"]), int(context["enemy_team"]))


func _tick_capturable_objectives(context: Dictionary) -> void:
	update_capturable_objectives(float(context["delta"]))


func _tick_victory(context: Dictionary) -> void:
	check_battle_state(int(context["player_team"]), int(context["enemy_team"]), float(context["delta"]))


func _tick_death_lifecycle(context: Dictionary) -> void:
	advance_death_only(float(context["delta"]))


func _tick_resource_lifecycle(context: Dictionary) -> void:
	advance_resource_lifecycle(float(context["delta"]))


func _tick_purge(_context: Dictionary) -> void:
	purge_removed_units()


func _tick_spatial_index(_context: Dictionary) -> void:
	if not spatial_sync_system.advance(spatial_index, unit_activity_registry.ordered_units(), units, buildings):
		rebuild_spatial_index(false)


func _tick_component_sync(_context: Dictionary) -> void:
	# Active units, static combatants, resources, construction and damage each
	# synchronize at their mutation site. Only embarked units are outside those
	# normal update loops and need a final compatibility sync here.
	for unit in transport_system.all_embarked_units():
		EntityComponents.sync_dynamic(unit)

func rebuild_spatial_index(rebuild_navigation: bool = true) -> void:
	spatial_index.clear()
	for unit in units:
		if unit["hp"] > 0.0:
			spatial_index.insert(unit, unit["pos"], float(unit.get("footprint_radius", 0.31)), "unit")
	for building in buildings:
		if building["hp"] > 0.0:
			var half_size: Vector2 = building["footprint"]["half_size"]
			spatial_index.insert(building, building["pos"], half_size.length(), "obstacle")
	spatial_sync_system.note_rebuilt()
	if rebuild_navigation:
		rebuild_navigation_grid()

func rebuild_navigation_grid() -> void:
	if navigation_grid != null:
		navigation_grid.configure_terrain_ids(Callable(self, "terrain_id_at_cell"))
		navigation_grid.rebuild(resource_nodes, buildings, static_obstructions)
		for building in buildings:
			building_navigation_cells_by_id[int(building.get("id", -1))] = _building_navigation_cells(building)


func _building_navigation_cells(building: Dictionary) -> Array:
	return NavigationGrid.building_navigation_cells(building)


func sync_building_navigation_occupancy(building: Dictionary) -> void:
	_sync_building_navigation_occupancy(building)


func _sync_building_navigation_occupancy(building: Dictionary) -> void:
	# Footprint-local delta against the last synced cells so a single placement,
	# destruction or age-upgrade never pays the full-map reconcile.
	if navigation_grid == null:
		return
	var building_id := int(building.get("id", -1))
	var desired: Array = _building_navigation_cells(building)
	var previous: Array = building_navigation_cells_by_id.get(building_id, [])
	if previous.is_empty() and desired.is_empty():
		return
	var desired_set := {}
	for cell in desired:
		desired_set[cell] = true
	var previous_set := {}
	for cell in previous:
		previous_set[cell] = true
	var released: Array = []
	for cell in previous:
		if not desired_set.has(cell):
			released.append(cell)
	var occupied: Array = []
	for cell in desired:
		if not previous_set.has(cell):
			occupied.append(cell)
	if not released.is_empty():
		navigation_grid.release_occupant(released, "building", building_id)
	if not occupied.is_empty():
		navigation_grid.occupy(occupied, "building", building_id)
	if desired.is_empty():
		building_navigation_cells_by_id.erase(building_id)
	else:
		building_navigation_cells_by_id[building_id] = desired.duplicate()


func release_building_navigation_occupancy(building: Dictionary) -> void:
	_release_building_navigation_occupancy(building)


func _release_building_navigation_occupancy(building: Dictionary) -> void:
	if navigation_grid == null:
		return
	var building_id := int(building.get("id", -1))
	var cells: Array = building_navigation_cells_by_id.get(building_id, building.get("occupied_cells", []))
	if not cells.is_empty():
		navigation_grid.release_occupant(cells, "building", building_id)
	building_navigation_cells_by_id.erase(building_id)


func configure_demo_elevation(center: Vector2i, radius: int = 4, maximum_elevation: int = 2) -> void:
	terrain_elevation.generate_radial_hill(center, radius, maximum_elevation)
	navigation_grid.configure_elevation(Callable(self, "terrain_profile_at"))
	pathfinder.clear_cache()
	sync_entity_elevations()


func terrain_profile_at(cell: Vector2i) -> Dictionary:
	return terrain_elevation.cell_profile(cell)


func terrain_id_at_cell(cell: Vector2i) -> int:
	if int(forest_resource_counts.get(cell, 0)) > 0:
		return _terrain_id_with_forest_resource(cell)
	return int(map_terrain_ids.get(cell, TerrainRules.terrain_id_for_logical(TerrainRules.terrain_at(cell))))


func _register_forest_resource(resource: Dictionary) -> void:
	var cell := Vector2i(floori(float(resource.get("pos", Vector2.ZERO).x)), floori(float(resource.get("pos", Vector2.ZERO).y)))
	var previous := int(forest_resource_counts.get(cell, 0))
	var previous_terrain := terrain_id_at_cell(cell)
	forest_resource_counts[cell] = previous + 1
	# Imported ground is independent of the standing tree. A resource change
	# must not invalidate every terrain/fog mesh unless its surface changed.
	if terrain_id_at_cell(cell) != previous_terrain:
		_record_terrain_change(cell)
	if navigation_grid != null and previous == 0:
		navigation_grid.set_terrain_id(cell, _terrain_id_with_forest_resource(cell))


func register_forest_resource(resource: Dictionary) -> void:
	_register_forest_resource(resource)


func unregister_forest_resource(resource: Dictionary) -> void:
	_unregister_forest_resource(resource)


func _unregister_forest_resource(resource: Dictionary) -> void:
	if String(resource.get("kind", "")) != "tree":
		return
	var position: Vector2 = resource.get("pos", Vector2.ZERO)
	var cell := Vector2i(floori(position.x), floori(position.y))
	var previous_terrain := terrain_id_at_cell(cell)
	var remaining := int(forest_resource_counts.get(cell, 0)) - 1
	if remaining > 0:
		forest_resource_counts[cell] = remaining
	else:
		forest_resource_counts.erase(cell)
		if navigation_grid != null:
			navigation_grid.set_terrain_id(cell, int(map_terrain_ids.get(cell, TerrainRules.terrain_id_for_logical(TerrainRules.terrain_at(cell)))))
	if terrain_id_at_cell(cell) != previous_terrain:
		_record_terrain_change(cell)


func _terrain_id_with_forest_resource(cell: Vector2i) -> int:
	var source_terrain_id := int(map_terrain_ids.get(cell, TerrainRules.terrain_id_for_logical(TerrainRules.terrain_at(cell))))
	if TerrainRules.is_environment_terrain_id(source_terrain_id):
		# A tree must not replace the explicitly selected environment material.
		# Its resource footprint already provides the movement obstruction.
		return source_terrain_id
	return source_terrain_id if TerrainRules.is_source_forest_terrain_id(source_terrain_id) else int(TerrainRules.TERRAIN_IDS["forest_floor"])


func terrain_kind_at_cell(cell: Vector2i) -> String:
	return TerrainRules.logical_for_terrain_id(terrain_id_at_cell(cell))


func create_building(team: int, kind: String, position: Vector2, completed: bool = true) -> Dictionary:
	return add_building(entity_id_sequence.next(), kind, position, team, completed)


func elevation_at(position: Vector2) -> float:
	return terrain_elevation.elevation_at_world(position)


func sync_entity_elevations() -> void:
	for unit in units:
		set_entity_field(unit, "elevation", elevation_at(unit["pos"]))
	for resource in resource_nodes:
		set_entity_field(resource, "elevation", elevation_at(resource["pos"]))
	for building in buildings:
		set_entity_field(building, "elevation", elevation_at(building["pos"]))
	sync_all_components()


func sync_all_components() -> void:
	for unit in units:
		EntityComponents.sync_dynamic(unit)
	for unit in transport_system.all_embarked_units():
		EntityComponents.sync_dynamic(unit)
	for resource in resource_nodes:
		EntityComponents.sync_dynamic(resource)
	for building in buildings:
		EntityComponents.sync_dynamic(building)


func update_fog_of_war() -> void:
	_tick_fog({"force": true})


func refresh_changed_fog_of_war() -> void:
	# Runtime lifecycle/capability writes already enter entity_changes. Publish
	# those immediately; unrelated moving sources retain the normal sight lane.
	# Explicit full refresh remains available for load/scenario replacement.
	_tick_fog({})


func _tick_fog(context: Dictionary) -> void:
	# Coarse owner measurements must retain the real native actor path. These
	# five whole-phase timers do not enable per-entity performance probes.
	var probe: Variant = tick_pipeline.performance_probe if tick_pipeline.performance_probe != null else tick_pipeline.stage_observer
	var stage_started := Time.get_ticks_usec() if probe != null else 0
	var building_sample: Dictionary = entity_read_index.update_building_memory(self, true)
	if probe != null:
		probe.observe_microseconds("simulation.fog.memory_before", Time.get_ticks_usec() - stage_started)
		stage_started = Time.get_ticks_usec()
	visibility_system.configure_source(self)
	var coarse_fog_probe := tick_pipeline.performance_probe == null and probe != null
	if coarse_fog_probe: visibility_system.fog.set_performance_probe(probe)
	visibility_system.advance(context)
	if coarse_fog_probe: visibility_system.fog.set_performance_probe(null)
	if probe != null:
		probe.observe_microseconds("simulation.fog.advance", Time.get_ticks_usec() - stage_started)
		stage_started = Time.get_ticks_usec()
	entity_read_index.update_building_memory(self, false, building_sample)
	if probe != null:
		probe.observe_microseconds("simulation.fog.memory_after", Time.get_ticks_usec() - stage_started)
		stage_started = Time.get_ticks_usec()
	var fog = get_fog_of_war()
	# Sample sight even while units are idle. A planner first created much later
	# must not learn hidden changes to terrain the player saw earlier.
	for observer_value in fog.states_by_player:
		if int(observer_value) > 0:
			movement_system.knowledge.planner(self, int(observer_value))
	if probe != null:
		probe.observe_microseconds("simulation.fog.path_memory", Time.get_ticks_usec() - stage_started)
		stage_started = Time.get_ticks_usec()
	# Resource memory is sampled at the exact visibility transition. This keeps
	# hidden state frozen even when an AI snapshot is requested less often than
	# the simulation tick.
	var sampled_resources := {}
	for observer_value in known_resources_by_player:
		var observer_team := int(observer_value)
		var cached: Dictionary = known_resources_by_player[observer_value]
		observer_memory._refresh_known_resource_cache(self, observer_team, cached, fog, sampled_resources)
	if probe != null: probe.observe_microseconds("simulation.fog.resource_memory", Time.get_ticks_usec() - stage_started)

func query_units_near(position: Vector2, radius: float) -> Array:
	return spatial_index.query_circle(position, radius, "unit")


func _has_external_formation_unit(bounds: Rect2, formation_group_id: int) -> bool:
	return spatial_index.has_external_unit_in_aabb(bounds, formation_group_id)


func query_combat_entities_near(position: Vector2, radius: float) -> Array:
	var origin := {"pos": position, "footprint_radius": 0.0}
	var result: Array = []
	for entity in spatial_index.query_circle(position, maxf(0.0, radius)):
		if float(entity.get("hp", 0.0)) <= 0.0:
			continue
		if CombatRules.edge_distance(origin, entity) <= maxf(0.0, radius) + 0.0001:
			result.append(entity)
	result.sort_custom(func(left, right): return int(left.get("id", -1)) < int(right.get("id", -1)))
	return result


func update_units(delta: float, player_team: int, enemy_team: int) -> void:
	if not foundation_system.pending_clearance.is_empty():
		foundation_system.advance_clearance()
	var probe: Variant = tick_pipeline.performance_probe
	# Boundary timings preserve the native actor span; only the explicit fine
	# probe enters per-actor script instrumentation. Never pass this observer
	# as actor_context.probe or use it for movement admission.
	var order_phase_probe: Variant = probe if probe != null else tick_pipeline.stage_observer
	var activity_started := Time.get_ticks_usec() if order_phase_probe != null else 0
	# The regular fixed-tick pipeline prepares activity before entering this
	# method. Keep the public method self-contained as well: scenarios, tools and
	# compatibility callers are allowed to advance unit orders directly.
	if not unit_activity_registry.tick_prepared:
		unit_activity_registry.synchronize(self)
	unit_activity_registry.ensure_tick(units, delta)
	if order_phase_probe != null: order_phase_probe.observe_microseconds("simulation.unit_orders.tick_preparation", Time.get_ticks_usec() - activity_started)
	movement_neighbor_query_microseconds = 0
	movement_local_calculation_microseconds = 0
	movement_integration_microseconds = 0
	movement_arrival_microseconds = 0
	movement_native_unit_updates = 0
	movement_native_neighbor_candidates = 0
	pathfinder.reset_path_query_tick_observation()
	var phase_started := Time.get_ticks_usec() if order_phase_probe != null else 0
	var active_units: Array = unit_activity_registry.ordered_units()
	if probe != null:
		probe.increment("simulation.unit_orders.active_units", active_units.size())
		probe.increment("simulation.unit_orders.idle_units_skipped", maxi(0, units.size() - active_units.size()))
	if formation_cohesion_active:
		if not formation_groups_view.is_empty():
			FormationCohesion.update_active_groups(
				formation_groups_view,
				units_by_id,
				Callable(self, "_has_external_formation_unit"),
				spatial_index.maximum_unit_radius,
				spatial_index.maximum_unit_clearance,
				delta,
				open_movement_envelopes_by_id,
				navigation_grid.revision
			)
		elif unit_activity_registry.has_active_formation():
			FormationCohesion.update(units, Callable(self, "_has_external_formation_unit"), open_movement_envelopes_by_id, navigation_grid.revision)
	if order_phase_probe != null:
		order_phase_probe.observe_microseconds("simulation.unit_orders.formation_cohesion", Time.get_ticks_usec() - phase_started)
		phase_started = Time.get_ticks_usec()
	_release_finished_combat_reservations()
	if order_phase_probe != null:
		order_phase_probe.observe_microseconds("simulation.unit_orders.combat_reservations", Time.get_ticks_usec() - phase_started)
		phase_started = Time.get_ticks_usec()
	pathfinder.configure_entity_change_source(self)
	pathfinder.prepare_native_movement_snapshot(units if unit_activity_registry.has_movement_candidate() else [])
	var batch_started := Time.get_ticks_usec() if order_phase_probe != null else 0
	if order_phase_probe != null: order_phase_probe.observe_microseconds("simulation.unit_orders.native_movement_capture", batch_started - phase_started)
	var combined_motion: bool = unit_activity_registry.tick_prepared and movement_system.native_combined_motion_enabled and movement_system.native_combined_motion_supported and movement_system.native_integration_enabled and movement_system.native_progress_enabled and not movement_system.profile_progress_alternatives and not movement_system.profile_motion_alternatives
	pathfinder.prepare_native_movement_batch(active_units, delta, task_coordinator, open_movement_envelopes_by_id, combined_motion)
	if order_phase_probe != null:
		order_phase_probe.observe_microseconds("simulation.unit_orders.native_movement_batch", Time.get_ticks_usec() - batch_started)
		if pathfinder.profile_owner_movement_dispatch:
			order_phase_probe.observe_microseconds("simulation.unit_orders.movement_dispatch.owner_only" if pathfinder.owner_movement_dispatch_tick else "simulation.unit_orders.movement_dispatch.batch_scan", Time.get_ticks_usec() - batch_started)
		order_phase_probe.observe_microseconds("simulation.unit_orders.native_movement_snapshot", Time.get_ticks_usec() - phase_started)
	var preparation_microseconds := 0
	var task_microseconds := 0
	var task_microseconds_by_kind: Dictionary = {}
	var gather_microseconds_by_stage: Dictionary = {}
	var presentation_microseconds := 0
	var animation_microseconds := 0
	var component_sync_microseconds := 0
	var boarding_ready: Array = []
	var unloading_ready: Array = []
	var task_order_update := {
		"moving": false,
		"animation_state": AnimationController.IDLE,
		"attack_target": null,
	}
	var active_unit_index := 0
	var last_processed_unit_order := -1
	var checked_moves: bool = movement_system.use_checked_moves()
	var actor_context := {"domain_result":[false,AnimationController.IDLE,null],"animation_states":AnimationController.ALL_STATES,"animation_clips":AnimationController.STATE_TO_CLIP,"gather_visuals":GATHER_VISUALS,"gather_action":GATHER_UPDATE_ACTION,"probe":probe,"checked_moves":checked_moves,"player":player_team,"boarding":boarding_ready,"unloading":unloading_ready,"task_state":task_order_update,"preparation_us":0,"task_us":0,"animation_us":0,"task_kinds":task_microseconds_by_kind,"gather_stages":gather_microseconds_by_stage}
	var stage_observer: Variant = tick_pipeline.stage_observer
	var actors_started := Time.get_ticks_usec() if stage_observer != null else 0
	var unit_span: Dictionary = movement_system.prepare_unit_span(active_units, checked_moves and probe == null, actor_context)
	if not unit_span.is_empty():
		var progress: Dictionary = movement_system.advance_unit_span(unit_span, delta)
		if not progress.is_empty():
			if bool(progress.get("failed", false)): return
			active_unit_index = int(progress["index"])
			last_processed_unit_order = int(progress["last_order"])
	while active_unit_index < active_units.size():
		var unit: Dictionary = active_units[active_unit_index]
		active_unit_index += 1
		var active_unit_id := int(unit.get("id", -1))
		var active_unit_order := unit_activity_registry.order_of(active_unit_id)
		if active_unit_order <= last_processed_unit_order:
			continue
		last_processed_unit_order = active_unit_order
		if movement_system.actor_order_observer.is_valid():
			if not movement_system.actor_order_observer.call(unit, delta, actor_context, false): return
		elif not _advance_actor_order(unit, delta, actor_context): return
	if stage_observer != null:
		var actors_elapsed := Time.get_ticks_usec() - actors_started
		stage_observer.observe_microseconds("simulation.unit_orders.actors", actors_elapsed)
		if movement_system.profile_ordered_gather_controller:
			stage_observer.observe_microseconds("simulation.unit_orders.actors.gather_controller_native" if movement_system.ordered_gather_controller_tick else "simulation.unit_orders.actors.gather_controller_reference", actors_elapsed)
		if movement_system.profile_full_actor_pipeline:
			stage_observer.observe_microseconds("simulation.unit_orders.actors.full_pipeline" if movement_system.full_actor_pipeline_tick_native else "simulation.unit_orders.actors.reference_pipeline", actors_elapsed)
		if movement_system.profile_common_movement_pipeline:
			stage_observer.observe_microseconds("simulation.unit_orders.actors.common_pipeline" if movement_system.common_movement_pipeline_tick_native else "simulation.unit_orders.actors.reference", actors_elapsed)
		if pathfinder.profile_owner_movement_dispatch:
			stage_observer.observe_microseconds("simulation.unit_orders.actors.owner_dispatch" if pathfinder.owner_movement_dispatch_tick else "simulation.unit_orders.actors.batch_dispatch", actors_elapsed)
		if movement_system.profile_scoped_resource_digest:
			stage_observer.observe_microseconds("simulation.unit_orders.actors.scoped_digest" if movement_system.scoped_resource_digest_tick else "simulation.unit_orders.actors.global_digest_guard", actors_elapsed)
	if probe != null:
		preparation_microseconds = int(actor_context["preparation_us"])
		task_microseconds = int(actor_context["task_us"])
		animation_microseconds = int(actor_context["animation_us"])
	var finish_started := Time.get_ticks_usec() if order_phase_probe != null else 0
	pathfinder.finish_native_movement_batch()
	if order_phase_probe != null: order_phase_probe.observe_microseconds("simulation.unit_orders.movement_join", Time.get_ticks_usec() - finish_started)
	finish_started = Time.get_ticks_usec() if order_phase_probe != null else 0
	movement_system.settle_mobile_overlaps(active_units, delta)
	if order_phase_probe != null:
		var contacts_elapsed := Time.get_ticks_usec() - finish_started
		order_phase_probe.observe_microseconds("simulation.unit_orders.contacts", contacts_elapsed)
		if movement_system.profile_contact_frame:
			order_phase_probe.observe_microseconds("simulation.unit_orders.contacts.flat_frame" if movement_system.contact_frame_tick_native else "simulation.unit_orders.contacts.dictionary_frame", contacts_elapsed)
	if probe != null:
		presentation_microseconds = animation_microseconds + component_sync_microseconds
		probe.observe_microseconds("simulation.unit_orders.preparation", preparation_microseconds)
		probe.observe_microseconds("simulation.unit_orders.task", task_microseconds)
		var task_kinds := task_microseconds_by_kind.keys()
		task_kinds.sort()
		for task_kind in task_kinds:
			probe.observe_microseconds("simulation.unit_orders.task.%s" % String(task_kind), int(task_microseconds_by_kind[task_kind]))
		var gather_stages := gather_microseconds_by_stage.keys()
		gather_stages.sort()
		for gather_stage in gather_stages:
			probe.observe_microseconds("simulation.unit_orders.task.gather.%s" % String(gather_stage), int(gather_microseconds_by_stage[gather_stage]))
		probe.observe_microseconds("simulation.unit_orders.animation_sync", presentation_microseconds)
		probe.observe_microseconds("simulation.unit_orders.animation", animation_microseconds)
		probe.observe_microseconds("simulation.unit_orders.component_sync", component_sync_microseconds)
		probe.observe_microseconds("simulation.movement.neighbor_query", movement_neighbor_query_microseconds)
		probe.observe_microseconds("simulation.movement.local_calculation", movement_local_calculation_microseconds)
		probe.observe_microseconds("simulation.movement.integration", movement_integration_microseconds)
		probe.observe_microseconds("simulation.movement.arrival", movement_arrival_microseconds)
		probe.observe_microseconds("simulation.navigation.path_queries", pathfinder.path_query_tick_microseconds())
		probe.increment("movement.native_unit_updates", movement_native_unit_updates)
		probe.increment("movement.native_neighbor_candidates", movement_native_neighbor_candidates)
	finish_started = Time.get_ticks_usec() if order_phase_probe != null else 0
	transport_system.finish_boarding_tick(boarding_ready)
	transport_system.finish_unloading_tick(unloading_ready)
	if order_phase_probe != null:
		order_phase_probe.observe_microseconds("simulation.unit_orders.transport_commit", Time.get_ticks_usec() - finish_started)
		finish_started = Time.get_ticks_usec()
	if not checked_moves or not movement_system.publish_active_controls(active_units):
		for unit in active_units:
			# Private work/faith and pure movement helpers change nested state.
			notify_entity_changed(unit, EntityChangeJournal.ACTIVITY | EntityChangeJournal.CONTROL)
	if order_phase_probe != null:
		order_phase_probe.observe_microseconds("simulation.unit_orders.end_publish", Time.get_ticks_usec() - finish_started)
		finish_started = Time.get_ticks_usec()
	unit_activity_registry.finish_tick(tick_pipeline.stage_observer)
	if order_phase_probe != null: order_phase_probe.observe_microseconds("simulation.unit_orders.registry_finish", Time.get_ticks_usec() - finish_started)


func _continue_actor_order_after_prepare(unit: Dictionary, delta: float, actor_context: Dictionary) -> bool:
	# The native owner completed timers before movement admission failed.
	# Continue at the domain stage; do not replay timers or checked movement.
	return _advance_actor_order(unit, delta, actor_context, true, true)


func _advance_actor_order(unit: Dictionary, delta: float, actor_context: Dictionary, checked_already: bool = false, prepared: bool = false) -> bool:
	var probe: Variant = actor_context["probe"]
	var checked_moves: bool = bool(actor_context["checked_moves"]) and not checked_already
	var phase_started := Time.get_ticks_usec() if probe != null else 0
	if unit["hp"] <= 0.0:
		begin_death(unit)
		if probe != null:
			actor_context["preparation_us"] += Time.get_ticks_usec() - phase_started
		return true
	var position_before_tick: Vector2 = unit.get("pos", Vector2.ZERO)
	var task_name := String(unit.get("task", "idle"))
	if checked_moves and task_name in ["move", "attack_move"]:
		var checked_started := Time.get_ticks_usec() if probe != null else 0
		if movement_system.advance_checked_move(unit, delta):
			if probe != null:
				var checked_elapsed := Time.get_ticks_usec() - checked_started
				actor_context["task_us"] += checked_elapsed
				actor_context["task_kinds"][task_name] = int(actor_context["task_kinds"].get(task_name, 0)) + checked_elapsed
				probe.observe_microseconds("simulation.unit_orders.checked_move", checked_elapsed)
			return true
	var stable_idle_tick: bool = (
		task_name == "idle"
		and unit.get("path", []).is_empty()
		and int(unit.get("path_index", 0)) == 0
		and Vector2(unit.get("target", position_before_tick)) == position_before_tick
	)
	if not prepared:
		if float(unit["cooldown"]) > 0.0:
			set_entity_field(unit, "cooldown", maxf(0.0, float(unit["cooldown"]) - delta))
		if float(unit["work"]) > 0.0:
			set_entity_field(unit, "work", maxf(0.0, float(unit["work"]) - delta))
		if bool(unit["components"]["conversion"]["enabled"]):
			conversion_system.advance_faith(unit, delta)
		if int(unit["retaliation_target_id"]) >= 0:
			_update_huntable_reaction(unit)
	if probe != null:
		actor_context["preparation_us"] += Time.get_ticks_usec() - phase_started
		phase_started = Time.get_ticks_usec()
	var gather_stage_name := String(unit.get("gather_stage", "none")) if task_name == "gather" else ""
	_advance_actor_domain(unit, delta, actor_context, task_name, stable_idle_tick)
	var result: Array = actor_context["domain_result"]
	var moving := bool(result[0])
	var animation_state := String(result[1])
	var attack_target: Variant = result[2]

	if probe != null:
		var task_elapsed := Time.get_ticks_usec() - phase_started
		actor_context["task_us"] += task_elapsed
		actor_context["task_kinds"][task_name] = int(actor_context["task_kinds"].get(task_name, 0)) + task_elapsed
		if task_name == "gather":
			actor_context["gather_stages"][gather_stage_name] = int(actor_context["gather_stages"].get(gather_stage_name, 0)) + task_elapsed
		phase_started = Time.get_ticks_usec()
	if moving and animation_state != AnimationController.CARRY:
		animation_state = AnimationController.MOVE
	var restart_attack_clip := animation_state == AnimationController.ATTACK_WINDUP and String(unit.get("anim_state", "")) == AnimationController.ATTACK_RECOVER
	advance_entity_animation(unit, animation_state, delta, restart_attack_clip)
	if attack_target != null:
		apply_attack_frame_event(unit, attack_target, int(actor_context["player"]))
	if probe != null:
		actor_context["animation_us"] += Time.get_ticks_usec() - phase_started
	# Dynamic component mirrors are projected on snapshot/presentation
	# boundaries. Authoritative systems above operate on the unit runtime
	# fields, so rewriting the same nested Dictionaries for every entity on
	# every tick only duplicates state and dominates large moving groups.
	return true


# A domain continuation excludes timers, faith/reaction and animation. Both
# owners enter it once at the same point in the actor's observable order.
func _advance_actor_domain(unit: Dictionary, delta: float, actor_context: Dictionary, task_name: String, stable_idle_tick: bool) -> void:
	var moving := false
	var animation_state := AnimationController.IDLE
	var attack_target: Variant = null
	match task_name:
		"board":
			moving = transport_system.advance_board_order(unit, delta, actor_context["boarding"])
		"unload":
			moving = transport_system.advance_unload_order(unit, delta, actor_context["unloading"])
		"trade":
			var trade_update := trade_system.advance_unit(unit, delta)
			moving = bool(trade_update.get("moving", false))
			animation_state = String(trade_update.get("animation_state", AnimationController.IDLE))
		"attack_ground", "attack":
			combat_system.advance_unit_order(unit, delta, actor_context["task_state"])
			moving = bool(actor_context["task_state"]["moving"])
			animation_state = String(actor_context["task_state"]["animation_state"])
			attack_target = actor_context["task_state"]["attack_target"]
		"convert":
			conversion_system.advance_unit_order(unit, delta, actor_context["task_state"])
			moving = bool(actor_context["task_state"]["moving"])
			animation_state = String(actor_context["task_state"]["animation_state"])
		"heal":
			healing_system.advance_unit_order(unit, delta, actor_context["task_state"])
			moving = bool(actor_context["task_state"]["moving"])
			animation_state = String(actor_context["task_state"]["animation_state"])
		"gather":
			var gather_update := update_gather_order(unit, delta)
			var visual: Array = GATHER_VISUALS.get(gather_update, GATHER_VISUALS[GATHER_UPDATE_IDLE])
			moving = bool(visual[0])
			animation_state = String(visual[1])
		"build", "repair":
			construction_system.advance_unit_order(unit, delta, actor_context["task_state"])
			moving = bool(actor_context["task_state"]["moving"])
			animation_state = String(actor_context["task_state"]["animation_state"])
		"idle":
			if stable_idle_tick:
				# Preserve the observable effects of move_unit's arrived branch
				# without querying neighbours or rebuilding movement state.
				if Vector2(unit.get("actual_velocity", Vector2.ZERO)) != Vector2.ZERO:
					set_entity_field(unit, "actual_velocity", Vector2.ZERO)
				if int(unit.get("stuck_ticks", 0)) != 0 or int(unit.get("push_priority", 0)) != int(unit.get("base_push_priority", unit.get("push_priority", 0))):
					StuckRecovery.reset(unit)
			else:
				moving = movement_system.move_unit(unit, delta)
		_:
			moving = movement_system.move_unit(unit, delta)

	var result: Array = actor_context.get("domain_result", [])
	if result.size() != 3:
		result = [false, AnimationController.IDLE, null]
		actor_context["domain_result"] = result
	result[0] = moving
	result[1] = animation_state
	result[2] = attack_target


# Diagnostic A/B changes implementation only, never route/visibility semantics.
# All grids below belong to this synchronous owner; worker contexts are private.
func set_fast_navigation_queries(enabled: bool) -> void:
	navigation_grid.fast_region_queries_enabled = enabled
	pathfinder.fast_direct_checks_enabled = enabled
	for entry in movement_system.knowledge.entries.values():
		entry["grid"].fast_region_queries_enabled = enabled
		entry["planner"].fast_direct_checks_enabled = enabled


func set_formation_cohesion_active(value: bool) -> void:
	formation_cohesion_active = value


func refresh_unit_activity(unit: Dictionary) -> void:
	if units_by_id.has(int(unit.get("id", -1))):
		unit_activity_registry.refresh(unit)


func set_formation_groups_view(groups: Dictionary) -> void:
	formation_groups_view = groups


func apply_attack_frame_event(unit: Dictionary, enemy: Dictionary, player_team: int) -> void:
	combat_system.apply_attack_frame_event(unit, enemy, player_team)


func attack_animation_spec(unit: Dictionary) -> Dictionary:
	var kind := String(unit.get("kind", ""))
	var team := int(unit.get("team", 0))
	var source_id := int(unit.get("source_unit_id", -1))
	var role_source_id := int(unit.get("worker_role_source_unit_id", -1))
	var cache_key := Vector3i(team, source_id, role_source_id)
	var kind_cache: Dictionary = attack_animation_spec_cache.get(kind, {})
	if kind_cache.has(cache_key):
		return kind_cache[cache_key]
	var result: Dictionary
	if role_source_id >= 0:
		var role_source := object_record_by_id(role_source_id, team)
		var graphic_id := int(role_source.get("graphics", {}).get("attack", -1))
		var graphic: Dictionary = graphics_catalog_data.get("graphics", {}).get(String.num_int64(graphic_id), {})
		var event_frame := int(role_source.get("combat", {}).get("frame_delay", 0))
		result = _attack_clip_timing(graphic, event_frame, event_frame)
	else:
		var source := object_record_by_id(source_id, team)
		if not source.is_empty():
			var graphic_id := int(source.get("graphics", {}).get("attack", -1))
			var graphic: Dictionary = graphics_catalog_data.get("graphics", {}).get(String.num_int64(graphic_id), {})
			if not graphic.is_empty():
				var event_frame := int(source.get("combat", {}).get("frame_delay", 0))
				result = _attack_clip_timing(graphic, event_frame, event_frame)
		if result.is_empty():
			var stats := unit_stats(kind)
			var fallback: Dictionary = stats.get("animations", {}).get("attack", {})
			var default_event_frame := int(stats.get("attack_frame_delay", 0))
			result = _attack_clip_timing(fallback, int(fallback.get("damage_frame", default_event_frame)), int(fallback.get("projectile_release_frame", default_event_frame)))
	kind_cache[cache_key] = result
	attack_animation_spec_cache[kind] = kind_cache
	return result


func _attack_clip_timing(graphic: Dictionary, damage_frame: int, release_frame: int) -> Dictionary:
	var frame_rate := float(graphic.get("frame_rate", 0.1))
	var frames := int(graphic.get("frames_per_angle", 0))
	return {
		"damage_frame": damage_frame,
		"projectile_release_frame": release_frame,
		"frame_rate": frame_rate,
		"duration": float(frames) * maxf(0.001, frame_rate) if frames > 0 else INF,
	}


func spawn_projectile(attacker: Dictionary, target: Dictionary) -> Dictionary:
	return combat_system.spawn_projectile(attacker, target)


func update_projectiles(delta: float, player_team: int) -> void:
	combat_system.update_projectiles(delta, player_team)


func death_animation_duration(kind: String) -> float:
	return death_system.death_animation_duration(kind)


func source_death_animation_duration(source: Dictionary, fallback: float = 0.1) -> float:
	return death_system.source_death_animation_duration(source, fallback)


func corpse_animation_duration(source: Dictionary, team: int) -> float:
	return death_system.corpse_animation_duration(source, team)


func begin_death(unit: Dictionary) -> void:
	death_system.begin_death(unit)


func begin_entity_death(entity: Dictionary, source_context: Dictionary = {}) -> void:
	death_system.begin_entity_death(entity, source_context)


func begin_building_destruction(building: Dictionary) -> void:
	death_system.begin_building_destruction(building)


func advance_death(unit: Dictionary, delta: float) -> void:
	death_system.advance_death(unit, delta)


func advance_death_only(delta: float) -> void:
	death_system.advance_death_only(delta)


func purge_removed_units() -> void:
	death_system.purge_removed_units()

func move_unit(unit: Dictionary, delta: float) -> bool:
	return movement_system.move_unit(unit, delta)

func face_unit_toward(unit: Dictionary, target: Vector2) -> void:
	movement_system.face_unit_toward(unit, target)

func restore_formation_facing(unit: Dictionary) -> void:
	movement_system.restore_formation_facing(unit)

func facing_for_vector(direction: Vector2) -> int:
	return movement_system.facing_for_vector(direction)

func update_enemy_orders(_player_team: int, _enemy_team: int) -> void:
	# Compatibility facade. Autonomous combat is now emitted as immutable
	# commands by CombatAwarenessSystem in GameController for every team.
	# Keeping this method avoids breaking old callers while removing the former
	# enemy-only direct mutation from the authoritative tick pipeline.
	return

func check_battle_state(player_team: int, enemy_team: int, delta: float = 0.0) -> void:
	if battle_over:
		return
	var teams: Array = player_registry.all_teams()
	if teams.is_empty():
		teams = [player_team, enemy_team]
	var has_conquest_rule := victory_system.rules.any(func(rule): return String(rule.get("type", "conquest")) == "conquest")
	var conquest_presence: Dictionary = {}
	if has_conquest_rule:
		# Explicit checks in fixtures may change HP directly. Fixed-tick gameplay
		# uses the entity lifecycle index and never rescans the full roster here.
		if delta <= 0.0:
			rebuild_conquest_presence()
		for team_value in teams:
			var team := int(team_value)
			conquest_presence[team] = int(conquest_counts_by_team.get(team, 0)) > 0
	if has_conquest_rule:
		for team_value in teams:
			var team := int(team_value)
			if player_registry.status(team) != PlayerRegistry.ACTIVE:
				continue
			if not bool(conquest_presence.get(team, false)) and player_registry.defeat(team):
				_emit_domain_event("player_defeated", {"team": team})
	var resources: Dictionary = {}
	var technologies: Dictionary = {}
	var needs_scenario_rule_state := victory_system.rules.any(func(rule): return String(rule.get("type", "conquest")) == "scenario")
	if needs_scenario_rule_state:
		for team in teams:
			resources[team] = {}
			for resource_id in range(4):
				resources[team][resource_id] = get_resource_amount(team, resource_id)
			technologies[team] = technology_system.researched_ids(team)
	var victory_context := {
		"teams": teams,
		"participant_count": teams.size(),
		"player_states": _player_states_by_team(),
		"objectives": victory_objectives,
		"objective_summary": victory_system.objective_summary,
		"scores": score_by_team,
		"resources": resources,
		"technologies": technologies,
		"relations": _team_relations(),
	}
	if has_conquest_rule:
		victory_context["conquest_presence"] = conquest_presence
	if needs_scenario_rule_state or not scenario_system.definition.is_empty():
		victory_context["units"] = get_all_units_including_embarked()
		victory_context["buildings"] = buildings
		victory_context["resource_nodes"] = get_resources()
	var scenario_update: Dictionary = scenario_system.update(victory_context)
	for event_value in scenario_update.get("events", []):
		var event: Dictionary = event_value
		_emit_domain_event(String(event.get("type", "scenario_event")), event.get("payload", {}))
	victory_context["scenario_result"] = scenario_update.get("result", {})
	var outcome := victory_system.update(delta, victory_context)
	if not bool(outcome.get("over", false)):
		battle_message = ""
		return
	battle_over = true
	var winner_teams: Array = outcome.get("winner_teams", [int(outcome.get("winner_team", -1))])
	player_registry.finalize_side(winner_teams, outcome.get("loser_teams", []))
	var reason := String(outcome.get("reason", "conquest"))
	_emit_domain_event("match_completed", {
		"winner_team": int(outcome.get("winner_team", -1)),
		"winner_teams": winner_teams.duplicate(),
		"loser_teams": outcome.get("loser_teams", []).duplicate(),
		"reason": reason,
	})
	if player_team in winner_teams:
		battle_message = "ПОБЕДА — условие %s выполнено. Нажмите R, чтобы начать снова." % reason
	else:
		battle_message = "ПОРАЖЕНИЕ — противник выполнил условие %s. Нажмите R, чтобы начать снова." % reason


func _player_states_by_team() -> Dictionary:
	var result: Dictionary = {}
	for player_value in player_registry.public_states():
		var player: Dictionary = player_value
		result[int(player.get("team", 0))] = player
	return result


func _team_relations() -> Dictionary:
	var result: Dictionary = {}
	for team in player_registry.all_teams():
		result[team] = player_registry.relations_for(team)
	return result

func find_unit(id: int) -> Variant:
	return entity_store.find_unit(self, id)


func detach_unit_for_transport(id: int) -> Variant:
	var unit: Variant = units_by_id.get(id)
	if unit == null:
		return null
	entity_changes.mark(id, EntityChangeJournal.LIFECYCLE | EntityChangeJournal.ACTIVITY | EntityChangeJournal.CONTROL)
	units.erase(unit)
	units_by_id.erase(id)
	entity_mutations.ui_control_versions.erase(id)
	spatial_sync_system.mark_roster_dirty()
	mark_combat_roster_dirty()
	unit_activity_registry.forget(id)
	render_entity_projection_cache.erase(id)
	capturable_units.erase(unit)
	return unit


func restore_unit_from_transport(unit: Dictionary) -> bool:
	var id := int(unit.get("id", -1))
	if id < 0 or units_by_id.has(id):
		return false
	units.append(unit)
	units_by_id[id] = unit
	entity_changes.mark(id, EntityChangeJournal.LIFECYCLE | EntityChangeJournal.POSITION | EntityChangeJournal.ACTIVITY | EntityChangeJournal.CONTROL)
	spatial_sync_system.mark_roster_dirty()
	mark_combat_roster_dirty()
	unit_activity_registry.refresh(unit)
	if entity_has_behavior_tag(unit, "capturable") and not capturable_units.has(unit):
		capturable_units.append(unit)
	return true


func find_combat_target(id: int) -> Variant:
	var unit = find_unit(id)
	if unit != null and not entity_has_behavior_tag(unit, "noncombat_target"):
		return unit
	return find_building(id)


func get_combat_targets(stable_order: bool = true) -> Array:
	var result: Array = []
	var last_id := -9223372036854775807
	var already_sorted := true
	for unit in units:
		if float(unit.get("hp", 0.0)) > 0.0 and not entity_has_behavior_tag(unit, "noncombat_target"):
			var unit_id := int(unit["id"])
			if stable_order and unit_id < last_id:
				already_sorted = false
			last_id = unit_id
			result.append(unit)
	for building in buildings:
		if float(building.get("hp", 0.0)) > 0.0:
			var building_id := int(building["id"])
			if stable_order and building_id < last_id:
				already_sorted = false
			last_id = building_id
			result.append(building)
	if stable_order and not already_sorted:
		result.sort_custom(func(left, right): return int(left["id"]) < int(right["id"]))
	return result


func get_combat_attackers() -> Array:
	var result: Array = []
	var last_id := -9223372036854775807
	var already_sorted := true
	for unit in units:
		if float(unit.get("hp", 0.0)) > 0.0 and bool(unit.get("combat_enabled", false)):
			var unit_id := int(unit["id"])
			if unit_id < last_id:
				already_sorted = false
			last_id = unit_id
			result.append(unit)
	for building in buildings:
		if float(building.get("hp", 0.0)) > 0.0 and String(building.get("state", "complete")) == "complete" and bool(building.get("combat_enabled", false)):
			var building_id := int(building["id"])
			if building_id < last_id:
				already_sorted = false
			last_id = building_id
			result.append(building)
	if not already_sorted:
		result.sort_custom(func(left, right): return int(left["id"]) < int(right["id"]))
	return result

func find_resource(id: int) -> Variant:
	return entity_store.find_resource(self, id)


func resource_accessible_to_team(resource: Dictionary, team: int) -> bool:
	return not bool(resource.get("harvestable", false)) or int(resource.get("team", 0)) == team


func resource_allows_worker(resource: Dictionary, worker: Dictionary) -> bool:
	var allowed_domains: Array = resource.get("allowed_gatherer_domains", [])
	if not resource.has("allowed_gatherer_domains"):
		# Compatibility for old saves and narrow hand-written fixtures.
		allowed_domains = data_repository.runtime_metadata(String(resource.get("kind", ""))).get("allowed_gatherer_domains", [])
	if allowed_domains.is_empty():
		allowed_domains = ["land"]
	return String(worker.get("movement_domain", "land")) in allowed_domains

func update_gather_order(worker: Dictionary, delta: float) -> int:
	return gathering_system.update_gather_order(worker, delta)


func update_dropoff_order(worker: Dictionary, delta: float) -> int:
	return gathering_system.update_dropoff_order(worker, delta)


func gather(resource_id: int, worker: Dictionary) -> float:
	return gathering_system.gather(resource_id, worker)


func deposit_carried_resources(worker: Dictionary) -> int:
	return gathering_system.deposit_carried_resources(worker)


func prepare_resource_approach(worker: Dictionary, resource: Dictionary) -> bool:
	return gathering_system.prepare_resource_approach(worker, resource)


func prepare_group_gather_approach(worker: Dictionary, requested_resource: Dictionary) -> bool:
	return gathering_system.prepare_group_gather_approach(worker, requested_resource)


func resource_approach_candidates(worker: Dictionary, resource: Dictionary, runtime_metadata: Dictionary = {}) -> Array[Vector2]:
	return gathering_system.resource_approach_candidates(worker, resource, runtime_metadata)


func release_resource_approach_slot(worker: Dictionary) -> void:
	gathering_system.release_resource_approach_slot(worker)


func begin_resource_return(worker: Dictionary) -> bool:
	return gathering_system.begin_resource_return(worker)


func nearest_dropoff(worker: Dictionary) -> Variant:
	return gathering_system.nearest_dropoff(worker)


func dropoff_accepts_resource(building: Dictionary, resource_type_id: int, worker_allowed_source_ids: Dictionary = {}) -> bool:
	return gathering_system.dropoff_accepts_resource(building, resource_type_id, worker_allowed_source_ids)


func assign_command_return_resources(selected: Array, target_building_id: int = -1) -> bool:
	return gathering_system.assign_command_return_resources(selected, target_building_id)


func find_building(id: int) -> Variant:
	return entity_store.find_building(self, id)


func dropoff_approach_position(worker: Dictionary, building: Dictionary) -> Variant:
	return gathering_system.dropoff_approach_position(worker, building)


func building_perimeter_candidates(worker: Dictionary, building: Dictionary) -> Array[Vector2]:
	return ApproachGeometry.perimeter_candidates(worker, building, map_size)


func finish_gather_order(worker: Dictionary, reason: String) -> void:
	gathering_system.finish_gather_order(worker, reason)


func building_cost(kind: String, team: int) -> Dictionary:
	return unit_resource_cost(kind, team)


func get_build_options(team: int) -> Array:
	return build_queries.get_build_options(self, team)


func can_build_town_center(team: int) -> bool:
	if is_object_available(team, 109):
		return true
	# Before the Government Center a player can replace their only Town Center.
	# Count foundations too, and let explicit scenario bans take precedence.
	if not technology_system.is_object_enabled(team, 109, true):
		return false
	for id in production_system.town_centers:
		var building: Dictionary = production_system.town_centers[id]
		if building["team"] == team and building["hp"] > 0.0:
			return false
	return true


func is_building_unlocked(team: int, kind: String) -> bool:
	return not data_repository.is_configured() or _build_option_catalog(team)["by_kind"].has(kind)


func get_build_options_for_kinds(team: int, kinds: Array) -> Array:
	return build_queries.get_build_options_for_kinds(self, team, kinds)


func _build_option(team: int, kind: String) -> Dictionary:
	return build_queries._build_option(self, team, kind)


func _build_option_catalog(team: int) -> Dictionary:
	return build_queries._build_option_catalog(self, team)


func _build_option_template(team: int, kind: String) -> Dictionary:
	return build_queries._build_option_template(self, team, kind)


func _present_build_option(template: Dictionary, team: int) -> Dictionary:
	return build_queries._present_build_option(self, template, team)


func _sort_build_options(options: Array) -> void:
	build_queries._sort_build_options(self, options)


func get_mixed_domain_build_sites(team: int, maximum_per_kind: int = 4) -> Dictionary:
	return build_queries.get_mixed_domain_build_sites(self, team, maximum_per_kind)


func get_local_build_sites(team: int, kinds: Array, maximum_per_kind: int = 4, search_radius: int = 12, preferred_sites: Dictionary = {}, strict_preferred_kinds: Array = [], minimum_structure_gap: float = 0.0) -> Dictionary:
	return build_queries.get_local_build_sites(self, team, kinds, maximum_per_kind, search_radius, preferred_sites, strict_preferred_kinds, minimum_structure_gap)


func get_cached_local_build_sites(team: int, kinds: Array, tick: int, maximum_age_ticks: int, maximum_per_kind: int = 4, search_radius: int = 12, preferred_sites: Dictionary = {}, strict_preferred_kinds: Array = [], minimum_structure_gap: float = 0.0) -> Dictionary:
	return build_queries.get_cached_local_build_sites(self, team, kinds, tick, maximum_age_ticks, maximum_per_kind, search_radius, preferred_sites, strict_preferred_kinds, minimum_structure_gap)
func capture_ai_build_site_queries(team: int, kinds: Array, tick: int, maximum_age_ticks: int, maximum_per_kind: int, search_radius: int, preferred_sites: Dictionary, strict_preferred_kinds: Array, minimum_structure_gap: float) -> Array:
	return build_queries.capture_ai_build_site_queries(self, team, kinds, tick, maximum_age_ticks, maximum_per_kind, search_radius, preferred_sites, strict_preferred_kinds, minimum_structure_gap)

func commit_ai_build_site_queries(updates: Array, tick: int) -> void:
	build_queries.commit_ai_build_site_queries(self, updates, tick)

func _get_cached_local_build_sites_sequential(team: int, kinds: Array, tick: int, maximum_age_ticks: int, maximum_per_kind: int = 4, search_radius: int = 12, preferred_sites: Dictionary = {}, strict_preferred_kinds: Array = [], minimum_structure_gap: float = 0.0) -> Dictionary:
	return build_queries._get_cached_local_build_sites_sequential(self, team, kinds, tick, maximum_age_ticks, maximum_per_kind, search_radius, preferred_sites, strict_preferred_kinds, minimum_structure_gap)


func _build_site_query_dependencies(team: int, search_radius: int = 12, preferred_sites: Dictionary = {}) -> Array:
	return build_queries._build_site_query_dependencies(self, team, search_radius, preferred_sites)


func _prune_local_build_site_cache(tick: int, maximum_age_ticks: int) -> void:
	build_queries._prune_local_build_site_cache(self, tick, maximum_age_ticks)


func _append_bounded_sites(sites: Array, fallback_sites: Array, maximum: int) -> void:
	build_queries._append_bounded_sites(self, sites, fallback_sites, maximum)


func foundation_preserves_structure_gap(team: int, kind: String, position: Vector2, minimum_gap: float) -> bool:
	return building_placement_system.foundation_preserves_structure_gap(team, kind, position, minimum_gap)


func can_place_foundation(team: int, kind: String, position: Vector2, placement_options: Dictionary = {}) -> bool:
	return building_placement_system.can_place_foundation(team, kind, position, null, placement_options)


func _can_place_foundation(team: int, kind: String, position: Vector2, mobile_occupied_cells: Variant = null) -> bool:
	return building_placement_system.can_place_foundation(team, kind, position, mobile_occupied_cells)


func _mobile_foundation_obstructions() -> Dictionary:
	return building_placement_system.mobile_foundation_obstructions()


func mobile_footprint_overlaps_cells(unit: Dictionary, occupied_cells: Array) -> bool:
	return building_placement_system.mobile_footprint_overlaps_cells(unit, occupied_cells)


func map_supports_foundation(kind: String, position: Vector2) -> bool:
	return building_placement_system.map_supports_foundation(kind, position)


func foundation_map_audit(kind: String, position: Vector2) -> Dictionary:
	return building_placement_system.foundation_map_audit(kind, position)


func foundation_has_required_domain_access(footprint: Dictionary, placement: Dictionary) -> bool:
	return building_placement_system.foundation_has_required_domain_access(footprint, placement)


func worker_can_reach_foundation(worker: Dictionary, kind: String, position: Vector2) -> bool:
	return building_placement_system.worker_can_reach_foundation(worker, kind, position)


func reachable_builder_ids(building: Dictionary) -> Array[int]:
	return building_placement_system.reachable_builder_ids(building)


func place_foundation(team: int, kind: String, position: Vector2, workers: Array = [], placement_options: Dictionary = {}) -> Variant:
	return foundation_system.place_foundation(team, kind, position, workers, placement_options)


func cancel_foundation(building_id: int) -> bool:
	return foundation_system.cancel_foundation(building_id)


func assign_command_build(selected: Array, kind: String, position: Vector2, placement_options: Dictionary = {}) -> Variant:
	return foundation_system.assign_command_build(selected, kind, position, placement_options)


func reseed_harvestable_building(building: Dictionary, workers: Array = []) -> Variant:
	return foundation_system.reseed_harvestable_building(building, workers)


func assign_command_repair(selected: Array, building_id: int) -> bool:
	return construction_system.assign_command_repair(selected, building_id)


func can_worker_repair(worker: Dictionary, target: Dictionary) -> bool:
	return construction_system.can_worker_repair(worker, target)


func assign_workers_to_building(selected: Array, building: Dictionary, order_type: String) -> void:
	construction_system.assign_workers_to_building(selected, building, order_type)


func update_building_order(worker: Dictionary, delta: float) -> Dictionary:
	return construction_system.update_building_order(worker, delta)


func advance_repair(worker: Dictionary, target: Dictionary, requested_hp: float) -> float:
	return construction_system.advance_repair(worker, target, requested_hp)


func complete_foundation(building: Dictionary) -> void:
	foundation_system.complete_foundation(building)


func activate_building_completion(building: Dictionary) -> void:
	foundation_system.activate_building_completion(building)


func configure_harvestable_building(building: Dictionary, completed: bool) -> void:
	foundation_system.configure_harvestable_building(building, completed)


func activate_harvestable_building(building: Dictionary) -> void:
	foundation_system.activate_harvestable_building(building)


func harvestable_amount_for(kind: String, team: int) -> int:
	return foundation_system.harvestable_amount_for(kind, team)


func population_support_for(kind: String, team: int) -> int:
	return foundation_system.population_support_for(kind, team)


func activate_population_support(building: Dictionary) -> void:
	foundation_system.activate_population_support(building)


func deactivate_population_support(building: Dictionary) -> void:
	foundation_system.deactivate_population_support(building)


func reserve_building_approach_slot(worker: Dictionary, building: Dictionary) -> Variant:
	return construction_system.reserve_building_approach_slot(worker, building)


func prepare_building_approach(worker: Dictionary, building: Dictionary) -> bool:
	return construction_system.prepare_building_approach(worker, building)


func assign_reachable_approach_slot(worker: Dictionary, candidates: Array[Vector2], reservations: Dictionary, respect_footprints: bool = false) -> Variant:
	return approach_system.assign_reachable_slot(worker, candidates, reservations, respect_footprints)


func _assign_reachable_approach_slot(worker: Dictionary, candidates: Array[Vector2], reservations: Dictionary, respect_footprints: bool = false) -> Variant:
	return approach_system.assign_reachable_slot(worker, candidates, reservations, respect_footprints)


func available_approach_slots(worker: Dictionary, candidates: Array[Vector2], reservations: Dictionary, respect_footprints: bool = false) -> Array[Vector2]:
	return approach_system.available_slots(worker, candidates, reservations, respect_footprints)


func _available_approach_slots(worker: Dictionary, candidates: Array[Vector2], reservations: Dictionary, respect_footprints: bool = false) -> Array[Vector2]:
	return approach_system.available_slots(worker, candidates, reservations, respect_footprints)


func _resource_approach_slot_occupied(worker: Dictionary, candidate: Vector2) -> bool:
	return approach_system.resource_slot_occupied(worker, candidate)


func resume_approach(worker: Dictionary, slot: Vector2) -> bool:
	return approach_system.resume(worker, slot)


func _resume_approach(worker: Dictionary, slot: Vector2) -> bool:
	return approach_system.resume(worker, slot)


func release_building_approach_slot(worker: Dictionary) -> void:
	construction_system.release_building_approach_slot(worker)


func finish_building_order(worker: Dictionary, reason: String) -> void:
	construction_system.finish_building_order(worker, reason)


func update_resource_state(resource: Dictionary) -> void:
	gathering_system.update_resource_state(resource)


func advance_resource_lifecycle(delta: float) -> void:
	gathering_system.advance_resource_lifecycle(delta)


func _update_huntable_reaction(unit: Dictionary) -> void:
	if int(unit.get("retaliation_target_id", -1)) < 0 or not entity_has_behavior_tag(unit, "huntable"):
		return
	var attacker: Variant = find_unit(int(unit.get("retaliation_target_id", -1)))
	if attacker == null or float(attacker.get("hp", 0.0)) <= 0.0:
		set_entity_field(unit, "retaliation_target_id", -1)
		return
	match String(data_repository.runtime_metadata(String(unit.get("kind", ""))).get("hunt_behavior", "flee")):
		"retaliate", "predator":
			if String(unit.get("task", "idle")) != "attack":
				assign_command_attack([unit], int(attacker["id"]), {"trigger": "huntable_retaliation"})
		"flee":
			var away := Vector2(unit.get("pos", Vector2.ZERO)) - Vector2(attacker.get("pos", Vector2.ZERO))
			if away.length_squared() <= 0.0001:
				away = Vector2.RIGHT.rotated(float(int(unit.get("id", 0)) % 8) * PI / 4.0)
			var destination := Coordinates.clamp_world(Vector2(unit["pos"]) + away.normalized() * 3.0, map_size)
			assign_command_move([unit], destination)
			set_entity_field(unit, "diagnostic_reason", "huntable_flee")
	set_entity_field(unit, "retaliation_target_id", -1)

func assign_command_move(selected: Array, target: Vector2) -> bool:
	return movement_system.assign_command_move(selected, target)


func assign_command_attack_move(selected: Array, target: Vector2) -> bool:
	return movement_system.assign_command_attack_move(selected, target)

func assign_unit_destination(unit: Dictionary, destination: Vector2, reserve_destination: bool = true, prevalidated_direct: bool = false) -> bool:
	return movement_system.assign_unit_destination(unit, destination, reserve_destination, prevalidated_direct)

func assign_unit_waypoints(unit: Dictionary, waypoints: Array[Vector2], destination: Vector2, prevalidated_direct: bool = false, open_envelope: Dictionary = {}) -> bool:
	return movement_system.assign_unit_waypoints(unit, waypoints, destination, prevalidated_direct, open_envelope)

func ensure_navigation_destination(unit: Dictionary, destination: Vector2) -> void:
	movement_system.ensure_navigation_destination(unit, destination)


func can_attack_ground(unit: Dictionary) -> bool:
	return combat_system.can_attack_ground(unit)


func attack_ground_target(position: Vector2) -> Dictionary:
	return combat_system.attack_ground_target(position)


func assign_command_attack_ground(selected: Array, target: Vector2) -> bool:
	return combat_system.assign_command_attack_ground(selected, target)

func assign_command_attack(selected: Array, target_id: int, policy: Dictionary = {}) -> bool:
	return combat_system.assign_command_attack(selected, target_id, policy)


func assign_command_convert(selected: Array, target_id: int) -> String:
	return conversion_system.assign_command(selected, target_id)


func conversion_destination(converter: Dictionary, target: Dictionary) -> Variant:
	return conversion_system.conversion_destination(converter, target)


func finish_conversion(converter: Dictionary, reason: String) -> void:
	conversion_system.finish_conversion(converter, reason)


func assign_command_heal(selected: Array, target_id: int) -> String:
	return healing_system.assign_command(selected, target_id)


func finish_healing(healer: Dictionary, reason: String, completed: bool = false) -> void:
	healing_system.finish_healing(healer, reason, completed)


func apply_martyrdom(selected: Array) -> String:
	return conversion_system.apply_martyrdom(selected)


func board_units(passengers: Array, transport: Dictionary) -> String:
	return transport_system.board(passengers, transport)


func unload_transports(transports: Array, target: Vector2, passenger_ids: Array = []) -> String:
	return transport_system.unload(transports, target, passenger_ids)


func set_trade_resource(traders: Array, resource_type_id: int) -> String:
	return trade_system.set_resource(traders, resource_type_id)


func pay_tribute(sender_team: int, recipient_team: int, resource_type_id: int, amount: int) -> String:
	if sender_team <= 0 or not player_registry.players.has(sender_team):
		return "invalid_issuer"
	if recipient_team <= 0 or recipient_team == sender_team or not player_registry.players.has(recipient_team):
		return "invalid_tribute_recipient"
	if player_registry.status(sender_team) != PlayerRegistry.ACTIVE or player_registry.status(recipient_team) != PlayerRegistry.ACTIVE:
		return "player_not_active"
	if not are_teams_allied(sender_team, recipient_team):
		return "tribute_requires_ally"
	if resource_type_id not in [0, 1, 2, 3]:
		return "invalid_tribute_resource"
	if amount <= 0:
		return "invalid_tribute_amount"
	if economy_system.get_resource_amount(sender_team, resource_type_id) < amount:
		return "insufficient_resources"
	var tax := technology_system.tribute_tax(sender_team)
	var received := clampi(floori(float(amount) * (1.0 - tax) + 0.000001), 0, amount)
	# Validate everything before either balance is changed; the two mutations
	# and one fog-neutral event form one deterministic simulation transaction.
	economy_system.change_resource_amount(sender_team, resource_type_id, -amount,"tribute_out")
	economy_system.change_resource_amount(recipient_team, resource_type_id, received,"tribute_in")
	_emit_domain_event("tribute_paid", {
		"sender_team": sender_team,
		"recipient_team": recipient_team,
		"resource_type_id": resource_type_id,
		"amount_sent": amount,
		"amount_received": received,
		"tax_lost": amount - received,
	})
	return ""


func assign_builders_to_next_visible_foundation(builder_ids: Array, completed_building_id: int) -> void:
	foundation_system.assign_builders_to_next_visible_foundation(builder_ids, completed_building_id)


func _assign_builders_to_next_visible_foundation(builder_ids: Array, completed_building_id: int) -> void:
	foundation_system.assign_builders_to_next_visible_foundation(builder_ids, completed_building_id)
func assign_command_trade(traders: Array, target_dock: Dictionary) -> String:
	return trade_system.start_route(traders, target_dock)


func get_trade_goods(team: int) -> float:
	return trade_system.trade_goods(team)


func transfer_entity_ownership(entity: Dictionary, new_team: int, converter_id: int = -1, ownership_reason: String = "conversion", allow_neutral_owner: bool = false) -> bool:
	if entity == null or new_team <= 0 or float(entity.get("hp", 0.0)) <= 0.0:
		return false
	var old_team := int(entity.get("team", 0))
	if (old_team <= 0 and not allow_neutral_owner) or (old_team > 0 and are_teams_allied(old_team, new_team)):
		return false
	var entity_id := int(entity.get("id", -1))
	if resource_nodes_by_id.has(entity_id): ResourceComponentPool.detach(entity)
	if ownership_reason == "conversion" and int(entity.get("projectile_id", -1)) >= 0:
		set_entity_field(entity, "captured_projectile_rules", combat_system.projectile_research(entity).duplicate())
	if ownership_reason == "conversion" and entity_is_worker(entity) and not bool(entity.get("technology_locked", false)):
		set_entity_field(entity, "captured_worker_effects", technology_system.persistent_entity_effects(old_team))
	var is_building := find_building(entity_id) != null
	if is_building:
		if bool(entity.get("harvestable", false)):
			resource_approach_slots.erase(entity_id)
			for worker in units:
				if int(worker.get("resource_id", -1)) == entity_id:
					finish_gather_order(worker, "resource_owner_changed")
		production_system.abort_for_building_loss(entity_id)
		deactivate_population_support(entity)
	else:
		halt_unit(entity, "converted" if ownership_reason == "conversion" else ownership_reason)
		if old_team > 0 and not bool(entity.get("population_released", false)):
			var population_points_cost := int(entity.get("population_points_cost", int(entity.get("population_cost", 0)) * SimulationEconomySystem.POPULATION_POINT_SCALE))
			economy_system.add_population_points(old_team, -population_points_cost)
		if not bool(entity.get("population_released", false)):
			set_entity_field(entity, "population_points_cost", expected_population_points_cost(entity, new_team))
			economy_system.add_population_points(new_team, int(entity["population_points_cost"]))
	player_registry.ensure(new_team, int(civilization_by_team.get(new_team, 13)))
	set_entity_field(entity, "team", new_team)
	if entity.get("kind") == "gate": gate_system.policy_revision += 1
	if entity.has("service_role"):
		# A converted soldier keeps earned experience but loses their commission.
		if entity.service_role == "scout": entity.components.vision.range -= 2.0
		expedition_field.release_kit(entity, entity.pos)
		set_entity_field(entity, "service_xp", preload("res://scripts/expedition.gd").VETERAN)
		entity.erase("service_role")
		entity.erase("service_name")
		entity.erase("service_guard")
		entity.erase("service_guard_until")
		notify_entity_changed(entity)
	track_conquest_entity(entity)
	if transport_system.is_transport(entity):
		transport_system.reconcile_ownership(entity)
	set_entity_field(entity, "selected", false)
	var owner_history: Array = entity.get("owner_history", [old_team]).duplicate()
	owner_history.append(new_team)
	set_entity_field(entity, "owner_history", owner_history)
	if ownership_reason == "conversion":
		set_entity_field(entity, "conversion_origin_team", int(entity.get("conversion_origin_team", old_team)))
		set_entity_field(entity, "conversion_owner_history", owner_history.duplicate())
		set_entity_field(entity, "technology_locked", true)
		_sync_captured_research(entity, new_team)
		if conversion_system.is_converter(entity):
			entity["components"]["conversion"]["recharge_rate"] = conversion_system.recharge_rate_for(entity)
	var ownership: Dictionary = entity.get("components", {}).get("ownership", {})
	ownership["player_id"] = new_team
	ownership["team_id"] = new_team
	# civilization_id and source identity intentionally remain unchanged. RoR
	# conversions preserve the captured object's statistics and appearance.
	if is_building:
		activate_population_support(entity)
		sync_building_victory_objective(entity)
		refresh_building_connectivity()
	else:
		sync_unit_victory_objective(entity)
	EntityComponents.sync_dynamic(entity)
	update_fog_of_war()
	_emit_domain_event("ownership_changed", {
		"entity_id": entity_id,
		"old_team": old_team,
		"new_team": new_team,
		"new_population": get_population(new_team),
		"converter_id": converter_id,
		"ownership_reason": ownership_reason,
		"technology_locked": bool(entity.get("technology_locked", false)),
	})
	return true

func assign_command_gather(selected: Array, target_id: int) -> void:
	gathering_system.assign_command(selected, target_id)

func release_unit_destination(unit: Dictionary) -> void:
	movement_system.release_unit_destination(unit)

func finish_combat(unit: Dictionary, reason: String = "target_unavailable") -> void:
	combat_system.finish_combat(unit, reason)


func compact_attackers_of(target_id: int) -> void:
	combat_system.compact_attackers_of(target_id)


func _finish_combat(unit: Dictionary, reason: String = "target_unavailable") -> void:
	combat_system.finish_combat(unit, reason)


func stop_unit_motion(unit: Dictionary) -> void:
	movement_system.stop_unit_motion(unit)


func halt_unit(unit: Dictionary, reason: String = "stopped") -> void:
	if reason in ["stop", "hold", "converted", "unit_died"]:
		clear_entity_queued_orders(unit)
	conversion_system.cancel(unit, reason)
	healing_system.cancel(unit, reason)
	trade_system.cancel(unit, reason)
	transport_system.clear_pending_order(unit)
	release_resource_approach_slot(unit)
	release_building_approach_slot(unit)
	set_entity_field(unit, "task", "idle")
	set_entity_field(unit, "target_id", -1)
	set_entity_field(unit, "resource_id", -1)
	set_entity_field(unit, "gather_stage", "none")
	set_entity_field(unit, "dropoff_id", -1)
	set_entity_field(unit, "dropoff_position", null)
	set_entity_field(unit, "target_building_id", -1)
	set_entity_field(unit, "retaliation_target_id", -1)
	set_entity_field(unit, "pending_hunt_target_id", -1)
	if entity_is_worker(unit):
		worker_role_system.clear(unit)
	_clear_combat_intent(unit)
	stop_unit_motion(unit)
	restore_formation_facing(unit)
	complete_entity_order(unit, reason)
	EntityComponents.sync_dynamic(unit)


func _clear_combat_intent(unit: Dictionary) -> void:
	set_entity_field(unit, "combat_pursuit", false)
	set_entity_field(unit, "attack_autonomous", false)
	set_entity_field(unit, "combat_resume", {})
	set_entity_field(unit, "combat_leash_origin", unit.get("pos", Vector2.ZERO))


func clear_combat_intent(unit: Dictionary) -> void:
	_clear_combat_intent(unit)

func _release_finished_combat_reservations() -> void:
	combat_system.release_finished_combat_reservations()

func train_unit(team: int, kind: String, near: Vector2) -> bool:
	return production_system.train_unit(team, kind, near)


func unit_resource_cost(kind: String, team: int) -> Dictionary:
	var technology_revision := technology_system.revision(team)
	var rules: Dictionary = technology_system.team_states[team]
	var prices: Dictionary = resource_prices.get(team, {})
	# A restored rules table can have the same revision as the one it replaces.
	if (
		prices.is_empty()
		or not is_same(prices["rules"], rules)
		or prices["technology"] != technology_revision
		or prices["repository"] != data_repository
		or prices["revision"] != data_repository.revision
		or prices["civilization"] != civilization_by_team.get(team, 13)
	):
		prices = {
			"rules": rules, "technology": technology_revision, "repository": data_repository,
			"revision": data_repository.revision, "civilization": civilization_by_team.get(team, 13),
			"by_kind": {},
		}
		if not resource_prices.has(team) and resource_prices.size() >= MAX_PRICE_TEAMS:
			resource_prices.erase(resource_prices.keys()[0])
		resource_prices[team] = prices
	var by_kind: Dictionary = prices["by_kind"]
	if not by_kind.has(kind):
		if by_kind.size() >= MAX_PRICE_KINDS:
			by_kind.erase(by_kind.keys()[0])
		by_kind[kind] = _calculate_object_resource_cost(kind, team)
	# Prices contain only integer resource IDs and amounts. Callers own their copy.
	return by_kind[kind].duplicate()


func current_production_source(kind: String, team: int) -> Dictionary:
	var source := object_record_for(kind, team)
	var source_id := int(source.get("unit_id", -1))
	var current_id := technology_system.resolved_unit_id(team, source_id)
	return object_record_by_id(current_id, team) if current_id != source_id else source


func _calculate_object_resource_cost(kind: String, team: int) -> Dictionary:
	var source := current_production_source(kind, team)
	var resources: Dictionary = source.get("resources", {})
	var stats: Dictionary = {} if resources.has("cost") and source.has("unit_id") else unit_stats(kind)
	var cost: Dictionary = {}
	for item in resources.get("cost", stats.get("resource_cost", [])):
		if bool(item.get("enabled", false)) and int(item.get("type_id", -1)) >= 0:
			cost[int(item["type_id"])] = int(item.get("amount", 0))
	return apply_object_cost_modifiers(cost, int(source.get("unit_id", stats.get("unit_id", -1))), team)


func apply_object_cost_modifiers(base_cost: Dictionary, source_unit_id: int, team: int) -> Dictionary:
	var result := base_cost.duplicate(true)
	var source := object_record_by_id(source_unit_id, team)
	var unit_class := int(source.get("unit_class", -1))
	for command_value in technology_system.persistent_entity_effects(team):
		var command: Dictionary = command_value
		if int(command.get("attr_c", -1)) != 100:
			continue
		var target_id := int(command.get("attr_a", -1))
		var target_class := int(command.get("attr_b", -1))
		if target_id >= 0 and target_id != source_unit_id:
			continue
		if target_id < 0 and target_class != unit_class:
			continue
		var raw_type := int(command.get("type_id", -1))
		var effect_type := raw_type % 10 if raw_type >= 10 and raw_type < 30 else raw_type
		for resource_id in result.keys():
			# The original updates each integer cost slot separately and truncates it.
			result[resource_id] = maxi(0, int(apply_effect_operator(float(result[resource_id]), effect_type, float(command.get("attr_d", 0.0)))))
	return result


func unit_population_cost(kind: String, team: int) -> int:
	var stats := unit_stats(kind)
	var source := current_production_source(kind, team)
	for cost_value in source.get("resources", {}).get("cost", stats.get("resource_cost", [])):
		var cost: Dictionary = cost_value
		if int(cost.get("type_id", -1)) == 4:
			return maxi(0, int(cost.get("amount", 0)))
	return 0


func unit_population_points_cost(kind: String, team: int) -> int:
	if not population_cost_cache_enabled: return _uncached_unit_population_points_cost(kind, team)
	var key := [team, kind]
	var signature := [cache_epoch, data_repository.revision, technology_system.revision(team), civilization_by_team.get(team, 13)]
	var entry: Dictionary = population_cost_cache.get(key, {})
	if entry.get("signature") != signature:
		entry = {"signature": signature, "points": _uncached_unit_population_points_cost(kind, team)}
		if not population_cost_cache.has(key) and population_cost_cache.size() >= MAX_POPULATION_COST_ENTRIES:
			population_cost_cache.erase(population_cost_cache.keys()[0])
		population_cost_cache[key] = entry
	return int(entry["points"])


func _uncached_unit_population_points_cost(kind: String, team: int) -> int:
	var source := object_record_for(kind, team)
	var source_id := int(source.get("unit_id", unit_stats(kind).get("unit_id", -1)))
	var probe := {
		"source_unit_id": technology_system.resolved_unit_id(team, source_id),
		"population_base_cost": unit_population_cost(kind, team),
	}
	return expected_population_points_cost(probe, team)


func expected_population_points_cost(entity: Dictionary, team: int) -> int:
	var points := maxi(0, int(entity.get("population_base_cost", entity.get("population_cost", 0)))) * SimulationEconomySystem.POPULATION_POINT_SCALE
	var matching_entity := entity
	if int(entity.get("team", 0)) != team:
		matching_entity = entity.duplicate()
		matching_entity["team"] = team
	for effect_value in technology_system.persistent_entity_effects(team):
		var effect: Dictionary = effect_value
		if int(effect.get("attr_c", -1)) != 101 or not technology_effect_matches_entity(matching_entity, effect):
			continue
		var raw_type := int(effect.get("type_id", -1))
		var effect_type := raw_type % 10 if raw_type >= 10 and raw_type < 30 else raw_type
		var value := float(effect.get("attr_d", 0.0))
		match effect_type:
			0:
				points = roundi(absf(value) * float(SimulationEconomySystem.POPULATION_POINT_SCALE))
			4:
				points += roundi(value * float(SimulationEconomySystem.POPULATION_POINT_SCALE))
			5, 6:
				points = roundi(float(points) * value)
	return maxi(0, points)


func reconcile_unit_population_points(entity: Dictionary) -> void:
	var old_points := int(entity.get("population_points_cost", int(entity.get("population_cost", 0)) * SimulationEconomySystem.POPULATION_POINT_SCALE))
	var new_points := expected_population_points_cost(entity, int(entity.get("team", 0)))
	set_entity_field(entity, "population_points_cost", new_points)
	if bool(entity.get("population_accounted", false)) and not bool(entity.get("population_released", false)):
		economy_system.add_population_points(int(entity.get("team", 0)), new_points - old_points)


func production_building_for(team: int, kind: String = "") -> Variant:
	return production_system.production_building_for(team, kind)


func enqueue_unit_production(building_id: int, team: int, kind: String) -> Variant:
	return production_system.enqueue_unit(building_id, team, kind)


func get_unit_production_options(building_id: int, team: int) -> Array:
	return production_system.unit_options(building_id, team)


func get_unit_production_availability(building_id: int, team: int, kind: String) -> Dictionary:
	return production_system.unit_availability(building_id, team, kind)


func get_research_options(building_id: int, team: int, include_locked: bool = false) -> Array:
	return production_system.research_options(building_id, team, include_locked)


func get_research_availability(building_id: int, team: int, technology_id: int) -> Dictionary:
	return production_system.research_availability(building_id, team, technology_id)


func enqueue_research(building_id: int, team: int, technology_id: int) -> Variant:
	return production_system.enqueue_research(building_id, team, technology_id)


func update_production(delta: float) -> void:
	production_system.update(delta)


func cancel_production(building_id: int, queue_index: int = 0) -> bool:
	return production_system.cancel(building_id, queue_index)


func stop_waiting_production(building_id: int) -> bool:
	return production_system.stop_waiting(building_id)


func set_rally_point(building_id: int, target: Vector2) -> bool:
	return production_system.set_rally_point(building_id, target)


func free_spawn_position(building: Dictionary, kind: String) -> Variant:
	return production_system.free_spawn_position(building, kind)


func can_afford_resource_cost(team: int, cost: Dictionary) -> bool:
	return economy_system.can_afford(team, cost)


func spend_resource_cost(team: int, cost: Dictionary, reason: String = "spend") -> void:
	economy_system.spend(team, cost,reason)


func refund_resource_cost(team: int, cost: Dictionary) -> void:
	economy_system.refund(team, cost)


func get_resource_amount(team: int, resource_id: int) -> int:
	return economy_system.get_resource_amount(team, resource_id)


func set_resource_amount(team: int, resource_id: int, amount: int) -> void:
	economy_system.set_resource_amount(team, resource_id, amount)


func change_resource_amount(team: int, resource_id: int, delta: int) -> void:
	economy_system.change_resource_amount(team, resource_id, delta)


func apply_technology_commands(team: int, commands: Array, resolve_automatic: bool = true) -> void:
	attack_animation_spec_cache.clear()
	var upgraded_entities: Array[Dictionary] = []
	var upgraded_health_ratios: Dictionary = {}
	var changes_population_cost := false
	# Task forms overlay the villager's base record. Apply the bundle to the
	# base, then rebuild the active form from its own DAT record and modifiers.
	var active_worker_roles: Array[Dictionary] = []
	var changes_mine_yield := commands.any(func(effect): return int(effect.get("type_id", -1)) == 1 and int(effect.get("attr_a", -1)) == 47)
	if changes_mine_yield or commands.any(func(effect): return int(effect.get("type_id", -1)) in [0, 3, 4, 5]):
		for unit in get_all_units_including_embarked():
			var profile: Dictionary = unit.get("worker_role_profile", {})
			if int(unit.get("team", 0)) == team and not profile.is_empty() and (changes_mine_yield or not bool(unit.get("technology_locked", false))):
				active_worker_roles.append({"worker": unit, "profile": profile, "combat": unit.has("_worker_base_combat")})
				worker_role_system.clear(unit)
	for command_value in commands:
		var command: Dictionary = command_value
		if int(command.get("attr_c", -1)) == 101:
			changes_population_cost = true
		var raw_type := int(command.get("type_id", -1))
		var effect_type := raw_type
		if effect_type in [10, 11, 12, 13, 14, 15, 16]:
			effect_type -= 10
		elif effect_type in [20, 21, 22, 23, 24, 25, 26]:
			effect_type -= 20
		match effect_type:
			0, 4, 5:
				for entity in get_all_units_including_embarked() + buildings:
					if int(entity.get("team", 0)) == team:
						apply_attribute_effect(entity, command)
			1, 6:
				apply_resource_effect(team, command, effect_type)
			3:
				var source_id := int(command.get("attr_a", -1))
				var target_id := int(command.get("attr_b", -1))
				for entity in get_all_units_including_embarked() + buildings:
					if int(entity.get("team", 0)) == team and not bool(entity.get("technology_locked", false)) and entity.get("unit_lineage", []).has(source_id):
						var entity_id := int(entity.get("id", -1))
						if not upgraded_health_ratios.has(entity_id):
							upgraded_health_ratios[entity_id] = clampf(float(entity["hp"]) / maxf(0.001, float(entity["max_hp"])), 0.0, 1.0)
							upgraded_entities.append(entity)
						apply_unit_upgrade_to_entity(entity, target_id, false)
	# An upgrade replaces the source-owned base values. Rebuild every upgraded
	# entity once after the complete bundle, then apply all persistent modifiers
	# exactly once so pre-existing and newly produced units remain equivalent.
	for entity in upgraded_entities:
		apply_unit_upgrade_to_entity(entity, int(entity.get("source_unit_id", -1)), false)
		for persistent_value in technology_system.persistent_entity_effects(team):
			apply_attribute_effect(entity, persistent_value)
		# EMPIRESX 0x4AA210 scales live float HP by the replacement master's
		# effective maximum, including modifiers already on the new master.
		set_entity_field(entity, "hp", float(entity["max_hp"]) * float(upgraded_health_ratios[entity["id"]]))
		configure_entity_combat_awareness(entity, false)
	for role in active_worker_roles:
		worker_role_system.apply(role["worker"], role["profile"], role["combat"])
	if changes_population_cost:
		for entity in get_all_units_including_embarked():
			if int(entity.get("team", 0)) == team:
				reconcile_unit_population_points(entity)
	var researched := technology_system.researched_ids(team)
	for entity in get_all_units_including_embarked() + buildings:
		if int(entity.get("team", 0)) != team:
			continue
		if bool(entity.get("technology_locked", false)):
			_sync_captured_research(entity, team)
			continue
		entity.get("components", {}).get("technology", {})["researched_ids"] = researched.duplicate()
		_sync_building_age_presentation(entity)
	if not is_bulk_loading():
		# Age upgrades can change building footprints (Town Center variants);
		# each upgraded building reconciles only its own cells.
		for entity in upgraded_entities:
			if buildings_by_id.has(int(entity.get("id", -1))):
				_sync_building_navigation_occupancy(entity)
	if not is_bulk_loading() and not upgraded_entities.is_empty():
		refresh_building_connectivity()
	if resolve_automatic:
		resolve_automatic_technologies(team)
	_sync_shared_vision(team)
	# Faith recharge rate is a team rule, not a per-tick behavior. Refresh it at
	# the rule-change boundary so fully charged idle converters need no update.
	for unit_value in get_all_units_including_embarked():
		var unit: Dictionary = unit_value
		if int(unit.get("team", 0)) != team or not conversion_system.is_converter(unit):
			continue
		var conversion: Dictionary = unit.get("components", {}).get("conversion", {})
		conversion["recharge_rate"] = conversion_system.recharge_rate_for(unit)


func _sync_captured_research(entity: Dictionary, team: int) -> void:
	# The original manual allows Astrology and Siegecraft to affect captured
	# units. Monotheism, Fanaticism and Ballistics are evaluated by their systems.
	var known: Array = entity["components"]["technology"]["researched_ids"]
	for technology_id in [22, 111]:
		if known.has(technology_id) or not technology_system.is_researched(team, technology_id):
			continue
		mutate_entity(entity, _apply_captured_research.bind(entity, technology_id))


func _apply_captured_research(entity: Dictionary, technology_id: int) -> void:
	var profile: Dictionary = entity.get("worker_role_profile", {})
	var hunting := entity.has("_worker_base_combat")
	if not profile.is_empty():
		worker_role_system.clear(entity)
	var commands := technology_system.effect_commands(technology_id)
	if entity_is_worker(entity):
		var effects: Array = worker_role_system.effects_for(entity)
		effects.append_array(commands)
		entity["captured_worker_effects"] = effects
	for command in commands:
		if int(command.get("type_id", -1)) in [0, 4, 5] and technology_effect_matches_entity(entity, command):
			apply_matched_attribute_effect(entity, command)
	entity["components"]["technology"]["researched_ids"].append(technology_id)
	if not profile.is_empty():
		worker_role_system.apply(entity, profile, hunting)


func resolve_automatic_technologies(team: int, emit_events: bool = true) -> Array[int]:
	var completed: Array[int] = []
	while true:
		var available := technology_system.available_automatic_technology_ids(team)
		if available.is_empty():
			break
		for technology_id in available:
			if technology_system.can_research(team, int(technology_id)) != "":
				continue
			apply_technology_commands(team, technology_system.complete_research(team, int(technology_id)), false)
			completed.append(int(technology_id))
			if emit_events:
				_emit_domain_event("automatic_technology_complete", {
					"technology_id": int(technology_id),
					"team": team,
				})
	return completed


func set_starting_age(team: int, technology_id: int, post_iron: bool = false) -> void:
	var target := clampi(technology_id, 100, 103)
	for age_technology_id in range(101, target + 1):
		apply_technology_commands(team, technology_system.complete_research(team, age_technology_id), false)
	var maximum_completed_age := target if post_iron else target - 1
	if maximum_completed_age >= 100:
		for completed_technology_id in technology_system.starting_technology_ids(team, maximum_completed_age):
			apply_technology_commands(team, technology_system.complete_research(team, int(completed_technology_id)), false)
	resolve_automatic_technologies(team, false)


func apply_scenario_technology_nodes(team: int, nodes: Array) -> void:
	for node_value in nodes:
		var node: Dictionary = node_value
		if String(node.get("kind", "")) == "age":
			technology_system.disable_technology(team, int(node.get("technology_id", -1)))
			continue
		var source_object_id := int(node.get("source_object_id", -1))
		if source_object_id < 0:
			continue
		technology_system.disable_scenario_object(team, source_object_id)
		var completion_id := int(object_record_by_id(source_object_id, team).get("production", {}).get("research_id", -1))
		technology_system.disable_technology(team, completion_id)
		for key in object_catalog_data.get("technologies", {}):
			var technology: Dictionary = object_catalog_data["technologies"][key]
			if int(technology.get("research_location_id", -1)) == source_object_id:
				technology_system.disable_technology(team, int(key))
		for record_value in object_catalog_data.get("objects", {}).values():
			var record: Dictionary = record_value
			if int(record.get("production", {}).get("train_location_id", -1)) == source_object_id:
				technology_system.disable_scenario_object(team, int(record.get("unit_id", -1)))


func apply_technology_state_to_entity(entity: Dictionary, team: int) -> void:
	mutate_entity(entity, _mutate_apply_technology_state_to_entity.bind(entity, team))


func _mutate_apply_technology_state_to_entity(entity: Dictionary, team: int) -> void:
	var source_id := int(entity.get("source_unit_id", -1))
	var resolved_id := technology_system.resolved_unit_id(team, source_id)
	if resolved_id >= 0 and resolved_id != source_id:
		apply_unit_upgrade_to_entity(entity, resolved_id, false)
	for command_value in technology_system.persistent_entity_effects(team):
		apply_attribute_effect(entity, command_value)
	entity.get("components", {}).get("technology", {})["researched_ids"] = technology_system.researched_ids(team)
	_sync_building_age_presentation(entity)


func _sync_building_age_presentation(entity: Dictionary) -> void:
	if not entity.has("production_queue") or entity.get("unit_lineage", []).is_empty():
		return
	var source_slot := int(entity["unit_lineage"][0])
	var researched: Array = entity["components"]["technology"]["researched_ids"]
	var facet := technology_system.building_graphic_facet(source_slot, researched)
	if facet >= 0:
		set_entity_field(entity, "graphic_angle_count", facet)
		set_entity_field(entity, "presentation_facing", facet)


func sync_building_age_presentation(entity: Dictionary) -> void:
	_sync_building_age_presentation(entity)


func apply_unit_upgrade_to_entity(entity: Dictionary, target_unit_id: int, reapply_persistent_effects: bool = true) -> void:
	mutate_entity(entity, _mutate_apply_unit_upgrade_to_entity.bind(entity, target_unit_id, reapply_persistent_effects))


func restore_upgraded_source_fields(entity: Dictionary) -> void:
	if entity.get("unit_lineage", []).size() < 2:
		return
	var origin_team := int(entity.get("conversion_origin_team", entity.get("team", 0)))
	var key := String(entity.get("components", {}).get("identity", {}).get("source_key", ""))
	var source: Dictionary = object_catalog_data.get("objects", {}).get(key, {})
	if source.is_empty():
		source = object_record_by_id(int(entity.get("source_unit_id", -1)), origin_team)
	if not source.is_empty():
		_sync_upgraded_source_fields(entity, source, origin_team)


func apply_unit_master_geometry(entity: Dictionary, source: Dictionary) -> void:
	var movement: Dictionary = entity.components.movement
	var restriction := int(source.get("links", {}).get("terrain_restriction", entity.terrain_restriction))
	entity.terrain_restriction = restriction
	entity.movement_domain = "water" if restriction == 3 else "land"
	movement.terrain_restriction = restriction
	movement.domain = entity.movement_domain
	movement.turn_speed = float(source.get("turn_speed", movement.get("turn_speed", 0.0)))
	preload("res://scripts/unit_turn.gd").configure(entity, source, graphics_catalog_data)
	var geometry: Dictionary = source.get("geometry", {})
	var collision: Array = geometry.get("radius", [])
	var selection: Array = geometry.get("selection", [])
	if collision.size() >= 2:
		entity.footprint_radius = maxf(float(collision[0]), float(collision[1]))
		for footprint: Dictionary in [entity.footprint, entity.components.footprint]:
			footprint.movement_radius = entity.footprint_radius
		spatial_index.set_unit_radius(int(entity.id), entity.footprint_radius)
	if selection.size() >= 3:
		for footprint: Dictionary in [entity, entity.footprint, entity.components.footprint]:
			footprint.selection_radius = Vector2(selection[0], selection[1])
			footprint.selection_height = float(selection[2])


func apply_unit_master_population(entity: Dictionary, source: Dictionary) -> void:
	var population := 0
	for cost in source.get("resources", {}).get("cost", []):
		if int(cost.type_id) == 4:
			population = maxi(0, int(cost.amount))
			break
	entity.population_base_cost = population
	entity.population_cost = population
	entity.components.production.population_cost = population


func _sync_upgraded_source_fields(entity: Dictionary, source: Dictionary, team: int) -> void:
	if entity.has("corpse_duration"):
		entity["corpse_duration"] = corpse_animation_duration(source, team)
	entity["death_duration"] = source_death_animation_duration(source, float(entity.get("death_duration", 0.1)))
	var components: Dictionary = entity.get("components", {})
	var selection: Array = source.get("geometry", {}).get("selection", [])
	if entity.has("selection_height") and selection.size() >= 3:
		var radius := Vector2(float(selection[0]), float(selection[1]))
		for footprint: Dictionary in [entity, entity.get("footprint", {}), components.get("footprint", {})]:
			footprint["selection_radius"] = radius
			footprint["selection_height"] = float(selection[2])
	var commands: Array = source.get("commands", [])
	# A working villager has a separate DAT task form over its base actions.
	if entity.get("worker_role_profile", {}).is_empty():
		components.get("worker", {})["commands"] = commands.duplicate(true)
	var trade: Dictionary = components.get("trade", {})
	if bool(trade.get("enabled", false)):
		for task in commands:
			if int(task["type"]) == 111:
				trade["source_work_value"] = float(task["work_value1"])
				break


func _mutate_apply_unit_upgrade_to_entity(entity: Dictionary, target_unit_id: int, reapply_persistent_effects: bool = true) -> void:
	if bool(entity.get("technology_locked", false)):
		return
	var team := int(entity.get("team", 0))
	var active_worker_profile: Dictionary = entity.get("worker_role_profile", {}).duplicate(true)
	var active_worker_combat := int(entity.get("pending_hunt_target_id", -1)) >= 0
	var source := object_record_by_id(target_unit_id, team)
	if source.is_empty():
		return
	var old_max := maxf(0.001, float(entity.get("max_hp", source.get("health", 1.0))))
	var health_ratio := clampf(float(entity.get("hp", old_max)) / old_max, 0.0, 1.0)
	var combat: Dictionary = source.get("combat", {})
	var resources: Dictionary = source.get("resources", {})
	var production: Dictionary = source.get("production", {})
	set_entity_field(entity, "source_unit_id", target_unit_id)
	if entity.has("population_released"):
		apply_unit_master_population(entity, source)
		apply_unit_master_geometry(entity, source)
		entity.components.worker.enabled = EntityComponents.master_can_work(source, entity.get("behavior_tags", []))
	if not entity.get("unit_lineage", []).has(target_unit_id):
		entity["unit_lineage"].append(target_unit_id)
	set_entity_field(entity, "display_graphic_id", int(source.get("graphics", {}).get("idle", entity.get("display_graphic_id", -1))))
	set_entity_field(entity, "max_hp", float(source.get("health", old_max)))
	set_entity_field(entity, "hp", float(entity["max_hp"]) * health_ratio)
	set_entity_field(entity, "speed", float(source.get("speed", entity.get("speed", 0.0))))
	set_entity_field(entity, "attack_period", float(combat.get("attack_period", entity.get("attack_period", 0.0))))
	set_entity_field(entity, "attack_range_min", float(combat.get("range_min", entity.get("attack_range_min", 0.0))))
	set_entity_field(entity, "attack_range", float(combat.get("range_max", entity.get("attack_range", 0.0))))
	set_entity_field(entity, "blast_range", float(combat.get("blast_range", entity.get("blast_range", 0.0))))
	set_entity_field(entity, "projectile_id", int(combat.get("projectile_id", entity.get("projectile_id", -1))))
	var attacks: Array = combat.get("attacks", []).duplicate(true)
	set_entity_field(entity, "attack_damage", CombatRules.primary_attack_damage(attacks))
	set_entity_field(entity, "carry_capacity", float(resources.get("capacity", entity.get("carry_capacity", 0.0))))
	set_entity_field(entity, "corpse_source_id", int(source.get("links", {}).get("dead_unit_id", entity.get("corpse_source_id", -1))))
	_sync_upgraded_source_fields(entity, source, team)
	var components: Dictionary = entity.get("components", {})
	components.get("identity", {})["source_unit_id"] = target_unit_id
	components.get("identity", {})["source_key"] = String(source.get("key", ""))
	if source.has("line_of_sight"):
		components.get("vision", {})["range"] = float(source["line_of_sight"]) + (2.0 if entity.get("service_role") == "scout" else 0.0)
	components.get("combat", {})["attacks"] = attacks
	components.get("combat", {})["armors"] = combat.get("armors", []).duplicate(true)
	components.get("combat", {})["base_armor"] = float(combat.get("base_armor", 0.0))
	components.get("combat", {})["unit_class"] = int(source.get("unit_class", -1))
	components.get("combat", {})["terrain_defense_restriction"] = int(combat.get("terrain_defense_restriction", -1))
	components.get("combat", {})["attack_period"] = entity["attack_period"]
	components.get("combat", {})["range_min"] = entity["attack_range_min"]
	components.get("combat", {})["range_max"] = entity["attack_range"]
	components.get("combat", {})["blast_range"] = entity["blast_range"]
	components.get("combat", {})["accuracy"] = int(combat.get("accuracy", 0))
	components.get("combat", {})["projectile_id"] = entity["projectile_id"]
	components.get("combat", {})["frame_delay"] = int(combat.get("frame_delay", 0))
	components.get("combat", {})["weapon_offset"] = combat.get("weapon_offset", [0.0, 0.0, 0.0]).duplicate()
	components.get("resource_carrier", {})["capacity"] = entity["carry_capacity"]
	var cargo: Dictionary = components.get("cargo", {})
	if bool(cargo.get("enabled", false)):
		cargo["capacity"] = maxi(cargo.get("passenger_ids", []).size(), roundi(entity["carry_capacity"]))
	components.get("worker", {})["work_rate"] = float(source.get("work_rate", components.get("worker", {}).get("work_rate", 0.0)))
	components.get("production", {})["creation_time"] = int(production.get("creation_time", components.get("production", {}).get("creation_time", 0)))
	components.get("production", {})["train_location_id"] = int(production.get("train_location_id", components.get("production", {}).get("train_location_id", -1)))
	components.get("animation_state", {})["source_graphics"] = source.get("graphics", {}).duplicate(true)
	if not active_worker_profile.is_empty():
		worker_role_system.apply(entity, active_worker_profile, active_worker_combat)
	if reapply_persistent_effects:
		for persistent_value in technology_system.persistent_entity_effects(team):
			apply_attribute_effect(entity, persistent_value)
	if entity.has("population_released"):
		reconcile_unit_population_points(entity)
	configure_entity_combat_awareness(entity, false)


func apply_attribute_effect(entity: Dictionary, command: Dictionary) -> void:
	mutate_entity(entity, _mutate_apply_attribute_effect.bind(entity, command))


func _mutate_apply_attribute_effect(entity: Dictionary, command: Dictionary) -> void:
	if bool(entity.get("technology_locked", false)):
		return
	if not technology_effect_matches_entity(entity, command):
		return
	apply_matched_attribute_effect(entity, command)


func apply_matched_attribute_effect(entity: Dictionary, command: Dictionary) -> void:
	var raw_type := int(command.get("type_id", -1))
	var effect_type := raw_type % 10 if raw_type >= 10 and raw_type < 30 else raw_type
	var attribute_id := int(command.get("attr_c", -1))
	var value := float(command.get("attr_d", 0.0))
	var components: Dictionary = entity.get("components", {})
	match attribute_id:
		0:
			var old_max := maxf(0.001, float(entity.get("max_hp", 1.0)))
			var old_hp := float(entity.get("hp", old_max))
			var new_max := apply_effect_operator(old_max, effect_type, value)
			# Genie stores the master's HP as an integer. The live object applies
			# the change to its own wounded HP before truncating independently.
			var new_hp := old_hp * value if effect_type in [5, 6] else new_max * old_hp / old_max
			set_entity_field(entity, "max_hp", maxf(1.0, floorf(new_max)))
			set_entity_field(entity, "hp", clampf(floorf(new_hp), 0.0, float(entity["max_hp"])))
		1:
			var vision: Dictionary = components.get("vision", {})
			vision["range"] = maxf(0.0, apply_effect_operator(float(vision.get("range", 0.0)), effect_type, value))
			_refresh_combat_ranges(entity)
		5:
			set_entity_field(entity, "speed", maxf(0.0, apply_effect_operator(float(entity.get("speed", 0.0)), effect_type, value)))
		8:
			modify_combat_class_value(components.get("combat", {}).get("armors", []), effect_type, value)
		9:
			var attacks: Array = components.get("combat", {}).get("attacks", [])
			modify_combat_class_value(attacks, effect_type, value)
			if not attacks.is_empty():
				set_entity_field(entity, "attack_damage", CombatRules.primary_attack_damage(attacks, float(entity.get("attack_damage", 0.0))))
		10:
			set_entity_field(entity, "attack_period", maxf(0.01, apply_effect_operator(float(entity.get("attack_period", 0.0)), effect_type, value)))
			components.get("combat", {})["attack_period"] = entity["attack_period"]
		11:
			var combat: Dictionary = components.get("combat", {})
			combat["accuracy"] = clampi(roundi(apply_effect_operator(float(combat.get("accuracy", 0)), effect_type, value)), 0, 100)
		12:
			set_entity_field(entity, "attack_range", maxf(0.0, apply_effect_operator(float(entity.get("attack_range", 0.0)), effect_type, value)))
			components.get("combat", {})["range_max"] = entity["attack_range"]
			_refresh_combat_ranges(entity)
		13:
			var worker: Dictionary = components.get("worker", {})
			set_entity_field(worker, "work_rate", maxf(0.01, apply_effect_operator(float(worker.get("work_rate", 0.0)), effect_type, value)))
			set_entity_field(entity, "gather_interval", 1.0 / float(worker["work_rate"]))
			var conversion: Dictionary = components.get("conversion", {})
			if bool(conversion.get("enabled", false)):
				conversion["chance_multiplier"] = maxf(0.01, apply_effect_operator(float(conversion.get("chance_multiplier", 1.0)), effect_type, value))
			var healing: Dictionary = components.get("healing", {})
			if bool(healing.get("enabled", false)):
				healing["rate_multiplier"] = maxf(0.01, apply_effect_operator(float(healing.get("rate_multiplier", 1.0)), effect_type, value))
		14:
			# The original master stores a signed short (RoR, 0x4423E9).
			# Gathering clamps its usable cargo when it reads this value.
			set_entity_field(entity, "carry_capacity", float(int(apply_effect_operator(float(entity.get("carry_capacity", 0.0)), effect_type, value))))
			components.get("resource_carrier", {})["capacity"] = entity["carry_capacity"]
		15:
			var combat: Dictionary = components.get("combat", {})
			combat["base_armor"] = apply_effect_operator(float(combat.get("base_armor", 0.0)), effect_type, value)
		16:
			set_entity_field(entity, "projectile_id", roundi(apply_effect_operator(float(entity.get("projectile_id", -1)), effect_type, value)))
			components.get("combat", {})["projectile_id"] = entity["projectile_id"]
		19:
			components.get("combat", {})["ballistics"] = value > 0.0
		100:
			components.get("production", {})["resource_cost_modifier"] = {"operator": effect_type, "value": value}
		101:
			reconcile_unit_population_points(entity)


func technology_effect_matches_entity(entity: Dictionary, command: Dictionary) -> bool:
	var unit_id := int(command.get("attr_a", -1))
	if unit_id >= 0:
		# Jihad addresses the Villager slot. Iron Age replaces its attack
		# graphic through record 293 while retaining the same worker identity.
		if unit_id == 83 and int(entity.get("source_unit_id", -1)) == 293:
			return true
		# Genie effects address a concrete current DAT record. Upgrade bundles
		# commonly contain one command per variant, so matching every historical
		# lineage ID would stack the same research bonus after an upgrade.
		return int(entity.get("source_unit_id", -1)) == unit_id
	var class_id := int(command.get("attr_b", -1))
	if class_id < 0:
		return false
	var source := object_record_by_id(int(entity.get("source_unit_id", -1)), int(entity.get("team", 0)))
	return int(source.get("unit_class", -2)) == class_id


func apply_resource_effect(team: int, command: Dictionary, effect_type: int) -> void:
	var resource_id := int(command.get("attr_a", -1))
	var value := float(command.get("attr_d", 0.0))
	if resource_id == 4:
		set_population_cap(team, roundi(apply_effect_operator(float(get_population_cap(team)), effect_type if effect_type == 6 else (0 if int(command.get("attr_b", 0)) == 0 else 4), value)))
		return
	if resource_id < 0:
		return
	var operator := effect_type
	if effect_type == 1:
		operator = 0 if int(command.get("attr_b", 0)) == 0 else 4
	if resource_id in [0, 1, 2, 3]:
		var previous_stockpile := get_resource_amount(team, resource_id)
		set_resource_amount(team, resource_id, roundi(apply_effect_operator(float(previous_stockpile), operator, value)))
		return
	var updated_value := technology_system.apply_rule_resource_effect(team, resource_id, operator, value)
	# Keep the old integer query facade for existing consumers while rule systems
	# use the precise DAT value (faith and tribute modifiers are fractional).
	set_resource_amount(team, resource_id, roundi(updated_value))


func apply_effect_operator(current: float, effect_type: int, value: float) -> float:
	match effect_type:
		0:
			return value
		4:
			return current + value
		5, 6:
			return current * value
	return current


func modify_combat_class_value(entries: Array, effect_type: int, packed_value: float) -> void:
	var packed := roundi(packed_value)
	var class_id := (packed >> 8) & 0xff
	var amount := packed & 0xff
	for entry_value in entries:
		var entry: Dictionary = entry_value
		if int(entry.get("type_id", -1)) == class_id:
			entry["amount"] = roundi(apply_effect_operator(float(entry.get("amount", 0)), effect_type, float(amount)))
			return
	# Genie only modifies attack and armor classes present on the unit record.


func get_current_age(team: int) -> int:
	return technology_system.current_age(team)


func get_researched_technologies(team: int) -> Array[int]:
	return technology_system.researched_ids(team)


func get_available_technologies(team: int, research_location_id: int = -1) -> Array[int]:
	return technology_system.available_technology_ids(team, research_location_id)


func is_object_available(team: int, object_id: int) -> bool:
	var source := object_record_by_id(object_id, team)
	return technology_system.is_object_enabled(team, object_id, bool(source.get("enabled", true)))


func grant_technology(team: int, technology_id: int) -> void:
	apply_technology_commands(team, technology_system.complete_research(team, technology_id))
	last_completed_research_id = technology_id
	last_research_message = "research_complete:%d" % technology_id
	_emit_domain_event("research_complete", {
		"technology_id": technology_id,
		"team": team,
		"building_id": -1,
	})

func living_count(team: int) -> int:
	return get_all_units_including_embarked().filter(func(unit): return unit["team"] == team and unit["hp"] > 0.0).size()


func get_all_units_including_embarked() -> Array:
	return units + transport_system.all_embarked_units()


func get_embarked_units() -> Array:
	return transport_system.all_embarked_units()

func get_units() -> Array:
	return entity_store.get_units(self)


func get_units_in_bounds(bounds: Rect2) -> Array:
	return entity_store.get_units_in_bounds(self, bounds)

func get_resources() -> Array:
	return entity_store.get_resources(self)


func known_resource_memory_state(detached: bool = true) -> Dictionary:
	return observer_memory.known_resource_memory_state(self, detached)


func known_resource_revision(observer_team: int) -> int:
	return observer_memory.known_resource_revision(self, observer_team)
func consume_known_resource_marker_changes(observer_team: int) -> Variant:
	return observer_memory.consume_known_resource_marker_changes(self, observer_team)


func _mark_known_resource_marker_changed(cached: Dictionary, resource_id: int) -> void:
	observer_memory._mark_known_resource_marker_changed(self, cached, resource_id)


func restore_known_resource_memory(encoded: Dictionary) -> void:
	observer_memory.restore_known_resource_memory(self, encoded)


func compact_render_projection(entity: Dictionary) -> Dictionary:
	return render_entity_projection_cache.project(entity, entity_changes)


func get_known_resources(observer_team: int) -> Array:
	return observer_memory.get_known_resources(self, observer_team)


func get_known_ai_resources(observer_team: int) -> Array:
	return observer_memory.get_known_ai_resources(self, observer_team)
func prepare_known_ai_resource_snapshot(observer_team: int, max_records: int = 64) -> bool:
	return observer_memory.prepare_known_ai_resource_snapshot(self, observer_team, max_records)

func get_known_ai_resource_snapshot(observer_team: int) -> Array:
	return observer_memory.get_known_ai_resource_snapshot(self, observer_team)


func _update_ai_resource_projection(cached: Dictionary, memory: Dictionary) -> void:
	observer_memory._update_ai_resource_projection(self, cached, memory)


func _compact_ai_resource(resource: Dictionary) -> Dictionary:
	return observer_memory._compact_ai_resource(self, resource)


func _empty_known_resource_cache(alliance_signature: int) -> Dictionary:
	return observer_memory._empty_known_resource_cache(self, alliance_signature)


func _refresh_known_resource_cache(observer_team: int, cached: Dictionary, fog) -> void:
	observer_memory._refresh_known_resource_cache(self, observer_team, cached, fog)


func mark_known_resource_dirty(resource: Dictionary) -> void:
	observer_memory.mark_known_resource_dirty(self, resource)


func _mark_known_resource_dirty(resource: Dictionary) -> void:
	observer_memory._mark_known_resource_dirty(self, resource)


func _remember_known_resource(cached: Dictionary, resource: Dictionary, compact_source: bool = false) -> bool:
	return observer_memory._remember_known_resource(self, cached, resource, compact_source)


func _forget_known_resource(cached: Dictionary, resource_id: int) -> bool:
	return observer_memory._forget_known_resource(self, cached, resource_id)


func _resource_cell_index(resource: Dictionary) -> int:
	return observer_memory._resource_cell_index(self, resource)


func _resource_chunk_key(resource: Dictionary) -> Vector2i:
	return observer_memory._resource_chunk_key(self, resource)


func get_known_resources_in_bounds(observer_team: int, bounds: Rect2) -> Array:
	return observer_memory.get_known_resources_in_bounds(self, observer_team, bounds)


func known_resource_view_delta(observer_team: int) -> Dictionary:
	return observer_memory.known_resource_view_delta(self, observer_team)


func _mark_resource_view_changed(cached: Dictionary, id: int) -> void:
	observer_memory._mark_resource_view_changed(self, cached, id)


func _replace_known_resource(known: Array, replacement: Dictionary) -> void:
	observer_memory._replace_known_resource(self, known, replacement)


func _insert_known_resource_sorted(known: Array, resource: Dictionary) -> void:
	observer_memory._insert_known_resource_sorted(self, known, resource)

func get_static_obstructions() -> Array:
	return entity_store.get_static_obstructions(self)

func get_buildings() -> Array:
	return entity_store.get_buildings(self)


func get_projectiles() -> Array:
	return entity_store.get_projectiles(self)


func get_resolved_projectiles() -> Array:
	return entity_store.get_resolved_projectiles(self)

func get_navigation_grid() -> NavigationGrid:
	return navigation_grid

func get_food() -> int:
	return economy_system.get_resource_amount(1, 0)

func get_wood() -> int:
	return economy_system.get_resource_amount(1, 1)

func get_kills() -> int:
	return kills


func get_population(team: int) -> int:
	return economy_system.get_population(team)


func get_population_points(team: int) -> int:
	return economy_system.get_population_points(team)


func get_reserved_population(team: int) -> int:
	return economy_system.get_reserved_population(team)


func get_population_cap(team: int) -> int:
	return economy_system.get_population_cap(team)


func set_population_cap(team: int, value: int) -> void:
	economy_system.set_population_cap(team, value)


func set_population_housing(team: int, value: int) -> void:
	economy_system.set_population_housing(team, value)


func get_economy_snapshot() -> Dictionary:
	return economy_system.snapshot()


func get_fog_of_war() -> FogOfWar:
	return visibility_system.get_fog()


func get_fog_state_at(team: int, position: Vector2) -> int:
	return visibility_system.state_at_world(team, position)


func consume_fog_presentation_dirty_cells(team: int) -> Array:
	if team <= 0:
		return []
	return get_fog_of_war().consume_presentation_dirty_cells(team)


func get_fog_state_name_at(team: int, position: Vector2) -> String:
	return visibility_system.state_name(get_fog_state_at(team, position))


func is_entity_visible_to(team: int, entity: Dictionary, allow_explored_static: bool = false) -> bool:
	return visibility_system.is_entity_visible(team, entity, allow_explored_static)


func are_teams_allied(first_team: int, second_team: int) -> bool:
	return player_registry.are_allied(first_team, second_team)


func team_relation(first_team: int, second_team: int) -> String:
	return player_registry.relation(first_team, second_team)


func get_allied_teams(team: int) -> Array[int]:
	return player_registry.allied_teams(team)


func get_team_relations(team: int) -> Dictionary:
	return player_registry.relations_for(team)


func can_autonomously_target(observer: Dictionary, candidate: Dictionary) -> bool:
	var observer_team := int(observer.get("team", 0))
	var candidate_team := int(candidate.get("team", 0))
	var relation := team_relation(observer_team, candidate_team)
	if relation == PlayerRegistry.ENEMY:
		return true
	if relation != PlayerRegistry.NEUTRAL:
		return false
	if entity_is_static(candidate):
		return true
	var tags: Array = candidate.get("behavior_tags", [])
	return "military" in tags or ("combatant" in tags and "worker" not in tags)


func resign_team(team: int) -> bool:
	if not player_registry.resign(team):
		return false
	_emit_domain_event("player_resigned", {"team": team})
	return true


func can_unit_reach_entity(unit: Dictionary, target: Dictionary) -> bool:
	if CombatRules.is_in_range(unit, target):
		return true
	if entity_is_static(unit):
		return false
	# A generic path to the nearest shore tile can still end outside melee
	# reach. After an actual failed attack, reacquire on a usable contact side.
	var last_order: Dictionary = unit.get("components", {}).get("order", {})
	var failed_contact := (
		float(unit.get("attack_range", 0.0)) <= 1.0
		and bool(last_order.get("completed", false)) and String(last_order.get("type", "")) == "attack"
		and int(last_order.get("target_entity_id", -1)) == int(target.get("id", -1))
		and String(last_order.get("completion_reason", "")) in ["no_path", "target_unreachable", "stuck_stopped_nearest_valid"]
	)
	if failed_contact:
		return combat_system.can_retry_melee_contact(unit, target)
	var start := Vector2(unit.get("pos", Vector2.ZERO))
	var goal := Vector2(target.get("pos", Vector2.ZERO))
	return pathfinder.can_reach(start, goal, String(unit.get("movement_domain", "land")), int(unit.get("terrain_restriction", -1)), float(unit.get("footprint_radius", 0.3)))


func is_unit_in_attack_range(unit: Dictionary, target: Dictionary) -> bool:
	return CombatRules.is_in_range(unit, target)


func configure_victory_rules(rules: Array, allied_victory_enabled: bool = true) -> void:
	victory_system.configure(rules, allied_victory_enabled)
	for objective in victory_objectives:
		victory_system.track_objective(objective)
	player_registry.reset_statuses()
	battle_over = false
	battle_message = ""


func configure_scenario_definition(definition: Dictionary) -> void:
	scenario_system.configure(definition)


func add_victory_object(category: String, position: Vector2, team: int = 0, completed: bool = true, source_id: int = -1) -> Dictionary:
	var objective := {
		"id": entity_id_sequence.next(),
		"category": category,
		"pos": Coordinates.clamp_world(position, map_size),
		"team": team,
		"completed": completed,
		"active": true,
	}
	restore_objective_master(objective, source_id)
	victory_objectives.append(objective)
	entity_changes.mark(int(objective["id"]), EntityChangeJournal.ALL)
	victory_system.track_objective(objective)
	if category in ["ruin", "discovery"]:
		capturable_victory_objectives.append(objective)
	return objective


func restore_objective_master(objective: Dictionary, source_id: int) -> void:
	var category: String = objective.get("category", "")
	var team := int(objective.get("team", 0))
	if category == "ruin" and source_id < 0:
		source_id = 158
	if source_id >= 0:
		var key := "%d:%d" % [0 if team == 0 else int(civilization_by_team.get(team, 13)), source_id]
		var source: Dictionary = object_catalog_data.get("objects", {}).get(key, {})
		if not source.is_empty():
			objective["source_unit_id"] = source_id
			objective["hp"] = float(source.health)
			objective["max_hp"] = float(source.health)
			objective["speed"] = float(source.speed)
			objective["components"] = {"vision": {"enabled": float(source.line_of_sight) > 0.0, "range": float(source.line_of_sight)}, "combat": {"base_armor": float(source.combat.get("base_armor", 0))}}
			var graphic := int(source.graphics.idle)
			# Neutral ruin 163 requests missing SLP 251. Its owned counterpart shares the shape.
			if graphic == 10:
				graphic = 9
			objective["graphic_id"] = graphic
			objective["asset_name"] = "graphic_%d_p%d" % [graphic, team] if category == "discovery_flag" else "graphic_%d" % graphic
			objective["animated"] = category == "discovery_flag"


func set_victory_object_owner(object_id: int, team: int) -> bool:
	for objective in victory_objectives:
		if int(objective.get("id", -1)) == object_id:
			if int(objective.get("team", 0)) == team:
				return true
			set_entity_field(objective, "team", team)
			if objective.get("category") == "ruin" and objective.has("source_unit_id"):
				var source := object_record_by_id(int(objective.source_unit_id), team)
				if not source.is_empty():
					var graphic := int(source.graphics.idle)
					set_entity_field(objective, "graphic_id", graphic)
					set_entity_field(objective, "asset_name", "graphic_%d" % graphic)
			victory_system.track_objective(objective)
			_emit_domain_event("victory_object_captured", {"object_id": object_id, "category": String(objective.get("category", "")), "team": team})
			return true
	return false


func set_victory_object_completed(object_id: int, completed: bool) -> bool:
	for objective in victory_objectives:
		if int(objective.get("id", -1)) == object_id:
			set_entity_field(objective, "completed", completed)
			victory_system.track_objective(objective)
			return true
	return false


func remove_victory_object(object_id: int) -> bool:
	for objective in victory_objectives:
		if int(objective.get("id", -1)) == object_id:
			set_entity_field(objective, "active", false)
			victory_system.track_objective(objective)
			return true
	return false


func set_score(team: int, value: int) -> void:
	score_by_team[team] = maxi(0, value)


func add_score(team: int, value: int) -> void:
	set_score(team, int(score_by_team.get(team, 0)) + value)


func get_score(team: int) -> int:
	return int(score_by_team.get(team, 0))


func get_victory_result() -> Dictionary:
	return victory_system.result.duplicate(true)

func is_battle_over() -> bool:
	return battle_over

func get_map_size() -> Vector2i:
	return map_size

func get_last_battle_message() -> String:
	return battle_message

# The world owns authoritative dictionary writes and source group notifications.
# Reads never notify; repeated scalar values do not create journal work.
func mutate_entity(entity: Dictionary, operation: Callable, mask: int = EntityChangeJournal.MUTABLE_GROUPS) -> Variant:
	return entity_mutations.mutate_entity(self, entity, operation, mask)


func set_entity_fields(entity: Dictionary, values: Dictionary) -> void:
	entity_mutations.set_entity_fields(self, entity, values)


func set_entity_field(entity: Dictionary, field: String, value: Variant) -> void:
	entity_mutations.set_entity_field(self, entity, field, value)

func register_entity_changes(entity: Dictionary) -> void:
	entity_mutations.register_entity_changes(self, entity)

func rebuild_entity_change_tracking() -> void:
	entity_mutations.rebuild_entity_change_tracking(self)

func set_entity_change_comparison(enabled: bool) -> void:
	entity_mutations.set_entity_change_comparison(self, enabled)

func _entity_change_comparison_roster() -> Array:
	return entity_mutations._entity_change_comparison_roster(self)

func _mark_entity_order_changed(entity: Dictionary) -> void:
	entity_mutations._mark_entity_order_changed(self, entity)

func begin_entity_order(entity: Dictionary, order_type: String, target_entity_id: int = -1, target_position: Vector2 = Vector2.ZERO, repeat: bool = false) -> Dictionary:
	return entity_mutations.begin_entity_order(self, entity, order_type, target_entity_id, target_position, repeat)

func transition_entity_order(entity: Dictionary, phase: String) -> void:
	entity_mutations.transition_entity_order(self, entity, phase)

func complete_entity_order(entity: Dictionary, reason: String = "complete") -> void:
	entity_mutations.complete_entity_order(self, entity, reason)

func restart_entity_order(entity: Dictionary) -> void:
	entity_mutations.restart_entity_order(self, entity)

func append_entity_queued_order(entity: Dictionary, entry: Dictionary) -> bool:
	return entity_mutations.append_entity_queued_order(self, entity, entry)

func prepend_entity_queued_order(entity: Dictionary, entry: Dictionary) -> bool:
	return entity_mutations.prepend_entity_queued_order(self, entity, entry)

func pop_entity_queued_order(entity: Dictionary) -> Dictionary:
	return entity_mutations.pop_entity_queued_order(self, entity)

func clear_entity_queued_orders(entity: Dictionary) -> void:
	entity_mutations.clear_entity_queued_orders(self, entity)
func pin_read_generation() -> Dictionary:
	return entity_mutations.pin_read_generation(self)

func release_read_generation(token: Dictionary) -> void:
	entity_mutations.release_read_generation(self, token)

func _erase_local_build_site_cache(key: Variant) -> void:
	build_queries._erase_local_build_site_cache(self, key)

func _store_local_build_site_cache(key: Variant, record: Dictionary) -> void:
	build_queries._store_local_build_site_cache(self, key, record)

func begin_runtime_task_capture() -> void:
	entity_mutations.begin_runtime_task_capture(self)

func end_runtime_task_capture() -> Array:
	return entity_mutations.end_runtime_task_capture(self)

func notify_entity_changed(entity: Dictionary, mask: int = EntityChangeJournal.MUTABLE_GROUPS) -> void:
	entity_mutations.notify_entity_changed(self, entity, mask)

func erase_entity_field(entity: Dictionary, field: String) -> void:
	entity_mutations.erase_entity_field(self, entity, field)

func shutdown_derived_state() -> void:
	entity_mutations.cancel_resource_digest()
	resource_component_pool.clear()
	population_cost_cache.clear()
	resource_prices.clear()
	task_coordinator.shutdown()
	entity_read_index.clear()
	unit_activity_registry.clear()
	render_entity_projection_cache.clear()
	ai_navigation_knowledge.clear()
	build_queries.clear_derived_queries()
	pathfinder.clear_cache()
	entity_mutations.clear_runtime_capture()

func advance_entity_animation(entity: Dictionary, state: String, delta: float, restart_same_clip: bool = false) -> bool:
	return entity_mutations.advance_entity_animation(self, entity, state, delta, restart_same_clip)
