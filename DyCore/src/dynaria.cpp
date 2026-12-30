// One private, on-demand Python process per editor. Only the editor thread
// calls these entry points. The chart and editor state never leave DyNode.
#include "DyCore.h"
#include "api.h"
#include "utils.h"

#include <fstream>
#include <stdexcept>
#include <string>
#include <string_view>

namespace {
HANDLE worker = nullptr;
HANDLE group = nullptr;
fs::path session;

bool running() {
    return worker && WaitForSingleObject(worker, 0) == WAIT_TIMEOUT;
}

fs::path configured_path(const wchar_t* key, const fs::path& fallback) {
    const auto* value = _wgetenv(key);
    auto path = value && *value ? fs::path(value) : fallback;
    if (!path.is_absolute())
        throw std::runtime_error("Dynaria paths must be absolute.");
    return path.lexically_normal();
}

std::wstring quoted(const fs::path& path) {
    return L"\"" + path.wstring() + L"\"";
}

void launch() {
    const auto base = get_program_path().lexically_normal();
    auto folder = base.filename().empty() ? base.parent_path() : base;
    const auto root = configured_path(L"DYNARIA_ROOT", folder.parent_path() / L"Dynaria");
    const auto python = configured_path(L"DYNARIA_PYTHON", root / L".venv/Scripts/python.exe");
    const auto script = folder / L"dynaria_worker.py";
    if (!fs::is_regular_file(root / L"src/inference.py") || !fs::is_regular_file(python))
        throw std::runtime_error("Set DYNARIA_ROOT and check the Dynaria .venv or DYNARIA_PYTHON.");
    if (!fs::is_regular_file(script))
        throw std::runtime_error("Missing dynaria_worker.py beside DyNode.");

    const auto path = fs::temp_directory_path() / ("dynode-ai-" + random_string(24));
    if (!fs::create_directory(path))
        throw std::runtime_error("Could not create a private Dynaria directory.");
    session = path;
    // Windows venv launchers create another process. Bind the entire tree
    // before any Python code runs, so cancel and editor exit release the GPU.
    group = CreateJobObjectW(nullptr, nullptr);
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits{};
    limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
    if (!group || !SetInformationJobObject(group, JobObjectExtendedLimitInformation,
                                            &limits, sizeof(limits)))
        throw std::runtime_error("Cannot create the Dynaria process group.");
    auto cmd = quoted(python) + L" -I -X utf8 " + quoted(script) + L" " + quoted(session);
    STARTUPINFOW startup{};
    startup.cb = sizeof(startup);
    PROCESS_INFORMATION proc{};
    if (!CreateProcessW(python.c_str(), cmd.data(), nullptr, nullptr, FALSE,
                        CREATE_NO_WINDOW | CREATE_SUSPENDED, nullptr, root.c_str(),
                        &startup, &proc))
        throw std::runtime_error("Could not launch Dynaria Python.");
    worker = proc.hProcess;
    bool started = AssignProcessToJobObject(group, worker) &&
                   ResumeThread(proc.hThread) != DWORD(-1);
    CloseHandle(proc.hThread);
    if (!started) {
        TerminateProcess(worker, 1);
        throw std::runtime_error("Could not start a managed Dynaria worker.");
    }
}
}  // namespace

void shutdown_dynaria() {
    if (group) CloseHandle(group);
    group = nullptr;
    if (worker) {
        WaitForSingleObject(worker, 300);
        CloseHandle(worker);
        worker = nullptr;
    }
    if (!session.empty()) {
        std::error_code ec;
        fs::remove_all(session, ec);
        session.clear();
    }
}

// No command line or Python source is accepted from a chart or a client.
// submit returns an empty string on success. poll returns the latest atomic
// status document, or an empty string while Python is starting.
DYCORE_API const char* DyCore_dynaria(const char* action, const char* payload) {
    static std::string reply;
    try {
        const std::string_view op(action);
        if (op == "stop") {
            shutdown_dynaria();
            return "";
        }
        if (op == "submit") {
            if (!running()) {
                shutdown_dynaria();
                launch();
            }
            fs::remove(session / "status.json");
            std::ofstream file;
            file.exceptions(std::ios::failbit | std::ios::badbit);
            file.open(session / "request.tmp", std::ios::binary);
            file << payload;
            file.close();
            fs::rename(session / "request.tmp", session / "request.json");
            return "";
        }
        if (op != "poll") return "Unknown Dynaria action.";
        if (!running()) {
            shutdown_dynaria();
            return "Dynaria exited unexpectedly. Check its environment.";
        }
        std::ifstream file(session / "status.json", std::ios::binary);
        if (!file) return "";
        reply.assign(std::istreambuf_iterator<char>(file), {});
        return reply.c_str();
    } catch (const std::exception& e) {
        print_debug_message(std::string("Dynaria: ") + e.what());
        shutdown_dynaria();
        reply = e.what();
        return reply.c_str();
    }
}
