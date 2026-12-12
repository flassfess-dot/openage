#include "ror_actor_keys.hpp"
#include "ror_path_kernel.hpp"
#include <godot_cpp/classes/geometry2d.hpp>
#include <array>
#include <chrono>

#include <algorithm>
#include <cmath>
#include <cstring>
#include <limits>
#include <unordered_set>

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/math.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

namespace godot {

namespace {
constexpr double CARDINAL_COST = 1.0;
constexpr double DIAGONAL_COST = 1.41421356237;
constexpr double PI = 3.14159265358979323846;
constexpr int32_t DIRECTIONS[8][2] = {
    {-1, -1}, {0, -1}, {1, -1},
    {-1, 0},           {1, 0},
    {-1, 1},  {0, 1},  {1, 1},
};
}

void RoRPathKernel::_bind_methods() {
    ClassDB::bind_method(D_METHOD("corridor_widths", "cells", "maximum", "radius"), &RoRPathKernel::corridor_widths);
    ClassDB::bind_method(D_METHOD("is_position_walkable", "position", "radius"), &RoRPathKernel::position_walkable);
    ClassDB::bind_method(D_METHOD("positions_walkable", "positions", "radius"), &RoRPathKernel::positions_walkable);
    ClassDB::bind_method(D_METHOD("local_recovery_position", "origin", "radius", "known", "neighbors", "spatial"), &RoRPathKernel::local_recovery_position);
    ClassDB::bind_method(D_METHOD("is_segment_walkable", "start", "finish", "radius"), &RoRPathKernel::is_segment_walkable);
    ClassDB::bind_method(D_METHOD("smooth_swept_world_path", "origin", "candidates", "radius", "escape_center"), &RoRPathKernel::smooth_swept_world_path);
    ClassDB::bind_method(D_METHOD("find_local_traffic_path", "origin", "goal", "radius", "clearance", "blockers"), &RoRPathKernel::find_local_traffic_path);
    ClassDB::bind_method(D_METHOD("select_work_traffic_route", "origin", "destination", "radius", "clearance", "candidates", "first_candidate", "blockers", "tail_blockers", "find_path"), &RoRPathKernel::select_work_traffic_route);
    ClassDB::bind_method(D_METHOD("direct_cell_path", "start", "goal", "radius"), &RoRPathKernel::direct_cell_path);
    ClassDB::bind_method(D_METHOD("has_direct_cell_path", "start", "goal", "radius"), &RoRPathKernel::has_direct_cell_path);
    ClassDB::bind_method(D_METHOD("nearest_walkable", "requested", "radius"), &RoRPathKernel::nearest_walkable);
    ClassDB::bind_method(D_METHOD("nearest_reachable", "start", "requested", "radius"), &RoRPathKernel::nearest_reachable);
    ClassDB::bind_method(D_METHOD("create_search_context"), &RoRPathKernel::create_search_context);
    ClassDB::bind_method(D_METHOD("create_movement_context"), &RoRPathKernel::create_movement_context);
    ClassDB::bind_method(D_METHOD("connectivity_labels", "radius"), &RoRPathKernel::connectivity_labels, DEFVAL(0.0));
    ClassDB::bind_method(D_METHOD("install_connectivity", "labels", "radius"), &RoRPathKernel::install_connectivity, DEFVAL(0.0));
    ClassDB::bind_method(D_METHOD("configure", "width", "height", "revision", "walkable"), &RoRPathKernel::configure);
    ClassDB::bind_method(D_METHOD("update_walkable", "revision", "indices", "values"), &RoRPathKernel::update_walkable);
    ClassDB::bind_method(D_METHOD("configure_route_cache", "enabled", "profile", "reference"), &RoRPathKernel::configure_route_cache);
    ClassDB::bind_method(D_METHOD("route_cache_stats"), &RoRPathKernel::route_cache_stats);
    ClassDB::bind_method(D_METHOD("find_cell_path", "start", "goal", "clearance_radius"), &RoRPathKernel::find_cell_path, DEFVAL(0.0));
    ClassDB::bind_method(D_METHOD("find_smoothed_cell_path", "start", "goal", "clearance_radius"), &RoRPathKernel::find_smoothed_cell_path, DEFVAL(0.0));
    ClassDB::bind_method(D_METHOD("finish_world_path", "origin", "destination", "goal", "smoothed", "radius"), &RoRPathKernel::finish_world_path);
    ClassDB::bind_method(D_METHOD("configure_movement_snapshot", "ids", "positions", "radii", "clearances", "priorities", "health", "solid_animals"), &RoRPathKernel::configure_movement_snapshot, DEFVAL(PackedByteArray()));
    ClassDB::bind_method(D_METHOD("configure_movement_entities", "units", "incremental"), &RoRPathKernel::configure_movement_entities, DEFVAL(true));
    ClassDB::bind_method(D_METHOD("update_movement_entities", "units"), &RoRPathKernel::update_movement_entities);
    ClassDB::bind_method(D_METHOD("apply_movement_journal", "delta", "units_by_id"), &RoRPathKernel::apply_movement_journal);
    ClassDB::bind_method(D_METHOD("collect_movement_delta", "delta", "units_by_id", "configurations"), &RoRPathKernel::collect_movement_delta);
    ClassDB::bind_method(D_METHOD("release_movement_snapshot"), &RoRPathKernel::release_movement_snapshot);
    ClassDB::bind_method(D_METHOD("share_movement_snapshot", "source"), &RoRPathKernel::share_movement_snapshot);
    ClassDB::bind_method(D_METHOD("calculate_movement", "unit_id", "target", "speed", "cohesion_scale", "delta"), &RoRPathKernel::calculate_movement);
    ClassDB::bind_method(D_METHOD("calculate_movement_from", "unit_id", "position", "target", "speed", "cohesion_scale", "delta"), &RoRPathKernel::calculate_movement_from);
    ClassDB::bind_method(D_METHOD("get_revision"), &RoRPathKernel::get_revision);
    ClassDB::bind_method(D_METHOD("get_walkability_version"), &RoRPathKernel::get_walkability_version);
    ClassDB::bind_method(D_METHOD("get_connectivity_rebuild_count"), &RoRPathKernel::get_connectivity_rebuild_count);
    ClassDB::bind_method(D_METHOD("get_last_expanded_nodes"), &RoRPathKernel::get_last_expanded_nodes);
    ClassDB::bind_method(D_METHOD("get_last_path_was_direct"), &RoRPathKernel::get_last_path_was_direct);
    ClassDB::bind_method(D_METHOD("is_configured"), &RoRPathKernel::is_configured);
    ClassDB::bind_method(D_METHOD("component_id", "cell", "clearance_radius"), &RoRPathKernel::component_id, DEFVAL(0.0));
    ClassDB::bind_method(D_METHOD("group_points_by_component", "points", "clearance_radius"), &RoRPathKernel::group_points_by_component, DEFVAL(0.0));
    ClassDB::bind_method(D_METHOD("cells_connected", "start", "goal", "clearance_radius"), &RoRPathKernel::cells_connected, DEFVAL(0.0));
}

Ref<RoRPathKernel> RoRPathKernel::create_search_context() const {
    Ref<RoRPathKernel> context;
    context.instantiate();
    context->width_ = width_;
    context->height_ = height_;
    context->revision_ = revision_;
    context->walkability_version_ = walkability_version_;
    context->configure_route_cache(route_cache_enabled_, route_cache_profile_, route_cache_reference_);
    context->walkable_ = walkable_;
    context->costs_.resize(walkable_->size());
    context->parents_.resize(walkable_->size());
    context->seen_generation_.assign(walkable_->size(), 0);
    context->components_by_radius_ = components_by_radius_;
    // Completed connectivity labels are immutable and shared by contexts.
    return context;
}

Ref<RoRPathKernel> RoRPathKernel::create_movement_context() const {
    Ref<RoRPathKernel> context;
    context.instantiate();
    context->width_ = width_;
    context->height_ = height_;
    context->revision_ = revision_;
    context->walkability_version_ = walkability_version_;
    context->configure_route_cache(route_cache_enabled_, route_cache_profile_, route_cache_reference_);
    context->walkable_ = walkable_;
    context->movement_ = movement_;
    // Movement has thread-local scratch and needs no map-sized A* arrays.
    return context;
}

PackedInt32Array RoRPathKernel::connectivity_labels(double radius) {
    PackedInt32Array packed;
    if (!is_configured()) return packed;
    const auto &labels = components(radius);
    packed.resize(static_cast<int64_t>(labels.size()));
    std::copy(labels.begin(), labels.end(), packed.ptrw());
    return packed;
}

bool RoRPathKernel::install_connectivity(const PackedInt32Array &labels, double radius) {
    if (!is_configured() || static_cast<size_t>(labels.size()) != walkable_->size()) return false;
    for (int64_t i = 0; i < labels.size(); ++i) {
        if (labels[i] < -1 || labels[i] >= labels.size()) return false;
        // Installed labels also serve as centred-footprint passability. Verify
        // that proof once during preparation before any A* edge can use them.
        if ((labels[i] >= 0) != cell_walkable_for(int32_t(i % width_), int32_t(i / width_), radius)) return false;
    }
    radius = radius <= 0.5 ? 0.0 : radius;
    uint64_t key = 0;
    std::memcpy(&key, &radius, sizeof(key));
    if (components_by_radius_.size() >= 16 && components_by_radius_.find(key) == components_by_radius_.end()) components_by_radius_.clear();
    components_by_radius_[key] = std::make_shared<const std::vector<int32_t>>(labels.ptr(), labels.ptr() + labels.size());
    return true;
}

void RoRPathKernel::configure_movement_snapshot(
        const PackedInt32Array &ids,
        const PackedVector2Array &positions,
        const PackedFloat32Array &radii,
        const PackedFloat32Array &clearances,
        const PackedInt32Array &priorities,
        const PackedFloat32Array &health,
        const PackedByteArray &solid_animals) {
    // Compatibility entry point: the packed float32 API widens into the internal
    // float64 generation. Dictionary-based gameplay paths never quantize.
    PackedFloat64Array radii64, clearances64, health64;
    radii64.resize(radii.size());
    clearances64.resize(clearances.size());
    health64.resize(health.size());
    for (int64_t i = 0; i < radii.size(); ++i) radii64[i] = double(radii[i]);
    for (int64_t i = 0; i < clearances.size(); ++i) clearances64[i] = double(clearances[i]);
    for (int64_t i = 0; i < health.size(); ++i) health64[i] = double(health[i]);
    configure_movement_snapshot_double(ids, positions, radii64, clearances64, priorities, health64, solid_animals);
}

void RoRPathKernel::configure_movement_snapshot_double(
        const PackedInt32Array &ids,
        const PackedVector2Array &positions,
        const PackedFloat64Array &radii,
        const PackedFloat64Array &clearances,
        const PackedInt32Array &priorities,
        const PackedFloat64Array &health,
        const PackedByteArray &solid_animals) {
    movement_domains_.clear();
    movement_restrictions_.clear();
    auto next = std::make_shared<MovementSnapshot>();
    const int64_t count = std::min({ids.size(), positions.size(), radii.size(), clearances.size(), priorities.size(), health.size()});
    next->ids.resize(static_cast<size_t>(count));
    next->positions.resize(static_cast<size_t>(count));
    next->radii.resize(static_cast<size_t>(count));
    next->clearances.resize(static_cast<size_t>(count));
    next->priorities.resize(static_cast<size_t>(count));
    next->health.resize(static_cast<size_t>(count));
    next->solid_animals.resize(static_cast<size_t>(count));
    next->index_by_id.clear();
    next->buckets.clear();
    next->bucket_max_radius.clear();
    next->maximum_radius = 0.0;
    next->maximum_clearance = 0.0;
    for (int64_t index = 0; index < count; ++index) {
        const size_t stored = static_cast<size_t>(index);
        next->ids[stored] = ids[index];
        next->positions[stored] = positions[index];
        next->radii[stored] = std::max(0.0, radii[index]);
        next->clearances[stored] = std::max(0.0, clearances[index]);
        next->priorities[stored] = priorities[index];
        next->health[stored] = health[index];
        next->solid_animals[stored] = index < solid_animals.size() ? solid_animals[index] : 0;
        next->index_by_id[next->ids[stored]] = static_cast<int32_t>(index);
        if (next->health[stored] <= 0.0) {
            continue;
        }
        next->maximum_radius = std::max(next->maximum_radius, next->radii[stored]);
        next->maximum_clearance = std::max(next->maximum_clearance, next->clearances[stored]);
        const int32_t bucket_x = static_cast<int32_t>(std::floor(next->positions[stored].x / 2.0));
        const int32_t bucket_y = static_cast<int32_t>(std::floor(next->positions[stored].y / 2.0));
        const int64_t key = movement_bucket_key(bucket_x, bucket_y);
        next->buckets[key].push_back(static_cast<int32_t>(index));
        next->bucket_max_radius[key] = std::max(next->bucket_max_radius[key], next->radii[stored]);
    }
    movement_ = next;
}

void RoRPathKernel::refresh_bucket_max_radius(MovementSnapshot &snapshot, int64_t key) {
    const auto bucket = snapshot.buckets.find(key);
    if (bucket == snapshot.buckets.end() || bucket->second.empty()) {
        snapshot.bucket_max_radius.erase(key);
        return;
    }
    double maximum = 0.0;
    for (const int32_t slot : bucket->second) {
        maximum = std::max(maximum, snapshot.radii[static_cast<size_t>(slot)]);
    }
    snapshot.bucket_max_radius[key] = maximum;
}

// Owner-thread extraction preserves legacy float32 packing and neighbor order.
// No live Dictionary is retained. Workers keep the previous immutable generation.
Dictionary RoRPathKernel::configure_movement_entities(const Array &units, bool incremental) {
    return configure_movement_entity_rows(units, incremental, false);
}
Dictionary RoRPathKernel::update_movement_entities(const Array &units) {
    return configure_movement_entity_rows(units, true, true);
}
// One synchronous reader of the journal's ordered delta. Canonical entities
// and the configuration roster are borrowed only for this call, never retained.
Array RoRPathKernel::collect_movement_delta(const Dictionary &delta, const Dictionary &units_by_id,
        const Dictionary &configurations) const {
    static const Variant ids_key("ids"), masks_key("masks"), full_key("full");
    static const Variant domain_key("movement_domain"), restriction_key("terrain_restriction");
    const Variant ids_value = delta.get(ids_key, Variant()), masks_value = delta.get(masks_key, Variant());
    if (ids_value.get_type() != Variant::ARRAY || masks_value.get_type() != Variant::DICTIONARY) return Array();
    const Array ids = ids_value;
    if (ids.size() > 65536) return Array();
    const Dictionary masks = masks_value;
    Array changed;
    bool rebuild = delta.get(full_key, false);
    // A formation usually has hundreds of actors and one or two movement
    // configurations. Construct the script's roster key once per combination.
    struct Configuration { Variant domain; int64_t restriction; String key; };
    std::vector<Configuration> known;
    const int64_t count = ids.size();
    for (int64_t index = 0; index < count; ++index) {
        const Variant id = ids[index];
        if (id.get_type() != Variant::INT) return Array();
        const Variant mask_value = masks.get(id, Variant());
        if (mask_value.get_type() != Variant::INT) return Array();
        const int64_t mask = mask_value;
        const Variant entity = units_by_id.get(id, Variant());
        if ((mask & 1) && (entity.get_type() != Variant::NIL || configurations.has(id))) rebuild = true;
        if (entity.get_type() == Variant::NIL || !(mask & (2 | 4 | 8 | 128))) continue;
        if (entity.get_type() != Variant::DICTIONARY) return Array();
        const Dictionary unit = entity;
        const Variant domain = unit.get(domain_key, Variant()), restriction = unit.get(restriction_key, Variant());
        if (domain.get_type() != Variant::STRING || restriction.get_type() != Variant::INT) return Array();
        changed.append(unit);
        if (rebuild) continue;
        const int64_t restriction_id = restriction;
        auto found = std::find_if(known.begin(), known.end(), [&](const Configuration &entry) {
            return entry.restriction == restriction_id && entry.domain == domain;
        });
        if (found == known.end()) {
            String key = String(domain) + ":" + String::num_int64(restriction_id);
            if (known.size() >= 32) known.clear();
            known.push_back({domain, restriction_id, key});
            found = std::prev(known.end());
        }
        if (configurations.get(id, Variant()) != found->key) rebuild = true;
    }
    Array result;
    result.append(changed); result.append(rebuild);
    return result;
}
// Consume changed IDs once. Resolve the slot, check its terrain configuration
// and choose the changed physical fields before touching a shared generation.
// Empty output asks the owner to rebuild on a spawn, death or new configuration.
Dictionary RoRPathKernel::apply_movement_journal(const Dictionary &delta, const Dictionary &units_by_id) {
    if (bool(delta.get(ROR_FIELD("full"), true)) || movement_domains_.size() != movement_->ids.size() ||
            movement_restrictions_.size() != movement_->ids.size()) return {};
    const Variant data = delta.get(ROR_FIELD("ids"), Variant()), changes = delta.get(ROR_FIELD("masks"), Variant());
    if (data.get_type() != Variant::ARRAY || changes.get_type() != Variant::DICTIONARY) return {};
    const Array ids = data;
    const Dictionary masks = changes;
    const int64_t count = ids.size();
    if (count > 65536) return {};
    std::vector<MovementEntityChange> updates;
    updates.reserve(size_t(count));
    for (int64_t index = 0; index < count; ++index) {
        const Variant &id = ids[index];
        if (id.get_type() != Variant::INT) return {};
        const int64_t mask = masks.get(id, 0);
        // Motion/priority can change during an activity transition. Hit
        // points and animal/ownership policy have COMBAT or OWNERSHIP.
        if (!(mask & (1 | 2 | 4 | 8 | 128))) continue;
        const auto existing = movement_->index_by_id.find(int32_t(int64_t(id)));
        const Variant value = units_by_id.get(id, Variant());
        if ((mask & 1) && (existing != movement_->index_by_id.end() || value.get_type() != Variant::NIL)) return {};
        if (value.get_type() == Variant::NIL) continue;
        if (value.get_type() != Variant::DICTIONARY || existing == movement_->index_by_id.end()) return {};
        const size_t slot = size_t(existing->second);
        const Dictionary entity = value;
        const bool geometry = (mask & 2) != 0;
        if (geometry && (movement_domains_[slot] != String(entity[ROR_FIELD("movement_domain")]) ||
                movement_restrictions_[slot] != int64_t(entity[ROR_FIELD("terrain_restriction")]))) return {};
        updates.push_back({entity, slot, (mask & (2 | 4)) != 0, (mask & (8 | 128)) != 0});
    }
    return apply_movement_entities(updates, int64_t(updates.size()));
}
void RoRPathKernel::release_movement_snapshot() {
    static const auto empty = std::make_shared<const MovementSnapshot>();
    movement_ = empty;
    movement_domains_.clear();
    movement_restrictions_.clear();
}
Dictionary RoRPathKernel::configure_movement_entity_rows(const Array &units, bool incremental, bool delta) {
    static const Variant k_id("id"), k_pos("pos"), k_footprint_radius("footprint_radius");
    static const Variant k_minimum_clearance("minimum_clearance"), k_push_priority("push_priority"), k_hp("hp");
    static const Variant k_behavior_tags("behavior_tags"), k_kind("kind"), k_solid_animal("solid_animal"), k_team("team");
    const int64_t count = units.size();
    bool stable = delta || (incremental && count <= 65536 && movement_->ids.size() == static_cast<size_t>(count));
    for (int64_t i = 0; !delta && stable && i < count; ++i) {
        const Dictionary unit = units[i];
        stable = movement_->ids[static_cast<size_t>(i)] == static_cast<int32_t>(int64_t(unit[k_id]));
    }
    Dictionary stats;
    stats[ROR_FIELD("checked")] = count;
    stats[ROR_FIELD("updated")] = 0;
    stats[ROR_FIELD("bucket_updates")] = 0;
    stats[ROR_FIELD("generation_copies")] = 0;
    stats[ROR_FIELD("full_rebuilds")] = stable ? 0 : 1;
    if (!stable) {
        PackedInt32Array ids, priorities;
        PackedVector2Array positions;
        PackedFloat64Array radii, clearances, health;
        PackedByteArray solid;
        std::vector<String> domains;
        domains.resize(size_t(count));
        std::vector<int64_t> restrictions(size_t(count), -1);
        ids.resize(count); positions.resize(count); radii.resize(count);
        clearances.resize(count); priorities.resize(count); health.resize(count); solid.resize(count);
        for (int64_t i = 0; i < count; ++i) {
            const Dictionary unit = units[i];
            domains[i] = unit.get(ROR_FIELD("movement_domain"), String());
            restrictions[i] = unit.get(ROR_FIELD("terrain_restriction"), -1);
            ids[i] = int64_t(unit[k_id]); positions[i] = unit[k_pos];
            radii[i] = double(unit[k_footprint_radius]); clearances[i] = double(unit[k_minimum_clearance]);
            priorities[i] = int64_t(unit[k_push_priority]); health[i] = double(unit[k_hp]);
            if (unit.has(k_solid_animal)) { solid[i] = bool(unit[k_solid_animal]); continue; }
            const Array tags = unit.get(k_behavior_tags, Array());
            const String kind = unit.get(k_kind, String());
            solid[i] =
                tags.has(ROR_FIELD("predator")) || tags.has(ROR_FIELD("huntable")) ||
                ((kind == "gazelle" || kind == "elephant" || kind == "lion" || kind == "alligator" || kind == "crocodile") && int64_t(unit.get(k_team, 0)) == 0);
        }
        configure_movement_snapshot_double(ids, positions, radii, clearances, priorities, health, solid);
        movement_domains_.swap(domains);
        movement_restrictions_.swap(restrictions);
        stats[ROR_FIELD("updated")] = count; stats[ROR_FIELD("bucket_updates")] = count;
        return stats;
    }
    std::vector<MovementEntityChange> changes;
    changes.reserve(size_t(count));
    for (int64_t i = 0; i < count; ++i) {
        const Dictionary unit = units[i];
        size_t slot = size_t(i);
        if (delta) {
            const auto found = movement_->index_by_id.find(int32_t(int64_t(unit[k_id])));
            if (found == movement_->index_by_id.end()) continue;
            slot = size_t(found->second);
        }
        changes.push_back({unit, slot, true, true});
    }
    // A public caller may replace/reconfigure individual units directly.
    // A later journal update without its authoritative roster must rebuild.
    movement_domains_.clear();
    movement_restrictions_.clear();
    return apply_movement_entities(changes, count);
}

Dictionary RoRPathKernel::apply_movement_entities(const std::vector<MovementEntityChange> &changes, int64_t checked) {
    std::shared_ptr<MovementSnapshot> next;
    int64_t updated = 0, bucket_updates = 0;
    bool maxima_dirty = false, copied_generation = false;
    for (const MovementEntityChange &change : changes) {
        const Dictionary &unit = change.entity;
        const size_t slot = change.slot;
        const Vector2 position = change.geometry ? Vector2(unit[ROR_FIELD("pos")]) : movement_->positions[slot];
        const double radius = change.geometry ? std::max(0.0, double(unit[ROR_FIELD("footprint_radius")])) : movement_->radii[slot];
        const double clearance = change.geometry ? std::max(0.0, double(unit[ROR_FIELD("minimum_clearance")])) : movement_->clearances[slot];
        const int32_t priority = change.geometry ? int32_t(int64_t(unit[ROR_FIELD("push_priority")])) : movement_->priorities[slot];
        const double health = change.health ? double(unit[ROR_FIELD("hp")]) : movement_->health[slot];
        uint8_t solid = movement_->solid_animals[slot];
        if (change.health) {
            const Variant explicit_solid = unit.get(ROR_FIELD("solid_animal"), Variant());
            if (explicit_solid.get_type() != Variant::NIL) solid = bool(explicit_solid);
            else {
                const Array tags = unit.get(ROR_FIELD("behavior_tags"), Array());
                const String kind = unit.get(ROR_FIELD("kind"), String());
                solid = tags.has(ROR_FIELD("predator")) || tags.has(ROR_FIELD("huntable")) ||
                    ((kind == "gazelle" || kind == "elephant" || kind == "lion" || kind == "alligator" || kind == "crocodile") && int64_t(unit.get(ROR_FIELD("team"), 0)) == 0);
            }
        }
        if (movement_->positions[slot] == position && movement_->radii[slot] == radius &&
            movement_->clearances[slot] == clearance && movement_->priorities[slot] == priority &&
            movement_->health[slot] == health && movement_->solid_animals[slot] == solid) continue;
        if (!next) {
            copied_generation = movement_.use_count() > 1;
            next = copied_generation ? std::make_shared<MovementSnapshot>(*movement_) : std::const_pointer_cast<MovementSnapshot>(movement_);
        }
        ++updated;
        const bool old_alive = movement_->health[slot] > 0.0, alive = health > 0.0;
        const int64_t old_key = movement_bucket_key(static_cast<int32_t>(std::floor(movement_->positions[slot].x / 2.0)), static_cast<int32_t>(std::floor(movement_->positions[slot].y / 2.0)));
        const int64_t key = movement_bucket_key(static_cast<int32_t>(std::floor(position.x / 2.0)), static_cast<int32_t>(std::floor(position.y / 2.0)));
        if (old_alive != alive || (alive && old_key != key)) {
            if (old_alive) {
                auto &bucket = next->buckets[old_key];
                bucket.erase(std::remove(bucket.begin(), bucket.end(), static_cast<int32_t>(slot)), bucket.end());
                if (bucket.empty()) next->buckets.erase(old_key);
                refresh_bucket_max_radius(*next, old_key);
            }
            if (alive) {
                auto &bucket = next->buckets[key];
                // Original configure emits slot order; retain its floating-point sum order.
                bucket.insert(std::lower_bound(bucket.begin(), bucket.end(), static_cast<int32_t>(slot)), static_cast<int32_t>(slot));
                refresh_bucket_max_radius(*next, key);
            }
            ++bucket_updates;
        } else if (alive && radius != movement_->radii[slot]) {
            refresh_bucket_max_radius(*next, key);
        }
        maxima_dirty = maxima_dirty || old_alive != alive || radius != movement_->radii[slot] || clearance != movement_->clearances[slot];
        next->positions[slot] = position; next->radii[slot] = radius; next->clearances[slot] = clearance;
        next->priorities[slot] = priority; next->health[slot] = health; next->solid_animals[slot] = solid;
    }
    Dictionary stats;
    stats[ROR_FIELD("checked")] = checked;
    stats[ROR_FIELD("full_rebuilds")] = 0;
    stats[ROR_FIELD("generation_copies")] = copied_generation ? 1 : 0;
    if (next) {
        if (maxima_dirty) {
            next->maximum_radius = 0.0; next->maximum_clearance = 0.0;
            for (size_t i = 0; i < next->ids.size(); ++i) if (next->health[i] > 0.0) {
                next->maximum_radius = std::max(next->maximum_radius, next->radii[i]);
                next->maximum_clearance = std::max(next->maximum_clearance, next->clearances[i]);
            }
        }
        movement_ = next;
    }
    stats[ROR_FIELD("updated")] = updated; stats[ROR_FIELD("bucket_updates")] = bucket_updates;
    return stats;
}

void RoRPathKernel::share_movement_snapshot(const Ref<RoRPathKernel> &source) {
    if (source.is_valid() && source.ptr() != this) {
        movement_ = source->movement_;
        movement_domains_.clear();
        movement_restrictions_.clear();
    }
}

Vector4 RoRPathKernel::calculate_movement(int32_t unit_id, const Vector2 &target, double speed, double cohesion_scale, double delta) const {
    return movement_at(unit_id, nullptr, target, speed, cohesion_scale, delta);
}

Vector4 RoRPathKernel::calculate_movement_from(int32_t unit_id, const Vector2 &position, const Vector2 &target, double speed, double cohesion_scale, double delta) const {
    return movement_at(unit_id, &position, target, speed, cohesion_scale, delta);
}

Vector4 RoRPathKernel::movement_at(int32_t unit_id, const Vector2 *origin, const Vector2 &target, double speed, double cohesion_scale, double delta) const {
    // One scratch vector per executing thread. Private movement contexts
    // retain immutable generations while the owner updates its own snapshot.
    thread_local std::vector<int32_t> movement_candidates_;
    const auto own_entry = movement_->index_by_id.find(unit_id);
    if (own_entry == movement_->index_by_id.end() || !is_configured()) {
        return Vector4(0.0, 0.0, -1.0, 0.0);
    }
    const int32_t own_index = own_entry->second;
    const Vector2 position = origin ? *origin : movement_->positions[static_cast<size_t>(own_index)];
    const Vector2 difference = target - position;
    const double resolved_speed = std::max(0.0, speed * cohesion_scale);
    const Vector2 desired = difference.length_squared() > 0.000001 ? difference.normalized() * resolved_speed : Vector2();
    const bool has_desired = desired.length_squared() > 0.0;
    const Vector2 desired_normalized = has_desired ? desired.normalized() : Vector2();
    const Vector2 lateral_normalized = has_desired ? Vector2(-desired.y, desired.x).normalized() : Vector2();
    const double own_radius = movement_->radii[static_cast<size_t>(own_index)];
    const double own_clearance = movement_->clearances[static_cast<size_t>(own_index)];
    const int32_t own_priority = movement_->priorities[static_cast<size_t>(own_index)];
    const double query_radius = 1.6 * own_radius + 0.6 * movement_->maximum_radius + 1.6 * movement_->maximum_clearance;
    const double bucket_radius = query_radius + movement_->maximum_radius;
    const int32_t minimum_x = static_cast<int32_t>(std::floor((position.x - bucket_radius) / 2.0));
    const int32_t maximum_x = static_cast<int32_t>(std::floor((position.x + bucket_radius) / 2.0));
    const int32_t minimum_y = static_cast<int32_t>(std::floor((position.y - bucket_radius) / 2.0));
    const int32_t maximum_y = static_cast<int32_t>(std::floor((position.y + bucket_radius) / 2.0));
    movement_candidates_.clear();
    for (int32_t y = minimum_y; y <= maximum_y; ++y) {
        for (int32_t x = minimum_x; x <= maximum_x; ++x) {
            const int64_t key = movement_bucket_key(x, y);
            const auto bucket = movement_->buckets.find(key);
            if (bucket == movement_->buckets.end()) {
                continue;
            }
            // Per-bucket radius bound: a distant bucket of small bodies cannot
            // reach this unit even though the global maximum widens the scan.
            const auto bound = movement_->bucket_max_radius.find(key);
            const double bucket_maximum = bound != movement_->bucket_max_radius.end() ? bound->second : movement_->maximum_radius;
            const double nearest_x = std::clamp(static_cast<double>(position.x), 2.0 * x, 2.0 * x + 2.0);
            const double nearest_y = std::clamp(static_cast<double>(position.y), 2.0 * y, 2.0 * y + 2.0);
            const double gap_x = static_cast<double>(position.x) - nearest_x;
            const double gap_y = static_cast<double>(position.y) - nearest_y;
            const double bucket_reach = query_radius + bucket_maximum;
            if (gap_x * gap_x + gap_y * gap_y > bucket_reach * bucket_reach) {
                continue;
            }
            for (const int32_t candidate_index : bucket->second) {
                if (candidate_index == own_index) {
                    continue;
                }
                const double allowed_distance = query_radius + movement_->radii[static_cast<size_t>(candidate_index)];
                if (position.distance_squared_to(movement_->positions[static_cast<size_t>(candidate_index)]) <= allowed_distance * allowed_distance) {
                    movement_candidates_.push_back(candidate_index);
                }
            }
        }
    }
    std::sort(movement_candidates_.begin(), movement_candidates_.end(), [this](int32_t left, int32_t right) {
        return movement_->ids[static_cast<size_t>(left)] < movement_->ids[static_cast<size_t>(right)];
    });

    Vector2 avoidance;
    for (const int32_t candidate_index : movement_candidates_) {
        const size_t candidate = static_cast<size_t>(candidate_index);
        if (movement_->health[candidate] <= 0.0) {
            continue;
        }
        Vector2 gap = position - movement_->positions[candidate];
        double distance = gap.length();
        const double safe_distance = own_radius + movement_->radii[candidate] + std::max(own_clearance, static_cast<double>(movement_->clearances[candidate]));
        if (distance <= 0.0001) {
            const double sign_value = unit_id < movement_->ids[candidate] ? -1.0 : 1.0;
            gap = Vector2(0.0, sign_value);
            distance = 0.0001;
        }
        if (distance < safe_distance * 1.6) {
            const double strength = std::clamp((safe_distance * 1.6 - distance) / (safe_distance * 1.6), 0.0, 1.0);
            const Vector2 gap_normalized = gap.normalized();
            const int32_t other_priority = movement_->priorities[candidate];
            const double displacement_share = own_priority == other_priority ? 0.5 : (own_priority < other_priority ? 0.75 : 0.25);
            avoidance += gap_normalized * resolved_speed * strength * displacement_share;
            const Vector2 to_other = -gap_normalized;
            if (has_desired && desired_normalized.dot(to_other) > 0.55) {
                avoidance += lateral_normalized * resolved_speed * strength * 0.55;
            }
        }
    }

    Vector2 velocity = desired + avoidance;
    if (velocity.length() > resolved_speed && resolved_speed > 0.0) {
        velocity = velocity.normalized() * resolved_speed;
    }
    int32_t state = 0;
    if (!position_walkable(position + velocity * delta, own_radius)) {
        state = 1;
        velocity = walkable_alternative(unit_id, desired, position, resolved_speed, delta, own_radius);
        if (velocity == Vector2()) {
            state = 2;
        }
    }
    const Vector2 pre_collision_velocity = velocity;
    const auto crosses = [](const Vector2 &gap, const Vector2 &step, double radius) {
        const double length = step.length_squared();
        if (length <= 0.000001) return false;
        if (gap.length_squared() < radius * radius) return gap.dot(step) < -0.000001;
        const double fraction = std::clamp(-static_cast<double>(gap.dot(step)) / length, 0.0, 1.0);
        return (gap + step * fraction).length_squared() < radius * radius - 0.000001;
    };
    for (const int32_t candidate_index : movement_candidates_) {
        const size_t candidate = static_cast<size_t>(candidate_index);
        if (movement_->health[candidate] <= 0.0) continue;
        const Vector2 gap = position - movement_->positions[candidate];
        const double radius = own_radius + movement_->radii[candidate] + 0.03;
        if (!crosses(gap, velocity * delta, radius)) continue;
        const Vector2 normal = gap.normalized();
        velocity -= normal * std::min(0.0, static_cast<double>(velocity.dot(normal)));
        if (crosses(gap, velocity * delta, radius)) velocity = Vector2();
    }
    if (!velocity.is_equal_approx(pre_collision_velocity)) {
        for (const int32_t candidate_index : movement_candidates_) {
            const size_t candidate = static_cast<size_t>(candidate_index);
            if (movement_->health[candidate] <= 0.0) continue;
            if (crosses(position - movement_->positions[candidate], velocity * delta, own_radius + movement_->radii[candidate] + 0.03)) velocity = Vector2();
        }
        // A tangent chosen to avoid a body still obeys the physical terrain mask.
        if (!position_walkable(position + velocity * delta, own_radius)) velocity = Vector2();
    }
    return Vector4(velocity.x, velocity.y, static_cast<double>(state), static_cast<double>(movement_candidates_.size()));
}

bool RoRPathKernel::update_walkable(int64_t revision, const PackedInt32Array &indices, const PackedByteArray &values) {
    if (!is_configured() || revision < revision_ || indices.size() != values.size()) return false;
    bool differs = false;
    // Validate the entire patch before changing the authoritative mask.
    for (int64_t i = 0; i < indices.size(); ++i) {
        if (indices[i] < 0 || static_cast<size_t>(indices[i]) >= walkable_->size()) return false;
        differs = differs || (*walkable_)[indices[i]] != (values[i] != 0);
    }
    if (!differs) { revision_ = revision; return true; }
    if (!walkable_.unique()) walkable_ = std::make_shared<std::vector<uint8_t>>(*walkable_);
    std::vector<int32_t> changed;
    bool only_opening = true;
    changed.reserve(static_cast<size_t>(indices.size()));
    for (int64_t i = 0; i < indices.size(); ++i) {
        const uint8_t value = values[i] != 0;
        if ((*walkable_)[indices[i]] != value) {
            changed.push_back(indices[i]);
            if (!value) only_opening = false;
        }
        (*walkable_)[indices[i]] = value;
    }
    for (auto it = components_by_radius_.begin(); it != components_by_radius_.end();) {
        double radius = 0.0;
        std::memcpy(&radius, &it->first, sizeof(radius));
        if (only_opening ? patch_open_components(radius, changed, it->second) : patch_components(radius, changed, it->second)) ++it;
        else it = components_by_radius_.erase(it);
    }
    ++walkability_version_;
    invalidate_raw_routes(changed);
    revision_ = revision;
    return true;
}

// Keep a component only when a bounded local flood proves that its surviving
// cells remain connected and that no two old components have been joined.
// The unchanged outer ring contains every connection to the rest of the map.
bool RoRPathKernel::patch_open_components(double radius, const std::vector<int32_t> &changed,
        std::shared_ptr<const std::vector<int32_t>> &labels) const {
    if (!std::isfinite(radius) || radius > std::max(width_, height_)) return false;
    const int margin = int(std::ceil(std::max(0.0, radius))) + 2;
    std::unordered_set<int32_t> candidates, added;
    for (const int32_t index : changed) {
        const int x = index % width_, y = index / width_;
        for (int dy = -margin; dy <= margin; ++dy) for (int dx = -margin; dx <= margin; ++dx) {
            if (contains(x + dx, y + dy)) candidates.insert((y + dy) * width_ + x + dx);
        }
        if (candidates.size() > 16384) return false;
    }
    for (const int32_t index : candidates) {
        if ((*labels)[index] < 0 && cell_walkable_for(index % width_, index / width_, radius)) added.insert(index);
    }
    if (added.empty()) return true;
    std::unordered_map<int32_t, int32_t> parents;
    auto root_for = [&parents](int32_t value) {
        parents.emplace(value, value);
        int32_t root = value;
        while (parents[root] != root) root = parents[root];
        while (parents[value] != value) { const int32_t next = parents[value]; parents[value] = root; value = next; }
        return root;
    };
    for (const int32_t index : added) {
        root_for(index);
        const int x = index % width_, y = index / width_;
        for (const auto &direction : DIRECTIONS) {
            const int nx = x + direction[0], ny = y + direction[1];
            if (!contains(nx, ny)) continue;
            const int32_t next = ny * width_ + nx, old = (*labels)[next];
            if ((old < 0 && !added.count(next)) || !can_step(index, next, radius)) continue;
            const int32_t first = root_for(index), second = root_for(old >= 0 ? old : next);
            parents[std::max(first, second)] = std::min(first, second);
        }
    }
    // Openings can merge regions but cannot split them. Relabeling their old
    // IDs is a linear integer pass, without repeating a full map flood.
    auto patched = std::make_shared<std::vector<int32_t>>(*labels);
    bool merged = false;
    for (const auto &item : parents) if (!added.count(item.first) && root_for(item.first) != item.first) { merged = true; break; }
    if (merged) for (int32_t &label : *patched) {
        if (label >= 0 && parents.count(label)) label = root_for(label);
    }
    for (const int32_t index : added) (*patched)[index] = root_for(index);
    labels = std::move(patched);
    return true;
}

bool RoRPathKernel::patch_components(double radius, const std::vector<int32_t> &changed,
        std::shared_ptr<const std::vector<int32_t>> &labels) const {
    if (changed.size() < 2 || changed.size() > 512 || !std::isfinite(radius) || radius > std::max(width_, height_)) return patch_component_region(radius, changed, labels);
    // Distant tree/building edits must not invalidate the entire map merely
    // because their joint bounding rectangle is large. Overlapping expanded
    // neighborhoods are checked together; independent regions keep the same
    // conservative split/merge proof as the single-region implementation.
    const int distance = (int(std::ceil(std::max(0.0, radius))) + 2) * 2 + 1;
    std::unordered_set<int32_t> remaining(changed.begin(), changed.end());
    std::vector<std::vector<int32_t>> regions;
    for (const int32_t root : changed) {
        if (!remaining.erase(root)) continue;
        regions.push_back({root});
        if (regions.size() > 16) return false;
        auto &region = regions.back();
        for (size_t cursor = 0; cursor < region.size(); ++cursor) {
            const int x = region[cursor] % width_, y = region[cursor] / width_;
            for (int dy = -distance; dy <= distance; ++dy) {
                for (int dx = -distance; dx <= distance; ++dx) {
                    if (!contains(x + dx, y + dy)) continue;
                    const int32_t next = (y + dy) * width_ + x + dx;
                    if (remaining.erase(next)) region.push_back(next);
                }
            }
        }
    }
    for (const auto &region : regions) if (!patch_component_region(radius, region, labels)) return false;
    return true;
}

bool RoRPathKernel::patch_component_region(double radius, const std::vector<int32_t> &changed,
        std::shared_ptr<const std::vector<int32_t>> &labels) const {
    if (changed.empty()) return true;
    if (!std::isfinite(radius) || radius > std::max(width_, height_)) return false;
    const int32_t margin = static_cast<int32_t>(std::ceil(std::max(0.0, radius))) + 2;
    int32_t min_x = width_ - 1, min_y = height_ - 1, max_x = 0, max_y = 0;
    for (const int32_t index : changed) {
        min_x = std::min(min_x, index % width_);
        max_x = std::max(max_x, index % width_);
        min_y = std::min(min_y, index / width_);
        max_y = std::max(max_y, index / width_);
    }
    min_x = std::max(0, min_x - margin);
    min_y = std::max(0, min_y - margin);
    max_x = std::min(width_ - 1, max_x + margin);
    max_y = std::min(height_ - 1, max_y + margin);
    const int32_t local_width = max_x - min_x + 1, local_height = max_y - min_y + 1;
    const int64_t area = static_cast<int64_t>(local_width) * local_height;
    if (area > 4096) return false;
    std::vector<uint8_t> passable(static_cast<size_t>(area), 0);
    std::vector<int32_t> groups(static_cast<size_t>(area), -1);
    for (int32_t local = 0; local < area; ++local) {
        passable[local] = cell_walkable_for(min_x + local % local_width, min_y + local / local_width, radius);
    }
    std::vector<int32_t> group_labels;
    std::unordered_map<int32_t, int32_t> group_by_old_label;
    std::unordered_set<int32_t> checked_roots;
    std::vector<int32_t> queue;
    for (int32_t root = 0; root < area; ++root) {
        if (!passable[root] || groups[root] >= 0) continue;
        const int32_t group = static_cast<int32_t>(group_labels.size());
        int32_t old_label = -1;
        queue.clear();
        queue.push_back(root);
        groups[root] = group;
        for (size_t cursor = 0; cursor < queue.size(); ++cursor) {
            const int32_t local = queue[cursor], x = local % local_width, y = local / local_width;
            const int32_t previous = (*labels)[(min_y + y) * width_ + min_x + x];
            if (previous >= 0) {
                // Keep root IDs attached to surviving walkable cells. An old
                // blocked root must never alias a newly opened isolated cell.
                if (checked_roots.insert(previous).second && !cell_walkable_for(previous % width_, previous / width_, radius)) return false;
                if (old_label >= 0 && old_label != previous) return false; // Possible merge.
                old_label = previous;
            }
            for (const auto &d : DIRECTIONS) {
                const int32_t nx = x + d[0], ny = y + d[1];
                if (nx < 0 || ny < 0 || nx >= local_width || ny >= local_height) continue;
                const int32_t next = ny * local_width + nx;
                if (!passable[next] || groups[next] >= 0) continue;
                if (d[0] && d[1] && (!passable[y * local_width + nx] || !passable[ny * local_width + x])) continue;
                groups[next] = group;
                queue.push_back(next);
            }
        }
        if (old_label < 0) return false; // A new isolated component needs a full relabel.
        if (!group_by_old_label.emplace(old_label, group).second) return false; // Possible split.
        group_labels.push_back(old_label);
    }
    // Search contexts retain their immutable old generation.
    auto patched = std::make_shared<std::vector<int32_t>>(*labels);
    for (int32_t local = 0; local < area; ++local) {
        (*patched)[(min_y + local / local_width) * width_ + min_x + local % local_width] =
            groups[local] < 0 ? -1 : group_labels[groups[local]];
    }
    labels = std::move(patched);
    return true;
}

void RoRPathKernel::configure(int32_t width, int32_t height, int64_t revision, const PackedByteArray &walkable) {
    ++walkability_version_;
    clear_raw_routes();
    width_ = std::max<int32_t>(0, width);
    height_ = std::max<int32_t>(0, height);
    revision_ = revision;
    last_expanded_nodes_ = 0;
    search_generation_ = 0;
    components_by_radius_.clear();
    const int64_t expected_size = static_cast<int64_t>(width_) * static_cast<int64_t>(height_);
    walkable_ = std::make_shared<std::vector<uint8_t>>(static_cast<size_t>(expected_size), 0);
    const int64_t copy_size = std::min<int64_t>(expected_size, walkable.size());
    for (int64_t index = 0; index < copy_size; ++index) {
        (*walkable_)[static_cast<size_t>(index)] = walkable[index] == 0 ? 0 : 1;
    }
    costs_.resize(static_cast<size_t>(expected_size));
    parents_.resize(static_cast<size_t>(expected_size));
    seen_generation_.assign(static_cast<size_t>(expected_size), 0);
    frontier_.clear();
}

// Connectivity uses precisely the same radius and corner rules as A*. Unknown
// terrain remains optimistic because this kernel only receives observer masks.
const std::vector<int32_t> &RoRPathKernel::components(double radius) {
    radius = radius <= 0.5 ? 0.0 : radius;
    uint64_t key = 0;
    std::memcpy(&key, &radius, sizeof(key));
    auto found = components_by_radius_.find(key);
    if (found != components_by_radius_.end()) return *found->second;
    ++connectivity_rebuild_count_;
    if (components_by_radius_.size() >= 16) components_by_radius_.clear();
    std::vector<int32_t> labels(walkable_->size(), -1);
    std::vector<uint8_t> passable;
    if (radius <= 0.5) passable = *walkable_;
    else {
        passable.resize(walkable_->size(), 0);
        for (int32_t i = 0; i < static_cast<int32_t>(labels.size()); ++i)
            passable[i] = cell_walkable_for(i % width_, i / width_, radius);
    }
    // Every legal diagonal has both orthogonal neighbors, so it adds no new
    // connectivity beyond these four edges. Partitions and row-major root IDs
    // remain identical; a full rebuild needs half as many neighbor visits.
    static constexpr int CARDINAL_DIRECTIONS[4][2] = {{0,-1},{-1,0},{1,0},{0,1}};
    std::vector<int32_t> queue;
    for (int32_t root = 0; root < static_cast<int32_t>(labels.size()); ++root) {
        if (!passable[root] || labels[root] >= 0) continue;
        queue.clear();
        queue.push_back(root);
        labels[root] = root;
        for (size_t cursor = 0; cursor < queue.size(); ++cursor) {
            const int32_t current = queue[cursor], x = current % width_, y = current / width_;
            for (const auto &d : CARDINAL_DIRECTIONS) {
                const int32_t nx = x + d[0], ny = y + d[1];
                if (!contains(nx, ny)) continue;
                const int32_t next = ny * width_ + nx;
                if (!passable[next] || labels[next] >= 0) continue;
                labels[next] = root;
                queue.push_back(next);
            }
        }
    }
    return *components_by_radius_.emplace(key, std::make_shared<const std::vector<int32_t>>(std::move(labels))).first->second;
}

int32_t RoRPathKernel::component_id(const Vector2i &cell, double radius) {
    if (!is_configured() || !contains(cell.x, cell.y)) return -1;
    return components(radius)[cell.y * width_ + cell.x];
}

// Same labels, bounds and point conversion as individual component_id calls.
// Input order is retained in each region; no map-sized label copy is published.
Dictionary RoRPathKernel::group_points_by_component(const TypedArray<Vector2> &points, double radius) {
    Dictionary result;
    if (!is_configured() || points.is_empty()) return result;
    const auto &labels = components(radius);
    for (int64_t i = 0; i < points.size(); ++i) {
        const Vector2 point = points[i];
        const Vector2i cell(point);
        if (!contains(cell.x, cell.y)) continue;
        const int32_t region = labels[cell.y * width_ + cell.x];
        if (region < 0) continue;
        TypedArray<Vector2> bucket;
        if (result.has(region)) bucket = Array(result[region]);
        bucket.push_back(point);
        result[region] = bucket;
    }
    return result;
}

bool RoRPathKernel::cells_connected(const Vector2i &start, const Vector2i &goal, double radius) {
    if (!is_configured() || !contains(start.x, start.y) || !contains(goal.x, goal.y)) return false;
    double normalized_radius = radius <= 0.5 ? 0.0 : radius;
    uint64_t key = 0;
    std::memcpy(&key, &normalized_radius, sizeof(key));
    if (components_by_radius_.find(key) == components_by_radius_.end() &&
            direct_path(start.y * width_ + start.x, goal.y * width_ + goal.x, radius)) return true;
    const auto &labels = components(radius);
    const int32_t target = labels[goal.y * width_ + goal.x];
    if (target < 0) return false;
    const int32_t origin = labels[start.y * width_ + start.x];
    if (origin >= 0) return origin == target;
    // A newly occupied start can still escape, as permitted by can_step.
    for (const auto &d : DIRECTIONS) {
        const int32_t x = start.x + d[0], y = start.y + d[1];
        if (contains(x, y) && labels[y * width_ + x] == target &&
                can_step(start.y * width_ + start.x, y * width_ + x, radius)) return true;
    }
    return false;
}

void RoRPathKernel::clear_raw_routes() {
    if (route_cache_profile_ && !raw_routes_.empty()) ++route_invalidations_;
    raw_routes_.clear();
    raw_route_bounds_.clear();
    raw_route_fifo_.clear();
    raw_route_bytes_ = 0;
    cached_search_version_ = -1;
    cached_search_path_ = PackedInt32Array();
    cached_search_bounds_valid_ = false;
}

Rect2i RoRPathKernel::route_bounds(const PackedInt32Array &path, double radius) {
    // Same margin convention as the script geometry journal: ceil(radius) + 1.
    const int32_t margin = static_cast<int32_t>(std::ceil(std::max(0.0, radius))) + 1;
    Rect2i bounds;
    bool first = true;
    for (int64_t i = 0; i + 1 < path.size(); i += 2) {
        const Vector2i cell(path[i], path[i + 1]);
        if (first) { bounds = Rect2i(cell, Vector2i(1, 1)); first = false; }
        else bounds = bounds.expand(cell);
    }
    if (first) return Rect2i();
    bounds.position -= Vector2i(margin, margin);
    bounds.size += Vector2i(2 * margin, 2 * margin);
    return bounds;
}

void RoRPathKernel::invalidate_raw_routes(const std::vector<int32_t> &changed) {
    if (changed.empty()) return;
    // Localized edits keep unrelated warm routes, mirroring the script cache's
    // bounds invalidation. Small patches test exact cells; large exploration
    // batches use the conservative union rect.
    Rect2i union_rect;
    bool first = true;
    for (const int32_t index : changed) {
        const Vector2i cell(index % width_, index / width_);
        if (first) { union_rect = Rect2i(cell, Vector2i(1, 1)); first = false; }
        else union_rect = union_rect.expand(cell);
    }
    const bool exact = changed.size() <= 256;
    const auto intersects_change = [&](const Rect2i &bounds) {
        if (exact) {
            for (const int32_t index : changed) {
                if (bounds.has_point(Vector2i(index % width_, index / width_))) return true;
            }
            return false;
        }
        return bounds.intersects(union_rect);
    };
    for (auto it = raw_routes_.begin(); it != raw_routes_.end();) {
        const auto bounds_it = raw_route_bounds_.find(it->first);
        const bool hit = bounds_it == raw_route_bounds_.end() || intersects_change(bounds_it->second);
        if (hit) {
            raw_route_bytes_ -= it->second.size() * int64_t(sizeof(int32_t));
            raw_route_fifo_.erase(std::remove(raw_route_fifo_.begin(), raw_route_fifo_.end(), it->first), raw_route_fifo_.end());
            raw_route_bounds_.erase(it->first);
            it = raw_routes_.erase(it);
            if (route_cache_profile_) ++route_invalidations_;
        } else {
            ++it;
        }
    }
    if (cached_search_bounds_valid_) {
        if (intersects_change(cached_search_bounds_)) {
            cached_search_version_ = -1;
            cached_search_path_ = PackedInt32Array();
            cached_search_bounds_valid_ = false;
        } else {
            // The route provably avoids the edit; keep it warm across the bump.
            cached_search_version_ = walkability_version_;
        }
    }
}

void RoRPathKernel::configure_route_cache(bool enabled, bool profile, bool reference) {
    if (route_cache_enabled_ != enabled) clear_raw_routes();
    route_cache_enabled_ = enabled;
    route_cache_profile_ = profile;
    route_cache_reference_ = reference;
}

Dictionary RoRPathKernel::route_cache_stats() const {
    Dictionary out;
    out[ROR_FIELD("enabled")] = route_cache_enabled_;
    out[ROR_FIELD("calls")] = raw_calls_; out[ROR_FIELD("single_hits")] = single_hits_; out[ROR_FIELD("multi_hits")] = route_hits_;
    out[ROR_FIELD("searches")] = raw_searches_; out[ROR_FIELD("expanded")] = raw_expanded_; out[ROR_FIELD("search_us")] = raw_search_us_;
    out[ROR_FIELD("hit_us")] = route_hit_us_; out[ROR_FIELD("evictions")] = route_evictions_; out[ROR_FIELD("invalidations")] = route_invalidations_;
    out[ROR_FIELD("entries")] = int64_t(raw_routes_.size()); out[ROR_FIELD("bytes")] = raw_route_bytes_;
    out[ROR_FIELD("peak_entries")] = route_peak_entries_; out[ROR_FIELD("peak_bytes")] = route_peak_bytes_;
    out[ROR_FIELD("reference_checks")] = route_reference_checks_; out[ROR_FIELD("reference_mismatches")] = route_reference_mismatches_;
    out[ROR_FIELD("reference_us")] = route_reference_us_; out[ROR_FIELD("reference_nodes")] = route_reference_nodes_;
    return out;
}

PackedInt32Array RoRPathKernel::find_cell_path(const Vector2i &start, const Vector2i &goal, double radius) {
    using Clock = std::chrono::steady_clock;
    const auto elapsed = [](const Clock::time_point &since) { return std::chrono::duration_cast<std::chrono::microseconds>(Clock::now() - since).count(); };
    last_expanded_nodes_ = 0;
    if (route_cache_profile_) ++raw_calls_;
    if (cached_search_version_ == walkability_version_ && cached_search_start_ == start && cached_search_goal_ == goal && cached_search_radius_ == radius) {
        if (route_cache_profile_) ++single_hits_;
        return cached_search_path_;
    }
    cached_search_version_ = -1;
    cached_search_path_ = PackedInt32Array();
    cached_search_bounds_valid_ = false;
    uint64_t radius_bits = 0;
    const double normalized_radius = radius == 0.0 ? 0.0 : radius;
    std::memcpy(&radius_bits, &normalized_radius, sizeof(radius_bits));
    const RouteKey key{start, goal, radius_bits};
    PackedInt32Array result;
    bool hit = false;
    if (route_cache_enabled_ && std::isfinite(radius)) {
        const auto started = route_cache_profile_ ? Clock::now() : Clock::time_point();
        const auto found = raw_routes_.find(key);
        if (found != raw_routes_.end()) {
            result = found->second;
            hit = true;
            if (route_cache_profile_) { ++route_hits_; route_hit_us_ += elapsed(started); }
            // Compare only real repeated gameplay requests, never synthetic routes.
            if (route_cache_reference_ && route_reference_checks_ < 128) {
                const auto reference_started = Clock::now();
                const PackedInt32Array reference = search_cell_path_uncached(start, goal, radius);
                route_reference_us_ += elapsed(reference_started);
                route_reference_nodes_ += last_expanded_nodes_;
                ++route_reference_checks_;
                if (reference != result) { ++route_reference_mismatches_; result = reference; clear_raw_routes(); }
                last_expanded_nodes_ = 0;
            }
        }
    }
    if (!hit) {
        const auto started = route_cache_profile_ ? Clock::now() : Clock::time_point();
        result = search_cell_path_uncached(start, goal, radius);
        if (route_cache_profile_) { ++raw_searches_; raw_expanded_ += last_expanded_nodes_; raw_search_us_ += elapsed(started); }
        // Packed arrays are value/COW results. FIFO and bytes are both bounded;
        // mask patches invalidate only routes whose bounds meet the edit.
        const int64_t bytes = result.size() * int64_t(sizeof(int32_t));
        if (route_cache_enabled_ && std::isfinite(radius) && !result.is_empty() && result.size() <= 32768) {
            while (!raw_route_fifo_.empty() && (raw_routes_.size() >= 128 || raw_route_bytes_ + bytes > 1048576)) {
                const auto first = raw_routes_.find(raw_route_fifo_.front());
                if (first != raw_routes_.end()) { raw_route_bytes_ -= first->second.size() * int64_t(sizeof(int32_t)); raw_routes_.erase(first); raw_route_bounds_.erase(raw_route_fifo_.front()); }
                raw_route_fifo_.pop_front();
                if (route_cache_profile_) ++route_evictions_;
            }
            raw_routes_.emplace(key, result);
            raw_route_bounds_[key] = route_bounds(result, radius);
            raw_route_fifo_.push_back(key);
            raw_route_bytes_ += bytes;
            if (route_cache_profile_) { route_peak_bytes_ = std::max(route_peak_bytes_, raw_route_bytes_); route_peak_entries_ = std::max(route_peak_entries_, int64_t(raw_routes_.size())); }
        }
    }
    if (!result.is_empty() && result.size() <= 32768) {
        cached_search_version_ = walkability_version_;
        cached_search_start_ = start; cached_search_goal_ = goal;
        cached_search_radius_ = radius; cached_search_path_ = result;
        cached_search_bounds_ = route_bounds(result, radius);
        cached_search_bounds_valid_ = true;
    }
    return result;
}

PackedInt32Array RoRPathKernel::search_cell_path_uncached(const Vector2i &start, const Vector2i &goal, double clearance_radius) {
    PackedInt32Array result;
    last_expanded_nodes_ = 0;
    if (!is_configured() || !contains(start.x, start.y) || !contains(goal.x, goal.y) || !cell_walkable_for(goal.x, goal.y, clearance_radius)) {
        return result;
    }

    if (!cells_connected(start, goal, clearance_radius)) return result;
    const auto &passable_labels = components(clearance_radius);

    ++search_generation_;
    if (search_generation_ == 0) {
        std::fill(seen_generation_.begin(), seen_generation_.end(), 0);
        search_generation_ = 1;
    }

    const int32_t start_index = start.y * width_ + start.x;
    const int32_t goal_index = goal.y * width_ + goal.x;
    frontier_.clear();
    frontier_push({start_index, 0.0, 0.0});
    seen_generation_[static_cast<size_t>(start_index)] = search_generation_;
    costs_[static_cast<size_t>(start_index)] = 0.0;
    parents_[static_cast<size_t>(start_index)] = start_index;

    while (!frontier_.empty()) {
        const FrontierEntry current_entry = frontier_pop();
        ++last_expanded_nodes_;
        const int32_t current = current_entry.index;
        if (seen_generation_[static_cast<size_t>(current)] != search_generation_ || current_entry.cost > costs_[static_cast<size_t>(current)] + 0.000001) {
            continue;
        }
        if (current == goal_index) {
            break;
        }

        const int32_t current_x = current % width_;
        const int32_t current_y = current / width_;
        for (const auto &direction : DIRECTIONS) {
            const int32_t next_x = current_x + direction[0];
            const int32_t next_y = current_y + direction[1];
            if (!contains(next_x, next_y)) {
                continue;
            }
            const int32_t next = next_y * width_ + next_x;
            // Connectivity already used the exact centred-circle footprint.
            // Reuse its passability instead of repeating geometry/divisions
            // for every A* edge. A blocked origin may still step out as before.
            if (passable_labels[next] < 0 || (direction[0] && direction[1] &&
                    (passable_labels[current_y * width_ + next_x] < 0 || passable_labels[next_y * width_ + current_x] < 0))) {
                continue;
            }
            const double step_cost = direction[0] != 0 && direction[1] != 0 ? DIAGONAL_COST : CARDINAL_COST;
            const double next_cost = costs_[static_cast<size_t>(current)] + step_cost;
            const bool unseen = seen_generation_[static_cast<size_t>(next)] != search_generation_;
            if (!unseen && next_cost >= costs_[static_cast<size_t>(next)]) {
                continue;
            }
            seen_generation_[static_cast<size_t>(next)] = search_generation_;
            costs_[static_cast<size_t>(next)] = next_cost;
            parents_[static_cast<size_t>(next)] = current;
            frontier_push({next, next_cost + heuristic(next, goal_index), next_cost});
        }
    }

    if (seen_generation_[static_cast<size_t>(goal_index)] != search_generation_) {
        return result;
    }

    std::vector<int32_t> reversed;
    int32_t current = goal_index;
    reversed.push_back(current);
    while (current != start_index) {
        current = parents_[static_cast<size_t>(current)];
        reversed.push_back(current);
    }
    result.resize(static_cast<int64_t>(reversed.size()) * 2);
    int64_t output = 0;
    for (auto iterator = reversed.rbegin(); iterator != reversed.rend(); ++iterator) {
        result.set(output++, *iterator % width_);
        result.set(output++, *iterator / width_);
    }
    return result;
}

PackedInt32Array RoRPathKernel::find_smoothed_cell_path(const Vector2i &start, const Vector2i &goal, double clearance_radius) {
    last_path_was_direct_ = false;
    if (!is_configured() || !contains(start.x, start.y) || !contains(goal.x, goal.y)) {
        last_expanded_nodes_ = 0;
        return PackedInt32Array();
    }
    const int32_t start_index = start.y * width_ + start.x;
    const int32_t goal_index = goal.y * width_ + goal.x;
    std::vector<int32_t> direct_cells;
    if (direct_path(start_index, goal_index, clearance_radius, &direct_cells)) {
        last_expanded_nodes_ = 0;
        last_path_was_direct_ = true;
        if (direct_cells.size() > 1) {
            direct_cells = {direct_cells.front(), direct_cells.back()};
        }
        return pack_cells(direct_cells);
    }

    const PackedInt32Array raw_packed = find_cell_path(start, goal, clearance_radius);
    if (raw_packed.is_empty()) {
        return PackedInt32Array();
    }
    std::vector<int32_t> raw;
    raw.reserve(static_cast<size_t>(raw_packed.size() / 2));
    for (int64_t index = 0; index + 1 < raw_packed.size(); index += 2) {
        raw.push_back(raw_packed[index + 1] * width_ + raw_packed[index]);
    }
    if (raw.size() <= 2) {
        return pack_cells(raw);
    }
    std::vector<int32_t> smoothed;
    smoothed.reserve(raw.size());
    smoothed.push_back(raw.front());
    size_t anchor = 0;
    while (anchor + 1 < raw.size()) {
        size_t furthest = anchor + 1;
        for (size_t candidate = raw.size() - 1; candidate > anchor; --candidate) {
            if (direct_path(raw[anchor], raw[candidate], clearance_radius)) {
                furthest = candidate;
                break;
            }
        }
        smoothed.push_back(raw[furthest]);
        anchor = furthest;
    }
    return pack_cells(smoothed);
}

int64_t RoRPathKernel::get_walkability_version() const { return walkability_version_; }
int64_t RoRPathKernel::get_connectivity_rebuild_count() const { return connectivity_rebuild_count_; }

int64_t RoRPathKernel::get_revision() const {
    return revision_;
}

int32_t RoRPathKernel::get_last_expanded_nodes() const {
    return last_expanded_nodes_;
}

bool RoRPathKernel::get_last_path_was_direct() const {
    return last_path_was_direct_;
}

bool RoRPathKernel::is_configured() const {
    return width_ > 0 && height_ > 0 && walkable_->size() == static_cast<size_t>(width_) * static_cast<size_t>(height_);
}

bool RoRPathKernel::contains(int32_t x, int32_t y) const {
    return x >= 0 && y >= 0 && x < width_ && y < height_;
}

bool RoRPathKernel::cell_walkable(int32_t x, int32_t y) const {
    return contains(x, y) && (*walkable_)[static_cast<size_t>(y * width_ + x)] != 0;
}

bool RoRPathKernel::cell_walkable_for(int32_t x, int32_t y, double clearance_radius) const {
    // At a cell centre, circles up to half a cell fit entirely within it;
    // tangency with neighboring squares is legal under the shared geometry.
    if (clearance_radius <= 0.5) return cell_walkable(x, y);
    return position_walkable(Vector2(static_cast<double>(x) + 0.5, static_cast<double>(y) + 0.5), clearance_radius);
}

bool RoRPathKernel::can_step(int32_t current, int32_t next, double clearance_radius) const {
    const int32_t current_x = current % width_;
    const int32_t current_y = current / width_;
    const int32_t next_x = next % width_;
    const int32_t next_y = next / width_;
    if (!cell_walkable_for(next_x, next_y, clearance_radius)) {
        return false;
    }
    const int32_t delta_x = next_x - current_x;
    const int32_t delta_y = next_y - current_y;
    if (delta_x != 0 && delta_y != 0) {
        return cell_walkable_for(current_x + delta_x, current_y, clearance_radius)
            && cell_walkable_for(current_x, current_y + delta_y, clearance_radius);
    }
    return true;
}

bool RoRPathKernel::direct_path(int32_t start, int32_t goal, double clearance_radius, std::vector<int32_t> *result) const {
    const int32_t start_x = start % width_;
    const int32_t start_y = start / width_;
    const int32_t goal_x = goal % width_;
    const int32_t goal_y = goal / width_;
    double normalized_radius = clearance_radius <= 0.5 ? 0.0 : clearance_radius;
    uint64_t radius_key = 0;
    std::memcpy(&radius_key, &normalized_radius, sizeof(radius_key));
    const auto retained = components_by_radius_.find(radius_key);
    const std::vector<int32_t> *labels = retained == components_by_radius_.end() ? nullptr : retained->second.get();
    const auto accessible = [&](int32_t x, int32_t y) {
        return contains(x, y) && (labels ? (*labels)[y * width_ + x] >= 0 : cell_walkable_for(x, y, clearance_radius));
    };
    if (!accessible(start_x, start_y) || !accessible(goal_x, goal_y)) {
        return false;
    }
    if (result != nullptr) {
        result->clear();
        result->push_back(start);
    }
    if (start == goal) {
        return true;
    }
    const int32_t difference_x = goal_x - start_x;
    const int32_t difference_y = goal_y - start_y;
    const int32_t steps = std::max(std::abs(difference_x), std::abs(difference_y));
    int32_t previous = start;
    int32_t previous_x = start_x, previous_y = start_y;
    for (int32_t index = 1; index <= steps; ++index) {
        const double ratio = static_cast<double>(index) / static_cast<double>(steps);
        const int32_t current_x = static_cast<int32_t>(std::round(static_cast<double>(start_x) + static_cast<double>(difference_x) * ratio));
        const int32_t current_y = static_cast<int32_t>(std::round(static_cast<double>(start_y) + static_cast<double>(difference_y) * ratio));
        const int32_t current = current_y * width_ + current_x;
        if (current == previous) {
            continue;
        }
        if (!accessible(current_x, current_y) || (current_x != previous_x && current_y != previous_y &&
                (!accessible(current_x, previous_y) || !accessible(previous_x, current_y)))) {
            if (result != nullptr) {
                result->clear();
            }
            return false;
        }
        if (result != nullptr) {
            result->push_back(current);
        }
        previous = current;
        previous_x = current_x;
        previous_y = current_y;
    }
    return true;
}

PackedInt32Array RoRPathKernel::pack_cells(const std::vector<int32_t> &cells) const {
    PackedInt32Array result;
    result.resize(static_cast<int64_t>(cells.size()) * 2);
    int64_t output = 0;
    for (const int32_t cell : cells) {
        result.set(output++, cell % width_);
        result.set(output++, cell / width_);
    }
    return result;
}

double RoRPathKernel::heuristic(int32_t left, int32_t right) const {
    const int32_t dx = std::abs(left % width_ - right % width_);
    const int32_t dy = std::abs(left / width_ - right / width_);
    return static_cast<double>(std::max(dx, dy)) + (DIAGONAL_COST - 1.0) * static_cast<double>(std::min(dx, dy));
}

bool RoRPathKernel::frontier_less(const FrontierEntry &left, const FrontierEntry &right) const {
    if (!Math::is_equal_approx(left.score, right.score)) {
        return left.score < right.score;
    }
    // Valid cell indices are row-major: comparing them is exactly the same
    // y/x tie order, without two integer divisions at every heap comparison.
    return left.index < right.index;
}

void RoRPathKernel::frontier_push(const FrontierEntry &entry) {
    frontier_.push_back(entry);
    size_t index = frontier_.size() - 1;
    while (index > 0) {
        const size_t parent = (index - 1) / 2;
        if (!frontier_less(frontier_[index], frontier_[parent])) {
            break;
        }
        std::swap(frontier_[index], frontier_[parent]);
        index = parent;
    }
}

RoRPathKernel::FrontierEntry RoRPathKernel::frontier_pop() {
    const FrontierEntry first = frontier_.front();
    const FrontierEntry last = frontier_.back();
    frontier_.pop_back();
    if (frontier_.empty()) {
        return first;
    }
    frontier_.front() = last;
    size_t index = 0;
    while (true) {
        const size_t left = index * 2 + 1;
        if (left >= frontier_.size()) {
            break;
        }
        const size_t right = left + 1;
        size_t best = left;
        if (right < frontier_.size() && frontier_less(frontier_[right], frontier_[left])) {
            best = right;
        }
        if (!frontier_less(frontier_[best], frontier_[index])) {
            break;
        }
        std::swap(frontier_[best], frontier_[index]);
        index = best;
    }
    return first;
}

int64_t RoRPathKernel::movement_bucket_key(int32_t x, int32_t y) const {
    const uint64_t packed = (static_cast<uint64_t>(static_cast<uint32_t>(x)) << 32)
        | static_cast<uint32_t>(y);
    return static_cast<int64_t>(packed);
}

// One pinned owner query; unsupported inputs return an empty dictionary before
// any navigation query. A handled query contains "position", including NIL.
Dictionary RoRPathKernel::local_recovery_position(const Vector2 &origin, double radius,
        const PackedByteArray &known, const Array &neighbors, const Array &spatial) {
    Dictionary result;
    if (!is_configured() || !std::isfinite(origin.x) || !std::isfinite(origin.y) ||
            !std::isfinite(radius) || radius < 0.0 || radius > std::max(width_, height_) ||
            origin.x < -1048576 || origin.y < -1048576 ||
            origin.x > width_ + 1048576.0 || origin.y > height_ + 1048576.0 ||
            known.size() != 25 || neighbors.size() > 4096 || spatial.size() != 4 ||
            spatial[0].get_type() != Variant::DICTIONARY || spatial[1].get_type() != Variant::ARRAY ||
            spatial[2].get_type() != Variant::ARRAY || spatial[3].get_type() != Variant::ARRAY) return result;
    for (int64_t i = 0; i < 25; ++i) if (known[i] > 1) return result;
    const Dictionary indices = spatial[0];
    const Array entities = spatial[1], positions = spatial[2], radii = spatial[3];
    if (entities.size() > 65536 || positions.size() != entities.size() || radii.size() != entities.size()) return result;
    struct Neighbor {
        Vector2 factual, indexed;
        double query_squared, collision_squared;
    };
    std::vector<Neighbor> rows;
    rows.reserve(size_t(neighbors.size()));
    std::unordered_set<int64_t> ids;
    for (int64_t i = 0; i < neighbors.size(); ++i) {
        if (neighbors[i].get_type() != Variant::ARRAY) return result;
        const Array row = neighbors[i];
        if (row.size() != 3 || row[0].get_type() != Variant::INT || row[1].get_type() != Variant::VECTOR2 ||
                (row[2].get_type() != Variant::FLOAT && row[2].get_type() != Variant::INT)) return result;
        const int64_t id = row[0];
        const Variant slot_value = indices.get(id, Variant());
        if (id < 0 || !ids.insert(id).second || slot_value.get_type() != Variant::INT) return result;
        const int64_t slot = slot_value;
        if (slot < 0 || slot >= entities.size() || entities[slot].get_type() != Variant::DICTIONARY ||
                positions[slot].get_type() != Variant::VECTOR2 ||
                (radii[slot].get_type() != Variant::FLOAT && radii[slot].get_type() != Variant::INT)) return result;
        const Dictionary entity = entities[slot];
        const Variant entity_id = entity.get(ROR_FIELD("id"), Variant());
        if (entity_id.get_type() != Variant::INT || int64_t(entity_id) != id) return result;
        const Vector2 factual = row[1], indexed = positions[slot];
        const double live_radius = row[2], index_radius = radii[slot];
        if (!std::isfinite(factual.x) || !std::isfinite(factual.y) || !std::isfinite(indexed.x) ||
                !std::isfinite(indexed.y) || !std::isfinite(live_radius) || !std::isfinite(index_radius) ||
                live_radius < 0.0 || index_radius < 0.0) return result;
        const double allowed = radius + 1.0 + index_radius;
        rows.push_back({factual, indexed, allowed * allowed, UtilityFunctions::pow(radius + live_radius + 0.1, 2.0)});
    }
    const Vector2i cell{int32_t(std::floor(double(origin.x))), int32_t(std::floor(double(origin.y)))};
    const double recovery_radius = position_walkable(origin, radius) ? radius : 0.0;
    double best_distance = std::numeric_limits<double>::infinity();
    Variant best;
    int32_t index = 0;
    for (int32_t y = cell.y - 2; y <= cell.y + 2; ++y) {
        for (int32_t x = cell.x - 2; x <= cell.x + 2; ++x, ++index) {
            if (!known[index] || !contains(x, y)) continue;
            const Vector2 point = Vector2(Vector2i(x, y)) + Vector2(0.5, 0.5);
            const double distance = origin.distance_squared_to(point);
            if (distance <= 0.5625 || distance >= best_distance || !position_walkable(point, radius)) continue;
            bool occupied = false;
            for (const auto &other : rows) {
                // Match the indexed circle membership, then the factual live
                // collision predicate. Indexed and live positions may differ.
                if (point.distance_squared_to(other.indexed) <= other.query_squared &&
                        point.distance_squared_to(other.factual) < other.collision_squared) {
                    occupied = true;
                    break;
                }
            }
            if (occupied || !cells_connected(cell, Vector2i(x, y), recovery_radius)) continue;
            best = point;
            best_distance = distance;
        }
    }
    result[ROR_FIELD("position")] = best;
    return result;
}

PackedByteArray RoRPathKernel::positions_walkable(const Array &positions, double radius) const {
    // Read the same configured mask and run the exact scalar predicate. The
    // caller synchronizes its grid once before this owner-only batch.
    if (positions.is_empty() || positions.size() > 256) return PackedByteArray();
    for (int64_t i = 0; i < positions.size(); ++i) {
        if (positions[i].get_type() != Variant::VECTOR2) return PackedByteArray();
    }
    PackedByteArray result;
    result.resize(positions.size());
    uint8_t *output = result.ptrw();
    for (int64_t i = 0; i < positions.size(); ++i) {
        output[i] = position_walkable(Vector2(positions[i]), radius) ? 1 : 0;
    }
    return result;
}

bool RoRPathKernel::position_walkable(const Vector2 &position, double radius) const {
    const int32_t center_x = static_cast<int32_t>(std::floor(position.x));
    const int32_t center_y = static_cast<int32_t>(std::floor(position.y));
    if (!cell_walkable(center_x, center_y)) return false;
    if (radius <= 0.0001) return true;
    const int32_t min_x = static_cast<int32_t>(std::floor(position.x - radius));
    const int32_t min_y = static_cast<int32_t>(std::floor(position.y - radius));
    const int32_t max_x = static_cast<int32_t>(std::floor(position.x + radius));
    const int32_t max_y = static_cast<int32_t>(std::floor(position.y + radius));
    const double radius_squared = radius * radius;
    // Match RoRNavigationGrid's circle-to-cell geometry, including diagonal
    // overlaps and interior cells of large footprints. Tangency is legal.
    for (int32_t y = min_y; y <= max_y; ++y) {
        const double dy = std::max(std::max(static_cast<double>(y) - position.y, 0.0), static_cast<double>(position.y) - (y + 1.0));
        for (int32_t x = min_x; x <= max_x; ++x) {
            if (x == center_x && y == center_y) continue;
            const double dx = std::max(std::max(static_cast<double>(x) - position.x, 0.0), static_cast<double>(position.x) - (x + 1.0));
            if (dx * dx + dy * dy < radius_squared && !cell_walkable(x, y)) return false;
        }
    }
    return true;
}

PackedInt32Array RoRPathKernel::corridor_widths(const TypedArray<Vector2i> &cells, int64_t maximum, double radius) const {
    PackedInt32Array widths; widths.resize(cells.size());
    for (int64_t i = 0; i < cells.size(); ++i) {
        const Vector2i cell = cells[i];
        const Vector2i direction = cells.size() <= 1 ? Vector2i(1, 0) : (i == cells.size() - 1 ? cell - Vector2i(cells[i - 1]) : Vector2i(cells[i + 1]) - cell);
        const Vector2 forward = Vector2(direction).normalized();
        const Vector2 lateral(-forward.y, forward.x), center = Vector2(cell) + Vector2(0.5, 0.5);
        double half_width = 0;
        for (int64_t step = 1; step <= maximum; ++step) {
            const Vector2 offset = lateral * double(step) * 0.5;
            if (!position_walkable(center + offset, radius) || !position_walkable(center - offset, radius)) break;
            half_width = double(step) * 0.5;
        }
        widths[i] = std::max<int64_t>(1, std::min<int64_t>(maximum, int64_t(std::floor(half_width * 2.0 + radius * 2.0))));
    }
    return widths;
}

PackedInt32Array RoRPathKernel::direct_cell_path(const Vector2i &start, const Vector2i &goal, double radius) const {
    std::vector<int32_t> cells;
    if (!contains(start.x, start.y) || !contains(goal.x, goal.y) || !cell_walkable_for(start.x, start.y, radius) || !cell_walkable_for(goal.x, goal.y, radius)) return PackedInt32Array();
    return direct_path(start.y * width_ + start.x, goal.y * width_ + goal.x, radius, &cells) ? pack_cells(cells) : PackedInt32Array();
}

bool RoRPathKernel::has_direct_cell_path(const Vector2i &start, const Vector2i &goal, double radius) const {
    if (!contains(start.x, start.y) || !contains(goal.x, goal.y) || !cell_walkable_for(start.x, start.y, radius) || !cell_walkable_for(goal.x, goal.y, radius)) return false;
    return direct_path(start.y * width_ + start.x, goal.y * width_ + goal.x, radius);
}

Vector2i RoRPathKernel::nearest_reachable(const Vector2i &start, const Vector2i &requested, double radius) {
    if (!is_configured() || !contains(start.x, start.y)) return Vector2i(-1, -1);
    const auto &labels = components(radius);
    const int32_t region = labels[start.y * width_ + start.x];
    if (region < 0) return Vector2i(-1, -1);
    const Vector2i center(std::clamp(requested.x, 0, width_ - 1), std::clamp(requested.y, 0, height_ - 1));
    Vector2i best(-1, -1);
    uint64_t best_distance = std::numeric_limits<uint64_t>::max();
    const auto consider = [&](int x, int y) {
        if (labels[y * width_ + x] != region) return;
        const uint64_t dx = uint64_t(std::abs(int64_t(x) - requested.x));
        const uint64_t dy = uint64_t(std::abs(int64_t(y) - requested.y));
        const uint64_t distance = dx * dx + dy * dy;
        if (distance < best_distance || (distance == best_distance && (y < best.y || (y == best.y && x < best.x)))) {
            best_distance = distance;
            best = Vector2i(x, y);
        }
    };
    consider(center.x, center.y);
    const int maximum = std::max({center.x, center.y, width_ - 1 - center.x, height_ - 1 - center.y});
    for (int64_t ring = 1; ring <= maximum && uint64_t(ring * ring) <= best_distance; ++ring) {
        const int64_t left = int64_t(center.x) - ring, right = int64_t(center.x) + ring;
        const int64_t top = int64_t(center.y) - ring, bottom = int64_t(center.y) + ring;
        const int x0 = int(std::max<int64_t>(0, left)), x1 = int(std::min<int64_t>(width_ - 1, right));
        for (int x = x0; x <= x1; ++x) {
            if (top >= 0) consider(x, int(top));
            if (bottom < height_) consider(x, int(bottom));
        }
        const int y0 = int(std::max<int64_t>(0, top + 1)), y1 = int(std::min<int64_t>(height_ - 1, bottom - 1));
        for (int y = y0; y <= y1; ++y) {
            if (left >= 0) consider(int(left), y);
            if (right < width_) consider(int(right), y);
        }
    }
    return best;
}

Vector2i RoRPathKernel::nearest_walkable(const Vector2i &requested, double radius) const {
    if (cell_walkable_for(requested.x, requested.y, radius)) return requested;
    for (int ring = 1; ring <= std::max(width_, height_); ++ring) {
        Vector2i best(-1, -1);
        int64_t best_distance = std::numeric_limits<int64_t>::max();
        for (int y = requested.y - ring; y <= requested.y + ring; ++y) {
            const bool edge = std::abs(y - requested.y) == ring;
            for (int x = requested.x - ring; x <= requested.x + ring; x += edge ? 1 : ring * 2) {
                if (!cell_walkable_for(x, y, radius)) continue;
                const int64_t dx = int64_t(x) - requested.x, dy = int64_t(y) - requested.y;
                const int64_t distance = dx * dx + dy * dy;
                if (distance < best_distance || (distance == best_distance && (y < best.y || (y == best.y && x < best.x)))) {
                    best_distance = distance; best = Vector2i(x, y);
                }
            }
        }
        if (best.x >= 0) return best;
    }
    return Vector2i(-1, -1);
}

bool RoRPathKernel::is_segment_walkable(const Vector2 &start, const Vector2 &finish, double radius) const {
    if (!position_walkable(start, radius) || !position_walkable(finish, radius)) return false;
    return segment_interior_walkable(start, finish, radius);
}

PackedVector2Array RoRPathKernel::finish_world_path(const Vector2 &origin, const Vector2 &destination,
        const Vector2i &goal, const TypedArray<Vector2i> &smoothed, double radius) {
    // Fuses the existing world-endpoint and swept-footprint checks. The caller
    // still owns route caches, revision invalidation, and endpoint resolution.
    PackedVector2Array result;
    if (!is_configured() || smoothed.is_empty()) return result;
    const Vector2i start(int32_t(std::floor(origin.x)), int32_t(std::floor(origin.y)));
    const Vector2i requested(int32_t(std::floor(destination.x)), int32_t(std::floor(destination.y)));
    for (int64_t i = 1; i < smoothed.size(); ++i) result.append(Vector2(Vector2i(smoothed[i])) + Vector2(0.5, 0.5));
    if (result.is_empty()) {
        const Vector2 point = goal == requested ? destination : Vector2(goal) + Vector2(0.5, 0.5);
        if (origin.distance_squared_to(point) > 0.0001) result.append(point);
    }
    if (goal == requested && !result.is_empty() && position_walkable(destination, radius)) {
        const Vector2 before = result.size() > 1 ? result[result.size() - 2] : origin;
        const Vector2 last = result[result.size() - 1];
        if (last.is_equal_approx(destination) || is_segment_walkable(before, destination, radius)) result.set(result.size() - 1, destination);
        else if (!last.is_equal_approx(destination)) result.append(destination);
    }
    const Vector2 start_center = Vector2(start) + Vector2(0.5, 0.5);
    if (!result.is_empty() && !origin.is_equal_approx(start_center) && !is_segment_walkable(origin, result[0], radius)) {
        PackedVector2Array with_start;
        with_start.append(start_center);
        with_start.append_array(result);
        result = with_start;
    }
    Vector2 cursor = origin;
    const bool escaped_start = !position_walkable(origin, radius);
    bool clear = true;
    for (int64_t i = 0; i < result.size(); ++i) {
        if (!(i == 0 && escaped_start) && !is_segment_walkable(cursor, result[i], radius)) { clear = false; break; }
        cursor = result[i];
    }
    if (clear || result.is_empty()) return result;
    const Vector2 end = result[result.size() - 1];
    const PackedInt32Array cells = find_cell_path(start, goal, radius);
    if (cells.is_empty()) return PackedVector2Array();
    const bool origin_blocked = !position_walkable(origin, radius);
    PackedVector2Array candidates;
    // A blocked origin escapes to the first legal candidate. When the start
    // cell itself is occupied, its centre is not a legal escape point.
    if (!origin.is_equal_approx(start_center) && (!origin_blocked || position_walkable(start_center, radius))) candidates.append(start_center);
    for (int64_t i = 2; i + 1 < cells.size(); i += 2) candidates.append(Vector2(cells[i], cells[i + 1]) + Vector2(0.5, 0.5));
    if (candidates.is_empty() || !candidates[candidates.size() - 1].is_equal_approx(end)) candidates.append(end);
    return smooth_swept_world_path(origin, candidates, radius, start_center);
}

PackedVector2Array RoRPathKernel::smooth_swept_world_path(const Vector2 &origin, const PackedVector2Array &candidates, double radius, const Vector2 &escape_center) const {
    (void)escape_center;
    PackedVector2Array result;
    if (candidates.is_empty()) return result;
    Vector2 cursor = origin;
    int64_t first = 0;
    bool cursor_walkable = position_walkable(cursor, radius);
    if (!cursor_walkable) {
        // Escape hop mirroring the script reference: the first leg from an
        // overlapped origin is exempt, but its endpoint must itself be legal.
        if (!position_walkable(candidates[0], radius)) return result;
        result.append(candidates[0]);
        cursor = candidates[0];
        first = 1;
        cursor_walkable = true;
    }
    // Endpoint validity is invariant during this synchronous query. Lazily
    // inspect only candidates the original farthest-first loop would visit.
    // 0 = untested, 1 = walkable, 2 = blocked. No records survive this call.
    std::vector<uint8_t> endpoint_states(static_cast<size_t>(candidates.size()), 0);
    while (first < candidates.size()) {
        if (!cursor_walkable) return PackedVector2Array();
        int64_t selected = -1;
        for (int64_t index = candidates.size() - 1; index >= first; --index) {
            auto &state = endpoint_states[static_cast<size_t>(index)];
            if (!state) state = position_walkable(candidates[index], radius) ? 1 : 2;
            if (state == 1 && segment_interior_walkable(cursor, candidates[index], radius)) {
                selected = index;
                break;
            }
        }
        if (selected < 0) return PackedVector2Array();
        cursor = candidates[selected];
        result.append(cursor);
        first = selected + 1;
        cursor_walkable = true;
    }
    return result;
}

Dictionary RoRPathKernel::select_work_traffic_route(const Vector2 &origin, const Vector2 &destination,
        double radius, double clearance, const Array &candidates, int64_t first_candidate,
        const Array &blockers, const Array &tail_blockers, const Callable &find_path) const {
    // A synchronous geometry transaction: capture each body once, then examine
    // all candidates. The canonical planner still owns endpoint resolution,
    // smoothing and route caches; this method never applies a world mutation.
    Dictionary result;
    result[ROR_FIELD("supported")] = false;
    if (!is_configured() || !find_path.is_valid() || first_candidate < 0 || first_candidate > candidates.size() ||
            candidates.size() > 256 || blockers.size() > 65536 || tail_blockers.size() > 65536 ||
            !std::isfinite(radius) || !std::isfinite(clearance) || radius < 0.0 || clearance < 0.0) return result;
    struct Body { Vector2 center; double separation_squared; };
    std::vector<Body> bodies, tail_bodies;
    const auto capture = [&](const Array &rows, std::vector<Body> &output) {
        output.reserve(size_t(rows.size()));
        for (int64_t i = 0; i < rows.size(); ++i) {
            if (rows[i].get_type() != Variant::DICTIONARY) return false;
            const Dictionary row = rows[i];
            const Variant position = row.get(ROR_FIELD("pos"), Variant());
            if (position.get_type() != Variant::VECTOR2 || !row.has(ROR_FIELD("footprint_radius"))) return false;
            const double other_radius = row[ROR_FIELD("footprint_radius")], other_clearance = row.get(ROR_FIELD("minimum_clearance"), 0.06);
            const Vector2 center = position;
            if (!std::isfinite(other_radius) || !std::isfinite(other_clearance) ||
                    !std::isfinite(double(center.x)) || !std::isfinite(double(center.y))) return false;
            const double separation = radius + other_radius + std::max(clearance, other_clearance);
            output.push_back({center, separation * separation});
        }
        return true;
    };
    if (!capture(blockers, bodies) || !capture(tail_blockers, tail_bodies)) return result;
    for (int64_t i = first_candidate; i < candidates.size(); ++i) {
        if (candidates[i].get_type() != Variant::VECTOR2) return result;
    }
    Geometry2D *geometry = Geometry2D::get_singleton();
    int64_t candidate_tests = 0, body_tests = 0, tail_queries = 0;
    const auto clear = [&](const Vector2 &start, const Vector2 &finish, const std::vector<Body> &obstacles) {
        for (const auto &body : obstacles) {
            ++body_tests;
            const double minimum = std::min(body.separation_squared, double(start.distance_squared_to(body.center)));
            const Vector2 closest = geometry->get_closest_point_to_segment(body.center, start, finish);
            if (double(body.center.distance_squared_to(closest)) < minimum - 0.0001) return false;
        }
        return true;
    };
    TypedArray<Vector2> selected;
    int64_t selected_index = candidates.size();
    for (int64_t i = first_candidate; i < candidates.size(); ++i) {
        ++candidate_tests;
        const Vector2 point = candidates[i];
        if (!is_segment_walkable(origin, point, radius) || !clear(origin, point, bodies)) continue;
        ++tail_queries;
        const Variant value = find_path.call(point, destination);
        if (value.get_type() != Variant::ARRAY) return result;
        const Array route = value;
        if (route.is_empty()) continue;
        for (int64_t j = 0; j < route.size(); ++j) if (route[j].get_type() != Variant::VECTOR2) return result;
        if (Vector2(route[route.size()-1]).distance_squared_to(destination) > 0.0144) continue;
        Vector2 cursor = point;
        bool valid = true;
        for (int64_t j = 0; j < route.size(); ++j) {
            const Vector2 waypoint = route[j];
            if (!clear(cursor, waypoint, tail_bodies)) { valid = false; break; }
            cursor = waypoint;
        }
        if (!valid) continue;
        selected.append(point);
        selected.append_array(route);
        selected_index = i;
        break;
    }
    result[ROR_FIELD("supported")] = true;
    result[ROR_FIELD("path")] = selected;
    result[ROR_FIELD("index")] = selected_index;
    result[ROR_FIELD("candidate_tests")] = candidate_tests;
    result[ROR_FIELD("body_tests")] = body_tests;
    result[ROR_FIELD("tail_queries")] = tail_queries;
    return result;
}

PackedVector2Array RoRPathKernel::find_local_traffic_path(const Vector2 &origin, const Vector2 &goal, double radius, double clearance, const Array &blockers) const {
    struct Entry { Vector2i cell; double cost; double score; };
    struct Body { Vector2 center; double separation_squared; };
    std::vector<Body> bodies;
    bodies.reserve(static_cast<size_t>(blockers.size()));
    for (int64_t i = 0; i < blockers.size(); ++i) {
        const Dictionary row = blockers[i];
        const double separation = radius + double(row.get(ROR_FIELD("footprint_radius"), 0.3)) + std::max(clearance, double(row.get(ROR_FIELD("minimum_clearance"), 0.06)));
        bodies.push_back({Vector2(row[ROR_FIELD("pos")]), separation * separation});
    }
    Geometry2D *geometry = Geometry2D::get_singleton();
    const auto clear = [&](const Vector2 &start, const Vector2 &finish) {
        if (!is_segment_walkable(start, finish, radius)) return false;
        for (const auto &body : bodies) {
            const double minimum = std::min(body.separation_squared, double(start.distance_squared_to(body.center)));
            const Vector2 closest = geometry->get_closest_point_to_segment(body.center, start, finish);
            if (double(body.center.distance_squared_to(closest)) < minimum - 0.0001) return false;
        }
        return true;
    };
    const auto before = [](const Entry &left, const Entry &right) {
        if (!Math::is_equal_approx(left.score, right.score)) return left.score < right.score;
        return left.cell.y < right.cell.y || (left.cell.y == right.cell.y && left.cell.x < right.cell.x);
    };
    const auto index = [](const Vector2i &cell) { return (cell.y + 12) * 25 + cell.x + 12; };
    std::array<double, 625> costs;
    costs.fill(std::numeric_limits<double>::infinity());
    std::array<Vector2i, 625> previous;
    std::vector<Entry> open;
    open.reserve(2049); // At most eight pushes for each of 256 expansions.
    open.push_back({Vector2i(), 0.0, double(origin.distance_to(goal))});
    costs[index(Vector2i())] = 0.0;
    const double step = std::max(0.5, radius);
    const Vector2i directions[] = {{1,0},{0,1},{-1,0},{0,-1},{1,1},{-1,1},{-1,-1},{1,-1}};
    int expanded = 0;
    while (!open.empty() && expanded < 256) {
        const Entry entry = open.front();
        const Entry tail = open.back();
        open.pop_back();
        if (!open.empty()) {
            size_t slot = 0;
            while (slot * 2 + 1 < open.size()) {
                size_t child = slot * 2 + 1;
                if (child + 1 < open.size() && before(open[child + 1], open[child])) ++child;
                if (!before(open[child], tail)) break;
                open[slot] = open[child]; slot = child;
            }
            open[slot] = tail;
        }
        const Vector2i cell = entry.cell;
        if (entry.cost != costs[index(cell)]) continue;
        const Vector2 point = origin + Vector2(cell) * step;
        ++expanded;
        if (cell != Vector2i() && point.distance_to(goal) <= 1.5 && clear(point, goal)) {
            std::vector<Vector2> reversed;
            reversed.push_back(goal);
            Vector2i cursor = cell;
            while (cursor != Vector2i()) {
                reversed.push_back(origin + Vector2(cursor) * step);
                cursor = previous[index(cursor)];
            }
            PackedVector2Array result;
            for (auto it = reversed.rbegin(); it != reversed.rend(); ++it) result.append(*it);
            return result;
        }
        for (const auto &direction : directions) {
            const Vector2i next = cell + direction;
            if (std::abs(next.x) > 12 || std::abs(next.y) > 12) continue;
            const Vector2 candidate = origin + Vector2(next) * step;
            const double cost = costs[index(cell)] + double(Vector2(direction).length()) * step;
            if (costs[index(next)] <= cost || !clear(point, candidate)) continue;
            costs[index(next)] = cost; previous[index(next)] = cell;
            const Entry pushed = {next, cost, cost + double(candidate.distance_to(goal))};
            open.push_back(pushed);
            size_t slot = open.size() - 1;
            while (slot > 0) {
                const size_t parent = (slot - 1) / 2;
                if (!before(pushed, open[parent])) break;
                open[slot] = open[parent]; slot = parent;
            }
            open[slot] = pushed;
        }
    }
    return PackedVector2Array();
}

bool RoRPathKernel::segment_interior_walkable(const Vector2 &start, const Vector2 &finish, double radius) const {
    const Vector2 delta = finish - start;
    const int steps = std::max(1, int(std::ceil(std::max(std::abs(double(delta.x)), std::abs(double(delta.y))))));
    const int margin = std::max(1, int(std::ceil(radius)));
    std::unordered_set<uint64_t> visited;
    const double radius_squared = radius * radius;
    auto point_distance = [](const Vector2 &point, int x, int y) {
        const double dx = std::max(std::max(double(x) - point.x, 0.0), double(point.x) - (x + 1.0));
        const double dy = std::max(std::max(double(y) - point.y, 0.0), double(point.y) - (y + 1.0));
        return dx * dx + dy * dy;
    };
    for (int i = 0; i <= steps; ++i) {
        const Vector2 center = start.lerp(finish, double(i) / steps).floor();
        for (int y = int(center.y) - margin; y <= int(center.y) + margin; ++y) {
            for (int x = int(center.x) - margin; x <= int(center.x) + margin; ++x) {
                // Walkable cells need no geometric test or deduplication. Avoid
                // allocating a hash node for every free cell along the sweep.
                if (cell_walkable(x, y)) continue;
                const uint64_t key = (uint64_t(uint32_t(x)) << 32) | uint32_t(y);
                if (!visited.insert(key).second) continue;
                const Vector2 lower(x, y), upper(x + 1, y + 1);
                double enter = 0, leave = 1;
                for (int axis = 0; axis < 2; ++axis) {
                    if (Math::is_zero_approx(delta[axis])) {
                        if (start[axis] < lower[axis] || start[axis] > upper[axis]) { enter = 2; break; }
                    } else {
                        const double first = (double(lower[axis]) - start[axis]) / delta[axis];
                        const double last = (double(upper[axis]) - start[axis]) / delta[axis];
                        enter = std::max(enter, std::min(first, last));
                        leave = std::min(leave, std::max(first, last));
                    }
                }
                double distance = 0;
                if (enter > leave) {
                    distance = std::min(point_distance(start, x, y), point_distance(finish, x, y));
                    for (const Vector2 &corner : {lower, upper, Vector2(lower.x, upper.y), Vector2(upper.x, lower.y)}) {
                        const real_t length = delta.length_squared();
                        const real_t t = length > 0 ? std::max(real_t(0), std::min(real_t(1), (corner - start).dot(delta) / length)) : 0;
                        const Vector2 nearest = start + delta * t;
                        distance = std::min(distance, double(corner.distance_squared_to(nearest)));
                    }
                }
                if (distance < radius_squared || (radius <= 0.0001 && Math::is_zero_approx(distance))) return false;
            }
        }
    }
    return true;
}

Vector2 RoRPathKernel::walkable_alternative(int32_t unit_id, const Vector2 &desired, const Vector2 &position, double speed, double delta, double radius) const {
    if (desired.length_squared() <= 0.000001) {
        return Vector2();
    }
    // Avoidance can steer into a bank even when the route itself is clear.
    // The caller still sweeps this velocity against the neighboring hulls.
    if (position_walkable(position + desired * delta, radius)) {
        return desired;
    }
    const double positive_angles[4] = {PI / 4.0, -PI / 4.0, PI / 2.0, -PI / 2.0};
    const double negative_angles[4] = {-PI / 4.0, PI / 4.0, -PI / 2.0, PI / 2.0};
    const double *angles = unit_id % 2 == 0 ? negative_angles : positive_angles;
    for (int index = 0; index < 4; ++index) {
        const Vector2 candidate = desired.rotated(angles[index]).normalized() * speed;
        if (position_walkable(position + candidate * delta, radius)) {
            return candidate;
        }
    }
    return Vector2();
}

} // namespace godot
