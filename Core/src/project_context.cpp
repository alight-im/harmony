#include "harmony/project_context.h"

#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <map>
#include <mutex>
#include <regex>
#include <set>
#include <sstream>

#include "harmony/file_tools.h"
#include "harmony/tunnel.h"
#include "third_party/nlohmann/json.hpp"

namespace harmony {
namespace {

using nlohmann::json;
namespace fs = std::filesystem;

constexpr std::size_t agents_limit = 20000;

thread_local std::string scoped_conversation;

std::mutex seen_mutex;
// Per conversation: directories already checked, mapped to the AGENTS.md
// directory found for them ("" when none).
std::map<std::string, std::map<std::string, std::string>> checked;
std::map<std::string, std::set<std::string>> shown;

std::string read_all(const fs::path &path) {
    std::ifstream file(path, std::ios::binary);
    std::ostringstream out;
    out << file.rdbuf();
    return out.str();
}

std::string home() {
    const char *value = std::getenv("HOME");
    return value ? value : "";
}

std::string trim(const std::string &text) {
    std::size_t start = text.find_first_not_of(" \t\r\"'");
    std::size_t end = text.find_last_not_of(" \t\r\"'");
    return start == std::string::npos ? "" : text.substr(start, end - start + 1);
}

// The name and description from a SKILL.md's front matter.
std::pair<std::string, std::string> front_matter(const std::string &text) {
    std::string name;
    std::string description;
    std::istringstream lines(text);
    std::string line;
    if (!std::getline(lines, line) || trim(line) != "---") {
        return {name, description};
    }
    while (std::getline(lines, line) && trim(line) != "---") {
        std::size_t colon = line.find(':');
        if (colon == std::string::npos) {
            continue;
        }
        std::string key = trim(line.substr(0, colon));
        std::string value = trim(line.substr(colon + 1));
        if (key == "name") {
            name = value;
        } else if (key == "description") {
            description = value;
        }
    }
    return {name, description};
}

// Runs a machine op where this turn's tools run.
json machine(const std::string &name, const std::string &path) {
    std::string output;
    if (!routed_device().empty()) {
        output = Tunnel::shared().run(routed_device(), name, json{{"path", path}}.dump(), routed_folder());
    } else {
        output = name == "list_skills" ? local_list_skills(path) : local_find_agents(path);
    }
    json parsed = json::parse(output, nullptr, false);
    return parsed.is_discarded() ? json(nullptr) : parsed;
}

std::string absolute(const std::string &path) {
    const std::string &folder = routed_folder();
    if (path.empty() || path[0] == '/' || path[0] == '~' || folder.empty()) {
        return path;
    }
    return folder + "/" + path;
}

bool inside(const std::string &path, const std::string &folder) {
    return !folder.empty() && (path == folder || path.rfind(folder + "/", 0) == 0);
}

// The directory a call works in, when it names one.
std::string touched_directory(const ToolCall &call) {
    json args = json::parse(call.input, nullptr, false);
    if (!args.is_object()) {
        return "";
    }
    if (std::string path = file_tool_path(call); !path.empty()) {
        std::size_t slash = path.rfind('/');
        return slash == std::string::npos ? "" : path.substr(0, slash);
    }
    if (call.name == "command" || call.name == "background_command") {
        static const std::regex cd(R"((?:^|&&|;|\|\|)\s*cd\s+("[^"]+"|'[^']+'|[^\s;&|]+))");
        std::smatch match;
        std::string command = args.value("command", "");
        if (std::regex_search(command, match, cd)) {
            return absolute(trim(match[1].str()));
        }
    }
    return "";
}

std::string agents_section(const std::string &directory, const std::string &content) {
    return "AGENTS.md in " + directory + " (follow it when working there):\n" +
           content.substr(0, agents_limit);
}

}  // namespace

ProjectScope::ProjectScope(std::string conversation, std::string folder) {
    scoped_conversation = std::move(conversation);
    if (!folder.empty()) {
        std::lock_guard<std::mutex> lock(seen_mutex);
        checked[scoped_conversation][folder] = folder;
        shown[scoped_conversation].insert(folder);
    }
}

ProjectScope::~ProjectScope() {
    scoped_conversation.clear();
}

std::string project_preamble(const std::string &folder) {
    if (folder.empty()) {
        return "";
    }
    std::string text;
    json agents = machine("find_agents", folder);
    if (agents.is_object() && agents.contains("content")) {
        std::string directory = agents.value("dir", folder);
        text += "\n\n" + agents_section(directory, agents.value("content", ""));
        std::lock_guard<std::mutex> lock(seen_mutex);
        shown[scoped_conversation].insert(directory);
    }
    json skills = machine("list_skills", folder);
    if (skills.is_array() && !skills.empty()) {
        text += "\n\nSkills this project defines. Read a skill's SKILL.md with read_file before "
                "using it:";
        for (const json &skill : skills) {
            text += "\n- " + skill.value("name", "") + ": " + skill.value("description", "") + " (" +
                    skill.value("path", "") + ")";
        }
        text += "\nCall list_skills with another project's path to see its skills.";
    }
    return text;
}

std::string project_notes(const ToolCall &call) {
    if (scoped_conversation.empty()) {
        return "";
    }
    std::string directory = touched_directory(call);
    if (directory.empty() || inside(directory, routed_folder())) {
        return "";
    }
    {
        std::lock_guard<std::mutex> lock(seen_mutex);
        auto &known = checked[scoped_conversation];
        auto found = known.find(directory);
        if (found != known.end()) {
            return "";
        }
        known[directory] = "";
    }
    json agents = machine("find_agents", directory);
    if (!agents.is_object() || !agents.contains("content")) {
        return "";
    }
    std::string owner = agents.value("dir", directory);
    {
        std::lock_guard<std::mutex> lock(seen_mutex);
        if (!shown[scoped_conversation].insert(owner).second) {
            return "";
        }
    }
    return "\n\n" + agents_section(owner, agents.value("content", ""));
}

std::string local_list_skills(const std::string &project) {
    json skills = json::array();
    std::error_code code;
    fs::path root = fs::path(project.empty() ? home() : project) / ".harmony" / "skills";
    for (const fs::directory_entry &entry : fs::directory_iterator(root, code)) {
        fs::path file = entry.path() / "SKILL.md";
        std::error_code ignored;
        if (!fs::is_regular_file(file, ignored)) {
            continue;
        }
        auto [name, description] = front_matter(read_all(file));
        skills.push_back({{"name", name.empty() ? entry.path().filename().string() : name},
                          {"description", description},
                          {"path", file.string()}});
    }
    return skills.dump();
}

std::string local_find_agents(const std::string &path) {
    std::error_code code;
    fs::path at = fs::weakly_canonical(path.empty() ? home() : path, code);
    if (!fs::is_directory(at, code)) {
        at = at.parent_path();
    }
    while (!at.empty()) {
        fs::path file = at / "AGENTS.md";
        std::error_code ignored;
        if (fs::is_regular_file(file, ignored)) {
            return json{{"dir", at.string()}, {"content", read_all(file)}}.dump();
        }
        if (at == at.root_path() || at.string() == home()) {
            break;
        }
        at = at.parent_path();
    }
    return "{}";
}

}  // namespace harmony
