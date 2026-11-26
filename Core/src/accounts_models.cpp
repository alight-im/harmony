// Models on the accounts side: what each model costs, which class it falls in,
// and which models a person may see.

#include <algorithm>
#include <cmath>
#include <set>
#include <thread>

#include "accounts.h"
#include "gateway_http.h"
#include "harmony/api.h"

namespace harmony {

using nlohmann::json;

namespace {

constexpr std::int64_t prices_lifetime_ms = 24LL * 60 * 60 * 1000;

}  // namespace

json Accounts::promos() {
    json out = json::object();
    for (const auto &[key, value] : store_.settings_with_prefix("promo.")) {
        if (std::int64_t percent = value.int_or("percent", 100); percent != 100) {
            out[key.substr(6)] = percent;
        }
    }
    return out;
}

void Accounts::set_promo(const std::string &route, std::int64_t percent) {
    store_.set_setting("promo." + route, Kten::object("Promo").set("percent", std::max<std::int64_t>(0, percent)));
}

std::int64_t Accounts::cost(const std::string &provider, const std::string &model, const Usage &usage) {
    Price rate = price(provider, model);
    double cache_read = rate.cache_read >= 0 ? rate.cache_read : rate.input * 0.1;
    double cache_write = rate.cache_write >= 0 ? rate.cache_write : rate.input * 1.25;
    double micros = usage.input * rate.input + usage.output * rate.output + usage.cache_read * cache_read +
                    usage.cache_write * cache_write;
    std::int64_t percent = 100;
    if (std::optional<Kten> promo = store_.setting("promo." + provider + "/" + model)) {
        percent = promo->int_or("percent", 100);
    }
    return std::llround(micros * static_cast<double>(percent) / 100.0);
}

// OpenAI's Pro models cost many times their base models for little gain, so
// no plan offers them.
static bool withheld(const std::string &provider, const std::string &model) {
    if (provider != "openai" && !model.starts_with("openai/")) {
        return false;
    }
    std::string name = model.substr(model.find_last_of('/') + 1);
    return name.ends_with("-pro") || name.find("-pro-") != std::string::npos;
}

std::string Accounts::model_class(const std::string &provider, const std::string &model) {
    if (withheld(provider, model)) {
        return entitlement_name("models.withheld");
    }
    // Other providers run on the owner's own subscriptions and keys; everyone
    // else goes through OpenRouter.
    if (provider != "openrouter") {
        return entitlement::owner_models;
    }
    std::string route = provider + "/" + model;
    std::string placed;
    std::size_t matched = 0;
    for (const auto &[key, value] : store_.settings_with_prefix("class.")) {
        std::string prefix = key.substr(6);
        if (prefix.size() > matched && route.starts_with(prefix)) {
            placed = value.text_or("class");
            matched = prefix.size();
        }
    }
    if (!placed.empty()) {
        return entitlement_name("models." + placed);
    }
    Price rate = price(provider, model);
    if (model.ends_with(":free") || (rate.known && rate.input == 0 && rate.output == 0)) {
        return entitlement::free_models;
    }
    // Each version goes by its own output price, since a family's price moves
    // between versions: up to Haiku, Sonnet and Opus prices, then dearer.
    if (rate.output <= 5) {
        return entitlement::cheap_models;
    }
    if (rate.output <= 15) {
        return entitlement::medium_models;
    }
    return rate.output <= 30 ? entitlement::high_models : entitlement::premium_models;
}

json Accounts::class_overrides() {
    json out = json::object();
    for (const auto &[key, value] : store_.settings_with_prefix("class.")) {
        if (std::string placed = value.text_or("class"); !placed.empty()) {
            out[key.substr(6)] = placed;
        }
    }
    return out;
}

void Accounts::set_class_override(const std::string &prefix, const std::string &placed) {
    store_.set_setting("class." + prefix, Kten::object("ModelClass").set("class", placed));
}

json Accounts::allowed_providers(const std::string &user, json providers) {
    std::vector<std::string> names = entitlements(user);
    auto has = [&](const std::string &name) { return std::find(names.begin(), names.end(), name) != names.end(); };
    json kept = json::array();
    // A model that several providers serve is listed once, from the first.
    std::set<std::string> listed;
    for (json provider : providers.value("providers", json::array())) {
        json models = json::array();
        for (const json &entry : provider.value("models", json::array())) {
            std::string name = entry.value("namespace", "") + "/" + entry.value("displayName", "");
            if (has(model_class(provider.value("id", ""), entry.value("id", ""))) && listed.insert(name).second) {
                models.push_back(entry);
            }
        }
        if (!models.empty()) {
            provider["models"] = std::move(models);
            kept.push_back(std::move(provider));
        }
    }
    return json{{"providers", kept}};
}

void Accounts::refresh_prices() {
    HttpResult result = http_get("https://models.dev/api.json", {}, 20);
    json parsed = json::parse(result.body, nullptr, false);
    if (result.status != 200 || !parsed.is_object()) {
        fetching_ = false;
        return;
    }
    std::map<std::string, Price> prices;
    for (const auto &[host, provider] : parsed.items()) {
        if (!provider.is_object() || !provider.contains("models") || !provider["models"].is_object()) {
            continue;
        }
        for (const auto &[id, model] : provider["models"].items()) {
            const json &rates = model.value("cost", json());
            if (!rates.is_object()) {
                continue;
            }
            auto rate = [&](const char *name, double fallback) {
                return rates.contains(name) && rates[name].is_number() ? rates[name].get<double>() : fallback;
            };
            prices[host + "/" + id] = {true, rate("input", 0), rate("output", 0), rate("cache_read", -1),
                                       rate("cache_write", -1)};
        }
    }
    std::lock_guard<std::mutex> lock(prices_mutex_);
    prices_ = std::move(prices);
    prices_at_ = store_now();
    fetching_ = false;
}

Accounts::Price Accounts::price(const std::string &provider, const std::string &model) {
    bool stale = false;
    bool empty = false;
    {
        std::lock_guard<std::mutex> lock(prices_mutex_);
        stale = store_now() - prices_at_ > prices_lifetime_ms;
        empty = prices_.empty();
    }
    if (stale && !fetching_.exchange(true)) {
        if (empty) {
            refresh_prices();
        } else {
            std::thread([this] { refresh_prices(); }).detach();
        }
    }
    std::string host = provider;
    std::string id = model;
    if (std::size_t colon = model.find(':'); provider == "gateway" && colon != std::string::npos) {
        host = model.substr(0, colon);
        id = model.substr(colon + 1);
    }
    std::lock_guard<std::mutex> lock(prices_mutex_);
    if (auto found = prices_.find(host + "/" + id); found != prices_.end()) {
        return found->second;
    }
    for (const auto &[key, rate] : prices_) {
        if (key.size() > id.size() && key.compare(key.size() - id.size(), id.size(), id) == 0 &&
            key[key.size() - id.size() - 1] == '/') {
            return rate;
        }
    }
    for (std::string key = host + "/" + id;;) {
        if (auto found = prices_.find(key); found != prices_.end()) {
            return found->second;
        }
        std::size_t cut = key.find_last_of("-:");
        if (cut == std::string::npos || cut <= host.size()) {
            break;
        }
        key.resize(cut);
    }
    for (const auto &[key, rate] : prices_) {
        if (key.size() > id.size() && key.compare(key.size() - id.size(), id.size(), id) == 0 &&
            key[key.size() - id.size() - 1] == '/') {
            return rate;
        }
    }
    return {};
}

}  // namespace harmony
