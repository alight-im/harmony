#include "harmony/agent.h"

#include <algorithm>
#include <chrono>
#include <iostream>
#include <iterator>
#include <optional>
#include <string>
#include <thread>

#include "harmony/cancel.h"
#include "harmony/compaction.h"
#include "harmony/file_tools.h"
#include "harmony/message.h"
#include "harmony/tools.h"
#include "third_party/nlohmann/json.hpp"

namespace harmony {
namespace {

std::string visible_tool_kind(const ToolCall &call) {
    return call.name == "spawn_agent" ? "agent" : "tool";
}

std::string visible_tool_name(const ToolCall &call) {
    if (call.name == "spawn_agent") {
        std::string name = arg_text(call.input, "agent");
        return name.empty() ? "sub-agent" : name;
    }
    return call.name;
}

std::string visible_tool_detail(const ToolCall &call) {
    if (call.name == "spawn_agent") {
        return arg_text(call.input, "task");
    }
    if (std::string file = file_tool_detail(call); !file.empty()) {
        return file;
    }
    if (call.name == "command" || call.name == "background_command") {
        return arg_text(call.input, "command");
    }
    if (call.name == "check_command") {
        return "background command " + std::to_string(arg_int(call.input, "handle"));
    }
    if (call.name == "get_time") {
        return "Read the current time";
    }
    return "";
}

// Arguments that do not parse were usually cut off by the provider's output
// limit. Running the tool would only report a missing field and send the model
// looking for the wrong problem.
std::optional<ToolResult> unreadable_arguments(const ToolCall &call) {
    if (!nlohmann::json::parse(call.input, nullptr, false).is_discarded()) {
        return std::nullopt;
    }
    ToolResult result;
    result.call_id = call.id;
    result.name = call.name;
    result.failed = true;
    result.error = "The arguments are not valid JSON, most likely cut off by the output limit. "
                   "Call the tool again with shorter arguments, splitting large content across "
                   "several calls if the tool allows it.";
    return result;
}

std::optional<long long> background_handle(const ToolResult &result) {
    nlohmann::json parsed = nlohmann::json::parse(result.output, nullptr, false);
    if (!parsed.is_object() || !parsed.contains("handle") ||
        !parsed["handle"].is_number_integer()) {
        return std::nullopt;
    }
    return parsed["handle"].get<long long>();
}

bool remove_background_handle(std::vector<long long> &handles, long long handle) {
    auto found = std::find(handles.begin(), handles.end(), handle);
    if (found == handles.end()) {
        return false;
    }
    handles.erase(found);
    return true;
}

bool collect_background_completions(std::vector<long long> &handles,
                                    std::vector<Message> &notices) {
    std::string completed;
    for (auto it = handles.begin(); it != handles.end();) {
        std::optional<BackgroundCommandResult> result = poll_background_command(*it);
        if (!result) {
            ++it;
            continue;
        }
        completed += "\nBackground command " + std::to_string(result->handle) +
                     " finished. Its result is:\n" + result->output + "\n";
        it = handles.erase(it);
    }
    if (completed.empty()) {
        return false;
    }
    Message notice;
    notice.role = Role::System;
    notice.content = "Background command completion reminder:" + completed;
    notices.push_back(std::move(notice));
    return true;
}

std::vector<ToolResult> run_visible_tool_calls(const std::vector<Output> &outputs,
                                               const Gateway &gateway,
                                               const std::vector<AgentDef> &agents,
                                               TurnSink &sink, const TurnTools *extra) {
    std::vector<ToolResult> results;
    for (const Output &output : outputs) {
        if (output.kind != Output::Kind::Call) {
            continue;
        }
        std::string kind = visible_tool_kind(output.call);
        std::string name = visible_tool_name(output.call);
        std::string detail = visible_tool_detail(output.call);
        if (sink.cancelled()) {
            ToolResult skipped;
            skipped.call_id = output.call.id;
            skipped.name = output.call.name;
            skipped.failed = true;
            skipped.error = "Stopped by the person before it ran.";
            results.push_back(std::move(skipped));
            continue;
        }
        sink.tool_started(output.call, kind, name, detail);
        std::optional<ToolResult> own = unreadable_arguments(output.call);
        if (!own && extra && extra->run) {
            own = extra->run(output.call);
        }
        if (!own && extra && !extra->host) {
            own = ToolResult{};
            own->call_id = output.call.id;
            own->name = output.call.name;
            own->failed = true;
            own->error = "There is no tool named " + output.call.name + ".";
        }
        results.push_back(own ? std::move(*own) : run_tool(output.call, gateway, agents, 0));
        sink.tool_finished(output.call, results.back(), kind, name, detail);
    }
    return results;
}

// A stopped request may end inside a tool call; keep only what can be sent
// back to a model: its text and reasoning.
std::vector<Output> without_calls(const std::vector<Output> &outputs) {
    std::vector<Output> kept;
    for (const Output &output : outputs) {
        if (output.kind != Output::Kind::Call) {
            kept.push_back(output);
        }
    }
    return kept;
}

// How long to wait before each new try after a temporary failure. A provider
// that is overloaded often stays so for a minute or two, and one failed
// request shouldn't end a work turn that has run for half an hour.
constexpr int retry_waits_ms[] = {2000, 4000, 8000, 15000, 30000, 60000, 60000, 60000};

// Sleeps for `ms`, waking early when the person stops the turn. Answers
// whether the turn is still going.
bool wait_unless_cancelled(TurnSink &sink, int ms) {
    for (int waited = 0; waited < ms; waited += 100) {
        if (sink.cancelled()) {
            return false;
        }
        std::this_thread::sleep_for(std::chrono::milliseconds(100));
    }
    return !sink.cancelled();
}

// One model request, sent again while it fails in a way that may pass.
GenerateResult generate_with_retries(const Gateway &gateway, const Request &request,
                                     const StreamEvents &events, const TurnModel &model,
                                     TurnSink &sink) {
    for (std::size_t attempt = 0;; ++attempt) {
        GenerateResult result = gateway.generate(request, &events);
        sink.used(result.response.usage);
        if (result.ok || !ai_error_transient(result.error) || attempt >= std::size(retry_waits_ms)) {
            return result;
        }
        int wait = retry_waits_ms[attempt];
        std::cerr << "harmony-core: " << model.provider << "/" << model.model << ": "
                  << ai_error_text(result.error) << "; trying again in " << wait / 1000 << "s\n";
        // Drop what the failed try streamed; the next try streams it anew.
        sink.saved();
        if (!wait_unless_cancelled(sink, wait)) {
            GenerateResult stopped;
            stopped.ok = true;
            stopped.cancelled = true;
            return stopped;
        }
    }
}

}  // namespace

std::string remember(Session &session, Message message, Store *store, const std::string &model,
                     MessageStatus status) {
    std::string id;
    if (store && !session.stored.empty()) {
        std::optional<StoredMessage> stored =
            store->append_message(session.stored, session.leaf, message, model, status);
        if (stored) {
            session.leaf = stored->id;
            id = stored->id;
        } else {
            std::cerr << "harmony-core: could not store a message of " << session.stored << "\n";
        }
    }
    if (status != MessageStatus::Failed) {
        session.history.push_back(std::move(message));
    }
    return id;
}

TurnOutcome run_agent(const Gateway &gateway, Session &session, const TurnModel &model,
                      const std::vector<AgentDef> &agents, TurnSink &sink, Store *store,
                      const std::vector<Message> &preamble, const TurnTools *extra) {
    CancelScope cancel_scope([&sink] { return sink.cancelled(); });
    const TurnModel compactor = compaction_model(gateway, model.compactor_provider, model.compactor_model);

    TurnOutcome outcome;
    auto note_stored = [&](const std::string &id) {
        if (outcome.first_stored.empty()) {
            outcome.first_stored = id;
        }
    };
    StreamEvents events;
    events.text = [&](const std::string &piece) { sink.text(piece); };
    events.reasoning = [&](const std::string &piece) { sink.reasoning(piece); };
    events.cancelled = [&]() { return sink.cancelled(); };
    std::vector<long long> background_handles;
    std::vector<Message> background_notices;

    // No cap on rounds: long work turns run until the model answers or the
    // person stops them. A cap ended 200-round turns mid-work with nothing
    // said.
    for (;;) {
        // Weighed before every call, so a long work turn folds where it passes
        // the budget rather than only between turns.
        compact_session(gateway, session, compactor);
        Request request;
        request.provider = model.provider;
        request.model = model.model;
        request.reasoning = model.reasoning;
        request.messages = preamble;
        request.messages.insert(request.messages.end(), background_notices.begin(),
                                background_notices.end());
        request.messages.insert(request.messages.end(), session.history.begin(),
                                session.history.end());
        request.tools = extra && !extra->host ? std::vector<ToolDef>{} : agent_tools(agents, 0, model.model);
        if (extra) {
            request.tools.insert(request.tools.end(), extra->definitions.begin(),
                                 extra->definitions.end());
        }

        GenerateResult result = generate_with_retries(gateway, request, events, model, sink);
        if (!result.ok) {
            outcome.end = TurnEnd::Failed;
            std::cerr << "harmony-core: " << model.provider << "/" << model.model << ": "
                      << ai_error_text(result.error) << "\n";
            outcome.error = ai_error_message(result.error);
            Output failure;
            failure.text = outcome.error;
            note_stored(remember(session, assistant_message({failure}), store, model.model,
                                 MessageStatus::Failed));
            sink.saved();
            return outcome;
        }
        if (result.cancelled) {
            std::vector<Output> kept = without_calls(result.response.outputs);
            if (!kept.empty()) {
                note_stored(remember(session, assistant_message(std::move(kept)), store,
                                     model.model, MessageStatus::Stopped));
                sink.saved();
            }
            outcome.end = TurnEnd::Cancelled;
            return outcome;
        }
        background_notices.clear();
        const Usage &usage = result.response.usage;
        if (!usage.empty()) {
            session.prompt_tokens = usage.input + usage.cache_read + usage.cache_write;
        }
        if (!result.response.model.empty() && result.response.model != model.model) {
            outcome.actual_model = result.response.model;
        }
        if (!outputs_have_call(result.response.outputs)) {
            bool newly_completed = collect_background_completions(background_handles,
                                                                   background_notices);
            if (newly_completed) {
                sink.saved();
                continue;
            }
            if (!background_handles.empty()) {
                sink.saved();
                std::optional<BackgroundCommandResult> completed =
                    wait_background_command(background_handles.front());
                if (sink.cancelled()) {
                    note_stored(remember(session, assistant_message(result.response.outputs), store,
                                         model.model, MessageStatus::Stopped));
                    sink.saved();
                    outcome.end = TurnEnd::Cancelled;
                    return outcome;
                }
                if (completed) {
                    remove_background_handle(background_handles, completed->handle);
                    Message notice;
                    notice.role = Role::System;
                    notice.content = "Background command completion reminder:\nBackground command " +
                                     std::to_string(completed->handle) + " finished. Its result is:\n" +
                                     completed->output;
                    background_notices.push_back(std::move(notice));
                    collect_background_completions(background_handles, background_notices);
                    continue;
                }
            }
            note_stored(remember(session, assistant_message(result.response.outputs), store,
                                 model.model));
            sink.saved();
            return outcome;
        }
        std::vector<ToolResult> results =
            run_visible_tool_calls(result.response.outputs, gateway, agents, sink, extra);
        std::size_t result_index = 0;
        for (const Output &output : result.response.outputs) {
            if (output.kind != Output::Kind::Call || result_index >= results.size()) {
                continue;
            }
            const ToolResult &tool_result = results[result_index++];
            if (output.call.name == "background_command" && !tool_result.failed) {
                if (std::optional<long long> handle = background_handle(tool_result)) {
                    background_handles.push_back(*handle);
                }
            } else if (output.call.name == "check_command" &&
                       tool_result.output != "still running") {
                remove_background_handle(background_handles,
                                         arg_int(output.call.input, "handle"));
            }
        }
        note_stored(remember(session, assistant_message(result.response.outputs), store,
                             model.model));
        remember(session, tool_results_message(std::move(results)), store, "");
        sink.saved();
        if (sink.cancelled()) {
            outcome.end = TurnEnd::Cancelled;
            return outcome;
        }
        collect_background_completions(background_handles, background_notices);
    }
}

}  // namespace harmony
