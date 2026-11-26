// The agent: what the harness does with a turn. A turn is a loop -- generate,
// and if the model asked for a tool, run it and generate again, until it answers
// with text. Ported from ai-harness Agent.kira. Everything the model does
// crosses the gateway; what the turn produces crosses a `TurnSink`, so the loop
// knows nothing of a wire or a socket.
#ifndef HARMONY_AGENT_H
#define HARMONY_AGENT_H

#include <functional>
#include <optional>
#include <string>
#include <vector>

#include "harmony/gateway.h"
#include "harmony/session.h"
#include "harmony/store.h"
#include "harmony/subagent.h"

namespace harmony {

// The most tool rounds one turn may take before the harness gives up. Coding
// work routinely takes dozens of reads, edits and builds.
// Sub-agents only; a chat turn has no cap.
inline constexpr int agent_tool_rounds = 200;

// Where a turn's output goes, as it happens.
class TurnSink {
public:
    virtual ~TurnSink() = default;
    virtual void text(const std::string &piece) = 0;
    virtual void reasoning(const std::string &piece) = 0;
    // A tool's lifecycle. `kind` is "tool" or "agent"; `name` and `detail` are
    // what a person sees.
    virtual void tool_started(const ToolCall &call, const std::string &kind,
                              const std::string &name, const std::string &detail) = 0;
    virtual void tool_finished(const ToolCall &call, const ToolResult &result,
                               const std::string &kind, const std::string &name,
                               const std::string &detail) = 0;
    // Non-blocking: whether the person stopped the turn.
    virtual bool cancelled() = 0;
    // A step of the turn was stored; what streamed so far is now in the store.
    virtual void saved() {}
    // What one request to the model used.
    virtual void used(const Usage &) {}
};

// Tools a front end adds to a turn beside the harness's own. `run` answers
// nullopt for a call that is not one of them.
struct TurnTools {
    std::vector<ToolDef> definitions;
    std::function<std::optional<ToolResult>(const ToolCall &)> run;
    // Whether the harness's own tools, which act on this machine, come too.
    bool host = true;
};

// Which model answers a turn, and how hard it thinks.
struct TurnModel {
    std::string provider;
    std::string model;
    std::string reasoning;
    // The model that folds the history when it grows too long: the account's
    // background model. Empty means the gateway's default.
    std::string compactor_provider = {};
    std::string compactor_model = {};
};

enum class TurnEnd {
    Finished,
    Cancelled,
    Failed,
};

struct TurnOutcome {
    TurnEnd end = TurnEnd::Finished;
    std::string error;
    // The first assistant message the turn stored, when it stored one.
    std::string first_stored;
    // When the provider fell back to a different model, the model that
    // actually served the response.
    std::string actual_model;
};

// Runs the agent loop on a session whose history ends with the person's
// message. `preamble` goes before the history on every request and is never
// kept. Every message the turn produces is added to the session and, when the
// session has a stored conversation, written to `store` under its leaf.
TurnOutcome run_agent(const Gateway &gateway, Session &session, const TurnModel &model,
                      const std::vector<AgentDef> &agents, TurnSink &sink, Store *store,
                      const std::vector<Message> &preamble = {},
                      const TurnTools *extra = nullptr);

// Adds a message to the session's history and, when the session is stored,
// writes it under the session's leaf. Answers the stored id, or empty.
std::string remember(Session &session, Message message, Store *store, const std::string &model,
                     MessageStatus status = MessageStatus::Complete);

}  // namespace harmony

#endif
