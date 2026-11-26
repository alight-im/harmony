#include "harmony/tools.h"

#include <array>
#include <chrono>
#include <condition_variable>
#include <cstdio>
#include <map>
#include <mutex>
#include <sstream>
#include <string>
#include <thread>

#include <cerrno>
#include <csignal>
#include <fcntl.h>
#include <poll.h>
#include <sys/wait.h>
#include <unistd.h>

#include "harmony/cancel.h"
#include "harmony/file_tools.h"
#include "harmony/paths.h"
#include "harmony/project_context.h"
#include "harmony/tunnel.h"
#include "third_party/nlohmann/json.hpp"

namespace harmony {
namespace {

using nlohmann::json;

// --- Schemas -----------------------------------------------------------------

json string_property(const std::string &description) {
    return {{"type", "string"}, {"description", description}};
}

std::string object_schema(const json &properties, const std::vector<std::string> &required) {
    json schema = {{"type", "object"}, {"properties", properties}};
    schema["required"] = required;
    return schema.dump();
}

ToolDef tool(std::string name, std::string description, std::string parameters) {
    return ToolDef{std::move(name), std::move(description), std::move(parameters)};
}

// --- Arguments (arrive as a JSON string in the OpenAI protocol) --------------

json parse_args(const std::string &input) {
    json parsed = json::parse(input, nullptr, false);
    if (parsed.is_discarded() || !parsed.is_object()) {
        return json::object();
    }
    return parsed;
}

// --- Results -----------------------------------------------------------------

ToolResult text_result(const std::string &id, const std::string &name, const std::string &text) {
    ToolResult result;
    result.call_id = id;
    result.name = name;
    result.output = text;
    return result;
}

// --- Foundation ops ----------------------------------------------------------

long long unix_millis() {
    using namespace std::chrono;
    return duration_cast<milliseconds>(system_clock::now().time_since_epoch()).count();
}

std::string replace_every(const std::string &text, const std::string &find,
                          const std::string &replace) {
    if (find.empty()) {
        return text;
    }
    std::string out;
    std::size_t at = 0;
    while (true) {
        std::size_t hit = text.find(find, at);
        if (hit == std::string::npos) {
            out += text.substr(at);
            break;
        }
        out += text.substr(at, hit - at);
        out += replace;
        at = hit + find.size();
    }
    return out;
}

struct CommandOutcome {
    int exit = -1;
    std::string output;
};

std::string shell_quote(const std::string &text) {
    return "'" + replace_every(text, "'", "'\\''") + "'";
}

// A command, run from the turn's folder when it has one.
std::string in_folder(const std::string &command) {
    const std::string &folder = routed_folder();
    return folder.empty() ? command : "cd " + shell_quote(folder) + " && " + command;
}

// Runs in a process group of its own, so stopping the turn kills the command
// and everything it started.
CommandOutcome run_command(const std::string &command) {
    CommandOutcome outcome;
    int fds[2];
    if (::pipe(fds) != 0) {
        outcome.output = "could not start command";
        return outcome;
    }
    pid_t pid = ::fork();
    if (pid < 0) {
        ::close(fds[0]);
        ::close(fds[1]);
        outcome.output = "could not start command";
        return outcome;
    }
    if (pid == 0) {
        ::setpgid(0, 0);
        ::dup2(fds[1], STDOUT_FILENO);
        ::dup2(fds[1], STDERR_FILENO);
        int null = ::open("/dev/null", O_RDONLY);
        if (null >= 0) {
            ::dup2(null, STDIN_FILENO);
        }
        ::close(fds[0]);
        ::close(fds[1]);
        ::execl("/bin/sh", "sh", "-c", command.c_str(), static_cast<char *>(nullptr));
        ::_exit(127);
    }
    ::setpgid(pid, pid);
    ::close(fds[1]);
    std::array<char, 4096> chunk{};
    bool stopped = false;
    while (true) {
        if (turn_cancelled()) {
            ::kill(-pid, SIGKILL);
            stopped = true;
            break;
        }
        pollfd readable{fds[0], POLLIN, 0};
        int ready = ::poll(&readable, 1, 200);
        if (ready == 0 || (ready < 0 && errno == EINTR)) {
            continue;
        }
        if (ready < 0) {
            break;
        }
        ssize_t read = ::read(fds[0], chunk.data(), chunk.size());
        if (read < 0 && errno == EINTR) {
            continue;
        }
        if (read <= 0) {
            break;
        }
        outcome.output.append(chunk.data(), static_cast<std::size_t>(read));
    }
    ::close(fds[0]);
    int status = 0;
    while (::waitpid(pid, &status, 0) < 0 && errno == EINTR) {
    }
    outcome.exit = WIFEXITED(status) ? WEXITSTATUS(status) : -1;
    if (stopped) {
        outcome.output += "\n[stopped by the person]";
    }
    return outcome;
}

// Long command output keeps its start and end, where builds and tests put
// what matters, so one noisy command cannot fill the context.
std::string bounded(const std::string &output) {
    constexpr std::size_t limit = 30000;
    if (output.size() <= limit) {
        return output;
    }
    std::size_t half = limit / 2;
    return output.substr(0, half) + "\n[... " + std::to_string(output.size() - limit) +
           " characters left out ...]\n" + output.substr(output.size() - half);
}

// --- Background commands -----------------------------------------------------

struct BackgroundCommand {
    bool finished = false;
    int exit = -1;
    std::string output;
};

std::string command_result(const BackgroundCommand &entry) {
    return "exit " + std::to_string(entry.exit) + "\n" + entry.output;
}

class BackgroundStore {
public:
    long long start(const std::string &command) {
        long long handle;
        {
            std::lock_guard<std::mutex> lock(mutex_);
            handle = ++next_;
            commands_[handle];  // insert running
        }
        std::thread([this, handle, command]() {
            CommandOutcome outcome = run_command(command);
            std::lock_guard<std::mutex> lock(mutex_);
            BackgroundCommand &entry = commands_[handle];
            entry.finished = true;
            entry.exit = outcome.exit;
            entry.output = outcome.output;
            changed_.notify_all();
        }).detach();
        return handle;
    }

