#ifndef HARMONY_MODEL_NAMES_H
#define HARMONY_MODEL_NAMES_H

#include <string>
#include <vector>

namespace harmony {

// "anthropic:claude-opus-5-5" becomes "Claude Opus 5.5", "codex:gpt-5.6-sol" "GPT-5.6 Sol".
std::string pretty_model_name(const std::string &id);
// The vendor group a model is listed under, e.g. "Anthropic", or "Other".
std::string model_group(const std::string &vendor, const std::string &id);
// Whether a model answers chats, rather than making speech, images, music, or embeddings.
bool chat_capable(const std::string &id);
// Whether a vendor group is offered at all.
bool listed_group(const std::string &group);
// For each name, whether it is the newest of its line: "Claude Opus 5.5" beats
// "Claude Opus 4.8", "GPT-6 Sol" beats "GPT-5.6 Sol". Names without a version stay.
std::vector<bool> newest_of_each_line(const std::vector<std::string> &names);

}  // namespace harmony

#endif
