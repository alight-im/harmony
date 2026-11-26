#include "harmony/gateway.h"

#include <string>
#include <utility>

namespace harmony {
namespace {

bool starts_with(const std::string &text, const char *prefix) {
    return text.rfind(prefix, 0) == 0;
}

// The provider a bare model name belongs to, or empty when it could be anyone's.
std::string provider_for_model(const std::string &model) {
    if (model.find('/') != std::string::npos) {
        return "openrouter";
    }
    if (starts_with(model, "claude-")) {
        return "anthropic";
    }
    if (starts_with(model, "gpt-") || starts_with(model, "o1") || starts_with(model, "o3") ||
        starts_with(model, "o4") || starts_with(model, "chatgpt")) {
        return "openai";
    }
    return "";
}

}  // namespace

std::string ai_error_text(const AIError &error) {
    switch (error.kind) {
    case AIError::Kind::NoRoute:
        return "no configured provider serves this model -- add a key to ~/.harmony/auth.toml";
    case AIError::Kind::Transport:
        return "the service was not reached: " + error.detail;
    case AIError::Kind::Status:
        return "the service answered " + std::to_string(error.status) +
               (error.detail.empty() ? "" : ": " + error.detail);
    case AIError::Kind::ServiceError:
        return "the service refused: " + error.detail;
    case AIError::Kind::Malformed:
        return "the answer could not be read: " + error.detail;
    }
    return error.detail;
}

bool ai_error_transient(const AIError &error) {
    switch (error.kind) {
    case AIError::Kind::Transport:
        return true;
    case AIError::Kind::Status:
        if (error.code == "provider_auth" || error.code == "invalid_request") {
            return false;
        }
        return error.status == 408 || error.status == 429 || error.status >= 500;
    case AIError::Kind::ServiceError: {
        // Codes the gateway passes on for a stream that failed partway:
        // Anthropic's error types, OpenAI's, and its own.
        static const char *const transient[] = {
            "overloaded_error", "api_error",     "rate_limit_error",    "server_error",
            "rate_limited",     "upstream_error", "upstream_unreachable", "stream_ended",
            "internal_error",   "timeout_error",
        };
        for (const char *code : transient) {
            if (error.code == code) {
                return true;
            }
        }
        return error.code.empty() && error.detail == "Overloaded";
    }
    case AIError::Kind::NoRoute:
    case AIError::Kind::Malformed:
        return false;
    }
    return false;
}

namespace {

// The plain sentence for the chat, then what the provider actually said, so
// a refusal or a real outage isn't hidden behind "try again".
std::string ai_error_summary(const AIError &error) {
    if (error.kind == AIError::Kind::ServiceError) {
        return "The provider stopped this reply.";
    }
    if (error.kind == AIError::Kind::Status) {
        if (error.code == "provider_auth") {
            return "This model's sign-in has expired. Pick another model until it's signed in again.";
        }
        if (error.status == 429) {
            return "This model is busy right now. Try again in a moment.";
        }
        if (error.status == 400 || error.status == 413) {
            return "This model couldn't take the conversation as it is. Try a shorter message or another model.";
        }
        if (error.status < 500) {
            return "This model isn't available right now. Pick another one or try again later.";
        }
    }
    if (error.kind == AIError::Kind::NoRoute) {
        return "This model isn't available right now. Pick another one.";
    }
    return "The model didn't answer. Try again.";
}

}  // namespace

std::string ai_error_message(const AIError &error) {
    std::string summary = ai_error_summary(error);
    std::string detail = error.detail;
    if (detail.size() > 400) {
        detail = detail.substr(0, 400) + "…";
    }
    if (error.kind == AIError::Kind::Status) {
        detail = std::to_string(error.status) + (detail.empty() ? "" : ": " + detail);
    }
    return detail.empty() ? summary : summary + "\n\n" + detail;
}

void Gateway::add(std::unique_ptr<Backend> backend) {
    backends_.push_back(std::move(backend));
}

const Backend *Gateway::backend(const std::string &name) const {
    for (const auto &candidate : backends_) {
        if (candidate->name() == name) {
            return candidate.get();
        }
    }
    return nullptr;
}

const Backend *Gateway::route(const Request &request) const {
    if (!request.provider.empty()) {
        return backend(request.provider);
    }
    if (const Backend *owner = backend(provider_for_model(request.model))) {
        return owner;
    }
    // A model named without its provider, which the provider does not serve
    // directly: OpenRouter serves nearly every model under a vendor prefix.
    return backends_.empty() ? nullptr : backends_.front().get();
}

GenerateResult Gateway::generate(const Request &request, const StreamEvents *events) const {
    const Backend *target = route(request);
    if (!target) {
        return {false, {}, {AIError::Kind::NoRoute, request.provider, 0}, false};
    }
    return target->generate(request, events);
}

std::string Gateway::default_provider() const {
    return backends_.empty() ? "" : backends_.front()->name();
}

std::string Gateway::default_model() const {
    return backends_.empty() ? "" : backends_.front()->default_model();
}

std::string Gateway::usable_model(const std::string &model) const {
    std::string owner = provider_for_model(model);
    if (!model.empty() && !backends_.empty() && (owner.empty() || backend(owner))) {
        return model;
    }
    return default_model();
}

Gateway build_gateway(const AuthKeys &keys) {
    Gateway gateway;
    auto setting = [](const std::map<std::string, std::string> &values, const char *section) {
        auto found = values.find(section);
        return found == values.end() ? std::string() : found->second;
    };
    if (!keys.gateway.empty()) {
        gateway.add(harmony_gateway_backend(keys.gateway, setting(keys.base_urls, "gateway"),
                                           setting(keys.models, "gateway")));
    }
    if (!keys.openrouter.empty()) {
        gateway.add(open_router_backend(keys.openrouter, setting(keys.base_urls, "openrouter"),
                                        setting(keys.models, "openrouter")));
    }
    if (!keys.anthropic.empty()) {
        gateway.add(anthropic_backend(keys.anthropic, setting(keys.base_urls, "anthropic"),
                                      setting(keys.models, "anthropic")));
    }
    if (!keys.openai.empty()) {
        gateway.add(openai_backend(keys.openai, setting(keys.base_urls, "openai"),
                                   setting(keys.models, "openai")));
    }
    return gateway;
}

}  // namespace harmony
