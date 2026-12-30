// One private, on-demand Python process per editor. Only the editor thread
// calls these entry points. The chart and editor state never leave DyNode.
#include "DyCore.h"
#include "api.h"
#include "dynariaSettings.h"
#include "utils.h"

#include <fstream>
#include <stdexcept>
#include <string>
#include <string_view>

namespace {
HANDLE worker = nullptr;
HANDLE group = nullptr;
fs::path session;
nlohmann::json settings = nlohmann::json::object();

bool running() {
    return worker && WaitForSingleObject(worker, 0) == WAIT_TIMEOUT;
}

std::wstring quoted(const fs::path& path) {
    return L"\"" + path.wstring() + L"\"";
}

void launch(const DynariaPaths& paths, bool probe = false) {
    if (!paths.issue.empty())
        throw std::runtime_error("Check Dynaria settings: " + paths.issue);
    const auto& python = paths.python;

    const auto path = fs::temp_directory_path() / ("dynode-ai-" + random_string(24));
    if (!fs::create_directory(path))
        throw std::runtime_error("Could not create a private Dynaria directory.");
    session = path;
    std::ofstream config;
    config.exceptions(std::ios::failbit | std::ios::badbit);
    config.open(session / "settings.json", std::ios::binary);
    config << nlohmann::json{{"cache", wstringToUtf8(paths.cache.wstring())},
                             {"device", paths.device}, {"probe", probe}};
    config.close();
    // Windows venv launchers create another process. Bind the entire tree
    // before any Python code runs, so cancel and editor exit release the GPU.
    group = CreateJobObjectW(nullptr, nullptr);
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits{};
    limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
    if (!group || !SetInformationJobObject(group, JobObjectExtendedLimitInformation,
                                            &limits, sizeof(limits)))
        throw std::runtime_error("Cannot create the Dynaria process group.");
    auto cmd = quoted(python) + L" -I -X utf8 " + quoted(paths.script) + L" " + quoted(session);
    STARTUPINFOW startup{};
    startup.cb = sizeof(startup);
    PROCESS_INFORMATION proc{};
    if (!CreateProcessW(python.c_str(), cmd.data(), nullptr, nullptr, FALSE,
                        CREATE_NO_WINDOW | CREATE_SUSPENDED, nullptr, paths.root.c_str(),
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

void start_dynaria_probe(const DynariaPaths& paths) {
    shutdown_dynaria();
    launch(paths, true);
}

std::string poll_dynaria_probe() {
    std::ifstream file(session / "status.json", std::ios::binary);
    if (file) {
        auto result = nlohmann::json::parse(file);
        return result.at("message").get<std::string>();
    }
    if (!running()) throw std::runtime_error("Python exited before reporting its environment.");
    return {};
}

// No command line or Python source is accepted from a chart or a client.
// submit returns an empty string on success. poll returns the latest atomic
// status document, or an empty string while Python is starting.
DYCORE_API const char* DyCore_dynaria(const char* action, const char* payload) {
    static std::string reply;
    try {
        const std::string_view op(action);
        if (op == "configure") {
            auto next = nlohmann::json::parse(payload);
            if (next != settings) shutdown_dynaria();
            settings = std::move(next);
            reply = dynaria_paths(settings).issue;
            return reply.c_str();
        }
        if (op == "settings") {
            reply = dynaria_dialog(settings, nlohmann::json::parse(payload));
            return reply.c_str();
        }
        if (op == "stop") {
            shutdown_dynaria();
            return "";
        }
        if (op == "submit") {
            if (!running()) {
                shutdown_dynaria();
                launch(dynaria_paths(settings));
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
