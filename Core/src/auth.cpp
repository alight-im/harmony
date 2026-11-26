#include "harmony/auth.h"

#include <sstream>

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

std::string quoted_value(const std::string &line) {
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

std::string harness_certificate_path() {
    return harmony_directory() + "/harness.der";
}

AuthKeys parse_auth_keys(const std::string &text) {
    AuthKeys keys;
    std::string section;
    std::istringstream stream(text);
    std::string raw;
    while (std::getline(stream, raw)) {
        std::string line = trim(raw);
        if (line.empty() || line[0] == '#') {
            continue;
        }
        if (line.front() == '[' && line.back() == ']') {
            section = trim(line.substr(1, line.size() - 2));
            continue;
        }
        if (line.rfind("base_url", 0) == 0 && line.find('"') != std::string::npos) {
            keys.base_urls[section] = quoted_value(line);
            continue;
        }
        if (line.rfind("model", 0) == 0 && line.find('"') != std::string::npos) {
            keys.models[section] = quoted_value(line);
            continue;
        }
        if (line.rfind("key", 0) == 0 && line.find('"') != std::string::npos) {
            std::string value = quoted_value(line);
            if (section == "openrouter") {
                keys.openrouter = value;
            } else if (section == "openai") {
                keys.openai = value;
            } else if (section == "anthropic") {
                keys.anthropic = value;
            } else if (section == "gateway") {
                keys.gateway = value;
            }
        }
    }
    return keys;
}

AuthKeys load_auth_keys() {
    std::optional<std::string> contents = read_text_file(auth_path());
    if (!contents) {
        return AuthKeys{};
    }
    return parse_auth_keys(*contents);
}

bool auth_has_any_key(const AuthKeys &keys) {
    return !keys.openrouter.empty() || !keys.openai.empty() || !keys.anthropic.empty() ||
           !keys.gateway.empty();
}

std::string auth_note(const AuthKeys &keys) {
    std::string names;
    auto add = [&names](const char *name) {
        names += " ";
        names += name;
    };
    if (!keys.gateway.empty()) add("gateway");
    if (!keys.openrouter.empty()) add("openrouter");
    if (!keys.openai.empty()) add("openai");
    if (!keys.anthropic.empty()) add("anthropic");
    if (names.empty()) {
        return "no provider keys found in " + auth_path();
    }
    return "reaching:" + names;
}

}  // namespace harmony
