#include "dynariaSettings.h"

#include "DyCore.h"
#include "resource.h"
#include "utils.h"

#include <atlbase.h>
#include <commctrl.h>
#include <shobjidl.h>
#include <array>
#include <stdexcept>

using nlohmann::json;

namespace {
constexpr std::array fields{"root", "python", "cache"};
constexpr std::array variables{L"DYNARIA_ROOT", L"DYNARIA_PYTHON", L"DYNARIA_CACHE"};
constexpr std::array devices{"auto", "cuda", "cpu"};

bool overridden(int i) {
    const auto* env = _wgetenv(variables[i]);
    return env && *env;
}

fs::path resolve(const json& values, int i, fs::path fallback) {
    if (overridden(i)) return fs::path(_wgetenv(variables[i])).lexically_normal();
    auto value = values.value(fields[i], "");
    if (value.empty()) return fallback;
    return convert_char_to_path(value.c_str()).lexically_normal();
}

bool regular(const fs::path& path) {
    std::error_code ec;
    return fs::is_regular_file(path, ec);
}

fs::path interpreter(const fs::path& root) {
    auto venv = root / L".venv/Scripts/python.exe";
    auto portable = root / L"python/python.exe";
    return !regular(venv) && regular(portable) ? portable : venv;
}
}  // namespace

DynariaPaths dynaria_paths(const json& settings) {
    DynariaPaths paths;
    auto base = get_program_path().lexically_normal();
    if (base.filename().empty()) base = base.parent_path();
    paths.script = base / L"dynaria_worker.py";
    paths.root = resolve(settings, 0, base.parent_path() / L"Dynaria");
    if (!overridden(0) && settings.value("root", "").empty()) {
        auto bundled = base / L"Dynaria";
        if (regular(bundled / L"src/inference.py") && regular(interpreter(bundled)))
            paths.root = bundled;
    }
    paths.python = resolve(settings, 1, interpreter(paths.root));
    paths.cache = resolve(settings, 2, paths.root / L"workspace_cache");
    paths.device = settings.value("device", "auto");
    std::error_code ec;
    if (!paths.root.is_absolute() || !regular(paths.root / L"src/inference.py"))
        paths.issue = "root";
    else if (!paths.python.is_absolute() || !regular(paths.python))
        paths.issue = "python";
    else if (!paths.cache.is_absolute() ||
             (fs::exists(paths.cache, ec) && !fs::is_directory(paths.cache, ec)) || ec)
        paths.issue = "cache";
    else if (!regular(paths.script))
        paths.issue = "worker";
    return paths;
}

namespace {
void browse(HWND dialog, int index) {
    auto hr = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED | COINIT_DISABLE_OLE1DDE);
    if (FAILED(hr) && hr != RPC_E_CHANGED_MODE) return;
    {
        CComPtr<IFileOpenDialog> picker;
        if (SUCCEEDED(picker.CoCreateInstance(CLSID_FileOpenDialog))) {
            DWORD flags = FOS_FORCEFILESYSTEM | FOS_PATHMUSTEXIST | FOS_NOCHANGEDIR;
            if (index == 1) {
                COMDLG_FILTERSPEC filter{L"Python", L"*.exe"};
                picker->SetFileTypes(1, &filter);
                flags |= FOS_FILEMUSTEXIST;
            } else {
                flags |= FOS_PICKFOLDERS;
            }
            CComPtr<IShellItem> selection;
            CComHeapPtr<wchar_t> path;
            if (SUCCEEDED(picker->SetOptions(flags)) && SUCCEEDED(picker->Show(dialog)) &&
                SUCCEEDED(picker->GetResult(&selection)) &&
                SUCCEEDED(selection->GetDisplayName(SIGDN_FILESYSPATH, &path)))
                SetDlgItemTextW(dialog, IDC_ROOT + index, path);
        }
    }
    if (SUCCEEDED(hr)) CoUninitialize();
}

struct Dialog {
    json values, labels;
    HWND window = nullptr;
    bool probing = false;
    ULONGLONG deadline = 0;

    std::wstring label(const char* key) const {
        return s2ws(labels.at(key).get<std::string>());
    }

    void text(int id, const std::wstring& value) {
        SetDlgItemTextW(window, id, value.c_str());
    }

    void read() {
        for (int i = 0; i < 3; ++i) {
            if (overridden(i)) continue;
            wchar_t path[4096]{};
            GetDlgItemTextW(window, IDC_ROOT + i, path, 4096);
            values[fields[i]] = wstringToUtf8(path);
        }
        int index = static_cast<int>(SendDlgItemMessageW(window, IDC_DEVICE, CB_GETCURSEL, 0, 0));
        values["device"] = devices.at(index);
        values["idleMinutes"] = GetDlgItemInt(window, IDC_IDLE, nullptr, FALSE);
    }

    void fill(bool reset) {
        int selected = 0;
        for (int i = 0; i < 3; ++i) {
            if (reset && !overridden(i)) values[fields[i]] = "";
            text(IDC_ROOT + i, overridden(i) ? _wgetenv(variables[i])
                                            : s2ws(values.value(fields[i], "")));
            if (!reset && devices[i] == values.value("device", "auto")) selected = i;
        }
        SetDlgItemInt(window, IDC_IDLE, reset ? 5 : values.value("idleMinutes", 5), FALSE);
        SendDlgItemMessageW(window, IDC_DEVICE, CB_SETCURSEL, selected, 0);
    }

