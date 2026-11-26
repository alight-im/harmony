// The providers and keys every worker routes over. A key's secret can change
// under a running request (a ChatGPT token refresh), so it is read through a
// lock; its health is a pair of atomics the hot path touches without one.
#ifndef HARMONY_GATEWAY_KEYS_H
#define HARMONY_GATEWAY_KEYS_H

#include <atomic>
#include <condition_variable>
#include <cstdint>
#include <memory>
#include <mutex>
#include <shared_mutex>
#include <string>
#include <thread>
#include <utility>
#include <vector>

#include "config.h"

namespace gateway {

std::int64_t now_ms();

// The ChatGPT account a Codex ID token was issued for.
std::string chatgpt_account(const std::string &id_token);

struct Header {
    std::string name;  // lowercase
    std::string value;
};

class Key {
public:
    Key(std::string provider, const KeyConfig &config);

    const std::string &id() const { return id_; }
    const std::string &provider() const { return provider_; }
    bool oauth() const { return oauth_; }
    std::string masked() const;

    std::string secret() const;
    std::string account_id() const;
    KeyConfig snapshot() const;

    // Whether the key should be tried now.
    bool available(std::int64_t now) const { return cooldown_until_.load() <= now; }
    std::int64_t cooldown_until() const { return cooldown_until_.load(); }
    void cool_down(std::int64_t ms);
    void succeeded() { failures_.store(0); }
    int failed() { return ++failures_; }

    // ChatGPT credentials.
    bool refreshable() const;
    bool needs_refresh(std::int64_t now) const;
    void refreshed(std::string secret, std::string refresh_token, std::int64_t expires_at,
                   std::string account_id);

    // The rate limit headers of the key's last answer, kept for /v1/quota.
    void observe(const std::vector<Header> &headers, const char *prefix);
    std::vector<Header> limits(std::int64_t &at) const;

private:
    std::string id_;
    std::string provider_;
    bool oauth_ = false;
    mutable std::shared_mutex mutex_;
    KeyConfig config_;
    std::atomic<std::int64_t> cooldown_until_{0};
    std::atomic<int> failures_{0};
    mutable std::mutex limits_mutex_;
    std::vector<Header> limits_;
    std::int64_t limits_at_ = 0;
};

struct Provider {
    ProviderSpec spec;
    std::vector<std::shared_ptr<Key>> keys;
    mutable std::atomic<std::uint32_t> next{0};

    // Keys to try, starting at a rotating offset so load spreads across them;
    // keys cooling down come last, soonest first.
    std::vector<std::shared_ptr<Key>> rotation() const;
};

class Registry {
public:
    explicit Registry(Config config);
    ~Registry();

    const Config &config() const { return config_; }
    const Provider *provider(const std::string &name) const;
    const std::vector<std::unique_ptr<Provider>> &providers() const { return providers_; }
    bool authorized(std::string_view bearer) const;

    // Starts the thread that keeps ChatGPT tokens fresh.
    void start_refresher();
    // Asks for a refresh now, after the provider refused the token.
    void refresh_soon(const std::shared_ptr<Key> &key);

private:
    void refresher();
    bool refresh(Key &key);
    void persist();

    Config config_;
    std::vector<std::unique_ptr<Provider>> providers_;
    std::mutex refresh_mutex_;
    std::condition_variable refresh_wake_;
    std::vector<std::shared_ptr<Key>> refresh_queue_;
    bool stopping_ = false;
    std::thread refresh_thread_;
};

}  // namespace gateway

#endif
