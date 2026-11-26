#include "quota.h"

#include <memory>
#include <vector>

#include "json.h"

namespace gateway {
namespace {

constexpr std::int64_t fresh_ms = 30 * 1000;
constexpr const char *unified_prefix = "anthropic-ratelimit-unified-";
constexpr const char *usage_url = "https://chatgpt.com/backend-api/wham/usage";

void append_number(std::string &out, std::string_view value) {
    bool numeric = !value.empty() && value.find_first_not_of("0123456789.-+eE") == std::string_view::npos;
    out += numeric ? std::string(value) : "null";
}

std::string_view find(const std::vector<Header> &headers, std::string_view suffix) {
    std::string_view prefix(unified_prefix);
    for (const Header &header : headers) {
        if (header.name.size() == prefix.size() + suffix.size() &&
            std::string_view(header.name).substr(prefix.size()) == suffix) {
            return header.value;
        }
    }
    return {};
}

void window(std::string &out, const std::vector<Header> &headers, const std::string &prefix) {
    std::string_view status = find(headers, prefix + "-status");
    out += "{\"status\":";
    if (status.empty()) {
        out += "null";
    } else {
        append_string(out, status);
    }
    out += ",\"utilization\":";
    append_number(out, find(headers, prefix + "-utilization"));
    out += ",\"resetAt\":";
    append_number(out, find(headers, prefix + "-reset"));
    out += '}';
}

std::string key_quota(const Key &key, const std::vector<Header> &headers, std::int64_t at, std::string_view error) {
    std::string out = "{\"keyId\":";
    append_string(out, key.id());
    out += ",\"maskedHint\":";
    append_string(out, key.masked());
    out += ",\"status\":";
    std::string_view status = find(headers, "status");
    if (status.empty()) {
        out += "null";
    } else {
        append_string(out, status);
    }
    out += ",\"fiveHour\":";
    window(out, headers, "5h");
    out += ",\"sevenDay\":";
    window(out, headers, "7d");
    out += ",\"perModel\":{";
    bool first = true;
    std::string_view prefix(unified_prefix);
    for (const Header &header : headers) {
        std::string_view name(header.name);
        if (name.size() <= prefix.size() + 10 || name.substr(prefix.size(), 3) != "7d_" ||
            name.substr(name.size() - 7) != "-status") {
            continue;
        }
        std::string model(name.substr(prefix.size() + 3, name.size() - prefix.size() - 10));
        out += first ? "" : ",";
        first = false;
        append_key(out, model);
        window(out, headers, "7d_" + model);
    }
    out += "},\"fetchedAt\":" + std::to_string(at);
    if (!error.empty()) {
        out += ",\"error\":";
        append_string(out, error);
    }
    return out + "}";
}

Outbound probe(const Provider &provider, const Key &key) {
    Outbound out;
    out.url = provider.spec.base_url + "/v1/messages";
    out.timeout_seconds = 8;
    out.headers = {"Authorization: Bearer " + key.secret(), "anthropic-version: 2023-06-01",
                   "anthropic-beta: oauth-2025-04-20", "Content-Type: application/json"};
    out.body = R"({"model":"claude-haiku-4-5","max_tokens":1,"system":[{"type":"text","text":"You are Claude Code, Anthropic's official CLI for Claude."}],"messages":[{"role":"user","content":"."}]})";
    return out;
}

void usage_window(std::string &out, Element limits, const char *name, std::int64_t now) {
    Element window;
    if (!member(limits, name, window) || !window.is_object()) {
        out += R"({"usedFraction":null,"windowSeconds":null,"resetAt":null})";
        return;
    }
    Element value;
    out += "{\"usedFraction\":";
    out += member(window, "used_percent", value) && value.is_number()
               ? std::to_string(number(window, "used_percent") / 100.0)
               : "null";
    out += ",\"windowSeconds\":";
    out += member(window, "limit_window_seconds", value) && value.is_number()
               ? std::to_string(integer(window, "limit_window_seconds"))
               : "null";
    out += ",\"resetAt\":";
    if (member(window, "reset_at", value) && value.is_number()) {
        out += std::to_string(integer(window, "reset_at"));
    } else if (member(window, "reset_after_seconds", value) && value.is_number()) {
        out += std::to_string(now / 1000 + integer(window, "reset_after_seconds"));
    } else {
        out += "null";
    }
    out += '}';
}

std::string codex_entry(const Key &key, long status, std::string_view body, std::string_view error) {
    std::int64_t now = now_ms();
    std::string out = "{\"keyId\":";
    append_string(out, key.id());
    out += ",\"maskedHint\":";
    append_string(out, key.masked());
    simdjson::dom::parser parser;
    Element root;
    if (status != 200 || parser.parse(body).get(root) != simdjson::SUCCESS || !root.is_object()) {
        out += R"(,"email":null,"planType":null,"allowed":null,"limitReached":null)";
        out += R"(,"primary":{"usedFraction":null,"windowSeconds":null,"resetAt":null})";
        out += R"(,"secondary":{"usedFraction":null,"windowSeconds":null,"resetAt":null})";
        out += ",\"fetchedAt\":" + std::to_string(now) + ",\"error\":";
        append_string(out, error.empty() ? "usage returned " + std::to_string(status) : std::string(error));
        return out + "}";
    }
    auto optional_text = [&](const char *name) {
        std::string_view value = text(root, name);
        if (value.empty()) {
            out += "null";
        } else {
            append_string(out, value);
        }
    };
    out += ",\"email\":";
    optional_text("email");
    out += ",\"planType\":";
    optional_text("plan_type");
    Element limits;
    bool has_limits = member(root, "rate_limit", limits) && limits.is_object();
    Element value;
    out += ",\"allowed\":";
    out += has_limits && member(limits, "allowed", value) && value.is_bool() ? raw(value) : "null";
    out += ",\"limitReached\":";
    out += has_limits && member(limits, "limit_reached", value) && value.is_bool() ? raw(value) : "null";
    out += ",\"primary\":";
    if (has_limits) {
        usage_window(out, limits, "primary_window", now);
    } else {
        out += R"({"usedFraction":null,"windowSeconds":null,"resetAt":null})";
    }
    out += ",\"secondary\":";
    if (has_limits) {
        usage_window(out, limits, "secondary_window", now);
    } else {
        out += R"({"usedFraction":null,"windowSeconds":null,"resetAt":null})";
    }
    return out + ",\"fetchedAt\":" + std::to_string(now) + "}";
}

struct Collect {
    std::vector<std::string> entries;
    std::size_t waiting = 1;
    JsonDone done;

