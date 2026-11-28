namespace godot {
#ifdef _WIN32
namespace {
// A new per-session copy has an owner-only DACL from the moment it is created.
// Never rewrite permissions on the invitation or any existing user file.
bool relay_copy_private_key(const String &source, const String &destination) {
    const Char16String from = source.replace("/", "\\").utf16();
    const Char16String to = destination.replace("/", "\\").utf16();
    HANDLE input = CreateFileW(reinterpret_cast<LPCWSTR>(from.get_data()), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (input == INVALID_HANDLE_VALUE) return false;
    LARGE_INTEGER size = {};
    if (!GetFileSizeEx(input, &size) || size.QuadPart <= 0 || size.QuadPart > 16384) { CloseHandle(input); return false; }
    HANDLE token = nullptr;
    if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) { CloseHandle(input); return false; }
    DWORD required = 0;
    GetTokenInformation(token, TokenUser, nullptr, 0, &required);
    std::vector<unsigned char> storage(required);
    if (!required || !GetTokenInformation(token, TokenUser, storage.data(), required, &required)) {
        CloseHandle(token); CloseHandle(input); return false;
    }
    EXPLICIT_ACCESSW access = {};
    access.grfAccessPermissions = GENERIC_ALL;
    access.grfAccessMode = SET_ACCESS;
    access.grfInheritance = NO_INHERITANCE;
    access.Trustee.TrusteeForm = TRUSTEE_IS_SID;
    access.Trustee.TrusteeType = TRUSTEE_IS_USER;
    access.Trustee.ptstrName = reinterpret_cast<LPWSTR>(reinterpret_cast<TOKEN_USER *>(storage.data())->User.Sid);
    PACL acl = nullptr;
    SECURITY_DESCRIPTOR descriptor = {};
    const bool secured = SetEntriesInAclW(1, &access, nullptr, &acl) == ERROR_SUCCESS &&
        InitializeSecurityDescriptor(&descriptor, SECURITY_DESCRIPTOR_REVISION) &&
        SetSecurityDescriptorDacl(&descriptor, TRUE, acl, FALSE) &&
        SetSecurityDescriptorControl(&descriptor, SE_DACL_PROTECTED, SE_DACL_PROTECTED);
    SECURITY_ATTRIBUTES attributes = {sizeof(SECURITY_ATTRIBUTES), &descriptor, FALSE};
    HANDLE output = secured ? CreateFileW(reinterpret_cast<LPCWSTR>(to.get_data()), GENERIC_WRITE, 0, &attributes, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, nullptr) : INVALID_HANDLE_VALUE;
    bool copied = false;
    if (output != INVALID_HANDLE_VALUE) {
        std::vector<unsigned char> bytes(static_cast<size_t>(size.QuadPart));
        DWORD read = 0, written = 0;
        copied = ReadFile(input, bytes.data(), DWORD(bytes.size()), &read, nullptr) && read == bytes.size() &&
            WriteFile(output, bytes.data(), read, &written, nullptr) && read == written;
        SecureZeroMemory(bytes.data(), bytes.size());
        CloseHandle(output);
        if (!copied) DeleteFileW(reinterpret_cast<LPCWSTR>(to.get_data()));
    }
    if (acl) LocalFree(acl);
    CloseHandle(token);
    CloseHandle(input);
    return copied;
}
}
#endif

Dictionary RoRSaveFileKernel::start_game_relay(const String &server, int64_t relay_port, int64_t local_port, const String &role, const String &invitation_directory, const String &run_directory) {
    Dictionary result;
    result["error"] = int64_t(ERR_UNAVAILABLE);
    result["detail"] = "helper_start_failed";
#ifdef _WIN32
    if (background_process_running()) { result["error"] = int64_t(ERR_BUSY); return result; }
    stop_background_process();
    if (!server.is_valid_ip_address() || server.contains(":") || relay_port < 1 || relay_port > 65535 || local_port < 1 || local_port > 65535 ||
        (role != "host" && role != "guest") || !invitation_directory.is_absolute_path() || !run_directory.is_absolute_path()) {
        result["error"] = int64_t(ERR_INVALID_PARAMETER); result["detail"] = "configuration_invalid"; return result;
    }
    // The complete game supplies its own client and dependencies. Do not fall
    // back to PATH or a Windows optional component: every player uses the same
    // verified runtime, including machines without system OpenSSH installed.
    const String application = invitation_directory.get_base_dir().path_join("openssh/ssh.exe");
    const Char16String executable = application.replace("/", "\\").utf16();
    if (GetFileAttributesW(reinterpret_cast<LPCWSTR>(executable.get_data())) == INVALID_FILE_ATTRIBUTES) {
        result["detail"] = "ssh_bundle_missing"; return result;
    }
    const String key_name = role + String("_id_ed25519");
    const String key = run_directory.path_join(key_name);
    if (!relay_copy_private_key(invitation_directory.path_join(key_name), key)) {
        result["error"] = int64_t(ERR_CANT_CREATE); result["detail"] = "state_unwritable"; return result;
    }
    Array arguments;
    for (const char *value : {"-v", "-n", "-N", "-T", "-F", "none"}) arguments.push_back(String(value));
    arguments.push_back("-p"); arguments.push_back(String::num_int64(relay_port));
    arguments.push_back("-i"); arguments.push_back(key);
    arguments.push_back("-o"); arguments.push_back(String("UserKnownHostsFile=\"") + invitation_directory.path_join("known_hosts").replace("\\", "/") + String("\""));
    for (const char *value : {"StrictHostKeyChecking=yes", "IdentitiesOnly=yes", "BatchMode=yes", "ExitOnForwardFailure=yes", "ConnectTimeout=8", "ServerAliveInterval=3", "ServerAliveCountMax=3"}) {
        arguments.push_back("-o"); arguments.push_back(String(value));
    }
    arguments.push_back(role == "host" ? "-R" : "-L");
    arguments.push_back(role == "host" ? String("127.0.0.1:39741:127.0.0.1:") + String::num_int64(local_port) : String("127.0.0.1:") + String::num_int64(local_port) + String(":127.0.0.1:39741"));
    arguments.push_back(String("ror") + role + String("@") + server);
    result = launch_owned_process(application, arguments, false, true);
    result["application"] = application;
    // The process launcher clears the previous job/key before taking ownership.
    relay_private_key_path = key;
    if (int64_t(result.get("error", int64_t(ERR_UNAVAILABLE))) != OK) stop_background_process();
#endif
    return result;
}

Dictionary RoRSaveFileKernel::read_game_relay_output(int64_t offset) const {
    Dictionary result;
    result["offset"] = offset;
    result["bytes"] = PackedByteArray();
#ifdef _WIN32
    if (!relay_output || offset < 0) return result;
    HANDLE pipe = static_cast<HANDLE>(relay_output);
    DWORD available = 0;
    // Peek first: a quiet connection must never block the game thread.
    if (PeekNamedPipe(pipe, nullptr, 0, nullptr, &available, nullptr) && available > 0) {
        PackedByteArray bytes;
        bytes.resize(available > 65536 ? 65536 : available);
        DWORD read = 0;
        if (ReadFile(pipe, bytes.ptrw(), DWORD(bytes.size()), &read, nullptr)) {
            bytes.resize(read);
            result["bytes"] = bytes;
            result["offset"] = offset + read;
        }
    }
#endif
    return result;
}
}
