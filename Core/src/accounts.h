#ifndef HARMONY_ACCOUNTS_H
#define HARMONY_ACCOUNTS_H

// Accounts: each person's tier, what they are entitled to, and how much of
// their allowance they have used. Everything is kept in the owner's store, so
// it can be looked at and changed while testing.
//
// Usage is priced in micro-dollars from models.dev list prices, but people
// only ever see a share of their allowance. An allowance has two windows, like
// Claude's: five hours and a week, each starting with the first use after the
// last one ended. A tier sets both; an account can be boosted, and a promo can
// make a model count for less.

#include <atomic>
#include <cstdint>
#include <map>
#include <mutex>
#include <optional>
#include <string>
#include <vector>

#include "harmony/gateway.h"
#include "harmony/store.h"
#include "third_party/nlohmann/json.hpp"

namespace harmony {

// What an account can be entitled to. Names are written in full; short ones
// ("memory") are qualified when read or granted, and old names are renamed.
namespace entitlement {
inline constexpr const char *memory = "com.harmony.ai.memory";
inline constexpr const char *web = "com.harmony.ai.web_search";
inline constexpr const char *artifacts = "com.harmony.ai.artifacts";
inline constexpr const char *files = "com.harmony.ai.file_attachments";
inline constexpr const char *voice = "com.harmony.ai.voice_input";
// Images a person sends are shown to the model.
inline constexpr const char *vision = "com.harmony.ai.image_input";
inline constexpr const char *work = "com.harmony.ai.work_mode";
inline constexpr const char *tunnel = "com.harmony.ai.machine_tunnel";
inline constexpr const char *vm = "com.harmony.ai.cloud_vm";
inline constexpr const char *images = "com.harmony.ai.image_generation";
// Being signed in to several accounts in the apps at once.
inline constexpr const char *accounts = "com.harmony.ai.multi_accounts";
// Choosing the models for background work: memory and the fallback.
inline constexpr const char *model_settings = "com.harmony.ai.background_models";
// Mining past conversations for memories, in bulk.
inline constexpr const char *backfill = "com.harmony.ai.memory_backfill";
// The apps' developer settings.
inline constexpr const char *developer = "com.harmony.ai.developer_tools";
// Shortcuts to the developer page outside Settings, such as the add menu.
// The page itself follows developer_tools.
inline constexpr const char *developer_ui = "com.harmony.ai.developer_ui_available";
// This server's own tools: its shell and files.
inline constexpr const char *host = "com.harmony.ai.host_machine";
// Models, by what each version costs: free, then up to Haiku, Sonnet and
// Opus prices, then anything dearer.
inline constexpr const char *free_models = "com.harmony.ai.models.free";
inline constexpr const char *cheap_models = "com.harmony.ai.models.cheap";
inline constexpr const char *medium_models = "com.harmony.ai.models.medium";
inline constexpr const char *high_models = "com.harmony.ai.models.high";
inline constexpr const char *premium_models = "com.harmony.ai.models.premium";
// Models served through the owner's own subscriptions and keys.
inline constexpr const char *owner_models = "com.harmony.ai.models.owner";
}  // namespace entitlement

const std::vector<std::string> &all_entitlements();
// `name` with the com.harmony.ai. prefix.
std::string entitlement_name(const std::string &name);

struct Tier {
    std::string id;
    std::string name;
    // Micro-dollars per window; negative for no limit.
    std::int64_t five_hour = 0;
    std::int64_t weekly = 0;
    std::vector<std::string> entitlements;
    // Bytes of files the account may keep; negative for no limit.
    std::int64_t storage = -1;
};

class Accounts {
public:
    explicit Accounts(Store &store) : store_(store) {}

