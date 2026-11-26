#include "catalog.h"

#include <algorithm>
#include <cctype>
#include <memory>

#include "json.h"
#include "models_dev.h"

namespace gateway {
namespace {

constexpr std::int64_t catalog_ttl_ms = 5 * 60 * 1000;

enum class Thinks { Always, Adaptive, Both, Budget };

struct Known {
    const char *model;
    std::int64_t max_output;
    Thinks thinks;
    const char *efforts;
};

constexpr const char *every_effort = "low medium high xhigh max";

constexpr Known claude_models[] = {
    {"claude-opus-5-5", 128000, Thinks::Always, every_effort},
    {"claude-fable-5-1", 128000, Thinks::Always, every_effort},
    {"claude-fable-5", 128000, Thinks::Always, every_effort},
    {"claude-opus-5", 128000, Thinks::Adaptive, every_effort},
    {"claude-opus-4-8", 128000, Thinks::Adaptive, every_effort},
    {"claude-opus-4-7", 128000, Thinks::Adaptive, every_effort},
    {"claude-sonnet-5", 128000, Thinks::Adaptive, every_effort},
    {"claude-sonnet-4-6", 64000, Thinks::Both, "low medium high max"},
    {"claude-opus-4-6", 128000, Thinks::Both, "low medium high max"},
    {"claude-opus-4-5", 64000, Thinks::Budget, "low medium high"},
    {"claude-sonnet-4-5", 64000, Thinks::Budget, ""},
    {"claude-haiku-4-5", 64000, Thinks::Budget, ""},
};

Reasoning known_reasoning(const Known &known) {
    Reasoning out;
    out.known = true;
    out.adaptive = known.thinks != Thinks::Budget;
    out.budget = known.thinks == Thinks::Both || known.thinks == Thinks::Budget;
    out.always = known.thinks == Thinks::Always;
    std::string_view rest = known.efforts;
    while (!rest.empty()) {
        std::size_t space = rest.find(' ');
        out.efforts.emplace_back(rest.substr(0, space));
        rest = space == std::string_view::npos ? std::string_view() : rest.substr(space + 1);
    }
    return out;
}

const Known *known_model(std::string_view model) {
    for (const Known &known : claude_models) {
        if (model.substr(0, std::string_view(known.model).size()) == known.model) {
            return &known;
        }
    }
    return nullptr;
}

bool supported(Element parent, const char *key) {
    Element child;
    return member(parent, key, child) && boolean(child, "supported", false);
}

// Anthropic lists each model's thinking modes and effort levels.
Reasoning claude_reasoning(Element entry) {
    Reasoning out;
    Element capabilities;
    Element thinking;
    if (!member(entry, "capabilities", capabilities) || !member(capabilities, "thinking", thinking)) {
        return out;
    }
    out.known = true;
    std::string_view id = text(entry, "id");
    const Known *known = known_model(id);
    out.always = known && known->thinks == Thinks::Always;
    if (!boolean(thinking, "supported", false)) {
        return out;
    }
    Element types;
    if (member(thinking, "types", types)) {
        out.adaptive = supported(types, "adaptive");
        out.budget = supported(types, "enabled");
    }
    Element effort;
    if (member(capabilities, "effort", effort) && boolean(effort, "supported", false)) {
        for (const char *level : {"low", "medium", "high", "xhigh", "max"}) {
            if (supported(effort, level)) {
                out.efforts.emplace_back(level);
            }
        }
    }
    return out;
}

// ChatGPT lists each model's reasoning levels; "ultra" is Codex's own
// delegation mode, not an API effort.
Reasoning codex_reasoning(Element entry) {
    Reasoning out;
    Element levels;
    if (!member(entry, "supported_reasoning_levels", levels) || !levels.is_array()) {
        return out;
    }
    out.known = out.always = true;
    for (Element level : levels.get_array()) {
        std::string_view effort = text(level, "effort");
        if (!effort.empty() && effort != "ultra") {
            out.efforts.emplace_back(effort);
        }
    }
    return out;
}

constexpr const char *codex_models[] = {"gpt-6-sol",   "gpt-6-astra", "gpt-6-luna",
                                        "gpt-5.6-sol", "gpt-5.6-terra", "gpt-5.6-luna",
                                        "gpt-5.5",     "gpt-5",       "gpt-5-codex"};

bool starts_with(std::string_view text, std::string_view prefix) {
    return text.substr(0, prefix.size()) == prefix;
}

bool openai_chat_model(std::string_view id) {
    bool family = starts_with(id, "gpt-") || starts_with(id, "codex") ||
                  (id.size() > 1 && id[0] == 'o' && std::isdigit(static_cast<unsigned char>(id[1])));
    for (std::string_view skip : {"audio", "realtime", "tts", "transcribe", "image", "search", "embedding"}) {
        if (id.find(skip) != std::string_view::npos) {
            return false;
        }
    }
    return family;
}

// What to ask a provider for its models.
Outbound listing(const Provider &provider, const Key &key) {
    const ProviderSpec &spec = provider.spec;
    Outbound out;
    out.method = "GET";
    out.timeout_seconds = 10;
    out.headers = {"Accept: application/json"};
    if (spec.protocol == Protocol::Anthropic) {
        out.url = spec.base_url + "/v1/models?limit=1000";
        out.headers.push_back("anthropic-version: 2023-06-01");
        if (key.oauth()) {
            out.headers.push_back("Authorization: Bearer " + key.secret());
            out.headers.push_back("anthropic-beta: oauth-2025-04-20");
        } else {
            out.headers.push_back("x-api-key: " + key.secret());
        }
        return out;
    }
    out.headers.push_back("Authorization: Bearer " + key.secret());
    if (spec.codex) {
        out.url = spec.base_url + "/models?client_version=" + codex_client_version;
        out.headers.push_back("chatgpt-account-id: " + key.account_id());
        out.headers.push_back("originator: codex_cli_rs");
    } else {
        out.url = spec.base_url + "/models";
    }
    return out;
}

std::vector<ModelEntry> read_listing(const Provider &provider, std::string_view body) {
    const ProviderSpec &spec = provider.spec;
    std::vector<ModelEntry> out;
    simdjson::dom::parser parser;
    Element root;
    Element list;
    if (parser.parse(body).get(root) != simdjson::SUCCESS ||
        !member(root, spec.codex ? "models" : "data", list) || !list.is_array()) {
        return out;
    }
    for (Element entry : list.get_array()) {
        std::string id(text(entry, spec.codex ? "slug" : "id"));
        if (spec.name == "google" && starts_with(id, "models/")) {
            id.erase(0, 7);
        }
        if (id.empty() || (spec.name == "openai" && !openai_chat_model(id)) ||
            (spec.name == "google" && !starts_with(id, "gemini")) ||
            (spec.codex && text(entry, "visibility") == "hide") ||
            (spec.free_only && !(id.size() > 5 && id.compare(id.size() - 5, 5, "-free") == 0) &&
             id != "big-pickle")) {
            continue;
        }
        ModelEntry model{spec.name, std::move(id), integer(entry, "max_tokens", 0), {}};
        if (spec.protocol == Protocol::Anthropic) {
            model.reasoning = claude_reasoning(entry);
        } else if (spec.codex) {
            model.reasoning = codex_reasoning(entry);
        }
        out.push_back(std::move(model));
    }
    return out;
}

std::vector<ModelEntry> fallback(const Provider &provider) {
    std::vector<ModelEntry> out;
    if (provider.spec.protocol == Protocol::Anthropic) {
        for (const Known &known : claude_models) {
            out.push_back(ModelEntry{provider.spec.name, known.model, known.max_output, known_reasoning(known)});
        }
    } else if (provider.spec.codex) {
        for (const char *model : codex_models) {
            out.push_back(ModelEntry{provider.spec.name, model, 0, {}});
        }
    }
    return out;
}

struct Gathering {
    std::size_t waiting = 0;
    std::vector<ModelEntry> models;
    Catalog *catalog = nullptr;
    const Registry *registry = nullptr;
    std::function<void()> done;

