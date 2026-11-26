#include "harmony/compaction.h"

#include <algorithm>
#include <cstdio>
#include <iterator>
#include <optional>
#include <string>

#include "harmony/gateway.h"

namespace harmony {
namespace {

// Codex's compaction prompt (codex-rs/prompts/templates/compact/prompt.md). The
// prompt extracted from OpenAI's server-side compact() matches it word for word.
constexpr const char *compaction_prompt =
    "You are performing a CONTEXT CHECKPOINT COMPACTION. Create a handoff summary for another LLM "
    "that will resume the task.\n"
    "\n"
    "Include:\n"
    "- Current progress and key decisions made\n"
    "- Important context, constraints, or user preferences\n"
    "- What remains to be done (clear next steps)\n"
    "- Any critical data, examples, or references needed to continue\n"
    "\n"
    "Be concise, structured, and focused on helping the next LLM seamlessly continue the work.";

// The folded turns as text, with every call's arguments and every result in
// full, for a model that takes no tool exchanges without tools on offer.
std::string full_transcript(const std::vector<Message> &messages) {
    std::string text;
    for (const Message &message : messages) {
        switch (message.role) {
            case Role::System:
                text += "System: " + message.content + "\n\n";
                break;
            case Role::User:
                text += "User: " + message.content + "\n\n";
                break;
            case Role::Assistant:
                for (const Output &output : message.outputs) {
                    if (output.kind == Output::Kind::Text) {
                        text += "Assistant: " + output.text + "\n\n";
                    } else if (output.kind == Output::Kind::Call) {
                        text += "Assistant called " + output.call.name + ": " + output.call.input + "\n\n";
                    }
                }
                break;
            case Role::Tool:
                for (const ToolResult &result : message.results) {
                    text += "Result of " + result.name + (result.failed ? " (failed): " : ": ") +
                            (result.failed ? result.error : result.output) + "\n\n";
                }
                break;
        }
    }
    return text;
}

std::optional<std::string> summarize(const Gateway &gateway, const TurnModel &compactor,
                                     std::vector<Message> messages, const std::string &reasoning) {
    Message system;
    system.role = Role::System;
    system.content = compaction_prompt;
    Request request;
    request.provider = compactor.provider;
    request.model = compactor.model;
    request.reasoning = reasoning;
    request.messages.push_back(std::move(system));
    request.messages.insert(request.messages.end(), std::make_move_iterator(messages.begin()),
                            std::make_move_iterator(messages.end()));
    GenerateResult result = gateway.generate(request);
    if (!result.ok) {
        std::fprintf(stderr, "harmony-core: compaction with %s/%s at %s reasoning failed: %s\n",
                     compactor.provider.c_str(), compactor.model.c_str(),
                     reasoning.empty() ? "default" : reasoning.c_str(), ai_error_text(result.error).c_str());
        return std::nullopt;
    }
    std::string summary = first_text(result.response.outputs);
    if (summary.empty()) {
        return std::nullopt;
    }
    return summary;
}

// The whole folded history goes to the compactor as it stands. A provider that
// refuses tool exchanges without tools on offer gets the same turns as one
// transcript, and a model without xhigh gets its default reasoning.
std::optional<std::string> summarize_history(const Gateway &gateway, const TurnModel &compactor,
                                             const std::vector<Message> &folded) {
    if (std::optional<std::string> summary = summarize(gateway, compactor, folded, "xhigh")) {
        return summary;
    }
    std::vector<Message> transcript = {user_message(full_transcript(folded))};
    if (std::optional<std::string> summary = summarize(gateway, compactor, transcript, "xhigh")) {
        return summary;
    }
    return summarize(gateway, compactor, transcript, "");
}

}  // namespace

TurnModel compaction_model(const Gateway &gateway, const std::string &provider, const std::string &model) {
    if (model.empty() || (!provider.empty() && !gateway.backend(provider))) {
        return {gateway.default_provider(), gateway.default_model(), ""};
    }
    return {provider, model, ""};
}

int history_chars(const std::vector<Message> &history) {
    std::size_t total = 0;
    for (const Message &message : history) {
        total += message.content.size();
        for (const Output &output : message.outputs) {
            total += output.text.size() + output.call.name.size() +
                     output.call.input.size();
        }
        for (const ToolResult &result : message.results) {
            total += result.output.size() + result.error.size();
        }
    }
    return static_cast<int>(total);
}

std::string first_text(const std::vector<Output> &outputs) {
    std::string text;
    for (const Output &output : outputs) {
        if (output.kind == Output::Kind::Text) {
            text += output.text;
        }
    }
    return text;
}

bool history_compacted(const std::vector<Message> &history) {
    for (const Message &message : history) {
        if (message.role == Role::User && message.content.rfind(compaction_summary_prefix, 0) == 0) {
            return true;
        }
    }
    return false;
}

bool compact_session(const Gateway &gateway, Session &session, const TurnModel &compactor) {
    if (history_chars(session.history) <= compaction_char_budget &&
        session.prompt_tokens <= compaction_token_budget) {
        return false;
    }
    if (static_cast<int>(session.history.size()) <= compaction_keep_recent) {
        return false;
    }

    // The kept tail opens on the person's message or on an assistant step, so
    // a long work turn folds partway through. Starting on tool results would
    // hand the model results for calls it never sees.
    std::size_t split_at = session.history.size() - compaction_keep_recent;
    while (split_at < session.history.size() && session.history[split_at].role == Role::Tool) {
        ++split_at;
    }
    if (split_at == 0 || split_at >= session.history.size()) {
        return false;
    }
    std::vector<Message> folded(session.history.begin(), session.history.begin() + split_at);
    std::optional<std::string> summary = summarize_history(gateway, compactor, folded);
    if (!summary) {
        return false;
    }

    // The person's own requests stay word for word, newest first within
    // Codex's budget, ahead of the summary; earlier summaries fold into it.
    std::vector<Message> requests;
    std::size_t room = compaction_user_char_budget;
    for (auto message = folded.rbegin(); message != folded.rend() && room > 0; ++message) {
        if (message->role != Role::User || message->content.rfind(compaction_summary_prefix, 0) == 0) {
            continue;
        }
        Message kept = *message;
        if (kept.content.size() > room) {
            kept.content = kept.content.substr(0, room) + "…";
        }
        room -= std::min(room, message->content.size());
        requests.push_back(std::move(kept));
    }

    std::vector<Message> rebuilt(std::make_move_iterator(requests.rbegin()),
                                 std::make_move_iterator(requests.rend()));
    rebuilt.push_back(user_message(compaction_summary_prefix + *summary));
    for (std::size_t index = split_at; index < session.history.size(); ++index) {
        rebuilt.push_back(session.history[index]);
    }
    std::size_t rebuilt_count = rebuilt.size();
    session.history = std::move(rebuilt);
    session.prompt_tokens = 0;
    std::fprintf(stderr, "harmony-ai-harness: compacted conversation to %zu messages\n",
                 rebuilt_count);
    return true;
}

}  // namespace harmony
