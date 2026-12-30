#pragma once

#include <filesystem>
#include <string>
#include "json.hpp"

struct DynariaPaths {
    std::filesystem::path root, python, cache, script;
    std::string device, issue;
};

DynariaPaths dynaria_paths(const nlohmann::json& settings);
std::string dynaria_dialog(const nlohmann::json& settings, const nlohmann::json& labels);
void start_dynaria_probe(const DynariaPaths& paths);
std::string poll_dynaria_probe();
void shutdown_dynaria();