    void arrived() {
        if (--waiting > 0) {
            return;
        }
        std::string out = "{\"keys\":[";
        for (std::size_t index = 0; index < entries.size(); ++index) {
            out += index ? "," : "";
            out += entries[index];
        }
        out += "],\"fetchedAt\":" + std::to_string(now_ms()) + "}";
        done(std::move(out));
    }
};

}  // namespace

bool UsageCache::get(const std::string &key, std::int64_t now, std::string &json) const {
    std::lock_guard lock(mutex_);
    auto found = entries_.find(key);
    if (found == entries_.end() || now - found->second.first >= fresh_ms) {
        return false;
    }
    json = found->second.second;
    return true;
}

void UsageCache::put(const std::string &key, std::string json) {
    std::lock_guard lock(mutex_);
    entries_[key] = {now_ms(), std::move(json)};
}

void claude_quota(Upstream &upstream, const Registry &registry, bool force, JsonDone done) {
    auto collect = std::make_shared<Collect>();
    collect->done = std::move(done);
    const Provider *provider = registry.provider("anthropic");
    std::int64_t now = now_ms();
    if (provider) {
        for (const auto &key : provider->keys) {
            if (!key->oauth()) {
                continue;
            }
            std::size_t slot = collect->entries.size();
            collect->entries.emplace_back();
            std::int64_t at = 0;
            std::vector<Header> seen = key->limits(at);
            if (!force && !seen.empty() && now - at < fresh_ms) {
                collect->entries[slot] = key_quota(*key, seen, at, {});
                continue;
            }
            ++collect->waiting;
            fetch(upstream, probe(*provider, *key),
                  [collect, key, slot](long status, const std::vector<Header> &headers, std::string &,
                                       const std::string &error) {
                      key->observe(headers, unified_prefix);
                      std::int64_t at = 0;
                      std::vector<Header> limits = key->limits(at);
                      std::string problem = error;
                      if (find(headers, "status").empty() && problem.empty() && status != 200) {
                          problem = "probe returned " + std::to_string(status);
                      }
                      collect->entries[slot] = key_quota(*key, limits.empty() ? headers : limits,
                                                         at ? at : now_ms(), problem);
                      collect->arrived();
                  });
        }
    }
    collect->arrived();
}

void codex_usage(Upstream &upstream, const Registry &registry, UsageCache &cache, bool force, JsonDone done) {
    auto collect = std::make_shared<Collect>();
    collect->done = std::move(done);
    const Provider *provider = registry.provider("codex");
    std::int64_t now = now_ms();
    if (provider) {
        for (const auto &key : provider->keys) {
            std::size_t slot = collect->entries.size();
            collect->entries.emplace_back();
            if (!force && cache.get(key->id(), now, collect->entries[slot])) {
                continue;
            }
            Outbound out;
            out.method = "GET";
            out.url = usage_url;
            out.timeout_seconds = 8;
            out.headers = {"Authorization: Bearer " + key->secret(), "Accept: application/json",
                           "originator: codex_cli_rs"};
            if (std::string account = key->account_id(); !account.empty()) {
                out.headers.push_back("chatgpt-account-id: " + account);
            }
            ++collect->waiting;
            fetch(upstream, std::move(out),
                  [collect, key, slot, &cache](long status, const std::vector<Header> &, std::string &body,
                                               const std::string &error) {
                      std::string entry = codex_entry(*key, status, body, error);
                      if (status == 200) {
                          cache.put(key->id(), entry);
                      }
                      collect->entries[slot] = std::move(entry);
                      collect->arrived();
                  });
        }
    }
    collect->arrived();
}

}  // namespace gateway