    void arrived() {
        if (--waiting > 0) {
            return;
        }
        apply_models_dev(*registry, models);
        catalog->store(std::move(models));
        done();
    }
};

}  // namespace

bool Catalog::fresh(std::int64_t now) const {
    std::lock_guard lock(mutex_);
    return fetched_at_ != 0 && now - fetched_at_ < catalog_ttl_ms;
}

std::vector<ModelEntry> Catalog::models() const {
    std::lock_guard lock(mutex_);
    return models_;
}

void Catalog::store(std::vector<ModelEntry> models) {
    std::lock_guard lock(mutex_);
    models_ = std::move(models);
    fetched_at_ = now_ms();
}

bool Catalog::lists(std::string_view provider, std::string_view model) const {
    std::lock_guard lock(mutex_);
    return std::any_of(models_.begin(), models_.end(), [&](const ModelEntry &entry) {
        return entry.provider == provider && entry.model == model;
    });
}

std::int64_t Catalog::max_output(std::string_view provider, std::string_view model) const {
    {
        std::lock_guard lock(mutex_);
        for (const ModelEntry &entry : models_) {
            if (entry.provider == provider && entry.max_output > 0 &&
                (entry.model == model || (starts_with(entry.model, model) && entry.model[model.size()] == '-'))) {
                return entry.max_output;
            }
        }
    }
    for (const Known &known : claude_models) {
        if (starts_with(model, known.model)) {
            return known.max_output;
        }
    }
    return 0;
}

Reasoning Catalog::reasoning(std::string_view provider, std::string_view model) const {
    {
        std::lock_guard lock(mutex_);
        for (const ModelEntry &entry : models_) {
            if (entry.provider == provider && entry.reasoning.known &&
                (entry.model == model || (starts_with(entry.model, model) && entry.model[model.size()] == '-'))) {
                return entry.reasoning;
            }
        }
    }
    const Known *known = known_model(model);
    return known ? known_reasoning(*known) : Reasoning{};
}

namespace {

// Asks with each key in turn until one answers; a revoked key must not hide
// the provider's list.
void ask(Upstream &upstream, const Provider *source, std::vector<std::shared_ptr<Key>> keys, std::size_t index,
         std::shared_ptr<Gathering> gathering) {
    Outbound request = listing(*source, *keys[index]);
    fetch(upstream, std::move(request),
          [&upstream, source, keys, index, gathering](long status, const std::vector<Header> &, std::string &body,
                                                      const std::string &) {
              std::vector<ModelEntry> models;
              if (status == 200) {
                  models = read_listing(*source, body);
              }
              if (models.empty() && index + 1 < keys.size()) {
                  ask(upstream, source, keys, index + 1, gathering);
                  return;
              }
              if (models.empty()) {
                  models = fallback(*source);
              }
              gathering->models.insert(gathering->models.end(), models.begin(), models.end());
              gathering->arrived();
          });
}

}  // namespace

void load_catalog(Upstream &upstream, const Registry &registry, Catalog &catalog, std::function<void()> done) {
    auto gathering = std::make_shared<Gathering>();
    gathering->catalog = &catalog;
    gathering->registry = &registry;
    gathering->done = std::move(done);
    gathering->waiting = 1;
    if (models_dev_stale(now_ms())) {
        ++gathering->waiting;
        Outbound request;
        request.method = "GET";
        request.url = models_dev_url;
        request.timeout_seconds = 20;
        request.headers = {"Accept: application/json"};
        fetch(upstream, std::move(request),
              [gathering](long status, const std::vector<Header> &, std::string &body, const std::string &) {
                  if (status == 200) {
                      read_models_dev(body);
                  }
                  gathering->arrived();
              });
    }
    for (const auto &provider : registry.providers()) {
        std::vector<std::shared_ptr<Key>> keys = provider->rotation();
        if (keys.empty()) {
            continue;
        }
        ++gathering->waiting;
        ask(upstream, provider.get(), std::move(keys), 0, gathering);
    }
    gathering->arrived();
}

std::string catalog_json(const std::vector<ModelEntry> &models) {
    std::string out = R"({"object":"list","data":[)";
    for (std::size_t index = 0; index < models.size(); ++index) {
        const ModelEntry &entry = models[index];
        out += index ? ",{\"id\":" : "{\"id\":";
        append_string(out, entry.provider + ":" + entry.model);
        out += R"(,"object":"model","owned_by":)";
        append_string(out, entry.provider);
        if (entry.max_output > 0) {
            out += ",\"max_output_tokens\":" + std::to_string(entry.max_output);
        }
        // A known model with no levels gets an empty list, so clients offer none.
        const Reasoning &reasoning = entry.reasoning;
        bool thinks = reasoning.adaptive || reasoning.budget || !reasoning.efforts.empty();
        if (thinks || reasoning.known) {
            std::vector<std::string_view> levels;
            if (thinks && !reasoning.always) {
                levels.push_back("none");
            }
            if (reasoning.efforts.empty() && thinks) {
                levels.insert(levels.end(), {"low", "medium", "high"});
            }
            levels.insert(levels.end(), reasoning.efforts.begin(), reasoning.efforts.end());
            out += R"(,"reasoning_efforts":[)";
            for (std::size_t level = 0; level < levels.size(); ++level) {
                out += level ? "," : "";
                append_string(out, levels[level]);
            }
            out += ']';
        }
        out += '}';
    }
    return out + "]}";
}

std::vector<Target> resolve(const Registry &registry, const Catalog &catalog, std::string_view model) {
    std::vector<Target> out;
    auto add = [&](std::string_view name, std::string_view id) {
        const Provider *provider = registry.provider(std::string(name));
        if (provider && !provider->keys.empty() && !id.empty()) {
            out.push_back(Target{provider, std::string(id)});
        }
    };
    std::size_t colon = model.find(':');
    if (colon != std::string_view::npos && registry.provider(std::string(model.substr(0, colon)))) {
        add(model.substr(0, colon), model.substr(colon + 1));
        return out;
    }
    std::string lower(model);
    for (char &c : lower) {
        c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    }
    if (starts_with(lower, "claude")) {
        add("anthropic", model);
    } else if (openai_chat_model(lower)) {
        add("codex", model);
        add("openai", model);
    } else if (starts_with(lower, "gemini")) {
        add("google", model);
    } else if (starts_with(lower, "glm")) {
        add("zhipu", model);
    }
    if (model.find('/') != std::string_view::npos) {
        add("openrouter", model);
        add("vercel", model);
    }
    if (out.empty()) {
        for (const auto &provider : registry.providers()) {
            if (catalog.lists(provider->spec.name, model)) {
                add(provider->spec.name, model);
            }
        }
    }
    return out;
}

}  // namespace gateway
