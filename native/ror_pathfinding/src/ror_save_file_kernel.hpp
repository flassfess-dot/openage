#pragma once
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>

namespace godot {
class RoRSaveFileKernel : public RefCounted {
    GDCLASS(RoRSaveFileKernel, RefCounted)
    void *background_process = nullptr;
    void *background_job = nullptr;
    String relay_private_key_path;
    void *relay_output = nullptr;
    Dictionary launch_owned_process(const String &application, const Array &arguments, bool low_priority, bool capture_output = false);
protected:
    static void _bind_methods();
public:
    ~RoRSaveFileKernel() override;
    bool background_process_supported() const;
    Dictionary start_background_process(const String &application, const Array &arguments);
    Dictionary start_game_relay(const String &server, int64_t relay_port, int64_t local_port, const String &role, const String &invitation_directory, const String &run_directory);
    Dictionary read_game_relay_output(int64_t offset) const;
    bool background_process_running() const;
    void stop_background_process();
    int64_t replace_atomic(const String &source, const String &destination) const;
    bool link_for_backup(const String &source, const String &destination) const;
    Dictionary capture_resource_changes(const Array &rows, const Variant &versions, int64_t base_revision) const;
};
}