    std::optional<BackgroundCommand> take_if_finished(long long handle) {
        std::lock_guard<std::mutex> lock(mutex_);
        auto it = commands_.find(handle);
        if (it == commands_.end()) {
            return BackgroundCommand{true, -1, "no such background command"};
        }
        if (!it->second.finished) {
            return std::nullopt;
        }
        BackgroundCommand entry = it->second;
        commands_.erase(it);
        return entry;
    }

    std::optional<BackgroundCommand> wait_and_take(long long handle) {
        std::unique_lock<std::mutex> lock(mutex_);
        for (;;) {
            auto it = commands_.find(handle);
            if (it == commands_.end()) {
                return BackgroundCommand{true, -1, "no such background command"};
            }
            if (it->second.finished) {
                BackgroundCommand entry = it->second;
                commands_.erase(it);
                return entry;
            }
            if (turn_cancelled()) {
                return std::nullopt;
            }
            changed_.wait_for(lock, std::chrono::milliseconds(100));
        }
    }

private:
    std::mutex mutex_;
    std::condition_variable changed_;
    long long next_ = 0;
    std::map<long long, BackgroundCommand> commands_;
};

BackgroundStore &background_store() {
    static BackgroundStore store;
    return store;
}

}  // namespace

std::optional<BackgroundCommandResult> poll_background_command(long long handle) {
    if (!routed_device().empty()) {
        json input = {{"handle", handle}};
        std::string output = Tunnel::shared().run(routed_device(), "check_command", input.dump(),
                                                  routed_folder());
        if (output == "still running") {
            return std::nullopt;
        }
        return BackgroundCommandResult{handle, bounded(output)};
    }
    std::optional<BackgroundCommand> entry = background_store().take_if_finished(handle);
    if (!entry) {
        return std::nullopt;
    }
    return BackgroundCommandResult{handle, bounded(command_result(*entry))};
}

std::optional<BackgroundCommandResult> wait_background_command(long long handle) {
    if (!routed_device().empty()) {
        json input = {{"handle", handle}};
        std::string output = Tunnel::shared().run(routed_device(), "wait_background", input.dump(),
                                                  routed_folder());
        if (turn_cancelled()) {
            return std::nullopt;
        }
        return BackgroundCommandResult{handle, bounded(output)};
    }
    std::optional<BackgroundCommand> entry = background_store().wait_and_take(handle);
    if (!entry) {
        return std::nullopt;
    }
    return BackgroundCommandResult{handle, bounded(command_result(*entry))};
}

std::string arg_text(const std::string &input, const std::string &name) {
    json args = parse_args(input);
    if (args.contains(name) && args[name].is_string()) {
        return args[name].get<std::string>();
    }
    if (args.contains(name) && args[name].is_number()) {
        return args[name].dump();
    }
    return "";
}

long long arg_int(const std::string &input, const std::string &name) {
    json args = parse_args(input);
    if (args.contains(name)) {
        if (args[name].is_number_integer()) {
            return args[name].get<long long>();
        }
        if (args[name].is_string()) {
            try {
                return std::stoll(args[name].get<std::string>());
            } catch (...) {
                return 0;
            }
        }
    }
    return 0;
}

std::string run_routed_command(const std::string &command) {
    if (!routed_device().empty()) {
        json input = {{"command", command}};
        return Tunnel::shared().run(routed_device(), "command", input.dump(), routed_folder());
    }
    CommandOutcome outcome = run_command(in_folder(command));
    return "exit " + std::to_string(outcome.exit) + "\n" + outcome.output;
}

std::vector<ToolDef> agent_tools(const std::vector<AgentDef> &agents, int depth,
                                 const std::string &model) {
    std::vector<ToolDef> tools;

    tools.push_back(tool("get_time",
                         "Get the current time, in milliseconds since the Unix epoch.",
                         object_schema(json::object(), {})));

    std::vector<ToolDef> files = file_tools(edit_style_for(model));
    tools.insert(tools.end(), files.begin(), files.end());

    tools.push_back(tool(
        "command", "Run a shell command on this computer and wait for it, returning its exit code "
                   "and output. Sub-agents may use Bash, especially for read-only fallback when "
                   "native search or file-reading tools fail.",
        object_schema({{"command", string_property("The shell command to run.")}}, {"command"})));

    tools.push_back(tool(
        "background_command",
        "Start a shell command without waiting, returning a handle. When it finishes, Harmony "
        "automatically wakes you and provides its result before your next model step; do not poll "
        "it or wait with sleep.",
        object_schema({{"command", string_property("The shell command to start.")}}, {"command"})));

    tools.push_back(tool(
        "check_command",
        "Check a background command: whether it finished, and its exit code and output if it has.",
        object_schema({{"handle", string_property("The handle a background_command returned.")}},
                      {"handle"})));

    tools.push_back(tool(
        "list_skills",
        "List the skills a project defines in .harmony/skills: each one's name, description, and "
        "SKILL.md path. Read a skill's SKILL.md before using it.",
        object_schema({{"project", string_property("The project's folder. Empty for this chat's "
                                                   "folder.")}},
                      {})));

    if (depth < sub_agent_max_depth) {
        std::string description =
            "Delegate a self-contained task to a specialized sub-agent that runs with its own "
            "context and reports one result back. Available agents: ";
        for (std::size_t index = 0; index < agents.size(); ++index) {
            description += agents[index].name + " (" + agents[index].description + ")";
            if (index + 1 < agents.size()) {
                description += "; ";
            }
        }
        tools.push_back(tool(
            "spawn_agent", description,
            object_schema({{"agent", string_property("Which sub-agent to run, by name.")},
                           {"task", string_property(
                                        "The task for the sub-agent, written to stand on its own.")}},
                          {"agent", "task"})));
    }

    return tools;
}

bool outputs_have_call(const std::vector<Output> &outputs) {
    for (const Output &output : outputs) {
        if (output.kind == Output::Kind::Call) {
            return true;
        }
    }
    return false;
}

namespace {

ToolResult run_machine_tool(const ToolCall &call, const Gateway &gateway,
                            const std::vector<AgentDef> &agents, int depth);

}  // namespace

ToolResult run_tool(const ToolCall &call, const Gateway &gateway,
                    const std::vector<AgentDef> &agents, int depth) {
    ToolResult result = run_machine_tool(call, gateway, agents, depth);
    if (call.name == "command" || call.name == "check_command") {
        result.output = bounded(result.output);
    }
    result.output += project_notes(call);
    return result;
}

namespace {

ToolResult run_machine_tool(const ToolCall &call, const Gateway &gateway,
                            const std::vector<AgentDef> &agents, int depth) {
    std::fprintf(stderr, "harmony-ai-harness: tool call -> %s\n", call.name.c_str());

    if (call.name == "spawn_agent") {
        if (depth >= sub_agent_max_depth) {
            return text_result(call.id, call.name, "a sub-agent cannot spawn further sub-agents");
        }
        std::string agent_name = arg_text(call.input, "agent");
        std::string task = arg_text(call.input, "task");
        int found = agent_find(agents, agent_name);
        if (found < 0) {
            return text_result(call.id, call.name, "no such agent: " + agent_name);
        }
        return text_result(call.id, call.name,
                           run_sub_agent(gateway, agents, agents[static_cast<std::size_t>(found)],
                                         task));
    }

    if (std::optional<ToolResult> file = run_file_tool(call)) {
        return *file;
    }

    if (std::optional<std::string> remote = tunneled_tool(call)) {
        return text_result(call.id, call.name, *remote);
    }

    if (call.name == "list_skills") {
        std::string project = arg_text(call.input, "project");
        return text_result(call.id, call.name,
                           local_list_skills(project.empty() ? routed_folder() : resolve_path(project)));
    }

    if (call.name == "get_time") {
        json out = {{"unix_millis", unix_millis()}};
        return text_result(call.id, call.name, out.dump());
    }

    if (std::optional<std::string> output = run_command_tool(call.name, call.input)) {
        return text_result(call.id, call.name, *output);
    }

    return text_result(call.id, call.name, "unknown tool: " + call.name);
}

}  // namespace

std::optional<std::string> run_command_tool(const std::string &name, const std::string &input) {
    if (name == "command") {
        CommandOutcome outcome = run_command(in_folder(arg_text(input, "command")));
        return "exit " + std::to_string(outcome.exit) + "\n" + outcome.output;
    }

    if (name == "background_command") {
        long long handle = background_store().start(in_folder(arg_text(input, "command")));
        json out = {{"handle", handle}, {"note", "started; Harmony will notify you when it finishes"}};
        return out.dump();
    }

    if (name == "check_command") {
        long long handle = arg_int(input, "handle");
        std::optional<BackgroundCommand> entry = background_store().take_if_finished(handle);
        if (!entry) {
            return "still running";
        }
        return command_result(*entry);
    }

    if (name == "wait_background") {
        long long handle = arg_int(input, "handle");
        std::optional<BackgroundCommand> entry = background_store().wait_and_take(handle);
        if (!entry) {
            return "Stopped by the person while waiting for the background command.";
        }
        return command_result(*entry);
    }

    return std::nullopt;
}

}  // namespace harmony
