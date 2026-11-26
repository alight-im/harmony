#include "harmony/model_roles.h"

#include <sstream>
#include <string>

#include "harmony/paths.h"

namespace harmony {
namespace {

std::string trim(const std::string &s) {
    std::size_t start = s.find_first_not_of(" \t\r\n");
    if (start == std::string::npos) {
        return "";
    }
    std::size_t end = s.find_last_not_of(" \t\r\n");
    return s.substr(start, end - start + 1);
}

// The `key` of a `key = "value"` line.
std::string config_key(const std::string &line) {
    std::size_t eq = line.find('=');
    if (eq == std::string::npos) {
        return trim(line);
    }
    return trim(line.substr(0, eq));
}

// The quoted `value` of a `key = "value"` line, or empty when there is none.
std::string config_value(const std::string &line) {
    std::size_t first = line.find('"');
    if (first == std::string::npos) {
        return "";
    }
    std::size_t second = line.find('"', first + 1);
    if (second == std::string::npos) {
        return "";
    }
    return line.substr(first + 1, second - first - 1);
}

}  // namespace

std::string model_for_role(const SiModelRoles &roles, SiRole role) {
    switch (role) {
        case SiRole::TopOrch:
        case SiRole::LowOrch:
            return roles.orchestrator;
        case SiRole::Adversarial:
            return roles.adversarial;
        case SiRole::Worker:
            return roles.worker;
        case SiRole::Verifier:
            return roles.verifier;
    }
    return roles.worker;
}

SiModelRoles load_model_roles() {
    SiModelRoles roles;
    std::optional<std::string> contents = read_text_file(si_models_path());
    if (!contents) {
        return roles;
    }

    std::istringstream stream(*contents);
    std::string raw;
    while (std::getline(stream, raw)) {
        std::string line = trim(raw);
        if (line.empty() || line[0] == '#') {
            continue;
        }
        std::string key = config_key(line);
        std::string value = config_value(line);
        if (value.empty()) {
            continue;
        }
        if (key == "worker") {
            roles.worker = value;
        } else if (key == "orchestrator") {
            roles.orchestrator = value;
        } else if (key == "adversarial") {
            roles.adversarial = value;
        } else if (key == "evaluator") {
            roles.evaluator = value;
        } else if (key == "verifier") {
            roles.verifier = value;
        }
    }
    return roles;
}

}  // namespace harmony
