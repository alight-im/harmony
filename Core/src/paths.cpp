#include "harmony/paths.h"

#include <cstdlib>
#include <fstream>
#include <sstream>

namespace harmony {

std::string harmony_directory() {
    if (const char *home = std::getenv("HOME")) {
        if (home[0] != '\0') {
            return std::string(home) + "/.harmony";
        }
    }
    return ".harmony";
}

std::string si_dir() {
    if (const char *override_dir = std::getenv("HARMONY_SI_DIR")) {
        if (override_dir[0] != '\0') {
            return override_dir;
        }
    }
    return harmony_directory() + "/si";
}

std::string si_models_path() {
    return si_dir() + "/models.toml";
}

std::string auth_path() {
    return harmony_directory() + "/auth.toml";
}

std::optional<std::string> read_text_file(const std::string &path) {
    std::ifstream file(path, std::ios::binary);
    if (!file) {
        return std::nullopt;
    }
    std::ostringstream out;
    out << file.rdbuf();
    return out.str();
}

}  // namespace harmony
