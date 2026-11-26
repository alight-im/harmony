#include <algorithm>
#include <cctype>
#include <future>
#include <map>
#include <set>

#include "api_internal.h"
#include "gateway_http.h"
#include "model_names.h"

namespace harmony {
namespace {

constexpr std::int64_t catalog_lifetime_ms = 10 * 60 * 1000;

// What each provider is known to offer, for when it cannot be asked.
std::vector<ModelInfo> known_models(const std::string &provider) {
    std::vector<std::string> efforts = {"instant", "low", "medium", "high"};
    if (provider == "anthropic") {
        return {{"claude-opus-5", "Claude Opus 5", "Anthropic", efforts},
                {"claude-sonnet-5", "Claude Sonnet 5", "Anthropic", efforts},
                {"claude-haiku-4-5-20251001", "Claude Haiku 4.5", "Anthropic", efforts}};
    }
    if (provider == "openai") {
        return {{"gpt-4.1", "GPT-4.1", "OpenAI", {}},
                {"gpt-4.1-mini", "GPT-4.1 mini", "OpenAI", {}},
                {"o4-mini", "o4-mini", "OpenAI", efforts}};
    }
    return {{"nvidia/nemotron-3-super-120b-a12b:free", "Nemotron 3 Super (free)", "nvidia", {}},
            {"anthropic/claude-sonnet-5", "Claude Sonnet 5", "anthropic", efforts},
            {"openai/gpt-4.1", "GPT-4.1", "openai", {}}};
}

using ReleaseDates = std::map<std::string, std::int64_t>;

// A model's name without its maker, host, date or tier, with versions written
// one way: "anthropic:claude-opus-5-5" and "anthropic/claude-opus-5.5" agree.
std::string release_key(std::string name) {
    name = name.substr(name.rfind('/') + 1);
    std::transform(name.begin(), name.end(), name.begin(), [](unsigned char c) {
        return c == '.' ? '-' : static_cast<char>(std::tolower(c));
    });
    if (name.size() > 5 && name.compare(name.size() - 5, 5, "-free") == 0) {
        name.resize(name.size() - 5);
    }
    std::size_t dash = name.rfind('-');
    if (dash != std::string::npos && name.size() - dash == 9 &&
        std::all_of(name.begin() + dash + 1, name.end(), [](unsigned char c) { return std::isdigit(c); })) {
        name.resize(dash);
    }
    return name;
}

// OpenRouter lists nearly every model with the day it came out.
ReleaseDates release_dates() {
    ReleaseDates dates;
    HttpResult result = http_get("https://openrouter.ai/api/v1/models", {}, 15);
    json parsed = json::parse(result.body, nullptr, false);
    if (result.status != 200 || parsed.is_discarded() || !parsed.contains("data")) {
        return dates;
    }
    for (const json &entry : parsed["data"]) {
        if (!entry.contains("id") || !entry["id"].is_string() || !entry.contains("created") ||
            !entry["created"].is_number_integer()) {
            continue;
        }
        std::string id = entry["id"];
        std::int64_t &date = dates[release_key(id.substr(0, id.find(':')))];
        date = std::max(date, entry["created"].get<std::int64_t>());
    }
    return dates;
}

// When a model came out: its own entry, else the longest listed name it
// extends, like "nemotron-3.5-lightning" for "nemotron-3.5-lightning-30b-a3b".
std::int64_t released(const ReleaseDates &dates, const std::string &id) {
    std::string key = release_key(id.substr(id.find(':') + 1));
    if (auto found = dates.find(key); found != dates.end()) {
        return found->second;
    }
    std::size_t best = 0;
    std::int64_t date = 0;
    for (const auto &[name, created] : dates) {
        if (name.size() > best && key.size() > name.size() && key.compare(0, name.size(), name) == 0 &&
            key[name.size()] == '-') {
            best = name.size();
            date = created;
        }
    }
    return date;
}

using ModelEfforts = std::map<std::string, std::vector<std::string>>;

// models.dev lists what each model accepts for reasoning on each host, the
// same data OpenCode reads. Null, "none" or a toggle means reasoning can be
// turned off; a token budget is reached through the usual three levels.
ModelEfforts models_dev_efforts() {
    ModelEfforts efforts;
    HttpResult result = http_get("https://models.dev/api.json", {}, 20);
    json parsed = json::parse(result.body, nullptr, false);
    if (result.status != 200 || !parsed.is_object()) {
        return efforts;
    }
    for (const char *host : {"openrouter", "openai"}) {
        if (!parsed.contains(host) || !parsed[host].contains("models") || !parsed[host]["models"].is_object()) {
            continue;
        }
        for (const auto &[id, model] : parsed[host]["models"].items()) {
            const json &options = model.value("reasoning_options", json());
            if (!options.is_array()) {
                continue;
            }
            std::vector<std::string> levels;
            bool off = false;
            bool effort = false;
            bool budget = false;
            for (const json &option : options) {
                std::string type = option.value("type", "");
                if (type == "toggle") {
                    off = true;
                } else if (type == "budget_tokens") {
                    budget = true;
                } else if (type == "effort" && option.contains("values") && option["values"].is_array()) {
                    effort = true;
                    for (const json &value : option["values"]) {
                        if (value.is_string() && value != "none") {
                            levels.push_back(value);
                        } else {
                            off = true;
                        }
                    }
                }
            }
            if (!effort && budget) {
                levels = {"low", "medium", "high"};
            }
            if (off && !levels.empty()) {
                levels.insert(levels.begin(), "instant");
            }
            efforts[std::string(host) + "/" + id] = std::move(levels);
        }
    }
    return efforts;
}

// Sets each model's levels from models.dev; a dated snapshot or a ":free"
// tier takes the levels of its model.
void apply_efforts(const ModelEfforts &efforts, const std::string &host, std::vector<ModelInfo> &models) {
    for (ModelInfo &model : models) {
        std::string key = host + "/" + model.id.substr(0, model.id.find(':'));
        std::size_t floor = host.size();
        while (true) {
            if (auto found = efforts.find(key); found != efforts.end()) {
                model.reasoning_efforts = found->second;
                break;
            }
            std::size_t dash = key.rfind('-');
            if (dash == std::string::npos || dash <= floor) {
                break;
            }
            key.resize(dash);
        }
    }
}

// "Free" and "Contributor" only say how a host bills the model, so the
// picker leaves them out.
static std::string display_name(const std::string &raw) {
    std::string name;
    std::size_t start = 0;
    while (start < raw.size()) {
        std::size_t end = raw.find(' ', start);
        std::string word = raw.substr(start, end == std::string::npos ? std::string::npos : end - start);
        start = end == std::string::npos ? raw.size() : end + 1;
        std::string plain;
        for (char c : word) {
            if (c != '(' && c != ')') plain += static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
        }
        if (word.empty() || plain == "free" || plain == "contributor") continue;
        name += (name.empty() ? "" : " ") + word;
    }
    return name.empty() ? raw : name;
}

// The first version number in a name, like {3, 8} in "Gemini 3.8 Flash".
static std::vector<int> name_version(const std::string &name) {
    std::vector<int> version;
    std::size_t at = name.find_first_of("0123456789");
    while (at < name.size() && std::isdigit(static_cast<unsigned char>(name[at]))) {
        int part = 0;
        while (at < name.size() && std::isdigit(static_cast<unsigned char>(name[at]))) {
            part = part * 10 + (name[at++] - '0');
        }
        version.push_back(part);
        if (at + 1 < name.size() && name[at] == '.' && std::isdigit(static_cast<unsigned char>(name[at + 1]))) {
            ++at;
        } else {
            break;
        }
    }
    return version;
}

json models_json(const std::vector<ModelInfo> &models, const ReleaseDates &dates) {
    std::vector<std::string> names;
    for (const ModelInfo &model : models) {
        names.push_back(model_group(model.vendor, model.id) + " " + model.display_name);
    }
    std::vector<bool> newest = newest_of_each_line(names);
    json out = json::array();
    std::vector<std::int64_t> dated;
    for (std::size_t i = 0; i < models.size(); ++i) {
        const ModelInfo &model = models[i];
        std::string group = model_group(model.vendor, model.id);
        // Older Claude models still worth picking on the subscription.
        static const std::set<std::string> kept = {"anthropic:claude-opus-4-8", "anthropic:claude-opus-4-7",
                                                   "anthropic:claude-opus-4-6", "anthropic:claude-sonnet-4-6"};
        if (!listed_group(group) || (!newest[i] && !kept.count(model.id))) {
            continue;
        }
        std::string name = display_name(model.display_name);
        json entry = {{"id", model.id}, {"displayName", name}, {"namespace", group}};
        if (json icon = group_icon_json(group); !icon.is_null()) {
            entry["icon"] = std::move(icon);
        }
        if (!model.reasoning_efforts.empty()) {
            entry["reasoningEfforts"] = model.reasoning_efforts;
        }
        out.push_back(std::move(entry));
        dated.push_back(released(dates, model.id));
    }
    // Groups with the newest model come first, "Other" last, and each group
    // lists its highest versions first; the apps keep this order.
    std::map<std::string, std::int64_t> newest_in;
    for (std::size_t i = 0; i < out.size(); ++i) {
        std::int64_t &date = newest_in[out[i]["namespace"].get<std::string>()];
        date = std::max(date, dated[i]);
    }
    newest_in["Other"] = -1;
    std::vector<std::size_t> order(out.size());
    for (std::size_t i = 0; i < order.size(); ++i) order[i] = i;
    std::stable_sort(order.begin(), order.end(), [&](std::size_t a, std::size_t b) {
        const std::string &left = out[a]["namespace"].get_ref<const std::string &>();
        const std::string &right = out[b]["namespace"].get_ref<const std::string &>();
        std::int64_t left_date = newest_in[left], right_date = newest_in[right];
        if (left != right) {
            return left_date != right_date ? left_date > right_date : left < right;
        }
        std::vector<int> left_version = name_version(out[a]["displayName"].get<std::string>());
        std::vector<int> right_version = name_version(out[b]["displayName"].get<std::string>());
        if (left_version != right_version) {
            return left_version > right_version;
        }
        if (dated[a] != dated[b]) {
            return dated[a] > dated[b];
        }
        return out[a]["displayName"].get_ref<const std::string &>() <
               out[b]["displayName"].get_ref<const std::string &>();
    });
    json sorted = json::array();
    for (std::size_t i : order) sorted.push_back(std::move(out[i]));
    return sorted;
}

}  // namespace

json ModelCatalog::providers() {
    std::lock_guard<std::mutex> lock(mutex_);
    std::int64_t now = store_now();
    if (!cached_.is_null() && now - fetched_at_ < catalog_lifetime_ms) {
        return cached_;
    }
    std::vector<std::future<std::vector<ModelInfo>>> fetches;
    for (const auto &backend : gateway_.backends()) {
        const Backend *target = backend.get();
        fetches.push_back(std::async(std::launch::async, [target] { return target->fetch_models(); }));
    }
    std::future<ReleaseDates> dated = std::async(std::launch::async, release_dates);
    std::future<ModelEfforts> leveled = std::async(std::launch::async, models_dev_efforts);
    json providers = json::array();
    std::size_t index = 0;
    ReleaseDates dates = dated.get();
    ModelEfforts efforts = leveled.get();
    for (const auto &backend : gateway_.backends()) {
        std::vector<ModelInfo> models = fetches[index++].get();
        if (models.empty()) {
            models = known_models(backend->name());
        }
        if (backend->name() == "openrouter" || backend->name() == "openai") {
            apply_efforts(efforts, backend->name(), models);
        }
        providers.push_back({{"id", backend->name()},
                             {"name", backend->title()},
                             {"available", true},
                             {"models", models_json(models, dates)}});
    }
    for (const char *name : {"openrouter", "anthropic", "openai"}) {
        if (!gateway_.backend(name)) {
            std::string title = std::string(name) == "openrouter" ? "OpenRouter"
                                : std::string(name) == "anthropic" ? "Anthropic"
                                                                   : "OpenAI";
            providers.push_back({{"id", name},
                                 {"name", title},
                                 {"available", false},
                                 {"models", models_json(known_models(name), dates)}});
        }
    }
    cached_ = json{{"providers", providers}};
    fetched_at_ = now;
    return cached_;
}

}  // namespace harmony
