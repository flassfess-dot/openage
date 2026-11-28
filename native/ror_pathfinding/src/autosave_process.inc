namespace godot {
namespace {
#ifdef _WIN32
struct BackgroundHandle {
    HANDLE value = nullptr;
    ~BackgroundHandle() { if (value && value != INVALID_HANDLE_VALUE) CloseHandle(value); }
    HANDLE release() { HANDLE saved = value; value = nullptr; return saved; }
};
struct BackgroundAttributes {
    std::vector<unsigned char> storage;
    LPPROC_THREAD_ATTRIBUTE_LIST list = nullptr;
    ~BackgroundAttributes() { if (list) DeleteProcThreadAttributeList(list); }
};
#endif
String background_quote_argument(const String &value) {
    String result = "\"";
    int64_t slashes = 0;
    for (int64_t i = 0; i < value.length(); ++i) {
        const char32_t current = value[i];
        if (current == '\\') { ++slashes; continue; }
        if (current == '"') {
            result += String("\\").repeat(slashes * 2 + 1) + "\"";
        } else {
            result += String("\\").repeat(slashes) + String::chr(current);
        }
        slashes = 0;
    }
    return result + String("\\").repeat(slashes * 2) + "\"";
}
}

RoRSaveFileKernel::~RoRSaveFileKernel() { stop_background_process(); }

bool RoRSaveFileKernel::background_process_supported() const {
#ifdef _WIN32
    return true;
#else
    return false;
#endif
}

bool RoRSaveFileKernel::background_process_running() const {
#ifdef _WIN32
    return background_process && WaitForSingleObject(static_cast<HANDLE>(background_process), 0) == WAIT_TIMEOUT;
#else
    return false;
#endif
}

void RoRSaveFileKernel::stop_background_process() {
#ifdef _WIN32
    // This handle was created and retained by this object. No PID lookup can
    // accidentally target an unrelated process after Windows reuses an ID.
    if (background_job) {
        TerminateJobObject(static_cast<HANDLE>(background_job), 0);
        CloseHandle(static_cast<HANDLE>(background_job));
        background_job = nullptr;
    }
    if (background_process) {
        WaitForSingleObject(static_cast<HANDLE>(background_process), 5000);
        CloseHandle(static_cast<HANDLE>(background_process));
        background_process = nullptr;
    }
    if (relay_output) { CloseHandle(static_cast<HANDLE>(relay_output)); relay_output = nullptr; }
    if (!relay_private_key_path.is_empty()) {
        const Char16String key = relay_private_key_path.replace("/", "\\").utf16();
        if (DeleteFileW(reinterpret_cast<LPCWSTR>(key.get_data())) || GetLastError() == ERROR_FILE_NOT_FOUND)
            relay_private_key_path = String();
    }
#endif
}

Dictionary RoRSaveFileKernel::start_background_process(const String &application, const Array &arguments) {
    Dictionary result;
    result["error"] = int64_t(ERR_UNAVAILABLE);
#ifdef _WIN32
    // The game only launches its own executable, in headless worker mode.
    if (application.replace("\\", "/").to_lower() != OS::get_singleton()->get_executable_path().replace("\\", "/").to_lower() || arguments.size() > 32) {
        result["error"] = int64_t(ERR_INVALID_PARAMETER); return result;
    }
    return launch_owned_process(application, arguments, true);
#endif
    return result;
}

Dictionary RoRSaveFileKernel::launch_owned_process(const String &application, const Array &arguments, bool low_priority, bool capture_output) {
    Dictionary result;
    result["error"] = int64_t(ERR_UNAVAILABLE);
#ifdef _WIN32
    if (background_process_running()) { result["error"] = int64_t(ERR_BUSY); return result; }
    stop_background_process();
    if (arguments.size() > 64) { result["error"] = int64_t(ERR_INVALID_PARAMETER); return result; }
    String command = background_quote_argument(application);
    for (int64_t i = 0; i < arguments.size(); ++i) {
        if (arguments[i].get_type() != Variant::STRING) { result["error"] = int64_t(ERR_INVALID_PARAMETER); return result; }
        command += " " + background_quote_argument(arguments[i]);
    }
    const Char16String app = application.utf16(), cmd = command.utf16(), cwd = application.get_base_dir().utf16();
    if (cmd.length() >= 32767) { result["error"] = int64_t(ERR_INVALID_PARAMETER); return result; }
    std::vector<wchar_t> writable(cmd.length() + 1);
    std::memcpy(writable.data(), cmd.get_data(), (cmd.length() + 1) * sizeof(wchar_t));
    BackgroundHandle job;
    job.value = CreateJobObjectW(nullptr, nullptr);
    if (!job.value) { result["os_error"] = int64_t(GetLastError()); return result; }
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits = {};
    limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
    if (!SetInformationJobObject(job.value, JobObjectExtendedLimitInformation, &limits, sizeof(limits))) {
        result["os_error"] = int64_t(GetLastError()); return result;
    }
    STARTUPINFOEXW startup = {};
    startup.StartupInfo.cb = capture_output ? sizeof(startup) : sizeof(STARTUPINFOW);
    startup.StartupInfo.dwFlags = STARTF_USESHOWWINDOW;
    startup.StartupInfo.wShowWindow = SW_HIDE;
    BackgroundHandle output_reader, output_writer, input, discarded_output;
    BackgroundAttributes attributes;
    HANDLE inherited[3] = {};
    if (capture_output) {
        SECURITY_ATTRIBUTES inheritable = {sizeof(SECURITY_ATTRIBUTES), nullptr, TRUE};
        if (!CreatePipe(&output_reader.value, &output_writer.value, &inheritable, 65536) ||
            !SetHandleInformation(output_reader.value, HANDLE_FLAG_INHERIT, 0)) {
            result["os_error"] = int64_t(GetLastError()); return result;
        }
        input.value = CreateFileW(L"NUL", GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, &inheritable, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
        if (input.value == INVALID_HANDLE_VALUE) { result["os_error"] = int64_t(GetLastError()); return result; }
        discarded_output.value = CreateFileW(L"NUL", GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE, &inheritable, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
        if (discarded_output.value == INVALID_HANDLE_VALUE) { result["os_error"] = int64_t(GetLastError()); return result; }
        SIZE_T bytes = 0;
        InitializeProcThreadAttributeList(nullptr, 1, 0, &bytes);
        attributes.storage.resize(bytes);
        attributes.list = reinterpret_cast<LPPROC_THREAD_ATTRIBUTE_LIST>(attributes.storage.data());
        if (!InitializeProcThreadAttributeList(attributes.list, 1, 0, &bytes)) {
            attributes.list = nullptr; result["os_error"] = int64_t(GetLastError()); return result;
        }
        inherited[0] = output_writer.value;
        inherited[1] = input.value;
        inherited[2] = discarded_output.value;
        if (!UpdateProcThreadAttribute(attributes.list, 0, PROC_THREAD_ATTRIBUTE_HANDLE_LIST, inherited, sizeof(inherited), nullptr, nullptr)) {
            result["os_error"] = int64_t(GetLastError()); return result;
        }
        startup.lpAttributeList = attributes.list;
        startup.StartupInfo.dwFlags |= STARTF_USESTDHANDLES;
        startup.StartupInfo.hStdInput = input.value;
        // OpenSSH closes/replaces stdout after authentication. Keep its handle
        // separate from stderr so readiness diagnostics survive that operation.
        startup.StartupInfo.hStdOutput = discarded_output.value;
        startup.StartupInfo.hStdError = output_writer.value;
    }
    PROCESS_INFORMATION process = {};
    const DWORD flags = CREATE_NO_WINDOW | CREATE_SUSPENDED | (low_priority ? BELOW_NORMAL_PRIORITY_CLASS : NORMAL_PRIORITY_CLASS) | (capture_output ? EXTENDED_STARTUPINFO_PRESENT : 0);
    if (!CreateProcessW(reinterpret_cast<LPCWSTR>(app.get_data()), writable.data(), nullptr, nullptr, capture_output ? TRUE : FALSE, flags, nullptr, reinterpret_cast<LPCWSTR>(cwd.get_data()), &startup.StartupInfo, &process)) {
        result["os_error"] = int64_t(GetLastError()); return result;
    }
    // A private job also kills the helper if the game crashes or exits before
    // its normal shutdown. Suspend until ownership is established.
    if (!AssignProcessToJobObject(job.value, process.hProcess)) {
        result["os_error"] = int64_t(GetLastError());
        TerminateProcess(process.hProcess, 1);
        CloseHandle(process.hThread); CloseHandle(process.hProcess);
        return result;
    }
    background_process = process.hProcess;
    background_job = job.release();
    relay_output = output_reader.release();
    if (ResumeThread(process.hThread) == DWORD(-1)) {
        result["os_error"] = int64_t(GetLastError()); CloseHandle(process.hThread); stop_background_process(); return result;
    }
    CloseHandle(process.hThread);
    result["error"] = int64_t(OK);
    result["pid"] = int64_t(process.dwProcessId);
#endif
    return result;
}
}
