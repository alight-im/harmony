#include "harmony/reasoning_transfer.h"

#include <algorithm>
#include <cctype>

namespace harmony {
namespace {

bool open_weight_model(const std::string &provider, const std::string &model) {
    if (provider == "gateway" || provider == "anthropic") {
        return false;
    }
    std::string name = model;
    std::transform(name.begin(), name.end(), name.begin(),
                   [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
    for (const char *family : {"deepseek", "meta-llama", "llama", "qwen", "mistral", "mixtral",
                               "gemma", "phi-", "gpt-oss", "nemotron", "kimi-k2", "glm-4", "glm-5",
                               "minimax-m2", "01-ai/yi"}) {
        if (name.find(family) != std::string::npos) {
            return true;
        }
    }
    return false;
}

bool signature_api(const std::string &provider, const std::string &origin) {
    return (provider == "gateway" && origin == "responses") ||
           (provider == "anthropic" && (origin == "anthropic" || origin.empty()));
}

bool full_reasoning(const Output &output) {
    return output.full_reasoning || (output.origin.empty() && !output.text.empty());
}

}  // namespace

bool model_accepts_plain_reasoning(const std::string &provider, const std::string &model) {
    return open_weight_model(provider, model);
}

Message reasoning_for_model(const Message &message, const std::string &source_model,
                            const std::string &target_provider, const std::string &target_model) {
    if (message.role != Role::Assistant) {
        return message;
    }

    Message prepared = message;
    prepared.outputs.clear();
    bool same_model = !source_model.empty() && source_model == target_model;
    bool accepts_plain = model_accepts_plain_reasoning(target_provider, target_model);
    for (Output output : message.outputs) {
        if (output.kind != Output::Kind::Reason) {
            prepared.outputs.push_back(std::move(output));
            continue;
        }

        if (same_model && !output.signature.empty() && signature_api(target_provider, output.origin)) {
            prepared.outputs.push_back(std::move(output));
            continue;
        }
        if (full_reasoning(output) && accepts_plain && !output.text.empty()) {
            output.signature.clear();
            output.origin.clear();
            output.full_reasoning = true;
            prepared.outputs.push_back(std::move(output));
        }
    }
    return prepared;
}

}  // namespace harmony
