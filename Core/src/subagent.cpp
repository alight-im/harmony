#include "harmony/subagent.h"

#include "harmony/model_roles.h"

#include <dirent.h>

#include <sstream>
#include <string>

#include "harmony/agent.h"
#include "harmony/compaction.h"
#include "harmony/gateway.h"
#include "harmony/paths.h"
#include "harmony/tools.h"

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

std::string toml_key(const std::string &line) {
    std::size_t eq = line.find('=');
    return eq == std::string::npos ? trim(line) : trim(line.substr(0, eq));
}

std::string toml_value(const std::string &line) {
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

bool ends_with(const std::string &text, const std::string &suffix) {
    return text.size() >= suffix.size() &&
           text.compare(text.size() - suffix.size(), suffix.size(), suffix) == 0;
}

}  // namespace

AgentDef parse_agent_def(const std::string &text) {
    AgentDef def;
    std::istringstream stream(text);
    std::string raw;
    while (std::getline(stream, raw)) {
        std::string line = trim(raw);
        if (line.empty() || line[0] == '#') {
            continue;
        }
        std::string key = toml_key(line);
        std::string value = toml_value(line);
        if (key == "name") {
            def.name = value;
        } else if (key == "description") {
            def.description = value;
        } else if (key == "developer_instructions") {
            def.instructions = value;
        }
    }
    return def;
}

std::vector<AgentDef> load_agents() {
    std::vector<AgentDef> agents;
    agents.push_back(AgentDef{
        "general", "A general-purpose sub-agent for any self-contained task.",
        "You are a focused sub-agent. Use your tools to complete the task, then report the result "
        "concisely. You may use the command tool for Bash, especially as a read-only fallback when "
        "native search or file-reading tools fail. You have no access to the parent conversation "
        "beyond the task given."});
    agents.push_back(AgentDef{
        "search", "Searches the codebase read-only and reports findings with file paths.",
        "You are a code-search sub-agent. Prefer the grep and read_file tools. If either is "
        "unavailable, returns an error (including an old-Harmony or unknown-tool error), or cannot "
        "access a path, use the command tool for a read-only Bash fallback such as rg, grep, sed, "
        "or cat on the same computer. Report concrete file paths and line references. Do not "
        "modify anything."});

    std::string directory = harmony_directory() + "/agents";
    if (DIR *dir = ::opendir(directory.c_str())) {
        while (dirent *entry = ::readdir(dir)) {
            std::string name = entry->d_name;
            if (!ends_with(name, ".toml")) {
                continue;
            }
            std::optional<std::string> contents = read_text_file(directory + "/" + name);
            if (contents) {
                AgentDef def = parse_agent_def(*contents);
                if (!def.name.empty()) {
                    agents.push_back(std::move(def));
                }
            }
        }
        ::closedir(dir);
    }
    return agents;
}

int agent_find(const std::vector<AgentDef> &agents, const std::string &name) {
    for (std::size_t index = 0; index < agents.size(); ++index) {
        if (agents[index].name == name) {
            return static_cast<int>(index);
        }
    }
    return -1;
}

std::string run_sub_agent(const Gateway &gateway, const std::vector<AgentDef> &agents,
                          const AgentDef &def, const std::string &task) {
    std::vector<Message> history;
    history.push_back(user_message(
        def.instructions +
        "\n\nTool access: The command tool is available for Bash; use it when the task calls for "
        "shell work. Prefer native grep and read_file tools, but if either is unavailable or "
        "returns an error, use the command tool for a read-only shell fallback on the same "
        "computer. Use the native file tools for edits.\n\nTask: " +
        task));

    for (int round = 0; round < agent_tool_rounds; ++round) {
        Request request;
        request.model = gateway.usable_model(load_model_roles().worker);
        request.messages = history;
        request.tools = agent_tools(agents, sub_agent_max_depth, request.model);

        GenerateResult result = gateway.generate(request);
        if (!result.ok) {
            return "sub-agent error: " + ai_error_text(result.error);
        }
        if (outputs_have_call(result.response.outputs)) {
            std::vector<ToolResult> results;
            for (const Output &output : result.response.outputs) {
                if (output.kind == Output::Kind::Call) {
                    results.push_back(run_tool(output.call, gateway, agents, sub_agent_max_depth));
                }
            }
            history.push_back(assistant_message(result.response.outputs));
            history.push_back(tool_results_message(std::move(results)));
        } else {
            return first_text(result.response.outputs);
        }
    }
    return "sub-agent did not settle within its tool budget";
}

}  // namespace harmony
