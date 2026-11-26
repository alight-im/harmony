#ifndef HARMONY_SUBAGENT_H
#define HARMONY_SUBAGENT_H

// Sub-agents: the model delegates a scoped task to a specialized agent that runs
// with its OWN context and tool loop and reports one result back. Ported from
// ai-harness SubAgent.kira.
//
// An agent is defined by a TOML file under `~/.harmony/agents/` (name,
// description, developer_instructions). Two built-ins ship so the feature works
// with no config. A sub-agent runs the same tools minus `spawn_agent`, so a
// delegation cannot recurse without end (subAgentMaxDepth = 1).

#include <string>
#include <vector>

namespace harmony {

class Gateway;

inline constexpr int sub_agent_max_depth = 1;

struct AgentDef {
    std::string name;
    std::string description;
    std::string instructions;
};

// The built-ins, then any the user defined under `~/.harmony/agents/`.
std::vector<AgentDef> load_agents();

// One agent definition file (`key = "value"` lines).
AgentDef parse_agent_def(const std::string &text);

// The index of a named agent, or -1.
int agent_find(const std::vector<AgentDef> &agents, const std::string &name);

// Runs a sub-agent to completion on its task and returns its final answer.
std::string run_sub_agent(const Gateway &gateway, const std::vector<AgentDef> &agents,
                          const AgentDef &def, const std::string &task);

}  // namespace harmony

#endif