    // Creates the account on first sight, on the default tier.
    void ensure(const std::string &user);
    bool entitled(const std::string &user, const std::string &name);
    std::vector<std::string> entitlements(const std::string &user);
    // The models entitlement a model falls under, from its price.
    std::string model_class(const std::string &provider, const std::string &model);
    // The owner's placements: every model whose provider/model starts with a
    // prefix goes in that class (free, cheap, medium, high, premium), the
    // longest prefix winning. An empty class removes the placement.
    nlohmann::json class_overrides();
    void set_class_override(const std::string &prefix, const std::string &placed);
    // Drops the models the user is not entitled to from a provider list.
    nlohmann::json allowed_providers(const std::string &user, nlohmann::json providers);
    // Bytes of files the user may keep; negative for no limit.
    std::int64_t storage_limit(const std::string &user);
    // The model new chats start on when the person has not picked one, as
    // provider and model: the tier's own, else everyone's; empty when unset.
    // An empty `tier` reads or sets everyone's.
    std::pair<std::string, std::string> default_model(const std::string &tier = "");
    std::pair<std::string, std::string> default_model_for(const std::string &user);
    // The model for background work (memory, titles, project state) of
    // someone who cannot choose it: their tier's "background" model, then the
    // global one, then their default model.
    std::pair<std::string, std::string> background_model_for(const std::string &user);
    std::string tier_of(const std::string &user);
    void set_default_model(const std::string &tier, const std::string &provider, const std::string &model);
    // Why the user cannot start a turn now, or empty when they can.
    std::string blocked(const std::string &user);
    // Counts what one request used against the user's allowance.
    void charge(const std::string &user, const std::string &provider, const std::string &model,
                const Usage &usage);
    // What the person sees: tier, entitlements, and each window's share used.
    nlohmann::json summary(const std::string &user);

    // Subscriptions (subscriptions.cpp). The token the App Store keeps with
    // every purchase the user makes, so a transaction names its account.
    std::string apple_token(const std::string &user);
    // Records a verified App Store transaction. `user` is who sent it, or
    // empty when Apple did; false with `error` when it names nobody or
    // belongs to someone else.
    bool apply_apple(const nlohmann::json &transaction, const std::string &user, std::string &error);
    // The user's subscription for the apps, or null.
    nlohmann::json subscription(const std::string &user);
    bool is_blocked(const std::string &user);
    // Removes the account and everything kept about it here.
    void forget(const std::string &user);

    // For the owner.
    nlohmann::json list();
    // Applies {tier, grant, revoke, clear, boost, blocked, enforce}; `clear`
    // drops both overrides of each name. False when the tier is unknown.
    bool update(const std::string &user, const nlohmann::json &patch);
    void reset_usage(const std::string &user);
    // Sets a window ("fiveHour" or "weekly") to `percent` of its limit, so the
    // next turn meets it as real usage; false for an unknown window or limit.
    bool simulate_usage(const std::string &user, const std::string &window, double percent);
    // The overrides the developer page edits: {grants, revokes, enforce}.
    nlohmann::json overrides(const std::string &user);
    std::vector<Tier> tiers();
    bool save_tier(const nlohmann::json &value);
    nlohmann::json promos();
    // `percent` of the usual count for `provider/model`; 100 removes the promo.
    void set_promo(const std::string &route, std::int64_t percent);

private:
    struct Price {
        bool known = false;
        double input = 3;
        double output = 15;
        double cache_read = -1;
        double cache_write = -1;
    };
    struct Window {
        std::int64_t start = 0;
        std::int64_t used = 0;
    };
    struct State {
        // What the person is on: their paid tier while a subscription is
        // active and nothing else was set, else the stored one.
        std::string tier;
        std::string stored_tier;
        bool paid = false;
        std::vector<std::string> grants;
        std::vector<std::string> revokes;
        std::int64_t boost = 100;
        std::int64_t created = 0;
        // Closed by the owner: the person can only see and export their data.
        bool blocked = false;
        // The owner's own limits apply, to try them out.
        bool enforce = false;
        Window five_hour;
        Window weekly;
        // What the usage would have cost at API prices: this calendar month
        // and ever. Kept apart from the limit windows, which a reset clears.
        Window month;
        std::int64_t total = 0;
    };

    std::optional<State> load(const std::string &user) const;
    // The tier an active subscription pays for, or empty.
    std::string paid_tier(const std::string &user) const;
    void save(const std::string &user, const State &state);
    Tier tier(const std::string &id);
    // The tier's entitlements (every one for the owner) with the overrides.
    std::vector<std::string> granted(const State &state, bool owner = false);
    nlohmann::json describe(const std::string &user, const State &state, bool dollars);
    std::int64_t cost(const std::string &provider, const std::string &model, const Usage &usage);
    Price price(const std::string &provider, const std::string &model);
    void refresh_prices();

    Store &store_;
    std::mutex mutex_;
    std::mutex prices_mutex_;
    std::map<std::string, Price> prices_;
    std::int64_t prices_at_ = 0;
    std::atomic<bool> fetching_{false};
};

}  // namespace harmony

#endif
