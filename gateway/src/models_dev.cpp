#include "models_dev.h"

#include <mutex>
#include <string>
#include <unordered_map>

#include "json.h"

namespace gateway {
namespace {

constexpr std::int64_t models_dev_ttl_ms = 6 * 60 * 60 * 1000;

std::mutex mutex;
std::unordered_map<std::string, Reasoning> reasoning;
std::unordered_map<std::string, Protocol> protocols;
std::int64_t fetched_at = 0;

// Anthropic and the ChatGPT subscription list their own levels.
bool takes_effort(const ProviderSpec &spec) {
    return !spec.codex && spec.protocol != Protocol::Anthropic &&
           (spec.protocol == Protocol::Responses || !spec.reasoning_param.empty());
}

std::string_view models_dev_name(const ProviderSpec &spec) {
    return spec.name == "zhipu" ? "zhipuai" : std::string_view(spec.name);
}

// An effort list names the levels, where null or "none" turns reasoning off.
// A token budget is reached through the usual three levels. A toggle alone
// has no effort to send, so the model gets none.
Reasoning read_options(Element options) {
    Reasoning out;
    out.known = true;
    bool off = false;
    bool effort = false;
    bool budget = false;
    for (Element option : options.get_array()) {
        std::string_view type = text(option, "type");
        Element values;
        if (type == "toggle") {
            off = true;
        } else if (type == "budget_tokens") {
            budget = true;
        } else if (type == "effort" && member(option, "values", values) && values.is_array()) {
            effort = true;
            for (Element value : values.get_array()) {
                std::string_view level;
                if (value.is_null() || value.get_string().get(level) != simdjson::SUCCESS || level == "none") {
                    off = off || value.is_null() || level == "none";
                    continue;
                }
                out.efforts.emplace_back(level);
            }
        }
    }
    if (!effort && budget) {
        out.efforts = {"low", "medium", "high"};
    }
    out.always = !off && !out.efforts.empty();
    return out;
}

}  // namespace

bool models_dev_stale(std::int64_t now) {
    std::lock_guard lock(mutex);
    return fetched_at == 0 || now - fetched_at > models_dev_ttl_ms;
}

void read_models_dev(std::string_view body) {
    simdjson::dom::parser parser;
    simdjson::dom::object providers;
    if (parser.parse(body).get(providers) != simdjson::SUCCESS) {
        return;
    }
    std::unordered_map<std::string, Reasoning> read;
    std::unordered_map<std::string, Protocol> apis;
    for (auto [provider, entry] : providers) {
        Element models;
        if (!member(entry, "models", models) || !models.is_object()) {
            continue;
        }
        for (auto [id, model] : models.get_object()) {
            std::string key = std::string(provider) + "/" + std::string(id);
            Element options;
            if (member(model, "reasoning_options", options) && options.is_array()) {
                read[key] = read_options(options);
            }
            Element sdk;
            if (member(model, "provider", sdk)) {
                std::string_view npm = text(sdk, "npm");
                if (npm == "@ai-sdk/openai") {
                    apis[key] = Protocol::Responses;
                } else if (npm == "@ai-sdk/anthropic") {
                    apis[key] = Protocol::Anthropic;
                }
            }
        }
    }
    std::lock_guard lock(mutex);
    reasoning = std::move(read);
    protocols = std::move(apis);
    fetched_at = now_ms();
}

std::optional<Protocol> models_dev_protocol(const ProviderSpec &spec, std::string_view model) {
    std::lock_guard lock(mutex);
    auto found = protocols.find(std::string(models_dev_name(spec)) + "/" + std::string(model));
    if (found == protocols.end()) {
        return std::nullopt;
    }
    return found->second;
}

void apply_models_dev(const Registry &registry, std::vector<ModelEntry> &models) {
    std::lock_guard lock(mutex);
    for (ModelEntry &model : models) {
        const Provider *provider = registry.provider(model.provider);
        if (!provider || !takes_effort(provider->spec)) {
            continue;
        }
        // A dated snapshot takes the levels of the model it snapshots.
        std::string key = std::string(models_dev_name(provider->spec)) + "/" + model.model;
        std::size_t slash = key.find('/');
        while (true) {
            if (auto found = reasoning.find(key); found != reasoning.end()) {
                model.reasoning = found->second;
                break;
            }
            std::size_t dash = key.rfind('-');
            if (dash == std::string::npos || dash <= slash) {
                break;
            }
            key.resize(dash);
        }
    }
}

}  // namespace gateway
