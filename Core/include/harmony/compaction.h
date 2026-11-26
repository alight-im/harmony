// Keeping a long conversation inside the model's context. When a conversation's
// history passes a budget, the older turns are folded into one model-written
// summary and the recent tail kept in full. The older turns go whole to the
// compactor model, at xhigh reasoning with no tools, under Codex's compaction
// prompt; the summary returns under Codex's handoff prefix, after the person's
// own earlier requests, which stay word for word as in Codex. A failed
// summarize changes nothing. Ported from ai-harness Compaction.kira.
#ifndef HARMONY_COMPACTION_H
#define HARMONY_COMPACTION_H

#include <string>
#include <vector>

#include "harmony/agent.h"
#include "harmony/message.h"
#include "harmony/session.h"

namespace harmony {

// Roughly four characters a token: history is folded only past about 325k
// tokens. Folding rewrites the prompt's start, which costs a summary call and
// the provider's cache, so it stays rare.
inline constexpr int compaction_token_budget = 325000;
inline constexpr int compaction_char_budget = compaction_token_budget * 4;
inline constexpr int compaction_keep_recent = 6;
// How much of the person's own earlier requests a fold keeps verbatim, newest
// first: Codex's 20k tokens.
inline constexpr int compaction_user_char_budget = 20000 * 4;
inline constexpr int compaction_chars_per_token = 4;
// The opening of the message a fold leaves in place of the older turns: Codex's
// handoff prompt (codex-rs/prompts/templates/compact/summary_prefix.md), which
// matches the one extracted from OpenAI's server-side compact() word for word.
inline constexpr const char *compaction_summary_prefix =
    "Another language model started to solve this problem and produced a summary of its thinking "
    "process. You also have access to the state of the tools that were used by that language model. "
    "Use this to build on the work that has already been done and avoid duplicating work. Here is the "
    "summary produced by the other language model, use the information in this summary to assist "
    "with your own analysis:\n";

// The characters of history compaction weighs against its budget: text, call
// arguments and results. Reasoning signatures are opaque and priced unlike
// their length, so the last prompt's real size covers them.
int history_chars(const std::vector<Message> &history);

// The model that folds history: the given route when this gateway can serve
// it, else the gateway's default.
TurnModel compaction_model(const Gateway &gateway, const std::string &provider, const std::string &model);

// Whether a history already holds a fold's summary.
bool history_compacted(const std::vector<Message> &history);

// Summarizes a session's older turns with `compactor` when it has grown past
// the budget, weighed by its characters or by the session's last prompt.
// True when it folded.
bool compact_session(const Gateway &gateway, Session &session, const TurnModel &compactor);

// The text of the first (and usually only) text output.
std::string first_text(const std::vector<Output> &outputs);

}  // namespace harmony

#endif
