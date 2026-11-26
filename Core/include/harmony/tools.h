// The tools the harness offers the model, and how it runs one. Ported from
// ai-harness Tools.kira. Every tool is an entry in `agent_tools` and an arm in
// `run_tool`, doing its work through the C++ standard library and the shell.
#ifndef HARMONY_TOOLS_H
#define HARMONY_TOOLS_H

#include <optional>
#include <string>
#include <vector>

#include "harmony/gateway.h"
#include "harmony/message.h"
#include "harmony/subagent.h"

namespace harmony {

// Every tool an agent may call this turn. `depth` is how far down the delegation
// this agent is: only the top (depth 0) is offered `spawn_agent`.
// `model` picks the edit tools its family is trained on.
std::vector<ToolDef> agent_tools(const std::vector<AgentDef> &agents, int depth,
                                 const std::string &model);

// Whether the model asked to run a tool.
bool outputs_have_call(const std::vector<Output> &outputs);

// Runs the tool a call named and answers with the result to hand back.
// `gateway`/`agents`/`depth` are here for `spawn_agent`; other tools ignore them.
ToolResult run_tool(const ToolCall &call, const Gateway &gateway,
                    const std::vector<AgentDef> &agents, int depth);

// Runs a shell command where the turn's tools run, answering "exit N" and its
// output.
std::string run_routed_command(const std::string &command);

struct BackgroundCommandResult {
    long long handle = 0;
    std::string output;
};

// Answers when a background command finishes, or nullopt while it is running.
// These helpers use the turn's routed computer when Work is tunneled.
std::optional<BackgroundCommandResult> poll_background_command(long long handle);
std::optional<BackgroundCommandResult> wait_background_command(long long handle);

// Runs `command`, `background_command` or `check_command` on this machine, in
// the turn's folder, answering its output; nullopt for any other tool.
std::optional<std::string> run_command_tool(const std::string &name, const std::string &input);

// A string / integer argument, read from the call's JSON arguments.
std::string arg_text(const std::string &input, const std::string &name);
long long arg_int(const std::string &input, const std::string &name);

}  // namespace harmony

#endif