    void init() {
        SetWindowTextW(window, label("title").c_str());
        text(IDC_HINT, label("hint"));
        for (int i = 0; i < 3; ++i) {
            auto name = label(fields[i]);
            if (overridden(i)) name += std::wstring(L"  (") + variables[i] + L")";
            text(IDC_ROOT_LABEL + i, name);
            text(IDC_ROOT_PICK + i, label("browse"));
            EnableWindow(GetDlgItem(window, IDC_ROOT + i), !overridden(i));
            EnableWindow(GetDlgItem(window, IDC_ROOT_PICK + i), !overridden(i));
            SendDlgItemMessageW(window, IDC_ROOT + i, EM_SETLIMITTEXT, 4095, 0);
        }
        text(IDC_IDLE_LABEL, label("idle"));
        text(IDC_DEVICE_LABEL, label("device"));
        text(IDC_RESET, label("reset"));
        text(IDC_CHECK, label("check"));
        text(IDOK, label("save"));
        text(IDCANCEL, label("cancel"));
        for (auto item : {label("automatic"), std::wstring(L"CUDA"), std::wstring(L"CPU")})
            SendDlgItemMessageW(window, IDC_DEVICE, CB_ADDSTRING, 0,
                                reinterpret_cast<LPARAM>(item.c_str()));
        fill(false);
        refresh();
    }

    DynariaPaths refresh() {
        read();
        auto paths = dynaria_paths(values);
        int id = IDC_ROOT;
        for (const auto& path : {paths.root, paths.python, paths.cache}) {
            SendDlgItemMessageW(window, id++, EM_SETCUEBANNER, TRUE,
                                reinterpret_cast<LPARAM>(path.c_str()));
        }
        if (!paths.issue.empty())
            text(IDC_STATUS, label("invalid") + L" " + label(paths.issue.c_str()));
        else if (values["idleMinutes"] < 1 || values["idleMinutes"] > 120) {
            paths.issue = "idle";
            text(IDC_STATUS, label("idle"));
        } else text(IDC_STATUS, label("ready"));
        return paths;
    }

    void endProbe() {
        if (!probing) return;
        KillTimer(window, 1);
        shutdown_dynaria();
        probing = false;
        EnableWindow(GetDlgItem(window, IDC_CHECK), TRUE);
    }
};

INT_PTR CALLBACK settings_proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    auto* dialog = reinterpret_cast<Dialog*>(GetWindowLongPtrW(hwnd, DWLP_USER));
    try {
        if (msg == WM_INITDIALOG) {
            dialog = reinterpret_cast<Dialog*>(lp);
            dialog->window = hwnd;
            dialog->init();
            SetWindowLongPtrW(hwnd, DWLP_USER, lp);
            return TRUE;
        }
        if (!dialog) return FALSE;
        auto& d = *dialog;
        if (msg == WM_TIMER && d.probing) {
            auto result = poll_dynaria_probe();
            if (result.empty() && GetTickCount64() < d.deadline) return TRUE;
            d.endProbe();
            d.text(IDC_STATUS, result.empty() ? L"Python timeout" : s2ws(result));
            return TRUE;
        }
        if (msg != WM_COMMAND) return FALSE;
        const int id = LOWORD(wp);
        if (HIWORD(wp) == EN_CHANGE || (id == IDC_DEVICE && HIWORD(wp) == CBN_SELCHANGE)) {
            d.endProbe();
            d.refresh();
            return TRUE;
        }
        if (HIWORD(wp) != BN_CLICKED) return FALSE;
        if (id >= IDC_ROOT_PICK && id <= IDC_CACHE_PICK) {
            browse(hwnd, id - IDC_ROOT_PICK);
            return TRUE;
        }
        switch (id) {
            case IDC_RESET:
                d.endProbe();
                d.fill(true);
                d.refresh();
                return TRUE;
            case IDC_CHECK: {
                auto paths = d.refresh();
                if (!paths.issue.empty()) return TRUE;
                d.probing = true;
                d.text(IDC_STATUS, d.label("checking"));
                EnableWindow(GetDlgItem(hwnd, IDC_CHECK), FALSE);
                start_dynaria_probe(paths);
                d.deadline = GetTickCount64() + 60000;
                SetTimer(hwnd, 1, 200, nullptr);
                return TRUE;
            }
            case IDOK: {
                auto paths = d.refresh();
                // Let users return to automatic discovery before installation.
                if (!paths.issue.empty() && (paths.issue == "idle" ||
                    d.values["root"] != "" || d.values["python"] != "" ||
                    d.values["cache"] != "")) return TRUE;
                [[fallthrough]];
            }
            case IDCANCEL:
                d.endProbe();
                EndDialog(hwnd, id);
                return TRUE;
        }
    } catch (const std::exception& error) {
        if (msg == WM_INITDIALOG) EndDialog(hwnd, IDCANCEL);
        else if (dialog) {
            dialog->endProbe();
            dialog->text(IDC_STATUS, s2ws(error.what()));
        }
        return TRUE;
    }
    return FALSE;
}
}  // namespace

std::string dynaria_dialog(const json& settings, const json& labels) {
    Dialog dialog{settings, labels};
    auto result = DialogBoxParamW(get_hmodule(), MAKEINTRESOURCEW(IDD_DYNARIA),
                                  get_hwnd_handle(), settings_proc,
                                  reinterpret_cast<LPARAM>(&dialog));
    dialog.endProbe();
    if (result == -1) throw std::runtime_error("Cannot open Dynaria settings.");
    return result == IDOK ? dialog.values.dump() : "";
}
