#include "keys.h"

#include <curl/curl.h>

#include <algorithm>
#include <chrono>
#include <cstdio>

#include "json.h"

namespace gateway {
namespace {

constexpr const char *token_url = "https://auth.openai.com/oauth/token";
constexpr const char *codex_client_id = "app_EMoamEEZ73f0CkXaXp7hrann";
constexpr std::int64_t refresh_margin_ms = 5 * 60 * 1000;

std::size_t collect(char *data, std::size_t size, std::size_t count, void *user) {
    static_cast<std::string *>(user)->append(data, size * count);
    return size * count;
}

std::string form_escape(CURL *curl, const std::string &text) {
    char *escaped = curl_easy_escape(curl, text.c_str(), static_cast<int>(text.size()));
    std::string out = escaped ? escaped : "";
    curl_free(escaped);
    return out;
}

}  // namespace

std::string chatgpt_account(const std::string &token) {
    simdjson::dom::parser parser;
    std::size_t first = token.find('.');
    std::size_t second = token.find('.', first + 1);
    if (first == std::string::npos || second == std::string::npos) {
        return "";
    }
    std::string payload = token.substr(first + 1, second - first - 1);
    std::replace(payload.begin(), payload.end(), '-', '+');
    std::replace(payload.begin(), payload.end(), '_', '/');
    while (payload.size() % 4) {
        payload += '=';
    }
    static const std::string alphabet =
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    std::string decoded;
    int value = 0;
    int bits = -8;
    for (char c : payload) {
        if (c == '=') {
            break;
        }
        std::size_t index = alphabet.find(c);
        if (index == std::string::npos) {
            return "";
        }
        value = (value << 6) + static_cast<int>(index);
        bits += 6;
        if (bits >= 0) {
            decoded += static_cast<char>((value >> bits) & 0xff);
            bits -= 8;
        }
    }
    Element claims;
    if (parser.parse(decoded).get(claims) != simdjson::SUCCESS) {
        return "";
    }
    Element auth;
    if (member(claims, "https://api.openai.com/auth", auth)) {
        if (std::string_view id = text(auth, "chatgpt_account_id"); !id.empty()) {
            return std::string(id);
        }
    }
    return std::string(text(claims, "chatgpt_account_id"));
}

std::int64_t now_ms() {
    using namespace std::chrono;
    return duration_cast<milliseconds>(system_clock::now().time_since_epoch()).count();
}

Key::Key(std::string provider, const KeyConfig &config)
    : id_(config.id), provider_(std::move(provider)), oauth_(config.auth == "oauth"),
      config_(config) {}

std::string Key::masked() const {
    std::shared_lock lock(mutex_);
    const std::string &secret = config_.secret;
    return secret.size() <= 8 ? "****" : "…" + secret.substr(secret.size() - 4);
}

std::string Key::secret() const {
    std::shared_lock lock(mutex_);
    return config_.secret;
}

std::string Key::account_id() const {
    std::shared_lock lock(mutex_);
    return config_.account_id;
}

KeyConfig Key::snapshot() const {
    std::shared_lock lock(mutex_);
    return config_;
}

void Key::cool_down(std::int64_t ms) {
    std::int64_t until = now_ms() + ms;
    std::int64_t current = cooldown_until_.load();
    while (current < until && !cooldown_until_.compare_exchange_weak(current, until)) {
    }
}

bool Key::refreshable() const {
    std::shared_lock lock(mutex_);
    return !config_.refresh_token.empty();
}

bool Key::needs_refresh(std::int64_t now) const {
    std::shared_lock lock(mutex_);
    return !config_.refresh_token.empty() && config_.expires_at != 0 &&
           now >= config_.expires_at - refresh_margin_ms;
}

void Key::refreshed(std::string secret, std::string refresh_token, std::int64_t expires_at,
                    std::string account_id) {
    std::unique_lock lock(mutex_);
    config_.secret = std::move(secret);
    if (!refresh_token.empty()) {
        config_.refresh_token = std::move(refresh_token);
    }
    config_.expires_at = expires_at;
    if (!account_id.empty()) {
        config_.account_id = std::move(account_id);
    }
    cooldown_until_.store(0);
}

void Key::observe(const std::vector<Header> &headers, const char *prefix) {
    std::vector<Header> kept;
    std::string_view start(prefix);
    for (const Header &header : headers) {
        if (header.name.compare(0, start.size(), start) == 0) {
            kept.push_back(header);
        }
    }
    if (kept.empty()) {
        return;
    }
    std::lock_guard lock(limits_mutex_);
    limits_ = std::move(kept);
    limits_at_ = now_ms();
}

std::vector<Header> Key::limits(std::int64_t &at) const {
    std::lock_guard lock(limits_mutex_);
    at = limits_at_;
    return limits_;
}

std::vector<std::shared_ptr<Key>> Provider::rotation() const {
    std::vector<std::shared_ptr<Key>> ready;
    std::vector<std::shared_ptr<Key>> cooling;
    if (keys.empty()) {
        return ready;
    }
    std::int64_t now = now_ms();
    std::size_t start = next.fetch_add(1, std::memory_order_relaxed) % keys.size();
    for (std::size_t offset = 0; offset < keys.size(); ++offset) {
        const std::shared_ptr<Key> &key = keys[(start + offset) % keys.size()];
        (key->available(now) ? ready : cooling).push_back(key);
    }
    std::sort(cooling.begin(), cooling.end(),
              [](const auto &a, const auto &b) { return a->cooldown_until() < b->cooldown_until(); });
    ready.insert(ready.end(), cooling.begin(), cooling.end());
    return ready;
}

Registry::Registry(Config config) : config_(std::move(config)) {
    for (const ProviderConfig &entry : config_.providers) {
        auto provider = std::make_unique<Provider>();
        provider->spec = entry.spec;
        for (const KeyConfig &key : entry.keys) {
            provider->keys.push_back(std::make_shared<Key>(entry.spec.name, key));
        }
        providers_.push_back(std::move(provider));
    }
}

Registry::~Registry() {
    {
        std::lock_guard lock(refresh_mutex_);
        stopping_ = true;
    }
    refresh_wake_.notify_all();
    if (refresh_thread_.joinable()) {
        refresh_thread_.join();
    }
}

const Provider *Registry::provider(const std::string &name) const {
    for (const auto &provider : providers_) {
        if (provider->spec.name == name) {
            return provider.get();
        }
    }
    return nullptr;
}

bool Registry::authorized(std::string_view bearer) const {
    bool found = false;
    for (const std::string &token : config_.tokens) {
        if (token.size() != bearer.size()) {
            continue;
        }
        unsigned char diff = 0;
        for (std::size_t index = 0; index < token.size(); ++index) {
            diff |= static_cast<unsigned char>(token[index] ^ bearer[index]);
        }
        found |= diff == 0;
    }
    return found;
}

void Registry::start_refresher() {
    refresh_thread_ = std::thread([this] { refresher(); });
}

void Registry::refresh_soon(const std::shared_ptr<Key> &key) {
    if (!key->refreshable()) {
        return;
    }
    {
        std::lock_guard lock(refresh_mutex_);
        refresh_queue_.push_back(key);
    }
    refresh_wake_.notify_all();
}

void Registry::refresher() {
    std::unique_lock lock(refresh_mutex_);
    while (!stopping_) {
        std::vector<std::shared_ptr<Key>> due;
        due.swap(refresh_queue_);
        std::int64_t now = now_ms();
        for (const auto &provider : providers_) {
            for (const auto &key : provider->keys) {
                if (key->needs_refresh(now)) {
                    due.push_back(key);
                }
            }
        }
        if (!due.empty()) {
            lock.unlock();
            bool changed = false;
            std::sort(due.begin(), due.end());
            due.erase(std::unique(due.begin(), due.end()), due.end());
            for (const auto &key : due) {
                changed |= refresh(*key);
            }
            if (changed) {
                persist();
            }
            lock.lock();
        }
        refresh_wake_.wait_for(lock, std::chrono::seconds(60),
                               [this] { return stopping_ || !refresh_queue_.empty(); });
    }
}

bool Registry::refresh(Key &key) {
    KeyConfig current = key.snapshot();
    if (current.refresh_token.empty()) {
        return false;
    }
    CURL *curl = curl_easy_init();
    if (!curl) {
        return false;
    }
    std::string body = "grant_type=refresh_token&refresh_token=" +
                       form_escape(curl, current.refresh_token) +
                       "&client_id=" + codex_client_id + "&scope=openid%20profile%20email";
    std::string response;
    curl_slist *headers =
        curl_slist_append(nullptr, "Content-Type: application/x-www-form-urlencoded");
    curl_easy_setopt(curl, CURLOPT_URL, token_url);
    curl_easy_setopt(curl, CURLOPT_HTTPHEADER, headers);
    curl_easy_setopt(curl, CURLOPT_POSTFIELDS, body.c_str());
    curl_easy_setopt(curl, CURLOPT_WRITEFUNCTION, collect);
    curl_easy_setopt(curl, CURLOPT_WRITEDATA, &response);
    curl_easy_setopt(curl, CURLOPT_TIMEOUT, 30L);
    curl_easy_setopt(curl, CURLOPT_NOSIGNAL, 1L);
    CURLcode code = curl_easy_perform(curl);
    long status = 0;
    curl_easy_getinfo(curl, CURLINFO_RESPONSE_CODE, &status);
    curl_slist_free_all(headers);
    curl_easy_cleanup(curl);

    simdjson::dom::parser parser;
    Element parsed;
    if (code != CURLE_OK || status != 200 ||
        parser.parse(response).get(parsed) != simdjson::SUCCESS) {
        std::fprintf(stderr, "harmony-gateway: refreshing %s failed (status %ld)\n",
                     key.id().c_str(), status);
        return false;
    }
    std::string access(text(parsed, "access_token"));
    if (access.empty()) {
        return false;
    }
    std::string refresh_token(text(parsed, "refresh_token"));
    std::int64_t expires_in = integer(parsed, "expires_in", 0);
    std::string id_token(text(parsed, "id_token"));
    std::string account = chatgpt_account(id_token);
    key.refreshed(std::move(access), std::move(refresh_token),
                  expires_in ? now_ms() + expires_in * 1000 : 0, std::move(account));
    std::fprintf(stderr, "harmony-gateway: refreshed %s\n", key.id().c_str());
    return true;
}

// Writes refreshed credentials into the file as it is now, so keys added
// while the gateway runs are kept.
void Registry::persist() {
    std::string error;
    std::optional<Config> current = load_config(config_.path, error);
    if (!current) {
        std::fprintf(stderr, "harmony-gateway: %s\n", error.c_str());
        return;
    }
    for (ProviderConfig &entry : current->providers) {
        const Provider *live = provider(entry.spec.name);
        if (!live) {
            continue;
        }
        for (KeyConfig &key : entry.keys) {
            for (const auto &running : live->keys) {
                if (running->id() == key.id && running->refreshable()) {
                    key = running->snapshot();
                }
            }
        }
    }
    if (!save_config(*current, error)) {
        std::fprintf(stderr, "harmony-gateway: %s\n", error.c_str());
    }
}

}  // namespace gateway
